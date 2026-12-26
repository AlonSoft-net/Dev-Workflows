# A release's packages: their inventory, the order they're published in, their digests and the versions a feed holds.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'Versions.psm1')
Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Releases.psm1')
Import-Module (Join-Path $PSScriptRoot 'Destinations.psm1')
Import-Module (Join-Path $PSScriptRoot 'Documents.psm1')

# The packages in a directory, in its subfolders and hidden ones included, each with its ecosystem, id, version, the
# ids it depends on and the range each of its dependencies gives, read from the package itself.
function Get-PackageInventory {
    param([Parameter(Mandatory)] [string] $Directory)

    foreach ($file in Get-ChildItem -LiteralPath $Directory -File -Recurse -Force | Sort-Object -Property Name) {
        # The reader's own error names no file, so a file that can't be read as a package is named with it. The package is
        # written out after the read, so an error a later command in the pipeline throws is never taken for the file's.
        $package = $null

        try {
            if ($file.Name -like '*.nupkg') {
                $archive = [System.IO.Compression.ZipFile]::OpenRead($file.FullName)

                try {
                    $entry = $archive.Entries | Where-Object { $_.FullName -notmatch '/' -and $_.Name -like '*.nuspec' } | Select-Object -First 1

                    if (-not $entry) {
                        throw "it holds no .nuspec at its root, so it isn't a NuGet package."
                    }

                    $reader = [System.IO.StreamReader]::new($entry.Open())

                    try {
                        $nuspec = [xml]$reader.ReadToEnd()
                    }
                    finally {
                        $reader.Dispose()
                    }

                    $metadata = $nuspec.package.metadata
                    $nodes = @($nuspec.SelectNodes("//*[local-name()='dependency']"))
                    $dependencies = @($nodes | ForEach-Object { $_.GetAttribute('id') } | Sort-Object -Unique)
                    $ranges = @(
                        $nodes |
                            ForEach-Object { [pscustomobject]@{ Id = $_.GetAttribute('id'); Range = $_.GetAttribute('version') } } |
                            Sort-Object -Property Id, Range -Unique
                    )
                    $package = [pscustomobject]@{
                        Ecosystem = 'NuGet'; Id = $metadata.id; Version = $metadata.version; Dependencies = $dependencies; Ranges = $ranges
                        Path = $file.FullName
                    }
                }
                finally {
                    $archive.Dispose()
                }
            }
            elseif ($file.Name -like '*.tgz') {
                $stream = [System.IO.File]::OpenRead($file.FullName)
                $gzip = [System.IO.Compression.GZipStream]::new($stream, [System.IO.Compression.CompressionMode]::Decompress)
                $tar = [System.Formats.Tar.TarReader]::new($gzip)
                $manifest = $null

                try {
                    while ($entry = $tar.GetNextEntry()) {
                        if ($entry.Name -ceq 'package/package.json' -and $entry.DataStream) {
                            $manifest = [System.IO.StreamReader]::new($entry.DataStream).ReadToEnd() | ConvertFrom-Json
                            break
                        }
                    }
                }
                finally {
                    $tar.Dispose()
                    $gzip.Dispose()
                    $stream.Dispose()
                }

                if (-not $manifest) {
                    throw "it doesn't hold package/package.json, so it isn't an npm package."
                }

                $ranges = @(@(foreach ($field in 'dependencies', 'peerDependencies', 'optionalDependencies') {
                            if ($manifest.PSObject.Properties[$field]) {
                                foreach ($dependency in $manifest.$field.PSObject.Properties) {
                                    [pscustomobject]@{ Id = $dependency.Name; Range = "$($dependency.Value)" }
                                }
                            }
                        }) | Sort-Object -Property Id, Range -Unique)
                $dependencies = @($ranges | ForEach-Object Id | Sort-Object -Unique)
                $package = [pscustomobject]@{
                    Ecosystem = 'npm'; Id = $manifest.name; Version = $manifest.version; Dependencies = $dependencies; Ranges = $ranges
                    Path = $file.FullName
                }
            }
        }
        catch {
            # PowerShell's own exceptions repeat the call that failed, and the first exception beneath them is the reader's.
            $reason = $_.Exception

            while ($reason.InnerException -and $reason.GetType().Namespace -ceq 'System.Management.Automation') {
                $reason = $reason.InnerException
            }

            throw "$($file.Name) can't be read as a package: $($reason.Message)"
        }

        if ($package) {
            $package
        }
    }
}

# A release's packages in the order they publish, each after the packages of the release it depends on.
function Get-PublicationOrder {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Package)

    $remaining = [System.Collections.Generic.List[object]]::new()

    foreach ($item in $Package | Sort-Object -Property Ecosystem, Id) {
        $remaining.Add($item)
    }

    while ($remaining.Count -gt 0) {
        $ready = @(foreach ($item in $remaining) {
                $waiting = $false

                foreach ($dependency in $item.Dependencies) {
                    foreach ($other in $remaining) {
                        if ($other.Ecosystem -ceq $item.Ecosystem -and $other.Id -ieq $dependency) {
                            $waiting = $true
                        }
                    }
                }

                if (-not $waiting) {
                    $item
                }
            })

        if ($ready.Count -eq 0) {
            throw "The packages depend on each other in a cycle: $(($remaining | ForEach-Object { $_.Id }) -join ', ')."
        }

        foreach ($item in $ready) {
            $item
            $null = $remaining.Remove($item)
        }
    }
}

# Whether a push's output says the feed already held the version, as a feed answers a version it holds with a conflict:
# a warning where the push skips duplicates, an error where it doesn't.
function Test-DuplicatePush {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Output)

    ($Output -join "`n") -match '(?i)\bconflict\b|already exists|cannot publish over|EPUBLISHCONFLICT'
}

# The waits, in seconds, before a registry lookup asks again: after a failure that may pass on its own, and, where the
# lookup expects the version, the listing delays, whose last is waited again until the lookup's deadline. The seconds a
# lookup takes at most, its tries and waits together, and the longer deadline of a lookup for a version the registry
# accepted, which nuget.org can take most of an hour to list. How long each request of a try waits for an answer, the
# clock whose timer stops a try at the deadline, and how many redirects a try follows.
$script:RegistryRetryDelays = 5, 10, 20, 40, 80
$script:RegistryListingDelays = 5, 10, 20, 40, 80, 160, 300
$script:RegistryDeadline = 600
$script:RegistryAcceptedDeadline = 3600
$script:RegistryTimeout = 30
$script:RegistryTimers = [System.TimeProvider]::System
$script:RegistryRedirects = 5

# A registry lookup's deadline: the Seconds it takes, and the time it EndsAt, that many seconds from now.
function New-RegistryDeadline {
    param([Parameter(Mandatory)] [int] $Seconds)

    [pscustomobject]@{ Seconds = $Seconds; EndsAt = [datetimeoffset](Get-Date) + [timespan]::FromSeconds($Seconds) }
}

# One registry lookup's tries: whether what's asked for is there, by the answer's Holds, which throws where the answer
# isn't one, and the document that answered. A lookup that may pass on its own, after a network failure, a timeout, a
# server error or a rate limit, is asked again after each of the registry's retry delays, or after the longer wait its
# Retry-After gives. With -Expected, an answer that doesn't hold it, or not found, is asked again alike, over the longer
# listing delays, the last of them again until the deadline, and Missing says what each such answer lacked. A lookup
# ends by its deadline, New-RegistryDeadline's, the one Deadline gives where several lookups share it and otherwise the
# registry's deadline from the lookup's start, and one that has no time left to ask fails, naming the deadline's
# seconds: a try's timeout is no longer than what's left of it, a try still running at the deadline is stopped there,
# however its answer is arriving, a wait leaves the next try its whole timeout where it can, and a Retry-After that
# leaves no time for a try fails the lookup at once. Where the deadline leaves no time to wait before another try, the
# lookup ends rather than asking again at once. Any other failure, such as one of authentication, fails at once. A
# failure begins with Asked. Each address a try asks, the redirects it follows included, goes with the credential it
# resolves to for Destination, and without a destination, with none. With OutFile, the answer's body is written to that
# file, and Holds is given nothing.
function Invoke-RegistryLookup {
    param(
        [Parameter(Mandatory)] [string] $Uri,
        [object] $Destination,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = '',
        [Parameter(Mandatory)] [string] $Asked,
        [Parameter(Mandatory)] [scriptblock] $Holds,
        [string] $Missing = '',
        [switch] $Expected,
        [object] $Deadline = $null,
        [string] $OutFile = ''
    )

    $delays = @(if ($Expected) { $script:RegistryListingDelays } else { $script:RegistryRetryDelays })
    if ($null -eq $Deadline) { $Deadline = New-RegistryDeadline -Seconds $script:RegistryDeadline }
    $endsAt = $Deadline.EndsAt
    $takes = "the $($Deadline.Seconds) s the lookup takes"
    $tries = { param([int] $Count) if ($Count -eq 1) { '1 try' } else { "$Count tries" } }
    $failure = $null

    for ($attempt = 0; ; $attempt++) {
        $timeout = [int][math]::Min($script:RegistryTimeout, [math]::Floor(($endsAt - [datetimeoffset](Get-Date)).TotalSeconds))

        # A wait that overran leaves no time for another try.
        if ($timeout -lt 1) {
            if ($failure) {
                throw "$Asked failed after $(& $tries $attempt) in ${takes}: $($failure.Exception.Message)"
            }

            if ($attempt -eq 0) {
                throw "$Asked failed: $takes ended before the registry was asked."
            }

            return [pscustomobject]@{ Holds = $false; Document = $null }
        }

        $failure = $null
        $retryAfter = $null

        try {
            $answer = Read-RegistryTry -Uri $Uri -Asked $Asked -Destination $Destination -Credential $Credential -GitHubToken $GitHubToken -Timeout $timeout -Deadline $endsAt -Takes $takes -OutFile $OutFile

            if (-not $answer.Ended) {
                throw "$Asked failed after $(& $tries ($attempt + 1)) in ${takes}: the answer from $(Format-RegistryAddress -Uri $Uri) was still arriving when they ended."
            }

            $document = $answer.Document
            $held = [bool] (& $Holds $document)

            if ($held -or -not $Expected) {
                return [pscustomobject]@{ Holds = $held; Document = $document }
            }
        }
        catch [Microsoft.PowerShell.Commands.HttpResponseException] {
            $status = [int]$_.Exception.Response.StatusCode

            if ($status -eq 404) {
                if (-not $Expected) {
                    return [pscustomobject]@{ Holds = $false; Document = $null }
                }
            }
            elseif ($status -eq 408 -or $status -eq 429 -or $status -ge 500) {
                $failure = $_
                $header = $_.Exception.Response.Headers.RetryAfter

                if ($header -and $header.Delta) {
                    $retryAfter = [int][math]::Ceiling($header.Delta.TotalSeconds)
                }
                elseif ($header -and $header.Date) {
                    $retryAfter = [int][math]::Max(0, [math]::Ceiling(($header.Date - [datetimeoffset](Get-Date)).TotalSeconds))
                }
            }
            else {
                throw "$Asked failed: $($_.Exception.Message)"
            }
        }
        catch [System.Net.Http.HttpRequestException], [System.Threading.Tasks.TaskCanceledException], [System.TimeoutException], [System.IO.IOException] {
            # A connection whose certificate isn't trusted fails the same way each time.
            if ($_.Exception.InnerException -is [System.Security.Authentication.AuthenticationException]) {
                throw "$Asked failed: $($_.Exception.Message) $($_.Exception.InnerException.Message)"
            }

            $failure = $_
        }

        $left = [int][math]::Floor(($endsAt - [datetimeoffset](Get-Date)).TotalSeconds)
        $wait = 0

        # An expected lookup waits its last delay again until the deadline, and any other ends once its delays have.
        $waits = $Expected -or $attempt -lt $delays.Count

        # The wait leaves the next try its whole timeout before the deadline, unless the registry asks to wait longer.
        if ($waits) {
            $delay = $delays[[math]::Min($attempt, $delays.Count - 1)]
            $wait = [math]::Max([math]::Min($delay, [math]::Max(0, $left - $script:RegistryTimeout)), [int] $retryAfter)
        }

        # A wait the deadline shortens to nothing would ask again at once.
        if (-not $waits -or $left -le 0 -or $wait -le 0) {
            if ($failure) {
                $spent = if ($waits) { " in $takes" } else { '' }
                throw "$Asked failed after $(& $tries ($attempt + 1))${spent}: $($failure.Exception.Message)"
            }

            return [pscustomobject]@{ Holds = $false; Document = $null }
        }

        if ($null -ne $retryAfter -and $retryAfter -ge $left) {
            throw "$Asked failed: $($failure.Exception.Message) The registry asks to be asked again in $retryAfter s, and the lookup has $left s left of the $($Deadline.Seconds) s it takes."
        }

        $reason = if ($failure) { $failure.Exception.Message } else { $Missing }
        Write-Host "$Asked again in $wait s: $reason"
        Start-Sleep -Seconds $wait
    }
}

