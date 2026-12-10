# The functions the CI watcher runs on: what it watches, the incidents it finds, the keys that report each once, the
# issue that reports them in the watched repository, and the counts its log shows.

Set-StrictMode -Version Latest

$failedConclusions = 'failure', 'startup_failure', 'timed_out'
$entryProperties = 'repository', 'schedules', 'minutesBudget'
$scheduleProperties = 'workflow', 'period'

# The repositories the watcher reads, from the watch list's JSON file: an object whose repositories list each as
# owner/name, with its scheduled workflows, each a workflow file and its period in minutes, hours or days, as
# {"workflow": "ci.yml", "period": "6h"}, and its monthly budget of CI minutes as minutesBudget. A file it can't read is
# refused by its path, and an entry by its number alone, so the refusal never names a repository.
function Read-WatchList {
    param([Parameter(Mandatory)] [string] $Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "The watch list $Path doesn't exist."
    }

    try {
        $list = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "The watch list $Path isn't JSON."
    }

    if ($list -isnot [System.Collections.IDictionary] -or @($list.Keys | Where-Object { $_ -cne 'repositories' }).Count -gt 0 -or $list['repositories'] -isnot [System.Collections.IList]) {
        throw "The watch list $Path isn't an object holding the list repositories alone."
    }

    $number = 0
    $read = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($entry in $list['repositories']) {
        $number++

        if ($entry -isnot [System.Collections.IDictionary]) {
            throw "Entry $number of the watch list isn't an object."
        }

        $unknown = @($entry.Keys | Where-Object { $_ -cnotin $entryProperties })

        if ($unknown.Count -gt 0) {
            throw "Entry $number of the watch list holds $($unknown -join ', '), where it takes repository, schedules and minutesBudget."
        }

        if ($entry['repository'] -isnot [string] -or $entry['repository'] -notmatch '^([\w.-]+)/([\w.-]+)$') {
            throw "Entry $number of the watch list doesn't name its repository as owner/name."
        }

        $owner = $Matches[1]
        $name = $Matches[2]

        if (-not $read.Add($entry['repository'])) {
            throw "Entry $number of the watch list names a repository an earlier entry names."
        }

        $budget = $null

        if ($entry.Contains('minutesBudget')) {
            if (($entry['minutesBudget'] -isnot [long] -and $entry['minutesBudget'] -isnot [int]) -or $entry['minutesBudget'] -lt 1) {
                throw "Entry $number of the watch list gives a minutesBudget that isn't a count of minutes."
            }

            $budget = [int] $entry['minutesBudget']
        }

        $listed = @()

        if ($entry.Contains('schedules')) {
            if ($entry['schedules'] -isnot [System.Collections.IList]) {
                throw "Entry $number of the watch list gives schedules that aren't a list."
            }

            $listed = $entry['schedules']
        }

        $schedules = foreach ($schedule in $listed) {
            if ($schedule -isnot [System.Collections.IDictionary] -or @($schedule.Keys | Where-Object { $_ -cnotin $scheduleProperties }).Count -gt 0 -or
                $schedule['workflow'] -isnot [string] -or $schedule['workflow'] -notmatch '^[\w.-]+\.ya?ml$' -or
                $schedule['period'] -isnot [string] -or $schedule['period'] -notmatch '^([1-9]\d*)([mhd])$') {
                throw "Entry $number of the watch list names a schedule that isn't a workflow file and its period, as {`"workflow`": `"ci.yml`", `"period`": `"6h`"}."
            }

            $count = [int] $Matches[1]
            $period = switch -CaseSensitive ($Matches[2]) {
                'm' { [timespan]::FromMinutes($count) }
                'h' { [timespan]::FromHours($count) }
                'd' { [timespan]::FromDays($count) }
            }

            [pscustomobject]@{ Workflow = $schedule['workflow']; Period = $period }
        }

        [pscustomobject]@{ Number = $number; Repository = $entry['repository']; Owner = $owner; Name = $name; Schedules = @($schedules); MinutesBudget = $budget }
    }
}

# The runs that need a look: of each workflow on each branch, the latest run that finished, where it failed, timed out
# or never started. A later run of the same workflow on the same branch that passed answers an earlier failure, and a
# cancelled run, which a newer one supersedes, answers nothing.
function Find-FailedRun {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Runs)

    $Runs |
        Where-Object { $_.status -eq 'completed' -and $_.conclusion -notin 'cancelled', 'skipped' } |
        Group-Object -Property { "$($_.path)|$($_.head_branch)" } |
        ForEach-Object { $_.Group | Sort-Object -Property { [datetimeoffset] $_.created_at } -Descending | Select-Object -First 1 } |
        Where-Object { $_.conclusion -in $failedConclusions }
}

# The last run of a failed run's workflow on its branch that passed and started before it, among the runs given, or
# nothing where they hold none.
function Find-LastSuccess {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Runs, [Parameter(Mandatory)] [object] $Failed)

    $Runs |
        Where-Object { $_.path -ceq $Failed.path -and $_.head_branch -ceq $Failed.head_branch -and $_.status -eq 'completed' -and $_.conclusion -eq 'success' -and
            ([datetimeoffset] $_.created_at) -lt ([datetimeoffset] $Failed.created_at) } |
        Sort-Object -Property { [datetimeoffset] $_.created_at } -Descending |
        Select-Object -First 1
}

# The token an incident's key is written as, which GitHub's issue search finds as one word: ci-watch- and the first 32
# hexadecimal digits of the key's SHA-256 hash.
function ConvertTo-IncidentToken {
    param([Parameter(Mandatory)] [string] $Key)

    $hash = [System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Key))
    'ci-watch-' + [System.Convert]::ToHexString($hash).Substring(0, 32).ToLowerInvariant()
}

# A finding as the watcher reports it: its key, the token the key is written as, and the line that tells it.
function New-Finding {
    param([Parameter(Mandatory)] [string] $Key, [Parameter(Mandatory)] [string] $Text)

    $token = ConvertTo-IncidentToken -Key $Key
    [pscustomobject]@{ Key = $Key; Token = $token; Text = "$Text Incident ``$token``." }
}

# A time as the watcher's reports write it, in UTC.
function Format-WatchTime {
    param([Parameter(Mandatory)] [object] $Time)

    ([datetimeoffset] $Time).UtcDateTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture) + ' UTC'
}

# A failed run's incident, keyed by the repository, the workflow, the branch, and the last run of the workflow on the
# branch that passed before it, or no-prior-success, so every failure until the next success shares the key. The jobs
# that failed are named where they're given.
function New-RunFinding {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [object] $Run,
        [AllowNull()] [object] $LastSuccess,
        [string[]] $FailedJob = @()
    )

    $what = switch ($Run.conclusion) {
        'startup_failure' { 'never started' }
        'timed_out' { 'timed out' }
        default { 'failed' }
    }
    $name = if ($Run.name) { $Run.name } else { 'A workflow GitHub couldn''t start' }
    $since = if ($null -eq $LastSuccess) { 'no-prior-success' } else { "$($LastSuccess.id)" }
    $text = "- [$name on ``$($Run.head_branch)``]($($Run.html_url)) $what, in a run started $(Format-WatchTime $Run.created_at) by $($Run.event)."

    if ($FailedJob.Count -gt 0) {
        $jobs = ($FailedJob | ForEach-Object { '`' + $_ + '`' }) -join ', '
        $text += " The jobs that failed: $jobs."
    }

    $text += if ($null -eq $LastSuccess) {
        " It hasn't passed on ``$($Run.head_branch)`` before."
    }
    else {
        " It last passed in [a run started $(Format-WatchTime $LastSuccess.created_at)]($($LastSuccess.html_url))."
    }

    New-Finding -Key "run|$($Repository.ToLowerInvariant())|$($Run.path)|$($Run.head_branch)|$since" -Text $text
}

# Whether a scheduled workflow is overdue: its latest scheduled run started more than its period and a day ago, or it
# has never run on its schedule.
function Test-ScheduleOverdue {
    param(
        [Parameter(Mandatory)] [timespan] $Period,
        [AllowNull()] [object] $LatestStartedAt,
        [Parameter(Mandatory)] [datetimeoffset] $Now
    )

    $null -eq $LatestStartedAt -or ([datetimeoffset] $LatestStartedAt) -lt $Now.Subtract($Period).AddDays(-1)
}

# Whether the watcher's run at Now is the first of its UTC day: the watcher's previous run that passed started on an
# earlier day, or none has passed, which an empty PreviousRunAt gives.
function Test-FirstRunOfDay {
    param(
        [AllowEmptyString()] [string] $PreviousRunAt,
        [Parameter(Mandatory)] [datetimeoffset] $Now
    )

    if (-not $PreviousRunAt) {
        return $true
    }

    $previous = [datetimeoffset]::MinValue

    if (-not [datetimeoffset]::TryParse($PreviousRunAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref] $previous)) {
        throw "The watcher's previous run started at '$PreviousRunAt', which isn't a time it can read."
    }

    $previous.UtcDateTime.Date -lt $Now.UtcDateTime.Date
}

# An overdue schedule's incident, keyed by the repository, the workflow and its latest scheduled run, or none where it
# never ran on its schedule, so the next scheduled run ends it.
function New-OverdueFinding {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Workflow,
        [Parameter(Mandatory)] [timespan] $Period,
        [AllowNull()] [object] $LatestRun
    )

    $key = "overdue|$($Repository.ToLowerInvariant())|$Workflow"

    if ($null -eq $LatestRun) {
        return New-Finding -Key "$key|none" -Text "- ``$Workflow`` has never run on its schedule."
    }

    New-Finding -Key "$key|$($LatestRun.id)" -Text "- ``$Workflow`` runs every $([math]::Round($Period.TotalHours, 2)) hours, and its [latest scheduled run]($($LatestRun.html_url)) started $(Format-WatchTime $LatestRun.created_at)."
}

# The CI minutes a run's jobs count against a budget: each job's time, rounded up to the minute, at the rate of the
# runner it ran on, a Linux minute as one, a Windows minute as two and a macOS minute as ten, as GitHub's standard
# runners are billed. A self-hosted runner's job counts nothing, and so does a job that never ran.
function Get-BillableMinute {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Job)

    $minutes = 0

    foreach ($item in $Job) {
        if (-not $item.started_at -or -not $item.completed_at) {
            continue
        }

        $labels = @($item.labels) -join ' '
        $rate = if ($labels -match 'self-hosted') { 0 } elseif ($labels -match 'macos') { 10 } elseif ($labels -match 'windows') { 2 } else { 1 }
        $duration = ([datetimeoffset] $item.completed_at) - ([datetimeoffset] $item.started_at)
        $minutes += [math]::Ceiling([math]::Max(0.0, $duration.TotalMinutes)) * $rate
    }

    $minutes
}

# A month whose CI minutes passed the repository's budget, keyed by the repository and the month so it's reported once.
function New-BudgetFinding {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [datetimeoffset] $Month,
        [Parameter(Mandatory)] [int] $Minutes,
        [Parameter(Mandatory)] [int] $Budget
    )

    $name = $Month.UtcDateTime.ToString('MMMM yyyy', [cultureinfo]::InvariantCulture)
    New-Finding -Key "budget|$($Repository.ToLowerInvariant())|$($Month.UtcDateTime.ToString('yyyy-MM', [cultureinfo]::InvariantCulture))" -Text "- CI used $Minutes minutes in $name, past its budget of $Budget, a Windows minute counted as two and a macOS minute as ten."
}

# The text of an issue or a comment that reports findings, each with the token of its incident's key.
function Format-WatchReport {
    param([Parameter(Mandatory)] [object[]] $Findings)

    $lines = @('The CI watcher found what needs a look. It reports each incident once, by its key, so closing this issue acknowledges what it reports.', '')
    $lines += @($Findings | ForEach-Object { $_.Text })
    $lines -join "`n"
}

# The line the watcher's log shows: counts alone, never a repository.
function Format-WatchSummary {
    param([int] $RepositoryCount, [int] $FindingCount, [int] $IssueCount, [int] $UnreadCount)

    $summary = "Watched $RepositoryCount $(if ($RepositoryCount -eq 1) { 'repository' } else { 'repositories' }):" +
        " $FindingCount new $(if ($FindingCount -eq 1) { 'finding' } else { 'findings'})," +
        " reported in $IssueCount $(if ($IssueCount -eq 1) { 'repository' } else { 'repositories' })."

    if ($UnreadCount -gt 0) {
        $summary += " $UnreadCount $(if ($UnreadCount -eq 1) { 'repository' } else { 'repositories' }) couldn't be read."
    }

    $summary
}

# A GitHub API call with the token in GH_TOKEN, answering the response read from JSON, or nothing for a resource GitHub
# doesn't hold where AllowNotFound allows it. A refused call throws the method, the path with its repository left out,
# and GitHub's HTTP status, never GitHub's words, which can name the repository.
function Invoke-WatchApi {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [string] $Method = 'GET',
        [hashtable] $Query = @{},
        [object] $Body,
        [switch] $AllowNotFound
    )

    $arguments = @('api', '-X', $Method, $Path)

    foreach ($key in $Query.Keys) {
        $arguments += '-f', "$key=$($Query[$key])"
    }

    $output = if ($null -ne $Body) {
        $Body | ConvertTo-Json -Depth 8 -Compress | gh @arguments --input - 2>&1
    }
    else {
        gh @arguments 2>&1
    }

    if ($LASTEXITCODE -ne 0) {
        $status = if ((($output | ForEach-Object { "$_" }) -join "`n") -match 'HTTP (\d{3})') { $Matches[1] } else { 'no HTTP status' }

        if ($AllowNotFound -and $status -eq '404') {
            return $null
        }

        throw "GitHub refused the watcher's $Method $($Path -replace '^repos/[^/]+/[^/]+', 'repos/<repository>'), with $status."
    }

    $text = ($output | Where-Object { $_ -is [string] }) -join "`n"

    if ($text) {
        $text | ConvertFrom-Json
    }
}

# Every item a listing of GitHub's API holds, read a hundred to a page until a page comes back short: the items of the
# response's property named, or the response itself where it's a list.
function Read-WatchPage {
    param([Parameter(Mandatory)] [string] $Path, [hashtable] $Query = @{}, [string] $Property)

    $page = 1

    do {
        $response = Invoke-WatchApi -Path $Path -Query ($Query + @{ per_page = 100; page = $page })
        $items = @(if ($Property) { $response.$Property } else { $response })
        $items
        $page++
    } while ($items.Count -eq 100)
}

# The runs a repository's runs list holds created from From to To, both whole seconds, paged. GitHub lists at most a
# thousand runs for one search, so a span holding more is read as two halves.
function Read-WindowRun {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [datetimeoffset] $From, [Parameter(Mandatory)] [datetimeoffset] $To)

    $created = '{0}..{1}' -f $From.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture), $To.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
    $first = Invoke-WatchApi -Path "repos/$Repository/actions/runs" -Query @{ created = $created; per_page = 100; page = 1 }

    if ($first.total_count -gt 1000) {
        $seconds = [math]::Floor(($To - $From).TotalSeconds / 2)

        if ($seconds -lt 1) {
            throw "GitHub lists more than a thousand runs created in one second, $created, which the watcher can't read whole."
        }

        Read-WindowRun -Repository $Repository -From $From -To $From.AddSeconds($seconds)
        Read-WindowRun -Repository $Repository -From $From.AddSeconds($seconds + 1) -To $To
        return
    }

    $runs = @($first.workflow_runs)
    $runs

    if ($runs.Count -eq 100) {
        $page = 2

        do {
            $runs = @((Invoke-WatchApi -Path "repos/$Repository/actions/runs" -Query @{ created = $created; per_page = 100; page = $page }).workflow_runs)
            $runs
            $page++
        } while ($runs.Count -eq 100)
    }
}

