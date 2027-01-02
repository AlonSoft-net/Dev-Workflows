#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Builds the Go and Rust supervision probes and runs each in rounds, keeping every result.

.DESCRIPTION
Builds each probe in its release form, timing the build and reading the executable's size, then runs each probe's
supervise mode the number of rounds given. Each round's JSON result is written to the output folder, and a table of
them goes to the job's summary on a GitHub runner. It fails where a build fails or a round reports a failure.

.PARAMETER Rounds
The rounds each probe runs.

.PARAMETER Output
The folder the results are written to.

.PARAMETER RustToolchain
The rustup toolchain the Rust probe builds with, such as 1.101.0.
#>

[CmdletBinding()]
param(
    [int] $Rounds = 3,
    [Parameter(Mandatory)] [string] $Output,
    [Parameter(Mandatory)] [string] $RustToolchain
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

New-Item -ItemType Directory -Path $Output -Force | Out-Null
$suffix = $IsWindows ? '.exe' : ''
$builds = [ordered]@{}

$env:CGO_ENABLED = '0'
$watch = [System.Diagnostics.Stopwatch]::StartNew()
Push-Location -LiteralPath (Join-Path $PSScriptRoot 'go')
try {
    & go build -trimpath -ldflags '-s -w' -o (Join-Path $Output "go-probe$suffix") .
    if ($LASTEXITCODE) { throw "go build failed with exit code $LASTEXITCODE." }
}
finally { Pop-Location }
$builds.go = [pscustomobject]@{ Seconds = $watch.Elapsed.TotalSeconds; Executable = Join-Path $Output "go-probe$suffix" }

$watch.Restart()
Push-Location -LiteralPath (Join-Path $PSScriptRoot 'rust')
try {
    & cargo "+$RustToolchain" build --release --locked --target-dir (Join-Path $Output 'rust-target')
    if ($LASTEXITCODE) { throw "cargo build failed with exit code $LASTEXITCODE." }
}
finally { Pop-Location }
$builds.rust = [pscustomobject]@{
    Seconds = $watch.Elapsed.TotalSeconds
    Executable = Join-Path $Output 'rust-target' 'release' "supervise-probe$suffix"
}

$rows = foreach ($language in $builds.Keys) {
    $build = $builds[$language]
    foreach ($round in 1..$Rounds) {
        $text = & $build.Executable supervise
        $code = $LASTEXITCODE
        $path = Join-Path $Output "$language-$round.json"
        Set-Content -LiteralPath $path -Value $text
        $result = $text | ConvertFrom-Json
        [pscustomobject]@{
            Language = $result.language
            Round = $round
            Exit = $code
            BuildSeconds = [math]::Round($build.Seconds, 1)
            ExecutableBytes = $result.executable_bytes
            StartMicros = [math]::Round($result.start_micros)
            ReadMeanMicros = [math]::Round($result.read_mean_micros, 1)
            ProcessorSeconds = $result.peak_processor_s
            MemoryMiB = [math]::Round($result.peak_memory_mib, 1)
            FinalProcessorSeconds = $result.final.processor_s
            StoppedBySignal = $result.stop_by_own_signal
            Remaining = $result.remaining
            Failures = $result.failures -join '; '
        }
    }
}

$rows | Format-Table -AutoSize | Out-String -Width 400 | Write-Host
if ($env:GITHUB_STEP_SUMMARY) {
    $header = '| ' + (($rows[0].psobject.Properties.Name) -join ' | ') + ' |'
    $rule = '|' + (' --- |' * $rows[0].psobject.Properties.Name.Count)
    $lines = $rows | ForEach-Object { '| ' + (($_.psobject.Properties.Value | ForEach-Object { "$_" }) -join ' | ') + ' |' }
    Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value (@("### Supervision on $([System.Runtime.InteropServices.RuntimeInformation]::OSDescription), $([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture)", '', $header, $rule) + $lines)
}

$failed = @($rows | Where-Object { $_.Exit -ne 0 })
if ($failed) { throw "$($failed.Count) of $($rows.Count) rounds failed: $(($failed | ForEach-Object { "$($_.Language) round $($_.Round): $($_.Failures)" }) -join ' | ')" }
