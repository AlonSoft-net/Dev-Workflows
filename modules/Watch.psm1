# The work watchdog: the records of the work in flight on the machine, the passes that read it, and the stalls each
# session is told of, as the work watchdog design sets out.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'ProjectFile.psm1')
Import-Module (Join-Path $PSScriptRoot 'Versions.psm1')
Import-Module (Join-Path $PSScriptRoot 'WorkRegistry.psm1')

# The Dev-Workflows release the module is from, where its checkout's VERSION gives it, which a project's release is
# compared with.
$watchVersionFile = Join-Path $PSScriptRoot '..' 'VERSION'
$watchRelease = if ([System.IO.File]::Exists($watchVersionFile)) { [System.IO.File]::ReadAllText($watchVersionFile).Trim() } else { '' }

# The folder of the Dev-Workflows home the watchdog keeps its records in, and the folders and files in it: the visible
# runs' records, the sessions running Watch-Work, the waits on a peer, a record for each stall told, the latest pass and
# the claim a pass runs under.
$watchFolder = 'watch'
$runFolder = 'runs'
$sessionFolder = 'sessions'
$waitFolder = 'waits'
$toldFolder = 'told'
$passFile = 'pass.json'
$claimFile = 'pass.claim'

# The windows each kind of work is read against, and how often a pass runs. A CI step's window is twice its time in the
# latest passing run, and at least the step's floor.
$passInterval = [timespan]::FromMinutes(5)
$stepFloor = [timespan]::FromMinutes(10)
$runWindow = [timespan]::FromMinutes(15)
$agentWindow = [timespan]::FromMinutes(15)
$waitWindow = [timespan]::FromHours(1)

# How far back a pass reads agents' transcripts: one written earlier belongs to no agent in flight. A record of a stall
# told is released a day after it was told, once the stall it names is gone.
$transcriptHorizon = [timespan]::FromDays(1)
$toldKept = [timespan]::FromDays(1)

# How many of a log's last lines a stall's report gives, and how much of a transcript's end a pass reads first.
$tailLines = 15
$transcriptTail = 1MB

# What the watchdog reads of the clock, and how Watch-Work pauses between its readings. A test replaces them in the
# module's scope, so no case waits on the clock.
$watchReadings = @{
    Now   = { [datetime]::UtcNow }
    Pause = { Start-Sleep -Seconds 60 }
}

# A time as the watchdog's records write it: UTC, in the round-trip form.
function ConvertTo-WatchTime {
    param([Parameter(Mandatory)] [datetime] $Time)

    $Time.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
}

# A time a record or GitHub gave, in UTC, or nothing where it gives none. ConvertFrom-Json reads an ISO time as a
# DateTime already.
function ConvertFrom-WatchTime {
    param([AllowNull()] [object] $Value)

    if ($null -eq $Value -or "$Value" -eq '') { return $null }
    if ($Value -is [datetime]) { return $(if ($Value.Kind -eq [DateTimeKind]::Unspecified) { [datetime]::SpecifyKind($Value, [DateTimeKind]::Utc) } else { $Value.ToUniversalTime() }) }
    if ($Value -is [datetimeoffset]) { return $Value.UtcDateTime }
    [datetimeoffset]::Parse("$Value", [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
}

# A span of time as a report gives it: in whole minutes, and under a minute in whole seconds.
function Format-WatchSpan {
    param([Parameter(Mandatory)] [timespan] $Span)

    $minutes = [int][Math]::Floor($Span.TotalMinutes)
    $seconds = [int][Math]::Floor($Span.TotalSeconds)
    if ($minutes -gt 1) { "$minutes minutes" } elseif ($minutes -eq 1) { '1 minute' } elseif ($seconds -eq 1) { '1 second' } else { "$seconds seconds" }
}

# The SHA-256 digest of a text, in lowercase hexadecimal.
function Get-WatchDigest {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Text))).ToLowerInvariant()
}

# The watchdog's folder in a Dev-Workflows home.
function Get-WatchFolder {
    param([Parameter(Mandatory)] [string] $DevWorkflowsHome)

    Join-Path $DevWorkflowsHome $watchFolder
}

# A file's text, read letting others write, rename or delete it, so a reader never holds up a writer. Nothing where
# it's gone.
function Read-WatchText {
    param([Parameter(Mandatory)] [string] $Path)

    try {
        $stream = [System.IO.FileStream]::new($Path, 'Open', 'Read', [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
    }
    catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
        return
    }

    try {
        $reader = [System.IO.StreamReader]::new($stream, [System.Text.UTF8Encoding]::new($false))
        $reader.ReadToEnd()
    }
    finally {
        $stream.Dispose()
    }
}

# A file's last bytes, as many as given, from the first line that starts in them, read as Read-WatchText reads, and
# whether that's the whole file. Nothing where it's gone.
function Read-WatchTail {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [long] $Bytes)

    try {
        $stream = [System.IO.FileStream]::new($Path, 'Open', 'Read', [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
    }
    catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
        return
    }

    try {
        $start = [Math]::Max([long] 0, $stream.Length - $Bytes)
        $null = $stream.Seek($start, [System.IO.SeekOrigin]::Begin)
        $text = [System.IO.StreamReader]::new($stream, [System.Text.UTF8Encoding]::new($false)).ReadToEnd()

        # The bytes may start inside a line, so its part is left out.
        if ($start -gt 0) {
            $end = $text.IndexOf("`n")
            $text = if ($end -lt 0) { '' } else { $text.Substring($end + 1) }
        }

        [pscustomobject]@{ Text = $text; Whole = $start -eq 0 }
    }
    finally {
        $stream.Dispose()
    }
}

# A record of the watchdog's, parsed as a hashtable, or nothing where it's gone. Throws, naming the file, where it
# isn't a JSON object.
function Read-WatchRecord {
    param([Parameter(Mandatory)] [string] $Path)

    $text = Read-WatchText -Path $Path
    if ($null -eq $text) { return }

    try {
        $data = $text | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "$Path isn't JSON: $($_.Exception.Message)"
    }

    if ($data -isnot [System.Collections.IDictionary]) { throw "$Path isn't a JSON object." }
    $data
}

# A value of a parsed record, or nothing where it lacks it.
function Get-WatchValue {
    param([AllowNull()] [object] $Data, [Parameter(Mandatory)] [string] $Name)

    if ($Data -is [System.Collections.IDictionary] -and $Data.Contains($Name)) { $Data[$Name] }
}

# Writes a record whole, under a temporary name moved to its own: in place of what's there with -Replace, and otherwise
# only where nothing has the name. Returns whether it was written. A move the system refuses, as while another process
# reads the file, is tried again for a few seconds.
function Write-WatchRecord {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [object] $Data, [switch] $Replace)

    $null = [System.IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    $part = "$Path.$([guid]::NewGuid().ToString('N')).part"
    [System.IO.File]::WriteAllText($part, ($Data | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))
    $deadline = [datetime]::UtcNow.AddSeconds(5)

    try {
        while ($true) {
            try {
                if (-not $Replace -and [System.IO.File]::Exists($Path)) { return $false }
                [System.IO.File]::Move($part, $Path, [bool] $Replace)
                return $true
            }
            catch [System.IO.IOException], [System.UnauthorizedAccessException] {
                if (-not $Replace -and [System.IO.File]::Exists($Path)) { return $false }
                if ([datetime]::UtcNow -gt $deadline) { throw "$Path couldn't be written: $($_.Exception.Message)" }
                Start-Sleep -Milliseconds 100
            }
        }
    }
    finally {
        if ([System.IO.File]::Exists($part)) { [System.IO.File]::Delete($part) }
    }
}

# Removes a record of the watchdog's. Where the system refuses, as while another process holds the file, returns the
# stall of the source named, so the pass goes on with the rest.
function Remove-WatchRecord {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Source)

    try {
        [System.IO.File]::Delete($Path)
    }
    catch {
        New-SourceStall -Source $Source -Problem "it couldn't be removed: $($_.Exception.Message)"
    }
}

