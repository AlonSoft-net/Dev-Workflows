#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Prints the groups of Dev-Workflows' full tier the paths given reach, for the select command of its check map's Gate
check, .config/select-parts.ps1.

.DESCRIPTION
Each group of the full tier, which build.ps1 names by the patterns of its cases' names, is an item of the Gate check
beside the gate's parts, so the groups a change reaches run beside the fast gate's parts in one run. A group is reached
by its cases' subject, the module, the commands or the actions' scripts they run and the files those read, by every
module its subject imports, and by the test file that holds its cases. A path a group's patterns name reaches that
group. A path no full-tier case reads, which the patterns that reach no group name, reaches none, and a path no pattern
names reaches every group.

It prints one line of JSON:

- selection, the groups the paths reach, in build.ps1's order;
- whole, false, since it places every path it's given;
- count, the number of groups selected;
- inputs, for each group, a SHA-256 digest of every path the repository holds that reaches it, with its content. A
  path git ignores is no input, and neither is the check map, which reaches a check by its own rule.

Its cases in tests/Build.Tests.ps1 hold the groups in step with build.ps1's, and the selection and the digests in
step. They hold each group to every file of the repository its cases join to the checkout's root, the actions whose
steps they read, and what each script the group reaches joins to its own folder or imports.

.PARAMETER Path
The changed paths, relative to the repository's root.

.EXAMPLE
./.config/select-groups.ps1 -Path modules/Upgrade.psm1
#>

[CmdletBinding()]
param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Path)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot

# The paths that reach each group, as -clike reads them, where * crosses folders: what its cases run and read, every
# module the modules they run import and each file those read beside themselves, and the test file that holds them. An
# action or a command imports the whole manifest, so a group whose cases run one names every module, and so does a group
# whose cases copy the modules' folder.
$groupReach = [ordered]@{
    Upgrade         = 'modules/Upgrade.psm1', 'modules/Write-PreTestNuGetConfig.ps1', 'modules/AffectedSet.psm1',
        'modules/Checks.psm1', 'modules/Destinations.psm1', 'modules/Documents.psm1', 'modules/mermaid/*',
        'modules/GitHub.psm1', 'modules/Machine.psm1', 'modules/Packages.psm1', 'modules/ProjectFile.psm1',
        'modules/Releases.psm1', 'modules/Versions.psm1', 'modules/Watch.psm1', 'modules/WorkRegistry.psm1',
        'modules/Dev-Workflows.psd1', 'modules/Remove-LoadedComponent.ps1', 'tests/Modules.Tests.ps1'
    Leftover        = 'modules/*', 'rulesets/*', 'tests/Modules.Tests.ps1'
    Landing         = 'modules/Integration.psm1', 'modules/AffectedSet.psm1', 'modules/Checks.psm1',
        'modules/Destinations.psm1', 'modules/GitHub.psm1', 'modules/Machine.psm1', 'modules/ProjectFile.psm1',
        'modules/Versions.psm1', 'modules/Watch.psm1', 'modules/WorkRegistry.psm1', 'modules/Dev-Workflows.psd1',
        'modules/Remove-LoadedComponent.ps1', 'tests/Modules.Tests.ps1'
    ReleasePass     = 'modules/ReleasePass.psm1', 'modules/Upgrade.psm1', 'modules/Write-PreTestNuGetConfig.ps1',
        'modules/AffectedSet.psm1', 'modules/Checks.psm1', 'modules/Destinations.psm1', 'modules/Documents.psm1',
        'modules/mermaid/*', 'modules/GitHub.psm1', 'modules/Machine.psm1', 'modules/Packages.psm1',
        'modules/ProjectFile.psm1', 'modules/Releases.psm1', 'modules/Versions.psm1', 'modules/Watch.psm1',
        'modules/WorkRegistry.psm1', 'modules/Dev-Workflows.psd1', 'modules/Remove-LoadedComponent.ps1', 'tests/Modules.Tests.ps1'
    ReleasePipeline = 'actions/release-check/*', 'actions/gate-record/*', 'actions/publish-packages/*',
        'actions/release-packages/*', 'actions/release-manifest/*', 'templates/release.yml', 'modules/*', 'rulesets/*',
        'tests/Actions.Tests.ps1'
    Reach           = 'actions/reach/*', 'actions/release-manifest/*', 'templates/release.yml', 'modules/*',
        'rulesets/*', 'tests/Actions.Tests.ps1'
    Comparison      = 'actions/comparison-pass/*', 'modules/*', 'rulesets/*', 'tests/Actions.Tests.ps1'
    Sync            = 'commands/Sync-Automation.ps1', 'commands/Set-Rulesets.ps1', 'commands/New-Release.ps1',
        'automation/taker/Taker.psm1', 'automation/workflows/*', 'rulesets/*', 'modules/*', 'tests/Commands.Tests.ps1'
    ReleaseCommand  = 'commands/New-Release.ps1', 'commands/New-Candidate.ps1', 'templates/release.yml', 'modules/*',
        'rulesets/*', 'tests/Commands.Tests.ps1'
}

