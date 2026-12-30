#!/usr/bin/env pwsh
#Requires -Version 7.6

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
Import-Module (Join-Path $PSScriptRoot '..' 'automation' 'watcher' 'Watcher.psm1') -Force

$root = Split-Path -Parent $PSScriptRoot
$now = [datetimeoffset]::new(2026, 12, 4, 12, 0, 0, [timespan]::Zero)
$scratch = Join-Path $root '.sandbox' 'tmp' "watcher-tests-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Force -Path $scratch
$repository = 'sample-org/Hidden.App'

# A workflow run as GitHub's API gives it.
function New-Run {
    param(
        [long] $Id,
        [string] $Path = '.github/workflows/ci.yml',
        [string] $Branch = 'dev',
        [string] $Conclusion,
        [double] $HoursAgo,
        [string] $Status = 'completed',
        [string] $Name = 'CI',
        [string] $Event = 'push',
        [long] $WorkflowId = 11
    )

    [pscustomobject]@{
        id          = $Id
        name        = $Name
        path        = $Path
        workflow_id = $WorkflowId
        head_branch = $Branch
        event       = $Event
        status      = $Status
        conclusion  = $Conclusion
        created_at  = $now.AddHours(-$HoursAgo).ToString('o')
        html_url    = "https://github.com/owner/name/actions/runs/$Id"
    }
}

# A job of a run as GitHub's API gives it.
function New-Job {
    param([string] $Name, [string] $Conclusion)

    [pscustomobject]@{ name = $Name; status = 'completed'; conclusion = $Conclusion; started_at = $null; completed_at = $null; labels = @('ubuntu-24.04') }
}

# A repository as the installation's list gives it.
function New-Repository {
    param([Parameter(Mandatory)] [string] $FullName, [string] $DefaultBranch = 'main', [switch] $Archived)

    $owner, $name = $FullName.Split('/')
    [pscustomobject]@{ full_name = $FullName; name = $name; owner = [pscustomobject]@{ login = $owner }; default_branch = $DefaultBranch; archived = [bool] $Archived }
}

# Puts a repository in the installation's list of the GitHub $global:Fake holds, with dev-workflows.json holding the text
# given on the branch named, and dev where the branch is dev.
function Add-FakeRepository {
    param([Parameter(Mandatory)] [string] $FullName, [string] $Text, [string] $Branch = 'dev', [switch] $Archived)

    $global:Fake.Installed += New-Repository -FullName $FullName -Archived:$Archived

    if ($Branch -ceq 'dev') {
        $global:Fake.DevBranches += $FullName
    }

    if ($PSBoundParameters.ContainsKey('Text')) {
        $global:Fake.Files["$FullName@$Branch"] = $Text
    }
}

# The created filter of a runs list, as GitHub reads it, applied to a run's start.
function Test-CreatedFilter {
    param([string] $Filter, [object] $CreatedAt)

    $created = [datetimeoffset] $CreatedAt

    if (-not $Filter) { return $true }
    if ($Filter -match '^(.+)\.\.(.+)$') { return $created -ge [datetimeoffset] $Matches[1] -and $created -le [datetimeoffset] $Matches[2] }
    if ($Filter -match '^<(.+)$') { return $created -lt [datetimeoffset] $Matches[1] }
    if ($Filter -match '^>=(.+)$') { return $created -ge [datetimeoffset] $Matches[1] }
    if ($Filter -match '^\d{4}-\d{2}-\d{2}$') { return $created.UtcDateTime.ToString('yyyy-MM-dd') -ceq $Filter }
    throw "The stand-in for gh can't read the created filter $Filter."
}

# The page of a listing a query asks for, as GitHub serves it: at most a thousand items for one search.
function Select-Page {
    param([object[]] $Items, [hashtable] $Query)

    $size = if ($Query['per_page']) { [int] $Query['per_page'] } else { 30 }
    $page = if ($Query['page']) { [int] $Query['page'] } else { 1 }
    @($Items | Select-Object -First 1000 | Select-Object -Skip (($page - 1) * $size) -First $size)
}

