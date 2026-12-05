#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Runs Dev Workflows' gate.

.DESCRIPTION
Runs the gate's parts, each problem they find listed, and any problem failing the gate:

- Documents: every link and anchor the repository's documents give resolves, and VERSION declares a version by the
  version rules, the one the changelog's newest entry names.
- Module: the cases of the module's functions.
- Watcher: the cases of the CI watcher.

.PARAMETER Part
The parts it runs; every part unless named.

.EXAMPLE
./build.ps1

.EXAMPLE
./build.ps1 -Part Documents
#>

[CmdletBinding()]
param(
    [ValidateSet('Documents', 'Module', 'Watcher')] [string[]] $Part = @('Documents', 'Module', 'Watcher')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$problems = [System.Collections.Generic.List[string]]::new()
$anchorCache = @{}

# The lines of a document outside its fenced code blocks, which hold neither headings nor links.
function Get-ProseLine {
    param([string] $Path)

    $fenced = $false

    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*(```|~~~)') {
            $fenced = -not $fenced
        }
        elseif (-not $fenced) {
            $line
        }
    }
}

# The anchors GitHub gives a document: each heading's slug, numbered from the second time it repeats, and each
# explicit id.
function Get-Anchor {
    param([string] $Path)

    if (-not $anchorCache.ContainsKey($Path)) {
        $anchors = [System.Collections.Generic.HashSet[string]]::new()
        $repeats = @{}

        foreach ($line in Get-ProseLine -Path $Path) {
            if ($line -match '^#{1,6}\s+(.+?)\s*#*\s*$') {
                $text = $Matches[1] -replace '\[([^\]]*)\]\([^)]*\)', '$1'
                $slug = ($text.ToLowerInvariant() -replace '[^\p{L}\p{Mn}\p{Nd}\p{Pc} -]', '') -replace ' ', '-'
                $count = if ($repeats.ContainsKey($slug)) { $repeats[$slug] } else { 0 }
                $repeats[$slug] = $count + 1
                $null = $anchors.Add($(if ($count -eq 0) { $slug } else { "$slug-$count" }))
            }

            foreach ($match in [regex]::Matches($line, '<a\s+(?:id|name)="([^"]+)"')) {
                $null = $anchors.Add($match.Groups[1].Value)
            }
        }

        $anchorCache[$Path] = $anchors
    }

    $anchorCache[$Path]
}

$versionPath = Join-Path $root 'VERSION'
$changelogPath = Join-Path $root 'CHANGELOG.md'
$version = if (Test-Path -LiteralPath $versionPath) { (Get-Content -LiteralPath $versionPath -Raw).Trim() } else { $null }

# The repository's documents, past git's own folder and the ignored .sandbox, whose files aren't the repository's.
$documents = @(if ($Part -contains 'Documents') {
        Get-ChildItem -LiteralPath $root -Filter '*.md' -File -Recurse |
            Where-Object { [System.IO.Path]::GetRelativePath($root, $_.FullName) -notmatch '^\.(git|sandbox)[\\/]' } |
            Sort-Object FullName
    })
$linkCount = 0

foreach ($document in $documents) {
    $name = [System.IO.Path]::GetRelativePath($root, $document.FullName).Replace('\', '/')

    foreach ($line in Get-ProseLine -Path $document.FullName) {
        # A link written inside inline code is text, as the example address in the README is.
        $prose = $line -replace '`[^`]*`', ''

        foreach ($match in [regex]::Matches($prose, '\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)')) {
            $target = $match.Groups[1].Value
            $linkCount++

            # A link into this repository at the release being made is checked as a relative one is, and the
            # instructions, which are read where they're installed, link into it at that release alone.
            $own = [regex]::Match($target, '^https://github\.com/AlonSoft-net/Dev-Workflows/blob/(?<ref>[^/#]+)/(?<path>[^#]*)(?:#(?<fragment>.*))?$', 'IgnoreCase')

            if ($own.Success) {
                if ($own.Groups['ref'].Value -cne "v$version") {
                    if ($name.StartsWith('instructions/')) {
                        $problems.Add("$name links to $target, and the instructions link into Dev Workflows at their release's tag, v$version")
                    }

                    continue
                }

                $path = $own.Groups['path'].Value
                $fragment = $own.Groups['fragment'].Value
                $resolved = [System.IO.Path]::GetFullPath((Join-Path $root ([uri]::UnescapeDataString($path))))
            }
            elseif ($target -match '^(https?|mailto):') {
                continue
            }
            else {
                $path, $fragment = $target -split '#', 2
                $resolved = if ($path) {
                    [System.IO.Path]::GetFullPath((Join-Path $document.DirectoryName ([uri]::UnescapeDataString($path))))
                }
                else {
                    $document.FullName
                }
            }

            if (-not (Test-Path -LiteralPath $resolved)) {
                $problems.Add("$name links to $target, and $path doesn't exist")
            }
            elseif ($fragment -and $resolved.EndsWith('.md') -and -not (Get-Anchor -Path $resolved).Contains($fragment)) {
                $problems.Add("$name links to $target, and its document doesn't have a heading or id #$fragment")
            }
        }
    }
}

if ($Part -contains 'Documents') {
    if (-not $version) {
        $problems.Add('VERSION is missing or empty')
    }
    elseif ($version -notmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-(preview|rc)\.[1-9]\d*)?$') {
        $problems.Add("VERSION declares $version, which isn't a version by the version rules")
    }

    $newest = if (Test-Path -LiteralPath $changelogPath) {
        Get-ProseLine -Path $changelogPath | Where-Object { $_ -match '^## ' } | Select-Object -First 1
    }

    if (-not $newest) {
        $problems.Add('The changelog doesn''t have an entry')
    }
    elseif ($version -and $newest -notmatch "^## ``$([regex]::Escape($version))``\s*$") {
        $problems.Add("The changelog's newest entry is $($newest.Substring(3)), and VERSION declares $version")
    }

    Write-Host "Checked $($documents.Count) documents and the $linkCount links they give, and VERSION, $version."
}

if ($Part -contains 'Module') {
    Write-Host 'The cases of the module''s functions:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'DevWorkflows.Tests.ps1'))) {
        $problems.Add($problem)
    }
}

if ($Part -contains 'Watcher') {
    Write-Host 'The cases of the CI watcher:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Watcher.Tests.ps1'))) {
        $problems.Add($problem)
    }
}

if ($problems.Count -gt 0) {
    foreach ($problem in $problems) {
        Write-Host "  $problem"
    }

    Write-Host "The gate failed: $($problems.Count) $(if ($problems.Count -eq 1) { 'problem' } else { 'problems' })."
    exit 1
}

Write-Host 'The gate passed.'

# The gate's own result, whatever exit code a case's commands left behind.
exit 0