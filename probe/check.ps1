#Requires -Version 7.6
# One check, run through admission or through 1.x's Invoke-HeavyRun, outside any heavy run: the probe sleeping the
# delay given, then keeping the processors given busy for the milliseconds given, or, with -Workload documents, the
# engine's own documents check of the repository as the gate runs it, timed by the probe. Writes when it asked, once the tooling it asks through is loaded, its exit
# code and what it said, to "<report>.check.json"; the probe writes when its work started and ended to the report.
param(
    [Parameter(Mandatory)] [ValidateSet('admission', 'heavy')] [string] $Mode,
    [Parameter(Mandatory)] [string] $Operation,
    [Parameter(Mandatory)] [string] $Report,
    [Parameter(Mandatory)] [int] $Milliseconds,
    [Parameter(Mandatory)] [string] $Processors,
    [int] $DelayMilliseconds = 0,
    [ValidateSet('duty', 'documents')] [string] $Workload = 'duty'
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

$documents = @(
    'documents', 'check', '--root', $root, '--repository', 'AlonSoft-net/Dev-Workflows', '--release', "v$((Get-Content "$root/VERSION" -Raw).Trim())"
    '--pinned-path', 'instructions/project.md', '--pinned-path', 'instructions/machine.md', '--pinned-path', '.claude/skills', '--pinned-path', '.claude/agents'
    '--exclude', '.git', '--exclude', '.sandbox', '--exclude', 'node_modules', '--exclude', 'templates')
$work = $Workload -eq 'documents' ? @('stamp', $Report, $program) + $documents : @('duty', $Report, $Milliseconds, $Processors, $DelayMilliseconds)
$asked = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
if ($Mode -ne 'heavy') {
    $said = & $program admission run --project example --operation $Operation -- $probe @work 2>&1
}
else {
    $said = Invoke-HeavyRun { & $probe @work } *>&1
}
$code = $LASTEXITCODE
[pscustomobject]@{ Mode = $Mode; Operation = $Operation; Asked = $asked; ExitCode = $code; Said = ($said | Out-String).Trim() } |
    ConvertTo-Json | Set-Content -LiteralPath "$Report.check.json"
