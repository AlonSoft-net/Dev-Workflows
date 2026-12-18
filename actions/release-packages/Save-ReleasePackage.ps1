#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Saves a release's packages, as its GitHub release holds them, into a directory to publish from.

.DESCRIPTION
The first run for a tag takes the packages the full-gate run built, attaches them to the tag's GitHub release with a
SHA256SUMS file naming each package's digest, the digests last, and saves what the release then holds. A later run
for the same tag saves the attached packages again; a release whose digests were never attached is attached afresh
from the full-gate run. Every saved package is checked against its digest, and the directory is written to the
step's outputs. An alpha's release is its tag alone, so its run attaches nothing, and saves no package beside an
empty digests file. Where the project versions its packages individually, the packages are attached only where the
baseline the release manifest records is the release's baseline still, and the GitHub release's notes list the
packages the release publishes, from its release manifest, and name each package that baseline listed that it no
longer lists.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER Tag
The release tag.

.PARAMETER GateRunId
The full-gate run the release check found, which holds the packages it built.

.PARAMETER PackagesArtifact
The name of the artifact the full-gate run keeps the packages in.

.PARAMETER Directory
The directory the packages are saved in.

.PARAMETER Name
The project's name, which titles the GitHub release with the version.

.PARAMETER Changelog
The changelog's path in the repository, which the GitHub release links to at the tag.

.PARAMETER Versioning
How the project versions its packages, as the release check gives it: single or individual.

.EXAMPLE
./Save-ReleasePackage.ps1 -Repository <owner>/<repository> -Tag v1.0.0-preview.1 -GateRunId 123 -PackagesArtifact packages -Directory release -Name <Project>
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Repository,
    [Parameter(Mandatory)] [string] $Tag,
    [Parameter(Mandatory)] [string] $GateRunId,
    [Parameter(Mandatory)] [string] $PackagesArtifact,
    [Parameter(Mandatory)] [string] $Directory,
    [Parameter(Mandatory)] [string] $Name,
    [string] $Changelog = 'CHANGELOG.md',
    [ValidateSet('single', 'individual')] [string] $Versioning = 'single'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

# The release manifest among the files of the full-gate run's packages, checked against the release.
function Read-ArtifactManifest {
    param([Parameter(Mandatory)] [System.IO.FileInfo[]] $Files)

    $manifestFile = @($Files | Where-Object Name -CEQ 'release-manifest.json')

    if ($manifestFile.Count -ne 1) {
        $holds = "holds $($manifestFile.Count) release-manifest.json files"
        throw "The artifact $PackagesArtifact of run $GateRunId $holds, where the project versions its packages individually and its release has one."
    }

    $manifest = try { Get-Content -LiteralPath $manifestFile[0].FullName -Raw | ConvertFrom-Json -NoEnumerate } catch { $null }
    $problems = @(Test-ReleaseManifest -Manifest $manifest -Repository $Repository -Version $version)

    if ($problems.Count -gt 0) {
        throw "The release manifest in the artifact $PackagesArtifact of run $GateRunId $($problems -join ', ')."
    }

    $manifest
}

# The part of the GitHub release's notes that lists the packages the release publishes, from its release manifest, and
# names each package the baseline it records listed that it no longer lists.
function Get-ReleaseNote {
    param([Parameter(Mandatory)] [object] $Manifest, [Parameter(Mandatory)] [string] $Baseline)

    $listed = @($Manifest.packages.PSObject.Properties | ForEach-Object Name)
    $published = @($Manifest.packages.PSObject.Properties | Where-Object { "$($_.Value)" -ceq $version })
    $rows = @($published | ForEach-Object { "| $($_.Name) | $version |" })
    $carried = 'It carries every other package it lists forward, at the version its release manifest gives.'
    $lines = @('The packages it publishes:', '', '| Package | Version |', '| --- | --- |') + $rows + @('', $carried)
    $before = Read-RecordedBaseline -Repository $Repository -Manifest $Manifest -Directory $Baseline

    if ($before.Manifest) {
        $removed = @($before.Manifest.packages.PSObject.Properties | ForEach-Object Name | Where-Object { $listed -notcontains $_ })

        if ($removed.Count -gt 0) {
            $lines += @('', "It no longer lists $($removed -join ', '), which $($before.Version) listed.")
        }
    }

    $lines -join "`n"
}

