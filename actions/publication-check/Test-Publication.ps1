#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Checks that each package of a release is at every destination the project's publishing configuration lists, with the
release's content.

.DESCRIPTION
Reads the release's complete set of packages from the directory release-packages saved them in, checked against its
digests, as the release versions its packages: under single package versioning, each package the directory holds, and
under individual package versioning, each package its release manifest lists, those the release carries forward taken
from the GitHub release that published them and checked by that release's digests. Each package is compared by its
content at every destination the publishing configuration lists for its ecosystem, or with -Destination, at that
destination alone: a NuGet package by its entries, leaving out .signature.p7s, and an npm package by its SHA-512. A
destination that doesn't list a version yet is asked again within the lookup's deadline. Once a destination lacks a
package after those waits, its other packages are read once, without waiting. Every package each destination lacks,
every copy whose content isn't the release's, each destination that couldn't be read, and, checking every
destination, each package whose ecosystem the configuration lists no destination for, is named, and any of them
refuses the run. The configuration is the dev-workflows.json of the checkout, or with -ConfigurationCommit, of that
commit, read without checking it out. A copy that's downloaded to be compared goes to the runner's temporary folder, or without one, the
workspace's .sandbox, and is removed once the check ends.

.PARAMETER Directory
The directory release-packages saved the release's packages in.

.PARAMETER Versioning
How the release versions its packages, single or individual, as the release check's versioning output gives it.

.PARAMETER Destination
The one destination to check, an address the publishing configuration lists, in any form of it that
publish-packages takes; empty checks every destination it lists.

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
    [ValidateSet('single', 'individual')] [string] $Versioning = 'single',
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

# The destination named is matched in its canonical form, as publish-packages matches the destination its input names.
if ($Destination) {
    # An address is tried as each ecosystem's destination, and refused naming why where it's neither's.
    $unread = [System.Collections.Generic.List[string]]::new()
    $named = @(foreach ($ecosystem in 'NuGet', 'npm') {
            try {
                $canonical = (ConvertTo-PublishingDestination -Ecosystem $ecosystem -Address $Destination).Address
            }
            catch {
                $unread.Add("as $ecosystem's, $($_.Exception.Message.TrimEnd('.'))")
                continue
            }

            $listed | Where-Object { $_.Ecosystem -ceq $ecosystem -and $_.Address -ceq $canonical }
        })
    $destinations = @($named | Select-Object -First 1)

    if ($unread.Count -eq 2) {
        throw "publication-check's destination names $Destination, which isn't a destination's address: $($unread -join '; ')."
    }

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
    $set = if ($Versioning -ceq 'individual') {
        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
            throw "The release versions its packages individually, and $Directory holds no release manifest."
        }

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

    # Checking every destination, each package is placed somewhere: the configuration lists every ecosystem the
    # project packs.
    if (-not $Destination) {
        foreach ($problem in @(Test-PackagePlacement -Package $set -Publishing $publishing)) {
            $found.Add($problem)
        }
    }

    $results = @(Compare-DestinationSet -Package $set -Destination $destinations -Credential $credentials -GitHubToken $GitHubToken -Scratch (Join-Path $staging 'compared'))

    foreach ($result in $results) {
        $address = $result.Destination.Address
        $count = @($set | Where-Object { $_.Ecosystem -ceq $result.Destination.Ecosystem }).Count

        foreach ($copy in $result.Differing) {
            $found.Add("the copy of $($copy.Label) at $address isn't the release's: $($copy.Differences -join '; ')")
        }

        if ($result.Lacks.Count -gt 0) {
            $found.Add("$address lacks $($result.Lacks -join ', ')")
        }

        if ($result.Failed) {
            $found.Add($result.Failed)
        }

        if ($count -eq 0) {
            Write-Host "$address takes $($result.Destination.Ecosystem) packages, and the release has none"
        }
        elseif ($result.Lacks.Count + $result.Differing.Count -eq 0 -and -not $result.Failed) {
            $counted = if ($count -eq 1) { "the release's $($result.Destination.Ecosystem) package" } else { "each of the release's $count $($result.Destination.Ecosystem) packages" }
            Write-Host "$address holds $counted with the release's content"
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
