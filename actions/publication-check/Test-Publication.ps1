#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Checks that each package of a release is at every destination the project's publishing configuration lists, with the
release's content.

.DESCRIPTION
Reads the release's complete set of packages from the directory release-packages saved them in, checked against its
digests: each package the directory holds, and where it holds a release manifest, each package the manifest carries
forward, taken from the GitHub release that published it and checked by that release's digests. Each package is
compared by its content at every destination the publishing configuration lists for its ecosystem, or with
-Destination, at that destination alone: a NuGet package by its entries, leaving out .signature.p7s, and an npm package
by its SHA-512. A destination that doesn't list a version yet is asked again within the lookup's deadline. Once a
destination lacks a package after those waits, its other packages are read once, without waiting. Every package each
destination lacks, and every copy whose content isn't the release's, is named, and any of them refuses the run. The
configuration is the dev-workflows.json of the checkout, or with -ConfigurationCommit, of that commit, read without
checking it out. A copy that's downloaded to be compared goes to the runner's temporary folder, or without one, the
workspace's .sandbox, and is removed once the check ends.

.PARAMETER Directory
The directory release-packages saved the release's packages in.

.PARAMETER Destination
The one destination to check, as the publishing configuration lists it; empty checks every destination it lists.

.PARAMETER RegistryCredentials
The credential of each configured destination that's read with one, one line each: the destination's address, a space
and the secret.

.PARAMETER GitHubToken
The token GitHub Packages is read with.

.PARAMETER ConfigurationCommit
The full SHA of the commit whose dev-workflows.json gives the publishing configuration, as the fill verified it;
empty reads the checkout's.

.PARAMETER Workspace
The top of the repository's checkout, the workflow's workspace unless given.

.PARAMETER Repository
The repository, as owner/name, GITHUB_REPOSITORY unless given.

.EXAMPLE
./Test-Publication.ps1 -Directory release-packages
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Directory,
    [string] $Destination = '',
    [string] $RegistryCredentials = '',
    [string] $GitHubToken = '',
    [string] $ConfigurationCommit = '',
    [string] $Workspace = $(if ($env:GITHUB_WORKSPACE) { $env:GITHUB_WORKSPACE } else { (Get-Location).Path }),
    [string] $Repository = $env:GITHUB_REPOSITORY
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$problems = @(Test-DigestFile -Directory $Directory)

if ($problems.Count -gt 0) {
    throw "The packages in $Directory don't match their digests: $($problems -join '; ')."
}

$publishing = Read-PublishingConfiguration -Workspace $Workspace -Commit $ConfigurationCommit -Repository $Repository -Reader publication-check
$listed = @(@($publishing.NuGet) + @($publishing.Npm))
$credentials = ConvertFrom-RegistryCredentialInput -Text $RegistryCredentials -Destination $listed
$destinations = $listed

if ($Destination) {
    $destinations = @($listed | Where-Object { $_.Address -ceq $Destination })

    if ($destinations.Count -eq 0) {
        throw "publication-check's destination names $Destination, which the publishing configuration doesn't list: it lists $(@($listed | ForEach-Object Address) -join ', ')."
    }
}

# The runner's temporary folder, or without one, the workspace's .sandbox.
$temporary = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $Workspace '.sandbox' }
$staging = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Join-Path $temporary "publication-check-$([guid]::NewGuid().ToString('N'))"))
$manifestPath = Join-Path $Directory 'release-manifest.json'
$found = [System.Collections.Generic.List[string]]::new()

try {
    # The release's complete set. Under individual package versioning, its release manifest lists every package, and
    # each one the release carries forward is taken from the GitHub release that published it.
    $set = if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
        $version = try {
            "$((Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json).version)"
        }
        catch {
            throw "The release manifest in $Directory can't be read: $($_.Exception.Message)"
        }

        $feed = Join-Path $staging 'feed'
        $null = New-CandidateFeed -Repository $Repository -Version $version -Packages $Directory -Path $feed
        @(Get-PackageInventory -Directory $feed)
    }
    else {
        @(Get-PackageInventory -Directory $Directory)
    }

    foreach ($target in $destinations) {
        $packages = @($set | Where-Object { $_.Ecosystem -ceq $target.Ecosystem })
        $lacking = [System.Collections.Generic.List[string]]::new()
        $differing = 0

        foreach ($package in $packages) {
            # nuget.org and the npm registry are read as their ecosystem's public registry, with no credential.
            $comparing = @{ Package = $package; Expected = ($lacking.Count -eq 0); Scratch = (Join-Path $staging 'compared') }

            if ($target.Kind -cnotin 'NuGetOrg', 'NpmRegistry') {
                $comparing.Destination = $target
                $comparing.Credential = $credentials
                $comparing.GitHubToken = $GitHubToken
            }

            $compared = Compare-DestinationPackage @comparing
            $label = "$($package.Id) $($package.Version)"

            if (-not $compared.Held) {
                $lacking.Add($label)
            }
            elseif (@($compared.Differences).Count -gt 0) {
                $differing++
                $found.Add("the copy of $label at $($target.Address) isn't the release's: $(@($compared.Differences) -join '; ')")
            }
        }

        if ($lacking.Count -gt 0) {
            $found.Add("$($target.Address) lacks $($lacking -join ', ')")
        }
        elseif ($packages.Count -eq 0) {
            Write-Host "$($target.Address) takes $($target.Ecosystem) packages, and the release has none"
        }
        elseif ($differing -eq 0) {
            $counted = if ($packages.Count -eq 1) { "the release's $($target.Ecosystem) package" } else { "each of the release's $($packages.Count) $($target.Ecosystem) packages" }
            Write-Host "$($target.Address) holds $counted with the release's content"
        }
    }
}
finally {
    if (Test-Path -LiteralPath $staging) {
        try {
            Remove-Item -LiteralPath $staging -Recurse -Force
        }
        catch {
            Write-Warning "Removing $staging, which holds the release's packages as the check read them, failed: $($_.Exception.Message)"
        }
    }
}

if ($found.Count -gt 0) {
    throw "The release isn't at every destination with its content: $($found -join '; ')."
}
