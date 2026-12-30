#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs Dev-Workflows' fast gate, or with -Gate Full its full gate.

.DESCRIPTION
Runs the gate's parts and reports each one's time, each problem they find listed, and any problem failing the gate:

- Documents: every link and anchor the repository's documents give resolves, every Mermaid diagram they hold parses,
  and VERSION declares a version by the version rules, the one the changelog's newest entry names, whose X.Y.Z the module's manifest gives.
- Modules: the cases of the Dev-Workflows module's functions.
- Actions: the cases of the actions' scripts.
- Commands: the cases of the commands.
- Watcher: the cases of the CI watcher.
- Taker: the cases of the SDK taker.
- Build: the cases of the gate itself: how it runs its parts and its groups, and the parts and the groups a change
  reaches.

The full tier is the cases that each run a command or a pipeline end to end, at 20 seconds or more alone, in groups
whose cases read the same inputs. The fast gate runs every other case of every part, and the groups -Group names. The
full gate runs every case.

The documents' check runs in the gate's own PowerShell, and each other part's cases in a PowerShell of their own beside
it, a bounded number at once. A part whose cases would be the longest path runs them in shares, and each group of the
full tier runs in shares of its own, each in a PowerShell of its own. Each part's output is written whole, in the parts'
order, whichever part ends first.

The fast gate is its check map's one check, Gate, in .config/checks.json, whose items are its parts and the full tier's
groups: Invoke-AffectedSet runs the parts and the groups a change reaches, side by side in one run of the gate, and
skips one whose inputs match a recorded pass. .config/select-parts.ps1 holds which paths reach which part, and
.config/select-groups.ps1, which it runs, which paths reach which group. The check passes -Gate Full, so a run of it
whole, as on a change to its own entry, runs every case.

.PARAMETER Part
The parts it runs; every part unless named.

.PARAMETER Gate
Fast, the default, which leaves out the full tier's cases but for the groups -Group names, or Full, which runs every
case of the parts it runs. It decides a run without -Selection.

.PARAMETER Group
The full tier's groups the fast gate runs beside its parts, as a person adds them by hand.

.PARAMETER Selection
What Invoke-AffectedSet gives the check map selected: the gate's parts and the full tier's groups, each placed by its
name. It decides the run whatever -Gate says: each part named runs its cases outside the full tier, and each group
named runs beside them, or alone where no part is named.

.EXAMPLE
./build.ps1

.EXAMPLE
./build.ps1 -Part Documents

.EXAMPLE
./build.ps1 -Group Upgrade

.EXAMPLE
./build.ps1 -Gate Full
#>

[CmdletBinding(DefaultParameterSetName = 'Part')]
param(
    [Parameter(ParameterSetName = 'Part')]
    [ValidateSet('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker', 'Build', IgnoreCase = $false)]
    [string[]] $Part = @('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker', 'Build'),

    [ValidateSet('Fast', 'Full', IgnoreCase = $false)]
    [string] $Gate = 'Fast',

    [Parameter(ParameterSetName = 'Part')]
    [string[]] $Group = @(),

    [Parameter(Mandatory, ParameterSetName = 'Selection')]
    [string[]] $Selection
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$problems = [System.Collections.Generic.List[string]]::new()
Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force

$allParts = @($MyInvocation.MyCommand.Parameters['Part'].Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } | ForEach-Object { $_.ValidValues })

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
# patterns of its cases' names, beside one more share that runs the part's other cases. The full tier's cases are left
# out of each.
$partShares = @{
    Modules = @(
        , @('Remove-Leftover keeps *', 'Remove-Leftover removes *', 'Remove-Leftover prunes *')
        , @('Remove-Leftover judges *', 'Remove-Leftover reads *', 'Remove-Leftover and *', 'Remove-Leftover leaves *',
            'a landing on dev *', 'a visible *')
        , @('git, gh *', 'a pre-test''s *', 'the work *', 'a link *', 'a diagram *', 'an agent''s branch *', 'a project''s *',
            'a change *', 'Measure-WorkTime *', 'a path *')
    )
    Actions = @(
        , @('the documents'' *', 'a tip *', 'the fill *')
    )
}