function Invoke-GitHubCli {
    param([Parameter(Mandatory)] [string[]] $Argument)

    $output = gh @Argument 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "gh $($Argument -join ' ') failed: $($output -join "`n")"
    }
}

$version = $Tag -replace '^v', ''

if ($version -cmatch '-alpha\.') {
    $null = New-Item -ItemType Directory -Path $Directory -Force
    New-DigestFile -Directory $Directory -Path (Join-Path $Directory 'SHA256SUMS')
    Write-Host "$Tag is an alpha, whose release is its tag alone, so no package is attached or saved."

    if ($env:GITHUB_OUTPUT) {
        Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "directory=$((Resolve-Path -LiteralPath $Directory).Path)"
    }

    return
}

$release = Invoke-GitHubApi -Path "repos/$Repository/releases/tags/$Tag" -AllowNotFound
$attached = $release -and @($release.assets | ForEach-Object { $_.name }) -ccontains 'SHA256SUMS'

if (-not $attached) {
    # The run's packages are staged in the runner's temporary folder, or the checkout's ignored .sandbox off a runner.
    $staging = Join-Path $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $PSScriptRoot '..' '..' '.sandbox' }) "release-packages-$([guid]::NewGuid().ToString('N'))"
    $baseline = "$staging-baseline"

    try {
        Save-RunArtifact -Repository $Repository -RunId $GateRunId -Name $PackagesArtifact -Directory $staging
        $files = @(Get-ChildItem -LiteralPath $staging -File -Recurse)

        if ($files.Count -eq 0) {
            throw "The artifact $PackagesArtifact of run $GateRunId holds no file."
        }

        $digests = Join-Path $staging 'SHA256SUMS'
        New-DigestFile -Directory $staging -Path $digests

        $notes = "What $Name $version changed is in the [changelog](https://github.com/$Repository/blob/$Tag/$Changelog)."

        # The release is held to the baseline its release manifest records until its packages are attached, which starts
        # its publication.
        if ($Versioning -ceq 'individual') {
            $manifest = Read-ArtifactManifest -Files $files
            $baselineProblem = Test-ReleaseBaseline -Repository $Repository -Manifest $manifest -Directory $baseline

            if ($baselineProblem) {
                throw "$baselineProblem."
            }

            $notes += "`n`n" + (Get-ReleaseNote -Manifest $manifest -Baseline $baseline)
        }

        if (-not $release) {
            $prerelease = if ($version.Contains('-')) { '--prerelease' } else { '--latest' }
            Invoke-GitHubCli -Argument 'release', 'create', $Tag, '--repo', $Repository, '--verify-tag', '--title', "$Name $version", '--notes', $notes, $prerelease
        }
        else {
            # A release whose digests were never attached published nothing, so what it holds is attached again. Under
            # individual package versioning, its notes list the packages it publishes, whoever created it.
            foreach ($asset in $release.assets) {
                Invoke-GitHubCli -Argument 'api', '--method', 'DELETE', "repos/$Repository/releases/assets/$($asset.id)"
            }

            if ($Versioning -ceq 'individual') {
                Invoke-GitHubCli -Argument 'release', 'edit', $Tag, '--repo', $Repository, '--notes', $notes
            }
        }

        Invoke-GitHubCli -Argument (@('release', 'upload', $Tag, '--repo', $Repository) + $files.FullName)
        Invoke-GitHubCli -Argument 'release', 'upload', $Tag, '--repo', $Repository, $digests
    }
    finally {
        Remove-Item -LiteralPath $staging, $baseline -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$null = New-Item -ItemType Directory -Path $Directory -Force
Invoke-GitHubCli -Argument 'release', 'download', $Tag, '--repo', $Repository, '--dir', $Directory, '--clobber'
$problems = @(Test-DigestFile -Directory $Directory)

if ($problems.Count -gt 0) {
    throw "The packages attached to $Tag don't match their digests: $($problems -join '; ')."
}

$saved = @(Get-ChildItem -LiteralPath $Directory -File | Where-Object { $_.Name -cne 'SHA256SUMS' })
Write-Host "Saved $($saved.Count) packages of $Tag to $Directory, each matching its digest."

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "directory=$((Resolve-Path -LiteralPath $Directory).Path)"
}
