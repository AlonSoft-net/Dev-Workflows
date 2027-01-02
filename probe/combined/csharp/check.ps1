#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs each mode of one built montaflow-probe and checks its output against the line the comparison expects.

.DESCRIPTION
Runs --version, store, mcp, yaml, lua and supervise, each as its own process, and compares what each prints to
standard output with its expected line: one line, with its line break, and exit code 0. The mcp mode is driven as
measure.py's drive_mcp drives it. The supervise mode's JSON line is checked for an empty failure list and no
remaining process. Each mode's result is written as it ends, and the script exits 1 where any mode doesn't match.

.PARAMETER Executable
The montaflow-probe executable to check.

.PARAMETER Fixtures
The folder holding minimal.yaml, representative.yaml and large.yaml. The default is the probe's fixtures folder.

.PARAMETER Version
The version --version prints. The default is the repository's VERSION.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Executable,
    [string] $Fixtures = (Join-Path $PSScriptRoot '..' '..' 'fixtures'),
    [string] $Version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot '..' '..' '..' 'VERSION') -Raw).Trim()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Executable = (Resolve-Path -LiteralPath $Executable).Path
$timeout = [TimeSpan]::FromSeconds(60)
$yamlExpected = @(
    'yaml: minimal.yaml: project example, workflows 0, steps 0, hooks 0, conditions 0, settings 0, groups 0, policies 0'
    'yaml: representative.yaml: project example-app, workflows 2, steps 7, hooks 5, conditions 1, settings 2, groups 1, policies 1'
    'yaml: large.yaml: project example-large, workflows 50, steps 1000, hooks 200, conditions 200, settings 4000, groups 0, policies 0'
)

# Starts the executable with the arguments given, its three streams redirected.
function Start-Probe([string[]] $Arguments) {
    $start = [System.Diagnostics.ProcessStartInfo]::new($Executable)
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
    $start.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $start.UseShellExecute = $false
    [System.Diagnostics.Process]::Start($start)
}

# Waits for a task the probe's streams hand back, ending the probe where it takes longer than the timeout.
function Wait-Probe($Process, $Task, [string] $What) {
    if (-not $Task.Wait($timeout)) {
        $Process.Kill($true)
        throw "The probe didn't $What within $($timeout.TotalSeconds) s."
    }
    $Task.Result
}

# Closes the probe's input, waits for it to end, and returns its remaining output, its standard error and exit code.
function Complete-Probe($Process, $OutputTask) {
    $errorTask = $Process.StandardError.ReadToEndAsync()
    $Process.StandardInput.Close()
    $output = Wait-Probe $Process $OutputTask 'close its output'
    $errors = Wait-Probe $Process $errorTask 'close its standard error'
    if (-not $Process.WaitForExit([int] $timeout.TotalMilliseconds)) {
        $Process.Kill($true)
        throw "The probe didn't exit within $($timeout.TotalSeconds) s."
    }
    [pscustomobject]@{ Output = $output; Errors = $errors; ExitCode = $Process.ExitCode }
}

function Invoke-Probe([string[]] $Arguments) {
    $process = Start-Probe $Arguments
    try { Complete-Probe $process $process.StandardOutput.ReadToEndAsync() }
    finally { $process.Dispose() }
}

