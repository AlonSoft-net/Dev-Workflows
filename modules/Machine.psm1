# The machine a session works on: its check, the runs shown in windows of their own, and the heavy runs that wait
# for room on it.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Checks.psm1')
Import-Module (Join-Path $PSScriptRoot 'Watch.psm1')

$manifestFile = Join-Path $PSScriptRoot 'Dev-Workflows.psd1'

# The machine has room while its processors were busy less than this share of a reading's pause, on average, and at
# least this share of its physical memory is available, or this much where the share is more.
$roomProcessorBusy = 0.75
$roomMemoryShare = 0.25
$roomMemoryEnough = 4GB

# What a heavy run reads of the machine: its load, the pause between two readings of it, and the time. A test replaces
# them in the module's scope, so no case depends on the machine's load or the clock.
$roomReadings = @{
    Pause   = { Start-Sleep -Seconds 5 }
    Load    = { Read-MachineLoad }
    Stagger = { Start-Sleep -Seconds (5 * (Get-Random -Minimum 0 -Maximum 4)) }
    Now     = { [datetime]::UtcNow }
}

# How often a heavy run that waits for room says again that it waits, so its log grows well inside the 15 minutes the
# work watchdog reads a visible run's log as still.
$roomWaitReminder = [timespan]::FromMinutes(5)

# The environment variable a heavy run sets while it runs, so a heavy run nested in it, in its process or in a process
# it starts, starts at once rather than wait on the load it makes itself.
$heavyRunVariable = 'DEV_WORKFLOWS_HEAVY_RUN'

# Text quoted as a PowerShell string literal.
function ConvertTo-QuotedLiteral {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    "'" + ($Text -replace "'", "''") + "'"
}

# The name of the project a directory is in: the folder of its repository's main working tree, or the directory's own
# where it's in no repository.
function Get-ProjectName {
    param([Parameter(Mandatory)] [string] $Directory)

    $mainWorkingTree = $null

    if (Get-Command -Name git -CommandType Application -ErrorAction SilentlyContinue) {
        $listed = Invoke-GitCommand -Path $Directory -Arguments 'worktree', 'list', '--porcelain'

        if ($listed.Code -eq 0) {
            $mainWorkingTree = @($listed.Output | Where-Object { $_ -like 'worktree *' } | Select-Object -First 1) -replace '^worktree ', ''
        }
    }

    Split-Path -Leaf $(if ($mainWorkingTree) { $mainWorkingTree } else { $Directory })
}