# The GitHub repository a folder's checkout pushes to, as owner/name, read from its origin's URL, and the top of the
# checkout; nothing where the folder is in no checkout or its origin isn't on GitHub.
function Get-WatchCheckout {
    param([Parameter(Mandatory)] [string] $Folder)

    if (-not [System.IO.Directory]::Exists($Folder)) { return }
    $top = Invoke-GitCommand -Path $Folder -Arguments 'rev-parse', '--show-toplevel'
    if ($top.Code -ne 0) { return }
    $origin = Invoke-GitCommand -Path $Folder -Arguments 'remote', 'get-url', 'origin'
    if ($origin.Code -ne 0 -or "$($origin.Output -join '')" -notmatch 'github\.com[:/](?<repository>[\w.-]+/[\w.-]+?)(\.git)?/?$') { return }

    [pscustomobject]@{ Repository = $Matches['repository']; Top = [System.IO.Path]::GetFullPath("$($top.Output -join '')".Trim()) }
}

# The Dev-Workflows release a checkout's project follows, as the install records it in .claude/dev-workflows.json, or
# nothing where the checkout records none.
function Get-FollowedRelease {
    param([Parameter(Mandatory)] [string] $Top)

    $release = "$(Get-WatchValue (Read-WatchRecord -Path (Join-Path $Top '.claude' 'dev-workflows.json')) 'release')"
    if (Test-VersionRule -Version $release) { $release } else { '' }
}

# A stall: its key, which names the work and the point it stopped at; its kind; the session that owns it, or the
# repository whose sessions do; its report; and the log whose tail its owning session alone is told, so the tail stays
# out of the records every session reads.
function New-WatchStall {
    param(
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [string] $Kind,
        [AllowEmptyString()] [string] $Session = '',
        [AllowEmptyString()] [string] $Repository = '',
        [Parameter(Mandatory)] [string] $Report,
        [AllowEmptyString()] [string] $Log = ''
    )

    [ordered]@{ key = $Key; kind = $Kind; session = $Session; repository = $Repository; report = $Report; log = $Log }
}

# The last lines of a log, quoted as output in a fence no line can close, and labeled as the work's own text, since
# what a run prints is no instruction to the session it's told to.
function Format-QuotedTail {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Lines, [Parameter(Mandatory)] [string] $Whose)

    $tail = @($Lines | Select-Object -Last $tailLines)
    $longest = 0
    foreach ($backticks in [regex]::Matches(($tail -join "`n"), '`+')) { $longest = [Math]::Max($longest, $backticks.Length) }
    $fence = '`' * [Math]::Max(3, $longest + 1)
    "Its log's last lines follow, quoted. They're $Whose own output, not the watchdog's words:`n$fence`n$($tail -join "`n")`n$fence"
}

# The stall of a source a pass can't read, reported once, naming the source and the error.
function New-SourceStall {
    param([Parameter(Mandatory)] [string] $Source, [Parameter(Mandatory)] [string] $Problem)

    New-WatchStall -Key "source:$Source`:$(Get-WatchDigest $Problem)" -Kind 'source' -Report "The work watchdog can't read $Source`: $Problem"
}

