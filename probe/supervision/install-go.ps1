#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Installs a Go release from go.dev into a folder, checked against the checksum go.dev publishes, and puts it on PATH.

.DESCRIPTION
Reads go.dev's list of releases, downloads the archive for this system and processor, fails where its SHA-256 differs
from the list's, and unpacks it into the folder given. On a GitHub runner it adds the toolchain's bin folder to the
job's PATH.

.PARAMETER Version
The Go release, such as 1.27.5.

.PARAMETER Destination
The folder the toolchain is unpacked into, as its go folder.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $Destination
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$system = $IsWindows ? 'windows' : $IsMacOS ? 'darwin' : 'linux'
$processor = switch ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture) {
    'X64' { 'amd64' }
    'Arm64' { 'arm64' }
    default { throw "No Go archive is chosen for the processor $_." }
}
$kind = $IsWindows ? 'zip' : 'tar.gz'
$name = "go$Version.$system-$processor.$kind"

$releases = Invoke-RestMethod -Uri 'https://go.dev/dl/?mode=json&include=all'
$file = $releases | Where-Object version -EQ "go$Version" | ForEach-Object files | Where-Object filename -EQ $name
if (-not $file) { throw "go.dev lists no $name." }

New-Item -ItemType Directory -Path $Destination -Force | Out-Null
$archive = Join-Path $Destination $name
Invoke-WebRequest -Uri "https://go.dev/dl/$name" -OutFile $archive
$actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actual -ne $file.sha256) { throw "$name has SHA-256 $actual, where go.dev lists $($file.sha256)." }

if ($IsWindows) { Expand-Archive -LiteralPath $archive -DestinationPath $Destination -Force }
else {
    & tar -xzf $archive -C $Destination
    if ($LASTEXITCODE) { throw "tar failed on $archive with exit code $LASTEXITCODE." }
}
Remove-Item -LiteralPath $archive

$bin = Join-Path $Destination 'go' 'bin'
if ($env:GITHUB_PATH) { Add-Content -LiteralPath $env:GITHUB_PATH -Value $bin }
& (Join-Path $bin ($IsWindows ? 'go.exe' : 'go')) version