function Start-VisibleRun {
    <#
    .SYNOPSIS
    Runs a long command in a window of its own, titled with its project and what it is, so its progress shows as it
    happens.

    .DESCRIPTION
    Opens a PowerShell window that runs the command in the working directory, shows its output live and keeps a copy
    of it in the log. When the command ends, the window adds a closing line to the log, writes the command's exit code
    to the log's path with .exit added, and closes. The caller waits for the exit file rather than for the window.

    The window names the project the working directory is in, so a machine that several projects share shows whose
    run each window is. Its title is the project's name and the run's title, as in "Forma: Gate on 4d36708e". Its
    opening line adds the time the run started, with its offset from UTC, and the working directory. The project's
    name is the folder of the repository's main working tree, so a run in a linked worktree names the project too.
    Outside a repository, it's the directory's own name.

    The command's exit code is the one it exits with; otherwise $LASTEXITCODE as the command left it, the code of the
    last native command or script it ran, where that isn't 0; otherwise 1 where an error stopped a statement in it or
    its last statement failed, and 0 otherwise.

    An error that stops a statement, as a command that isn't found, a throw or a .NET method's exception, stops the
    whole command and fails the run, wherever it's raised below the command, in a script the command runs too, unless
    a try or a trap in the command handles it. It does so whatever $ErrorActionPreference the command sets. The rest of
    the command doesn't run, so cleanup that must run belongs in a finally. A native command whose failure
    $PSNativeCommandUseErrorActionPreference makes stop the command, where $ErrorActionPreference is Stop, stops it
    that way too, and gives the run its own code. The log shows the error with its script stack trace, which names the
    script and the line that raised it.

    A non-terminating error, as Write-Error's, fails the run only where the command's last statement writes it: where
    that statement runs a cmdlet that writes it, as Write-Error or Get-Item on a path that doesn't exist, or a function
    that writes it through $PSCmdlet.WriteError. It fails the run there even where the cmdlet silences it, as with
    -ErrorAction SilentlyContinue. One written in any other way, inside a script, a function or a script block,
    Invoke-HeavyRun's included, leaves the run passing, so a script that fails through such an error exits with a code,
    or throws, to fail the run. Where the command sets $ErrorActionPreference to Stop, a non-terminating error stops
    the command and fails the run, as an error that stops a statement does.

    The command runs in a PowerShell of its own with the Dev-Workflows module imported, so it can wait for room on the
    machine through Invoke-HeavyRun. Starting a run removes the log and the exit file an earlier run left.

    Each run writes a record for the work watchdog in the runs folder of the watch folder in the machine's
    Dev-Workflows home: its project, title and log, its window's process and that process's start, and the session that
    started it. The window removes the record as it writes the exit file, so Watch-Work reads a run whose log hasn't
    grown in fifteen minutes, or whose process ended without its exit file, as a stall.

    On a platform without console windows, and with -Hidden, the run goes on in the background, its output in the log
    alone.

    .PARAMETER Title
    What the run is, shown after the project's name as the window's title, and in its opening and closing lines.

    .PARAMETER Command
    The PowerShell command to run.

    .PARAMETER Log
    The file the run's output is kept in.

    .PARAMETER WorkingDirectory
    The directory the command runs in.

    .PARAMETER Hidden
    Runs the command without a window.

    .PARAMETER DevWorkflowsHome
    The machine's Dev-Workflows home, whose watch folder holds the run's record.

    .EXAMPLE
    Start-VisibleRun -Title 'Gate on 4d36708e' -Command 'Invoke-HeavyRun { ./build.ps1 }' -Log .sandbox/logs/gate.log
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string] $Title,
        [Parameter(Mandatory)] [string] $Command,
        [Parameter(Mandatory)] [string] $Log,
        [string] $WorkingDirectory = (Get-Location).Path,
        [switch] $Hidden,
        [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows')
    )

    $logPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Log)
    $exitPath = "$logPath.exit"
    $directory = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($WorkingDirectory)

    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        throw "The working directory $directory doesn't exist."
    }

    $project = Get-ProjectName -Directory $directory
    $shownTitle = "${project}: $Title"
    $recordPath = Get-VisibleRunRecordPath -DevWorkflowsHome $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DevWorkflowsHome)

    if (-not $PSCmdlet.ShouldProcess($directory, "Run '$Command' in a window titled '$shownTitle', its output kept in $logPath")) {
        return
    }

    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $logPath)
    Remove-Item -LiteralPath $logPath, $exitPath -Force -ErrorAction SilentlyContinue

    # The command runs in a PowerShell of its own, so an exit in it ends that PowerShell alone and gives the run its
    # exit code. Otherwise that PowerShell exits with the command's $LASTEXITCODE, or with 1 where its last statement
    # failed or an error stopped it. The catch makes an error that stops a statement, as a command that isn't found,
    # stop the whole command, however deeply its script blocks nest it, since PowerShell otherwise goes on to the next
    # statement and leaves $? true in the script block's caller. It writes the error as PowerShell writes an uncaught
    # one, with the script stack trace, since the error's own position can be the outermost command it stopped, as
    # where it passed through Invoke-HeavyRun. The exit keeps the code of a native command that
    # $PSNativeCommandUseErrorActionPreference turned into the error.
    $pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
    $inner = @"
