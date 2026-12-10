#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Makes dev's tip a project's release candidate: dates its changelog entry, moves candidate to it, and opens the
promotion pull request once the candidate's full gate has passed.

.DESCRIPTION
The maintainer runs it once they've decided to release dev's tip, in a clone of the project on dev with nothing
uncommitted, from a checkout of a released Dev-Workflows tag. A session runs it only when the maintainer started the
release, since moving candidate and opening the promotion are theirs to start, as Permissions sets out; once started,
the release runs to its end without asking at each step. It reads the project's files as text and runs none of its
code.

The version's declaration is the project's own edit, made on dev before this runs, and the changelog's newest entry
names the version. Then, from where dev, candidate and the promotion stand:

- An entry reading Unreleased is dated, in a signed commit on dev of the changelog alone.
- candidate fast-forwards to dev's tip, pushed with dev in one atomic push, and the project's full gate runs on it.
  Where the remote has no candidate yet, as before a project's first release, the push creates it there.
- Once the full gate has passed on candidate, the promotion pull request from candidate into main is opened, where none
  is open.
- Where the promotion is open already, as when candidate moves to take a fix, the promotion check runs as candidate
  moves, before its gate has passed, and fails. Once the gate has passed, that failed check runs again.

The full gate takes its time, so the command stops once candidate has moved and says so; run again once the gate has
passed, it opens the promotion, or runs its failed check again. New-Release.ps1 then releases the candidate once the
promotion check has passed.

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

.PARAMETER PromotionWorkflow
The file name of the project's promotion workflow, which runs the promotion check on the pull request.

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-preview.21/commands/New-Candidate.ps1 -Repository <owner>/<repository> -Version 1.0.0-preview.1 -Path <clone>
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
    [Parameter(Mandatory)] [string] $Version,
    [string] $Path = (Get-Location).Path,
    [datetime] $Date = (Get-Date),
    [string] $ReleaseWorkflow = 'release.yml',
    [string] $PromotionWorkflow = 'promotion.yml'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'modules' 'Dev-Workflows.psd1') -Force

# Runs git in the clone and returns what it wrote and its code.
function Invoke-Git {
    param([Parameter(Mandatory)] [string[]] $Arguments)

    Invoke-GitCommand -Path $Path -Arguments $Arguments
}

# A file as git holds it at dev's tip, or nothing where it holds none.
function Read-DevFile {
    param([Parameter(Mandatory)] [string] $RelativePath)

    # git writes the file as it holds it, UTF-8, which the console's own code page would misread.
    $encoding = [Console]::OutputEncoding
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

    try {
        $text = & git -C $Path show "refs/heads/dev:$($RelativePath -replace '\\', '/')" 2>$null
        $code = $LASTEXITCODE
    }
    finally {
        [Console]::OutputEncoding = $encoding
    }

    if ($code -eq 0) {
        (($text | ForEach-Object { "$_" }) -join "`n") + "`n"
    }
}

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
$refspecs = @('+refs/heads/dev:refs/remotes/origin/dev') + @(if ($hasCandidate) { '+refs/heads/candidate:refs/remotes/origin/candidate' })
$fetched = Invoke-Git (@('fetch', '--quiet', '--no-tags', 'origin') + $refspecs)

if ($fetched.Code -ne 0) {
    throw "Fetching $(if ($hasCandidate) { 'dev and candidate' } else { 'dev' }) failed: $($fetched.Text)"
}

$dev = (Invoke-Git @('rev-parse', 'refs/heads/dev')).Text

if ($dev -cne (Invoke-Git @('rev-parse', 'refs/remotes/origin/dev')).Text) {
    throw "The clone's dev isn't origin's, so the candidate would differ from what dev holds; pull or push it first."
}