# Defines the gh command the watcher's cases run it against: GitHub as $global:Fake holds it, one repository's runs,
# scheduled runs, jobs, issues and labels, each call recorded in $global:Fake.Calls.
function Use-FakeGitHub {
    function global:gh {
        $global:LASTEXITCODE = 0
        $fake = $global:Fake
        $method = 'GET'
        $path = $null
        $query = @{}

        # Both shapes of call: gh api -X GET <path> -f key=value, and gh api <path>?key=value.
        for ($index = 1; $index -lt $args.Count; $index++) {
            $argument = "$($args[$index])"

            if ($argument -ceq '-X') {
                $method = "$($args[$index + 1])"
                $index++
            }
            elseif ($argument -ceq '-f') {
                $pair = "$($args[$index + 1])"
                $query[$pair.Substring(0, $pair.IndexOf('='))] = $pair.Substring($pair.IndexOf('=') + 1)
                $index++
            }
            elseif ($argument -ceq '--input') {
                $index++
            }
            elseif ($null -eq $path) {
                $path = $argument
            }
        }

        if ($path -match '^([^?]*)\?(.*)$') {
            $path = $Matches[1]

            foreach ($pair in $Matches[2] -split '&') {
                $query[$pair.Substring(0, $pair.IndexOf('='))] = [uri]::UnescapeDataString($pair.Substring($pair.IndexOf('=') + 1))
            }
        }

        $fake.Calls.Add([pscustomobject]@{ Method = $method; Path = $path; Query = $query; Token = $env:GH_TOKEN; Body = (@($input) -join '') })

        if ($fake.Refuse -and $path -match $fake.Refuse) {
            $global:LASTEXITCODE = 1
            return "gh: Server Error naming $path (HTTP 500)"
        }

        $byCreated = { param($Runs) @($Runs | Sort-Object -Property { [datetimeoffset] $_.created_at } -Descending) }

        switch -Regex ($path) {
            '^installation/repositories$' {
                return @{ total_count = @($fake.Installed).Count; repositories = @(Select-Page -Items @($fake.Installed) -Query $query) } | ConvertTo-Json -Depth 6 -Compress
            }
            '^repos/([^/]+/[^/]+)/branches/dev$' {
                if ($fake.DevBranches -contains $Matches[1]) { return '{"name":"dev"}' }
                $global:LASTEXITCODE = 1
                return 'gh: Branch not found (HTTP 404)'
            }
            '^repos/([^/]+/[^/]+)/contents/dev-workflows\.json$' {
                $key = "$($Matches[1])@$($query['ref'])"

                if ($fake.Files.ContainsKey($key)) {
                    $content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($fake.Files[$key]))
                    return @{ type = 'file'; path = 'dev-workflows.json'; content = $content } | ConvertTo-Json -Compress
                }

                $global:LASTEXITCODE = 1
                return 'gh: Not Found (HTTP 404)'
            }
            '^repos/[^/]+/[^/]+/actions/runs$' {
                $runs = @(& $byCreated @($fake.Runs | Where-Object { Test-CreatedFilter -Filter $query['created'] -CreatedAt $_.created_at }))
                return @{ total_count = $runs.Count; workflow_runs = @(Select-Page -Items $runs -Query $query) } | ConvertTo-Json -Depth 6 -Compress
            }
            '^repos/[^/]+/[^/]+/actions/runs/(\d+)/jobs$' {
                $jobs = @(if ($fake.Jobs.ContainsKey($Matches[1])) { $fake.Jobs[$Matches[1]] })
                return @{ total_count = $jobs.Count; jobs = @(Select-Page -Items $jobs -Query $query) } | ConvertTo-Json -Depth 6 -Compress
            }
            '^repos/[^/]+/[^/]+/actions/workflows/([^/]+)/runs$' {
                $workflow = $Matches[1]
                $runs = @(if ($query['event'] -ceq 'schedule') {
                        & $byCreated @(if ($fake.Scheduled.ContainsKey($workflow)) { $fake.Scheduled[$workflow] })
                    }
                    else {
                        & $byCreated @(($fake.Runs + $fake.Earlier) | Where-Object {
                                "$($_.workflow_id)" -ceq $workflow -and (-not $query['branch'] -or $_.head_branch -ceq $query['branch']) -and
                                (-not $query['status'] -or $_.conclusion -ceq $query['status']) -and (Test-CreatedFilter -Filter $query['created'] -CreatedAt $_.created_at) })
                    })

                return @{ total_count = $runs.Count; workflow_runs = @(Select-Page -Items $runs -Query $query) } | ConvertTo-Json -Depth 6 -Compress
            }
            '^search/issues$' {
                # GitHub's issue search: a phrase in quotes, found in the title, body and comments of open and closed
                # issues unless the query narrows it.
                $q = $query['q']
                $phrase = if ($q -match '"([^"]+)"') { $Matches[1] } else { '' }
                $found = @($fake.Reported | Where-Object {
                        $_.Token -ceq $phrase -and $q -match "repo:$([regex]::Escape($fake.Repository))( |$)" -and
                        ($q -notmatch 'is:open' -or $_.State -ceq 'open') -and ($q -notmatch 'is:closed' -or $_.State -ceq 'closed') -and
                        ($q -notmatch 'in:(\S+)' -or $Matches[1] -split ',' -contains $_.Place) })
                return @{ total_count = $found.Count; items = @($found | ForEach-Object { @{ number = $_.Number } }) } | ConvertTo-Json -Depth 6 -Compress
            }
            '^repos/[^/]+/[^/]+/issues$' {
                if ($method -eq 'GET') { return ConvertTo-Json -InputObject @(Select-Page -Items @($fake.OpenIssues) -Query $query) -Depth 6 -Compress }
                return '{"number":41}'
            }
            '^repos/[^/]+/[^/]+/issues/\d+/comments$' { return '{"id":1}' }
            '^repos/[^/]+/[^/]+/labels/(.+)$' {
                if ($fake.Labels -ccontains $Matches[1]) { return "{`"name`":`"$($Matches[1])`"}" }
                $global:LASTEXITCODE = 1
                return 'gh: Not Found (HTTP 404)'
            }
            '^repos/[^/]+/[^/]+/labels$' { return '{"name":"ci-watch"}' }
        }

        $global:LASTEXITCODE = 1
        "gh: the stand-in has no answer for $method $path (HTTP 404)"
    }
}

