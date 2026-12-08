#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Runs the cases of the CI watcher.

.DESCRIPTION
Each case runs the watcher's functions, or the watcher itself against a stand-in for the gh command, and names what it
found wrong. The script writes each case's result and returns one line for each problem, so the gate can fail on them.
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'watcher' 'Watcher.psm1') -Force

$root = Split-Path -Parent $PSScriptRoot
$now = [datetimeoffset]::new(2026, 12, 4, 12, 0, 0, [timespan]::Zero)

# A workflow run as GitHub's API gives it.
function New-Run {
    param([long] $Id, [string] $Path, [string] $Branch, [string] $Conclusion, [int] $HoursAgo, [string] $Status = 'completed', [string] $Name = 'CI')

    [pscustomobject]@{
        id          = $Id
        name        = $Name
        path        = $Path
        head_branch = $Branch
        event       = 'push'
        status      = $Status
        conclusion  = $Conclusion
        created_at  = $now.AddHours(-$HoursAgo).ToString('o')
        html_url    = "https://github.com/owner/name/actions/runs/$Id"
    }
}

$cases = [ordered]@{
    'a watch list is read, and a line it can''t read is refused by its number alone' = {
        $entries = @(Read-WatchList -Text "# watched`n`nsample-org/Sample.App`nother-org/Hidden.App ci.yml=6h minutes=3000 nightly.yaml=1d")

        if ($entries.Count -ne 2) { "$($entries.Count) entries were read" }
        if ($entries[1].Owner -cne 'other-org' -or $entries[1].Name -cne 'Hidden.App') { 'an entry''s owner and name weren''t read' }
        if ($entries[1].MinutesBudget -ne 3000 -or $null -ne $entries[0].MinutesBudget) { 'an entry''s budget wasn''t read' }
        if ($entries[1].Schedules.Count -ne 2 -or $entries[1].Schedules[0].Period -ne [timespan]::FromHours(6) -or $entries[1].Schedules[1].Period -ne [timespan]::FromDays(1)) {
            'an entry''s schedules weren''t read'
        }

        foreach ($text in 'Hidden.App', 'other-org/Hidden.App ci.yml', 'other-org/Hidden.App ci.yml=0h', 'other-org/Hidden.App minutes=0', 'other-org/Hidden.App minutes=5 minutes=6') {
            try {
                $null = Read-WatchList -Text $text
                "'$text' was read"
            }
            catch {
                if ($_.Exception.Message -match 'Hidden') { "the refusal of '$text' named the repository" }
            }
        }
    }


    'the latest finished run of each workflow on each branch is reported where it failed or never started' = {
        $runs = @(
            New-Run -Id 1 -Path '.github/workflows/ci.yml' -Branch 'dev' -Conclusion 'failure' -HoursAgo 5
            New-Run -Id 2 -Path '.github/workflows/ci.yml' -Branch 'dev' -Conclusion 'success' -HoursAgo 3
            New-Run -Id 3 -Path '.github/workflows/ci.yml' -Branch 'main' -Conclusion 'failure' -HoursAgo 4
            New-Run -Id 4 -Path '.github/workflows/ci.yml' -Branch 'main' -Conclusion 'cancelled' -HoursAgo 2
            New-Run -Id 5 -Path 'BuildFailed' -Branch 'dev' -Conclusion 'startup_failure' -HoursAgo 1 -Name ''
            New-Run -Id 6 -Path '.github/workflows/release.yml' -Branch 'v1.0.0' -Conclusion 'timed_out' -HoursAgo 6
            New-Run -Id 7 -Path '.github/workflows/release.yml' -Branch 'v1.0.0' -Conclusion '' -HoursAgo 1 -Status 'in_progress'
        )

        $found = @(Find-FailedRun -Runs $runs | ForEach-Object { $_.id } | Sort-Object)

        if (($found -join ',') -ne '3,5,6') { "the runs reported were $($found -join ', '), where 3, 5 and 6 were due" }
        if (@(Find-FailedRun -Runs @()).Count -ne 0) { 'no runs reported a failure' }

        $neverStarted = New-RunFinding -Run $runs[4]
        if ($neverStarted.Key -cne 'run:5' -or $neverStarted.Text -notmatch 'never started') { 'a run that never started wasn''t told so' }
    }

    'a scheduled workflow is overdue past its period and a day, or with no scheduled run' = {
        $period = [timespan]::FromHours(6)

        if (Test-ScheduleOverdue -Period $period -LatestStartedAt $now.AddHours(-29) -Now $now) { 'a run within its period and a day was overdue' }
        if (-not (Test-ScheduleOverdue -Period $period -LatestStartedAt $now.AddHours(-31) -Now $now)) { 'a run past its period and a day wasn''t overdue' }
        if (-not (Test-ScheduleOverdue -Period $period -LatestStartedAt $null -Now $now)) { 'a workflow with no scheduled run wasn''t overdue' }

        $never = New-OverdueFinding -Workflow 'ci.yml' -Period $period -LatestRun $null
        $lapsed = New-OverdueFinding -Workflow 'ci.yml' -Period $period -LatestRun (New-Run -Id 9 -Path 'ci.yml' -Branch 'main' -Conclusion 'success' -HoursAgo 20)

        if ($never.Key -cne 'overdue:ci.yml:none' -or $lapsed.Key -cne 'overdue:ci.yml:9') { 'an overdue workflow''s keys were wrong' }
    }

    'a run is the first of its UTC day where the watcher''s previous run that passed started on an earlier day, or none has' = {
        $midnight = [datetimeoffset]::new(2026, 12, 4, 0, 0, 0, [timespan]::Zero)

        if (-not (Test-FirstRunOfDay -PreviousRunAt $midnight.AddMinutes(-1).ToString('o') -Now $now)) { 'a run after one of the day before wasn''t the first of its day' }
        if (Test-FirstRunOfDay -PreviousRunAt $midnight.AddMinutes(1).ToString('o') -Now $now) { 'a run after one of the same day was the first of its day' }
        if (-not (Test-FirstRunOfDay -PreviousRunAt '' -Now $now)) { 'a run with no previous run that passed wasn''t the first of its day' }
        if (-not (Test-FirstRunOfDay -PreviousRunAt '2026-12-04T01:00:00+02:00' -Now $now)) { 'a previous run''s time wasn''t read in UTC' }

        try {
            $null = Test-FirstRunOfDay -PreviousRunAt 'yesterday' -Now $now
            'a previous run''s time it couldn''t read was taken'
        }
        catch {
            if ($_.Exception.Message -notmatch 'yesterday') { "the refusal didn't name the time it couldn't read: $($_.Exception.Message)" }
        }
    }

    'a run''s jobs count their minutes rounded up, at their runner''s rate' = {
        $job = { param($Seconds, [string[]] $Labels) [pscustomobject]@{ started_at = $now.ToString('o'); completed_at = $now.AddSeconds($Seconds).ToString('o'); labels = $Labels } }
        $cases = @(
            @{ Name = 'a Linux job of 30 seconds'; Jobs = @(& $job 30 'ubuntu-24.04'); Minutes = 1 }
            @{ Name = 'a Windows job of 61 seconds'; Jobs = @(& $job 61 'windows-2025'); Minutes = 4 }
            @{ Name = 'a macOS job of 59 seconds'; Jobs = @(& $job 59 'macos-15'); Minutes = 10 }
            @{ Name = 'a self-hosted job'; Jobs = @(& $job 600 'self-hosted', 'linux'); Minutes = 0 }
            @{ Name = 'a job that never ran'; Jobs = @([pscustomobject]@{ started_at = $null; completed_at = $null; labels = @('ubuntu-24.04') }); Minutes = 0 }
            @{ Name = 'every job together'; Jobs = @((& $job 30 'ubuntu-24.04'), (& $job 61 'windows-2025'), (& $job 59 'macos-15')); Minutes = 15 }
        )

        foreach ($case in $cases) {
            $minutes = Get-BillableMinute -Job $case.Jobs
            if ($minutes -ne $case.Minutes) { "$($case.Name) counted $minutes minutes, where $($case.Minutes) were due" }
        }
    }

    'the watcher counts the month''s CI minutes against a budget in the first run of the day or when asked, and reports a month past it once' = {
        $global:WatcherCalls = [System.Collections.Generic.List[object]]::new()
        $global:WatcherToday = $now.ToString('yyyy-MM-dd')

        # The gh command, answering a repository whose one run today took a macOS job of a minute and a half.
        function global:gh {
            $global:LASTEXITCODE = 0
            $method = $args[2]
            $path = $args[3]
            $created = @($args | Where-Object { "$_" -like 'created=*' } | ForEach-Object { "$_".Substring(8) }) | Select-Object -First 1
            $global:WatcherCalls.Add([pscustomobject]@{ Method = $method; Path = $path; Arguments = @($args | ForEach-Object { "$_" }); Body = (@($input) -join '') })

            switch -Regex ($path) {
                '/actions/runs/7/jobs$' {
                    $started = [datetimeoffset]::UtcNow.AddMinutes(-2)
                    @{ jobs = @(@{ started_at = $started.ToString('o'); completed_at = $started.AddSeconds(90).ToString('o'); labels = @('macos-15') }) } | ConvertTo-Json -Depth 5 -Compress
                }
                '/actions/runs$' { if ($created -ceq $global:WatcherToday) { '{"workflow_runs":[{"id":7}]}' } else { '{"workflow_runs":[]}' } }
                '/actions/workflows/.+/runs$' { '{"workflow_runs":[]}' }
                '/issues$' { if ($method -eq 'GET') { '[]' } else { '{"number":1}' } }
                default { '{}' }
            }
        }

        $saved = @{ WATCHED_REPOSITORIES = $env:WATCHED_REPOSITORIES; WATCH_TOKEN = $env:WATCH_TOKEN; GH_TOKEN = $env:GH_TOKEN }
        $env:WATCHED_REPOSITORIES = 'sample-org/Hidden.App minutes=15'
        $env:WATCH_TOKEN = 'a-token'
        $earlierToday = $now.AddHours(-1).ToString('o')

        # The watcher's run with the arguments given, and the number of runs whose jobs it read to count their minutes.
        $runWatcher = {
            param([hashtable] $Arguments)

            $global:WatcherCalls.Clear()
            $output = @(& (Join-Path $root 'watcher' 'Watch-Runs.ps1') -Owner 'sample-org' -Now $now @Arguments *>&1 | ForEach-Object { "$_" })
            [pscustomobject]@{ Log = $output; Counted = @($global:WatcherCalls | Where-Object { $_.Path -like '*/jobs' }).Count }
        }

        try {
            $later = & $runWatcher @{ PreviousRunAt = $earlierToday }
            $asked = & $runWatcher @{ PreviousRunAt = $earlierToday; CheckBudgets = $true }
            $log = (& $runWatcher @{ PreviousRunAt = $now.AddDays(-1).ToString('o') }).Log
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }

            Remove-Item -Path Function:\gh
        }

        if ($later.Counted -ne 0) { "a later run of the day counted the month's minutes: $($later.Log -join ' | ')" }
        if ($asked.Counted -eq 0) { "a run asked to count the month's minutes didn't: $($asked.Log -join ' | ')" }

        $month = $now.ToString('yyyy-MM')
        $opened = @($global:WatcherCalls | Where-Object { $_.Method -eq 'POST' -and $_.Path -eq 'repos/sample-org/Hidden.App/issues' })
        $read = @($global:WatcherCalls | Where-Object { $_.Method -eq 'GET' -and $_.Path -eq 'repos/sample-org/Hidden.App/issues' })

        if ($opened.Count -ne 1) { "$($opened.Count) issues were opened, where a month past its budget was due: $($log -join ' | ')" }
        elseif ($opened[0].Body -notmatch "ci-watch: budget:$month" -or $opened[0].Body -notmatch 'used 20 minutes') { "the issue didn't report 20 minutes past the budget: $($opened[0].Body)" }
        if ($read.Count -ne 1 -or -not ($read[0].Arguments -ccontains "since=$month-01T00:00:00Z")) { 'the issues weren''t read back to the month''s start' }
        if (@($log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the log named the repository' }
    }

    'a finding reported already is found in the report''s text' = {
        $findings = @(
            [pscustomobject]@{ Key = 'run:3'; Text = '- A run failed.' }
            [pscustomobject]@{ Key = 'overdue:ci.yml:9'; Text = '- A schedule lapsed.' }
        )
        $report = Format-WatchReport -Findings $findings
        $keys = @(Get-ReportedKey -Text 'an unrelated comment', $report)

        if (($keys -join ',') -cne 'run:3,overdue:ci.yml:9') { "the keys read back were $($keys -join ', ')" }
        if (@(Get-ReportedKey -Text @()).Count -ne 0) { 'no texts held a key' }
    }

    'the watcher reports in its owner''s watched repositories alone, with its token, and its log names no repository' = {
        $global:WatcherCalls = [System.Collections.Generic.List[object]]::new()
        $global:WatcherRuns = @(New-Run -Id 3 -Path '.github/workflows/ci.yml' -Branch 'main' -Conclusion 'failure' -HoursAgo 2)
        $global:WatcherScheduled = @(New-Run -Id 9 -Path '.github/workflows/ci.yml' -Branch 'main' -Conclusion 'success' -HoursAgo 20)

        # The gh command, answering each call the watcher makes as GitHub would for a repository with one failed run.
        function global:gh {
            $global:LASTEXITCODE = 0
            $method = $args[2]
            $path = $args[3]
            $global:WatcherCalls.Add([pscustomobject]@{ Method = $method; Path = $path; Token = $env:GH_TOKEN; Body = (@($input) -join '') })

            switch -Regex ($path) {
                '/actions/runs$' { @{ workflow_runs = $global:WatcherRuns } | ConvertTo-Json -Depth 5 -Compress }
                '/actions/workflows/.+/runs$' { @{ workflow_runs = $global:WatcherScheduled } | ConvertTo-Json -Depth 5 -Compress }
                '/issues$' { if ($method -eq 'GET') { '[]' } else { '{"number":1}' } }
                default { '{}' }
            }
        }

        $saved = @{ WATCHED_REPOSITORIES = $env:WATCHED_REPOSITORIES; WATCH_TOKEN = $env:WATCH_TOKEN; GH_TOKEN = $env:GH_TOKEN }
        $env:WATCHED_REPOSITORIES = "sample-org/Hidden.App ci.yml=6h`nother-org/Elsewhere.App ci.yml=6h"
        $env:WATCH_TOKEN = 'a-token'

        try {
            $log = @(& (Join-Path $root 'watcher' 'Watch-Runs.ps1') -Owner 'sample-org' *>&1 | ForEach-Object { "$_" })
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }

            Remove-Item -Path Function:\gh
        }

        $named = @($log | Where-Object { $_ -match 'Hidden|Elsewhere' -and -not $_.StartsWith('::add-mask::') })
        $masked = @($log | Where-Object { $_ -ceq '::add-mask::other-org/Elsewhere.App' })
        $opened = @($global:WatcherCalls | Where-Object { $_.Method -eq 'POST' -and $_.Path -eq 'repos/sample-org/Hidden.App/issues' })
        $elsewhere = @($global:WatcherCalls | Where-Object { $_.Path -match 'other-org' })
        $tokens = @($global:WatcherCalls | ForEach-Object Token | Sort-Object -Unique)

        if ($named.Count -gt 0) { "the log named a repository: $($named -join ' | ')" }
        if ($masked.Count -ne 1) { 'another owner''s repository wasn''t masked' }
        if ($elsewhere.Count -gt 0) { "the watcher read another owner's repository: $($elsewhere.Path -join ', ')" }
        if (($tokens -join ',') -cne 'a-token') { "the watcher called GitHub with the tokens '$($tokens -join ',')'" }
        if ($opened.Count -ne 1) { "$($opened.Count) issues were opened in the watched repository" }
        elseif ($opened[0].Body -notmatch 'ci-watch: run:3' -or $opened[0].Body -notmatch 'ci-watch: overdue:ci\.yml:9') { 'the issue didn''t report the failed run and the overdue schedule' }
        if (-not ($log -match '^Watched 1 repository: 2 new findings, reported in 1 repository\.$')) { "the summary wasn't the counts: $($log -join ' | ')" }
    }

    'the watcher without a token reads nothing, and its refusal names no repository' = {
        $global:WatcherCalls = [System.Collections.Generic.List[object]]::new()

        function global:gh {
            $global:LASTEXITCODE = 0
            $global:WatcherCalls.Add($args[3])
            '{}'
        }

        $saved = @{ WATCHED_REPOSITORIES = $env:WATCHED_REPOSITORIES; WATCH_TOKEN = $env:WATCH_TOKEN; GH_TOKEN = $env:GH_TOKEN }
        $env:WATCHED_REPOSITORIES = 'sample-org/Hidden.App ci.yml=6h'
        $env:WATCH_TOKEN = $null

        try {
            $refusal = try { $null = & (Join-Path $root 'watcher' 'Watch-Runs.ps1') -Owner 'sample-org' 6>$null; $null } catch { $_.Exception.Message }
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }

            Remove-Item -Path Function:\gh
        }

        if (-not $refusal) { 'the watcher ran without a token' }
        elseif ($refusal -match 'Hidden') { "the refusal named the repository: $refusal" }
        if ($global:WatcherCalls.Count -gt 0) { "the watcher called GitHub $($global:WatcherCalls.Count) times without a token" }
    }
}

foreach ($name in $cases.Keys) {
    $problems = @(& $cases[$name])
    Write-Host ('  {0} {1}' -f $(if ($problems.Count -eq 0) { 'ok  ' } else { 'FAIL' }), $name)

    foreach ($problem in $problems) {
        Write-Host "        $problem"
        "$name`: $problem"
    }
}
