# The upgrade command: moving a consumer to a product release's packages, at the versions its release manifest lists.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'Versions.psm1')
Import-Module (Join-Path $PSScriptRoot 'Packages.psm1')
Import-Module (Join-Path $PSScriptRoot 'Checks.psm1')
Import-Module (Join-Path $PSScriptRoot 'Destinations.psm1')
Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'AffectedSet.psm1')

# The file at the top of a pre-test's package folder whose first line names the consumer that reads it, by which the
# cleanup keeps the newest folder of each consumer and tool while that consumer's working tree is there.
$script:ConsumerFile = '.consumer'

# The longest path Windows' build tools take where the machine's long-path policy is off: MAX_PATH, 260 characters with
# the terminating null. MSBuild's ResolveAssemblyReference fails a longer one with MSB3106.
$script:WindowsPathLimit = 259

# The folders a search of a consumer's files leaves out: build output, installed packages, git's and the sandbox.
$script:SkippedFolders = 'bin', 'obj', 'artifacts', 'node_modules', '.git', '.sandbox', '.vs'

# The MSBuild files that can reference a package or read a property, and the projects the command restores on their own
# where a solution doesn't restore them.
$script:MSBuildFiles = '*.props', '*.targets', '*.*proj', '*.projitems', '*.pubxml'
$script:ProjectFiles = '*.*proj'

# The items of an MSBuild file that reference a package or set its version.
$script:PackageItems = 'PackageVersion', 'PackageReference', 'GlobalPackageReference'

# An XML attribute's value, in the quote it's given in, as the groups quote and value.
$script:AttributeValue = '(?<quote>["''])(?<value>.*?)\k<quote>'

# npm's lock files, in the order npm reads them, and those of the package managers other than npm that install a
# package.json's dependencies.
$script:NpmLockFiles = 'npm-shrinkwrap.json', 'package-lock.json'
$script:OtherLockFiles = 'yarn.lock', 'pnpm-lock.yaml', 'bun.lock', 'bun.lockb'

# The properties the .NET SDK versions a project's own build and package by, which it reads where no file of the
# consumer's does.
$script:SdkVersionProperties = 'Version', 'VersionPrefix', 'VersionSuffix', 'PackageVersion', 'AssemblyVersion', 'FileVersion', 'InformationalVersion', 'ProductVersion'

# The package.json fields npm installs a dependency from, and those that make a package a direct dependency.
$script:InstalledFields = 'dependencies', 'devDependencies', 'optionalDependencies'
$script:DirectFields = 'dependencies', 'devDependencies', 'optionalDependencies', 'peerDependencies'

# The files under a folder whose names match a pattern, past the folders a search leaves out and past a link, which
# names a file or a folder that may be elsewhere or above it.
function Find-ConsumerFile {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Include)

    foreach ($item in Get-ChildItem -LiteralPath $Path -Force | Sort-Object -Property Name) {
        if ($item.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint)) {
            continue
        }

        if ($item.PSIsContainer) {
            if ($script:SkippedFolders -notcontains $item.Name) {
                Find-ConsumerFile -Path $item.FullName -Include $Include
            }
        }
        elseif (@($Include | Where-Object { $item.Name -like $_ }).Count -gt 0) {
            $item.FullName
        }
    }
}

# A consumer's file: its path, its text and the encoding it's written in, its byte order mark included.
function Read-ConsumerFile {
    param([Parameter(Mandatory)] [string] $Path)

    $reader = [System.IO.StreamReader]::new($Path, [System.Text.UTF8Encoding]::new($false), $true)

    try {
        $text = $reader.ReadToEnd()
        [pscustomobject]@{ Path = $Path; Text = $text; Encoding = $reader.CurrentEncoding }
    }
    finally {
        $reader.Dispose()
    }
}

# Writes a consumer's file's new text in the encoding it was read in.
function Write-ConsumerFile {
    param([Parameter(Mandatory)] [object] $File, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    [System.IO.File]::WriteAllText($File.Path, $Text, $File.Encoding)
}

# The text a file ends its lines with.
function Get-LineEnding {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
}

# A release manifest read from a file: one a release attached, or the versions a pack job decided.
function Read-ManifestFile {
    param([Parameter(Mandatory)] [string] $Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Path isn't a file."
    }

    $manifest = try { Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -NoEnumerate } catch { throw "$Path isn't JSON: $($_.Exception.Message)" }
    $object = [System.Management.Automation.PSCustomObject]

    if ($manifest -isnot $object -or -not $manifest.PSObject.Properties['packages'] -or $manifest.packages -isnot $object -or @($manifest.packages.PSObject.Properties).Count -eq 0) {
        throw "$Path lists no packages."
    }

    foreach ($package in $manifest.packages.PSObject.Properties) {
        if ($package.Value -isnot [string] -or -not $package.Value) {
            throw "$Path gives $($package.Name) the version $(ConvertTo-Json -InputObject $package.Value -Compress), where a package's version is text."
        }
    }

    $manifest
}

# A candidate feed's release manifest, checked against the digests beside it, against the release it's read for, and
# against the packages the feed holds, which are each package it lists, at its version, in one file.
function Read-FeedManifest {
    param([Parameter(Mandatory)] [string] $Feed, [Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Version)

    if (-not (Test-Path -LiteralPath (Join-Path $Feed 'SHA256SUMS') -PathType Leaf)) {
        throw "The feed $Feed holds no SHA256SUMS to check its packages and its release manifest by."
    }

    $problems = @(Test-DigestFile -Directory $Feed)

    if ($problems.Count -gt 0) {
        throw "The feed $Feed doesn't match its digests: $($problems -join '; ')."
    }

    $path = Join-Path $Feed 'release-manifest.json'

    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "The feed $Feed holds no release manifest."
    }

    $manifest = try { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -NoEnumerate } catch { $null }
    $problems = @(Test-ReleaseManifest -Manifest $manifest -Repository $Repository -Version $Version)

    if ($problems.Count -gt 0) {
        throw "The release manifest in the feed $Feed $($problems -join ', ')."
    }

    $listed = @{}

    foreach ($package in $manifest.packages.PSObject.Properties) {
        $listed[$package.Name] = "$($package.Value)"
    }

    $held = @(Get-PackageInventory -Directory $Feed)
    $problems = @(
        foreach ($group in $held | Group-Object -Property Id | Where-Object Count -GT 1) {
            "holds $($group.Name) in $($group.Count) files"
        }

        foreach ($package in $held) {
            if (-not $listed.ContainsKey($package.Id)) {
                "holds $($package.Id) $($package.Version), which its release manifest doesn't list"
            }
            elseif ($package.Version -cne $listed[$package.Id]) {
                "holds $($package.Id) $($package.Version), where its release manifest lists $($listed[$package.Id])"
            }
        }

        foreach ($id in $listed.Keys | Sort-Object) {
            if (@($held | Where-Object Id -EQ $id).Count -eq 0) {
                "lacks $id $($listed[$id]), which its release manifest lists"
            }
        }
    )

    if ($problems.Count -gt 0) {
        throw "The feed $Feed $($problems -join '; ')."
    }

    $manifest
}

# MSBuild's value of each property for a project, by name.
function Get-MSBuildProperty {
    param([Parameter(Mandatory)] [string] $Project, [Parameter(Mandatory)] [string[]] $Name)

    $read = Invoke-NativeCommand -Command dotnet -Arguments (@('msbuild', $Project, '-nodeReuse:false') + @($Name | ForEach-Object { "-getProperty:$_" }))

    if ($read.Code -ne 0) {
        throw "Reading $($Name -join ' and ') of $Project through MSBuild failed with exit code $($read.Code): $($read.Text)"
    }

    $output = $read.Output

    # MSBuild prints one property's value alone, and several as JSON.
    if ($Name.Count -eq 1) {
        return @{ $Name[0] = $(if ($output.Count -gt 0) { $output[-1].Trim() } else { '' }) }
    }

    $text = $output -join "`n"
    ($text.Substring($text.IndexOf('{')) | ConvertFrom-Json -AsHashtable)['Properties']
}

# MSBuild's evaluation of a project: the value of each property named, and the identity of each item of each type
# named.
function Get-MSBuildEvaluation {
    param([Parameter(Mandatory)] [string] $Project, [Parameter(Mandatory)] [string[]] $Property, [Parameter(Mandatory)] [string[]] $Item)

    $arguments = @($Property | ForEach-Object { "-getProperty:$_" }) + @($Item | ForEach-Object { "-getItem:$_" })
    $read = Invoke-NativeCommand -Command dotnet -Arguments (@('msbuild', $Project, '-nodeReuse:false') + $arguments)

    if ($read.Code -ne 0) {
        throw "Reading $(($Property + $Item) -join ' and ') of $Project through MSBuild failed with exit code $($read.Code): $($read.Text)"
    }

    $output = $read.Output

    # MSBuild prints properties and items together as JSON.
    $text = $output -join "`n"
    $evaluation = $text.Substring($text.IndexOf('{')) | ConvertFrom-Json -AsHashtable
    $items = @{}

    foreach ($name in $Item) {
        $items[$name] = @(if ($evaluation['Items'] -and $evaluation['Items'].Contains($name)) { $evaluation['Items'][$name] | ForEach-Object { $_['Identity'] } })
    }

    [pscustomobject]@{ Properties = $evaluation['Properties']; Items = $items }
}

# Sets the version of each reference an MSBuild file makes to one of the product's packages, a PackageVersion, a
# PackageReference or a GlobalPackageReference, by its Version or its VersionOverride, an attribute in either quote or
# an element within the reference, keeping the file's text otherwise, the attribute's quote included. Returns each
# version it set, with the properties the version it replaced read.
function Set-MSBuildPackageVersion {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $Versions)

    $file = Read-ConsumerFile -Path $Path
    $set = [System.Collections.Generic.List[object]]::new()
    $updated = [regex]::Replace($file.Text, "(?s)<($($script:PackageItems -join '|'))\b([^>]*?)(/>|>(.*?)(</\1\s*>))", {
            param($reference)

            $id = [regex]::Match($reference.Groups[2].Value, "\b(?:Include|Update)\s*=\s*$script:AttributeValue").Groups['value'].Value

            if (-not $id -or -not $Versions.ContainsKey($id)) {
                return $reference.Value
            }

            $setVersion = {
                param([string] $Current)

                if ($Current -cne $Versions[$id]) {
                    $read = @([regex]::Matches($Current, '\$\(\s*([^)\s]+)\s*\)') | ForEach-Object { $_.Groups[1].Value })
                    $set.Add([pscustomobject]@{ Id = $id; Version = $Versions[$id]; Properties = $read })
                }

                $Versions[$id]
            }
            $attributes = [regex]::Replace($reference.Groups[2].Value, "\b(Version|VersionOverride)(\s*=\s*)$script:AttributeValue", { param($attribute) $attribute.Groups[1].Value + $attribute.Groups[2].Value + $attribute.Groups['quote'].Value + (& $setVersion $attribute.Groups['value'].Value) + $attribute.Groups['quote'].Value })
            $end = if ($reference.Groups[4].Success) {
                $content = [regex]::Replace($reference.Groups[4].Value, '(<(Version|VersionOverride)\s*>)([^<]*)(</\2\s*>)', { param($element) $element.Groups[1].Value + (& $setVersion $element.Groups[3].Value) + $element.Groups[4].Value })
                ">$content$($reference.Groups[5].Value)"
            }
            else {
                $reference.Groups[3].Value
            }

            "<$($reference.Groups[1].Value)$attributes$end"
        })

    if ($updated -cne $file.Text) {
        Write-ConsumerFile -File $file -Text $updated
    }

    $set
}

# Whether an MSBuild file's text reads a property, whose name MSBuild takes in any case: by its value, or through a
# property function called on it.
function Test-MSBuildPropertyRead {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text, [Parameter(Mandatory)] [string] $Name)

    [regex]::IsMatch($Text, '\$\(\s*' + [regex]::Escape($Name) + '\s*[).]', 'IgnoreCase')
}

# Removes each definition of a property in a PropertyGroup of an MSBuild file, keeping the file's text otherwise.
# Returns whether it removed one.
function Remove-MSBuildProperty {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Name)

    $file = Read-ConsumerFile -Path $Path
    $definition = "(?im)^[ \t]*<$([regex]::Escape($Name))(\s[^>]*)?>[^<]*</$([regex]::Escape($Name))\s*>[ \t]*\r?\n?"
    $updated = [regex]::Replace($file.Text, '(?is)(<PropertyGroup\b[^>]*(?<!/)>)(.*?)(</PropertyGroup\s*>)', {
            param($group)

            $group.Groups[1].Value + [regex]::Replace($group.Groups[2].Value, $definition, '') + $group.Groups[3].Value
        })

    if ($updated -cne $file.Text) {
        Write-ConsumerFile -File $file -Text $updated
        return $true
    }

    $false
}

# Adds a group of lines of its own to an MSBuild file, before its </Project>, keeping the file's line endings.
function Add-MSBuildGroup {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Group,
        [Parameter(Mandatory)] [string[]] $Line
    )

    $file = Read-ConsumerFile -Path $Path
    $text = $file.Text
    $newline = Get-LineEnding -Text $text
    $close = $text.LastIndexOf('</Project>')

    if ($close -lt 0) {
        throw "$Path isn't an MSBuild file: it has no </Project>."
    }

    $lineStart = $text.LastIndexOf("`n", [Math]::Max($close - 1, 0)) + 1
    $block = "  <$Group>$newline" + (($Line | ForEach-Object { "    $_$newline" }) -join '') + "  </$Group>$newline"
    $updated = if ($text.Substring($lineStart, $close - $lineStart).Trim()) {
        $text.Substring(0, $close) + $newline + $block + $text.Substring($close)
    }
    else {
        $text.Substring(0, $lineStart) + $block + $text.Substring($lineStart)
    }

    Write-ConsumerFile -File $file -Text $updated
}