Import-Module $(ConvertTo-QuotedLiteral $manifestFile)
`$global:LASTEXITCODE = 0
try {
$Command
`$commandSucceeded = `$?
}
catch {
    `$Host.UI.WriteErrorLine((`$_ | Out-String).TrimEnd())
    `$Host.UI.WriteErrorLine(`$_.ScriptStackTrace)
    `$commandSucceeded = `$false
}
exit `$(if (`$global:LASTEXITCODE) { `$global:LASTEXITCODE } elseif (`$commandSucceeded) { 0 } else { 1 })
"@
    $innerEncoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($inner))
    $logLiteral = ConvertTo-QuotedLiteral $logPath
    $titleLiteral = ConvertTo-QuotedLiteral $shownTitle
    $directoryLiteral = ConvertTo-QuotedLiteral $directory
    $exitPartLiteral = ConvertTo-QuotedLiteral "$exitPath.part"

    # The window's console reads and writes UTF-8, so a program's UTF-8 output keeps its characters, in the window and in
    # the log, and the run's PowerShell, which shares the console, writes UTF-8 too.
    $script = @"
try { `$Host.UI.RawUI.WindowTitle = $titleLiteral } catch { }
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new(`$false)
Set-Location -LiteralPath $directoryLiteral
`$started = [datetime]::UtcNow
'== {0}, started {1} in {2}' -f $titleLiteral, [DateTimeOffset]::Now.ToString('yyyy-MM-dd HH:mm:ss zzz', [cultureinfo]::InvariantCulture), $directoryLiteral | Tee-Object -FilePath $logLiteral
`$global:LASTEXITCODE = 0

try {
    & $(ConvertTo-QuotedLiteral $pwsh) -NoProfile -NonInteractive -OutputFormat Text -EncodedCommand $innerEncoded *>&1 | Tee-Object -FilePath $logLiteral -Append
    `$code = `$LASTEXITCODE
}
catch {
    `$_ | Out-String | Tee-Object -FilePath $logLiteral -Append
    `$code = 1
}

`$outcome = if (`$code -eq 0) { 'passed' } else { "failed (`$code)" }
'== {0}: {1} after {2:hh\:mm\:ss}' -f $titleLiteral, `$outcome, ([datetime]::UtcNow - `$started) | Tee-Object -FilePath $logLiteral -Append
[System.IO.File]::WriteAllText($exitPartLiteral, "`$code")
Move-Item -LiteralPath $exitPartLiteral -Destination $(ConvertTo-QuotedLiteral $exitPath) -Force
Remove-Item -LiteralPath $(ConvertTo-QuotedLiteral $recordPath) -Force -ErrorAction Ignore
"@

    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($script))
    $arguments = '-NoProfile', '-EncodedCommand', $encoded

    $process = if ($IsWindows) {
        Start-Process -FilePath $pwsh -ArgumentList $arguments -WindowStyle $(if ($Hidden) { 'Hidden' } else { 'Normal' }) -PassThru
    }
    else {
        Start-Process -FilePath $pwsh -ArgumentList $arguments -RedirectStandardOutput '/dev/null' -PassThru
    }

    try {
        Write-VisibleRunRecord -Path $recordPath -Project $project -Title $Title -Log $logPath -ProcessId $process.Id
    }
    catch {
        throw "The run started, in process $($process.Id), its output kept in $logPath, and its record for the work watchdog couldn't be written: $($_.Exception.Message)"
    }

    [pscustomobject]@{ Log = $logPath; ExitPath = $exitPath; ProcessId = $process.Id; Record = $recordPath }
}

# The machine's load: its processors' idle and total time since it started, in ticks, and its physical memory
# available and in all, in bytes. Fails, naming why, on a system other than Windows and Linux or where a reading fails.
function Read-MachineLoad {
    if ($IsWindows) {
        if (-not ('DevWorkflows.MachineLoad' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace DevWorkflows
{
    public static class MachineLoad
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct MemoryStatus
        {
            public uint Length;
            public uint MemoryLoad;
            public ulong TotalPhysical;
            public ulong AvailablePhysical;
            public ulong TotalPageFile;
            public ulong AvailablePageFile;
            public ulong TotalVirtual;
            public ulong AvailableVirtual;
            public ulong AvailableExtendedVirtual;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetSystemTimes(out long idle, out long kernel, out long user);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);

        // The processors' idle and total time, where the kernel's time holds the idle time, then the physical memory
        // available and in all.
        public static double[] Read()
        {
            long idle, kernel, user;

            if (!GetSystemTimes(out idle, out kernel, out user))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "GetSystemTimes failed");
            }

            var status = new MemoryStatus { Length = (uint)Marshal.SizeOf<MemoryStatus>() };

            if (!GlobalMemoryStatusEx(ref status))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "GlobalMemoryStatusEx failed");
            }

            return new double[] { idle, kernel + user, status.AvailablePhysical, status.TotalPhysical };
        }
    }
}
'@
        }

        $reading = [DevWorkflows.MachineLoad]::Read()

        return [pscustomobject]@{ ProcessorIdle = $reading[0]; ProcessorTotal = $reading[1]; MemoryAvailable = $reading[2]; MemoryTotal = $reading[3] }
    }

    if ($IsLinux) {
        # The first line sums every processor: user, nice, system, idle, iowait, irq, softirq and steal, where the
        # guests' time is already in user and nice. A processor waiting on input or output is idle.
        $processor = @((Get-Content -LiteralPath '/proc/stat' -TotalCount 1 -ErrorAction Stop) -split '\s+')

        if ($processor[0] -cne 'cpu' -or $processor.Count -lt 9) {
            throw "/proc/stat's first line, '$($processor -join ' ')', gives no processors' time."
        }

        $times = @($processor[1..8] | ForEach-Object { [double]::Parse($_, [cultureinfo]::InvariantCulture) })
        $memory = @{}

        foreach ($line in Get-Content -LiteralPath '/proc/meminfo' -ErrorAction Stop) {
            if ($line -match '^(?<name>MemTotal|MemAvailable):\s+(?<kilobytes>\d+) kB$') {
                $memory[$Matches['name']] = [double]::Parse($Matches['kilobytes'], [cultureinfo]::InvariantCulture) * 1024
            }
        }

        if (-not $memory.ContainsKey('MemTotal') -or -not $memory.ContainsKey('MemAvailable')) {
            throw '/proc/meminfo gives no MemTotal or no MemAvailable.'
        }

        return [pscustomobject]@{
            ProcessorIdle   = $times[3] + $times[4]
            ProcessorTotal  = ($times | Measure-Object -Sum).Sum
            MemoryAvailable = $memory['MemAvailable']
            MemoryTotal     = $memory['MemTotal']
        }
    }

    throw "The tooling reads the machine's load on Windows and Linux alone, and this system is $([System.Runtime.InteropServices.RuntimeInformation]::OSDescription)."
}

