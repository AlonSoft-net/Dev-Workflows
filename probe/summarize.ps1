#Requires -Version 7.6
# Writes the measurement's tables as Markdown: each trial with the load it saw, and each mode's median, P10 and P90.
param([Parameter(Mandatory)] [string] $Results)
$ErrorActionPreference = 'Stop'
$data = Get-Content $Results -Raw | ConvertFrom-Json

# The nearest-rank percentile of the values given.
function Get-Percentile([double[]] $Values, [double] $Percent) {
    $sorted = $Values | Sort-Object
    $sorted[[Math]::Max(0, [Math]::Ceiling($Percent / 100 * $sorted.Count) - 1)]
}

"## Machine"
""
"$($data.Machine.Os); image $($data.Machine.Image); $($data.Machine.Processor); $($data.Machine.Processors) processors; synthetic load share $($data.Machine.LoadShare)"
""
"Measured demand: " + (($data.Measured | ForEach-Object { $_.Runs ? "$($_.Operation), as the engine measured it over $($_.Runs) runs: $($_.Processors) processors, $($_.MemoryMb) MB" : "$($_.Operation) run $($_.Run) $($_.Share)" }) -join '; ')
foreach ($kind in 'check', 'batch') {
    $field = $kind -eq 'check' ? 'WaitMs' : 'MakespanMs'
    ""
    "## $kind ($field)"
    ""
    "| Pair | Mode | $field | Busy before | Busy during | Load share | After load ends (ms) | Check share | Room | Most at once |"
    "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"
    foreach ($trial in $data.Trials | Where-Object Kind -eq $kind) {
        $after = $kind -eq 'check' ? $trial.StartedAfterLoadMs : $trial.EndedAfterLoadMs
        $shares = $kind -eq 'check' ? $trial.Share : ($trial.Shares -join ', ')
        "| $($trial.Pair) | $($trial.Mode) | $($trial.$field) | $($trial.BusyBefore) | $($trial.BusyDuring) | $($trial.LoadShare) | $after | $shares | $($trial.Room) | $($trial.MostAtOnce) |"
    }
    ""
    "| Mode | Count | Median | P10 | P90 |"
    "| --- | --- | --- | --- | --- |"
    foreach ($mode in 'admission', 'heavy') {
        [double[]] $values = @($data.Trials | Where-Object { $_.Kind -eq $kind -and $_.Mode -eq $mode } | ForEach-Object { $_.$field })
        if ($values.Count -gt 0) {
            "| $mode | $($values.Count) | $(Get-Percentile $values 50) | $(Get-Percentile $values 10) | $(Get-Percentile $values 90) |"
        }
    }
}
$said = @($data.Trials | Where-Object { $_.Kind -eq 'check' -and $_.Mode -eq 'admission' -and $_.Said })
if ($said.Count -gt 0) {
    ""
    "## What admission said in the check trials"
    ""
    foreach ($trial in $said) { "- Pair $($trial.Pair): $(($trial.Said -replace '\s+', ' ').Trim())" }
}
$ramps = @($data.Trials | Where-Object Kind -eq 'ramp')
if ($ramps.Count -gt 0) {
    ""
    "## A ramping check, then a burning one a second later (ms from the ramping check's ask)"
    ""
    "| Pair | Mode | Busy before | Load share | Ramp work | Burn asked | Burn work | Overlap | Burn said |"
    "| --- | --- | --- | --- | --- | --- | --- | --- | --- |"
    foreach ($trial in $ramps) {
        "| $($trial.Pair) | $($trial.Mode) | $($trial.BusyBefore) | $($trial.LoadShare) | $($trial.RampStartedMs)-$($trial.RampEndedMs) | $($trial.BurnAskedMs) | $($trial.BurnStartedMs)-$($trial.BurnEndedMs) | $($trial.OverlapMs) | $(($trial.BurnSaid -replace '\s+', ' ').Trim()) |"
    }
}
if ($data.OneX) {
    ""
    "## The 1.x case"
    ""
    $data.OneX.PSObject.Properties | ForEach-Object { "- $($_.Name): $($_.Value)" }
}
