# The registries a project publishes its packages to, and the kinds of registry the module knows.

Set-StrictMode -Version Latest

function ConvertTo-PublishingDestination {
    <#
    .SYNOPSIS
    Reads a publishing destination's address, as dev-workflows.json or a step's input gives it, into the destination
    and its kind of registry.

    .DESCRIPTION
    Returns the destination's ecosystem, its address in its canonical form, and its kind, or throws, saying what's wrong,
    where the address isn't one of a kind of registry the module publishes to. A NuGet destination's address is its
    service index, and an npm destination's is its registry. Every address is an absolute https address, without a
    user, a query or a fragment. The kinds are:

    - NuGetOrg: nuget.org, at https://api.nuget.org/v3/index.json.
    - NpmRegistry: the npm registry, at https://registry.npmjs.org/.
    - GitHubPackages: GitHub Packages, at https://nuget.pkg.github.com/<owner>/index.json for NuGet and
      https://npm.pkg.github.com/ for npm.
    - NuGetServer: any other NuGet server, at an address ending in index.json.
    - NpmServer: any other npm registry, at an address ending in /.

    A host is recognized by its whole name, so an address on a host that only begins like a known one, such as
    nuget.pkg.github.com.example.org, is a NuGetServer or an NpmServer.

    .PARAMETER Ecosystem
    The ecosystem the destination takes packages of, NuGet or npm.

    .PARAMETER Address
    The destination's address.

    .EXAMPLE
    ConvertTo-PublishingDestination -Ecosystem NuGet -Address 'https://nuget.pkg.github.com/sample-org/index.json'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [ValidateSet('NuGet', 'npm')] [string] $Ecosystem,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Address
    )

    $uri = $null

    if (-not [uri]::TryCreate($Address, [System.UriKind]::Absolute, [ref] $uri) -or $uri.Scheme -cne 'https') {
        throw "$Address isn't an absolute https address."
    }

    if ($uri.UserInfo -or $uri.Query -or $uri.Fragment) {
        throw "$Address carries a user, a query or a fragment, which a destination's address doesn't."
    }

    $canonical = $uri.AbsoluteUri
    $kind = if ($Ecosystem -ceq 'NuGet') {
        switch ($uri.Host) {
            'api.nuget.org' {
                if ($canonical -cne 'https://api.nuget.org/v3/index.json') {
                    throw "$Address is on nuget.org, whose service index is https://api.nuget.org/v3/index.json."
                }

                'NuGetOrg'
            }
            'nuget.pkg.github.com' {
                if (-not $uri.IsDefaultPort -or $uri.AbsolutePath -notmatch '^/[^/]+/index\.json$') {
                    throw "$Address is on GitHub Packages, whose NuGet service index is https://nuget.pkg.github.com/<owner>/index.json."
                }

                'GitHubPackages'
            }
            default {
                if (-not $uri.AbsolutePath.EndsWith('/index.json', [System.StringComparison]::Ordinal)) {
                    throw "$Address isn't a NuGet service index, whose address ends in index.json."
                }

                'NuGetServer'
            }
        }
    }
    else {
        switch ($uri.Host) {
            'registry.npmjs.org' {
                if ($canonical -cne 'https://registry.npmjs.org/') {
                    throw "$Address is on the npm registry, whose address is https://registry.npmjs.org/."
                }

                'NpmRegistry'
            }
            'npm.pkg.github.com' {
                if ($canonical -cne 'https://npm.pkg.github.com/') {
                    throw "$Address is on GitHub Packages, whose npm registry is https://npm.pkg.github.com/."
                }

                'GitHubPackages'
            }
            default {
                if (-not $uri.AbsolutePath.EndsWith('/', [System.StringComparison]::Ordinal)) {
                    throw "$Address isn't an npm registry's address, which ends in /."
                }

                'NpmServer'
            }
        }
    }

    [pscustomobject]@{ Ecosystem = $Ecosystem; Address = $canonical; Kind = $kind }
}

function Get-DefaultPublishing {
    <#
    .SYNOPSIS
    The destinations a project publishes to where its dev-workflows.json sets none: nuget.org and the npm registry.

    .DESCRIPTION
    Returns the publishing configuration a project without publishing in its dev-workflows.json has, with Configured
    false, NuGet holding nuget.org and Npm holding the npm registry, each as ConvertTo-PublishingDestination gives it.

    .EXAMPLE
    (Get-DefaultPublishing).NuGet.Address
    #>
    [CmdletBinding()]
    param()

    [pscustomobject]@{
        Configured = $false
        NuGet      = @(ConvertTo-PublishingDestination -Ecosystem NuGet -Address 'https://api.nuget.org/v3/index.json')
        Npm        = @(ConvertTo-PublishingDestination -Ecosystem npm -Address 'https://registry.npmjs.org/')
    }
}

Export-ModuleMember -Function ConvertTo-PublishingDestination, Get-DefaultPublishing