# The machine's room between a load read before a pause and one read after it: the share of the pause its processors
# were busy, the memory available after it and the memory a heavy run starts at, in bytes, and whether it has room for
# one. Fails, naming why, where the readings can't tell.
function Measure-MachineRoom {
    param([Parameter(Mandatory)] [psobject] $Earlier, [Parameter(Mandatory)] [psobject] $Later)

    $total = $Later.ProcessorTotal - $Earlier.ProcessorTotal
    $idle = $Later.ProcessorIdle - $Earlier.ProcessorIdle

    if ($total -le 0 -or $idle -lt 0 -or $idle -gt $total) {
        throw "The processors' time read as $idle idle of $total between two readings, which gives no load."
    }

    if ($Later.MemoryTotal -le 0 -or $Later.MemoryAvailable -lt 0) {
        throw "The memory read as $($Later.MemoryAvailable) available of $($Later.MemoryTotal), which gives no share."
    }

    $processorBusy = 1 - $idle / $total
    $memoryNeeded = [Math]::Min($roomMemoryEnough, $Later.MemoryTotal * $roomMemoryShare)

    [pscustomobject]@{
        ProcessorBusy   = $processorBusy
        MemoryAvailable = $Later.MemoryAvailable
        MemoryNeeded    = $memoryNeeded
        HasRoom         = $processorBusy -lt $roomProcessorBusy -and $Later.MemoryAvailable -ge $memoryNeeded
    }
}