# Drives the MCP session as measure.py's drive_mcp does: initialize, initialized, tools/list and one tools/call, then
# closes the input. It returns the line drive_mcp makes of the answers, with any output left after them.
function Invoke-McpSession {
    $process = Start-Probe @('mcp')
    try {
        $request = {
            param($Message)
            $process.StandardInput.Write(($Message | ConvertTo-Json -Depth 10 -Compress) + "`n")
            $process.StandardInput.Flush()
            if (-not $Message.Contains('id')) { return }
            while ($true) {
                $line = Wait-Probe $process $process.StandardOutput.ReadLineAsync() "answer $($Message.method)"
                if ($null -eq $line) { throw "The server closed its output before answering $($Message.method)." }
                $answer = $line | ConvertFrom-Json -AsHashtable
                if ($answer['id'] -eq $Message.id) {
                    if ($answer.Contains('error')) { throw "$($Message.method) failed: $($answer.error | ConvertTo-Json -Compress)" }
                    return $answer.result
                }
            }
        }
        $client = [ordered]@{ name = 'example-harness'; version = '1.0.0' }
        $initialized = & $request ([ordered]@{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = [ordered]@{
                    protocolVersion = '2025-06-18'; capabilities = @{}; clientInfo = $client } })
        & $request ([ordered]@{ jsonrpc = '2.0'; method = 'notifications/initialized' })
        $tools = & $request ([ordered]@{ jsonrpc = '2.0'; id = 2; method = 'tools/list' })
        $called = & $request ([ordered]@{ jsonrpc = '2.0'; id = 3; method = 'tools/call'; params = [ordered]@{
                    name = 'count-words'; arguments = @{ text = 'one two three' } } })
        $ended = Complete-Probe $process $process.StandardOutput.ReadToEndAsync()
        $names = ($tools.tools | ForEach-Object { $_.name }) -join ','
        $text = ($called.content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join ' '
        $remaining = $ended.Output.Trim() ? $ended.Output : ''
        $ended.Output = "server $($initialized.serverInfo.name), tools $names, result $text$remaining`n"
        $ended
    }
    finally { $process.Dispose() }
}

$failed = 0
# Compares one mode's run with its expected lines: exactly those lines, each with its line break, and exit code 0.
function Test-Mode([string] $Mode, $Run, [string[]] $Expected) {
    $lines = $Run.Output -split '\r?\n'
    $matched = $Run.ExitCode -eq 0 -and $Run.Output -match '\n\z' -and
        ($lines.Count - 1) -eq $Expected.Count -and -not (Compare-Object ($lines | Select-Object -SkipLast 1) $Expected -SyncWindow 0)
    Write-Information "$($matched ? 'match   ' : 'MISMATCH') $Mode (exit $($Run.ExitCode))" -InformationAction Continue
    if (-not $matched) {
        $script:failed++
        $printed = $Run.Output.TrimEnd() -replace '\r?\n', ' | '
        $detail = "  expected: $($Expected -join ' | ')`n  printed:  $printed`n  stderr:   $($Run.Errors.TrimEnd())"
        Write-Information $detail -InformationAction Continue
    }
}

$scratch = Join-Path ([System.IO.Path]::GetDirectoryName($Executable)) "check-$([guid]::NewGuid().ToString('n'))"
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    Test-Mode '--version' (Invoke-Probe @('--version')) @($Version)
    Test-Mode 'store' (Invoke-Probe @('store', (Join-Path $scratch 'store.db'))) @('store: journal wal, aggregate 100 250, remaining 0')
    Test-Mode 'mcp' (Invoke-McpSession) @('server example-probe, tools count-words, result words: 3')
    $yamlFiles = 'minimal.yaml', 'representative.yaml', 'large.yaml' | ForEach-Object { Join-Path $Fixtures $_ }
    Test-Mode 'yaml' (Invoke-Probe (@('yaml') + $yamlFiles)) $yamlExpected
    Test-Mode 'lua' (Invoke-Probe @('lua')) @('lua: total 6, label example:3')

    # B3's JSON line holds measurements, so it's checked for its shape and verdict rather than compared whole.
    $supervised = Invoke-Probe @('supervise')
    $report = $supervised.Output -match '\A[^\n]+\r?\n\z' ? ($supervised.Output | ConvertFrom-Json -AsHashtable) : $null
    $verdict = $report -and $report.language -like 'csharp *' -and $report.failures.Count -eq 0 -and $report.remaining -eq 0 ?
        'supervise: failures 0, remaining 0' : 'supervise: the JSON line is missing, or reports a failure or a remaining process'
    $checked = [pscustomobject]@{
        Output = "$verdict`n"; Errors = "$($supervised.Output)$($supervised.Errors)"; ExitCode = $supervised.ExitCode
    }
    Test-Mode 'supervise' $checked @('supervise: failures 0, remaining 0')
    if ($report) { Write-Information "  $($supervised.Output.TrimEnd())" -InformationAction Continue }
}
finally { Remove-Item -LiteralPath $scratch -Recurse -Force }

if ($failed) {
    Write-Error "$failed of 6 modes didn't match." -ErrorAction Continue
    exit 1
}
Write-Information 'Every mode matched.' -InformationAction Continue