# The full tier: the cases that each run a command or a pipeline end to end, at 20 seconds or more alone. Each group is
# a set of them that read the same inputs, with its part and its shares, each share by the wildcard patterns of its
# cases' names. .config/select-groups.ps1 names the same groups, in this order, with the paths that reach each.
$fullTier = [ordered]@{
    Upgrade         = @{ Part = 'Modules'; Shares = @(
            , @('the upgrade command moves a consumer''s references *')
            , @('the upgrade command moves a consumer to a candidate''s feed *')
            , @('the upgrade command restores every project *')
            , @('a pre-test restores into a folder *', 'a pre-test of a .NET tool installs *', 'a pre-test clones *')
        )
    }
    Leftover        = @{ Part = 'Modules'; Shares = @(
            , @('Remove-Leftover reads dev *')
            , @('Remove-Leftover counts a worktree''s commits saved only *', 'Remove-Leftover removes a release checkout *')
        )
    }
    Landing         = @{ Part = 'Modules'; Shares = @(
            , @('a landing rebases onto *', 'a landing brings the local dev level *')
        )
    }
    ReleasePass     = @{ Part = 'Modules'; Shares = @(, @('the release pass packs each package *')) }
    ReleasePipeline = @{ Part = 'Actions'; Shares = @(
            , @('a project with several packages *')
            , @('a project with one package *', 'the release check holds a tag *')
            , @('the release check holds a long-term line''s patch *', 'the gate''s record names *',
                'a publication goes only to a destination *')
        )
    }
    Reach           = @{ Part = 'Actions'; Shares = @(, @('a push counts *')) }
    Comparison      = @{ Part = 'Actions'; Shares = @(, @('the comparison pass packs twice *')) }
    Sync            = @{ Part = 'Commands'; Shares = @(, @('the automation sync command *')) }
    ReleaseCommand  = @{ Part = 'Commands'; Shares = @(
            , @('a release holds its release workflow *', 'a release with packages is held to the baseline *',
                'a first candidate *', 'a candidate''s dated entry *', 'a release takes the commit *')
        )
    }
}

# What the run holds: the parts whose cases outside the full tier it runs, and the groups it runs. -Selection gives the
# fast gate's parts, or the full gate's groups alone. The full gate runs every group of the parts it runs.
$groupNames = @($fullTier.Keys)

# A name given twice runs once.
$Group = @($Group | Select-Object -Unique)

# -Selection, which the affected set gives, decides the run wherever it's given, whatever -Gate says: each part it names
# runs its cases outside the full tier, and each group it names runs beside them. -Gate decides a run without it.
if ($PSCmdlet.ParameterSetName -ceq 'Selection') {
    $Selection = @($Selection | Select-Object -Unique)
    $unknown = @($Selection | Where-Object { $allParts -cnotcontains $_ -and $groupNames -cnotcontains $_ })

    if ($unknown.Count -gt 0) {
        throw "-Selection names $($unknown -join ', '), which is neither a part of the gate nor a group of the full tier: $(@($allParts) + @($groupNames) -join ', ')."
    }

    $runParts = @($Selection | Where-Object { $allParts -ccontains $_ })
    $runGroups = @($Selection | Where-Object { $groupNames -ccontains $_ })
}
else {
    $runParts = @($Part)
    $unknown = @($Group | Where-Object { $groupNames -cnotcontains $_ })

    if ($unknown.Count -gt 0) {
        throw "-Group names $($unknown -join ', '), which isn't a group of the full tier: $($groupNames -join ', ')."
    }

    if ($Gate -ceq 'Full' -and $Group.Count -gt 0) {
        throw '-Gate Full runs every group of the parts it runs, so it takes no -Group.'
    }

    $runGroups = if ($Gate -ceq 'Full') { @($groupNames | Where-Object { $runParts -ccontains $fullTier[$_].Part }) } else { @($Group) }
}

# The most PowerShells that run a part's cases at once, inside the one heavy run the gate is.
$partsAtOnce = 6

$invariant = [System.Globalization.CultureInfo]::InvariantCulture
$gateClock = [System.Diagnostics.Stopwatch]::StartNew()
$partTimes = [ordered]@{}
$partProblems = @{}
$groupParts = @($runGroups | ForEach-Object { $fullTier[$_].Part })
$order = @($caseParts.Keys | Where-Object { $runParts -contains $_ -or $groupParts -ccontains $_ })
$shares = @{}
$waiting = [System.Collections.Generic.Queue[object]]::new()

