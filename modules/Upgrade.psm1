# The upgrade command: moving a consumer to a product release's packages, at the versions its release manifest lists.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'Packages.psm1')

# The folders a search of a consumer's files leaves out: build output, installed packages, git's and the sandbox.
$script:SkippedFolders = 'bin', 'obj', 'artifacts', 'node_modules', '.git', '.sandbox', '.vs'

# The MSBuild files that can reference a package or read a property, and the project files a restore takes.
$script:MSBuildFiles = '*.props', '*.targets', '*.csproj', '*.fsproj', '*.vbproj', '*.proj', '*.projitems'
$script:ProjectFiles = '*.csproj', '*.fsproj', '*.vbproj'

# The properties the .NET SDK versions a project's own build and package by, which it reads where no file of the
# consumer's does.
$script:SdkVersionProperties = 'Version', 'VersionPrefix', 'VersionSuffix', 'PackageVersion', 'AssemblyVersion', 'FileVersion', 'InformationalVersion', 'ProductVersion'

# The package.json fields npm installs a dependency from, and those that make a package a direct dependency.
$script:InstalledFields = 'dependencies', 'devDependencies', 'optionalDependencies'
$script:DirectFields = 'dependencies', 'devDependencies', 'optionalDependencies', 'peerDependencies'

# The names NuGet reads a folder's configuration file by, in the order it looks for them.
$script:NuGetConfigNames = 'nuget.config', 'NuGet.config', 'NuGet.Config'

# The files under a folder whose names match a pattern, past the folders a search leaves out.
function Find-ConsumerFile {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Include)

    foreach ($item in Get-ChildItem -LiteralPath $Path -Force | Sort-Object -Property Name) {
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

    $output = @(& dotnet msbuild $Project -nodeReuse:false @($Name | ForEach-Object { "-getProperty:$_" }) 2>&1 | ForEach-Object { "$_" })

    if ($LASTEXITCODE -ne 0) {
        throw "Reading $($Name -join ' and ') of $Project through MSBuild failed: $($output -join "`n")"
    }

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
    $output = @(& dotnet msbuild $Project -nodeReuse:false @arguments 2>&1 | ForEach-Object { "$_" })

    if ($LASTEXITCODE -ne 0) {
        throw "Reading $(($Property + $Item) -join ' and ') of $Project through MSBuild failed: $($output -join "`n")"
    }

    # MSBuild prints properties and items together as JSON.
    $text = $output -join "`n"
    $evaluation = $text.Substring($text.IndexOf('{')) | ConvertFrom-Json -AsHashtable
    $items = @{}

    foreach ($name in $Item) {
        $items[$name] = @(if ($evaluation['Items'] -and $evaluation['Items'].Contains($name)) { $evaluation['Items'][$name] | ForEach-Object { $_['Identity'] } })
    }

    [pscustomobject]@{ Properties = $evaluation['Properties']; Items = $items }
}