# The header a read from an address goes with, for a destination, as Read-RegistryAnswer takes it: empty where the
# read gets no credential.
function Get-RegistryReadHeader {
    param(
        [Parameter(Mandatory)] [object] $Destination,
        [Parameter(Mandatory)] [string] $Uri,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = ''
    )

    $header = Resolve-RegistryCredential -Destination $Destination -Uri $Uri -Credential $Credential -GitHubToken $GitHubToken
    if ($header) { @{ $header.Name = $header.Value } } else { @{} }
}

# The address of a resource a NuGet destination's service index lists, the first of the types given that it lists,
# read with the destination's read credential, by the Deadline of the lookup it's part of where one is given. It fails
# where the index isn't found, or where it lists none of them, which with -Optional gives nothing instead.
function Get-NuGetServiceResource {
    param(
        [Parameter(Mandatory)] [object] $Destination,
        [Parameter(Mandatory)] [string[]] $Type,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = '',
        [object] $Deadline = $null,
        [switch] $Optional
    )

    $index = $Destination.Address
    $asked = "Reading $index's service index"
    $holds = {
        param($Document)

        if ($null -eq $Document -or $Document -is [string] -or -not $Document.PSObject.Properties['resources']) {
            throw "$asked failed: the answer from $index lists no resources."
        }

        $true
    }.GetNewClosure()

    $lookup = Invoke-RegistryLookup -Uri $index -Destination $Destination -Credential $Credential -GitHubToken $GitHubToken -Asked $asked -Holds $holds -Deadline $Deadline

    if (-not $lookup.Holds) {
        throw "$asked failed: $index answers not found."
    }

    foreach ($wanted in $Type) {
        $resource = @($lookup.Document.resources | Where-Object { $_.PSObject.Properties['@type'] -and "$($_.'@type')" -ceq $wanted -and $_.PSObject.Properties['@id'] }) | Select-Object -First 1

        if ($resource) {
            return "$($resource.'@id')"
        }
    }

    if (-not $Optional) {
        throw "$index's service index lists no $($Type -join ' or ') resource."
    }
}

# The address a NuGet destination takes pushes at, which is where its key goes: the publish resource its own service
# index names, or with -Symbols its symbols publish resource, empty where the index names none. It fails where that
# resource isn't on the index's origin, its scheme, host and port.
function Get-NuGetPublishResource {
    param(
        [Parameter(Mandatory)] [object] $Destination,
        [switch] $Symbols,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = ''
    )

    $type = if ($Symbols) { 'SymbolPackagePublish/4.9.0' } else { 'PackagePublish/2.0.0' }
    $named = Get-NuGetServiceResource -Destination $Destination -Type $type -Credential $Credential -GitHubToken $GitHubToken -Optional:$Symbols

    if (-not $named) {
        return ''
    }

    $resource = $null
    $index = [uri] $Destination.Address

    if (-not [uri]::TryCreate($named, [System.UriKind]::Absolute, [ref] $resource) -or $resource.Scheme -cne $index.Scheme -or $resource.Host -cne $index.Host -or $resource.Port -ne $index.Port) {
        throw "$($Destination.Address)'s service index names its $type resource at $named, which isn't on the index's origin, so its key isn't sent there."
    }

    $resource.AbsoluteUri
}

# Whether a registry holds a version of a package: the ecosystem's public registry, or a destination, read with its
# credential. A lookup retries as Invoke-RegistryLookup sets out, and with -Expected a version the registry lacks is
# asked again alike. With -Accepted, the version is one the registry accepted, which nuget.org can take most of an hour
# to list: it's expected, and its lookup takes the registry's longer deadline for an accepted version, where any other
# takes the registry's deadline. A NuGet destination other than nuget.org is asked at the package base address its
# service index names, and the index's read and the version's share the lookup's one deadline. A failure names the
# registry, the package and the version.
function Test-FeedVersion {
    param(
        [Parameter(Mandatory)] [ValidateSet('NuGet', 'npm')] [string] $Ecosystem,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [string] $Version,
        [switch] $Expected,
        [switch] $Accepted,
        [object] $Destination,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = ''
    )

    (Read-FeedVersion @PSBoundParameters).Holds
}

# How a destination's copy of a release's package compares with the release's file of it: Held, whether the destination
# lists the package's version, and Differences, each way the copy's content differs from the file's, none where they're
# the same. A NuGet copy is downloaded, and its entries are compared with the file's by path and SHA-256, leaving out
# .signature.p7s, which nuget.org adds when it signs a package. An npm copy is compared by the SHA-512 its
# dist.integrity gives, or where it gives none, by its tarball, downloaded from the https address its listing names and
# hashed. Without a destination, the copy is the ecosystem's public registry's. The listing and the download are read as
# Test-FeedVersion reads a version, within one lookup's deadline, and with -Expected or -Accepted, as Test-FeedVersion
# takes them, a version the destination doesn't list yet is asked again. A listed version whose copy isn't served yet is
# asked again alike. A download is written into Scratch and removed once compared, with the folders of Scratch's path
# the call made for it. A relative Scratch or package path is resolved from PowerShell's location.
function Compare-DestinationPackage {
    param(
        [Parameter(Mandatory)] [object] $Package,
        [object] $Destination,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = '',
        [switch] $Expected,
        [switch] $Accepted,
        [Parameter(Mandatory)] [string] $Scratch
    )

    $Scratch = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Scratch)
    $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Package.Path)
    $asking = @{ Ecosystem = $Package.Ecosystem; Id = $Package.Id; Version = $Package.Version; Expected = $Expected; Accepted = $Accepted }

    if ($Destination) {
        $asking.Destination = $Destination
        $asking.Credential = $Credential
        $asking.GitHubToken = $GitHubToken
    }

    $listing = Read-FeedVersion @asking

    if (-not $listing.Holds) {
        return [pscustomobject]@{ Held = $false; Differences = @() }
    }

    $where = if ($Destination) { $Destination.Address } else { "$($Package.Ecosystem)'s registry" }
    $asked = "Downloading $($Package.Id) $($Package.Version) from $where"
    $read = $listing.Read
    $file = Join-Path $Scratch "compare-$([guid]::NewGuid().ToString('N'))"

    # The outermost folder of Scratch's path that doesn't exist yet, which a download makes and the call removes.
    $made = $null

    for ($folder = $Scratch; $folder -and -not [System.IO.Directory]::Exists($folder); $folder = [System.IO.Path]::GetDirectoryName($folder)) {
        $made = $folder
    }

    $download = {
        param([string] $Address)

        $null = [System.IO.Directory]::CreateDirectory($Scratch)
        $served = Invoke-RegistryLookup -Uri $Address @read -Asked $asked -Holds { $true } -Missing "it lists $($Package.Version), and serves no copy of it yet" -Expected -Deadline $listing.Deadline -OutFile $file

        if (-not $served.Holds) {
            throw "$asked failed: it lists $($Package.Version), and $(Format-RegistryAddress -Uri $Address) answers not found."
        }
    }

    try {
        if ($Package.Ecosystem -ceq 'NuGet') {
            $id = $Package.Id.ToLowerInvariant()
            $version = $Package.Version.ToLowerInvariant()
            $address = "$($listing.Base)/$id/$version/$id.$version.nupkg"
            & $download $address
            $ours = Get-PackageEntryDigest -Path $path

            try {
                $theirs = Get-PackageEntryDigest -Path $file
            }
            catch [System.IO.InvalidDataException] {
                throw "$asked failed: what $(Format-RegistryAddress -Uri $address) answered with isn't a NuGet package: $($_.Exception.GetBaseException().Message)"
            }

            $paths = [string[]] @(@($ours.Keys) + @($theirs.Keys) | Select-Object -Unique)
            [Array]::Sort($paths, [StringComparer]::Ordinal)

            $differences = @(foreach ($path in $paths) {
                    if (-not $theirs.ContainsKey($path)) { "it lacks $path" }
                    elseif (-not $ours.ContainsKey($path)) { "it holds $path, which the release's file doesn't" }
                    elseif ($ours[$path] -cne $theirs[$path]) { "its $path differs from the release's" }
                })
        }
        else {
            $ours = Get-FileSha512 -Path $path
            $entry = @($listing.Document.versions.PSObject.Properties | Where-Object { $_.Name -ceq $Package.Version }) | Select-Object -First 1
            $dist = if ($entry -and $entry.Value -and $entry.Value.PSObject.Properties['dist']) { $entry.Value.dist } else { $null }
            $integrity = if ($dist -and $dist.PSObject.Properties['integrity']) { "$($dist.integrity)" } else { '' }

            # An integrity value lists its hashes apart by spaces, each named for its algorithm and followed by any options.
            $given = @(-split $integrity | Where-Object { $_ -clike 'sha512-*' } | ForEach-Object { $_.Substring(7) -replace '\?.*$', '' })

            $differences = @(if ($given.Count -gt 0) {
                    if ($given -cnotcontains $ours) { "its dist.integrity gives the SHA-512 $($given -join ', '), where the release's tarball's is $ours" }
                }
                else {
                    $tarball = if ($dist -and $dist.PSObject.Properties['tarball']) { "$($dist.tarball)" } else { '' }
                    $address = $null

                    if (-not [uri]::TryCreate($tarball, [System.UriKind]::Absolute, [ref] $address) -or $address.Scheme -cne 'https') {
                        throw "$asked failed: it lists $($Package.Version) with no SHA-512 integrity, and with no https address for its tarball."
                    }

                    & $download $address.AbsoluteUri
                    $copy = Get-FileSha512 -Path $file

                    if ($copy -cne $ours) { "its tarball's SHA-512 is $copy, where the release's tarball's is $ours" }
                })
        }

        [pscustomobject]@{ Held = $true; Differences = $differences }
    }
    finally {
        # A comparison only reads, so its download is written and removed under -WhatIf alike.
        if ([System.IO.File]::Exists($file)) {
            [System.IO.File]::Delete($file)
        }

        if ($made -and [System.IO.Directory]::Exists($made)) {
            [System.IO.Directory]::Delete($made, $true)
        }
    }
}

