#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs the cases of the actions' scripts.

.DESCRIPTION
Each case runs its subject for real against values or files made for it, and names what it found wrong. The script
writes each case's result and returns one line for each problem, so the gate can fail on them.
#>

[CmdletBinding()]
param(
    # The cases it runs, by wildcard patterns of their names; every case unless named.
    [string[]] $Case = @(),

    # The cases it leaves out, by wildcard patterns of their names.
    [string[]] $Except = @(),

    # Returns the names of the cases it would run, and runs none.
    [switch] $List
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Loads the type of Invoke-RestMethod's failure, which the stand-ins throw, before PowerShell's startup has loaded it.
Import-Module Microsoft.PowerShell.Utility

$root = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path $root '.sandbox' 'tmp' "tests-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Force -Path $scratch
$pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
# The commit a test project's release workflow calls Dev-Workflows' actions at.
$TestActionCommit = '0123456789abcdef0123456789abcdef01234567'
$release = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
# Writes a NuGet package holding only its nuspec, of an id, a version and the packages it depends on at that version,
# and returns its path.
function New-TestNuGetPackage {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Id, [Parameter(Mandatory)] [string] $Version, [string[]] $Dependency = @())

    $null = New-Item -ItemType Directory -Force -Path $Directory
    $path = Join-Path $Directory "$Id.$Version.nupkg"
    $archive = [System.IO.Compression.ZipFile]::Open($path, 'Create')

    try {
        $writer = [System.IO.StreamWriter]::new($archive.CreateEntry("$Id.nuspec").Open())
        $entries = @($Dependency | ForEach-Object { '<dependency id="{0}" version="{1}" />' -f $_, $Version })
        $dependencies = if ($entries) { "<dependencies><group>$($entries -join '')</group></dependencies>" } else { '' }
        $writer.Write("<?xml version=`"1.0`"?><package xmlns=`"http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd`"><metadata><id>$Id</id><version>$Version</version>$dependencies</metadata></package>")
        $writer.Dispose()
    }
    finally {
        $archive.Dispose()
    }

    $path
}
# Writes an npm package holding only its package.json, of a name and a version, and returns its path, named as npm pack
# names it.
function New-TestNpmPackage {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Id, [Parameter(Mandatory)] [string] $Version)

    $null = New-Item -ItemType Directory -Force -Path $Directory
    $path = Join-Path $Directory "$($Id.TrimStart('@').Replace('/', '-'))-$Version.tgz"
    $tarball = [System.IO.File]::Create($path)
    $gzip = [System.IO.Compression.GZipStream]::new($tarball, [System.IO.Compression.CompressionMode]::Compress)
    $tar = [System.Formats.Tar.TarWriter]::new($gzip)

    try {
        $entry = [System.Formats.Tar.PaxTarEntry]::new([System.Formats.Tar.TarEntryType]::RegularFile, 'package/package.json')
        $entry.DataStream = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes("{ `"name`": `"$Id`", `"version`": `"$Version`" }"))
        $tar.WriteEntry($entry)
    }
    finally {
        $tar.Dispose()
        $gzip.Dispose()
        $tarball.Dispose()
    }

    $path
}
# Writes a checkout's dev-workflows.json, and the release workflow the install command renders from it, its actions
# called at the test's commit.
function Set-TestProjectFile {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Text)

    Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1')
    [System.IO.File]::WriteAllText((Join-Path $Path 'dev-workflows.json'), $Text)
    $project = ConvertFrom-ProjectFile -Text $Text -Repository sample-org/sample
    $template = [System.IO.File]::ReadAllText((Join-Path $root 'templates' 'release.yml'))
    $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
    $workflows = Join-Path $Path '.github' 'workflows'
    $null = New-Item -ItemType Directory -Force -Path $workflows
    [System.IO.File]::WriteAllText((Join-Path $workflows 'release.yml'), (Get-ReleaseWorkflowText -Template $template -Project $project -Version $version -Commit $TestActionCommit))
}
# Reads a test package's id and version from its own manifest: a NuGet package's nuspec, or an npm package's
# package.json.
function Read-TestPackage {
    param([Parameter(Mandatory)] [string] $Path)

    if ($Path.EndsWith('.tgz')) {
        $stream = [System.IO.File]::OpenRead($Path)

        try {
            $tar = [System.Formats.Tar.TarReader]::new([System.IO.Compression.GZipStream]::new($stream, [System.IO.Compression.CompressionMode]::Decompress))

            while ($entry = $tar.GetNextEntry()) {
                if ($entry.Name -ceq 'package/package.json') {
                    $manifest = [System.IO.StreamReader]::new($entry.DataStream).ReadToEnd() | ConvertFrom-Json
                    return [pscustomobject]@{ Id = $manifest.name; Version = $manifest.version }
                }
            }
        }
        finally {
            $stream.Dispose()
        }

        throw "$Path holds no package/package.json."
    }

    $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)

    try {
        $nuspec = @($archive.Entries | Where-Object { $_.FullName -like '*.nuspec' })[0]
        $reader = [System.IO.StreamReader]::new($nuspec.Open())
        $xml = [xml] $reader.ReadToEnd()
        $reader.Dispose()
        [pscustomobject]@{ Id = $xml.package.metadata.id; Version = $xml.package.metadata.version }
    }
    finally {
        $archive.Dispose()
    }
}
# Writes the release manifest of a release of a version that publishes every package a folder holds, decided against no
# earlier release, beside them, and returns its path.
function New-TestReleaseManifest {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Version)

    $ids = [string[]] @(Get-ChildItem -LiteralPath $Directory -File | Where-Object { $_.Extension -in '.nupkg', '.tgz' } | ForEach-Object { (Read-TestPackage -Path $_.FullName).Id })
    [Array]::Sort($ids, [StringComparer]::Ordinal)
    $packages = [ordered]@{}
    $fingerprints = [ordered]@{}
    foreach ($id in $ids) { $packages[$id] = $Version; $fingerprints[$id] = "sha256:$('0' * 64)" }
    $fields = [ordered]@{ manifest = 1; repository = 'sample-org/sample'; version = $Version; commit = '0' * 40; baseline = $null; packages = $packages; fingerprints = [ordered]@{ algorithm = 2; packages = $fingerprints } }
    $path = Join-Path $Directory 'release-manifest.json'
    [System.IO.File]::WriteAllText($path, ($fields | ConvertTo-Json -Depth 5) + "`n")
    $path
}
# Stands in for every registry this process reads, until Disable-TestRegistry. An address a package was added at answers
# with its listing or its file, each NuGet server named answers its service index, and every other address answers not
# found. An address under a prefix Authorization names answers 401 to a request without the Authorization header it
# gives. Each read, and each wait between a lookup's tries, is recorded in $global:TestRegistry, on a clock that moves by
# those waits alone. A NuGet server's index names its publish resource, and a symbols publish resource unless it's
# GitHub's.
# With -Publishing, npm, dotnet nuget push and a push to a NuGet server's publish resource publish too: each puts the
# package it's given at the registry it names, as Add-TestRegistryPackage does, an npm package under the tag it's
# published with, and each records its call in Calls. A registry that holds the version answers a conflict. One that
# Conflicts names answers a conflict without holding the version, and one that Drops names takes the package and holds
# nothing. npm's publish fails where NpmFails says so, and leaves its tag out of the listing where HidesTags says so, as
# a listing that hasn't caught up does. npm dist-tag rm removes a tag unless TagRemovalFails says so, and npm --version
# answers NpmVersion.
function Enable-TestRegistry {
    param([string[]] $NuGetServer = @(), [hashtable] $Authorization = @{}, [switch] $Publishing)

    if (Test-Path -LiteralPath Variable:\global:TestRegistry) {
        throw 'The stand-in registries are enabled already: a case before this one left them.'
    }

    $global:TestRegistry = @{ Servers = $NuGetServer; Authorization = $Authorization; Held = @{}; Reads = [System.Collections.Generic.List[string]]::new(); Waits = [System.Collections.Generic.List[int]]::new(); Now = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc); Calls = [System.Collections.Generic.List[string]]::new(); Conflicts = @(); Drops = @(); NpmFails = $false; HidesTags = $false; TagRemovalFails = $false; NpmVersion = '11.21.0'; Publishing = [bool] $Publishing }

    function global:Invoke-RestMethod {
        param([string] $Uri, [hashtable] $Headers, [string] $OutFile)
        $state = $global:TestRegistry
        $state.Reads.Add($Uri)
        $sent = if ($Headers) { "$($Headers['Authorization'])" } else { '' }

        foreach ($prefix in $state.Authorization.Keys) {
            if ($Uri.StartsWith($prefix, [System.StringComparison]::Ordinal) -and $sent -cne $state.Authorization[$prefix]) {
                throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 401 (Unauthorized).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Unauthorized))
            }
        }

        if ($state.Servers -ccontains $Uri) {
            $base = $Uri -replace 'index\.json$', ''
            $resources = @([pscustomobject]@{ '@id' = "${base}package/"; '@type' = 'PackageBaseAddress/3.0.0' }, [pscustomobject]@{ '@id' = "${base}publish/"; '@type' = 'PackagePublish/2.0.0' })
            if ($Uri -notlike 'https://nuget.pkg.github.com/*') { $resources += [pscustomobject]@{ '@id' = "${base}symbols/"; '@type' = 'SymbolPackagePublish/4.9.0' } }
            return [pscustomobject]@{ resources = $resources }
        }
        if (-not $state.Held.ContainsKey($Uri)) { throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 404 (Not Found).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound)) }
        if (-not $OutFile) { return $state.Held[$Uri] }
        [System.IO.File]::Copy($state.Held[$Uri], $OutFile)
    }
    function global:Start-Sleep { param([int] $Seconds) $global:TestRegistry.Waits.Add($Seconds); $global:TestRegistry.Now = $global:TestRegistry.Now.AddSeconds($Seconds) }
    function global:Get-Date { $global:TestRegistry.Now }

    if (-not $Publishing) {
        return
    }

    # Whether a destination holds a version, by the listing it answers.
    function global:Test-TestRegistryHolds {
        param([string] $Destination, [string] $Id, [string] $Version, [string] $Ecosystem)
        $held = $global:TestRegistry.Held

        if ($Ecosystem -ceq 'npm') {
            $document = "$Destination$($Id.Replace('/', '%2F'))"
            return $held.ContainsKey($document) -and [bool] $held[$document].versions.PSObject.Properties[$Version]
        }

        $base = if ($Destination -ceq 'https://api.nuget.org/v3/index.json') { 'https://api.nuget.org/v3-flatcontainer/' } else { $Destination -replace 'index\.json$', 'package/' }
        $listing = "$base$($Id.ToLowerInvariant())/index.json"
        $held.ContainsKey($listing) -and @($held[$listing].versions) -ccontains $Version.ToLowerInvariant()
    }

    function global:npm {
        $state = $global:TestRegistry
        $global:LASTEXITCODE = 0
        $at = [array]::IndexOf($args, '--userconfig')
        $shown = for ($index = 0; $index -lt $args.Count; $index++) { if ("$($args[$index])".EndsWith('.tgz')) { Split-Path -Leaf $args[$index] } elseif ($at -ge 0 -and $index -eq $at + 1) { '<userconfig>' } else { "$($args[$index])" } }
        $state.Calls.Add("npm $($shown -join ' ')")
        if ($args[0] -ceq '--version') { return $state.NpmVersion }
        $registry = $args[[array]::IndexOf($args, '--registry') + 1]

        if ($args[0] -ceq 'publish') {
            if ($state.NpmFails) { $global:LASTEXITCODE = 1; return 'npm ERR! code E503' }
            $package = Read-TestPackage -Path $args[1]

            if ((Test-TestRegistryHolds -Destination $registry -Id $package.Id -Version $package.Version -Ecosystem npm) -or $state.Conflicts -ccontains $registry) {
                $global:LASTEXITCODE = 1
                return 'npm ERR! code EPUBLISHCONFLICT', "npm ERR! cannot publish over the previously published versions: $($package.Version)."
            }

            if ($state.Drops -cnotcontains $registry) { Add-TestRegistryPackage -Destination $registry -Id $package.Id -Version $package.Version -Path $args[1] -Tag $(if (-not $state.HidesTags) { $args[[array]::IndexOf($args, '--tag') + 1] }) }
            return "+ $($package.Id)@$($package.Version)"
        }

        if ($args[0] -ceq 'dist-tag' -and $args[1] -ceq 'rm') {
            if ($state.TagRemovalFails) { $global:LASTEXITCODE = 1; return 'npm ERR! code E403', 'npm ERR! 403 Forbidden' }
            $document = $state.Held["$registry$("$($args[2])".Replace('/', '%2F'))"]
            if ($document) { $document.'dist-tags'.PSObject.Properties.Remove($args[3]) }
            return "-$($args[3]): $($args[2])"
        }

        throw "the stand-in npm has no answer for npm $($shown -join ' ')"
    }

    function global:dotnet {
        $state = $global:TestRegistry
        $global:LASTEXITCODE = 0
        $state.Calls.Add("dotnet $(@($args | ForEach-Object { if ("$_" -match '\.s?nupkg$') { Split-Path -Leaf $_ } else { "$_" } }) -join ' ')")
        $source = $args[[array]::IndexOf($args, '--source') + 1]
        if ("$($args[2])".EndsWith('.snupkg')) { return 'Your package was pushed.' }
        $package = Read-TestPackage -Path $args[2]

        if ((Test-TestRegistryHolds -Destination $source -Id $package.Id -Version $package.Version -Ecosystem NuGet) -or $state.Conflicts -ccontains $source) {
            return 'warn : Conflict - The feed already has this package and version.'
        }

        if ($state.Drops -cnotcontains $source) { Add-TestRegistryPackage -Destination $source -Id $package.Id -Version $package.Version -Path $args[2] }
        'Your package was pushed.'
    }

    function global:Invoke-WebRequest {
        param([string] $Method, [string] $Uri, [hashtable] $Headers, [hashtable] $Form, [int] $MaximumRedirection = -1, [int] $TimeoutSec)
        $state = $global:TestRegistry
        $file = $Form['package']
        $state.Calls.Add("$($Method.ToUpperInvariant()) $Uri $($file.Name) with $(@($Headers.Keys | ForEach-Object { "$_ $($Headers[$_])" }) -join ', ')")
        $server = $Uri -replace '(publish|symbols)/$', 'index.json'
        if ($Uri.EndsWith('symbols/')) { return [pscustomobject]@{ StatusCode = 201 } }
        $package = Read-TestPackage -Path $file.FullName

        if ((Test-TestRegistryHolds -Destination $server -Id $package.Id -Version $package.Version -Ecosystem NuGet) -or $state.Conflicts -ccontains $server) {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 409 (Conflict).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Conflict))
        }

        if ($state.Drops -cnotcontains $server) { Add-TestRegistryPackage -Destination $server -Id $package.Id -Version $package.Version -Path $file.FullName }
        [pscustomobject]@{ StatusCode = 201 }
    }
}
# Puts a package file at a stand-in registry, as a publishing configuration names the destination: nuget.org's address,
# a NuGet server's service index, or an npm registry's address. Each version put at a destination joins the listing it
# answers there, and a version put again takes the new file's place. An npm version put with a Tag gets that dist-tag.
function Add-TestRegistryPackage {
    param([Parameter(Mandatory)] [string] $Destination, [Parameter(Mandatory)] [string] $Id, [Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Path, [string] $Tag = '')

    $state = $global:TestRegistry

    if ($Path.EndsWith('.nupkg')) {
        if ($Destination -ceq 'https://api.nuget.org/v3/index.json') {
            $base = 'https://api.nuget.org/v3-flatcontainer/'
        }
        elseif ($state.Servers -ccontains $Destination) {
            $base = $Destination -replace 'index\.json$', 'package/'
        }
        else {
            throw "$Destination isn't nuget.org or a NuGet server Enable-TestRegistry was given."
        }

        $id = $Id.ToLowerInvariant()
        $version = $Version.ToLowerInvariant()
        $listing = "$base$id/index.json"
        $versions = @(if ($state.Held.ContainsKey($listing)) { $state.Held[$listing].versions })
        $state.Held[$listing] = [pscustomobject]@{ versions = @($versions | Where-Object { $_ -cne $version }) + $version }
        $state.Held["$base$id/$version/$id.$version.nupkg"] = $Path
    }
    else {
        $document = "$Destination$($Id.Replace('/', '%2F'))"
        if (-not $state.Held.ContainsKey($document)) { $state.Held[$document] = [pscustomobject]@{ versions = [pscustomobject]@{}; 'dist-tags' = [pscustomobject]@{} } }
        $integrity = "sha512-$([Convert]::ToBase64String([System.Security.Cryptography.SHA512]::HashData([System.IO.File]::ReadAllBytes($Path))))"
        $state.Held[$document].versions | Add-Member -NotePropertyName $Version -NotePropertyValue ([pscustomobject]@{ dist = [pscustomobject]@{ integrity = $integrity } }) -Force
        if ($Tag) { Set-TestRegistryTag -Destination $Destination -Id $Id -Tag $Tag -Version $Version }
    }
}
# Points an npm package's dist-tag at a stand-in registry to a version, which the registry needn't hold.
function Set-TestRegistryTag {
    param([Parameter(Mandatory)] [string] $Destination, [Parameter(Mandatory)] [string] $Id, [Parameter(Mandatory)] [string] $Tag, [Parameter(Mandatory)] [string] $Version)

    $document = "$Destination$($Id.Replace('/', '%2F'))"
    if (-not $global:TestRegistry.Held.ContainsKey($document)) { $global:TestRegistry.Held[$document] = [pscustomobject]@{ versions = [pscustomobject]@{}; 'dist-tags' = [pscustomobject]@{} } }
    $global:TestRegistry.Held[$document].'dist-tags' | Add-Member -NotePropertyName $Tag -NotePropertyValue $Version -Force
}
# The dist-tags of an npm package at a stand-in registry, as tag version pairs in the order they were set.
function Get-TestRegistryTag {
    param([Parameter(Mandatory)] [string] $Destination, [Parameter(Mandatory)] [string] $Id)

    $document = $global:TestRegistry.Held["$Destination$($Id.Replace('/', '%2F'))"]
    if (-not $document) { return 'none' }
    $tags = @($document.'dist-tags'.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value)" })
    if ($tags.Count -gt 0) { $tags -join ', ' } else { 'none' }
}
# Empties the stand-in registries of their packages, and of the reads, waits and calls they recorded.
function Clear-TestRegistry {
    $global:TestRegistry.Held.Clear()
    $global:TestRegistry.Reads.Clear()
    $global:TestRegistry.Waits.Clear()
    $global:TestRegistry.Calls.Clear()
}
# Ends the stand-in registries, whatever part of them Enable-TestRegistry started.
function Disable-TestRegistry {
    $publishing = (Test-Path -LiteralPath Variable:\global:TestRegistry) -and $global:TestRegistry.Publishing

    foreach ($name in @('Invoke-RestMethod', 'Start-Sleep', 'Get-Date') + @(if ($publishing) { 'npm', 'dotnet', 'Invoke-WebRequest', 'Test-TestRegistryHolds' })) {
        if (Test-Path -LiteralPath "Function:\$name") { Remove-Item -LiteralPath "Function:\$name" }
    }

    if (Test-Path -LiteralPath Variable:\global:TestRegistry) { Remove-Variable -Scope Global -Name TestRegistry }
}
# Runs git in a repository the cases made, and fails the case where git fails.
function Invoke-TestGit {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Arguments)

    $output = & git -C $Path @Arguments 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "git $($Arguments -join ' ') failed: $($output -join "`n")"
    }

    (($output | ForEach-Object { "$_" }) -join "`n").Trim()
}

# Makes a commit of one new file in a repository, and returns its id.
function New-TestCommit {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Name)

    [System.IO.File]::WriteAllText((Join-Path $Path "$Name.txt"), $Name)
    $null = Invoke-TestGit -Path $Path -Arguments 'add', '--', "$Name.txt"
    $null = Invoke-TestGit -Path $Path -Arguments 'commit', '--quiet', '-m', $Name
    Invoke-TestGit -Path $Path -Arguments 'rev-parse', 'HEAD'
}

# A remote with dev at a first commit, and a clone of it.
function New-TestRepository {
    param([Parameter(Mandatory)] [string] $Name)

    $directory = Join-Path $scratch $Name
    $remote = Join-Path $directory 'remote.git'
    $clone = Join-Path $directory 'clone'
    $null = New-Item -ItemType Directory -Path $remote, $clone
    $null = Invoke-TestGit -Path $remote -Arguments 'init', '--quiet', '--bare', '--initial-branch=dev'
    $null = Invoke-TestGit -Path $clone -Arguments 'init', '--quiet', '--initial-branch=dev'
    $null = Invoke-TestGit -Path $clone -Arguments 'remote', 'add', 'origin', $remote
    $first = New-TestCommit -Path $clone -Name 'first'
    $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'

    [pscustomobject]@{ Directory = $directory; Remote = $remote; Clone = $clone; First = $first }
}

# Runs the reach action's script in a clone for an event, with gh answering the workflow's runs from $global:ReachRuns,
# each run's reach artifact from $global:ReachRecords and each run's jobs from $global:ReachJobs, and returns the commit
# it counted from, the parts it reached and the file it recorded the commit it checked in.
function Invoke-Reach {
    param([string] $Clone, [string] $EventName, [string] $Ref, [string] $Commit, [string] $RunCommit = $Commit)

    # The branches the action reaches every part on by default, as its full-branches input gives them.
    $reachAction = [System.IO.File]::ReadAllText((Join-Path $root 'actions' 'reach' 'action.yml'))
    if ($reachAction -notmatch '(?m)^  full-branches:\r?\n(?:    .*\r?\n)*?    default: (?<default>.+?)\r?$') { throw "actions/reach/action.yml gives full-branches no default." }
    $reachFullBranches = @($Matches['default'] -split '\s+' | Where-Object { $_ })

    function global:gh {
        $global:LASTEXITCODE = 0

        if ($args[0] -ceq 'api' -and "$($args[1])" -match '/actions/runs/(?<run>\d+)/jobs') {
            return @{ jobs = @($global:ReachJobs[$Matches['run']] | Where-Object { $_ }) } | ConvertTo-Json -Depth 5 -Compress
        }

        if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
            $directory = $args[[array]::IndexOf($args, '--dir') + 1]

            if (-not $global:ReachRecords.ContainsKey("$($args[2])")) {
                $global:LASTEXITCODE = 1
                return 'no valid artifacts found to download'
            }

            $null = New-Item -ItemType Directory -Force -Path $directory
            [System.IO.File]::WriteAllText((Join-Path $directory 'reach-commit.txt'), $global:ReachRecords["$($args[2])"])
            return
        }

        @{ workflow_runs = @($global:ReachRuns) } | ConvertTo-Json -Depth 5 -Compress
    }

    foreach ($name in 'ReachRecords', 'ReachJobs') {
        if (-not (Test-Path -LiteralPath "variable:global:$name")) {
            Set-Variable -Scope Global -Name $name -Value @{}
        }
    }

    $outputPath = Join-Path $scratch "reach-$([guid]::NewGuid().ToString('N'))"
    $saved = @{ GITHUB_OUTPUT = $env:GITHUB_OUTPUT; GITHUB_STEP_SUMMARY = $env:GITHUB_STEP_SUMMARY; RUNNER_TEMP = $env:RUNNER_TEMP }
    $env:GITHUB_OUTPUT = $outputPath
    $env:GITHUB_STEP_SUMMARY = $null
    $env:RUNNER_TEMP = $scratch
    Push-Location -LiteralPath $Clone

    try {
        $null = & (Join-Path $root 'actions' 'reach' 'Get-Reach.ps1') -Parts "documents: docs/* *.md`ncode: src/*`nbuild: build/*" -FullBranches $reachFullBranches -Repository 'sample-org/Sample' -Workflow 'ci.yml' -EventName $EventName -Ref $Ref -Commit $Commit -RunCommit $RunCommit 6>$null
    }
    finally {
        Pop-Location
        Remove-Item -Path Function:\gh

        foreach ($name in $saved.Keys) {
            [Environment]::SetEnvironmentVariable($name, $saved[$name])
        }
    }

    $values = @{}

    foreach ($line in [System.IO.File]::ReadAllLines($outputPath)) {
        $key, $value = $line -split '=', 2
        $values[$key] = $value
    }

    [pscustomobject]@{ Base = $values['base']; Parts = ($values['parts'] | ConvertFrom-Json -AsHashtable); Record = $values['record'] }
}

# Runs the nightly-issues action's script for a run's jobs and their results, with gh answering the repository's
# labels and its open issues from those given, and failing the call that starts with -Failing, and returns each call
# gh took.
function Invoke-NightlyIssue {
    param([Parameter(Mandatory)] [string] $Results, [hashtable[]] $Open = @(), [string[]] $Labels = @(), [string] $Failing = '')

    $global:NightlyCalls = [System.Collections.Generic.List[string]]::new()
    $global:NightlyAnswers = @{ Open = $Open; Labels = $Labels; Failing = $Failing }
    # The exit code to restore, which a process that has run no native command hasn't set.
    $savedCode = Get-Variable -Scope Global -Name LASTEXITCODE -ValueOnly -ErrorAction Ignore

    function global:gh {
        $call = ($args | ForEach-Object { "$_" }) -join ' '
        $global:NightlyCalls.Add($call)
        $global:LASTEXITCODE = 0

        if ($global:NightlyAnswers.Failing -and $call.StartsWith($global:NightlyAnswers.Failing)) { $global:LASTEXITCODE = 1; return 'gh: HTTP 403' }
        if ($call.StartsWith('label list')) { return ConvertTo-Json -InputObject @($global:NightlyAnswers.Labels | ForEach-Object { @{ name = $_ } }) -Compress }
        if ($call.StartsWith('issue list')) { return ConvertTo-Json -InputObject @($global:NightlyAnswers.Open) -Compress }
    }

    try {
        $null = & (Join-Path $root 'actions' 'nightly-issues' 'Submit-NightlyIssue.ps1') -Results $Results -Commit '0123abc' -Run 'https://github.com/sample-org/sample/actions/runs/7' 6>$null
    }
    finally {
        Remove-Item -Path Function:\gh
        if ($null -eq $savedCode) { Remove-Variable -Scope Global -Name LASTEXITCODE -ErrorAction Ignore } else { $global:LASTEXITCODE = $savedCode }
    }

    $global:NightlyCalls
}

# The roadmap the documentation standard gives, its seven sections under an introduction of the text given.
function Get-TestRoadmap {
    param([string] $Introduction = 'Nothing is open.')

    $sections = 'Progress', 'Needs a decision', 'The work', 'Outstanding work', 'Proposed', 'Deferred', 'Rejected proposals'
    $navigation = 'No release yet · **On dev** [`1.0.0`](../CHANGELOG.md#100) · [Changelog](../CHANGELOG.md) · [Decisions](decisions.md) · [Requests](requests.md)'
    (@('# Roadmap', '', $navigation, '', $Introduction, '') + @($sections | ForEach-Object { "## $_", '', 'None.', '' })) -join "`n"
}

# Writes the documents the documentation standard asks of a repository into the folder given, each in its template's
# form, the roadmap under the introduction given, and returns their paths, relative to the folder.
function Write-TestStandardDocuments {
    param([Parameter(Mandatory)] [string] $Path, [string] $Introduction = 'Nothing is open.', [string] $Readme = '')

    $documents = [ordered]@{
        'README.md' = "# Sample`n`nA sample project.`n`n## First use`n`nRun it.`n`n## Example`n`nIt runs.`n`n## Project`n`n[Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) · [Decisions](docs/decisions.md) · [Requests](docs/requests.md)`n$Readme"
        'CHANGELOG.md' = "# Changelog`n`n[Roadmap](docs/roadmap.md) · [Decisions](docs/decisions.md)`n`n## ``1.0.0```n`n*Unreleased*`n"
        'docs/decisions.md' = "# Decisions`n`n[Roadmap](roadmap.md) · [Rejected proposals](roadmap.md#rejected-proposals)`n"
        'docs/requests.md' = "# Requests`n`n[Roadmap](roadmap.md) · [Changelog](../CHANGELOG.md)`n"
        'docs/roadmap.md' = Get-TestRoadmap -Introduction $Introduction
    }
    $null = New-Item -ItemType Directory -Force -Path (Join-Path $Path 'docs')

    foreach ($name in $documents.Keys) {
        [System.IO.File]::WriteAllText((Join-Path $Path $name), $documents[$name])
    }

    @($documents.Keys)
}

# Reads an action's step as the runner reads it from action.yml: the action's lines, the inputs' defaults, and the
# step's id, working-directory, environment and folded run line.
function Read-TestActionStep {
    param([Parameter(Mandatory)] [string] $Action, [Parameter(Mandatory)] [string] $Step)

    $lines = @(Get-Content -LiteralPath (Join-Path $root 'actions' $Action 'action.yml'))
    $defaults = @{}
    $declared = $null

    foreach ($line in $lines[([array]::IndexOf($lines, 'inputs:') + 1)..($lines.Count - 1)]) {
        if ($line -match '^\S') { break }
        if ($line -match '^  ([a-z-]+):\s*$') { $declared = $Matches[1] }
        elseif ($line -match '^    default:\s*(.*)$') { $defaults[$declared] = $Matches[1].Trim().Trim("'") }
    }

    $start = [array]::IndexOf($lines, @($lines | Where-Object { $_ -match "^    - name: $([regex]::Escape($Step))" })[0])
    $id = ''
    $working = ''
    $environment = [ordered]@{}
    $run = @()

    for ($index = $start + 1; $index -lt $lines.Count -and $lines[$index] -notmatch '^    - '; $index++) {
        $line = $lines[$index]
        if ($line -match '^      id:\s*(.*)$') { $id = $Matches[1].Trim() }
        elseif ($line -match '^      working-directory:\s*(.*)$') { $working = $Matches[1].Trim() }
        elseif ($line -match '^        ([A-Z_]+):\s*(.*)$' -and $run.Count -eq 0) { $environment[$Matches[1]] = $Matches[2].Trim() }
        elseif ($line -match '^      run: >-$') { $run = @('') }
        elseif ($run.Count -gt 0 -and $line -match '^        (\S.*)$') { $run += $Matches[1] }
    }

    [pscustomobject]@{ Lines = $lines; Defaults = $defaults; Id = $id; Working = $working; Environment = $environment; Command = ($run | Where-Object { $_ }) -join ' ' }
}
# Runs the download cache's key script on a checkout, as a step on a GitHub-hosted runner of an image runs it, with
# the environment given beside it, and returns what it wrote to the step's output, its paths as a list, and what it
# said as Said.
function Read-TestDownloadKey {
    param(
        [Parameter(Mandatory)] [string] $Checkout,
        [Parameter(Mandatory)] [string] $Kind,
        [string] $Command = 'download',
        [string] $Image = '20261220.1',
        [string] $OperatingSystem = 'Linux',
        [string] $Architecture = 'X64',
        [string] $Event = 'push',
        [string] $Ref = 'refs/heads/dev',
        [string] $Payload = '',
        [hashtable] $Environment = @{}
    )

    $output = Join-Path $scratch "download-output-$([guid]::NewGuid().ToString('N'))"
    $variables = @{ GITHUB_OUTPUT = $output; NUGET_PACKAGES = Join-Path $scratch 'download-nuget'; npm_config_cache = Join-Path $scratch 'download-npm'; PLAYWRIGHT_BROWSERS_PATH = Join-Path $scratch 'download-browsers'; DOTNET_INSTALL_DIR = '' }
    foreach ($name in $Environment.Keys) { $variables[$name] = $Environment[$name] }
    $saved = @{}
    foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $(if ($variables[$name]) { $variables[$name] } else { $null })) }

    try {
        $said = (& (Join-Path $root 'actions' 'download-cache' 'Get-DownloadCacheKey.ps1') -Kind $Kind -Command $Command -Path $Checkout -OperatingSystem $OperatingSystem -ImageOS $(if ($Image) { 'ubuntu24' } else { '' }) -ImageVersion $Image -Architecture $Architecture -Ref $Ref -EventName $Event -EventPath $Payload 6>&1 | ForEach-Object { "$_" }) -join "`n"
    }
    finally {
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
    }

    $read = @{ Said = $said; paths = @() }
    $lines = @(Get-Content -LiteralPath $output)
    Remove-Item -LiteralPath $output

    for ($index = 0; $index -lt $lines.Count; $index++) {
        if ($lines[$index] -cmatch '^paths<<(.+)$') {
            $delimiter = $Matches[1]
            for ($index++; $lines[$index] -cne $delimiter; $index++) { $read.paths += $lines[$index] }
        }
        elseif ($lines[$index] -cmatch '^([a-z-]+)=(.*)$') { $read[$Matches[1]] = $Matches[2] }
    }

    [pscustomobject]$read
}
# A text from action.yml with each ${{ inputs.name }} replaced by the input given, else its default, else empty, as
# GitHub reads one.
function Expand-TestActionText {
    param([string] $Text, [hashtable] $Given, [hashtable] $Defaults)

    [regex]::Replace($Text, '\$\{\{\s*inputs\.([a-z-]+)\s*\}\}', { param($match) $name = $match.Groups[1].Value; if ($Given.ContainsKey($name)) { $Given[$name] } elseif ($Defaults.ContainsKey($name)) { $Defaults[$name] } else { '' } })
}
# YamlDotNet.Signed at the version GitHub's runner references in its Runner.Worker and Sdk projects, the library it
# reads an action's metadata with: its package from nuget.org, checked against the SHA-512 pinned, and its library
# kept under .sandbox/tools, checked against the SHA-256 pinned at each load and replaced where it doesn't match.
$TestYamlVersion = '5.3.0'
$TestYamlPackageHash = '05b16f23850511ca532caaae3bdcb1638b67690d8c2eec6e1c048e54bd6472a61c749375db5ea699c29c6de453fe10471b22391791c33fc33c9c6f3c13c9d573'
$TestYamlLibraryHash = '78699e0b8e9582984eba464d669d86420de6422074e226c0aa3b656587f62476'
function Install-TestYamlParser {
    $folder = Join-Path $root '.sandbox' 'tools' "yamldotnet-$TestYamlVersion"
    $library = Join-Path $folder 'YamlDotNet.dll'
    $holds = { (Test-Path -LiteralPath $library) -and (Get-FileHash -LiteralPath $library -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $TestYamlLibraryHash }

    if (-not (& $holds)) {
        $package = Join-Path $scratch "yamldotnet.signed.$TestYamlVersion.nupkg"
        $uri = "https://api.nuget.org/v3-flatcontainer/yamldotnet.signed/$TestYamlVersion/yamldotnet.signed.$TestYamlVersion.nupkg"

        try {
            Microsoft.PowerShell.Utility\Invoke-WebRequest -Uri $uri -OutFile $package -TimeoutSec 120
        }
        catch {
            throw "YamlDotNet.Signed $TestYamlVersion, which the cases read YAML with, couldn't be downloaded from ${uri}: $($_.Exception.Message)"
        }

        $hash = (Get-FileHash -LiteralPath $package -Algorithm SHA512).Hash.ToLowerInvariant()

        if ($hash -cne $TestYamlPackageHash) {
            throw "YamlDotNet.Signed $TestYamlVersion's package from nuget.org has the SHA-512 $hash, where the cases pin $TestYamlPackageHash."
        }

        # The library is written beside its folder and moved into place, so a run reading it never reads it in part.
        $staging = Join-Path $scratch 'yamldotnet'
        $null = New-Item -ItemType Directory -Force -Path $staging, (Split-Path -Parent $folder)
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [System.IO.Compression.ZipFile]::OpenRead($package)

        try {
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($archive.GetEntry('lib/netstandard1.3/YamlDotNet.dll'), (Join-Path $staging 'YamlDotNet.dll'))
        }
        finally {
            $archive.Dispose()
        }

        # A folder another run moved into place first is kept where it holds the library pinned. One that doesn't,
        # such as one an install that stopped left, is moved aside into this run's scratch folder and replaced, and a
        # folder another run moved aside first is already gone.
        for ($attempt = 1; $attempt -le 3 -and -not (& $holds); $attempt++) {
            try {
                [System.IO.Directory]::Move($staging, $folder)
            }
            catch [System.IO.IOException] {
                if (& $holds) { break }

                try {
                    [System.IO.Directory]::Move($folder, (Join-Path $scratch "yamldotnet-aside-$attempt"))
                }
                catch [System.IO.DirectoryNotFoundException] {
                }
            }
        }

        if (-not (& $holds)) {
            throw "$folder doesn't hold the library the cases pin, SHA-256 $TestYamlLibraryHash, after its install."
        }
    }

    Add-Type -LiteralPath $library
}
# Names a YAML text GitHub can't read, as its runner reads an action's metadata: one document, read through YamlDotNet's
# parser and loaded whole, which refuses a duplicate key and an alias to no anchor, and with -Action, no anchor and no
# alias. A failure is named at the line and column where the reading stopped.
function Test-TestYamlText {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text, [switch] $Action)

    $parser = [YamlDotNet.Core.Parser]::new([System.IO.StringReader]::new($Text))
    $events = [System.Collections.Generic.List[object]]::new()

    try {
        while ($parser.MoveNext()) { $events.Add($parser.Current) }
        [YamlDotNet.RepresentationModel.YamlStream]::new().Load([System.IO.StringReader]::new($Text))
    }
    catch {
        $failure = $_.Exception
        while ($failure -and $failure -isnot [YamlDotNet.Core.YamlException]) { $failure = $failure.InnerException }
        if (-not $failure) { throw }
        # YamlDotNet's message opens with the position it names, once or more, and an alias to no anchor names none.
        $message = $failure.Message -replace '^(?:\((?:Line: \d+, Col: \d+, Idx: \d+)?\)(?: - |: ))+', ''
        $where = if ($failure.Start -and $failure.Start.Line -gt 0) { ", at line $($failure.Start.Line), column $($failure.Start.Column)" } else { '' }
        return "$Name doesn't load as YAML${where}: $message"
    }

    $documents = @($events | Where-Object { $_ -is [YamlDotNet.Core.Events.DocumentStart] }).Count

    if ($documents -ne 1) {
        return "$Name holds $documents YAML documents, where GitHub reads one"
    }

    $anchored = @($events | ForEach-Object {
            if ($_ -is [YamlDotNet.Core.Events.AnchorAlias]) { [pscustomobject]@{ Name = $_.Value; Line = $_.Start.Line } }
            elseif ($_ -is [YamlDotNet.Core.Events.NodeEvent] -and $_.Anchor) { [pscustomobject]@{ Name = $_.Anchor; Line = $_.Start.Line } }
        })

    if ($Action -and $anchored.Count -gt 0) {
        "$Name gives an anchor or an alias, $($anchored[0].Name), at line $($anchored[0].Line), which GitHub's runner refuses in an action's metadata"
    }
}
# actionlint at the version pinned, which reads a workflow's keys and expressions as GitHub's schema gives them: its
# release archive for the machine's platform from GitHub, checked against the SHA-256 pinned, and its program kept
# under .sandbox/tools, checked against the SHA-256 pinned at each run and replaced where it doesn't match.
$TestActionlintVersion = '1.7.12'
$TestActionlintBuild = @{
    windows = @{ Archive = 'windows_amd64.zip'; ArchiveHash = '6e7241b51e6817ea6a047693d8e6fed13b31819c9a0dd6c5a726e1592d22f6e9'; Program = 'actionlint.exe'; ProgramHash = '54ca21be3de4c7cfa26914aa8b61bd76bf573ef3caac5f80d110558cdf241718' }
    linux   = @{ Archive = 'linux_amd64.tar.gz'; ArchiveHash = '8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8'; Program = 'actionlint'; ProgramHash = 'c872d6db8c6bf83a8eaa704fc93999f027d55dffbc63b8a6abdccb47df5f4cd4' }
}
function Install-TestActionlint {
    $platform = if ($IsWindows) { 'windows' } elseif ($IsLinux) { 'linux' } else { '' }
    $architecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture

    if (-not $platform -or $architecture -ne [System.Runtime.InteropServices.Architecture]::X64) {
        throw "actionlint $TestActionlintVersion is pinned for Windows and Linux on x64, where this machine runs $([System.Runtime.InteropServices.RuntimeInformation]::OSDescription) on $architecture."
    }

    $build = $TestActionlintBuild[$platform]
    $folder = Join-Path $root '.sandbox' 'tools' "actionlint-$TestActionlintVersion"
    $program = Join-Path $folder $build.Program
    $holds = { (Test-Path -LiteralPath $program) -and (Get-FileHash -LiteralPath $program -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $build.ProgramHash }

    if (-not (& $holds)) {
        $name = "actionlint_${TestActionlintVersion}_$($build.Archive)"
        $archive = Join-Path $scratch $name
        $uri = "https://github.com/rhysd/actionlint/releases/download/v$TestActionlintVersion/$name"

        try {
            Microsoft.PowerShell.Utility\Invoke-WebRequest -Uri $uri -OutFile $archive -TimeoutSec 120
        }
        catch {
            throw "actionlint $TestActionlintVersion, which the cases lint workflows with, couldn't be downloaded from ${uri}: $($_.Exception.Message)"
        }

        $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()

        if ($hash -cne $build.ArchiveHash) {
            throw "actionlint $TestActionlintVersion's archive from GitHub has the SHA-256 $hash, where the cases pin $($build.ArchiveHash)."
        }

        # The program is written beside its folder and moved into place, so a run never starts it in part.
        $staging = Join-Path $scratch 'actionlint'
        $extracted = Join-Path $staging $build.Program
        $null = New-Item -ItemType Directory -Force -Path $staging, (Split-Path -Parent $folder)

        if ($platform -ceq 'windows') {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $zip = [System.IO.Compression.ZipFile]::OpenRead($archive)

            try {
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry($build.Program), $extracted)
            }
            finally {
                $zip.Dispose()
            }
        }
        else {
            $stream = [System.IO.Compression.GZipStream]::new([System.IO.File]::OpenRead($archive), [System.IO.Compression.CompressionMode]::Decompress)

            try {
                $reader = [System.Formats.Tar.TarReader]::new($stream)
                do { $entry = $reader.GetNextEntry() } while ($entry -and $entry.Name -cne $build.Program)
                if (-not $entry) { throw "actionlint $TestActionlintVersion's archive from GitHub holds no $($build.Program)." }
                $entry.ExtractToFile($extracted, $false)
            }
            finally {
                $stream.Dispose()
            }

            [System.IO.File]::SetUnixFileMode($extracted, [System.IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
        }

        # A folder another run moved into place first is kept where it holds the program pinned. One that doesn't is
        # moved aside into this run's scratch folder and replaced, and a folder another run moved aside first is gone.
        for ($attempt = 1; $attempt -le 3 -and -not (& $holds); $attempt++) {
            try {
                [System.IO.Directory]::Move($staging, $folder)
            }
            catch [System.IO.IOException] {
                if (& $holds) { break }

                try {
                    [System.IO.Directory]::Move($folder, (Join-Path $scratch "actionlint-aside-$attempt"))
                }
                catch [System.IO.DirectoryNotFoundException] {
                }
            }
        }

        if (-not (& $holds)) {
            throw "$folder doesn't hold the program the cases pin, SHA-256 $($build.ProgramHash), after its install."
        }
    }

    $program
}
# The cases' git reads a configuration of their own, rather than the machine's.
$gitEnvironment = @{ GIT_CONFIG_GLOBAL = $env:GIT_CONFIG_GLOBAL; GIT_CONFIG_NOSYSTEM = $env:GIT_CONFIG_NOSYSTEM }
$env:GIT_CONFIG_GLOBAL = Join-Path $scratch 'gitconfig'
$env:GIT_CONFIG_NOSYSTEM = '1'
# Long paths let git write past Windows' 260 characters, which a case's objects reach in a worktree under .sandbox.
[System.IO.File]::WriteAllText($env:GIT_CONFIG_GLOBAL, "[user]`n`tname = Dev-Workflows`n`temail = cases@dev-workflows.invalid`n[commit]`n`tgpgsign = false`n[core]`n`tlongpaths = true`n")
$cases = [ordered]@{
    'a change reaches the parts its files match, counted from the newest commit the workflow passed on that it holds, a push to candidate from an integration run''s' = {
        $repository = New-TestRepository -Name 'reach'
        $clone = $repository.Clone
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'docs'), (Join-Path $clone 'src')
        $passed = New-TestCommit -Path $clone -Name 'docs/old'
        $failed = New-TestCommit -Path $clone -Name 'src/code'
        $latest = New-TestCommit -Path $clone -Name 'docs/new'
        $at = { param($Minutes) [datetimeoffset]::new(2026, 12, 5, 12, 0, 0, [timespan]::Zero).AddMinutes($Minutes).ToString('o') }
        $run = { param($Commit, $Conclusion, $Event, $Minutes) [pscustomobject]@{ id = $Minutes; head_sha = $Commit; conclusion = $Conclusion; event = $Event; created_at = (& $at $Minutes) } }

        # A run the repository holds no commit of, a pull request's run on the latest commit, and a failed run, newer
        # than the commit the workflow last passed on.
        $global:ReachRuns = @(
            (& $run ('f' * 40) 'success' 'push' 40)
            (& $run $latest 'success' 'pull_request' 30)
            (& $run $failed 'failure' 'push' 20)
            (& $run $passed 'success' 'push' 10)
        )
        $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/dev' -Commit $latest

        if ($answer.Base -cne $passed) { "the change was counted from $($answer.Base), where $passed was the newest commit passed on" }
        if (($answer.Parts.Keys | ForEach-Object { "${_}:$($answer.Parts[$_])" }) -join ',' -cne 'documents:True,code:True,build:False') { "the parts reached read as $($answer.Parts | ConvertTo-Json -Compress)" }

        $global:ReachRuns = @((& $run $failed 'success' 'push' 20), (& $run $passed 'success' 'push' 10))
        $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/dev' -Commit $latest

        if ($answer.Base -cne $failed -or $answer.Parts['code'] -or -not $answer.Parts['documents']) { "a change of documents alone read as $($answer.Parts | ConvertTo-Json -Compress), from $($answer.Base)" }

        # A candidate counts from the integration run that landed its work, and a roadmap commit on dev since then reaches
        # the documents alone.
        $global:ReachRuns = @([pscustomobject]@{ id = 50; head_sha = $failed; conclusion = 'success'; event = 'push'; created_at = (& $at 50) })
        $candidate = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/candidate' -Commit $latest

        if ($candidate.Base -cne $failed -or $candidate.Parts['code'] -or -not $candidate.Parts['documents']) { "a candidate past its integration run read as $($candidate.Parts | ConvertTo-Json -Compress), from $($candidate.Base)" }
    }

    'a push counts from the commit an integration run passed on where the landing it holds rebased it, comparing trees, passes over a note that doesn''t count, and fails where the record can''t be read' = {
        $repository = New-TestRepository -Name 'reach-landing'
        $clone = $repository.Clone
        $other = Join-Path $repository.Directory 'other'
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'docs'), (Join-Path $clone 'src'), (Join-Path $clone 'build')
        $passed = New-TestCommit -Path $clone -Name 'src/old'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'

        # The integration branch's tip, which its run passed on, made in another clone and gone from the remote's branches
        # once it landed, so the clone holds it only where it fetches it by its SHA.
        $null = Invoke-TestGit -Path $repository.Directory -Arguments 'clone', '--quiet', '--branch', 'dev', $repository.Remote, $other
        $verified = New-TestCommit -Path $other -Name 'src/code'
        $null = Invoke-TestGit -Path $other -Arguments 'push', '--quiet', 'origin', 'HEAD:refs/heads/integration/work'
        $null = Invoke-TestGit -Path $other -Arguments 'push', '--quiet', 'origin', '--delete', 'integration/work'

        # dev gained a roadmap commit, the landing put the same work on top of it with its note, and a later commit followed.
        $null = New-TestCommit -Path $clone -Name 'docs/roadmap'
        $landed = New-TestCommit -Path $clone -Name 'src/code'
        $later = New-TestCommit -Path $clone -Name 'build/later'
        # Makes the remote's record one note of a text, on the landed commit unless another is given.
        $noteOn = {
            param([string] $Text, [string] $On = $landed)
            $null = Invoke-TestGit -Path $clone -Arguments 'update-ref', '-d', 'refs/notes/landings'
            $null = Invoke-TestGit -Path $clone -Arguments 'notes', '--ref=landings', 'add', '-m', $Text, $On
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev', '+refs/notes/landings:refs/notes/landings'
        }
        $at = { param($Minutes) [datetimeoffset]::new(2026, 12, 24, 12, 0, 0, [timespan]::Zero).AddMinutes($Minutes).ToString('o') }
        $run = { param($Id, $Commit, $Conclusion) [pscustomobject]@{ id = $Id; head_sha = $Commit; conclusion = $Conclusion; event = 'push'; created_at = (& $at $Id) } }
        $reached = { param($Answer) ($Answer.Parts.Keys | ForEach-Object { "${_}:$($Answer.Parts[$_])" }) -join ',' }
        $earlier = & $run 10 $passed 'success'
        $fromEarlier = 'documents:True,code:True,build:True'
        $missing = 'e' * 40

        $cases = @(
            @{ Name = 'a note whose run failed'; Note = "verified $verified`nrun 60"; Runs = @((& $run 60 $verified 'failure'), $earlier) }
            @{ Name = 'a note whose run passed on another commit'; Note = "verified $verified`nrun 60"; Runs = @((& $run 60 $passed 'success'), $earlier) }
            @{ Name = 'a note whose run isn''t listed'; Note = "verified $verified`nrun 60"; Runs = @($earlier) }
            @{ Name = 'a note whose commit no remote holds'; Note = "verified $missing`nrun 61"; Runs = @((& $run 61 $missing 'success'), $earlier) }
            @{ Name = 'a note that isn''t a landing''s'; Note = "verified by hand`nrun 60"; Runs = @((& $run 60 $verified 'success'), $earlier) }
            @{ Name = 'a note on a commit the base holds'; Note = "verified $verified`nrun 60"; On = $repository.First; Runs = @((& $run 60 $verified 'success'), $earlier) }
        )

        foreach ($case in $cases) {
            & $noteOn $case.Note $(if ($case.ContainsKey('On')) { $case.On } else { $landed })
            $global:ReachRuns = $case.Runs
            $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/candidate' -Commit $later

            if ($answer.Base -cne $passed -or (& $reached $answer) -cne $fromEarlier) { "$($case.Name) counted from $($answer.Base), reaching $(& $reached $answer), where it's passed over for $passed" }
        }

        $null = & git -C $clone cat-file -e "$verified^{commit}" 2>$null
        if ($LASTEXITCODE -eq 0) { 'the clone held the verified commit before the reach could fetch it' }

        # A record the reach can't read, where origin can't be listed or its record can't be fetched, fails the reach.
        & $noteOn "verified $verified`nrun 60"
        $global:ReachRuns = @((& $run 60 $verified 'success'), $earlier)
        $unreadable = @(
            @{ Name = 'origin can''t be listed'; Setting = 'remote.origin.url'; Value = (Join-Path $repository.Directory 'missing.git'); Expected = 'Reading refs/notes/landings on origin failed with exit code *' }
            @{ Name = 'the record can''t be fetched'; Setting = 'fetch.negotiationAlgorithm'; Value = 'unknown'; Expected = 'Fetching refs/notes/landings from origin failed with exit code *' }
        )

        foreach ($case in $unreadable) {
            $saved = (& git -C $clone config --get $case.Setting) -join ''
            $null = Invoke-TestGit -Path $clone -Arguments 'config', $case.Setting, $case.Value

            try {
                $failed = try { $null = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/candidate' -Commit $later; $null } catch { $_.Exception.Message }
            }
            finally {
                if ($saved) { $null = Invoke-TestGit -Path $clone -Arguments 'config', $case.Setting, $saved } else { $null = Invoke-TestGit -Path $clone -Arguments 'config', '--unset', $case.Setting }
            }

            if ($failed -notlike $case.Expected) { "a reach where $($case.Name) gave: $failed" }
        }

        # GitHub serves a commit by its SHA after its branch is gone, as git's protocol version 2 serves any commit the
        # remote holds.
        $null = Invoke-TestGit -Path $clone -Arguments 'config', 'protocol.version', '2'
        & $noteOn "verified $verified`nrun 60"
        $global:ReachRuns = @((& $run 60 $verified 'success'), $earlier)
        $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/candidate' -Commit $later

        if ($answer.Base -cne $verified -or (& $reached $answer) -cne 'documents:True,code:False,build:True') { "a candidate holding the landed commit counted from $($answer.Base), reaching $(& $reached $answer), where it counts from $verified, reaching the roadmap and what followed it" }

        # The workflow's own file still reaches every part.
        $null = New-Item -ItemType Directory -Path (Join-Path $clone '.github' 'workflows')
        [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'ci.yml'), 'name: CI')
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/ci.yml'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'workflow'
        $workflowChange = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/candidate' -Commit $workflowChange

        if ($answer.Base -or @($answer.Parts.Values | Where-Object { -not $_ }).Count -gt 0) { "a change to the workflow's own file past a landing reached $(& $reached $answer), counted from $($answer.Base)" }
    }

    'a scheduled run checking dev counts from the commit the last passing run checked, and records the one it checks' = {
        $repository = New-TestRepository -Name 'reach-schedule'
        $clone = $repository.Clone
        $release = $repository.First
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'docs'), (Join-Path $clone 'src')
        $checked = New-TestCommit -Path $clone -Name 'src/code'
        $latest = New-TestCommit -Path $clone -Name 'docs/new'

        # A scheduled run carries the default branch's commit, the release, and recorded the dev commit it checked.
        $global:ReachRuns = @([pscustomobject]@{ id = 41; head_sha = $release; conclusion = 'success'; event = 'schedule'; created_at = '2026-12-05T02:00:00Z' })
        $global:ReachRecords = @{ '41' = $checked }

        try {
            $answer = Invoke-Reach -Clone $clone -EventName 'schedule' -Ref 'refs/heads/dev' -Commit $latest -RunCommit $release
        }
        finally {
            $global:ReachRecords = @{}
        }

        if ($answer.Base -cne $checked) { "the scheduled run counted from $($answer.Base), where the last passing run checked $checked" }
        if ($answer.Parts['code'] -or -not $answer.Parts['documents']) { "the scheduled run reached $($answer.Parts | ConvertTo-Json -Compress), where dev changed only documents since the commit last checked" }
        if (-not $answer.Record -or -not (Test-Path -LiteralPath $answer.Record) -or (Get-Content -LiteralPath $answer.Record -Raw).Trim() -cne $latest) { "the run didn't record the commit it checked, $latest" }

        $own = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/dev' -Commit $latest
        if ($own.Record) { 'a run checking its own commit recorded it' }
    }

    'a scheduled run skips a commit scheduled runs checked without passing on it, retries one left without a verdict once, and counts a newer commit from the last that passed' = {
        $repository = New-TestRepository -Name 'reach-checked'
        $clone = $repository.Clone
        $release = $repository.First
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'docs'), (Join-Path $clone 'src')
        $passed = New-TestCommit -Path $clone -Name 'docs/old'
        $failed = New-TestCommit -Path $clone -Name 'src/code'
        $latest = New-TestCommit -Path $clone -Name 'docs/new'
        $at = { param($Minutes) [datetimeoffset]::new(2026, 12, 5, 2, 0, 0, [timespan]::Zero).AddMinutes($Minutes).ToString('o') }
        $run = { param($Id, $Conclusion) [pscustomobject]@{ id = $Id; head_sha = $release; conclusion = $Conclusion; event = 'schedule'; created_at = (& $at $Id) } }
        $step = { param($Name, $Conclusion) [pscustomobject]@{ name = $Name; conclusion = $Conclusion } }

        # A check that failed, a runner lost partway through a check while the gate failed on its result, and a job whose
        # setup failed before its first step.
        $checkFailed = @([pscustomobject]@{ conclusion = 'failure'; steps = @((& $step 'Set up job' 'success'), (& $step 'Run the cases' 'failure')) })
        $runnerLost = @(
            [pscustomobject]@{ conclusion = 'failure'; steps = @((& $step 'Set up job' 'success'), (& $step 'Run the cases' 'cancelled')) }
            [pscustomobject]@{ conclusion = 'failure'; steps = @((& $step 'Set up job' 'success'), (& $step 'Hold the run to its jobs' 'failure')) }
        )
        $setupFailed = @([pscustomobject]@{ conclusion = 'failure'; steps = @(& $step 'Set up job' 'failure') })
        $earlier = @{ Runs = @(& $run 10 'success'); Records = @{ '10' = $passed } }

        $cases = @(
            @{ Name = 'a commit a run failed on'; Commit = $failed; Runs = @(& $run 20 'failure'); Records = @{ '20' = $failed }; Jobs = @{ '20' = $checkFailed }; Skips = $true }
            @{ Name = 'a commit a run skipped'; Commit = $failed; Runs = @((& $run 30 'success'), (& $run 20 'failure')); Records = @{ '30' = "$failed`nskipped`n$passed"; '20' = $failed }; Jobs = @{ '20' = $checkFailed }; Skips = $true }
            @{ Name = 'a commit two runs left without a verdict'; Commit = $failed; Runs = @((& $run 30 'cancelled'), (& $run 20 'failure')); Records = @{ '30' = $failed; '20' = $failed }; Jobs = @{ '20' = $runnerLost }; Skips = $true }
            @{ Name = 'a commit a run was cancelled on'; Commit = $failed; Runs = @(& $run 20 'cancelled'); Records = @{ '20' = $failed }; Jobs = @{}; Skips = $false }
            @{ Name = 'a commit a run lost its runner on'; Commit = $failed; Runs = @(& $run 20 'failure'); Records = @{ '20' = $failed }; Jobs = @{ '20' = $runnerLost }; Skips = $false }
            @{ Name = 'a commit a run failed to set up on'; Commit = $failed; Runs = @(& $run 20 'failure'); Records = @{ '20' = $failed }; Jobs = @{ '20' = $setupFailed }; Skips = $false }
            @{ Name = 'a newer commit past a run that skipped without recording a commit passed on'; Commit = $latest; Runs = @((& $run 30 'success'), (& $run 20 'failure')); Records = @{ '30' = "$failed`nskipped"; '20' = $failed }; Jobs = @{ '20' = $checkFailed }; Skips = $false }
        )

        try {
            foreach ($case in $cases) {
                $global:ReachRuns = @($case.Runs) + $earlier.Runs
                $global:ReachRecords = $case.Records + $earlier.Records
                $global:ReachJobs = $case.Jobs
                $answer = Invoke-Reach -Clone $clone -EventName 'schedule' -Ref 'refs/heads/dev' -Commit $case.Commit -RunCommit $release
                $reached = ($answer.Parts.Keys | ForEach-Object { "${_}:$($answer.Parts[$_])" }) -join ','
                $recorded = @(if ($answer.Record) { Get-Content -LiteralPath $answer.Record }) -join ','

                if ($case.Skips) {
                    if ($reached -cne 'documents:False,code:False,build:False' -or $answer.Base) { "$($case.Name) reached $reached, counted from $($answer.Base), where it's checked already" }
                    if ($recorded -cne "$($case.Commit),skipped,$passed") { "$($case.Name) was recorded as $recorded, where the run skipped it" }
                }
                else {
                    $expected = if ($case.Commit -ceq $latest) { 'documents:True,code:True,build:False' } else { 'documents:False,code:True,build:False' }

                    if ($answer.Base -cne $passed) { "$($case.Name) was counted from $($answer.Base), where $passed was the last commit passed on" }
                    if ($reached -cne $expected) { "$($case.Name) reached $reached, where $expected was its change since $passed" }
                    if ($recorded -cne $case.Commit) { "$($case.Name) was recorded as $recorded, where the run checked it" }
                }
            }

            $global:ReachRuns = $earlier.Runs
            $global:ReachRecords = $earlier.Records
            $global:ReachJobs = @{}
            $answer = Invoke-Reach -Clone $clone -EventName 'schedule' -Ref 'refs/heads/dev' -Commit $passed -RunCommit $release
            $recorded = @(if ($answer.Record) { Get-Content -LiteralPath $answer.Record }) -join ','

            if ($answer.Base -cne $passed -or @($answer.Parts.Values | Where-Object { $_ }).Count -gt 0) { "a commit a run passed on reached $($answer.Parts | ConvertTo-Json -Compress), counted from $($answer.Base)" }
            if ($recorded -cne $passed) { "a commit a run passed on was recorded as $recorded, where the run checked it" }

            # Runs that skipped the failed commit stand where the last passing run fell out of the runs read, so only
            # their records give the commit passed on.
            $global:ReachRuns = @((& $run 50 'success'), (& $run 40 'success'), (& $run 30 'success'), (& $run 20 'failure'))
            $global:ReachRecords = @{ '50' = "$failed`nskipped`n$passed"; '40' = "$failed`nskipped`n$passed"; '30' = "$failed`nskipped`n$passed"; '20' = $failed }
            $global:ReachJobs = @{ '20' = $checkFailed }
            $answer = Invoke-Reach -Clone $clone -EventName 'schedule' -Ref 'refs/heads/dev' -Commit $latest -RunCommit $release
            $reached = ($answer.Parts.Keys | ForEach-Object { "${_}:$($answer.Parts[$_])" }) -join ','

            if ($answer.Base -cne $passed -or $reached -cne 'documents:True,code:True,build:False') { "a newer commit past runs that skipped reached $reached, counted from $($answer.Base), where they recorded $passed as passed on" }
        }
        finally {
            $global:ReachRecords = @{}
            $global:ReachJobs = @{}
        }
    }

    'a run reaches every part where dispatched, on an integration or a long-term line''s branch, with no commit passed on, or with its workflow changed; a schedule or a candidate on one reaches none' = {
        $repository = New-TestRepository -Name 'reach-all'
        $clone = $repository.Clone
        $passed = $repository.First
        $global:ReachRuns = @([pscustomobject]@{ id = 1; head_sha = $passed; conclusion = 'success'; event = 'push'; created_at = '2026-12-05T12:00:00Z' })

        foreach ($case in @(
                @{ Name = 'a dispatched run'; Event = 'workflow_dispatch'; Ref = 'refs/heads/dev'; Runs = $global:ReachRuns; All = $true }
                @{ Name = 'a push to candidate on the commit the workflow passed on'; Event = 'push'; Ref = 'refs/heads/candidate'; Runs = $global:ReachRuns; All = $false }
                @{ Name = 'a push of an integration branch'; Event = 'push'; Ref = 'refs/heads/integration/work'; Runs = $global:ReachRuns; All = $true }
                @{ Name = 'a push to a long-term line''s branch'; Event = 'push'; Ref = 'refs/heads/release/1.4'; Runs = $global:ReachRuns; All = $true }
                @{ Name = 'a push to a feature branch on the commit the workflow passed on'; Event = 'push'; Ref = 'refs/heads/feature/integration/work'; Runs = $global:ReachRuns; All = $false }
                @{ Name = 'a push to a branch the workflow never passed on'; Event = 'push'; Ref = 'refs/heads/dev'; Runs = @(); All = $true }
                @{ Name = 'a scheduled run on the commit it passed on'; Event = 'schedule'; Ref = 'refs/heads/dev'; Runs = $global:ReachRuns; All = $false }
            )) {
            $global:ReachRuns = $case.Runs
            $answer = Invoke-Reach -Clone $clone -EventName $case.Event -Ref $case.Ref -Commit $passed
            $values = @($answer.Parts.Values | Sort-Object -Unique)

            if ($values.Count -ne 1 -or $values[0] -ne $case.All) { "$($case.Name) reached $($answer.Parts | ConvertTo-Json -Compress)" }
            if ($case.All -and $answer.Base) { "$($case.Name) was counted from $($answer.Base)" }
        }

        $null = New-Item -ItemType Directory -Path (Join-Path $clone '.github' 'workflows')
        [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'ci.yml'), 'name: CI')
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/ci.yml'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'workflow'
        $workflowChange = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/dev' -Commit $workflowChange

        if (@($answer.Parts.Values | Where-Object { -not $_ }).Count -gt 0 -or $answer.Base) { "a change to the workflow's own file reached $($answer.Parts | ConvertTo-Json -Compress)" }
    }

    'a tip build packs its own version alone, and hands its packages and its version to the publish job' = {
        $directory = Join-Path $scratch 'tip-pack'
        $tip = New-TestNuGetPackage -Directory (Join-Path $directory 'tip') -Id 'Sample.Core' -Version '1.3.0-0.tip.20261205.17'
        $release = New-TestNuGetPackage -Directory (Join-Path $directory 'release') -Id 'Sample.Core' -Version '1.3.0'
        $script = Join-Path $root 'actions' 'tip-pack' 'Save-TipPackage.ps1'
        $pack = {
            param([string] $Case, [string] $VersionCommand, [string] $PackCommand)
            $env:GITHUB_OUTPUT = Join-Path $directory "$Case.output"
            $output = (& $pwsh -NoProfile -NonInteractive -Command "try { & '$script' -VersionCommand '$($VersionCommand.Replace("'", "''"))' -PackCommand '$($PackCommand.Replace("'", "''"))' -Directory '$(Join-Path $directory $Case)' -Date 2026-12-05T12:00:00Z -Number 17 } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
            $written = if (Test-Path -LiteralPath $env:GITHUB_OUTPUT) { [System.IO.File]::ReadAllText($env:GITHUB_OUTPUT) } else { '' }
            [pscustomobject]@{ Output = $output; Code = $LASTEXITCODE; Written = $written }
        }
        $savedOutput = $env:GITHUB_OUTPUT

        try {
            $packed = & $pack 'packed' "'1.3.0-preview.2'" "Copy-Item -LiteralPath '$tip' -Destination `$env:TIP_PACKAGES"
            $refused = & $pack 'refused' "'1.3.0-preview.2'" "Copy-Item -LiteralPath '$release' -Destination `$env:TIP_PACKAGES"
            # The version and pack commands run in a PowerShell of their own, so one that exits leaves the pack to go on.
            $exited = & $pack 'exited' "'1.3.0-preview.2'; exit 0" "Copy-Item -LiteralPath '$tip' -Destination `$env:TIP_PACKAGES; exit 0"
        }
        finally {
            $env:GITHUB_OUTPUT = $savedOutput
        }

        if ($packed.Code -ne 0) { "the tip build's pack failed: $($packed.Output)" }
        elseif (-not (Test-Path -LiteralPath (Join-Path $directory 'packed' 'Sample.Core.1.3.0-0.tip.20261205.17.nupkg'))) { "the pack didn't pack into the folder it was given: $($packed.Output)" }
        if ($packed.Written -notmatch '(?m)^version=1\.3\.0-0\.tip\.20261205\.17\r?$') { "the pack didn't give the tip version as its output: $($packed.Written)" }
        if ($exited.Code -ne 0 -or $exited.Written -notmatch 'version=1\.3\.0-0\.tip\.20261205\.17') { "a version command and a pack command that exit ended the pack: $($exited.Output)" }
        if ($refused.Code -eq 0 -or $refused.Output -notmatch 'Refused: The tip build 1\.3\.0-0\.tip\.20261205\.17 holds only packages at its version, so none is kept for publishing: Sample\.Core is 1\.3\.0' -or $refused.Written) { "a pack of a release's version wasn't refused before it gave a version: $($refused.Output)" }

        # The handoff: the pack step packs into the folder the artifact keeps, and the publish step publishes from the
        # folder the artifact is downloaded into, under one name. Nothing in the pack action holds a token.
        $packAction = [System.IO.File]::ReadAllText((Join-Path $root 'actions' 'tip-pack' 'action.yml'))
        $publishAction = [System.IO.File]::ReadAllText((Join-Path $root 'actions' 'tip-publish' 'action.yml'))

        foreach ($action in @{ Name = 'tip-pack'; Text = $packAction; Uses = 'actions/upload-artifact@' }, @{ Name = 'tip-publish'; Text = $publishAction; Uses = 'actions/download-artifact@' }) {
            if ($action.Text -notmatch [regex]::Escape("-Directory (Join-Path `$env:RUNNER_TEMP 'tip-build')")) { "$($action.Name)'s script doesn't take the folder tip-build in the runner's temporary folder" }
            if ($action.Text -notmatch "(?m)^      uses: $([regex]::Escape($action.Uses))[0-9a-f]{40} # v\S+\r?\n      with:\r?\n        name: tip-build\r?\n        path: \$\{\{ runner\.temp \}\}/tip-build\r?$") { "$($action.Name) doesn't hand the folder tip-build on as the artifact tip-build, through an action pinned to a commit" }
        }

        if ($packAction -notmatch '(?m)^        retention-days: 1\r?$') { "the tip build's artifact isn't kept a day alone" }
        if ($packAction -match 'inputs\.token|github\.token|secrets\.|GITHUB_TOKEN') { 'the pack action reads a token' }
    }

    'a tip build publishes its own version alone, to the owner''s GitHub feed' = {
        $directory = Join-Path $scratch 'tip-publish'
        $null = New-TestNuGetPackage -Directory (Join-Path $directory 'tip') -Id 'Sample.Core' -Version '1.3.0-0.tip.20261205.17'
        $null = New-TestNuGetPackage -Directory (Join-Path $directory 'release') -Id 'Sample.Core' -Version '1.3.0'
        $script = Join-Path $root 'actions' 'tip-publish' 'Publish-TipPackage.ps1'
        $publish = {
            param([string] $Folder, [string] $Version)
            $output = (& $pwsh -NoProfile -NonInteractive -Command "try { & '$script' -Owner sample-org -Version '$Version' -Directory '$(Join-Path $directory $Folder)' -Token none -WhatIf } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
            [pscustomobject]@{ Output = $output; Code = $LASTEXITCODE }
        }

        $published = & $publish 'tip' '1.3.0-0.tip.20261205.17'
        $other = & $publish 'release' '1.3.0-0.tip.20261205.17'
        $release = & $publish 'release' '1.3.0'

        if ($published.Code -ne 0) { "the tip build's publish failed: $($published.Output)" }
        elseif ($published.Output -notmatch 'Push Sample\.Core 1\.3\.0-0\.tip\.20261205\.17.*https://nuget\.pkg\.github\.com/sample-org/index\.json') { "the publish didn't describe pushing its package to the owner's feed: $($published.Output)" }
        if ($published.Output -match 'nuget\.org|registry\.npmjs\.org') { 'the publish named a public registry' }
        if ($other.Code -eq 0 -or $other.Output -notmatch 'Refused: The tip build 1\.3\.0-0\.tip\.20261205\.17 publishes only packages at its version, and nothing was published: Sample\.Core is 1\.3\.0, not the tip version' -or $other.Output -match 'What if: .*Push') { "an artifact that holds a release's version wasn't refused before publishing: $($other.Output)" }
        if ($release.Code -eq 0 -or $release.Output -notmatch "Refused: The tip build 1\.3\.0 publishes only packages at its version, and nothing was published: 1\.3\.0 isn't a tip version" -or $release.Output -match 'What if: .*Push') { "a release's version given as the tip build's wasn't refused before publishing: $($release.Output)" }
    }

    'a tip build publishes each package after those it depends on, skips a package the feed already held, and says what it published' = {
        $directory = Join-Path $scratch 'tip-held'
        $packed = Join-Path $directory 'packed'
        $null = New-TestNuGetPackage -Directory $packed -Id 'Sample.Core' -Version '1.3.0-0.tip.20261205.17'
        $null = New-TestNuGetPackage -Directory $packed -Id 'Sample.App' -Version '1.3.0-0.tip.20261205.17' -Dependency 'Sample.Core'
        $null = New-TestNpmPackage -Directory $packed -Id '@sample/web' -Version '1.3.0-0.tip.20261205.17'
        $script = Join-Path $root 'actions' 'tip-publish' 'Publish-TipPackage.ps1'

        # The feeds, as a PowerShell of its own reads them: each package TIP_HELD names is held already, and a push of
        # it answers as each feed answers a version it holds. npm refuses a package published under another dist-tag,
        # or with its lifecycle scripts.
        $feeds = @'
function global:dotnet {
    $global:LASTEXITCODE = 0
    if ($env:TIP_HELD -split ',' -ccontains [System.IO.Path]::GetFileName($args[2])) { 'warn : Response status code does not indicate success: 409 (Conflict).' } else { 'Your package was pushed.' }
}
function global:npm {
    $global:LASTEXITCODE = 0
    $tag = $args[[array]::IndexOf($args, '--tag') + 1]
    if ($tag -cne 'tip') { $global:LASTEXITCODE = 1; "npm error dist-tag:$tag" }
    elseif ($args -cnotcontains '--ignore-scripts') { $global:LASTEXITCODE = 1; 'npm error scripts ran' }
    elseif ($env:TIP_HELD -split ',' -ccontains [System.IO.Path]::GetFileName($args[1])) { $global:LASTEXITCODE = 1; 'npm error 409 Conflict - PUT https://npm.pkg.github.com/@sample%2fweb - Cannot publish over existing version' } else { '+ @sample/web@1.3.0-0.tip.20261205.17' }
}
'@ + "`n& '$script' -Owner sample-org -Version 1.3.0-0.tip.20261205.17 -Directory '$packed' -Token none -Npm:`$true; exit `$LASTEXITCODE"
        $saved = @{ RUNNER_TEMP = $env:RUNNER_TEMP; TIP_HELD = $env:TIP_HELD }
        $env:RUNNER_TEMP = $directory

        try {
            $env:TIP_HELD = 'Sample.Core.1.3.0-0.tip.20261205.17.nupkg'
            $some = (& $pwsh -NoProfile -NonInteractive -Command $feeds 2>&1) -join "`n"
            $someCode = $LASTEXITCODE
            $env:TIP_HELD = 'Sample.Core.1.3.0-0.tip.20261205.17.nupkg,Sample.App.1.3.0-0.tip.20261205.17.nupkg,sample-web-1.3.0-0.tip.20261205.17.tgz'
            $none = (& $pwsh -NoProfile -NonInteractive -Command $feeds 2>&1) -join "`n"
            $noneCode = $LASTEXITCODE
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }

        if ($some -match 'dist-tag:|scripts ran') { "the publish published to npm under another dist-tag than tip, or with its lifecycle scripts: $some" }
        elseif ($someCode -ne 0) { "a build the feed held part of failed: $some" }
        if ($some -notmatch 'Skipped Sample\.Core 1\.3\.0-0\.tip\.20261205\.17: https://nuget\.pkg\.github\.com/sample-org/index\.json already holds it' -or $some -match 'Pushed Sample\.Core') { "a package the feed held wasn't reported as skipped: $some" }
        if ($some -notmatch 'Pushed Sample\.App 1\.3\.0-0\.tip\.20261205\.17' -or $some -notmatch 'Published @sample/web 1\.3\.0-0\.tip\.20261205\.17') { "a package the feed lacked wasn't reported as published: $some" }
        elseif ($some.IndexOf('Sample.Core 1.3.0') -gt $some.IndexOf('Pushed Sample.App')) { "Sample.App was pushed before Sample.Core, which it depends on: $some" }
        if ($some -notmatch 'The tip build 1\.3\.0-0\.tip\.20261205\.17 published 2 new packages, and skipped 1 the feeds already held') { "the publish didn't say what it published: $some" }
        if ($noneCode -ne 0) { "a build the feed held whole failed: $none" }
        if ($none -match 'Pushed |Published @' -or $none -notmatch 'Skipped @sample/web 1\.3\.0-0\.tip\.20261205\.17: https://npm\.pkg\.github\.com already holds it') { "a build the feed held whole reported a package as published: $none" }
        if ($none -notmatch 'The tip build 1\.3\.0-0\.tip\.20261205\.17 published nothing new: the feeds already held all 3 of its packages') { "a build that published nothing new didn't say so: $none" }
        if (@(Get-ChildItem -LiteralPath $directory -Filter '*.npmrc').Count -gt 0) { "the registry's key was left in $directory" }
    }

    'a download cache keys each kind by what pins it, the runner''s architecture and image and the command, and by nothing else' = {
        $checkout = Join-Path $scratch 'download-keys'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $checkout 'src' 'App'), (Join-Path $checkout 'web' 'node_modules' 'left')
        $write = { param([string] $Relative, [string] $Text) [System.IO.File]::WriteAllText((Join-Path $checkout $Relative), $Text) }
        & $write 'src/App/packages.lock.json' '{"version":1,"dependencies":{"net10.0":{"Microsoft.Playwright":{"type":"Direct","resolved":"1.58.0"},"Sample.Charts":{"type":"Direct","resolved":"2.0.0"}}}}'
        & $write 'web/package-lock.json' '{"lockfileVersion":3,"packages":{"":{},"node_modules/@playwright/test":{"version":"1.58.1"},"node_modules/left-pad":{"version":"1.3.0"}}}'
        & $write 'web/node_modules/left/package-lock.json' '{"lockfileVersion":3,"packages":{}}'
        & $write 'global.json' '{"sdk":{"version":"10.0.100","workloadVersion":"10.0.100.1"}}'
        $key = {
            param([string] $Kind, [string] $Command = 'download', [string] $Image = '20261220.1', [string] $System = 'Linux', [string] $Architecture = 'X64')
            Read-TestDownloadKey -Checkout $checkout -Kind $Kind -Command $Command -Image $Image -OperatingSystem $System -Architecture $Architecture -Environment @{ DOTNET_INSTALL_DIR = Join-Path $scratch 'download-dotnet' }
        }
        $first = @{}

        foreach ($kind in 'nuget', 'npm', 'playwright', 'dotnet') {
            $first[$kind] = & $key $kind
            if ($first[$kind].cached -cne 'true' -or $first[$kind].key -cnotmatch "^download-$kind-Linux-[0-9a-f]{64}$") { "the $kind download wasn't cached under a key of its kind: $($first[$kind] | ConvertTo-Json -Compress)" }
        }

        if (@($first['dotnet'].paths) -cne @(Join-Path $scratch 'download-dotnet')) { "the dotnet download's cache doesn't hold DOTNET_INSTALL_DIR alone: $($first['dotnet'].paths)" }
        if (-not $first['playwright'].'system-packages' -or @($first['playwright'].paths) -cnotcontains $first['playwright'].'system-packages') { "Playwright on Linux doesn't cache the system packages: $($first['playwright'] | ConvertTo-Json -Compress)" }
        if ((& $key 'playwright' -System 'Windows').'system-packages') { 'Playwright on Windows names a folder of system packages' }

        # The architecture is in every key, the image and the command are in the keys that read them, and a lock file
        # under node_modules is no pin.
        foreach ($kind in 'nuget', 'npm', 'playwright', 'dotnet') {
            if ((& $key $kind -Architecture 'ARM64').key -ceq $first[$kind].key) { "the $kind download's key didn't change with the runner's architecture" }
        }
        if ((& $key 'playwright' -Image '20261227.1').key -ceq $first['playwright'].key) { "Playwright's key didn't change with the runner's image" }
        if ((& $key 'dotnet' -Image '20261227.1').key -ceq $first['dotnet'].key) { "the SDK's key didn't change with the runner's image" }
        if ((& $key 'nuget' -Image '20261227.1').key -cne $first['nuget'].key) { "NuGet's key changed with the runner's image, which doesn't pin its packages" }
        if ((& $key 'nuget' -Command 'dotnet restore other.sln').key -ceq $first['nuget'].key) { "NuGet's key didn't change with the command" }
        & $write 'web/node_modules/left/package-lock.json' '{"lockfileVersion":3,"packages":{"node_modules/x":{"version":"9.9.9"}}}'
        if ((& $key 'npm').key -cne $first['npm'].key) { "npm's key changed with a lock file under node_modules" }

        # Each pin moves its own kinds' keys alone.
        & $write 'web/package-lock.json' '{"lockfileVersion":3,"packages":{"":{},"node_modules/@playwright/test":{"version":"1.58.1"},"node_modules/left-pad":{"version":"1.3.1"}}}'
        if ((& $key 'npm').key -ceq $first['npm'].key) { "npm's key didn't change with its lock file" }
        if ((& $key 'playwright').key -cne $first['playwright'].key) { "Playwright's key changed with a lock file that kept Playwright's version" }
        & $write 'web/package-lock.json' '{"lockfileVersion":3,"packages":{"":{},"node_modules/@playwright/test":{"version":"1.59.0"},"node_modules/left-pad":{"version":"1.3.1"}}}'
        if ((& $key 'playwright').key -ceq $first['playwright'].key) { "Playwright's key didn't change with Playwright's version" }
        & $write 'src/App/packages.lock.json' '{"version":1,"dependencies":{"net10.0":{"Microsoft.Playwright":{"type":"Direct","resolved":"1.58.0"},"Sample.Charts":{"type":"Direct","resolved":"2.0.1"}}}}'
        if ((& $key 'nuget').key -ceq $first['nuget'].key) { "NuGet's key didn't change with its lock file" }
        & $write 'global.json' '{"sdk":{"version":"10.0.100","workloadVersion":"10.0.100.2"}}'
        if ((& $key 'dotnet').key -ceq $first['dotnet'].key) { "the SDK's key didn't change with the workload set" }
    }

    'a download cache is saved only by a push or a dispatch on the default branch, and by a scheduled run' = {
        $checkout = Join-Path $scratch 'download-save'
        $null = New-Item -ItemType Directory -Force -Path $checkout
        [System.IO.File]::WriteAllText((Join-Path $checkout 'packages.lock.json'), '{"version":1,"dependencies":{}}')
        $payload = Join-Path $scratch 'download-save-event.json'
        [System.IO.File]::WriteAllText($payload, '{"repository":{"default_branch":"dev"}}')

        foreach ($run in @(
                @{ Event = 'push'; Ref = 'refs/heads/dev'; Payload = $payload; Save = 'true' }
                @{ Event = 'workflow_dispatch'; Ref = 'refs/heads/dev'; Payload = $payload; Save = 'true' }
                @{ Event = 'schedule'; Ref = 'refs/heads/dev'; Payload = ''; Save = 'true' }
                @{ Event = 'push'; Ref = 'refs/heads/integration/batch'; Payload = $payload; Save = 'false' }
                @{ Event = 'push'; Ref = 'refs/heads/candidate'; Payload = $payload; Save = 'false' }
                @{ Event = 'pull_request'; Ref = 'refs/pull/3/merge'; Payload = $payload; Save = 'false' }
                @{ Event = 'workflow_dispatch'; Ref = 'refs/heads/integration/batch'; Payload = $payload; Save = 'false' }
                @{ Event = 'pull_request_target'; Ref = 'refs/heads/dev'; Payload = $payload; Save = 'false' }
                @{ Event = 'workflow_run'; Ref = 'refs/heads/dev'; Payload = $payload; Save = 'false' })) {
            $read = Read-TestDownloadKey -Checkout $checkout -Kind 'nuget' -Event $run.Event -Ref $run.Ref -Payload $run.Payload
            if ($read.save -cne $run.Save) { "a $($run.Event) run on $($run.Ref) gave save=$($read.save), where it saves $(if ($run.Save -ceq 'true') { 'a miss' } else { 'nothing' })" }
        }

        $uncached = Read-TestDownloadKey -Checkout $checkout -Kind 'npm' -Event 'push' -Ref 'refs/heads/dev' -Payload $payload
        if ($uncached.save -cne 'false') { 'a download run uncached was saved' }

        # The action saves only where the key says the run saves and the cache missed, through actions pinned to commits.
        $action = [System.IO.File]::ReadAllText((Join-Path $root 'actions' 'download-cache' 'action.yml'))
        if ($action -notmatch "(?m)^      if: steps\.key\.outputs\.save == 'true' && steps\.restore\.outputs\.cache-hit != 'true'\r?\n      uses: actions/cache/save@[0-9a-f]{40} # v\S+\r?$") { "the action's save step doesn't run on a miss alone, where the run saves" }
        if ($action -notmatch "(?m)^      if: steps\.key\.outputs\.cached == 'true'\r?\n      uses: actions/cache/restore@[0-9a-f]{40} # v\S+\r?$") { "the action's restore step doesn't run where the download is cached, through a pinned action" }
    }

    'a download whose pins the checkout lacks runs uncached, saying which pin is missing, and its command runs either way' = {
        $checkout = Join-Path $scratch 'download-unpinned'
        $null = New-Item -ItemType Directory -Force -Path $checkout
        [System.IO.File]::WriteAllText((Join-Path $checkout 'packages.lock.json'), '{"version":1,"dependencies":{"net10.0":{"Microsoft.Playwright":{"type":"Direct","resolved":"1.58.0"}}}}')
        [System.IO.File]::WriteAllText((Join-Path $checkout 'global.json'), '{"sdk":{"version":"10.0.100"}}')
        $installed = @{ DOTNET_INSTALL_DIR = Join-Path $scratch 'download-unpinned-dotnet' }

        foreach ($case in @(
                @{ Kind = 'npm'; Image = '20261220.1'; Environment = @{}; Says = 'no package-lock\.json in the checkout pins its npm packages' }
                @{ Kind = 'playwright'; Image = ''; Environment = @{}; Says = "the runner's image isn't known" }
                @{ Kind = 'dotnet'; Image = '20261220.1'; Environment = @{ DOTNET_INSTALL_DIR = '' }; Says = "the job installs the SDK into the runner's own folder" }
                @{ Kind = 'dotnet'; Image = '20261220.1'; Environment = $installed; Says = 'global\.json pins no workload set' })) {
            $read = Read-TestDownloadKey -Checkout $checkout -Kind $case.Kind -Image $case.Image -Environment $case.Environment
            if ($read.cached -cne 'false' -or $read.key -or @($read.paths | Where-Object { $_ }).Count -gt 0) { "the $($case.Kind) download was cached without its pins: $($read | ConvertTo-Json -Compress)" }
            if ($read.Said -notmatch "The $($case.Kind) download runs uncached: $($case.Says)") { "the $($case.Kind) download didn't say which pin it lacks: $($read.Said)" }
        }

        $script = Join-Path $root 'actions' 'download-cache' 'Invoke-DownloadCommand.ps1'
        $marker = Join-Path $scratch 'download-unpinned-ran'
        $ran = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $checkout -Command "try { & '$script' -Command `"[System.IO.File]::WriteAllText('$marker', 'ran'); exit 0`" } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $marker)) { "the command didn't run: $ran" }
        $failed = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $checkout -Command "try { & '$script' -Command 'exit 3' } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
        if ($LASTEXITCODE -eq 0) { "a command that failed didn't fail the step: $failed" }
    }

    'a download places the system packages a cache held in apt''s archive before its command, and keeps those apt downloaded' = {
        $directory = Join-Path $scratch 'download-system'
        $archive = Join-Path $directory 'archive'
        $held = Join-Path $directory 'held'
        $null = New-Item -ItemType Directory -Force -Path $archive, $held
        [System.IO.File]::WriteAllText((Join-Path $archive 'libwoff1_1.0.2_amd64.deb'), 'woff')
        $script = Join-Path $root 'actions' 'download-cache' 'Invoke-DownloadCommand.ps1'

        # A miss on the default branch: apt downloads into its archive, and the packages are kept for the cache.
        $kept = (& $pwsh -NoProfile -NonInteractive -Command "try { & '$script' -Command `"[System.IO.File]::WriteAllText('$(Join-Path $archive 'libgles2_1.7.0_amd64.deb')', 'gles')`" -SystemPackages '$held' -Archive '$archive' -Keep } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
        $names = @(Get-ChildItem -LiteralPath $held -Filter '*.deb' | ForEach-Object Name | Sort-Object)
        if ($LASTEXITCODE -ne 0 -or ($names -join ',') -cne 'libgles2_1.7.0_amd64.deb,libwoff1_1.0.2_amd64.deb') { "the packages apt's archive held weren't kept: $($names -join ', '): $kept" }

        # A hit: the packages are in the archive before the command runs, and nothing is kept.
        Remove-Item -LiteralPath $archive -Recurse -Force
        $null = New-Item -ItemType Directory -Path $archive
        $placed = (& $pwsh -NoProfile -NonInteractive -Command "try { & '$script' -Command `"if (-not [System.IO.File]::Exists('$(Join-Path $archive 'libgles2_1.7.0_amd64.deb')')) { exit 4 }`" -SystemPackages '$held' -Archive '$archive' } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
        if ($LASTEXITCODE -ne 0 -or $placed -notmatch 'Placed the 2 system packages the cache held in') { "the packages the cache held weren't in apt's archive when the command ran: $placed" }
    }

    'the nightly run files each job that failed as an issue labeled nightly, or adds the night to the one open for it' = {
        $results = '{"plan":{"result":"success"},"documents":{"result":"failure"},"module":{"result":"skipped"},"watcher":{"result":"failure"}}'
        $calls = @(Invoke-NightlyIssue -Results $results -Open @(@{ number = 4; title = 'The nightly run fails in watcher' }; @{ number = 5; title = 'The nightly run fails in module' }))
        $written = @($calls | Where-Object { $_ -notmatch '^(label|issue) list' })
        $run = 'https://github.com/sample-org/sample/actions/runs/7'

        if ($written.Count -ne 3) { "the run wrote $($written.Count) times: $($written -join ' | ')" }
        if (-not ($written -match '^label create nightly ')) { "the label nightly wasn't created where the repository lacked it: $($written -join ' | ')" }
        if (-not ($written -clike "issue create --title The nightly run fails in documents --body The nightly run failed in documents on dev's commit 0123abc, in $run. --label nightly")) { "documents' failure wasn't filed as an issue labeled nightly: $($written -join ' | ')" }
        if (-not ($written -clike "issue comment 4 --body The nightly run failed in watcher on dev's commit 0123abc, in $run.")) { "watcher's failure wasn't added to the issue open for it: $($written -join ' | ')" }
        if ($written -match 'module|plan') { "a job that didn't fail was filed: $($written -join ' | ')" }
        if (-not ($calls -match '^issue list .*--label nightly')) { "the open issues weren't read by their label: $($calls -join ' | ')" }
    }

    'a nightly run without a failure files nothing, and one that can''t file a failure fails, naming it' = {
        $quiet = @(Invoke-NightlyIssue -Results '{"plan":{"result":"success"},"documents":{"result":"skipped"}}')
        if ($quiet.Count -gt 0) { "a run without a failure called gh: $($quiet -join ' | ')" }

        $refused = try { $null = Invoke-NightlyIssue -Results '{"documents":{"result":"failure"}}' -Labels 'nightly' -Failing 'issue create'; 'nothing' } catch { $_.Exception.Message }
        if ($refused -cne 'Opening an issue for the failure of documents failed with exit code 1: gh: HTTP 403') { "a failure to open the issue gave: $refused" }
    }

    'the gate''s record names the checked-out commit, the version it declares and each package by digest, and refuses a record it can''t vouch for' = {
        $repository = New-TestRepository -Name 'gate-record'
        $clone = $repository.Clone
        [System.IO.File]::WriteAllText((Join-Path $clone 'VERSION'), "1.2.0-preview.3`n")
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'VERSION'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'version'
        $commit = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $packages = Join-Path $repository.Directory 'packages'
        $nuget = New-TestNuGetPackage -Directory $packages -Id 'Sample.Core' -Version '1.2.0-preview.3'
        $npm = New-TestNpmPackage -Directory $packages -Id '@sample/web' -Version '1.2.0-preview.3'
        $empty = Join-Path $repository.Directory 'empty'
        $null = New-Item -ItemType Directory -Path $empty
        $script = Join-Path $root 'actions' 'gate-record' 'Save-GateRecord.ps1'
        $path = Join-Path $repository.Directory 'record' 'gate-record.json'
        # A refusal is written as its message alone, which the console would wrap to its width and color.
        $save = {
            param([string] $Commit, [string] $VersionCommand, [string] $Packages)
            (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "try { & '$script' -Commit $Commit -VersionCommand `"$VersionCommand`" -Packages '$Packages' -Path '$path' } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
        }

        $saved = & $save $commit '(Get-Content VERSION -Raw).Trim()' $packages
        $savedCode = $LASTEXITCODE

        if ($savedCode -ne 0) { "the record wasn't saved: $saved" }
        else {
            $record = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
            $expected = @(foreach ($file in $nuget, $npm) { "$(Split-Path -Leaf $file)=$((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant())" }) | Sort-Object
            $named = @($record.packages | ForEach-Object { "$($_.name)=$($_.sha256)" }) | Sort-Object

            if ($record.commit -cne $commit -or $record.version -cne '1.2.0-preview.3') { "the record named $($record.commit) at $($record.version), not $commit at 1.2.0-preview.3" }
            if (($named -join ', ') -cne ($expected -join ', ')) { "the record named the packages $($named -join ', '), not $($expected -join ', ')" }
        }

        # A relative packages path is read from the checkout, even where the version command moves elsewhere.
        $moved = & $save $commit "Set-Location ..; '1.2.0-preview.3'" (Join-Path '..' 'packages')
        if ($LASTEXITCODE -ne 0 -or @((Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).packages).Count -ne 2) { "a relative packages path wasn't read from the checkout after the version command moved: $moved" }

        # The version command runs in a PowerShell of its own, so one that exits leaves the record to be written.
        Remove-Item -LiteralPath $path -Force
        $exited = & $save $commit "'1.2.0-preview.3'; exit 0" $packages
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { "a version command that exits ended the record: $exited" }

        $unpackaged = & $save $commit '(Get-Content VERSION -Raw).Trim()' ''
        if ($LASTEXITCODE -ne 0 -or @((Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).packages).Count -ne 0) { "a project that publishes no packages wasn't recorded with none: $unpackaged" }

        # git that writes to stderr, as a trace or a warning does, leaves the commit read from what it writes to stdout.
        $traced = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "`$env:GIT_TRACE = '1'; try { & '$script' -Commit $commit -VersionCommand '(Get-Content VERSION -Raw).Trim()' -Path '$path' } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
        if ($LASTEXITCODE -ne 0) { "a record whose git wrote a trace to stderr wasn't saved: $traced" }

        # A step run outside the checkout, as one without the action's path where a job checks the repository out under
        # a path, is refused, naming where it ran and what git said. The scratch folder sits inside this repository, so
        # git looks no higher than it.
        $workspace = $repository.Directory
        $outside = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $workspace -Command "`$env:GIT_CEILING_DIRECTORIES = '$scratch'; try { & '$script' -Commit $commit -VersionCommand `"'1.2.0-preview.3'`" -Path record/outside.json } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
        if ($LASTEXITCODE -eq 0 -or -not $outside.Contains("Refused: git can't read the commit checked out in $workspace, and exited with 128: fatal: not a git repository")) { "a record made outside the checkout wasn't refused, naming why: $outside" }

        $refusals = [ordered]@{
            'another commit'      = @(& $save $repository.First '(Get-Content VERSION -Raw).Trim()' $packages), "Refused: The workflow checked out $commit in $clone; the record is of the commit the run checked, $($repository.First)."
            'a version that isn''t one' = @(& $save $commit "'next'" $packages), "Refused: The version command printed 'next', which isn't a version by the version rules."
            'a version command that fails' = @(& $save $commit 'exit 3' $packages), 'Refused: The version command exited with 3.'
            'a missing directory' = @(& $save $commit '(Get-Content VERSION -Raw).Trim()' (Join-Path $repository.Directory 'absent')), "Refused: The packages directory $(Join-Path $repository.Directory 'absent') doesn't exist."
            'an empty directory'  = @(& $save $commit '(Get-Content VERSION -Raw).Trim()' $empty), "Refused: The packages directory $empty holds no package."
        }

        foreach ($name in $refusals.Keys) {
            $answer, $message = $refusals[$name]
            if (-not $answer.Contains($message)) { "$name wasn't refused with '$message': $answer" }
        }
    }

    'the gate record''s step runs in the checkout its path names, as its action defines it' = {
        $step = Read-TestActionStep -Action 'gate-record' -Step 'Record the commit'

        if (-not $step.Command -or $step.Environment.Count -eq 0) { "the step's run line or environment wasn't found in action.yml: $($step.Command)" }

        # A job that checks the repository out under a path gives it as path, and one that checks it out at the
        # workspace gives none.
        foreach ($checkout in 'checkout', '') {
            $workspace = Join-Path $scratch "gate-record-step-$(if ($checkout) { 'path' } else { 'root' })"
            $directory = if ($checkout) { Join-Path $workspace $checkout } else { $workspace }
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $directory 'artifacts'), (Join-Path $workspace 'temp')
            $null = Invoke-TestGit -Path $directory -Arguments 'init', '--quiet', '--initial-branch=dev'
            [System.IO.File]::WriteAllText((Join-Path $directory 'VERSION'), "1.2.0-preview.3`n")
            $null = Invoke-TestGit -Path $directory -Arguments 'add', '--', 'VERSION'
            $null = Invoke-TestGit -Path $directory -Arguments 'commit', '--quiet', '-m', 'version'
            $commit = Invoke-TestGit -Path $directory -Arguments 'rev-parse', 'HEAD'
            $null = New-TestNuGetPackage -Directory (Join-Path $directory 'artifacts') -Id 'Sample.Core' -Version '1.2.0-preview.3'
            $given = @{ commit = $commit; 'version-command' = '(Get-Content VERSION -Raw).Trim()'; packages = 'artifacts' }
            if ($checkout) { $given['path'] = $checkout }

            # The runner reads a working-directory that isn't rooted from the workspace.
            $start = Expand-TestActionText -Text $step.Working -Given $given -Defaults $step.Defaults
            $start = if (-not $start) { $workspace } elseif ([System.IO.Path]::IsPathRooted($start)) { $start } else { [System.IO.Path]::GetFullPath((Join-Path $workspace $start)) }
            $variables = @{ GITHUB_ACTION_PATH = Join-Path $root 'actions' 'gate-record'; GITHUB_WORKSPACE = $workspace; RUNNER_TEMP = Join-Path $workspace 'temp'; GIT_CEILING_DIRECTORIES = $scratch }
            foreach ($name in $step.Environment.Keys) { $variables[$name] = Expand-TestActionText -Text $step.Environment[$name] -Given $given -Defaults $step.Defaults }
            $label = if ($checkout) { "a checkout under the path $checkout" } else { 'a checkout at the workspace, with no path' }

            # The runner fails a step whose working directory doesn't exist, where pwsh would start in the test's own.
            if (-not (Test-Path -LiteralPath $start -PathType Container)) { "the step for $label would start in $start, which doesn't exist"; continue }

            $saved = @{}
            foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $variables[$name]) }

            try {
                $output = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $start -Command "try { $($step.Command) } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
                $code = $LASTEXITCODE
            }
            finally {
                foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }

            $record = Join-Path $workspace 'temp' 'gate-record' 'gate-record.json'

            if ($code -ne 0 -or -not (Test-Path -LiteralPath $record)) { "$label wasn't recorded: $output" }
            else {
                $recorded = Get-Content -LiteralPath $record -Raw | ConvertFrom-Json
                if ($recorded.commit -cne $commit -or $recorded.version -cne '1.2.0-preview.3' -or @($recorded.packages).Count -ne 1) { "$label was recorded as $($recorded.commit) at $($recorded.version) with $(@($recorded.packages).Count) packages" }
            }
        }
    }

    'the documents'' check names a broken link and a Mermaid diagram that doesn''t parse, and fails' = {
        $directory = Join-Path $scratch 'documents-check'
        $fence = '`' * 3
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $directory '.sandbox')
        $null = Write-TestStandardDocuments -Path $directory -Readme (@('', '[broken](missing.md)', '', "${fence}mermaid", 'notADiagram', $fence) -join "`n")

        # The root's tools folder is the repository's own, so the parser installed for the gate is reused.
        $shared = Join-Path $root '.sandbox' 'tools'
        $tools = Join-Path $directory '.sandbox' 'tools'
        $null = New-Item -ItemType Directory -Force -Path $shared
        $null = New-Item -ItemType $(if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }) -Path $tools -Target $shared

        try {
            # A run beside this one may hold the shared parser's install and say so, so the parser is installed first.
            $null = & $pwsh -NoProfile -NonInteractive -File (Join-Path $root 'actions' 'documents' 'Test-Document.ps1') -Root $directory 2>&1
            $output = @(& $pwsh -NoProfile -NonInteractive -File (Join-Path $root 'actions' 'documents' 'Test-Document.ps1') -Root $directory 2>&1 | ForEach-Object { "$_" })
            $code = $LASTEXITCODE
        }
        finally {
            # The link alone is removed, never the folder it points to.
            [System.IO.Directory]::Delete($tools)
        }

        $expected = @(
            'Checked 5 documents, the 15 links they give and the 1 Mermaid diagram they hold.'
            '  README.md:17 links to missing.md, and missing.md doesn''t exist'
            '  README.md holds a Mermaid diagram that doesn''t parse, at line 20: No diagram type detected matching given configuration for text: notADiagram'
            'The documents'' check failed: 2 problems.'
        )

        if ($code -ne 1) { "the check exited with $code, where its problems fail it" }
        if (($output -join ' | ') -cne ($expected -join ' | ')) { "the check wrote: $($output -join ' | ')" }
    }

    'the documents'' action reads each checkout its checkouts input names in the workspace, at the release given with it' = {
        $directory = Join-Path $scratch 'documents-checkouts'
        $other = Join-Path $directory 'other'
        $null = New-Item -ItemType Directory -Force -Path $other
        $null = Invoke-TestGit -Path $other -Arguments 'init', '--quiet', '--initial-branch=main'
        [System.IO.File]::WriteAllText((Join-Path $other 'guide.md'), "# Guide`n`n## Using it`n")
        $null = Invoke-TestGit -Path $other -Arguments 'add', '--', 'guide.md'
        $null = Invoke-TestGit -Path $other -Arguments 'commit', '--quiet', '-m', 'guide'
        $null = Invoke-TestGit -Path $other -Arguments 'tag', 'v1.0.0'
        $null = Invoke-TestGit -Path $other -Arguments 'remote', 'add', 'origin', 'https://github.com/other-org/other.git'
        [System.IO.File]::WriteAllText((Join-Path $directory 'README.md'), "# Sample`n`n[kept](https://github.com/other-org/other/blob/v1.0.0/guide.md#using-it) [gone](https://github.com/other-org/other/blob/v1.0.0/guide.md#no-such) [earlier](https://github.com/other-org/other/blob/v0.9.0/guide.md)`n")
        $step = Read-TestActionStep -Action 'documents' -Step 'Check the documents'
        $runStep = {
            param([hashtable] $Given)
            $variables = @{ GITHUB_ACTION_PATH = Join-Path $root 'actions' 'documents'; GITHUB_WORKSPACE = $directory; GITHUB_REPOSITORY = 'sample-org/sample' }
            foreach ($name in $step.Environment.Keys) { $variables[$name] = Expand-TestActionText -Text $step.Environment[$name] -Given $Given -Defaults $step.Defaults }
            $saved = @{}
            foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $variables[$name]) }

            try {
                @(& $pwsh -NoProfile -NonInteractive -Command $step.Command 2>&1 | ForEach-Object { "$_" })
            }
            finally {
                foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }
        }

        $read = & $runStep @{ checkouts = 'other=v1.0.0' }
        $unread = & $runStep @{}
        $gone = '  README.md:3 links to https://github.com/other-org/other/blob/v1.0.0/guide.md#no-such, and its document at v1.0.0 doesn''t have a heading or id #no-such'
        $earlier = '  README.md:3 links to https://github.com/other-org/other/blob/v0.9.0/guide.md, where a link into other-org/other outside an entry of a record of the past names the release its checkout is given at, v1.0.0'

        if ($read -cnotcontains $gone -or $read -cnotcontains $earlier) { "the checkout the input names wasn't read at its release: $($read -join ' | ')" }
        if (@($read | Where-Object { $_ -match 'using-it' }).Count -gt 0) { "a link the checkout holds was named: $($read -join ' | ')" }
        if (@($unread | Where-Object { $_ -match 'other-org/other' }).Count -gt 0) { "a link into a repository with no checkout given was checked: $($unread -join ' | ')" }
    }

    'the documents'' action holds the documents to the standard, with no input to turn it off, and names an unrecorded document apart' = {
        $directory = Join-Path $scratch 'documents-standard'
        $write = { param($name, [string[]] $text) [System.IO.File]::WriteAllText((Join-Path $directory $name), ($text -join "`n")) }
        $null = Write-TestStandardDocuments -Path $directory
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $directory 'docs' 'proposals' 'rejected')

        & $write 'docs/decisions.md' '# Decisions', '', '[Roadmap](roadmap.md) · [Rejected proposals](roadmap.md#rejected-proposals)', '',
        '- **Decided:** [the design](https://github.com/sample-org/sample/blob/main/docs/proposals/rejected/linked-design.md).'
        & $write 'CHANGELOG.md' '# Changelog', '', '[Roadmap](docs/roadmap.md) · [Decisions](docs/decisions.md)', '', '## `1.0.0`', '', '*Unreleased*', '', '- **A change** outside the categories.'
        & $write 'docs/proposals/rejected/area-design.md' '# Area'
        & $write 'docs/proposals/rejected/linked-design.md' '# Linked'
        $step = Read-TestActionStep -Action 'documents' -Step 'Check the documents'

        if (-not $step.Command -or $step.Environment.Count -eq 0) { "the step's run line or environment wasn't found in action.yml: $($step.Command)" }
        if ($step.Defaults.ContainsKey('standard')) { 'action.yml gives a standard input, which could turn the standard off' }

        # The step's run line, run as the runner runs it, with the inputs given and the defaults of the rest.
        $runStep = {
            param([hashtable] $Given)
            $variables = @{ GITHUB_ACTION_PATH = Join-Path $root 'actions' 'documents'; GITHUB_WORKSPACE = $directory; GITHUB_REPOSITORY = 'sample-org/sample' }
            foreach ($name in $step.Environment.Keys) { $variables[$name] = Expand-TestActionText -Text $step.Environment[$name] -Given $Given -Defaults $step.Defaults }
            $saved = @{}
            foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $variables[$name]) }

            try {
                $output = @(& $pwsh -NoProfile -NonInteractive -Command $step.Command 2>&1 | ForEach-Object { "$_" })
                [pscustomobject]@{ Output = $output; Code = $LASTEXITCODE }
            }
            finally {
                foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }
        }

        $run = & $runStep @{}
        $expected = @(
            'Checked 7 documents, the 15 links they give and the 0 Mermaid diagrams they hold.'
            '  CHANGELOG.md''s unreleased entry, 1.0.0, gives its changes outside the standard''s categories'
            '  Unrecorded: docs/proposals/rejected/area-design.md is a rejected proposal, and no decision in docs/decisions.md links it'
            'The documents'' check failed: 1 problem and 1 unrecorded document.'
        )

        if ($run.Code -ne 1) { "the check exited with $($run.Code), where its problem and its unrecorded document fail it" }
        if (($run.Output -join ' | ') -cne ($expected -join ' | ')) { "the check wrote: $($run.Output -join ' | ')" }
    }

    'each action''s metadata, each workflow and each rendering of the release workflow template loads as GitHub reads it' = {
        Install-TestYamlParser
        Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1')
        $yaml = { param([string] $Folder, [switch] $Recurse) @(Get-ChildItem -LiteralPath (Join-Path $root $Folder) -File -Recurse:$Recurse | Where-Object Name -Match $(if ($Recurse) { '^action\.ya?ml$' } else { '\.ya?ml$' })) }
        $groups = [ordered]@{
            'actions'              = & $yaml 'actions' -Recurse
            'automation workflows' = & $yaml (Join-Path 'automation' 'workflows')
            'CI workflows'         = & $yaml (Join-Path '.github' 'workflows')
        }

        foreach ($group in $groups.Keys) {
            if ($groups[$group].Count -eq 0) { "found none of the $group" }

            foreach ($file in $groups[$group]) {
                Test-TestYamlText -Name ([System.IO.Path]::GetRelativePath($root, $file.FullName).Replace('\', '/')) -Text ([System.IO.File]::ReadAllText($file.FullName)) -Action:($group -ceq 'actions')
            }
        }

        # The template renders each of its parts in one project and none in the other.
        $template = [System.IO.File]::ReadAllText((Join-Path $root 'templates' 'release.yml'))
        $values = '"gateWorkflow": "full.yml", "versionCommand": "(Get-Content VERSION -Raw).Trim()", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample''s", "environment": "release", "timeoutMinutes": 90'
        $projects = [ordered]@{
            'every part' = ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text "{ ""publishing"": { ""nuget"": [""https://api.nuget.org/v3/index.json"", ""https://nuget.pkg.github.com/sample-org/index.json""], ""npm"": [""https://packages.example.org/npm/""] }, ""release"": { $values } }"
            'no part'    = ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text '{ "release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04" } }'
        }

        foreach ($name in $projects.Keys) {
            Test-TestYamlText -Name "the release workflow template rendered with $name" -Text (Get-ReleaseWorkflowText -Template $template -Project $projects[$name] -Version $release -Commit $TestActionCommit)
        }

        # Planted texts the runner refuses: a description that holds a colon and a space, as 1.0.0-rc.5's documents
        # action gave, a URL with a port in a flow mapping, two documents, an anchor in an action's metadata, a
        # duplicate key, and an alias to no anchor.
        $planted = [ordered]@{
            'description' = @("name: Documents`ndescription: Checks every document, and holds them to the standard too: the places`n", $false, 'description doesn''t load as YAML, at line 2, column ')
            'flow'        = @("name: Sample`nenv: {URL: http://localhost:5000}`n", $false, 'flow doesn''t load as YAML, at line 2, column ')
            'documents'   = @("name: One`n---`nname: Two`n", $false, 'documents holds 2 YAML documents, where GitHub reads one')
            'anchor'      = @("name: Sample`ndescription: &text Sample`nauthor: *text`n", $true, 'anchor gives an anchor or an alias, text, at line 2, which GitHub''s runner refuses in an action''s metadata')
            'duplicate'   = @("name: One`nname: Two`n", $false, 'duplicate doesn''t load as YAML, at line 2, column 1: Duplicate key')
            'alias'       = @("name: Sample`ndescription: *text`n", $false, 'alias doesn''t load as YAML: The anchor ''text'' does not exist')
        }

        foreach ($name in $planted.Keys) {
            $text, $action, $expected = $planted[$name]
            $found = @(Test-TestYamlText -Name $name -Text $text -Action:$action)
            if ($found.Count -ne 1 -or -not $found[0].StartsWith($expected, [System.StringComparison]::Ordinal)) { "the planted $name was read as: $($found -join ' | ')" }
        }

        if (@(Test-TestYamlText -Name 'workflow' -Text "name: Sample`ndescription: &text Sample`nauthor: *text`n").Count -ne 0) { 'a workflow''s anchor was refused, where GitHub reads one in a workflow' }
    }

    'each workflow and each rendering of the release workflow template passes actionlint, which names a key GitHub doesn''t know and an expression it can''t read' = {
        $actionlint = Install-TestActionlint
        Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1')
        # Each diagnostic on a line of its own, the shell and Python linters left out, as the gate holds neither.
        $lint = {
            param([string[]] $Path, [string[]] $Ignore)
            Push-Location -LiteralPath $root

            try {
                $found = @(& $actionlint -oneline -no-color -shellcheck= -pyflakes= @($Ignore | Where-Object { $_ } | ForEach-Object { '-ignore'; $_ }) -- @Path 2>&1 | ForEach-Object { "$_" })
                [pscustomobject]@{ Found = $found; ExitCode = $LASTEXITCODE }
            }
            finally {
                Pop-Location
            }
        }
        $workflows = @(foreach ($folder in (Join-Path '.github' 'workflows'), (Join-Path 'automation' 'workflows')) {
                Get-ChildItem -LiteralPath (Join-Path $root $folder) -File | Where-Object Name -Match '\.ya?ml$' | ForEach-Object { [System.IO.Path]::GetRelativePath($root, $_.FullName) }
            })

        if ($workflows.Count -eq 0) { 'found no workflow to lint' }
        $checked = & $lint -Path $workflows
        if ($checked.ExitCode -ne 0 -or $checked.Found.Count -gt 0) { "actionlint exited with $($checked.ExitCode) on the workflows: $($checked.Found -join ' | ')" }

        # The template renders each of its parts in one project and none in the other.
        $template = [System.IO.File]::ReadAllText((Join-Path $root 'templates' 'release.yml'))
        $values = '"gateWorkflow": "full.yml", "versionCommand": "(Get-Content VERSION -Raw).Trim()", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample''s", "environment": "release", "timeoutMinutes": 90'
        $projects = [ordered]@{
            'every-part' = ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text "{ ""publishing"": { ""nuget"": [""https://api.nuget.org/v3/index.json"", ""https://nuget.pkg.github.com/sample-org/index.json""], ""npm"": [""https://packages.example.org/npm/""] }, ""release"": { $values } }"
            'no-part'    = ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text '{ "release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04" } }'
        }
        $folder = Join-Path $scratch 'actionlint-release'
        $null = New-Item -ItemType Directory -Force -Path $folder
        $rendered = @(foreach ($name in $projects.Keys) {
                $path = Join-Path $folder "$name.yml"
                [System.IO.File]::WriteAllText($path, (Get-ReleaseWorkflowText -Template $template -Project $projects[$name] -Version $release -Commit $TestActionCommit))
                $path
            })

        # The README's note on queue gives the one diagnostic a project ignores, and it goes once actionlint takes the
        # key: then the rendering with every part passes with no ignore, and this case says so.
        $queue = 'unexpected key "queue" for "concurrency" section'
        $checked = & $lint -Path $rendered -Ignore $queue
        if ($checked.ExitCode -ne 0 -or $checked.Found.Count -gt 0) { "actionlint exited with $($checked.ExitCode) on the release workflow template's renderings: $($checked.Found -join ' | ')" }
        $unignored = & $lint -Path $rendered
        $other = @($unignored.Found | Where-Object { -not $_.Contains($queue) })
        if ($unignored.Found.Count -eq 0) { "actionlint $TestActionlintVersion takes the release workflow's queue, so the ignore and the README's note on it go" }
        if ($other.Count -gt 0) { "actionlint named more than queue in the release workflow template's renderings: $($other -join ' | ')" }

        # Planted workflows: a key GitHub doesn't know for a job, and an expression that doesn't parse.
        $planted = [ordered]@{
            'key'        = @("on: push`njobs:`n  check:`n    runs-on: ubuntu-24.04`n    timeout-minute: 5`n    steps:`n      - run: echo`n", ':5:5: unexpected key "timeout-minute" for "job" section', '[syntax-check]')
            'expression' = @("on: push`njobs:`n  check:`n    runs-on: ubuntu-24.04`n    steps:`n      - run: echo `${{ github.event.( }}`n", ':6:36: unexpected token "("', '[expression]')
        }

        foreach ($name in $planted.Keys) {
            $text, $expected, $kind = $planted[$name]
            $path = Join-Path $folder "planted-$name.yml"
            [System.IO.File]::WriteAllText($path, $text)
            $checked = & $lint -Path $path
            if ($checked.ExitCode -eq 0 -or $checked.Found.Count -ne 1 -or -not $checked.Found[0].Contains($expected) -or -not $checked.Found[0].EndsWith($kind)) { "the planted $name was linted as: $($checked.Found -join ' | ')" }
        }
    }

    'the documents'' check lists each advisory finding, and a finding fails nothing' = {
        $directory = Join-Path $scratch 'documents-findings'
        $null = Write-TestStandardDocuments -Path $directory
        $script = Join-Path $root 'actions' 'documents' 'Test-Document.ps1'
        $check = { @(& $pwsh -NoProfile -NonInteractive -File $script -Root $directory 2>&1 | ForEach-Object { "$_" }); $LASTEXITCODE }

        # The same documents, without and with one a finding marks: a document over 32 KB with one heading.
        $without = & $check
        [System.IO.File]::WriteAllText((Join-Path $directory 'docs' 'large.md'), "# Large`n`n$('A sentence that fills the document. ' * 1000)")
        $with = & $check
        $finding = '  Finding: docs/large.md is 35 KB with 1 heading, over 32 KB and over 16 KB to each heading'
        $kept = @($with | Select-Object -SkipLast 1 | Where-Object { $_ -cne $finding -and $_ -notlike 'Checked *' })
        $before = @($without | Select-Object -SkipLast 1 | Where-Object { $_ -notlike 'Checked *' })

        if (@($with) -cnotcontains $finding) { "the check with a large document wrote: $(@($with) -join ' | ')" }
        if ($without[-1] -ne 0 -or $with[-1] -ne 0) { "the check exited with $($without[-1]) without the finding and $($with[-1]) with it, where documents that meet the standard pass" }
        if (($kept -join "`n") -cne ($before -join "`n")) { "the finding changed what else the check wrote: $($kept -join ' | ')" }
    }

    'the release check holds a tag to the full gate''s record of its commit and version' = {
        $repository = New-TestRepository -Name 'release-record'
        $clone = $repository.Clone
        [System.IO.File]::WriteAllText((Join-Path $clone 'VERSION'), "1.2.0`n")
        [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.2.0```n`n*December 5, 2026*`n`n- A change.`n")
        $projectText = '{ "release": { "gateWorkflow": "ci.yml", "versionCommand": "(Get-Content VERSION -Raw).Trim()", "runner": "ubuntu-24.04" } }'
        Set-TestProjectFile -Path $clone -Text $projectText
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'VERSION', 'CHANGELOG.md', 'dev-workflows.json', '.github/workflows/release.yml'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.2.0'
        $commit = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'tag', '-a', 'v1.2.0', '-m', 'sample 1.2.0'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:main', 'refs/tags/v1.2.0'
        $script = Join-Path $root 'actions' 'release-check' 'Test-Release.ps1'

        # GitHub, as a PowerShell of its own reads it: the tag's signature verified, and the full gate passed on a push of
        # candidate at the tagged commit, keeping the record CHECK_RECORD holds, where it holds one.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    if ($path -like '*/git/tags/*') { '{"verification":{"verified":true,"reason":"valid"}}'; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=candidate*' -and $path -like "*head_sha=$env:CHECK_COMMIT*") { '{"workflow_runs":[{"id":31,"head_sha":"' + $env:CHECK_COMMIT + '","status":"completed","conclusion":"success"}]}'; return }
    if ($path -like '*/actions/runs/31/artifacts?name=gate-record*') { if ($env:CHECK_RECORD) { '{"artifacts":[{"name":"gate-record","expired":false}]}' } else { '{"artifacts":[]}' }; return }
    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
        $directory = $args[$args.IndexOf('--dir') + 1]
        $null = New-Item -ItemType Directory -Force -Path $directory
        [System.IO.File]::WriteAllText((Join-Path $directory 'gate-record.json'), $env:CHECK_RECORD)
        return
    }
    '{"workflow_runs":[]}'
}
'@
        $record = { param([string] $Commit, [string] $Version) '{ "commit": "' + $Commit + '", "version": "' + $Version + '", "packages": [] }' }
        # The check reads the changelog relative to the checkout PowerShell stands in, which the process's own directory
        # isn't.
        $elsewhere = Join-Path $repository.Directory 'elsewhere'
        $null = New-Item -ItemType Directory -Path $elsewhere
        $check = { param([string] $VersionCommand = '(Get-Content VERSION -Raw).Trim()', [string] $ActionCommit = $TestActionCommit) (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "$gh`n[Environment]::CurrentDirectory = '$elsewhere'`n& '$script' -ActionCommit '$ActionCommit' -Repository sample-org/sample -Tag v1.2.0 -GateWorkflow ci.yml -VersionCommand '$VersionCommand'; exit `$LASTEXITCODE" 2>&1) -join "`n" }
        # The check writes the step's outputs and summary where a runner names them, so a case run in CI names none.
        $saved = @{ CHECK_COMMIT = $env:CHECK_COMMIT; CHECK_RECORD = $env:CHECK_RECORD; GITHUB_OUTPUT = $env:GITHUB_OUTPUT; GITHUB_STEP_SUMMARY = $env:GITHUB_STEP_SUMMARY; RUNNER_TEMP = $env:RUNNER_TEMP; GH_TOKEN = $env:GH_TOKEN }
        $env:CHECK_COMMIT = $commit
        $env:GH_TOKEN = 'secret'
        $env:GITHUB_OUTPUT = $null
        $env:GITHUB_STEP_SUMMARY = $null
        $env:RUNNER_TEMP = Join-Path $repository.Directory 'runner'
        $null = New-Item -ItemType Directory -Path $env:RUNNER_TEMP

        try {
            $env:CHECK_RECORD = & $record $commit '1.2.0'
            $held = & $check
            if ($LASTEXITCODE -ne 0 -or $held -notmatch "holds\s+Record\s+Run 31's record names $commit at 1\.2\.0") { "a tag the record names wasn't held: $held" }
            # A project whose release names no packages artifact publishes no package, so its tag alone is checked.
            if ($held -notmatch 'holds\s+Packages\s+The project publishes no package, so the tag is the release' -or $held -match 'Release manifest') { "a release without a packages artifact had its packages checked: $held" }
            if (@(Get-ChildItem -LiteralPath $env:RUNNER_TEMP).Count -gt 0) { "the check left $(@(Get-ChildItem -LiteralPath $env:RUNNER_TEMP).Name -join ', ') in the runner's temporary folder" }

            $env:CHECK_RECORD = & $record $commit '1.1.0'
            $otherVersion = & $check
            if ($LASTEXITCODE -eq 0 -or $otherVersion -notmatch "FAILS\s+Record\s+the record names the version '1\.1\.0', not 1\.2\.0") { "a record of another version wasn't refused: $otherVersion" }
            # The version command runs in a PowerShell of its own, without the variable that carries the token, so one that
            # exits leaves the check to go on.
            $exited = & $check 'if ($env:GH_TOKEN) { exit 5 }; (Get-Content VERSION -Raw).Trim(); exit 0'
            if ($LASTEXITCODE -eq 0 -or $exited -notmatch "FAILS\s+Record\s+the record names the version '1\.1\.0', not 1\.2\.0") { "a version command that exits, without the token, ended the check: $exited" }

            $env:CHECK_RECORD = & $record $repository.First '1.2.0'
            $otherCommit = & $check
            if ($LASTEXITCODE -eq 0 -or $otherCommit -notmatch "FAILS\s+Record\s+the record names the commit '$($repository.First)', not $commit") { "a record of another commit wasn't refused: $otherCommit" }

            $env:CHECK_RECORD = ''
            $unrecorded = & $check
            if ($LASTEXITCODE -eq 0 -or $unrecorded -notmatch 'FAILS\s+Record\s+Run 31 keeps no gate record') { "a run without a record wasn't refused: $unrecorded" }

            # The release workflow is the template of the release whose check runs, rendered from dev-workflows.json and
            # calling its actions at the commit they were fetched at, and the check names the first line that differs.
            $env:CHECK_RECORD = & $record $commit '1.2.0'
            $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
            $workflow = Join-Path $clone '.github' 'workflows' 'release.yml'
            $rendered = [System.IO.File]::ReadAllText($workflow)
            $workflowLine = { param([string] $Output) @($Output -split "`n" | ForEach-Object { if ($_ -match '^\s+(holds|FAILS)\s+Release workflow\s+(.*)$') { "$($Matches[1]) $($Matches[2].Trim())" } }) -join ' | ' }
            $workflows = [ordered]@{}
            $workflows['the rendered workflow'] = @((& $workflowLine (& $check)), "holds The release workflow is Dev-Workflows v$version's release workflow template, rendered from dev-workflows.json")
            [System.IO.File]::WriteAllText($workflow, $rendered.Replace('        with:', "        continue-on-error: true`n        with:").Replace("`n", "`r`n"))
            $workflows['a step let fail quietly, with line endings of another platform'] = @((& $workflowLine (& $check)), "FAILS line 21 of the release workflow reads ``        continue-on-error: true``, where Dev-Workflows v$version's release workflow template gives ``        with:``; the install command writes the file from the template")
            [System.IO.File]::WriteAllText($workflow, $rendered.Replace("`n", "`r`n"))
            $workflows['the rendered workflow, with line endings of another platform'] = @((& $workflowLine (& $check)), "holds The release workflow is Dev-Workflows v$version's release workflow template, rendered from dev-workflows.json")
            $workflows['actions called at a branch'] = @((& $workflowLine (& $check -ActionCommit 'main')), "FAILS A release workflow calls Dev-Workflows' actions at a full commit SHA, where it was given 'main'.")
            Remove-Item -LiteralPath $workflow
            $workflows['no release workflow'] = @((& $workflowLine (& $check)), "FAILS the commit holds no .github/workflows/release.yml, which the install command writes from Dev-Workflows v$version's release workflow template")
            [System.IO.File]::WriteAllText($workflow, $rendered)
            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), '{}')
            $workflows['no release values'] = @((& $workflowLine (& $check)), "FAILS sample-org/sample's dev-workflows.json gives no release, the values its release workflow is rendered with.")
            Remove-Item -LiteralPath (Join-Path $clone 'dev-workflows.json')
            $workflows['no dev-workflows.json'] = @((& $workflowLine (& $check)), 'FAILS the commit holds no dev-workflows.json, whose release gives the values the release workflow is rendered with')
            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), '{ "packageVersioning": "individual", ' + $projectText.Substring(2))
            $refusal = "sample-org/sample's dev-workflows.json sets packageVersioning, which Dev-Workflows $version doesn't take"
            $workflows['a removed setting'] = @((& $workflowLine (& $check)), "FAILS dev-workflows.json can't be read: $refusal`: every project's packages carry versions of their own. Remove packageVersioning from the file.")
            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), $projectText)

            foreach ($name in $workflows.Keys) {
                $actual, $wanted = $workflows[$name]
                if ($actual -cne $wanted) { "$name, the release check read: $actual" }
            }
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }
    }

    'the release check holds a long-term line''s patch to its line''s branch and to the full gate run on a push there' = {
        $repository = New-TestRepository -Name 'release-line'
        $clone = $repository.Clone
        Set-TestProjectFile -Path $clone -Text '{ "release": { "gateWorkflow": "ci.yml", "versionCommand": "(Get-Content VERSION -Raw).Trim()", "runner": "ubuntu-24.04" } }'
        $release = {
            param([string] $Version, [string] $Message)
            [System.IO.File]::WriteAllText((Join-Path $clone 'VERSION'), "$Version`n")
            [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``$Version```n`n*December 5, 2026*`n`n- A change.`n")
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'VERSION', 'CHANGELOG.md', 'dev-workflows.json', '.github/workflows/release.yml'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', $Message
            Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        }

        # 1.2.0 is released from main, and main moves on. The line's branch, release/1.2, takes the patch 1.2.1 from
        # 1.2.0, and 1.2.2 is tagged on a commit the line's branch doesn't hold.
        $null = & $release '1.2.0' 'chore: release 1.2.0'
        $null = Invoke-TestGit -Path $clone -Arguments 'tag', '-a', 'v1.2.0', '-m', 'sample 1.2.0'
        $null = Invoke-TestGit -Path $clone -Arguments 'branch', 'release/1.2'
        $null = New-TestCommit -Path $clone -Name 'next'
        $null = Invoke-TestGit -Path $clone -Arguments 'switch', '--quiet', 'release/1.2'
        $patch = & $release '1.2.1' 'fix: release 1.2.1'
        $null = Invoke-TestGit -Path $clone -Arguments 'tag', '-a', 'v1.2.1', '-m', 'sample 1.2.1'
        $null = Invoke-TestGit -Path $clone -Arguments 'switch', '--quiet', '-c', 'elsewhere'
        $stray = & $release '1.2.2' 'fix: release 1.2.2'
        $null = Invoke-TestGit -Path $clone -Arguments 'tag', '-a', 'v1.2.2', '-m', 'sample 1.2.2'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:main', 'release/1.2', 'refs/tags/v1.2.0', 'refs/tags/v1.2.1', 'refs/tags/v1.2.2'
        $script = Join-Path $root 'actions' 'release-check' 'Test-Release.ps1'

        # GitHub, as a PowerShell of its own reads it: each tag's signature verified, the release tags CHECK_TAGS names,
        # and the full gate passed on a push of CHECK_BRANCH at CHECK_COMMIT, keeping a record of CHECK_COMMIT at
        # CHECK_VERSION.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    if ($path -like '*/git/tags/*') { '{"verification":{"verified":true,"reason":"valid"}}'; return }
    if ($path -like '*/git/matching-refs/tags*') { $env:CHECK_TAGS -split ' ' | ForEach-Object { "refs/tags/$_" }; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like "*branch=$([uri]::EscapeDataString($env:CHECK_BRANCH))&*" -and $path -like '*&event=push&*' -and $path -like "*head_sha=$env:CHECK_COMMIT*") { '{"workflow_runs":[{"id":32,"head_sha":"' + $env:CHECK_COMMIT + '","status":"completed","conclusion":"success"}]}'; return }
    if ($path -like '*/actions/runs/32/artifacts?name=gate-record*') { '{"artifacts":[{"name":"gate-record","expired":false}]}'; return }
    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
        $directory = $args[$args.IndexOf('--dir') + 1]
        $null = New-Item -ItemType Directory -Force -Path $directory
        [System.IO.File]::WriteAllText((Join-Path $directory 'gate-record.json'), '{ "commit": "' + $env:CHECK_COMMIT + '", "version": "' + $env:CHECK_VERSION + '", "packages": [] }')
        return
    }
    '{"workflow_runs":[]}'
}
'@
        # The workflow checks the repository out at the tag's commit, and the check reads it there, in a session whose
        # preference would stop it at a native command's failure, where git's exit codes are the check's to read.
        $check = {
            param([string] $Tag)
            $null = Invoke-TestGit -Path $clone -Arguments 'switch', '--quiet', '--detach', $Tag
            (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "$gh`n`$PSNativeCommandUseErrorActionPreference = `$true`n& '$script' -ActionCommit $TestActionCommit -Repository sample-org/sample -Tag $Tag -GateWorkflow ci.yml -VersionCommand '(Get-Content VERSION -Raw).Trim()'; exit `$LASTEXITCODE" 2>&1) -join "`n"
        }
        $saved = @{ CHECK_BRANCH = $env:CHECK_BRANCH; CHECK_COMMIT = $env:CHECK_COMMIT; CHECK_TAGS = $env:CHECK_TAGS; CHECK_VERSION = $env:CHECK_VERSION; GITHUB_OUTPUT = $env:GITHUB_OUTPUT; GITHUB_STEP_SUMMARY = $env:GITHUB_STEP_SUMMARY; RUNNER_TEMP = $env:RUNNER_TEMP }
        $env:GITHUB_OUTPUT = $null
        $env:GITHUB_STEP_SUMMARY = $null
        $env:RUNNER_TEMP = Join-Path $repository.Directory 'runner'
        $null = New-Item -ItemType Directory -Path $env:RUNNER_TEMP

        try {
            $null = git -C $repository.Remote merge-base --is-ancestor $patch main 2>&1
            if ($LASTEXITCODE -ne 1) { "main holds the patch $patch, or git couldn't tell, so the case doesn't show a patch off main" }

            $env:CHECK_TAGS = 'v1.2.0 v1.2.1'
            $env:CHECK_COMMIT = $patch
            $env:CHECK_VERSION = '1.2.1'
            $env:CHECK_BRANCH = 'release/1.2'
            $held = & $check 'v1.2.1'
            if ($LASTEXITCODE -ne 0) { "a patch its line's branch holds, gated there, wasn't held: $held" }
            if ($held -notmatch "holds\s+Commit\s+$patch, on release/1\.2, a patch that follows every release of its line") { "the patch wasn't held to its line: $held" }
            if ($held -notmatch "holds\s+Gate\s+ci\.yml passed on $patch, in run 32") { "the patch wasn't held to the gate run on its line's branch: $held" }

            $env:CHECK_BRANCH = 'candidate'
            $onCandidate = & $check 'v1.2.1'
            if ($LASTEXITCODE -eq 0 -or $onCandidate -notmatch "FAILS\s+Gate\s+ci\.yml hasn't passed on a push to release/1\.2 for $patch") { "a gate run on candidate stood in for one on the line's branch: $onCandidate" }

            # A newer release of the line, 1.2.3, leaves 1.2.1 nothing to follow.
            $env:CHECK_BRANCH = 'release/1.2'
            $env:CHECK_TAGS = 'v1.2.0 v1.2.1 v1.2.3'
            $behind = & $check 'v1.2.1'
            if ($LASTEXITCODE -eq 0 -or $behind -notmatch "FAILS\s+Commit\s+1\.2\.1 doesn't follow 1\.2\.3, the newest release of 1\.2") { "a patch behind its line's newest release wasn't refused: $behind" }
            $env:CHECK_TAGS = 'v1.2.0 v1.2.1'

            $env:CHECK_COMMIT = $stray
            $env:CHECK_VERSION = '1.2.2'
            $env:CHECK_BRANCH = 'release/1.2'
            $offLine = & $check 'v1.2.2'
            if ($LASTEXITCODE -eq 0 -or $offLine -notmatch "FAILS\s+Commit\s+main's history doesn't hold $stray") { "a patch its line's branch doesn't hold wasn't refused: $offLine" }
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }
    }

    'a release''s packages are attached to its GitHub release with their digests once, a later run takes the attached files rather than the gate run''s, and a gate run that kept no packages is refused' = {
        $directory = Join-Path $scratch 'release-packages'
        $gate = Join-Path $directory 'gate'
        $assets = Join-Path $directory 'assets'
        $runner = Join-Path $directory 'runner'
        $null = New-Item -ItemType Directory -Path $assets, $runner
        $nuget = New-TestNuGetPackage -Directory $gate -Id 'Sample.Core' -Version '1.2.0-preview.3'
        $npm = New-TestNpmPackage -Directory $gate -Id '@sample/web' -Version '1.2.0-preview.3'
        $manifest = New-TestReleaseManifest -Directory $gate -Version '1.2.0-preview.3'
        $script = Join-Path $root 'actions' 'release-packages' 'Save-ReleasePackage.ps1'
        $digestsOf = { param($Folder) @(Get-ChildItem -LiteralPath $Folder -File | Where-Object { $_.Name -cne 'SHA256SUMS' } | Sort-Object -Property Name | ForEach-Object { "$($_.Name)=$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)" }) -join ', ' }

        # GitHub, as gh answers it: no release tag below the release's, the gate run's artifact in gate, and the GitHub
        # release, once created, holding the files in assets, each under the ID its upload gave it, the ones Open names
        # left unfinished, and its notes in Body.
        $global:ReleaseState = @{ Created = $false; Gate = $gate; Assets = $assets; Ids = @{}; Next = 0; Body = ''; Open = @() }
        $global:ReleaseCalls = [System.Collections.Generic.List[string]]::new()

        function global:gh {
            $global:LASTEXITCODE = 0
            $call = ($args | ForEach-Object { "$_" }) -join ' '
            $global:ReleaseCalls.Add($call)
            $state = $global:ReleaseState

            if ($args[0] -ceq 'api' -and "$($args[1])" -ceq 'repos/sample-org/sample/git/matching-refs/tags') { return }

            if ($args[0] -ceq 'api' -and "$($args[1])" -like '*/releases/tags/*') {
                if (-not $state.Created) { $global:LASTEXITCODE = 1; return 'gh: Not Found (HTTP 404)' }
                return @{ assets = @(Get-ChildItem -LiteralPath $state.Assets -File | Sort-Object -Property Name | ForEach-Object { @{ id = $state.Ids[$_.Name]; name = $_.Name; state = $(if ($state.Open -ccontains $_.Name) { 'open' } else { 'uploaded' }) } }); body = $state.Body } | ConvertTo-Json -Depth 5 -Compress
            }

            if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
                if (-not (Test-Path -LiteralPath $state.Gate)) { $global:LASTEXITCODE = 1; return 'no valid artifacts found to download' }
                $target = $args[[array]::IndexOf($args, '--dir') + 1]
                $state.Staged = $target
                $null = New-Item -ItemType Directory -Force -Path $target
                Copy-Item -Path (Join-Path $state.Gate '*') -Destination $target
                return
            }

            if ($args[0] -ceq 'release' -and $args[1] -ceq 'create') { $state.Created = $true; $state.Body = $args[[array]::IndexOf($args, '--notes') + 1]; return }
            if ($args[0] -ceq 'release' -and $args[1] -ceq 'edit') { $state.Body = $args[[array]::IndexOf($args, '--notes') + 1]; return }

            if ($args[0] -ceq 'release' -and $args[1] -ceq 'upload') {
                $uploads = @($args | Select-Object -Skip 5)
                if ($uploads.Count -eq 0) { $global:LASTEXITCODE = 1; return 'requires at least 2 arg(s), only received 1' }

                foreach ($file in $uploads) {
                    Copy-Item -LiteralPath $file -Destination $state.Assets
                    $state.Next++
                    $state.Ids[(Split-Path -Leaf $file)] = $state.Next
                }

                return
            }

            if ($args[0] -ceq 'release' -and $args[1] -ceq 'download') {
                $target = $args[[array]::IndexOf($args, '--dir') + 1]
                $patterns = @(for ($index = 0; $index -lt $args.Count; $index++) { if ($args[$index] -ceq '--pattern') { $args[$index + 1] } })
                if ($patterns.Count -eq 0) { $patterns = @('*') }
                $null = New-Item -ItemType Directory -Force -Path $target
                foreach ($pattern in $patterns) { Copy-Item -Path (Join-Path $state.Assets $pattern) -Destination $target -Force }
                return
            }

            $global:LASTEXITCODE = 1
            "the stand-in has no answer for gh $call"
        }

        # The step writes its output where a runner names one, and stages the run's packages in the runner's folder.
        $saved = @{ GITHUB_OUTPUT = $env:GITHUB_OUTPUT; RUNNER_TEMP = $env:RUNNER_TEMP }
        $env:GITHUB_OUTPUT = $null
        $env:RUNNER_TEMP = $runner
        $save = { param($Target) try { & $script -Repository sample-org/sample -Tag v1.2.0-preview.3 -GateRunId 41 -PackagesArtifact packages -Directory $Target -Name Sample 6>$null; '' } catch { $_.Exception.Message } }
        $listing = "The packages it publishes:`n`n| Package | Version |`n| --- | --- |`n| @sample/web | 1.2.0-preview.3 |`n| Sample.Core | 1.2.0-preview.3 |`n`nIt carries every other package it lists forward, at the version its release manifest gives."
        $block = "<!-- dev-workflows:notes -->`nWhat Sample 1.2.0-preview.3 changed is in the [changelog](https://github.com/sample-org/sample/blob/v1.2.0-preview.3/CHANGELOG.md).`n`n$listing`n<!-- /dev-workflows:notes -->"

        # A GitHub release created before the run, without its digests: its notes Body, holding a copy of each of Paths,
        # and the ones Open names left unfinished.
        $existing = {
            param([string] $Body, [string[]] $Paths, [string[]] $Open = @())
            Remove-Item -Path (Join-Path $assets '*')
            $global:ReleaseState.Ids = @{}
            $global:ReleaseState.Body = $Body
            $global:ReleaseState.Open = $Open

            foreach ($path in $Paths) {
                Copy-Item -LiteralPath $path -Destination $assets
                $global:ReleaseState.Next++
                $global:ReleaseState.Ids[(Split-Path -Leaf $path)] = $global:ReleaseState.Next
            }

            $global:ReleaseCalls.Clear()
        }

        try {
            # A gate run that kept no packages, as a run whose packing its reach left out keeps none, is refused before
            # the release is created.
            $global:ReleaseState.Gate = Join-Path $directory 'no-gate-packages'
            $unpacked = & $save (Join-Path $directory 'unpacked')
            $global:ReleaseState.Gate = $gate

            if ($unpacked -cne 'Downloading the artifact packages of run 41 failed with exit code 1: no valid artifacts found to download' -or $global:ReleaseState.Created) { "a gate run without its packages gave: $unpacked, the release created: $($global:ReleaseState.Created)" }

            $global:ReleaseCalls.Clear()
            $first = Join-Path $directory 'first'
            $firstRefusal = & $save $first
            $firstCalls = @($global:ReleaseCalls)

            if ($firstRefusal) { "the first run failed: $firstRefusal" }
            elseif ((& $digestsOf $first) -cne (& $digestsOf $gate)) { "the first run saved $(& $digestsOf $first), not the gate run's $(& $digestsOf $gate)" }
            if (-not ($firstCalls -match '(?s)^release create v1\.2\.0-preview\.3 .*--prerelease')) { "the first run didn't create the release as a pre-release: $($firstCalls -join ' | ')" }
            if ($global:ReleaseState.Body -cne $block) { "the first run created the release with the notes: $($global:ReleaseState.Body)" }
            if (-not (Test-Path -LiteralPath (Join-Path $assets 'SHA256SUMS'))) { 'the first run attached no digests' }
            if (-not "$($global:ReleaseState.Staged)".StartsWith($runner)) { "the first run staged the gate run's packages in $($global:ReleaseState.Staged), outside the runner's folder" }
            if (@(Get-ChildItem -LiteralPath $runner).Count -gt 0) { "the first run left $(@(Get-ChildItem -LiteralPath $runner).Name -join ', ') in the runner's folder" }

            # The gate run's artifact now differs, and a later run of the release takes what the release holds.
            [System.IO.File]::AppendAllText($nuget, 'rebuilt')
            $global:ReleaseCalls.Clear()
            $later = Join-Path $directory 'later'
            $laterRefusal = & $save $later

            if ($laterRefusal) { "the later run failed: $laterRefusal" }
            elseif ((& $digestsOf $later) -cne (& $digestsOf $first)) { "the later run saved $(& $digestsOf $later), not the attached $(& $digestsOf $first)" }
            if ($global:ReleaseCalls -match '^(run download|release create|release edit|release upload)') { "the later run read the gate run or changed the release: $($global:ReleaseCalls -join ' | ')" }

            # A release whose digests were never attached published nothing. A file it holds that the release attaches,
            # with the same digest, is kept, the others are attached, and the workflow's part of the notes goes before
            # the notes written by hand.
            & $existing "Written by hand.`n" $npm
            $again = Join-Path $directory 'again'
            $againRefusal = & $save $again

            if ($againRefusal) { "the run after an unfinished attach failed: $againRefusal" }
            elseif ((& $digestsOf $again) -cne (& $digestsOf $gate)) { "the run after an unfinished attach saved $(& $digestsOf $again), not the gate run's $(& $digestsOf $gate)" }
            if ($global:ReleaseCalls -match '--method DELETE' -or $global:ReleaseCalls -match '^release upload .*sample-web') { "the unfinished attach's file wasn't kept as it was: $($global:ReleaseCalls -join ' | ')" }
            if ($global:ReleaseState.Body -cne "$block`n`nWritten by hand.`n") { "the notes written by hand became: $($global:ReleaseState.Body)" }

            # A file the release holds that differs from its digest is refused.
            [System.IO.File]::AppendAllText((Join-Path $assets (Split-Path -Leaf $npm)), 'changed')
            $changed = & $save (Join-Path $directory 'changed')
            if ($changed -notmatch "The packages attached to v1\.2\.0-preview\.3 don't match their digests: sample-web-1\.2\.0-preview\.3\.tgz doesn't match its digest") { "a changed attached file wasn't refused: '$changed'" }

            # The part the notes already hold between the markers is replaced, and the notes around it stay.
            & $existing "Above.`n`n<!-- dev-workflows:notes -->`nAn earlier part.`n<!-- /dev-workflows:notes -->`n`nBelow.`n"
            $marked = & $save (Join-Path $directory 'marked')
            if ($marked) { "the run on a release with marked notes failed: $marked" }
            elseif ($global:ReleaseState.Body -cne "Above.`n`n$block`n`nBelow.`n") { "the marked notes became: $($global:ReleaseState.Body)" }

            # Markers out of order, alone or given twice, refuse the run before the release changes.
            $markers = 'one <!-- dev-workflows:notes --> followed by one <!-- /dev-workflows:notes -->'
            $malformed = @(
                "<!-- /dev-workflows:notes -->`nA part.`n<!-- dev-workflows:notes -->`n"
                "<!-- dev-workflows:notes -->`nA part.`n"
                "<!-- dev-workflows:notes -->`nOne.`n<!-- /dev-workflows:notes -->`n<!-- dev-workflows:notes -->`nTwo.`n<!-- /dev-workflows:notes -->`n"
                "<!--dev-workflows:notes-->`nA part.`n<!--/dev-workflows:notes-->`n"
                "The part below is dev-workflows:notes.`n<!-- dev-workflows:notes -->`nA part.`n<!-- /dev-workflows:notes -->`n"
            )

            foreach ($notes in $malformed) {
                & $existing $notes
                $refused = & $save (Join-Path $directory 'malformed')
                $expected = "The GitHub release v1.2.0-preview.3's notes name dev-workflows:notes other than in $markers, so the workflow's part can't be told from notes written by hand. Correct the markers in its notes, and run the release again."
                if ($refused -cne $expected) { "the notes '$notes' weren't refused: $refused" }
                if ($global:ReleaseCalls -match '^release (edit|upload)' -or $global:ReleaseState.Body -cne $notes) { "the notes '$notes' changed the release: $($global:ReleaseCalls -join ' | ')" }
            }

            # A file the release doesn't attach, and one it attaches under another digest, refuse the run, each named,
            # before the release changes.
            $elsewhere = Join-Path $directory 'elsewhere'
            $null = New-Item -ItemType Directory -Path $elsewhere
            $note = Join-Path $elsewhere 'notes.txt'
            $other = Join-Path $elsewhere (Split-Path -Leaf $npm)
            [System.IO.File]::WriteAllText($note, "a note`n")
            [System.IO.File]::WriteAllText($other, 'another package')
            & $existing "Written by hand.`n" $note, $other
            $theirs = (Get-FileHash -LiteralPath $other -Algorithm SHA256).Hash.ToLowerInvariant()
            $ours = (Get-FileHash -LiteralPath $npm -Algorithm SHA256).Hash.ToLowerInvariant()
            $refused = & $save (Join-Path $directory 'held')
            $expected = "The GitHub release v1.2.0-preview.3 holds files the release can't keep: notes.txt, which the release doesn't attach; sample-web-1.2.0-preview.3.tgz, whose digest $theirs isn't the full-gate run's $ours. Remove them from the GitHub release, and run the release again."
            if ($refused -cne $expected) { "the files the release can't keep weren't refused: $refused" }
            if ($global:ReleaseCalls -match '^release (edit|upload)' -or $global:ReleaseState.Body -cne "Written by hand.`n") { "the files the release can't keep didn't stop the run before it changed the release: $($global:ReleaseCalls -join ' | ')" }

            # A release holding every package and the release manifest but not their digests attaches the digests alone,
            # and notes of whitespace alone become the workflow's part.
            & $existing "  `r`n" $nuget, $npm, $manifest
            $every = & $save (Join-Path $directory 'every')
            $uploads = @($global:ReleaseCalls -match '^release upload ')
            if ($every) { "the run on a release holding every package failed: $every" }
            elseif ($uploads.Count -ne 1 -or $uploads[0] -notmatch 'SHA256SUMS$') { "the run on a release holding every package uploaded: $($uploads -join ' | ')" }
            if ($global:ReleaseState.Body -cne $block) { "notes of whitespace alone became: $($global:ReleaseState.Body)" }

            # Each kept file is held to its digest, the later of two as well as the first.
            & $existing "Written by hand.`n" $nuget, $npm
            $second = @(Get-ChildItem -LiteralPath $assets -File | Sort-Object -Property Name)[1]
            $secondOurs = (Get-FileHash -LiteralPath (Join-Path $gate $second.Name) -Algorithm SHA256).Hash.ToLowerInvariant()
            [System.IO.File]::AppendAllText($second.FullName, 'changed')
            $secondTheirs = (Get-FileHash -LiteralPath $second.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            $refused = & $save (Join-Path $directory 'two')
            $expected = "The GitHub release v1.2.0-preview.3 holds files the release can't keep: $($second.Name), whose digest $secondTheirs isn't the full-gate run's $secondOurs. Remove them from the GitHub release, and run the release again."
            if ($refused -cne $expected) { "the later of two kept files wasn't held to its digest: $refused" }
            if ($global:ReleaseCalls -match '^release (edit|upload)') { "the later of two kept files changed the release: $($global:ReleaseCalls -join ' | ')" }

            # A file named as one the release attaches in another case isn't that file.
            $otherCase = Join-Path $elsewhere ((Split-Path -Leaf $nuget).ToLowerInvariant())
            Copy-Item -LiteralPath $nuget -Destination $otherCase
            & $existing "Written by hand.`n" $otherCase
            $refused = & $save (Join-Path $directory 'case')
            $expected = "The GitHub release v1.2.0-preview.3 holds files the release can't keep: $(Split-Path -Leaf $otherCase), which the release doesn't attach. Remove them from the GitHub release, and run the release again."
            if ($refused -cne $expected) { "a file named in another case wasn't refused: $refused" }

            # A file an upload left unfinished is refused, the digests among them, rather than kept or read as attached.
            $sums = Join-Path $elsewhere 'SHA256SUMS'
            [System.IO.File]::WriteAllText($sums, 'unfinished')
            & $existing "Written by hand.`n" $npm, $sums -Open (Split-Path -Leaf $npm), 'SHA256SUMS'
            $refused = & $save (Join-Path $directory 'open')
            $expected = "The GitHub release v1.2.0-preview.3 holds files the release can't keep: sample-web-1.2.0-preview.3.tgz, which an upload left unfinished; SHA256SUMS, which an upload left unfinished. Remove them from the GitHub release, and run the release again."
            if ($refused -cne $expected) { "files an upload left unfinished weren't refused: $refused" }
            if ($global:ReleaseCalls -match '^release (edit|upload)') { "files an upload left unfinished didn't stop the run before it changed the release: $($global:ReleaseCalls -join ' | ')" }
            # Beside digests that were attached, a file an upload left unfinished is refused alike, before anything is read.
            & $existing "Written by hand.`n" $npm, $sums -Open (Split-Path -Leaf $npm)
            $refused = & $save (Join-Path $directory 'open-attached')
            $expected = "The GitHub release v1.2.0-preview.3 holds files the release can't keep: sample-web-1.2.0-preview.3.tgz, which an upload left unfinished. Remove them from the GitHub release, and run the release again."
            if ($refused -cne $expected) { "a file an upload left unfinished beside the digests wasn't refused: $refused" }
            if ($global:ReleaseCalls -match '^release (edit|upload|download)') { "a file an upload left unfinished beside the digests didn't stop the run before it read or changed the release: $($global:ReleaseCalls -join ' | ')" }
            if (@(Get-ChildItem -LiteralPath $runner).Count -gt 0) { "the refused runs left $(@(Get-ChildItem -LiteralPath $runner).Name -join ', ') in the runner's folder" }
        }
        finally {
            Remove-Item -Path Function:\gh
            Remove-Variable -Scope Global -Name ReleaseState, ReleaseCalls

            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }
    }

    'an alpha''s release attaches and saves no package and its packages are never published, and a beta''s go to npm under beta' = {
        $directory = Join-Path $scratch 'alpha-release'
        $checkout = Join-Path $scratch 'alpha-release-checkout'
        $null = New-Item -ItemType Directory -Path $checkout
        $null = Invoke-TestGit -Path $checkout -Arguments 'init', '--quiet'
        $saveScript = Join-Path $root 'actions' 'release-packages' 'Save-ReleasePackage.ps1'
        $publishScript = Join-Path $root 'actions' 'publish-packages' 'Publish-ReleasePackage.ps1'
        # The checkout holds no dev-workflows.json, so the release publishes to the public defaults.
        $publish = { param([string] $Directory) try { & $publishScript -Directory $Directory -Destinations 'https://api.nuget.org/v3/index.json https://registry.npmjs.org/' -NuGetApiKey sample-key -GitHubToken gh-token -Workspace $checkout -Repository sample-org/sample 6>$null; '' } catch { $_.Exception.Message } }
        $global:StageCalls = [System.Collections.Generic.List[string]]::new()

        # GitHub records each call and answers none, and the registries hold nothing yet.
        function global:gh { $global:StageCalls.Add("gh $($args -join ' ')"); $global:LASTEXITCODE = 1; 'the stand-in has no answer' }
        $savedOutput = $env:GITHUB_OUTPUT
        $env:GITHUB_OUTPUT = $null

        try {
            Enable-TestRegistry -Publishing
            $alpha = Join-Path $directory 'alpha'
            $said = (& $saveScript -Repository sample-org/sample -Tag v1.2.0-alpha.2 -GateRunId 41 -PackagesArtifact packages -Directory $alpha -Name Sample 6>&1 | ForEach-Object { "$_" }) -join "`n"

            if ($global:StageCalls.Count -gt 0) { "the alpha's release called $($global:StageCalls -join ' | ')" }
            if (@(Get-ChildItem -LiteralPath $alpha -File | Where-Object Name -cne 'SHA256SUMS').Count -gt 0) { 'the alpha''s release saved a package' }
            if (@(Test-DigestFile -Directory $alpha).Count -gt 0) { "the alpha's saved directory failed its digests: $(@(Test-DigestFile -Directory $alpha) -join '; ')" }
            if ($said -notmatch 'v1\.2\.0-alpha\.2 is an alpha, whose release is its tag alone, so no package is attached or saved') { "the alpha's release didn't say why it saved nothing: $said" }

            $published = & $publish $alpha
            if ($published) { "publishing the alpha's saved directory failed: $published" }
            $called = @($global:StageCalls) + @($global:TestRegistry.Calls) + @($global:TestRegistry.Reads)
            if ($called.Count -gt 0) { "publishing the alpha's saved directory called $($called -join ' | ')" }

            # A directory that holds an alpha's package stops before any registry is called.
            $held = Join-Path $directory 'held'
            $null = New-TestNuGetPackage -Directory $held -Id 'Sample.Core' -Version '1.2.0-alpha.2'
            New-DigestFile -Directory $held -Path (Join-Path $held 'SHA256SUMS')
            $refused = & $publish $held

            if ($refused -notmatch 'An alpha is never published as a package, so Sample\.Core 1\.2\.0-alpha\.2 stays unpublished') { "an alpha's package wasn't refused: '$refused'" }
            $called = @($global:TestRegistry.Calls) + @($global:TestRegistry.Reads)
            if ($called.Count -gt 0) { "an alpha's package reached the registries: $($called -join ' | ')" }

            # A beta's npm package is published under its stage's dist-tag.
            $beta = Join-Path $directory 'beta'
            $null = New-TestNpmPackage -Directory $beta -Id '@sample/web' -Version '1.2.0-beta.1'
            $null = New-TestReleaseManifest -Directory $beta -Version '1.2.0-beta.1'
            New-DigestFile -Directory $beta -Path (Join-Path $beta 'SHA256SUMS')
            $betaRefusal = & $publish $beta

            if ($betaRefusal) { "publishing the beta failed: $betaRefusal" }
            elseif (($global:TestRegistry.Calls -join ' | ') -cne 'npm publish sample-web-1.2.0-beta.1.tgz --tag beta --registry https://registry.npmjs.org/ --@sample:registry=https://registry.npmjs.org/ --access public') { "the beta's npm package was published as $($global:TestRegistry.Calls -join ' | ')" }
            if ((Get-TestRegistryTag -Destination https://registry.npmjs.org/ -Id '@sample/web') -cne 'beta 1.2.0-beta.1') { "the beta left the tags $(Get-TestRegistryTag -Destination https://registry.npmjs.org/ -Id '@sample/web')" }
        }
        finally {
            Disable-TestRegistry
            Remove-Item -Path Function:\gh
            Remove-Variable -Scope Global -Name StageCalls
            $env:GITHUB_OUTPUT = $savedOutput
        }
    }

    'a publication that stopped after NuGet resumes and publishes the same files to npm, past what each feed holds' = {
        Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force
        $directory = Join-Path $scratch 'publish-packages'
        $checkout = Join-Path $scratch 'publish-packages-checkout'
        $null = New-Item -ItemType Directory -Path $checkout
        $null = Invoke-TestGit -Path $checkout -Arguments 'init', '--quiet'
        # The project publishes to the public defaults, nuget.org's trusted publishing giving its account a key.
        [System.IO.File]::WriteAllText((Join-Path $checkout 'dev-workflows.json'), '{ "release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample", "environment": "release", "nugetUser": "sample-owner" } }')
        $nupkg = New-TestNuGetPackage -Directory $directory -Id 'Sample.Core' -Version '1.2.0-preview.3'
        $npm = New-TestNpmPackage -Directory $directory -Id '@sample/web' -Version '1.2.0-preview.3'
        $symbols = Join-Path $directory 'Sample.Core.1.2.0-preview.3.snupkg'
        [System.IO.File]::WriteAllText($symbols, 'symbols')
        $null = New-TestReleaseManifest -Directory $directory -Version '1.2.0-preview.3'
        New-DigestFile -Directory $directory -Path (Join-Path $directory 'SHA256SUMS')
        # A copy of Sample.Core that holds an entry the release's file doesn't.
        $otherNupkg = Join-Path $scratch 'publish-packages-other' 'Sample.Core.1.2.0-preview.3.nupkg'
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $otherNupkg)
        [System.IO.File]::Copy($nupkg, $otherNupkg)
        $archive = [System.IO.Compression.ZipFile]::Open($otherNupkg, 'Update')
        try { $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('lib/net8.0/Extra.dll').Open()); $writer.Write('extra'); $writer.Dispose() } finally { $archive.Dispose() }
        # A tarball of other bytes.
        $otherNpm = Join-Path (Split-Path -Parent $otherNupkg) 'sample-web-1.2.0-preview.3.tgz'
        [System.IO.File]::WriteAllBytes($otherNpm, [byte[]] @([System.IO.File]::ReadAllBytes($npm) + [byte[]] @(1)))
        $sha512 = { param($Path) [Convert]::ToBase64String([System.Security.Cryptography.SHA512]::HashData([System.IO.File]::ReadAllBytes($Path))) }
        $script = Join-Path $root 'actions' 'publish-packages' 'Publish-ReleasePackage.ps1'
        $nugetOrg = 'https://api.nuget.org/v3/index.json'
        $npmRegistry = 'https://registry.npmjs.org/'
        $publish = {
            $global:TestRegistry.Calls.Clear()
            $global:TestRegistry.Waits.Clear()
            try { (& $script -Directory $directory -Destinations "$nugetOrg $npmRegistry" -NuGetApiKey sample-key -GitHubToken gh-token -Workspace $checkout -Repository sample-org/sample 6>&1 | ForEach-Object { "$_" }) -join "`n" } catch { "Refused: $($_.Exception.Message)" }
        }
        $holds = "$nugetOrg holds the release's NuGet package with the release's content`nthe npm registry holds the release's npm package with the release's content"

        try {
            Enable-TestRegistry -Publishing

            # The first run pushes to NuGet, and npm fails.
            $global:TestRegistry.NpmFails = $true
            $stopped = & $publish
            if ($stopped -notmatch 'Refused: Publishing @sample/web 1\.2\.0-preview\.3 to the npm registry failed: npm ERR! code E503') { "a failed npm publish wasn't named: $stopped" }
            if (-not (Test-TestRegistryHolds -Destination $nugetOrg -Id 'Sample.Core' -Version '1.2.0-preview.3' -Ecosystem NuGet)) { 'the first run pushed nothing to NuGet' }

            # The run again finds NuGet holding its package, pushes its symbols beside it, publishes the same file to npm
            # under its stage's tag, and checks both.
            $global:TestRegistry.NpmFails = $false
            $resumed = & $publish
            $wanted = "$nugetOrg already holds Sample.Core 1.2.0-preview.3`nPushed Sample.Core 1.2.0-preview.3's symbols to $nugetOrg`nPublished @sample/web 1.2.0-preview.3 to the npm registry under preview`n$holds"
            if ($resumed -cne $wanted) { "the resumed run gave: $resumed" }
            $calls = "dotnet nuget push Sample.Core.1.2.0-preview.3.snupkg --source $nugetOrg --api-key sample-key --skip-duplicate | npm publish sample-web-1.2.0-preview.3.tgz --tag preview --registry $npmRegistry --@sample:registry=$npmRegistry --access public"
            if (($global:TestRegistry.Calls -join ' | ') -cne $calls) { "the resumed run called $($global:TestRegistry.Calls -join ' | ')" }

            # A run once both registries hold the release publishes nothing more.
            $done = & $publish
            if ($done -cne "$nugetOrg already holds Sample.Core 1.2.0-preview.3`nPushed Sample.Core 1.2.0-preview.3's symbols to $nugetOrg`nThe npm registry already holds @sample/web 1.2.0-preview.3`n$holds") { "a run after the release was published gave: $done" }
            if (@($global:TestRegistry.Calls | Where-Object { $_ -like 'npm *' }).Count -gt 0) { "a run after the release was published called $($global:TestRegistry.Calls -join ' | ')" }

            # A copy at either registry that isn't the release's file refuses the run before either takes anything.
            Add-TestRegistryPackage -Destination $nugetOrg -Id 'Sample.Core' -Version '1.2.0-preview.3' -Path $otherNupkg
            $otherAtNuGet = & $publish
            Add-TestRegistryPackage -Destination $nugetOrg -Id 'Sample.Core' -Version '1.2.0-preview.3' -Path $nupkg
            if ($global:TestRegistry.Calls.Count -gt 0) { "another copy at nuget.org reached the registries: $($global:TestRegistry.Calls -join ' | ')" }
            if ($otherAtNuGet -cne "Refused: The copy of Sample.Core 1.2.0-preview.3 at $nugetOrg isn't the release's: it holds lib/net8.0/Extra.dll, which the release's file doesn't.") { "another copy at nuget.org gave: $otherAtNuGet" }

            Add-TestRegistryPackage -Destination $npmRegistry -Id '@sample/web' -Version '1.2.0-preview.3' -Path $otherNpm
            $otherAtNpm = & $publish
            Add-TestRegistryPackage -Destination $npmRegistry -Id '@sample/web' -Version '1.2.0-preview.3' -Path $npm
            if ($global:TestRegistry.Calls.Count -gt 0) { "another copy at the npm registry reached the registries: $($global:TestRegistry.Calls -join ' | ')" }
            if ($otherAtNpm -cne "Refused: The copy of @sample/web 1.2.0-preview.3 at the npm registry isn't the release's: its dist.integrity gives the SHA-512 $(& $sha512 $otherNpm), where the release's tarball's is $(& $sha512 $npm).") { "another copy at the npm registry gave: $otherAtNpm" }

            # A push nuget.org answers as a duplicate is compared once nuget.org lists the version, asked again over the
            # listing's delays for the hour an accepted version takes, and refused where it never does.
            Clear-TestRegistry
            $global:TestRegistry.Conflicts = @($nugetOrg)
            $unlisted = & $publish
            $global:TestRegistry.Conflicts = @()
            if ($unlisted -cne "Refused: $nugetOrg answered a push of Sample.Core 1.2.0-preview.3 as a duplicate, and doesn't list that version within the lookup's deadline." -or ($global:TestRegistry.Waits -join ', ') -cne "5, 10, 20, 40, 80, 160, $(@(1..10 | ForEach-Object { 300 }) -join ', '), 255") { "a duplicate nuget.org doesn't list gave: $unlisted, after the waits $($global:TestRegistry.Waits -join ', ')" }

            # A package that differs from its digest stops the run before any registry is called.
            $global:TestRegistry.Reads.Clear()
            [System.IO.File]::AppendAllText($npm, 'changed')
            $changed = & $publish
            if ($changed -notmatch "Refused: The packages in .* don't match their digests: sample-web-1\.2\.0-preview\.3\.tgz doesn't match its digest") { "a changed package wasn't refused: $changed" }
            if ($global:TestRegistry.Calls.Count + $global:TestRegistry.Reads.Count -gt 0) { "a changed package reached the registries: $($global:TestRegistry.Calls -join ' | ') $($global:TestRegistry.Reads -join ' | ')" }
        }
        finally {
            Disable-TestRegistry
        }
    }

    'a publication goes only to a destination the publishing configuration lists, with the credential its kind of registry takes, and never follows a push''s redirect' = {
        Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force
        $directory = Join-Path $scratch 'publish-destinations'
        $packages = Join-Path $directory 'packages'
        $core = New-TestNuGetPackage -Directory $packages -Id 'Sample.Core' -Version '1.2.0'
        $data = New-TestNuGetPackage -Directory $packages -Id 'Sample.Data' -Version '1.2.0'
        [System.IO.File]::WriteAllText((Join-Path $packages 'Sample.Core.1.2.0.snupkg'), 'symbols')
        $web = New-TestNpmPackage -Directory $packages -Id '@sample/web' -Version '1.2.0-rc.1'
        # A copy of Sample.Core that holds an entry the release's file doesn't.
        $otherCore = Join-Path $directory 'other' 'Sample.Core.1.2.0.nupkg'
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $otherCore)
        [System.IO.File]::Copy($core, $otherCore)
        $archive = [System.IO.Compression.ZipFile]::Open($otherCore, 'Update')
        try { $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('lib/net8.0/Extra.dll').Open()); $writer.Write('extra'); $writer.Dispose() } finally { $archive.Dispose() }
        $otherData = Join-Path $directory 'other' 'Sample.Data.1.2.0.nupkg'
        [System.IO.File]::Copy($data, $otherData)
        $archive = [System.IO.Compression.ZipFile]::Open($otherData, 'Update')
        try { $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('lib/net8.0/Extra.dll').Open()); $writer.Write('extra'); $writer.Dispose() } finally { $archive.Dispose() }
        $integrity = { param($Path) "sha512-$([Convert]::ToBase64String([System.Security.Cryptography.SHA512]::HashData([System.IO.File]::ReadAllBytes($Path))))" }
        # The packages and their digests, without a release manifest, as a fill saves a release made before release
        # manifests, whose attached packages are its set.
        New-DigestFile -Directory $packages -Path (Join-Path $packages 'SHA256SUMS')
        $script = Join-Path $root 'actions' 'publish-packages' 'Publish-ReleasePackage.ps1'
        $workspace = Join-Path $directory 'workspace'
        $plain = Join-Path $directory 'plain'
        $bare = Join-Path $directory 'bare'
        $implicit = Join-Path $directory 'implicit'
        $runner = Join-Path $directory 'runner'
        $inside = Join-Path $workspace 'inside'
        $outside = Join-Path $directory 'outside'
        $null = New-Item -ItemType Directory -Path $workspace, $plain, $bare, $implicit, $runner, $inside, $outside
        $null = Invoke-TestGit -Path $workspace -Arguments 'init', '--quiet'
        $null = Invoke-TestGit -Path $plain -Arguments 'init', '--quiet'
        $null = Invoke-TestGit -Path $bare -Arguments 'init', '--quiet'
        $null = Invoke-TestGit -Path $implicit -Arguments 'init', '--quiet'
        # A project that lists the public defaults, and one whose dev-workflows.json gives no publishing, which a release
        # reads as the defaults and the fill refuses.
        [System.IO.File]::WriteAllText((Join-Path $plain 'dev-workflows.json'), '{ "publishing": { "nuget": ["https://api.nuget.org/v3/index.json"], "npm": ["https://registry.npmjs.org/"] } }')
        [System.IO.File]::WriteAllText((Join-Path $implicit 'dev-workflows.json'), '{}')
        # A release of the npm package alone, with its release manifest.
        $webRelease = Join-Path $directory 'web-release'
        $null = New-Item -ItemType Directory -Path $webRelease
        [System.IO.File]::Copy($web, (Join-Path $webRelease (Split-Path -Leaf $web)))
        $null = New-TestReleaseManifest -Directory $webRelease -Version '1.2.0-rc.1'
        New-DigestFile -Directory $webRelease -Path (Join-Path $webRelease 'SHA256SUMS')
        # A release that publishes no npm package, as an alpha's saves none.
        $nothing = Join-Path $directory 'nothing'
        $null = New-Item -ItemType Directory -Path $nothing
        New-DigestFile -Directory $nothing -Path (Join-Path $nothing 'SHA256SUMS')
        [System.IO.File]::WriteAllText((Join-Path $workspace 'dev-workflows.json'), '{ "publishing": { "nuget": ["https://nuget.pkg.github.com/sample-org/index.json", "https://packages.example.org/v3/index.json"], "npm": ["https://npm.pkg.github.com/", "https://packages.example.org/npm/a/"] } }')

        # The registries record each call with the credentials it carried. A read answers from Reads, a document, or a
        # file it writes where it's asked to, and not found where it holds nothing. A push answers from Pushes, by the
        # file it pushes, a status or a status and a location, and the reads its Lists gives from then on, and takes the
        # file where Pushes holds nothing for it. A wait between a lookup's tries is recorded rather than slept. npm
        # fails where NpmFails says so, and answers a conflict where NpmConflict gives the reads it lists from then on.
        # Its call records the .npmrc it was given, whether it ran in a folder of its own in the temporary folder,
        # Runner, with a package.json of its own, and whether anyone but its owner can open the .npmrc, where the file
        # system keeps Unix modes, as WSL's view of a Windows drive doesn't. Where RealNpm names npm, it also says what
        # that npm reads as the scope's registry from the folder, and where Hold says so, it holds the .npmrc open, in
        # Held.
        $modes = Join-Path $directory 'modes'
        [System.IO.File]::WriteAllText($modes, '')
        if (-not $IsWindows) { [System.IO.File]::SetUnixFileMode($modes, [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite) }
        $keepsModes = -not $IsWindows -and [System.IO.File]::GetUnixFileMode($modes) -eq ([System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite)
        Remove-Item -LiteralPath $modes
        $resource = { param($Id, $Type) [pscustomobject]@{ '@id' = $Id; '@type' = $Type } }
        $global:PublishDestinations = @{
            Now      = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
            Reads    = @{
                'https://nuget.pkg.github.com/sample-org/index.json'                      = [pscustomobject]@{ resources = @((& $resource 'https://nuget.pkg.github.com/sample-org/download/' 'PackageBaseAddress/3.0.0'), (& $resource 'https://nuget.pkg.github.com/sample-org/' 'PackagePublish/2.0.0')) }
                'https://nuget.pkg.github.com/sample-org/download/sample.core/index.json' = [pscustomobject]@{ versions = @('1.2.0') }
                'https://nuget.pkg.github.com/sample-org/download/sample.core/1.2.0/sample.core.1.2.0.nupkg' = @{ File = $core }
                'https://packages.example.org/v3/index.json'                              = [pscustomobject]@{ resources = @((& $resource 'https://packages.example.org/v3/package/' 'PackageBaseAddress/3.0.0'), (& $resource 'https://packages.example.org/api/v2/package' 'PackagePublish/2.0.0'), (& $resource 'https://packages.example.org/api/v2/symbolpackage' 'SymbolPackagePublish/4.9.0')) }
            }
            Pushes   = @{}
            NpmFails   = $false
            NpmConflict = $null
            Runner     = $runner
            KeepsModes = $keepsModes
            RealNpm    = ''
            Hold       = $false
            Held       = $null
            Calls      = [System.Collections.Generic.List[string]]::new()
            Bases      = @{ 'https://nuget.pkg.github.com/sample-org/' = 'https://nuget.pkg.github.com/sample-org/download/'; 'https://packages.example.org/api/v2/package' = 'https://packages.example.org/v3/package/' }
        }

        function global:Invoke-RestMethod {
            param([string] $Uri, [hashtable] $Headers, [string] $OutFile, [int] $TimeoutSec, [int] $OperationTimeoutSeconds, [int] $MaximumRedirection = -1)
            if ($MaximumRedirection -ne 0) { throw "the lookup let Invoke-RestMethod follow the redirects from $Uri" }
            $sent = @($Headers.Keys | Where-Object { $_ -cne 'Accept' } | ForEach-Object { "$_ $($Headers[$_])" }) -join ', '
            $global:PublishDestinations.Calls.Add("$(if ($OutFile) { 'download' } else { 'read' }) $Uri with $(if ($sent) { $sent } else { 'none' })")
            $answer = $global:PublishDestinations.Reads[$Uri]
            if ($null -eq $answer) { throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 404 (Not Found).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound)) }

            if ($answer -is [hashtable]) {
                if (-not $OutFile) { throw "the lookup read $Uri, a file, without writing it to a file" }
                [System.IO.File]::Copy($answer.File, $OutFile)
                return
            }

            $answer
        }

        # A clock that moves by the waits alone.
        function global:Start-Sleep { param([int] $Seconds) $global:PublishDestinations.Calls.Add("wait $Seconds s"); $global:PublishDestinations.Now = $global:PublishDestinations.Now.AddSeconds($Seconds) }
        function global:Get-Date { $global:PublishDestinations.Now }

        function global:Invoke-WebRequest {
            param([string] $Method, [string] $Uri, [hashtable] $Headers, [hashtable] $Form, [int] $MaximumRedirection = -1, [int] $TimeoutSec)
            if ($MaximumRedirection -ne 0) { throw "the push let Invoke-WebRequest follow a redirect from $Uri" }
            $name = $Form['package'].Name
            $global:PublishDestinations.Calls.Add("$($Method.ToUpperInvariant()) $Uri $name with $(@($Headers.Keys | ForEach-Object { "$_ $($Headers[$_])" }) -join ', ')")
            $answer = $global:PublishDestinations.Pushes[$name]

            if ($answer) {
                if ($answer.Contains('Lists')) { foreach ($address in $answer.Lists.Keys) { $global:PublishDestinations.Reads[$address] = $answer.Lists[$address] } }
                $message = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]$answer.Status)
                if ($answer.Contains('Location')) { $message.Headers.Location = [uri] $answer.Location }
                throw [Microsoft.PowerShell.Commands.HttpResponseException]::new("Response status code does not indicate success: $($answer.Status).", $message)
            }

            # A package the destination took is listed and served from then on, at the base its index names.
            $base = $global:PublishDestinations.Bases[$Uri]

            if ($base) {
                $package = Read-TestPackage -Path $Form['package'].FullName
                $id = $package.Id.ToLowerInvariant()
                $global:PublishDestinations.Reads["$base$id/index.json"] = [pscustomobject]@{ versions = @($package.Version) }
                $global:PublishDestinations.Reads["$base$id/$($package.Version)/$id.$($package.Version).nupkg"] = @{ File = $Form['package'].FullName }
            }

            [pscustomobject]@{ StatusCode = 201 }
        }

        function global:npm {
            $global:LASTEXITCODE = 0
            $at = [array]::IndexOf($args, '--userconfig')
            $shown = for ($index = 0; $index -lt $args.Count; $index++) { if ($index -eq 1) { Split-Path -Leaf $args[$index] } elseif ($at -ge 0 -and $index -eq $at + 1) { '<userconfig>' } else { "$($args[$index])" } }
            $config = if ($at -ge 0) {
                $file = $args[$at + 1]
                $folder = Split-Path -Parent $file
                $project = Join-Path $folder 'package.json'
                $own = (Split-Path -Parent (Split-Path -Parent $folder)) -ceq $global:PublishDestinations.Runner -and (Get-Location).Path -ceq $folder -and (Test-Path -LiteralPath $project) -and [System.IO.File]::ReadAllText($project).Trim() -ceq '{}'
                $open = if ($IsWindows) {
                    $access = Get-Acl -LiteralPath $file
                    $rules = @($access.Access | ForEach-Object { "$($_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier])) $($_.FileSystemRights) $($_.AccessControlType) $($_.IsInherited)" }) -join ', '
                    -not $access.AreAccessRulesProtected -or $rules -cne "$([System.Security.Principal.WindowsIdentity]::GetCurrent().User) FullControl Allow False"
                }
                else {
                    $global:PublishDestinations.KeepsModes -and ([int] [System.IO.File]::GetUnixFileMode($file) -band 63) -ne 0
                }

                $read = if ($global:PublishDestinations.RealNpm) { "; npm reads @sample:registry as $(@(& $global:PublishDestinations.RealNpm config get '@sample:registry' --userconfig $file 2>&1) -join ' ')" } else { '' }
                " $(if ($own) { 'from a folder of its own in the temporary folder' } else { "from $((Get-Location).Path)" }), with .npmrc$(if ($open) { ', which others can open' }): $([System.IO.File]::ReadAllText($file).Trim())$read"
                if ($global:PublishDestinations.Hold) { $global:PublishDestinations.Held = [System.IO.File]::Open($file, 'Open', 'Read', 'None') }
            }
            else { '' }
            if ($env:ACTIONS_ID_TOKEN_REQUEST_URL -or $env:ACTIONS_ID_TOKEN_REQUEST_TOKEN) { $config += ', offered the job''s OIDC token' }
            $global:PublishDestinations.Calls.Add("npm $($shown -join ' ')$config")
            if ($global:PublishDestinations.NpmFails) { $global:LASTEXITCODE = 1; return 'npm ERR! code E503' }

            if ($null -ne $global:PublishDestinations.NpmConflict) {
                foreach ($address in $global:PublishDestinations.NpmConflict.Keys) { $global:PublishDestinations.Reads[$address] = $global:PublishDestinations.NpmConflict[$address] }
                $global:LASTEXITCODE = 1
                return 'npm ERR! code EPUBLISHCONFLICT', 'npm ERR! cannot publish over the previously published versions: 1.2.0-rc.1.'
            }

            # A version the registry took is listed from then on, under the tag it was published with.
            $integrity = "sha512-$([Convert]::ToBase64String([System.Security.Cryptography.SHA512]::HashData([System.IO.File]::ReadAllBytes($args[1]))))"
            $registry = $args[[array]::IndexOf($args, '--registry') + 1]
            $global:PublishDestinations.Reads["$($registry)@sample%2Fweb"] = [pscustomobject]@{ versions = [pscustomobject]@{ '1.2.0-rc.1' = [pscustomobject]@{ dist = [pscustomobject]@{ integrity = $integrity } } }; 'dist-tags' = [pscustomobject]@{ $args[3] = '1.2.0-rc.1' } }
            '+ @sample/web@1.2.0-rc.1'
        }

        function global:dotnet { $global:LASTEXITCODE = 0; $global:PublishDestinations.Calls.Add("dotnet $($args -join ' ')"); 'Your package was pushed.' }

        # A run's output, or its refusal, and the calls it made, from the packages unless the inputs name a directory,
        # with the reads Listed gives, and those its pushes list, for that run alone.
        $publish = {
            param([hashtable] $Inputs, [hashtable] $Pushes = @{}, [hashtable] $Listed = @{}, [switch] $NpmFails, [hashtable] $NpmConflict = $null, [switch] $WhatIf)
            $global:PublishDestinations.Calls.Clear()
            $reads = $global:PublishDestinations.Reads.Clone()
            foreach ($address in $Listed.Keys) { $global:PublishDestinations.Reads[$address] = $Listed[$address] }
            $global:PublishDestinations.Pushes = $Pushes
            $global:PublishDestinations.NpmFails = [bool] $NpmFails
            $global:PublishDestinations.NpmConflict = $NpmConflict
            $arguments = @{ Directory = $packages }
            foreach ($name in $Inputs.Keys) { $arguments[$name] = $Inputs[$name] }
            $said = try { @(& $script -Repository sample-org/sample @arguments -WhatIf:$WhatIf 6>&1 | ForEach-Object { "$_" }) -join ' | ' } catch { "Refused: $($_.Exception.Message)" }
            $global:PublishDestinations.Reads = $reads
            "$said; called $(@($global:PublishDestinations.Calls) -join '; ')"
        }

        $savedRunner = $env:RUNNER_TEMP
        $env:RUNNER_TEMP = $runner
        # The job's OIDC token is offered only where a scenario gives it, whatever job runs the case.
        $oidcNames = 'ACTIONS_ID_TOKEN_REQUEST_URL', 'ACTIONS_ID_TOKEN_REQUEST_TOKEN'
        $savedOidc = @{}
        foreach ($name in $oidcNames) { $savedOidc[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $null) }

        try {
            # A configuration commit that lists the NuGet server, under a checkout whose file no longer does.
            $repository = New-TestRepository -Name 'publish-configuration'
            $clone = $repository.Clone
            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), '{ "publishing": { "nuget": ["https://packages.example.org/v3/index.json"], "npm": ["https://npm.pkg.github.com/"] } }')
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'dev-workflows.json'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: publish to the server'
            $verified = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            # A configuration commit that lists no npm destination, where the release holds an npm package.
            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), '{ "publishing": { "nuget": ["https://packages.example.org/v3/index.json"] } }')
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-am', 'build: list no npm destination'
            $nugetOnly = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), '{ "publishing": { "nuget": ["https://nuget.pkg.github.com/sample-org/index.json"], "npm": ["https://npm.pkg.github.com/"] } }')

            $basic = "Authorization Basic $([Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('dev-workflows:gh-token')))"
            $github = 'https://nuget.pkg.github.com/sample-org/index.json'
            $server = 'https://packages.example.org/v3/index.json'
            $key = 'X-NuGet-ApiKey key-a'
            $serverReads = { param($Id) "read $server with none; read https://packages.example.org/v3/package/$Id/index.json with none" }
            $serverHeld = { param($Id) "$(& $serverReads $Id); download https://packages.example.org/v3/package/$Id/1.2.0/$Id.1.2.0.nupkg with none" }
            $listing = { param($Id, $File) @{ "https://packages.example.org/v3/package/$Id/index.json" = [pscustomobject]@{ versions = @('1.2.0') }; "https://packages.example.org/v3/package/$Id/1.2.0/$Id.1.2.0.nupkg" = @{ File = $File } } }
            # The waits for a version an accepted push's destination doesn't list, until the hour it takes ends.
            $listingWaits = @(5, 10, 20, 40, 80, 160) + @(1..10 | ForEach-Object { 300 }) + 255
            $unlisted = "$(@($listingWaits | ForEach-Object { "read https://packages.example.org/v3/package/sample.core/index.json with none; wait $_ s" }) -join '; '); read https://packages.example.org/v3/package/sample.core/index.json with none"
            $npmListing = { param($Value) @{ "$($npmA)@sample%2Fweb" = [pscustomobject]@{ versions = [pscustomobject]@{ '1.2.0-rc.1' = [pscustomobject]@{ dist = [pscustomobject]@{ integrity = $Value } } } } } }
            $notListed = { param($Address, $Listed) "Refused: publish-packages' destination input names $Address, which the publishing configuration doesn't list: it lists $Listed.; called " }
            $npmA = 'https://packages.example.org/npm/a/'
            $all = "$github, $server, https://npm.pkg.github.com/, $npmA"
            $defaults = 'https://api.nuget.org/v3/index.json, https://registry.npmjs.org/'
            # What the check after publishing reads, and what it says, at each destination.
            $holdsBoth = "$server holds each of the release's 2 NuGet packages with the release's content"
            $serverChecked = "$(& $serverHeld 'sample.core'); $(& $serverHeld 'sample.data')"
            $githubRead = "read $github with $basic"
            $githubHeld = { param($Id) "$githubRead; read https://nuget.pkg.github.com/sample-org/download/$Id/index.json with $basic; download https://nuget.pkg.github.com/sample-org/download/$Id/1.2.0/$Id.1.2.0.nupkg with $basic" }
            $pushedAll = "Pushed Sample.Core 1.2.0 to $server | Pushed Sample.Core 1.2.0's symbols to $server | Pushed Sample.Data 1.2.0 to $server | $holdsBoth"
            $npmRead = "read $($npmA)@sample%2Fweb with Authorization Bearer token-a"
            $npmPublish = "npm publish sample-web-1.2.0-rc.1.tgz --tag rc --registry $npmA --@sample:registry=$npmA --userconfig <userconfig> from a folder of its own in the temporary folder, with .npmrc: //packages.example.org/npm/a/:_authToken=token-a"
            $npmHolds = "$npmA holds the release's npm package with the release's content"
            $githubNpmRead = 'read https://npm.pkg.github.com/@sample%2Fweb with Authorization Bearer gh-token'
            $publicRead = 'read https://registry.npmjs.org/@sample%2Fweb with none'
            $npmUnlisted = "$(@($listingWaits | ForEach-Object { "read $($npmA)@sample%2Fweb with Authorization Bearer token-a; wait $_ s" }) -join '; '); read $($npmA)@sample%2Fweb with Authorization Bearer token-a"
            $expected = [ordered]@{
                'GitHub''s NuGet registry, which takes no symbols' = @((& $publish @{ Destination = $github; GitHubToken = 'gh-token'; Workspace = $workspace }), "$github already holds Sample.Core 1.2.0 | Pushed Sample.Data 1.2.0 to $github | $github holds each of the release's 2 NuGet packages with the release's content; called $githubRead; $githubRead; $(& $githubHeld 'sample.core'); $githubRead; read https://nuget.pkg.github.com/sample-org/download/sample.data/index.json with $basic; PUT https://nuget.pkg.github.com/sample-org/ Sample.Data.1.2.0.nupkg with X-NuGet-ApiKey gh-token; $(& $githubHeld 'sample.core'); $(& $githubHeld 'sample.data')")
                'a NuGet server, with symbols'             = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Pushes @{ 'Sample.Data.1.2.0.nupkg' = @{ Status = 409; Lists = (& $listing 'sample.data' $data) } }), "Pushed Sample.Core 1.2.0 to $server | Pushed Sample.Core 1.2.0's symbols to $server | $server already holds Sample.Data 1.2.0 | $holdsBoth; called read $server with none; read $server with none; $(& $serverReads 'sample.core'); $(& $serverReads 'sample.data'); PUT https://packages.example.org/api/v2/package Sample.Core.1.2.0.nupkg with $key; PUT https://packages.example.org/api/v2/symbolpackage Sample.Core.1.2.0.snupkg with $key; PUT https://packages.example.org/api/v2/package Sample.Data.1.2.0.nupkg with $key; $(& $serverHeld 'sample.data'); $serverChecked")
                'a held package, with its symbols'         = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Pushes @{ 'Sample.Core.1.2.0.nupkg' = @{ Status = 409; Lists = (& $listing 'sample.core' $core) }; 'Sample.Core.1.2.0.snupkg' = @{ Status = 409 } }), "$server already holds Sample.Core 1.2.0 | $server answered Sample.Core 1.2.0's symbols as a duplicate | Pushed Sample.Data 1.2.0 to $server | $holdsBoth; called read $server with none; read $server with none; $(& $serverReads 'sample.core'); $(& $serverReads 'sample.data'); PUT https://packages.example.org/api/v2/package Sample.Core.1.2.0.nupkg with $key; $(& $serverHeld 'sample.core'); PUT https://packages.example.org/api/v2/symbolpackage Sample.Core.1.2.0.snupkg with $key; PUT https://packages.example.org/api/v2/package Sample.Data.1.2.0.nupkg with $key; $serverChecked")
                'a held package of other content'          = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Listed (& $listing 'sample.core' $otherCore)), "Refused: The copy of Sample.Core 1.2.0 at $server isn't the release's: it holds lib/net8.0/Extra.dll, which the release's file doesn't.; called read $server with none; read $server with none; $(& $serverHeld 'sample.core'); $(& $serverReads 'sample.data')")
                'a later package of other content'         = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Listed (& $listing 'sample.data' $otherData)), "Refused: The copy of Sample.Data 1.2.0 at $server isn't the release's: it holds lib/net8.0/Extra.dll, which the release's file doesn't.; called read $server with none; read $server with none; $(& $serverReads 'sample.core'); $(& $serverHeld 'sample.data')")
                'two packages of other content'            = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Listed ((& $listing 'sample.core' $otherCore) + (& $listing 'sample.data' $otherData))), "Refused: The copy of Sample.Core 1.2.0 at $server isn't the release's: it holds lib/net8.0/Extra.dll, which the release's file doesn't. The copy of Sample.Data 1.2.0 at $server isn't the release's: it holds lib/net8.0/Extra.dll, which the release's file doesn't.; called read $server with none; read $server with none; $(& $serverHeld 'sample.core'); $(& $serverHeld 'sample.data')")
                'a conflict over other content'            = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Pushes @{ 'Sample.Core.1.2.0.nupkg' = @{ Status = 409; Lists = (& $listing 'sample.core' $otherCore) } }), "Refused: The copy of Sample.Core 1.2.0 at $server isn't the release's: it holds lib/net8.0/Extra.dll, which the release's file doesn't.; called read $server with none; read $server with none; $(& $serverReads 'sample.core'); $(& $serverReads 'sample.data'); PUT https://packages.example.org/api/v2/package Sample.Core.1.2.0.nupkg with $key; $(& $serverHeld 'sample.core')")
                'a conflict the server doesn''t list'      = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Pushes @{ 'Sample.Core.1.2.0.nupkg' = @{ Status = 409 } }), "Refused: $server answered a push of Sample.Core 1.2.0 as a duplicate, and doesn't list that version within the lookup's deadline.; called read $server with none; read $server with none; $(& $serverReads 'sample.core'); $(& $serverReads 'sample.data'); PUT https://packages.example.org/api/v2/package Sample.Core.1.2.0.nupkg with $key; read $server with none; $unlisted")
                'symbols beside a listed package'          = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Listed (& $listing 'sample.core' $core)), "$server already holds Sample.Core 1.2.0 | Pushed Sample.Core 1.2.0's symbols to $server | Pushed Sample.Data 1.2.0 to $server | $holdsBoth; called read $server with none; read $server with none; $(& $serverHeld 'sample.core'); $(& $serverReads 'sample.data'); PUT https://packages.example.org/api/v2/symbolpackage Sample.Core.1.2.0.snupkg with $key; PUT https://packages.example.org/api/v2/package Sample.Data.1.2.0.nupkg with $key; $serverChecked")
                'a push that''s redirected'                = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Pushes @{ 'Sample.Core.1.2.0.nupkg' = @{ Status = 302; Location = 'https://storage.example.net/upload?signature=secret-1' } }), "Refused: Pushing Sample.Core 1.2.0 to $server was redirected to https://storage.example.net/upload, where its credential isn't sent.; called read $server with none; read $server with none; $(& $serverReads 'sample.core'); $(& $serverReads 'sample.data'); PUT https://packages.example.org/api/v2/package Sample.Core.1.2.0.nupkg with $key")
                'a NuGet server without its credential'    = @((& $publish @{ Destination = $server; Workspace = $workspace }), "Refused: Publishing to $server takes its credential, from its line of registry-credentials.; called ")
                'GitHub without its token'                 = @((& $publish @{ Destination = $github; GitHubToken = ''; Workspace = $workspace }), "Refused: Publishing to $github takes its credential, from the github-token input.; called ")
                'a destination the configuration lacks'    = @((& $publish @{ Destination = 'https://api.nuget.org/v3/index.json'; NuGetApiKey = 'sample-key'; Workspace = $workspace }), (& $notListed 'https://api.nuget.org/v3/index.json' $all))
                'a server the defaults lack'               = @((& $publish @{ Destination = $server; Workspace = $plain }), (& $notListed $server $defaults))
                'a checkout without publishing'            = @((& $publish @{ Destination = 'https://registry.npmjs.org/'; Workspace = $implicit }), "Refused: The fill publishes by the publishing configuration in dev-workflows.json, and the checkout gives none.; called ")
                'a checkout without dev-workflows.json'    = @((& $publish @{ Destination = $server; Workspace = $bare }), "Refused: The fill publishes by the publishing configuration in dev-workflows.json, and the checkout gives none.; called ")
                'an ecosystem the release lacks'           = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace; Directory = $nothing }), "Refused: The fill publishes to $npmA, and the release holds no npm package.; called ")
                'an npm registry the configuration lacks'  = @((& $publish @{ Destination = 'https://registry.npmjs.org/'; Workspace = $workspace; Directory = (Join-Path $directory 'nothing') }), (& $notListed 'https://registry.npmjs.org/' $all))
                'an npm registry'                          = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace }), "Published @sample/web 1.2.0-rc.1 to $npmA under rc | $npmHolds; called $npmRead; $npmRead; $npmPublish; $npmRead; $npmRead")
                'GitHub''s npm registry'                   = @((& $publish @{ Destination = 'https://npm.pkg.github.com/'; GitHubToken = 'gh-token'; Workspace = $workspace }), "Published @sample/web 1.2.0-rc.1 to https://npm.pkg.github.com/ under rc | https://npm.pkg.github.com/ holds the release's npm package with the release's content; called $githubNpmRead; $githubNpmRead; npm publish sample-web-1.2.0-rc.1.tgz --tag rc --registry https://npm.pkg.github.com/ --@sample:registry=https://npm.pkg.github.com/ --userconfig <userconfig> from a folder of its own in the temporary folder, with .npmrc: //npm.pkg.github.com/:_authToken=gh-token; $githubNpmRead; $githubNpmRead")
                'an npm version held'                      = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace } -Listed (& $npmListing (& $integrity $web))), "$npmA already holds @sample/web 1.2.0-rc.1 | $npmHolds; called $npmRead; $npmRead; $npmRead")
                'an npm version of other content'          = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace } -Listed (& $npmListing (& $integrity $core))), "Refused: The copy of @sample/web 1.2.0-rc.1 at $npmA isn't the release's: its dist.integrity gives the SHA-512 $((& $integrity $core).Substring(7)), where the release's tarball's is $((& $integrity $web).Substring(7)).; called read $($npmA)@sample%2Fweb with Authorization Bearer token-a")
                'an npm publish that fails'                = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace } -NpmFails), "Refused: Publishing @sample/web 1.2.0-rc.1 to $npmA failed: npm ERR! code E503; called $npmRead; $npmRead; $npmPublish")
                'an npm conflict over the release''s file' = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace } -NpmConflict (& $npmListing (& $integrity $web))), "$npmA already holds @sample/web 1.2.0-rc.1 | $npmHolds; called $npmRead; $npmRead; $npmPublish; $npmRead; $npmRead; $npmRead")
                'an npm conflict over other content'       = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace } -NpmConflict (& $npmListing (& $integrity $core))), "Refused: The copy of @sample/web 1.2.0-rc.1 at $npmA isn't the release's: its dist.integrity gives the SHA-512 $((& $integrity $core).Substring(7)), where the release's tarball's is $((& $integrity $web).Substring(7)).; called $npmRead; $npmRead; $npmPublish; $npmRead")
                'an npm conflict the registry doesn''t list' = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace } -NpmConflict @{}), "Refused: $npmA answered a publish of @sample/web 1.2.0-rc.1 as a duplicate, and doesn't list that version within the lookup's deadline.; called $npmRead; $npmRead; $npmPublish; $npmUnlisted")
                'an npm publish described'                 = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace } -WhatIf), "; called $npmRead; $npmRead; $npmRead")
                'the npm registry'                         = @((& $publish @{ Destination = 'https://registry.npmjs.org/'; Workspace = $plain }), "Published @sample/web 1.2.0-rc.1 to the npm registry under rc | the npm registry holds the release's npm package with the release's content; called $publicRead; $publicRead; npm publish sample-web-1.2.0-rc.1.tgz --tag rc --registry https://registry.npmjs.org/ --@sample:registry=https://registry.npmjs.org/ --access public; $publicRead; $publicRead")
                'the configuration commit'                 = @(((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; ConfigurationCommit = $verified; Workspace = $clone }) -replace '; called .*$', ''), $pushedAll)
                'the checkout beside the commit'           = @((& $publish @{ Destination = $server; Workspace = $clone }), (& $notListed $server "$github, https://npm.pkg.github.com/"))
                'a configuration that lists no npm destination' = @((& $publish @{ Destinations = $server; RegistryCredentials = "$server key-a"; GitHubToken = 'gh-token'; ConfigurationCommit = $nugetOnly; Workspace = $clone; Directory = $webRelease }), "Refused: The publishing configuration lists no npm destination, and the release holds @sample/web 1.2.0-rc.1: it has to list a destination for every ecosystem the project packs.; called ")
                'a commit without the configuration'       = @((& $publish @{ Destination = $server; ConfigurationCommit = $repository.First; Workspace = $clone }), "Refused: The fill publishes by the publishing configuration in dev-workflows.json, and the configuration commit $($repository.First) gives none.; called ")
                'a configuration commit that isn''t whole' = @((& $publish @{ Destination = $server; ConfigurationCommit = $verified.Substring(0, 12); Workspace = $clone }), "Refused: The configuration commit $($verified.Substring(0, 12)) isn't a full commit SHA.; called ")
                'a folder inside the checkout'             = @((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $inside }), "Refused: publish-packages reads dev-workflows.json from the top of the repository's checkout, and $inside is a folder inside one.; called ")
            }

            foreach ($case in $expected.Keys) {
                $actual, $wanted = $expected[$case]
                if ($actual -cne $wanted) { "$case gave: $actual" }
                if ($actual.Contains('secret-')) { "$case named a secret: $actual" }
            }

            if (@(Get-ChildItem -LiteralPath $runner -Force).Count -gt 0) { "the runs left $(@(Get-ChildItem -LiteralPath $runner -Force).Name -join ', ') in the runner's folder" }

            # What git writes to stderr beside its answer, as its trace, isn't read as the answer, in the checkout or at
            # a configuration commit, with dev-workflows.json or without it.
            $savedTrace = $env:GIT_TRACE
            $env:GIT_TRACE = '1'

            try {
                $traced = [ordered]@{
                    'a checkout git traces'                     = @((& $publish @{ Destination = $server; Workspace = $plain }), (& $notListed $server $defaults))
                    'a configuration commit git traces'         = @(((& $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; ConfigurationCommit = $verified; Workspace = $clone }) -replace '; called .*$', ''), $pushedAll)
                    'a commit without the configuration traced' = @((& $publish @{ Destination = $server; ConfigurationCommit = $repository.First; Workspace = $clone }), "Refused: The fill publishes by the publishing configuration in dev-workflows.json, and the configuration commit $($repository.First) gives none.; called ")
                }
            }
            finally {
                $env:GIT_TRACE = $savedTrace
            }

            foreach ($case in $traced.Keys) {
                $actual, $wanted = $traced[$case]
                if ($actual -cne $wanted) { "$case gave: $actual" }
            }

            # A job that can request an OIDC token offers it to the npm registry alone, which takes trusted publishing.
            foreach ($name in $oidcNames) { [Environment]::SetEnvironmentVariable($name, 'oidc') }

            try {
                $offered = [ordered]@{
                    'an npm registry, the job holding an OIDC token' = @((& $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace }), "Published @sample/web 1.2.0-rc.1 to $npmA under rc | $npmHolds; called $npmRead; $npmRead; $npmPublish; $npmRead; $npmRead")
                    'the npm registry, the job holding an OIDC token' = @((& $publish @{ Destination = 'https://registry.npmjs.org/'; Workspace = $plain }), "Published @sample/web 1.2.0-rc.1 to the npm registry under rc | the npm registry holds the release's npm package with the release's content; called $publicRead; $publicRead; npm publish sample-web-1.2.0-rc.1.tgz --tag rc --registry https://registry.npmjs.org/ --@sample:registry=https://registry.npmjs.org/ --access public, offered the job's OIDC token; $publicRead; $publicRead")
                }
            }
            finally {
                foreach ($name in $oidcNames) { [Environment]::SetEnvironmentVariable($name, $null) }
            }

            foreach ($case in $offered.Keys) {
                $actual, $wanted = $offered[$case]
                if ($actual -cne $wanted) { "$case gave: $actual" }
            }

            # A folder that can't be removed, as one whose .npmrc is open on Windows, fails the run, and where npm
            # already failed, goes beside npm's failure as a warning.
            if ($IsWindows) {
                $kept = [ordered]@{}

                foreach ($fails in $true, $false) {
                    $reads = $global:PublishDestinations.Reads.Clone()
                    $global:PublishDestinations.Hold = $true
                    $global:PublishDestinations.NpmFails = $fails
                    $warnings = $null

                    try {
                        $said = try { & $script -Repository sample-org/sample -Directory $packages -Destination $npmA -RegistryCredentials "$npmA token-a" -Workspace $workspace -WarningVariable warnings -WarningAction SilentlyContinue 6>$null; 'published' } catch { "Refused: $($_.Exception.Message)" }
                        $kept["$fails"] = "$said | $(@($warnings) -join ' | ')"
                    }
                    finally {
                        $global:PublishDestinations.Reads = $reads
                        $global:PublishDestinations.Hold = $false
                        $global:PublishDestinations.NpmFails = $false
                        if ($global:PublishDestinations.Held) { $global:PublishDestinations.Held.Dispose(); $global:PublishDestinations.Held = $null }
                        Get-ChildItem -LiteralPath $runner -Force | Remove-Item -Recurse -Force
                    }
                }

                $removal = "emoving $(Join-Path $runner 'publish-packages-')"
                $holding = ", which holds the run's credentials and the packages it read, failed: "
                if (-not $kept['True'].StartsWith("Refused: Publishing @sample/web 1.2.0-rc.1 to $npmA failed: npm ERR! code E503 | R$removal", [System.StringComparison]::Ordinal) -or -not $kept['True'].Contains($holding)) { "an npm publish that failed and left its folder gave: $($kept['True'])" }
                if (-not $kept['False'].StartsWith("Refused: The release isn't published as it has to be: r$removal", [System.StringComparison]::Ordinal) -or -not $kept['False'].Contains($holding) -or -not $kept['False'].EndsWith(' | ', [System.StringComparison]::Ordinal)) { "an npm publish that left its folder gave: $($kept['False'])" }
            }

            # A job that checked nothing out is refused, rather than read as having no configuration, which would let it
            # publish to nuget.org and the npm registry. Git looks for the checkout no higher than the case's folder.
            $savedCeiling = $env:GIT_CEILING_DIRECTORIES
            $env:GIT_CEILING_DIRECTORIES = $directory

            try {
                $unchecked = & $publish @{ Destination = 'https://api.nuget.org/v3/index.json'; NuGetApiKey = 'sample-key'; Workspace = $outside }
            }
            finally {
                $env:GIT_CEILING_DIRECTORIES = $savedCeiling
            }

            if (-not $unchecked.StartsWith("Refused: publish-packages reads dev-workflows.json from the repository's checkout, and git finds none at ${outside}: ", [System.StringComparison]::Ordinal) -or -not $unchecked.EndsWith('; called ', [System.StringComparison]::Ordinal)) { "a job that checked nothing out gave: $unchecked" }

            # Without the runner's temporary folder, npm publishes from a folder in the workspace's .sandbox, which a
            # described run doesn't write.
            $env:RUNNER_TEMP = ''
            $sandbox = Join-Path $workspace '.sandbox'
            $global:PublishDestinations.Runner = $sandbox
            $described = & $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace } -WhatIf
            if (Test-Path -LiteralPath $sandbox) { "a described npm publish without the runner's folder wrote $sandbox" }
            if ($described -cne "; called $npmRead; $npmRead; $npmRead") { "a described npm publish without the runner's folder gave: $described" }
            # A described run reads and compares each copy as a real run does, downloading a held NuGet package and
            # leaving nothing behind, the workspace's .sandbox included, and is refused where a copy isn't the
            # release's.
            $describedHeld = & $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Listed (& $listing 'sample.core' $core) -WhatIf
            if (Test-Path -LiteralPath $sandbox) { "a described run that compared a held package without the runner's folder left $sandbox" }
            if ($describedHeld -cne "$server already holds Sample.Core 1.2.0; called read $server with none; read $server with none; $(& $serverHeld 'sample.core'); $(& $serverReads 'sample.data')") { "a described run at a server holding the release's package gave: $describedHeld" }
            $describedOther = & $publish @{ Destination = $server; RegistryCredentials = "$server key-a"; Workspace = $workspace } -Listed (& $listing 'sample.core' $otherCore) -WhatIf
            if (Test-Path -LiteralPath $sandbox) { "a described run that compared another package without the runner's folder left $sandbox" }
            if ($describedOther -cne "Refused: The copy of Sample.Core 1.2.0 at $server isn't the release's: it holds lib/net8.0/Extra.dll, which the release's file doesn't.; called read $server with none; read $server with none; $(& $serverHeld 'sample.core'); $(& $serverReads 'sample.data')") { "a described run at a server holding another package gave: $describedOther" }
            # The workspace is an npm project whose .npmrc names another registry for the scope, which npm, run from
            # the folder, doesn't read.
            [System.IO.File]::WriteAllText((Join-Path $workspace 'package.json'), '{ "name": "sample-workspace", "private": true }')
            [System.IO.File]::WriteAllText((Join-Path $workspace '.npmrc'), "@sample:registry=https://elsewhere.example.net/`n")
            # The platform's own npm reads the folder, where under WSL, Windows' npm, found beside its node.exe, is on the
            # path too and reads the folder as Windows does.
            $realNpm = @(Get-Command -Name npm -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $IsWindows -or -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $_.Source) 'node.exe')) }) | Select-Object -First 1
            if (-not $realNpm) { "the case reads the folder with the platform's own npm, and finds none on the path" }
            $global:PublishDestinations.RealNpm = if ($realNpm) { $realNpm.Source } else { '' }
            $sandboxed = & $publish @{ Destination = $npmA; RegistryCredentials = "$npmA token-a"; Workspace = $workspace }
            $global:PublishDestinations.RealNpm = ''
            if ($sandboxed -cne "Published @sample/web 1.2.0-rc.1 to $npmA under rc | $npmHolds; called $npmRead; $npmRead; $npmPublish; npm reads @sample:registry as undefined; $npmRead; $npmRead") { "an npm publish without the runner's folder gave: $sandboxed" }
            if (@(Get-ChildItem -LiteralPath $sandbox -Force).Count -gt 0) { "an npm publish without the runner's folder left $(@(Get-ChildItem -LiteralPath $sandbox -Force).Name -join ', ') in $sandbox" }
        }
        finally {
            $env:RUNNER_TEMP = $savedRunner
            foreach ($name in $oidcNames) { [Environment]::SetEnvironmentVariable($name, $savedOidc[$name]) }
            Remove-Item -Path Function:\Invoke-RestMethod, Function:\Invoke-WebRequest, Function:\npm, Function:\dotnet, Function:\Start-Sleep, Function:\Get-Date
            Remove-Variable -Scope Global -Name PublishDestinations
        }
    }

    'publish-packages'' steps give the script each of their inputs, as the action defines them, and keep the secrets from what it runs' = {
        $plan = Read-TestActionStep -Action 'publish-packages' -Step 'Check what the release publishes and where'
        $publishing = Read-TestActionStep -Action 'publish-packages' -Step 'Publish the release''s packages and check them at each destination'

        foreach ($step in $plan, $publishing) {
            if (-not $step.Command -or $step.Environment.Count -eq 0) { "a step's run line or environment wasn't found in action.yml: $($step.Command)" }
        }

        # A stand-in for the action's script, which says each parameter it's given, each line break as \n, and which of
        # the steps' secrets its environment holds.
        $actionPath = Join-Path $scratch 'publish-step'
        $null = New-Item -ItemType Directory -Path $actionPath
        [System.IO.File]::WriteAllText((Join-Path $actionPath 'Publish-ReleasePackage.ps1'), @'
param([string] $Directory, [string] $Destinations, [string] $Destination, [string] $NuGetApiKey, [string] $RegistryCredentials, [string] $GitHubToken, [string] $ConfigurationCommit, [switch] $Plan)
$given = @($PSBoundParameters.Keys | Sort-Object | ForEach-Object { "$_=$($PSBoundParameters[$_] -replace "`r?`n", '\n')" })
$held = @('NUGET_API_KEY', 'REGISTRY_CREDENTIALS', 'PUBLISH_GITHUB_TOKEN' | Where-Object { [Environment]::GetEnvironmentVariable($_) })
"given: $($given -join ', '); environment: $(if ($held) { $held -join ', ' } else { 'none' })"
'@)
        $run = {
            param([object] $Step, [hashtable] $Given)
            $variables = @{ GITHUB_ACTION_PATH = $actionPath }
            foreach ($name in $Step.Environment.Keys) { $variables[$name] = (Expand-TestActionText -Text $Step.Environment[$name] -Given $Given -Defaults $Step.Defaults).Replace('${{ steps.nuget.outputs.NUGET_API_KEY }}', 'nuget-key') }
            $saved = @{}
            foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $variables[$name]) }

            try {
                @(& $pwsh -NoProfile -NonInteractive -WorkingDirectory $actionPath -Command $Step.Command 2>&1 | ForEach-Object { "$_" }) -join ' | '
            }
            finally {
                foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }
        }

        $release = @{ directory = 'release-packages'; destinations = 'https://api.nuget.org/v3/index.json https://packages.example.org/npm/'; 'registry-credentials' = "https://packages.example.org/npm/ npm-secret`nhttps://packages.example.org/v3/index.json key-a"; 'github-token' = 'gh-token' }
        $fill = @{ directory = 'fill-packages'; destination = 'https://packages.example.org/npm/'; 'configuration-commit' = 'c' * 40; 'github-token' = 'gh-token' }
        $credentials = 'https://packages.example.org/npm/ npm-secret\nhttps://packages.example.org/v3/index.json key-a'
        $expected = [ordered]@{
            'a release''s plan'        = @((& $run $plan $release), "given: ConfigurationCommit=, Destination=, Destinations=https://api.nuget.org/v3/index.json https://packages.example.org/npm/, Directory=release-packages, GitHubToken=gh-token, Plan=True, RegistryCredentials=$credentials; environment: none")
            'a release''s publication' = @((& $run $publishing $release), "given: ConfigurationCommit=, Destination=, Destinations=https://api.nuget.org/v3/index.json https://packages.example.org/npm/, Directory=release-packages, GitHubToken=gh-token, NuGetApiKey=nuget-key, RegistryCredentials=$credentials; environment: none")
            'the fill''s plan'         = @((& $run $plan $fill), "given: ConfigurationCommit=$('c' * 40), Destination=https://packages.example.org/npm/, Destinations=, Directory=fill-packages, GitHubToken=gh-token, Plan=True, RegistryCredentials=; environment: none")
            'the fill''s publication'  = @((& $run $publishing $fill), "given: ConfigurationCommit=$('c' * 40), Destination=https://packages.example.org/npm/, Destinations=, Directory=fill-packages, GitHubToken=gh-token, NuGetApiKey=nuget-key, RegistryCredentials=; environment: none")
        }

        foreach ($case in $expected.Keys) {
            $actual, $wanted = $expected[$case]
            if ($actual -cne $wanted) { "$case gave: $actual" }
        }

        # The steps that set up Node and nuget.org's key run where the plan says the release needs them.
        $text = [System.IO.File]::ReadAllText((Join-Path $root 'actions' 'publish-packages' 'action.yml'))
        foreach ($condition in "      uses: actions/setup-node@949feb2413d6458794dcd2491c4babbbce0c15c1 # v7.1.0", "      if: steps.plan.outputs.npm == 'true'", "      if: steps.plan.outputs.nuget-org == 'true'", '        user: ${{ steps.plan.outputs.nuget-user }}') {
            if (-not $text.Contains($condition)) { "action.yml doesn't hold: $condition" }
        }
    }

    'publish-packages checks the release at every destination it publishes to, refuses before publishing where a copy differs or a destination can''t be read, and publishes nowhere where the configuration isn''t the workflow''s' = {
        Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force
        $publishScript = Join-Path $root 'actions' 'publish-packages' 'Publish-ReleasePackage.ps1'
        $workspace = Join-Path $scratch 'publication'
        $release = Join-Path $workspace 'release'
        $core = New-TestNuGetPackage -Directory $release -Id 'Sample.Core' -Version '1.2.0'
        $data = New-TestNuGetPackage -Directory $release -Id 'Sample.Data' -Version '1.2.0'
        $web = New-TestNpmPackage -Directory $release -Id '@sample/web' -Version '1.2.0'
        $null = New-TestReleaseManifest -Directory $release -Version '1.2.0'
        New-DigestFile -Directory $release -Path (Join-Path $release 'SHA256SUMS')
        $server = 'https://packages.example.org/v3/index.json'
        $nugetOrg = 'https://api.nuget.org/v3/index.json'
        $npmRegistry = 'https://registry.npmjs.org/'
        $values = '"release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample", "environment": "release", "nugetUser": "sample-owner" }'
        # A workspace of a dev-workflows.json, or of none.
        $folder = {
            param([string] $Name, [string] $Text)
            $path = Join-Path $scratch "publication-$Name"
            $null = New-Item -ItemType Directory -Path $path
            $null = Invoke-TestGit -Path $path -Arguments 'init', '--quiet'
            if ($Text) { [System.IO.File]::WriteAllText((Join-Path $path 'dev-workflows.json'), $Text) }
            $path
        }
        [System.IO.File]::WriteAllText((Join-Path $workspace 'dev-workflows.json'), "{ `"publishing`": { `"nuget`": [`"$nugetOrg`", `"$server`"], `"npm`": [`"$npmRegistry`"] }, $values }")
        $null = Invoke-TestGit -Path $workspace -Arguments 'init', '--quiet'
        $lost = & $folder 'lost' ''
        $defaults = & $folder 'defaults' "{ $values }"
        $nugetOnly = & $folder 'nuget' "{ `"publishing`": { `"nuget`": [`"$nugetOrg`"] }, $values }"
        $noUser = & $folder 'no-user' "{ `"publishing`": { `"nuget`": [`"$nugetOrg`"], `"npm`": [`"$npmRegistry`"] } }"
        $github = 'https://nuget.pkg.github.com/sample-org/index.json'
        $private = 'https://npm.example.org/'
        $credentialed = & $folder 'credentialed' "{ `"publishing`": { `"nuget`": [`"$github`"], `"npm`": [`"$private`"] } }"
        # A copy of Sample.Data that holds an entry the release's file doesn't, and a tarball of other bytes.
        $otherData = Join-Path $scratch 'publication-other' 'Sample.Data.1.2.0.nupkg'
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $otherData)
        [System.IO.File]::Copy($data, $otherData)
        $archive = [System.IO.Compression.ZipFile]::Open($otherData, 'Update')
        try { $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('lib/net8.0/Extra.dll').Open()); $writer.Write('extra'); $writer.Dispose() } finally { $archive.Dispose() }
        $otherWeb = Join-Path (Split-Path -Parent $otherData) 'sample-web-1.2.0.tgz'
        [System.IO.File]::WriteAllBytes($otherWeb, [byte[]] @([System.IO.File]::ReadAllBytes($web) + [byte[]] @(1)))
        $sha512 = { param([string] $Path) [Convert]::ToBase64String([System.Security.Cryptography.SHA512]::HashData([System.IO.File]::ReadAllBytes($Path))) }

        # Every destination holds every package, but where a step leaves one out.
        $holdAll = {
            param([string[]] $Except = @())
            Clear-TestRegistry
            foreach ($destination in $nugetOrg, $server) {
                foreach ($package in @(@{ Id = 'Sample.Core'; Path = $core }, @{ Id = 'Sample.Data'; Path = $data })) {
                    if ($Except -cnotcontains "$destination $($package.Id)") { Add-TestRegistryPackage -Destination $destination -Id $package.Id -Version '1.2.0' -Path $package.Path }
                }
            }
            Add-TestRegistryPackage -Destination $npmRegistry -Id '@sample/web' -Version '1.2.0' -Path $web -Tag latest
        }
        # A run of the release in a workspace: what it wrote, or its refusal, and the waits it took between a lookup's tries.
        $publish = {
            param([hashtable] $Given = @{})
            $global:TestRegistry.Reads.Clear()
            $global:TestRegistry.Waits.Clear()
            $global:TestRegistry.Calls.Clear()
            $arguments = @{ Directory = $release; Workspace = $workspace; Repository = 'sample-org/sample'; Destinations = "$nugetOrg $server $npmRegistry"; NuGetApiKey = 'sample-key'; GitHubToken = 'gh-token'; RegistryCredentials = "$server key-a" }
            foreach ($name in $Given.Keys) { if ($null -eq $Given[$name]) { $arguments.Remove($name) } else { $arguments[$name] = $Given[$name] } }
            $said = try { (& $publishScript @arguments 6>&1 | ForEach-Object { "$_" }) -join ' | ' } catch { "Refused: $($_.Exception.Message)" }
            "$said; waited $(if ($global:TestRegistry.Waits.Count -gt 0) { $global:TestRegistry.Waits -join ', ' } else { 'none' })"
        }
        $authorization = @{
            'https://nuget.pkg.github.com/' = "Basic $([Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('dev-workflows:gh-token')))"
            $private                        = 'Bearer npm-secret'
        }
        $savedTemp = $env:RUNNER_TEMP

        try {
            $env:RUNNER_TEMP = Join-Path $scratch 'publication-runner'
            $null = New-Item -ItemType Directory -Path $env:RUNNER_TEMP
            Enable-TestRegistry -NuGetServer $server, $github -Authorization $authorization -Publishing
            $holds = "holds each of the release's 2 NuGet packages with the release's content"
            $already = { param($Name) "$Name already holds Sample.Core 1.2.0 | $Name already holds Sample.Data 1.2.0" }
            $allHeld = "$(& $already $nugetOrg) | $(& $already $server) | The npm registry already holds @sample/web 1.2.0 | $nugetOrg $holds | $server $holds | the npm registry holds the release's npm package with the release's content"
            # The waits for a version the destination accepted, until the hour it takes ends.
            $retried = "5, 10, 20, 40, 80, 160, $(@(1..10 | ForEach-Object { 300 }) -join ', '), 255"
            $expected = [ordered]@{}

            & $holdAll
            $expected['every destination holding every package'] = @((& $publish), "$allHeld; waited none")

            # A destination that takes a push and lists nothing is waited for once, and its other packages are read once.
            & $holdAll -Except "$server Sample.Core", "$server Sample.Data"
            $global:TestRegistry.Drops = @($server)
            $expected['a destination the release is missing from'] = @((& $publish), "Refused: The release isn't published as it has to be: $server lacks Sample.Core 1.2.0, Sample.Data 1.2.0.; waited $retried")
            $global:TestRegistry.Drops = @()

            # Copies of other content refuse the run before anything is published, each named.
            & $holdAll -Except "$server Sample.Core"
            Add-TestRegistryPackage -Destination $nugetOrg -Id 'Sample.Data' -Version '1.2.0' -Path $otherData
            Add-TestRegistryPackage -Destination $npmRegistry -Id '@sample/web' -Version '1.2.0' -Path $otherWeb
            $expected['copies of other content'] = @((& $publish), "Refused: The copy of Sample.Data 1.2.0 at $nugetOrg isn't the release's: it holds lib/net8.0/Extra.dll, which the release's file doesn't. The copy of @sample/web 1.2.0 at the npm registry isn't the release's: its dist.integrity gives the SHA-512 $(& $sha512 $otherWeb), where the release's tarball's is $(& $sha512 $web).; waited none")
            if ($global:TestRegistry.Calls.Count -gt 0) { "copies of other content reached the registries: $($global:TestRegistry.Calls -join ' | ')" }

            # The fill's one destination is published to and read alone, named in any form of it.
            & $holdAll -Except "$server Sample.Core", "$server Sample.Data"
            $expected['the destination named'] = @((& $publish @{ Destinations = $null; Destination = 'https://Packages.Example.org:443/v3/index.json' }), "Pushed Sample.Core 1.2.0 to $server | Pushed Sample.Data 1.2.0 to $server | $server $holds; waited none")
            $others = @($global:TestRegistry.Reads | Where-Object { $_ -notlike 'https://packages.example.org/*' })
            if ($others.Count -gt 0) { "the run of the destination named read $($others -join ', ')" }

            # Each destination is read with its credential, and one whose read is refused stops the run before anything is
            # published.
            Clear-TestRegistry
            foreach ($package in @(@{ Id = 'Sample.Core'; Path = $core }, @{ Id = 'Sample.Data'; Path = $data })) { Add-TestRegistryPackage -Destination $github -Id $package.Id -Version '1.2.0' -Path $package.Path }
            Add-TestRegistryPackage -Destination $private -Id '@sample/web' -Version '1.2.0' -Path $web
            $expected['destinations read with their credentials'] = @((& $publish @{ Workspace = $credentialed; Destinations = "$github $private"; GitHubToken = 'gh-token'; RegistryCredentials = "$private npm-secret" }), "$(& $already $github) | $private already holds @sample/web 1.2.0 | $github $holds | $private holds the release's npm package with the release's content; waited none")
            $expected['a destination without its credential'] = @((& $publish @{ Workspace = $credentialed; Destinations = "$github $private"; GitHubToken = 'gh-token'; RegistryCredentials = '' }), "Refused: Publishing to $private takes its credential, from its line of registry-credentials.; waited none")
            $expected['a destination that refuses its read'] = @((& $publish @{ Workspace = $credentialed; Destinations = "$github $private"; GitHubToken = 'other-token'; RegistryCredentials = "$private npm-secret" }), "Refused: Reading $github's service index failed: Response status code does not indicate success: 401 (Unauthorized).; waited none")

            # Every package is placed: a configuration that lists no npm destination is refused, unless the fill names one
            # destination.
            & $holdAll
            $expected['a configuration that lists no npm destination'] = @((& $publish @{ Workspace = $nugetOnly; Destinations = $nugetOrg; RegistryCredentials = '' }), "Refused: The publishing configuration lists no npm destination, and the release holds @sample/web 1.2.0: it has to list a destination for every ecosystem the project packs.; waited none")
            $expected['the fill at nuget.org, with no npm destination listed'] = @((& $publish @{ Workspace = $nugetOnly; Destinations = $null; Destination = $nugetOrg; RegistryCredentials = '' }), "$(& $already $nugetOrg) | $nugetOrg $holds; waited none")

            # A configuration that's lost reads as the public defaults, which a workflow rendered from another
            # configuration doesn't name, so nothing is published. A project that keeps the defaults on purpose renders
            # them, and publishes there.
            Clear-TestRegistry
            $expected['a lost configuration'] = @((& $publish @{ Workspace = $lost; Destinations = $server; RegistryCredentials = '' }), "Refused: publish-packages' destinations input names $server, which the publishing configuration doesn't list: it lists $nugetOrg, $npmRegistry.; waited none")
            $expected['a configuration that lists others'] = @((& $publish @{ Destinations = "$nugetOrg $npmRegistry" }), "Refused: publish-packages' destinations input leaves out $server, which the publishing configuration lists, so the release workflow isn't the one the install command renders from dev-workflows.json.; waited none")
            $expected['a configuration that lists others, described'] = @((& $publish @{ Destinations = "$nugetOrg $npmRegistry"; WhatIf = $true }), "Refused: publish-packages' destinations input leaves out $server, which the publishing configuration lists, so the release workflow isn't the one the install command renders from dev-workflows.json.; waited none")
            if ($global:TestRegistry.Calls.Count + $global:TestRegistry.Reads.Count -gt 0) { "a configuration that isn't the workflow's reached the registries: $($global:TestRegistry.Calls -join ' | ') $($global:TestRegistry.Reads -join ' | ')" }
            $expected['the public defaults, on purpose'] = @((& $publish @{ Workspace = $defaults; Destinations = "$nugetOrg $npmRegistry"; RegistryCredentials = '' }), "Pushed Sample.Core 1.2.0 to $nugetOrg | Pushed Sample.Data 1.2.0 to $nugetOrg | Published @sample/web 1.2.0 to the npm registry under latest | $nugetOrg $holds | the npm registry holds the release's npm package with the release's content; waited none")

            # nuget.org takes a NuGet package through the key its trusted publishing gives release.nugetUser.
            Clear-TestRegistry
            $expected['nuget.org without release.nugetUser'] = @((& $publish @{ Workspace = $noUser; Destinations = "$nugetOrg $npmRegistry"; RegistryCredentials = '' }), "Refused: Publishing to $nugetOrg takes release.nugetUser in dev-workflows.json, the nuget.org account whose trusted publishing gives the run its key, and the configuration gives none.; waited none")
            $expected['nuget.org without its key'] = @((& $publish @{ Workspace = $defaults; Destinations = "$nugetOrg $npmRegistry"; NuGetApiKey = ''; RegistryCredentials = '' }), "Refused: Publishing to $nugetOrg takes the key nuget.org's trusted publishing gives, and the run has none.; waited none")
            $expected['both destinations inputs'] = @((& $publish @{ Destination = $server }), 'Refused: publish-packages takes destinations in a release, or destination in the fill, and was given both.; waited none')
            $expected['neither destinations input'] = @((& $publish @{ Destinations = '' }), 'Refused: publish-packages takes destinations in a release, or destination in the fill, and was given neither.; waited none')

            $changed = Join-Path $scratch 'publication-changed'
            Copy-Item -LiteralPath $release -Destination $changed -Recurse
            [System.IO.File]::AppendAllText((Join-Path $changed 'Sample.Core.1.2.0.nupkg'), 'changed')
            $expected['a package that doesn''t match its digest'] = @((& $publish @{ Directory = $changed }), "Refused: The packages in $changed don't match their digests: Sample.Core.1.2.0.nupkg doesn't match its digest.; waited none")

            # The plan says what the run sets up, before any destination is read.
            $outputs = Join-Path $scratch 'publication-outputs'
            $savedOutput = $env:GITHUB_OUTPUT

            try {
                foreach ($planned in @(@{ Name = 'every kind'; Given = @{} }, @{ Name = 'a NuGet server alone'; Given = @{ Destinations = $null; Destination = $server } }, @{ Name = 'npm alone'; Given = @{ Workspace = $credentialed; Destinations = $null; Destination = $private; GitHubToken = 'gh-token'; RegistryCredentials = "$private npm-secret" } })) {
                    [System.IO.File]::WriteAllText($outputs, '')
                    $env:GITHUB_OUTPUT = $outputs
                    $global:TestRegistry.Reads.Clear()
                    $planned.Given['Plan'] = $true
                    $said = & $publish $planned.Given
                    $expected["the plan of $($planned.Name)"] = @("$said | $(([System.IO.File]::ReadAllText($outputs).Trim() -split "`r?`n") -join ', ') | read $($global:TestRegistry.Reads.Count)", @{
                            'every kind'           = "Publishes to $nugetOrg, $server, the npm registry; waited none | npm=true, nuget-org=true, nuget-user=sample-owner | read 0"
                            'a NuGet server alone' = "Publishes to $server; waited none | npm=false, nuget-org=false, nuget-user=sample-owner | read 0"
                            'npm alone'            = "Publishes to $private; waited none | npm=true, nuget-org=false, nuget-user= | read 0"
                        }[$planned.Name])
                }
            }
            finally {
                $env:GITHUB_OUTPUT = $savedOutput
            }

            foreach ($case in $expected.Keys) {
                $actual, $wanted = $expected[$case]
                if ($actual -cne $wanted) { "$case gave: $actual" }
            }

            $left = @(Get-ChildItem -LiteralPath $env:RUNNER_TEMP -Force)
            if ($left.Count -gt 0) { "the runs left $($left.Name -join ', ') in the runner's folder" }
        }
        finally {
            $env:RUNNER_TEMP = $savedTemp
            Disable-TestRegistry
        }
    }

    'an npm version publishes under its stage''s tag unless that names a newer version, which it keeps, and every run removes the tags publish-packages owns and checks what it left' = {
        Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force
        $publishScript = Join-Path $root 'actions' 'publish-packages' 'Publish-ReleasePackage.ps1'
        $workspace = Join-Path $scratch 'dist-tags'
        $release = Join-Path $workspace 'release'
        $null = New-TestNpmPackage -Directory $release -Id '@sample/web' -Version '1.1.1'
        $null = New-TestNpmPackage -Directory $release -Id '@sample/ui' -Version '1.1.1'
        $null = New-TestReleaseManifest -Directory $release -Version '1.1.1'
        New-DigestFile -Directory $release -Path (Join-Path $release 'SHA256SUMS')
        $candidate = Join-Path $workspace 'candidate'
        $null = New-TestNpmPackage -Directory $candidate -Id '@sample/web' -Version '1.2.0-rc.1'
        $null = New-TestReleaseManifest -Directory $candidate -Version '1.2.0-rc.1'
        New-DigestFile -Directory $candidate -Path (Join-Path $candidate 'SHA256SUMS')
        $null = Invoke-TestGit -Path $workspace -Arguments 'init', '--quiet'
        $npmRegistry = 'https://registry.npmjs.org/'
        [System.IO.File]::WriteAllText((Join-Path $workspace 'dev-workflows.json'), "{ `"publishing`": { `"npm`": [`"$npmRegistry`"] } }")
        $publish = {
            param([string] $Directory = $release)
            $global:TestRegistry.Calls.Clear()
            $global:TestRegistry.Waits.Clear()
            $warnings = $null
            $said = try { (& $publishScript -Directory $Directory -Destinations $npmRegistry -Workspace $workspace -Repository sample-org/sample -GitHubToken gh-token -WarningVariable warnings -WarningAction SilentlyContinue 6>&1 | ForEach-Object { "$_" }) -join ' | ' } catch { "Refused: $($_.Exception.Message)" }
            "$said$(if ($warnings) { " | warned: $(@($warnings) -join ' | ')" }); tags web $(Get-TestRegistryTag -Destination $npmRegistry -Id '@sample/web'), ui $(Get-TestRegistryTag -Destination $npmRegistry -Id '@sample/ui')"
        }
        $calls = { @($global:TestRegistry.Calls | ForEach-Object { $_ -replace ' --registry https://registry\.npmjs\.org/ --@sample:registry=https://registry\.npmjs\.org/', '' }) -join ' | ' }
        $holds = "the npm registry holds each of the release's 2 npm packages with the release's content"
        $temporary = 'dev-workflows-publish-1.1.1'

        try {
            Enable-TestRegistry -Publishing
            $expected = [ordered]@{}

            # A patch of an older line keeps latest at the newer version and publishes under a tag of its own, which the
            # run removes; a package whose latest is older moves it.
            Set-TestRegistryTag -Destination $npmRegistry -Id '@sample/web' -Tag latest -Version '1.2.0'
            Set-TestRegistryTag -Destination $npmRegistry -Id '@sample/ui' -Tag latest -Version '1.0.0'
            $expected['a newer latest and an older one'] = @((& $publish), "Published @sample/ui 1.1.1 to the npm registry under latest | Published @sample/web 1.1.1 to the npm registry under $temporary, as its latest tag names 1.2.0 | Removed @sample/web's tag $temporary from the npm registry | $holds; tags web latest 1.2.0, ui latest 1.1.1")
            $expected['a newer latest and an older one, its calls'] = @((& $calls), "npm publish sample-ui-1.1.1.tgz --tag latest --access public | npm --version | npm publish sample-web-1.1.1.tgz --tag $temporary --access public | npm dist-tag rm @sample/web $temporary")

            # A run once the registry holds the release publishes nothing, removes each tag publish-packages owns of any
            # version, and reports a tag of its prefix that names another version, which it leaves.
            Set-TestRegistryTag -Destination $npmRegistry -Id '@sample/web' -Tag 'dev-workflows-publish-1.0.5' -Version '1.0.5'
            Set-TestRegistryTag -Destination $npmRegistry -Id '@sample/ui' -Tag 'dev-workflows-publish-9.9.9' -Version '1.0.0'
            $expected['a rerun after an abandoned publication'] = @((& $publish), "The npm registry already holds @sample/ui 1.1.1 | The npm registry already holds @sample/web 1.1.1 | Removed @sample/web's tag dev-workflows-publish-1.0.5 from the npm registry | $holds | warned: @sample/ui's tag dev-workflows-publish-9.9.9 at the npm registry names 1.0.0, not the version it's named for, so the run leaves it.; tags web latest 1.2.0, ui latest 1.1.1, dev-workflows-publish-9.9.9 1.0.0")
            $expected['a rerun after an abandoned publication, its calls'] = @((& $calls), 'npm --version | npm dist-tag rm @sample/web dev-workflows-publish-1.0.5')

            # A pre-release keeps a newer pre-release of its stage's tag alike.
            Set-TestRegistryTag -Destination $npmRegistry -Id '@sample/web' -Tag rc -Version '1.2.0-rc.2'
            $expected['a newer pre-release'] = @((& $publish $candidate), "Published @sample/web 1.2.0-rc.1 to the npm registry under dev-workflows-publish-1.2.0-rc.1, as its rc tag names 1.2.0-rc.2 | Removed @sample/web's tag dev-workflows-publish-1.2.0-rc.1 from the npm registry | the npm registry holds the release's npm package with the release's content; tags web latest 1.2.0, rc 1.2.0-rc.2, ui latest 1.1.1, dev-workflows-publish-9.9.9 1.0.0")

            # An npm that can't remove a tag through trusted publishing is refused before a temporary tag is added.
            Clear-TestRegistry
            Set-TestRegistryTag -Destination $npmRegistry -Id '@sample/web' -Tag latest -Version '1.2.0'
            $global:TestRegistry.NpmVersion = '11.9.0'
            $expected['an npm too old for a temporary tag'] = @((& $publish), "Refused: Changing a temporary dist-tag on the npm registry through trusted publishing takes npm 11.21.0 or later, or 12.2.0 or later on npm 12, and the run's npm is 11.9.0.; tags web latest 1.2.0, ui latest 1.1.1")
            $expected['an npm too old for a temporary tag, its calls'] = @((& $calls), 'npm publish sample-ui-1.1.1.tgz --tag latest --access public | npm --version')
            $global:TestRegistry.NpmVersion = '11.21.0'

            # A tag the trusted publisher doesn't let the run remove fails the run, naming the setting, with the version
            # published and the newer tag where it was; the first run that may remove it does.
            $global:TestRegistry.TagRemovalFails = $true
            $kept = & $publish
            $global:TestRegistry.TagRemovalFails = $false
            $expected['a tag the trusted publisher keeps'] = @($kept, "Refused: The release isn't published as it has to be: removing @sample/web's tag $temporary from the npm registry failed: npm ERR! code E403 npm ERR! 403 Forbidden. Trusted publishing removes a dist-tag only where the package's trusted publisher allows npm dist-tag, which is off by default; @sample/web's dist-tags at the npm registry are latest 1.2.0, $temporary 1.1.1, where the run leaves its latest tag naming 1.2.0 and no tag publish-packages owns.; tags web latest 1.2.0, $temporary 1.1.1, ui latest 1.1.1")
            $expected['a tag the trusted publisher keeps, its waits'] = @(($global:TestRegistry.Waits -join ', '), '5, 10, 20, 40, 80, 160, 255')
            $expected['the run after the setting is turned on'] = @((& $publish), "The npm registry already holds @sample/ui 1.1.1 | The npm registry already holds @sample/web 1.1.1 | Removed @sample/web's tag $temporary from the npm registry | $holds; tags web latest 1.2.0, ui latest 1.1.1")

            # A version whose tag the listing doesn't show within the lookup's deadline fails the run, which can't tell
            # what it leaves.
            Clear-TestRegistry
            Set-TestRegistryTag -Destination $npmRegistry -Id '@sample/web' -Tag latest -Version '1.2.0'
            $global:TestRegistry.HidesTags = $true
            $hidden = & $publish
            $global:TestRegistry.HidesTags = $false
            $expected['a tag the listing doesn''t show'] = @($hidden, "Refused: The release isn't published as it has to be: the npm registry doesn't list @sample/ui 1.1.1 under latest within the lookup's deadline, so its dist-tags are left for the next run to check; the npm registry doesn't list @sample/web 1.1.1 under $temporary within the lookup's deadline, so its dist-tags are left for the next run to check.; tags web latest 1.2.0, ui none")

            foreach ($case in $expected.Keys) {
                $actual, $wanted = $expected[$case]
                if ($actual -cne $wanted) { "$case gave: $actual" }
            }
        }
        finally {
            Disable-TestRegistry
        }
    }

    'the fill runs only from a dispatch on the default branch, its workflow the template, with a configuration commit candidate holds and its gate passed, and saves the version''s released files, checked by their digests' = {
        $fillScript = Join-Path $root 'actions' 'fill-check' 'Save-FillPackage.ps1'
        $repository = New-TestRepository -Name 'fill'
        $clone = $repository.Clone
        Set-TestProjectFile -Path $clone -Text '{ "publishing": { "nuget": ["https://api.nuget.org/v3/index.json"], "npm": ["https://npm.example.org/"] }, "release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample", "environment": "release", "nugetUser": "sample-owner" } }'
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'dev-workflows.json', '.github/workflows/release.yml'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.1.0'
        $commit = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'tag', '-a', 'v1.1.0', '-m', 'sample 1.1.0'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:main', 'dev:candidate', 'refs/tags/v1.1.0'
        # A later commit candidate holds, whose gate hasn't passed, and one candidate doesn't hold.
        $ungated = New-TestCommit -Path $clone -Name 'ungated'
        # And one whose dev-workflows.json gives no publishing.
        [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), '{}')
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: drop publishing', '--', 'dev-workflows.json'
        $implicit = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:candidate'
        $null = Invoke-TestGit -Path $clone -Arguments 'switch', '--quiet', '-c', 'side', $commit
        $elsewhere = New-TestCommit -Path $clone -Name 'elsewhere'
        $null = Invoke-TestGit -Path $clone -Arguments 'switch', '--quiet', '--detach', $commit

        # The GitHub release v1.1.0, made before release manifests, holding a package and its digests alone.
        $assets = Join-Path $repository.Directory 'assets'
        $null = New-TestNuGetPackage -Directory $assets -Id 'Sample.Core' -Version '1.1.0'
        New-DigestFile -Directory $assets -Path (Join-Path $assets 'SHA256SUMS')
        $global:FillState = @{ Gate = $commit; Release = $true; Assets = $assets; Open = @(); Environment = 'protected' }

        function global:gh {
            $global:LASTEXITCODE = 0
            $state = $global:FillState
            $path = "$($args[1])"

            if ($args[0] -ceq 'api' -and $path -clike 'repos/sample-org/sample/actions/workflows/ci.yml/runs?branch=candidate&event=push&head_sha=*') {
                $sha = $path -creplace '^.*head_sha=([0-9a-f]+).*$', '$1'
                if ($sha -ceq $state.Gate) { return '{"workflow_runs":[{"id":41,"head_sha":"' + $sha + '","status":"completed","conclusion":"success"}]}' }
                return '{"workflow_runs":[]}'
            }

            if ($args[0] -ceq 'api' -and $path -ceq 'repos/sample-org/sample/environments/release') {
                if ($state.Environment -ceq 'missing') { $global:LASTEXITCODE = 1; return 'gh: Not Found (HTTP 404)' }
                return '{"name":"release","deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}'
            }

            if ($args[0] -ceq 'api' -and $path -ceq 'repos/sample-org/sample/environments/release/deployment-branch-policies?per_page=100&page=1') {
                $other = if ($state.Environment -ceq 'another branch') { ',{"name":"dev","type":"branch"}' } else { '' }
                return '{"total_count":2,"branch_policies":[{"name":"main","type":"branch"},{"name":"v*","type":"tag"}' + $other + ']}'
            }

            if ($args[0] -ceq 'api' -and $path -ceq 'repos/sample-org/sample/releases/tags/v1.1.0') {
                if (-not $state.Release) { $global:LASTEXITCODE = 1; return 'gh: Not Found (HTTP 404)' }
                return @{ assets = @(Get-ChildItem -LiteralPath $state.Assets -File | ForEach-Object { @{ name = $_.Name; state = $(if ($state.Open -ccontains $_.Name) { 'open' } else { 'uploaded' }) } }) } | ConvertTo-Json -Depth 5 -Compress
            }

            if ($args[0] -ceq 'release' -and $args[1] -ceq 'download' -and $args[2] -ceq 'v1.1.0' -and $args[4] -ceq 'sample-org/sample') {
                $target = $args[[array]::IndexOf($args, '--dir') + 1]
                $null = New-Item -ItemType Directory -Force -Path $target
                Copy-Item -Path (Join-Path $state.Assets '*') -Destination $target
                return
            }

            $global:LASTEXITCODE = 1
            "the stand-in has no answer for gh $($args -join ' ')"
        }

        $fill = {
            param([hashtable] $Change = @{})
            $arguments = @{ Repository = 'sample-org/sample'; Version = '1.1.0'; ConfigurationCommit = $commit; Destination = 'https://npm.example.org/'; EventName = 'workflow_dispatch'; Ref = 'refs/heads/main'; DefaultBranch = 'main'; Workspace = $clone; ActionCommit = $TestActionCommit; Directory = (Join-Path $repository.Directory "fill-$([guid]::NewGuid().ToString('N'))") }
            foreach ($key in $Change.Keys) { $arguments[$key] = $Change[$key] }
            try { (& $fillScript @arguments 6>&1 | ForEach-Object { "$_" }) -join ' | ' } catch { "Refused: $($_.Exception.Message)" }
        }
        $saved = @{ GITHUB_OUTPUT = $env:GITHUB_OUTPUT }
        $outputs = Join-Path $repository.Directory 'outputs'
        $expected = [ordered]@{}

        try {
            $env:GITHUB_OUTPUT = $outputs
            $directory = Join-Path $repository.Directory 'saved'
            $expected['a dispatch the rules admit'] = @((& $fill @{ Directory = $directory }), "Saved v1.1.0's packages into $directory, to fill https://npm.example.org/ by the configuration of $commit, which ci.yml passed on candidate in run 41")
            $expected['its outputs'] = @(((Get-Content -LiteralPath $outputs) -join ', '), "directory=$directory, configuration-commit=$commit")
            $expected['the files it saved'] = @((@(Get-ChildItem -LiteralPath $directory -File | ForEach-Object Name | Sort-Object) -join ', '), 'Sample.Core.1.1.0.nupkg, SHA256SUMS')
            $env:GITHUB_OUTPUT = $null
            $expected['a directory that exists'] = @((& $fill @{ Directory = $directory }), "Refused: The fill saves the release's packages into $directory, which exists already.")

            # A run anywhere but a dispatch on the default branch, or from a workflow that isn't the template.
            $expected['a tag''s push'] = @((& $fill @{ EventName = 'push'; Ref = 'refs/tags/v1.1.0' }), 'Refused: The fill runs from a workflow_dispatch on the default branch, main, and this run is a push on refs/tags/v1.1.0.')
            $expected['a dispatch on another branch'] = @((& $fill @{ Ref = 'refs/heads/dev' }), 'Refused: The fill runs from a workflow_dispatch on the default branch, main, and this run is a workflow_dispatch on refs/heads/dev.')
            $workflow = Join-Path $clone '.github' 'workflows' 'release.yml'
            $rendered = [System.IO.File]::ReadAllText($workflow)
            [System.IO.File]::WriteAllText($workflow, $rendered.Replace('      - id: fill', "      - run: echo`n      - id: fill"))
            $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
            $line = @($rendered.Split("`n")).IndexOf('      - id: fill') + 1
            $expected['a workflow with a step of its own'] = @((& $fill), "Refused: The fill runs from the default branch's release workflow as Dev-Workflows v$version's template renders it, and line $line of the release workflow reads ``      - run: echo``, where Dev-Workflows v$version's release workflow template gives ``      - id: fill``; the install command writes the file from the template.")
            [System.IO.File]::WriteAllText($workflow, $rendered)

            # A release environment that's missing, or whose deployment rules admit another branch.
            $rules = 'Its deployment rules are to admit only the default branch, main, and the release tags, v*, as selected branches and tags.'
            $global:FillState.Environment = 'missing'
            $expected['a missing release environment'] = @((& $fill), "Refused: The release environment release doesn't exist, so GitHub would create it with no deployment rules. $rules")
            $global:FillState.Environment = 'another branch'
            $expected['an environment that admits another branch'] = @((& $fill), "Refused: The release environment release admits the branch pattern dev too. $rules")
            $global:FillState.Environment = 'protected'

            # A configuration commit that isn't a full SHA, that candidate doesn't hold, or whose gate hasn't passed, and
            # a destination it doesn't list.
            $expected['a short SHA'] = @((& $fill @{ ConfigurationCommit = $commit.Substring(0, 12) }), "Refused: The configuration commit $($commit.Substring(0, 12)) isn't a full commit SHA.")
            $expected['a commit candidate doesn''t hold'] = @((& $fill @{ ConfigurationCommit = $elsewhere }), "Refused: The configuration commit $elsewhere isn't on candidate.")
            $expected['a commit whose gate hasn''t passed'] = @((& $fill @{ ConfigurationCommit = $ungated }), "Refused: ci.yml hasn't passed on a push to candidate for the configuration commit $ungated.")
            $expected['a destination the configuration doesn''t list'] = @((& $fill @{ Destination = 'https://npm.other.example.org/' }), "Refused: The fill's destination input names https://npm.other.example.org/, which the publishing configuration doesn't list: it lists https://api.nuget.org/v3/index.json, https://npm.example.org/.")
            $global:FillState.Gate = $repository.First
            $expected['a commit without dev-workflows.json'] = @((& $fill @{ ConfigurationCommit = $repository.First; Destination = 'https://api.nuget.org/v3/index.json' }), "Refused: The fill publishes by the publishing configuration in dev-workflows.json, and the configuration commit $($repository.First) gives none.")
            $global:FillState.Gate = $implicit
            $expected['a commit whose dev-workflows.json gives no publishing'] = @((& $fill @{ ConfigurationCommit = $implicit; Destination = 'https://api.nuget.org/v3/index.json' }), "Refused: The fill publishes by the publishing configuration in dev-workflows.json, and the configuration commit $implicit gives none.")
            $global:FillState.Gate = $commit

            # A version without a release tag or a GitHub release, and a GitHub release whose files can't be read.
            $expected['a version without a tag'] = @((& $fill @{ Version = '1.0.9' }), 'Refused: The repository has no release tag v1.0.9.')
            $expected['a version input that isn''t a version'] = @((& $fill @{ Version = 'v1.1.0' }), 'Refused: The fill''s version input, v1.1.0, isn''t a version, such as 1.2.0.')
            $global:FillState.Release = $false
            $expected['a tag without a GitHub release'] = @((& $fill), 'Refused: v1.1.0 has no GitHub release, which holds the packages the fill publishes.')
            $global:FillState.Release = $true
            $global:FillState.Open = @('SHA256SUMS')
            $expected['an upload left unfinished'] = @((& $fill), 'Refused: The GitHub release v1.1.0 holds files an upload left unfinished: SHA256SUMS. Remove them, and run the release again, before the fill.')
            $global:FillState.Open = @()
            [System.IO.File]::AppendAllText((Join-Path $assets 'Sample.Core.1.1.0.nupkg'), 'other')
            $expected['a file that doesn''t match its digest'] = @((& $fill), 'Refused: The files of the GitHub release v1.1.0 don''t match their digests: Sample.Core.1.1.0.nupkg doesn''t match its digest.')

            foreach ($case in $expected.Keys) {
                $actual, $wanted = $expected[$case]
                if ($actual -cne $wanted) { "$case gave: $actual" }
            }
        }
        finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            Remove-Item -Path Function:\gh
            Remove-Variable -Scope Global -Name FillState
        }
    }

    'fill-check''s step gives the script each of its inputs, as its action defines it, with the run''s event, ref and default branch' = {
        $step = Read-TestActionStep -Action 'fill-check' -Step 'Hold the fill to its rules and save the release''s packages'

        if (-not $step.Command -or $step.Environment.Count -eq 0) { "the step's run line or environment wasn't found in action.yml: $($step.Command)" }
        if ($step.Environment['DEFAULT_BRANCH'] -cne '${{ github.event.repository.default_branch }}') { "the step reads the default branch from $($step.Environment['DEFAULT_BRANCH'])" }

        # A stand-in for the action's script, which says each parameter it's given and whether its environment holds the
        # token.
        $actionPath = Join-Path $scratch 'fill-check-step'
        $null = New-Item -ItemType Directory -Path $actionPath
        [System.IO.File]::WriteAllText((Join-Path $actionPath 'Save-FillPackage.ps1'), @'
param([string] $Repository, [string] $Version, [string] $ConfigurationCommit, [string] $Destination, [string] $EventName, [string] $Ref, [string] $DefaultBranch, [string] $Directory)
$given = @($PSBoundParameters.Keys | Sort-Object | ForEach-Object { "$_=$($PSBoundParameters[$_])" })
"given: $($given -join ', '); token: $([bool] $env:GH_TOKEN)"
'@)
        $variables = @{ GITHUB_ACTION_PATH = $actionPath; GITHUB_REPOSITORY = 'sample-org/sample'; GITHUB_EVENT_NAME = 'workflow_dispatch'; GITHUB_REF = 'refs/heads/main' }
        $given = @{ version = '1.1.0'; 'configuration-commit' = 'a' * 40; destination = 'https://npm.example.org/'; token = 'gh-token' }
        foreach ($name in $step.Environment.Keys) { $variables[$name] = Expand-TestActionText -Text $step.Environment[$name] -Given $given -Defaults $step.Defaults }
        $variables['DEFAULT_BRANCH'] = 'main'
        $saved = @{}
        foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $variables[$name]) }

        try {
            $said = @(& $pwsh -NoProfile -NonInteractive -WorkingDirectory $actionPath -Command $step.Command 2>&1 | ForEach-Object { "$_" }) -join ' | '
        }
        finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }

        $wanted = "given: ConfigurationCommit=$('a' * 40), DefaultBranch=main, Destination=https://npm.example.org/, Directory=fill-packages, EventName=workflow_dispatch, Ref=refs/heads/main, Repository=sample-org/sample, Version=1.1.0; token: True"
        if ($said -cne $wanted) { "the step gave: $said" }
    }

    'release-check''s step gives the script each of its inputs, as its action defines it, and keeps the registry credentials from what it runs' = {
        $step = Read-TestActionStep -Action 'release-check' -Step 'Hold the tag to the release check'

        if (-not $step.Command -or $step.Environment.Count -eq 0) { "the step's run line or environment wasn't found in action.yml: $($step.Command)" }

        # A stand-in for the action's script, which says each parameter it's given, each line break as \n, and which of
        # the step's secrets its environment holds.
        $actionPath = Join-Path $scratch 'release-check-step'
        $null = New-Item -ItemType Directory -Path $actionPath
        [System.IO.File]::WriteAllText((Join-Path $actionPath 'Test-Release.ps1'), @'
param([string] $Repository, [string] $Tag, [string] $GateWorkflow, [string] $VersionCommand, [string] $Changelog, [string] $PackagesArtifact, [string] $RegistryCredentials, [string] $GitHubToken)
$given = @($PSBoundParameters.Keys | Sort-Object | ForEach-Object { "$_=$($PSBoundParameters[$_] -replace "`r?`n", '\n')" })
$held = @('REGISTRY_CREDENTIALS', 'GH_TOKEN' | Where-Object { [Environment]::GetEnvironmentVariable($_) })
"given: $($given -join ', '); environment: $(if ($held) { $held -join ', ' } else { 'none' })"
'@)
        $run = {
            param([hashtable] $Given)
            $variables = @{ GITHUB_ACTION_PATH = $actionPath; GITHUB_REPOSITORY = 'sample-org/sample'; GITHUB_REF_NAME = 'v1.2.0' }
            foreach ($name in $step.Environment.Keys) { $variables[$name] = Expand-TestActionText -Text $step.Environment[$name] -Given $Given -Defaults $step.Defaults }
            $saved = @{}
            foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $variables[$name]) }

            try {
                @(& $pwsh -NoProfile -NonInteractive -WorkingDirectory $actionPath -Command $step.Command 2>&1 | ForEach-Object { "$_" }) -join ' | '
            }
            finally {
                foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }
        }

        $inputs = @{ 'gate-workflow' = 'ci.yml'; 'version-command' = '(Get-Content VERSION -Raw).Trim()'; 'packages-artifact' = 'packages'; token = 'gh-token' }
        $credentials = "https://packages.example.org/v3/index.json key-a`nhttps://npm.example.org/ npm-secret"
        $expected = [ordered]@{
            'without registry credentials' = @((& $run $inputs), 'given: Changelog=CHANGELOG.md, GateWorkflow=ci.yml, GitHubToken=gh-token, PackagesArtifact=packages, RegistryCredentials=, Repository=sample-org/sample, Tag=v1.2.0, VersionCommand=(Get-Content VERSION -Raw).Trim(); environment: GH_TOKEN')
            'with registry credentials'    = @((& $run ($inputs + @{ 'registry-credentials' = $credentials; changelog = 'docs/CHANGELOG.md' })), 'given: Changelog=docs/CHANGELOG.md, GateWorkflow=ci.yml, GitHubToken=gh-token, PackagesArtifact=packages, RegistryCredentials=https://packages.example.org/v3/index.json key-a\nhttps://npm.example.org/ npm-secret, Repository=sample-org/sample, Tag=v1.2.0, VersionCommand=(Get-Content VERSION -Raw).Trim(); environment: GH_TOKEN')
        }

        foreach ($case in $expected.Keys) {
            $actual, $wanted = $expected[$case]
            if ($actual -cne $wanted) { "$case gave: $actual" }
        }
    }

    'a project with one package comes through the record, the release check, the release''s packages and their publication at its first release with a release manifest, which publishes it' = {
        $recordScript = Join-Path $root 'actions' 'gate-record' 'Save-GateRecord.ps1'
        $checkScript = Join-Path $root 'actions' 'release-check' 'Test-Release.ps1'
        $saveScript = Join-Path $root 'actions' 'release-packages' 'Save-ReleasePackage.ps1'
        $publishScript = Join-Path $root 'actions' 'publish-packages' 'Publish-ReleasePackage.ps1'
        $releaseValues = '"release": { "gateWorkflow": "ci.yml", "versionCommand": "(Get-Content VERSION -Raw).Trim()", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample", "environment": "release", "nugetUser": "sample-owner" }'

        # GitHub, as the release check's PowerShell reads it: the tag's signature verified, and the full gate passed on a
        # push of candidate at CHECK_COMMIT, keeping the record CHECK_RECORD, the packages in CHECK_PACKAGES and every
        # artifact asked for, with no GitHub release yet. The release before, 1.2.0-preview.2, was made before release manifests, so it has no GitHub
        # release that holds one.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    if ($path -like '*/git/tags/*') { '{"verification":{"verified":true,"reason":"valid"}}'; return }
    if ($path -like '*/git/matching-refs/tags') { 'refs/tags/v1.2.0-preview.2', 'refs/tags/v1.2.0-preview.3'; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=candidate*' -and $path -like "*head_sha=$env:CHECK_COMMIT*") { '{"workflow_runs":[{"id":31,"head_sha":"' + $env:CHECK_COMMIT + '","status":"completed","conclusion":"success"}]}'; return }
    if ($path -match '/actions/runs/31/artifacts\?name=([^&]+)') { '{"artifacts":[{"name":"' + [uri]::UnescapeDataString($Matches[1]) + '","expired":false}]}'; return }
    if ($path -like '*/releases/tags/*') { $global:LASTEXITCODE = 1; 'gh: Not Found (HTTP 404)'; return }
    if ($path -ceq 'repos/sample-org/sample') { '{"default_branch":"main"}'; return }
    if ($path -ceq 'repos/sample-org/sample/environments/release') { if ($env:CHECK_ENVIRONMENT -ceq 'open') { '{"name":"release","deployment_branch_policy":null}' } else { '{"name":"release","deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}' }; return }
    if ($path -like 'repos/sample-org/sample/environments/release/deployment-branch-policies*') { '{"total_count":2,"branch_policies":[{"name":"main","type":"branch"},{"name":"v*","type":"tag"}]}'; return }
    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
        $directory = $args[$args.IndexOf('--dir') + 1]
        $null = New-Item -ItemType Directory -Force -Path $directory
        if ($args[$args.IndexOf('--name') + 1] -ceq 'packages') { Copy-Item -Path (Join-Path $env:CHECK_PACKAGES '*') -Destination $directory; return }
        [System.IO.File]::WriteAllText((Join-Path $directory 'gate-record.json'), $env:CHECK_RECORD)
        return
    }
    '{"workflow_runs":[]}'
}
'@
        $saved = @{ CHECK_COMMIT = $env:CHECK_COMMIT; CHECK_RECORD = $env:CHECK_RECORD; CHECK_PACKAGES = $env:CHECK_PACKAGES; CHECK_ENVIRONMENT = $env:CHECK_ENVIRONMENT; GITHUB_OUTPUT = $env:GITHUB_OUTPUT; GITHUB_STEP_SUMMARY = $env:GITHUB_STEP_SUMMARY; RUNNER_TEMP = $env:RUNNER_TEMP }
        $env:GITHUB_OUTPUT = $null
        $env:GITHUB_STEP_SUMMARY = $null
        $env:CHECK_ENVIRONMENT = $null
        $outcomes = [ordered]@{}

        try {
            $configurations = @('its first release with a release manifest')

            foreach ($configuration in $configurations) {
                $repository = New-TestRepository -Name "one-package-$([array]::IndexOf($configurations, $configuration))"
                $clone = $repository.Clone
                [System.IO.File]::WriteAllText((Join-Path $clone 'VERSION'), "1.2.0-preview.3`n")
                [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.2.0-preview.3```n`n*December 17, 2026*`n`n- A change.`n")
                Set-TestProjectFile -Path $clone -Text "{ $releaseValues }`n"
                $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'VERSION', 'CHANGELOG.md', 'dev-workflows.json', '.github/workflows/release.yml'
                $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.2.0-preview.3'
                $commit = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
                $null = Invoke-TestGit -Path $clone -Arguments 'tag', '-a', 'v1.2.0-preview.3', '-m', 'sample 1.2.0-preview.3'
                $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:main', 'refs/tags/v1.2.0-preview.3'
                $packages = Join-Path $repository.Directory 'packages'
                $null = New-TestNuGetPackage -Directory $packages -Id 'Sample.Core' -Version '1.2.0-preview.3'
                # Its release manifest, decided against 1.2.0-preview.2, which holds none, so it publishes the package.
                $manifest = [ordered]@{ manifest = 1; repository = 'sample-org/sample'; version = '1.2.0-preview.3'; commit = $commit; baseline = [ordered]@{ version = '1.2.0-preview.2'; manifest = $null }; packages = [ordered]@{ 'Sample.Core' = '1.2.0-preview.3' }; fingerprints = [ordered]@{ algorithm = 2; packages = [ordered]@{ 'Sample.Core' = "sha256:$('a' * 64)" } } }
                [System.IO.File]::WriteAllText((Join-Path $packages 'release-manifest.json'), ($manifest | ConvertTo-Json -Depth 5) + "`n")

                $built = @(Get-ChildItem -LiteralPath $packages -File | Sort-Object -Property Name | ForEach-Object { "$($_.Name)=$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant())" }) -join ', '
                $outcome = [ordered]@{ Built = $built }
                $env:RUNNER_TEMP = Join-Path $repository.Directory 'runner'
                $null = New-Item -ItemType Directory -Path $env:RUNNER_TEMP

                # The gate's record, made in the checkout as the full gate's workflow makes it.
                $path = Join-Path $repository.Directory 'record' 'gate-record.json'
                $recording = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "try { & '$recordScript' -Commit $commit -VersionCommand '(Get-Content VERSION -Raw).Trim()' -Packages '$packages' -Path '$path' } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"

                if ($LASTEXITCODE -ne 0) { "$configuration, the record wasn't saved: $recording"; continue }

                $env:CHECK_RECORD = Get-Content -LiteralPath $path -Raw
                $record = $env:CHECK_RECORD | ConvertFrom-Json
                $outcome.Record = @($record.packages | Sort-Object -Property name | ForEach-Object { "$($_.name)=$($_.sha256)" }) -join ', '
                $outcome.Fields = "$($record.PSObject.Properties.Name -join ', '): $(if ($record.commit -ceq $commit) { 'the commit' } else { $record.commit }) at $($record.version)"

                # The release check, in the checkout of the tag.
                $env:CHECK_COMMIT = $commit
                $env:CHECK_PACKAGES = $packages
                $checked = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "$gh`n& '$checkScript' -ActionCommit $TestActionCommit -Repository sample-org/sample -Tag v1.2.0-preview.3 -GateWorkflow ci.yml -VersionCommand '(Get-Content VERSION -Raw).Trim()' -PackagesArtifact packages; exit `$LASTEXITCODE" 2>&1) -join "`n"
                $outcome.Check = "exit $LASTEXITCODE"

                if ($LASTEXITCODE -ne 0) { "$configuration, the release check failed: $checked" }
                if ($checked -notmatch 'holds\s+Environment\s+The release environment release admits only the default branch, main, and the release tags, v\*') { "$configuration, the release check didn't hold the environment: $checked" }

                # An environment whose deployment rules admit every branch refuses the release before anything is published.
                if ($configuration -ceq 'its first release with a release manifest') {
                    $env:CHECK_ENVIRONMENT = 'open'
                    $open = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "$gh`n& '$checkScript' -ActionCommit $TestActionCommit -Repository sample-org/sample -Tag v1.2.0-preview.3 -GateWorkflow ci.yml -VersionCommand '(Get-Content VERSION -Raw).Trim()' -PackagesArtifact packages; exit `$LASTEXITCODE" 2>&1) -join "`n"
                    $code = $LASTEXITCODE
                    $env:CHECK_ENVIRONMENT = $null
                    if ($code -eq 0 -or $open -notmatch 'FAILS\s+Environment\s+The release environment release admits every branch and tag\. Its deployment rules are to admit only the default branch, main, and the release tags, v\*, as selected branches and tags\.') { "an environment that admits every branch wasn't refused: $open" }
                }

                # The release's packages, attached to its GitHub release from the gate run's artifact, and published from
                # the folder they're saved in.
                $assets = Join-Path $repository.Directory 'assets'
                $null = New-Item -ItemType Directory -Path $assets
                $global:SingleRelease = @{ Created = $false; Release = ''; Gate = $packages; Assets = $assets; Ids = @{}; Next = 0; Pushed = [System.Collections.Generic.List[string]]::new() }

                function global:gh {
                    $global:LASTEXITCODE = 0
                    $state = $global:SingleRelease

                    if ($args[0] -ceq 'api' -and "$($args[1])" -like '*/git/matching-refs/tags') { return 'refs/tags/v1.2.0-preview.2', 'refs/tags/v1.2.0-preview.3' }

                    if ($args[0] -ceq 'api' -and "$($args[1])" -like '*/releases/tags/*') {
                        if (-not $state.Created -or "$($args[1])" -notlike '*/v1.2.0-preview.3') { $global:LASTEXITCODE = 1; return 'gh: Not Found (HTTP 404)' }
                        return @{ assets = @(Get-ChildItem -LiteralPath $state.Assets -File | Sort-Object -Property Name | ForEach-Object { @{ id = $state.Ids[$_.Name]; name = $_.Name; state = 'uploaded' } }) } | ConvertTo-Json -Depth 5 -Compress
                    }

                    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
                        $target = $args[[array]::IndexOf($args, '--dir') + 1]
                        $null = New-Item -ItemType Directory -Force -Path $target
                        Copy-Item -Path (Join-Path $state.Gate '*') -Destination $target
                        return
                    }

                    if ($args[0] -ceq 'release' -and $args[1] -ceq 'create') { $state.Created = $true; $state.Release = ($args | ForEach-Object { "$_" }) -join ' '; return }

                    if ($args[0] -ceq 'release' -and $args[1] -ceq 'upload') {
                        foreach ($file in @($args | Select-Object -Skip 5)) {
                            Copy-Item -LiteralPath $file -Destination $state.Assets
                            $state.Next++
                            $state.Ids[(Split-Path -Leaf $file)] = $state.Next
                        }

                        return
                    }

                    if ($args[0] -ceq 'release' -and $args[1] -ceq 'download') {
                        Copy-Item -Path (Join-Path $state.Assets '*') -Destination $args[[array]::IndexOf($args, '--dir') + 1] -Force
                        return
                    }

                    $global:LASTEXITCODE = 1
                    "the stand-in has no answer for gh $($args -join ' ')"
                }

                $release = Join-Path $repository.Directory 'release'
                Push-Location -LiteralPath $clone

                try {
                    Enable-TestRegistry -Publishing
                    $refusal = try { & $saveScript -Repository sample-org/sample -Tag v1.2.0-preview.3 -GateRunId 31 -PackagesArtifact packages -Directory $release -Name Sample 6>$null; '' } catch { $_.Exception.Message }
                    if ($refusal) { "$configuration, the release's packages weren't saved: $refusal" }

                    # The release's package, its release manifest's whole set, published to nuget.org and checked there.
                    $published = try { (& $publishScript -Directory $release -Destinations 'https://api.nuget.org/v3/index.json https://registry.npmjs.org/' -NuGetApiKey sample-key -GitHubToken gh-token -Repository sample-org/sample -Workspace $clone 6>&1 | ForEach-Object { "$_" }) -join ' | ' } catch { "Refused: $($_.Exception.Message)" }
                    if ($published -cne "Pushed Sample.Core 1.2.0-preview.3 to https://api.nuget.org/v3/index.json | https://api.nuget.org/v3/index.json holds the release's NuGet package with the release's content") { "$configuration, the publication gave: $published" }
                    $outcome.Pushed = @($global:TestRegistry.Calls | Where-Object { $_ -clike 'dotnet nuget push *' -or $_ -clike 'npm publish *' } | ForEach-Object { $_ -replace ' --(source|api-key|registry) \S+| --skip-duplicate| --@sample:registry=\S+| --access public', '' }) -join ', '
                }
                finally {
                    Pop-Location
                    Disable-TestRegistry
                    Remove-Item -Path Function:\gh
                    $outcome.Release = $global:SingleRelease.Release
                    Remove-Variable -Scope Global -Name SingleRelease
                }

                $outcome.Attached = @(Get-ChildItem -LiteralPath $assets -File | Where-Object Name -cne 'SHA256SUMS' | Sort-Object -Property Name | ForEach-Object { "$($_.Name)=$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant())" }) -join ', '
                $outcome.Digests = Test-Path -LiteralPath (Join-Path $assets 'SHA256SUMS')
                $outcomes[$configuration] = $outcome
            }
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }

        # The release records the commit, its version and every file its packages directory holds, its release manifest
        # among them, attaches and digests each file to a pre-release whose notes point at the changelog, list the package
        # and say why it's published, and publishes the package alone.
        $notes = @(
            '<!-- dev-workflows:notes -->'
            'What Sample 1.2.0-preview.3 changed is in the [changelog](https://github.com/sample-org/sample/blob/v1.2.0-preview.3/CHANGELOG.md).', ''
            'The packages it publishes:', '', '| Package | Version |', '| --- | --- |', '| Sample.Core | 1.2.0-preview.3 |', ''
            'It carries every other package it lists forward, at the version its release manifest gives.', ''
            'It publishes every package, since 1.2.0-preview.2, the release it compares against, holds no release manifest.'
            '<!-- /dev-workflows:notes -->'
        ) -join "`n"
        $release = "release create v1.2.0-preview.3 --repo sample-org/sample --verify-tag --title Sample 1.2.0-preview.3 --notes $notes --prerelease"

        foreach ($configuration in $outcomes.Keys) {
            $outcome = $outcomes[$configuration]
            if ($outcome.Record -cne $outcome.Built) { "$configuration, the record named $($outcome.Record), where the packages directory held $($outcome.Built)" }
            if ($outcome.Fields -cne 'commit, version, packages: the commit at 1.2.0-preview.3') { "$configuration, the record held $($outcome.Fields)" }
            if ($outcome.Release -cne $release) { "$configuration, the GitHub release was created as: $($outcome.Release)" }
            if ($outcome.Attached -cne $outcome.Built -or -not $outcome.Digests) { "$configuration, the release attached $($outcome.Attached), digests $($outcome.Digests), where the packages directory held $($outcome.Built)" }
            if ($outcome.Pushed -cne 'dotnet nuget push Sample.Core.1.2.0-preview.3.nupkg') { "$configuration, the publication pushed $($outcome.Pushed)" }
            if ($outcome.Check -cne 'exit 0') { "$configuration, the release check ended with $($outcome.Check)" }
        }

        $names = { param([string[]] $Listed) @($Listed | ForEach-Object { $_ -replace '=.*$', '' } | Sort-Object) -join ', ' }
        $expected = @{ 'its first release with a release manifest' = 'Sample.Core.1.2.0-preview.3.nupkg', 'release-manifest.json' }

        foreach ($configuration in $expected.Keys) {
            if (-not $outcomes.Contains($configuration)) { "$configuration didn't come through"; continue }
            $built = & $names ($outcomes[$configuration].Built -split ', ')
            if ($built -cne (& $names $expected[$configuration])) { "$configuration, the packages directory held $built, not $(& $names $expected[$configuration])" }
        }
    }

    'the comparison pass''s step runs in the checkout, reads the earlier decisions from there, and keeps its own where the action takes them from' = {
        $step = Read-TestActionStep -Action 'comparison-pass' -Step 'Pack twice'

        if (-not $step.Command -or $step.Environment.Count -eq 0 -or $step.Id -cne 'pass') { "the step pass, its run line or its environment wasn't found in action.yml: $($step.Id) $($step.Command)" }

        # A checkout under a path of the workspace, holding the earlier job's decisions as a download puts them there.
        # The pack command copies one package into each build.
        $workspace = Join-Path $scratch 'comparison-step'
        $checkout = Join-Path $workspace 'checkout'
        $temporary = Join-Path $scratch 'comparison-step-temp'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $checkout 'earlier' 'web'), $temporary
        $null = Invoke-TestGit -Path $checkout -Arguments 'init', '--quiet', '--initial-branch=dev'
        [System.IO.File]::WriteAllText((Join-Path $checkout 'VERSION'), "1.2.0`n")
        $null = Invoke-TestGit -Path $checkout -Arguments 'add', '--', 'VERSION'
        $null = Invoke-TestGit -Path $checkout -Arguments 'commit', '--quiet', '-m', 'version'
        $commit = Invoke-TestGit -Path $checkout -Arguments 'rev-parse', 'HEAD'
        [System.IO.File]::WriteAllText((Join-Path $checkout 'earlier' 'web' 'package-decisions.json'), '{ "version": "1.2.0", "baseline": null, "algorithm": 2, "packages": [ { "ecosystem": "npm", "id": "@sample/web", "version": "1.2.0", "reason": "first", "published": true, "fingerprint": "sha256:' + ('0' * 64) + '", "declaredPins": [] } ] }')
        $package = New-TestNuGetPackage -Directory (Join-Path $scratch 'comparison-step-package') -Id 'Sample.Core' -Version '0.0.0-fingerprint'
        $given = @{ commit = $commit; 'version-command' = '(Get-Content VERSION -Raw).Trim()'; 'pack-command' = "Copy-Item -LiteralPath '$package' -Destination `$env:PACKAGES_DIRECTORY"; earlier = 'earlier'; path = 'checkout' }

        $start = Expand-TestActionText -Text $step.Working -Given $given -Defaults $step.Defaults
        $start = if (-not $start) { $workspace } elseif ([System.IO.Path]::IsPathRooted($start)) { $start } else { [System.IO.Path]::GetFullPath((Join-Path $workspace $start)) }
        $outputPath = Join-Path $temporary 'outputs'
        $variables = @{ GITHUB_ACTION_PATH = Join-Path $root 'actions' 'comparison-pass'; GITHUB_WORKSPACE = $workspace; GITHUB_REPOSITORY = 'sample-org/sample'; GITHUB_OUTPUT = $outputPath; GITHUB_STEP_SUMMARY = $null; RUNNER_TEMP = $temporary; GIT_CEILING_DIRECTORIES = $scratch }
        foreach ($name in $step.Environment.Keys) { $variables[$name] = Expand-TestActionText -Text $step.Environment[$name] -Given $given -Defaults $step.Defaults }
        # GitHub, as a PowerShell of its own reads it: the repository holds no tag, so the job's packages are the first
        # release's.
        $gh = "function global:gh { `$global:LASTEXITCODE = 0; if (`$args[0] -ceq 'api' -and `"`$(`$args[1])`" -like '*/git/matching-refs/tags') { return }; `$global:LASTEXITCODE = 1; 'the stand-in has no answer' }"
        $saved = @{}
        foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $variables[$name]) }

        try {
            $output = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $start -Command "$gh`ntry { $($step.Command) } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
            $code = $LASTEXITCODE
        }
        finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }

        if ($code -ne 0 -or -not (Test-Path -LiteralPath $outputPath)) { "the step failed: $output" }
        else {
            $values = @{}
            foreach ($line in [System.IO.File]::ReadAllLines($outputPath)) { $key, $value = $line -split '=', 2; $values[$key] = $value }

            # Each of the step's outputs the action reads is one the step writes.
            foreach ($match in [regex]::Matches(($step.Lines -join "`n"), '\$\{\{\s*steps\.pass\.outputs\.([a-z]+)\s*\}\}')) {
                if (-not $values.ContainsKey($match.Groups[1].Value)) { "the action reads the step's output $($match.Groups[1].Value), which the step doesn't write" }
            }

            if ($values['module'] -cne [System.IO.Path]::GetFullPath((Join-Path $root 'modules' 'Dev-Workflows.psd1'))) { "the step named the module $($values['module'])" }

            # The upload step takes the decisions from the path the step wrote them to.
            $kept = @($step.Lines | ForEach-Object { if ($_ -match '^        path: \$\{\{ runner\.temp \}\}(/\S+)$') { [System.IO.Path]::GetFullPath($temporary + $Matches[1]) } })
            if ($kept.Count -ne 1 -or $kept[0] -cne [System.IO.Path]::GetFullPath($values['decisions']) -or -not (Test-Path -LiteralPath $kept[0] -PathType Leaf)) { "the action keeps the decisions from $($kept -join ', '), where the step wrote them to $($values['decisions'])" }

            # The earlier job's decisions, read from the checkout, give their package's version.
            $versions = @((Get-Content -LiteralPath $values['versions'] -Raw | ConvertFrom-Json).packages.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ', '
            if ($versions -cne '@sample/web=1.2.0, Sample.Core=1.2.0') { "the versions file lists $versions" }
        }
    }

    'a project with several packages comes through the record, the release check, the release''s packages and their publication, its packages held to its release manifest and its carried-forward packages to their own releases, and so does a release that publishes none' = {
        $recordScript = Join-Path $root 'actions' 'gate-record' 'Save-GateRecord.ps1'
        $checkScript = Join-Path $root 'actions' 'release-check' 'Test-Release.ps1'
        $saveScript = Join-Path $root 'actions' 'release-packages' 'Save-ReleasePackage.ps1'
        $publishScript = Join-Path $root 'actions' 'publish-packages' 'Publish-ReleasePackage.ps1'
        Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force
        $releaseValues = '"release": { "gateWorkflow": "ci.yml", "versionCommand": "(Get-Content VERSION -Raw).Trim()", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample", "environment": "release", "nugetUser": "sample-owner" }'
        $repository = New-TestRepository -Name 'several-packages'
        $clone = $repository.Clone
        $fingerprint = "sha256:$('a' * 64)"
        $manifestOf = {
            param([string] $Version, [string] $Commit, [System.Collections.Specialized.OrderedDictionary] $Packages, [object] $Baseline)
            $prints = [ordered]@{}
            foreach ($id in $Packages.Keys) { $prints[$id] = $fingerprint }
            $fields = [ordered]@{ manifest = 1; repository = 'sample-org/sample'; version = $Version; commit = $Commit; baseline = $Baseline; packages = $Packages }
            $fields['fingerprints'] = [ordered]@{ algorithm = 1; packages = $prints }
            ($fields | ConvertTo-Json -Depth 5) + "`n"
        }
        $digestOf = { param([string] $Path) "sha256:$((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant())" }

        [System.IO.File]::WriteAllText((Join-Path $clone 'VERSION'), "1.2.0`n")
        [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.2.0```n`n*December 18, 2026*`n`n- A change.`n")
        Set-TestProjectFile -Path $clone -Text "{ $releaseValues }`n"
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'VERSION', 'CHANGELOG.md', 'dev-workflows.json', '.github/workflows/release.yml'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.2.0'
        $commit = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'tag', '-a', 'v1.2.0', '-m', 'sample 1.2.0'
        $null = Invoke-TestGit -Path $clone -Arguments 'tag', '-a', 'v1.2.0-alpha.1', '-m', 'sample 1.2.0-alpha.1'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:main', 'refs/tags/v1.2.0', 'refs/tags/v1.2.0-alpha.1'

        # The release before, 1.1.0, as its GitHub release holds it: four packages, its release manifest and their digests.
        $before = Join-Path $repository.Directory 'v1.1.0'
        foreach ($id in 'Sample.Charts', 'Sample.Core', 'Sample.Old') { $null = New-TestNuGetPackage -Directory $before -Id $id -Version '1.1.0' }
        $null = New-TestNpmPackage -Directory $before -Id '@sample/web' -Version '1.1.0'
        [System.IO.File]::WriteAllText((Join-Path $before 'release-manifest.json'), (& $manifestOf '1.1.0' ('b' * 40) ([ordered]@{ '@sample/web' = '1.1.0'; 'Sample.Charts' = '1.1.0'; 'Sample.Core' = '1.1.0'; 'Sample.Old' = '1.1.0' })))
        New-DigestFile -Directory $before -Path (Join-Path $before 'SHA256SUMS')

        # The full gate's packages: Sample.Charts published at 1.2.0, beside the release manifest that carries Sample.Core
        # and @sample/web forward, no longer lists Sample.Old, and was decided against 1.1.0's release manifest.
        $packages = Join-Path $repository.Directory 'packages'
        $null = New-TestNuGetPackage -Directory $packages -Id 'Sample.Charts' -Version '1.2.0'
        $listed = [ordered]@{ '@sample/web' = '1.1.0'; 'Sample.Charts' = '1.2.0'; 'Sample.Core' = '1.1.0' }
        $baselineDigest = & $digestOf (Join-Path $before 'release-manifest.json')
        $decidedAgainst = [ordered]@{ version = '1.1.0'; manifest = $baselineDigest }
        [System.IO.File]::WriteAllText((Join-Path $packages 'release-manifest.json'), (& $manifestOf '1.2.0' $commit $listed $decidedAgainst))

        # GitHub, as the release check's PowerShell reads it: the tag's signature verified, the full gate passed on a push
        # of candidate at CHECK_COMMIT keeping the record CHECK_RECORD and the packages in CHECK_PACKAGES, the release
        # before holding CHECK_BEFORE, and the tag's GitHub release holding CHECK_ATTACHED where it's set, each file
        # CHECK_OPEN names there left unfinished by its upload. nuget.org and the npm registry hold each package
        # CHECK_REGISTRY names, the NuGet server packages.example.org each it names after 'server', GitHub Packages each
        # it names after 'github', read only with the GitHub token gh-token, and the npm registry npm.example.org each it
        # names after 'private', read only with the token npm-secret. Each serves the copy that
        # CHECK_COPIES holds. The registries answer an error where CHECK_REGISTRY is 'unavailable', and can't be reached
        # where it's 'unreachable'. Each wait before a registry is asked again is written to CHECK_WAITS rather than
        # slept, and the clock, which starts at the start of 2026, moves by those waits alone.
        $gh = @'
Import-Module Microsoft.PowerShell.Utility
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    $after = { param([object[]] $List, [string] $Name) $List[[array]::IndexOf($List, $Name) + 1] }
    if ($path -like '*/git/tags/*') { '{"verification":{"verified":true,"reason":"valid"}}'; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=candidate*' -and $path -like "*head_sha=$env:CHECK_COMMIT*") { '{"workflow_runs":[{"id":31,"head_sha":"' + $env:CHECK_COMMIT + '","status":"completed","conclusion":"success"}]}'; return }
    if ($path -match '/actions/runs/31/artifacts\?name=([^&]+)') { '{"artifacts":[{"name":"' + [uri]::UnescapeDataString($Matches[1]) + '","expired":false}]}'; return }
    if ($path -ceq 'repos/sample-org/sample/git/matching-refs/tags') { 'refs/tags/v1.1.0', 'refs/tags/v1.2.0', 'refs/tags/v1.2.0-alpha.1'; return }
    if ($path -ceq 'repos/sample-org/sample') { '{"default_branch":"main"}'; return }
    if ($path -ceq 'repos/sample-org/sample/environments/release') { if ($env:CHECK_ENVIRONMENT -ceq 'open') { '{"name":"release","deployment_branch_policy":null}' } else { '{"name":"release","deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}' }; return }
    if ($path -like 'repos/sample-org/sample/environments/release/deployment-branch-policies*') { '{"total_count":2,"branch_policies":[{"name":"main","type":"branch"},{"name":"v*","type":"tag"}]}'; return }
    if ($path -like '*/releases/tags/*') {
        $from = if ($path -like '*/releases/tags/v1.1.0') { $env:CHECK_BEFORE } elseif ($path -like '*/releases/tags/v1.2.0' -and $env:CHECK_ATTACHED) { $env:CHECK_ATTACHED } else { $global:LASTEXITCODE = 1; 'gh: Not Found (HTTP 404)'; return }
        $open = @(if ($path -like '*/releases/tags/v1.2.0') { "$env:CHECK_OPEN" -split ',' })
        '{"assets":[' + (@(Get-ChildItem -LiteralPath $from -File | ForEach-Object { '{"name":"' + $_.Name + '","state":"' + $(if ($open -ccontains $_.Name) { 'open' } else { 'uploaded' }) + '"}' }) -join ',') + ']}'
        return
    }
    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
        $directory = & $after $args '--dir'
        $null = New-Item -ItemType Directory -Force -Path $directory
        if ((& $after $args '--name') -ceq 'gate-record') { [System.IO.File]::WriteAllText((Join-Path $directory 'gate-record.json'), $env:CHECK_RECORD) }
        else { Copy-Item -Path (Join-Path $env:CHECK_PACKAGES '*') -Destination $directory }
        return
    }
    if ($args[0] -ceq 'release' -and $args[1] -ceq 'download') {
        $directory = & $after $args '--dir'
        $from = if ($args[2] -ceq 'v1.1.0') { $env:CHECK_BEFORE } elseif ($args[2] -ceq 'v1.2.0' -and $env:CHECK_ATTACHED) { $env:CHECK_ATTACHED } else { $global:LASTEXITCODE = 1; return "release not found: $($args[2])" }
        $patterns = @(for ($index = 0; $index -lt $args.Count; $index++) { if ($args[$index] -ceq '--pattern') { $args[$index + 1] } })
        if ($patterns.Count -eq 0) { $patterns = @('*') }
        $null = New-Item -ItemType Directory -Force -Path $directory
        foreach ($pattern in $patterns) { Copy-Item -Path (Join-Path $from $pattern) -Destination $directory -Force }
        return
    }
    $global:LASTEXITCODE = 1
    "the stand-in has no answer for gh $($args -join ' ')"
}
function global:Invoke-RestMethod {
    param([string] $Uri, [hashtable] $Headers, [int] $TimeoutSec, [int] $OperationTimeoutSeconds, [string] $OutFile)
    if ($TimeoutSec -le 0 -or $OperationTimeoutSeconds -le 0) { throw 'the lookup was asked without both timeouts' }
    if ($env:CHECK_REGISTRY -ceq 'unreachable') { throw [System.Net.Http.HttpRequestException]::new("No such host is known. ($(([uri]$Uri).Host):443)") }
    if ($env:CHECK_REGISTRY -ceq 'unavailable') {
        throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 503 (Service Unavailable).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::ServiceUnavailable))
    }
    if ($Uri -ceq 'https://packages.example.org/v3/index.json') { return [pscustomobject]@{ resources = @([pscustomobject]@{ '@id' = 'https://packages.example.org/v3/package/'; '@type' = 'PackageBaseAddress/3.0.0' }) } }
    if ($Uri -clike 'https://nuget.pkg.github.com/*' -and $Headers['Authorization'] -cne "Basic $([Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('dev-workflows:gh-token')))") {
        throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 401 (Unauthorized).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Unauthorized))
    }
    if ($Uri -ceq 'https://nuget.pkg.github.com/sample-org/index.json') { return [pscustomobject]@{ resources = @([pscustomobject]@{ '@id' = 'https://nuget.pkg.github.com/sample-org/download/'; '@type' = 'PackageBaseAddress/3.0.0' }) } }
    if ($Uri -clike 'https://npm.example.org/*' -and $Headers['Authorization'] -cne 'Bearer npm-secret') {
        throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 401 (Unauthorized).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Unauthorized))
    }
    $held = @($env:CHECK_REGISTRY -split ',' | Where-Object { $_ })
    $nupkg = Join-Path $env:CHECK_COPIES 'Sample.Core.1.1.0.nupkg'
    $integrity = "sha512-$([Convert]::ToBase64String([System.Security.Cryptography.SHA512]::HashData([System.IO.File]::ReadAllBytes((Join-Path $env:CHECK_COPIES 'sample-web-1.1.0.tgz')))))"
    $npmListing = [pscustomobject]@{ versions = [pscustomobject]@{ '1.1.0' = [pscustomobject]@{ dist = [pscustomobject]@{ integrity = $integrity } } } }
    $served = [ordered]@{
        'https://api.nuget.org/v3-flatcontainer/sample.core/index.json'                     = 'Sample.Core 1.1.0', [pscustomobject]@{ versions = @('1.1.0') }
        'https://api.nuget.org/v3-flatcontainer/sample.core/1.1.0/sample.core.1.1.0.nupkg'  = 'Sample.Core 1.1.0', $nupkg
        'https://api.nuget.org/v3-flatcontainer/sample.charts/index.json'                     = 'Sample.Charts 1.1.0', [pscustomobject]@{ versions = @('1.1.0') }
        'https://api.nuget.org/v3-flatcontainer/sample.charts/1.1.0/sample.charts.1.1.0.nupkg' = 'Sample.Charts 1.1.0', (Join-Path $env:CHECK_COPIES 'Sample.Charts.1.1.0.nupkg')
        'https://registry.npmjs.org/@sample%2Fweb'                                          = '@sample/web 1.1.0', $npmListing
        'https://packages.example.org/v3/package/sample.core/index.json'                    = 'server Sample.Core 1.1.0', [pscustomobject]@{ versions = @('1.1.0') }
        'https://packages.example.org/v3/package/sample.core/1.1.0/sample.core.1.1.0.nupkg' = 'server Sample.Core 1.1.0', $nupkg
        'https://npm.example.org/@sample%2Fweb'                                             = 'private @sample/web 1.1.0', $npmListing
        'https://nuget.pkg.github.com/sample-org/download/sample.core/index.json'                    = 'github Sample.Core 1.1.0', [pscustomobject]@{ versions = @('1.1.0') }
        'https://nuget.pkg.github.com/sample-org/download/sample.core/1.1.0/sample.core.1.1.0.nupkg' = 'github Sample.Core 1.1.0', $nupkg
    }
    if ($served.Contains($Uri) -and $held -ccontains $served[$Uri][0]) {
        if (-not $OutFile) { return $served[$Uri][1] }
        [System.IO.File]::Copy($served[$Uri][1], $OutFile)
        return
    }
    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 404 (Not Found).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound))
}
$global:CheckNow = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
function global:Start-Sleep { param([int] $Seconds) Add-Content -LiteralPath $env:CHECK_WAITS -Value $Seconds; $global:CheckNow = $global:CheckNow.AddSeconds($Seconds) }
function global:Get-Date { $global:CheckNow }
'@
        $names = 'CHECK_COMMIT', 'CHECK_RECORD', 'CHECK_PACKAGES', 'CHECK_BEFORE', 'CHECK_ATTACHED', 'CHECK_OPEN', 'CHECK_REGISTRY', 'CHECK_COPIES', 'CHECK_CREDENTIALS', 'CHECK_WAITS', 'GITHUB_OUTPUT', 'GITHUB_STEP_SUMMARY', 'RUNNER_TEMP'
        $saved = @{}
        foreach ($name in $names) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }

        # The release check in the checkout of a tag, given the registry credentials: its exit code, its lines for the
        # release manifest and the packages, and its outputs.
        $check = {
            param([string] $Tag = 'v1.2.0', [string] $Artifact = '-PackagesArtifact packages', [string] $Credentials = '', [string] $Token = 'gh-token')
            $outputPath = Join-Path $repository.Directory "output-$([guid]::NewGuid().ToString('N'))"
            $env:GITHUB_OUTPUT = $outputPath
            $env:CHECK_CREDENTIALS = $Credentials
            $env:CHECK_TOKEN = $Token
            $output = @(& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "$gh`n& '$checkScript' -ActionCommit $TestActionCommit -Repository sample-org/sample -Tag $Tag -GateWorkflow ci.yml -VersionCommand '(Get-Content VERSION -Raw).Trim()' $Artifact -RegistryCredentials `$env:CHECK_CREDENTIALS -GitHubToken `$env:CHECK_TOKEN; exit `$LASTEXITCODE" 2>&1 | ForEach-Object { "$_" })
            $code = $LASTEXITCODE
            $line = @($output | Where-Object { $_ -match '^\s+(holds|FAILS)\s+Release manifest ' })
            $packagesLine = @($output | ForEach-Object { if ($_ -match '^\s+(holds|FAILS)\s+Packages\s+(.*)$') { "$($Matches[1])  Packages $($Matches[2])" } })
            $values = @(if (Test-Path -LiteralPath $outputPath) { Get-Content -LiteralPath $outputPath })
            [pscustomobject]@{ Code = $code; Line = $(if ($line.Count -eq 1) { $line[0].Trim() } else { "$($line.Count) release manifest lines in: $($output -join "`n")" }); Packages = "$packagesLine"; Outputs = $values -join ', ' }
        }
        $recordOf = { param([string] $Folder) New-GateRecord -Commit $commit -Version '1.2.0' -PackagesDirectory $Folder | ConvertTo-Json -Depth 5 }
        $variant = {
            param([string] $Name, [scriptblock] $Change)
            $folder = Join-Path $repository.Directory $Name
            Copy-Item -LiteralPath $packages -Destination $folder -Recurse
            & $Change $folder
            $folder
        }

        try {
            $env:GITHUB_STEP_SUMMARY = $null
            $env:RUNNER_TEMP = Join-Path $repository.Directory 'runner'
            $null = New-Item -ItemType Directory -Path $env:RUNNER_TEMP
            $env:CHECK_COMMIT = $commit
            $env:CHECK_BEFORE = $before
            $env:CHECK_ATTACHED = ''
            $env:CHECK_OPEN = ''
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0,@sample/web 1.1.0'
            $env:CHECK_COPIES = $before
            $env:CHECK_WAITS = Join-Path $repository.Directory 'waits.txt'
            # The waits the release check's last run took before it asked a registry again.
            $waited = {
                $taken = @(if (Test-Path -LiteralPath $env:CHECK_WAITS) { Get-Content -LiteralPath $env:CHECK_WAITS; Remove-Item -LiteralPath $env:CHECK_WAITS })
                if ($taken.Count -gt 0) { $taken -join ', ' } else { 'none' }
            }

            # The gate's record, made in the checkout as the full gate's workflow makes it, names the release manifest.
            $path = Join-Path $repository.Directory 'record' 'gate-record.json'
            $recording = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $clone -Command "try { & '$recordScript' -Commit $commit -VersionCommand '(Get-Content VERSION -Raw).Trim()' -Packages '$packages' -Path '$path' } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
            if ($LASTEXITCODE -ne 0) { "the record wasn't saved: $recording"; return }
            $record = Get-Content -LiteralPath $path -Raw
            $recorded = @(($record | ConvertFrom-Json).packages | ForEach-Object name | Sort-Object) -join ', '
            if ($recorded -cne 'release-manifest.json, Sample.Charts.1.2.0.nupkg') { "the record named $recorded" }

            $env:CHECK_RECORD = $record
            $env:CHECK_PACKAGES = $packages
            $listing = "The release manifest names $commit and lists 3 packages: 1 published at 1.2.0, and 2 carried forward, each matching the digest its own release recorded and held with that content at every destination of its ecosystem"
            $held = "holds  Release manifest $listing, and its baseline is still 1.1.0, as when it was decided"
            $result = & $check
            if ($result.Code -ne 0 -or $result.Line -cne $held) { "the release check ended with $($result.Code), and read: $($result.Line)" }
            if ($result.Outputs -cne 'version=1.2.0, gate-run-id=31') { "the release check gave the outputs $($result.Outputs)" }
            if ((& $waited) -cne 'none') { 'the release check waited on registries that held each package' }

            # A release that changes no package publishes none: its release manifest carries every package forward, beside
            # no package, and the check holds each to its own release and every destination.
            $none = Join-Path $repository.Directory 'publishes-none'
            $null = New-Item -ItemType Directory -Path $none
            [System.IO.File]::WriteAllText((Join-Path $none 'release-manifest.json'), (& $manifestOf '1.2.0' $commit ([ordered]@{ '@sample/web' = '1.1.0'; 'Sample.Charts' = '1.1.0'; 'Sample.Core' = '1.1.0' }) $decidedAgainst))
            $env:CHECK_PACKAGES = $none
            $env:CHECK_RECORD = & $recordOf $none
            $env:CHECK_REGISTRY = 'Sample.Charts 1.1.0,Sample.Core 1.1.0,@sample/web 1.1.0'
            $result = & $check
            $noneListing = "The release manifest names $commit and lists 3 packages: 0 published at 1.2.0, and 3 carried forward, each matching the digest its own release recorded and held with that content at every destination of its ecosystem"
            if ($result.Code -ne 0 -or $result.Line -cne "holds  Release manifest $noneListing, and its baseline is still 1.1.0, as when it was decided") { "a release that publishes no package, the release check ended with $($result.Code), and read: $($result.Line)" }
            $env:CHECK_PACKAGES = $packages
            $env:CHECK_RECORD = $record
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0,@sample/web 1.1.0'

            # Each release the check refuses, with the line it fails on.
            # A registry that lacks a carried-forward package, or fails, is asked again after each retry delay first.
            $refusals = [ordered]@{}
            $retried = '5, 10, 20, 40, 80, 160, 255'
            $fill = "which the release carries forward: the release workflow's fill job puts it there, run from a default branch that uses a Dev-Workflows release with the fill"
            $env:CHECK_REGISTRY = '@sample/web 1.1.0'
            $refusals['a carried-forward package its registry lacks'] = @((& $check), "FAILS  Release manifest https://api.nuget.org/v3/index.json lacks Sample.Core 1.1.0, $fill")
            if ((& $waited) -cne $retried) { 'the release check didn''t ask again for a carried-forward package its registry lacked' }
            $env:CHECK_REGISTRY = 'unavailable'
            # Each registry that fails is named, and asked again on its own.
            $refusals['a registry that answers an error'] = @((& $check), "FAILS  Release manifest Asking NuGet's registry for Sample.Core 1.1.0 failed after 8 tries in the 600 s the lookup takes: Response status code does not indicate success: 503 (Service Unavailable), so Sample.Core 1.1.0 wasn't read there; Asking npm's registry for @sample/web 1.1.0 failed after 8 tries in the 600 s the lookup takes: Response status code does not indicate success: 503 (Service Unavailable), so @sample/web 1.1.0 wasn't read there")
            if ((& $waited) -cne "$retried, $retried") { 'the release check didn''t ask again each registry that answered an error' }
            $env:CHECK_REGISTRY = 'unreachable'
            $refusals['a registry that can''t be reached'] = @((& $check), "FAILS  Release manifest Asking NuGet's registry for Sample.Core 1.1.0 failed after 8 tries in the 600 s the lookup takes: No such host is known. (api.nuget.org:443), so Sample.Core 1.1.0 wasn't read there; Asking npm's registry for @sample/web 1.1.0 failed after 8 tries in the 600 s the lookup takes: No such host is known. (registry.npmjs.org:443), so @sample/web 1.1.0 wasn't read there")
            if ((& $waited) -cne "$retried, $retried") { 'the release check didn''t ask again each registry it couldn''t reach' }
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0,@sample/web 1.1.0'

            $env:CHECK_PACKAGES = & $variant 'another-commit' { param($Folder) [System.IO.File]::WriteAllText((Join-Path $Folder 'release-manifest.json'), (& $manifestOf '1.2.0' ('c' * 40) $listed $decidedAgainst)) }
            $env:CHECK_RECORD = & $recordOf $env:CHECK_PACKAGES
            $refusals['a release manifest of another commit'] = @((& $check), "FAILS  Release manifest the release manifest names the commit '$('c' * 40)', not $commit")

            $env:CHECK_PACKAGES = & $variant 'no-manifest' { param($Folder) Remove-Item -LiteralPath (Join-Path $Folder 'release-manifest.json') }
            $env:CHECK_RECORD = & $recordOf $env:CHECK_PACKAGES
            $refusals['packages without a release manifest'] = @((& $check), "FAILS  Release manifest the artifact packages of run 31 holds no release-manifest.json beside the candidate's packages. The full gate writes it where each pack job runs actions/comparison-pass and packs through its module, and the job that gathers the packages runs actions/release-manifest.")

            $env:CHECK_PACKAGES = & $variant 'rebuilt' { param($Folder) $null = New-TestNuGetPackage -Directory $Folder -Id 'Sample.Core' -Version '1.1.0' }
            $env:CHECK_RECORD = & $recordOf $env:CHECK_PACKAGES
            $refusals['a rebuild of a carried-forward package'] = @((& $check), 'FAILS  Release manifest the artifact packages of run 31 holds Sample.Core 1.1.0, which the candidate carries forward from its own release.')
            # Off a runner, the check reads the packages in the checkout's .sandbox, and names them by their source alike.
            $runnerTemp, $env:RUNNER_TEMP = $env:RUNNER_TEMP, $null
            $refusals['a rebuild of a carried-forward package, off a runner'] = @((& $check), 'FAILS  Release manifest the artifact packages of run 31 holds Sample.Core 1.1.0, which the candidate carries forward from its own release.')
            $env:RUNNER_TEMP = $runnerTemp

            $env:CHECK_PACKAGES = & $variant 'unrecorded' { param($Folder) [System.IO.File]::WriteAllText((Join-Path $Folder 'notes.txt'), "a note`n") }
            $env:CHECK_RECORD = $record
            $refusals['a file the record doesn''t name'] = @((& $check), "FAILS  Release manifest the run holds notes.txt, which the record doesn't name")
            $env:CHECK_PACKAGES = $packages

            $env:CHECK_BEFORE = Join-Path $repository.Directory 'v1.1.0-altered'
            Copy-Item -LiteralPath $before -Destination $env:CHECK_BEFORE -Recurse
            [System.IO.File]::AppendAllText((Join-Path $env:CHECK_BEFORE 'Sample.Core.1.1.0.nupkg'), 'altered')
            $refusals['a carried-forward package its own release''s digest doesn''t match'] = @((& $check), 'FAILS  Release manifest Sample.Core.1.1.0.nupkg, attached to the GitHub release v1.1.0, doesn''t match the digest its SHA256SUMS gives.')
            $env:CHECK_BEFORE = Join-Path $repository.Directory 'v1.1.0-manifest-altered'
            Copy-Item -LiteralPath $before -Destination $env:CHECK_BEFORE -Recurse
            [System.IO.File]::AppendAllText((Join-Path $env:CHECK_BEFORE 'release-manifest.json'), ' ')
            $refusals['a release before whose release manifest doesn''t match its digest'] = @((& $check), 'FAILS  Release manifest The release manifest attached to v1.1.0 doesn''t match its digest.')
            # The release before is read last, so its refusal follows the problems the checks before it found.
            $env:CHECK_REGISTRY = '@sample/web 1.1.0'
            $refusals['a release before like it, with a carried-forward package its registry lacks'] = @((& $check), "FAILS  Release manifest https://api.nuget.org/v3/index.json lacks Sample.Core 1.1.0, $fill; The release manifest attached to v1.1.0 doesn't match its digest.")
            if ((& $waited) -cne $retried) { 'the release check didn''t ask again for a carried-forward package its registry lacked, with the release before like it' }
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0,@sample/web 1.1.0'
            $env:CHECK_BEFORE = $before

            # Registries that hold the carried-forward packages with content other than the files their releases recorded:
            # a NuGet package with an entry added, and an npm tarball whose SHA-512 differs.
            $env:CHECK_COPIES = Join-Path $repository.Directory 'copies-other'
            Copy-Item -LiteralPath $before -Destination $env:CHECK_COPIES -Recurse
            $archive = [System.IO.Compression.ZipFile]::Open((Join-Path $env:CHECK_COPIES 'Sample.Core.1.1.0.nupkg'), 'Update')
            try { $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('lib/net8.0/Extra.dll').Open()); $writer.Write('extra'); $writer.Dispose() } finally { $archive.Dispose() }
            [System.IO.File]::AppendAllText((Join-Path $env:CHECK_COPIES 'sample-web-1.1.0.tgz'), 'other')
            $sha512 = { param([string] $Path) [Convert]::ToBase64String([System.Security.Cryptography.SHA512]::HashData([System.IO.File]::ReadAllBytes($Path))) }
            $otherWeb = "its dist.integrity gives the SHA-512 $(& $sha512 (Join-Path $env:CHECK_COPIES 'sample-web-1.1.0.tgz')), where the release's tarball's is $(& $sha512 (Join-Path $before 'sample-web-1.1.0.tgz'))"
            $refusals['carried-forward packages their registries hold with other content'] = @((& $check), "FAILS  Release manifest the copy of Sample.Core 1.1.0 at https://api.nuget.org/v3/index.json, which the release carries forward, isn't the file its release recorded: it holds lib/net8.0/Extra.dll, which the release's file doesn't; the copy of @sample/web 1.1.0 at https://registry.npmjs.org/, which the release carries forward, isn't the file its release recorded: $otherWeb")
            $env:CHECK_COPIES = $before

            # A NuGet server and a private npm registry the tag's configuration lists, beside nuget.org: the server's
            # service index names where it serves its packages, and the private registry is read with its credential.
            Set-TestProjectFile -Path $clone -Text "{ `"publishing`": { `"nuget`": [`"https://api.nuget.org/v3/index.json`", `"https://packages.example.org/v3/index.json`", `"https://nuget.pkg.github.com/sample-org/index.json`"], `"npm`": [`"https://npm.example.org/`"] }, $releaseValues }`n"
            $private = 'https://npm.example.org/ npm-secret'
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0,server Sample.Core 1.1.0,github Sample.Core 1.1.0,private @sample/web 1.1.0'
            $result = & $check -Credentials $private
            if ($result.Code -ne 0 -or $result.Line -cne $held) { "with a NuGet server and a private npm registry configured, the release check ended with $($result.Code), and read: $($result.Line)" }
            $taken = & $waited
            if ($taken -cne 'none') { "the release check waited $taken s on configured destinations that held each package" }
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0,github Sample.Core 1.1.0,private @sample/web 1.1.0'
            $refusals['a configured NuGet server that lacks a carried-forward package'] = @((& $check -Credentials $private), "FAILS  Release manifest https://packages.example.org/v3/index.json lacks Sample.Core 1.1.0, $fill")
            if ((& $waited) -cne $retried) { 'the release check didn''t ask again for a carried-forward package a configured NuGet server lacked' }
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0,server Sample.Core 1.1.0,github Sample.Core 1.1.0,private @sample/web 1.1.0'
            $refusals['GitHub Packages read without the GitHub token'] = @((& $check -Credentials $private -Token ''), "FAILS  Release manifest Reading https://nuget.pkg.github.com/sample-org/index.json's service index failed: Response status code does not indicate success: 401 (Unauthorized), so Sample.Core 1.1.0 wasn't read there")
            $refusals['a private npm registry read without its credential'] = @((& $check), "FAILS  Release manifest Asking https://npm.example.org/ for @sample/web 1.1.0 failed: Response status code does not indicate success: 401 (Unauthorized), so @sample/web 1.1.0 wasn't read there")
            Set-TestProjectFile -Path $clone -Text "{ `"publishing`": { `"nuget`": [`"https://api.nuget.org/v3/index.json`"] }, $releaseValues }`n"
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0'
            $refusals['a configuration that lists no npm destination'] = @((& $check), 'FAILS  Release manifest the publishing configuration lists no npm destination, and the release holds @sample/web 1.1.0')
            Set-TestProjectFile -Path $clone -Text "{ $releaseValues }`n"
            $env:CHECK_REGISTRY = 'Sample.Core 1.1.0,@sample/web 1.1.0'

            # A baseline that changed since the full gate decided against it: its release manifest replaced, with its digest,
            # or the release manifest decided before 1.1.0 was released, against 1.0.0.
            $replaced = Join-Path $repository.Directory 'v1.1.0-manifest-replaced'
            Copy-Item -LiteralPath $before -Destination $replaced -Recurse
            [System.IO.File]::WriteAllText((Join-Path $replaced 'release-manifest.json'), (& $manifestOf '1.1.0' ('d' * 40) ([ordered]@{ '@sample/web' = '1.1.0'; 'Sample.Charts' = '1.1.0'; 'Sample.Core' = '1.1.0' })))
            Remove-Item -LiteralPath (Join-Path $replaced 'SHA256SUMS')
            New-DigestFile -Directory $replaced -Path (Join-Path $replaced 'SHA256SUMS')
            $replacedDigest = & $digestOf (Join-Path $replaced 'release-manifest.json')
            $env:CHECK_BEFORE = $replaced
            $rerun = "so the candidate's gate runs again to decide against it"
            $refusals['a baseline whose release manifest was replaced'] = @((& $check), "FAILS  Release manifest 1.2.0's release manifest was decided against 1.1.0, whose release manifest is $baselineDigest, where its baseline is now 1.1.0, whose release manifest is $replacedDigest, $rerun")
            $env:CHECK_BEFORE = $before
            $env:CHECK_PACKAGES = & $variant 'decided-against-1.0.0' { param($Folder) [System.IO.File]::WriteAllText((Join-Path $Folder 'release-manifest.json'), (& $manifestOf '1.2.0' $commit $listed ([ordered]@{ version = '1.0.0'; manifest = "sha256:$('c' * 64)" }))) }
            $env:CHECK_RECORD = & $recordOf $env:CHECK_PACKAGES
            $refusals['a release below it since its release manifest was decided'] = @((& $check), "FAILS  Release manifest 1.2.0's release manifest was decided against 1.0.0, whose release manifest is sha256:$('c' * 64), where its baseline is now 1.1.0, whose release manifest is $baselineDigest, $rerun")
            $env:CHECK_PACKAGES = & $variant 'decided-against-none' { param($Folder) [System.IO.File]::WriteAllText((Join-Path $Folder 'release-manifest.json'), (& $manifestOf '1.2.0' $commit $listed $null)) }
            $env:CHECK_RECORD = & $recordOf $env:CHECK_PACKAGES
            $refusals['a release manifest decided where no release was below it'] = @((& $check), "FAILS  Release manifest 1.2.0's release manifest was decided against no release, where its baseline is now 1.1.0, whose release manifest is $baselineDigest, $rerun")
            $env:CHECK_PACKAGES = $packages
            $env:CHECK_RECORD = $record

            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), "{ `"packageVersioning`": `"individual`" }`n")
            $toolingVersion = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
            $refusals['a dev-workflows.json the check can''t read'] = @((& $check), "FAILS  Release manifest The release check can't read where the project publishes its packages: sample-org/sample's dev-workflows.json sets packageVersioning, which Dev-Workflows $toolingVersion doesn't take: every project's packages carry versions of their own. Remove packageVersioning from the file.")
            Set-TestProjectFile -Path $clone -Text "{ $releaseValues }`n"

            foreach ($name in $refusals.Keys) {
                $result, $expected = $refusals[$name]
                if ($result.Code -eq 0 -or $result.Line -cne $expected) { "$name, the release check ended with $($result.Code), and read: $($result.Line)" }
            }

            $alpha = & $check -Tag 'v1.2.0-alpha.1'
            if ($alpha.Line -cne 'holds  Release manifest v1.2.0-alpha.1 is an alpha, whose release is its tag alone, so it has no release manifest') { "an alpha, the release check read: $($alpha.Line)" }

            # The release's packages, attached to its GitHub release from the gate run's artifact, with notes that list the
            # packages it publishes and the one it no longer lists, and published from the folder they're saved in. A
            # GitHub release created elsewhere, with nothing attached, takes the same notes. A release whose baseline changed
            # since its release check is refused before anything is attached, its GitHub release left as it was, and so is
            # one whose digests an upload left unfinished, as the release check refuses it.
            $runs = [ordered]@{}
            $stale = 'a release whose baseline changed since its release check'
            $interrupted = 'a release whose digests an upload left unfinished'
            $publishesNone = 'a release that publishes no package'
            $refusedUnfinished = "The GitHub release v1.2.0 holds files the release can't keep: SHA256SUMS, which an upload left unfinished. Remove them from the GitHub release, and run the release again"

            foreach ($attempt in 'a release the workflow creates', 'a release created elsewhere', $stale, $interrupted, $publishesNone) {
                $assets = Join-Path $repository.Directory "assets-$($runs.Count)"
                $null = New-Item -ItemType Directory -Path $assets
                $global:IndividualRelease = @{ Created = $attempt -cne 'a release the workflow creates'; Notes = ''; Edited = ''; Gate = $packages; Before = $before; Assets = $assets; Ids = @{}; Next = 0; Open = @(); Token = '' }

                if ($attempt -ceq $stale) {
                    $global:IndividualRelease.Before = $replaced
                    [System.IO.File]::WriteAllText((Join-Path $assets 'notes.txt'), "a note`n")
                    $global:IndividualRelease.Ids['notes.txt'] = 99
                }

                if ($attempt -ceq $publishesNone) {
                    $global:IndividualRelease.Gate = $none
                }

                if ($attempt -ceq $interrupted) {
                    $global:IndividualRelease.Open = @('SHA256SUMS')

                    foreach ($file in Get-ChildItem -LiteralPath $runs['a release the workflow creates'].Assets -File) {
                        Copy-Item -LiteralPath $file.FullName -Destination $assets
                        $global:IndividualRelease.Ids[$file.Name] = 90 + $global:IndividualRelease.Ids.Count
                    }
                }

                function global:gh {
                    $global:LASTEXITCODE = 0
                    $state = $global:IndividualRelease
                    if ($state.Token -and $env:GH_TOKEN -cne $state.Token) { $global:LASTEXITCODE = 4; return 'gh: To use GitHub CLI in a GitHub Actions workflow, set the GH_TOKEN environment variable.' }
                    $after = { param([object[]] $List, [string] $Name) $List[[array]::IndexOf($List, $Name) + 1] }

                    if ($args[0] -ceq 'api' -and "$($args[1])" -ceq 'repos/sample-org/sample/git/matching-refs/tags') { return 'refs/tags/v1.1.0', 'refs/tags/v1.2.0' }

                    if ($args[0] -ceq 'api' -and "$($args[1])" -like '*/releases/tags/*') {
                        $folder = if ("$($args[1])" -like '*/v1.1.0') { $state.Before } elseif ($state.Created) { $state.Assets } else { $global:LASTEXITCODE = 1; return 'gh: Not Found (HTTP 404)' }
                        $open = @(if ($folder -ceq $state.Assets) { $state.Open })
                        return @{ assets = @(Get-ChildItem -LiteralPath $folder -File | Sort-Object -Property Name | ForEach-Object { @{ id = $state.Ids[$_.Name]; name = $_.Name; state = $(if ($open -ccontains $_.Name) { 'open' } else { 'uploaded' }) } }) } | ConvertTo-Json -Depth 5 -Compress
                    }

                    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
                        $target = & $after $args '--dir'
                        $null = New-Item -ItemType Directory -Force -Path $target
                        Copy-Item -Path (Join-Path $state.Gate '*') -Destination $target
                        return
                    }

                    if ($args[0] -ceq 'release' -and $args[1] -ceq 'create') { $state.Created = $true; $state.Notes = & $after $args '--notes'; return }
                    if ($args[0] -ceq 'release' -and $args[1] -ceq 'edit') { $state.Edited = & $after $args '--notes'; return }

                    if ($args[0] -ceq 'release' -and $args[1] -ceq 'upload') {
                        foreach ($file in @($args | Select-Object -Skip 5)) {
                            Copy-Item -LiteralPath $file -Destination $state.Assets
                            $state.Next++
                            $state.Ids[(Split-Path -Leaf $file)] = $state.Next
                        }

                        return
                    }

                    if ($args[0] -ceq 'release' -and $args[1] -ceq 'download') {
                        $folder = if ($args[2] -ceq 'v1.1.0') { $state.Before } else { $state.Assets }
                        $target = & $after $args '--dir'
                        $patterns = @(for ($index = 0; $index -lt $args.Count; $index++) { if ($args[$index] -ceq '--pattern') { $args[$index + 1] } })
                        if ($patterns.Count -eq 0) { $patterns = @('*') }
                        $null = New-Item -ItemType Directory -Force -Path $target
                        foreach ($pattern in $patterns) { Copy-Item -Path (Join-Path $folder $pattern) -Destination $target -Force }
                        return
                    }

                    $global:LASTEXITCODE = 1
                    "the stand-in has no answer for gh $($args -join ' ')"
                }

                $release = Join-Path $repository.Directory "release-$($runs.Count)"
                $pushed = ''
                Push-Location -LiteralPath $clone

                try {
                    Enable-TestRegistry -Publishing
                    $refusal = try { & $saveScript -Repository sample-org/sample -Tag v1.2.0 -GateRunId 31 -PackagesArtifact packages -Directory $release -Name Sample 6>$null; '' } catch { $_.Exception.Message }

                    if ($attempt -ceq $stale) {
                        $changed = "1.2.0's release manifest was decided against 1.1.0, whose release manifest is $baselineDigest, where its baseline is now 1.1.0, whose release manifest is $replacedDigest, $rerun."
                        if ($refusal -cne $changed) { "$attempt, the release's packages were refused as: $refusal" }
                        continue
                    }

                    if ($attempt -ceq $interrupted) {
                        if ($refusal -cne "$refusedUnfinished.") { "$attempt, the release's packages were refused as: $refusal" }
                        continue
                    }

                    if ($refusal) { "$attempt, the release's packages weren't saved: $refusal" }

                    # The release publishes the package it lists at nuget.org, and checks its complete set at nuget.org and
                    # the npm registry: that package, and the two its release manifest carries forward, taken from 1.1.0's
                    # GitHub release. A carried-forward package a destination lacks fails the run, and the next run, once
                    # the destination holds it, publishes nothing again.
                    # publish-packages reads the carried-forward packages' GitHub releases with the github-token input's
                    # token, which its step keeps from the environment, and leaves the environment as it found it.
                    $global:IndividualRelease.Token = 'gh-token'
                    $publish = { try { (& $publishScript -Directory $release -Destinations 'https://api.nuget.org/v3/index.json https://registry.npmjs.org/' -NuGetApiKey sample-key -GitHubToken gh-token -Repository sample-org/sample -Workspace $clone 6>&1 | ForEach-Object { "$_" }) -join ' | ' } catch { "Refused: $($_.Exception.Message)" } finally { if ($env:GH_TOKEN) { "the publication left GH_TOKEN in the environment" } } }
                    Add-TestRegistryPackage -Destination https://registry.npmjs.org/ -Id '@sample/web' -Version '1.1.0' -Path (Join-Path $before 'sample-web-1.1.0.tgz')

                    if ($attempt -ceq 'a release the workflow creates') {
                        $withoutToken = try { $null = & $publishScript -Directory $release -Destinations 'https://api.nuget.org/v3/index.json https://registry.npmjs.org/' -NuGetApiKey sample-key -GitHubToken '' -Repository sample-org/sample -Workspace $clone 6>$null; 'published' } catch { $_.Exception.Message }
                        if ($withoutToken -cne 'The github-token input, which reads the GitHub releases of the packages the release carries forward, is empty.') { "the publication of $attempt without a GitHub token gave: $withoutToken" }
                        $unmanifested = Join-Path $repository.Directory 'release-unmanifested'
                        Copy-Item -LiteralPath $release -Destination $unmanifested -Recurse
                        Remove-Item -LiteralPath (Join-Path $unmanifested 'release-manifest.json')
                        $sums = Join-Path $unmanifested 'SHA256SUMS'
                        [System.IO.File]::WriteAllText($sums, ((@([System.IO.File]::ReadAllLines($sums)) | Where-Object { $_ -notlike '*release-manifest.json' }) -join "`n") + "`n")
                        $withoutManifest = try { $null = & $publishScript -Directory $unmanifested -Destinations 'https://api.nuget.org/v3/index.json https://registry.npmjs.org/' -NuGetApiKey sample-key -GitHubToken gh-token -Repository sample-org/sample -Workspace $clone 6>$null; 'published' } catch { $_.Exception.Message }
                        if ($withoutManifest -cne "$unmanifested holds no release manifest, which a release with packages has. The full gate writes it where each pack job runs actions/comparison-pass and packs through its module, and the job that gathers the packages runs actions/release-manifest.") { "the publication of $attempt without a release manifest gave: $withoutManifest" }
                        Remove-Item -LiteralPath $unmanifested -Recurse -Force
                        $published = & $publish
                        if ($published -cne "Refused: The release isn't published as it has to be: https://api.nuget.org/v3/index.json lacks Sample.Core 1.1.0.") { "the publication of $attempt, with nuget.org lacking Sample.Core 1.1.0, gave: $published" }
                    }

                    Add-TestRegistryPackage -Destination https://api.nuget.org/v3/index.json -Id 'Sample.Core' -Version '1.1.0' -Path (Join-Path $before 'Sample.Core.1.1.0.nupkg')
                    if ($attempt -ceq $publishesNone) { Add-TestRegistryPackage -Destination https://api.nuget.org/v3/index.json -Id 'Sample.Charts' -Version '1.1.0' -Path (Join-Path $before 'Sample.Charts.1.1.0.nupkg') }
                    $published = & $publish
                    $holds = "https://api.nuget.org/v3/index.json holds each of the release's 2 NuGet packages with the release's content | the npm registry holds the release's npm package with the release's content"
                    $wanted = if ($attempt -ceq 'a release the workflow creates') { "https://api.nuget.org/v3/index.json already holds Sample.Charts 1.2.0 | $holds" } elseif ($attempt -ceq $publishesNone) { $holds } else { "Pushed Sample.Charts 1.2.0 to https://api.nuget.org/v3/index.json | $holds" }
                    if ($published -cne $wanted) { "the publication of $attempt gave: $published" }
                    $pushed = @($global:TestRegistry.Calls | Where-Object { $_ -clike 'dotnet nuget push *' -or $_ -clike 'npm publish *' } | ForEach-Object { $_ -replace ' --(source|api-key) \S+| --skip-duplicate', '' }) -join ', '
                }
                finally {
                    Pop-Location
                    Disable-TestRegistry
                    Remove-Item -Path Function:\gh
                    $runs[$attempt] = @{ Notes = $global:IndividualRelease.Notes; Edited = $global:IndividualRelease.Edited; Pushed = $pushed; Assets = $assets }
                    Remove-Variable -Scope Global -Name IndividualRelease
                }
            }

            $expectedNotes = @(
                '<!-- dev-workflows:notes -->'
                'What Sample 1.2.0 changed is in the [changelog](https://github.com/sample-org/sample/blob/v1.2.0/CHANGELOG.md).', ''
                'The packages it publishes:', '', '| Package | Version |', '| --- | --- |', '| Sample.Charts | 1.2.0 |', ''
                'It carries every other package it lists forward, at the version its release manifest gives.', ''
                'It no longer lists Sample.Old, which 1.1.0 listed.'
                '<!-- /dev-workflows:notes -->'
            ) -join "`n"

            $run = $runs[$stale]
            $attached = @(Get-ChildItem -LiteralPath $run.Assets -File | ForEach-Object Name) -join ', '
            if ($run.Notes -or $run.Edited -or $run.Pushed -or $attached -cne 'notes.txt') { "$stale, the GitHub release was changed: notes $($run.Notes)$($run.Edited), pushed $($run.Pushed), attached $attached" }
            $run = $runs[$interrupted]
            $attached = @(Get-ChildItem -LiteralPath $run.Assets -File | ForEach-Object Name | Sort-Object) -join ', '
            if ($run.Notes -or $run.Edited -or $run.Pushed -or $attached -cne 'release-manifest.json, Sample.Charts.1.2.0.nupkg, SHA256SUMS') { "$interrupted, the GitHub release was changed: notes $($run.Notes)$($run.Edited), pushed $($run.Pushed), attached $attached" }

            # A release that publishes no package attaches its release manifest alone, with notes that say so, and pushes
            # nothing.
            $run = $runs[$publishesNone]
            $noneNotes = @(
                '<!-- dev-workflows:notes -->'
                'What Sample 1.2.0 changed is in the [changelog](https://github.com/sample-org/sample/blob/v1.2.0/CHANGELOG.md).', ''
                'It publishes no package, and carries every package it lists forward, at the version its release manifest gives.', ''
                'It no longer lists Sample.Old, which 1.1.0 listed.'
                '<!-- /dev-workflows:notes -->'
            ) -join "`n"
            $attached = @(Get-ChildItem -LiteralPath $run.Assets -File | ForEach-Object Name | Sort-Object) -join ', '
            if ($run.Edited -cne $noneNotes -or $run.Notes -or $run.Pushed -or $attached -cne 'release-manifest.json, SHA256SUMS') { "$publishesNone, the GitHub release's notes were edited to:`n$($run.Edited)`nand it pushed '$($run.Pushed)' and attached $attached" }

            foreach ($attempt in @($runs.Keys | Where-Object { $_ -cne $stale -and $_ -cne $interrupted -and $_ -cne $publishesNone })) {
                $run = $runs[$attempt]
                $written = if ($attempt -ceq 'a release the workflow creates') { $run.Notes } else { $run.Edited }
                if ($written -cne $expectedNotes -or ($run.Notes -and $run.Edited)) { "$attempt, the GitHub release's notes were created as:`n$($run.Notes)`nand edited to:`n$($run.Edited)" }
                if ($run.Pushed -cne 'dotnet nuget push Sample.Charts.1.2.0.nupkg') { "$attempt, the publication pushed $($run.Pushed)" }
                $attached = @(Get-ChildItem -LiteralPath $run.Assets -File | ForEach-Object Name | Sort-Object) -join ', '
                if ($attached -cne 'release-manifest.json, Sample.Charts.1.2.0.nupkg, SHA256SUMS') { "$attempt, the release attached $attached" }
            }

            # A later run of the release check reads the packages the GitHub release holds, held to their digests and to the
            # gate's record, and refuses those that don't match either.
            $assets = $runs['a release the workflow creates'].Assets
            $env:CHECK_ATTACHED = $assets
            $heldAttached = "holds  Release manifest $listing, and its baseline was held when its packages were attached"
            $result = & $check
            if ($result.Code -ne 0 -or $result.Line -cne $heldAttached) { "with the packages attached, the release check ended with $($result.Code), and read: $($result.Line)" }
            # Once its packages are attached, the publication goes on from them, even where its baseline changed since.
            $env:CHECK_BEFORE = $replaced
            $result = & $check
            if ($result.Code -ne 0 -or $result.Line -cne $heldAttached) { "with the packages attached and the baseline changed since, the release check ended with $($result.Code), and read: $($result.Line)" }
            $env:CHECK_BEFORE = $before
            # The release check refuses the GitHub release whose digests an upload left unfinished as release-packages
            # refuses it.
            $env:CHECK_ATTACHED = $runs[$interrupted].Assets
            $env:CHECK_OPEN = 'SHA256SUMS'
            $result = & $check
            if ($result.Code -eq 0 -or $result.Packages -cne "FAILS  Packages $refusedUnfinished") { "$interrupted, the release check ended with $($result.Code), and read: $($result.Packages)" }
            $env:CHECK_ATTACHED = $assets
            $env:CHECK_OPEN = ''
            $attachedRefusals = [ordered]@{}
            $env:CHECK_ATTACHED = Join-Path $repository.Directory 'assets-altered'
            Copy-Item -LiteralPath $assets -Destination $env:CHECK_ATTACHED -Recurse
            [System.IO.File]::AppendAllText((Join-Path $env:CHECK_ATTACHED 'Sample.Charts.1.2.0.nupkg'), 'altered')
            $attachedRefusals['an attached package altered'] = @((& $check), "FAILS  Release manifest The packages attached to v1.2.0 don't match their digests: Sample.Charts.1.2.0.nupkg doesn't match its digest.")
            $env:CHECK_ATTACHED = Join-Path $repository.Directory 'assets-added'
            Copy-Item -LiteralPath $assets -Destination $env:CHECK_ATTACHED -Recurse
            [System.IO.File]::WriteAllText((Join-Path $env:CHECK_ATTACHED 'notes.txt'), "a note`n")
            Remove-Item -LiteralPath (Join-Path $env:CHECK_ATTACHED 'SHA256SUMS')
            New-DigestFile -Directory $env:CHECK_ATTACHED -Path (Join-Path $env:CHECK_ATTACHED 'SHA256SUMS')
            $attachedRefusals['a file attached with its digest, which the record doesn''t name'] = @((& $check), "FAILS  Release manifest the run holds notes.txt, which the record doesn't name")

            foreach ($name in $attachedRefusals.Keys) {
                $result, $expected = $attachedRefusals[$name]
                if ($result.Code -eq 0 -or $result.Line -cne $expected) { "$name, the release check ended with $($result.Code), and read: $($result.Line)" }
            }
        }
        finally {
            foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }
    }

    'the release manifest''s step merges the decisions the pack jobs kept beside the packages, and writes nothing where no pack job decided' = {
        $step = Read-TestActionStep -Action 'release-manifest' -Step 'Write the release manifest'

        if (-not $step.Command -or $step.Environment.Count -eq 0 -or $step.Id -cne 'manifest') { "the step manifest, its run line or its environment wasn't found in action.yml: $($step.Id) $($step.Command)" }

        # The pack job's decisions, as the download step puts each artifact in a folder of its name, and its package.
        $workspace = Join-Path $scratch 'manifest-step'
        $temporary = Join-Path $scratch 'manifest-step-temp'
        $downloaded = @($step.Lines | ForEach-Object { if ($_ -match '^        path: \$\{\{ runner\.temp \}\}(/\S+)$') { [System.IO.Path]::GetFullPath($temporary + $Matches[1]) } })

        if ($downloaded.Count -ne 1) {
            return "the action downloads the decisions to $($downloaded -join ', ')"
        }

        $packages = Join-Path $workspace 'packages'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $downloaded[0] 'package-decisions-pack'), $packages
        [System.IO.File]::WriteAllText((Join-Path $downloaded[0] 'package-decisions-pack' 'package-decisions.json'), "{ `"version`": `"1.2.0`", `"baseline`": null, `"algorithm`": 2, `"packages`": [ { `"ecosystem`": `"NuGet`", `"id`": `"Sample.Core`", `"version`": `"1.2.0`", `"reason`": `"first`", `"published`": true, `"fingerprint`": `"sha256:$('a' * 64)`", `"declaredPins`": [] } ] }")
        $null = New-TestNuGetPackage -Directory $packages -Id 'Sample.Core' -Version '1.2.0'
        $commit = '0123456789abcdef0123456789abcdef01234567'
        $given = @{ commit = $commit; packages = 'packages' }
        $outputPath = Join-Path $temporary 'outputs'
        # Runs the step in a PowerShell of its own, as the runner runs it, and returns its exit code, its output and the
        # step outputs it wrote.
        $run = {
            Remove-Item -LiteralPath $outputPath -ErrorAction Ignore
            $variables = @{ GITHUB_ACTION_PATH = Join-Path $root 'actions' 'release-manifest'; GITHUB_WORKSPACE = $workspace; GITHUB_REPOSITORY = 'sample-org/sample'; GITHUB_OUTPUT = $outputPath; GITHUB_STEP_SUMMARY = $null; RUNNER_TEMP = $temporary }
            foreach ($name in $step.Environment.Keys) { $variables[$name] = Expand-TestActionText -Text $step.Environment[$name] -Given $given -Defaults $step.Defaults }
            $saved = @{}
            foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $variables[$name]) }

            try {
                $output = (& $pwsh -NoProfile -NonInteractive -WorkingDirectory $workspace -Command "try { $($step.Command) } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
                $code = $LASTEXITCODE
            }
            finally {
                foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }

            $values = @{}
            if (Test-Path -LiteralPath $outputPath) { foreach ($line in [System.IO.File]::ReadAllLines($outputPath)) { $key, $value = $line -split '=', 2; $values[$key] = $value } }
            [pscustomobject]@{ Code = $code; Output = $output; Values = $values }
        }

        $result = & $run
        $written = Join-Path $packages 'release-manifest.json'

        if ($result.Code -ne 0) { "the step failed: $($result.Output)" }
        else {
            # Each of the step's outputs the action reads is one the step writes.
            foreach ($match in [regex]::Matches(($step.Lines -join "`n"), '\$\{\{\s*steps\.manifest\.outputs\.([a-z]+)\s*\}\}')) {
                if (-not $result.Values.ContainsKey($match.Groups[1].Value)) { "the action reads the step's output $($match.Groups[1].Value), which the step doesn't write" }
            }

            if ($result.Values['manifest'] -cne $written -or -not (Test-Path -LiteralPath $written -PathType Leaf)) { "the step named the release manifest $($result.Values['manifest'])" }
            else {
                $manifest = Get-Content -LiteralPath $written -Raw | ConvertFrom-Json
                if ("$($manifest.repository) $($manifest.version) $($manifest.commit) $($manifest.packages.'Sample.Core')" -cne "sample-org/sample 1.2.0 $commit 1.2.0") { "the release manifest reads $(Get-Content -LiteralPath $written -Raw)" }
            }
        }

        # Where no pack job kept decisions, the step writes no release manifest and says so.
        Remove-Item -LiteralPath $downloaded[0], $written -Recurse -Force -ErrorAction Ignore
        $result = & $run

        if ($result.Code -ne 0 -or $result.Values['manifest'] -cne '' -or -not $result.Output.Contains('No pack job kept decisions') -or (Test-Path -LiteralPath $written)) { "without decisions, the step gave $($result.Code), the release manifest '$($result.Values['manifest'])' and: $($result.Output)" }
    }

    'the comparison pass packs twice at one path, the second time as another commit of the tree, and decides each package''s version against the release before, after the earlier jobs'' decisions' = {
        $repository = New-TestRepository -Name 'comparison'
        $clone = $repository.Clone
        $comparison = Join-Path $repository.Directory 'comparison'
        $decided = Join-Path $repository.Directory 'decided'
        $zeros = "sha256:$('0' * 64)"

        # The pack command packs Sample.Core and Sample.Maps, which depends on Sample.Core, each holding its source file,
        # and a fresh value where src/leak.txt is. Core depends on Sample.Web at the version src/web.txt gives, where it's
        # there, and each holds the version VERSION declares where src/carried.txt is. It notes the folder, the commit,
        # the branch and the properties each build ran with, whether its checkout was fresh, as a marker it leaves shows,
        # and the token it sees.
        $pack = @'
$ErrorActionPreference = 'Stop'
foreach ($id in 'Sample.Core', 'Sample.Maps') {
    $archive = [System.IO.Compression.ZipFile]::Open((Join-Path $env:PACKAGES_DIRECTORY "$id.$env:PACKAGE_VERSION.nupkg"), 'Create')
    try {
        $dependencies = @(if ($id -ceq 'Sample.Maps') { "<dependency id=`"Sample.Core`" version=`"$env:PACKAGE_VERSION`" />" } elseif (Test-Path -LiteralPath 'src/web.txt') { "<dependency id=`"Sample.Web`" version=`"$((Get-Content -LiteralPath 'src/web.txt' -Raw).Trim())`" />" })
        $dependency = if ($dependencies) { "<dependencies><group>$($dependencies -join '')</group></dependencies>" } else { '' }
        $nuspec = "<?xml version=`"1.0`"?><package xmlns=`"http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd`"><metadata><id>$id</id><version>$env:PACKAGE_VERSION</version>$dependency</metadata></package>"
        $content = (Get-Content -LiteralPath (Join-Path 'src' "$id.txt") -Raw) + $(if (Test-Path -LiteralPath 'src/leak.txt') { [guid]::NewGuid() } else { '' })
        $entries = @{ "$id.nuspec" = $nuspec; "lib/$id.txt" = $content }
        if (Test-Path -LiteralPath 'src/carried.txt') { $entries['lib/version.txt'] = (Get-Content -LiteralPath 'VERSION' -Raw).Trim() }
        foreach ($entry in $entries.GetEnumerator()) {
            $writer = [System.IO.StreamWriter]::new($archive.CreateEntry($entry.Key).Open())
            $writer.Write($entry.Value)
            $writer.Dispose()
        }
    }
    finally {
        $archive.Dispose()
    }
}
$fresh = -not (Test-Path -LiteralPath 'marker.txt')
[System.IO.File]::WriteAllText((Join-Path (Get-Location).Path 'marker.txt'), 'built')
$note = "$((Get-Location).Path)|$(git rev-parse HEAD)|$(git rev-parse --abbrev-ref HEAD)|$env:PACKAGE_PROPERTIES|$fresh|$env:GH_TOKEN"
[System.IO.File]::WriteAllText((Join-Path $env:PACKAGES_DIRECTORY 'build.txt'), $note)
'@
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'src')
        [System.IO.File]::WriteAllText((Join-Path $clone 'pack.ps1'), $pack)
        [System.IO.File]::WriteAllText((Join-Path $clone 'src' 'Sample.Core.txt'), 'core')
        [System.IO.File]::WriteAllText((Join-Path $clone 'src' 'Sample.Maps.txt'), 'maps')
        [System.IO.File]::WriteAllText((Join-Path $clone 'VERSION'), "1.2.0`n")
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'pack.ps1', 'src', 'VERSION'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: pack the samples'
        $commit = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'

        # Runs the pass in the clone, or the checkout given, with gh answering the tags from $global:PassTags and each GitHub release's release
        # manifest from $global:PassReleases, keeps what it wrote to the host in $global:PassSaid, and returns its outputs,
        # or what it refused with.
        $pass = {
            param([string] $Commit = $commit, [string] $VersionCommand = '(Get-Content VERSION -Raw).Trim()', [string] $PackCommand = './pack.ps1', [string] $Earlier = '', [string] $Checkout = $clone)

            $outputPath = Join-Path $repository.Directory "outputs-$([guid]::NewGuid().ToString('N'))"
            $saved = @{ GITHUB_OUTPUT = $env:GITHUB_OUTPUT; GITHUB_STEP_SUMMARY = $env:GITHUB_STEP_SUMMARY }
            $env:GITHUB_OUTPUT = $outputPath
            $env:GITHUB_STEP_SUMMARY = $null
            Push-Location -LiteralPath $Checkout
            # A preference that would stop the pass at a native command's failure, where git's exit codes are its to read.
            $nativeErrorAction = $global:PSNativeCommandUseErrorActionPreference
            $global:PSNativeCommandUseErrorActionPreference = $true

            try {
                $global:PassSaid = @()
                $global:PassSaid = @(& (Join-Path $root 'actions' 'comparison-pass' 'Invoke-ComparisonPass.ps1') -Commit $Commit -VersionCommand $VersionCommand -PackCommand $PackCommand -Earlier $Earlier -Repository 'sample-org/sample' -Directory $decided -Comparison $comparison 6>&1 | ForEach-Object { "$_" })
                $values = [ordered]@{}
                foreach ($line in [System.IO.File]::ReadAllLines($outputPath)) { $key, $value = $line -split '=', 2; $values[$key] = $value }
                $values
            }
            catch {
                "Refused: $($_.Exception.Message)"
            }
            finally {
                $global:PSNativeCommandUseErrorActionPreference = $nativeErrorAction
                Pop-Location
                foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }
        }
        # A release manifest of the sample's packages, each at a version and a fingerprint.
        $releaseOf = {
            param([string] $Version, [System.Collections.IDictionary] $Packages, [int] $Algorithm = 2)

            $versions = [ordered]@{}
            $fingerprints = [ordered]@{}
            foreach ($id in $Packages.Keys) { $versions[$id] = $Packages[$id][0]; $fingerprints[$id] = $Packages[$id][1] }
            $text = ([ordered]@{ manifest = 1; repository = 'sample-org/sample'; version = $Version; baseline = $null; packages = $versions; fingerprints = [ordered]@{ algorithm = $Algorithm; packages = $fingerprints } } | ConvertTo-Json -Depth 5) + "`n"
            @{ 'release-manifest.json' = $text; 'SHA256SUMS' = "$([Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant())  release-manifest.json`n" }
        }
        # The digest a release manifest records for a stand-in release's release manifest.
        $manifestDigestOf = { param([string] $Version) "sha256:$([Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($global:PassReleases[$Version]['release-manifest.json']))).ToLowerInvariant())" }
        $read = { param([string] $Name) Get-Content -LiteralPath (Join-Path $decided $Name) -Raw | ConvertFrom-Json }
        $decisionsOf = { @((& $read 'package-decisions.json').packages | ForEach-Object { "$($_.id) $($_.version) $($_.reason)" }) -join ', ' }
        $versionsOf = { @((& $read 'package-versions.json').packages.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ', ' }
        $global:PassTags = @()
        $global:PassReleases = @{}
        $global:PassSaid = @()

        function global:gh {
            $global:LASTEXITCODE = 0
            $path = "$($args[1])"

            if ($args[0] -ceq 'api' -and $path -ceq 'repos/sample-org/sample/git/matching-refs/tags') { return @($global:PassTags | ForEach-Object { "refs/tags/v$_" }) }
            if ($args[0] -ceq 'api' -and $path -match '^repos/sample-org/sample/releases/tags/v(.+)$' -and $global:PassReleases.ContainsKey($Matches[1])) { return '{"assets":[{"name":"release-manifest.json","state":"uploaded"},{"name":"SHA256SUMS","state":"uploaded"}]}' }
            if ($args[0] -ceq 'api' -and $path -like 'repos/*/releases/tags/*') { $global:LASTEXITCODE = 1; return 'gh: Not Found (HTTP 404)' }

            if ($args[0] -ceq 'release' -and $args[1] -ceq 'download' -and $global:PassReleases.ContainsKey("$($args[2])".TrimStart('v'))) {
                $target = $args[[array]::IndexOf($args, '--dir') + 1]
                $files = $global:PassReleases["$($args[2])".TrimStart('v')]
                foreach ($name in $files.Keys) { [System.IO.File]::WriteAllText((Join-Path $target $name), $files[$name]) }
                return
            }

            $global:LASTEXITCODE = 1
            "the stand-in has no answer for gh $($args -join ' ')"
        }

        $savedBuild = @{ PACKAGES_DIRECTORY = $env:PACKAGES_DIRECTORY; PACKAGE_PROPERTIES = $env:PACKAGE_PROPERTIES; PACKAGE_VERSION = $env:PACKAGE_VERSION; GH_TOKEN = $env:GH_TOKEN }
        $env:PACKAGES_DIRECTORY = 'kept'
        $env:PACKAGE_PROPERTIES = $null
        $env:PACKAGE_VERSION = $null
        $env:GH_TOKEN = 'secret'

        try {
            # The first release with a release manifest: no release before it. The version command and the
            # pack command each end with an exit, as a step's script may, and neither sees the token.
            $outputs = & $pass -VersionCommand 'if ($env:GH_TOKEN) { exit 5 }; (Get-Content VERSION -Raw).Trim(); exit 0' -PackCommand './pack.ps1; exit $LASTEXITCODE'
            if ($outputs -is [string]) { "the first release was refused: $outputs" }
            else {
                if ("$($outputs.Keys -join ',')|$($outputs['decisions'])|$($outputs['versions'])" -cne "decisions,versions,module|$(Join-Path $decided 'package-decisions.json')|$(Join-Path $decided 'package-versions.json')") { "the first release's outputs were $($outputs | ConvertTo-Json -Compress)" }
                if ($outputs['module'] -cne [System.IO.Path]::GetFullPath((Join-Path $root 'modules' 'Dev-Workflows.psd1'))) { "the pass named the module $($outputs['module'])" }
                $decisions = & $decisionsOf
                if ($decisions -cne 'Sample.Core 1.2.0 first, Sample.Maps 1.2.0 first') { "the first release decided $decisions" }
                $part = & $read 'package-decisions.json'
                if ("$($part.version)|$($part.baseline)" -cne '1.2.0|') { "the first release's decisions name the version and the baseline $($part.version)|$($part.baseline)" }
            }
            $source = Join-Path $repository.Directory 'dev-workflows-comparison'
            $properties = '-p:Version=0.0.0-fingerprint -p:ContinuousIntegrationBuild=true -p:EnableSourceLink=false -p:IncludeSourceRevisionInInformationalVersion=false -p:RepositoryCommit=fingerprint -p:RepositoryBranch=fingerprint'
            $first, $second = foreach ($build in 'first', 'second') { , ([System.IO.File]::ReadAllText((Join-Path $comparison $build 'build.txt')) -split '\|') }
            if ("$($first[0])|$($first[1])|$($first[2])|$($first[3])" -cne "$source|$commit|HEAD|$properties") { "the first build ran as $($first -join '|')" }
            if ($second[0] -cne $source -or $second[1] -ceq $commit -or $second[2] -cne 'dev-workflows/comparison' -or $second[3] -cne $properties) { "the second build ran as $($second -join '|')" }
            elseif ((Invoke-TestGit -Path $clone -Arguments 'rev-parse', "$($second[1])^{tree}", "$($second[1])^") -cne ((Invoke-TestGit -Path $clone -Arguments 'rev-parse', "$commit^{tree}"), $commit -join "`n")) { 'the second build''s commit isn''t a child of the commit with its tree' }
            if ("$($first[4])|$($second[4])|$($first[5])|$($second[5])" -cne 'True|True||') { "the builds' checkouts were fresh as $($first[4]) and $($second[4]), and they saw the tokens '$($first[5])' and '$($second[5])'" }
            $worktrees = @((Invoke-TestGit -Path $clone -Arguments 'worktree', 'list', '--porcelain') -split "`n" | Where-Object { $_ -like 'worktree *' }).Count
            $branches = Invoke-TestGit -Path $clone -Arguments 'branch', '--list', 'dev-workflows/*'
            if ($worktrees -ne 1 -or $branches) { "the pass left $worktrees worktrees and the branches '$branches'" }
            if ("$env:PACKAGES_DIRECTORY|$env:PACKAGE_PROPERTIES|$env:PACKAGE_VERSION" -cne 'kept||') { "the pass left the build's variables as $env:PACKAGES_DIRECTORY|$env:PACKAGE_PROPERTIES|$env:PACKAGE_VERSION" }
            $fingerprints = @{}
            foreach ($package in (& $read 'package-decisions.json').packages) { $fingerprints[$package.id] = $package.fingerprint }

            # A build that reads a repository checked out beside the project reads it beside the pass's checkout too.
            $sibling = Join-Path $repository.Directory 'sibling'
            $null = New-Item -ItemType Directory -Path $sibling
            [System.IO.File]::WriteAllText((Join-Path $sibling 'shared.txt'), 'shared')
            $outputs = & $pass -PackCommand "if (-not (Test-Path -LiteralPath '../sibling/shared.txt')) { throw 'the repository beside the checkout is missing' }; ./pack.ps1"
            if ($outputs -is [string]) { "a build that reads a repository beside the checkout was refused: $outputs" }
            Remove-Item -LiteralPath $sibling -Recurse -Force

            # A folder at the builds' path that isn't a worktree of the checkout is left as it is, and the pass refused,
            # where a worktree an earlier pass left there is removed.
            $null = New-Item -ItemType Directory -Path $source
            [System.IO.File]::WriteAllText((Join-Path $source 'kept.txt'), 'kept')
            $outputs = & $pass
            if ($outputs -cne "Refused: $source, where the comparison pass builds, holds something other than a worktree of $clone, which the pass leaves as it is.") { "a folder at the builds' path gave: $outputs" }
            if (-not (Test-Path -LiteralPath (Join-Path $source 'kept.txt'))) { 'the pass removed a folder at the builds'' path that isn''t a worktree of the checkout' }
            Remove-Item -LiteralPath $source -Recurse -Force
            $null = Invoke-TestGit -Path $clone -Arguments 'worktree', 'add', '--quiet', '--detach', $source, $commit
            $outputs = & $pass
            if ($outputs -is [string]) { "a worktree an earlier pass left at the builds' path was refused: $outputs" }

            # A folder inside the checkout is refused, since the pass reads dev-workflows.json from the checkout's top.
            $outputs = & $pass -Checkout (Join-Path $clone 'src')
            if ($outputs -cne "Refused: The comparison pass reads dev-workflows.json from the top of the repository's checkout, and $(Join-Path $clone 'src') is a folder inside one.") { "a folder inside the checkout gave: $outputs" }

            # A checkout at the builds' own path is refused, and left as it is.
            $named = Join-Path $repository.Directory 'named' 'dev-workflows-comparison'
            $null = Invoke-TestGit -Path $repository.Directory -Arguments 'clone', '--quiet', $clone, $named
            $outputs = & $pass -Checkout $named
            if ($outputs -cne "Refused: The checkout is at $named, where the comparison pass builds beside it; check the repository out at another path.") { "a checkout at the builds' path gave: $outputs" }
            if (-not (Test-Path -LiteralPath (Join-Path $named 'pack.ps1'))) { 'the pass removed a checkout at the builds'' path' }
            Remove-Item -LiteralPath (Join-Path $repository.Directory 'named') -Recurse -Force

            # Against 1.1.0, where Core is as it was and Maps changed, after an earlier job's decisions of the same
            # version and baseline.
            $global:PassTags = '1.0.0', '1.1.0', '1.3.0-alpha.1'
            $global:PassReleases['1.1.0'] = & $releaseOf '1.1.0' ([ordered]@{ 'Sample.Core' = '1.0.0', $fingerprints['Sample.Core']; 'Sample.Maps' = '1.1.0', $zeros })
            $earlier = Join-Path $repository.Directory 'earlier'
            $null = New-Item -ItemType Directory -Path (Join-Path $earlier 'web')
            [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), '{ "version": "1.2.0", "baseline": "1.1.0", "baselineManifest": "' + (& $manifestDigestOf '1.1.0') + '", "algorithm": 2, "packages": [ { "ecosystem": "npm", "id": "@sample/web", "version": "1.2.0", "reason": "new", "published": true, "fingerprint": "' + $zeros + '", "declaredPins": [] } ] }')
            $outputs = & $pass -Earlier $earlier
            if ($outputs -is [string]) { "against 1.1.0, the pass was refused: $outputs" }
            else {
                $decisions = & $decisionsOf
                if ($decisions -cne 'Sample.Core 1.0.0 unchanged, Sample.Maps 1.2.0 changed') { "against 1.1.0, the pass decided $decisions" }
                $versions = & $versionsOf
                if ($versions -cne '@sample/web=1.2.0, Sample.Core=1.0.0, Sample.Maps=1.2.0') { "against 1.1.0, the versions file lists $versions" }
                $listed = (& $read 'package-versions.json').fingerprints
                if ("$($listed.algorithm) $($listed.packages.'Sample.Core')" -cne "2 $($fingerprints['Sample.Core'])") { "against 1.1.0, the versions file's fingerprints read $($listed | ConvertTo-Json -Compress)" }
                if ((& $read 'package-decisions.json').baseline -cne '1.1.0') { 'against 1.1.0, the decisions name another baseline' }
                if ((& $read 'package-decisions.json').baselineManifest -cne (& $manifestDigestOf '1.1.0')) { "against 1.1.0, the decisions record its release manifest as $((& $read 'package-decisions.json').baselineManifest)" }
                if ((& $read 'package-decisions.json').algorithm -ne 2) { 'against 1.1.0, the decisions name another fingerprint algorithm' }
            }

            # Earlier decisions the pass can't follow.
            [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), '{ "version": "1.2.0", "baseline": "1.0.0", "algorithm": 2, "packages": [] }')
            $outputs = & $pass -Earlier $earlier
            if ($outputs -cne "Refused: The earlier pack job's decisions in $(Join-Path $earlier 'web' 'package-decisions.json') compare against '1.0.0', where this job compares against '1.1.0'.") { "earlier decisions of another baseline gave: $outputs" }
            [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), '{ "version": "1.2.0", "baseline": "1.1.0", "baselineManifest": "sha256:' + ('0' * 64) + '", "algorithm": 2, "packages": [] }')
            $outputs = & $pass -Earlier $earlier
            if ($outputs -cne "Refused: The earlier pack job's decisions in $(Join-Path $earlier 'web' 'package-decisions.json') read 1.1.0's release manifest as sha256:$('0' * 64), where this job reads it as $(& $manifestDigestOf '1.1.0').") { "earlier decisions that read another release manifest of the baseline gave: $outputs" }
            [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), '{ "version": "1.1.9", "baseline": "1.1.0", "algorithm": 2, "packages": [] }')
            $outputs = & $pass -Earlier $earlier
            if ($outputs -cne "Refused: The earlier pack job's decisions in $(Join-Path $earlier 'web' 'package-decisions.json') are of 1.1.9, where this job packs 1.2.0.") { "earlier decisions of another version gave: $outputs" }
            [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), '{ "version": "1.2.0", "baseline": "1.1.0", "algorithm": 1, "packages": [] }')
            $outputs = & $pass -Earlier $earlier
            if ($outputs -cne "Refused: The earlier pack job's decisions in $(Join-Path $earlier 'web' 'package-decisions.json') take fingerprints by the algorithm 1, where this job takes them by 2.") { "earlier decisions of another fingerprint algorithm gave: $outputs" }
            [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), '{ "version": "1.2.0", ')
            $outputs = & $pass -Earlier $earlier
            if (-not "$outputs".StartsWith("Refused: The pack job's decisions in $(Join-Path $earlier 'web' 'package-decisions.json') can't be read: ")) { "earlier decisions that aren't JSON gave: $outputs" }
            [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), '{ "version": "1.2.0", "baseline": "1.1.0", "baselineManifest": "' + (& $manifestDigestOf '1.1.0') + '", "algorithm": 2, "packages": [ { "ecosystem": "NuGet", "id": "Sample.Core", "version": "1.2.0", "reason": "changed", "published": true, "fingerprint": "' + $zeros + '", "declaredPins": [] } ] }')
            $outputs = & $pass -Earlier $earlier
            if ($outputs -cne 'Refused: An earlier pack job decided Sample.Core already.') { "a package an earlier job decided gave: $outputs" }
            $outputs = & $pass -Earlier (Join-Path $repository.Directory 'none')
            if ($outputs -cne "Refused: The folder of earlier pack jobs' decisions, $(Join-Path $repository.Directory 'none'), doesn't exist.") { "a missing folder of earlier decisions gave: $outputs" }

            # The declared version released already: the pass compares with its release, names what changed since, and
            # decides nothing. It reads no earlier job's decisions, which an earlier job keeps none of then.
            $global:PassTags = '1.1.0', '1.2.0'
            $global:PassReleases['1.2.0'] = & $releaseOf '1.2.0' ([ordered]@{ 'Sample.Core' = '1.0.0', $fingerprints['Sample.Core']; 'Sample.Maps' = '1.2.0', $zeros })
            Remove-Item -LiteralPath $decided -Recurse -Force
            $outputs = & $pass -Earlier (Join-Path $repository.Directory 'none')
            if ($outputs -is [string] -or "$($outputs['decisions'])|$($outputs['versions'])" -cne '|') { "with the version released, the pass gave $($outputs | ConvertTo-Json -Compress)" }
            if (Test-Path -LiteralPath $decided) { 'with the version released, the pass wrote decisions' }
            if ($global:PassSaid -cnotcontains '1.2.0 is released already, so the comparison pass decides nothing; changed since: Sample.Maps.') { "with the version released, the pass said: $($global:PassSaid -join ' / ')" }
            # An alpha publishes no package, so the pass compares with the release before it and decides nothing.
            $outputs = & $pass -VersionCommand "'1.3.0-alpha.1'" -Earlier (Join-Path $repository.Directory 'none')
            if ($outputs -is [string] -or "$($outputs['decisions'])|$($outputs['versions'])" -cne '|' -or (Test-Path -LiteralPath $decided)) { "with an alpha, the pass gave $($outputs | ConvertTo-Json -Compress)" }
            if ($global:PassSaid -cnotcontains '1.3.0-alpha.1 is an alpha, which publishes no package, so the comparison pass decides nothing; changed since 1.2.0: Sample.Maps.') { "with an alpha, the pass said: $($global:PassSaid -join ' / ')" }
            $global:PassReleases['1.2.0'] = & $releaseOf '1.2.0' ([ordered]@{ 'Sample.Core' = '1.0.0', $fingerprints['Sample.Core']; 'Sample.Maps' = '1.2.0', $zeros }) -Algorithm 1
            $outputs = & $pass
            if ($outputs -is [string] -or "$($outputs['decisions'])|$($outputs['versions'])" -cne '|') { "with the version released under another fingerprint algorithm, the pass gave $($outputs | ConvertTo-Json -Compress)" }
            if ($global:PassSaid -cnotcontains "1.2.0 is released already, so the comparison pass decides nothing; its release manifest's fingerprints are of algorithm 1, where the pass's are of 2, so it can't name what changed.") { "with the version released under another fingerprint algorithm, the pass said: $($global:PassSaid -join ' / ')" }

            # What the pass refuses.
            $outputs = & $pass -Commit $repository.First
            if ($outputs -cne "Refused: The workflow checked out $commit in $clone; the comparison pass is of the commit the run checks, $($repository.First).") { "another commit than the checked-out one gave: $outputs" }
            $outputs = & $pass -VersionCommand "'next'"
            if ($outputs -cne "Refused: The version command printed 'next', which isn't a version by the version rules.") { "a version command printing no version gave: $outputs" }
            $global:PassTags = @()
            $outputs = & $pass -PackCommand "./pack.ps1; if ((git rev-parse --abbrev-ref HEAD) -ceq 'dev-workflows/comparison') { & '$pwsh' -NoProfile -NonInteractive -Command 'exit 3' }"
            if ($outputs -cne "Refused: The pack command of the comparison pass's second build exited with 3.") { "a pack command failing in the second build gave: $outputs" }
            [System.IO.File]::WriteAllText((Join-Path $clone 'src' 'leak.txt'), 'leak')
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'src/leak.txt'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: leak a value into the packages'
            $leaking = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $outputs = & $pass -Commit $leaking
            if (-not "$outputs".StartsWith("Refused: The comparison pass's two builds of $leaking differ, so a package isn't reproducible or names its commit: ")) { "a build that differs each time gave: $outputs" }
            # A dependency on a package an earlier job packs, at a version other than the comparison version.
            $null = Invoke-TestGit -Path $clone -Arguments 'rm', '--quiet', '--', 'src/leak.txt'
            [System.IO.File]::WriteAllText((Join-Path $clone 'src' 'web.txt'), '1.9.9')
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'src/web.txt'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: depend on the web package'
            [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), '{ "version": "1.2.0", "baseline": null, "algorithm": 2, "packages": [ { "ecosystem": "NuGet", "id": "Sample.Web", "version": "1.2.0", "reason": "first", "published": true, "fingerprint": "' + $zeros + '", "declaredPins": [] } ] }')
            $depending = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $outputs = & $pass -Commit $depending -Earlier $earlier
            if ($outputs -cne 'Refused: Sample.Core depends on Sample.Web at 1.9.9, where a comparison build packs the same project''s packages at 0.0.0-fingerprint.') { "a dependency on an earlier job's package at another version gave: $outputs" }

            # Under a pre-release, Core pins Web exactly, which an earlier job carries forward or publishes, and Core and
            # Maps are as the baseline holds them: nothing is published while Web is carried forward, which a later job
            # can still change, and Core is published with Web, and Maps, which depends on Core, with Core.
            [System.IO.File]::WriteAllText((Join-Path $clone 'src' 'web.txt'), '[0.0.0-fingerprint]')
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-am', 'build: pin the web package exactly'
            $pinning = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'

            # A dependency on another of the project's packages, which this job doesn't pack and no earlier job's
            # decisions hold: one the baseline lists, and one at the comparison version the baseline doesn't list, such as
            # one new since.
            $global:PassTags = '1.1.0'
            $global:PassReleases['1.1.0'] = & $releaseOf '1.1.0' ([ordered]@{ 'Sample.Core' = '1.0.0', $zeros; 'Sample.Maps' = '1.1.0', $zeros; 'Sample.Web' = '1.0.0', $zeros })
            $outputs = & $pass -Commit $pinning
            if ($outputs -cne "Refused: Sample.Core depends on Sample.Web, which 1.1.0's release manifest lists, where this pack job doesn't pack it and no earlier pack job's decisions were given.") { "a dependency on a package no job holds gave: $outputs" }
            $global:PassReleases['1.1.0'] = & $releaseOf '1.1.0' ([ordered]@{ 'Sample.Core' = '1.0.0', $zeros; 'Sample.Maps' = '1.1.0', $zeros })
            $outputs = & $pass -Commit $pinning
            if ($outputs -cne 'Refused: Sample.Core depends on Sample.Web at 0.0.0-fingerprint, as on a package of its own project, where this pack job doesn''t pack it and no earlier pack job''s decisions were given.') { "a dependency at the comparison version on a package no job holds gave: $outputs" }
            Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force
            $direct = Join-Path $repository.Directory 'direct'
            $null = New-Item -ItemType Directory -Path $direct
            Invoke-ProjectCommand -Name 'The pack command' -Command './pack.ps1' -Folder $clone -Environment @{ PACKAGES_DIRECTORY = $direct; PACKAGE_VERSION = '0.0.0-fingerprint' }
            Remove-Item -LiteralPath (Join-Path $clone 'marker.txt')
            $pinned = @{}
            foreach ($package in Get-PackageFingerprint -Directory $direct -Repository 'sample-org/sample' -Version '1.2.0-preview.2' -Related 'Sample.Core', 'Sample.Maps', 'Sample.Web') { $pinned[$package.Id] = $package.Fingerprint }
            $global:PassTags = '1.2.0-preview.1'
            $global:PassReleases['1.2.0-preview.1'] = & $releaseOf '1.2.0-preview.1' ([ordered]@{ 'Sample.Core' = '1.2.0-preview.1', $pinned['Sample.Core']; 'Sample.Maps' = '1.2.0-preview.1', $pinned['Sample.Maps']; 'Sample.Web' = '1.2.0-preview.1', $zeros })
            $webDecision = { param([bool] $Published) '{ "version": "1.2.0-preview.2", "baseline": "1.2.0-preview.1", "baselineManifest": "' + (& $manifestDigestOf '1.2.0-preview.1') + '", "algorithm": 2, "packages": [ { "ecosystem": "NuGet", "id": "Sample.Web", "version": "' + $(if ($Published) { '1.2.0-preview.2' } else { '1.2.0-preview.1' }) + '", "reason": "' + $(if ($Published) { 'changed' } else { 'unchanged' }) + '", "published": ' + "$Published".ToLowerInvariant() + ', "fingerprint": "' + $zeros + '", "declaredPins": [] } ] }' }
            foreach ($published in $false, $true) {
                [System.IO.File]::WriteAllText((Join-Path $earlier 'web' 'package-decisions.json'), (& $webDecision $published))
                $outputs = & $pass -Commit $pinning -VersionCommand "'1.2.0-preview.2'" -Earlier $earlier
                $expected = if ($published) { 'Sample.Core 1.2.0-preview.2 propagated, Sample.Maps 1.2.0-preview.2 propagated' } else { 'Sample.Core 1.2.0-preview.1 unchanged, Sample.Maps 1.2.0-preview.1 unchanged' }
                if ($outputs -is [string]) { "under a pre-release, with Web published $published, the pass was refused: $outputs" }
                elseif ((& $decisionsOf) -cne $expected) { "under a pre-release, with Web published $published, the pass decided $(& $decisionsOf)" }
            }

            # Two earlier jobs that decided the same package.
            $null = New-Item -ItemType Directory -Path (Join-Path $earlier 'again')
            Copy-Item -LiteralPath (Join-Path $earlier 'web' 'package-decisions.json') -Destination (Join-Path $earlier 'again' 'package-decisions.json')
            $outputs = & $pass -Commit $pinning -VersionCommand "'1.2.0-preview.2'" -Earlier $earlier
            if ($outputs -cne "Refused: The pack jobs' decisions can't stand together: more than one pack job decided the NuGet package Sample.Web.") { "two earlier jobs deciding one package gave: $outputs" }
            Remove-Item -LiteralPath (Join-Path $earlier 'again') -Recurse -Force
            $worktrees = @((Invoke-TestGit -Path $clone -Arguments 'worktree', 'list', '--porcelain') -split "`n" | Where-Object { $_ -like 'worktree *' }).Count
            $branches = Invoke-TestGit -Path $clone -Arguments 'branch', '--list', 'dev-workflows/*'
            if ($worktrees -ne 1 -or $branches) { "the refused passes left $worktrees worktrees and the branches '$branches'" }

            # A pack command that fails, where removing its checkout fails after it: each failure is named, the build's
            # first.
            $outputs = & $pass -Commit $pinning -PackCommand "git worktree lock --reason held .; throw 'packed'"
            if (-not "$outputs".StartsWith("Refused: The pack command of the comparison pass's first build exited with 1. git worktree remove --force $source failed in $clone")) { "a pack command failing, with its checkout's removal failing after it, gave: $outputs" }
            $null = Invoke-TestGit -Path $clone -Arguments 'worktree', 'unlock', $source
            $null = Invoke-TestGit -Path $clone -Arguments 'worktree', 'remove', '--force', $source

            # A commit with submodules, which the builds would check out without them.
            [System.IO.File]::WriteAllText((Join-Path $clone '.gitmodules'), "[submodule `"lib`"]`n`tpath = lib`n`turl = https://example.invalid/lib.git`n")
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.gitmodules'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: name a submodule'
            $withModules = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $outputs = & $pass -Commit $withModules
            if ($outputs -cne "Refused: $withModules holds submodules, as its .gitmodules lists them, and the comparison pass's builds check out the commit without them, so a package built from a submodule's files would be fingerprinted without them.") { "a commit with submodules gave: $outputs" }
            $null = Invoke-TestGit -Path $clone -Arguments 'rm', '--quiet', '--', '.gitmodules'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: drop the submodule'

            # A commit whose dev-workflows.json names a setting an earlier release took and this one doesn't.
            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), '{ "packageVersioning": "individual" }')
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'dev-workflows.json'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: keep a removed setting'
            $outputs = & $pass -Commit (Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD')
            $tooling = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
            $refusal = "sample-org/sample's dev-workflows.json sets packageVersioning, which Dev-Workflows $tooling doesn't take"
            if ($outputs -cne "Refused: $refusal`: every project's packages carry versions of their own. Remove packageVersioning from the file.") { "a removed setting gave: $outputs" }
            $null = Invoke-TestGit -Path $clone -Arguments 'rm', '--quiet', '--', 'dev-workflows.json'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: drop the removed setting'

            # Two packages whose files carry the version the sources declare: a release that declares the next version
            # and changes nothing else publishes both, where a release whose files still name the baseline's version
            # carries both forward.
            $null = Invoke-TestGit -Path $clone -Arguments 'rm', '--quiet', '--', 'src/web.txt'
            [System.IO.File]::WriteAllText((Join-Path $clone 'src' 'carried.txt'), 'version')
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'src/carried.txt'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'build: ship the version'
            $carrying = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $global:PassTags = @()
            $outputs = & $pass -Commit $carrying
            if ($outputs -is [string]) { "packages that carry the version were refused: $outputs" }
            $carried = @{}
            foreach ($package in (& $read 'package-decisions.json').packages) { $carried[$package.id] = $package.fingerprint }
            $global:PassTags = '1.2.0'
            $global:PassReleases['1.2.0'] = & $releaseOf '1.2.0' ([ordered]@{ 'Sample.Core' = '1.2.0', $carried['Sample.Core']; 'Sample.Maps' = '1.2.0', $carried['Sample.Maps'] })
            $outputs = & $pass -Commit $carrying -VersionCommand "'1.3.0'"
            $unadvanced = if ($outputs -is [string]) { $outputs } else { & $decisionsOf }
            if ($unadvanced -cne 'Sample.Core 1.2.0 unchanged, Sample.Maps 1.2.0 unchanged') { "packages whose files name the baseline's version gave: $unadvanced" }
            [System.IO.File]::WriteAllText((Join-Path $clone 'VERSION'), "1.3.0`n")
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: declare 1.3.0', '--', 'VERSION'
            $outputs = & $pass -Commit (Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD')
            $advanced = if ($outputs -is [string]) { $outputs } else { & $decisionsOf }
            if ($advanced -cne 'Sample.Core 1.3.0 changed, Sample.Maps 1.3.0 changed') { "packages that carry the version, at the next release, gave: $advanced" }
        }
        finally {
            foreach ($name in $savedBuild.Keys) { [Environment]::SetEnvironmentVariable($name, $savedBuild[$name]) }
            Remove-Item -Path Function:\gh
            Remove-Variable -Scope Global -Name PassTags, PassReleases, PassSaid
        }
    }
}

# The cases named run, or else every case, apart from those left out. A pattern that names no case is a problem, so a
# share the gate runs on its own can't quietly run nothing.
$unmatched = @(@($Case) + @($Except) | Where-Object { $pattern = $_; -not @($cases.Keys | Where-Object { $_ -like $pattern }) })

foreach ($name in @($cases.Keys)) {
    $isNamed = $Case.Count -eq 0 -or @($Case | Where-Object { $name -like $_ }).Count -gt 0

    if (-not $isNamed -or @($Except | Where-Object { $name -like $_ }).Count -gt 0) {
        $cases.Remove($name)
    }
}

try {
    if ($List) {
        return @($cases.Keys)
    }

    foreach ($pattern in $unmatched) {
        Write-Host "  FAIL no case's name matches $pattern"
        "No case's name matches $pattern"
    }

    foreach ($name in $cases.Keys) {
        # A case that throws reports what it threw, and the cases after it still run.
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $problems = @(try { & $cases[$name] } catch { "it threw: $($_.Exception.Message)" })
        $seconds = $watch.Elapsed.TotalSeconds.ToString('0.0', [cultureinfo]::InvariantCulture)
        Write-Host ('  {0} {1} ({2} s)' -f $(if ($problems.Count -eq 0) { 'ok  ' } else { 'FAIL' }), $name, $seconds)

        foreach ($problem in $problems) {
            Write-Host "        $problem"
            "$name`: $problem"
        }
    }
}
finally {
    foreach ($name in $gitEnvironment.Keys) { Set-Item -Path "env:$name" -Value $gitEnvironment[$name] }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}
