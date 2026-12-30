#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Decides whether a run checks its commit: every run does, but a scheduled one whose commit a run of its workflow settled.

.DESCRIPTION
A run on any event but the schedule checks its commit. A scheduled run checks it only where no run of the workflow
settled it, as Find-SettlingRun tells: a run passed or failed on it, or skipped it as settled already, or two ended
without a verdict on it, the second as the first's retry.

A scheduled run runs the default branch's workflow, so the commit it checks, such as dev's tip, needn't be the one
GitHub gives it. Each scheduled run writes the commit it checks to a file the action keeps as the run's schedule-plan
artifact: the commit on its first line, and skipped on a second where the run skipped it. A later scheduled run reads
from that artifact the commit an earlier one checked.

The answer is written to the step's outputs, runs as true or false and record as the file a scheduled run wrote the
commit to, and to the job's summary.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER Workflow
The file name of the workflow, as ci.yml.

.PARAMETER EventName
The event the run is for.

.PARAMETER Commit
The commit the run checks.

.EXAMPLE
./Get-SchedulePlan.ps1 -Commit (git rev-parse HEAD)
#>

[CmdletBinding()]
param(
    [string] $Repository = $env:GITHUB_REPOSITORY,
    [string] $Workflow = (($env:GITHUB_WORKFLOW_REF -replace '@.*$', '') -replace '^.*/', ''),
    [string] $EventName = $env:GITHUB_EVENT_NAME,
    [string] $Commit = $env:GITHUB_SHA
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$settled = $null
$record = ''

if ($EventName -ceq 'schedule') {
    $temporary = Join-Path $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path (Get-Location).Path '.sandbox' 'tmp' }) "schedule-plan-$([guid]::NewGuid().ToString('N'))"
    $null = New-Item -ItemType Directory -Force -Path $temporary

    # The commit an earlier scheduled run checked, the one its artifact records or its own, and whether it skipped it.
    # A run with no artifact left, as one from before the action recorded it or one whose artifact expired, recorded
    # nothing, and one whose artifact can't be read fails the plan.
    $readRecord = {
        param($Run)

        $artifacts = @((Invoke-GitHubApi -Path "repos/$Repository/actions/runs/$($Run.id)/artifacts?name=schedule-plan").artifacts | Where-Object { -not $_.expired })

        if ($artifacts.Count -eq 0) {
            return [pscustomobject]@{ Commit = $Run.head_sha; Skipped = $false }
        }

        $directory = Join-Path $temporary "run-$($Run.id)"
        $downloaded = Invoke-NativeCommand -Command gh -Arguments 'run', 'download', "$($Run.id)", '--repo', $Repository, '--name', 'schedule-plan', '--dir', $directory

        if ($downloaded.Code -ne 0) {
            throw "Reading the schedule-plan record of run $($Run.id) failed: $($downloaded.Text)"
        }

        $file = Join-Path $directory 'schedule-commit.txt'
        $lines = @(if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file | ForEach-Object { $_.Trim() } })

        if ($lines.Count -eq 0 -or -not $lines[0]) {
            throw "The schedule-plan record of run $($Run.id) holds no commit."
        }

        [pscustomobject]@{ Commit = $lines[0]; Skipped = $lines.Count -gt 1 -and $lines[1] -ceq 'skipped' }
    }

    $infrastructureFailure = {
        param($Run)

        Test-InfrastructureFailure -Jobs @((Invoke-GitHubApi -Path "repos/$Repository/actions/runs/$($Run.id)/jobs?per_page=100").jobs)
    }

    $runs = @((Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?event=schedule&status=completed&per_page=20").workflow_runs) +
        @((Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?head_sha=$Commit&status=completed&per_page=20").workflow_runs)
    $settled = Find-SettlingRun -Commit $Commit -Runs @($runs | Sort-Object -Property id -Unique) -Record $readRecord -InfrastructureFailure $infrastructureFailure

    # The run keeps the commit it checks, and whether it skipped it, so a later scheduled run reads it as settled.
    $record = Join-Path $temporary 'schedule-commit.txt'
    [System.IO.File]::WriteAllText($record, $(if ($settled) { "$Commit`nskipped" } else { $Commit }))
}

$planned = if ($EventName -cne 'schedule') {
    "The run checks $Commit, as every run on $EventName does."
}
elseif ($settled) {
    "The run checks nothing, as $Commit is settled: $settled."
}
else {
    "The run checks $Commit, which no run of $Workflow settled."
}
Write-Host $planned

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "runs=$(if ($settled) { 'false' } else { 'true' })", "record=$record"
}

if ($env:GITHUB_STEP_SUMMARY) {
    Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value '### The schedule plan', '', $planned, ''
}