# The index just past a JSON value that starts at an index: a string, an object, an array or a literal.
function Get-JsonValueEnd {
    param([Parameter(Mandatory)] [string] $Text, [Parameter(Mandatory)] [int] $Start)

    $character = $Text[$Start]

    if ($character -eq '"') {
        $index = $Start + 1

        while ($Text[$index] -ne '"') {
            if ($Text[$index] -eq '\') { $index++ }
            $index++
        }

        return $index + 1
    }

    if ($character -eq '{' -or $character -eq '[') {
        $depth = 0
        $index = $Start

        do {
            $character = $Text[$index]

            if ($character -eq '"') {
                $index = Get-JsonValueEnd -Text $Text -Start $index
                continue
            }

            if ($character -eq '{' -or $character -eq '[') { $depth++ }
            elseif ($character -eq '}' -or $character -eq ']') { $depth-- }

            $index++
        } while ($depth -gt 0)

        return $index
    }

    $index = $Start

    while ($index -lt $Text.Length -and $Text[$index] -notmatch '[,}\]\s]') {
        $index++
    }

    $index
}

# Where a member's value stands in the JSON object whose { is at an index: the index it starts at and the one just past
# it. Nothing where the object has no member of that name.
function Find-JsonMember {
    param([Parameter(Mandatory)] [string] $Text, [Parameter(Mandatory)] [int] $Open, [Parameter(Mandatory)] [string] $Name)

    $index = $Open + 1

    while ($true) {
        while ([char]::IsWhiteSpace($Text[$index]) -or $Text[$index] -eq ',') { $index++ }

        if ($Text[$index] -eq '}') {
            return
        }

        $keyEnd = Get-JsonValueEnd -Text $Text -Start $index
        $key = $Text.Substring($index, $keyEnd - $index) | ConvertFrom-Json
        $index = $keyEnd

        while ([char]::IsWhiteSpace($Text[$index]) -or $Text[$index] -eq ':') { $index++ }

        $end = Get-JsonValueEnd -Text $Text -Start $index

        if ($key -ceq $Name) {
            return [pscustomobject]@{ Start = $index; End = $end }
        }

        $index = $end
    }
}

# Sets a member of the JSON object whose { is at an index to a value written as JSON, keeping the text otherwise: in
# place where the object has the member, and on a line of its own after its last member where it doesn't.
function Set-JsonMember {
    param(
        [Parameter(Mandatory)] [string] $Text,
        [Parameter(Mandatory)] [int] $Open,
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Value
    )

    $member = Find-JsonMember -Text $Text -Open $Open -Name $Name

    if ($member) {
        return $Text.Substring(0, $member.Start) + $Value + $Text.Substring($member.End)
    }

    $newline = Get-LineEnding -Text $Text
    $close = (Get-JsonValueEnd -Text $Text -Start $Open) - 1
    $last = $close - 1

    while ([char]::IsWhiteSpace($Text[$last])) { $last-- }

    # A member is indented one level past the line the object opens on, a level being the file's first indentation.
    $lineStart = $Text.LastIndexOf("`n", $Open) + 1
    $indent = [regex]::Match($Text.Substring($lineStart), '^[ \t]*').Value
    $level = [regex]::Match($Text, '\n([ \t]+)"').Groups[1].Value
    $entry = "$(ConvertTo-Json -InputObject $Name): $Value"

    if (-not $level) {
        $level = '  '
    }

    if ($last -eq $Open) {
        return $Text.Substring(0, $Open + 1) + $newline + $indent + $level + $entry + $newline + $indent + $Text.Substring($close)
    }

    $Text.Substring(0, $last + 1) + ',' + $newline + $indent + $level + $entry + $Text.Substring($last + 1)
}

# The packages an MSBuild file references or sets the version of, by id.
function Get-MSBuildReference {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    foreach ($match in [regex]::Matches($Text, "<(?:$($script:PackageItems -join '|'))\b[^>]*\b(?:Include|Update)\s*=\s*$script:AttributeValue")) {
        $match.Groups['value'].Value
    }
}

# The MSBuild SDKs an MSBuild file takes, by id: through its Project's Sdk, an Sdk element or an Import's Sdk, each of
# them given alone or with its version, in either quote.
function Get-MSBuildSdk {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $named = @(
        foreach ($match in [regex]::Matches($Text, "<(?:Project|Import)\b[^>]*?\bSdk\s*=\s*$script:AttributeValue")) {
            $match.Groups['value'].Value -split ';'
        }

        foreach ($match in [regex]::Matches($Text, "<Sdk\b[^>]*?\bName\s*=\s*$script:AttributeValue")) {
            $match.Groups['value'].Value
        }
    )

    foreach ($sdk in $named) {
        $id = ($sdk -split '/', 2)[0].Trim()

        if ($id) {
            $id
        }
    }
}

# The packages a NuGet lock file or assets file lists, by id: a lock file's in each of its frameworks, and an assets
# file's libraries. Fails naming the file where it can't be read as one.
function Get-RecordedPackage {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [ValidateSet('Lock', 'Assets')] [string] $Kind)

    try {
        $record = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable
        $listing = if ($Kind -ceq 'Lock') { 'dependencies' } else { 'libraries' }

        if ($record -isnot [System.Collections.IDictionary] -or $record[$listing] -isnot [System.Collections.IDictionary]) {
            throw "it holds no $listing object"
        }

        if ($Kind -ceq 'Assets') {
            return @($record['libraries'].Keys | ForEach-Object { ($_ -split '/', 2)[0] })
        }

        @(foreach ($framework in $record['dependencies'].GetEnumerator()) {
                if ($framework.Value -isnot [System.Collections.IDictionary]) {
                    throw "its dependencies for $($framework.Key) aren't an object"
                }

                $framework.Value.Keys
            })
    }
    catch {
        throw "$Path can't be read as a NuGet $(if ($Kind -ceq 'Lock') { 'lock' } else { 'assets' }) file: $($_.Exception.Message)"
    }
}

# The lock file NuGet reads for a project that names none: packages.<project name>.lock.json in its folder, with each
# space as an underscore, where that file exists, and otherwise packages.lock.json.
function Get-LockFilePath {
    param([Parameter(Mandatory)] [string] $Folder, [string] $Name)

    $named = if ($Name) { Join-Path $Folder "packages.$($Name.Replace(' ', '_')).lock.json" }

    if ($named -and (Test-Path -LiteralPath $named -PathType Leaf)) { $named } else { Join-Path $Folder 'packages.lock.json' }
}

# Whether a project resolves one of the product's packages, as its own text, its lock file or the assets file of its last
# restore beside it show, for a project whose restore graph MSBuild can't read.
function Test-ProductProject {
    param([Parameter(Mandatory)] [string] $Project, [Parameter(Mandatory)] [hashtable] $Versions)

    $folder = Split-Path -Parent $Project
    $lock = Get-LockFilePath -Folder $folder -Name ([System.IO.Path]::GetFileNameWithoutExtension($Project))
    $assets = Join-Path $folder 'obj' 'project.assets.json'
    $ids = @(
        Get-MSBuildReference -Text ([System.IO.File]::ReadAllText($Project))

        if (Test-Path -LiteralPath $lock -PathType Leaf) {
            Get-RecordedPackage -Path $lock -Kind Lock
        }

        if (Test-Path -LiteralPath $assets -PathType Leaf) {
            Get-RecordedPackage -Path $assets -Kind Assets
        }
    )

    @($ids | Where-Object { $Versions.ContainsKey($_) }).Count -gt 0
}

# The projects a solution file lists, .slnx or .sln, by their full paths: each it names that's a file, which leaves out
# a .sln's solution folders.
function Get-SolutionProject {
    param([Parameter(Mandatory)] [string] $Path)

    $text = [System.IO.File]::ReadAllText($Path)
    $listed = if ($Path.EndsWith('.slnx', [StringComparison]::OrdinalIgnoreCase)) {
        $document = try { [xml]$text } catch { throw "$Path isn't XML: $($_.Exception.Message)" }
        $document.SelectNodes('//Project[@Path]') | ForEach-Object { $_.GetAttribute('Path') }
    }
    else {
        [regex]::Matches($text, '(?m)^\s*Project\(\s*"[^"]*"\s*\)\s*=\s*"[^"]*"\s*,\s*"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
    }

    foreach ($item in $listed) {
        $project = [System.IO.Path]::GetFullPath(($item -replace '[\\/]', [System.IO.Path]::DirectorySeparatorChar), (Split-Path -Parent $Path))

        if (Test-Path -LiteralPath $project -PathType Leaf) {
            $project
        }
    }
}

# The lock file npm installs a folder through: its npm-shrinkwrap.json, which npm reads first, or its package-lock.json.
# Nothing where the folder keeps neither.
function Get-NpmLockFile {
    param([Parameter(Mandatory)] [string] $Folder)

    foreach ($name in $script:NpmLockFiles) {
        $path = Join-Path $Folder $name

        if (Test-Path -LiteralPath $path -PathType Leaf) {
            return $path
        }
    }
}

# The lock file a package.json installs through: the nearest at or above its folder within the consumer, as a workspace's
# member installs through its workspace's, as the npm lock file there, or as another package manager's where that one
# comes first. Neither where no folder up to the consumer's root keeps one.
function Find-NpmInstall {
    param([Parameter(Mandatory)] [string] $File, [Parameter(Mandatory)] [string] $Path)

    $folder = Split-Path -Parent $File

    while ($true) {
        $lock = Get-NpmLockFile -Folder $folder

        if ($lock) {
            return [pscustomobject]@{ Lock = $lock; Other = '' }
        }

        $other = @($script:OtherLockFiles | Where-Object { Test-Path -LiteralPath (Join-Path $folder $_) -PathType Leaf })

        if ($other.Count -gt 0) {
            return [pscustomobject]@{ Lock = ''; Other = (Join-Path $folder $other[0]) }
        }

        if (-not $folder.StartsWith($Path + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            return [pscustomobject]@{ Lock = ''; Other = '' }
        }

        $folder = Split-Path -Parent $folder
    }
}

# The packages a package.json makes direct dependencies, by name. With -Installed, those of the fields npm installs from
# alone, without its peer dependencies, which npm installs only as its configuration asks.
function Get-NpmDirectDependency {
    param([Parameter(Mandatory)] [string] $Path, [switch] $Installed)

    $manifest = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable

    foreach ($field in $(if ($Installed) { $script:InstalledFields } else { $script:DirectFields })) {
        if ($manifest.Contains($field) -and $manifest[$field] -is [System.Collections.IDictionary]) {
            $manifest[$field].Keys
        }
    }
}

# Sets each dependency a package.json installs on one of the product's packages to what it installs, in each field npm
# installs from, keeping the file's text otherwise. Returns each change.
function Set-NpmPackageVersion {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $Specs)

    $file = Read-ConsumerFile -Path $Path
    $text = $file.Text
    $manifest = $text | ConvertFrom-Json -AsHashtable
    $root = $text.IndexOf('{')

    foreach ($field in $script:InstalledFields) {
        if (-not $manifest.Contains($field) -or $manifest[$field] -isnot [System.Collections.IDictionary]) {
            continue
        }

        foreach ($name in @($manifest[$field].Keys)) {
            if (-not $Specs.ContainsKey($name) -or "$($manifest[$field][$name])" -ceq $Specs[$name]) {
                continue
            }

            $object = Find-JsonMember -Text $text -Open $root -Name $field
            $text = Set-JsonMember -Text $text -Open $object.Start -Name $name -Value (ConvertTo-Json -InputObject $Specs[$name])
            [pscustomobject]@{ File = $Path; Change = "sets $name to $($Specs[$name])" }
        }
    }

    if ($text -cne $file.Text) {
        Write-ConsumerFile -File $file -Text $text
    }
}

# Pins packages through a package.json's overrides, keeping its text otherwise. Returns each change.
function Add-NpmOverride {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $Specs, [Parameter(Mandatory)] [string[]] $Id)

    $file = Read-ConsumerFile -Path $Path
    $text = $file.Text
    $root = $text.IndexOf('{')

    foreach ($item in $Id) {
        $overrides = Find-JsonMember -Text $text -Open $root -Name 'overrides'

        if (-not $overrides) {
            $text = Set-JsonMember -Text $text -Open $root -Name 'overrides' -Value '{}'
            $overrides = Find-JsonMember -Text $text -Open $root -Name 'overrides'
        }

        if ($text[$overrides.Start] -ne '{') {
            throw "$Path gives overrides as something other than an object."
        }

        $text = Set-JsonMember -Text $text -Open $overrides.Start -Name $item -Value (ConvertTo-Json -InputObject $Specs[$item])
        [pscustomobject]@{ File = $Path; Change = "pins $item at $($Specs[$item])" }
    }

    Write-ConsumerFile -File $file -Text $text
}

# The restore graph NuGet builds for a solution or a project, as MSBuild evaluates it for a restore: each project the
# restore reaches, the solution's projects whatever their kind and each project they reference, with what the restore
# takes for it. Its assets file is where the restore writes it, for a project that restores through PackageReference
# alone, and its references are the packages it references in any of its frameworks, from any file it imports.
function Get-RestoreGraph {
    param([Parameter(Mandatory)] [string] $Target, [Parameter(Mandatory)] [string] $Folder)

    $null = New-Item -ItemType Directory -Force -Path $Folder
    $file = Join-Path $Folder "restore-graph-$([guid]::NewGuid().ToString('N')).json"

    try {
        Invoke-UpgradeStep -Name "Reading the restore graph of $Target" -Command 'dotnet' -Argument @('msbuild', $Target, '-t:GenerateRestoreGraphFile', "-p:RestoreGraphOutputPath=$file", '-nodeReuse:false', '-nologo', '-verbosity:quiet')
        $graph = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
    }
    finally {
        if (Test-Path -LiteralPath $file) {
            Remove-Item -LiteralPath $file -Force
        }
    }

    foreach ($entry in @(if ($graph.Contains('projects')) { $graph['projects'].Values })) {
        $restore = $entry['restore']
        $project = [System.IO.Path]::GetFullPath("$($restore['projectPath'])")
        $style = "$($restore['projectStyle'])"
        $lockPath = if ($restore.Contains('restoreLockProperties')) { "$($restore['restoreLockProperties']['nuGetLockFilePath'])" } else { '' }

        [pscustomobject]@{
            Project     = $project
            Assets      = if ($style -ceq 'PackageReference' -and "$($restore['outputPath'])") { Join-Path "$($restore['outputPath'])" 'project.assets.json' } else { '' }
            Lock        = if ($lockPath) { [System.IO.Path]::GetFullPath($lockPath, (Split-Path -Parent $project)) } else { Get-LockFilePath -Folder (Split-Path -Parent $project) -Name "$($restore['projectName'])" }
            ConfigFiles = @(if ($restore.Contains('configFilePaths')) { $restore['configFilePaths'] })
            Sources     = @(if ($restore.Contains('sources')) { $restore['sources'].Keys })
            References  = @(@(if ($entry.Contains('frameworks')) { $entry['frameworks'].Values | Where-Object { $_.Contains('dependencies') } | ForEach-Object { $_['dependencies'].Keys } }) | Sort-Object -Unique)
        }
    }
}

