#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Publishes a release's packages to every destination the release workflow names, in dependency order, past what each
already holds, and checks the release at each of them.

.DESCRIPTION
Reads the packages release-packages saved, or the fill rebuilt, checked against their digests. A release names its
destinations with -Destinations, which have to be exactly the destinations the project's publishing configuration
lists, so a configuration that's lost or changed publishes nowhere. The fill names one with -Destination, which the
configuration has to list. The configuration is the dev-workflows.json of the checkout, or with -ConfigurationCommit,
of that commit, read without checking it out. The workspace has to be the top of the repository's checkout, so a job
that checked nothing out is refused rather than read as having no dev-workflows.json.

The release's complete set is each package its release manifest lists, those it carries forward taken from the GitHub
release that published them. An alpha's directory holds nothing, so its set is empty. The fill of a release made before
release manifests, whose directory holds none, takes the packages the directory holds as the set. A release publishes
the directory's packages; the fill publishes the complete set to its one destination.

Before anything is published, the run is refused where a package is an alpha's, where the configuration lists no
destination for an ecosystem of the complete set, where a destination's credential is missing, where nuget.org takes a
NuGet package and the configuration gives no release.nugetUser, or where any copy a destination holds has other content
than the release's file. A copy with the release's content is skipped.

- NuGet: nuget.org takes each package and its symbols package through dotnet nuget push, with -NuGetApiKey, the key its
  trusted publishing gives, run outside the checkout so its global.json doesn't choose the SDK. Any other NuGet
  destination takes each package, with its credential, at the publish resource its own service index names, and its
  symbols package at the symbols publish resource, where the index names one. A push that's redirected is refused
  rather than followed, so the credential reaches only that resource.
- npm: each package is published under the dist-tag of its stage, latest for a stable release and beta, preview or rc
  for a pre-release, unless that tag names a newer version, which it keeps: the package is then published under its
  own tag, dev-workflows-publish-<version>. npm is given the destination as the registry of the package and of its
  scope. The npm registry takes it through its trusted publishing, with public access. Any other registry takes it from
  a folder of the run's own, which holds a temporary .npmrc of its credential alone, only its owner can open, and npm
  reads in place of any project's.

Every run then removes each dist-tag the mechanism owns, a dev-workflows-publish-<version> tag that names that version,
from each npm package of the complete set at each npm destination, and reports one with the prefix that names another
version. It reads the tags again, and fails where a stage's tag isn't the one the run left or a tag it owns remains.
Last, it checks the complete set at every destination it published to, by content, and fails naming each package a
destination lacks or holds with other content.

With -Plan, the run stops after the checks that need no destination, and writes to GITHUB_OUTPUT whether it publishes
an npm package, npm, whether it pushes to nuget.org, nuget-org, and the account nuget.org's trusted publishing gives a
key for, nuget-user. A copy that's downloaded to be compared goes to the runner's temporary folder, or without one, the
workspace's .sandbox, and is removed once compared.

.PARAMETER Directory
The directory the release's packages were saved in.

.PARAMETER Destinations
The addresses of a release's destinations, separated by spaces, as the install command renders them from the
publishing configuration.

.PARAMETER Destination
The one destination the fill publishes to, an address the publishing configuration lists, in any form of it.

.PARAMETER NuGetApiKey
nuget.org's key, as NuGet/login gives it for nuget.org's trusted publishing.

.PARAMETER RegistryCredentials
The credentials of destinations other than nuget.org, the npm registry and GitHub Packages, one line each: a
destination's address, a space, and its secret.

.PARAMETER GitHubToken
The GitHub token: GitHub Packages' credential, and what reads the GitHub releases of the packages the release carries
forward.

.PARAMETER ConfigurationCommit
The full SHA of the commit whose dev-workflows.json gives the publishing configuration, as the fill verified it;
empty reads the checkout's.

.PARAMETER Plan
Stops after the checks that need no destination, and writes the run's plan to GITHUB_OUTPUT.

.PARAMETER Workspace
The top of the repository's checkout, the workflow's workspace unless given.

.PARAMETER Repository
The repository, as owner/name, GITHUB_REPOSITORY unless given.