# How each destination holds a set of packages, compared by Compare-DestinationPackage: one result for each destination,
# with the Destination, the labels of the packages of its ecosystem it Lacks, Differing, each copy whose content isn't
# the package's, with its Label and Differences, and Failed, the failure that stopped it being read, naming the
# packages it left unread, the one whose read failed first, or nothing. A version a destination doesn't list yet is
# asked again within the lookup's deadline until one of the destination's packages is missing; its other packages are
# then read once each, and with -Once, every package is read once. With -Accepted, the destinations accepted the
# packages, and each package asked again is asked as Compare-DestinationPackage's -Accepted sets out. A label is the
# package's id and version.
function Compare-DestinationSet {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Package,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Destination,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = '',
        [Parameter(Mandatory)] [string] $Scratch,
        [switch] $Once,
        [switch] $Accepted
    )

    foreach ($target in $Destination) {
        $lacks = [System.Collections.Generic.List[string]]::new()
        $differing = [System.Collections.Generic.List[object]]::new()
        $failed = ''
        $unread = [System.Collections.Generic.List[string]]::new()

        foreach ($item in @($Package | Where-Object { $_.Ecosystem -ceq $target.Ecosystem })) {
            $label = "$($item.Id) $($item.Version)"

            if ($failed) {
                $unread.Add($label)
                continue
            }

            $expecting = -not $Once -and $lacks.Count -eq 0

            try {
                $compared = Compare-DestinationPackage -Package $item -Destination $target -Credential $Credential -GitHubToken $GitHubToken -Expected:$expecting -Accepted:($Accepted -and $expecting) -Scratch $Scratch
            }
            catch {
                $failed = $_.Exception.Message
                $unread.Add($label)
                continue
            }

            if (-not $compared.Held) {
                $lacks.Add($label)
            }
            elseif (@($compared.Differences).Count -gt 0) {
                $differing.Add([pscustomobject]@{ Label = $label; Differences = @($compared.Differences) })
            }
        }

        if ($failed) {
            $failed = "$($failed.TrimEnd('.')), so $($unread -join ', ') $(if ($unread.Count -eq 1) { "wasn't" } else { "weren't" }) read there"
        }

        [pscustomobject]@{ Destination = $target; Lacks = $lacks.ToArray(); Differing = $differing.ToArray(); Failed = $failed }
    }
}

# A package's dist-tags at an npm destination, by name, as the package's listing there gives them, read with the
# destination's credential as Read-FeedVersion reads a listing, and none where the destination holds no version of it.
# With Until, a listing whose tags Until doesn't accept is asked again over the listing delays, within one lookup's
# deadline. Returns the Tags last read and whether Until Accepted them.
function Read-NpmDistTag {
    param(
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [object] $Destination,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = '',
        [scriptblock] $Until
    )

    $public = $Destination.Kind -ceq 'NpmRegistry'
    $uri = if ($public) { "https://registry.npmjs.org/$($Id -replace '/', '%2F')" } else { "$($Destination.Address)$($Id -replace '/', '%2F')" }
    $asked = "Reading $Id's dist-tags at $($Destination.Address)"
    $last = @{ Tags = [ordered]@{} }
    $holds = {
        param($Document)

        if ($null -eq $Document -or $Document -is [string]) {
            throw "$asked failed: the answer from $uri isn't a package's listing."
        }

        $tags = [ordered]@{}

        if ($Document.PSObject.Properties['dist-tags'] -and $Document.'dist-tags') {
            foreach ($tag in $Document.'dist-tags'.PSObject.Properties) {
                $tags[$tag.Name] = "$($tag.Value)"
            }
        }

        $last.Tags = $tags
        -not $Until -or [bool] (& $Until $tags)
    }.GetNewClosure()

    $read = if ($public) { @{} } else { @{ Destination = $Destination; Credential = $Credential; GitHubToken = $GitHubToken } }
    $lookup = Invoke-RegistryLookup -Uri $uri @read -Asked $asked -Holds $holds -Missing 'its dist-tags aren''t the ones the run left yet' -Expected:([bool] $Until)

    if (-not $lookup.Holds -and -not $Until) {
        $last.Tags = [ordered]@{}
    }

    [pscustomobject]@{ Tags = $last.Tags; Accepted = [bool] $lookup.Holds }
}

# Whether an npm version removes a dist-tag through trusted publishing, which takes npm 11.21.0 or later, or 12.2.0 or
# later on npm 12.
function Test-NpmDistTagSupport {
    param([Parameter(Mandatory)] [string] $Version)

    $parsed = $null

    if (-not [System.Management.Automation.SemanticVersion]::TryParse($Version.Trim(), [ref] $parsed)) {
        return $false
    }

    if ($parsed.Major -eq 11) { return $parsed -ge [System.Management.Automation.SemanticVersion] '11.21.0' }
    if ($parsed.Major -eq 12) { return $parsed -ge [System.Management.Automation.SemanticVersion] '12.2.0' }
    $parsed.Major -gt 12
}

# The problems with where a release's packages are published: each ecosystem of theirs the publishing configuration
# lists no destination for, with the packages of it the release holds.
function Test-PackagePlacement {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Package, [Parameter(Mandatory)] [object] $Publishing)

    foreach ($ecosystem in 'NuGet', 'npm') {
        $unplaced = @($Package | Where-Object { $_.Ecosystem -ceq $ecosystem } | ForEach-Object { "$($_.Id) $($_.Version)" })

        if ($unplaced.Count -gt 0 -and @($Publishing.$ecosystem).Count -eq 0) {
            "the publishing configuration lists no $ecosystem destination, and the release holds $($unplaced -join ', ')"
        }
    }
}

# A registry's listing of a package's versions, read as Test-FeedVersion sets out: Holds, whether it lists the version,
# the Document that listed it, the Base address a NuGet package's versions are downloaded from, Read, the destination's
# credential as Invoke-RegistryLookup takes it, and the lookup's Deadline, which a download of the version shares.
function Read-FeedVersion {
    param(
        [Parameter(Mandatory)] [ValidateSet('NuGet', 'npm')] [string] $Ecosystem,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [string] $Version,
        [switch] $Expected,
        [switch] $Accepted,
        [object] $Destination,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = ''
    )

    if ($Destination -and $Destination.Ecosystem -cne $Ecosystem) {
        throw "$($Destination.Address) takes $($Destination.Ecosystem) packages, not $Ecosystem's."
    }

    $public = -not $Destination -or $Destination.Kind -cin 'NuGetOrg', 'NpmRegistry'
    $deadline = New-RegistryDeadline -Seconds $(if ($Accepted) { $script:RegistryAcceptedDeadline } else { $script:RegistryDeadline })
    $base = $null

    $uri = if ($public -and $Ecosystem -eq 'NuGet') {
        $base = 'https://api.nuget.org/v3-flatcontainer'
        "$base/$($Id.ToLowerInvariant())/index.json"
    }
    elseif ($public) {
        "https://registry.npmjs.org/$($Id -replace '/', '%2F')"
    }
    elseif ($Ecosystem -eq 'NuGet') {
        $base = (Get-NuGetServiceResource -Destination $Destination -Type 'PackageBaseAddress/3.0.0' -Credential $Credential -GitHubToken $GitHubToken -Deadline $deadline).TrimEnd('/')
        "$base/$($Id.ToLowerInvariant())/index.json"
    }
    else {
        "$($Destination.Address)$($Id -replace '/', '%2F')"
    }

    $asked = if ($public) { "Asking $Ecosystem's registry for $Id $Version" } else { "Asking $($Destination.Address) for $Id $Version" }
    $holds = {
        param($Document)

        if ($null -eq $Document -or $Document -is [string] -or -not $Document.PSObject.Properties['versions'] -or $null -eq $Document.versions) {
            throw "$asked failed: the answer from $uri lists no versions."
        }

        if ($Ecosystem -eq 'NuGet') {
            @($Document.versions) -contains $Version.ToLowerInvariant()
        }
        else {
            @($Document.versions.PSObject.Properties.Name) -ccontains $Version
        }
    }.GetNewClosure()

    $read = if ($public) { @{} } else { @{ Destination = $Destination; Credential = $Credential; GitHubToken = $GitHubToken } }
    $lookup = Invoke-RegistryLookup -Uri $uri @read -Asked $asked -Holds $holds -Missing "it lists no $Version yet" -Expected:($Expected -or $Accepted) -Deadline $deadline
    [pscustomobject]@{ Holds = $lookup.Holds; Document = $lookup.Document; Base = $base; Read = $read; Deadline = $deadline }
}

