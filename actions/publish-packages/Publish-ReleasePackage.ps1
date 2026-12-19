#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Publishes a release's saved packages to a destination of each ecosystem, in dependency order, past what each already
holds.

.DESCRIPTION
Reads the packages release-packages saved, checked against their digests, and publishes each after the packages of
the release it depends on, to the destinations named. Each has to be one the project's publishing configuration lists:
the dev-workflows.json of the checkout, or with -ConfigurationCommit, of that commit, read without checking it out.
The workspace has to be the top of the repository's checkout, so a job that checked nothing out is refused rather
than read as having no dev-workflows.json.
An alpha's package is never published, so one stops the run before any destination is called.
Before anything is pushed or published, each package's copy at its destination, nuget.org's and the npm registry's
included, is compared with the release's file by its content. A copy with the release's content is skipped. Where any
copy differs, the run is refused before anything is pushed, naming the destination, the package, the version and each
difference of every such copy. A push or a publish the destination answers as a duplicate, for a version that appeared
since, is compared once the destination lists the version, within the lookup's deadline. Under -WhatIf the copies are
read and compared alike, so a described run says what a real one would. A copy that's downloaded to be compared goes
to the runner's temporary folder, or without one, the workspace's .sandbox, and is removed once compared, with any
folder its download made.

- NuGet: nuget.org takes each package through dotnet nuget push, with -NuGetApiKey, the key its trusted publishing
  gives, and with -NuGetSymbols, the symbols package of one it already holds on its own. GitHub Packages and any other
  NuGet server take each package, with its credential, at the publish resource their own service index names. A push
  that's redirected is refused rather than followed, so the credential reaches only that resource. With -NuGetSymbols,
  each package's symbols package goes to the symbols publish resource the index names, beside a package the destination
  took or already held, and an index that names none refuses the run before any push. A symbols package the destination
  answers as a duplicate isn't compared, as a NuGet server has no standard way to read one back.
- npm: each package is published under the dist-tag of its stage, latest for a stable release and beta, preview or rc
  for a pre-release. npm is given the destination as the registry of the package and of its scope, which no project's
  .npmrc or package's publishConfig overrides. The npm registry takes it through its trusted publishing, with public
  access. Any other registry takes it from a folder of the run's own, which holds a temporary .npmrc of its credential
  alone, only its owner can open, and npm reads in place of any project's.

.PARAMETER Directory
The directory release-packages saved the packages in.

.PARAMETER NuGetSource
The NuGet destination's service index; empty publishes no NuGet package.

.PARAMETER NuGetApiKey
nuget.org's key, as its trusted publishing gives it.

.PARAMETER NuGetSymbols
Whether the NuGet destination takes symbols packages beside the packages, as nuget.org does; a destination whose
service index names no symbols publish resource is refused where it's true.

.PARAMETER NpmRegistry
The npm destination's registry; empty publishes no npm package.

.PARAMETER Npm
The input npm-registry replaced, refused whenever it's given.

.PARAMETER RegistryCredentials
The credentials of destinations other than nuget.org, the npm registry and GitHub Packages, one line each: a
destination's address, a space, and its secret.

.PARAMETER GitHubToken
The GitHub token, GitHub Packages' credential.

.PARAMETER ConfigurationCommit
The full SHA of the commit whose dev-workflows.json gives the publishing configuration, as the fill verified it;
empty reads the checkout's.

.PARAMETER Workspace
The top of the repository's checkout, the workflow's workspace unless given.

.PARAMETER Repository
The repository, as owner/name, GITHUB_REPOSITORY unless given.

.EXAMPLE
./Publish-ReleasePackage.ps1 -Directory release-packages -NuGetSource https://api.nuget.org/v3/index.json -NuGetApiKey $key
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $Directory,
    [string] $NuGetSource = '',
    [string] $NuGetApiKey = '',
    [bool] $NuGetSymbols = $true,
    [string] $NpmRegistry = '',
    [string] $Npm = '',
    [string] $RegistryCredentials = '',
    [string] $GitHubToken = '',
    [string] $ConfigurationCommit = '',
    [string] $Workspace = $(if ($env:GITHUB_WORKSPACE) { $env:GITHUB_WORKSPACE } else { (Get-Location).Path }),
    [string] $Repository = $env:GITHUB_REPOSITORY
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

if ($Npm) {
    throw "publish-packages takes npm-registry in place of npm: npm-registry: https://registry.npmjs.org/ publishes to the npm registry."
}

$problems = @(Test-DigestFile -Directory $Directory)

