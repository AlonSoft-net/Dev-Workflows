#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Makes dev's tip a project's release candidate: dates its changelog entry and moves candidate to it, for its gate to
check and the known consumers to test.

.DESCRIPTION
The maintainer runs it once they've decided to release dev's tip, in a clone of the project on dev with nothing
uncommitted, from a checkout of a released Dev-Workflows tag. A session runs it only when the maintainer started the
release, since moving candidate is theirs to start, as Permissions sets out; once started, the release runs to its end
without asking at each step. It reads the project's files as text and runs none of its code.

The version's declaration is the project's own edit, made on dev before this runs, and the changelog's newest entry
names the version. Then, from where dev and candidate stand:

- An entry reading Unreleased is dated, in a signed commit on dev of the changelog alone, once the documents check
  of this checkout's tooling passes the dated changelog. Where it names a problem of the changelog, or the commit
  fails, the command restores the file and stops, with nothing committed or pushed. The documents check reads the
  root's CHANGELOG.md, where the documents standard keeps a project's changelog, so the command refuses to date one
  the release workflow names elsewhere.
- candidate fast-forwards to dev's tip, pushed with dev in one atomic push, and the project's gate runs on it.
  Where the remote has no candidate yet, as before a project's first release, the push creates it there.
- A candidate cut already, a commit main hasn't taken, is under its consumers' tests, and dev goes on moving
  meanwhile. Replacing it shows what landed on dev since, and moves candidate only to the dev tip the maintainer
  selects with -Replace.

The gate takes its time, so the command stops once candidate has moved and says so; run again, it says whether
the gate has passed. Once it has, the known consumers test the candidate's commit, and New-Release.ps1 releases that
commit.

.PARAMETER Repository
The project's repository, as owner/name.

.PARAMETER Version
The version being released, whose changelog entry is dated.

.PARAMETER Path
The clone of the project, on dev, the commit is made and pushed from.

.PARAMETER Date
The release's date, the entry's date; today where none is given.

.PARAMETER ReleaseWorkflow
The file name of the project's release workflow, which names the full-gate workflow and the changelog.

.PARAMETER Replace
dev's tip, in full, selected to replace a candidate cut already.

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-rc.11/commands/New-Candidate.ps1 -Repository <owner>/<repository> -Version 1.0.0-preview.1 -Path <clone>

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-rc.11/commands/New-Candidate.ps1 -Repository <owner>/<repository> -Version 1.0.0-preview.1 -Path <clone> -Replace <dev's tip>
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
    [Parameter(Mandatory)] [string] $Version,
    [string] $Path = (Get-Location).Path,
    [datetime] $Date = (Get-Date),
    [string] $ReleaseWorkflow = 'release.yml',
    [ValidatePattern('^([0-9a-f]{40})?$')] [string] $Replace = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'modules' 'Dev-Workflows.psd1') -Force

# Where git looks for the clone's hooks: below this script's own file, where no folder can be.
$noHooks = Join-Path $PSCommandPath 'no-hooks'

# Runs git in the clone, with none of the clone's hooks, its fsmonitor hook included, and returns what it wrote and its
# code.
function Invoke-Git {
    param([Parameter(Mandatory)] [string[]] $Arguments)

    Invoke-GitCommand -Path $Path -Arguments (@('-c', "core.hooksPath=$noHooks", '-c', 'core.fsmonitor=false') + $Arguments)
}

# The problems the documents check names in the clone's changelog, its git run with none of the clone's hooks, its
# fsmonitor hook included.
function Get-ChangelogProblem {
    param([Parameter(Mandatory)] [string] $Changelog)

    $saved = @{}
    $settings = [ordered]@{ GIT_CONFIG_COUNT = '2'; GIT_CONFIG_KEY_0 = 'core.hooksPath'; GIT_CONFIG_VALUE_0 = $noHooks; GIT_CONFIG_KEY_1 = 'core.fsmonitor'; GIT_CONFIG_VALUE_1 = 'false' }

    foreach ($name in $settings.Keys) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, $settings[$name])
    }

    try {
        @((Test-DocumentStandard -Root $Path -Repository $Repository).Problems | Where-Object { $_ -clike "$Changelog*" })
    }
    finally {
        foreach ($name in $settings.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
    }
}