# The SHA-256 of each entry of a NuGet package, by its path, leaving out .signature.p7s; a path the package holds more
# than once gives each of its entries' digests in turn.
function Get-PackageEntryDigest {
    param([Parameter(Mandatory)] [string] $Path)

    $entries = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
    $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)

    try {
        foreach ($entry in $archive.Entries) {
            if ($entry.FullName -ceq '.signature.p7s') {
                continue
            }

            $stream = $entry.Open()

            try {
                $digest = Get-StreamDigest -Stream $stream
            }
            finally {
                $stream.Dispose()
            }

            $entries[$entry.FullName] = if ($entries.ContainsKey($entry.FullName)) { "$($entries[$entry.FullName]) $digest" } else { $digest }
        }
    }
    finally {
        $archive.Dispose()
    }

    , $entries
}

# The base64 SHA-512 of a file's bytes, as an npm integrity value gives it.
function Get-FileSha512 {
    param([Parameter(Mandatory)] [string] $Path)

    $stream = [System.IO.File]::OpenRead($Path)

    try {
        [Convert]::ToBase64String([System.Security.Cryptography.SHA512]::HashData($stream))
    }
    finally {
        $stream.Dispose()
    }
}

# An address as a failure names it: without its user and query, which can hold the registry's own secrets.
function Format-RegistryAddress {
    param([Parameter(Mandatory)] [uri] $Uri)

    $Uri.GetComponents([System.UriComponents]::SchemeAndServer -bor [System.UriComponents]::Path, [System.UriFormat]::UriEscaped)
}

# One try of a lookup, which follows each redirect itself, so each address it's sent to gets the credential that address
# resolves to for Destination on its own: whether the try ended before the deadline, and the document that answered.
# Each request waits as long as the lookup's timeout allows, within the deadline. A redirect to an address that isn't
# https, past the registry's redirect limit, or once the deadline leaves no time to ask there, fails the try, which
# begins with Asked and names the deadline as Takes does, and any other failure is thrown as the request threw it.
function Read-RegistryTry {
    param(
        [Parameter(Mandatory)] [string] $Uri,
        [Parameter(Mandatory)] [string] $Asked,
        [object] $Destination,
        [System.Collections.Generic.IDictionary[string, string]] $Credential,
        [string] $GitHubToken = '',
        [Parameter(Mandatory)] [int] $Timeout,
        [Parameter(Mandatory)] [datetimeoffset] $Deadline,
        [Parameter(Mandatory)] [string] $Takes,
        [string] $OutFile = ''
    )

    $address = [uri] $Uri
    $request = $Uri
    $wait = $Timeout

    for ($redirects = 0; ; $redirects++) {
        $headers = if ($Destination) { Get-RegistryReadHeader -Destination $Destination -Uri $request -Credential $Credential -GitHubToken $GitHubToken } else { @{} }

        try {
            return Read-RegistryAnswer -Uri $request -Headers $headers -Timeout $wait -Deadline $Deadline -OutFile $OutFile
        }
        catch [Microsoft.PowerShell.Commands.HttpResponseException] {
            $location = $_.Exception.Response.Headers.Location

            if ([int] $_.Exception.Response.StatusCode -notin 301, 302, 303, 307, 308 -or -not $location) {
                throw
            }

            $next = [uri]::new($address, $location)

            if ($next.Scheme -cne 'https') {
                throw "$Asked failed: $(Format-RegistryAddress -Uri $address) redirected it to $(Format-RegistryAddress -Uri $next), which isn't https."
            }

            if ($redirects -ge $script:RegistryRedirects) {
                throw "$Asked failed: $(Format-RegistryAddress -Uri $Uri) redirected it more than $($script:RegistryRedirects) times."
            }

            $wait = [int][math]::Min($script:RegistryTimeout, [math]::Floor(($Deadline - [datetimeoffset](Get-Date)).TotalSeconds))

            if ($wait -lt 1) {
                throw "$Asked failed: $(Format-RegistryAddress -Uri $address) redirected it to $(Format-RegistryAddress -Uri $next), and $Takes ended before it was asked there."
            }

            $address = $next
            $request = $next.AbsoluteUri
        }
    }
}

# A registry's answer to one request, which the deadline stops however its answer is arriving and which follows no
# redirect: whether the request ended before the deadline, and the document the registry answered with, or with
# OutFile, nothing, its body written to that file. A failure of the request is thrown as the request threw it. The
# request runs in a pipeline of its own, which is what the deadline stops.
function Read-RegistryAnswer {
    param(
        [Parameter(Mandatory)] [string] $Uri,
        [hashtable] $Headers = @{},
        [Parameter(Mandatory)] [int] $Timeout,
        [Parameter(Mandatory)] [datetimeoffset] $Deadline,
        [string] $OutFile = ''
    )

    $outcome = @{}
    $sent = @{ Accept = if ($OutFile) { '*/*' } else { 'application/vnd.npm.install-v1+json, application/json' } }

    foreach ($name in $Headers.Keys) {
        $sent[$name] = $Headers[$name]
    }

    $ask = {
        param([hashtable] $Outcome, [string] $Uri, [hashtable] $Headers, [int] $Timeout, [System.Threading.CancellationTokenSource] $Cancel, [datetimeoffset] $Deadline, [string] $OutFile)

        # The timer starts once the pipeline runs, so its stop always finds the pipeline running or ended.
        $Cancel.CancelAfter([timespan]::FromMilliseconds([math]::Max(0, ($Deadline - [datetimeoffset](Get-Date)).TotalMilliseconds)))

        try {
            # -TimeoutSec bounds the wait for an answer to start, and -OperationTimeoutSeconds each pause within it.
            if ($OutFile) {
                $null = Invoke-RestMethod -Uri $Uri -Headers $Headers -OutFile $OutFile -TimeoutSec $Timeout -OperationTimeoutSeconds $Timeout -MaximumRedirection 0 -ErrorAction Stop
                $Outcome.Document = $null
            }
            else {
                $Outcome.Document = Invoke-RestMethod -Uri $Uri -Headers $Headers -TimeoutSec $Timeout -OperationTimeoutSeconds $Timeout -MaximumRedirection 0 -ErrorAction Stop
            }
        }
        catch {
            $Outcome.Failure = $_
        }
    }

    $request = [powershell]::Create([System.Management.Automation.RunspaceMode]::CurrentRunspace)
    $cancel = [System.Threading.CancellationTokenSource]::new([System.Threading.Timeout]::InfiniteTimeSpan, $script:RegistryTimers)

    try {
        $stop = $cancel.Token.Register([Delegate]::CreateDelegate([System.Action], $request, 'Stop'))

        try {
            $arguments = @{ Outcome = $outcome; Uri = $Uri; Headers = $sent; Timeout = $Timeout; Cancel = $cancel; Deadline = $Deadline; OutFile = $OutFile }
            $null = $request.AddScript('param($Ask, $Arguments) & $Ask @Arguments', $true).AddArgument($ask).AddArgument($arguments)
            $null = $request.Invoke()
        }
        finally {
            $stop.Dispose()
        }
    }
    finally {
        $cancel.Dispose()
        $request.Dispose()
    }

    if ($outcome.Contains('Failure')) {
        throw $outcome.Failure
    }

    # A request the deadline stopped holds neither an answer nor a failure.
    [pscustomobject]@{ Ended = $outcome.Contains('Document'); Document = $outcome['Document'] }
}

# Writes a digests file naming each file in a directory with its SHA-256, as sha256sum writes one.
function New-DigestFile {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Path)

    # .NET reads a relative path from the process's directory, so the path is resolved from PowerShell's location.
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $files = @(Get-ChildItem -LiteralPath $Directory -File -Recurse | Where-Object { $_.FullName -ne $Path } | Sort-Object -Property Name)
    $duplicate = $files | Group-Object -Property Name | Where-Object { $_.Count -gt 1 } | Select-Object -First 1

    if ($duplicate) {
        throw "Two packages share the file name $($duplicate.Name), which a release's assets can't hold."
    }

    $lines = foreach ($file in $files) {
        '{0}  {1}' -f (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant(), $file.Name
    }

    [System.IO.File]::WriteAllText($Path, (($lines -join "`n") + "`n"))
}

# The problems with a directory's files against the digests file in it: a file it lists that's missing or differs,
# and a file under the directory, hidden or in a subfolder too, that it doesn't list by the exact name.
function Test-DigestFile {
    param([Parameter(Mandatory)] [string] $Directory, [string] $Name = 'SHA256SUMS')

    $path = Join-Path $Directory $Name

    if (-not (Test-Path -LiteralPath $path)) {
        return "$Name is missing"
    }

    $listed = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)

    foreach ($line in [System.IO.File]::ReadAllLines($path) | Where-Object { $_ }) {
        $match = [regex]::Match($line, '^([0-9a-f]{64})  (.+)$')

        if (-not $match.Success) {
            "$Name has a line that isn't a digest and a file name: $line"
            continue
        }

        $listed[$match.Groups[2].Value] = $match.Groups[1].Value
    }

    foreach ($file in $listed.Keys | Sort-Object) {
        $filePath = Join-Path $Directory $file

        if (-not (Test-Path -LiteralPath $filePath)) {
            "$file is missing"
        }
        elseif ((Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $listed[$file]) {
            "$file doesn't match its digest"
        }
    }

    $root = (Resolve-Path -LiteralPath $Directory).Path

    foreach ($file in Get-ChildItem -LiteralPath $root -File -Recurse -Force | Sort-Object -Property FullName) {
        $relative = [System.IO.Path]::GetRelativePath($root, $file.FullName) -replace '\\', '/'

        if ($relative -cne $Name -and -not $listed.ContainsKey($relative)) {
            "$relative isn't in $Name"
        }
    }
}

# The problems with a tip build's packages: a version that isn't a tip version, as Get-TipVersion makes one, and each
# package that doesn't carry it, which a tip build never publishes.
function Test-TipPackage {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Version)

    if ($Version -cnotmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)-0\.tip\.\d{8}\.[1-9]\d*$') {
        "$Version isn't a tip version, X.Y.Z-0.tip.YYYYMMDD.N"
    }

    $packages = @(Get-PackageInventory -Directory $Directory)

    if ($packages.Count -eq 0) {
        "$Directory holds no package"
    }

    foreach ($package in $packages) {
        if ($package.Version -cne $Version) {
            "$($package.Id) is $($package.Version), not the tip version $Version"
        }
    }
}

# The version a package is packed at for its fingerprint, so nothing in it names a release.
$script:ComparisonVersion = '0.0.0-fingerprint'

# The commit and the branch a NuGet package's repository names in a comparison build, so nothing in it names a commit.
$script:ComparisonRevision = 'fingerprint'

# The version of the fingerprint algorithm, which heads every fingerprint.
$script:FingerprintAlgorithm = 2

