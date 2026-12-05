#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Works out which of a workflow's parts a change reaches, and gives each job its answer.

.DESCRIPTION
A change is counted from the newest commit the workflow passed on that the commit being checked holds, so a check a
failed or a cancelled run never finished still runs on the next. It reaches a part where a file it adds, changes or
removes matches one of the part's patterns. A run reaches every part where the workflow never passed on a commit the
repository holds, where the change changes the workflow's own file, where a person dispatched it, and on a push of a
tag or of a branch -FullBranches matches. A scheduled run on a commit the workflow passed on reaches none.

A run checks its own commit unless it names another, as a scheduled run does that checks a branch other than the
default, whose workflow it runs. Such a run writes the commit it checks to a file the action keeps as the run's reach
artifact, and a later run reads the commit an earlier passing run checked from that artifact, where the run has one.

The answer is written to the step's outputs, parts as a JSON object of each part's name and whether the change reaches
it, base as the commit counted from, and record as the file holding the commit checked, where it isn't the run's own;
and to the job's summary. The repository is the one checked out in the working directory, with the history back to
that commit, as a checkout with fetch-depth 0 holds it.

.PARAMETER Parts
The workflow's parts, one a line as name: pattern pattern, as Read-ReachPart reads them.

.PARAMETER FullBranches
The branches whose pushes reach every part, as patterns GitHub's branch filters read: * within a name's segment,
** across them.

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
./Get-Reach.ps1 -Parts "documents: *`ntests: src/* tests/*"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Parts,
    [string[]] $FullBranches = @('candidate', 'integration/**', 'release/**'),
    [string] $Repository = $env:GITHUB_REPOSITORY,
    [string] $Workflow = (($env:GITHUB_WORKFLOW_REF -replace '@.*$', '') -replace '^.*/', ''),
    [string] $EventName = $env:GITHUB_EVENT_NAME,
    [string] $Ref = $env:GITHUB_REF,
    [string] $Commit = $env:GITHUB_SHA,
    [string] $RunCommit = $env:GITHUB_SHA
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'DevWorkflows.psm1') -Force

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

# The commit an earlier run checked: the one its reach artifact records, or its own.
$checkedCommit = {
    param($Run)

    $directory = Join-Path $temporary "reach-run-$($Run.id)"
    $null = & gh run download $Run.id --repo $Repository --name reach --dir $directory 2>&1
    $file = Join-Path $directory 'reach-commit.txt'

    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $file)) {
        (Get-Content -LiteralPath $file -Raw).Trim()
    }
    else {
        $Run.head_sha
    }
}

$temporary = Join-Path $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path (Get-Location).Path '.sandbox' 'tmp' }) "reach-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Force -Path $temporary

if (-not $everything) {
    $runs = @((Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?status=success&per_page=50").workflow_runs)
    $base = Find-ReachBase -Path (Get-Location).Path -Commit $Commit -Runs $runs -CheckedCommit $checkedCommit

    if (-not $base) {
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

if ($everything) {
    foreach ($name in $partSet.Keys) {
        $reached[$name] = $true
    }
}
else {
    $reached = Get-ReachedPart -Parts $partSet -File $changed
}

$counted = if ($everything) { "Every part, as $everything." } else { "What changed since $base, the newest commit $Workflow passed on that $Commit holds." }
$rows = foreach ($name in $reached.Keys) { "| $name | $(if ($reached[$name]) { 'Runs' } else { 'Skipped' }) |" }
Write-Host $counted

foreach ($name in $reached.Keys) {
    Write-Host ('  {0,-8} {1}' -f $(if ($reached[$name]) { 'runs' } else { 'skipped' }), $name)
}

# A run that checks a commit other than its own records it, for a later run to count from.
$record = ''

if ($Commit -cne $RunCommit) {
    $record = Join-Path $temporary 'reach-commit.txt'
    [System.IO.File]::WriteAllText($record, $Commit)
}

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "parts=$($reached | ConvertTo-Json -Compress)", "base=$base", "record=$record"
}

if ($env:GITHUB_STEP_SUMMARY) {
    Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value (@('### What the change reaches', '', $counted, '', '| Part | Its jobs |', '| --- | --- |') + $rows + '')
}