if ($problems.Count -gt 0) {
    throw "The packages in $Directory don't match their digests: $($problems -join '; ')."
}

$packages = @(Get-PublicationOrder -Package @(Get-PackageInventory -Directory $Directory))
$alphas = @($packages | Where-Object { $_.Version -cmatch '-alpha\.' } | ForEach-Object { "$($_.Id) $($_.Version)" })

if ($alphas.Count -gt 0) {
    throw "An alpha is never published as a package, so $($alphas -join ', ') stays unpublished."
}

# Runs git in the workspace: Succeeded, whether it exited with success, Answer, the lines it wrote to stdout, and Said,
# everything it wrote, for a failure's message. What it writes to stderr, such as a warning or a trace, isn't its
# answer.
function Invoke-WorkspaceGit {
    param([string[]] $Arguments)

    $written = @(& git -C $Workspace @Arguments 2>&1)

    [pscustomobject]@{
        Succeeded = $LASTEXITCODE -eq 0
        Answer    = @($written | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
        Said      = @($written | ForEach-Object { "$_" }) -join "`n"
    }
}

# The publishing configuration: the checkout's dev-workflows.json, or the one at the commit the fill verified.
$top = Invoke-WorkspaceGit -Arguments 'rev-parse', '--show-cdup'

if (-not $top.Succeeded) {
    throw "publish-packages reads the publishing configuration from the repository's checkout, and git finds none at ${Workspace}: $($top.Said)"
}

if ("$($top.Answer -join '')".Trim()) {
    throw "publish-packages reads the publishing configuration from the top of the repository's checkout, and $Workspace is a folder inside one."
}

$text = $null

if ($ConfigurationCommit) {
    if ($ConfigurationCommit -cnotmatch '^[0-9a-f]{40}$') {
        throw "The configuration commit $ConfigurationCommit isn't a full commit SHA."
    }

    $listed = Invoke-WorkspaceGit -Arguments 'ls-tree', '--name-only', $ConfigurationCommit, '--', 'dev-workflows.json'

    if (-not $listed.Succeeded) {
        throw "Reading the configuration commit $ConfigurationCommit in $Workspace failed: $($listed.Said)"
    }

    if ($listed.Answer.Count -gt 0) {
        $shown = Invoke-WorkspaceGit -Arguments 'show', "${ConfigurationCommit}:dev-workflows.json"

        if (-not $shown.Succeeded) {
            throw "Reading dev-workflows.json at $ConfigurationCommit failed: $($shown.Said)"
        }

        $text = $shown.Answer -join "`n"
    }
}
elseif (Test-Path -LiteralPath (Join-Path $Workspace 'dev-workflows.json') -PathType Leaf) {
    $text = [System.IO.File]::ReadAllText((Join-Path $Workspace 'dev-workflows.json'))
}

$publishing = if ($null -eq $text) {
    Get-DefaultPublishing
}
else {
    if ($Repository -notmatch '^[\w.-]+/[\w.-]+$') {
        throw "publish-packages reads the repository it publishes from as owner/name, as GITHUB_REPOSITORY gives it, where it was given $Repository."
    }

    (ConvertFrom-ProjectFile -Text $text -Repository $Repository).Publishing
}

$credentials = ConvertFrom-RegistryCredentialInput -Text $RegistryCredentials -Destination (@($publishing.NuGet) + @($publishing.Npm))

# The destination an input names, which the configuration has to list for its ecosystem.
function Resolve-NamedDestination {
    param([string] $Ecosystem, [string] $Address, [string] $InputName, [object[]] $Listed)

    try {
        $named = ConvertTo-PublishingDestination -Ecosystem $Ecosystem -Address $Address
    }
    catch {
        throw "publish-packages' $InputName names a destination it can't publish to: $($_.Exception.Message)"
    }

    $destination = @($Listed | Where-Object { $_.Address -ceq $named.Address }) | Select-Object -First 1

    if (-not $destination) {
        $known = if (@($Listed).Count -gt 0) { "it lists $(@($Listed | ForEach-Object Address) -join ', ')" } else { 'it lists none' }
        throw "publish-packages' $InputName names $($named.Address), which the publishing configuration doesn't list for $Ecosystem`: $known."
    }

    $destination
}

# Refuses a destination whose credential the inputs don't give: the GitHub token for GitHub Packages, and its line of
# registry-credentials for any other NuGet server or npm registry.
function Assert-DestinationCredential {
    param([object] $Destination)

    $missing = switch -CaseSensitive ($Destination.Kind) {
        'GitHubPackages' { if (-not $GitHubToken) { 'the github-token input' } }
        'NuGetServer' { if (-not $credentials.ContainsKey($Destination.Address)) { 'its line of registry-credentials' } }
        'NpmServer' { if (-not $credentials.ContainsKey($Destination.Address)) { 'its line of registry-credentials' } }
    }

    if ($missing) {
        throw "Publishing to $($Destination.Address) takes its credential, from $missing."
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

# How a destination's copy of a release's package compares with the release's file, as Compare-DestinationPackage
# gives it. nuget.org and the npm registry are read as their ecosystem's public registry, with no credential.
function Compare-HeldPackage {
    param([object] $Package, [object] $Destination, [switch] $Expected)

    $comparing = @{ Package = $Package; Scratch = $temporary; Expected = $Expected }

    if ($Destination.Kind -cnotin 'NuGetOrg', 'NpmRegistry') {
        $comparing.Destination = $Destination
        $comparing.Credential = $credentials
        $comparing.GitHubToken = $GitHubToken
    }

    Compare-DestinationPackage @comparing
}

# The sentence that names a copy at a destination that isn't the release's, with each of its differences.
function Format-OtherCopy {
    param([object] $Package, [string] $Name, [object] $Compared)

    "The copy of $($Package.Id) $($Package.Version) at $Name isn't the release's: $(@($Compared.Differences) -join '; ')."
}

# Refuses a push or a publish a destination answered as a duplicate, unless the destination lists the version within
# the lookup's deadline, with the release's content.
function Assert-HeldPackage {
    param([object] $Package, [object] $Destination, [string] $Name, [string] $Action)

    $compared = Compare-HeldPackage -Package $Package -Destination $Destination -Expected

    if (@($compared.Differences).Count -gt 0) {
        throw (Format-OtherCopy -Package $Package -Name $Name -Compared $compared)
    }

    if (-not $compared.Held) {
        throw "$Name answered a $Action of $($Package.Id) $($Package.Version) as a duplicate, and doesn't list that version within the lookup's deadline."
    }
}

# The runner's temporary folder, or without one, the workspace's .sandbox.
$temporary = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $Workspace '.sandbox' }

# Each destination an input names is refused where the configuration doesn't list it, whatever the release holds.
$nugetDestination = if ($NuGetSource) { Resolve-NamedDestination -Ecosystem NuGet -Address $NuGetSource -InputName nuget-source -Listed $publishing.NuGet }
$npmDestination = if ($NpmRegistry) { Resolve-NamedDestination -Ecosystem npm -Address $NpmRegistry -InputName npm-registry -Listed $publishing.Npm }
$nugetPackages = @(if ($nugetDestination) { $packages | Where-Object { $_.Ecosystem -ceq 'NuGet' } })
$npmPackages = @(if ($npmDestination) { $packages | Where-Object { $_.Ecosystem -ceq 'npm' } })
$npmPublic = $npmDestination -and $npmDestination.Kind -ceq 'NpmRegistry'
$npmName = if ($npmPublic) { 'the npm registry' } elseif ($npmDestination) { $npmDestination.Address }

# Each destination's credential and publish resources are found before any package is read or pushed.
if ($nugetPackages.Count -gt 0) {
    $address = $nugetDestination.Address
    $symbolsOf = { param($Package) [System.IO.Path]::ChangeExtension($Package.Path, '.snupkg') }

    if ($nugetDestination.Kind -ceq 'NuGetOrg') {
        if (-not $NuGetApiKey) {
            throw "Publishing to $address takes its key, from the nuget-api-key input."
        }
    }
    else {
        Assert-DestinationCredential -Destination $nugetDestination
        $resource = Get-NuGetPublishResource -Destination $nugetDestination -Credential $credentials -GitHubToken $GitHubToken
        $header = Resolve-RegistryCredential -Destination $nugetDestination -Uri $resource -Push -PublishResource $resource -Credential $credentials -GitHubToken $GitHubToken

        if (-not $header) {
            throw "$address's credential doesn't reach the publish resource its service index names, $resource."
        }

        # The symbols publish resource is found before any push, so a destination that takes no symbols packages
        # refuses the run before it holds part of the release.
        $symbols = $null

        if ($NuGetSymbols -and @($nugetPackages | Where-Object { Test-Path -LiteralPath (& $symbolsOf $_) -PathType Leaf }).Count -gt 0) {
            try {
                $symbolsResource = Get-NuGetPublishResource -Destination $nugetDestination -Symbols -Credential $credentials -GitHubToken $GitHubToken
            }
            catch {
                throw "Publishing symbols packages to $address, as nuget-symbols asks, failed: $($_.Exception.Message)"
            }

            $symbols = [pscustomobject]@{
                Uri    = $symbolsResource
                Header = Resolve-RegistryCredential -Destination $nugetDestination -Uri $symbolsResource -Push -PublishResource $symbolsResource -Credential $credentials -GitHubToken $GitHubToken
            }

            if (-not $symbols.Header) {
                throw "$address's credential doesn't reach the symbols publish resource its service index names, $symbolsResource."
            }
        }
    }
}

if ($npmPackages.Count -gt 0 -and -not $npmPublic) {
    Assert-DestinationCredential -Destination $npmDestination
    $line = Get-NpmCredentialLine -Destination $npmDestination -Credential $credentials -GitHubToken $GitHubToken
}

# Each package's copy at its destination is read before anything is pushed or published, so a copy that isn't the
# release's refuses the run before the destination holds any of it, naming every such copy. A copy with the release's
# content is skipped. The reads only read, so a run under -WhatIf makes them alike, and says what a real run would.
$holds = @{}
$others = [System.Collections.Generic.List[string]]::new()
$reading = @(
    foreach ($package in $nugetPackages) { [pscustomobject]@{ Package = $package; Destination = $nugetDestination; Name = $nugetDestination.Address } }
    foreach ($package in $npmPackages) { [pscustomobject]@{ Package = $package; Destination = $npmDestination; Name = $npmName } }
)

foreach ($read in $reading) {
    $compared = Compare-HeldPackage -Package $read.Package -Destination $read.Destination

    if (@($compared.Differences).Count -gt 0) {
        $others.Add((Format-OtherCopy -Package $read.Package -Name $read.Name -Compared $compared))
    }

    $holds[$read.Package.Path] = [bool] $compared.Held
}

if ($others.Count -gt 0) {
    throw ($others -join ' ')
}

if ($nugetPackages.Count -gt 0) {
    $destination = $nugetDestination

    foreach ($package in $nugetPackages) {
        $label = "$($package.Id) $($package.Version)"

        if ($destination.Kind -ceq 'NuGetOrg') {
            if ($holds[$package.Path]) {
                Write-Host "$address already holds $label"

                # A held package's symbols go to nuget.org beside it, so a run that stopped between the two pushes them
                # on the next.
                $symbolsPath = & $symbolsOf $package

                if ($NuGetSymbols -and (Test-Path -LiteralPath $symbolsPath -PathType Leaf) -and $PSCmdlet.ShouldProcess($address, "Push $label's symbols")) {
                    $output = dotnet nuget push $symbolsPath --source $address --api-key $NuGetApiKey --skip-duplicate 2>&1

                    if ($LASTEXITCODE -ne 0) {
                        throw "Pushing $label's symbols to $address failed: $($output -join "`n")"
                    }

                    if (Test-DuplicatePush -Output @($output | ForEach-Object { "$_" })) {
                        Write-Host "$address answered $label's symbols as a duplicate"
                    }
                    else {
                        Write-Host "Pushed $label's symbols to $address"
                    }
                }
            }
            elseif ($PSCmdlet.ShouldProcess($address, "Push $label")) {
                $arguments = @('nuget', 'push', $package.Path, '--source', $address, '--api-key', $NuGetApiKey, '--skip-duplicate')

                if (-not $NuGetSymbols) {
                    $arguments += '--no-symbols'
                }

                $output = dotnet @arguments 2>&1

                if ($LASTEXITCODE -ne 0) {
                    throw "Pushing $label to $address failed: $($output -join "`n")"
                }

                # A version that appeared between the read and the push is compared once nuget.org lists it.
                if (Test-DuplicatePush -Output @($output | ForEach-Object { "$_" })) {
                    Assert-HeldPackage -Package $package -Destination $destination -Name $address -Action push
                    Write-Host "$address already holds $label"
                }
                else {
                    Write-Host "Pushed $label to $address"
                }
            }

            continue
        }

        if ($holds[$package.Path]) {
            Write-Host "$address already holds $label"
        }
        elseif ($PSCmdlet.ShouldProcess($address, "Push $label")) {
            $pushed = Send-NuGetPackage -Uri $resource -Header $header -Path $package.Path -Label $label -Address $address

            # A version that appeared between the read and the push is compared once the destination lists it.
            if ($pushed -ceq 'held') {
                Assert-HeldPackage -Package $package -Destination $destination -Name $address -Action push
                Write-Host "$address already holds $label"
            }
            else {
                Write-Host "Pushed $label to $address"
            }
        }

        # A package's symbols go beside it whether the run pushed it or found it held, so a run that stopped
        # between the two pushes them on the next. A symbols package the destination answers as a duplicate isn't
        # compared, as a NuGet server has no standard way to read one back.
        $symbolsPath = & $symbolsOf $package

        if ($symbols -and (Test-Path -LiteralPath $symbolsPath -PathType Leaf) -and $PSCmdlet.ShouldProcess($address, "Push $label's symbols")) {
            $took = Send-NuGetPackage -Uri $symbols.Uri -Header $symbols.Header -Path $symbolsPath -Label "$label's symbols" -Address $address

            if ($took -ceq 'held') {
                Write-Host "$address answered $label's symbols as a duplicate"
            }
            else {
                Write-Host "Pushed $label's symbols to $address"
            }
        }
    }
}

# Writes the folder npm publishes from: an .npmrc holding a destination's credential line alone, which only its owner
# can open, and a package.json that makes the folder npm's project, so npm reads that .npmrc in place of any project's.
function New-NpmPublishFolder {
    param([string] $Path, [string] $Line)

    $null = [System.IO.Directory]::CreateDirectory($Path)
    [System.IO.File]::WriteAllText((Join-Path $Path 'package.json'), "{}`n")
    $writer = [System.IO.StreamWriter]::new((New-CredentialFile -Path (Join-Path $Path '.npmrc')))

    try {
        $writer.Write("$Line`n")
    }
    finally {
        $writer.Dispose()
    }
}

if ($npmPackages.Count -gt 0) {
    $destination = $npmDestination
    $holder = if ($npmPublic) { 'The npm registry' } else { $npmName }
    $folder = $null
    $published = $false

    try {
        foreach ($package in $npmPackages) {
            if ($holds[$package.Path]) {
                Write-Host "$holder already holds $($package.Id) $($package.Version)"
                continue
            }

            $tag = if ($package.Version -cmatch '-(beta|preview|rc)\.') { $Matches[1] } else { 'latest' }

            if ($PSCmdlet.ShouldProcess($npmName, "Publish $($package.Id) $($package.Version) under $tag")) {
                # The registry a scoped package's scope names comes before --registry, wherever it's set.
                $arguments = @('publish', $package.Path, '--tag', $tag, '--registry', $destination.Address)

                if ($package.Id -cmatch '^(@[^/]+)/') {
                    $arguments += "--$($Matches[1]):registry=$($destination.Address)"
                }

                if ($npmPublic) {
                    $output = npm @arguments --access public 2>&1
                }
                else {
                    # A folder of the run's own, in the temporary folder, named before it's written, so it's removed
                    # however its writing ends.
                    if (-not $folder) {
                        $folder = Join-Path $temporary "publish-packages-$([guid]::NewGuid().ToString('N'))"
                        New-NpmPublishFolder -Path $folder -Line $line
                    }

                    Push-Location -LiteralPath $folder

                    try {
                        $output = npm @arguments --userconfig (Join-Path $folder '.npmrc') 2>&1
                    }
                    finally {
                        Pop-Location
                    }
                }

                if ($LASTEXITCODE -ne 0) {
                    # A version that appeared between the read and the publish is compared once the registry lists it.
                    if (Test-DuplicatePush -Output @($output | ForEach-Object { "$_" })) {
                        Assert-HeldPackage -Package $package -Destination $destination -Name $npmName -Action publish
                        Write-Host "$holder already holds $($package.Id) $($package.Version)"
                        continue
                    }

                    throw "Publishing $($package.Id) $($package.Version) to $npmName failed: $($output -join "`n")"
                }

                Write-Host "Published $($package.Id) $($package.Version) to $npmName under $tag"
            }
        }

        $published = $true
    }
    finally {
        # Removed outside ShouldProcess, as it's written only for a publish that runs. A folder left behind fails the
        # run, and where a failure already stopped it, goes beside that failure as a warning.
        if ($folder -and [System.IO.Directory]::Exists($folder)) {
            try {
                [System.IO.Directory]::Delete($folder, $true)
            }
            catch {
                $removal = "Removing $folder, which holds the credential of $npmName, failed: $($_.Exception.GetBaseException().Message)"

                if ($published) {
                    throw $removal
                }

                Write-Warning $removal
            }
        }
    }
}
