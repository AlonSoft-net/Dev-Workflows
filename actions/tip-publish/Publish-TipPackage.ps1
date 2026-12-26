#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Publishes a tip build's packages to the owner's GitHub feed alone.

.DESCRIPTION
Checks the folder's packages first: Version is a tip version, X.Y.Z-0.tip.YYYYMMDD.N, and every package carries it, so
a tip build never publishes a real release's version. It then pushes the NuGet packages to the owner's GitHub NuGet
feed, and publishes the npm packages to GitHub's npm registry under the dist-tag tip, with none of their lifecycle
scripts run, each after the packages it depends on. It never publishes to nuget.org or the public npm registry, and
runs none of the project's commands.

It reports what each feed did: a package pushed or published, or one skipped, which the feed already held. It ends
by saying how many packages it published and skipped, or that it published nothing new.

.PARAMETER Owner
The repository's owner, whose GitHub feed the build is published to.

.PARAMETER Version
The tip build's version, which every package carries.

.PARAMETER Directory
The folder that holds the tip build's packages.

.PARAMETER Token
A token that writes the owner's packages.

.PARAMETER NuGet
Whether the NuGet packages are pushed to the owner's GitHub NuGet feed.

.PARAMETER Npm
Whether the npm packages are published to GitHub's npm registry.

.EXAMPLE
./Publish-TipPackage.ps1 -Owner <owner> -Version 1.3.0-0.tip.20261205.17 -Directory .sandbox/tip-build -Token $token -WhatIf
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $Owner,
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $Directory,
    [string] $Token = '',
    [bool] $NuGet = $true,
    [bool] $Npm = $false
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$problems = @(Test-TipPackage -Directory $Directory -Version $Version)

if ($problems.Count -gt 0) {
    throw "The tip build $Version publishes only packages at its version, and nothing was published: $($problems -join '; ')."
}

$packages = @(Get-PublicationOrder -Package @(Get-PackageInventory -Directory $Directory))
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
    # The registry's key, in a configuration of the run's own, removed once the packages are published.
    $temporary = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path (Get-Location).Path '.sandbox' 'tmp' }
    $configuration = Join-Path $temporary "tip-publish-$([guid]::NewGuid().ToString('N')).npmrc"
    $null = New-Item -ItemType Directory -Force -Path $temporary -WhatIf:$false
    [System.IO.File]::WriteAllText($configuration, "//npm.pkg.github.com/:_authToken=$Token`n")

    try {
        foreach ($package in $npmPackages) {
            if ($PSCmdlet.ShouldProcess($npmRegistry, "Publish $($package.Id) $($package.Version) under tip")) {
                $output = @(npm publish $package.Path --registry $npmRegistry --tag tip --ignore-scripts --userconfig $configuration 2>&1 | ForEach-Object { "$_" })

                # The registry refuses a version it holds, which is the one refusal a tip build skips. Its exit code is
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
                    Write-Host "Published $($package.Id) $($package.Version) to $npmRegistry under tip"
                    $published++
                }
            }
        }
    }
    finally {
        Remove-Item -LiteralPath $configuration -Force -WhatIf:$false
    }
}

if (-not $WhatIfPreference) {
    if ($published -gt 0) {
        Write-Host "The tip build $Version published $published new $(if ($published -eq 1) { 'package' } else { 'packages' })$(if ($skipped -gt 0) { ", and skipped $skipped the feeds already held" })."
    }
    elseif ($skipped -eq 1) {
        Write-Host "The tip build $Version published nothing new: the feed already held its one package."
    }
    elseif ($skipped -gt 1) {
        Write-Host "The tip build $Version published nothing new: the feeds already held all $skipped of its packages."
    }
    else {
        Write-Host "The tip build $Version published nothing new: none of its packages is for a feed it publishes to."
    }
}
