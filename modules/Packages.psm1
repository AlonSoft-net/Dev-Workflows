# A release's packages: their inventory, the order they're published in, their digests and the versions a feed holds.

Set-StrictMode -Version Latest

# The packages in a directory, each with its ecosystem, id, version and the ids it depends on, read from the package
# itself.
function Get-PackageInventory {
    param([Parameter(Mandatory)] [string] $Directory)

    foreach ($file in Get-ChildItem -LiteralPath $Directory -File -Recurse | Sort-Object -Property Name) {
        if ($file.Name -like '*.nupkg') {
            $archive = [System.IO.Compression.ZipFile]::OpenRead($file.FullName)

            try {
                $entry = $archive.Entries | Where-Object { $_.FullName -notmatch '/' -and $_.Name -like '*.nuspec' } | Select-Object -First 1
                $reader = [System.IO.StreamReader]::new($entry.Open())

                try {
                    $nuspec = [xml]$reader.ReadToEnd()
                }
                finally {
                    $reader.Dispose()
                }

                $metadata = $nuspec.package.metadata
                $dependencies = @($nuspec.SelectNodes("//*[local-name()='dependency']") | ForEach-Object { $_.GetAttribute('id') } | Sort-Object -Unique)
                [pscustomobject]@{ Ecosystem = 'NuGet'; Id = $metadata.id; Version = $metadata.version; Dependencies = $dependencies; Path = $file.FullName }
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
                throw "$($file.Name) doesn't hold package/package.json, so it isn't an npm package."
            }

            $dependencies = @(@(foreach ($field in 'dependencies', 'peerDependencies', 'optionalDependencies') {
                        if ($manifest.PSObject.Properties[$field]) {
                            $manifest.$field.PSObject.Properties.Name
                        }
                    }) | Sort-Object -Unique)
            [pscustomobject]@{ Ecosystem = 'npm'; Id = $manifest.name; Version = $manifest.version; Dependencies = $dependencies; Path = $file.FullName }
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

# Whether an ecosystem's public registry holds a version of a package.
function Test-FeedVersion {
    param(
        [Parameter(Mandatory)] [ValidateSet('NuGet', 'npm')] [string] $Ecosystem,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [string] $Version
    )

    $uri = if ($Ecosystem -eq 'NuGet') {
        "https://api.nuget.org/v3-flatcontainer/$($Id.ToLowerInvariant())/index.json"
    }
    else {
        "https://registry.npmjs.org/$($Id -replace '/', '%2F')"
    }

    try {
        $document = Invoke-RestMethod -Uri $uri -Headers @{ Accept = 'application/vnd.npm.install-v1+json, application/json' }
    }
    catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) {
            return $false
        }

        throw
    }

    if ($Ecosystem -eq 'NuGet') {
        @($document.versions) -contains $Version.ToLowerInvariant()
    }
    else {
        @($document.versions.PSObject.Properties.Name) -ccontains $Version
    }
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
# and a file it doesn't list.
function Test-DigestFile {
    param([Parameter(Mandatory)] [string] $Directory, [string] $Name = 'SHA256SUMS')

    $path = Join-Path $Directory $Name

    if (-not (Test-Path -LiteralPath $path)) {
        return "$Name is missing"
    }

    $listed = @{}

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

    foreach ($file in Get-ChildItem -LiteralPath $Directory -File | Where-Object { $_.Name -cne $Name }) {
        if (-not $listed.ContainsKey($file.Name)) {
            "$($file.Name) isn't in $Name"
        }
    }
}

# The problems with a tip build's packages: each that doesn't carry the tip version, which a tip build never publishes.
function Test-TipPackage {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Version)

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
$script:FingerprintAlgorithm = 1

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
        if ($Own -notcontains $item.Id) {
            continue
        }

        # A NuGet range, as [0.0.0-fingerprint] or [0.0.0-fingerprint, ), and an npm one, as ^0.0.0-fingerprint, name
        # the comparison version alone.
        $bounds = @("$($item.Range)" -split ',' | ForEach-Object { $_.Trim(' ', '[', ']', '(', ')', '^', '~', '=', '>', '<') } | Where-Object { $_ })

        if ($bounds.Count -eq 0 -or @($bounds | Where-Object { $_ -cne $script:ComparisonVersion }).Count -gt 0) {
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

# The fingerprint of each package in a directory, packed at the comparison version, 0.0.0-fingerprint: a SHA-256 over
# the package's entries, each as the SHA-256 of its bytes, an npm entry's execute permission and its path, sorted
# ordinally by path and headed by the algorithm's version, with the ids the package depends on. A package's manifest,
# its nuspec or its package.json, is read with its dependencies on the same project's packages reduced to their ids. A
# NuGet package's packaging parts, [Content_Types].xml, _rels/ and package/services/, and its signature, .signature.p7s,
# are left out, and so are symbol packages. A dependency on a package in the directory, or on one of the related ids
# another job packs, names the comparison version, and a nuspec's repository names its commit and its branch as
# fingerprint.
function Get-PackageFingerprint {
    param([Parameter(Mandatory)] [string] $Directory, [AllowEmptyCollection()] [string[]] $Related = @())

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

                        $repository = $nuspec.SelectSingleNode("//*[local-name()='metadata']/*[local-name()='repository']")

                        foreach ($attribute in 'commit', 'branch') {
                            if ($repository -and $repository.HasAttribute($attribute) -and $repository.GetAttribute($attribute) -cne $script:ComparisonRevision) {
                                throw "$($package.Id)'s repository names the $attribute $($repository.GetAttribute($attribute)), where a comparison build sets RepositoryCommit and RepositoryBranch to $script:ComparisonRevision."
                            }
                        }

                        $dependencies = @(foreach ($node in $nuspec.SelectNodes("//*[local-name()='dependency']")) {
                                [pscustomobject]@{ Id = $node.GetAttribute('id'); Range = $node.GetAttribute('version') }

                                if ($own -contains $node.GetAttribute('id')) {
                                    $node.RemoveAttribute('version')
                                }
                            })
                        $text = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes($nuspec.OuterXml))
                        Add-FingerprintEntry -Entries $entries -Id $package.Id -Path $path -Value (Get-StreamDigest -Stream $text)
                        continue
                    }

                    $stream = $entry.Open()

                    try {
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
        [pscustomobject]@{ Ecosystem = $package.Ecosystem; Id = $package.Id; Fingerprint = "sha256:$digest"; Dependencies = @($dependencies | ForEach-Object { $_.Id } | Sort-Object -Unique); Path = $package.Path }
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

Export-ModuleMember -Function Get-PackageInventory, Get-PublicationOrder, Test-DuplicatePush, Test-FeedVersion,
    New-DigestFile, Test-DigestFile, Test-TipPackage, Get-PackageFingerprint, Test-PackageFingerprint