# A GitHub of one repository with nothing in it, which a case fills: its runs, scheduled runs, jobs, issues and labels,
# and the repositories the App's installation reaches, their dev branches and their dev-workflows.json files.
function New-FakeGitHub {
    $global:Fake = [pscustomobject]@{
        Installed   = @()
        DevBranches = @()
        Files       = @{}
        Repository = $repository
        Runs       = @()
        Earlier    = @()
        Scheduled  = @{}
        Jobs       = @{}
        Reported   = @()
        OpenIssues = @()
        Labels     = @('ci-watch')
        Refuse     = ''
        Calls      = [System.Collections.Generic.List[object]]::new()
    }
}

# Runs the watcher for sample-org against the stand-in for gh, with the arguments given and the entries' repositories in
# the installation's list, each with dev, whose dev-workflows.json enables the watcher with the entry's schedules and
# minutesBudget: its log, its exit code, and the calls it made.
function Invoke-Watcher {
    param([object[]] $Entries = @(@{ repository = $repository }), [hashtable] $Arguments = @{}, [string] $Token = 'a-token')

    foreach ($entry in $Entries) {
        $settings = [ordered]@{}

        foreach ($setting in 'schedules', 'minutesBudget') {
            if ($entry.ContainsKey($setting)) {
                $settings[$setting] = $entry[$setting]
            }
        }

        Add-FakeRepository -FullName $entry.repository -Text (@{ watcher = $settings } | ConvertTo-Json -Depth 6)
    }

    $saved = @{ WATCH_TOKEN = $env:WATCH_TOKEN; GH_TOKEN = $env:GH_TOKEN }
    $env:WATCH_TOKEN = $Token
    Use-FakeGitHub

    try {
        $global:LASTEXITCODE = 0
        $log = @(& (Join-Path $root 'automation' 'watcher' 'Watch-Runs.ps1') -Owner 'sample-org' -Now $now @Arguments *>&1 | ForEach-Object { "$_" })
        $code = $global:LASTEXITCODE
    }
    finally {
        foreach ($name in $saved.Keys) {
            [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value))
        }

        Remove-Item -Path Function:\gh
    }

    [pscustomobject]@{ Log = $log; Code = $code; Calls = @($global:Fake.Calls) }
}

# The issues and comments a run of the watcher filed.
function Get-Filed {
    param([Parameter(Mandatory)] [object] $Result)

    @($Result.Calls | Where-Object { $_.Method -eq 'POST' -and $_.Path -match '/issues(/\d+/comments)?$' })
}

# The token of a run's incident, keyed as the design sets out.
function Get-RunToken {
    param([string] $Path = '.github/workflows/ci.yml', [string] $Branch = 'dev', [string] $Since)

    ConvertTo-IncidentToken -Key "run|$($repository.ToLowerInvariant())|$Path|$Branch|$Since"
}

