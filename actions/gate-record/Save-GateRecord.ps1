#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Writes the full gate's record of the commit it checked: the commit, the version it declares, and the packages the run
keeps.

.DESCRIPTION
Reads the version the checked-out commit declares through the project's version command, and each file of the
packages the run keeps, by name, with its SHA-256, and writes them as JSON. The release command and the release check
read the record as data, so the release takes the commit, the version and the packages the gate checked.

.PARAMETER Commit
The commit the run checked, which the workflow has checked out.

.PARAMETER VersionCommand
PowerShell that prints the product version the checked-out commit declares.

.PARAMETER Packages
The directory the run uploads as its packages artifact, holding those files alone; empty for a project that publishes none.

.PARAMETER Path
The file the record is written to.

.EXAMPLE
./Save-GateRecord.ps1 -Commit (git rev-parse HEAD) -VersionCommand '(Get-Content VERSION -Raw).Trim()' -Path .sandbox/gate-record.json
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[0-9a-f]{40}$')] [string] $Commit,
    [Parameter(Mandatory)] [string] $VersionCommand,
    [string] $Packages = '',
    [Parameter(Mandatory)] [string] $Path
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

# A relative path is read from the checkout, so both are resolved before the version command, which may change location.
# .NET writes the record, and reads a relative path from the process's directory rather than PowerShell's location.
if ($Packages) {
    $Packages = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Packages)
}

$Path = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)

$output = @(git rev-parse HEAD 2>&1)
$errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })

$location = (Get-Location).Path

if ($LASTEXITCODE -ne 0) {
    throw "git can't read the commit checked out in $location`: $($errors -join ' ')"
}

$checkedOut = "$(@($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })[0])".Trim()

if ($checkedOut -cne $Commit) {
    throw "The workflow checked out $checkedOut in $location; the record is of the commit the run checked, $Commit."
}

$version = (Invoke-ProjectCommand -Name 'The version command' -Command $VersionCommand -ReadOutput).Trim()

if (-not (Test-VersionRule -Version $version)) {
    throw "The version command printed '$version', which isn't a version by the version rules."
}

if ($Packages -and -not (Test-Path -LiteralPath $Packages -PathType Container)) {
    throw "The packages directory $Packages doesn't exist."
}

$record = New-GateRecord -Commit $Commit -Version $version -PackagesDirectory $Packages

if ($Packages -and $record['packages'].Count -eq 0) {
    throw "The packages directory $Packages holds no package."
}

$null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
[System.IO.File]::WriteAllText($Path, ($record | ConvertTo-Json -Depth 5) + "`n")
Write-Host "Recorded $Commit at $version, with $($record['packages'].Count) packages."
