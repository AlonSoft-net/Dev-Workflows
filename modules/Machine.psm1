# The machine a session works on: its check, the runs shown in windows of their own, and the run slots heavy runs
# share.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Checks.psm1')

$manifestFile = Join-Path $PSScriptRoot 'Dev-Workflows.psd1'

# The machine's number of regular run slots, and the automatic slot after them, which a run on that count takes once
# the regular ones are held, it has waited the automatic slot's wait, and the machine has room.
$runSlotCount = 3
$automaticSlot = 4
$automaticSlotWait = [timespan]::FromSeconds(60)

# The machine has room while its processors were busy less than this share of the wait, on average, and at least this
# share of its physical memory is available.
$roomProcessorBusy = 0.75
$roomMemoryAvailable = 0.25

# What the run slots read of the machine: the time, the pause between a waiting run's attempts, and the machine's load.
# A test replaces them in the module's scope, so no case depends on the machine's clock or load.
$slotReadings = @{
    Now   = { [datetime]::UtcNow }
    Pause = { Start-Sleep -Seconds 1 }
    Load  = { Read-MachineLoad }
}

# The global variable that lists the run slots a runspace holds, each with the lock it holds open, so a run nested in
# one, as a script the holder calls, runs in that slot rather than take a second one. The runspace's global scope keeps
# it while a script imports the module again, and each runspace has its own.
$heldSlotsVariable = 'DevWorkflowsHeldRunSlots'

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

    The command runs in a PowerShell of its own with the Dev-Workflows module imported, so it can hold one of the
    machine's run slots through Invoke-HeavyRun. Starting a run removes the log and the exit file an earlier run left.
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

    .EXAMPLE
    Start-VisibleRun -Title 'Gate on 4d36708e' -Command 'Invoke-HeavyRun { ./build.ps1 }' -Log .sandbox/logs/gate.log
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string] $Title,
        [Parameter(Mandatory)] [string] $Command,
        [Parameter(Mandatory)] [string] $Log,
        [string] $WorkingDirectory = (Get-Location).Path,
        [switch] $Hidden
    )

    $logPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Log)
    $exitPath = "$logPath.exit"
    $directory = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($WorkingDirectory)

    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        throw "The working directory $directory doesn't exist."
    }

    $shownTitle = "$(Get-ProjectName -Directory $directory): $Title"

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
"@

    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($script))
    $arguments = '-NoProfile', '-EncodedCommand', $encoded

    $process = if ($IsWindows) {
        Start-Process -FilePath $pwsh -ArgumentList $arguments -WindowStyle $(if ($Hidden) { 'Hidden' } else { 'Normal' }) -PassThru
    }
    else {
        Start-Process -FilePath $pwsh -ArgumentList $arguments -RedirectStandardOutput '/dev/null' -PassThru
    }

    [pscustomobject]@{ Log = $logPath; ExitPath = $exitPath; ProcessId = $process.Id }
}

# A run slots' folder in full, read from PowerShell's location, since .NET reads a relative path from the process's
# directory.
function Resolve-RunSlotDirectory {
    param([Parameter(Mandatory)] [string] $Directory)

    [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Directory)))
}

