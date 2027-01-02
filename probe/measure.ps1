#Requires -Version 7.6
# Measures admission against 1.x's Invoke-HeavyRun, one mode at a time, in pairs whose order alternates:
# - a small measured check's wait, under a load of the share given, or the machine's own where it's 0;
# - a batch of small checks' makespan, under the same load, with the most whose work ran at once while the load ran,
#   which admission keeps within the room the load leaves;
# - a ramping check, which sleeps before its work, then a burning check a second later, under a load of the share given
#   with -RampLoadShare, beside which the two checks' demands don't both fit: admission holds the burning check until
#   the ramping one ends, so their work never overlaps;
# - the 1.x case: an Invoke-HeavyRun holding half the processors, beside which a measured check that doesn't fit waits
#   until it ends, and one that fits starts at once. It holds the share given with -OneXShare: at 0.8, over the
#   three-quarters under which admission lets a run alone on the machine start whatever its demand.
# Each workload's output is checked before its time counts. Writes every trial, with the load it saw, as JSON.
# With -Workload documents, the small check is the engine's own documents check of the repository, whose demand the
# engine measures on its first runs, and -LoadShare 0 gives the check trials the greatest load beside which that demand
# fits, with a tenth to spare.
param(
    [Parameter(Mandatory)] [string] $Output,
    [int] $CheckPairs = 5,
    [int] $BatchPairs = 3,
    [int] $RampPairs = 3,
    [double] $RampLoadShare = 0.5,
    [int] $Batch = 6,
    [double] $LoadShare = 0.8,
    [int] $CheckLoadMilliseconds = 40000,
    [int] $BatchLoadMilliseconds = 60000,
    [switch] $SkipOneX,
    [double] $OneXShare = 0.8,
    [double] $BigShare = 0.75,
    [ValidateSet('duty', 'documents')] [string] $Workload = 'duty'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$suffix = $IsWindows ? '.exe' : ''
$program = "$root/engine/artifacts/bin/AlonSoft.DevWorkflows/release/dev-workflows$suffix"
$probe = "$root/engine/artifacts/bin/AlonSoft.DevWorkflows.Tests.Probe/release/AlonSoft.DevWorkflows.Tests.Probe$suffix"
$pwsh = (Get-Process -Id $PID).Path
$work = Join-Path $root '.sandbox/admission-measure'
Remove-Item $work -Recurse -Force -ErrorAction Ignore
New-Item -ItemType Directory "$work/runs" | Out-Null
$env:DEV_WORKFLOWS_MACHINE_STORE = "$work/machine.db"
Remove-Item Env:DEV_WORKFLOWS_HEAVY_RUN -ErrorAction Ignore
$processors = [Environment]::ProcessorCount
$checkMilliseconds = 3000
$smallProcessors = 0.4
$bigProcessors = $BigShare * $processors
$rampProcessors = 0.4 * $processors
$rampDelayMilliseconds = 2000
$invariant = [cultureinfo]::InvariantCulture

if ($IsWindows) {
    Add-Type -Namespace Measure -Name Times -MemberDefinition '[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool GetSystemTimes(out long idle, out long kernel, out long user);'
}

function Read-ProcessorTimes {
    if ($IsWindows) {
        $idle = 0L; $kernel = 0L; $user = 0L
        if (-not [Measure.Times]::GetSystemTimes([ref]$idle, [ref]$kernel, [ref]$user)) { throw 'GetSystemTimes failed.' }
        return [pscustomobject]@{ Idle = [double]$idle; Total = [double]($kernel + $user) }
    }
    $fields = @((Get-Content /proc/stat -TotalCount 1) -split '\s+')[1..8] | ForEach-Object { [double]$_ }
    [pscustomobject]@{ Idle = $fields[3] + $fields[4]; Total = ($fields | Measure-Object -Sum).Sum }
}

function Measure-Busy($Earlier, $Later) {
    [Math]::Round(1 - ($Later.Idle - $Earlier.Idle) / ($Later.Total - $Earlier.Total), 3)
}

function Read-BusyNow {
    $earlier = Read-ProcessorTimes
    Start-Sleep -Seconds 1
    Measure-Busy $earlier (Read-ProcessorTimes)
}

function Format-Number([double] $Value) { $Value.ToString($invariant) }

function Start-Check([string] $Mode, [string] $Operation, [string] $Name, [double] $Processors, [int] $Milliseconds = $checkMilliseconds, [int] $Delay = 0) {
    $kind = $Operation -eq 'documents.check' ? 'documents' : 'duty'
    Start-Process -FilePath $pwsh -PassThru -NoNewWindow -ArgumentList @(
        '-NoProfile', '-File', "$PSScriptRoot/check.ps1", $Mode, $Operation, "$work/runs/$Name", $Milliseconds, (Format-Number $Processors), $Delay, '-Workload', $kind)
}

# The demand the engine measured for the operation: the largest share of the processors its recorded runs kept busy.
function Read-MeasuredDemand([string] $Operation) {
    $query = "select max(1.0 * processor_time_ticks / wall_time_ticks), max(peak_memory_bytes), count(*) from operation_demand where operation = ?"
    $read = python3 -c "import sqlite3, sys; print(*sqlite3.connect(sys.argv[1]).execute(sys.argv[2], (sys.argv[3],)).fetchone())" $env:DEV_WORKFLOWS_MACHINE_STORE $query $Operation
    if ($LASTEXITCODE -ne 0) { throw "The machine store's demand for $Operation couldn't be read." }
    $processors, $memory, $runs = $read -split ' '
    [pscustomobject]@{ Operation = $Operation; Processors = [Math]::Round([double]$processors, 3); MemoryMb = [Math]::Round([double]$memory / 1MB, 1); Runs = [int]$runs }
}

# The check's times, once its exit code and its work are as asked: it ran its whole wall time, and kept busy no more
# than twice the processors it was to, and at least a tenth of them, which a machine already busy may leave it.
# A documents check's processor time isn't read, and it passes, as it does in the gate.
function Read-Check([string] $Name, [double] $Processors) {
    $report = "$work/runs/$Name"
    $check = Get-Content "$report.check.json" -Raw | ConvertFrom-Json
    if ($check.ExitCode -ne 0) { throw "Check $Name exited with $($check.ExitCode): $($check.Said)" }
    $started, $ended, $ticks = (Get-Content $report -Raw).Trim() -split ' ' | ForEach-Object { [long]$_ }
    if ($check.Operation -eq 'documents.check') {
        return [pscustomobject]@{ Asked = $check.Asked; Started = $started; Ended = $ended; WaitMs = $started - $check.Asked; Share = $null; Said = $check.Said }
    }

    $share = ($ticks / 10000) / ($ended - $started)
    if ($ended - $started -lt $checkMilliseconds -or $share -gt $Processors * 2 + 0.1 -or $share -lt $Processors / 10) {
        throw "Check $Name kept $share processors busy for $($ended - $started) ms, where it was to keep $Processors for $checkMilliseconds ms."
    }
    [pscustomobject]@{ Asked = $check.Asked; Started = $started; Ended = $ended; WaitMs = $started - $check.Asked; Share = [Math]::Round($share, 2); Said = $check.Said }
}

function Start-Load([string] $Name, [int] $Milliseconds, [double] $Share = $LoadShare) {
    if ($Share -le 0) { return $null }
    $report = "$work/runs/$Name"
    $load = Start-Process -FilePath $probe -PassThru -NoNewWindow -ArgumentList 'duty', $report, $Milliseconds, (Format-Number ($Share * $processors))
    while (-not (Test-Path "$report.started")) { Start-Sleep -Milliseconds 50 }
    # The load's readings settle before a check asks.
    Start-Sleep -Seconds 5
    [pscustomobject]@{ Process = $load; Report = $report; Share = $Share }
}

function Complete-Load($Load) {
    if ($null -eq $Load) { return $null }
    if (-not $Load.Process.WaitForExit(180000)) { $Load.Process.Kill(); throw "The load $($Load.Report) ran on." }
    $started, $ended, $ticks = (Get-Content $Load.Report -Raw).Trim() -split ' ' | ForEach-Object { [long]$_ }
    $share = ($ticks / 10000) / ($ended - $started) / $processors
    # A batch that overruns the machine takes processors from the load, so it may keep less than its share.
    if ($share -gt $Load.Share + 0.05 -or $share -lt $Load.Share - 0.2) { throw "The load kept $share of the processors busy, where it was to keep $($Load.Share)." }
    [pscustomobject]@{ Started = $started; Ended = $ended; Share = [Math]::Round($share, 3) }
}

function Wait-Checks($Checks) {
    foreach ($check in $Checks) {
        if (-not $check.WaitForExit(300000)) { $check.Kill($true); throw 'A check ran on for five minutes.' }
    }
}

$machine = [pscustomobject]@{
    Os = [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
    Image = "$env:ImageOS $env:ImageVersion".Trim()
    Processor = $IsWindows ? (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim() : ((Select-String -Path /proc/cpuinfo -Pattern '^model name\s*:\s*(.*)$' | Select-Object -First 1).Matches.Groups[1].Value)
    Processors = $processors
    LoadShare = $LoadShare
}

# Each operation's demand, measured on the machine as it is before the trials.
$measured = foreach ($run in 1..2) {
    foreach ($operation in @(
            @{ Name = 'example.small'; Processors = $smallProcessors; Delay = 0 }, @{ Name = 'example.big'; Processors = $bigProcessors; Delay = 0 }
            @{ Name = 'example.ramp'; Processors = $rampProcessors; Delay = $rampDelayMilliseconds }, @{ Name = 'example.burn'; Processors = $rampProcessors; Delay = 0 })) {
        $name = "measure-$($operation.Name)-$run"
        Wait-Checks @(Start-Check admission $operation.Name $name $operation.Processors -Delay $operation.Delay)
        $check = Read-Check $name $operation.Processors
        [pscustomobject]@{ Operation = $operation.Name; Run = $run; Share = $check.Share }
    }
}

# The documents check stands for the small check, with the demand the engine measured for it on its first runs, and
# the load, where none is given, is the greatest beside which that demand fits with a tenth to spare.
$small = 'example.small'
if ($Workload -eq 'documents') {
    $small = 'documents.check'
    foreach ($run in 1..3) { Wait-Checks @(Start-Check admission $small "measure-documents-$run" 1) }
    $documentsDemand = Read-MeasuredDemand $small
    $smallProcessors = $documentsDemand.Processors
    $measured = @($measured) + @($documentsDemand)
    if ($LoadShare -le 0) {
        $LoadShare = [Math]::Round([Math]::Min(0.95, 1 - 1.1 * $smallProcessors / $processors), 3)
        $machine.LoadShare = $LoadShare
    }
}

$trials = [System.Collections.Generic.List[object]]::new()
foreach ($pair in ($CheckPairs -gt 0 ? 1..$CheckPairs : @())) {
    $modes = $pair % 2 -eq 1 ? @('admission', 'heavy') : @('heavy', 'admission')
    foreach ($mode in $modes) {
        $name = "check-$pair-$mode"
        $load = Start-Load "$name-load" $CheckLoadMilliseconds
        $busyBefore = Read-BusyNow
        $times = Read-ProcessorTimes
        Wait-Checks @(Start-Check $mode $small $name $smallProcessors)
        $busyDuring = Measure-Busy $times (Read-ProcessorTimes)
        $loadRun = Complete-Load $load
        $check = Read-Check $name $smallProcessors
        $trials.Add([pscustomobject]@{
            Kind = 'check'; Pair = $pair; Mode = $mode; WaitMs = $check.WaitMs; Share = $check.Share; BusyBefore = $busyBefore; BusyDuring = $busyDuring
            LoadShare = $loadRun.Share; StartedAfterLoadMs = $null -eq $loadRun ? $null : $check.Started - $loadRun.Ended; Said = $check.Said
        })
    }
}

# The room the load leaves for small checks: how many fit, each under what is free beside the load and those before it.
$smallDemand = $Workload -eq 'documents' ? $smallProcessors : ($measured | Where-Object Operation -eq 'example.small' | Measure-Object -Property Share -Maximum).Maximum
$room = 0
while ($LoadShare -gt 0 -and ($room + 1) * $smallDemand -lt $processors * (1 - $LoadShare)) { $room++ }

# The most checks whose work ran at once while the load ran.
function Measure-MostAtOnce($Checks, $LoadRun) {
    if ($null -eq $LoadRun) { return $null }
    $instants = @($LoadRun.Started) + @($Checks | Where-Object { $_.Started -ge $LoadRun.Started -and $_.Started -lt $LoadRun.Ended } | ForEach-Object Started)
    ($instants | ForEach-Object { $at = $_; @($Checks | Where-Object { $_.Started -le $at -and $at -lt $_.Ended }).Count } | Measure-Object -Maximum).Maximum
}

foreach ($pair in ($BatchPairs -gt 0 ? 1..$BatchPairs : @())) {
    $modes = $pair % 2 -eq 1 ? @('admission', 'heavy') : @('heavy', 'admission')
    foreach ($mode in $modes) {
        $name = "batch-$pair-$mode"
        $load = Start-Load "$name-load" $BatchLoadMilliseconds
        $busyBefore = Read-BusyNow
        $times = Read-ProcessorTimes
        Wait-Checks @(1..$Batch | ForEach-Object { Start-Check $mode $small "$name-$_" $smallProcessors })
        $busyDuring = Measure-Busy $times (Read-ProcessorTimes)
        $loadRun = Complete-Load $load
        $checks = 1..$Batch | ForEach-Object { Read-Check "$name-$_" $smallProcessors }
        $first = ($checks.Asked | Measure-Object -Minimum).Minimum
        $last = ($checks.Ended | Measure-Object -Maximum).Maximum
        $trials.Add([pscustomobject]@{
            Kind = 'batch'; Pair = $pair; Mode = $mode; MakespanMs = $last - $first; BusyBefore = $busyBefore; BusyDuring = $busyDuring
            LoadShare = $loadRun.Share; EndedAfterLoadMs = $null -eq $loadRun ? $null : $last - $loadRun.Ended
            WaitsMs = @($checks.WaitMs); Shares = @($checks.Share); Room = $room; MostAtOnce = Measure-MostAtOnce $checks $loadRun
            Starts = @($checks | Sort-Object Started | ForEach-Object { $_.Started - $first }); Ends = @($checks | Sort-Object Started | ForEach-Object { $_.Ended - $first })
        })
    }
}

foreach ($pair in ($RampPairs -gt 0 ? 1..$RampPairs : @())) {
    $modes = $pair % 2 -eq 1 ? @('admission', 'heavy') : @('heavy', 'admission')
    foreach ($mode in $modes) {
        $name = "ramp-$pair-$mode"
        $load = Start-Load "$name-load" 30000 $RampLoadShare
        $busyBefore = Read-BusyNow
        $ramping = Start-Check $mode example.ramp "$name-ramp" $rampProcessors -Delay $rampDelayMilliseconds
        Start-Sleep -Seconds 1
        Wait-Checks @((Start-Check $mode example.burn "$name-burn" $rampProcessors), $ramping)
        $loadRun = Complete-Load $load
        $ramp = Read-Check "$name-ramp" $rampProcessors
        $burn = Read-Check "$name-burn" $rampProcessors
        $trials.Add([pscustomobject]@{
            Kind = 'ramp'; Pair = $pair; Mode = $mode; BusyBefore = $busyBefore; LoadShare = $loadRun.Share
            RampStartedMs = $ramp.Started - $ramp.Asked; RampEndedMs = $ramp.Ended - $ramp.Asked; BurnAskedMs = $burn.Asked - $ramp.Asked
            BurnStartedMs = $burn.Started - $ramp.Asked; BurnEndedMs = $burn.Ended - $ramp.Asked
            OverlapMs = [Math]::Max(0, [Math]::Min($ramp.Ended, $burn.Ended) - [Math]::Max($ramp.Started, $burn.Started)); BurnSaid = $burn.Said
        })
    }
}

$oneX = $null
if (-not $SkipOneX) {
    # A 1.x heavy run holding its share of the processors for 30 s, then a big measured check and a small one through
    # admission.
    $heavy = Start-Check heavy example.heavy 'onex-heavy' ($processors * $OneXShare) 30000
    $heavy.Dispose()
    $heavyReport = "$work/runs/onex-heavy"
    while (-not (Test-Path "$heavyReport.started")) { Start-Sleep -Milliseconds 50 }
    Start-Sleep -Seconds 3
    $busyBefore = Read-BusyNow
    $big = Start-Check admission example.big 'onex-big' $bigProcessors
    Wait-Checks @(Start-Check admission $small 'onex-small' $smallProcessors)
    Wait-Checks @($big)
    while (-not (Test-Path "$heavyReport.check.json")) { Start-Sleep -Milliseconds 100 }
    $heavyStarted, $heavyEnded, $heavyTicks = (Get-Content $heavyReport -Raw).Trim() -split ' ' | ForEach-Object { [long]$_ }
    $heavyShare = ($heavyTicks / 10000) / ($heavyEnded - $heavyStarted) / $processors
    if ([Math]::Abs($heavyShare - $OneXShare) -gt 0.08) { throw "The 1.x run kept $heavyShare of the processors busy, where it was to keep $OneXShare." }
    $smallCheck = Read-Check 'onex-small' $smallProcessors
    $bigCheck = Read-Check 'onex-big' $bigProcessors
    $oneX = [pscustomobject]@{
        HeavyShare = [Math]::Round($heavyShare, 3); HeavyMs = $heavyEnded - $heavyStarted; BusyBefore = $busyBefore
        SmallWaitMs = $smallCheck.WaitMs; SmallStartedBeforeHeavyEnded = $smallCheck.Started -lt $heavyEnded
        BigWaitMs = $bigCheck.WaitMs; BigStartedAfterHeavyEndedMs = $bigCheck.Started - $heavyEnded
        BigWaitedUntilHeavyEnded = $bigCheck.Started -ge $heavyEnded - 1000
        BigSaid = $bigCheck.Said
    }
}

[pscustomobject]@{ Machine = $machine; Measured = @($measured); Trials = $trials; OneX = $oneX } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $Output
