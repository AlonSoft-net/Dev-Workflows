#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Writes a release's release manifest beside the packages it publishes, merged from every pack job's decisions.

.DESCRIPTION
Reads each package-decisions.json under the folder the pack jobs' decisions were downloaded to. Where there's none, as
for a project whose packages share the product version, a version released already or an alpha, it writes nothing and
says so. Otherwise it merges them into release-manifest.json in the packages' folder, once they stand together and the
folder holds exactly the packages they publish, each with the dependencies the release's versions give it.

The step's output names the release manifest's path, empty where none was written.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER Commit
The commit the run checks.

.PARAMETER Decisions
The folder the pack jobs' decisions were downloaded to, each a package-decisions.json.

.PARAMETER Packages
The folder holding the packages every pack job kept for the release.

.EXAMPLE
./Write-ReleaseManifest.ps1 -Repository sample-org/sample -Commit (git rev-parse HEAD) -Decisions decisions -Packages artifacts/packages
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
    [Parameter(Mandatory)] [ValidatePattern('^[0-9a-f]{40}$')] [string] $Commit,
    [Parameter(Mandatory)] [string] $Decisions,
    [Parameter(Mandatory)] [string] $Packages
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module ([System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1'))) -Force

$Decisions = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Decisions)
$Packages = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Packages)
$kept = @(
    if (Test-Path -LiteralPath $Decisions -PathType Container) {
        Get-ChildItem -LiteralPath $Decisions -File -Recurse -Filter 'package-decisions.json'
    }
)
$path = ''

if ($kept.Count -gt 0) {
    $path = New-ReleaseManifest -Repository $Repository -Commit $Commit -Decisions $Decisions -Packages $Packages
    $manifest = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    $rows = @($manifest.packages.PSObject.Properties | ForEach-Object { "| $($_.Name) | $($_.Value) |" })
    Write-Host "The release manifest of $($manifest.version), in $path, lists:"
    $manifest.packages.PSObject.Properties | ForEach-Object { Write-Host "  $($_.Name) $($_.Value)" }

    if ($env:GITHUB_STEP_SUMMARY) {
        $heading = "### The release manifest of $($manifest.version)", '', '| Package | Version |', '| --- | --- |'
        Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value (@($heading) + $rows + '')
    }
}
else {
    $reasons = 'its packages share the product version, or its version is released already or an alpha'
    Write-Host "No pack job kept decisions under $Decisions, so the release has no release manifest: $reasons."
}

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "manifest=$path"
}
