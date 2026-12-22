#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Restores each source Export-SdkSource.ps1 exported with the SDK patch its take moves to, evaluating every package
afresh, and saves the lock files each restore moves, for Take-Sdk.ps1 to commit.

.DESCRIPTION
For each take that takes.json in SourcePath lists, it extracts the take's archive into the take's folder there, moves
the pin in each global.json the take names to the version it takes, and restores, with dotnet restore, each project
whose folder holds a packages.lock.json, evaluating every package afresh and out of locked mode, so each lock file is
written as that SDK has it. A lock file whose nearest global.json pins a preview is left out, since the take leaves
that pin as it is. Each restore runs in its project's folder, so the global.json nearest above it chooses the SDK, and
the SDK it resolves there must be the version taken. A lock file's folder holding more than one project, or none,
fails the take.

It writes into OutputPath, which it creates and which must hold nothing, each packages.lock.json the restores moved, at
its path in the repository below the take's folder, and restored.json, a list of the takes: each one's repository, dev
commit, version and folder, and the failure that stopped its restore, or nothing. A take that fails leaves the others
to restore, and fails the run once restored.json is written.

A restore runs the project's own code, so it runs only where GH_TOKEN and GITHUB_TOKEN hold no token. Its log can be
public, so it masks the name of every repository it restores before it prints anything, and names none in what it
prints, though a project's restore prints what it prints.

.PARAMETER SourcePath
The folder Export-SdkSource.ps1 wrote: takes.json and each take's archive.

.PARAMETER OutputPath
The folder the moved lock files and restored.json are written into.

.EXAMPLE
./automation/taker/Restore-SdkLock.ps1 -SourcePath ./sources -OutputPath ./locks
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $SourcePath,
    [Parameter(Mandatory)] [string] $OutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force
Import-Module (Join-Path $PSScriptRoot 'Taker.psm1') -Force
Add-Type -AssemblyName System.IO.Compression.ZipFile

foreach ($name in 'GH_TOKEN', 'GITHUB_TOKEN') {
    if ([Environment]::GetEnvironmentVariable($name)) {
        throw "$name holds a token, and a restore runs the project's own code, so it runs without one."
    }
}

$takesList = Join-Path $SourcePath 'takes.json'

if (-not (Test-Path -LiteralPath $takesList -PathType Leaf)) {
    throw "$SourcePath holds no takes.json, so the sources to restore can't be read."
}

if ((Test-Path -LiteralPath $OutputPath) -and @(Get-ChildItem -LiteralPath $OutputPath -Force).Count -gt 0) {
    throw "$OutputPath holds files already, so the lock files the restores move can't be told from them."
}

$null = New-Item -ItemType Directory -Force -Path $OutputPath
$takes = @(Get-Content -Raw -LiteralPath $takesList | ConvertFrom-Json | ForEach-Object { $_ })

foreach ($take in $takes) {
    Write-Host "::add-mask::$($take.repository)"
    Write-Host "::add-mask::$(("$($take.repository)" -split '/')[-1])"
}

# The SDK the global.json nearest above a folder, up to the source's root, pins, or nothing where none pins one.
function Get-NearestPin {
    param([Parameter(Mandatory)] [string] $Folder, [Parameter(Mandatory)] [string] $Root)

    $current = [System.IO.Path]::GetFullPath($Folder)
    $top = [System.IO.Path]::GetFullPath($Root)

    while ($true) {
        $file = Join-Path $current 'global.json'

        if (Test-Path -LiteralPath $file -PathType Leaf) {
            return Get-SdkPin -Text ([System.IO.File]::ReadAllText($file))
        }

        if ($current.Length -le $top.Length) {
            return $null
        }

        $current = Split-Path -Parent $current
    }
}

