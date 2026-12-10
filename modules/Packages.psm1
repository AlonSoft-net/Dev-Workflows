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

# The problems with a daily build's packages: each that doesn't carry the daily version, which a daily build never
# publishes.
function Test-DailyPackage {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Version)

    $packages = @(Get-PackageInventory -Directory $Directory)

    if ($packages.Count -eq 0) {
        "$Directory holds no package"
    }

    foreach ($package in $packages) {
        if ($package.Version -cne $Version) {
            "$($package.Id) is $($package.Version), not the daily version $Version"
        }
    }
}

Export-ModuleMember -Function Get-PackageInventory, Get-PublicationOrder, Test-DuplicatePush, Test-FeedVersion,
    New-DigestFile, Test-DigestFile, Test-DailyPackage
