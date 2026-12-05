#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Packs the release in development as a daily build and publishes it to the owner's GitHub feed alone.

.DESCRIPTION
Reads the version the checked-out commit declares, and makes the daily version from it, as Get-DailyVersion does:
X.Y.Z-daily.YYYYMMDD, below every pre-release and release of X.Y.Z. It runs the project's pack command with that
version in DAILY_VERSION and a folder of its own in DAILY_PACKAGES, and refuses to publish where a package it packed
carries any other version, so a daily build never publishes a real release's version. It then pushes the NuGet
packages to the owner's GitHub NuGet feed, and publishes the npm packages to GitHub's npm registry under the dist-tag
daily, each after the packages it depends on, past what the feed already holds. It never publishes to nuget.org or
the public npm registry.

.PARAMETER Owner
The repository's owner, whose GitHub feed the build is published to.

.PARAMETER VersionCommand
PowerShell that prints the package version the checked-out commit declares.

.PARAMETER PackCommand
PowerShell that packs the checked-out commit at the version $env:DAILY_VERSION holds, into the folder
$env:DAILY_PACKAGES names.

.PARAMETER Token
A token that writes the owner's packages.

.PARAMETER NuGet
Whether the NuGet packages are pushed to the owner's GitHub NuGet feed.

.PARAMETER Npm
Whether the npm packages are published to GitHub's npm registry.

.PARAMETER Date
The build's date, the run's own by default.

.EXAMPLE
./Publish-DailyBuild.ps1 -Owner <owner> -VersionCommand '(Get-Content VERSION -Raw).Trim()' -PackCommand 'dotnet pack -o $env:DAILY_PACKAGES -p:Version=$env:DAILY_VERSION' -Token $token -WhatIf
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $Owner,
    [Parameter(Mandatory)] [string] $VersionCommand,
    [Parameter(Mandatory)] [string] $PackCommand,
    [string] $Token = '',
    [bool] $NuGet = $true,
    [bool] $Npm = $false,
    [datetimeoffset] $Date = [datetimeoffset]::UtcNow
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'DevWorkflows.psm1') -Force

$declared = (& ([scriptblock]::Create($VersionCommand)) | Out-String).Trim()
$version = Get-DailyVersion -Version $declared -Date $Date
$temporary = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path (Get-Location).Path '.sandbox' 'tmp' }
$directory = Join-Path $temporary "daily-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Force -Path $directory -WhatIf:$false
Write-Host "Packing the daily build $version, of $declared."

# Packing makes nothing outside its own folder, so a described run packs too, and checks what it would publish.
$env:DAILY_VERSION = $version
$env:DAILY_PACKAGES = $directory
$described = $WhatIfPreference
$WhatIfPreference = $false

try {
    & ([scriptblock]::Create($PackCommand))
}
finally {
    $WhatIfPreference = $described
}

$problems = @(Test-DailyPackage -Directory $directory -Version $version)

if ($problems.Count -gt 0) {
    throw "The daily build $version publishes only packages at its version, and nothing was published: $($problems -join '; ')."
}

$packages = @(Get-PublicationOrder -Package @(Get-PackageInventory -Directory $directory))
$nugetFeed = "https://nuget.pkg.github.com/$Owner/index.json"
$npmRegistry = 'https://npm.pkg.github.com'

foreach ($package in $packages | Where-Object { $_.Ecosystem -ceq 'NuGet' -and $NuGet }) {
    if ($PSCmdlet.ShouldProcess($nugetFeed, "Push $($package.Id) $($package.Version)")) {
        $output = dotnet nuget push $package.Path --source $nugetFeed --api-key $Token --skip-duplicate --no-symbols 2>&1

        if ($LASTEXITCODE -ne 0) {
            throw "Pushing $($package.Id) $($package.Version) to $nugetFeed failed: $($output -join "`n")"
        }

        Write-Host "Pushed $($package.Id) $($package.Version) to $nugetFeed"
    }
}

$npmPackages = @($packages | Where-Object { $_.Ecosystem -ceq 'npm' -and $Npm })

if ($npmPackages.Count -gt 0) {
    # The registry's key, in a configuration of the run's own.
    $configuration = Join-Path $directory '.npmrc'
    [System.IO.File]::WriteAllText($configuration, "//npm.pkg.github.com/:_authToken=$Token`n")

    foreach ($package in $npmPackages) {
        if ($PSCmdlet.ShouldProcess($npmRegistry, "Publish $($package.Id) $($package.Version) under daily")) {
            $output = npm publish $package.Path --registry $npmRegistry --tag daily --userconfig $configuration 2>&1

            if ($LASTEXITCODE -ne 0 -and ($output -join "`n") -notmatch 'cannot publish over|EPUBLISHCONFLICT') {
                throw "Publishing $($package.Id) $($package.Version) to $npmRegistry failed: $($output -join "`n")"
            }

            Write-Host "Published $($package.Id) $($package.Version) to $npmRegistry under daily"
        }
    }
}

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "version=$version"
}