# The run slots this runspace holds, as its global variable lists them: each slot's folder, its number and its lock.
function Get-HeldRunSlot {
    $variable = Get-Variable -Name $heldSlotsVariable -Scope Global -ErrorAction Ignore

    if ($variable) {
        @($variable.Value)
    }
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

# Whether the machine has room for the automatic slot, from a load read at least the wait before and one read now:
# its processors were busy less than three-quarters of the time between them, and a quarter of its memory is available
# now. Fails, naming why, where the readings can't tell.
function Test-MachineRoom {
    param([Parameter(Mandatory)] [psobject] $Earlier, [Parameter(Mandatory)] [psobject] $Later)

    $total = $Later.ProcessorTotal - $Earlier.ProcessorTotal
    $idle = $Later.ProcessorIdle - $Earlier.ProcessorIdle

    if ($total -le 0 -or $idle -lt 0 -or $idle -gt $total) {
        throw "The processors' time read as $idle idle of $total between two readings, which gives no load."
    }

    if ($Later.MemoryTotal -le 0 -or $Later.MemoryAvailable -lt 0) {
        throw "The memory read as $($Later.MemoryAvailable) available of $($Later.MemoryTotal), which gives no share."
    }

    (1 - $idle / $total) -lt $roomProcessorBusy -and ($Later.MemoryAvailable / $Later.MemoryTotal) -ge $roomMemoryAvailable
}

# Takes the run slot of a number in a folder where it's free, holding its lock open and naming its holder beside it.
# Nothing where another holds it.
function Lock-RunSlot {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [int] $Number)

    try {
        $lock = [System.IO.FileStream]::new((Join-Path $Directory "slot-$Number.lock"), [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    }
    catch [System.IO.IOException] {
        return
    }

    $holderPath = Join-Path $Directory "slot-$Number.json"
    $holder = [ordered]@{ ProcessId = $PID; Directory = (Get-Location).Path; Started = [datetime]::UtcNow.ToString('o') }

    try {
        [System.IO.File]::WriteAllText($holderPath, ($holder | ConvertTo-Json -Compress))
    }
    catch {
        $lock.Dispose()
        throw
    }

    $held = @(Get-HeldRunSlot | Where-Object { $_.Lock.CanRead }) + [pscustomobject]@{ Directory = $Directory; Number = $Number; Lock = $lock }
    Set-Variable -Name $heldSlotsVariable -Scope Global -Value $held

    [pscustomobject]@{ Number = $Number; Nested = $false; Lock = $lock; HolderPath = $holderPath }
}

# The number of a slot this runspace holds in a folder, through a lock it holds open. Nothing otherwise.
function Find-HeldRunSlot {
    param([Parameter(Mandatory)] [string] $Directory)

    $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }

    foreach ($holding in Get-HeldRunSlot) {
        # A lock opened to read and write reads only while it's open, so a lock closed without Exit-RunSlot is skipped.
        if ($holding.Lock.CanRead -and [string]::Equals($holding.Directory, $Directory, $comparison)) {
            return $holding.Number
        }
    }
}

function Enter-RunSlot {
    <#
    .SYNOPSIS
    Takes one of the machine's run slots once one is free, and holds it until Exit-RunSlot frees it.

    .DESCRIPTION
    Every project on the machine takes its slots in one folder, so no more heavy runs go at once than the machine has
    slots. A slot is a lock file held open, which the system frees however its holder ends, beside a file that names
    the holder: its process, its directory and when it took the slot. While every slot is held, the call waits, and says
    once what holds them.

    On the default count, the call takes one of the machine's three regular slots, or the fourth once all three hold:
    the three are held, the call has waited 60 seconds, and the machine has room. The machine has room where, over the
    last 60 seconds of the wait, its processors were less than three-quarters busy on average, and at least a quarter
    of its physical memory is available. The call reads both on Windows and Linux, and each time it would take the
    fourth slot. On any other system, or where a reading fails, the machine has no room, and the call says so once and
    waits for a regular slot.

    A run nested in one that holds a slot in the same runspace, as a script the holder calls, runs in that slot and
    takes no second one, and Exit-RunSlot leaves the slot held for the run it's nested in. The runspace's global
    variable DevWorkflowsHeldRunSlots lists the slots it holds, with the lock each holds open, so a script that imports
    the module again finds them, and a slot whose object a script drops can stay held until its process ends. A run in
    another runspace, as a thread job's, or in a process of its own, takes a slot of its own.

    .PARAMETER Count
    The number of run slots the maintainer approved, of which the call takes the lowest free one, and never the fourth
    under its conditions. When omitted, the call takes one of the machine's three, or the fourth under its conditions.

    .PARAMETER Directory
    The folder the machine's run slots are in.

    .OUTPUTS
    The slot taken, which Exit-RunSlot frees. Its Number is the slot's number, and Nested holds where it's the slot of
    the run this one is nested in.

    .EXAMPLE
    $ErrorActionPreference = 'Stop'
    $PSNativeCommandUseErrorActionPreference = $true
    $slot = Enter-RunSlot
    try {
        docker compose up --detach
        docker compose run --rm tests
    }
    finally {
        try { docker compose down }
        finally { Exit-RunSlot $slot }
    }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 64)] [int] $Count = $runSlotCount,
        [string] $Directory = (Join-Path $HOME '.dev-workflows' 'slots')
    )

    $Directory = Resolve-RunSlotDirectory $Directory
    $null = New-Item -ItemType Directory -Force -Path $Directory -ErrorAction Stop

    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        throw "The run slots' folder $Directory isn't a folder, so no run slot can be taken there."
    }

    $nestedIn = Find-HeldRunSlot -Directory $Directory

    if ($nestedIn) {
        Write-Host "Running in run slot $nestedIn, which the run this one is nested in holds."

        return [pscustomobject]@{ Number = $nestedIn; Nested = $true; Lock = $null; HolderPath = $null }
    }

    # A run given a count takes the lowest free slot up to it. One on the default count takes the automatic slot
    # once the regular ones are held, it has waited the automatic slot's wait, and the machine has room.
    $takesAutomaticSlot = -not $PSBoundParameters.ContainsKey('Count')
    # Whether the run still reads the machine's load, which it stops for the rest of its wait once a reading fails.
    $readsLoad = $takesAutomaticSlot
    # The loads read while the run waits, each with its time, from the newest read at least the wait before the latest.
    $loads = [System.Collections.Generic.List[object]]::new()
    $hasSaidWaiting = $false

    # The lowest free slot up to the count, which the run takes and holds. Nothing where every one is held.
    $lockRegularSlot = {
        for ($number = 1; $number -le $Count; $number++) {
            $slot = Lock-RunSlot -Directory $Directory -Number $number

            if ($slot) {
                Write-Host "Holding run slot $number."

                return $slot
            }
        }
    }

    while ($true) {
        $slot = & $lockRegularSlot

        if ($slot) {
            return $slot
        }

        if ($readsLoad) {
            $now = & $slotReadings.Now
            $hasRoom = $false

            try {
                $loads.Add([pscustomobject]@{ At = $now; Load = (& $slotReadings.Load) })

                while ($loads.Count -gt 2 -and ($now - $loads[1].At) -ge $automaticSlotWait) {
                    $loads.RemoveAt(0)
                }

                $hasRoom = $loads.Count -ge 2 -and ($now - $loads[0].At) -ge $automaticSlotWait -and (Test-MachineRoom -Earlier $loads[0].Load -Later $loads[$loads.Count - 1].Load)
            }
            catch {
                # The machine has no room where its load can't be read, so the run reads it no more and waits for a
                # regular slot.
                $readsLoad = $false
                Write-Host "The machine's load can't be read, so this run waits for a regular slot: $($_.Exception.Message)"
            }

            if ($hasRoom) {
                # A regular slot freed while the load was read goes before the automatic slot.
                $slot = & $lockRegularSlot

                if ($slot) {
                    return $slot
                }

                $slot = Lock-RunSlot -Directory $Directory -Number $automaticSlot

                if ($slot) {
                    Write-Host "Holding run slot $automaticSlot, since the regular slots are held, this run has waited $($automaticSlotWait.TotalSeconds) seconds, and the machine has room."

                    return $slot
                }
            }
        }

        if (-not $hasSaidWaiting) {
            $listed = if ($takesAutomaticSlot) { $automaticSlot } else { $Count }
            $holders = foreach ($held in Get-RunSlot -Count $listed -Directory $Directory | Where-Object Held) {
                if ($held.ProcessId) { "slot $($held.Slot) by process $($held.ProcessId) in $($held.Directory)" } else { "slot $($held.Slot)" }
            }

            $automatic = if ($readsLoad) { " It takes slot $automaticSlot once it has waited $($automaticSlotWait.TotalSeconds) seconds, where the machine has room." } else { '' }
            Write-Host "Every $(if ($takesAutomaticSlot) { 'regular ' })run slot is held, so this run waits for one: $($holders -join '; ').$automatic"
            $hasSaidWaiting = $true
        }

        & $slotReadings.Pause
    }
}

