#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Builds montaflow-probe for each target, timing each target's clean and incremental build.

.DESCRIPTION
Builds the probe's release profile, with LTO, one codegen unit, panic=abort and strip, into bin/<target>/, for
x86_64-pc-windows-gnullvm, x86_64-unknown-linux-musl, aarch64-apple-darwin and x86_64-apple-darwin or the targets given.
Every target compiles C, the bundled SQLite and the vendored Lua, so each needs a C compiler for it: the caller sets
CC_<target> and the target's linker, as .sandbox/rust/env-c.ps1 does for x86_64-pc-windows-gnullvm; the Linux target
is static, like Go's, and its C compiler is musl's.

Each target is built twice. The clean build starts from an empty target folder of the script's own, so it compiles
every dependency, the C sources included; the crates themselves come from Cargo's registry cache. The incremental
build then compiles again with one change to the program's own crate, a comment appended to src/main.rs and taken out
once the build ends, so only that crate compiles and the executable links again, under LTO.

The cargo on the path builds. On a host of x86_64-pc-windows-gnu, the build scripts and procedural macros Cargo builds
for the host need dlltool for windows-sys's raw-dylib imports. The dlltool Rust ships needs a GNU assembler it doesn't
ship, and llvm-mingw's folder also holds a gcc that would replace Rust's own linker for the host. So the script puts
llvm-mingw's llvm-dlltool alone on the path, as dlltool in a folder of its own with the libraries it loads, all hard
links to the files beside the llvm-ar that AR_x86_64_pc_windows_gnullvm names. Each build's time and each
executable's size are written as the build ends, and a table of them at the end. The script's target folder and the
dlltool folder are removed as it ends.

.PARAMETER Targets
The Rust target triples to build.
#>

[CmdletBinding()]
param(
    [string[]] $Targets = @('x86_64-pc-windows-gnullvm', 'x86_64-unknown-linux-musl', 'aarch64-apple-darwin', 'x86_64-apple-darwin')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$bin = Join-Path $PSScriptRoot 'bin'
$targetFolder = Join-Path $bin 'target'
$main = Join-Path $PSScriptRoot 'src' 'main.rs'
$hostTarget = (& rustc -vV | Select-String '^host: (.+)$').Matches[0].Groups[1].Value
Write-Information "$(& cargo --version), $(& rustc --version), host $hostTarget" -InformationAction Continue

$saved = @{ CARGO_TARGET_DIR = $env:CARGO_TARGET_DIR; PATH = $env:PATH }
$dlltoolFolder = Join-Path $bin 'host-dlltool'
if ($hostTarget -eq 'x86_64-pc-windows-gnu') {
    if (-not $env:AR_x86_64_pc_windows_gnullvm) { throw 'AR_x86_64_pc_windows_gnullvm is unset: dot-source .sandbox/rust/env-c.ps1 first.' }
    $llvmBin = Split-Path -Parent $env:AR_x86_64_pc_windows_gnullvm
    if (Test-Path -LiteralPath $dlltoolFolder) { Remove-Item -LiteralPath $dlltoolFolder -Recurse -Force }
    New-Item -ItemType Directory -Path $dlltoolFolder -Force | Out-Null
    $links = @{ 'dlltool.exe' = 'llvm-dlltool.exe'; 'libc++.dll' = 'libc++.dll'; 'libunwind.dll' = 'libunwind.dll' }
    foreach ($library in Get-ChildItem -LiteralPath $llvmBin -Filter 'libLLVM-*.dll') { $links[$library.Name] = $library.Name }
    foreach ($link in $links.Keys) {
        New-Item -ItemType HardLink -Path (Join-Path $dlltoolFolder $link) -Target (Join-Path $llvmBin $links[$link]) | Out-Null
    }
    $env:PATH += [System.IO.Path]::PathSeparator + $dlltoolFolder
}
$source = [System.IO.File]::ReadAllText($main)
$rows = [System.Collections.Generic.List[object]]::new()
Push-Location -LiteralPath $PSScriptRoot
try {
    $env:CARGO_TARGET_DIR = $targetFolder
    foreach ($target in $Targets) {
        if (Test-Path -LiteralPath $targetFolder) { Remove-Item -LiteralPath $targetFolder -Recurse -Force }
        $name = "montaflow-probe$($target -like '*-windows-*' ? '.exe' : '')"
        $times = [ordered]@{}
        foreach ($kind in 'clean', 'incremental') {
            if ($kind -eq 'incremental') {
                [System.IO.File]::WriteAllText($main, "$source`n// The incremental build's change.`n")
            }
            try {
                $watch = [System.Diagnostics.Stopwatch]::StartNew()
                & cargo build --release --locked --quiet --target $target
                $exitCode = $LASTEXITCODE
                $times[$kind] = $watch.Elapsed.TotalSeconds
            }
            finally { [System.IO.File]::WriteAllText($main, $source) }
            if ($exitCode) { throw "The $kind build for $target failed with exit code $exitCode." }
            Write-Information ('{0} {1} build: {2:N2} s' -f $target, $kind, $times[$kind]) -InformationAction Continue
        }
        $executable = Join-Path $bin $target $name
        New-Item -ItemType Directory -Path (Split-Path -Parent $executable) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $targetFolder $target 'release' $name) -Destination $executable -Force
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
    foreach ($variable in $saved.Keys) { [Environment]::SetEnvironmentVariable($variable, $saved[$variable]) }
    foreach ($folder in $targetFolder, $dlltoolFolder) {
        if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
    }
}
$rows | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