.EXAMPLE
./Publish-ReleasePackage.ps1 -Directory release-packages -Destinations 'https://api.nuget.org/v3/index.json https://registry.npmjs.org/' -NuGetApiKey $key
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $Directory,
    [string] $Destinations = '',
    [string] $Destination = '',
    [string] $NuGetApiKey = '',
    [string] $RegistryCredentials = '',
    [string] $GitHubToken = '',
    [string] $ConfigurationCommit = '',
    [switch] $Plan,
    [string] $Workspace = $(if ($env:GITHUB_WORKSPACE) { $env:GITHUB_WORKSPACE } else { (Get-Location).Path }),
    [string] $Repository = $env:GITHUB_REPOSITORY
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$fill = [bool] $Destination

if ($fill -eq [bool] $Destinations.Trim()) {
    throw "publish-packages takes destinations in a release, or destination in the fill, and was given $(if ($fill) { 'both' } else { 'neither' })."
}

$Directory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Directory)
$problems = @(Test-DigestFile -Directory $Directory)

if ($problems.Count -gt 0) {
    throw "The packages in $Directory don't match their digests: $($problems -join '; ')."
}

$saved = @(Get-PackageInventory -Directory $Directory)
$alphas = @($saved | Where-Object { $_.Version -cmatch '-alpha\.' } | ForEach-Object { "$($_.Id) $($_.Version)" })

if ($alphas.Count -gt 0) {
    throw "An alpha is never published as a package, so $($alphas -join ', ') stays unpublished."
}

# The publishing configuration: the checkout's dev-workflows.json, or the one at the commit the fill verified. The fill
# publishes only by a dev-workflows.json that gives publishing, so a configuration that's lost never reads as the public
# defaults there.
$publishing = if ($fill) {
    $configured = Read-CheckoutProjectFile -Workspace $Workspace -Commit $ConfigurationCommit -Repository $Repository -Reader publish-packages

    if (-not $configured -or -not $configured.Publishing.Configured) {
        throw "The fill publishes by the publishing configuration in dev-workflows.json, and $(if ($ConfigurationCommit) { "the configuration commit $ConfigurationCommit" } else { 'the checkout' }) gives none."
    }

    $configured.Publishing
}
else {
    Read-PublishingConfiguration -Workspace $Workspace -Commit $ConfigurationCommit -Repository $Repository -Reader publish-packages
}
$listed = @(@($publishing.NuGet) + @($publishing.Npm))

# The destinations the run publishes to: the fill's one, or a release's, which are exactly those the configuration
# lists, so a configuration that's lost, and reads as the public defaults, or that lists others, publishes nowhere.
$targets = @(if ($fill) {
    @(Resolve-ListedDestination -Address $Destination -Publishing $publishing -Reader "publish-packages' destination input")
}
else {
    $named = @(-split $Destinations | ForEach-Object { Resolve-ListedDestination -Address $_ -Publishing $publishing -Reader "publish-packages' destinations input" })
    $namedAddresses = @($named | ForEach-Object { $_.Address })
    $left = @($listed | Where-Object { $namedAddresses -cnotcontains $_.Address } | ForEach-Object { $_.Address })

    if ($left.Count -gt 0) {
        throw "publish-packages' destinations input leaves out $($left -join ', '), which the publishing configuration lists, so the release workflow isn't the one the install command renders from dev-workflows.json."
    }

    $listed
})

$credentials = ConvertFrom-RegistryCredentialInput -Text $RegistryCredentials -Destination $listed

# The runner's temporary folder, or without one, the workspace's .sandbox.
$temporary = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $Workspace '.sandbox' }
$staging = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Join-Path $temporary "publish-packages-$([guid]::NewGuid().ToString('N'))"))
$folders = @{}
$found = [System.Collections.Generic.List[string]]::new()
$completed = $false

