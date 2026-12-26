#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs the command that downloads, in a PowerShell of its own, placing and keeping the system packages a cache holds.

.DESCRIPTION
Runs the command whether the cache served the download or not: on a hit, it finds what it needs in place and
downloads nothing. Where SystemPackages names a folder, the system packages the cache restored into it are placed in
apt's archive before the command, so apt installs them without downloading them, and with Keep, the packages apt's
archive holds after the command are copied into it for the cache to save. A command that fails fails the step.

.PARAMETER Command
PowerShell that downloads, run in the current folder.

.PARAMETER SystemPackages
The folder the cache holds the system packages in, for Playwright on Linux. Empty for any other download.

.PARAMETER Archive
apt's archive of downloaded packages.

.PARAMETER Keep
Copies the packages apt's archive holds after the command into SystemPackages, for the cache to save.

.EXAMPLE
./Invoke-DownloadCommand.ps1 -Command 'pwsh bin/Release/net10.0/playwright.ps1 install --with-deps webkit' -SystemPackages ~/.cache/dev-workflows/system-packages -Keep
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Command,
    [string] $SystemPackages = '',
    [string] $Archive = '/var/cache/apt/archives',
    [switch] $Keep
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

# Copies files into a folder, through sudo where the folder is the system's and the run can't write it.
function Copy-PackageFile {
    param([Parameter(Mandatory)] [string[]] $File, [Parameter(Mandatory)] [string] $Destination)

    $probe = Join-Path $Destination ".dev-workflows-$([guid]::NewGuid().ToString('N'))"
    $writable = try { [System.IO.File]::WriteAllText($probe, ''); Remove-Item -LiteralPath $probe; $true } catch { $false }

    if ($writable) {
        Copy-Item -LiteralPath $File -Destination $Destination -Force
    }
    else {
        $output = @(sudo cp -- @File $Destination 2>&1 | ForEach-Object { "$_" })

        if ($LASTEXITCODE -ne 0) {
            throw "Copying $($File.Count) system packages into $Destination through sudo failed: $($output -join "`n")"
        }
    }
}

if ($SystemPackages -and [System.IO.Directory]::Exists($SystemPackages)) {
    $held = @(Get-ChildItem -LiteralPath $SystemPackages -Filter '*.deb' -File | ForEach-Object { $_.FullName })

    if ($held.Count -gt 0) {
        Copy-PackageFile -File $held -Destination $Archive
        Write-Host "Placed the $($held.Count) system packages the cache held in $Archive."
    }
}

Invoke-ProjectCommand -Name 'The download command' -Command $Command

if ($Keep -and $SystemPackages) {
    $null = New-Item -ItemType Directory -Force -Path $SystemPackages
    $downloaded = @(if ([System.IO.Directory]::Exists($Archive)) { Get-ChildItem -LiteralPath $Archive -Filter '*.deb' -File | ForEach-Object { $_.FullName } })

    if ($downloaded.Count -gt 0) {
        Copy-PackageFile -File $downloaded -Destination $SystemPackages
        Write-Host "Kept the $($downloaded.Count) system packages $Archive holds, for the cache."
    }
    else {
        Write-Host "$Archive holds no system package, so the cache holds the browsers alone."
    }
}