# Sets the version of each reference an MSBuild file makes to one of the product's packages, a PackageVersion or a
# PackageReference, by its Version or its VersionOverride, an attribute or an element within the reference, keeping
# the file's text otherwise. Returns each version it set, with the properties the version it replaced read.
function Set-MSBuildPackageVersion {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $Versions)

    $file = Read-ConsumerFile -Path $Path
    $set = [System.Collections.Generic.List[object]]::new()
    $updated = [regex]::Replace($file.Text, '(?s)<(PackageVersion|PackageReference)\b([^>]*?)(/>|>(.*?)(</\1\s*>))', {
            param($reference)

            $id = [regex]::Match($reference.Groups[2].Value, '\b(?:Include|Update)\s*=\s*"([^"]*)"').Groups[1].Value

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
            $attributes = [regex]::Replace($reference.Groups[2].Value, '\b(Version|VersionOverride)(\s*=\s*")([^"]*)"', { param($attribute) $attribute.Groups[1].Value + $attribute.Groups[2].Value + (& $setVersion $attribute.Groups[3].Value) + '"' })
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

# Whether an MSBuild file's text reads a property, whose name MSBuild takes in any case.
function Test-MSBuildPropertyRead {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text, [Parameter(Mandatory)] [string] $Name)

    [regex]::IsMatch($Text, '\$\(\s*' + [regex]::Escape($Name) + '\s*\)', 'IgnoreCase')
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

# The packages a package.json makes direct dependencies, by name.
function Get-NpmDirectDependency {
    param([Parameter(Mandatory)] [string] $Path)

    $manifest = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable

    foreach ($field in $script:DirectFields) {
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

# The C#, F# and Visual Basic projects a solution lists, .sln or .slnx, as full paths.
function Get-SolutionProject {
    param([Parameter(Mandatory)] [string] $Solution)

    $folder = Split-Path -Parent $Solution
    $text = [System.IO.File]::ReadAllText($Solution)
    $paths = if ($Solution -like '*.slnx') {
        @(([xml]$text).SelectNodes('//Project') | ForEach-Object { $_.GetAttribute('Path') } | Where-Object { $_ -match '\.(?:cs|fs|vb)proj$' })
    }
    else {
        @([regex]::Matches($text, '(?m)^Project\("[^"]*"\)\s*=\s*"[^"]*",\s*"([^"]+\.(?:cs|fs|vb)proj)"') | ForEach-Object { $_.Groups[1].Value })
    }

    foreach ($path in $paths) {
        [System.IO.Path]::GetFullPath((Join-Path $folder ($path -replace '[\\/]', [System.IO.Path]::DirectorySeparatorChar)))
    }
}

# The ids of the packages an MSBuild file's text references.
function Get-MSBuildReference {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    foreach ($match in [regex]::Matches($Text, '<PackageReference\b[^>]*\b(?:Include|Update)\s*=\s*"([^"]*)"')) {
        $match.Groups[1].Value
    }
}

# Whether a project resolves one of the product's packages: one its own text references, or one its lock file or the
# assets file of its last restore lists, such as one a file it imports references or one it reaches through another.
function Test-ProductProject {
    param([Parameter(Mandatory)] [string] $Project, [Parameter(Mandatory)] [hashtable] $Versions)

    $folder = Split-Path -Parent $Project
    $lock = Join-Path $folder 'packages.lock.json'
    $assets = Join-Path $folder 'obj' 'project.assets.json'
    $ids = @(
        Get-MSBuildReference -Text ([System.IO.File]::ReadAllText($Project))

        if (Test-Path -LiteralPath $lock -PathType Leaf) {
            foreach ($framework in @((Get-Content -LiteralPath $lock -Raw | ConvertFrom-Json -AsHashtable)['dependencies'].Values)) {
                $framework.Keys
            }
        }

        if (Test-Path -LiteralPath $assets -PathType Leaf) {
            (Get-Content -LiteralPath $assets -Raw | ConvertFrom-Json -AsHashtable)['libraries'].Keys | ForEach-Object { ($_ -split '/', 2)[0] }
        }
    )

    @($ids | Where-Object { $Versions.ContainsKey($_) }).Count -gt 0
}

# The NuGet configuration files NuGet reads for a folder before the user's own: one in the folder and in each folder
# above it, closest first. Windows reads the name in any case, each named as it's written, and elsewhere NuGet reads the
# first of its names that's there.
function Get-NuGetConfigChain {
    param([Parameter(Mandatory)] [string] $Folder)

    $options = [System.IO.EnumerationOptions]@{ IgnoreInaccessible = $true; AttributesToSkip = [System.IO.FileAttributes]::None }

    for ($current = [System.IO.DirectoryInfo]::new($Folder); $current; $current = $current.Parent) {
        $path = if ($IsWindows) {
            $current.GetFiles($script:NuGetConfigNames[0], $options) | Select-Object -First 1 -ExpandProperty FullName
        }
        else {
            $script:NuGetConfigNames | ForEach-Object { Join-Path $current.FullName $_ } | Where-Object { [System.IO.File]::Exists($_) } | Select-Object -First 1
        }

        if ($path) {
            $path
        }
    }
}

# The assets file MSBuild names for a project, read once into a table the caller keeps for one run of the command, since
# a restore rewrites the file where MSBuild names it.
function Get-AssetsFile {
    param([Parameter(Mandatory)] [string] $Project, [Parameter(Mandatory)] [hashtable] $Known)

    if (-not $Known.ContainsKey($Project)) {
        $Known[$Project] = (Get-MSBuildProperty -Project $Project -Name 'ProjectAssetsFile')['ProjectAssetsFile']
    }

    $Known[$Project]
}

# Each version of the product's packages a consumer resolves, with the project or npm folder that resolves it, the file
# it's read from and whether that project or folder depends on it directly, in any of its frameworks. A project's are
# read from its lock file where it keeps one, and from its assets file otherwise, and a folder's from its
# package-lock.json. A project the restore wrote neither for, such as one that keeps packages.config, resolves none.
function Get-ResolvedPackage {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Project,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $NpmFolder,
        [Parameter(Mandatory)] [hashtable] $Versions,
        [Parameter(Mandatory)] [hashtable] $AssetsFiles
    )

    foreach ($file in $Project) {
        $lock = Join-Path (Split-Path -Parent $file) 'packages.lock.json'

        if (Test-Path -LiteralPath $lock -PathType Leaf) {
            $frameworks = @((Get-Content -LiteralPath $lock -Raw | ConvertFrom-Json -AsHashtable)['dependencies'].Values)
            $direct = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

            foreach ($framework in $frameworks) {
                foreach ($package in $framework.GetEnumerator() | Where-Object { "$($_.Value['type'])" -ceq 'Direct' }) {
                    $null = $direct.Add($package.Key)
                }
            }

            foreach ($framework in $frameworks) {
                foreach ($package in $framework.GetEnumerator()) {
                    if ($Versions.ContainsKey($package.Key) -and $package.Value.Contains('resolved')) {
                        [pscustomobject]@{ Ecosystem = 'NuGet'; Project = $file; File = $lock; Id = $package.Key; Version = "$($package.Value['resolved'])"; Direct = $direct.Contains($package.Key) }
                    }
                }
            }

            continue
        }

        $assets = Get-AssetsFile -Project $file -Known $AssetsFiles

        if (-not $assets -or -not (Test-Path -LiteralPath $assets -PathType Leaf)) {
            continue
        }

        $graph = Get-Content -LiteralPath $assets -Raw | ConvertFrom-Json -AsHashtable
        $direct = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

        foreach ($framework in $graph['project']['frameworks'].Values) {
            if ($framework.Contains('dependencies')) {
                foreach ($name in $framework['dependencies'].Keys) { $null = $direct.Add($name) }
            }
        }

        foreach ($library in $graph['libraries'].GetEnumerator()) {
            $id, $version = $library.Key -split '/', 2

            if ($library.Value['type'] -ceq 'package' -and $Versions.ContainsKey($id)) {
                [pscustomobject]@{ Ecosystem = 'NuGet'; Project = $file; File = $assets; Id = $id; Version = $version; Direct = $direct.Contains($id) }
            }
        }
    }

    foreach ($folder in $NpmFolder) {
        $lock = Join-Path $folder 'package-lock.json'
        $direct = @(Get-NpmDirectDependency -Path (Join-Path $folder 'package.json'))
        # A lock file names its own folder's package by the empty key, which only a hashtable holds.
        $graph = Get-Content -LiteralPath $lock -Raw | ConvertFrom-Json -AsHashtable

        if ($graph.Contains('packages')) {
            foreach ($package in $graph['packages'].GetEnumerator()) {
                $id = $package.Key -replace '^.*node_modules/', ''

                if ($package.Key -and $Versions.ContainsKey($id) -and $package.Value.Contains('version')) {
                    [pscustomobject]@{ Ecosystem = 'npm'; Project = $folder; File = $lock; Id = $id; Version = "$($package.Value['version'])"; Direct = $direct -ccontains $id }
                }
            }
        }
    }
}

# Each package of the product a project resolved by an approximate match, where no source holds the version a dependency
# asks for and NuGet resolved a later one, as the project's assets file logs it. A project the restore wrote no assets
# file for resolves none.
function Get-ApproximatePackage {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Project,
        [Parameter(Mandatory)] [hashtable] $Versions,
        [Parameter(Mandatory)] [hashtable] $AssetsFiles
    )

    foreach ($file in $Project) {
        $assets = Get-AssetsFile -Project $file -Known $AssetsFiles

        if (-not $assets -or -not (Test-Path -LiteralPath $assets -PathType Leaf)) {
            continue
        }

        $graph = Get-Content -LiteralPath $assets -Raw | ConvertFrom-Json -AsHashtable

        foreach ($log in @(if ($graph.Contains('logs')) { $graph['logs'] })) {
            if ("$($log['code'])" -ceq 'NU1603' -and $Versions.ContainsKey("$($log['libraryId'])")) {
                [pscustomobject]@{ Project = $file; Id = "$($log['libraryId'])" }
            }
        }
    }
}

# Writes the NuGet configuration a pre-test restores with: the configuration NuGet reads for a folder, merged from each
# of its files as NuGet merges them, and the candidate's feed, to which each package the feed holds is mapped by its
# exact id, and only the feed. A consumer without a mapping keeps every other package on each source it enables.
function New-PreTestNuGetConfig {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Feed,
        [Parameter(Mandatory)] [string[]] $Id,
        [Parameter(Mandatory)] [string] $Target
    )

    $listed = @(& dotnet nuget config paths --working-directory $Path 2>&1 | ForEach-Object { "$_".Trim() })

    if ($LASTEXITCODE -ne 0) {
        throw "Listing the NuGet configuration files $Path restores with failed: $($listed -join "`n")"
    }

    $document = [xml]::new()
    $document.LoadXml('<configuration />')
    $configuration = $document.DocumentElement
    $taken = @{}
    $cleared = @{}

    # The files come closest first: an item a closer file gives wins, and a file's <clear /> ends a section's reading.
    foreach ($path in $listed | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) }) {
        $source = [xml]::new()
        $source.Load($path)
        $folder = Split-Path -Parent $path

        foreach ($section in @($source.DocumentElement.ChildNodes | Where-Object NodeType -EQ 'Element')) {
            $name = $section.LocalName

            if ($cleared[$name]) {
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
                $taken[$name] = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            }

            foreach ($item in $items | Select-Object -Skip ($clear + 1)) {
                if (-not $taken[$name].Add("$($item.LocalName)|$($item.GetAttribute('key'))|$($item.GetAttribute('name'))")) {
                    continue
                }

                $copy = $document.ImportNode($item, $true)
                $location = $copy.GetAttribute('value')
                $isPath = $name -in 'packageSources', 'fallbackPackageFolders' -or ($name -ceq 'config' -and $copy.GetAttribute('key') -in 'globalPackagesFolder', 'repositoryPath')
                $expanded = [Environment]::ExpandEnvironmentVariables($location)

                # NuGet reads a relative path from the folder of the file that gives it, so each is written in full.
                if ($isPath -and $location -and -not [System.IO.Path]::IsPathRooted($expanded) -and $expanded -notmatch '^[A-Za-z][A-Za-z0-9+.-]*://') {
                    $copy.SetAttribute('value', [System.IO.Path]::GetFullPath((Join-Path $folder $expanded)))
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

    $disabled = @($configuration.SelectNodes('disabledPackageSources/add') | Where-Object { $_.GetAttribute('value') -ieq 'true' } | ForEach-Object { $_.GetAttribute('key') })
    $mapping = $configuration.SelectSingleNode('packageSourceMapping')

    if (-not $mapping -or -not $mapping.SelectSingleNode('packageSource')) {
        # Mapping one source turns mapping on, so each source the consumer enables serves every package, as it did.
        if (-not $mapping) {
            $mapping = $configuration.AppendChild($document.CreateElement('packageSourceMapping'))
        }

        foreach ($source in $sources.SelectNodes('add') | Where-Object { $disabled -notcontains $_.GetAttribute('key') }) {
            $element = $mapping.AppendChild($document.CreateElement('packageSource'))
            $element.SetAttribute('key', $source.GetAttribute('key'))
            $pattern = $element.AppendChild($document.CreateElement('package'))
            $pattern.SetAttribute('pattern', '*')
        }
    }

    # An exact id mapped to another source too would let that source serve the package.
    foreach ($pattern in @($mapping.SelectNodes('packageSource/package') | Where-Object { $Id -contains $_.GetAttribute('pattern') })) {
        $source = $pattern.ParentNode
        $null = $source.RemoveChild($pattern)

        if (-not $source.SelectSingleNode('package')) {
            $null = $mapping.RemoveChild($source)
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

    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Target)
    $document.Save($Target)
}

# Runs a native command, and throws with what it wrote where it fails.
function Invoke-UpgradeStep {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Command, [string[]] $Argument = @())

    $output = @(& $Command @Argument 2>&1 | ForEach-Object { "$_" })

    if ($LASTEXITCODE -ne 0) {
        throw "$Name failed: $($output -join "`n")"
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
    PackageReference and a dependency a package.json installs. A version property the references read is replaced by
    each reference's own version, and its definition in a PropertyGroup removed once nothing reads it, unless the .NET
    SDK reads it to version the consumer's own build. It adds no package the consumer doesn't resolve and removes none,
    and it never changes a tool manifest. A packages.config that lists one of the product's packages is refused.

    It restores the solution whole and each other project that resolves one of the product's packages, as its own
    text, its lock file or its last restore's assets file shows, never in locked mode, rewriting every lock file, and
    installs each npm folder that keeps a package-lock.json. It pins each package of the product that a project or a
    folder reaches only through another and resolves at another version: with central package management through a
    PackageVersion in the central file the project takes its versions from, where the project evaluates none, turning
    transitive pinning on there; without it through a PackageReference in the project; and on npm through overrides.
    It restores again where it pinned one, and fails where a package of the product resolves to a version other than
    the release manifest's, where a project it pins is outside the consumer, and where a project keeps transitive
    pinning off. A restore that fails fails the command with the restore's own message. An npm folder that installs
    through a yarn.lock or a pnpm-lock.yaml, its own or its workspace's, is refused.

    With -Feed, each restore reads a NuGet configuration in the consumer's .sandbox: the configuration NuGet reads for
    the folder of the solution or the project it restores, merged from each of its files, and the feed, to which each
    package the feed holds is mapped by its exact id, and to no other source. A project of the solution that reads a
    configuration its solution's folder doesn't is refused. The restores take a package folder of their own,
    .sandbox/packages/<version>/<digest>, named for the feed's digests, and the command fails where a package of the
    feed a project resolves isn't the feed's file. The first restore takes NuGet's warnings as warnings, since the feed
    holds only the release's version of each of its packages and NuGet resolves it by an approximate match where a
    dependency asks for an earlier one, warning for a project without a lock file. The command pins each package it
    warned of, which clears the warning, and restores again with the consumer's own warning settings. npm installs each
    of the product's packages from its file in the feed, copied into a folder named for the feed's digests, pinning each
    package of the product a folder doesn't depend on directly before it installs.

    Returns each change it made, as the file and the change.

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

    $release = switch ($PSCmdlet.ParameterSetName) {
        'Release' {
            $read = Read-ReleaseManifest -Repository $Repository -Version $Version -Directory (Join-Path $work $Version)

            if (-not $read) {
                throw "The GitHub release v$Version of $Repository holds no release manifest."
            }

            $read
        }
        'Feed' {
            $Feed = & $resolve $Feed
            Read-FeedManifest -Feed $Feed -Repository $Repository -Version $Version
        }
        'Manifest' {
            $Manifest = & $resolve $Manifest
            Read-ManifestFile -Path $Manifest
        }
    }

    $source = if ($Manifest) { $Manifest } else { "$Repository $Version" }
    $versions = @{}

    foreach ($package in $release.packages.PSObject.Properties) {
        $versions[$package.Name] = "$($package.Value)"
    }

    $within = { param([string] $Item) $Item.StartsWith($Path + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) }

    foreach ($file in Find-ConsumerFile -Path $Path -Include 'packages.config') {
        $document = try { [xml][System.IO.File]::ReadAllText($file) } catch { throw "$file isn't XML: $($_.Exception.Message)" }
        $listed = @($document.SelectNodes('/packages/package') | ForEach-Object { $_.GetAttribute('id') } | Where-Object { $versions.ContainsKey($_) })

        if ($listed.Count -gt 0) {
            throw "$file lists $($listed -join ', '), and the upgrade command sets versions in MSBuild files alone."
        }
    }

    $solutions = @(if ($Solution) { & $resolve $Solution } else { Get-ChildItem -LiteralPath $Path -File | Where-Object { $_.Extension -in '.sln', '.slnx' } | ForEach-Object FullName })

    if ($solutions.Count -gt 1) {
        throw "$Path holds more than one solution: $(($solutions | ForEach-Object { Split-Path -Leaf $_ }) -join ', '). Name the one to restore with -Solution."
    }

    $msbuildFiles = @(Find-ConsumerFile -Path $Path -Include $script:MSBuildFiles)
    $npmFiles = @(Find-ConsumerFile -Path $Path -Include 'package.json')

    if ($solutions.Count -eq 0 -and @($msbuildFiles | Where-Object { [System.IO.File]::ReadAllText($_) -match '<(?:PackageVersion|PackageReference)\b' }).Count -gt 0) {
        throw "$Path holds no solution at its root to restore. Name the one to restore with -Solution."
    }

    # A folder installs through the nearest lock file at or above it within the consumer, as a workspace's member does
    # through its workspace's.
    foreach ($file in $npmFiles | Where-Object { @(Get-NpmDirectDependency -Path $_ | Where-Object { $versions.ContainsKey($_) }).Count -gt 0 }) {
        $folder = Split-Path -Parent $file

        while (-not (Test-Path -LiteralPath (Join-Path $folder 'package-lock.json') -PathType Leaf)) {
            $other = @('yarn.lock', 'pnpm-lock.yaml' | Where-Object { Test-Path -LiteralPath (Join-Path $folder $_) -PathType Leaf })

            if ($other.Count -gt 0) {
                throw "$folder keeps $($other[0]), and the upgrade command installs with npm alone."
            }

            if (-not (& $within $folder)) {
                break
            }

            $folder = Split-Path -Parent $folder
        }
    }

    # The solution's projects, and each other project that resolves one of the product's packages.
    $projects = @(if ($solutions.Count -eq 1) { Get-SolutionProject -Solution $solutions[0] })
    $others = @(Find-ConsumerFile -Path $Path -Include $script:ProjectFiles | Where-Object { $projects -notcontains $_ -and (Test-ProductProject -Project $_ -Versions $versions) })
    $restoreArguments = @('--force-evaluate', '-p:RestoreLockedMode=false', '-nodeReuse:false')
    $configFor = @{}
    $specs = $versions.Clone()
    $feedPackages = @(if ($Feed) { Get-PackageInventory -Directory $Feed })

    if ($Feed) {
        # What a pre-test restores and installs lives in folders named for the feed's digests, so a candidate cut again
        # under the same version is read afresh.
        $key = (Get-FileHash -LiteralPath (Join-Path $Feed 'SHA256SUMS') -Algorithm SHA256).Hash.Substring(0, 16).ToLowerInvariant()
        $feedWork = Join-Path $work $Version $key
        $packagesFolder = Join-Path $Path '.sandbox' 'packages' $Version $key
        $restoreArguments += '--packages', $packagesFolder
        $nugetIds = @($feedPackages | Where-Object Ecosystem -ceq 'NuGet' | ForEach-Object Id)

        # Each restore reads a configuration merged for its own folder, and a solution's projects each read the one its
        # folder's merged into.
        if ($nugetIds.Count -gt 0) {
            if ($solutions.Count -eq 1) {
                $solutionChain = @(Get-NuGetConfigChain -Folder (Split-Path -Parent $solutions[0]))

                foreach ($project in $projects) {
                    $chain = @(Get-NuGetConfigChain -Folder (Split-Path -Parent $project))

                    if (($chain -join "`n") -cne ($solutionChain -join "`n")) {
                        $named = { param([string[]] $Files) if ($Files.Count -gt 0) { $Files -join ', ' } else { 'none' } }
                        throw "$project reads the NuGet configuration files $(& $named $chain), where its solution's folder reads $(& $named $solutionChain), and a pre-test restores the solution with one configuration."
                    }
                }
            }

            $configs = [System.Collections.Generic.Dictionary[string, string]]::new()

            foreach ($target in @($solutions) + $others) {
                $folder = Split-Path -Parent $target
                $chain = @(Get-NuGetConfigChain -Folder $folder) -join "`n"

                if (-not $configs.ContainsKey($chain)) {
                    $config = Join-Path $feedWork $(if ($configs.Count -eq 0) { 'nuget.config' } else { "nuget-$($configs.Count + 1).config" })
                    New-PreTestNuGetConfig -Path $folder -Feed $Feed -Id $nugetIds -Target $config
                    $configs[$chain] = $config
                }

                $configFor[$target] = $configs[$chain]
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

    $npmFolders = @($npmFiles | ForEach-Object { Split-Path -Parent $_ } | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'package-lock.json') -PathType Leaf })

    # A candidate's package reaches the packages it depends on from the feed alone, so each npm folder that resolves the
    # product pins each of the feed's packages it doesn't depend on directly before it installs.
    if ($Feed) {
        $feedNpm = @($feedPackages | Where-Object Ecosystem -ceq 'npm' | ForEach-Object Id | Sort-Object -Unique)

        foreach ($folder in $npmFolders) {
            $direct = @(Get-NpmDirectDependency -Path (Join-Path $folder 'package.json'))
            $uses = @($direct | Where-Object { $versions.ContainsKey($_) }).Count -gt 0 -or @(Get-ResolvedPackage -Project @() -NpmFolder $folder -Versions $versions -AssetsFiles @{}).Count -gt 0
            $ids = @($feedNpm | Where-Object { $direct -cnotcontains $_ })

            if ($uses -and $ids.Count -gt 0) {
                Add-NpmOverride -Path (Join-Path $folder 'package.json') -Specs $specs -Id $ids
            }
        }
    }

    $restore = {
        param([string[]] $Extra = @())

        foreach ($target in @($solutions) + $others) {
            $config = @(if ($configFor.ContainsKey($target)) { '--configfile', $configFor[$target] })
            Invoke-UpgradeStep -Name "Restoring $(Split-Path -Leaf $target)" -Command 'dotnet' -Argument (@('restore', $target) + $restoreArguments + $config + $Extra)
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
    # against a feed takes that warning as a warning, and the pins that follow clear it.
    & $restore @(if ($Feed) { '-p:TreatWarningsAsErrors=false', '-p:WarningsAsErrors=' })
    & $install
    $restored = @($projects) + $others
    $assetsFiles = @{}
    $resolved = @(Get-ResolvedPackage -Project $restored -NpmFolder $npmFolders -Versions $versions -AssetsFiles $assetsFiles)
    $approximate = @(if ($Feed) { Get-ApproximatePackage -Project $restored -Versions $versions -AssetsFiles $assetsFiles | ForEach-Object { "$($_.Project)|$($_.Id)" } })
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
                throw "$($group.Name) is outside $Path, and it reaches $($ids -join ', ') through another package at another version."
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
                throw "Transitive pinning stays off for $($entry.Project) after $file turns it on, so the command can't pin $($entry.Ids -join ', ') for it."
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

    $final = @(Get-ResolvedPackage -Project $restored -NpmFolder $npmFolders -Versions $versions -AssetsFiles $assetsFiles)
    $differing = @($final | Where-Object { $_.Version -cne $versions[$_.Id] })

    if ($differing.Count -gt 0) {
        throw "After restoring, $(($differing | ForEach-Object { "$($_.File) resolves $($_.Id) $($_.Version), where $source gives $($versions[$_.Id])" }) -join '; ')."
    }

    # Each of a candidate's NuGet packages a project resolves is the feed's file, which NuGet keeps in the package folder.
    if ($Feed) {
        $digests = @{}

        foreach ($package in $feedPackages | Where-Object Ecosystem -ceq 'NuGet') {
            $digests[$package.Id] = (Get-FileHash -LiteralPath $package.Path -Algorithm SHA256).Hash
        }

        $foreign = @(foreach ($package in $final | Where-Object { $_.Ecosystem -ceq 'NuGet' -and $digests.ContainsKey($_.Id) }) {
                $id = $package.Id.ToLowerInvariant()
                $version = $package.Version.ToLowerInvariant()
                $kept = Join-Path $packagesFolder $id $version "$id.$version.nupkg"

                if (-not (Test-Path -LiteralPath $kept -PathType Leaf) -or (Get-FileHash -LiteralPath $kept -Algorithm SHA256).Hash -cne $digests[$package.Id]) {
                    "$($package.File) resolves $($package.Id) $($package.Version), which isn't the feed's package"
                }
            })

        if ($foreign.Count -gt 0) {
            throw "After restoring, $(($foreign | Select-Object -Unique) -join '; ')."
        }
    }
}

Export-ModuleMember -Function Update-ProductRelease