# The paths no full-tier case reads, which reach no group where no group's patterns name them: the documents for
# people, the gate's own files and its other parts' cases, and the actions and the scripts no group's cases run, such
# as the SDK taker's, which its workflow runs. A path none of these name, and no group's either, reaches every group.
$noGroup = @(
    'README.md', 'CHANGELOG.md', 'SECURITY.md', 'CLAUDE.md', 'docs/*', '.claude/*'
    'instructions/*', 'LICENSE', 'NOTICE', '.editorconfig', '.gitignore', 'Dev-Workflows.code-workspace', '.github/*'
    'build.ps1', '.config/*', 'tests/Build.Tests.ps1', 'tests/Watcher.Tests.ps1', 'tests/Taker.Tests.ps1'
    'automation/watcher/*', 'automation/taker/*.ps1', 'actions/documents/*', 'actions/download-cache/*', 'actions/fill-check/*'
    'actions/nightly-issues/*', 'actions/sdk-locks/*', 'actions/tip-pack/*', 'actions/tip-publish/*'
    'commands/Install-Instructions.ps1'
)

# The groups a path reaches: each group its patterns name, none where only the patterns that reach no group name it,
# and every group where no pattern names it.
function Get-PathGroup {
    param([Parameter(Mandatory)] [string] $File)

    $named = @($groupReach.Keys | Where-Object { $group = $_; @($groupReach[$group] | Where-Object { $File -clike $_ }).Count -gt 0 })

    if ($named.Count -gt 0) {
        return $named
    }

    if (@($noGroup | Where-Object { $File -clike $_ }).Count -gt 0) {
        return @()
    }

    $groupReach.Keys
}

$reached = @($Path | ForEach-Object { Get-PathGroup -File $_ })
$selection = @($groupReach.Keys | Where-Object { $reached -ccontains $_ })

# Every path the working tree holds that git doesn't ignore, apart from the check map.
$listed = @(& git -C $root -c core.quotePath=false ls-files --cached --others --exclude-standard)

if ($LASTEXITCODE -ne 0) {
    throw "git ls-files failed in $root with exit code $LASTEXITCODE."
}

$lines = @{}
foreach ($group in $groupReach.Keys) { $lines[$group] = [System.Collections.Generic.List[string]]::new() }

foreach ($file in @($listed | Where-Object { $_ -and $_ -cne '.config/checks.json' } | Sort-Object -Unique -CaseSensitive)) {
    $full = Join-Path $root $file

    if (-not [System.IO.File]::Exists($full)) {
        continue
    }

    $groups = @(Get-PathGroup -File $file)

    if ($groups.Count -gt 0) {
        $line = "$file`t$([System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.IO.File]::ReadAllBytes($full))))"
        foreach ($group in $groups) { $lines[$group].Add($line) }
    }
}

$inputs = [ordered]@{}

foreach ($group in $groupReach.Keys) {
    $sorted = $lines[$group].ToArray()
    [Array]::Sort($sorted, [StringComparer]::Ordinal)
    $inputs[$group] = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes(($sorted -join "`n") + "`n"))).ToLowerInvariant()
}

ConvertTo-Json -InputObject ([ordered]@{ selection = $selection; whole = $false; count = $selection.Count; inputs = $inputs }) -Compress