# The last run of a failed run's workflow on its branch that passed and started before it, read from GitHub, or
# nothing where none has.
function Read-LastSuccess {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [object] $Failed)

    $before = ([datetimeoffset] $Failed.created_at).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
    $runs = @((Invoke-WatchApi -Path "repos/$Repository/actions/workflows/$($Failed.workflow_id)/runs" -Query @{ branch = $Failed.head_branch; status = 'success'; created = "<$before"; per_page = 1 }).workflow_runs)
    $runs | Select-Object -First 1
}

# Whether an incident is reported already: GitHub's issue search finds its token in an issue of the repository, open or
# closed, whatever its age, in its body or a comment.
function Test-IncidentReported {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Token)

    $found = Invoke-WatchApi -Path 'search/issues' -Query @{ q = "repo:$Repository is:issue `"$Token`""; per_page = 1 }
    $found.total_count -gt 0
}

Export-ModuleMember -Function Read-WatchList, Find-FailedRun, Find-LastSuccess, ConvertTo-IncidentToken, New-RunFinding,
    Test-ScheduleOverdue, Test-FirstRunOfDay, New-OverdueFinding, Get-BillableMinute, New-BudgetFinding, Format-WatchReport,
    Format-WatchSummary, Invoke-WatchApi, Read-WatchPage, Read-WindowRun, Read-LastSuccess, Test-IncidentReported
