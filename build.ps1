#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Runs Dev-Workflows' gate.

.DESCRIPTION
Runs the gate's parts and reports each one's time, each problem they find listed, and any problem failing the gate:

- Documents: every link and anchor the repository's documents give resolves, every Mermaid diagram they hold parses,
  and VERSION declares a version by the version rules, the one the changelog's newest entry names, whose X.Y.Z the module's manifest gives.
- Modules: the cases of the Dev-Workflows module's functions.
- Actions: the cases of the actions' scripts.
- Commands: the cases of the commands.
- Watcher: the cases of the CI watcher.
- Taker: the cases of the SDK taker.

.PARAMETER Part
The parts it runs; every part unless named.

.PARAMETER Since
A commit the gate passed on. The documents' check runs, and each other part runs where a file changed since that
commit, up to the working tree, reaches it; the commit's pass counts for the rest. The gate names the paths that reach
only some parts, and a path it doesn't name reaches every part.

.EXAMPLE
./build.ps1

.EXAMPLE
./build.ps1 -Part Documents

.EXAMPLE
./build.ps1 -Since HEAD~1
#>

[CmdletBinding()]
param(
    [ValidateSet('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker')]
    [string[]] $Part = @('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker'),

    [string] $Since
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$problems = [System.Collections.Generic.List[string]]::new()
Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force

# The paths that reach only some parts, each part with the patterns that reach it, where * crosses folders. A path no
# part names reaches every part. The documents' check reads every path, so it runs whatever changed.
$partReach = Read-ReachPart -Text @'
Documents: docs/* .github/* README.md CHANGELOG.md DECISIONS.md REQUESTS.md CLAUDE.md
Modules: tests/Modules.Tests.ps1
Actions: tests/Actions.Tests.ps1
Commands: tests/Commands.Tests.ps1 .claude/skills/* instructions/*
Watcher: tests/Watcher.Tests.ps1
Taker: tests/Taker.Tests.ps1
'@

if ($Since) {
    $reached = Get-ReachedPart -Parts $partReach -File @(Get-ChangedFile -Path $root -Base $Since) -UnnamedReachesAll
    $counted = @($Part | Where-Object { $_ -cne 'Documents' -and -not $reached[$_] })
    $Part = @($Part | Where-Object { $_ -ceq 'Documents' -or $reached[$_] })
    Write-Host "Since $Since, the gate runs $(if ($Part) { $Part -join ', ' } else { 'no part' }), and counts that commit's pass for $(if ($counted) { $counted -join ', ' } else { 'no part' })."
}

$versionPath = Join-Path $root 'VERSION'
$changelogPath = Join-Path $root 'CHANGELOG.md'
$version = if (Test-Path -LiteralPath $versionPath) { (Get-Content -LiteralPath $versionPath -Raw).Trim() } else { $null }

$partTimes = [ordered]@{}
$partClock = [System.Diagnostics.Stopwatch]::StartNew()

if ($Part -contains 'Documents') {
    # The instructions are read where they're installed, so they link into Dev-Workflows at their release alone.
    $documentCheck = Test-DocumentLink -Root $root -Repository 'AlonSoft-net/Dev-Workflows' -Release "v$version" -PinnedPath 'instructions', '.claude/skills'

    $diagramCheck = Test-DocumentDiagram -Root $root

    foreach ($problem in @($documentCheck.Problems) + @($diagramCheck.Problems)) {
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

    $manifestVersion = (Import-PowerShellDataFile -LiteralPath (Join-Path $root 'modules' 'Dev-Workflows.psd1')).ModuleVersion

    if ($version -and $manifestVersion -cne ($version -replace '-.*$', '')) {
        $problems.Add("The module's manifest gives the version $manifestVersion, and VERSION declares $version")
    }

    Write-Host "Checked $($documentCheck.Documents) documents, the $($documentCheck.Links) links they give and the $($diagramCheck.Diagrams) Mermaid diagrams they hold, and VERSION, $version."

    $partTimes['Documents'] = $partClock.Elapsed
    $partClock.Restart()
}

if ($Part -contains 'Modules') {
    Write-Host 'The cases of the Dev-Workflows module''s functions:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Modules.Tests.ps1'))) {
        $problems.Add($problem)
    }

    $partTimes['Modules'] = $partClock.Elapsed
    $partClock.Restart()
}

if ($Part -contains 'Actions') {
    Write-Host 'The cases of the actions'' scripts:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Actions.Tests.ps1'))) {
        $problems.Add($problem)
    }

    $partTimes['Actions'] = $partClock.Elapsed
    $partClock.Restart()
}

if ($Part -contains 'Commands') {
    Write-Host 'The cases of the commands:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Commands.Tests.ps1'))) {
        $problems.Add($problem)
    }

    $partTimes['Commands'] = $partClock.Elapsed
    $partClock.Restart()
}

if ($Part -contains 'Watcher') {
    Write-Host 'The cases of the CI watcher:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Watcher.Tests.ps1'))) {
        $problems.Add($problem)
    }

    $partTimes['Watcher'] = $partClock.Elapsed
    $partClock.Restart()
}

if ($Part -contains 'Taker') {
    Write-Host 'The cases of the SDK taker:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Taker.Tests.ps1'))) {
        $problems.Add($problem)
    }

    $partTimes['Taker'] = $partClock.Elapsed
    $partClock.Restart()
}

$invariant = [System.Globalization.CultureInfo]::InvariantCulture

if ($partTimes.Count -gt 0) {
    Write-Host "Each part's time: $(@($partTimes.GetEnumerator() | ForEach-Object { "$($_.Key) $($_.Value.TotalSeconds.ToString('0.0', $invariant)) s" }) -join ', ')."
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