function Exit-RunSlot {
    <#
    .SYNOPSIS
    Frees a run slot Enter-RunSlot took.

    .DESCRIPTION
    A slot of the run this one is nested in stays held, for that run to free.

    .PARAMETER Slot
    The slot, as Enter-RunSlot gave it.

    .EXAMPLE
    Exit-RunSlot $slot
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)] [psobject] $Slot)

    # A slot an earlier release's Enter-RunSlot took carries no Nested, and is freed as one taken.
    if ($Slot.PSObject.Properties['Nested'] -and $Slot.Nested) {
        return
    }

    $remaining = @(Get-HeldRunSlot | Where-Object { $_.Lock.CanRead -and -not [object]::ReferenceEquals($_.Lock, $Slot.Lock) })

    if ($remaining.Count -gt 0) {
        Set-Variable -Name $heldSlotsVariable -Scope Global -Value $remaining
    }
    else {
        Remove-Variable -Name $heldSlotsVariable -Scope Global -ErrorAction Ignore
    }

    Remove-Item -LiteralPath $Slot.HolderPath -Force -ErrorAction SilentlyContinue
    $Slot.Lock.Dispose()
}

function Get-RunSlot {
    <#
    .SYNOPSIS
    Lists the machine's run slots: whether each is held, and by which process, from which directory, since when.

    .DESCRIPTION
    A holder's start is given in the machine's time, with its offset from UTC, as a visible run's opening line gives
    it.

    .PARAMETER Count
    The number of run slots listed, such as the number the maintainer approved. When omitted, the machine's three and
    the fourth a run takes where the machine has room are listed.

    .PARAMETER Directory
    The folder the machine's run slots are in.

    .EXAMPLE
    Get-RunSlot
    #>
    [CmdletBinding()]
    param(
        [ValidateRange(1, 64)] [int] $Count = $automaticSlot,
        [string] $Directory = (Join-Path $HOME '.dev-workflows' 'slots')
    )

    $Directory = Resolve-RunSlotDirectory $Directory

    for ($number = 1; $number -le $Count; $number++) {
        $lockPath = Join-Path $Directory "slot-$number.lock"
        $isHeld = $false

        if (Test-Path -LiteralPath $lockPath) {
            try {
                [System.IO.FileStream]::new($lockPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None).Dispose()
            }
            catch [System.IO.IOException] {
                $isHeld = $true
            }
        }

        # A slot's holder file is read only while its lock is held, since a holder that ended without freeing it
        # leaves the file behind. A held slot whose file can't be read, or lacks a field, has no holder named.
        $holder = $null

        if ($isHeld) {
            try {
                $file = [System.IO.File]::ReadAllText((Join-Path $Directory "slot-$number.json")) | ConvertFrom-Json
                $holder = [pscustomobject]@{
                    ProcessId = $file.ProcessId
                    Directory = $file.Directory
                    Started   = ([DateTimeOffset]$file.Started).ToLocalTime()
                }
            }
            catch {
                $holder = $null
            }
        }

        [pscustomobject]@{
            Slot      = $number
            Held      = $isHeld
            ProcessId = if ($holder) { $holder.ProcessId } else { $null }
            Directory = if ($holder) { $holder.Directory } else { $null }
            Started   = if ($holder) { $holder.Started } else { $null }
        }
    }
}

