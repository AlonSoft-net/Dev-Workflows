#!/usr/bin/env pwsh
#Requires -Version 7.6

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
- Build: the cases of the gate's own -Since.

A run that covers every part, on a commit the working tree holds unchanged, records its pass for this machine in
.sandbox/gate/passes.txt of the repository's main working tree, with the configuration it ran under: the operating
system and the PowerShell, git and Node.js versions.

.PARAMETER Part
The parts it runs; every part unless named.

.PARAMETER Since
An earlier commit. The documents' check runs, and each other part runs where a file changed between that commit and
the one the working tree holds reaches it; the earlier commit's recorded pass counts for the rest. The gate names the
paths that reach only some parts, and a path it doesn't name reaches every part, as a part it names no path for runs
on any change. Where this machine recorded no pass of that commit under the same configuration, every part runs. The
working tree is the top of a git working tree, and holds its commit unchanged.

.EXAMPLE
./build.ps1

.EXAMPLE
./build.ps1 -Part Documents

.EXAMPLE
./build.ps1 -Since HEAD~1
#>

[CmdletBinding()]
param(
    [ValidateSet('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker', 'Build')]
    [string[]] $Part = @('Documents', 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker', 'Build'),

    [string] $Since
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$problems = [System.Collections.Generic.List[string]]::new()
Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force

$allParts = @($MyInvocation.MyCommand.Parameters['Part'].Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } | ForEach-Object { $_.ValidValues })

# The paths that reach only some parts, each part with the patterns that reach it, where * crosses folders. A path no
# part names reaches every part. The documents' check reads every path, so it runs whatever changed.
$partReach = Read-ReachPart -Text @'
Documents: docs/*.md .github/*.yml README.md CHANGELOG.md DECISIONS.md REQUESTS.md CLAUDE.md
Modules: tests/Modules.Tests.ps1
Actions: tests/Actions.Tests.ps1
Commands: tests/Commands.Tests.ps1 .claude/skills/*.md instructions/*.md
Watcher: tests/Watcher.Tests.ps1
Taker: tests/Taker.Tests.ps1
Build: tests/Build.Tests.ps1
'@

# Runs git in the repository, and returns its output apart from what it writes as a warning; fails where git fails.
function Invoke-GateGit {
    param([Parameter(Mandatory)] [string[]] $Arguments)

    $output = @(& git -C $root @Arguments 2>&1)

    if ($LASTEXITCODE -ne 0) {
        throw "git $($Arguments -join ' ') failed in $root`: $($output -join "`n")"
    }

    @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
}

# The commit the working tree holds unchanged, where it's the top of a git working tree and holds no change; nothing
# otherwise. Only that commit's pass is recorded, and only from it does -Since count one.
$atTop = $false
$head = $null

if (Get-Command -Name git -CommandType Application -ErrorAction SilentlyContinue) {
    $prefix = @(& git -C $root rev-parse --show-prefix 2>$null)
    $atTop = $LASTEXITCODE -eq 0 -and -not ($prefix -join '').Trim()
}

if ($atTop -and @(Invoke-GateGit -Arguments 'status', '--porcelain').Count -eq 0) {
    $head = (Invoke-GateGit -Arguments 'rev-parse', 'HEAD') -join ''
}

# The gate's passes on this machine, one a line: the commit, and the configuration it passed under. Every worktree of
# the repository reads the one file, in its main working tree's .sandbox. A pass counts only under the configuration it
# ran under, and removing the file makes the next run from each commit run every part.
$passes = $null
$configuration = $null

if ($atTop) {
    $passes = Join-Path (Split-Path -Parent ((Invoke-GateGit -Arguments 'rev-parse', '--path-format=absolute', '--git-common-dir') -join '')) '.sandbox' 'gate' 'passes.txt'
    $node = Get-Command -Name node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $system = if ($IsWindows) { 'Windows' } elseif ($IsMacOS) { 'macOS' } else { 'Linux' }
    $configuration = "$system, PowerShell $($PSVersionTable.PSVersion), $((& git --version) -join ''), Node.js $(if ($node) { (& $node.Source --version) -join '' } else { 'none' })"
}

$counted = @()

if ($Since) {
    if (-not $atTop) {
        throw "-Since compares two commits through git, and $root isn't the top of a git working tree."
    }

    if (-not $head) {
        throw "-Since counts an earlier commit's pass for the commit the working tree holds, and the working tree holds changes. Commit them, or run the gate on a snapshot of the commit."
    }

    $base = @(& git -C $root rev-parse --verify --quiet "$Since^{commit}" 2>$null) -join ''

    if ($LASTEXITCODE -ne 0 -or -not $base) {
        throw "-Since names $Since, which isn't a commit."
    }

    if ((Test-Path -LiteralPath $passes) -and @(Get-Content -LiteralPath $passes) -ccontains "$base $configuration") {
        $reached = Get-ReachedPart -Parts $partReach -File @(Get-ChangedFile -Path $root -Base $base -Commit $head) -UnnamedReachesAll
        $counted = @($Part | Where-Object { $_ -cne 'Documents' -and $reached.Contains($_) -and -not $reached[$_] })
        $Part = @($Part | Where-Object { $counted -cnotcontains $_ })
        Write-Host "Since $Since, the gate runs $(if ($Part) { $Part -join ', ' } else { 'no part' }), and counts that commit's pass for $(if ($counted) { $counted -join ', ' } else { 'no part' })."
    }
    else {
        Write-Host "This machine recorded no pass of the gate on $Since under $configuration, so every part named runs."
    }
}

$versionPath = Join-Path $root 'VERSION'
$changelogPath = Join-Path $root 'CHANGELOG.md'
$version = if (Test-Path -LiteralPath $versionPath) { (Get-Content -LiteralPath $versionPath -Raw).Trim() } else { $null }

$partTimes = [ordered]@{}
$partClock = [System.Diagnostics.Stopwatch]::StartNew()

if ($Part -contains 'Documents') {
    # The instructions are read where they're installed, so they link into Dev-Workflows at their release alone. A
    # template's links are placeholders, which name nothing to check.
    $documentCheck = Test-DocumentLink -Root $root -Repository 'AlonSoft-net/Dev-Workflows' -Release "v$version" -PinnedPath 'instructions', '.claude/skills' -Exclude '.git', '.sandbox', 'node_modules', 'templates'

    $diagramCheck = Test-DocumentDiagram -Root $root

    foreach ($problem in @($documentCheck.Problems) + @($diagramCheck.Problems)) {
        $problems.Add($problem)
    }

    if (-not $version) {
        $problems.Add('VERSION is missing or empty')
    }
    elseif (-not (Test-VersionRule -Version $version)) {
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

    $isOneDocument = $documentCheck.Documents -eq 1
    Write-Host "Checked $($documentCheck.Documents) $(if ($isOneDocument) { 'document' } else { 'documents' }), the $($documentCheck.Links) $(if ($documentCheck.Links -eq 1) { 'link' } else { 'links' }) $(if ($isOneDocument) { 'it gives' } else { 'they give' }) and the $($diagramCheck.Diagrams) Mermaid $(if ($diagramCheck.Diagrams -eq 1) { 'diagram' } else { 'diagrams' }) $(if ($isOneDocument) { 'it holds' } else { 'they hold' }), and VERSION, $version."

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

if ($Part -contains 'Build') {
    Write-Host 'The cases of the gate''s own -Since:'

    foreach ($problem in @(& (Join-Path $root 'tests' 'Build.Tests.ps1'))) {
        $problems.Add($problem)
    }

    $partTimes['Build'] = $partClock.Elapsed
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

if ($head -and @($allParts | Where-Object { $Part -cnotcontains $_ -and $counted -cnotcontains $_ }).Count -eq 0) {
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $passes)
    [System.IO.File]::AppendAllText($passes, "$head $configuration`n")
}

# The gate's own result, whatever exit code a case's commands left behind.
exit 0