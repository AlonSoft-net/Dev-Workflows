#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs Dev-Workflows' gate.

.DESCRIPTION
Runs the gate's parts and reports each one's time, each problem they find listed, and any problem failing the gate:

- Documents: every link and anchor the repository's documents give resolves, every Mermaid diagram they hold parses,
  and VERSION declares a version by the version rules, the one the changelog's newest entry names, whose X.Y.Z the module's manifest gives.
- Modules: the cases of the Dev-Workflows module's functions.
- Actions: the cases of the actions' scripts.
- Commands: the cases of the commands.
- Watcher: the cases of the CI watcher.
- Taker: the cases of the SDK taker.
- Build: the cases of the gate itself: how it runs its parts, and its -Since.

The documents' check runs in the gate's own PowerShell, and each other part's cases in a PowerShell of their own beside
it, a bounded number at once. A part whose cases would be the longest path runs them in shares, each in a PowerShell of
its own. Each part's output is written whole, in the parts' order, whichever part ends first.

A run that covers every part, on a commit the working tree holds unchanged, records its pass for this machine in
.sandbox/gate/passes.txt of the repository's main working tree, with the configuration it ran under: the operating
system and the PowerShell, git and Node.js versions.

.PARAMETER Part
The parts it runs; every part unless named.

.PARAMETER Since
An earlier commit. The documents' check runs, and each other part runs where a file changed between that commit and
the one the working tree holds reaches it; the earlier commit's recorded pass counts for the rest. The gate names the
paths that reach only some parts, and a path it doesn't name reaches every part, as a part it names no path for runs
on any change. Where this machine recorded no pass of that commit under the same configuration, every part runs. The
working tree is the top of a git working tree, and holds its commit unchanged.

.EXAMPLE
./build.ps1

.EXAMPLE
./build.ps1 -Part Documents

.EXAMPLE
./build.ps1 -Since HEAD~1
#>

[CmdletBinding()]
param(
    [ValidateSet('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker', 'Build')]
    [string[]] $Part = @('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker', 'Build'),

    [string] $Since
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$problems = [System.Collections.Generic.List[string]]::new()
Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force

$allParts = @($MyInvocation.MyCommand.Parameters['Part'].Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } | ForEach-Object { $_.ValidValues })