# Whether a restore graph resolves one of the product's packages: one a project references, or one the lock file or the
# assets file of a project's last restore lists, such as one it reaches through another.
function Test-ProductGraph {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Graph, [Parameter(Mandatory)] [hashtable] $Versions)

    @($Graph | ForEach-Object { Get-ProductPackage -Entry $_ -Versions $Versions }).Count -gt 0
}

# The product's packages a project of a restore graph resolves, by id: those it references, and those its lock file or
# its last restore's assets file lists.
function Get-ProductPackage {
    param([Parameter(Mandatory)] [object] $Entry, [Parameter(Mandatory)] [hashtable] $Versions)

    $ids = @(
        $Entry.References

        if (Test-Path -LiteralPath $Entry.Lock -PathType Leaf) {
            Get-RecordedPackage -Path $Entry.Lock -Kind Lock
        }

        if ($Entry.Assets -and (Test-Path -LiteralPath $Entry.Assets -PathType Leaf)) {
            Get-RecordedPackage -Path $Entry.Assets -Kind Assets
        }
    )

    $ids | Where-Object { $Versions.ContainsKey($_) } | Sort-Object -Unique
}

# Each version of the product's packages a consumer resolves, with the project or npm folder that resolves it, the file
# it's read from and whether that project or folder depends on it directly, in any of its frameworks. A project's are
# read from the assets file its restore wrote, where the restore graph names it, and a folder's from its npm lock file.
# A package the project or folder depends on directly, or one its last restore logged an error for, that it resolved
# no version of comes with an empty version. A project that restores through PackageReference and has no assets file
# fails, since its packages can't be read; one that restores otherwise, such as one that keeps packages.config,
# resolves none.
function Get-ResolvedPackage {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Graph,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $NpmFolder,
        [Parameter(Mandatory)] [hashtable] $Versions
    )

    foreach ($entry in $Graph | Where-Object Assets) {
        if (-not (Test-Path -LiteralPath $entry.Assets -PathType Leaf)) {
            throw "After restoring, $($entry.Project) has no assets file at $($entry.Assets), where its restore graph names it."
        }

        $assets = Get-Content -LiteralPath $entry.Assets -Raw | ConvertFrom-Json -AsHashtable
        $direct = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

        foreach ($framework in $assets['project']['frameworks'].Values) {
            if ($framework.Contains('dependencies')) {
                foreach ($name in $framework['dependencies'].Keys) { $null = $direct.Add($name) }
            }
        }

        $listed = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

        foreach ($library in $assets['libraries'].GetEnumerator()) {
            $id, $version = $library.Key -split '/', 2
            $null = $listed.Add($id)

            if ($library.Value['type'] -ceq 'package' -and $Versions.ContainsKey($id)) {
                [pscustomobject]@{ Ecosystem = 'NuGet'; Project = $entry.Project; File = $entry.Assets; Id = $id; Version = $version; Direct = $direct.Contains($id) }
            }
        }

        $failed = @(if ($assets.Contains('logs')) { $assets['logs'] | Where-Object { $_['level'] -ceq 'Error' -and $_['libraryId'] } | ForEach-Object { "$($_['libraryId'])" } })

        foreach ($id in @(@($direct) + $failed) | Where-Object { $Versions.ContainsKey($_) -and -not $listed.Contains($_) } | Sort-Object -Unique) {
            [pscustomobject]@{ Ecosystem = 'NuGet'; Project = $entry.Project; File = $entry.Assets; Id = $id; Version = ''; Direct = $direct.Contains($id) }
        }
    }

    foreach ($folder in $NpmFolder) {
        $lock = Get-NpmLockFile -Folder $folder
        $direct = @(Get-NpmDirectDependency -Path (Join-Path $folder 'package.json'))
        # A lock file names its own folder's package by the empty key, which only a hashtable holds.
        $installed = Get-Content -LiteralPath $lock -Raw | ConvertFrom-Json -AsHashtable

        if ($installed.Contains('packages')) {
            $listed = [System.Collections.Generic.List[string]]::new()

            foreach ($package in $installed['packages'].GetEnumerator()) {
                $id = $package.Key -replace '^.*node_modules/', ''

                if ($package.Key -and $package.Value.Contains('version')) {
                    $listed.Add($id)

                    if ($Versions.ContainsKey($id)) {
                        [pscustomobject]@{ Ecosystem = 'npm'; Project = $folder; File = $lock; Id = $id; Version = "$($package.Value['version'])"; Direct = $direct -ccontains $id }
                    }
                }
            }

            $installedDependencies = @(Get-NpmDirectDependency -Path (Join-Path $folder 'package.json') -Installed)

            foreach ($id in $installedDependencies | Where-Object { $Versions.ContainsKey($_) -and $listed -cnotcontains $_ } | Sort-Object -Unique) {
                [pscustomobject]@{ Ecosystem = 'npm'; Project = $folder; File = $lock; Id = $id; Version = ''; Direct = $true }
            }
        }
    }
}

# The lowest version a NuGet version range takes, where the range takes that version itself, as 1.0.0, [1.0.0, ) and
# [1.0.0] do. Nothing for a range whose lower bound is exclusive or absent, or that isn't a Semantic Versioning version.
function Get-VersionRangeFloor {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Range)

    $match = [regex]::Match($Range, '^\s*(?:\[\s*([^,\]\s]+)\s*(?:,[^\]\)]*)?[\]\)]|([^\[\(\]\),\s]+))\s*$')
    $floor = if ($match.Groups[1].Success) { $match.Groups[1].Value } else { $match.Groups[2].Value }

    if ($match.Success -and (ConvertTo-SemanticVersion -Version $floor)) {
        $floor
    }
}

# Each package of the product a project resolved by an approximate match, where no source holds the version a dependency
# asks for and NuGet resolved a later one: as the project's assets file logs it, for a project without a lock file, or
# where a target resolves the package above the highest version any of its libraries asks for at least.
function Get-ApproximatePackage {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Graph,
        [Parameter(Mandatory)] [hashtable] $Versions
    )

    foreach ($entry in $Graph | Where-Object Assets) {
        $assets = Get-Content -LiteralPath $entry.Assets -Raw | ConvertFrom-Json -AsHashtable

        foreach ($log in @(if ($assets.Contains('logs')) { $assets['logs'] })) {
            if ("$($log['code'])" -ceq 'NU1603' -and $Versions.ContainsKey("$($log['libraryId'])")) {
                [pscustomobject]@{ Project = $entry.Project; Id = "$($log['libraryId'])" }
            }
        }

        # NuGet logs NU1603 only for a project that keeps no lock file.
        foreach ($target in @(if ($assets.Contains('targets')) { $assets['targets'].Values })) {
            $floors = @{}

            foreach ($library in $target.Values | Where-Object { $_.Contains('dependencies') }) {
                foreach ($dependency in $library['dependencies'].GetEnumerator() | Where-Object { $Versions.ContainsKey($_.Key) }) {
                    $floor = Get-VersionRangeFloor -Range "$($dependency.Value)"

                    if ($floor -and (-not $floors.ContainsKey($dependency.Key) -or (Compare-Version -Left $floor -Right $floors[$dependency.Key]) -gt 0)) {
                        $floors[$dependency.Key] = $floor
                    }
                }
            }

            foreach ($library in $target.GetEnumerator() | Where-Object { "$($_.Value['type'])" -ceq 'package' }) {
                $id, $version = $library.Key -split '/', 2

                if ($floors.ContainsKey($id) -and (ConvertTo-SemanticVersion -Version $version) -and (Compare-Version -Left $version -Right $floors[$id]) -gt 0) {
                    [pscustomobject]@{ Project = $entry.Project; Id = $id }
                }
            }
        }
    }
}

# Writes the NuGet configuration a pre-test restores with: the configuration a restore reads from its files, closest
# first, merged as NuGet merges them, without the API keys a restore never reads, and the candidate's feed, to which each
# package the feed holds is mapped by its exact id, and only the feed. A consumer without a mapping keeps every other
# package on each source the restore takes, one its configuration gives or one MSBuild adds. The file holds the sources
# the restore reads, the enabled sources its mapping names and the sources NuGet Audit reads, with their credentials and
# client certificates, so it's created its owner's alone: on Windows by an access list that holds the owner alone, and
# elsewhere by its mode. Its global packages folder is the pre-test's own, so whatever restores with it keeps the
# candidate out of the machine's shared cache.
function New-PreTestNuGetConfig {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $ConfigFile,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Source,
        [Parameter(Mandatory)] [string] $Feed,
        [Parameter(Mandatory)] [string[]] $Id,
        [Parameter(Mandatory)] [string] $PackagesFolder,
        [Parameter(Mandatory)] [string] $Target
    )

    $document = [xml]::new()
    $document.LoadXml('<configuration />')
    $configuration = $document.DocumentElement
    $taken = @{}
    $cleared = @{}

    # The files come closest first: an item a closer file gives wins, and a file's <clear /> ends a section's reading.
    foreach ($path in $ConfigFile | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) }) {
        $file = [xml]::new()
        $file.Load($path)
        $folder = Split-Path -Parent $path

        foreach ($section in @($file.DocumentElement.ChildNodes | Where-Object NodeType -EQ 'Element')) {
            $name = $section.LocalName

            if ($cleared[$name] -or $name -ceq 'apikeys') {
                continue
            }

            $items = @($section.ChildNodes | Where-Object NodeType -EQ 'Element')
            $clear = -1

            for ($index = 0; $index -lt $items.Count; $index++) {
                if ($items[$index].LocalName -ceq 'clear') { $clear = $index }
            }

            $merged = $configuration.SelectSingleNode($name)

            if (-not $merged) {
                $merged = $configuration.AppendChild($document.CreateElement($name))
                $taken[$name] = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            }

            # An item is named by its key, a client certificate by its source, each without case, a credential by its
            # element and a disabled source by its key, each by exact case, as NuGet tells them apart.
            foreach ($item in $items | Select-Object -Skip ($clear + 1)) {
                $identity = if ($name -ceq 'packageSourceCredentials') { $item.LocalName } elseif ($name -ceq 'disabledPackageSources') { "$($item.LocalName)|$($item.GetAttribute('key'))" } else { "$($item.LocalName)|$($item.GetAttribute('key'))|$($item.GetAttribute('name'))|$($item.GetAttribute('packageSource'))".ToLowerInvariant() }

                if (-not $taken[$name].Add($identity)) {
                    continue
                }

                $copy = $document.ImportNode($item, $true)
                # A client certificate's file is given by its path, and every other location by its value.
                $attribute = if ($name -ceq 'clientCertificates') { 'path' } else { 'value' }
                $location = $copy.GetAttribute($attribute)
                $isPath = $name -in 'packageSources', 'auditSources', 'fallbackPackageFolders' -or ($name -ceq 'clientCertificates' -and $copy.LocalName -ceq 'fileCert') -or ($name -ceq 'config' -and $copy.GetAttribute('key') -in 'globalPackagesFolder', 'repositoryPath')
                $expanded = [Environment]::ExpandEnvironmentVariables($location)

                # NuGet reads a relative path from the folder of the file that gives it, so each is written in full.
                if ($isPath -and $location -and -not [System.IO.Path]::IsPathRooted($expanded) -and $expanded -notmatch '^[A-Za-z][A-Za-z0-9+.-]*://') {
                    $copy.SetAttribute($attribute, [System.IO.Path]::GetFullPath((Join-Path $folder $expanded)))
                }

                $null = $merged.AppendChild($copy)
            }

            if ($clear -ge 0) {
                $cleared[$name] = $true
            }
        }
    }

    $sources = $configuration.SelectSingleNode('packageSources')

    if (-not $sources) {
        $sources = $configuration.AppendChild($document.CreateElement('packageSources'))
    }

    # The file is read alone, so a disabled package source or audit source stays out, with the line disabling it, since
    # its location can carry a token. NuGet disables the source each line names by the exact case of its key, whatever
    # the line's value.
    $disabled = @($configuration.SelectNodes('disabledPackageSources/add') | ForEach-Object { $_.GetAttribute('key') })

    foreach ($item in @($configuration.SelectNodes('packageSources/add | auditSources/add') | Where-Object { $disabled -ccontains $_.GetAttribute('key') })) {
        $null = $item.ParentNode.RemoveChild($item)
    }

    foreach ($section in @($configuration.SelectNodes('disabledPackageSources'))) {
        $null = $configuration.RemoveChild($section)
    }

    $enabledKeys = @($sources.SelectNodes('add') | ForEach-Object { $_.GetAttribute('key') })
    $mapping = $configuration.SelectSingleNode('packageSourceMapping')

    if (-not $mapping -or -not $mapping.SelectSingleNode('packageSource')) {
        # Mapping one source turns mapping on, so each source the consumer enables serves every package, as it did.
        if (-not $mapping) {
            $mapping = $configuration.AppendChild($document.CreateElement('packageSourceMapping'))
        }

        $given = @($sources.SelectNodes('add') | ForEach-Object { $_.GetAttribute('value').TrimEnd('/', '\') })
        # NuGet names a source MSBuild adds, such as through RestoreAdditionalProjectSources, by its location.
        $added = @($Source | Where-Object { $given -notcontains $_.TrimEnd('/', '\') })

        foreach ($key in $enabledKeys + $added) {
            $element = $mapping.AppendChild($document.CreateElement('packageSource'))
            $element.SetAttribute('key', $key)
            $pattern = $element.AppendChild($document.CreateElement('package'))
            $pattern.SetAttribute('pattern', '*')
        }
    }

    # An exact id mapped to another source too would let that source serve the package.
    foreach ($pattern in @($mapping.SelectNodes('packageSource/package') | Where-Object { $Id -contains $_.GetAttribute('pattern') })) {
        $mapped = $pattern.ParentNode
        $null = $mapped.RemoveChild($pattern)

        if (-not $mapped.SelectSingleNode('package')) {
            $null = $mapping.RemoveChild($mapped)
        }
    }

    # The restore reads the enabled sources the mapping names, matched without case, and NuGet Audit, on unless a project
    # turns it off, reads the enabled audit sources, or every enabled package source where the configuration enables
    # none. Any other package source stays out, since its location can carry a token. The credentials and the client
    # certificates kept are those of the package sources kept and of the audit sources, matched by the exact case of
    # their key: a credential by its element's name, decoded, and a certificate by its source.
    $auditKeys = @($configuration.SelectNodes('auditSources/add') | ForEach-Object { $_.GetAttribute('key') })
    $mappedKeys = @($mapping.SelectNodes('packageSource') | ForEach-Object { $_.GetAttribute('key') })
    $kept = @($enabledKeys | Where-Object { $auditKeys.Count -eq 0 -or $mappedKeys -contains $_ })

    foreach ($item in @($sources.SelectNodes('add') | Where-Object { $kept -cnotcontains $_.GetAttribute('key') })) {
        $null = $sources.RemoveChild($item)
    }

    $authorized = @($kept) + @($auditKeys)

    foreach ($section in @($configuration.SelectNodes('packageSourceCredentials | clientCertificates'))) {
        foreach ($item in @($section.ChildNodes | Where-Object NodeType -EQ 'Element')) {
            $sourceKey = if ($section.LocalName -ceq 'clientCertificates') { $item.GetAttribute('packageSource') } else { [System.Xml.XmlConvert]::DecodeName($item.LocalName) }

            if ($authorized -cnotcontains $sourceKey) {
                $null = $section.RemoveChild($item)
            }
        }
    }

    $candidate = $document.CreateElement('add')
    $candidate.SetAttribute('key', 'dev-workflows-candidate')
    $candidate.SetAttribute('value', $Feed)
    $null = $sources.AppendChild($candidate)
    $element = $mapping.AppendChild($document.CreateElement('packageSource'))
    $element.SetAttribute('key', 'dev-workflows-candidate')

    foreach ($item in $Id | Sort-Object) {
        $pattern = $element.AppendChild($document.CreateElement('package'))
        $pattern.SetAttribute('pattern', $item)
    }

    $settings = $configuration.SelectSingleNode('config')

    if (-not $settings) {
        $settings = $configuration.AppendChild($document.CreateElement('config'))
    }

    foreach ($item in @($settings.SelectNodes('add') | Where-Object { $_.GetAttribute('key') -ieq 'globalPackagesFolder' })) {
        $null = $settings.RemoveChild($item)
    }

    $packages = $settings.AppendChild($document.CreateElement('add'))
    $packages.SetAttribute('key', 'globalPackagesFolder')
    $packages.SetAttribute('value', $PackagesFolder)
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Target)
    $stream = New-CredentialFile -Path $Target

    try {
        $document.Save($stream)
    }
    finally {
        $stream.Dispose()
    }
}

# Runs a native command through the shared runner, whatever the caller's preferences and console, and throws where it
# fails with the step's name, its exit code and what it wrote.
function Invoke-UpgradeStep {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Command, [string[]] $Argument = @())

    $run = Invoke-NativeCommand -Command $Command -Arguments $Argument

    if ($run.Code -ne 0) {
        throw "$Name failed with exit code $($run.Code): $($run.Text)"
    }
}

# The NuGet configuration files that apply in a folder, closest first, as dotnet nuget config paths lists them under the
# SDK the folder's global.json selects, read as UTF-8 whatever the console's code page. Its other lines, such as the
# .NET CLI's first-run notice, are passed over.
function Get-NuGetConfigFile {
    param([Parameter(Mandatory)] [string] $Path)

    # dotnet takes the SDK from the global.json above its working directory, whatever folder it's given.
    Push-Location -LiteralPath $Path

    try {
        $listed = Invoke-NativeCommand -Command 'dotnet' -Arguments 'nuget', 'config', 'paths', '--working-directory', $Path
    }
    finally {
        Pop-Location
    }

    if ($listed.Code -ne 0) {
        throw "Listing the NuGet configuration files of $Path failed with exit code $($listed.Code): $($listed.Text)"
    }

    foreach ($line in $listed.Output | ForEach-Object { $_.Trim() } | Where-Object { $_ -and [System.IO.Path]::IsPathFullyQualified($_) }) {
        if (-not (Test-Path -LiteralPath $line -PathType Leaf)) {
            throw "dotnet nuget config paths names $line as a NuGet configuration file of $Path, and it isn't a file."
        }

        $line
    }
}

# The working tree whose .sandbox holds a consumer's pre-test package folders: the main working tree of the repository
# the consumer is in, as git lists it first, so a snapshot worktree's own depth stays out of their paths. The consumer's
# own folder where it's in no working tree, or its repository is bare.
function Get-PreTestHome {
    param([Parameter(Mandatory)] [string] $Path)

    # git names a folder outside any working tree in its own words, which it writes in English where LC_ALL is C.
    $language = $env:LC_ALL
    $env:LC_ALL = 'C'

    try {
        $listed = Invoke-GitCommand -Path $Path -Arguments 'worktree', 'list', '--porcelain'
    }
    finally {
        $env:LC_ALL = $language
    }

    if ($listed.Code -ne 0) {
        if ($listed.Text -match '(?m)^fatal: not a git repository') {
            return $Path
        }

        throw "git couldn't list the worktrees of the repository $Path is in: $($listed.Text)"
    }

    $main = ($listed.Text -split "`n`n")[0]

    if ($main -cmatch '(?m)^bare$') {
        return $Path
    }

    if ($main -notmatch '(?m)^worktree (?<path>.+)$') {
        throw "git listed no main working tree for the repository $Path is in: $($listed.Text)"
    }

    [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Matches['path']))
}

# A consumer's package folder for a pre-test of a candidate's feed: <home>/.sandbox/packages/<key>, in the working tree
# Get-PreTestHome gives. The key is the first 16 hexadecimal digits of a SHA-256 over the consumer's full path, the
# SHA-256 of the feed's SHA256SUMS, or the digest given for a feed with none, and, for a tool, its id, so each
# consumer, each worktree of one and each build of a candidate at one version takes a folder of its own.
function Get-PreTestPackageFolder {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Feed, [string] $Id = '', [string] $FeedDigest = '')

    $sums = if ($FeedDigest) { $FeedDigest } else { (Get-FileHash -LiteralPath (Join-Path $Feed 'SHA256SUMS') -Algorithm SHA256).Hash }
    $identity = (@($Path, $sums) + @(if ($Id) { $Id.ToLowerInvariant() })) -join "`n"
    $key = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($identity))).Substring(0, 16).ToLowerInvariant()
    Join-Path (Get-PreTestHome -Path $Path) '.sandbox' 'packages' $key
}

