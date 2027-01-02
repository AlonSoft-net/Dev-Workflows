#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Builds the Lua shim, C Lua 5.5.1 with shim.c, as the native library montaflow-probe loads beside it.

.DESCRIPTION
Downloads lua-5.5.1.tar.gz from lua.org where the work folder lacks it, checks it against the SHA-256 lua.org
publishes, and compiles its library sources, without lua.c and luac.c, with shim.c into one shared library:
luashim.dll on Windows, libluashim.so on Linux and libluashim.dylib on macOS, in bin/native/<rid>/.

The compiler is the one CI's runners have: clang on Windows, linking with lld and the static C runtime, so the library
needs no Visual C++ runtime installed; cc on Linux and macOS. A compiler whose name holds "mingw", as llvm-mingw's
clang is, builds with the MinGW runtime linked in statically.

.PARAMETER Compiler
The C compiler. The default is clang on Windows and cc elsewhere.

.PARAMETER Work
The folder the archive is downloaded and unpacked in. The default is bin/lua beside the project.
#>

[CmdletBinding()]
param(
    [string] $Compiler = ($IsWindows ? 'clang' : 'cc'),
    [string] $Work = (Join-Path $PSScriptRoot '..' 'bin' 'lua')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sha256 = '1c4b4068d67061f2a2231ad2b5422e77acea1487ea9890f6320af614f4373dce'
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$archive = Join-Path $Work 'lua-5.5.1.tar.gz'
if (-not (Test-Path -LiteralPath $archive)) {
    Invoke-WebRequest -Uri 'https://www.lua.org/ftp/lua-5.5.1.tar.gz' -OutFile $archive
}
$hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
if ($hash -ne $sha256) { throw "$archive has SHA-256 $hash, not the $sha256 lua.org publishes." }
$source = Join-Path $Work 'lua-5.5.1' 'src'
if (-not (Test-Path -LiteralPath $source)) {
    tar -xzf $archive -C $Work
    if ($LASTEXITCODE) { throw "tar couldn't unpack $archive." }
}

$architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
$sources = @(Get-ChildItem -LiteralPath $source -Filter *.c | Where-Object Name -NotIn 'lua.c', 'luac.c' | ForEach-Object FullName)
$common = @('-O2', '-std=c11', '-shared', "-I$source")
if ($IsWindows) {
    $rid, $library = "win-$architecture", 'luashim.dll'
    $flags = $Compiler -match 'mingw' ? @('-static') : @('-fuse-ld=lld', '-fms-runtime-lib=static', '-D_CRT_SECURE_NO_WARNINGS')
}
elseif ($IsMacOS) {
    $rid, $library = "osx-$architecture", 'libluashim.dylib'
    $flags = @('-fPIC', '-DLUA_USE_POSIX', '-install_name', '@rpath/libluashim.dylib')
}
else {
    $rid, $library = "linux-$architecture", 'libluashim.so'
    $flags = @('-fPIC', '-DLUA_USE_POSIX', '-lm')
}

$output = Join-Path $PSScriptRoot '..' 'bin' 'native' $rid
New-Item -ItemType Directory -Force -Path $output | Out-Null
$target = Join-Path $output $library
& $Compiler @common -o $target (Join-Path $PSScriptRoot 'shim.c') @sources @flags
if ($LASTEXITCODE) { throw "$Compiler failed with exit code $LASTEXITCODE." }
Write-Information "$target, $((Get-Item -LiteralPath $target).Length) bytes" -InformationAction Continue