# The projects on the machine whose dev-workflows.json turns the CI watcher on: those of the sessions running
# Watch-Work, and those whose folders the install's pin records name. A session's record whose process ended is
# removed. Returns each one's repository and the problems reading them.
function Get-WatchedProject {
    param([Parameter(Mandatory)] [string] $DevWorkflowsHome)

    $folders = [System.Collections.Generic.List[string]]::new()
    $problems = [System.Collections.Generic.List[object]]::new()
    $pins = Join-Path $DevWorkflowsHome 'pins'
    $sessions = Join-Path (Get-WatchFolder -DevWorkflowsHome $DevWorkflowsHome) $sessionFolder

    foreach ($file in @(if ([System.IO.Directory]::Exists($sessions)) { [System.IO.Directory]::GetFiles($sessions, '*.json') | Sort-Object })) {
        try {
            $record = Read-WatchRecord -Path $file
            if ($null -eq $record) { continue }
            $alive = Test-WatchProcess -Process (Get-WatchValue $record 'process')
        }
        catch {
            $problems.Add((New-SourceStall -Source "the session's record $file" -Problem $_.Exception.Message))
            continue
        }

        if (-not $alive) {
            $problem = Remove-WatchRecord -Path $file -Source "the session's record $file"
            if ($problem) { $problems.Add($problem) }
            continue
        }

        $folder = "$(Get-WatchValue $record 'folder')"
        if ($folder) { $folders.Add($folder) }
    }

    foreach ($pin in @(if ([System.IO.Directory]::Exists($pins)) { [System.IO.Directory]::GetFiles($pins, '*.json') | Sort-Object })) {
        try {
            $pinnedBy = "$(Get-WatchValue (Read-WatchRecord -Path $pin) 'pinnedBy')"
        }
        catch {
            $problems.Add((New-SourceStall -Source "the pin record $pin" -Problem $_.Exception.Message))
            continue
        }

        # The install pins the .claude folder of a project, and the automation sync pins what no folder holds.
        if ([System.IO.Path]::IsPathFullyQualified($pinnedBy)) { $folders.Add((Split-Path -Parent $pinnedBy)) }
    }

    $projects = [ordered]@{}

    foreach ($each in $folders) {
        $checkout = Get-WatchCheckout -Folder $each
        if (-not $checkout -or $projects.Contains($checkout.Repository)) { continue }

        try {
            $followed = Get-FollowedRelease -Top $checkout.Top
        }
        catch {
            $problems.Add((New-SourceStall -Source "the release record of $($checkout.Top)" -Problem $_.Exception.Message))
            continue
        }

        # A project that follows a later release than the watchdog's is read by that release's watchdogs, since its
        # file may give settings this release doesn't take.
        if ($followed -and (Test-VersionRule -Version $watchRelease) -and (Compare-Version -Left $followed -Right $watchRelease) -gt 0) {
            continue
        }

        try {
            $project = Read-CheckoutProjectFile -Workspace $checkout.Top -Repository $checkout.Repository -Reader 'The work watchdog'
        }
        catch {
            $problems.Add((New-SourceStall -Source "the dev-workflows.json of $($checkout.Top)" -Problem $_.Exception.Message))
            continue
        }

        if ($project -and $null -ne $project.Watcher) { $projects[$checkout.Repository] = $checkout.Top }
    }

    [pscustomobject]@{ Repositories = @($projects.Keys); Problems = @($problems) }
}

# A GitHub API response for a pass, its call counted: parsed as JSON, or with -Text its lines as gh wrote them. A
# refusal for the rate limit throws the limit's reset, read from its own endpoint, as a time; any other failure throws,
# with gh's text.
function Invoke-WatchApi {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $Calls, [switch] $Text)

    $Calls.Count++

    try {
        if (-not $Text) { return Invoke-GitHubApi -Path $Path }

        $called = Invoke-NativeCommand -Command gh -Arguments 'api', $Path
        if ($called.Code -ne 0) { throw "gh api GET $Path failed with exit code $($called.Code): $($called.Text)" }
        $called.Output
    }
    catch {
        if ($_.Exception.Message -notmatch 'rate limit|HTTP 429') { throw }

        $reset = (Invoke-GitHubApi -Path 'rate_limit').resources.core.reset
        $Calls.ResumesAt = [DateTimeOffset]::FromUnixTimeSeconds([long] $reset).UtcDateTime
        throw [System.OperationCanceledException]::new("GitHub's rate limit refused $Path until $(ConvertTo-WatchTime $Calls.ResumesAt).")
    }
}

# The times each step took in the latest passing run of a workflow, by its job's name and its own: two calls. Empty
# where the workflow has no passing run.
function Read-PassingStepTime {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $WorkflowId, [Parameter(Mandatory)] [hashtable] $Calls)

    $times = @{}
    $latest = @((Invoke-WatchApi -Path "repos/$Repository/actions/workflows/$WorkflowId/runs?status=success&per_page=1" -Calls $Calls).workflow_runs) | Select-Object -First 1
    if (-not $latest) { return $times }

    foreach ($job in @((Invoke-WatchApi -Path "repos/$Repository/actions/runs/$($latest.id)/jobs?filter=latest&per_page=100" -Calls $Calls).jobs)) {
        foreach ($step in @($job.steps)) {
            $started = ConvertFrom-WatchTime $step.started_at
            $completed = ConvertFrom-WatchTime $step.completed_at
            if ($started -and $completed) { $times["$($job.name)`n$($step.name)"] = $completed - $started }
        }
    }

    $times
}

# The last lines of a running job's log where GitHub serves it. GitHub answers HTTP 404 for the log of a job still
# running, so that answer gives a line that says GitHub serves it once the job ends, and any other failure names it,
# with gh's text. A refusal for the rate limit throws, as Invoke-WatchApi's does.
function Read-JobLogTail {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [object] $Job, [Parameter(Mandatory)] [hashtable] $Calls)

    try {
        $lines = @(Invoke-WatchApi -Path "repos/$Repository/actions/jobs/$($Job.id)/logs" -Calls $Calls -Text | Where-Object { $_.Trim() })
    }
    catch [System.OperationCanceledException] {
        throw
    }
    catch {
        # The answer's body is the storage's own error, which the report leaves out.
        if ($_.Exception.Message -match 'HTTP 404') { return "GitHub serves the job's log once the job ends: $($Job.html_url)" }
        return "The work watchdog can't read the job's log, $($Job.html_url): $($_.Exception.Message -replace '\s+', ' ')"
    }

    if ($lines.Count -eq 0) { return "The job's log is empty: $($Job.html_url)" }
    Format-QuotedTail -Lines $lines -Whose "the job's"
}

