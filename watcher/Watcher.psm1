# The functions the CI watcher runs on: what it watches, the runs that need a look, the issue that reports them in the
# watched repository, and the counts its public log shows.

Set-StrictMode -Version Latest

$failedConclusions = 'failure', 'startup_failure', 'timed_out'
$keyPattern = '<!-- ci-watch: (\S+) -->'

# The repositories the watcher reads, one a line as owner/name, each followed by its scheduled workflows as file=period,
# the period in minutes, hours or days, as ci.yml=6h, and by its monthly budget of CI minutes, as minutes=3000; a blank
# line or one starting # is skipped. A line it can't read is refused by its number alone, so the refusal never names a
# repository.
function Read-WatchList {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $number = 0

    foreach ($line in $Text -split '\r?\n') {
        $number++
        $words = @($line.Trim() -split '\s+' | Where-Object { $_ })

        if ($words.Count -eq 0 -or $words[0].StartsWith('#')) {
            continue
        }

        if ($words[0] -notmatch '^([\w.-]+)/([\w.-]+)$') {
            throw "Line $number of the watch list doesn't start with a repository as owner/name."
        }

        $owner = $Matches[1]
        $name = $Matches[2]
        $budget = $null
        $schedules = foreach ($word in $words | Select-Object -Skip 1) {
            if ($word -match '^minutes=([1-9]\d*)$') {
                if ($null -ne $budget) {
                    throw "Line $number of the watch list gives two budgets."
                }

                $budget = [int] $Matches[1]
                continue
            }

            if ($word -notmatch '^([\w.-]+\.ya?ml)=([1-9]\d*)([mhd])$') {
                throw "Line $number of the watch list names a schedule that isn't file=period, as ci.yml=6h, or a budget that isn't minutes=count."
            }

            $count = [int] $Matches[2]
            $period = switch -CaseSensitive ($Matches[3]) {
                'm' { [timespan]::FromMinutes($count) }
                'h' { [timespan]::FromHours($count) }
                'd' { [timespan]::FromDays($count) }
            }

            [pscustomobject]@{ Workflow = $Matches[1]; Period = $period }
        }

        [pscustomobject]@{ Repository = $words[0]; Owner = $owner; Name = $name; Schedules = @($schedules); MinutesBudget = $budget }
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

# A run that needs a look, as the issue tells it, keyed by the run so it's reported once.
function New-RunFinding {
    param([Parameter(Mandatory)] [object] $Run)

    $what = switch ($Run.conclusion) {
        'startup_failure' { 'never started' }
        'timed_out' { 'timed out' }
        default { 'failed' }
    }
    $name = if ($Run.name) { $Run.name } else { 'A workflow GitHub couldn''t start' }
    $at = ([datetimeoffset] $Run.created_at).UtcDateTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)

    [pscustomobject]@{
        Key  = "run:$($Run.id)"
        Text = "- [$name on ``$($Run.head_branch)``]($($Run.html_url)) $what, in a run started $at UTC by $($Run.event)."
    }
}

# A scheduled workflow that's overdue, as the issue tells it, keyed by its latest scheduled run so each lapse is
# reported once.
function New-OverdueFinding {
    param([Parameter(Mandatory)] [string] $Workflow, [Parameter(Mandatory)] [timespan] $Period, [AllowNull()] [object] $LatestRun)

    if ($null -eq $LatestRun) {
        return [pscustomobject]@{ Key = "overdue:$($Workflow):none"; Text = "- ``$Workflow`` has never run on its schedule." }
    }

    $at = ([datetimeoffset] $LatestRun.created_at).UtcDateTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
    [pscustomobject]@{
        Key  = "overdue:$($Workflow):$($LatestRun.id)"
        Text = "- ``$Workflow`` runs every $([math]::Round($Period.TotalHours, 2)) hours, and its [latest scheduled run]($($LatestRun.html_url)) started $at UTC."
    }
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

# A month whose CI minutes passed the repository's budget, as the issue tells it, keyed by the month so it's reported
# once.
function New-BudgetFinding {
    param([Parameter(Mandatory)] [datetimeoffset] $Month, [Parameter(Mandatory)] [int] $Minutes, [Parameter(Mandatory)] [int] $Budget)

    $name = $Month.UtcDateTime.ToString('MMMM yyyy', [cultureinfo]::InvariantCulture)
    [pscustomobject]@{
        Key  = "budget:$($Month.UtcDateTime.ToString('yyyy-MM', [cultureinfo]::InvariantCulture))"
        Text = "- CI used $Minutes minutes in $name, past its budget of $Budget, a Windows minute counted as two and a macOS minute as ten."
    }
}

# The text of an issue or a comment that reports findings, each with its key hidden beside it.
function Format-WatchReport {
    param([Parameter(Mandatory)] [object[]] $Findings)

    $lines = @('The CI watcher found what needs a look:', '')

    foreach ($finding in $Findings) {
        $lines += "$($finding.Text) <!-- ci-watch: $($finding.Key) -->"
    }

    $lines -join "`n"
}

# The keys of the findings reported already, in the texts of the watcher's issues and their comments.
function Get-ReportedKey {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Text)

    foreach ($text in $Text) {
        foreach ($match in [regex]::Matches($text, $keyPattern)) {
            $match.Groups[1].Value
        }
    }
}

# The line the watcher's public log shows: counts alone, never a repository.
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

# A GitHub API call with the token in GH_TOKEN, answering the response read from JSON. A refused call throws words of
# its own, never GitHub's or the path's, which can name the repository.
function Invoke-WatchApi {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [string] $Method = 'GET',
        [hashtable] $Query = @{},
        [object] $Body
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
        throw 'GitHub refused a call the watcher made.'
    }

    $text = ($output | Where-Object { $_ -is [string] }) -join "`n"

    if ($text) {
        $text | ConvertFrom-Json
    }
}

Export-ModuleMember -Function Read-WatchList, Find-FailedRun, Test-ScheduleOverdue, Test-FirstRunOfDay, New-RunFinding,
    New-OverdueFinding, Get-BillableMinute, New-BudgetFinding, Format-WatchReport, Get-ReportedKey, Format-WatchSummary,
    Invoke-WatchApi
