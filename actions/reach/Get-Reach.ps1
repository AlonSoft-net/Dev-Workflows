#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Works out which of a workflow's parts a change reaches, and gives each job its answer.

.DESCRIPTION
A change is counted from the newest commit the workflow passed on that the commit being checked holds, so a check a
failed or a cancelled run never finished still runs on the next. It reaches a part where a file it adds, changes or
removes matches one of the part's patterns. A run reaches every part where the workflow never passed on a commit the
repository holds, where the change changes the workflow's own file, where a person dispatched it, and on a push of a
tag or of a branch -FullBranches matches. A scheduled run on a commit the workflow passed on reaches none.

A push counts from the commit a passing run checked where a landing the commit holds rebased it, too, as
Find-LandingBase reads it from the landings' record, refs/notes/landings, which Complete-IntegrationBranch writes on
the remote origin. It reads the notes on the commits newer than the base found above, or on every commit held where
there's none. The newest note whose run passed on the commit it names, and whose commit origin serves by its SHA, gives
the base, and the change is what differs between that commit's tree and the checked commit's.

A scheduled run also reaches none on a commit earlier scheduled runs checked without passing on it, as
Find-EarlierCheck tells: one failed on it, or two ended without a verdict, the second as the first's retry. A run
failed in the infrastructure where Test-InfrastructureFailure finds it so in the run's jobs.

A run checks its own commit unless it names another, as a scheduled run does that checks a branch other than the
default, whose workflow it runs. Such a run, and one that skips its commit as checked already, writes the commit to a
file the action keeps as the run's reach artifact: the commit on its first line, and where the run skipped it,
skipped on a second and the newest commit the workflow passed on that it holds on a third, where there is one. A later
run reads from that artifact the commit an earlier run checked, where the run has one, and counts from the commit a
skipping run recorded as passed, never from the commit it skipped.

The answer is written to the step's outputs, parts as a JSON object of each part's name and whether the change reaches
it, base as the commit counted from, which the checked commit need not hold after a rebased landing, and which the
repository holds once the script ends, and record as the file holding the commit checked, where the run records it; and
to the job's summary. The repository is the one checked out in the working directory, with the history back to that
commit, as a checkout with fetch-depth 0 holds it.

.PARAMETER Parts
The workflow's parts, one a line as name: pattern pattern, as Read-ReachPart reads them.

.PARAMETER FullBranches
The branches whose pushes reach every part, as patterns GitHub's branch filters read: * within a name's segment,
** across them. The action's full-branches input gives them, integration/** release/** by default, so a push to
candidate counts from the newest commit the workflow passed on, as any other push does.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER Workflow
The file name of the workflow, as ci.yml.

.PARAMETER EventName
The event the run is for.

.PARAMETER Ref
The ref the run is for.

.PARAMETER Commit
The commit the run checks.

.PARAMETER RunCommit
The commit the run itself is for, the one GitHub gives it.

.EXAMPLE
./Get-Reach.ps1 -Parts "documents: *`ntests: src/* tests/*" -FullBranches 'integration/**', 'release/**'
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Parts,
    [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $FullBranches,
    [string] $Repository = $env:GITHUB_REPOSITORY,
    [string] $Workflow = (($env:GITHUB_WORKFLOW_REF -replace '@.*$', '') -replace '^.*/', ''),
    [string] $EventName = $env:GITHUB_EVENT_NAME,
    [string] $Ref = $env:GITHUB_REF,
    [string] $Commit = $env:GITHUB_SHA,
    [string] $RunCommit = $env:GITHUB_SHA
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$partSet = Read-ReachPart -Text $Parts
$branch = if ($Ref -like 'refs/heads/*') { $Ref.Substring('refs/heads/'.Length) } else { '' }
$fullBranch = $branch -and @($FullBranches | Where-Object { Test-BranchPattern -Branch $branch -Pattern $_ }).Count -gt 0

$everything = if ($EventName -ceq 'workflow_dispatch') {
    'a person dispatched the run'
}
elseif ($Ref -like 'refs/tags/*') {
    'the run is for a tag'
}
elseif ($EventName -ceq 'push' -and $fullBranch) {
    "the run is for a push to $branch"
}

$base = $null
$skipped = $null
$passed = $null
$landing = $null

# The commit an earlier run checked, the one its reach artifact records or its own; whether it skipped that commit; and
# where it did, the newest commit the workflow passed on that it held, where there was one.
$readRecord = {
    param($Run)

    $directory = Join-Path $temporary "reach-run-$($Run.id)"
    $downloaded = Invoke-NativeCommand -Command gh -Arguments 'run', 'download', "$($Run.id)", '--repo', $Repository, '--name', 'reach', '--dir', $directory
    $file = Join-Path $directory 'reach-commit.txt'
    $lines = @(if ($downloaded.Code -eq 0 -and (Test-Path -LiteralPath $file)) { Get-Content -LiteralPath $file | ForEach-Object { $_.Trim() } })

    if ($lines.Count -gt 0 -and $lines[0]) {
        $skippedRecord = $lines.Count -gt 1 -and $lines[1] -ceq 'skipped'
        [pscustomobject]@{ Commit = $lines[0]; Skipped = $skippedRecord; Passed = $(if ($skippedRecord -and $lines.Count -gt 2 -and $lines[2]) { $lines[2] }) }
    }
    else {
        [pscustomobject]@{ Commit = $Run.head_sha; Skipped = $false; Passed = $null }
    }
}

# The commit a later run can count from: the one an earlier passing run checked, or the one it recorded as passed where
# it skipped its own.
$checkedCommit = {
    param($Run)

    $record = & $readRecord $Run
    $(if ($record.Skipped) { $record.Passed } else { $record.Commit })
}

$infrastructureFailure = {
    param($Run)

    Test-InfrastructureFailure -Jobs @((Invoke-GitHubApi -Path "repos/$Repository/actions/runs/$($Run.id)/jobs?per_page=100").jobs)
}

$temporary = Join-Path $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path (Get-Location).Path '.sandbox' 'tmp' }) "reach-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Force -Path $temporary

