#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Runs Dev-Workflows' gate.

.DESCRIPTION
Runs the gate's parts, each problem they find listed, and any problem failing the gate:

- Documents: every link and anchor the repository's documents give resolves, and VERSION declares a version by the
  version rules, the one the changelog's newest entry names, whose X.Y.Z the module's manifest gives.
- Modules: the cases of the Dev-Workflows module's functions.
- Actions: the cases of the actions' scripts.
- Commands: the cases of the commands.
- Watcher: the cases of the CI watcher.
- Taker: the cases of the SDK taker.

.PARAMETER Part
The parts it runs; every part unless named. Module runs Modules, Actions and Commands, the parts the module job of
1.0.0-preview.18's workflow names, which main's nightly run asks dev for until 1.0.0-preview.19 is released. The
Documents part fails once VERSION declares a later version, so the commit that opens it removes Module.

.EXAMPLE
./build.ps1

.EXAMPLE
./build.ps1 -Part Documents
#>

[CmdletBinding()]
param(
    [ValidateSet('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker', 'Module')]
    [string[]] $Part = @('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($Part -contains 'Module') {
    $Part = @(@($Part | Where-Object { $_ -ne 'Module' }) + 'Modules', 'Actions', 'Commands' | Select-Object -Unique)
}

$root = $PSScriptRoot
$problems = [System.Collections.Generic.List[string]]::new()
Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force

$versionPath = Join-Path $root 'VERSION'
$changelogPath = Join-Path $root 'CHANGELOG.md'
$version = if (Test-Path -LiteralPath $versionPath) { (Get-Content -LiteralPath $versionPath -Raw).Trim() } else { $null }

if ($Part -contains 'Documents') {
    # The instructions are read where they're installed, so they link into Dev-Workflows at their release alone.
    $documentCheck = Test-DocumentLink -Root $root -Repository 'AlonSoft-net/Dev-Workflows' -Release "v$version" -PinnedPath 'instructions', '.claude/skills'

    foreach ($problem in $documentCheck.Problems) {
        $problems.Add($problem)
    }

    if (-not $version) {
        $problems.Add('VERSION is missing or empty')
    }
    elseif ($version -notmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-(preview|rc)\.[1-9]\d*)?$') {
        $problems.Add("VERSION declares $version, which isn't a version by the version rules")
    }

    $newest = @(Get-ChangelogVersion -Path $changelogPath) | Select-Object -First 1

    if (-not $newest) {
        $problems.Add('The changelog doesn''t have an entry')
    }
    elseif ($version -and $newest -cne $version) {
        $problems.Add("The changelog's newest entry is $newest, and VERSION declares $version")
    }

    if ($version -and $version -cne '1.0.0-preview.19') {
        $problems.Add("build.ps1 takes the part Module, which only 1.0.0-preview.18's workflow asks for, and VERSION declares $version, past the release that replaces it: remove Module and this check")
    }

    $manifestVersion = (Import-PowerShellDataFile -LiteralPath (Join-Path $root 'modules' 'Dev-Workflows.psd1')).ModuleVersion

    if ($version -and $manifestVersion -cne ($version -replace '-.*$', '')) {
        $problems.Add("The module's manifest gives the version $manifestVersion, and VERSION declares $version")
    }

    Write-Host "Checked $($documentCheck.Documents) documents and the $($documentCheck.Links) links they give, and VERSION, $version."
}

if ($Part -contains 'Modules') {
    Write-Host 'The cases of the Dev-Workflows module''s functions:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Modules.Tests.ps1'))) {
        $problems.Add($problem)
    }
}

if ($Part -contains 'Actions') {
    Write-Host 'The cases of the actions'' scripts:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Actions.Tests.ps1'))) {
        $problems.Add($problem)
    }
}

if ($Part -contains 'Commands') {
    Write-Host 'The cases of the commands:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Commands.Tests.ps1'))) {
        $problems.Add($problem)
    }
}

if ($Part -contains 'Watcher') {
    Write-Host 'The cases of the CI watcher:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Watcher.Tests.ps1'))) {
        $problems.Add($problem)
    }
}

if ($Part -contains 'Taker') {
    Write-Host 'The cases of the SDK taker:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Taker.Tests.ps1'))) {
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