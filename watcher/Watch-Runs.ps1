#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Reads the CI runs of an owner's watched repositories, and reports each incident once, in an issue in its repository.

.DESCRIPTION
The watcher reads the owner's repositories among those the watch list names, as Read-WatchList sets out, with the token
WATCH_TOKEN holds for that owner's repositories. For each one it finds its incidents:

- a failure: the latest completed run of a workflow on a branch, within the window, failed, timed out or never
  started. Its key is the repository, the workflow, the branch, and the last run of the workflow on the branch that
  passed before it, or no-prior-success, so later failures share it, and a failure after the next success starts a
  new one. The report names the jobs that failed, so a nightly run's failure needs no step of its own.
- an overdue schedule: a scheduled workflow whose latest scheduled run started more than its period and a day ago,
  keyed by that run, so the next scheduled run ends it.
- in its first run of each UTC day, as PreviousRunAt tells it, a month whose CI minutes so far passed the budget the
  list gives, keyed by the month.

Each key is written into the report as a token, which GitHub's issue search finds. The watcher searches the
repository's issues, open and closed, whatever their age, for each incident's token, and reports the incidents it
doesn't find in the open issue labeled ci-watch, or a new one. Closing an issue acknowledges what it reports, so an
incident it holds isn't reported again.

The watcher masks the name of every repository the list holds before it prints anything, and prints counts alone: what
it found goes only into the watched repository's issue. A repository it can't read fails the run, named by its entry's
number in the list alone, with what went wrong.

.PARAMETER Owner
The owner whose repositories it reads, as the watch list names it.

.PARAMETER WatchList
The path of the watch list's JSON file.

.PARAMETER WindowHours
How far back it reads each repository's runs.

.PARAMETER PreviousRunAt
When the watcher's latest run that passed started, empty where none has. Given, the watcher counts the month's CI
minutes against each budget where its run is the first of its UTC day: the previous run started on an earlier day, or
none has passed.

.PARAMETER CheckBudgets
Counts the month's CI minutes against each budget whichever run of the day it is.

.PARAMETER Now
The time the watcher reads its window and the month from.

.EXAMPLE
$env:WATCH_TOKEN = '<a token that reads the owner''s Actions and writes its issues>'
./watcher/Watch-Runs.ps1 -Owner sample-org -WatchList ./watch-list.json
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+$')] [string] $Owner,
    [Parameter(Mandatory)] [string] $WatchList,
    [ValidateRange(1, 168)] [int] $WindowHours = 72,
    [AllowEmptyString()] [string] $PreviousRunAt,
    [switch] $CheckBudgets,
    [datetimeoffset] $Now = [datetimeoffset]::UtcNow
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Watcher.psm1') -Force

$label = 'ci-watch'
$listed = @(Read-WatchList -Path $WatchList)

foreach ($entry in $listed) {
    Write-Host "::add-mask::$($entry.Repository)"
    Write-Host "::add-mask::$($entry.Name)"
}

if (-not $env:WATCH_TOKEN) {
    throw 'WATCH_TOKEN holds no token for the owner''s repositories.'
}

$env:GH_TOKEN = $env:WATCH_TOKEN
$entries = @($listed | Where-Object { $_.Owner -ieq $Owner })

$now = $Now.ToUniversalTime()
$windowStart = $now.AddHours(-$WindowHours)
$month = [datetimeoffset]::new($now.Year, $now.Month, 1, 0, 0, 0, [timespan]::Zero)
$checkingBudgets = $CheckBudgets -or ($PSBoundParameters.ContainsKey('PreviousRunAt') -and (Test-FirstRunOfDay -PreviousRunAt $PreviousRunAt -Now $now))

# The CI minutes a repository's runs created in the month so far count, read a day at a time, since GitHub lists at
# most a thousand runs for one search.
function Get-MonthMinute {
    param([Parameter(Mandatory)] [string] $Repository)

    $minutes = 0

    for ($day = $month; $day -le $now; $day = $day.AddDays(1)) {
        foreach ($run in @(Read-WatchPage -Path "repos/$Repository/actions/runs" -Query @{ created = $day.ToString('yyyy-MM-dd') } -Property 'workflow_runs')) {
            $minutes += Get-BillableMinute -Job @(Read-WatchPage -Path "repos/$Repository/actions/runs/$($run.id)/jobs" -Query @{ filter = 'all' } -Property 'jobs')
        }
    }

    $minutes
}