foreach ($name in $order) {
    # A part's shares: each of its groups' that the run holds, then, where the run holds the part, its named shares and
    # its other cases. Every share outside a group leaves out every group's cases, so each case runs in one share alone
    # and each of the full tier's patterns reaches the part's script, which fails on one that names no case.
    $tier = @($groupNames | Where-Object { $fullTier[$_].Part -ceq $name })
    $tierPatterns = @($tier | ForEach-Object { $fullTier[$_].Shares | ForEach-Object { $_ } })
    $named = @(if ($partShares.ContainsKey($name)) { $partShares[$name] })
    $planned = @(
        foreach ($groupName in @($runGroups | Where-Object { $tier -ccontains $_ })) {
            foreach ($share in $fullTier[$groupName].Shares) { @{ Group = $groupName; Case = @($share); Except = @() } }
        }

        if ($runParts -contains $name) {
            foreach ($share in $named) { @{ Group = $null; Case = @($share); Except = $tierPatterns } }
            @{ Group = $null; Case = @(); Except = @($named | ForEach-Object { $_ }) + $tierPatterns }
        }
    )

    $shares[$name] = @($planned | ForEach-Object {
            # A divided part's share is named in its messages by the patterns that pick its cases, and a group's share by
            # its group too, even where it's the part's one share.
            $patterns = @($(if ($_.Case.Count -gt 0) { $_.Case } else { $_.Except }) | ForEach-Object { "'$_'" }) -join ', '
            $where = if ($_.Group) { " for the $($_.Group) group's share of $patterns" } elseif ($planned.Count -eq 1) { '' } elseif ($_.Case.Count -gt 0) { " for the share of $patterns" } else { " for the share without $patterns" }
            [pscustomobject]@{ Part = $name; Case = $_.Case; Except = $_.Except; Label = $where; Process = $null; Output = $null; Errors = $null; OutputFile = $null; ErrorsFile = $null; OutputStream = $null; ErrorsStream = $null; Exited = $null; Result = $null; StartedAt = $null; Finished = $null; Held = $false; Stopped = $false; Ended = $false; Crashed = $null; FirstRun = $null }
        })
}

# The shares start in rounds across the parts, so no part's shares all start ahead of the next part's: each part's
# other cases in the first round, then its groups' shares and its named shares in their order.
$rounds = [Math]::Max(1, (@($order | ForEach-Object { $shares[$_].Count }) | Measure-Object -Maximum).Maximum)

for ($round = 0; $round -lt $rounds; $round++) {
    foreach ($name in $order) {
        $count = $shares[$name].Count

        if ($round -lt $count) {
            $waiting.Enqueue($shares[$name][($round + $count - 1) % $count])
        }
    }
}

$running = [System.Collections.Generic.List[object]]::new()
# How long a share's output may stay open once its PowerShell has ended, held by a process its cases started.
$outputGrace = [TimeSpan]::FromSeconds(10)
# How long an interrupted share has to end on its own, and then to close its output once stopped.
$stopGrace = [TimeSpan]::FromSeconds(3)
$work = Join-Path $root '.sandbox' 'tmp' "gate-$([guid]::NewGuid().ToString('N'))"
$pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })

# On Windows, makes the job each share's PowerShell runs in, which the gate's process alone holds, so the system stops
# every process in it once the gate's process ends, however it ends: a share's console is its own, so the gate's
# console closing doesn't reach it. Fails, naming why, where the system makes no such job. Elsewhere a share is on the
# gate's terminal, and it makes none.
function New-ShareJob {
    if (-not $IsWindows) { return $null }

    # The calls are defined through the runtime's own emitter, which compiles nothing. A call's failure is named in the
    # expression that reports it, before any command runs, since running a command sets the error the system keeps.
    $name = [System.Reflection.AssemblyName]::new("DevWorkflowsGate$([guid]::NewGuid().ToString('N'))")
    $assembly = [System.Reflection.Emit.AssemblyBuilder]::DefineDynamicAssembly($name, [System.Reflection.Emit.AssemblyBuilderAccess]::Run)
    $type = $assembly.DefineDynamicModule($name.Name).DefineType('DevWorkflows.GateJob', [System.Reflection.TypeAttributes]'Public, Class, Sealed, Abstract')
    $import = [System.Runtime.InteropServices.DllImportAttribute]
    $fields = [System.Reflection.FieldInfo[]] @($import.GetField('SetLastError'), $import.GetField('CharSet'), $import.GetField('EntryPoint'))
    $calls = [ordered]@{
        CreateJobObjectW         = [IntPtr], @([IntPtr], [string])
        SetInformationJobObject  = [bool], @([IntPtr], [int], [byte[]], [uint32])
        AssignProcessToJobObject = [bool], @([IntPtr], [IntPtr])
        CloseHandle              = [bool], @([IntPtr])
    }

    foreach ($call in $calls.GetEnumerator()) {
        $method = $type.DefineMethod($call.Key, [System.Reflection.MethodAttributes]'Public, Static, PinvokeImpl', $call.Value[0], [type[]] $call.Value[1])
        $method.SetImplementationFlags([System.Reflection.MethodImplAttributes]::PreserveSig)
        $method.SetCustomAttribute([System.Reflection.Emit.CustomAttributeBuilder]::new($import.GetConstructor(@([string])), @('kernel32.dll'), $fields, [object[]] @($true, [System.Runtime.InteropServices.CharSet]::Unicode, $call.Key)))
    }

    $native = $type.CreateType()
    $handle = $native::CreateJobObjectW([IntPtr]::Zero, [NullString]::Value)

    if ($handle -eq [IntPtr]::Zero) {
        throw "The gate couldn't make the job its shares run in: $([System.ComponentModel.Win32Exception]::new().Message)"
    }

    # JOBOBJECT_EXTENDED_LIMIT_INFORMATION, whose limit flags, after its two time limits, are
    # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE.
    $limits = [byte[]]::new($(if ([IntPtr]::Size -eq 8) { 144 } else { 112 }))
    [System.BitConverter]::GetBytes([uint32] 0x2000).CopyTo($limits, 16)

    if (-not $native::SetInformationJobObject($handle, 9, $limits, [uint32] $limits.Length)) {
        $reason = [System.ComponentModel.Win32Exception]::new().Message
        $null = $native::CloseHandle($handle)
        throw "The gate couldn't have the job its shares run in stop them as the gate ends: $reason"
    }

    [pscustomobject]@{ Native = $native; Handle = $handle }
}