# What a comparison build packs with: the comparison version, the MSBuild global properties a .NET pack takes, and the
# version of the fingerprint algorithm its packages are fingerprinted by.
function Get-ComparisonBuildSetting {
    $properties = [ordered]@{
        Version                                       = $script:ComparisonVersion
        ContinuousIntegrationBuild                    = 'true'
        EnableSourceLink                              = 'false'
        IncludeSourceRevisionInInformationalVersion   = 'false'
        RepositoryCommit                              = $script:ComparisonRevision
        RepositoryBranch                              = $script:ComparisonRevision
    }

    [pscustomobject]@{
        Version    = $script:ComparisonVersion
        Properties = @($properties.Keys | ForEach-Object { "-p:$_=$($properties[$_])" })
        Algorithm  = $script:FingerprintAlgorithm
    }
}

# The lowercase hexadecimal SHA-256 of a stream's bytes.
function Get-StreamDigest {
    param([Parameter(Mandatory)] [System.IO.Stream] $Stream)

    $sha = [System.Security.Cryptography.SHA256]::Create()

    try {
        [Convert]::ToHexString($sha.ComputeHash($Stream)).ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

# Whether a NuGet dependency's range in a comparison build is a declared pin: one that names the comparison version
# exactly, as [0.0.0-fingerprint].
function Test-DeclaredPin {
    param([AllowEmptyString()] [string] $Range)

    $Range -ceq "[$script:ComparisonVersion]"
}

# Whether a dependency's range names the comparison version alone, as a NuGet range such as [0.0.0-fingerprint] or
# [0.0.0-fingerprint, ), or an npm one such as ^0.0.0-fingerprint does.
function Test-ComparisonRange {
    param([AllowEmptyString()] [string] $Range)

    $bounds = @($Range -split ',' | ForEach-Object { $_.Trim(' ', '[', ']', '(', ')', '^', '~', '=', '>', '<') } | Where-Object { $_ })
    $bounds.Count -gt 0 -and @($bounds | Where-Object { $_ -cne $script:ComparisonVersion }).Count -eq 0
}

# The problems with a package's dependencies on the same project's packages: each that names a version other than the
# comparison version, which a fingerprint would then hold.
function Test-ComparisonDependency {
    param(
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Own,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Dependency
    )

    # A package id is matched without regard to case, as NuGet matches one.
    foreach ($item in $Dependency) {
        if ($Own -contains $item.Id -and -not (Test-ComparisonRange -Range "$($item.Range)")) {
            "$Id depends on $($item.Id) at $($item.Range), where a comparison build packs the same project's packages at $script:ComparisonVersion"
        }
    }
}

# Adds an entry of a package to those its fingerprint is taken over, refusing a path a fingerprint's text couldn't
# hold apart from another, and a path the package holds twice.
function Add-FingerprintEntry {
    param(
        [Parameter(Mandatory)] [System.Collections.Generic.SortedDictionary[string, string]] $Entries,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Value
    )

    if ($Path -match '\p{Cc}') {
        throw "$Id holds an entry whose path holds a control character: $(ConvertTo-Json -InputObject $Path -Compress)."
    }

    if ($Entries.ContainsKey($Path)) {
        throw "$Id holds the entry $Path more than once."
    }

    $Entries[$Path] = $Value
}

# The bytes of a package's Markdown entry a fingerprint reads: in UTF-8, with each documentation link into the repository
# at the release's tag at a neutral ref, and as they are where they aren't UTF-8.
function ConvertTo-FingerprintDocument {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [byte[]] $Bytes,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version
    )

    $encoding = [System.Text.UTF8Encoding]::new($false, $true)

    try {
        $text = $encoding.GetString($Bytes)
    }
    catch [System.Text.DecoderFallbackException] {
        return , $Bytes
    }

    $neutral = try {
        ConvertTo-VersionNeutralDocument -Text $text -Repository $Repository -Version $Version
    }
    catch {
        throw "$Id's $Path can't be read as Markdown, which its fingerprint reads the links of: $($_.Exception.Message)"
    }

    , $encoding.GetBytes($neutral)
}

# The fingerprint of each package in a directory, packed at the comparison version, 0.0.0-fingerprint: a SHA-256 over
# the package's entries, each as the SHA-256 of its bytes, an npm entry's execute permission and its path, sorted
# ordinally by path and headed by the algorithm's version, with the ids the package depends on and those it declares a
# pin on. A package's manifest, its nuspec or its package.json, is read with its dependencies on the same project's
# packages reduced to their ids, and a nuspec's to their ids and whether each is a declared pin, and a static web assets
# manifest, *.PackageAssets.json, without its assets' LastWriteTime and its endpoints' Last-Modified headers. A Markdown
# entry, *.md, is read with each documentation link into the repository at the release's tag, v and the version, at a
# neutral ref. A NuGet package's packaging parts, [Content_Types].xml, _rels/ and package/services/, and its signature,
# .signature.p7s, are left out, and so are symbol packages. A dependency on a package in the directory, or on one of the
# related ids another job packs, names the comparison version, and a nuspec's repository names its commit and its branch
# as fingerprint. Each package also carries the ids it depends on at the comparison version, which only the same
# project's packages are packed at.
function Get-PackageFingerprint {
    param(
        [Parameter(Mandatory)] [string] $Directory,
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version,
        [AllowEmptyCollection()] [string[]] $Related = @()
    )

    # An archive that fails to read stops the fingerprint, rather than leaving it over the entries read before.
    $ErrorActionPreference = 'Stop'
    $packages = @(Get-PackageInventory -Directory $Directory)
    $duplicate = $packages | Group-Object -Property { "$($_.Ecosystem) $("$($_.Id)".ToLowerInvariant())" } | Where-Object Count -gt 1 | Select-Object -First 1

    if ($packages.Count -eq 0) {
        throw "$Directory holds no package."
    }

    if ($duplicate) {
        throw "$Directory holds the $($duplicate.Group[0].Ecosystem) package $($duplicate.Group[0].Id) more than once."
    }

    foreach ($package in $packages) {
        if ($package.Version -cne $script:ComparisonVersion) {
            throw "$($package.Id) is packed at $($package.Version), where a fingerprint is taken of a package packed at $script:ComparisonVersion."
        }

        $own = @($packages | Where-Object { $_.Ecosystem -ceq $package.Ecosystem } | ForEach-Object { $_.Id }) + $Related
        $entries = [System.Collections.Generic.SortedDictionary[string, string]]::new([StringComparer]::Ordinal)
        $dependencies = @()

        if ($package.Ecosystem -ceq 'NuGet') {
            $archive = [System.IO.Compression.ZipFile]::OpenRead($package.Path)

            try {
                foreach ($entry in $archive.Entries) {
                    $path = $entry.FullName

                    if ($path.EndsWith('/') -or $path -ceq '[Content_Types].xml' -or $path -ceq '.signature.p7s' -or $path.StartsWith('_rels/') -or $path.StartsWith('package/services/')) {
                        continue
                    }

                    if ($path -notmatch '/' -and $path -like '*.nuspec') {
                        $reader = [System.IO.StreamReader]::new($entry.Open())

                        try {
                            $nuspec = [xml]$reader.ReadToEnd()
                        }
                        finally {
                            $reader.Dispose()
                        }

                        $repositoryNode = $nuspec.SelectSingleNode("//*[local-name()='metadata']/*[local-name()='repository']")

                        foreach ($attribute in 'commit', 'branch') {
                            if ($repositoryNode -and $repositoryNode.HasAttribute($attribute) -and $repositoryNode.GetAttribute($attribute) -cne $script:ComparisonRevision) {
                                throw "$($package.Id)'s repository names the $attribute $($repositoryNode.GetAttribute($attribute)), where a comparison build sets RepositoryCommit and RepositoryBranch to $script:ComparisonRevision."
                            }
                        }

                        $dependencies = @(foreach ($node in $nuspec.SelectNodes("//*[local-name()='dependency']")) {
                                [pscustomobject]@{ Id = $node.GetAttribute('id'); Range = $node.GetAttribute('version') }

                                if ($own -contains $node.GetAttribute('id') -and (Test-DeclaredPin -Range $node.GetAttribute('version'))) {
                                    $node.SetAttribute('version', 'pinned')
                                }
                                elseif ($own -contains $node.GetAttribute('id')) {
                                    $node.RemoveAttribute('version')
                                }
                            })
                        $text = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes($nuspec.OuterXml))
                        Add-FingerprintEntry -Entries $entries -Id $package.Id -Path $path -Value (Get-StreamDigest -Stream $text)
                        continue
                    }

                    # A static web assets manifest is read without the times a build stamps on the files it writes.
                    if ($path -like '*.PackageAssets.json') {
                        $reader = [System.IO.StreamReader]::new($entry.Open())

                        try {
                            $assets = $reader.ReadToEnd() | ConvertFrom-Json
                        }
                        finally {
                            $reader.Dispose()
                        }

                        if ($assets.PSObject.Properties['Assets']) {
                            foreach ($asset in $assets.Assets.PSObject.Properties) {
                                $asset.Value.PSObject.Properties.Remove('LastWriteTime')
                            }
                        }

                        if ($assets.PSObject.Properties['Endpoints']) {
                            foreach ($endpoint in $assets.Endpoints) {
                                if ($endpoint.PSObject.Properties['ResponseHeaders']) {
                                    $endpoint.ResponseHeaders = @($endpoint.ResponseHeaders | Where-Object { $_.Name -cne 'Last-Modified' })
                                }
                            }
                        }

                        $text = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $assets -Depth 100 -Compress)))
                        Add-FingerprintEntry -Entries $entries -Id $package.Id -Path $path -Value (Get-StreamDigest -Stream $text)
                        continue
                    }

                    $stream = $entry.Open()

                    try {
                        if ($path -like '*.md') {
                            $bytes = [System.IO.MemoryStream]::new()
                            $stream.CopyTo($bytes)
                            $stream.Dispose()
                            $stream = [System.IO.MemoryStream]::new((ConvertTo-FingerprintDocument -Bytes $bytes.ToArray() -Id $package.Id -Path $path -Repository $Repository -Version $Version))
                        }

                        Add-FingerprintEntry -Entries $entries -Id $package.Id -Path $path -Value (Get-StreamDigest -Stream $stream)
                    }
                    finally {
                        $stream.Dispose()
                    }
                }
            }
            finally {
                $archive.Dispose()
            }
        }
        else {
            $file = [System.IO.File]::OpenRead($package.Path)
            $gzip = [System.IO.Compression.GZipStream]::new($file, [System.IO.Compression.CompressionMode]::Decompress)
            $tar = [System.Formats.Tar.TarReader]::new($gzip)

            try {
                while ($entry = $tar.GetNextEntry($true)) {
                    if ($entry.EntryType -eq [System.Formats.Tar.TarEntryType]::Directory) {
                        continue
                    }

                    $bytes = [System.IO.MemoryStream]::new()

                    if ($entry.DataStream) {
                        $entry.DataStream.CopyTo($bytes)
                    }

                    $bytes.Position = 0

                    if ($entry.Name -ceq 'package/package.json') {
                        $manifest = [System.IO.StreamReader]::new($bytes).ReadToEnd() | ConvertFrom-Json
                        $dependencies = @(foreach ($field in 'dependencies', 'peerDependencies', 'optionalDependencies') {
                                if ($manifest.PSObject.Properties[$field]) {
                                    foreach ($property in $manifest.$field.PSObject.Properties) {
                                        # An alias, as npm:@sample/base@1.2.0, depends on the package it names.
                                        $id, $range = if ("$($property.Value)" -cmatch '^npm:(@?[^@]+)@?(.*)$') { $Matches[1], $Matches[2] } else { $property.Name, "$($property.Value)" }
                                        [pscustomobject]@{ Id = $id; Range = $range }

                                        if ($own -contains $id) {
                                            $property.Value = if ($id -cne $property.Name) { "npm:$id" } else { '' }
                                        }
                                    }
                                }
                            })
                        $bytes = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $manifest -Depth 100 -Compress)))
                    }
                    elseif ($entry.Name -like '*.md') {
                        $bytes = [System.IO.MemoryStream]::new((ConvertTo-FingerprintDocument -Bytes $bytes.ToArray() -Id $package.Id -Path $entry.Name -Repository $Repository -Version $Version))
                    }

                    # npm keeps an entry's execute permission as it installs the package.
                    $executable = ([int]$entry.Mode -band 0x49) -ne 0
                    Add-FingerprintEntry -Entries $entries -Id $package.Id -Path $entry.Name -Value ((Get-StreamDigest -Stream $bytes) + $(if ($executable) { ' x' } else { '' }))
                }
            }
            finally {
                $tar.Dispose()
                $gzip.Dispose()
                $file.Dispose()
            }
        }

        $problems = @(Test-ComparisonDependency -Id $package.Id -Own $own -Dependency $dependencies)

        if ($problems.Count -gt 0) {
            throw ($problems -join '; ') + '.'
        }

        $text = [System.Text.StringBuilder]::new("dev-workflows package fingerprint $script:FingerprintAlgorithm`n")

        foreach ($path in $entries.Keys) {
            $null = $text.Append("$($entries[$path])  $path`n")
        }

        $digest = Get-StreamDigest -Stream ([System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes($text.ToString())))
        $pinned = @($dependencies | Where-Object {
                $package.Ecosystem -ceq 'NuGet' -and $own -contains $_.Id -and (Test-DeclaredPin -Range "$($_.Range)")
            })
        $pins = @($pinned | ForEach-Object { $_.Id } | Sort-Object -Unique)
        [pscustomobject]@{ Ecosystem = $package.Ecosystem; Id = $package.Id; Fingerprint = "sha256:$digest"; Dependencies = @($dependencies | ForEach-Object { $_.Id } | Sort-Object -Unique); DeclaredPins = $pins; ComparisonDependencies = @($dependencies | Where-Object { Test-ComparisonRange -Range "$($_.Range)" } | ForEach-Object { $_.Id } | Sort-Object -Unique); Path = $package.Path }
    }
}

