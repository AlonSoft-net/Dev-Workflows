#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Builds montaflow-probe, timing a clean and an incremental build, and gives the output's size.

.DESCRIPTION
Restores the project once, untimed, into bin/packages, the packages coming from NuGet or that folder. The build then
runs twice. The clean build starts with the configuration's intermediate and output folders removed, so it compiles
the program and, for a publish, generates the native code of the program and every dependency. The incremental build
then compiles again with one change to the program's own code, a comment appended to Program.cs and removed after.

Without -Publish it's a JIT build, into bin/Release/net11.0/. With -Publish it's the Native AOT publish for the runtime
given, into bin/Release/net11.0/<rid>/publish/, which needs the platform's native linker: on Windows, Visual Studio's
C++ tools. The Lua shim, from Lua/build-shim.ps1, must be in bin/native/<rid>/ first.

Each build runs with -nodeReuse:false -p:UseSharedCompilation=false, so no build server outlives it. Each build's time
is written as it ends, then the executable's size, the output folder's size and their table.

.PARAMETER Publish
Publish the Native AOT executable rather than build for the JIT.

.PARAMETER Runtime
The runtime identifier to publish for. The default is the machine's.
#>

[CmdletBinding()]
param(
    [switch] $Publish,
    [string] $Runtime = [System.Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$project = Join-Path $PSScriptRoot 'MontaflowProbe.csproj'
$saved = @{ NUGET_PACKAGES = $env:NUGET_PACKAGES; DOTNET_CLI_TELEMETRY_OPTOUT = $env:DOTNET_CLI_TELEMETRY_OPTOUT; DOTNET_NOLOGO = $env:DOTNET_NOLOGO }
$env:NUGET_PACKAGES = Join-Path $PSScriptRoot 'bin' 'packages'
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_NOLOGO = '1'
$common = @('-c', 'Release', '-nodeReuse:false', '-p:UseSharedCompilation=false', '-v:q')
$runtimeArguments = $Publish ? @('-r', $Runtime) : @()
$intermediate = Join-Path $PSScriptRoot 'obj' 'Release'
$output = Join-Path $PSScriptRoot 'bin' 'Release' 'net11.0'
$folder = $Publish ? (Join-Path $output $Runtime 'publish') : $output
$executable = Join-Path $folder "montaflow-probe$($IsWindows ? '.exe' : '')"
$program = Join-Path $PSScriptRoot 'Program.cs'
$source = [System.IO.File]::ReadAllText($program)
Write-Information "dotnet $(& dotnet --version), $($Publish ? "Native AOT publish for $Runtime" : 'JIT build')" -InformationAction Continue

$times = [ordered]@{}
try {
    & dotnet restore $project @runtimeArguments -nodeReuse:false -v:q
    if ($LASTEXITCODE) { throw "The restore failed with exit code $LASTEXITCODE." }
    foreach ($built in $intermediate, $output) {
        if (Test-Path -LiteralPath $built) { Remove-Item -LiteralPath $built -Recurse -Force }
    }
    foreach ($kind in 'clean', 'incremental') {
        if ($kind -eq 'incremental') {
            [System.IO.File]::WriteAllText($program, "$source`n// The incremental build's change.`n")
        }
        $arguments = @(($Publish ? 'publish' : 'build'), $project, '--no-restore') + $common + $runtimeArguments
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        & dotnet @arguments
        if ($LASTEXITCODE) { throw "The $kind build failed with exit code $LASTEXITCODE." }
        $times[$kind] = $watch.Elapsed.TotalSeconds
        Write-Information ('{0} build: {1:N2} s' -f $kind, $times[$kind]) -InformationAction Continue
    }
}
finally {
    [System.IO.File]::WriteAllText($program, $source)
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
}

$files = @(Get-ChildItem -LiteralPath $folder -File -Recurse | Where-Object Extension -NotIn '.pdb', '.dbg', '.dSYM')
[pscustomobject]@{
    Build = $Publish ? "aot $Runtime" : 'jit'
    CleanSeconds = [math]::Round($times.clean, 2)
    IncrementalSeconds = [math]::Round($times.incremental, 2)
    ExecutableBytes = (Get-Item -LiteralPath $executable).Length
    FolderBytes = ($files | Measure-Object -Property Length -Sum).Sum
    Files = $files.Count
    Executable = $executable
} | Format-List | Out-String | Write-Information -InformationAction Continue