# Starts a share of a part's cases in a PowerShell of its own, which writes their problems as JSON to a file. Its output
# and errors are copied to files as they come, so what it wrote can be read however it ends.
function Start-GateShare {
    param([Parameter(Mandatory)] [object] $Share)

    $quote = { param([string] $Text) "'" + ($Text -replace "'", "''") + "'" }
    $list = { param([string[]] $Pattern) if ($Pattern.Count -gt 0) { ($Pattern | ForEach-Object { & $quote $_ }) -join ', ' } else { '@()' } }
    $result = Join-Path $work "$($Share.Part)-$([guid]::NewGuid().ToString('N')).json"
    $script = & $quote (Join-Path $root 'tests' $caseParts[$Share.Part][1])
    $arguments = "$(if ($Share.Case.Count -gt 0) { " -Case $(& $list $Share.Case)" })$(if ($Share.Except.Count -gt 0) { " -Except $(& $list $Share.Except)" })"
    $command = @(
        '[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)'
        "`$found = @(try { & $script$arguments } catch { ""The $($Share.Part) part's cases$($Share.Label -replace '[`$""]', '`$0') stopped: `$(`$_.Exception.Message)"" })"
        "[System.IO.File]::WriteAllText($(& $quote $result), (ConvertTo-Json -InputObject @(`$found | ForEach-Object { ""`$_"" }) -Compress))"
    ) -join "`n"
    $info = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
    foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', $command) { $info.ArgumentList.Add($argument) }
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    # A console of its own, without a window, holds the code page its cases set: one console's code page is every
    # process's on it, and a .NET command writes in the one it reads as it starts, so a share beside it can't change it.
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $Share.Result = $result
    $Share.OutputFile = [System.IO.Path]::ChangeExtension($result, '.out')
    $Share.ErrorsFile = [System.IO.Path]::ChangeExtension($result, '.err')
    # A buffer of one byte writes each read straight to the file.
    $Share.OutputStream = [System.IO.FileStream]::new($Share.OutputFile, 'Create', 'Write', 'ReadWrite', 1)
    $Share.ErrorsStream = [System.IO.FileStream]::new($Share.ErrorsFile, 'Create', 'Write', 'ReadWrite', 1)

    # A share that runs once more lets its first run's process go.
    if ($Share.Process) {
        $Share.Process.Dispose()
        $Share.Process = $null
    }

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
    # A share that runs once more keeps its first start, so its time holds both runs.
    if ($null -eq $Share.StartedAt) { $Share.StartedAt = [DateTime]::UtcNow }
    $Share.Output = $Share.Process.StandardOutput.BaseStream.CopyToAsync($Share.OutputStream)
    $Share.Errors = $Share.Process.StandardError.BaseStream.CopyToAsync($Share.ErrorsStream)
    $Share.Exited = $Share.Process.WaitForExitAsync()
    $running.Add($Share)

    # The share joins the gate's job, so it ends with the gate's process.
    if ($shareJob) {
        $native = $shareJob.Native

        if (-not $native::AssignProcessToJobObject($shareJob.Handle, $Share.Process.Handle)) {
            throw "The $($Share.Part) part's PowerShell$($Share.Label) couldn't join the job that stops it as the gate ends: $([System.ComponentModel.Win32Exception]::new().Message)"
        }
    }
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

# The problems a share's result holds, or, where it gave none or gave one that can't be read, why, in Fault.
function Read-ShareResult {
    param([Parameter(Mandatory)] [object] $Share)

    if (-not [System.IO.File]::Exists($Share.Result)) {
        return [pscustomobject]@{ Problems = $null; Fault = "ended with exit code $($Share.Process.ExitCode) and gave no result." }
    }

    $json = [System.IO.File]::ReadAllText($Share.Result)

    if ([string]::IsNullOrWhiteSpace($json)) {
        return [pscustomobject]@{ Problems = $null; Fault = "ended with exit code $($Share.Process.ExitCode) and gave an empty result, $($Share.Result)." }
    }

    try {
        [pscustomobject]@{ Problems = @(ConvertFrom-Json -InputObject $json -ErrorAction Stop); Fault = $null }
    }
    catch {
        [pscustomobject]@{ Problems = $null; Fault = "ended with exit code $($Share.Process.ExitCode) and gave a result that can't be read, $($Share.Result): $($_.Exception.Message)" }
    }
}

# The lines of a text that are, or end with, the .NET runtime's bare "Stack overflow.": no frame follows them, as the
# frames it repeated follow an overflow in managed code.
function Select-BareOverflow {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $lines = @($Text -split '\r?\n')

    for ($index = 0; $index -lt $lines.Count; $index++) {
        $framed = $index + 1 -lt $lines.Count -and $lines[$index + 1] -match '^(\s*Repeat(ed)? \d+ times:|\s+at )'

        if ($lines[$index].TrimEnd() -match '(^\s*|: )Stack overflow\.$' -and -not $framed) {
            $lines[$index].Trim()
        }
    }
}

# The lines that show a share failed beside the .NET runtime's bare stack overflow alone, as docs/verification.md's
# "The .NET runtime's bare stack overflow" sets out: its own, where it gave no result and no case failed before the
# crash, or its problems', where each one shows it. A share that passed, or found a problem of another kind, gives none.
function Get-RuntimeCrash {
    param([Parameter(Mandatory)] [object] $Share)

    $result = Read-ShareResult -Share $Share

    if ($null -eq $result.Problems) {
        # A case that failed before the crash, which its line in the share's output names, fails the share at once.
        $text = Read-ShareText -Share $Share

        if ($text -notmatch '(?m)^  FAIL ') {
            Select-BareOverflow -Text $text
        }
    }
    elseif ($result.Problems.Count -gt 0 -and @($result.Problems | Where-Object { @(Select-BareOverflow -Text "$_").Count -eq 0 }).Count -eq 0) {
        foreach ($problem in $result.Problems) { Select-BareOverflow -Text "$problem" }
    }
}

# Names a share that runs once more after the .NET runtime's bare stack overflow, with the lines that showed it.
function Get-RerunNotice {
    param([Parameter(Mandatory)] [object] $Share, [switch] $Waiting)

    "The $($Share.Part) part's PowerShell$($Share.Label) $(if ($Waiting) { 'was waiting to run' } else { 'ran' }) once more, after the .NET runtime's bare stack overflow in its first run: $($Share.Crashed -join ' | ')"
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
        # A share that ran once more gives its first run's output too, so nothing that run found is lost.
        if ($share.Crashed) {
            if ($share.FirstRun) {
                foreach ($line in $share.FirstRun -split '\r?\n') {
                    Write-Host $line
                }
            }

            Write-Host (Get-RerunNotice -Share $share)

            # In GitHub Actions, it's a warning in the run's summary too, so a run that passed after it is found.
            if ($env:GITHUB_ACTIONS -eq 'true') {
                Write-Host "::warning title=The .NET runtime's bare stack overflow::$((Get-RerunNotice -Share $share).Replace('%', '%25').Replace("`r", '%0D').Replace("`n", '%0A'))"
            }
        }

        Write-ShareText -Share $share

        if ($share.Held) {
            $found.Add("The $Name part's PowerShell$($share.Label) ended, and a process its cases started still held its output open $($outputGrace.TotalSeconds) s later.")
        }

        $result = Read-ShareResult -Share $share

        if ($result.Fault) {
            $found.Add("The $Name part's PowerShell$($share.Label) $($result.Fault)")
        }
        else {
            # A problem two shares find, such as a full-tier pattern that names no case, which each share leaves out, is
            # the part's once.
            foreach ($problem in $result.Problems) {
                if (-not $found.Contains("$problem")) { $found.Add("$problem") }
            }
        }
    }

    $partTimes[$Name] = [TimeSpan]::FromTicks(($shares[$Name] | ForEach-Object { $_.Process.ExitTime.ToUniversalTime().Ticks } | Measure-Object -Maximum).Maximum - ($shares[$Name] | ForEach-Object { $_.StartedAt.Ticks } | Measure-Object -Minimum).Minimum)
    $partProblems[$Name] = @($found)
}