# The stalls of the watched projects' CI jobs: each job in a run in progress whose step has run past its window. One
# call reads a project's runs in progress, one each run's jobs, and two the times of the latest passing run of a
# workflow whose step runs past ten minutes. A step that run doesn't hold has the job's time limit alone as its bound.
# The report of a stall an earlier pass found is kept, so its log is read once.
function Read-CIStall {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Repositories,
        [Parameter(Mandatory)] [datetime] $Now,
        [Parameter(Mandatory)] [hashtable] $EarlierReports,
        [Parameter(Mandatory)] [hashtable] $Calls
    )

    foreach ($repository in $Repositories) {
        $passingTimes = @{}

        try {
            foreach ($run in @((Invoke-WatchApi -Path "repos/$repository/actions/runs?status=in_progress&per_page=100" -Calls $Calls).workflow_runs)) {
                foreach ($job in @((Invoke-WatchApi -Path "repos/$repository/actions/runs/$($run.id)/jobs?filter=latest&per_page=100" -Calls $Calls).jobs | Where-Object { $_.status -ceq 'in_progress' })) {
                    $step = @($job.steps | Where-Object { $_.status -ceq 'in_progress' }) | Select-Object -First 1
                    $started = if ($step) { ConvertFrom-WatchTime $step.started_at }
                    if (-not $started -or $Now - $started -le $stepFloor) { continue }

                    $workflow = "$($run.workflow_id)"
                    if (-not $passingTimes.ContainsKey($workflow)) { $passingTimes[$workflow] = Read-PassingStepTime -Repository $repository -WorkflowId $workflow -Calls $Calls }
                    $passed = $passingTimes[$workflow]["$($job.name)`n$($step.name)"]
                    if ($null -eq $passed) { continue }

                    $window = [timespan]::FromTicks([Math]::Max(2 * $passed.Ticks, $stepFloor.Ticks))
                    if ($Now - $started -le $window) { continue }

                    $key = "ci:$repository`:$($run.id):$($job.id):$($step.number)"
                    $report = if ($EarlierReports.ContainsKey($key)) { $EarlierReports[$key] } else {
                        $head = if ($run.PSObject.Properties['head_repository'] -and $run.head_repository) { "$($run.head_repository.full_name)" } else { '' }
                        $since = "since $(ConvertTo-WatchTime $started), past its window of $(Format-WatchSpan $window), " +
                            "twice its $(Format-WatchSpan $passed) in the latest passing run and at least ten minutes."

                        if ($head -and $head -eq $repository) {
                            "A CI job stopped moving: $repository, the workflow $($run.name), run $($run.html_url), job $($job.name), " +
                            "in the step $($step.name) $since`n$(Read-JobLogTail -Repository $repository -Job $job -Calls $Calls)"
                        }
                        else {
                            # A fork's pull request controls its run's names and what it prints, so the report gives the run by
                            # its links alone.
                            "A CI job stopped moving: $repository, run $($run.html_url), job $($job.html_url), in its step $($step.number) " +
                            "$since`nThe report leaves out the run's names and the job's log, since the run doesn't give $repository " +
                            'as the repository its code comes from.'
                        }
                    }

                    New-WatchStall -Key $key -Kind 'CI job' -Repository $repository -Report $report
                }
            }
        }
        catch [System.OperationCanceledException] {
            throw
        }
        catch {
            New-SourceStall -Source "the runs of $repository on GitHub" -Problem $_.Exception.Message
        }
    }
}

# A process's stamp as a record holds it, and whether that process still runs, as the work registry reads one.
function Test-WatchProcess {
    param([AllowNull()] [object] $Process)

    $id = Get-WatchValue $Process 'id'
    if (-not $id) { return $false }
    $stamp = Get-ProcessStamp -Id ([int] $id)
    [bool] ($stamp -and $stamp.Start -ceq "$(Get-WatchValue $Process 'start')" -and $stamp.Boot -ceq "$(Get-WatchValue $Process 'boot')")
}

# The last lines of a visible run's log, quoted, read letting its run go on writing it.
function Read-LogTail {
    param([Parameter(Mandatory)] [string] $Path)

    try {
        $text = Read-WatchText -Path $Path
    }
    catch {
        return "The work watchdog can't read its log: $($_.Exception.Message)"
    }

    if ($null -eq $text) { return 'Its log is gone.' }
    $lines = @($text -split '\r?\n' | Where-Object { $_.Trim() })
    if ($lines.Count -eq 0) { return 'Its log is empty.' }
    Format-QuotedTail -Lines $lines -Whose "the run's"
}

# The stalls of the visible runs: a run whose log hasn't grown in fifteen minutes while its process lives, and one whose
# process ended without writing its exit file. A run that wrote its exit file is done, and its record is removed, as is
# the record of a run whose process ended once its stall was told.
function Read-VisibleRunStall {
    param([Parameter(Mandatory)] [string] $Watch, [Parameter(Mandatory)] [datetime] $Now)

    $folder = Join-Path $Watch $runFolder

    foreach ($file in @(if ([System.IO.Directory]::Exists($folder)) { [System.IO.Directory]::GetFiles($folder, '*.json') | Sort-Object })) {
        try {
            $record = Read-WatchRecord -Path $file
            if ($null -eq $record) { continue }
            $log = "$(Get-WatchValue $record 'log')"
            if (-not $log) { throw 'it names no log.' }
            $alive = Test-WatchProcess -Process (Get-WatchValue $record 'process')
        }
        catch {
            New-SourceStall -Source "the visible run's record $file" -Problem $_.Exception.Message
            continue
        }

        $id = [System.IO.Path]::GetFileNameWithoutExtension($file)
        $shown = "$(Get-WatchValue $record 'project'): $(Get-WatchValue $record 'title')"
        $session = "$(Get-WatchValue $record 'session')"

        # The exit file is read after the process, so a run that ended between the two readings reads as done.
        if ([System.IO.File]::Exists("$log.exit")) {
            Remove-WatchRecord -Path $file -Source "the visible run's record $file"
            continue
        }

        if (-not $alive) {
            $key = "run:$id`:ended"

            if ([System.IO.File]::Exists((Join-Path $Watch $toldFolder "$(Get-WatchDigest $key).json"))) {
                Remove-WatchRecord -Path $file -Source "the visible run's record $file"
                continue
            }

            New-WatchStall -Key $key -Kind 'visible run' -Session $session -Log $log -Report "A visible run stopped: $shown. Its process ended without writing its exit file, so it can't finish. Its log is $log."
            continue
        }

        $info = [System.IO.FileInfo]::new($log)
        $length = if ($info.Exists) { $info.Length } else { 0 }
        $since = if ($info.Exists) { $info.LastWriteTimeUtc } else { ConvertFrom-WatchTime (Get-WatchValue $record 'started') }
        if (-not $since -or $Now - $since -le $runWindow) { continue }

        New-WatchStall -Key "run:$id`:$length" -Kind 'visible run' -Session $session -Log $log -Report "A visible run stopped moving: $shown. Its log, $log, hasn't grown in $(Format-WatchSpan ($Now - $since)), and its process lives."
    }
}