$findingCount = 0
$issueCount = 0
$unreadCount = 0

foreach ($entry in $entries) {
    $repository = $entry.Repository

    try {
        $runs = @(Read-WindowRun -Repository $repository -From $windowStart -To $now)
        $findings = @()

        foreach ($failed in @(Find-FailedRun -Runs $runs)) {
            $lastSuccess = Find-LastSuccess -Runs $runs -Failed $failed

            if ($null -eq $lastSuccess) {
                $lastSuccess = Read-LastSuccess -Repository $repository -Failed $failed
            }

            $findings += [pscustomobject]@{ Finding = (New-RunFinding -Repository $repository -Run $failed -LastSuccess $lastSuccess); Run = $failed; LastSuccess = $lastSuccess }
        }

        foreach ($schedule in $entry.Schedules) {
            $scheduled = Invoke-WatchApi -Path "repos/$repository/actions/workflows/$($schedule.Workflow)/runs" -Query @{ event = 'schedule'; per_page = 1 }
            $latest = @($scheduled.workflow_runs) | Select-Object -First 1
            $startedAt = if ($latest) { $latest.created_at } else { $null }

            if (Test-ScheduleOverdue -Period $schedule.Period -LatestStartedAt $startedAt -Now $now) {
                $findings += [pscustomobject]@{ Finding = (New-OverdueFinding -Repository $repository -Workflow $schedule.Workflow -Period $schedule.Period -LatestRun $latest); Run = $null; LastSuccess = $null }
            }
        }

        if ($checkingBudgets -and $entry.MinutesBudget) {
            $minutes = Get-MonthMinute -Repository $repository

            if ($minutes -gt $entry.MinutesBudget) {
                $findings += [pscustomobject]@{ Finding = (New-BudgetFinding -Repository $repository -Month $month -Minutes $minutes -Budget $entry.MinutesBudget); Run = $null; LastSuccess = $null }
            }
        }

        $new = @(foreach ($item in $findings) {
                if (Test-IncidentReported -Repository $repository -Token $item.Finding.Token) {
                    continue
                }

                if ($item.Run) {
                    $jobs = @(Read-WatchPage -Path "repos/$repository/actions/runs/$($item.Run.id)/jobs" -Query @{ filter = 'latest' } -Property 'jobs')
                    $failedJobs = @($jobs | Where-Object { $_.conclusion -in 'failure', 'timed_out' } | ForEach-Object { [string] $_.name })
                    New-RunFinding -Repository $repository -Run $item.Run -LastSuccess $item.LastSuccess -FailedJob $failedJobs
                }
                else {
                    $item.Finding
                }
            })

        if ($new.Count -eq 0) {
            continue
        }

        $report = Format-WatchReport -Findings $new
        $open = @(Read-WatchPage -Path "repos/$repository/issues" -Query @{ labels = $label; state = 'open' } | Where-Object { -not $_.PSObject.Properties['pull_request'] }) | Select-Object -First 1

        if ($open) {
            $null = Invoke-WatchApi -Path "repos/$repository/issues/$($open.number)/comments" -Method POST -Body @{ body = $report }
        }
        else {
            if ($null -eq (Invoke-WatchApi -Path "repos/$repository/labels/$label" -AllowNotFound)) {
                $null = Invoke-WatchApi -Path "repos/$repository/labels" -Method POST -Body @{ name = $label; color = 'd73a4a'; description = 'A CI run that needs a look, as the CI watcher found it' }
            }

            $null = Invoke-WatchApi -Path "repos/$repository/issues" -Method POST -Body @{ title = 'CI needs a look'; body = $report; labels = @($label) }
        }

        $findingCount += $new.Count
        $issueCount++
    }
    catch {
        $unreadCount++
        Write-Host "Entry $($entry.Number) of the watch list couldn't be read: $($_.Exception.Message)"
    }
}

Write-Host (Format-WatchSummary -RepositoryCount $entries.Count -FindingCount $findingCount -IssueCount $issueCount -UnreadCount $unreadCount)

if ($unreadCount -gt 0) {
    exit 1
}
