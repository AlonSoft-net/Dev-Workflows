# The release pass: a release's packages packed at the versions its comparison pass decided, the rebuilds of the
# packages it carries forward dropped, and its release manifest merged from every pack job's decisions.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'Versions.psm1')
Import-Module (Join-Path $PSScriptRoot 'Packages.psm1')
Import-Module (Join-Path $PSScriptRoot 'Upgrade.psm1')

# The fields of a package.json a consumer's install reads the package's dependencies from.
$script:DependencyFields = 'dependencies', 'peerDependencies', 'optionalDependencies'

# A pack job's versions, read from the package-versions.json its comparison pass wrote: each package's version, by id.
function Read-PackageVersionFile {
    param([Parameter(Mandatory)] [string] $Path)

    try {
        $document = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json
        $versions = [ordered]@{}

        foreach ($package in $document.packages.PSObject.Properties) {
            $versions[$package.Name] = "$($package.Value)"
        }

        if ($versions.Count -eq 0) {
            throw 'it lists no package'
        }

        $versions
    }
    catch {
        throw "The pack job's versions in $Path can't be read: $($_.Exception.Message)"
    }
}

# Items in the ordinal order of the key each gives, which no culture changes.
function Sort-ByOrdinalKey {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Item, [Parameter(Mandatory)] [scriptblock] $Key)

    [System.Linq.Enumerable]::ToArray([System.Linq.Enumerable]::OrderBy($Item, [Func[object, string]] $Key, [StringComparer]::Ordinal))
}

# Text written into an MSBuild file: MSBuild's special characters escaped as MSBuild reads them, then XML-escaped.
function ConvertTo-MSBuildText {
    param([Parameter(Mandatory)] [string] $Value)

    $escaped = [regex]::Replace($Value, '[%$@;?*'']', { param($match) '%{0:X2}' -f [int][char]$match.Value })
    [System.Security.SecurityElement]::Escape($escaped)
}