# Without a candidate, the first one is created at dev's tip, as an existing one moves there.
$candidate = if ($hasCandidate) { (Invoke-Git @('rev-parse', 'refs/remotes/origin/candidate')).Text } else { '' }
$candidateIsBehind = -not $hasCandidate -or (Invoke-Git @('merge-base', '--is-ancestor', $candidate, $dev)).Code -eq 0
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
$changelog = if ($inputs.Contains('changelog') -and $inputs['changelog']) { $inputs['changelog'] } else { 'CHANGELOG.md' }
$changelogPath = Join-Path $Path $changelog
$newest = @(Get-ChangelogVersion -Path $changelogPath) | Select-Object -First 1
$entry = Get-ChangelogEntry -Path $changelogPath -Version $Version
$gateRun = if ($candidate -ceq $dev) { Find-GateRun -Repository $Repository -Workflow $gateWorkflow -Commit $dev }
$gatePassed = [bool]$gateRun
$owner = ($Repository -split '/')[0]
$pullIsOpen = [bool](@(Invoke-GitHubApi -Path "repos/$Repository/pulls?state=open&base=main&head=$($owner):candidate&per_page=10") | Select-Object -First 1)
$step = Get-CandidateStep -Dev $dev -Candidate $candidate -CandidateIsBehind $candidateIsBehind -IsNewestEntry ($newest -ceq $Version) `
    -IsDated $entry.Dated -GatePassed $gatePassed -PullIsOpen $pullIsOpen

if ($step.Problem) {
    throw "$($step.Problem): $changelog's newest entry is $newest, $(if ($hasCandidate) { "candidate is at $candidate" } else { 'origin has no candidate yet' }) and dev at $dev."
}

if ($step.Steps -contains 'Date') {
    $text = [System.IO.File]::ReadAllText($changelogPath)
    $datedText = Set-ChangelogDate -Text $text -Version $Version -Date $Date

    if ($PSCmdlet.ShouldProcess($changelog, "Date the entry for $Version and commit it on dev")) {
        [System.IO.File]::WriteAllText($changelogPath, $datedText, [System.Text.UTF8Encoding]::new($false))
        $committed = Invoke-Git @('commit', '--quiet', '-S', '-m', "chore: release $Version", '--', $changelog)

        if ($committed.Code -ne 0) {
            throw "Committing the dated entry failed, and nothing was pushed: $($committed.Text)"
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
    $next = if ($pullIsOpen) { "runs the promotion check again where it failed before the gate passed" } else { 'opens the promotion' }
    Write-Host "Run this again once $gateWorkflow has passed on candidate at $dev, and it $next."
    return
}

if ($step.Steps -contains 'Open') {
    if ($PSCmdlet.ShouldProcess($Repository, "Open the promotion pull request from candidate into main for $Version")) {
        $opened = & gh pr create --repo $Repository --base main --head candidate --title "Release $Version" `
            --body "Promotes candidate at $dev to main as $Version, once the promotion check passes." 2>&1

        if ($LASTEXITCODE -ne 0) {
            throw "Opening the promotion pull request failed: $(($opened | ForEach-Object { "$_" }) -join ' ')"
        }

        Write-Host "The promotion is open: $(($opened | ForEach-Object { "$_" }) -join ' '). Release it with New-Release.ps1 once its check passes."
    }

    return
}

# The promotion check runs as candidate moves, so under an open promotion it ran before the gate it reads had passed.
$runs = (Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$PromotionWorkflow/runs?event=pull_request&head_sha=$dev&per_page=100").workflow_runs
$promotion = @($runs | Where-Object { $_.head_sha -ceq $dev } | Sort-Object -Property id -Descending) | Select-Object -First 1

if (-not $promotion) {
    throw "The promotion of $Version is open with candidate at $dev, and no run of $PromotionWorkflow has checked it."
}

if ($promotion.status -cne 'completed') {
    Write-Host "The promotion check of $Version is running on candidate at $dev`: $($promotion.html_url). Release it with New-Release.ps1 once it passes."
    return
}

if ($promotion.conclusion -ceq 'success') {
    Write-Host "The promotion check of $Version passed on candidate at $dev. Release it with New-Release.ps1."
    return
}

if ([datetimeoffset]$promotion.updated_at -ge [datetimeoffset]$gateRun.updated_at) {
    throw "The promotion check of $Version failed on candidate at $dev after its gate passed: $($promotion.html_url)"
}

if ($PSCmdlet.ShouldProcess($Repository, "Run the promotion check on $dev again, which failed before its gate passed")) {
    $null = Invoke-GitHubApi -Path "repos/$Repository/actions/runs/$($promotion.id)/rerun" -Method POST
    Write-Host "The promotion check of $Version ran on candidate at $dev before its gate passed, and runs again: $($promotion.html_url). Release it with New-Release.ps1 once it passes."
}