# The problems between two comparison builds' fingerprints of the same commit: each package whose fingerprints differ,
# and each that one build holds and the other doesn't.
function Test-PackageFingerprint {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Reference,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Difference
    )

    $first = @{}
    $second = @{}

    foreach ($item in $Reference) { $first["$($item.Ecosystem) $($item.Id)"] = $item }
    foreach ($item in $Difference) { $second["$($item.Ecosystem) $($item.Id)"] = $item }

    foreach ($key in @($first.Keys) + @($second.Keys) | Sort-Object -Unique) {
        if (-not $first.ContainsKey($key)) {
            "the second comparison build alone holds the $key package"
        }
        elseif (-not $second.ContainsKey($key)) {
            "the first comparison build alone holds the $key package"
        }
        elseif ($first[$key].Fingerprint -cne $second[$key].Fingerprint) {
            "the $key package fingerprints as $($first[$key].Fingerprint) in the first comparison build and $($second[$key].Fingerprint) in the second"
        }
    }
}

# A version's stage: its X.Y.Z with its pre-release label, as 1.0.0-preview, or its X.Y.Z alone for a release.
function Get-VersionStage {
    param([Parameter(Mandatory)] [string] $Version)

    $Version -replace '^(\d+\.\d+\.\d+)(-[a-z]+)?\..*$|^(\d+\.\d+\.\d+)$', '$1$2$3'
}

# Each package's version and the reason it's published, or that it isn't: a package that changed, or that the baseline
# doesn't hold, is published at the product version; so is one that depends on a package being published while the
# release is a pre-release, one that declares a pin on a package being published from the stable release on, and one at
# a pre-release of a stage the release leaves; every other package is carried forward at its baseline version. The
# baseline is the release manifest of the release this one compares against, and the earlier packages are those an
# earlier pack job decided.
function Get-PackageDecision {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Package,
        [Parameter(Mandatory)] [string] $Version,
        [object] $Baseline,
        [AllowEmptyCollection()] [object[]] $Earlier = @()
    )

    if (-not (Test-VersionRule -Version $Version)) {
        throw "The product version $Version isn't one by the version rules."
    }

    if ($Version -cmatch '-alpha\.') {
        throw "$Version is an alpha, and an alpha publishes no package."
    }

    if ($Baseline -and (Compare-Version -Left "$($Baseline.version)" -Right $Version) -ge 0) {
        throw "The baseline $($Baseline.version) isn't below the product version $Version."
    }

    $earlierIds = @($Earlier | ForEach-Object { $_.Id })
    $twice = @($Package | Where-Object { $earlierIds -contains $_.Id } | ForEach-Object { $_.Id })

    if ($twice.Count -gt 0) {
        throw "An earlier pack job decided $($twice -join ', ') already."
    }

    $baselineVersions = @{}
    $baselineFingerprints = @{}
    $comparable = $false

    if ($Baseline) {
        foreach ($property in $Baseline.packages.PSObject.Properties) { $baselineVersions[$property.Name] = "$($property.Value)" }
        foreach ($property in $Baseline.fingerprints.packages.PSObject.Properties) { $baselineFingerprints[$property.Name] = "$($property.Value)" }
        $comparable = $Baseline.fingerprints.algorithm -eq $script:FingerprintAlgorithm
    }

    $stage = Get-VersionStage -Version $Version
    $preRelease = $Version.Contains('-')
    $reasons = @{}

    foreach ($item in $Package) {
        $reasons[$item.Id] = if (-not $Baseline) {
            'first'
        }
        elseif (-not $comparable) {
            'algorithm'
        }
        elseif (-not $baselineVersions.ContainsKey($item.Id) -or -not $baselineFingerprints.ContainsKey($item.Id)) {
            'new'
        }
        elseif ($baselineFingerprints[$item.Id] -cne $item.Fingerprint) {
            'changed'
        }
        else {
            ''
        }
    }

    # A package at a pre-release of a stage the release leaves is promoted.
    $promoted = @{}

    foreach ($item in $Package) {
        if (-not $reasons[$item.Id]) {
            $carried = $baselineVersions[$item.Id]
            $promoted[$item.Id] = $carried.Contains('-') -and (Compare-Version -Left (Get-VersionStage -Version $carried) -Right $stage) -lt 0
        }
    }

    # A package that depends on a package being published is published too, as far as the dependencies reach: under a
    # pre-release each of its dependencies, and from the stable release on each it declares a pin on.
    $published = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

    foreach ($item in $Earlier) { if ($item.Published) { $null = $published.Add($item.Id) } }
    foreach ($item in $Package) { if ($reasons[$item.Id] -or $promoted[$item.Id]) { $null = $published.Add($item.Id) } }

    do {
        $added = $false

        foreach ($item in $Package) {
            $reaches = if ($preRelease) { $item.Dependencies } else { $item.DeclaredPins }

            if (-not $reasons[$item.Id] -and @($reaches | Where-Object { $published.Contains($_) }).Count -gt 0) {
                $reasons[$item.Id] = 'propagated'
                $added = $published.Add($item.Id) -or $added
            }
        }
    } while ($added)

    $decisions = foreach ($item in $Package | Sort-Object -Property Ecosystem, Id) {
        $reason = if ($reasons[$item.Id]) { $reasons[$item.Id] } elseif ($promoted[$item.Id]) { 'promoted' } else { 'unchanged' }
        $publishes = $reason -cne 'unchanged'
        [pscustomobject]@{
            Ecosystem    = $item.Ecosystem
            Id           = $item.Id
            Version      = $(if ($publishes) { $Version } else { $baselineVersions[$item.Id] })
            Reason       = $reason
            Published    = $publishes
            Fingerprint  = $item.Fingerprint
            DeclaredPins = @($item.DeclaredPins)
        }
    }

    $decisions
}

# The problems with a release's package decisions: each package more than one pack job decided.
function Test-PackageDecision {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Decision)

    foreach ($group in $Decision | Group-Object -Property { "$($_.Ecosystem) $("$($_.Id)".ToLowerInvariant())" } | Where-Object Count -gt 1 | Sort-Object -Property Name) {
        "more than one pack job decided the $($group.Group[0].Ecosystem) package $($group.Group[0].Id)"
    }
}

# A pack job's decisions, read from the package-decisions.json its comparison pass wrote: the product version, the
# release it compares against and its release manifest's digest, the fingerprint algorithm and each package's decision,
# with the ids it declares a pin on.
function Read-PackageDecision {
    param([Parameter(Mandatory)] [string] $Path)

    try {
        $part = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json

        foreach ($package in $part.packages | Where-Object { -not $_.PSObject.Properties['declaredPins'] }) {
            throw "the package $($package.id) records no declaredPins, which a comparison pass of this release of the actions writes"
        }

        [pscustomobject]@{
            Path             = $Path
            Version          = "$($part.version)"
            Baseline         = "$($part.baseline)"
            BaselineManifest = if ($part.PSObject.Properties['baselineManifest']) { "$($part.baselineManifest)" } else { '' }
            Algorithm        = [int] $part.algorithm
            Decisions        = @(foreach ($package in $part.packages) {
                    [pscustomobject]@{
                        Ecosystem = $package.ecosystem; Id = $package.id; Version = $package.version; Reason = $package.reason
                        Published = [bool] $package.published; Fingerprint = $package.fingerprint
                        DeclaredPins = @($package.declaredPins | ForEach-Object { "$_" })
                    }
                })
        }
    }
    catch {
        throw "The pack job's decisions in $Path can't be read: $($_.Exception.Message)"
    }
}

