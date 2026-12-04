#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Reads the latest CI runs of an owner's watched repositories, and reports what needs a look in an issue in each
repository.

.DESCRIPTION
The watcher reads the owner's repositories among those WATCHED_REPOSITORIES lists, one a line, as Read-WatchList sets
out, with the token WATCH_TOKEN holds for that owner's repositories. For each one it finds, among the runs of the
window given, the latest run of each workflow on each branch that failed, timed out or never started, and each
scheduled workflow overdue by twice its period. What it hasn't reported yet goes into the open issue labeled ci-watch in
that repository, or a new one.

Its log is public, so it masks the name of every repository the list holds before it prints anything, and prints counts
alone: what it found goes only into the watched repository's issue. A repository it can't read fails the run, named by
nothing.

.PARAMETER Owner
The owner whose repositories it reads, as the watch list names it.

.PARAMETER WindowHours
How far back it reads each repository's runs, and its own issues' changes.

.EXAMPLE
./watcher/Watch-Runs.ps1 -Owner sample-org
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+$')] [string] $Owner,
    [ValidateRange(1, 168)] [int] $WindowHours = 24
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Watcher.psm1') -Force

$label = 'ci-watch'
$listed = @(Read-WatchList -Text ([string] $env:WATCHED_REPOSITORIES))

foreach ($entry in $listed) {
    Write-Host "::add-mask::$($entry.Repository)"
    Write-Host "::add-mask::$($entry.Name)"
}

if (-not $env:WATCH_TOKEN) {
    throw 'WATCH_TOKEN holds no token for the owner''s repositories.'
}

$env:GH_TOKEN = $env:WATCH_TOKEN
$entries = @($listed | Where-Object { $_.Owner -ieq $Owner })

$now = [datetimeoffset]::UtcNow
$runsSince = $now.AddHours(-$WindowHours).ToString('yyyy-MM-ddTHH:mm:ssZ')
$issuesSince = $now.AddHours(-$WindowHours - 1).ToString('yyyy-MM-ddTHH:mm:ssZ')
$findingCount = 0
$issueCount = 0
$unreadCount = 0

foreach ($entry in $entries) {
    $repository = $entry.Repository

    try {
        $runs = @((Invoke-WatchApi -Path "repos/$repository/actions/runs" -Query @{ per_page = 100; created = ">=$runsSince" }).workflow_runs)
        $findings = @(Find-FailedRun -Runs $runs | ForEach-Object { New-RunFinding -Run $_ })

        foreach ($schedule in $entry.Schedules) {
            $scheduled = Invoke-WatchApi -Path "repos/$repository/actions/workflows/$($schedule.Workflow)/runs" -Query @{ event = 'schedule'; per_page = 1 }
            $latest = @($scheduled.workflow_runs) | Select-Object -First 1
            $startedAt = if ($latest) { $latest.created_at } else { $null }

            if (Test-ScheduleOverdue -Period $schedule.Period -LatestStartedAt $startedAt -Now $now) {
                $findings += New-OverdueFinding -Workflow $schedule.Workflow -Period $schedule.Period -LatestRun $latest
            }
        }

        if ($findings.Count -eq 0) {
            continue
        }

        $issues = @(Invoke-WatchApi -Path "repos/$repository/issues" -Query @{ labels = $label; state = 'all'; since = $issuesSince; per_page = 50 })
        $texts = @(foreach ($issue in $issues) {
                [string] $issue.body
                @(Invoke-WatchApi -Path "repos/$repository/issues/$($issue.number)/comments" -Query @{ per_page = 100 }) | ForEach-Object { [string] $_.body }
            })
        $reported = @(Get-ReportedKey -Text $texts)
        $new = @($findings | Where-Object { $_.Key -notin $reported })

        if ($new.Count -eq 0) {
            continue
        }

        $report = Format-WatchReport -Findings $new
        $open = $issues | Where-Object { $_.state -eq 'open' } | Select-Object -First 1

        if ($open) {
            $null = Invoke-WatchApi -Path "repos/$repository/issues/$($open.number)/comments" -Method POST -Body @{ body = $report }
        }
        else {
            try {
                $null = Invoke-WatchApi -Path "repos/$repository/labels" -Method POST -Body @{ name = $label; color = 'd73a4a'; description = 'A CI run that needs a look, as the CI watcher found it' }
            }
            catch {
                # The label is there already.
            }

            $null = Invoke-WatchApi -Path "repos/$repository/issues" -Method POST -Body @{ title = 'CI needs a look'; body = $report; labels = @($label) }
        }

        $findingCount += $new.Count
        $issueCount++
    }
    catch {
        $unreadCount++
    }
}

Write-Host (Format-WatchSummary -RepositoryCount $entries.Count -FindingCount $findingCount -IssueCount $issueCount -UnreadCount $unreadCount)

if ($unreadCount -gt 0) {
    exit 1
}