# Restores a take's source with the version it takes, and gives the path in the repository of each lock file it moved.
function Restore-Take {
    param([Parameter(Mandatory)] [object] $Take)

    if ("$($Take.folder)" -notmatch '^\d+$' -or "$($Take.version)" -notmatch '^\d+\.\d+\.\d{3}$' -or
        "$($Take.pinned)" -notmatch '^\d+\.\d+\.\d{3}$') {
        throw 'takes.json names a take whose folder, pinned SDK or version isn''t one, so it isn''t restored.'
    }

    $extracted = Join-Path $SourcePath $Take.folder
    [System.IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $SourcePath "$($Take.folder).zip"), $extracted)
    $tops = @(Get-ChildItem -LiteralPath $extracted -Force)

    if ($tops.Count -ne 1 -or -not $tops[0].PSIsContainer) {
        throw "The archive of dev's tip holds $($tops.Count) entries at its top, rather than one folder."
    }

    # The archive's folder is named for the repository, which the log doesn't name.
    $root = Join-Path $extracted 'source'
    Rename-Item -LiteralPath $tops[0].FullName -NewName 'source'

    foreach ($pinPath in @($Take.pinFiles)) {
        $file = Join-Path $root $pinPath

        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            throw 'A global.json that pins the SDK on dev isn''t in the archive of dev''s tip.'
        }

        $text = [System.IO.File]::ReadAllText($file)
        $pin = Get-SdkPin -Text $text

        if ($pin -cne $Take.pinned) {
            throw "A global.json in the archive of dev's tip pins $pin, rather than $($Take.pinned)."
        }

        [System.IO.File]::WriteAllText($file, (Set-SdkPin -Text $text -Version $Take.version))
    }

    $locks = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object { $_.Name -ceq 'packages.lock.json' })
    $before = @{}
    $projects = [System.Collections.Generic.List[string]]::new()

    foreach ($lock in $locks) {
        $before[$lock.FullName] = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($lock.FullName))
        $pin = Get-NearestPin -Folder $lock.DirectoryName -Root $root

        if ($pin -and $pin -notmatch '^\d+\.\d+\.\d{3}$') {
            continue
        }

        $candidates = @(Get-ChildItem -LiteralPath $lock.DirectoryName -File -Force | Where-Object { $_.Name -match '\.[A-Za-z]+proj$' })

        if ($candidates.Count -ne 1) {
            throw "A lock file's folder holds $($candidates.Count) project files, rather than one, so the project to restore can't be told."
        }

        if (-not $projects.Contains($candidates[0].FullName)) {
            $projects.Add($candidates[0].FullName)
        }
    }

    foreach ($project in $projects) {
        Push-Location -LiteralPath (Split-Path -Parent $project)

        try {
            $read = Invoke-NativeCommand -Command dotnet -Arguments '--version'
            $resolved = @($read.Output | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            $resolvedExit = $read.Code

            if ($resolvedExit -ne 0 -or $resolved.Count -eq 0 -or $resolved[-1] -cne $Take.version) {
                $sdk = if ($resolvedExit -ne 0) { "no SDK, as dotnet --version exited with $resolvedExit" } else { "the SDK $(@($resolved)[-1])" }
                throw "A project's folder resolves $sdk, rather than $($Take.version), so it isn't restored with the patch."
            }

            $restored = Invoke-NativeCommand -Command dotnet -Arguments 'restore', $project, '--force-evaluate', '-p:RestoreLockedMode=false'
            $restored.Text | Out-Host
            $exitCode = $restored.Code
        }
        finally {
            Pop-Location
        }

        if ($exitCode -ne 0) {
            throw "dotnet restore exited with $exitCode for a project."
        }
    }

    foreach ($lock in $locks) {
        if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($lock.FullName)) -cne $before[$lock.FullName]) {
            $path = [System.IO.Path]::GetRelativePath($root, $lock.FullName).Replace('\', '/')
            $copy = Join-Path $OutputPath $Take.folder $path
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $copy)
            Copy-Item -LiteralPath $lock.FullName -Destination $copy
            $path
        }
    }
}

$restored = [System.Collections.Generic.List[object]]::new()
$failedCount = 0

foreach ($take in $takes) {
    $repository = [pscustomobject]@{ full_name = "$($take.repository)"; name = ("$($take.repository)" -split '/')[-1] }
    $failure = $null

    try {
        $moved = @(Restore-Take -Take $take)
        Write-Host "A repository's restore moved $($moved.Count) lock $(if ($moved.Count -eq 1) { 'file' } else { 'files' })."
    }
    catch {
        $failedCount++
        $failure = Hide-RepositoryName -Text $_.Exception.Message -Repository $repository
        Write-Host "A repository's restore failed: $failure"
    }

    $restored.Add([ordered]@{
            repository = $take.repository
            devCommit  = $take.devCommit
            version    = $take.version
            folder     = $take.folder
            failure    = $failure
        })
}

$json = ConvertTo-Json -InputObject @($restored) -Depth 4
[System.IO.File]::WriteAllText((Join-Path $OutputPath 'restored.json'), "$json`n")
Write-Host "Restored $($takes.Count - $failedCount) of $($takes.Count) $(if ($takes.Count -eq 1) { 'take' } else { 'takes' })."

if ($failedCount -gt 0) {
    exit 1
}

exit 0