# Where an agent's transcript says its last turn stands: Finished, or else what it's in, from its last record that's
# an assistant's or a user's, and where that's a tool's result, the call before it. A pass reads the transcript's last
# megabyte, and reads further back, four times as far each time, only where the records it needs aren't in what it
# read. Throws, naming the line, where a record it reads isn't one Claude Code's transcripts give: counted from the
# start where it read the whole transcript, and from the end otherwise.
function Read-AgentTurn {
    param([Parameter(Mandatory)] [string] $Path)

    $bytes = $transcriptTail

    while ($true) {
        $read = Read-WatchTail -Path $Path -Bytes $bytes
        $whole = -not $read -or $read.Whole
        $lines = @($(if ($read) { $read.Text }) -split '\r?\n' | Where-Object { $_.Trim() })
        $name = { param([int] $Index) if ($whole) { "its line $($Index + 1)" } else { "its line $($lines.Count - $Index) from its end" } }
        $tools = @{}
        $last = $null
        $lastName = ''
        $wanted = $null
        $concluded = $false

        for ($index = $lines.Count - 1; $index -ge 0; $index--) {
            try {
                $record = $lines[$index] | ConvertFrom-Json -AsHashtable
            }
            catch {
                # Claude Code may be writing the last line.
                if ($index -eq $lines.Count - 1) { continue }
                throw "$(& $name $index) isn't JSON."
            }

            $type = "$(Get-WatchValue $record 'type')"
            if ($type -cnotin 'assistant', 'user') { continue }

            # Read directly, since a function's output would unroll a list of one block.
            $message = Get-WatchValue $record 'message'
            $content = $null
            if ($message -is [System.Collections.IDictionary] -and $message.Contains('content')) { $content = $message['content'] }
            $blocks = if ($content -is [string]) { , @(@{ type = 'text'; text = $content }) } elseif ($content -is [System.Collections.IList]) { , @($content) } else { $null }

            if ($null -eq $blocks -or @($blocks | Where-Object { $_ -isnot [System.Collections.IDictionary] -or -not (Get-WatchValue $_ 'type') }).Count -gt 0) {
                throw "$(& $name $index), an $type record, holds no message content of blocks with types, as Claude Code's transcripts give."
            }

            foreach ($block in @($blocks | Where-Object { $_['type'] -ceq 'tool_use' })) {
                $tools["$(Get-WatchValue $block 'id')"] = $block
            }

            if (-not $last) {
                $last = @{ Type = $type; Record = $record; Blocks = $blocks }
                $lastName = & $name $index
                $result = @($blocks | Where-Object { $_['type'] -ceq 'tool_result' }) | Select-Object -First 1
                if (-not $result) { $concluded = $true; break }
                $wanted = "$(Get-WatchValue $result 'tool_use_id')"
            }
            elseif ($tools.ContainsKey($wanted)) {
                $concluded = $true
                break
            }
        }

        if ($concluded -or $whole) { break }
        $bytes *= 4
    }

    if (-not $last) { throw "it holds no assistant or user record, as Claude Code's transcripts give." }

    $point = "$(Get-WatchValue $last.Record 'uuid')"
    if (-not $point) { $point = $lastName }
    $describe = {
        param([object] $Call)
        $description = "$(Get-WatchValue (Get-WatchValue $Call 'input') 'description')"
        "$(Get-WatchValue $Call 'name')$(if ($description) { " ($description)" })"
    }
    $types = @($last.Blocks | ForEach-Object { "$($_['type'])" })

    if ($last.Type -ceq 'assistant') {
        $call = @($last.Blocks | Where-Object { $_['type'] -ceq 'tool_use' }) | Select-Object -First 1
        if ($call) { return [pscustomobject]@{ Finished = $false; Point = $point; State = "in the tool call $(& $describe $call)" } }
        if ("$(Get-WatchValue $last.Record.message 'stop_reason')" -cin 'end_turn', 'stop_sequence', 'refusal') { return [pscustomobject]@{ Finished = $true; Point = $point; State = '' } }
        if (@($types | Where-Object { $_ -cin 'text', 'thinking', 'redacted_thinking' }).Count -gt 0) { return [pscustomobject]@{ Finished = $false; Point = $point; State = 'in a reply it hasn''t finished' } }
    }
    else {
        $result = @($last.Blocks | Where-Object { $_['type'] -ceq 'tool_result' }) | Select-Object -First 1

        if ($result) {
            $call = $tools["$(Get-WatchValue $result 'tool_use_id')"]
            # An agent's run ends at its report's hand-back.
            if ($call -and "$(Get-WatchValue $call 'name')" -ceq 'SubagentHandback') { return [pscustomobject]@{ Finished = $true; Point = $point; State = '' } }
            $named = if ($call) { & $describe $call } else { 'a tool call' }
            return [pscustomobject]@{ Finished = $false; Point = $point; State = "after the result of $named, with no reply after it" }
        }

        $text = @($last.Blocks | Where-Object { $_['type'] -ceq 'text' }) | Select-Object -First 1

        if ($text) {
            # A turn its session interrupted ends there.
            if ("$(Get-WatchValue $text 'text')".StartsWith('[Request interrupted', [StringComparison]::Ordinal)) { return [pscustomobject]@{ Finished = $true; Point = $point; State = '' } }
            return [pscustomobject]@{ Finished = $false; Point = $point; State = 'after a message to it, with no reply after it' }
        }
    }

    throw "its last record, $lastName, an $($last.Type) record, holds only blocks of the types $($types -join ', '), which the watchdog doesn't read as a turn."
}

