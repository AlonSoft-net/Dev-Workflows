#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Cross-builds montaflow-probe for each target, timing each target's clean and incremental build.

.DESCRIPTION
Builds the probe with CGO_ENABLED=0, -trimpath and -ldflags "-s -w -X main.version=<VERSION>", into
bin/<os>-<arch>/, for windows/amd64, linux/amd64, darwin/arm64 and darwin/amd64 or the targets given.

Each target is built twice. The clean build starts from an empty build cache of the script's own, so it compiles the
standard library and every dependency; the modules themselves come from the module cache. The incremental build then
compiles again with one change to the program's own package, an appended comment in main.go given through -overlay,
so only that package compiles and the executable links again.

The go on the path builds. Each build's time and each executable's size are written as the build ends, and a table of
them at the end. The script's build cache is removed as it ends.

.PARAMETER Targets
The targets to build, each as <os>/<arch>.
#>

[CmdletBinding()]
param(
    [string[]] $Targets = @('windows/amd64', 'linux/amd64', 'darwin/arm64', 'darwin/amd64')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot '..' '..' '..' 'VERSION') -Raw).Trim()
$bin = Join-Path $PSScriptRoot 'bin'
$cache = Join-Path $bin 'cache'
$overlay = Join-Path $bin 'overlay'
Write-Information "$(& go version), version $version" -InformationAction Continue

# An overlay that replaces main.go with itself and one appended comment: a change to the program's own package alone.
if (Test-Path -LiteralPath $overlay) { Remove-Item -LiteralPath $overlay -Recurse -Force }
New-Item -ItemType Directory -Path $overlay -Force | Out-Null
$changedMain = Join-Path $overlay 'main.go'
$source = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'main.go') -Raw
Set-Content -LiteralPath $changedMain -Value "$source`n// The incremental build's change.`n" -NoNewline
$overlayFile = Join-Path $overlay 'overlay.json'
@{ Replace = @{ (Join-Path $PSScriptRoot 'main.go') = $changedMain } } | ConvertTo-Json | Set-Content -LiteralPath $overlayFile

$saved = @{ GOOS = $env:GOOS; GOARCH = $env:GOARCH; CGO_ENABLED = $env:CGO_ENABLED; GOCACHE = $env:GOCACHE }
if (Test-Path -LiteralPath $cache) { Remove-Item -LiteralPath $cache -Recurse -Force }
$rows = [System.Collections.Generic.List[object]]::new()
Push-Location -LiteralPath $PSScriptRoot
try {
    $env:CGO_ENABLED = '0'
    $env:GOCACHE = $cache
    foreach ($target in $Targets) {
        $env:GOOS, $env:GOARCH = $target -split '/'
        $executable = Join-Path $bin "$($env:GOOS)-$($env:GOARCH)" "montaflow-probe$($env:GOOS -eq 'windows' ? '.exe' : '')"
        $times = [ordered]@{}
        foreach ($kind in 'clean', 'incremental') {
            $arguments = @('build', '-trimpath', '-ldflags', "-s -w -X main.version=$version", '-o', $executable)
            if ($kind -eq 'incremental') { $arguments += "-overlay=$overlayFile" }
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            & go @arguments .
            if ($LASTEXITCODE) { throw "The $kind build for $target failed with exit code $LASTEXITCODE." }
            $times[$kind] = $watch.Elapsed.TotalSeconds
            Write-Information ('{0} {1} build: {2:N2} s' -f $target, $kind, $times[$kind]) -InformationAction Continue
        }
        $rows.Add([pscustomobject]@{
            Target = $target
            CleanSeconds = [math]::Round($times.clean, 2)
            IncrementalSeconds = [math]::Round($times.incremental, 2)
            Bytes = (Get-Item -LiteralPath $executable).Length
            Executable = $executable
        })
    }
}
finally {
    Pop-Location
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
    foreach ($folder in $cache, $overlay) {
        if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
    }
}
$rows | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