# The paths that reach only some parts, each part with the patterns that reach it, where * crosses folders. A path no
# part names reaches every part. The documents' check reads every path, so it runs whatever changed.
$partReach = Read-ReachPart -Text @'
Documents: docs/*.md .github/*.yml README.md CHANGELOG.md DECISIONS.md REQUESTS.md CLAUDE.md
Modules: tests/Modules.Tests.ps1
Actions: tests/Actions.Tests.ps1
Commands: tests/Commands.Tests.ps1 .claude/skills/*.md .claude/agents/*.md instructions/*.md
Watcher: tests/Watcher.Tests.ps1
Taker: tests/Taker.Tests.ps1
Build: tests/Build.Tests.ps1 tests/Modules.Tests.ps1 tests/Actions.Tests.ps1
'@

# Runs git in the repository, and returns its output apart from what it writes as a warning; fails where git fails.
function Invoke-GateGit {
    param([Parameter(Mandatory)] [string[]] $Arguments)

    $called = Invoke-GitCommand -Path $root -Arguments $Arguments

    if ($called.Code -ne 0) {
        throw "git $($Arguments -join ' ') failed in $root with exit code $($called.Code): $($called.Text)"
    }

    $called.Output
}

# The commit the working tree holds unchanged, where it's the top of a git working tree and holds no change; nothing
# otherwise. Only that commit's pass is recorded, and only from it does -Since count one.
$atTop = $false
$head = $null

if (Get-Command -Name git -CommandType Application -ErrorAction SilentlyContinue) {
    $prefix = Invoke-GitCommand -Path $root -Arguments 'rev-parse', '--show-prefix'
    $atTop = $prefix.Code -eq 0 -and -not ($prefix.Output -join '').Trim()
}

if ($atTop -and @(Invoke-GateGit -Arguments 'status', '--porcelain').Count -eq 0) {
    $head = (Invoke-GateGit -Arguments 'rev-parse', 'HEAD') -join ''
}

# The gate's passes on this machine, one a line: the commit, and the configuration it passed under. Every worktree of
# the repository reads the one file, in its main working tree's .sandbox. A pass counts only under the configuration it
# ran under, and removing the file makes the next run from each commit run every part.
$passes = $null
$configuration = $null

if ($atTop) {
    $passes = Join-Path (Split-Path -Parent ((Invoke-GateGit -Arguments 'rev-parse', '--path-format=absolute', '--git-common-dir') -join '')) '.sandbox' 'gate' 'passes.txt'
    $node = Get-Command -Name node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $system = if ($IsWindows) { 'Windows' } elseif ($IsMacOS) { 'macOS' } else { 'Linux' }
    $configuration = "$system, PowerShell $($PSVersionTable.PSVersion), $(@(Invoke-GateGit -Arguments '--version') -join ''), Node.js $(if ($node) { (Invoke-NativeCommand -Command $node.Source -Arguments '--version').Output -join '' } else { 'none' })"
}

$counted = @()

if ($Since) {
    if (-not $atTop) {
        throw "-Since compares two commits through git, and $root isn't the top of a git working tree."
    }

    if (-not $head) {
        throw "-Since counts an earlier commit's pass for the commit the working tree holds, and the working tree holds changes. Commit them, or run the gate on a snapshot of the commit."
    }

    $commit = Invoke-GitCommand -Path $root -Arguments 'rev-parse', '--verify', '--quiet', "$Since^{commit}"
    $base = $commit.Output -join ''

    if ($commit.Code -ne 0 -or -not $base) {
        throw "-Since names $Since, which isn't a commit."
    }

    if ((Test-Path -LiteralPath $passes) -and @(Get-Content -LiteralPath $passes) -ccontains "$base $configuration") {
        $reached = Get-ReachedPart -Parts $partReach -File @(Get-ChangedFile -Path $root -Base $base -Commit $head) -UnnamedReachesAll
        $counted = @($Part | Where-Object { $_ -cne 'Documents' -and $reached.Contains($_) -and -not $reached[$_] })
        $Part = @($Part | Where-Object { $counted -cnotcontains $_ })
        Write-Host "Since $Since, the gate runs $(if ($Part) { $Part -join ', ' } else { 'no part' }), and counts that commit's pass for $(if ($counted) { $counted -join ', ' } else { 'no part' })."
    }
    else {
        Write-Host "This machine recorded no pass of the gate on $Since under $configuration, so every part named runs."
    }
}

$versionPath = Join-Path $root 'VERSION'
$changelogPath = Join-Path $root 'CHANGELOG.md'
$version = if (Test-Path -LiteralPath $versionPath) { (Get-Content -LiteralPath $versionPath -Raw).Trim() } else { $null }

# The parts whose cases run in a PowerShell of their own, each with the line that heads its output and its cases'
# script, in the order their output and their problems are given.
$caseParts = [ordered]@{
    Modules  = 'The cases of the Dev-Workflows module''s functions:', 'Modules.Tests.ps1'
    Actions  = 'The cases of the actions'' scripts:', 'Actions.Tests.ps1'
    Commands = 'The cases of the commands:', 'Commands.Tests.ps1'
    Watcher  = 'The cases of the CI watcher:', 'Watcher.Tests.ps1'
    Taker    = 'The cases of the SDK taker:', 'Taker.Tests.ps1'
    Build    = 'The cases of the gate itself:', 'Build.Tests.ps1'
}

# The cases of a part that run in a PowerShell of their own, so the parts' work balances: each share by the wildcard
# patterns of its cases' names, beside one more share that runs the part's other cases.
$partShares = @{
    Modules = @(
        , @('the upgrade command moves a consumer''s references *')
        , @('the upgrade command moves a consumer to a candidate''s feed *')
        , @('the upgrade command restores every project *')
        , @('a pre-test restores into a folder *', 'a pre-test of a .NET tool *')
    )
    Actions = @(
        , @('a project that versions its packages individually *')
        , @('the comparison pass packs twice *', 'a project whose packages share the product version *')
    )
}

# The most PowerShells that run a part's cases at once, inside the one run slot the gate takes.
$partsAtOnce = 6

$invariant = [System.Globalization.CultureInfo]::InvariantCulture
$gateClock = [System.Diagnostics.Stopwatch]::StartNew()
$partTimes = [ordered]@{}
$partProblems = @{}
$order = @($caseParts.Keys | Where-Object { $Part -contains $_ })
$shares = @{}
$waiting = [System.Collections.Generic.Queue[object]]::new()

foreach ($name in $order) {
    $named = @(if ($partShares.ContainsKey($name)) { $partShares[$name] })
    $shares[$name] = @(@($named | ForEach-Object { @{ Case = @($_); Except = @() } }) + @{ Case = @(); Except = @($named | ForEach-Object { $_ }) } | ForEach-Object {
            # A divided part's share is named in its messages by the patterns that pick its cases.
            $patterns = @($_.Case + $_.Except | ForEach-Object { "'$_'" }) -join ', '
            $where = if ($named.Count -eq 0) { '' } elseif ($_.Case.Count -gt 0) { " for the share of $patterns" } else { " for the share without $patterns" }
            [pscustomobject]@{ Part = $name; Case = $_.Case; Except = $_.Except; Label = $where; Process = $null; Output = $null; Errors = $null; OutputFile = $null; ErrorsFile = $null; OutputStream = $null; ErrorsStream = $null; Exited = $null; Result = $null; StartedAt = $null; Finished = $null; Held = $false; Stopped = $false; Ended = $false }
        })

    foreach ($share in $shares[$name]) {
        $waiting.Enqueue($share)
    }
}

$running = [System.Collections.Generic.List[object]]::new()
# How long a share's output may stay open once its PowerShell has ended, held by a process its cases started.
$outputGrace = [TimeSpan]::FromSeconds(10)
# How long an interrupted share has to end on its own, and then to close its output once stopped.
$stopGrace = [TimeSpan]::FromSeconds(3)
$work = Join-Path $root '.sandbox' 'tmp' "gate-$([guid]::NewGuid().ToString('N'))"
$pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })

# Starts a share of a part's cases in a PowerShell of its own, which writes their problems as JSON to a file. Its output
# and errors are copied to files as they come, so what it wrote can be read however it ends.
function Start-GateShare {
    param([Parameter(Mandatory)] [object] $Share)

    $quote = { param([string] $Text) "'" + ($Text -replace "'", "''") + "'" }
    $list = { param([string[]] $Pattern) if ($Pattern.Count -gt 0) { ($Pattern | ForEach-Object { & $quote $_ }) -join ', ' } else { '@()' } }
    $result = Join-Path $work "$($Share.Part)-$([guid]::NewGuid().ToString('N')).json"
    $script = & $quote (Join-Path $root 'tests' $caseParts[$Share.Part][1])
    $arguments = if ($Share.Case.Count -gt 0) { " -Case $(& $list $Share.Case)" } elseif ($Share.Except.Count -gt 0) { " -Except $(& $list $Share.Except)" } else { '' }
    $command = @(
        '[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)'
        "`$found = @(try { & $script$arguments } catch { ""The $($Share.Part) part's cases$($Share.Label -replace '[`$""]', '`$0') stopped: `$(`$_.Exception.Message)"" })"
        "[System.IO.File]::WriteAllText($(& $quote $result), (ConvertTo-Json -InputObject @(`$found | ForEach-Object { ""`$_"" }) -Compress))"
    ) -join "`n"
    $info = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
    foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', $command) { $info.ArgumentList.Add($argument) }
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $Share.Result = $result
    $Share.OutputFile = [System.IO.Path]::ChangeExtension($result, '.out')
    $Share.ErrorsFile = [System.IO.Path]::ChangeExtension($result, '.err')
    # A buffer of one byte writes each read straight to the file.
    $Share.OutputStream = [System.IO.FileStream]::new($Share.OutputFile, 'Create', 'Write', 'ReadWrite', 1)
    $Share.ErrorsStream = [System.IO.FileStream]::new($Share.ErrorsFile, 'Create', 'Write', 'ReadWrite', 1)

    try {
        $Share.Process = [System.Diagnostics.Process]::Start($info)
    }
    catch {
        $Share.OutputStream.Dispose()
        $Share.ErrorsStream.Dispose()
        throw
    }

    # Its time runs to its process's exit time, both in UTC, so a share that ends while the gate's own thread is busy, as
    # in the documents' check, is timed to its end.
    $Share.StartedAt = [DateTime]::UtcNow
    $Share.Output = $Share.Process.StandardOutput.BaseStream.CopyToAsync($Share.OutputStream)
    $Share.Errors = $Share.Process.StandardError.BaseStream.CopyToAsync($Share.ErrorsStream)
    $Share.Exited = $Share.Process.WaitForExitAsync()
    $running.Add($Share)
}

# Reads what a share has written so far, its output and then its errors.
function Read-ShareText {
    param([Parameter(Mandatory)] [object] $Share)

    $text = foreach ($path in $Share.OutputFile, $Share.ErrorsFile) {
        $stream = [System.IO.FileStream]::new($path, 'Open', 'Read', 'ReadWrite')

        try {
            [System.IO.StreamReader]::new($stream, [System.Text.UTF8Encoding]::new($false)).ReadToEnd()
        }
        finally {
            $stream.Dispose()
        }
    }

    ($text -join '').TrimEnd()
}

# Writes a share's text, line by line.
function Write-ShareText {
    param([Parameter(Mandatory)] [object] $Share)

    $text = Read-ShareText -Share $Share

    if ($text) {
        foreach ($line in $text -split '\r?\n') {
            Write-Host $line
        }
    }
}

# Starts shares while fewer than $partsAtOnce run.
function Start-WaitingShare {
    while ($waiting.Count -gt 0 -and $running.Count -lt $partsAtOnce) {
        Start-GateShare -Share $waiting.Dequeue()
    }
}

# Writes a part whose shares all ended: its heading, and each share's output and what it wrote as an error, in turn.
# Keeps its time, from its first PowerShell's start to its last one's end, and its problems.
function Write-GatePart {
    param([Parameter(Mandatory)] [string] $Name)

    Write-Host $caseParts[$Name][0]
    $found = [System.Collections.Generic.List[string]]::new()

    foreach ($share in $shares[$Name]) {
        Write-ShareText -Share $share

        if ($share.Held) {
            $found.Add("The $Name part's PowerShell$($share.Label) ended, and a process its cases started still held its output open $($outputGrace.TotalSeconds) s later.")
        }

        if (Test-Path -LiteralPath $share.Result -PathType Leaf) {
            foreach ($problem in @(ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($share.Result)))) {
                $found.Add("$problem")
            }
        }
        else {
            $found.Add("The $Name part's PowerShell$($share.Label) ended with exit code $($share.Process.ExitCode) and gave no result.")
        }
    }

    $partTimes[$Name] = [TimeSpan]::FromTicks(($shares[$Name] | ForEach-Object { $_.Process.ExitTime.ToUniversalTime().Ticks } | Measure-Object -Maximum).Maximum - ($shares[$Name] | ForEach-Object { $_.StartedAt.Ticks } | Measure-Object -Minimum).Minimum)
    $partProblems[$Name] = @($found)
}

$null = New-Item -ItemType Directory -Force -Path $work
$written = 0
$completed = $false

try {
    # The shares start first, so the documents' check runs beside them.
    Start-WaitingShare

    if ($Part -contains 'Documents') {
        $documentClock = [System.Diagnostics.Stopwatch]::StartNew()
        # The instructions are read where they're installed, so they link into Dev-Workflows at their release alone. A
        # template's links are placeholders, which name nothing to check.
        $documentCheck = Test-DocumentLink -Root $root -Repository 'AlonSoft-net/Dev-Workflows' -Release "v$version" -PinnedPath 'instructions', '.claude/skills', '.claude/agents' -Exclude '.git', '.sandbox', 'node_modules', 'templates'

        $diagramCheck = Test-DocumentDiagram -Root $root

        # Dev-Workflows' own documents follow the documentation standard, and a decided document no decision links
        # fails the check as a problem does.
        $standardCheck = Test-DocumentStandard -Root $root -Repository 'AlonSoft-net/Dev-Workflows' -Exclude '.git', '.sandbox', 'node_modules', 'templates'

        foreach ($problem in @($documentCheck.Problems) + @($diagramCheck.Problems) + @($standardCheck.Problems) + @($standardCheck.Unrecorded | ForEach-Object { "Unrecorded: $_" })) {
            $problems.Add($problem)
        }

        if (-not $version) {
            $problems.Add('VERSION is missing or empty')
        }
        elseif (-not (Test-VersionRule -Version $version)) {
            $problems.Add("VERSION declares $version, which isn't a version by the version rules")
        }

        $newest = @(Get-ChangelogVersion -Path $changelogPath) | Select-Object -First 1

        if (-not $newest) {
            $problems.Add('The changelog doesn''t have an entry')
        }
        elseif ($version -and $newest -cne $version) {
            $problems.Add("The changelog's newest entry is $newest, and VERSION declares $version")
        }

        $manifestVersion = (Import-PowerShellDataFile -LiteralPath (Join-Path $root 'modules' 'Dev-Workflows.psd1')).ModuleVersion

        if ($version -and $manifestVersion -cne ($version -replace '-.*$', '')) {
            $problems.Add("The module's manifest gives the version $manifestVersion, and VERSION declares $version")
        }

        $isOneDocument = $documentCheck.Documents -eq 1
        Write-Host "Checked $($documentCheck.Documents) $(if ($isOneDocument) { 'document' } else { 'documents' }), the $($documentCheck.Links) $(if ($documentCheck.Links -eq 1) { 'link' } else { 'links' }) $(if ($isOneDocument) { 'it gives' } else { 'they give' }) and the $($diagramCheck.Diagrams) Mermaid $(if ($diagramCheck.Diagrams -eq 1) { 'diagram' } else { 'diagrams' }) $(if ($isOneDocument) { 'it holds' } else { 'they hold' }), and VERSION, $version."

        # An advisory finding marks where a reader may struggle, and is shown without failing the gate.
        foreach ($finding in @($standardCheck.Findings)) {
            Write-Host "  Finding: $finding"
        }

        $partTimes['Documents'] = $documentClock.Elapsed
    }

    # Each part's output is written whole once its shares end and every part before it has been written, so the output
    # keeps the parts' order whichever ends first. A share ends once its PowerShell has exited and its output has closed,
    # or once its output has stayed open $outputGrace after the exit. The wait ends every half second, so an interruption
    # is taken between them.
    while ($written -lt $order.Count) {
        $pending = @(foreach ($share in $running) { if ($null -eq $share.Finished) { $share.Exited } else { @($share.Output, $share.Errors) | Where-Object { -not $_.IsCompleted } } })

        if ($pending.Count -gt 0) {
            $null = [System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]] $pending, 500)
        }

        foreach ($share in @($running)) {
            if ($null -eq $share.Finished -and $share.Exited.IsCompleted) {
                $share.Finished = $gateClock.Elapsed
            }

            if ($null -ne $share.Finished) {
                $closed = $share.Output.IsCompleted -and $share.Errors.IsCompleted

                if ($closed -or $gateClock.Elapsed - $share.Finished -ge $outputGrace) {
                    $share.Held = -not $closed
                    $share.OutputStream.Dispose()
                    $share.ErrorsStream.Dispose()
                    $share.Ended = $true
                    $null = $running.Remove($share)
                }
            }
        }

        Start-WaitingShare

        while ($written -lt $order.Count -and @($shares[$order[$written]] | Where-Object { -not $_.Ended }).Count -eq 0) {
            Write-GatePart -Name $order[$written]
            $written++
        }
    }

    $completed = $true
}
finally {
    # The gate's cleanup calls no cmdlet, so it runs whole while the gate is being stopped.
    $started = @(foreach ($partList in $shares.Values) { foreach ($share in $partList) { if ($share.Process) { $share } } })
    $unfinished = @(foreach ($share in $started) { if (-not $share.Ended) { $share } })
    $unstopped = [System.Collections.Generic.List[string]]::new()
    # A share still running, as when the gate is interrupted, has a moment to end on its own, since an interruption
    # reaches it too, and is then stopped with every process it started. Its output then has a moment to close.
    $graceClock = [System.Diagnostics.Stopwatch]::StartNew()

    while ($unfinished.Where({ -not $_.Process.HasExited }).Count -gt 0 -and $graceClock.Elapsed -lt $stopGrace) {
        [System.Threading.Thread]::Sleep(100)
    }

    foreach ($share in $unfinished) {
        try {
            if (-not $share.Process.HasExited) {
                $share.Process.Kill($true)
                $share.Stopped = $true
            }
        }
        catch {
            $unstopped.Add("The $($share.Part) part's PowerShell$($share.Label) couldn't be stopped: $($_.Exception.Message)")
        }
    }

    $graceClock.Restart()

    while ($unfinished.Where({ -not ($_.Output.IsCompleted -and $_.Errors.IsCompleted) }).Count -gt 0 -and $graceClock.Elapsed -lt $stopGrace) {
        [System.Threading.Thread]::Sleep(100)
    }

    foreach ($share in $unfinished) {
        $share.OutputStream.Dispose()
        $share.ErrorsStream.Dispose()
    }

    # The parts not yet written are written as far as they ran, each share named that was stopped, by the gate or by
    # the interruption, before it gave its result, and each one that didn't start, so a failure shows where it started.
    if (-not $completed) {
        for ($index = $written; $index -lt $order.Count; $index++) {
            $name = $order[$index]
            [Console]::Out.WriteLine($caseParts[$name][0])

            foreach ($share in $shares[$name]) {
                if (-not $share.Process) {
                    [Console]::Out.WriteLine("The $name part's PowerShell$($share.Label) didn't start.")
                }
                else {
                    try {
                        $text = Read-ShareText -Share $share
                    }
                    catch {
                        $text = "Its output couldn't be read: $($_.Exception.Message)"
                    }

                    if ($text) {
                        [Console]::Out.WriteLine($text)
                    }

                    if ($share.Stopped -or ($share.Process.HasExited -and -not [System.IO.File]::Exists($share.Result))) {
                        [Console]::Out.WriteLine("The $name part's PowerShell$($share.Label) was stopped before it ended.")
                    }
                }
            }
        }
    }

    foreach ($share in $started) {
        $share.Process.Dispose()
    }

    try {
        [System.IO.Directory]::Delete($work, $true)
    }
    catch {
        $unstopped.Add("The gate couldn't remove $work`: $($_.Exception.Message)")
    }

    # Once the gate has run its parts, what its cleanup couldn't do fails it; where the gate was stopped, it's written
    # and the gate's own error stands.
    foreach ($problem in $unstopped) {
        if ($completed) {
            $problems.Add($problem)
        }
        else {
            [Console]::Out.WriteLine($problem)
        }
    }
}

foreach ($name in $order) {
    foreach ($problem in $partProblems[$name]) {
        $problems.Add($problem)
    }
}

$timeOrder = @($allParts | Where-Object { $partTimes.Contains($_) })

if ($timeOrder.Count -gt 0) {
    Write-Host "Each part's time: $(@($timeOrder | ForEach-Object { "$_ $($partTimes[$_].TotalSeconds.ToString('0.0', $invariant)) s" }) -join ', '); the gate's, $($gateClock.Elapsed.TotalSeconds.ToString('0.0', $invariant)) s."
}

if ($problems.Count -gt 0) {
    foreach ($problem in $problems) {
        Write-Host "  $problem"
    }

    Write-Host "The gate failed: $($problems.Count) $(if ($problems.Count -eq 1) { 'problem' } else { 'problems' })."
    exit 1
}

Write-Host 'The gate passed.'

if ($head -and @($allParts | Where-Object { $Part -cnotcontains $_ -and $counted -cnotcontains $_ }).Count -eq 0) {
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $passes)
    [System.IO.File]::AppendAllText($passes, "$head $configuration`n")
}

# The gate's own result, whatever exit code a case's commands left behind.
exit 0