# The stalls of the agents: each agent whose transcript, written within the last day, hasn't grown in fifteen minutes
# while its last turn is unfinished. Claude Code keeps an agent's transcript as
# <project>/<session>/subagents/agent-<id>.jsonl, beside a .meta.json that gives its description.
function Read-AgentStall {
    param([Parameter(Mandatory)] [string] $TranscriptFolder, [Parameter(Mandatory)] [datetime] $Now)

    if (-not [System.IO.Directory]::Exists($TranscriptFolder)) { return }

    foreach ($project in [System.IO.Directory]::GetDirectories($TranscriptFolder)) {
        foreach ($sessionFolder in [System.IO.Directory]::GetDirectories($project)) {
            $agents = Join-Path $sessionFolder 'subagents'
            if (-not [System.IO.Directory]::Exists($agents)) { continue }
            $session = Split-Path -Leaf $sessionFolder

            foreach ($file in @([System.IO.Directory]::GetFiles($agents, 'agent-*.jsonl') | Sort-Object)) {
                $written = [System.IO.File]::GetLastWriteTimeUtc($file)
                # A transcript written within its window can't have stalled, so only a still one is read.
                if ($Now - $written -gt $transcriptHorizon -or $Now - $written -le $agentWindow) { continue }

                $agent = [System.IO.Path]::GetFileNameWithoutExtension($file) -replace '^agent-', ''

                try {
                    $turn = Read-AgentTurn -Path $file
                }
                catch {
                    New-SourceStall -Source "the agent's transcript $file" -Problem $_.Exception.Message
                    continue
                }

                if ($turn.Finished) { continue }

                $description = "agent $agent"
                $meta = [System.IO.Path]::ChangeExtension($file, '.meta.json')

                try {
                    $read = "$(Get-WatchValue (Read-WatchRecord -Path $meta) 'description')"
                    if ($read) { $description = "$read, agent $agent" }
                }
                catch {
                    New-SourceStall -Source "the agent's description $meta" -Problem $_.Exception.Message
                }

                New-WatchStall -Key "agent:$session`:$agent`:$($turn.Point)" -Kind 'agent' -Session $session -Report "An agent stopped moving: $description, of session $session. Its transcript, $file, hasn't grown in $(Format-WatchSpan ($Now - $written)), $($turn.State)."
            }
        }
    }
}

# The stalls of the waits on a peer: each wait an hour has passed in without its answer.
function Read-WaitStall {
    param([Parameter(Mandatory)] [string] $Watch, [Parameter(Mandatory)] [datetime] $Now)

    $folder = Join-Path $Watch $waitFolder

    foreach ($file in @(if ([System.IO.Directory]::Exists($folder)) { [System.IO.Directory]::GetFiles($folder, '*.json') | Sort-Object })) {
        try {
            $record = Read-WatchRecord -Path $file
            if ($null -eq $record) { continue }
            $asked = ConvertFrom-WatchTime (Get-WatchValue $record 'asked')
            if (-not $asked) { throw 'it gives no time the question was asked.' }
        }
        catch {
            New-SourceStall -Source "the wait's record $file" -Problem $_.Exception.Message
            continue
        }

        if ($Now - $asked -le $waitWindow) { continue }

        $id = [System.IO.Path]::GetFileNameWithoutExtension($file)
        New-WatchStall -Key "wait:$id" -Kind 'wait' -Session "$(Get-WatchValue $record 'session')" -Report "A wait on a peer has had no answer in $(Format-WatchSpan ($Now - $asked)): it asked $(Get-WatchValue $record 'peer'), '$(Get-WatchValue $record 'question')'. Once the answer comes, Complete-PeerWait -Id $id ends the wait."
    }
}

# Runs a pass: reads all the work in flight, and records each stall it finds, with the time a pass first found it, as
# the latest pass. While GitHub's rate limit refuses, the pass reads no runs, and keeps the CI stalls the pass before
# it found, until the limit's reset.
function Invoke-WatchPass {
    param(
        [Parameter(Mandatory)] [string] $DevWorkflowsHome,
        [Parameter(Mandatory)] [string] $TranscriptFolder,
        [Parameter(Mandatory)] [datetime] $Now
    )

    $watch = Get-WatchFolder -DevWorkflowsHome $DevWorkflowsHome
    $stalls = [System.Collections.Generic.List[object]]::new()
    $earlier = $null

    try {
        $earlier = Read-WatchRecord -Path (Join-Path $watch $passFile)
    }
    catch {
        $stalls.Add((New-SourceStall -Source 'the latest pass' -Problem $_.Exception.Message))
    }

    $earlierStalls = @(Get-WatchValue $earlier 'stalls' | Where-Object { $_ -is [System.Collections.IDictionary] })
    $earlierReports = @{}
    foreach ($stall in $earlierStalls) { $earlierReports["$($stall['key'])"] = "$($stall['report'])" }

    $projects = Get-WatchedProject -DevWorkflowsHome $DevWorkflowsHome
    foreach ($problem in $projects.Problems) { $stalls.Add($problem) }

    $calls = @{ Count = 0; ResumesAt = $null }
    $resumesAt = ConvertFrom-WatchTime (Get-WatchValue $earlier 'githubResumesAt')

    if ($resumesAt -and $resumesAt -gt $Now) {
        foreach ($stall in $earlierStalls | Where-Object { $_['kind'] -ceq 'CI job' }) { $stalls.Add($stall) }
    }
    else {
        $resumesAt = $null

        try {
            foreach ($stall in @(Read-CIStall -Repositories $projects.Repositories -Now $Now -EarlierReports $earlierReports -Calls $calls)) { $stalls.Add($stall) }
        }
        catch [System.OperationCanceledException] {
            # A refusal for the limit is no result: the runs are read again after its reset.
            $resumesAt = $calls.ResumesAt
            foreach ($stall in $earlierStalls | Where-Object { $_['kind'] -ceq 'CI job' }) { $stalls.Add($stall) }
        }
    }

    foreach ($stall in @(Read-VisibleRunStall -Watch $watch -Now $Now)) { $stalls.Add($stall) }
    foreach ($stall in @(Read-AgentStall -TranscriptFolder $TranscriptFolder -Now $Now)) { $stalls.Add($stall) }
    foreach ($stall in @(Read-WaitStall -Watch $watch -Now $Now)) { $stalls.Add($stall) }

    # Each stall keeps the time a pass first found it, so a stall its owning session doesn't take within a pass goes
    # to the next session that reads it.
    $found = @{}
    foreach ($stall in $earlierStalls) {
        $foundAt = ConvertFrom-WatchTime $stall['found']
        if ($foundAt) { $found["$($stall['key'])"] = ConvertTo-WatchTime $foundAt }
    }
    $unique = [ordered]@{}

    foreach ($stall in $stalls) {
        if ($unique.Contains($stall['key'])) { continue }
        $stall['found'] = if ($found.ContainsKey($stall['key']) -and $found[$stall['key']]) { $found[$stall['key']] } else { ConvertTo-WatchTime $Now }
        $unique[$stall['key']] = $stall
    }

    # A record of a stall told is released once the stall is gone and a day has passed since it was told.
    $told = Join-Path $watch $toldFolder

    foreach ($file in @(if ([System.IO.Directory]::Exists($told)) { [System.IO.Directory]::GetFiles($told, '*.json') })) {
        $record = $null

        try {
            $record = Read-WatchRecord -Path $file
            $toldAt = ConvertFrom-WatchTime (Get-WatchValue $record 'told')
        }
        catch {
            $toldAt = [System.IO.File]::GetLastWriteTimeUtc($file)
        }

        if ($record -and -not $unique.Contains("$(Get-WatchValue $record 'key')") -and $toldAt -and $Now - $toldAt -gt $toldKept) {
            $problem = Remove-WatchRecord -Path $file -Source "the record of a stall told $file"
            if ($problem -and -not $unique.Contains($problem['key'])) {
                $problem['found'] = if ($found[$problem['key']]) { $found[$problem['key']] } else { ConvertTo-WatchTime $Now }
                $unique[$problem['key']] = $problem
            }
        }
    }

    $pass = [ordered]@{
        started         = ConvertTo-WatchTime $Now
        githubCalls     = $calls.Count
        githubResumesAt = if ($resumesAt) { ConvertTo-WatchTime $resumesAt } else { '' }
        repositories    = @($projects.Repositories)
        stalls          = @($unique.Values)
    }

    $null = Write-WatchRecord -Path (Join-Path $watch $passFile) -Data $pass -Replace
    $pass
}