$shareJob = New-ShareJob
$null = New-Item -ItemType Directory -Force -Path $work
$written = 0
$completed = $false

try {
    # The shares start first, so the documents' check runs beside them.
    Start-WaitingShare

    if ($runParts -contains 'Documents') {
        $documentClock = [System.Diagnostics.Stopwatch]::StartNew()
        # The instructions are read where they're installed, so they link into Dev-Workflows at their release alone. A
        # template's links are placeholders, which name nothing to check.
        $documentCheck = Test-DocumentLink -Root $root -Repository 'AlonSoft-net/Dev-Workflows' -Release "v$version" -PinnedPath 'instructions/project.md', 'instructions/machine.md', '.claude/skills', '.claude/agents' -Exclude '.git', '.sandbox', 'node_modules', 'templates'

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
                    $null = $running.Remove($share)
                    # A share that failed beside the .NET runtime's bare stack overflow alone runs once more, and its second
                    # run's result is the share's.
                    $crash = @(if (-not $share.Held -and $null -eq $share.Crashed) { Get-RuntimeCrash -Share $share })

                    if ($crash.Count -gt 0) {
                        $share.Crashed = $crash
                        $share.FirstRun = Read-ShareText -Share $share
                        $share.Finished = $null
                        $waiting.Enqueue($share)
                    }
                    else {
                        $share.Ended = $true
                    }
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
    # A share still running, as when the gate is interrupted, has a moment to end on its own, and is then stopped with
    # every process it started. An interruption doesn't reach it, since its console is its own, so it runs none of its
    # own cleanup, and the scratch its cases made stays in .sandbox/tmp for the cleanup. Its output then has a moment
    # to close.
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
                    # A share waiting to run once more holds its first run's output, and one that ran once more gives its
                    # first run's before its second's.
                    $again = $waiting.Contains($share)

                    if ($share.Crashed -and -not $again) {
                        if ($share.FirstRun) {
                            [Console]::Out.WriteLine($share.FirstRun)
                        }

                        [Console]::Out.WriteLine((Get-RerunNotice -Share $share))
                    }

                    try {
                        $text = Read-ShareText -Share $share
                    }
                    catch {
                        $text = "Its output couldn't be read: $($_.Exception.Message)"
                    }

                    if ($text) {
                        [Console]::Out.WriteLine($text)
                    }

                    if ($again) {
                        [Console]::Out.WriteLine((Get-RerunNotice -Share $share -Waiting))
                    }
                    elseif ($share.Stopped -or ($share.Process.HasExited -and -not [System.IO.File]::Exists($share.Result))) {
                        [Console]::Out.WriteLine("The $name part's PowerShell$($share.Label) was stopped before it ended.")
                    }
                }
            }
        }
    }

    foreach ($share in $started) {
        $share.Process.Dispose()
    }

    # Closing the job stops every process left in it, as one a share's cases started that outlived the share.
    if ($shareJob) {
        $native = $shareJob.Native

        if (-not $native::CloseHandle($shareJob.Handle)) {
            $unstopped.Add("The gate couldn't close the job its shares ran in: $([System.ComponentModel.Win32Exception]::new().Message)")
        }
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

# The gate's own result, whatever exit code a case's commands left behind.
exit 0