# Makes a pre-test's package folder, with its consumer named on the first line of the file at its top and, for a tool's
# folder, the tool's id on the second.
function Initialize-PreTestPackageFolder {
    param([Parameter(Mandatory)] [string] $Folder, [Parameter(Mandatory)] [string] $Path, [string] $Id = '')

    $null = New-Item -ItemType Directory -Force -Path $Folder
    [System.IO.File]::WriteAllText((Join-Path $Folder $script:ConsumerFile), "$Path`n$(if ($Id) { "$($Id.ToLowerInvariant())`n" })")
}

# Each file under a pre-test's package folder whose path passes the limit Windows' build tools apply, on Windows alone and
# whatever the machine's long-path policy: the package it's of, by the id and version the folders it's in name, as NuGet
# lays a package folder out, its path, its length and the limit. Past the limit, MSBuild fails a package's assembly with
# MSB3106, and its Exists condition skips a package's import without an error.
function Find-LongPreTestPath {
    param([Parameter(Mandatory)] [string] $Folder)

    if (-not $IsWindows -or -not [System.IO.Directory]::Exists($Folder)) {
        return
    }

    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
    $options.IgnoreInaccessible = $false
    $options.RecurseSubdirectories = $true

    foreach ($file in [System.IO.Directory]::EnumerateFiles($Folder, '*', $options) | Sort-Object) {
        $relative = [System.IO.Path]::GetRelativePath($Folder, $file)

        if ($file.Length -le $script:WindowsPathLimit) {
            continue
        }

        $parts = $relative.Split([System.IO.Path]::DirectorySeparatorChar)
        $named = if ($parts.Count -ge 3) { "$($parts[0]) $($parts[1])" } else { 'the package folder' }

        "$named holds $file, of $($file.Length) characters, where Windows' limit is $($script:WindowsPathLimit)"
    }
}

# The release manifest a consumer moves to or is checked against: one a file holds, one a candidate's feed holds, checked
# against the digests beside it and against the packages the feed holds, or else the product's GitHub release's, checked
# against the digests attached there.
function Read-ProductManifest {
    param([string] $Repository, [string] $Version, [string] $Feed, [string] $Manifest, [Parameter(Mandatory)] [string] $Work)

    if ($Manifest) {
        return Read-ManifestFile -Path $Manifest
    }

    if ($Feed) {
        return Read-FeedManifest -Feed $Feed -Repository $Repository -Version $Version
    }

    $read = Read-ReleaseManifest -Repository $Repository -Version $Version -Directory (Join-Path $Work $Version)

    if (-not $read) {
        throw "The GitHub release v$Version of $Repository holds no release manifest."
    }

    $read
}

# The solution a consumer restores: the one given, or else the one solution at its root, if any. Fails where its root
# holds more than one.
function Get-ConsumerSolution {
    param([Parameter(Mandatory)] [string] $Path, [string] $Solution)

    $solutions = @(if ($Solution) { $Solution } else { Get-ChildItem -LiteralPath $Path -File | Where-Object { $_.Extension -in '.sln', '.slnx' } | ForEach-Object FullName })

    if ($solutions.Count -gt 1) {
        throw "$Path holds more than one solution: $(($solutions | ForEach-Object { Split-Path -Leaf $_ }) -join ', '). Name the one to restore with -Solution."
    }

    $solutions
}

# Each lock file of a package manager other than npm, or of the names Include gives, that names one of the product's
# packages, with the packages it names. A name within a scope, such as @other/charts, isn't the unscoped one it ends in.
function Find-OtherInstall {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $Versions, [string[]] $Include = $script:OtherLockFiles)

    foreach ($lock in Find-ConsumerFile -Path $Path -Include $Include) {
        $text = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($lock))
        $named = @($Versions.Keys | Sort-Object | Where-Object { [regex]::IsMatch($text, '(?<![\w.-]|@[\w.~-]+/)' + [regex]::Escape($_) + '(?=[@"'':\s/])') })

        if ($named.Count -gt 0) {
            [pscustomobject]@{ Lock = $lock; Named = $named }
        }
    }
}

# Each use of the product's packages in a consumer that no restore graph or npm lock file records, by its kind and the
# packages it names, as each is found: of NuGet, a packages.config that lists one and an MSBuild SDK a global.json or
# an MSBuild file takes; of npm, a package.json that depends on one another package manager's lock file installs, with
# that lock file. Fails on a packages.config that isn't XML or a global.json that isn't JSON.
function Get-UnreadPackageUse {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $Versions, [ValidateSet('NuGet', 'npm')] [string[]] $Ecosystem = @('NuGet', 'npm'))

    foreach ($file in @(if ($Ecosystem -contains 'NuGet') { Find-ConsumerFile -Path $Path -Include 'packages.config' })) {
        $document = try { [xml][System.IO.File]::ReadAllText($file) } catch { throw "$file isn't XML: $($_.Exception.Message)" }
        $listed = @($document.SelectNodes('/packages/package') | ForEach-Object { $_.GetAttribute('id') } | Where-Object { $Versions.ContainsKey($_) })

        if ($listed.Count -gt 0) {
            [pscustomobject]@{ Kind = 'PackagesConfig'; File = $file; Named = $listed; Installer = '' }
        }
    }

    # An MSBuild SDK takes the version global.json or the file naming it gives, which no package reference sets.
    foreach ($file in @(if ($Ecosystem -contains 'NuGet') { Find-ConsumerFile -Path $Path -Include 'global.json' })) {
        $settings = try { Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable } catch { throw "$file isn't JSON: $($_.Exception.Message)" }
        $sdks = @(if ($settings -is [System.Collections.IDictionary] -and $settings['msbuild-sdks'] -is [System.Collections.IDictionary]) { $settings['msbuild-sdks'].Keys })
        $listed = @($sdks | Where-Object { $Versions.ContainsKey($_) })

        if ($listed.Count -gt 0) {
            [pscustomobject]@{ Kind = 'Sdk'; File = $file; Named = $listed; Installer = '' }
        }
    }

    foreach ($file in @(if ($Ecosystem -contains 'NuGet') { Find-ConsumerFile -Path $Path -Include $script:MSBuildFiles })) {
        $listed = @(Get-MSBuildSdk -Text ([System.IO.File]::ReadAllText($file)) | Where-Object { $Versions.ContainsKey($_) } | Select-Object -Unique)

        if ($listed.Count -gt 0) {
            [pscustomobject]@{ Kind = 'Sdk'; File = $file; Named = $listed; Installer = '' }
        }
    }

    foreach ($file in @(if ($Ecosystem -contains 'npm') { Find-ConsumerFile -Path $Path -Include 'package.json' })) {
        $listed = @(Get-NpmDirectDependency -Path $file | Where-Object { $Versions.ContainsKey($_) })
        $install = if ($listed.Count -gt 0) { Find-NpmInstall -File $file -Path $Path }

        if ($install -and $install.Other) {
            [pscustomobject]@{ Kind = 'OtherManager'; File = $file; Named = $listed; Installer = $install.Other }
        }
    }
}

# The restore graphs of a consumer that can resolve the product's packages: the solution's, and each other project's
# whose restore graph resolves one of them, as its references, its lock file or its last restore's assets file show,
# by the solution or project. A project whose restore graph MSBuild can't read is returned as not read where its own
# files name none of the product's packages, and fails otherwise. With -Restore, each project of another project's
# restore graph that has no assets file, and whose references name none of the product's packages, is restored once,
# alone, to read what it resolves.
function Get-ProductRestoreGraph {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Solution,
        [Parameter(Mandatory)] [hashtable] $Versions,
        [Parameter(Mandatory)] [string] $Work,
        [switch] $Restore
    )

    $graphs = [ordered]@{}
    $unread = [System.Collections.Generic.List[string]]::new()

    if ($Solution.Count -eq 1) {
        $graphs[$Solution[0]] = @(Get-RestoreGraph -Target $Solution[0] -Folder $Work)
    }

    # A project the solution lists stays out of the search even where its restore graph leaves it out, as a shared
    # project's, whose references its .projitems give the projects importing it.
    $inSolution = @(@($graphs.Values | ForEach-Object { $_ } | ForEach-Object Project) + @($Solution | ForEach-Object { Get-SolutionProject -Path $_ }))

    foreach ($file in Find-ConsumerFile -Path $Path -Include $script:ProjectFiles | Where-Object { $inSolution -notcontains $_ }) {
        try {
            $graph = @(Get-RestoreGraph -Target $file -Folder $Work)
        }
        catch {
            # A project whose restore graph MSBuild can't read, such as a test's fixture or one for a workload the
            # machine lacks, is left as it is where its own files name none of the product's packages.
            $failure = $_
            $named = try { Test-ProductProject -Project $file -Versions $Versions } catch { throw "$($failure.Exception.Message)`n$($_.Exception.Message)" }

            if ($named) {
                throw $failure
            }

            $unread.Add($file)
            continue
        }

        # Each project of the graph that restores through PackageReference and has no assets file, as in a fresh clone,
        # is restored once, alone and with its own configuration, to read what it resolves, where its references name
        # none of the product's packages: as the consumer's own restore restores it, through a copy of its lock file in
        # the consumer's .sandbox, so its pins hold where they're current and its lock file stays as it is, or else with
        # no lock file. A pre-test restores this project alone, so the projects it references keep the assets files this
        # restore writes.
        $unrestored = @(if ($Restore) { $graph | Where-Object { $_.Assets -and -not (Test-Path -LiteralPath $_.Assets -PathType Leaf) -and @($_.References | Where-Object { $Versions.ContainsKey($_) }).Count -eq 0 } | Group-Object -Property Project | ForEach-Object { $_.Group[0] } })

        foreach ($entry in $unrestored) {
            $copy = Join-Path $Work ([guid]::NewGuid().ToString('N')) 'packages.lock.json'

            try {
                $locking = if (Test-Path -LiteralPath $entry.Lock -PathType Leaf) {
                    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $copy)
                    Copy-Item -LiteralPath $entry.Lock -Destination $copy
                    @("-p:NuGetLockFilePath=$copy")
                }
                else {
                    @('-p:RestoreLockedMode=false', '-p:RestorePackagesWithLockFile=false')
                }

                Invoke-UpgradeStep -Name "Restoring $(Split-Path -Leaf $entry.Project) to read what it resolves" -Command 'dotnet' -Argument (@('restore', $entry.Project, '-p:RestoreRecursive=false') + $locking + '-nodeReuse:false')
            }
            finally {
                if (Test-Path -LiteralPath (Split-Path -Parent $copy)) {
                    Remove-Item -LiteralPath (Split-Path -Parent $copy) -Recurse -Force
                }
            }
        }

        if (Test-ProductGraph -Graph $graph -Versions $Versions) {
            $graphs[$file] = $graph
        }
    }

    [pscustomobject]@{ Graphs = $graphs; Unread = @($unread) }
}