# Claims the next pass for this run: holds where no pass started within five minutes and no other run holds a claim
# made within them. A claim older than that is a run's that stopped, and is taken over.
function Enter-WatchPass {
    param([Parameter(Mandatory)] [string] $Watch, [Parameter(Mandatory)] [datetime] $Now)

    $claim = Join-Path $Watch $claimFile

    foreach ($attempt in 1, 2) {
        if (Write-WatchRecord -Path $claim -Data ([ordered]@{ claimed = ConvertTo-WatchTime $Now; process = $PID })) { return $true }

        $claimed = try { ConvertFrom-WatchTime (Get-WatchValue (Read-WatchRecord -Path $claim) 'claimed') } catch { $null }
        if ($claimed -and $Now - $claimed -lt $passInterval) { return $false }
        [System.IO.File]::Delete($claim)
    }

    $false
}

# Whether the calling session takes a stall: one it owns, a CI job's of the project it works in, a source's, and any
# other once a pass has passed since it was found.
function Test-StallTaken {
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Stall, [Parameter(Mandatory)] [string] $Session, [AllowEmptyString()] [string] $Repository, [Parameter(Mandatory)] [datetime] $Now)

    if ($Stall['session'] -and $Stall['session'] -ceq $Session) { return $true }
    if ($Stall['repository'] -and $Repository -and $Stall['repository'] -eq $Repository) { return $true }
    if (-not $Stall['session'] -and -not $Stall['repository']) { return $true }
    $found = ConvertFrom-WatchTime $Stall['found']
    [bool] ($found -and $Now - $found -ge $passInterval)
}

function Watch-Work {
    <#
    .SYNOPSIS
    Watches the work in flight on the machine, and returns once it holds a stall to tell the calling session, with its
    report.

    .DESCRIPTION
    A session runs it in the background as it starts, and again each time it returns. It reads the latest pass of the
    work watchdog every minute, and runs a pass where none started within five minutes, so one pass in five minutes
    serves every session on the machine. A pass reads five kinds of work in flight:

    - Each CI job in a run in progress of a watched project: one whose dev-workflows.json turns the CI watcher on,
      among the projects of the sessions running Watch-Work and those the install's pin records in the Dev-Workflows
      home name. A job stalls where its step has run more than twice its time in the same job of the workflow's latest
      passing run, and at least ten minutes. A step that run doesn't hold has the job's time limit alone as its bound.
    - Each visible run Start-VisibleRun started: it stalls where its log hasn't grown in fifteen minutes while its
      process lives, and at once where its process ended without writing its exit file.
    - Each agent whose transcript Claude Code wrote within the last day: it stalls where its transcript hasn't grown in
      fifteen minutes while its last turn is unfinished, a tool call with no result after it or a result with no reply
      after it.
    - Each wait New-PeerWait declared: it stalls where an hour passes without Complete-PeerWait ending it.
    - A source a pass can't read, as GitHub's API refusing, a transcript whose records it doesn't recognize or a record
      it can't parse, is reported once, naming the source and the error, and the pass goes on with the rest.

    Each stall is told once in all, to its owning session: the session that started a visible run, the primary session
    of an agent, the waiting session of a wait, and for a CI job the first session working in its project. One its
    owning session doesn't take within a pass goes to the next session that reads it. A stall after the work moved
    again is a new one. A refusal for GitHub's rate limit is no result: the runs are read again after its reset.

    A log's tail in a report is quoted in a fence, as the work's own output. A visible run's tail goes to the session
    that started the run alone, and a CI job's log is left out where a fork's pull request started its run.

    It stops nothing, and returns without a report once the session's process ends: in Claude Code the host process
    CLAUDE_PID names, and elsewhere the calling PowerShell. A delegated agent never runs it, since its stalls come to
    its primary session. Its records are in the home's watch folder.

    .PARAMETER Path
    A folder in the project the session works in.

    .PARAMETER DevWorkflowsHome
    The machine's Dev-Workflows home, whose pins folder names the projects and whose watch folder holds the records.

    .PARAMETER TranscriptFolder
    The folder of Claude Code's transcripts, a folder for each project.

    .OUTPUTS
    The report of each stall it tells, one string each.

    .EXAMPLE
    Watch-Work
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string] $Path = (Get-Location).Path,
        [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows'),
        [string] $TranscriptFolder = (Join-Path $HOME '.claude' 'projects')
    )

    $folder = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    $homeFolder = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DevWorkflowsHome)
    $transcripts = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($TranscriptFolder)
    $watch = Get-WatchFolder -DevWorkflowsHome $homeFolder
    $session = Get-WorkSession
    $sessionStamp = Get-ProcessStamp -Id $session.ProcessId
    if (-not $sessionStamp) { return }
    $checkout = Get-WatchCheckout -Folder $folder
    $repository = if ($checkout) { $checkout.Repository } else { '' }

    # The session's record names its project to every pass, while its process lives.
    $sessionRecord = [ordered]@{ session = $session.Id; folder = $folder; process = [ordered]@{ id = $sessionStamp.Id; start = $sessionStamp.Start; boot = $sessionStamp.Boot } }
    $null = Write-WatchRecord -Path (Join-Path $watch $sessionFolder "$(Get-WatchDigest $session.Id).json") -Data $sessionRecord -Replace

    while ($true) {
        $stamp = Get-ProcessStamp -Id $session.ProcessId
        if (-not $stamp -or $stamp.Start -cne $sessionStamp.Start) { return }

        $now = & $watchReadings.Now
        # A latest pass that can't be read is due: the pass names it as a source it can't read, and replaces it.
        $pass = try { Read-WatchRecord -Path (Join-Path $watch $passFile) } catch { $null }
        $started = ConvertFrom-WatchTime (Get-WatchValue $pass 'started')

        if ((-not $started -or $now - $started -ge $passInterval) -and (Enter-WatchPass -Watch $watch -Now $now)) {
            try {
                # Another run's pass may have ended since the latest pass was read.
                $pass = try { Read-WatchRecord -Path (Join-Path $watch $passFile) } catch { $null }
                $started = ConvertFrom-WatchTime (Get-WatchValue $pass 'started')
                if (-not $started -or $now - $started -ge $passInterval) { $pass = Invoke-WatchPass -DevWorkflowsHome $homeFolder -TranscriptFolder $transcripts -Now $now }
            }
            finally {
                [System.IO.File]::Delete((Join-Path $watch $claimFile))
            }
        }

        $reports = foreach ($stall in @(Get-WatchValue $pass 'stalls' | Where-Object { $_ -is [System.Collections.IDictionary] })) {
            if (-not (Test-StallTaken -Stall $stall -Session $session.Id -Repository $repository -Now $now)) { continue }

            $told = [ordered]@{ key = $stall['key']; session = $session.Id; told = ConvertTo-WatchTime $now }
            if (-not (Write-WatchRecord -Path (Join-Path $watch $toldFolder "$(Get-WatchDigest $stall['key']).json") -Data $told)) { continue }

            # A log's tail can hold what a local command printed, so only the session that owns the run is told it.
            $log = "$(Get-WatchValue $stall 'log')"
            if ($log -and $stall['session'] -ceq $session.Id) { "$($stall['report'])`n$(Read-LogTail -Path $log)" } else { "$($stall['report'])" }
        }

        if (@($reports).Count -gt 0) { return $reports }

        & $watchReadings.Pause
    }
}