# The folder npm runs in for a destination other than the npm registry: an .npmrc holding the destination's credential
# line alone, which only its owner can open, and a package.json that makes the folder npm's project, so npm reads that
# .npmrc in place of any project's. It's named before it's written, so it's removed however its writing ends.
function Get-NpmFolder {
    param([object] $Target)

    if (-not $folders.ContainsKey($Target.Address)) {
        $path = Join-Path $staging "npm-$($folders.Count)"
        $folders[$Target.Address] = $path
        $null = [System.IO.Directory]::CreateDirectory($path)
        [System.IO.File]::WriteAllText((Join-Path $path 'package.json'), "{}`n")
        $writer = [System.IO.StreamWriter]::new((New-CredentialFile -Path (Join-Path $path '.npmrc')))

        try {
            $writer.Write("$(Get-NpmCredentialLine -Destination $Target -Credential $credentials -GitHubToken $GitHubToken)`n")
        }
        finally {
            $writer.Dispose()
        }
    }

    $folders[$Target.Address]
}

# Runs npm against a destination, the package's scope's registry named too, as that comes before --registry wherever
# it's set: from the run's own folder for a destination other than the npm registry.
function Invoke-Npm {
    param([object] $Target, [string] $Id, [string[]] $Arguments)

    $Arguments += @('--registry', $Target.Address)

    if ($Id -cmatch '^(@[^/]+)/') {
        $Arguments += "--$($Matches[1]):registry=$($Target.Address)"
    }

    # The npm registry's packages are public, as a project's are there, and it takes them through trusted publishing.
    if ($Target.Kind -ceq 'NpmRegistry') {
        if ($Arguments[0] -ceq 'publish') { $Arguments += @('--access', 'public') }
        return npm @Arguments 2>&1
    }

    # Only the npm registry takes trusted publishing, so no other registry is offered the job's OIDC token.
    $oidc = @{}
    foreach ($name in 'ACTIONS_ID_TOKEN_REQUEST_URL', 'ACTIONS_ID_TOKEN_REQUEST_TOKEN') { $oidc[$name] = [Environment]::GetEnvironmentVariable($name) }
    $folder = Get-NpmFolder -Target $Target
    Push-Location -LiteralPath $folder

    try {
        foreach ($name in $oidc.Keys) { [Environment]::SetEnvironmentVariable($name, [NullString]::Value) }
        npm @Arguments --userconfig (Join-Path $folder '.npmrc') 2>&1
    }
    finally {
        foreach ($name in $oidc.Keys) { [Environment]::SetEnvironmentVariable($name, ($oidc[$name] ?? [NullString]::Value)) }
        Pop-Location
    }
}

# Refuses a change to a temporary dist-tag on the npm registry through an npm that can't remove one through trusted
# publishing.
$npmChecked = $false

function Assert-NpmDistTagSupport {
    param([object] $Target)

    if ($Target.Kind -ceq 'NpmRegistry' -and -not $script:npmChecked) {
        $version = "$(npm --version 2>&1)".Trim()

        if (-not (Test-NpmDistTagSupport -Version $version)) {
            throw "Changing a temporary dist-tag on the npm registry through trusted publishing takes npm 11.21.0 or later, or 12.2.0 or later on npm 12, and the run's npm is $version."
        }

        $script:npmChecked = $true
    }
}

# Pushes a file to a NuGet destination's publish resource, with its credential, and never follows a redirect: whether
# the destination took it, or held its version already.
function Send-NuGetPackage {
    param([string] $Uri, [object] $Header, [string] $Path, [string] $Label, [string] $Address)

    try {
        $null = Invoke-WebRequest -Method Put -Uri $Uri -Headers @{ $Header.Name = $Header.Value } -Form @{ package = Get-Item -LiteralPath $Path } -MaximumRedirection 0 -TimeoutSec 300 -ErrorAction Stop
        'pushed'
    }
    catch [Microsoft.PowerShell.Commands.HttpResponseException] {
        $status = [int] $_.Exception.Response.StatusCode

        if ($status -ge 300 -and $status -lt 400) {
            # The address is named without its query, which can hold the destination's own secrets.
            $location = $_.Exception.Response.Headers.Location
            $target = if ($location) { [uri]::new([uri] $Uri, $location).GetComponents([System.UriComponents]::SchemeAndServer -bor [System.UriComponents]::Path, [System.UriFormat]::UriEscaped) } else { 'no address' }
            throw "Pushing $Label to $Address was redirected to $target, where its credential isn't sent."
        }

        if ($status -eq 409) {
            return 'held'
        }

        throw "Pushing $Label to $Address failed: $($_.Exception.Message)"
    }
}