# Writes the MSBuild file that packs each .NET project of a release at the version its pack job's comparison pass
# decided, and returns the MSBuild arguments that have MSBuild read the file: after each project's
# Directory.Build.targets, and in a multi-targeted project's outer build, which packs it. Under a pre-release, a project
# reference packs as a dependency on its project's version exactly. A packable project's pack fails where its package
# isn't among the versions, or where its id or its version is set again after the file.
function Write-PackageVersionFile {
    param(
        [Parameter(Mandatory)] [string] $Decisions,
        [Parameter(Mandatory)] [string] $Versions,
        [Parameter(Mandatory)] [string] $Path
    )

    $ErrorActionPreference = 'Stop'
    $product = (Read-PackageDecision -Path $Decisions).Version
    $listed = Read-PackageVersionFile -Path $Versions
    # .NET reads a relative path from the process's directory, so the path is resolved from PowerShell's location.
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    # Each package's version, given to the project whose package id names it.
    $versionGroups = @(
        foreach ($id in $listed.Keys) {
            "<PropertyGroup Condition=`"'`$(DevWorkflowsPackageId)' == '$(ConvertTo-MSBuildText $id)'`">"
            "  <DevWorkflowsPackageVersion>$(ConvertTo-MSBuildText $listed[$id])</DevWorkflowsPackageVersion>"
            '</PropertyGroup>'
        }

        "<PropertyGroup Condition=`"'`$(DevWorkflowsPackageVersion)' != ''`">"
        '  <Version>$(DevWorkflowsPackageVersion)</Version>'
        '  <PackageVersion>$(DevWorkflowsPackageVersion)</PackageVersion>'
        '</PropertyGroup>'
    )

    # A project's package id is its PackageId, or the assembly name NuGet's pack falls back to, or its project's name. A
    # multi-targeted project's outer build reads the file before its Directory.Build.targets, so an initial target reads
    # its id again once its evaluation is final, before any other target runs.
    $lines = @(
        '<Project InitialTargets="DevWorkflowsSetOuterPackageVersion">'
        "  <!-- Each package's version in $(ConvertTo-MSBuildText $product), as its pack job's comparison pass decided it. -->"
        '  <PropertyGroup>'
        '    <DevWorkflowsPackageId>$(PackageId)</DevWorkflowsPackageId>'
        "    <DevWorkflowsPackageId Condition=`"'`$(DevWorkflowsPackageId)' == ''`">`$(AssemblyName)</DevWorkflowsPackageId>"
        "    <DevWorkflowsPackageId Condition=`"'`$(DevWorkflowsPackageId)' == ''`">`$(MSBuildProjectName)</DevWorkflowsPackageId>"
        "    <DevWorkflowsProductVersion>$(ConvertTo-MSBuildText $product)</DevWorkflowsProductVersion>"
        '  </PropertyGroup>'

        $versionGroups | ForEach-Object { "  $_" }
        "  <Target Name=`"DevWorkflowsSetOuterPackageVersion`" Condition=`"'`$(IsCrossTargetingBuild)' == 'true'`">"
        '    <PropertyGroup>'
        '      <DevWorkflowsPackageId>$(PackageId)</DevWorkflowsPackageId>'
        '      <DevWorkflowsPackageVersion></DevWorkflowsPackageVersion>'
        '    </PropertyGroup>'
        $versionGroups | ForEach-Object { "    $_" }
        '  </Target>'
        "  <Target Name=`"DevWorkflowsPinProjectReferences`" AfterTargets=`"_GetProjectReferenceVersions`" Condition=`"`$(DevWorkflowsProductVersion.Contains('-'))`">"
        '    <ItemGroup>'
        "      <_ProjectReferencesWithVersions Condition=`"'%(_ProjectReferencesWithVersions.ProjectVersion)' != '' and !`$([System.String]::Copy('%(_ProjectReferencesWithVersions.ProjectVersion)').StartsWith('['))`">"
        '        <ProjectVersion>[%(_ProjectReferencesWithVersions.ProjectVersion)]</ProjectVersion>'
        '      </_ProjectReferencesWithVersions>'
        '    </ItemGroup>'
        '  </Target>'
        "  <Target Name=`"DevWorkflowsCheckPackageVersion`" BeforeTargets=`"GenerateNuspec`" Condition=`"'`$(IsPackable)' == 'true'`">"
        "    <Error Condition=`"'`$(DevWorkflowsPackageVersion)' == ''`" Text=`"`$(DevWorkflowsPackageId) isn't among the packages its pack job's comparison pass decided, so the release pass has no version to pack it at.`" />"
        "    <Error Condition=`"'`$(DevWorkflowsPackageVersion)' != '' and '`$(PackageId)' != '`$(DevWorkflowsPackageId)'`" Text=`"`$(MSBuildProjectName) packs as `$(PackageId), an id set after the release pass read it as `$(DevWorkflowsPackageId).`" />"
        "    <Error Condition=`"'`$(DevWorkflowsPackageVersion)' != '' and '`$(PackageVersion)' != '`$(DevWorkflowsPackageVersion)'`" Text=`"`$(PackageId) packs at `$(PackageVersion), a version set after the release pass gave it `$(DevWorkflowsPackageVersion).`" />"
        '  </Target>'
        '</Project>'
    )

    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
    [System.IO.File]::WriteAllText($Path, (($lines -join "`n") + "`n"))
    "-p:CustomAfterDirectoryBuildTargets=$Path"
    "-p:CustomAfterMicrosoftCommonCrossTargetingTargets=$Path"
}

# Sets each package.json under a folder that names one of a release's packages to the package's version in its pack
# job's comparison pass, and each of its dependencies on the release's packages to that package's version: exactly
# under a pre-release, and with ^ from the stable release on. Keeps each file's text otherwise, and returns each
# change.
function Set-PackageJsonVersion {
    param(
        [Parameter(Mandatory)] [string] $Decisions,
        [Parameter(Mandatory)] [string] $Versions,
        [Parameter(Mandatory)] [string] $Path
    )

    $ErrorActionPreference = 'Stop'
    $product = (Read-PackageDecision -Path $Decisions).Version
    $listed = Read-PackageVersionFile -Path $Versions
    # npm compares package names by case, where the versions file's map doesn't.
    [string[]] $ids = @($listed.Keys)
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    foreach ($file in Find-ConsumerFile -Path $Path -Include 'package.json') {
        $read = Read-ConsumerFile -Path $file
        $text = $read.Text
        $manifest = try { $text | ConvertFrom-Json -AsHashtable } catch { throw "$file isn't JSON: $($_.Exception.Message)" }

        $named = $manifest -is [System.Collections.IDictionary] -and $manifest.Contains('name') -and $manifest['name'] -is [string]

        if (-not $named -or $ids -cnotcontains $manifest['name']) {
            continue
        }

        $root = $text.IndexOf('{')
        $version = $listed[$manifest['name']]

        if (-not $manifest.Contains('version') -or "$($manifest['version'])" -cne $version) {
            $text = Set-JsonMember -Text $text -Open $root -Name 'version' -Value (ConvertTo-Json -InputObject $version)
            [pscustomobject]@{ File = $file; Change = "sets its version to $version" }
        }

        foreach ($field in $script:DependencyFields) {
            if (-not $manifest.Contains($field) -or $manifest[$field] -isnot [System.Collections.IDictionary]) {
                continue
            }

            foreach ($dependency in @($manifest[$field].Keys | Where-Object { $ids -ccontains $_ })) {
                $spec = if ($product.Contains('-')) { $listed[$dependency] } else { "^$($listed[$dependency])" }

                if ("$($manifest[$field][$dependency])" -ceq $spec) {
                    continue
                }

                $object = Find-JsonMember -Text $text -Open $root -Name $field
                $text = Set-JsonMember -Text $text -Open $object.Start -Name $dependency -Value (ConvertTo-Json -InputObject $spec)
                [pscustomobject]@{ File = $file; Change = "sets $dependency in $field to $spec" }
            }
        }

        if ($text -cne $read.Text) {
            Write-ConsumerFile -File $read -Text $text
        }
    }
}

# Removes from a pack's folder each package its pack job's comparison pass carries forward, with the symbol package
# beside it, since the rebuild has the published package's id and version with other bytes. Returns each package
# removed.
function Remove-CarriedForwardPackage {
    param(
        [Parameter(Mandatory)] [string] $Decisions,
        [Parameter(Mandatory)] [string] $Directory
    )

    $ErrorActionPreference = 'Stop'
    $carried = @((Read-PackageDecision -Path $Decisions).Decisions | Where-Object { -not $_.Published })

    foreach ($package in Get-PackageInventory -Directory $Directory) {
        if (-not ($carried | Where-Object { $_.Id -eq $package.Id -and $_.Version -ceq $package.Version })) {
            continue
        }

        Remove-Item -LiteralPath $package.Path -Force
        $symbols = [System.IO.Path]::ChangeExtension($package.Path, '.snupkg')

        if ($package.Ecosystem -eq 'NuGet' -and (Test-Path -LiteralPath $symbols -PathType Leaf)) {
            Remove-Item -LiteralPath $symbols -Force
        }

        [pscustomobject]@{ Id = $package.Id; Version = $package.Version; File = $package.Path }
    }
}

# The problems with the packages in a folder against a release's decisions: the folder holds exactly the packages the
# release publishes, each at its version, and each of their dependencies on the release's packages names that
# package's version, exactly under a pre-release and as a floor from the stable release on, but for a NuGet package's
# declared pin, which stays exact, and no stable package depends on a pre-release.
function Test-ReleasePackage {
    param(
        [Parameter(Mandatory)] [string] $Directory,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [object[]] $Decision
    )

    $decided = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)

    foreach ($item in $Decision) {
        $decided[$item.Id] = $item
    }

    $held = @(Get-PackageInventory -Directory $Directory)
    $held = @(Sort-ByOrdinalKey -Item $held -Key { param($package) "$($package.Id)`n$($package.Version)" })

    foreach ($group in $held | Group-Object -Property { "$($_.Id)".ToLowerInvariant() } | Where-Object Count -GT 1) {
        "holds $($group.Group[0].Id) in $($group.Count) files"
    }

    foreach ($package in $held) {
        $item = if ($decided.ContainsKey($package.Id)) { $decided[$package.Id] }
        $of = "$($package.Id) $($package.Version)"

        if (-not $item) {
            "holds $of, which no pack job decided"
            continue
        }

        if ($package.Version -cne $item.Version) {
            "holds $of, where its pack job decided $($item.Version)"
            continue
        }

        if (-not $item.Published) {
            "holds $of, which the release carries forward from its own release"
            continue
        }

        foreach ($dependency in $package.Ranges | Where-Object { $decided.ContainsKey($_.Id) }) {
            $on = $decided[$dependency.Id].Version
            $nuGet = $package.Ecosystem -eq 'NuGet'
            $preRelease = $Version.Contains('-')
            $pinned = $nuGet -and @($item.DeclaredPins) -contains $dependency.Id
            [string[]] $expected = if ($nuGet -and ($preRelease -or $pinned)) { "[$on]" }
            elseif ($nuGet) { $on, "[$on, )" }
            elseif ($preRelease) { $on }
            else { "^$on" }

            if ($expected -cnotcontains $dependency.Range) {
                $declared = if (-not $nuGet -or $preRelease) { '' }
                elseif ($pinned) { ', a pin its comparison build declared' }
                else { ', a floor its comparison build declared' }
                "$of depends on $($dependency.Id) at '$($dependency.Range)', where the release gives it as '$($expected[0])'$declared"
            }

            if (-not $package.Version.Contains('-') -and $on.Contains('-')) {
                "$of, a stable package, depends on the pre-release $($dependency.Id) $on"
            }
        }
    }

    foreach ($item in $Decision | Where-Object { $_.Published -and -not ($held | Where-Object Id -EQ $_.Id) }) {
        "lacks $($item.Id) $($item.Version), which the release publishes"
    }
}