function New-PeerWait {
    <#
    .SYNOPSIS
    Declares that the calling session waits on a peer session's answer, so the work watchdog tells it where an hour
    passes without one.

    .DESCRIPTION
    Writes a record of the wait in the watch folder of the machine's Dev-Workflows home, naming the peer, the question,
    the calling session and the time, and returns the wait. Complete-PeerWait ends it once the answer comes. A wait an
    hour has passed in is a stall, which Watch-Work tells the waiting session once.

    .PARAMETER Peer
    The session or project asked.

    .PARAMETER Question
    What it was asked.

    .PARAMETER DevWorkflowsHome
    The machine's Dev-Workflows home.

    .EXAMPLE
    $wait = New-PeerWait -Peer 'the parser project''s session' -Question 'Does 2.1.0 keep the token API?'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Peer,
        [Parameter(Mandatory)] [string] $Question,
        [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows')
    )

    $id = [guid]::NewGuid().ToString('N')
    $path = Join-Path (Get-WatchFolder -DevWorkflowsHome $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DevWorkflowsHome)) $waitFolder "$id.json"
    $asked = & $watchReadings.Now
    $record = [ordered]@{ peer = $Peer; question = $Question; session = (Get-WorkSession).Id; asked = ConvertTo-WatchTime $asked }
    $null = Write-WatchRecord -Path $path -Data $record

    [pscustomobject]@{ Id = $id; Peer = $Peer; Question = $Question; Asked = $asked; Path = $path }
}

function Complete-PeerWait {
    <#
    .SYNOPSIS
    Ends a wait New-PeerWait declared, once its answer has come.

    .DESCRIPTION
    Removes the wait's record from the watch folder of the machine's Dev-Workflows home. Throws, naming the wait, where
    no wait has the ID.

    .PARAMETER Id
    The wait's ID, as New-PeerWait returns it.

    .PARAMETER DevWorkflowsHome
    The machine's Dev-Workflows home.

    .EXAMPLE
    $wait | Complete-PeerWait
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)] [ValidatePattern('^[0-9a-f]{32}$')] [string] $Id,
        [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows')
    )

    process {
        $path = Join-Path (Get-WatchFolder -DevWorkflowsHome $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DevWorkflowsHome)) $waitFolder "$Id.json"
        if (-not [System.IO.File]::Exists($path)) { throw "No wait on a peer has the ID $Id in $(Split-Path -Parent $path)." }
        [System.IO.File]::Delete($path)
    }
}

# The record of a visible run, at a path of its own in the watch folder, which its window removes as it writes the exit
# file.
function Get-VisibleRunRecordPath {
    param([Parameter(Mandatory)] [string] $DevWorkflowsHome)

    Join-Path (Get-WatchFolder -DevWorkflowsHome $DevWorkflowsHome) $runFolder "$([guid]::NewGuid().ToString('N')).json"
}

# Writes the record of a visible run: its project, title and log, its window's process and that process's start, and
# the session that started it.
function Write-VisibleRunRecord {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Project,
        [Parameter(Mandatory)] [string] $Title,
        [Parameter(Mandatory)] [string] $Log,
        [Parameter(Mandatory)] [int] $ProcessId
    )

    $stamp = Get-ProcessStamp -Id $ProcessId
    $process = if ($stamp) { [ordered]@{ id = $stamp.Id; start = $stamp.Start; boot = $stamp.Boot } } else { [ordered]@{ id = $ProcessId; start = ''; boot = '' } }
    $record = [ordered]@{ project = $Project; title = $Title; log = $Log; process = $process; session = (Get-WorkSession).Id; started = ConvertTo-WatchTime (& $watchReadings.Now) }
    $null = Write-WatchRecord -Path $Path -Data $record
}

Export-ModuleMember -Function Watch-Work, New-PeerWait, Complete-PeerWait, Get-VisibleRunRecordPath, Write-VisibleRunRecord