# A file as git holds it at dev's tip, or nothing where it holds none.
function Read-DevFile {
    param([Parameter(Mandatory)] [string] $RelativePath)

    $read = Invoke-GitCommand -Path $Path -Arguments 'show', "refs/heads/dev:$($RelativePath -replace '\\', '/')"

    if ($read.Code -eq 0) {
        ($read.Output -join "`n") + "`n"
    }
}

# .NET reads a relative path from the process's directory, so the clone is resolved from PowerShell's location.
$Path = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)

if (-not (Test-VersionRule -Version $Version)) {
    throw "$Version isn't a version by the version rules."
}

$origin = Invoke-Git @('remote', 'get-url', 'origin')

if ($origin.Code -ne 0 -or $origin.Text -notmatch "github\.com[:/]$([regex]::Escape($Repository))(\.git)?$") {
    throw "$Path isn't a clone of $Repository; its origin is '$($origin.Text)'."
}

if ((Invoke-Git @('symbolic-ref', '--short', 'HEAD')).Text -cne 'dev') {
    throw "$Path isn't on dev, where the candidate is made."
}

if ((Invoke-Git @('status', '--porcelain')).Text) {
    throw "$Path holds uncommitted changes, which the candidate would leave out."
}

# A project's first candidate creates candidate, so the remote is asked whether it has one before it's fetched.
$listed = Invoke-Git @('ls-remote', '--heads', 'origin', 'refs/heads/candidate')

if ($listed.Code -ne 0) {
    throw "Asking origin for its candidate failed: $($listed.Text)"
}

$hasCandidate = [bool]$listed.Text
$refspecs = @('+refs/heads/dev:refs/remotes/origin/dev', '+refs/heads/main:refs/remotes/origin/main') + @(if ($hasCandidate) { '+refs/heads/candidate:refs/remotes/origin/candidate' })
$fetched = Invoke-Git (@('fetch', '--quiet', '--no-tags', 'origin') + $refspecs)

if ($fetched.Code -ne 0) {
    throw "Fetching $(if ($hasCandidate) { 'dev, main and candidate' } else { 'dev and main' }) failed: $($fetched.Text)"
}

$dev = (Invoke-Git @('rev-parse', 'refs/heads/dev')).Text

if ($dev -cne (Invoke-Git @('rev-parse', 'refs/remotes/origin/dev')).Text) {
    throw "The clone's dev isn't origin's, so the candidate would differ from what dev holds; pull or push it first."
}

# Without a candidate, the first one is created at dev's tip, as an existing one moves there.
$candidate = if ($hasCandidate) { (Invoke-Git @('rev-parse', 'refs/remotes/origin/candidate')).Text } else { '' }
$candidateIsBehind = -not $hasCandidate -or (Invoke-Git @('merge-base', '--is-ancestor', $candidate, $dev)).Code -eq 0
# main takes only a released candidate, so a candidate main hasn't taken is cut already, under its consumers' tests.
$isCut = $hasCandidate -and $candidate -cne (Invoke-Git @('rev-parse', 'refs/remotes/origin/main')).Text
$workflow = Read-DevFile -RelativePath ".github/workflows/$ReleaseWorkflow"
$sandbox = Join-Path $PSScriptRoot '..' '.sandbox'
$workflowPath = Join-Path $sandbox "candidate-$([guid]::NewGuid().ToString('N')).yml"
$null = New-Item -ItemType Directory -Force -Path $sandbox -WhatIf:$false

try {
    $inputs = if ($workflow) {
        [System.IO.File]::WriteAllText($workflowPath, $workflow)
        Get-ReleaseCheckInput -Path $workflowPath
    }
}
finally {
    Remove-Item -LiteralPath $workflowPath -Force -ErrorAction SilentlyContinue -WhatIf:$false
}

if ($null -eq $inputs -or -not $inputs.Contains('gate-workflow')) {
    throw "$ReleaseWorkflow at dev calls no release check with a gate-workflow, so the release's rules can't be read."
}