function Invoke-HeavyRun {
    <#
    .SYNOPSIS
    Runs a heavy run once one of the machine's run slots is free, holding the slot until the run ends.

    .DESCRIPTION
    A heavy run is one that loads the machine: a gate, a whole test project, a browser suite, or anything that starts
    database servers, browsers or an emulator. Every project on the machine takes its slots in one folder, so no more
    heavy runs go at once than the machine has slots. A slot is a lock file the run holds open, which the system frees
    however the run ends. While every slot is held, the run waits, and says once what holds them. On the default count,
    the run takes the fourth slot under its conditions, as Enter-RunSlot sets out. A heavy run nested in another in the
    same runspace runs in the other's slot.

    The run's output is the command's, and $LASTEXITCODE is left as the command left it.

    .PARAMETER Command
    The run.

    .PARAMETER Count
    The number of run slots the maintainer approved, of which the run takes the lowest free one, and never the fourth
    under its conditions. When omitted, the run takes one of the machine's three, or the fourth under its conditions.

    .PARAMETER Directory
    The folder the machine's run slots are in.

    .EXAMPLE
    Invoke-HeavyRun { ./build.ps1 }

    .EXAMPLE
    Invoke-HeavyRun -Count 5 { ./build.ps1 }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [scriptblock] $Command,
        [ValidateRange(1, 64)] [int] $Count = $runSlotCount,
        [string] $Directory = (Join-Path $HOME '.dev-workflows' 'slots')
    )

    # The count reaches Enter-RunSlot only where it was given, so a run on the default count can take the fourth slot.
    $slotArguments = @{ Directory = $Directory }

    if ($PSBoundParameters.ContainsKey('Count')) {
        $slotArguments.Count = $Count
    }

    $slot = Enter-RunSlot @slotArguments

    try {
        & $Command
    }
    finally {
        Exit-RunSlot -Slot $slot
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

Export-ModuleMember -Function Start-VisibleRun, Enter-RunSlot, Exit-RunSlot, Get-RunSlot, Invoke-HeavyRun, Test-Machine