# Runs dotnet nuget push against nuget.org from the temporary folder, outside the checkout: whether nuget.org took the
# file or answered it as a duplicate.
function Send-NuGetOrgPackage {
    param([string] $Path, [string] $Label, [object] $Target)

    $null = [System.IO.Directory]::CreateDirectory($temporary)
    Push-Location -LiteralPath $temporary

    try {
        $output = dotnet nuget push $Path --source $Target.Address --api-key $NuGetApiKey --skip-duplicate 2>&1
    }
    finally {
        Pop-Location
    }

    if ($LASTEXITCODE -ne 0) {
        throw "Pushing $Label to $($Target.Address) failed: $($output -join "`n")"
    }

    if (Test-DuplicatePush -Output @($output | ForEach-Object { "$_" })) { 'held' } else { 'pushed' }
}

# A destination's name in what the run says: the npm registry by that name, and any other by its address.
function Get-TargetName {
    param([object] $Target)

    if ($Target.Kind -ceq 'NpmRegistry') { 'the npm registry' } else { $Target.Address }
}

# A problem as a sentence of its own.
function Format-Sentence {
    param([string] $Text)

    "$($Text.Substring(0, 1).ToUpperInvariant())$($Text.Substring(1).TrimEnd('.'))."
}

# What names a copy at a destination that isn't the release's, with each of its differences.
function Format-OtherCopy {
    param([string] $Label, [object] $Target, [string[]] $Differences)

    "the copy of $Label at $(Get-TargetName $Target) isn't the release's: $($Differences -join '; ')"
}

# Refuses a push or a publish a destination answered as a duplicate, unless the destination lists the version within
# the lookup's deadline for a version it accepted, with the release's content.
function Assert-HeldPackage {
    param([object] $Package, [object] $Target, [string] $Action)

    $compared = Compare-DestinationPackage -Package $Package -Destination $Target -Credential $credentials -GitHubToken $GitHubToken -Scratch (Join-Path $staging 'compared') -Accepted
    $label = "$($Package.Id) $($Package.Version)"

    if (@($compared.Differences).Count -gt 0) {
        throw (Format-Sentence (Format-OtherCopy -Label $label -Target $Target -Differences $compared.Differences))
    }

    if (-not $compared.Held) {
        throw "$(Get-TargetName $Target) answered a $Action of $label as a duplicate, and doesn't list that version within the lookup's deadline."
    }
}

try {
    # The release's complete set. Its release manifest lists every package, and each one the release carries forward is
    # taken from the GitHub release that published it. An alpha's directory holds nothing, and a release made before
    # release manifests holds none, which only the fill publishes.
    $manifestPath = Join-Path $Directory 'release-manifest.json'
    $manifested = Test-Path -LiteralPath $manifestPath -PathType Leaf

    if (-not $manifested -and -not $fill -and $saved.Count -gt 0) {
        throw "$Directory holds no release manifest, which a release with packages has. The full gate writes it where each pack job runs actions/comparison-pass and packs through its module, and the job that gathers the packages runs actions/release-manifest."
    }

    $set = @(if ($manifested) {
        $version = try { "$((Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json).version)" } catch { throw "The release manifest in $Directory can't be read: $($_.Exception.Message)" }
        $feed = Join-Path $staging 'feed'

        if (-not $GitHubToken) {
            throw 'The github-token input, which reads the GitHub releases of the packages the release carries forward, is empty.'
        }

        # gh reads the GitHub releases with the token, which is in the environment only while it does.
        $savedToken = $env:GH_TOKEN
        $env:GH_TOKEN = $GitHubToken

        try {
            $null = New-CandidateFeed -Repository $Repository -Version $version -Packages $Directory -Path $feed
        }
        finally {
            $env:GH_TOKEN = $savedToken
        }

        @(Get-PublicationOrder -Package @(Get-PackageInventory -Directory $feed) | Where-Object { $_ })
    }
    else {
        @(Get-PublicationOrder -Package $saved | Where-Object { $_ })
    })

    $packages = @(if ($fill) { $set } else { Get-PublicationOrder -Package $saved | Where-Object { $_ } })
    $ecosystemOf = { param([object] $Target, [object[]] $Of) @($Of | Where-Object { $_.Ecosystem -ceq $Target.Ecosystem }) }
    $reached = @($targets | Where-Object { @(& $ecosystemOf $_ $set).Count -gt 0 })

    if ($fill -and $reached.Count -eq 0) {
        throw "The fill publishes to $Destination, and the release holds no $($targets[0].Ecosystem) package."
    }

    # A release places every package of its complete set: the configuration lists every ecosystem the project packs.
    if (-not $fill) {
        $unplaced = @(Test-PackagePlacement -Package $set -Publishing $publishing)

        if ($unplaced.Count -gt 0) {
            throw (Format-Sentence "$($unplaced -join '; '): it has to list a destination for every ecosystem the project packs")
        }
    }

    # Each destination the run reads or publishes to has its credential.
    foreach ($target in $reached) {
        $missing = switch -CaseSensitive ($target.Kind) {
            'GitHubPackages' { if (-not $GitHubToken) { 'the github-token input' } }
            'NuGetServer' { if (-not $credentials.ContainsKey($target.Address)) { 'its line of registry-credentials' } }
            'NpmServer' { if (-not $credentials.ContainsKey($target.Address)) { 'its line of registry-credentials' } }
        }

        if ($missing) {
            throw "Publishing to $($target.Address) takes its credential, from $missing."
        }
    }

    $nugetOrg = @($targets | Where-Object { $_.Kind -ceq 'NuGetOrg' -and @(& $ecosystemOf $_ $packages).Count -gt 0 })

    if ($nugetOrg.Count -gt 0 -and -not $publishing.NuGetUser) {
        throw "Publishing to $($nugetOrg[0].Address) takes release.nugetUser in dev-workflows.json, the nuget.org account whose trusted publishing gives the run its key, and the configuration gives none."
    }

    if ($Plan) {
        $lines = @(
            "npm=$(([bool] @($reached | Where-Object Ecosystem -CEQ 'npm')).ToString().ToLowerInvariant())"
            "nuget-org=$(([bool] $nugetOrg).ToString().ToLowerInvariant())"
            "nuget-user=$($publishing.NuGetUser)"
        )

        if ($env:GITHUB_OUTPUT) {
            Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value $lines
        }

        Write-Host "Publishes to $(if ($reached) { @($reached | ForEach-Object { Get-TargetName $_ }) -join ', ' } else { 'no destination' })"
        $completed = $true
        return
    }

    if ($nugetOrg.Count -gt 0 -and -not $NuGetApiKey) {
        throw "Publishing to $($nugetOrg[0].Address) takes the key nuget.org's trusted publishing gives, and the run has none."
    }

    # Each NuGet destination's publish resources and their credentials are found before anything is read or pushed.
    $resources = @{}

    foreach ($target in @($reached | Where-Object { $_.Ecosystem -ceq 'NuGet' -and $_.Kind -cne 'NuGetOrg' -and @(& $ecosystemOf $_ $packages).Count -gt 0 })) {
        $resource = Get-NuGetPublishResource -Destination $target -Credential $credentials -GitHubToken $GitHubToken
        $header = Resolve-RegistryCredential -Destination $target -Uri $resource -Push -PublishResource $resource -Credential $credentials -GitHubToken $GitHubToken

        if (-not $header) {
            throw "$($target.Address)'s credential doesn't reach the publish resource its service index names, $resource."
        }

        $symbols = $null

        if (@($packages | Where-Object { $_.Ecosystem -ceq 'NuGet' -and (Test-Path -LiteralPath ([System.IO.Path]::ChangeExtension($_.Path, '.snupkg')) -PathType Leaf) }).Count -gt 0) {
            $symbolsResource = Get-NuGetPublishResource -Destination $target -Symbols -Credential $credentials -GitHubToken $GitHubToken

            if ($symbolsResource) {
                $symbols = [pscustomobject]@{
                    Uri    = $symbolsResource
                    Header = Resolve-RegistryCredential -Destination $target -Uri $symbolsResource -Push -PublishResource $symbolsResource -Credential $credentials -GitHubToken $GitHubToken
                }

                if (-not $symbols.Header) {
                    throw "$($target.Address)'s credential doesn't reach the symbols publish resource its service index names, $symbolsResource."
                }
            }
        }

        $resources[$target.Address] = [pscustomobject]@{ Uri = $resource; Header = $header; Symbols = $symbols }
    }

    # Each package's copy at each destination is read before anything is pushed or published, so a copy that isn't the
    # release's refuses the run before any destination holds part of it, naming every such copy. A copy with the
    # release's content is skipped. The reads only read, so a run under -WhatIf makes them alike.
    $held = @{}
    $before = @(Compare-DestinationSet -Package $packages -Destination $reached -Credential $credentials -GitHubToken $GitHubToken -Scratch (Join-Path $staging 'compared') -Once)
    $refusals = @(
        foreach ($result in $before) {
            foreach ($copy in $result.Differing) { Format-OtherCopy -Label $copy.Label -Target $result.Destination -Differences $copy.Differences }
            if ($result.Failed) { $result.Failed }
        }
    )

    if ($refusals.Count -gt 0) {
        throw (@($refusals | ForEach-Object { Format-Sentence $_ }) -join ' ')
    }

    foreach ($result in $before) {
        $lacking = @($result.Lacks)

        foreach ($package in @(& $ecosystemOf $result.Destination $packages)) {
            $held["$($result.Destination.Address) $($package.Path)"] = @($lacking) -cnotcontains "$($package.Id) $($package.Version)"
        }
    }

    $published = @{}

    foreach ($target in $reached) {
        $name = Get-TargetName $target

        foreach ($package in @(& $ecosystemOf $target $packages)) {
            $label = "$($package.Id) $($package.Version)"
            $holds = $held["$($target.Address) $($package.Path)"]
            $symbolsPath = [System.IO.Path]::ChangeExtension($package.Path, '.snupkg')

            if ($target.Kind -ceq 'NuGetOrg') {
                if ($holds) {
                    Write-Host "$name already holds $label"

                    # A held package's symbols go beside it, so a run that stopped between the two pushes them on the
                    # next.
                    if ((Test-Path -LiteralPath $symbolsPath -PathType Leaf) -and $PSCmdlet.ShouldProcess($name, "Push $label's symbols")) {
                        $took = Send-NuGetOrgPackage -Path $symbolsPath -Label "$label's symbols" -Target $target
                        Write-Host $(if ($took -ceq 'held') { "$name answered $label's symbols as a duplicate" } else { "Pushed $label's symbols to $name" })
                    }
                }
                elseif ($PSCmdlet.ShouldProcess($name, "Push $label")) {
                    # A version that appeared between the read and the push is compared once nuget.org lists it.
                    if ((Send-NuGetOrgPackage -Path $package.Path -Label $label -Target $target) -ceq 'held') {
                        Assert-HeldPackage -Package $package -Target $target -Action push
                        Write-Host "$name already holds $label"
                    }
                    else {
                        Write-Host "Pushed $label to $name"
                    }
                }

                continue
            }

            if ($target.Ecosystem -ceq 'NuGet') {
                $resource = $resources[$target.Address]

                if ($holds) {
                    Write-Host "$name already holds $label"
                }
                elseif ($PSCmdlet.ShouldProcess($name, "Push $label")) {
                    # A version that appeared between the read and the push is compared once the destination lists it.
                    if ((Send-NuGetPackage -Uri $resource.Uri -Header $resource.Header -Path $package.Path -Label $label -Address $name) -ceq 'held') {
                        Assert-HeldPackage -Package $package -Target $target -Action push
                        Write-Host "$name already holds $label"
                    }
                    else {
                        Write-Host "Pushed $label to $name"
                    }
                }

                # A package's symbols go beside it whether the run pushed it or found it held. A symbols package the
                # destination answers as a duplicate isn't compared, as a NuGet server has no standard way to read one
                # back.
                if ($resource.Symbols -and (Test-Path -LiteralPath $symbolsPath -PathType Leaf) -and $PSCmdlet.ShouldProcess($name, "Push $label's symbols")) {
                    $took = Send-NuGetPackage -Uri $resource.Symbols.Uri -Header $resource.Symbols.Header -Path $symbolsPath -Label "$label's symbols" -Address $name
                    Write-Host $(if ($took -ceq 'held') { "$name answered $label's symbols as a duplicate" } else { "Pushed $label's symbols to $name" })
                }

                continue
            }

            if ($holds) {
                Write-Host "$(if ($target.Kind -ceq 'NpmRegistry') { 'The npm registry' } else { $name }) already holds $label"
                continue
            }

            # The stage's tag moves to this version unless it names a newer one, or one outside the version rule, which
            # it keeps: the version is then published under a tag of its own, which the run removes.
            $stage = if ($package.Version -cmatch '-(beta|preview|rc)\.') { $Matches[1] } else { 'latest' }
            $tags = (Read-NpmDistTag -Id $package.Id -Destination $target -Credential $credentials -GitHubToken $GitHubToken).Tags
            $current = if ($tags.Contains($stage)) { $tags[$stage] } else { '' }
            $keeps = $current -and (-not (Test-VersionRule -Version $current) -or (Compare-Version -Left $current -Right $package.Version) -gt 0)
            $tag = if ($keeps) { "dev-workflows-publish-$($package.Version)" } else { $stage }

            if ($PSCmdlet.ShouldProcess($name, "Publish $label under $tag")) {
                if ($keeps) { Assert-NpmDistTagSupport -Target $target }
                $output = Invoke-Npm -Target $target -Id $package.Id -Arguments @('publish', $package.Path, '--tag', $tag)

                if ($LASTEXITCODE -ne 0) {
                    # A version that appeared between the read and the publish is compared once the registry lists it.
                    if (Test-DuplicatePush -Output @($output | ForEach-Object { "$_" })) {
                        Assert-HeldPackage -Package $package -Target $target -Action publish
                        Write-Host "$(if ($target.Kind -ceq 'NpmRegistry') { 'The npm registry' } else { $name }) already holds $label"
                        continue
                    }

                    throw "Publishing $label to $name failed: $($output -join "`n")"
                }

                $published["$($target.Address) $($package.Id)"] = [pscustomobject]@{ Version = $package.Version; Stage = $stage; Tag = $tag; Kept = $current }
                Write-Host "Published $label to $name under $tag$(if ($keeps) { ", as its $stage tag names $current" })"
            }
        }
    }

    # Every run removes the tags the mechanism owns from each npm package of the complete set at each npm destination,
    # whether or not it published the package, and then reads the tags again: the stage's tag is the one the run left,
    # and no tag it owns remains.
    $prefix = 'dev-workflows-publish-'

    foreach ($target in @($reached | Where-Object Ecosystem -CEQ 'npm')) {
        $name = Get-TargetName $target

        foreach ($package in @(& $ecosystemOf $target $set)) {
            $made = $published["$($target.Address) $($package.Id)"]
            $owned = { param($Tags) @($Tags.Keys | Where-Object { $_.StartsWith($prefix, [System.StringComparison]::Ordinal) -and $Tags[$_] -ceq $_.Substring($prefix.Length) }) }
            $left = {
                param($Tags)
                (-not $made -or $Tags[$made.Stage] -ceq $(if ($made.Tag -ceq $made.Stage) { $made.Version } else { $made.Kept })) -and (& $owned $Tags).Count -eq 0
            }.GetNewClosure()

            # A version the run published is read once the registry lists the tag it was published under.
            $shows = if ($made) { { param($Tags) $Tags[$made.Tag] -ceq $made.Version }.GetNewClosure() } else { $null }
            $read = Read-NpmDistTag -Id $package.Id -Destination $target -Credential $credentials -GitHubToken $GitHubToken -Until $shows
            $tags = $read.Tags

            if ($made -and -not $read.Accepted) {
                $found.Add("$name doesn't list $($package.Id) $($made.Version) under $($made.Tag) within the lookup's deadline, so its dist-tags are left for the next run to check")
                continue
            }

            foreach ($other in @($tags.Keys | Where-Object { $_.StartsWith($prefix, [System.StringComparison]::Ordinal) -and $tags[$_] -cne $_.Substring($prefix.Length) })) {
                Write-Warning "$($package.Id)'s tag $other at $name names $($tags[$other]), not the version it's named for, so the run leaves it."
            }

            $removing = @(& $owned $tags)

            foreach ($tag in $removing) {
                if (-not $PSCmdlet.ShouldProcess($name, "Remove $($package.Id)'s tag $tag")) { continue }
                Assert-NpmDistTagSupport -Target $target
                $output = Invoke-Npm -Target $target -Id $package.Id -Arguments @('dist-tag', 'rm', $package.Id, $tag)

                if ($LASTEXITCODE -ne 0) {
                    $setting = if ($target.Kind -ceq 'NpmRegistry') { ". Trusted publishing removes a dist-tag only where the package's trusted publisher allows npm dist-tag, which is off by default" } else { '' }
                    $found.Add("removing $($package.Id)'s tag $tag from $name failed: $(@($output | ForEach-Object { "$_" }) -join ' ')$setting")
                }
                else {
                    Write-Host "Removed $($package.Id)'s tag $tag from $name"
                }
            }

            if ($WhatIfPreference) { continue }

            $after = if ($removing.Count -gt 0) { Read-NpmDistTag -Id $package.Id -Destination $target -Credential $credentials -GitHubToken $GitHubToken -Until $left } else { [pscustomobject]@{ Tags = $tags; Accepted = (& $left $tags) } }

            if (-not $after.Accepted) {
                $shown = @($after.Tags.Keys | ForEach-Object { "$_ $($after.Tags[$_])" }) -join ', '
                $wanted = @(
                    if ($made) { "its $($made.Stage) tag naming $(if ($made.Tag -ceq $made.Stage) { $made.Version } else { $made.Kept })" }
                    'no tag publish-packages owns'
                ) -join ' and '
                $found.Add("$($package.Id)'s dist-tags at $name are $(if ($shown) { $shown } else { 'none' }), where the run leaves $wanted")
            }
        }
    }

    if ($WhatIfPreference) {
        $completed = $true
        return
    }

    # The publication check: every package of the complete set at every destination the run published to, by content,
    # each version asked again within the lookup's deadline for a version the destination accepted.
    foreach ($result in @(Compare-DestinationSet -Package $set -Destination $reached -Credential $credentials -GitHubToken $GitHubToken -Scratch (Join-Path $staging 'compared') -Accepted)) {
        $name = Get-TargetName $result.Destination
        foreach ($copy in $result.Differing) { $found.Add((Format-OtherCopy -Label $copy.Label -Target $result.Destination -Differences $copy.Differences)) }
        if ($result.Lacks.Count -gt 0) { $found.Add("$name lacks $($result.Lacks -join ', ')") }
        if ($result.Failed) { $found.Add($result.Failed) }

        if ($result.Lacks.Count + $result.Differing.Count -eq 0 -and -not $result.Failed) {
            $count = @(& $ecosystemOf $result.Destination $set).Count
            Write-Host "$name holds $(if ($count -eq 1) { "the release's $($result.Destination.Ecosystem) package" } else { "each of the release's $count $($result.Destination.Ecosystem) packages" }) with the release's content"
        }
    }

    $completed = $true
}
finally {
    # Removed outside ShouldProcess, as a read writes it under -WhatIf alike. A folder left behind, which can hold a
    # credential, fails the run, and where a failure already stopped it, goes beside that failure as a warning.
    if (Test-Path -LiteralPath $staging) {
        try {
            [System.IO.Directory]::Delete($staging, $true)
        }
        catch {
            $removal = "removing $staging, which holds the run's credentials and the packages it read, failed: $($_.Exception.GetBaseException().Message)"

            if ($completed) { $found.Add($removal) } else { Write-Warning (Format-Sentence $removal) }
        }
    }
}

if ($found.Count -gt 0) {
    throw "The release isn't published as it has to be: $(($found -join '; ').TrimEnd('.'))."
}
