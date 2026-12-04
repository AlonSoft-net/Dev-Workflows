# The functions the CI watcher runs on: what it watches, the runs that need a look, the issue that reports them in the
# watched repository, and the counts its public log shows.

Set-StrictMode -Version Latest

$failedConclusions = 'failure', 'startup_failure', 'timed_out'
$keyPattern = '<!-- ci-watch: (\S+) -->'

# The repositories the watcher reads, one a line as owner/name, each followed by its scheduled workflows as file=period,
# the period in minutes, hours or days, as ci.yml=6h; a blank line or one starting # is skipped. A line it can't read
# is refused by its number alone, so the refusal never names a repository.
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
        $schedules = foreach ($word in $words | Select-Object -Skip 1) {
            if ($word -notmatch '^([\w.-]+\.ya?ml)=([1-9]\d*)([mhd])$') {
                throw "Line $number of the watch list names a schedule that isn't file=period, as ci.yml=6h."
            }

            $count = [int] $Matches[2]
            $period = switch -CaseSensitive ($Matches[3]) {
                'm' { [timespan]::FromMinutes($count) }
                'h' { [timespan]::FromHours($count) }
                'd' { [timespan]::FromDays($count) }
            }

            [pscustomobject]@{ Workflow = $Matches[1]; Period = $period }
        }

        [pscustomobject]@{ Repository = $words[0]; Owner = $owner; Name = $name; Schedules = @($schedules) }
    }
}

# The environment variable that holds the token for an owner's repositories: WATCH_TOKEN_ and the owner, upper-cased,
# every character but a letter or a digit as an underscore.
function Get-OwnerTokenName {
    param([Parameter(Mandatory)] [string] $Owner)

    'WATCH_TOKEN_' + ($Owner.ToUpperInvariant() -replace '[^A-Z0-9]', '_')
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

# Whether a scheduled workflow is overdue: its latest scheduled run started more than twice its period ago, or it has
# never run on its schedule.
function Test-ScheduleOverdue {
    param(
        [Parameter(Mandatory)] [timespan] $Period,
        [AllowNull()] [object] $LatestStartedAt,
        [Parameter(Mandatory)] [datetimeoffset] $Now
    )

    $null -eq $LatestStartedAt -or ([datetimeoffset] $LatestStartedAt) -lt $Now.Subtract([timespan]::FromTicks($Period.Ticks * 2))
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

Export-ModuleMember -Function Read-WatchList, Get-OwnerTokenName, Find-FailedRun, Test-ScheduleOverdue, New-RunFinding,
    New-OverdueFinding, Format-WatchReport, Get-ReportedKey, Format-WatchSummary, Invoke-WatchApi