if (-not $everything -and $EventName -ceq 'schedule') {
    $scheduled = @((Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?event=schedule&status=completed&per_page=20").workflow_runs)
    $skipped = Find-EarlierCheck -Commit $Commit -Runs $scheduled -Record $readRecord -InfrastructureFailure $infrastructureFailure
}

# A run that skips its commit still finds the commit it would count from, and records it for a later run.
if (-not $everything) {
    $runs = @((Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?status=success&per_page=50").workflow_runs)
    $base = Find-ReachBase -Path (Get-Location).Path -Commit $Commit -Runs $runs -CheckedCommit $checkedCommit

    # A push counts from the commit a passing run checked where a landing the commit holds rebased it, comparing trees.
    if ($EventName -ceq 'push') {
        $landing = Find-LandingBase -Path (Get-Location).Path -Commit $Commit -Base "$base" -Runs $runs -CheckedCommit $checkedCommit

        if ($landing) {
            $base = $landing.Verified
        }
    }

    if ($skipped) {
        $passed = $base
        $base = $null
    }
    elseif (-not $base) {
        $everything = "$Workflow never passed on a commit $Commit holds"
    }
    else {
        $changed = @(Get-ChangedFile -Path (Get-Location).Path -Base $base -Commit $Commit)

        if ($changed -ccontains ".github/workflows/$Workflow") {
            $everything = "the change changes $Workflow itself"
            $base = $null
        }
    }
}

$reached = [ordered]@{}

if ($everything -or $skipped) {
    foreach ($name in $partSet.Keys) {
        $reached[$name] = [bool] $everything
    }
}
else {
    $reached = Get-ReachedPart -Parts $partSet -File $changed
}

$counted = if ($everything) {
    "Every part, as $everything."
}
elseif ($skipped) {
    "No part, as scheduled runs checked $Commit already: $skipped."
}
elseif ($landing) {
    "What changed since $base, which run $($landing.Run) of $Workflow passed on, and the landing of $($landing.Landed) that $Commit holds rebased."
}
else {
    "What changed since $base, the newest commit $Workflow passed on that $Commit holds."
}
$rows = foreach ($name in $reached.Keys) { "| $name | $(if ($reached[$name]) { 'Runs' } else { 'Skipped' }) |" }
Write-Host $counted

foreach ($name in $reached.Keys) {
    Write-Host ('  {0,-8} {1}' -f $(if ($reached[$name]) { 'runs' } else { 'skipped' }), $name)
}

# A run that checks a commit other than its own records it, for a later run to count from. A run that skips its commit
# records it as skipped, so a later scheduled run skips it too, with the commit a later run counts from in its place.
$record = ''

if ($Commit -cne $RunCommit -or $skipped) {
    $record = Join-Path $temporary 'reach-commit.txt'
    [System.IO.File]::WriteAllText($record, $(if ($skipped) { "$Commit`nskipped`n$passed" } else { $Commit }))
}

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "parts=$($reached | ConvertTo-Json -Compress)", "base=$base", "record=$record"
}

if ($env:GITHUB_STEP_SUMMARY) {
    Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value (@('### What the change reaches', '', $counted, '', '| Part | Its jobs |', '| --- | --- |') + $rows + '')
}
