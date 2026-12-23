# The registries a project publishes its packages to, and the kinds of registry the module knows.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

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
    - NuGetServer: any other NuGet server, at an address ending in /index.json.
    - NpmServer: any other npm registry, at an address ending in /.

    A host is recognized by its whole name, so an address on a host that only begins like a known one, such as
    nuget.pkg.github.com.example.org, is a NuGetServer or an NpmServer. A host is written in ASCII, without a final
    dot, so each host has one name: an internationalized name is written in its xn-- form.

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

    if (-not $Address.Trim()) {
        throw "An empty address isn't an absolute https address."
    }

    if (-not [uri]::TryCreate($Address, [System.UriKind]::Absolute, [ref] $uri)) {
        # An address that can't be read is named without what comes before an @ in it, which can be a password.
        $named = if ($Address.Contains('@')) { $Address.Trim() -replace '^([^:/]*://)?.*@', '$1***@' } else { $Address.Trim() }
        throw "$named isn't an absolute https address."
    }

    # A refusal names the address as it's written, or without its user, query and fragment where it has them, since
    # each can hold a secret.
    $shown = if ($uri.UserInfo -or $uri.Query -or $uri.Fragment) {
        $uri.GetComponents([System.UriComponents]::SchemeAndServer -bor [System.UriComponents]::Path, [System.UriFormat]::UriEscaped)
    }
    else {
        $Address.Trim()
    }

    if ($uri.Scheme -cne 'https') {
        throw "$shown isn't an absolute https address."
    }

    if ($uri.UserInfo) {
        throw "$shown is written with a user before its host, which a destination's address doesn't have."
    }

    if ($uri.Query -or $uri.Fragment) {
        throw "$shown is written with a query or a fragment, which a destination's address doesn't have."
    }

    # A final dot or a name outside ASCII reaches a host the comparisons below would read as another.
    if ($uri.Host.EndsWith('.', [System.StringComparison]::Ordinal) -or $uri.Host -cmatch '[^\x21-\x7E]') {
        throw "$shown names its host with a final dot or a character outside ASCII, which a destination's address doesn't have."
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
                    throw "$Address isn't a NuGet service index, whose address ends in /index.json."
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
    false, NuGet holding nuget.org and Npm holding the npm registry, each as ConvertTo-PublishingDestination gives it,
    and no NuGetUser, the nuget.org account dev-workflows.json's release names.

    .EXAMPLE
    (Get-DefaultPublishing).NuGet.Address
    #>
    [CmdletBinding()]
    param()

    [pscustomobject]@{
        Configured = $false
        NuGet      = @(ConvertTo-PublishingDestination -Ecosystem NuGet -Address 'https://api.nuget.org/v3/index.json')
        Npm        = @(ConvertTo-PublishingDestination -Ecosystem npm -Address 'https://registry.npmjs.org/')
        NuGetUser  = ''
    }
}

function ConvertFrom-RegistryCredentialInput {
    <#
    .SYNOPSIS
    Reads the credentials a workflow gives its destinations, one line each, as publish-packages'
    registry-credentials input takes them.

    .DESCRIPTION
    Each line is a destination's address, a space, and its secret. Blank lines are skipped. Returns a dictionary from
    each destination's canonical address to its secret, or throws, naming the line and never its secret, where a line
    isn't an address and a secret, names an address the destinations don't list, names one twice, or
    gives a credential to nuget.org, the npm registry or GitHub Packages, whose credentials come from elsewhere.

    .PARAMETER Text
    The input's text.

    .PARAMETER Destination
    The destinations the configuration lists, as ConvertTo-PublishingDestination gives them.

    .EXAMPLE
    ConvertFrom-RegistryCredentialInput -Text "https://packages.example.org/npm/ $token" -Destination $publishing.Npm
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Destination
    )

    $credentials = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
    $number = 0

    foreach ($line in $Text -split "\r?\n") {
        $number++

        if (-not $line.Trim()) {
            continue
        }

        $parts = $line.Trim() -split '\s+'

        if ($parts.Count -ne 2) {
            throw "Line $number of the registry credentials isn't a destination's address and its secret, separated by a space."
        }

        $address, $secret = $parts
        $parsed = $null

        # Only an https address without a user or a query is named, so a line written secret first never shows it.
        if (-not [uri]::TryCreate($address, [System.UriKind]::Absolute, [ref] $parsed) -or $parsed.Scheme -cne 'https' -or $parsed.UserInfo -or $parsed.Query -or $parsed.Fragment) {
            throw "Line $number of the registry credentials doesn't begin with a destination's address, an absolute https address."
        }

        $listed = @($Destination | Where-Object { $_.Address -ceq $parsed.AbsoluteUri })

        if ($listed.Count -eq 0) {
            throw "Line $number of the registry credentials names $($parsed.AbsoluteUri), which the publishing configuration doesn't list."
        }

        $target = $listed[0]

        if ($target.Kind -cin 'NuGetOrg', 'NpmRegistry') {
            throw "Line $number of the registry credentials names $($target.Address), which publishes through its trusted publishing and takes no credential."
        }

        if ($target.Kind -ceq 'GitHubPackages') {
            throw "Line $number of the registry credentials names $($target.Address), whose credential is the GitHub token."
        }

        if ($credentials.ContainsKey($target.Address)) {
            throw "Line $number of the registry credentials names $($target.Address) again."
        }

        $credentials[$target.Address] = $secret
    }

    , $credentials
}