$gateWorkflow = $inputs['gate-workflow']
# The changelog's path relative to the repository's root, as the documents check names it, whatever form the input takes.
$changelog = if ($inputs.Contains('changelog') -and $inputs['changelog']) { $inputs['changelog'] } else { 'CHANGELOG.md' }
$changelogPath = [System.IO.Path]::GetFullPath((Join-Path $Path $changelog))
$changelog = [System.IO.Path]::GetRelativePath($Path, $changelogPath).Replace('\', '/')
$newest = @(Get-ChangelogVersion -Path $changelogPath) | Select-Object -First 1
$entry = Get-ChangelogEntry -Path $changelogPath -Version $Version
$gatePassed = $candidate -ceq $dev -and [bool](Find-GateRun -Repository $Repository -Workflow $gateWorkflow -Commit $dev)
$step = Get-CandidateStep -Dev $dev -Candidate $candidate -CandidateIsBehind $candidateIsBehind -IsCut $isCut -Selected $Replace `
    -IsNewestEntry ($newest -ceq $Version) -IsDated $entry.Dated -GatePassed $gatePassed

if ($step.Problem) {
    throw "$($step.Problem): $changelog's newest entry is $newest, $(if ($hasCandidate) { "candidate is at $candidate" } else { 'origin has no candidate yet' }) and dev at $dev."
}

# A candidate under its consumers' tests is replaced only by the dev tip the maintainer selects, having seen what it
# would add.
if ($step.NeedsSelection) {
    $landed = (Invoke-Git @('log', '--oneline', '--no-decorate', "$candidate..$dev")).Text
    throw "candidate is at $candidate, cut for its consumers' tests, and dev has moved to $dev since, adding:`n$landed`nRun this again with -Replace $dev to replace the candidate with dev's tip."
}

if ($step.Steps -contains 'Date') {
    # The documents check holds the root's CHANGELOG.md alone, so a changelog elsewhere would be dated unchecked.
    if ($changelog -cne 'CHANGELOG.md') {
        throw "$ReleaseWorkflow at dev names the changelog $changelog, and the documents check reads only the root's CHANGELOG.md, where the documents standard keeps a project's changelog, so the entry for $Version isn't dated: move the changelog to CHANGELOG.md, and name it so in the release check's changelog input or leave the input out."
    }

    $original = [System.IO.File]::ReadAllBytes($changelogPath)
    $text = [System.IO.File]::ReadAllText($changelogPath)
    $datedText = Set-ChangelogDate -Text $text -Version $Version -Date $Date

    if ($PSCmdlet.ShouldProcess($changelog, "Date the entry for $Version and commit it on dev")) {
        [System.IO.File]::WriteAllText($changelogPath, $datedText, [System.Text.UTF8Encoding]::new($false))

        try {
            $problems = @(Get-ChangelogProblem -Changelog $changelog)
        }
        catch {
            [System.IO.File]::WriteAllBytes($changelogPath, $original)
            throw "The documents check couldn't read the dated $changelog, so it's restored, and nothing was committed or pushed: $($_.Exception.Message)"
        }

        if ($problems.Count -gt 0) {
            [System.IO.File]::WriteAllBytes($changelogPath, $original)
            throw "The documents check refuses $changelog with its entry for $Version dated, so it's restored, and nothing was committed or pushed:`n$($problems -join "`n")"
        }

        $committed = Invoke-Git @('commit', '--quiet', '-S', '-m', "chore: release $Version", '--', $changelog)

        if ($committed.Code -ne 0) {
            [System.IO.File]::WriteAllBytes($changelogPath, $original)
            throw "Committing the dated entry failed, so $changelog is restored, and nothing was committed or pushed: $($committed.Text)"
        }

        $dev = (Invoke-Git @('rev-parse', 'refs/heads/dev')).Text
    }
}

if ($step.Steps -contains 'Move') {
    if ($PSCmdlet.ShouldProcess($Repository, "Push dev and candidate at $dev in one atomic push")) {
        $pushed = Invoke-Git @('push', '--atomic', 'origin', "$($dev):refs/heads/dev", "$($dev):refs/heads/candidate")

        if ($pushed.Code -ne 0) {
            throw "The atomic push failed, so neither dev nor candidate moved: $($pushed.Text)"
        }

        Write-Host "candidate is at $dev, and $gateWorkflow runs on it: https://github.com/$Repository/actions/workflows/$gateWorkflow"
    }
}

if ($step.WaitsForGate) {
    Write-Host "Run this again once $gateWorkflow has passed on candidate at $dev, and the known consumers test that commit."
    return
}

Write-Host "candidate is at $dev, and $gateWorkflow passed on it. Once the known consumers have tested $dev, release it with New-Release.ps1 -Version $Version -Commit $dev."