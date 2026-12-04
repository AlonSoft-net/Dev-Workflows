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
        $entries = @(Read-WatchList -Text "# watched`n`nFormaUI/Forma`nAlonSoft-net/Hidden.App ci.yml=6h nightly.yaml=1d")

        if ($entries.Count -ne 2) { "$($entries.Count) entries were read" }
        if ($entries[1].Owner -cne 'AlonSoft-net' -or $entries[1].Name -cne 'Hidden.App') { 'an entry''s owner and name weren''t read' }
        if ($entries[1].Schedules.Count -ne 2 -or $entries[1].Schedules[0].Period -ne [timespan]::FromHours(6) -or $entries[1].Schedules[1].Period -ne [timespan]::FromDays(1)) {
            'an entry''s schedules weren''t read'
        }

        foreach ($text in 'Hidden.App', 'AlonSoft-net/Hidden.App ci.yml', 'AlonSoft-net/Hidden.App ci.yml=0h') {
            try {
                $null = Read-WatchList -Text $text
                "'$text' was read"
            }
            catch {
                if ($_.Exception.Message -match 'Hidden') { "the refusal of '$text' named the repository" }
            }
        }
    }

    'an owner''s token is read from its own variable' = {
        if ((Get-OwnerTokenName -Owner 'AlonSoft-net') -cne 'WATCH_TOKEN_ALONSOFT_NET') { 'the variable for AlonSoft-net was misnamed' }
        if ((Get-OwnerTokenName -Owner 'FormaUI') -cne 'WATCH_TOKEN_FORMAUI') { 'the variable for FormaUI was misnamed' }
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

    'a scheduled workflow is overdue past twice its period, or with no scheduled run' = {
        $period = [timespan]::FromHours(6)

        if (Test-ScheduleOverdue -Period $period -LatestStartedAt $now.AddHours(-11) -Now $now) { 'a run within twice its period was overdue' }
        if (-not (Test-ScheduleOverdue -Period $period -LatestStartedAt $now.AddHours(-13) -Now $now)) { 'a run past twice its period wasn''t overdue' }
        if (-not (Test-ScheduleOverdue -Period $period -LatestStartedAt $null -Now $now)) { 'a workflow with no scheduled run wasn''t overdue' }

        $never = New-OverdueFinding -Workflow 'ci.yml' -Period $period -LatestRun $null
        $lapsed = New-OverdueFinding -Workflow 'ci.yml' -Period $period -LatestRun (New-Run -Id 9 -Path 'ci.yml' -Branch 'main' -Conclusion 'success' -HoursAgo 20)

        if ($never.Key -cne 'overdue:ci.yml:none' -or $lapsed.Key -cne 'overdue:ci.yml:9') { 'an overdue workflow''s keys were wrong' }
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

    'the watcher reports in the watched repository, and its log names no repository' = {
        $global:WatcherCalls = [System.Collections.Generic.List[object]]::new()
        $global:WatcherRuns = @(New-Run -Id 3 -Path '.github/workflows/ci.yml' -Branch 'main' -Conclusion 'failure' -HoursAgo 2)
        $global:WatcherScheduled = @(New-Run -Id 9 -Path '.github/workflows/ci.yml' -Branch 'main' -Conclusion 'success' -HoursAgo 20)

        # The gh command, answering each call the watcher makes as GitHub would for a repository with one failed run.
        function global:gh {
            $global:LASTEXITCODE = 0
            $method = $args[2]
            $path = $args[3]
            $global:WatcherCalls.Add([pscustomobject]@{ Method = $method; Path = $path; Body = (@($input) -join '') })

            switch -Regex ($path) {
                '/actions/runs$' { @{ workflow_runs = $global:WatcherRuns } | ConvertTo-Json -Depth 5 -Compress }
                '/actions/workflows/.+/runs$' { @{ workflow_runs = $global:WatcherScheduled } | ConvertTo-Json -Depth 5 -Compress }
                '/issues$' { if ($method -eq 'GET') { '[]' } else { '{"number":1}' } }
                default { '{}' }
            }
        }

        $saved = @{ WATCHED_REPOSITORIES = $env:WATCHED_REPOSITORIES; WATCH_TOKEN_ALONSOFT_NET = $env:WATCH_TOKEN_ALONSOFT_NET; GH_TOKEN = $env:GH_TOKEN }
        $env:WATCHED_REPOSITORIES = 'AlonSoft-net/Hidden.App ci.yml=6h'
        $env:WATCH_TOKEN_ALONSOFT_NET = 'a-token'

        try {
            $log = @(& (Join-Path $root 'watcher' 'Watch-Runs.ps1') *>&1 | ForEach-Object { "$_" })
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }

            Remove-Item -Path Function:\gh
        }

        $named = @($log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') })
        $opened = @($global:WatcherCalls | Where-Object { $_.Method -eq 'POST' -and $_.Path -eq 'repos/AlonSoft-net/Hidden.App/issues' })

        if ($named.Count -gt 0) { "the log named the repository: $($named -join ' | ')" }
        if ($opened.Count -ne 1) { "$($opened.Count) issues were opened in the watched repository" }
        elseif ($opened[0].Body -notmatch 'ci-watch: run:3' -or $opened[0].Body -notmatch 'ci-watch: overdue:ci\.yml:9') { 'the issue didn''t report the failed run and the overdue schedule' }
        if (-not ($log -match '^Watched 1 repository: 2 new findings, reported in 1 repository\.$')) { "the summary wasn't the counts: $($log -join ' | ')" }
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