function Resolve-RegistryCredential {
    <#
    .SYNOPSIS
    The credential a request to an address goes with, for one destination, as a header to send, or nothing.

    .DESCRIPTION
    Returns the header's name and value where the request gets a credential, and nothing where it gets none:

    - nuget.org and the npm registry: nothing; reads are anonymous, and their publication keeps its trusted publishing.
    - GitHub Packages: the GitHub token, for an address on the destination's own scheme, host and port alone: for
      NuGet, in X-NuGet-ApiKey for a push and as Basic authentication for a read, and for npm, as a bearer token.
    - Any other NuGet server: the destination's key in X-NuGet-ApiKey, for a push to the publish resource its service
      index names, given as PublishResource, on the index's scheme, host and port, and nothing else. Reads are
      anonymous.
    - Any other npm registry: the destination's token as a bearer token, for an address under the registry's own,
      on its scheme, host and port.

    .PARAMETER Destination
    The destination, as ConvertTo-PublishingDestination gives it.

    .PARAMETER Uri
    The address the request goes to.

    .PARAMETER Push
    Whether the request pushes a package, rather than reading.

    .PARAMETER PublishResource
    For a push to a NuGet server, the publish resource its service index names.

    .PARAMETER Credential
    The destinations' credentials, as ConvertFrom-RegistryCredentialInput gives them.

    .PARAMETER GitHubToken
    The GitHub token.

    .EXAMPLE
    Resolve-RegistryCredential -Destination $destination -Uri 'https://npm.pkg.github.com/@sample-org%2Fweb' -GitHubToken $token
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $Destination,
        [Parameter(Mandatory)] [uri] $Uri,
        [switch] $Push,
        [uri] $PublishResource,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = ''
    )

    $address = [uri] $Destination.Address
    $sameOrigin = $Uri.Scheme -ceq $address.Scheme -and $Uri.Host -ceq $address.Host -and $Uri.Port -eq $address.Port
    $secret = if ($Credential -and $Credential.ContainsKey($Destination.Address)) { $Credential[$Destination.Address] } else { '' }

    switch -CaseSensitive ($Destination.Kind) {
        'GitHubPackages' {
            if ($sameOrigin -and $GitHubToken) {
                if ($Destination.Ecosystem -ceq 'NuGet' -and $Push) {
                    [pscustomobject]@{ Name = 'X-NuGet-ApiKey'; Value = $GitHubToken }
                }
                elseif ($Destination.Ecosystem -ceq 'NuGet') {
                    [pscustomobject]@{ Name = 'Authorization'; Value = "Basic $([Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("dev-workflows:$GitHubToken")))" }
                }
                else {
                    [pscustomobject]@{ Name = 'Authorization'; Value = "Bearer $GitHubToken" }
                }
            }
        }
        'NuGetServer' {
            if ($sameOrigin -and $Push -and $PublishResource -and $secret -and $Uri.AbsoluteUri -ceq $PublishResource.AbsoluteUri) {
                [pscustomobject]@{ Name = 'X-NuGet-ApiKey'; Value = $secret }
            }
        }
        'NpmServer' {
            if ($sameOrigin -and $secret -and $Uri.AbsolutePath.StartsWith($address.AbsolutePath, [System.StringComparison]::Ordinal)) {
                [pscustomobject]@{ Name = 'Authorization'; Value = "Bearer $secret" }
            }
        }
    }
}