# Writes a release's release manifest beside the packages it publishes, merged from every pack job's decisions under a
# folder, once the decisions stand together and the packages' folder holds exactly the packages they publish, each with
# the dependencies the release's versions give it. Returns the release manifest's path.
function New-ReleaseManifest {
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [ValidatePattern('^[0-9a-f]{40}$')] [string] $Commit,
        [Parameter(Mandatory)] [string] $Decisions,
        [Parameter(Mandatory)] [string] $Packages
    )

    $ErrorActionPreference = 'Stop'
    $Decisions = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Decisions)
    $Packages = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Packages)
    $files = @(Get-ChildItem -LiteralPath $Decisions -File -Recurse -Filter 'package-decisions.json' | Sort-Object -Property FullName)

    if ($files.Count -eq 0) {
        throw "$Decisions holds no package-decisions.json of a pack job."
    }

    $parts = @(foreach ($file in $files) { Read-PackageDecision -Path $file.FullName })
    $first = $parts[0]

    foreach ($part in $parts) {
        if ($part.Decisions.Count -eq 0) {
            throw "The pack job's decisions in $($part.Path) list no package."
        }

        foreach ($item in $part.Decisions | Where-Object { $_.Published -and $_.Version -cne $part.Version }) {
            $gives = "$($item.Id) at $($item.Version), where a release publishes each package at its own version, $($part.Version)"
            throw "The pack job's decisions in $($part.Path) publish $gives."
        }
    }

    foreach ($part in $parts | Select-Object -Skip 1) {
        $labels = [ordered]@{ Version = 'version'; Baseline = 'baseline'; BaselineManifest = "baseline's release manifest"; Algorithm = 'algorithm' }

        foreach ($name in $labels.Keys) {
            if ("$($part.$name)" -cne "$($first.$name)") {
                $gives = "the $($labels[$name]) '$($first.$name)' and '$($part.$name)'"
                throw "The pack jobs' decisions in $($first.Path) and $($part.Path) give $gives."
            }
        }
    }

    $decided = @($parts | ForEach-Object Decisions)
    $baseline = if ($first.Baseline) { [pscustomobject]@{ version = $first.Baseline } }
    $problems = @(Test-PackageDecision -Decision $decided -Version $first.Version -Baseline $baseline)

    if ($problems.Count -gt 0) {
        throw "The pack jobs' decisions can't stand together: $($problems -join '; ')."
    }

    $problems = @(Test-ReleasePackage -Directory $Packages -Version $first.Version -Decision $decided)

    if ($problems.Count -gt 0) {
        throw "$Packages $($problems -join '; ')."
    }

    $path = Join-Path $Packages 'release-manifest.json'

    if (Test-Path -LiteralPath $path) {
        throw "$Packages holds a release-manifest.json already."
    }

    $versions = [ordered]@{}
    $fingerprints = [ordered]@{}

    foreach ($item in Sort-ByOrdinalKey -Item $decided -Key { param($decision) $decision.Id }) {
        $versions[$item.Id] = $item.Version
        $fingerprints[$item.Id] = $item.Fingerprint
    }

    # The baseline the decisions were made against, as its version and its release manifest's digest, which is null
    # where that release holds none. The baseline is null where no release is below this one.
    $recordedBaseline = if ($first.Baseline) {
        [ordered]@{ version = $first.Baseline; manifest = $(if ($first.BaselineManifest) { $first.BaselineManifest }) }
    }
    $manifest = [ordered]@{
        manifest     = 1
        repository   = $Repository
        version      = $first.Version
        commit       = $Commit
        baseline     = $recordedBaseline
        packages     = $versions
        fingerprints = [ordered]@{ algorithm = $first.Algorithm; packages = $fingerprints }
    }
    [System.IO.File]::WriteAllText($path, (($manifest | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n")
    $written = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -NoEnumerate
    $problems = @(Test-ReleaseManifest -Manifest $written -Repository $Repository -Version $first.Version)

    if ($problems.Count -gt 0) {
        Remove-Item -LiteralPath $path -Force
        throw "The release manifest merged from the pack jobs' decisions $($problems -join ', ')."
    }

    $path
}

Export-ModuleMember -Function Write-PackageVersionFile, Set-PackageJsonVersion, Remove-CarriedForwardPackage, New-ReleaseManifest
