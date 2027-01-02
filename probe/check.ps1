#Requires -Version 7.6
# One check: the probe sleeping the delay given, then keeping the processors given busy for the milliseconds given, run
# through admission or through 1.x's Invoke-HeavyRun, outside any heavy run. Writes when it asked, once the tooling it asks through is loaded, its exit
# code and what it said, to "<report>.check.json"; the probe writes when its work started and ended to the report.
param(
    [Parameter(Mandatory)] [ValidateSet('admission', 'heavy')] [string] $Mode,
    [Parameter(Mandatory)] [string] $Operation,
    [Parameter(Mandatory)] [string] $Report,
    [Parameter(Mandatory)] [int] $Milliseconds,
    [Parameter(Mandatory)] [string] $Processors,
    [int] $DelayMilliseconds = 0
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$suffix = $IsWindows ? '.exe' : ''
$program = "$root/engine/artifacts/bin/AlonSoft.DevWorkflows/release/dev-workflows$suffix"
$probe = "$root/engine/artifacts/bin/AlonSoft.DevWorkflows.Tests.Probe/release/AlonSoft.DevWorkflows.Tests.Probe$suffix"
Remove-Item Env:DEV_WORKFLOWS_HEAVY_RUN -ErrorAction Ignore
if ($Mode -eq 'heavy') {
    Import-Module "$root/modules/Dev-Workflows.psd1"
}

$asked = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
if ($Mode -ne 'heavy') {
    $said = & $program admission run --project example --operation $Operation -- $probe duty $Report $Milliseconds $Processors $DelayMilliseconds 2>&1
}
else {
    $said = Invoke-HeavyRun { & $probe duty $Report $Milliseconds $Processors $DelayMilliseconds } *>&1
}
$code = $LASTEXITCODE
[pscustomobject]@{ Mode = $Mode; Operation = $Operation; Asked = $asked; ExitCode = $code; Said = ($said | Out-String).Trim() } |
    ConvertTo-Json | Set-Content -LiteralPath "$Report.check.json"