# The problems with a release manifest, read as JSON, against the release it's read for: each part of the format 1 that
# it lacks or gives in another form. Its baseline is null, or a release below it that isn't an alpha, as its version and
# its release manifest's digest, null where that release holds none.
function Test-ReleaseManifest {
    param(
        [Parameter(Mandatory)] [AllowNull()] [object] $Manifest,
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version
    )

    $isInteger = { param($Value) $Value -is [int] -or $Value -is [long] }

    if ($Manifest -isnot [System.Management.Automation.PSCustomObject]) {
        return "isn't a JSON object"
    }

    if (-not ($Manifest.PSObject.Properties['manifest'] -and (& $isInteger $Manifest.manifest) -and $Manifest.manifest -eq 1)) { "isn't of the format 1" }
    if (-not $Manifest.PSObject.Properties['version'] -or "$($Manifest.version)" -cne $Version) { "names the version '$(if ($Manifest.PSObject.Properties['version']) { $Manifest.version })', not $Version" }
    if (-not $Manifest.PSObject.Properties['repository'] -or "$($Manifest.repository)" -ine $Repository) { "names the repository '$(if ($Manifest.PSObject.Properties['repository']) { $Manifest.repository })', not $Repository" }

    if (-not $Manifest.PSObject.Properties['baseline']) {
        'records no baseline, which is null where no release is below it'
    }
    elseif ($null -ne $Manifest.baseline) {
        $recorded = $Manifest.baseline
        $isObject = $recorded -is [System.Management.Automation.PSCustomObject]
        $hasVersion = $isObject -and $recorded.PSObject.Properties['version'] -and $recorded.version -is [string]
        $named = if ($hasVersion) { $recorded.version } else { '' }
        $isRelease = $named -and (Test-VersionRule -Version $named) -and $named -cnotmatch '-alpha\.' -and
            (Compare-Version -Left $named -Right $Version) -lt 0
        $hasDigest = $isObject -and $recorded.PSObject.Properties['manifest'] -and
            ($null -eq $recorded.manifest -or ($recorded.manifest -is [string] -and $recorded.manifest -cmatch '^sha256:[0-9a-f]{64}$'))

        if (-not ($isRelease -and $hasDigest)) {
            "records the baseline $(ConvertTo-Json -InputObject $recorded -Compress), where a baseline is a release below $Version " +
                "that isn't an alpha, as its version and its release manifest's digest, sha256: and 64 hexadecimal digits, or null " +
                'where that release holds none'
        }
    }
    $packages = @(if ($Manifest.PSObject.Properties['packages'] -and $Manifest.packages -is [System.Management.Automation.PSCustomObject]) { $Manifest.packages.PSObject.Properties })

    if ($packages.Count -eq 0) { 'lists no packages' }

    foreach ($package in $packages) {
        if ($package.Value -isnot [string] -or -not (Test-VersionRule -Version $package.Value) -or (Compare-Version -Left $package.Value -Right $Version) -gt 0) {
            "gives $($package.Name) the version $(ConvertTo-Json -InputObject $package.Value -Compress), where each package is at a release's version no higher than $Version"
        }
    }

    $fingerprints = $Manifest.PSObject.Properties['fingerprints'] -and $Manifest.fingerprints -is [System.Management.Automation.PSCustomObject] -and $Manifest.fingerprints.PSObject.Properties['algorithm'] -and (& $isInteger $Manifest.fingerprints.algorithm) -and $Manifest.fingerprints.PSObject.Properties['packages'] -and $Manifest.fingerprints.packages -is [System.Management.Automation.PSCustomObject]

    if (-not $fingerprints) {
        return 'lists no fingerprints'
    }

    foreach ($fingerprint in $Manifest.fingerprints.packages.PSObject.Properties) {
        if ($fingerprint.Value -isnot [string] -or $fingerprint.Value -cnotmatch '^sha256:[0-9a-f]{64}$') {
            "gives $($fingerprint.Name) the fingerprint $(ConvertTo-Json -InputObject $fingerprint.Value -Compress), where a fingerprint is sha256: and 64 hexadecimal digits"
        }
    }

    $packageNames = (@($packages | ForEach-Object Name) | Sort-Object) -join ', '
    $fingerprintNames = (@($Manifest.fingerprints.packages.PSObject.Properties | ForEach-Object Name) | Sort-Object) -join ', '

    if ($packages.Count -gt 0 -and $packageNames -cne $fingerprintNames) { "fingerprints $fingerprintNames, where it lists $packageNames" }
}

# A release's release manifest, read from its GitHub release and checked against the digests attached there and
# against the release it's read for. Nothing where the release has no GitHub release, or its GitHub release holds no
# release manifest.
function Read-ReleaseManifest {
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Directory
    )

    $tag = "v$Version"
    $release = Invoke-GitHubApi -Path "repos/$Repository/releases/tags/$tag" -AllowNotFound
    $assets = @(Get-ReleaseAttachment -Release $release)
    $unfinished = @(Get-ReleaseAttachment -Release $release -Unfinished)

    if ($unfinished -ccontains 'release-manifest.json') {
        throw "The GitHub release $tag holds release-manifest.json, which an upload left unfinished, so its release manifest can't be read."
    }

    if ($assets -cnotcontains 'release-manifest.json') {
        return
    }

    if ($unfinished -ccontains 'SHA256SUMS') {
        throw "The GitHub release $tag holds a release manifest whose digests an upload left unfinished."
    }

    if ($assets -cnotcontains 'SHA256SUMS') {
        throw "The GitHub release $tag holds a release manifest without the digests that check it."
    }

    # .NET reads a relative path from the process's directory, so the folder is resolved from PowerShell's location.
    $Directory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Directory)
    $null = New-Item -ItemType Directory -Force -Path $Directory
    $downloaded = Invoke-NativeCommand -Command gh -Arguments 'release', 'download', $tag, '--repo', $Repository, '--pattern', 'release-manifest.json', '--pattern', 'SHA256SUMS', '--dir', $Directory, '--clobber'

    if ($downloaded.Code -ne 0) {
        throw "Downloading the release manifest of $tag failed with exit code $($downloaded.Code): $($downloaded.Text)"
    }

    $path = Join-Path $Directory 'release-manifest.json'
    $listed = @([System.IO.File]::ReadAllLines((Join-Path $Directory 'SHA256SUMS')) | Where-Object { $_ -cmatch '^[0-9a-f]{64}  release-manifest\.json$' })

    if ($listed.Count -ne 1 -or $listed[0].Substring(0, 64) -cne (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()) {
        throw "The release manifest attached to $tag doesn't match its digest."
    }

    $manifest = try { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -NoEnumerate } catch { $null }
    $problems = @(Test-ReleaseManifest -Manifest $manifest -Repository $Repository -Version $Version)

    if ($problems.Count -gt 0) {
        throw "The release manifest attached to $tag $($problems -join ', ')."
    }

    $manifest
}

# The release a version's release compares against, as its version, its release manifest and that file's digest: the
# highest release below the version that isn't an alpha, which for a patch is its line's previous release. The release
# manifest and its digest are nothing where no such release is, or where its GitHub release holds none, either of which
# makes the version's release the first under individual package versioning.
function Read-BaselineManifest {
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Directory
    )

    $released = @(Get-ReleaseVersion -Repository $Repository | Where-Object { (Test-VersionRule -Version $_) -and $_ -notmatch '-alpha\.' -and (Compare-Version -Left $_ -Right $Version) -lt 0 })
    $baseline = Get-HighestVersion -Version $released
    $manifest = if ($baseline) { Read-ReleaseManifest -Repository $Repository -Version $baseline -Directory $Directory }
    $digest = if ($manifest) { Get-ManifestDigest -Directory $Directory }
    [pscustomobject]@{ Version = $baseline; Manifest = $manifest; Digest = $digest }
}

# The digest a release manifest records for the release manifest in a folder: sha256: and the file's SHA-256.
function Get-ManifestDigest {
    param([Parameter(Mandatory)] [string] $Directory)

    "sha256:$((Get-FileHash -LiteralPath (Join-Path $Directory 'release-manifest.json') -Algorithm SHA256).Hash.ToLowerInvariant())"
}

# Names a baseline as a release manifest records it: its version and its release manifest's digest.
function Format-Baseline {
    param([string] $Version, [string] $Digest)

    if (-not $Version) { 'no release' }
    elseif ($Digest) { "$Version, whose release manifest is $Digest" }
    else { "$Version, which holds no release manifest" }
}

# The problem with the baseline a release manifest records, against the baseline its product version has now: nothing
# where they're the same release with the same release manifest, else what each is, since a release decided against a
# baseline that's no longer its own has to be decided again.
function Test-ReleaseBaseline {
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [object] $Manifest,
        [Parameter(Mandatory)] [string] $Directory
    )

    $recordedVersion = if ($null -ne $Manifest.baseline) { "$($Manifest.baseline.version)" } else { '' }
    $recordedDigest = if ($null -ne $Manifest.baseline) { "$($Manifest.baseline.manifest)" } else { '' }
    $current = Read-BaselineManifest -Repository $Repository -Version "$($Manifest.version)" -Directory $Directory

    if ($recordedVersion -cne "$($current.Version)" -or $recordedDigest -cne "$($current.Digest)") {
        $recorded = Format-Baseline -Version $recordedVersion -Digest $recordedDigest
        $now = Format-Baseline -Version "$($current.Version)" -Digest "$($current.Digest)"
        $decide = "so the candidate's gate runs again to decide against it"
        "$($Manifest.version)'s release manifest was decided against $recorded, where its baseline is now $now, $decide"
    }
}

# The baseline a release manifest records, as its version and its release manifest, read from its GitHub release and
# held to the digest the release manifest records for it. The version is empty and the release manifest nothing where
# it records none.
function Read-RecordedBaseline {
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [object] $Manifest,
        [Parameter(Mandatory)] [string] $Directory
    )

    if ($null -eq $Manifest.baseline) {
        return [pscustomobject]@{ Version = ''; Manifest = $null }
    }

    $version = "$($Manifest.baseline.version)"
    $recordedDigest = "$($Manifest.baseline.manifest)"
    $read = Read-ReleaseManifest -Repository $Repository -Version $version -Directory $Directory
    $digest = if ($read) { Get-ManifestDigest -Directory $Directory } else { '' }

    if ($digest -cne $recordedDigest) {
        $holds = if ($digest) { "holds the release manifest $digest" } else { 'holds no release manifest' }
        $records = if ($recordedDigest) { $recordedDigest } else { 'none' }
        throw "The GitHub release v$version $holds, where $($Manifest.version)'s release manifest records $records for its baseline."
    }

    [pscustomobject]@{ Version = $version; Manifest = $read }
}