# The processors' share and the memory a reading gave, and where a run starts, as a wait's line says them.
function Format-MachineRoom {
    param([Parameter(Mandatory)] [psobject] $Room)

    [string]::Format([cultureinfo]::InvariantCulture, 'its processors were {0:0%} busy, where a run starts under {1:0%}, and {2:0.0} GB of its memory is available, where a run starts at {3:0.0} GB', $Room.ProcessorBusy, $roomProcessorBusy, $Room.MemoryAvailable / 1GB, $Room.MemoryNeeded / 1GB)
}

# Waits until the machine has room for a heavy run, reading its load across each pause. It says why it waits as the
# wait starts, and again every five minutes while it lasts. A run that waited reads the machine again after a random 0,
# 5, 10 or 15 seconds, and starts where it still has room, so runs that waited together mostly start apart. Where the
# load can't be read, it says why and waits no more.
function Wait-MachineRoom {
    $startedWaiting = & $roomReadings.Now
    $lastSaid = $null
    $confirming = $false

    try {
        $earlier = & $roomReadings.Load

        while ($true) {
            & $roomReadings.Pause
            $later = & $roomReadings.Load
            $room = Measure-MachineRoom -Earlier $earlier -Later $later

            if ($room.HasRoom -and $null -eq $lastSaid) {
                return
            }

            if ($room.HasRoom -and $confirming) {
                Write-Host "The machine has room after $([int]((& $roomReadings.Now) - $startedWaiting).TotalSeconds) seconds, so the run starts."
                return
            }

            if ($room.HasRoom) {
                & $roomReadings.Stagger
                $confirming = $true
                $earlier = & $roomReadings.Load
                continue
            }

            $confirming = $false

            $now = & $roomReadings.Now

            if ($null -eq $lastSaid) {
                Write-Host "The machine is short, so this run waits for room: $(Format-MachineRoom -Room $room)."
                $lastSaid = $now
            }
            elseif ($now - $lastSaid -ge $roomWaitReminder) {
                Write-Host "The run still waits for room after $([int][Math]::Floor(($now - $startedWaiting).TotalMinutes)) minutes: $(Format-MachineRoom -Room $room)."
                $lastSaid = $now
            }

            $earlier = $later
        }
    }
    catch {
        Write-Host "The machine's load can't be read, so the run starts without waiting for room: $($_.Exception.Message)"
    }
}

function Invoke-HeavyRun {
    <#
    .SYNOPSIS
    Runs a heavy run once the machine has room for it.

    .DESCRIPTION
    A heavy run is one that loads the machine: a gate, a whole test project, a browser suite, or anything that starts
    database servers, browsers or an emulator. The run starts once the machine has room: its processors busy under
    three-quarters of a five-second reading, and at least a quarter of its memory available, or 4 GB where a quarter is
    more. While the machine is short, the run waits, and says why as the wait starts and again every five minutes. A
    run that waited reads the machine again after a random 0, 5, 10 or 15 seconds once it finds room, and starts where
    it still has room, so runs that waited together mostly start apart.
    Where the load can't be read, the run starts at once and says why.

    A heavy run nested in another, in its process or in a process it starts, starts at once, since the load it would
    wait on is the outer run's. The outer run marks itself through the environment variable DEV_WORKFLOWS_HEAVY_RUN
    while it runs.

    The run's output is the command's, and $LASTEXITCODE is left as the command left it.

    .PARAMETER Command
    The run.

    .EXAMPLE
    Invoke-HeavyRun { ./build.ps1 }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)] [scriptblock] $Command)

    $outer = [Environment]::GetEnvironmentVariable($heavyRunVariable)

    if (-not $outer) {
        Wait-MachineRoom
    }

    Set-Item -LiteralPath "Env:$heavyRunVariable" -Value '1'

    try {
        & $Command
    }
    finally {
        # PowerShell passes $null to .NET as an empty string, so an unset mark is removed rather than set again.
        if ($null -eq $outer) { Remove-Item -LiteralPath "Env:$heavyRunVariable" -ErrorAction Ignore }
        else { Set-Item -LiteralPath "Env:$heavyRunVariable" -Value $outer }
    }
}

