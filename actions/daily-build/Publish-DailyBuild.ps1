#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Packs the release in development as a daily build and publishes it to the owner's GitHub feed alone.

.DESCRIPTION
Reads the version the checked-out commit declares, and makes the daily version from it, as Get-DailyVersion does:
X.Y.Z-daily.YYYYMMDD.N, N the run's number, below every pre-release and release of X.Y.Z. It runs the project's pack
command with that version in DAILY_VERSION and a folder of its own in DAILY_PACKAGES, and refuses to publish where a
package it packed carries any other version, so a daily build never publishes a real release's version. It then
pushes the NuGet packages to the owner's GitHub NuGet feed, and publishes the npm packages to GitHub's npm registry
under the dist-tag daily, each after the packages it depends on. It never publishes to nuget.org or the public npm
registry.

It reports what each feed did: a package pushed or published, or one skipped, which the feed already held. It ends
by saying how many packages it published and skipped, or that it published nothing new.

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

.PARAMETER Number
The workflow run's number, which tells apart two daily builds of the same day.

.EXAMPLE
./Publish-DailyBuild.ps1 -Owner <owner> -VersionCommand '(Get-Content VERSION -Raw).Trim()' -PackCommand 'dotnet pack -o $env:DAILY_PACKAGES -p:Version=$env:DAILY_VERSION' -Token $token -Number 17 -WhatIf
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $Owner,
    [Parameter(Mandatory)] [string] $VersionCommand,
    [Parameter(Mandatory)] [string] $PackCommand,
    [string] $Token = '',
    [bool] $NuGet = $true,
    [bool] $Npm = $false,
    [datetimeoffset] $Date = [datetimeoffset]::UtcNow,
    [Parameter(Mandatory)] [int] $Number
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$declared = (& ([scriptblock]::Create($VersionCommand)) | Out-String).Trim()
$version = Get-DailyVersion -Version $declared -Date $Date -Number $Number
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
$published = 0
$skipped = 0

foreach ($package in $packages | Where-Object { $_.Ecosystem -ceq 'NuGet' -and $NuGet }) {
    if ($PSCmdlet.ShouldProcess($nugetFeed, "Push $($package.Id) $($package.Version)")) {
        $output = @(dotnet nuget push $package.Path --source $nugetFeed --api-key $Token --skip-duplicate --no-symbols 2>&1 | ForEach-Object { "$_" })

        if ($LASTEXITCODE -ne 0) {
            throw "Pushing $($package.Id) $($package.Version) to $nugetFeed failed: $($output -join "`n")"
        }

        if (Test-DuplicatePush -Output $output) {
            Write-Host "Skipped $($package.Id) $($package.Version): $nugetFeed already holds it"
            $skipped++
        }
        else {
            Write-Host "Pushed $($package.Id) $($package.Version) to $nugetFeed"
            $published++
        }
    }
}

$npmPackages = @($packages | Where-Object { $_.Ecosystem -ceq 'npm' -and $Npm })

if ($npmPackages.Count -gt 0) {
    # The registry's key, in a configuration of the run's own.
    $configuration = Join-Path $directory '.npmrc'
    [System.IO.File]::WriteAllText($configuration, "//npm.pkg.github.com/:_authToken=$Token`n")

    foreach ($package in $npmPackages) {
        if ($PSCmdlet.ShouldProcess($npmRegistry, "Publish $($package.Id) $($package.Version) under daily")) {
            $output = @(npm publish $package.Path --registry $npmRegistry --tag daily --userconfig $configuration 2>&1 | ForEach-Object { "$_" })

            # The registry refuses a version it holds, which is the one refusal a daily build skips. Its exit code is
            # cleared, since the step's shell ends with the last one.
            if (Test-DuplicatePush -Output $output) {
                Write-Host "Skipped $($package.Id) $($package.Version): $npmRegistry already holds it"
                $skipped++
                $global:LASTEXITCODE = 0
            }
            elseif ($LASTEXITCODE -ne 0) {
                throw "Publishing $($package.Id) $($package.Version) to $npmRegistry failed: $($output -join "`n")"
            }
            else {
                Write-Host "Published $($package.Id) $($package.Version) to $npmRegistry under daily"
                $published++
            }
        }
    }
}

if (-not $WhatIfPreference) {
    if ($published -gt 0) {
        Write-Host "The daily build $version published $published new $(if ($published -eq 1) { 'package' } else { 'packages' })$(if ($skipped -gt 0) { ", and skipped $skipped the feeds already held" })."
    }
    elseif ($skipped -eq 1) {
        Write-Host "The daily build $version published nothing new: the feed already held its one package."
    }
    elseif ($skipped -gt 1) {
        Write-Host "The daily build $version published nothing new: the feeds already held all $skipped of its packages."
    }
    else {
        Write-Host "The daily build $version published nothing new: none of its packages is for a feed it publishes to."
    }
}

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "version=$version"
}