# Writes a candidate's feed into an empty folder: the candidate's packages, each package its release manifest carries
# forward, taken from the GitHub release its version names and checked against the digests attached there, the release
# manifest, and last a SHA256SUMS naming each file's digest. Returns each package with the tag of the release it was
# taken from, empty for each of the candidate's own.
function New-CandidateFeed {
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Packages,
        [Parameter(Mandatory)] [string] $Path
    )

    # A cmdlet that fails stops the feed, rather than leaving it without the file the cmdlet was writing. A failed gh
    # call is reported in the command's own words, with gh's message.
    $ErrorActionPreference = 'Stop'
    $PSNativeCommandUseErrorActionPreference = $false
    # .NET reads a relative path from the process's directory, so each folder is resolved from PowerShell's location.
    $Packages = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Packages)
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $manifestPath = Join-Path $Packages 'release-manifest.json'

    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "$Packages holds no release-manifest.json beside the candidate's packages. The full gate writes it where each pack job runs actions/comparison-pass and packs through its module, and the job that gathers the packages runs actions/release-manifest."
    }

    $manifest = try { Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -NoEnumerate } catch { $null }
    $problems = @(Test-ReleaseManifest -Manifest $manifest -Repository $Repository -Version $Version)

    if ($problems.Count -gt 0) {
        throw "The release manifest in $Packages $($problems -join ', ')."
    }

    if ((Test-Path -LiteralPath $Path) -and @(Get-ChildItem -LiteralPath $Path -Force).Count -gt 0) {
        throw "$Path isn't empty, and a candidate's feed holds its own files alone."
    }

    $listed = [ordered]@{}

    foreach ($package in $manifest.packages.PSObject.Properties) {
        $listed[$package.Name] = "$($package.Value)"
    }

    # The candidate publishes each package it holds at the candidate's version. A package at an earlier version is
    # carried forward, so its rebuild, which has the published package's id and version with other bytes, never stands
    # in for it.
    $built = @(Get-PackageInventory -Directory $Packages)
    $problems = @(
        foreach ($group in $built | Group-Object -Property Id | Where-Object Count -GT 1) {
            "holds $($group.Name) in $($group.Count) files"
        }

        foreach ($package in $built) {
            if (-not $listed.Contains($package.Id)) {
                "holds $($package.Id) $($package.Version), which its release manifest doesn't list"
            }
            elseif ($package.Version -cne $listed[$package.Id]) {
                "holds $($package.Id) $($package.Version), where its release manifest lists $($listed[$package.Id])"
            }
            elseif ($package.Version -cne $Version) {
                "holds $($package.Id) $($package.Version), which the candidate carries forward from its own release"
            }
        }

        foreach ($id in $listed.Keys | Where-Object { $listed[$_] -ceq $Version -and -not ($built | Where-Object Id -EQ $_) }) {
            "lacks $id $Version, which the candidate publishes"
        }
    )

    if ($problems.Count -gt 0) {
        throw "$Packages $($problems -join '; ')."
    }

    $carried = @(foreach ($id in $listed.Keys | Where-Object { $listed[$_] -cne $Version }) {
            [pscustomobject]@{ Id = $id; Version = $listed[$id] }
        })
    # The outermost folder the command makes, which a feed that stops partway removes.
    $created = $null

    if (-not (Test-Path -LiteralPath $Path)) {
        $created = $Path

        while (($parent = Split-Path -Parent $created) -and -not (Test-Path -LiteralPath $parent)) {
            $created = $parent
        }
    }

    $null = New-Item -ItemType Directory -Force -Path $Path
    $releases = Join-Path $Path '.releases'
    $taken = [System.Collections.Generic.List[object]]::new()

    try {
        foreach ($group in $carried | Group-Object -Property Version) {
            $tag = "v$($group.Name)"
            $folder = Join-Path $releases $tag
            $null = New-Item -ItemType Directory -Force -Path $folder
            $downloaded = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            $download = {
                param([string] $Pattern, [string] $Into)

                $downloaded = Invoke-NativeCommand -Command gh -Arguments 'release', 'download', $tag, '--repo', $Repository, '--pattern', $Pattern, '--dir', $Into

                if ($downloaded.Code -ne 0) {
                    throw "Downloading $Pattern from the GitHub release $tag of $Repository failed with exit code $($downloaded.Code): $($downloaded.Text)"
                }
            }
            # A file an upload left unfinished holds nothing to read.
            $unfinished = @(Get-ReleaseAttachment -Release (Invoke-GitHubApi -Path "repos/$Repository/releases/tags/$tag" -AllowNotFound) -Unfinished)

            if ($unfinished -ccontains 'SHA256SUMS') {
                throw "The GitHub release $tag holds SHA256SUMS, which an upload left unfinished, so the candidate can't carry its packages forward from it."
            }

            & $download 'SHA256SUMS' $folder
            $digests = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)

            foreach ($line in [System.IO.File]::ReadAllLines((Join-Path $folder 'SHA256SUMS'))) {
                $match = [regex]::Match($line, '^([0-9a-f]{64})  (.+)$')

                if ($match.Success) {
                    $digests[$match.Groups[2].Value] = $match.Groups[1].Value
                }
            }

            foreach ($package in $group.Group) {
                # NuGet names a package's file by its id and version, and npm by its name without the @ and with - for
                # the /, then its version. A NuGet id can name another package's npm file, or a file that holds no
                # package, so the file kept is the one holding the package.
                $npmName = $package.Id.TrimStart('@') -replace '/', '-'
                $names = "$($package.Id).$($package.Version).nupkg", "$npmName-$($package.Version).tgz"
                [string[]] $files = @($digests.Keys | Where-Object { $names -contains $_ })
                [Array]::Sort($files, [StringComparer]::Ordinal)
                $of = "$($package.Id) $($package.Version)"

                if ($files.Count -eq 0) {
                    throw "The SHA256SUMS of the GitHub release $tag names no file of $of, which the candidate carries forward."
                }

                # Each file is downloaded once, into a folder of its own, and read on its own.
                $read = @(foreach ($name in $files) {
                        $own = Join-Path $folder $name

                        if (-not $downloaded.Contains($name)) {
                            if ($unfinished -ccontains $name) {
                                throw "The GitHub release $tag holds $name, which an upload left unfinished, so the candidate can't carry $of forward from it."
                            }

                            $null = New-Item -ItemType Directory -Force -Path $own
                            & $download $name $own

                            if ((Get-FileHash -LiteralPath (Join-Path $own $name) -Algorithm SHA256).Hash.ToLowerInvariant() -cne $digests[$name]) {
                                throw "$name, attached to the GitHub release $tag, doesn't match the digest its SHA256SUMS gives."
                            }

                            $null = $downloaded.Add($name)
                        }

                        try {
                            [pscustomobject]@{ Name = $name; Packages = @(Get-PackageInventory -Directory $own); Failure = '' }
                        }
                        catch {
                            [pscustomobject]@{ Name = $name; Packages = @(); Failure = $_.Exception.Message }
                        }
                    })
                $held = @($read | ForEach-Object Packages | Where-Object { $_.Id -eq $package.Id -and $_.Version -ceq $package.Version })

                if ($held.Count -ne 1) {
                    $holds = @($read | ForEach-Object Packages | ForEach-Object { "$($_.Id) $($_.Version)" })
                    $holds = if ($holds.Count -gt 0) { $holds -join ' and ' } else { 'no package' }
                    $verb = if ($files.Count -eq 1) { 'holds' } else { 'hold' }
                    $failures = @($read | Where-Object Failure | ForEach-Object { " $($_.Failure)" })
                    throw "$($files -join ' and '), attached to the GitHub release $tag, $verb $holds, not $of.$($failures -join '')"
                }

                $taken.Add([pscustomobject]@{ Id = $package.Id; Version = $package.Version; Release = $tag; File = $held[0].Path })
            }
        }

        $files = @(@($built | ForEach-Object Path) + @($taken | ForEach-Object File))
        $shared = $files | Group-Object -Property { Split-Path -Leaf $_ } | Where-Object Count -GT 1 | Select-Object -First 1

        if ($shared) {
            throw "Two packages share the file name $($shared.Name), which a feed's folder can't hold."
        }

        foreach ($file in $files) {
            Copy-Item -LiteralPath $file -Destination $Path
        }

        if (Test-Path -LiteralPath $releases) {
            Remove-Item -LiteralPath $releases -Recurse -Force
        }

        Copy-Item -LiteralPath $manifestPath -Destination $Path

        # A copy keeps its file's Hidden attribute, which would leave the file out of the feed's digests.
        foreach ($copy in Get-ChildItem -LiteralPath $Path -File -Force | Where-Object { $_.Attributes.HasFlag([System.IO.FileAttributes]::Hidden) }) {
            $copy.Attributes = $copy.Attributes -bxor [System.IO.FileAttributes]::Hidden
        }

        New-DigestFile -Directory $Path -Path (Join-Path $Path 'SHA256SUMS')
    }
    catch {
        # A feed that stopped partway is removed, so no folder of some of the candidate's packages stands in for it.
        $failure = $_

        try {
            if ($created) {
                Remove-Item -LiteralPath $created -Recurse -Force
            }
            else {
                Get-ChildItem -LiteralPath $Path -Force | Remove-Item -Recurse -Force
            }
        }
        catch {
            throw "$($failure.Exception.Message) Removing $Path, which stopped partway, failed too: $($_.Exception.Message)"
        }

        throw $failure
    }

    foreach ($package in $built) {
        [pscustomobject]@{ Id = $package.Id; Version = $package.Version; Release = '' }
    }

    foreach ($package in $taken) {
        [pscustomobject]@{ Id = $package.Id; Version = $package.Version; Release = $package.Release }
    }
}

Export-ModuleMember -Function Get-PackageInventory, Get-PublicationOrder, Test-DuplicatePush, Test-FeedVersion, Compare-DestinationPackage,
    Compare-DestinationSet, Test-PackagePlacement, Read-NpmDistTag, Test-NpmDistTagSupport,
    Get-NuGetServiceResource, Get-NuGetPublishResource,
    New-DigestFile, Test-DigestFile, Test-TipPackage, Get-ComparisonBuildSetting, Get-PackageFingerprint,
    Test-PackageFingerprint, Get-PackageDecision, Read-PackageDecision,
    Test-PackageDecision, Test-ReleaseManifest, Read-ReleaseManifest, Read-BaselineManifest, Test-ReleaseBaseline,
    Read-RecordedBaseline, New-CandidateFeed
