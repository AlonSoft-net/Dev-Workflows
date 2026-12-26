#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Packs the release in development as a tip build, into a folder the publish job takes it from.

.DESCRIPTION
Reads the version the checked-out commit declares, and makes the tip version from it, as Get-TipVersion does:
X.Y.Z-0.tip.YYYYMMDD.N, N the run's number, below every pre-release and release of X.Y.Z. It runs the project's pack
command with that version in TIP_VERSION and the folder Directory names in TIP_PACKAGES, and fails where a package it
packed carries any other version, so a tip build never holds a real release's version. It writes the tip version to
the step's output as version.

.PARAMETER VersionCommand
PowerShell that prints the product version the checked-out commit declares.

.PARAMETER PackCommand
PowerShell that packs the checked-out commit at the version $env:TIP_VERSION holds, into the folder
$env:TIP_PACKAGES names.

.PARAMETER Directory
The folder the packages are packed into, made where it doesn't exist.

.PARAMETER Date
The build's date, the run's own by default.

.PARAMETER Number
The workflow run's number, which tells apart two tip builds of the same day.

.EXAMPLE
./Save-TipPackage.ps1 -VersionCommand '(Get-Content VERSION -Raw).Trim()' -PackCommand 'dotnet pack -o $env:TIP_PACKAGES -p:Version=$env:TIP_VERSION' -Number 17 -Directory .sandbox/tip-build
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $VersionCommand,
    [Parameter(Mandatory)] [string] $PackCommand,
    [Parameter(Mandatory)] [string] $Directory,
    [datetimeoffset] $Date = [datetimeoffset]::UtcNow,
    [Parameter(Mandatory)] [int] $Number
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$declared = (Invoke-ProjectCommand -Name 'The version command' -Command $VersionCommand -ReadOutput).Trim()
$version = Get-TipVersion -Version $declared -Date $Date -Number $Number
$directory = [System.IO.Path]::GetFullPath($Directory, (Get-Location).Path)
$null = New-Item -ItemType Directory -Force -Path $directory
Write-Host "Packing the tip build $version, of $declared."

Invoke-ProjectCommand -Name 'The pack command' -Command $PackCommand -Environment @{ TIP_VERSION = $version; TIP_PACKAGES = $directory }

$problems = @(Test-TipPackage -Directory $directory -Version $version)

if ($problems.Count -gt 0) {
    throw "The tip build $version holds only packages at its version, so none is kept for publishing: $($problems -join '; ')."
}

$packages = @(Get-PackageInventory -Directory $directory)
Write-Host "Packed the tip build $version`: $(($packages | ForEach-Object { $_.Id }) -join ', ')."

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "version=$version"
}
