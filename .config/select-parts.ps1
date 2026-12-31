#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Prints the parts of Dev-Workflows' gate and the groups of its full tier the paths given reach, as the select command of
its check map's Gate check.

.DESCRIPTION
Each part of build.ps1 and each group of its full tier is an item of the Gate check, so the parts and the groups a
change reaches run side by side in one run of the gate. The documents' check reads every path, so every path reaches
it. A path a part's patterns name reaches that part, and a path no part names reaches every part. A path only the
documents' patterns name reaches the documents' check alone. .config/select-groups.ps1 gives the groups.

It prints one line of JSON:

- selection, the parts the paths reach, in the gate's order, then the groups, in build.ps1's;
- whole, false, since it places every path it's given;
- count, the number of parts and groups selected;
- inputs, for each part and each group, a SHA-256 digest of every path the repository holds that reaches it, with its content. A path
  git ignores is no input, and neither is the check map, which reaches a check by its own rule.

Its cases in tests/Build.Tests.ps1 hold the selection and the digests in step.

.PARAMETER Path
The changed paths, relative to the repository's root.

.EXAMPLE
./.config/select-parts.ps1 -Path tests/Watcher.Tests.ps1
#>

[CmdletBinding()]
param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Path)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot

# The paths that reach only some parts, each part with the patterns that reach it, as -clike reads them, where * crosses
# folders. A path no part names reaches every part. The engine reaches the documents' check, since the check map's Engine
# check builds and tests it, and its PowerShell files reach the module's cases that read every script.
$partReach = [ordered]@{
    Documents = 'docs/*.md', '.github/*.yml', 'README.md', 'CHANGELOG.md', 'CLAUDE.md', 'engine/*'
    Modules   = 'tests/Modules.Tests.ps1', 'docs/examples/*', '.github/workflows/release.yml', 'engine/*.ps1', 'engine/*.psm1'
    Actions   = 'tests/Actions.Tests.ps1', '.github/*.yml'
    Commands  = 'tests/Commands.Tests.ps1', '.claude/skills/*.md', '.claude/agents/*.md', 'instructions/*.md'
    Watcher   = @('tests/Watcher.Tests.ps1')
    Taker     = @('tests/Taker.Tests.ps1')
    Build     = 'tests/Build.Tests.ps1', 'tests/Modules.Tests.ps1', 'tests/Actions.Tests.ps1'
}

# The parts a path reaches: the documents' check, and each part its patterns name, or every part where none names it.
function Get-PathPart {
    param([Parameter(Mandatory)] [string] $File)

    $named = [System.Collections.Generic.List[string]]::new()

    foreach ($part in $partReach.Keys) {
        foreach ($pattern in $partReach[$part]) {
            if ($File -clike $pattern) { $named.Add($part); break }
        }
    }

    if ($named.Count -eq 0) {
        return $partReach.Keys
    }

    foreach ($part in $partReach.Keys) {
        if ($part -ceq 'Documents' -or $named.Contains($part)) { $part }
    }
}

$reached = @($Path | ForEach-Object { Get-PathPart -File $_ })
$selection = @($partReach.Keys | Where-Object { $reached -ccontains $_ })

# Every path the working tree holds that git doesn't ignore, apart from the check map.
$listed = @(& git -C $root -c core.quotePath=false ls-files --cached --others --exclude-standard)

if ($LASTEXITCODE -ne 0) {
    throw "git ls-files failed in $root with exit code $LASTEXITCODE."
}

$lines = @{}
foreach ($part in $partReach.Keys) { $lines[$part] = [System.Collections.Generic.List[string]]::new() }

foreach ($file in @($listed | Where-Object { $_ -and $_ -cne '.config/checks.json' } | Sort-Object -Unique -CaseSensitive)) {
    $full = Join-Path $root $file

    if (-not [System.IO.File]::Exists($full)) {
        continue
    }

    $line = "$file`t$([System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.IO.File]::ReadAllBytes($full))))"
    foreach ($part in Get-PathPart -File $file) { $lines[$part].Add($line) }
}

$inputs = [ordered]@{}

foreach ($part in $partReach.Keys) {
    $sorted = $lines[$part].ToArray()
    [Array]::Sort($sorted, [StringComparer]::Ordinal)
    $inputs[$part] = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes(($sorted -join "`n") + "`n"))).ToLowerInvariant()
}

# The full tier's groups the paths reach, and each group's digest, from the groups' own command.
$groups = (@(& (Join-Path $PSScriptRoot 'select-groups.ps1') -Path $Path) -join "`n") | ConvertFrom-Json -AsHashtable
$selection = @($selection) + @($groups.selection)
foreach ($group in $groups.inputs.Keys) { $inputs[$group] = $groups.inputs[$group] }

ConvertTo-Json -InputObject ([ordered]@{ selection = $selection; whole = $false; count = $selection.Count; inputs = $inputs }) -Compress