$cases = [ordered]@{
    'the watcher reads each repository of its owner the installation reaches whose dev-workflows.json enables it, and one whose file it can''t read by its number alone' = {
        New-FakeGitHub
        Add-FakeRepository -FullName 'sample-org/OnDev.App' -Text '{ "watcher": { "schedules": [{ "workflow": "ci.yml", "period": "6h" }, { "workflow": "nightly.yaml", "period": "1d" }], "minutesBudget": 3000 } }'
        Add-FakeRepository -FullName 'sample-org/OnMain.App' -Branch 'main' -Text '{ "watcher": {} }'
        Add-FakeRepository -FullName 'sample-org/Taker.App' -Text '{ "sdkTaker": {} }'
        Add-FakeRepository -FullName 'sample-org/Bare.App'
        Add-FakeRepository -FullName 'sample-org/Archived.App' -Archived -Text '{ "watcher": {} }'
        Add-FakeRepository -FullName 'sample-org/Broken.App' -Text '{ "watcher": { "period": "1d" } }'
        Add-FakeRepository -FullName 'other-org/Elsewhere.App' -Text '{ "watcher": {} }'
        $saved = $env:GH_TOKEN
        $env:GH_TOKEN = 'a-token'
        Use-FakeGitHub

        try {
            $log = @(Get-WatchedRepository -Owner 'sample-org' 6>&1 | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { "$_" })
            $found = Get-WatchedRepository -Owner 'sample-org' 6>$null
        }
        finally {
            $env:GH_TOKEN = $saved
            Remove-Item -Path Function:\gh
        }

        $watched = @($found.Repositories)
        $read = @($global:Fake.Calls | Where-Object { $_.Path -match '/(branches|contents)/' } | ForEach-Object { $_.Path -replace '^repos/([^/]+/[^/]+)/.*$', '$1' } | Sort-Object -Unique)
        $named = @($log | Where-Object { $_ -match '\.App' -and -not $_.StartsWith('::add-mask::') })
        $masks = @($log | Where-Object { $_.StartsWith('::add-mask::') })

        if (($watched | ForEach-Object { "$($_.Number):$($_.Repository)" }) -join ',' -cne '1:sample-org/OnDev.App,2:sample-org/OnMain.App') { "the watched repositories read as $(($watched | ForEach-Object { "$($_.Number):$($_.Repository)" }) -join ',')" }
        elseif ($watched[0].Owner -cne 'sample-org' -or $watched[0].Name -cne 'OnDev.App' -or $watched[0].MinutesBudget -ne 3000 -or $null -ne $watched[1].MinutesBudget) { 'a repository''s owner, name or budget wasn''t read' }
        elseif ($watched[0].Schedules.Count -ne 2 -or $watched[0].Schedules[0].Period -ne [timespan]::FromHours(6) -or $watched[0].Schedules[1].Period -ne [timespan]::FromDays(1) -or $watched[1].Schedules.Count -ne 0) { 'a repository''s schedules weren''t read' }
        if ($found.UnreadCount -ne 1) { "$($found.UnreadCount) files were counted unread" }
        if (-not ($log -ccontains "Repository 6 of the installation couldn't be read: <repository>'s dev-workflows.json gives watcher period, where it takes schedules and minutesBudget.")) { "the file it couldn't read wasn't named by its number and what was wrong: $($log -join ' | ')" }
        if ($named.Count -gt 0) { "the log named a repository: $($named -join ' | ')" }
        if ($masks.Count -ne 14) { "$($masks.Count) names were masked, where the installation reaches 7 repositories" }
        if ($read -contains 'sample-org/Archived.App' -or $read -contains 'other-org/Elsewhere.App') { "the watcher read an archived repository or another owner's: $($read -join ', ')" }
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

        $neverStarted = New-RunFinding -Repository $repository -Run $runs[4] -LastSuccess $null
        if ($neverStarted.Text -notmatch 'never started') { 'a run that never started wasn''t told so' }
    }

    'a failure''s incident is keyed by the last success before it: later failures share the key, and a failure after a success starts a new one' = {
        $history = [System.Collections.Generic.List[object]]::new()
        $keyNow = {
            $failed = @(Find-FailedRun -Runs @($history)) | Select-Object -First 1
            if ($failed) { (New-RunFinding -Repository $repository -Run $failed -LastSuccess (Find-LastSuccess -Runs @($history) -Failed $failed)).Key }
        }

        $history.Add((New-Run -Id 10 -Conclusion 'failure' -HoursAgo 12))
        $never = & $keyNow
        $history.Add((New-Run -Id 11 -Conclusion 'success' -HoursAgo 10))
        $history.Add((New-Run -Id 12 -Path '.github/workflows/other.yml' -Conclusion 'success' -HoursAgo 9))
        $history.Add((New-Run -Id 13 -Conclusion 'failure' -HoursAgo 8))
        $first = & $keyNow
        $history.Add((New-Run -Id 14 -Conclusion 'failure' -HoursAgo 6))
        $later = & $keyNow
        $history.Add((New-Run -Id 15 -Conclusion 'success' -HoursAgo 4))
        $ended = & $keyNow
        $history.Add((New-Run -Id 16 -Conclusion 'failure' -HoursAgo 2))
        $next = & $keyNow

        if ($never -cne 'run|sample-org/hidden.app|.github/workflows/ci.yml|dev|no-prior-success') { "a workflow that never passed was keyed $never" }
        if ($first -cne 'run|sample-org/hidden.app|.github/workflows/ci.yml|dev|11') { "a failure was keyed $first, where its repository, workflow, branch and last success were due" }
        if ($later -cne $first) { "a later failure was keyed $later, apart from the $first it shares" }
        if ($null -ne $ended) { "a success left the incident $ended" }
        if ($next -cne 'run|sample-org/hidden.app|.github/workflows/ci.yml|dev|15') { "a failure after a success was keyed $next" }

        $token = ConvertTo-IncidentToken -Key $first
        if ($token -cnotmatch '^ci-watch-[0-9a-f]{32}$' -or $token -cne (ConvertTo-IncidentToken -Key $first) -or $token -ceq (ConvertTo-IncidentToken -Key $next)) { "the incident's token was $token" }
        if ((New-RunFinding -Repository $repository -Run $history[6] -LastSuccess $history[5]).Text -cnotmatch "Incident ``$([regex]::Escape((Get-RunToken -Since 15)))``\.$") { 'the report didn''t write the incident''s token' }
    }

    'a scheduled workflow is overdue past its period and a day, keyed by its latest scheduled run, which the next one ends' = {
        $period = [timespan]::FromHours(6)

        if (Test-ScheduleOverdue -Period $period -LatestStartedAt $now.AddHours(-29) -Now $now) { 'a run within its period and a day was overdue' }
        if (-not (Test-ScheduleOverdue -Period $period -LatestStartedAt $now.AddHours(-31) -Now $now)) { 'a run past its period and a day wasn''t overdue' }
        if (-not (Test-ScheduleOverdue -Period $period -LatestStartedAt $null -Now $now)) { 'a workflow with no scheduled run wasn''t overdue' }

        $never = New-OverdueFinding -Repository $repository -Workflow 'ci.yml' -Period $period -LatestRun $null
        $lapsed = New-OverdueFinding -Repository $repository -Workflow 'ci.yml' -Period $period -LatestRun (New-Run -Id 9 -Branch 'main' -Conclusion 'success' -HoursAgo 40)
        $lapsedAgain = New-OverdueFinding -Repository $repository -Workflow 'ci.yml' -Period $period -LatestRun (New-Run -Id 21 -Branch 'main' -Conclusion 'success' -HoursAgo 31)

        if ($never.Key -cne 'overdue|sample-org/hidden.app|ci.yml|none' -or $lapsed.Key -cne 'overdue|sample-org/hidden.app|ci.yml|9') { "an overdue workflow was keyed $($never.Key) and $($lapsed.Key)" }
        if ($lapsedAgain.Token -ceq $lapsed.Token) { 'a schedule that lapsed again after its next run kept the incident it ended' }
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
        $entries = @(@{ repository = $repository; minutesBudget = 15 })
        $earlierToday = $now.AddHours(-1).ToString('o')
        $budgetToken = ConvertTo-IncidentToken -Key "budget|sample-org/hidden.app|$($now.ToString('yyyy-MM'))"

        # A repository whose one run today, 7, took a macOS job of a minute and a half, and whose jobs list 100 jobs
        # that never ran before it.
        $useRepository = {
            New-FakeGitHub
            $started = $now.AddHours(-2)
            $global:Fake.Runs = @(New-Run -Id 7 -Conclusion 'success' -HoursAgo 2)
            $global:Fake.Jobs['7'] = @(1..100 | ForEach-Object { New-Job -Name "skipped-$_" -Conclusion 'skipped' }) +
                @([pscustomobject]@{ name = 'build'; conclusion = 'success'; started_at = $started.ToString('o'); completed_at = $started.AddSeconds(90).ToString('o'); labels = @('macos-15') })
        }

        & $useRepository
        $later = Invoke-Watcher -Entries $entries -Arguments @{ PreviousRunAt = $earlierToday }
        & $useRepository
        $asked = Invoke-Watcher -Entries $entries -Arguments @{ PreviousRunAt = $earlierToday; CheckBudgets = $true }
        & $useRepository
        $first = Invoke-Watcher -Entries $entries -Arguments @{ PreviousRunAt = $now.AddDays(-1).ToString('o') }
        & $useRepository
        $global:Fake.Reported = @([pscustomobject]@{ Token = $budgetToken; State = 'closed'; Place = 'body'; Number = 3 })
        $again = Invoke-Watcher -Entries $entries -Arguments @{ CheckBudgets = $true }

        $counted = { param($Result) @($Result.Calls | Where-Object { $_.Path -like '*/jobs' }).Count }
        if ((& $counted $later) -ne 0) { "a later run of the day counted the month's minutes: $($later.Log -join ' | ')" }
        if ((& $counted $asked) -eq 0) { "a run asked to count the month's minutes didn't: $($asked.Log -join ' | ')" }

        $filed = @(Get-Filed $first)
        if ($filed.Count -ne 1) { "$($filed.Count) issues were filed, where a month past its budget was due: $($first.Log -join ' | ')" }
        elseif (-not $filed[0].Body.Contains($budgetToken) -or $filed[0].Body -notmatch 'used 20 minutes') { "the issue didn't report 20 minutes past the budget, with the month's token: $($filed[0].Body)" }
        if (@(Get-Filed $again).Count -ne 0) { 'a month reported already was reported again' }
        if (@($first.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the log named the repository' }
    }

    'the watcher reads its window of 72 hours, through every page of runs' = {
        New-FakeGitHub
        $global:Fake.Runs = @(1..150 | ForEach-Object { New-Run -Id (100 + $_) -Path '.github/workflows/other.yml' -WorkflowId 12 -Conclusion 'success' -HoursAgo (0.1 * $_) }) +
            @(New-Run -Id 50 -Conclusion 'success' -HoursAgo 71) + @(New-Run -Id 51 -Conclusion 'failure' -HoursAgo 70) +
            @(New-Run -Id 60 -Branch 'main' -Conclusion 'failure' -HoursAgo 74)
        $result = Invoke-Watcher

        $listed = @($result.Calls | Where-Object { $_.Path -eq "repos/$repository/actions/runs" })
        $expected = '{0}..{1}' -f $now.AddHours(-72).ToString('yyyy-MM-ddTHH:mm:ssZ'), $now.ToString('yyyy-MM-ddTHH:mm:ssZ')
        $filed = @(Get-Filed $result)

        if (@($listed | Where-Object { $_.Query['created'] -cne $expected }).Count -gt 0) { "the runs were read as created $($listed[0].Query['created']), where $expected was due" }
        if ($filed.Count -ne 1) { "$($filed.Count) issues were filed: $($result.Log -join ' | ')" }
        elseif (-not $filed[0].Body.Contains((Get-RunToken -Since 50))) { "the failure on the runs' second page wasn't reported: $($filed[0].Body)" }
        elseif ($filed[0].Body.Contains('runs/60')) { 'a failure before the window was reported' }
    }

    'the watcher reads a window GitHub lists more than a thousand runs in as halves' = {
        New-FakeGitHub
        $global:Fake.Runs = @(1..1200 | ForEach-Object { New-Run -Id (1000 + $_) -Path '.github/workflows/other.yml' -WorkflowId 12 -Conclusion 'success' -HoursAgo (0.05 * $_) }) +
            @(New-Run -Id 70 -Conclusion 'success' -HoursAgo 62) + @(New-Run -Id 71 -Conclusion 'failure' -HoursAgo 61)
        $result = Invoke-Watcher
        $filed = @(Get-Filed $result)

        if ($filed.Count -ne 1 -or -not $filed[0].Body.Contains((Get-RunToken -Since 70))) { "a failure past GitHub's thousand runs wasn't reported: $($result.Log -join ' | ')" }
    }

    'a failure that started before the window is keyed by the last success GitHub lists before it' = {
        New-FakeGitHub
        $global:Fake.Earlier = @(New-Run -Id 30 -Conclusion 'success' -HoursAgo 200) + @(New-Run -Id 31 -Conclusion 'failure' -HoursAgo 100) + @(New-Run -Id 32 -Branch 'main' -Conclusion 'success' -HoursAgo 90)
        $global:Fake.Runs = @(New-Run -Id 33 -Conclusion 'failure' -HoursAgo 5) + @(New-Run -Id 34 -Branch 'feature' -Conclusion 'failure' -HoursAgo 4)
        $result = Invoke-Watcher
        $filed = @(Get-Filed $result)
        $asked = @($result.Calls | Where-Object { $_.Path -eq "repos/$repository/actions/workflows/11/runs" -and $_.Query['branch'] -ceq 'dev' })

        if ($asked.Count -ne 1 -or $asked[0].Query['status'] -cne 'success' -or $asked[0].Query['created'] -cne "<$($now.AddHours(-5).ToString('yyyy-MM-ddTHH:mm:ssZ'))") {
            "the last success wasn't asked for before the failure, on its workflow and branch: $(($asked | ForEach-Object { $_.Query | ConvertTo-Json -Compress }) -join ' | ')"
        }

        if ($filed.Count -ne 1) { "$($filed.Count) issues were filed: $($result.Log -join ' | ')" }
        else {
            if (-not $filed[0].Body.Contains((Get-RunToken -Since 30))) { "the failure wasn't keyed by the success before the window: $($filed[0].Body)" }
            if (-not $filed[0].Body.Contains('runs/30)')) { 'the report didn''t link the last success' }
            if (-not $filed[0].Body.Contains((Get-RunToken -Branch 'feature' -Since 'no-prior-success'))) { "a branch that never passed wasn't keyed no-prior-success: $($filed[0].Body)" }
        }
    }

    'an incident is reported once: the issue search finds it in a closed issue''s comment past the window, and a recovery and a new failure are reported again' = {
        $longToken = Get-RunToken -Since 30

        New-FakeGitHub
        $global:Fake.Earlier = @(New-Run -Id 30 -Conclusion 'success' -HoursAgo 200) + @(New-Run -Id 31 -Conclusion 'failure' -HoursAgo 100)
        $global:Fake.Runs = @(New-Run -Id 35 -Conclusion 'failure' -HoursAgo 5)
        $global:Fake.Reported = @([pscustomobject]@{ Token = $longToken; State = 'closed'; Place = 'comments'; Number = 2 })
        $lasting = Invoke-Watcher

        New-FakeGitHub
        $global:Fake.Earlier = @(New-Run -Id 30 -Conclusion 'success' -HoursAgo 200) + @(New-Run -Id 31 -Conclusion 'failure' -HoursAgo 100)
        $global:Fake.Runs = @(New-Run -Id 36 -Conclusion 'success' -HoursAgo 3) + @(New-Run -Id 37 -Conclusion 'failure' -HoursAgo 1)
        $global:Fake.Reported = @([pscustomobject]@{ Token = $longToken; State = 'closed'; Place = 'comments'; Number = 2 })
        $recurred = Invoke-Watcher

        $searches = @($lasting.Calls | Where-Object { $_.Path -eq 'search/issues' })
        if ($searches.Count -ne 1 -or $searches[0].Query['q'] -cne "repo:$repository is:issue `"$longToken`"") { "the issues weren't searched for the incident's token alone: $(($searches | ForEach-Object { $_.Query['q'] }) -join ' | ')" }
        if (@(Get-Filed $lasting).Count -ne 0) { "an incident a closed issue reports was reported again: $($lasting.Log -join ' | ')" }

        $filed = @(Get-Filed $recurred)
        if ($filed.Count -ne 1 -or -not $filed[0].Body.Contains((Get-RunToken -Since 36))) { "a failure after a recovery wasn't reported once: $($recurred.Log -join ' | ')" }
    }

    'a nightly run''s failure is reported with the jobs that failed, read through every page' = {
        New-FakeGitHub
        $nightly = New-Run -Id 40 -Path '.github/workflows/nightly.yml' -Name 'Nightly' -WorkflowId 13 -Branch 'main' -Event 'schedule' -Conclusion 'failure' -HoursAgo 9
        $global:Fake.Runs = @(New-Run -Id 39 -Path '.github/workflows/nightly.yml' -Name 'Nightly' -WorkflowId 13 -Branch 'main' -Event 'schedule' -Conclusion 'success' -HoursAgo 33) + @($nightly)
        $global:Fake.Scheduled['nightly.yml'] = @($nightly)
        $global:Fake.Jobs['40'] = @(1..100 | ForEach-Object { New-Job -Name "check-$_" -Conclusion 'success' }) + @(New-Job -Name 'tests' -Conclusion 'failure') + @(New-Job -Name 'docs' -Conclusion 'timed_out') + @(New-Job -Name 'pack' -Conclusion 'skipped')
        $result = Invoke-Watcher -Entries @(@{ repository = $repository; schedules = @(@{ workflow = 'nightly.yml'; period = '1d' }) })
        $filed = @(Get-Filed $result)

        if ($filed.Count -ne 1) { "$($filed.Count) issues were filed: $($result.Log -join ' | ')" }
        elseif (-not $filed[0].Body.Contains('Nightly on `main`') -or -not $filed[0].Body.Contains('The jobs that failed: `tests`, `docs`.')) { "the nightly run's failure wasn't reported with its failed jobs: $($filed[0].Body)" }
        elseif (-not $filed[0].Body.Contains((Get-RunToken -Path '.github/workflows/nightly.yml' -Branch 'main' -Since 39))) { "the nightly run's failure wasn't keyed by its last success: $($filed[0].Body)" }
    }

    'a report goes into the open ci-watch issue, found through every page, and a new issue takes the label, made where it''s missing' = {
        $pullRequests = @(1..100 | ForEach-Object { [pscustomobject]@{ number = 100 + $_; state = 'open'; pull_request = @{ url = 'x' } } })

        New-FakeGitHub
        $global:Fake.Runs = @(New-Run -Id 51 -Conclusion 'failure' -HoursAgo 2)
        $global:Fake.OpenIssues = $pullRequests + @([pscustomobject]@{ number = 7; state = 'open' })
        $commented = Invoke-Watcher

        New-FakeGitHub
        $global:Fake.Runs = @(New-Run -Id 51 -Conclusion 'failure' -HoursAgo 2)
        $labeled = Invoke-Watcher

        New-FakeGitHub
        $global:Fake.Runs = @(New-Run -Id 51 -Conclusion 'failure' -HoursAgo 2)
        $global:Fake.Labels = @()
        $unlabeled = Invoke-Watcher

        $filed = @(Get-Filed $commented)
        if ($filed.Count -ne 1 -or $filed[0].Path -cne "repos/$repository/issues/7/comments") { "the report didn't go into the open issue on the issues' second page: $(($filed | ForEach-Object Path) -join ', ')" }

        $opened = @(Get-Filed $labeled)
        $labelsMade = { param($Result) @($Result.Calls | Where-Object { $_.Method -eq 'POST' -and $_.Path -eq "repos/$repository/labels" }).Count }
        if ($opened.Count -ne 1 -or $opened[0].Path -cne "repos/$repository/issues" -or ($opened[0].Body | ConvertFrom-Json).labels -cne 'ci-watch') { 'a new issue wasn''t opened with the label' }
        if ((& $labelsMade $labeled) -ne 0) { 'the label was made where the repository holds it' }
        if ((& $labelsMade $unlabeled) -ne 1) { 'the label wasn''t made where the repository lacks it' }    }

    'the watcher reports in its owner''s watched repositories alone, with its token, and its log names no repository' = {
        New-FakeGitHub
        $global:Fake.Runs = @(New-Run -Id 3 -Branch 'main' -Conclusion 'failure' -HoursAgo 2)
        $global:Fake.Scheduled['ci.yml'] = @(New-Run -Id 9 -Branch 'main' -Conclusion 'success' -HoursAgo 40)
        $result = Invoke-Watcher -Entries @(
            @{ repository = $repository; schedules = @(@{ workflow = 'ci.yml'; period = '6h' }) }
            @{ repository = 'other-org/Elsewhere.App'; schedules = @(@{ workflow = 'ci.yml'; period = '6h' }) }
        )

        $named = @($result.Log | Where-Object { $_ -match 'Hidden|Elsewhere' -and -not $_.StartsWith('::add-mask::') })
        $masked = @($result.Log | Where-Object { $_ -ceq '::add-mask::other-org/Elsewhere.App' })
        $filed = @(Get-Filed $result)
        $elsewhere = @($result.Calls | Where-Object { $_.Path -match 'other-org' -or "$($_.Query['q'])" -match 'other-org' })
        $tokens = @($result.Calls | ForEach-Object Token | Sort-Object -Unique)

        if ($named.Count -gt 0) { "the log named a repository: $($named -join ' | ')" }
        if ($masked.Count -ne 1) { 'another owner''s repository wasn''t masked' }
        if ($elsewhere.Count -gt 0) { "the watcher read another owner's repository: $($elsewhere.Path -join ', ')" }
        if (($tokens -join ',') -cne 'a-token') { "the watcher called GitHub with the tokens '$($tokens -join ',')'" }
        if ($filed.Count -ne 1) { "$($filed.Count) issues were filed in the watched repository" }
        elseif (-not $filed[0].Body.Contains((Get-RunToken -Branch 'main' -Since 'no-prior-success')) -or -not $filed[0].Body.Contains((ConvertTo-IncidentToken -Key 'overdue|sample-org/hidden.app|ci.yml|9'))) {
            "the issue didn't report the failed run and the overdue schedule: $($filed[0].Body)"
        }
        if (-not ($result.Log -match '^Watched 1 repository: 2 new findings, reported in 1 repository\.$')) { "the summary wasn't the counts: $($result.Log -join ' | ')" }
    }

    'a repository the watcher can''t read fails its run, named by its entry''s number and what GitHub refused' = {
        New-FakeGitHub
        $global:Fake.Refuse = '/actions/runs$'
        $result = Invoke-Watcher -Entries @(@{ repository = 'sample-org/First.App' }, @{ repository = $repository })
        $named = @($result.Log | Where-Object { $_ -match 'Hidden|First' -and -not $_.StartsWith('::add-mask::') })

        if ($result.Code -ne 1) { "the watcher's run ended with $($result.Code)" }
        if (-not ($result.Log -ccontains 'Repository 2 of the installation couldn''t be read: GitHub refused the watcher''s GET repos/<repository>/actions/runs, with 500, and gh exited with 1.')) { "the refusal didn't name the repository's number and the call: $($result.Log -join ' | ')" }
        if ($named.Count -gt 0) { "the log named a repository: $($named -join ' | ')" }
    }

    'the watcher without a token reads nothing, and its refusal names no repository' = {
        New-FakeGitHub
        $refusal = try { $null = Invoke-Watcher -Token ''; $null } catch { $_.Exception.Message }

        if (-not $refusal) { 'the watcher ran without a token' }
        elseif ($refusal -match 'Hidden') { "the refusal named the repository: $refusal" }
        if ($global:Fake.Calls.Count -gt 0) { "the watcher called GitHub $($global:Fake.Calls.Count) times without a token" }
    }
}

try {
    foreach ($name in $cases.Keys) {
        # A case that throws reports what it threw, and the cases after it still run.
        $problems = @(try { & $cases[$name] } catch { "it threw: $($_.Exception.Message)" })
        Write-Host ('  {0} {1}' -f $(if ($problems.Count -eq 0) { 'ok  ' } else { 'FAIL' }), $name)

        foreach ($problem in $problems) {
            Write-Host "        $problem"
            "$name`: $problem"
        }
    }
}
finally {
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Variable -Name Fake -Scope Global -ErrorAction SilentlyContinue
}