# A number of seconds as the checks write it, with one decimal, whatever the machine's culture.
function Format-Second {
    param([Parameter(Mandatory)] [double] $Seconds)

    [Math]::Abs($Seconds).ToString('0.0', [cultureinfo]::InvariantCulture)
}

function Test-Machine {
    <#
    .SYNOPSIS
    Checks the machine before a gate: its clock, its free disk, and the processes and containers earlier runs left.

    .DESCRIPTION
    Returns one result for each check, which Write-CheckResult writes, so a fault of the machine is found before the
    gate rather than hunted as a bug in it:

    - Clock: the machine's clock against a server's, read from the Date its HTTP answer carries.
    - Docker: with -Docker or -Container, that Docker's engine answers, and its clock against the machine's.
    - Disk: the space free on the volume the path is on.
    - Processes: with -Process, that no process of those names runs.
    - Containers: with -Container, that no Docker container of those names exists, running or stopped.

    A clock reading allows for how long the reading took, and a server's Date for the second it's rounded to, so a
    clock fails only where it's certainly further off than the skew allowed.

    .PARAMETER Process
    The names of the processes the project's runs start, which a gate needs gone; wildcards match.

    .PARAMETER Container
    The names of the Docker containers the project's runs make; wildcards match.

    .PARAMETER Docker
    Checks Docker's engine and its clock, for a project whose runs use Docker.

    .PARAMETER Path
    A path on the volume the gate writes to.

    .PARAMETER MinimumFreeSpace
    The free space, in bytes, the gate needs on that volume.

    .PARAMETER MaximumClockSkew
    How far apart, in seconds, a clock may be from the machine's.

    .PARAMETER ClockReference
    The server the machine's clock is read against; empty leaves the machine's clock unchecked.

    .EXAMPLE
    Write-CheckResult -Title 'The machine' -Result (Test-Machine -Process 'MyApp.Host' -Container 'myapp-test-*')
    #>
    [CmdletBinding()]
    param(
        [string[]] $Process = @(),
        [string[]] $Container = @(),
        [switch] $Docker,
        [string] $Path = (Get-Location).Path,
        [long] $MinimumFreeSpace = 10GB,
        [double] $MaximumClockSkew = 1,
        [AllowEmptyString()] [string] $ClockReference = 'https://www.google.com'
    )

    if ($ClockReference) {
        $server = ([uri] $ClockReference).Host
        $lowest = [double]::MinValue
        $highest = [double]::MinValue
        $problem = $null

        # Each reading bounds how far the server's clock is from the machine's, allowing for the time the reading took
        # and the second the server's Date is rounded down to. A cache's Date only lags the server's clock, so the
        # bounds are the highest any reading gives.
        foreach ($reading in 1..3) {
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            $before = [DateTimeOffset]::UtcNow

            try {
                $response = Invoke-WebRequest -Uri $ClockReference -Method Head -SkipHttpErrorCheck -TimeoutSec 30 -ErrorAction Stop
            }
            catch {
                $problem = "$server's time couldn't be read: $($_.Exception.Message)"
                break
            }

            $half = $watch.Elapsed.TotalSeconds / 2
            $date = @($response.Headers['Date'])[0]

            if (-not $date) {
                $problem = "$server answered without a Date"
                break
            }

            $offset = ([DateTimeOffset]::ParseExact($date, 'r', [cultureinfo]::InvariantCulture) - $before.AddSeconds($half)).TotalSeconds
            $lowest = [Math]::Max($lowest, $offset - $half)
            $highest = [Math]::Max($highest, $offset + 1 + $half)
        }

        if ($problem) {
            New-CheckResult -Check 'Clock' -Holds $false -Detail $problem
        }
        elseif ($lowest -gt $MaximumClockSkew) {
            New-CheckResult -Check 'Clock' -Holds $false -Detail "The machine's clock is at least $(Format-Second $lowest) s behind $server's"
        }
        elseif ($highest -lt -$MaximumClockSkew) {
            New-CheckResult -Check 'Clock' -Holds $false -Detail "The machine's clock is at least $(Format-Second $highest) s ahead of $server's"
        }
        else {
            New-CheckResult -Check 'Clock' -Holds $true -Detail "The machine's clock is within $(Format-Second $MaximumClockSkew) s of $server's"
        }
    }

    $dockerAnswers = $false

    if ($Docker -or $Container) {
        if (-not (Get-Command -Name docker -ErrorAction SilentlyContinue)) {
            New-CheckResult -Check 'Docker' -Holds $false -Detail "Docker isn't installed"
        }
        else {
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            $before = [DateTimeOffset]::UtcNow
            $answered = Invoke-NativeCommand -Command docker -Arguments 'info', '--format', '{{.SystemTime}}'
            $half = $watch.Elapsed.TotalSeconds / 2
            $text = $answered.Text
            $time = [DateTimeOffset]::MinValue
            $isTime = $answered.Code -eq 0 -and [DateTimeOffset]::TryParse($text, [cultureinfo]::InvariantCulture,
                [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref] $time)

            if (-not $isTime) {
                New-CheckResult -Check 'Docker' -Holds $false -Detail "Docker's engine doesn't answer: $text"
            }
            else {
                $dockerAnswers = $true
                $offset = ($time - $before.AddSeconds($half)).TotalSeconds

                if ([Math]::Abs($offset) - $half -gt $MaximumClockSkew) {
                    $direction = if ($offset -gt 0) { 'ahead of' } else { 'behind' }
                    New-CheckResult -Check 'Docker' -Holds $false -Detail "Docker's clock is $(Format-Second $offset) s $direction the machine's"
                }
                else {
                    New-CheckResult -Check 'Docker' -Holds $true -Detail "Docker's engine answers, its clock within $(Format-Second $MaximumClockSkew) s of the machine's"
                }
            }
        }
    }

    $fullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    $volume = [System.IO.DriveInfo]::GetDrives() | Where-Object { $fullPath.StartsWith($_.RootDirectory.FullName, $comparison) -and $_.IsReady } |
        Sort-Object -Property { $_.RootDirectory.FullName.Length } -Descending | Select-Object -First 1

    if (-not $volume) {
        New-CheckResult -Check 'Disk' -Holds $false -Detail "The volume $fullPath is on couldn't be read"
    }
    else {
        $free = ($volume.AvailableFreeSpace / 1GB).ToString('0.0', [cultureinfo]::InvariantCulture)
        $needed = ($MinimumFreeSpace / 1GB).ToString('0.0', [cultureinfo]::InvariantCulture)
        New-CheckResult -Check 'Disk' -Holds ($volume.AvailableFreeSpace -ge $MinimumFreeSpace) -Detail "$free GB free on $($volume.RootDirectory.FullName), of the $needed GB a gate needs"
    }

    if ($Process) {
        $running = @(Get-Process -Name $Process -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID } | Sort-Object -Property Id)
        $detail = if ($running) { "Running: $(($running | ForEach-Object { "$($_.ProcessName) ($($_.Id))" }) -join ', ')" } else { "None of $($Process -join ', ') runs" }
        New-CheckResult -Check 'Processes' -Holds ($running.Count -eq 0) -Detail $detail
    }

    if ($Container -and $dockerAnswers) {
        $listed = Invoke-NativeCommand -Command docker -Arguments 'ps', '--all', '--format', '{{.Names}}'

        if ($listed.Code -ne 0) {
            New-CheckResult -Check 'Containers' -Holds $false -Detail "Docker's containers couldn't be listed: $($listed.Text)"
        }
        else {
            $names = @($listed.Output | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            $left = @($names | Where-Object { $name = $_; @($Container | Where-Object { $name -like $_ }).Count -gt 0 } | Sort-Object)
            $detail = if ($left) { "Left: $($left -join ', ')" } else { "None of $($Container -join ', ') exists" }
            New-CheckResult -Check 'Containers' -Holds ($left.Count -eq 0) -Detail $detail
        }
    }
}

Export-ModuleMember -Function Start-VisibleRun, Invoke-HeavyRun, Test-Machine
