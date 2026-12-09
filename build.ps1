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
- Taker: the cases of the SDK taker.

.PARAMETER Part
The parts it runs; every part unless named.

.EXAMPLE
./build.ps1

.EXAMPLE
./build.ps1 -Part Documents
#>

[CmdletBinding()]
param(
    [ValidateSet('Documents', 'Module', 'Watcher', 'Taker')] [string[]] $Part = @('Documents', 'Module', 'Watcher', 'Taker')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$problems = [System.Collections.Generic.List[string]]::new()
Import-Module (Join-Path $root 'actions' 'DevWorkflows.psm1') -Force

$versionPath = Join-Path $root 'VERSION'
$changelogPath = Join-Path $root 'CHANGELOG.md'
$version = if (Test-Path -LiteralPath $versionPath) { (Get-Content -LiteralPath $versionPath -Raw).Trim() } else { $null }

if ($Part -contains 'Documents') {
    # The instructions are read where they're installed, so they link into Dev Workflows at their release alone.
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

    Write-Host "Checked $($documentCheck.Documents) documents and the $($documentCheck.Links) links they give, and VERSION, $version."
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