# Each folder of a consumer's package.json files that keeps an npm lock file, and whose package.json or lock file names
# one of the product's packages.
function Get-ProductNpmFolder {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $File, [Parameter(Mandatory)] [hashtable] $Versions)

    foreach ($folder in $File | ForEach-Object { Split-Path -Parent $_ } | Where-Object { Get-NpmLockFile -Folder $_ }) {
        $direct = @(Get-NpmDirectDependency -Path (Join-Path $folder 'package.json') | Where-Object { $Versions.ContainsKey($_) })

        if ($direct.Count -gt 0 -or @(Get-ResolvedPackage -Graph @() -NpmFolder $folder -Versions $Versions).Count -gt 0) {
            $folder
        }
    }
}

# Each package of the product resolved at a version other than the one its release manifest gives, or at none, as the
# project or npm folder that resolves it and what it resolves, directly or through another package.
function Get-ResolutionProblem {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Resolved,
        [Parameter(Mandatory)] [hashtable] $Versions,
        [Parameter(Mandatory)] [string] $Source
    )

    foreach ($package in $Resolved | Where-Object { $_.Version -cne $Versions[$_.Id] }) {
        $through = if ($package.Direct) { '' } else { ' through another package' }
        $resolves = if ($package.Version) { "resolves $($package.Id) $($package.Version)" } else { "resolves no version of $($package.Id)" }
        [pscustomobject]@{ Project = $package.Project; Problem = "$resolves$through, where $Source gives $($Versions[$package.Id])" }
    }
}