function New-CredentialFile {
    <#
    .SYNOPSIS
    Creates a file for a credential, which only its owner can open, and returns it open for writing.

    .DESCRIPTION
    The file is its owner's alone from the moment it's created, through an access rule of the owner's alone on Windows,
    and the owner's read and write permissions elsewhere. A file already at its path, whose access may be wider, is
    removed first. The folder it's created in has to exist.

    .PARAMETER Path
    The file's path.

    .EXAMPLE
    $stream = New-CredentialFile -Path $path
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path)

    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Force
    }

    if ($IsWindows) {
        $access = [System.Security.AccessControl.FileSecurity]::new()
        $access.SetAccessRuleProtection($true, $false)
        $access.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new([System.Security.Principal.WindowsIdentity]::GetCurrent().User, [System.Security.AccessControl.FileSystemRights]::FullControl, [System.Security.AccessControl.AccessControlType]::Allow))
        [System.IO.FileSystemAclExtensions]::Create([System.IO.FileInfo]::new($Path), [System.IO.FileMode]::CreateNew, [System.Security.AccessControl.FileSystemRights]::Write, [System.IO.FileShare]::None, 4096, [System.IO.FileOptions]::None, $access)
    }
    else {
        $options = [System.IO.FileStreamOptions]::new()
        $options.Mode = [System.IO.FileMode]::CreateNew
        $options.Access = [System.IO.FileAccess]::Write
        $options.UnixCreateMode = [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite
        [System.IO.FileStream]::new($Path, $options)
    }
}

function Get-NpmCredentialLine {
    <#
    .SYNOPSIS
    The .npmrc line that gives npm a destination's credential, scoped to the destination alone, or nothing.

    .DESCRIPTION
    Returns the _authToken line for GitHub Packages' npm registry, with the GitHub token, and for any other npm
    registry, with its own token, each scoped to the registry's host, port and path, so npm sends it nowhere else.
    The npm registry publishes through its trusted publishing, and gets no line.

    .PARAMETER Destination
    The npm destination, as ConvertTo-PublishingDestination gives it.

    .PARAMETER Credential
    The destinations' credentials, as ConvertFrom-RegistryCredentialInput gives them.

    .PARAMETER GitHubToken
    The GitHub token.

    .EXAMPLE
    Get-NpmCredentialLine -Destination $destination -GitHubToken $token
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $Destination,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = ''
    )

    $secret = switch -CaseSensitive ($Destination.Kind) {
        'GitHubPackages' { $GitHubToken }
        'NpmServer' { if ($Credential -and $Credential.ContainsKey($Destination.Address)) { $Credential[$Destination.Address] } }
    }

    if ($secret) {
        $address = [uri] $Destination.Address
        $port = if ($address.IsDefaultPort) { '' } else { ":$($address.Port)" }
        "//$($address.Host)$port$($address.AbsolutePath):_authToken=$secret"
    }
}

# The destination of the publishing configuration an address names, in any form ConvertTo-PublishingDestination reads
# as a destination of either ecosystem. Throws where the address is neither ecosystem's, naming why, or where the
# configuration doesn't list it, naming what it lists. Reader names what gave the address.
function Resolve-ListedDestination {
    param([Parameter(Mandatory)] [string] $Address, [Parameter(Mandatory)] [object] $Publishing, [Parameter(Mandatory)] [string] $Reader)

    $reasons = [System.Collections.Generic.List[string]]::new()

    foreach ($ecosystem in 'NuGet', 'npm') {
        try {
            $canonical = (ConvertTo-PublishingDestination -Ecosystem $ecosystem -Address $Address).Address
        }
        catch {
            $reasons.Add("as $ecosystem's, $($_.Exception.Message.TrimEnd('.'))")
            continue
        }

        $listed = @($Publishing.$ecosystem | Where-Object { $_.Address -ceq $canonical })

        if ($listed.Count -gt 0) {
            return $listed[0]
        }
    }

    if ($reasons.Count -eq 2) {
        throw "$Reader names $Address, which isn't a destination's address: $($reasons -join '; ')."
    }

    $all = @(@($Publishing.NuGet) + @($Publishing.Npm) | ForEach-Object Address)
    throw "$Reader names $Address, which the publishing configuration doesn't list: $(if ($all.Count -gt 0) { "it lists $($all -join ', ')" } else { 'it lists none' })."
}

Export-ModuleMember -Function ConvertTo-PublishingDestination, Resolve-ListedDestination, Get-DefaultPublishing, ConvertFrom-RegistryCredentialInput,
    Resolve-RegistryCredential, New-CredentialFile, Get-NpmCredentialLine