function Test-PackageResolution {
    <#
    .SYNOPSIS
    Checks what a consumer's restore resolved against a product release: each package of the product each project and
    npm folder resolves, at the version the release's release manifest lists.

    .DESCRIPTION
    Reads the release manifest as Update-ProductRelease does: from the product's GitHub release, checked against the
    digests attached there; from a candidate's feed, checked against the digests beside it and against the packages the
    feed holds; or from a file.

    Reads the restore graph NuGet builds for the solution, and for each other project whose restore graph resolves one
    of the product's packages, as its references, its lock file or its last restore's assets file show. It reads what
    each project resolves from the assets file its restore graph names, wherever the consumer's build writes it, and what
    each npm folder that keeps an npm-shrinkwrap.json or a package-lock.json resolves from that file, directly and
    through other packages. It restores and installs nothing, and changes none of the consumer's files.

    Returns a check result for each project and npm folder that resolves one of the product's packages, which holds
    where it resolves each at the release manifest's version. It names each it resolves at another version, and each
    it depends on, or whose restore failed, that it resolved no version of. An npm peer dependency needs no version,
    since npm installs one only as its configuration asks, and one npm installed is checked as any other. These fail
    too, each naming its file:
    - a project whose last restore logged an error, or whose restore graph names an assets file it lacks;
    - a packages.config that lists one of the product's packages, and an MSBuild SDK a global.json or an MSBuild file
      takes, which no assets file records;
    - a package.json that depends on one, where the nearest lock file at or above it is another package manager's,
      none is, or the npm lock file there records no version of it;
    - a lock file of a package manager other than npm that names one of them;
    - an npm lock file of lockfileVersion 1, whose packages aren't read, that names one, or that a package.json
      depending on one installs through.
    A consumer that resolves none of them fails, since nothing is checked. With -Complete, a result also fails where no
    project or npm folder resolves a package the release manifest lists.

    Fails, rather than returning results, where the release manifest can't be read, where the consumer's root holds more
    than one solution and -Solution names none, where a packages.config isn't XML or a global.json isn't JSON, and where
    MSBuild can't read the restore graph of the solution or of a project that names one of the product's packages.

    .PARAMETER Repository
    The product's repository, as owner/name.

    .PARAMETER Version
    The product release.

    .PARAMETER Feed
    A candidate's feed: the folder holding its packages, its release manifest and their digests.

    .PARAMETER Manifest
    A file listing the product's packages and their versions, as a release manifest does.

    .PARAMETER Solution
    The solution the consumer restores, by default the one solution at the consumer's root.

    .PARAMETER Path
    The consumer's root, by default the current folder.

    .PARAMETER Complete
    Checks too that the consumer resolves every package the release manifest lists, as a check of a product's whole
    set of packages does.

    .EXAMPLE
    Write-CheckResult -Title 'Product 1.2.0' -Result (Test-PackageResolution -Repository sample-org/product -Version 1.2.0)

    .EXAMPLE
    Test-PackageResolution -Repository sample-org/product -Version 1.2.0-rc.1 -Feed ../product/.sandbox/feed/1.2.0-rc.1 -Complete
    #>
    [CmdletBinding(DefaultParameterSetName = 'Release')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Release')]
        [Parameter(Mandatory, ParameterSetName = 'Feed')]
        [ValidatePattern('^[\w.-]+/[\w.-]+$')]
        [string] $Repository,

        [Parameter(Mandatory, ParameterSetName = 'Release')]
        [Parameter(Mandatory, ParameterSetName = 'Feed')]
        [string] $Version,

        [Parameter(Mandatory, ParameterSetName = 'Feed')]
        [string] $Feed,

        [Parameter(Mandatory, ParameterSetName = 'Manifest')]
        [string] $Manifest,

        [string] $Solution,

        [string] $Path = '.',

        [switch] $Complete
    )

    # .NET reads a relative path from the process's directory, so each is resolved from PowerShell's location.
    $resolve = { param([string] $Item) $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Item).TrimEnd('\', '/') }
    $Path = & $resolve $Path
    $sandbox = Join-Path $Path '.sandbox'
    $madeSandbox = -not (Test-Path -LiteralPath $sandbox)
    $work = Join-Path $sandbox "resolution-$([guid]::NewGuid().ToString('N'))"

    try {
        $Feed = if ($Feed) { & $resolve $Feed } else { '' }
        $Manifest = if ($Manifest) { & $resolve $Manifest } else { '' }
        $release = Read-ProductManifest -Repository $Repository -Version $Version -Feed $Feed -Manifest $Manifest -Work $work
        $source = if ($Manifest) { $Manifest } else { "$Repository $Version" }
        $versions = @{}

        foreach ($package in $release.packages.PSObject.Properties) {
            $versions[$package.Name] = "$($package.Value)"
        }

        $relative = { param([string] $Item) $named = [System.IO.Path]::GetRelativePath($Path, $Item).Replace('\', '/'); if ($named.StartsWith('../')) { $Item } else { $named } }
        $solutions = @(Get-ConsumerSolution -Path $Path -Solution $(if ($Solution) { & $resolve $Solution } else { '' }))
        $graphs = (Get-ProductRestoreGraph -Path $Path -Solution $solutions -Versions $versions -Work $work).Graphs

        # Each project a restore reaches, once for each place a restore writes its assets file, of those whose restore
        # graph names one.
        $entries = [System.Collections.Generic.Dictionary[string, object]]::new()

        foreach ($entry in $graphs.Values | ForEach-Object { $_ } | Where-Object Assets) {
            $entries["$($entry.Project)|$($entry.Assets)"] = $entry
        }

        $read = @($entries.Values | Where-Object { Test-Path -LiteralPath $_.Assets -PathType Leaf })
        $npmFolders = @(Get-ProductNpmFolder -File @(Find-ConsumerFile -Path $Path -Include 'package.json') -Versions $versions)
        $resolved = @(Get-ResolvedPackage -Graph $read -NpmFolder $npmFolders -Versions $versions)
        $problems = @(Get-ResolutionProblem -Resolved $resolved -Versions $versions -Source $source)
        $results = [System.Collections.Generic.List[object]]::new()

        # A project whose last restore failed resolved what it resolves in part at most.
        $restoreFailures = @{}

        foreach ($entry in $read) {
            $assets = Get-Content -LiteralPath $entry.Assets -Raw | ConvertFrom-Json -AsHashtable
            $logs = @(if ($assets.Contains('logs')) { $assets['logs'] })
            $errors = @($logs | Where-Object { $_['level'] -ceq 'Error' } | ForEach-Object { "$($_['code'])$(if ($_['libraryId']) { " on $($_['libraryId'])" })" } | Sort-Object -Unique)

            if ($errors.Count -gt 0) {
                $restoreFailures[$entry.Project] = "its last restore failed with $($errors -join ', ')"
            }
        }

        foreach ($entry in $entries.Values | Where-Object { -not (Test-Path -LiteralPath $_.Assets -PathType Leaf) } | Sort-Object -Property Project, Assets) {
            $results.Add((New-CheckResult -Check (& $relative $entry.Project) -Holds $false -Detail "has no assets file at $($entry.Assets), where its restore graph names it, so what it resolves can't be read"))
        }

        # A project is named by its project file, and an npm folder by its package.json.
        foreach ($project in @(@($resolved | ForEach-Object Project) + @($restoreFailures.Keys)) | Sort-Object -Unique) {
            $group = @($resolved | Where-Object Project -eq $project)
            $failed = @(@(if ($restoreFailures.ContainsKey($project)) { $restoreFailures[$project] }) + @($problems | Where-Object Project -eq $project | ForEach-Object Problem | Sort-Object -Unique))
            $detail = if ($failed.Count -gt 0) {
                $failed -join '; '
            }
            else {
                $listed = @($group | ForEach-Object { "$($_.Id) $($_.Version)" } | Sort-Object -Unique)
                "resolves $($listed -join ', '), as $source gives them"
            }

            $named = if ($group.Count -gt 0 -and $group[0].Ecosystem -ceq 'npm') { Join-Path $project 'package.json' } else { $project }
            $results.Add((New-CheckResult -Check (& $relative $named) -Holds ($failed.Count -eq 0) -Detail $detail))
        }

        $others = @(Find-OtherInstall -Path $Path -Versions $versions)

        foreach ($other in $others) {
            $results.Add((New-CheckResult -Check (& $relative $other.Lock) -Holds $false -Detail "installs $($other.Named -join ', '), and only npm's lock files are read"))
        }

        foreach ($use in Get-UnreadPackageUse -Path $Path -Versions $versions) {
            $named = $use.Named -join ', '
            $detail = switch ($use.Kind) {
                'PackagesConfig' { "lists $named, and only the restores of package references are read" }
                'Sdk' { "takes $named as an MSBuild SDK, and only the restores of package references are read" }
                'OtherManager' { if (@($others | ForEach-Object Lock) -notcontains $use.Installer) { "depends on $named, which $(& $relative $use.Installer) installs, and only npm's lock files are read" } }
            }

            if ($detail) {
                $results.Add((New-CheckResult -Check (& $relative $use.File) -Holds $false -Detail $detail))
            }
        }

        # A package.json installs through the nearest lock file at or above it, which records each package it depends on,
        # as its own folder's does where the folder's results name it.
        $installedThrough = [ordered]@{}

        foreach ($file in Find-ConsumerFile -Path $Path -Include 'package.json' | Sort-Object) {
            $ids = @(Get-NpmDirectDependency -Path $file -Installed | Where-Object { $versions.ContainsKey($_) })
            $install = if ($ids.Count -gt 0) { Find-NpmInstall -File $file -Path $Path }

            if ($install -and $install.Lock) {
                $installedThrough[$install.Lock] = @(@(if ($installedThrough.Contains($install.Lock)) { $installedThrough[$install.Lock] }) + $ids)
            }

            if (-not $install -or $install.Other -or ($install.Lock -and (Split-Path -Parent $install.Lock) -eq (Split-Path -Parent $file))) {
                continue
            }

            $detail = if (-not $install.Lock) {
                "depends on $($ids -join ', '), and no npm lock file at or above it records what it installs"
            }
            else {
                $installed = Get-Content -LiteralPath $install.Lock -Raw | ConvertFrom-Json -AsHashtable
                $recorded = @(if ($installed.Contains('packages')) { $installed['packages'].GetEnumerator() | Where-Object { $_.Key -and $_.Value.Contains('version') } | ForEach-Object { $_.Key -replace '^.*node_modules/', '' } })
                $missing = @($ids | Where-Object { $recorded -cnotcontains $_ })
                if ($installed.Contains('packages') -and $missing.Count -gt 0) { "depends on $($missing -join ', '), which $(& $relative $install.Lock) records no version of" }
            }

            if ($detail) {
                $results.Add((New-CheckResult -Check (& $relative $file) -Holds $false -Detail $detail))
            }
        }

        foreach ($old in Find-OtherInstall -Path $Path -Versions $versions -Include $script:NpmLockFiles) {
            $installedThrough[$old.Lock] = @(@(if ($installedThrough.Contains($old.Lock)) { $installedThrough[$old.Lock] }) + $old.Named)
        }

        foreach ($lock in @($installedThrough.Keys) | Sort-Object) {
            if (-not (Get-Content -LiteralPath $lock -Raw | ConvertFrom-Json -AsHashtable).Contains('packages')) {
                $ids = @($installedThrough[$lock] | Sort-Object -Unique)
                $results.Add((New-CheckResult -Check (& $relative $lock) -Holds $false -Detail "installs $($ids -join ', ') in lockfileVersion 1, which isn't read: install with npm 7 or later to rewrite it"))
            }
        }

        if ($resolved.Count -eq 0 -and $results.Count -eq 0) {
            $results.Add((New-CheckResult -Check 'Product' -Holds $false -Detail "No project or npm folder of $Path resolves one of the packages $source lists, so nothing is checked"))
        }

        if ($Complete) {
            $unresolved = @($versions.Keys | Where-Object { $id = $_; @($resolved | Where-Object { $_.Version -and $_.Id -eq $id }).Count -eq 0 } | Sort-Object)
            $detail = if ($unresolved.Count -gt 0) {
                "No project or npm folder resolves $($unresolved -join ', '), which $source lists"
            }
            else {
                "Each of the $($versions.Count) packages $source lists is resolved"
            }

            $results.Add((New-CheckResult -Check 'Complete set' -Holds ($unresolved.Count -eq 0) -Detail $detail))
        }

        $results.ToArray()
    }
    finally {
        if (Test-Path -LiteralPath $work) {
            Remove-Item -LiteralPath $work -Recurse -Force
        }

        if ($madeSandbox -and (Test-Path -LiteralPath $sandbox) -and @(Get-ChildItem -LiteralPath $sandbox -Force).Count -eq 0) {
            Remove-Item -LiteralPath $sandbox -Force
        }
    }
}

function Update-ProductRelease {
    <#
    .SYNOPSIS
    Moves a consumer to a product release: every package of the product it resolves, at the version the release's
    release manifest lists.

    .DESCRIPTION
    Reads the release manifest from the product's GitHub release, checked against the digests attached there; from a
    candidate's feed, checked against the digests beside it and against the packages the feed holds; or from a file,
    such as the versions the pack jobs of a build decided.

    Sets the version of each reference the consumer makes to one of the product's packages: a PackageVersion, a
    PackageReference, a GlobalPackageReference and a dependency a package.json installs. A version property the
    references read is replaced by each reference's own version, and its definition in a PropertyGroup removed once
    nothing reads it, unless the .NET SDK reads it to version the consumer's own build. It adds no package the consumer
    doesn't resolve and removes none, and it never changes a tool manifest. A packages.config that lists one of the
    product's packages is refused, and so is one of them taken as an MSBuild SDK, in a global.json or an MSBuild file.
    It reads an MSBuild attribute in either quote, and keeps the quote where it sets a version.

    It reads the restore graph NuGet builds for the solution, and for each other project whose restore graph resolves
    one of the product's packages, as its references, its lock file or its last restore's assets file show. A project
    the solution file lists is the solution's, even where its restore graph leaves it out. Each project of another
    project's restore graph with no assets file, as in a fresh clone, is restored once, alone, to read what it resolves,
    where its references name none of the product's packages: as the consumer's own restore restores it, through a copy
    of its lock file in the consumer's .sandbox, so its pins hold where they're current and its lock file stays as it
    is, or else without one. A project whose restore graph MSBuild can't read fails the command with MSBuild's error
    where its text, its lock file or its assets file names one of the product's packages, or where that lock file or
    assets file can't be read, and is otherwise returned as not read. It restores each of them whole, never in locked
    mode, rewriting every lock file, and installs each npm folder that keeps an npm-shrinkwrap.json or a
    package-lock.json and whose package.json or lock file names one of the product's packages. It reads what each
    project resolves from the assets file its restore graph names. It pins each package of the product that a project or
    a folder reaches only through another and resolves at another version: with central package management through a
    PackageVersion in the central file the project takes its versions from, where the project evaluates none, turning
    transitive pinning on there; without it through a PackageReference in the project; and on npm through overrides. It
    restores again where it pinned one, and fails where a package of the product resolves to a version other than the
    release manifest's, where a project has no assets file after restoring, where a project it pins is outside the
    consumer, and where a project keeps transitive pinning off. A restore that fails fails the command with the
    restore's own message. It searches the consumer's files without following a link. A package.json that depends on one
    of the product's packages and installs through a yarn.lock, a pnpm-lock.yaml or a bun lock file, its own or its
    workspace's, is refused, and so is such a lock file anywhere in the consumer that names one of the product's
    packages.

    With -Feed, each restore reads a NuGet configuration in the consumer's .sandbox: the configuration files the restore
    graph names for the projects it restores, merged as NuGet merges them, without their API keys, and the feed, to
    which each package the feed holds is mapped by its exact id, and to no other source. Where the consumer maps no
    package to a source, every other package stays on each source the restore takes, one MSBuild adds included. The
    configuration keeps the package sources the restore reads: the enabled sources it maps, and every enabled source
    where NuGet Audit reads them, as where the configuration enables no audit source. It keeps the enabled audit
    sources, and the credentials and client certificates of the sources it keeps, matched by the exact case of their
    key, as NuGet matches them. It leaves out every other source, and each source a disabledPackageSources line names by
    the exact case of its key, whatever the line's value, and is created its owner's alone: on Windows through an access
    list that holds the current user alone, and elsewhere through its mode. A solution whose projects read different
    configuration files is refused, and each other project restores alone, with the configuration it reads. A project
    such a restore reaches that resolves one of the product's packages, as its references, its lock file or its assets
    file show, is refused before a version is set where no restore of a pre-test writes its assets file. The restores
    take a package folder of their own in the .sandbox of the main working tree of the consumer's repository, or of the
    consumer where it's in none: .sandbox/packages/<key>, where the key is the first 16 hexadecimal digits of a SHA-256
    over the consumer's full path and the feed's digests, so each consumer, each worktree and each build of a candidate
    takes its own. A .consumer file at its top names the consumer, and the cleanup keeps the folder while the
    consumer's working tree is there, until a later pre-test of the consumer replaces it. The command fails where a package of the feed a project resolves isn't the
    feed's file, and on Windows, whatever the machine's long-path policy, where a restore leaves a file in the package
    folder whose path passes 259 characters, the limit Windows' build tools take with MAX_PATH of 260 and its
    terminating null, naming the package, the path and its length. The first restore takes NuGet's
    warnings as warnings, and the approximate match's as a message, which a response file's -warnaserror can't make an
    error, since the feed holds only the release's version of each of its packages and NuGet resolves it by an
    approximate match where a dependency asks for an earlier one, warning for a project without a lock file. The command
    pins each package matched that way, as the warning or the versions a project's packages ask for show, which clears
    the warning, and restores again with the consumer's own warning settings. npm installs each of the product's
    packages from its file in the feed, copied into a folder named for the feed's digests, pinning each package of the
    product a folder doesn't depend on directly before it installs.

    Returns each change it made, and each project it didn't read, as the file and what it did.

    .PARAMETER Repository
    The product's repository, as owner/name.

    .PARAMETER Version
    The product release.

    .PARAMETER Feed
    A candidate's feed: the folder holding its packages, its release manifest and their digests.

    .PARAMETER Manifest
    A file listing the product's packages and their versions, as a release manifest does.

    .PARAMETER Solution
    The solution the consumer restores, by default the one solution at the consumer's root.

    .PARAMETER Path
    The consumer's root, by default the current folder.

    .EXAMPLE
    Update-ProductRelease -Repository sample-org/product -Version 1.2.0

    .EXAMPLE
    Update-ProductRelease -Repository sample-org/product -Version 1.2.0-rc.1 -Feed ../product/.sandbox/feed/1.2.0-rc.1
    #>
    [CmdletBinding(DefaultParameterSetName = 'Release')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Release')]
        [Parameter(Mandatory, ParameterSetName = 'Feed')]
        [ValidatePattern('^[\w.-]+/[\w.-]+$')]
        [string] $Repository,

        [Parameter(Mandatory, ParameterSetName = 'Release')]
        [Parameter(Mandatory, ParameterSetName = 'Feed')]
        [string] $Version,

        [Parameter(Mandatory, ParameterSetName = 'Feed')]
        [string] $Feed,

        [Parameter(Mandatory, ParameterSetName = 'Manifest')]
        [string] $Manifest,

        [string] $Solution,

        [string] $Path = '.'
    )

    # .NET reads a relative path from the process's directory, so each is resolved from PowerShell's location.
    $resolve = { param([string] $Item) $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Item).TrimEnd('\', '/') }
    $Path = & $resolve $Path
    $work = Join-Path $Path '.sandbox' 'upgrade'

    $Feed = if ($Feed) { & $resolve $Feed } else { '' }
    $Manifest = if ($Manifest) { & $resolve $Manifest } else { '' }
    $release = Read-ProductManifest -Repository $Repository -Version $Version -Feed $Feed -Manifest $Manifest -Work $work
    $source = if ($Manifest) { $Manifest } else { "$Repository $Version" }
    $versions = @{}

    foreach ($package in $release.packages.PSObject.Properties) {
        $versions[$package.Name] = "$($package.Value)"
    }

    $within = { param([string] $Item) $Item.StartsWith($Path + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) }

    # The first use the upgrade command can't set refuses it, before the files after it are read.
    Get-UnreadPackageUse -Path $Path -Versions $versions -Ecosystem NuGet | ForEach-Object {
        if ($_.Kind -ceq 'PackagesConfig') {
            throw "$($_.File) lists $($_.Named -join ', '), and the upgrade command sets versions in MSBuild files alone."
        }

        throw "$($_.File) takes $($_.Named -join ', ') as an MSBuild SDK, and the upgrade command sets the versions of package references alone."
    }

    $msbuildFiles = @(Find-ConsumerFile -Path $Path -Include $script:MSBuildFiles)

    $solutions = @(Get-ConsumerSolution -Path $Path -Solution $(if ($Solution) { & $resolve $Solution } else { '' }))
    $npmFiles = @(Find-ConsumerFile -Path $Path -Include 'package.json')

    if ($solutions.Count -eq 0 -and @($msbuildFiles | Where-Object { [System.IO.File]::ReadAllText($_) -match "<(?:$($script:PackageItems -join '|'))\b" }).Count -gt 0) {
        throw "$Path holds no solution at its root to restore. Name the one to restore with -Solution."
    }

    # A folder installs through the nearest lock file at or above it within the consumer, as a workspace's member does
    # through its workspace's.
    Get-UnreadPackageUse -Path $Path -Versions $versions -Ecosystem npm | ForEach-Object {
        throw "$($_.File) depends on $($_.Named -join ', '), which $($_.Installer) installs, and the upgrade command installs with npm alone."
    }

    # Another package manager's lock file that names one of the product's packages installs it, directly or through
    # another package. A name within a scope, such as @other/charts, isn't the unscoped one it ends in.
    foreach ($other in Find-OtherInstall -Path $Path -Versions $versions) {
        throw "$($other.Lock) installs $($other.Named -join ', '), and the upgrade command installs with npm alone."
    }

    # The restore graph of the solution, and of each other project that resolves one of the product's packages, as its
    # references, its lock file or its last restore's assets file show.
    $found = Get-ProductRestoreGraph -Path $Path -Solution $solutions -Versions $versions -Work $work -Restore
    $graphs = $found.Graphs

    foreach ($file in $found.Unread) {
        [pscustomobject]@{ File = $file; Change = 'isn''t read: MSBuild can''t read its restore graph, and its text, its lock file and its assets file name none of the product''s packages' }
    }

    # A pre-test writes the assets files of the projects its solution's restore reaches and of each project it restores
    # alone. A project another one's restore reaches that resolves one of the product's packages, as its references, its
    # lock file or its assets file show, has nothing current to read where no restore of the pre-test writes it, so the
    # command refuses it before it sets a version. A project the search collects reads its own restore graph as the
    # other project's restore graph reads it, which passes it no property of its own, so it restores alone.
    if ($Feed) {
        $written = @(@($solutions | ForEach-Object { $graphs[$_] | Where-Object Assets | ForEach-Object Project }) + @($graphs.Keys))

        foreach ($target in @($graphs.Keys | Where-Object { $solutions -notcontains $_ })) {
            foreach ($entry in @($graphs[$target] | Where-Object { $_.Assets -and $written -notcontains $_.Project })) {
                $ids = @(Get-ProductPackage -Entry $entry -Versions $versions)

                if ($ids.Count -eq 0) {
                    continue
                }

                throw "$($entry.Project), which the restore of $target reaches, resolves $($ids -join ', '), and no restore of a pre-test writes its assets file, so a pre-test can't read what it resolves."
            }
        }
    }

    # Each project a restore reaches, once for each place a restore writes its assets file.
    $entries = [System.Collections.Generic.Dictionary[string, object]]::new()

    foreach ($entry in $graphs.Values | ForEach-Object { $_ }) {
        $entries["$($entry.Project)|$($entry.Assets)"] = $entry
    }

    $entries = @($entries.Values)
    $restoreArguments = @('--force-evaluate', '-p:RestoreLockedMode=false', '-nodeReuse:false')
    $configFor = @{}
    $specs = $versions.Clone()
    $feedPackages = @(if ($Feed) { Get-PackageInventory -Directory $Feed })

    if ($Feed) {
        # What a pre-test restores and installs lives in folders named for the feed's digests, so a candidate cut again
        # under the same version is read afresh. Its packages live in the main working tree's .sandbox, so a snapshot
        # worktree's depth stays out of their paths, in a folder of the consumer's own.
        $key = (Get-FileHash -LiteralPath (Join-Path $Feed 'SHA256SUMS') -Algorithm SHA256).Hash.Substring(0, 16).ToLowerInvariant()
        $feedWork = Join-Path $work $Version $key
        $packagesFolder = Get-PreTestPackageFolder -Path $Path -Feed $Feed
        Initialize-PreTestPackageFolder -Folder $packagesFolder -Path $Path
        $restoreArguments += '--packages', $packagesFolder
        $nugetIds = @($feedPackages | Where-Object Ecosystem -ceq 'NuGet' | ForEach-Object Id)

        # Each restore reads a configuration merged from the files its projects read, and from the sources they take,
        # which every project it restores has to share. A project other than a solution's restores alone, as its own
        # restore reads its own configuration alone, and the projects it references restore with theirs.
        if ($nugetIds.Count -gt 0) {
            $configs = [System.Collections.Generic.Dictionary[string, string]]::new()
            $named = { param([string[]] $Files) if ($Files.Count -gt 0) { $Files -join ', ' } else { 'none' } }

            foreach ($target in $graphs.Keys) {
                $restored = @($graphs[$target] | Where-Object { $_.Assets -and ($solutions -contains $target -or $_.Project -eq $target) } | Sort-Object -Property Project)
                $files = @(if ($restored.Count -gt 0) { $restored[0].ConfigFiles })
                $other = @($restored | Where-Object { ($_.ConfigFiles -join "`n") -cne ($files -join "`n") })

                if ($other.Count -gt 0) {
                    throw "$($other[0].Project) reads the NuGet configuration files $(& $named $other[0].ConfigFiles), where $($restored[0].Project) reads $(& $named $files), and a pre-test restores $target with one configuration."
                }

                $sources = @($restored | ForEach-Object { $_.Sources } | Sort-Object -Unique)
                $reads = "$($files -join "`n")`n`n$($sources -join "`n")"

                if (-not $configs.ContainsKey($reads)) {
                    $config = Join-Path $feedWork $(if ($configs.Count -eq 0) { 'nuget.config' } else { "nuget-$($configs.Count + 1).config" })
                    New-PreTestNuGetConfig -ConfigFile $files -Source $sources -Feed $Feed -Id $nugetIds -PackagesFolder $packagesFolder -Target $config
                    $configs[$reads] = $config
                }

                $configFor[$target] = $configs[$reads]
            }
        }

        # npm installs a candidate's package from its file, since a folder serves no registry, and keeps what it
        # installed from a path while the path stays the same.
        foreach ($package in $feedPackages | Where-Object Ecosystem -ceq 'npm') {
            $copy = Join-Path $feedWork 'npm' (Split-Path -Leaf $package.Path)
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $copy)
            Copy-Item -LiteralPath $package.Path -Destination $copy -Force
            $specs[$package.Id] = "file:$($copy -replace '\\', '/')"
        }
    }

    # Each reference takes its version, and a property only the references read goes, unless the .NET SDK reads it.
    $read = [System.Collections.Generic.List[string]]::new()

    foreach ($file in $msbuildFiles) {
        foreach ($set in Set-MSBuildPackageVersion -Path $file -Versions $versions) {
            [pscustomobject]@{ File = $file; Change = "sets $($set.Id) to $($set.Version)" }
            $read.AddRange([string[]]@($set.Properties))
        }
    }

    foreach ($property in $read | Sort-Object -Unique | Where-Object { $script:SdkVersionProperties -notcontains $_ }) {
        $readers = @($msbuildFiles | Where-Object { Test-MSBuildPropertyRead -Text ([System.IO.File]::ReadAllText($_)) -Name $property })

        if ($readers.Count -eq 0) {
            foreach ($file in $msbuildFiles) {
                if (Remove-MSBuildProperty -Path $file -Name $property) {
                    [pscustomobject]@{ File = $file; Change = "removes the property $property, which nothing reads" }
                }
            }
        }
    }

    foreach ($file in $npmFiles) {
        Set-NpmPackageVersion -Path $file -Specs $specs
    }

    # npm installs each folder that keeps a lock file and whose package.json or lock file names one of the product's
    # packages.
    $npmFolders = @(Get-ProductNpmFolder -File $npmFiles -Versions $versions)

    # A candidate's package reaches the packages it depends on from the feed alone, so each npm folder pins each of the
    # feed's packages it doesn't depend on directly before it installs.
    if ($Feed) {
        $feedNpm = @($feedPackages | Where-Object Ecosystem -ceq 'npm' | ForEach-Object Id | Sort-Object -Unique)

        foreach ($folder in $npmFolders) {
            $direct = @(Get-NpmDirectDependency -Path (Join-Path $folder 'package.json'))
            $ids = @($feedNpm | Where-Object { $direct -cnotcontains $_ })

            if ($ids.Count -gt 0) {
                Add-NpmOverride -Path (Join-Path $folder 'package.json') -Specs $specs -Id $ids
            }
        }
    }

    $restore = {
        param([string[]] $Extra = @())

        foreach ($target in $graphs.Keys) {
            $config = @(if ($configFor.ContainsKey($target)) { '--configfile', $configFor[$target] })
            $alone = @(if ($Feed -and $solutions -notcontains $target) { '-p:RestoreRecursive=false' })
            Invoke-UpgradeStep -Name "Restoring $(Split-Path -Leaf $target)" -Command 'dotnet' -Argument (@('restore', $target) + $restoreArguments + $config + $alone + $Extra)
        }

        # A path past Windows' limit restores and fails the build that reads it, so the restore fails on it.
        $long = @(if ($Feed) { Find-LongPreTestPath -Folder $packagesFolder })

        if ($long.Count -gt 0) {
            throw "After restoring, $($long -join '; ')."
        }
    }
    $install = {
        foreach ($folder in $npmFolders) {
            Push-Location -LiteralPath $folder

            try {
                Invoke-UpgradeStep -Name "Installing the packages of $folder" -Command 'npm' -Argument @('install', '--no-audit', '--no-fund')
            }
            finally {
                Pop-Location
            }
        }
    }

    # A feed holds only the release's version of each of its packages, so where a dependency asks for an earlier one,
    # NuGet resolves the release's by an approximate match, warning for a project without a lock file. The first restore
    # against a feed takes NuGet's warnings as warnings, through the properties NuGet reads itself, and that warning as a
    # message, which a response file's -warnaserror can't make an error; NuGet still logs it in the assets file. The pins
    # that follow clear it.
    & $restore @(if ($Feed) { '-p:TreatWarningsAsErrors=false', '-p:WarningsAsErrors=', '-warnAsMessage:NU1603' })
    & $install
    $resolved = @(Get-ResolvedPackage -Graph $entries -NpmFolder $npmFolders -Versions $versions)
    $approximate = @(if ($Feed) { Get-ApproximatePackage -Graph $entries -Versions $versions | ForEach-Object { "$($_.Project)|$($_.Id)" } })
    $pinnedNuGet = $false
    $pinnedNpm = $false

    # Each package of the product a project reaches only through another, at another version or by an approximate
    # match, is pinned at the release's: in the central file the project takes its versions from, where the project
    # evaluates no package version for it, or in the project.
    $central = [ordered]@{}
    $pinning = [ordered]@{}
    $own = [ordered]@{}
    $unpinned = @($resolved | Where-Object { $_.Ecosystem -ceq 'NuGet' -and -not $_.Direct -and ($_.Version -cne $versions[$_.Id] -or $approximate -contains "$($_.Project)|$($_.Id)") })

    foreach ($group in $unpinned | Group-Object -Property Project) {
        $ids = @($group.Group | ForEach-Object Id | Sort-Object -Unique)
        $evaluation = Get-MSBuildEvaluation -Project $group.Name -Property 'ManagePackageVersionsCentrally', 'DirectoryPackagesPropsPath', 'CentralPackageTransitivePinningEnabled' -Item 'PackageVersion'
        $properties = $evaluation.Properties

        if ("$($properties['ManagePackageVersionsCentrally'])" -ine 'true') {
            if (-not (& $within $group.Name)) {
                throw "$($group.Name) is outside $Path, so the command can't pin $($ids -join ', '), which it reaches through another package."
            }

            $own[$group.Name] = $ids
            continue
        }

        $file = "$($properties['DirectoryPackagesPropsPath'])"

        if (-not $file -or -not (Test-Path -LiteralPath $file -PathType Leaf)) {
            throw "$($group.Name) manages its package versions centrally, and MSBuild names no Directory.Packages.props for it."
        }

        $file = [System.IO.Path]::GetFullPath($file)

        if (-not (& $within $file)) {
            throw "$($group.Name) takes its package versions from $file, outside $Path."
        }

        $versioned = $evaluation.Items['PackageVersion']
        $central[$file] = @(@($central[$file]) + @($ids | Where-Object { $versioned -notcontains $_ }) | Where-Object { $_ } | Sort-Object -Unique)

        if ("$($properties['CentralPackageTransitivePinningEnabled'])" -ine 'true') {
            $pinning[$file] = @(@($pinning[$file]) + [pscustomobject]@{ Project = $group.Name; Ids = $ids } | Where-Object { $_ })
        }
    }

    foreach ($file in $central.Keys | Where-Object { @($central[$_]).Count -gt 0 }) {
        Add-MSBuildGroup -Path $file -Group 'ItemGroup' -Line @($central[$file] | ForEach-Object { "<PackageVersion Include=`"$_`" Version=`"$($versions[$_])`" />" })
        foreach ($id in $central[$file]) { [pscustomobject]@{ File = $file; Change = "pins $id at $($versions[$id])" } }
        $pinnedNuGet = $true
    }

    # A package version applies to a package a project reaches only through another once transitive pinning is on, which
    # the project's central file turns on, and which the project then has to read.
    $setting = '(?i)<CentralPackageTransitivePinningEnabled>\s*(\w+)\s*</CentralPackageTransitivePinningEnabled>'

    foreach ($file in $pinning.Keys) {
        $text = Read-ConsumerFile -Path $file

        if ($text.Text -match $setting) {
            $updated = [regex]::Replace($text.Text, $setting, '<CentralPackageTransitivePinningEnabled>true</CentralPackageTransitivePinningEnabled>')

            if ($updated -cne $text.Text) {
                Write-ConsumerFile -File $text -Text $updated
                [pscustomobject]@{ File = $file; Change = 'turns on transitive pinning' }
            }
        }
        else {
            Add-MSBuildGroup -Path $file -Group 'PropertyGroup' -Line '<CentralPackageTransitivePinningEnabled>true</CentralPackageTransitivePinningEnabled>'
            [pscustomobject]@{ File = $file; Change = 'turns on transitive pinning' }
        }

        foreach ($entry in $pinning[$file]) {
            if ("$((Get-MSBuildProperty -Project $entry.Project -Name 'CentralPackageTransitivePinningEnabled')['CentralPackageTransitivePinningEnabled'])" -ine 'true') {
                throw "Transitive pinning stays off for $($entry.Project), though $file turns it on, so the command can't pin $($entry.Ids -join ', ') for it."
            }
        }

        $pinnedNuGet = $true
    }

    foreach ($project in $own.Keys) {
        Add-MSBuildGroup -Path $project -Group 'ItemGroup' -Line @($own[$project] | ForEach-Object { "<PackageReference Include=`"$_`" Version=`"$($versions[$_])`" />" })
        foreach ($id in $own[$project]) { [pscustomobject]@{ File = $project; Change = "pins $id at $($versions[$id])" } }
        $pinnedNuGet = $true
    }

    # npm's packages a folder reaches only through another, at another version, are pinned through overrides.
    foreach ($group in $resolved | Where-Object { $_.Ecosystem -ceq 'npm' -and -not $_.Direct -and $_.Version -cne $versions[$_.Id] } | Group-Object -Property Project) {
        Add-NpmOverride -Path (Join-Path $group.Name 'package.json') -Specs $specs -Id @($group.Group | ForEach-Object Id | Sort-Object -Unique)
        $pinnedNpm = $true
    }

    # The last restore takes the consumer's own warning settings.
    if ($pinnedNuGet -or $Feed) {
        & $restore
    }

    if ($pinnedNpm) {
        & $install
    }

    $final = @(Get-ResolvedPackage -Graph $entries -NpmFolder $npmFolders -Versions $versions)
    $differing = @(Get-ResolutionProblem -Resolved $final -Versions $versions -Source $source)

    if ($differing.Count -gt 0) {
        throw "After restoring, $(($differing | ForEach-Object { "$($_.Project) $($_.Problem)" }) -join '; ')."
    }

    # Each of a candidate's NuGet packages a project resolves is the feed's file, which NuGet keeps in the package folder.
    if ($Feed) {
        $digests = @{}

        foreach ($package in $feedPackages | Where-Object Ecosystem -ceq 'NuGet') {
            $digests[$package.Id] = (Get-FileHash -LiteralPath $package.Path -Algorithm SHA256).Hash
        }

        $foreign = @(foreach ($package in $final | Where-Object { $_.Ecosystem -ceq 'NuGet' -and $digests.ContainsKey($_.Id) }) {
                $folderId = $package.Id.ToLowerInvariant()
                $folderVersion = $package.Version.ToLowerInvariant()
                $kept = Join-Path $packagesFolder $folderId $folderVersion "$folderId.$folderVersion.nupkg"

                if (-not (Test-Path -LiteralPath $kept -PathType Leaf) -or (Get-FileHash -LiteralPath $kept -Algorithm SHA256).Hash -cne $digests[$package.Id]) {
                    "$($package.File) resolves $($package.Id) $($package.Version), which isn't the feed's package"
                }
            })

        if ($foreign.Count -gt 0) {
            throw "After restoring, $(($foreign | Select-Object -Unique) -join '; ')."
        }
    }
}

function Install-CandidateTool {
    <#
    .SYNOPSIS
    Installs a candidate's .NET tool from its feed into a folder of its own, for a consumer's pre-test, and returns the
    path to run it by.

    .DESCRIPTION
    Reads the candidate's release manifest from its feed, checked against the digests beside it, against the release
    it's read for and against the packages the feed holds, as Update-ProductRelease reads it. A feed with neither a
    release manifest nor digests is a plain pack's folder, as dotnet pack -o fills it for a producer whose packages all
    take the product version, and holds the tool at the release's version. Installs the tool's package, at the exact
    version the release manifest lists or else the release's, through dotnet tool install --tool-path, from the folder
    .sandbox/packages/<key> of the main working tree of the consumer's repository, or of the consumer where it's in
    none. The key is the first 16 hexadecimal digits of a SHA-256 over the consumer's full path, the feed's digests or
    else the tool's package, and the tool's id, so each build of a candidate at one version installs into a folder of
    its own. A folder left by an earlier install of the same build is installed afresh. A .consumer file at the
    folder's top names the consumer and the tool, and the cleanup keeps the folder while the consumer's working tree is
    there, until a later pre-test of the consumer's tool replaces it.

    The install reads a NuGet configuration made as a pre-test's restore reads it: the configuration files that apply
    in the consumer's folder, as dotnet nuget config paths lists them, merged as NuGet merges them, without their API
    keys, and the feed, to which each package the feed holds is mapped by its exact id, and to no other source. Every
    other package stays on the sources the consumer's configuration gives. The configuration holds the sources'
    credentials, so it's created its owner's alone, and removed once the install ends.

    It changes no tool manifest, and leaves the machine's tool resolver cache, its global tools folder and its global
    packages folder as they were, so the published package installs and runs as before once the round ends.

    It fails where the feed's release manifest doesn't list the tool, or lists it as an npm package, and where a plain
    pack's folder holds no NuGet package of the tool at the release's version, before it installs
    anything. It fails where the folder doesn't hold the feed's own package once the install ends, by its content's
    SHA-256, and where the package names no command. A folder whose install fails is removed. The .NET host and runtime
    read the folder's files past Windows' 259 characters with long paths off, so its depth sets no limit.

    .PARAMETER Repository
    The product's repository, as owner/name.

    .PARAMETER Version
    The candidate's release, and the tool's version where the feed is a plain pack's folder.

    .PARAMETER Feed
    The candidate's feed: the folder holding its packages, their release manifest and their digests, or a plain
    pack's folder holding its packages alone.

    .PARAMETER Id
    The tool's package id.

    .PARAMETER Path
    The consumer's root, by default the current folder. The install runs in it, so its global.json chooses the SDK.

    .OUTPUTS
    The tool's Id and Version, the Folder it's installed in, and the full path of the Executable that runs it. Remove
    the folder once the round ends.

    .EXAMPLE
    $tool = Install-CandidateTool -Repository sample-org/product -Version 1.2.0-rc.1 -Feed ../product/.sandbox/feed/1.2.0-rc.1 -Id Product.Tool
    & $tool.Executable --version
    Remove-Item -LiteralPath $tool.Folder -Recurse
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Feed,
        [Parameter(Mandatory)] [string] $Id,
        [string] $Path = '.'
    )

    # .NET reads a relative path from the process's directory, so each is resolved from PowerShell's location.
    $resolve = { param([string] $Item) $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Item).TrimEnd('\', '/') }
    $Path = & $resolve $Path
    $Feed = & $resolve $Feed
    $feedPackages = @(Get-PackageInventory -Directory $Feed)

    # A feed with a release manifest or digests is a candidate's, read through its manifest. A plain pack's folder, with
    # neither, as dotnet pack -o fills it under single versioning, holds the tool at the release's version.
    if ((Test-Path -LiteralPath (Join-Path $Feed 'release-manifest.json')) -or (Test-Path -LiteralPath (Join-Path $Feed 'SHA256SUMS'))) {
        $release = Read-FeedManifest -Feed $Feed -Repository $Repository -Version $Version
        $listed = $release.packages.PSObject.Properties[$Id]

        if (-not $listed) {
            throw "The release manifest in the feed $Feed doesn't list $Id, so the candidate holds no such tool to install."
        }

        $package = @($feedPackages | Where-Object { $_.Ecosystem -ceq 'NuGet' -and $_.Id -eq $Id })

        if ($package.Count -eq 0) {
            throw "The feed $Feed holds $($listed.Name) as an npm package, and a .NET tool is a NuGet package."
        }

        $package = $package[0]
        $toolVersion = "$($listed.Value)"
        $feedDigest = (Get-FileHash -LiteralPath (Join-Path $Feed 'SHA256SUMS') -Algorithm SHA256).Hash
    }
    else {
        $package = @($feedPackages | Where-Object { $_.Ecosystem -ceq 'NuGet' -and $_.Id -eq $Id -and $_.Version -eq $Version })

        if ($package.Count -eq 0) {
            throw "The feed $Feed holds no release manifest and no $Id $Version, so the candidate holds no such tool to install."
        }

        $package = $package[0]
        $toolVersion = $Version
        $feedDigest = (Get-FileHash -LiteralPath $package.Path -Algorithm SHA256).Hash
    }

    # The command the tool's package names, read from the feed's file.
    $archive = [System.IO.Compression.ZipFile]::OpenRead($package.Path)

    try {
        $settings = @($archive.Entries | Where-Object { $_.FullName -match '^tools/[^/]+/[^/]+/DotnetToolSettings\.xml$' } | Sort-Object -Property FullName)
        $commands = @(foreach ($entry in $settings) {
                $reader = [System.IO.StreamReader]::new($entry.Open())
                try { ([xml]$reader.ReadToEnd()).SelectNodes('/DotNetCliTool/Commands/Command') | ForEach-Object { $_.GetAttribute('Name') } } finally { $reader.Dispose() }
            })
    }
    finally {
        $archive.Dispose()
    }

    $command = @($commands | Where-Object { $_ } | Select-Object -Unique)

    if ($command.Count -eq 0) {
        throw "$($package.Id) $toolVersion in the feed $Feed names no command in a DotnetToolSettings.xml, so it isn't a .NET tool."
    }

    $folder = Get-PreTestPackageFolder -Path $Path -Feed $Feed -Id $package.Id -FeedDigest $feedDigest

    if ([System.IO.Directory]::Exists($folder)) {
        Remove-Item -LiteralPath $folder -Recurse -Force
    }

    Initialize-PreTestPackageFolder -Folder $folder -Path $Path -Id $package.Id
    $config = Join-Path $Path '.sandbox' 'upgrade' "$(Split-Path -Leaf $folder).nuget.config"

    try {
        try {
            $files = @(Get-NuGetConfigFile -Path $Path)
            $nugetIds = @($feedPackages | Where-Object Ecosystem -ceq 'NuGet' | ForEach-Object Id)
            New-PreTestNuGetConfig -ConfigFile $files -Source @() -Feed $Feed -Id $nugetIds -PackagesFolder $folder -Target $config
            Push-Location -LiteralPath $Path

            try {
                Invoke-UpgradeStep -Name "Installing $($package.Id) $toolVersion from the feed $Feed" -Command 'dotnet' -Argument 'tool', 'install', $package.Id, '--version', "[$toolVersion]", '--tool-path', $folder, '--configfile', $config
            }
            finally {
                Pop-Location
            }
        }
        finally {
            if (Test-Path -LiteralPath $config) {
                Remove-Item -LiteralPath $config -Force
            }
        }

        # The installed package is the feed's file, which the tool's store keeps as NuGet's package folder does.
        $idFolder = $package.Id.ToLowerInvariant()
        $versionFolder = $toolVersion.ToLowerInvariant()
        $installed = Join-Path $folder '.store' $idFolder $versionFolder $idFolder $versionFolder "$idFolder.$versionFolder.nupkg"

        if (-not (Test-Path -LiteralPath $installed -PathType Leaf) -or (Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash -cne (Get-FileHash -LiteralPath $package.Path -Algorithm SHA256).Hash) {
            throw "After installing, $folder holds $($package.Id) $toolVersion, which isn't the feed's package."
        }

        $executable = Join-Path $folder "$($command[0])$(if ($IsWindows) { '.exe' })"

        if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) {
            throw "After installing, $folder holds no $(Split-Path -Leaf $executable), the command $($package.Id) $toolVersion names."
        }
    }
    catch {
        try {
            Remove-Item -LiteralPath $folder -Recurse -Force
        }
        catch {
            Write-Warning "The install into $folder failed, and removing the folder failed too: $($_.Exception.Message)"
        }

        throw
    }

    [pscustomobject]@{ Id = $package.Id; Version = $toolVersion; Folder = $folder; Executable = $executable }
}

function Invoke-PreTest {
    <#
    .SYNOPSIS
    Pre-tests a candidate in a clone of a consumer: takes the candidate there the way the consumer takes releases, runs
    the consumer's affected set of that take, and returns the answer.

    .DESCRIPTION
    Runs a consumer's pre-test from the producer's session, so a candidate's round waits on no consumer's session, as
    the session-free pre-test design, docs/accepted/session-free-pretest-design.md, sets out:
    1. Clones the consumer's dev tip into .sandbox/pretests/<consumer> of the producer's repository, replacing an
       earlier clone of the same consumer. The tip is the consumer's origin's dev where its repository tracks one, and
       else its own dev. Nothing in the consumer's checkout changes.
    2. Takes the candidate's packages in the clone through Update-ProductRelease against the candidate's feed, and
       installs each tool named through Install-CandidateTool.
    3. Runs the clone's affected set of that take through Invoke-AffectedSet, from the consumer's check map,
       .config/checks.json, counted from the dev tip. A take changes what the build reads, such as
       Directory.Packages.props, so the map reaches the checks that read it.
    It refuses a consumer that isn't a git repository, that has no dev, or whose dev tip holds no check map, before it
    clones: such a consumer is pre-tested by its own session. A take or a check that fails ends the run, and the answer
    names it with its error.
    The clone, with the packages and tools taken into it, stays, so the session can run the commands and read the rules
    the candidate changes against it. Remove the clone once the round ends.

    .PARAMETER Consumer
    The consumer's repository on the machine: its main working tree or a worktree of it.

    .PARAMETER Repository
    The producer's repository, as owner/name.

    .PARAMETER Version
    The candidate's release.

    .PARAMETER Feed
    The candidate's feed, as Update-ProductRelease and Install-CandidateTool read it.

    .PARAMETER Tool
    The package id of each of the candidate's .NET tools the consumer uses, installed into the clone.

    .PARAMETER Solution
    The consumer's solution, relative to its root, where Update-ProductRelease needs it named.

    .PARAMETER Path
    A folder of the producer's repository, the current one unless given.

    .OUTPUTS
    The Consumer, the Version, the Clone and the Base commit it was counted from, whether it Passed, the Changes the
    take made, the Tools installed, each with the Executable that runs it, the Checks Invoke-AffectedSet returned, and
    the Failure: the step that failed, with its error.

    .EXAMPLE
    $answer = Invoke-PreTest -Consumer ../consumer -Repository sample-org/product -Version 1.2.0-rc.1 -Feed .sandbox/feed/1.2.0-rc.1
    if (-not $answer.Passed) { $answer.Failure }
    Remove-Item -LiteralPath $answer.Clone -Recurse -Force
    #>
    param(
        [Parameter(Mandatory)] [string] $Consumer,
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Feed,
        [string[]] $Tool = @(),
        [string] $Solution,
        [string] $Path = (Get-Location).Path
    )

    $resolve = { param([string] $Item) $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Item).TrimEnd('\', '/') }
    $Consumer = & $resolve $Consumer
    $Feed = & $resolve $Feed
    $producer = Invoke-GitCommand -Path (& $resolve $Path) -Arguments 'rev-parse', '--show-toplevel'

    if ($producer.Code -ne 0) {
        throw "$Path isn't in a git repository, so the pre-test has no producer's .sandbox to clone the consumer into: $($producer.Text)"
    }

    $consumerRoot = Invoke-GitCommand -Path $Consumer -Arguments 'rev-parse', '--show-toplevel'

    if ($consumerRoot.Code -ne 0) {
        throw "$Consumer isn't a git repository, so it has no dev tip to pre-test: $($consumerRoot.Text)"
    }

    # The consumer's dev tip: its origin's, where its repository tracks one, and else its own.
    $tip = $null

    foreach ($reference in 'refs/remotes/origin/dev', 'refs/heads/dev') {
        $read = Invoke-GitCommand -Path $Consumer -Arguments 'rev-parse', '--verify', '--quiet', "$reference^{commit}"

        if ($read.Code -eq 0) {
            $tip = [pscustomobject]@{ Reference = $reference; Commit = $read.Text.Trim() }
            break
        }
    }

    if (-not $tip) {
        throw "$Consumer has no dev, neither its own nor its origin's, so it has no dev tip to pre-test."
    }

    if ((Invoke-GitCommand -Path $Consumer -Arguments 'cat-file', '-e', "$($tip.Commit):.config/checks.json").Code -ne 0) {
        throw "$Consumer's dev tip, $($tip.Commit), holds no check map, .config/checks.json, so its own session pre-tests it."
    }

    $clone = Join-Path $producer.Text.Trim() '.sandbox' 'pretests' (Split-Path -Leaf $consumerRoot.Text.Trim())

    if (Test-Path -LiteralPath $clone) {
        Remove-Item -LiteralPath $clone -Recurse -Force
    }

    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $clone)

    foreach ($step in @(
            @('clone', '--quiet', '--no-checkout', '--', $Consumer, $clone),
            @('-C', $clone, 'fetch', '--quiet', '--no-tags', '--', $Consumer, "+$($tip.Reference):refs/pretest/dev"),
            @('-C', $clone, 'checkout', '--quiet', '--detach', $tip.Commit))) {
        $ran = Invoke-NativeCommand -Command git -Arguments $step

        if ($ran.Code -ne 0) {
            throw "git $($step -join ' ') failed, exiting with $($ran.Code), so the pre-test of $Consumer has no clone: $($ran.Text)"
        }
    }

    $answer = [ordered]@{ Consumer = $Consumer; Version = $Version; Clone = $clone; Base = $tip.Commit; Passed = $false; Changes = @(); Tools = @(); Checks = @(); Failure = $null }
    $step = 'Taking the candidate''s packages'

    try {
        $take = @{ Repository = $Repository; Version = $Version; Feed = $Feed; Path = $clone }

        if ($Solution) {
            $take.Solution = $Solution
        }

        $answer.Changes = @(Update-ProductRelease @take)

        foreach ($id in $Tool) {
            $step = "Installing the candidate's tool $id"
            $answer.Tools += Install-CandidateTool -Repository $Repository -Version $Version -Feed $Feed -Id $id -Path $clone
        }

        $step = 'Running the consumer''s affected set'
        $answer.Checks = @(Invoke-AffectedSet -Path $clone -Base $tip.Commit)
        $answer.Passed = $true
    }
    catch {
        $answer.Failure = "$step failed: $($_.Exception.Message)"
    }

    [pscustomobject]$answer
}

Export-ModuleMember -Function Update-ProductRelease, Test-PackageResolution, Install-CandidateTool, Invoke-PreTest,
    Find-ConsumerFile, Read-ConsumerFile, Write-ConsumerFile, Find-JsonMember, Set-JsonMember
