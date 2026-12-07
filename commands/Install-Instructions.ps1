#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Installs a release's instructions at the user level: the working rules as CLAUDE.md, and the shared skills.

.DESCRIPTION
Copies the instructions of the Dev Workflows checkout it runs from into the target folder: instructions/CLAUDE.md to
CLAUDE.md, and each skill in instructions/skills to the folder of the same name in skills. Beside them it writes
dev-workflows.json, which names the release installed, the checkout it came from, and the digest of each file it
installed, and it reports each file's outcome:

- Added: the file wasn't there.
- Updated: the file was as an earlier release installed it, and this release's replaced it.
- Unchanged: the file already holds this release's.
- Kept: the file was changed since it was installed, or wasn't installed by Dev Workflows, so it stays as it is.
- Replaced: with -Force, a file kept otherwise is replaced, and its copy is kept beside it.
- Removed: an earlier release installed the file, unchanged since, and this release doesn't ship it.

One release's instructions serve every project on the machine, so the installed release is the newest any project
follows. The command refuses to install a release older than the one installed, unless -Force. Skills it didn't
install are left alone.

.PARAMETER Path
The folder the instructions are installed in.

.PARAMETER Force
Replaces the files a user changed, keeping each one's copy beside it, and installs a release older than the one
installed.

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-preview.11/commands/Install-Instructions.ps1 -WhatIf
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $Path = (Join-Path $HOME '.claude'),
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'actions' 'DevWorkflows.psm1') -Force

$checkout = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$source = Join-Path $checkout 'instructions'
$release = (Get-Content -LiteralPath (Join-Path $checkout 'VERSION') -Raw).Trim()
$target = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
$markerPath = Join-Path $target 'dev-workflows.json'

# A file's SHA-256 digest.
function Get-Digest {
    param([Parameter(Mandatory)] [string] $File)

    (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash.ToLowerInvariant()
}

# One file's outcome.
function New-Outcome {
    param([Parameter(Mandatory)] [string] $File, [Parameter(Mandatory)] [string] $Action, [string] $Detail = '')

    [pscustomobject]@{ File = $File; Action = $Action; Detail = $Detail }
}

$installed = @{ release = $null; files = @{} }

if (Test-Path -LiteralPath $markerPath) {
    $marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable
    $installed.release = $marker['release']
    $installed.files = if ($marker['files']) { $marker['files'] } else { @{} }
}

if ($installed.release -and -not $Force -and (Compare-Version -Left $release -Right $installed.release) -lt 0) {
    throw "$target holds the instructions of $($installed.release), which is newer than $release. The machine's instructions are the newest release any of its projects follows; -Force installs $release over them."
}

$shipped = [ordered]@{}

foreach ($file in Get-ChildItem -LiteralPath $source -File -Recurse | Sort-Object -Property FullName) {
    $shipped[[System.IO.Path]::GetRelativePath($source, $file.FullName).Replace('\', '/')] = $file.FullName
}

$record = [ordered]@{}
$verbs = @{ Added = 'Add'; Updated = 'Update'; Replaced = 'Replace' }
$stamp = [datetime]::UtcNow.ToString('yyyyMMddHHmmss')

foreach ($file in $shipped.Keys) {
    $from = $shipped[$file]
    $to = Join-Path $target $file
    $digest = Get-Digest -File $from
    $recorded = if ($installed.files.Contains($file)) { $installed.files[$file] } else { $null }
    $current = if (Test-Path -LiteralPath $to) { Get-Digest -File $to } else { $null }
    $backup = $null

    $outcome = if (-not $current) {
        New-Outcome -File $file -Action 'Added'
    }
    elseif ($current -ceq $digest) {
        New-Outcome -File $file -Action 'Unchanged'
    }
    elseif ($recorded -and $current -ceq $recorded) {
        New-Outcome -File $file -Action 'Updated'
    }
    elseif ($Force) {
        $backup = "$to.$stamp.bak"
        New-Outcome -File $file -Action 'Replaced' -Detail "Your copy is kept as $backup"
    }
    else {
        $why = if ($recorded) { 'Changed since it was installed' } else { 'Yours, from before the instructions were installed' }
        New-Outcome -File $file -Action 'Kept' -Detail "$why; -Force replaces it, keeping your copy beside it"
    }

    if ($outcome.Action -in 'Added', 'Updated', 'Replaced' -and $PSCmdlet.ShouldProcess($to, "$($verbs[$outcome.Action]) it with $release's $file")) {
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to)

        if ($backup) {
            Copy-Item -LiteralPath $to -Destination $backup
        }

        Copy-Item -LiteralPath $from -Destination $to -Force
    }

    # A file kept stays recorded as it was installed, so a later install still finds it changed.
    if ($outcome.Action -ne 'Kept') {
        $record[$file] = $digest
    }
    else {
        Write-Warning "${to}: $($outcome.Detail)"

        if ($recorded) {
            $record[$file] = $recorded
        }
    }

    $outcome
}

foreach ($file in @($installed.files.Keys | Where-Object { -not $shipped.Contains($_) } | Sort-Object)) {
    $to = Join-Path $target $file

    if (-not (Test-Path -LiteralPath $to)) {
        continue
    }

    if ((Get-Digest -File $to) -cne $installed.files[$file]) {
        $outcome = New-Outcome -File $file -Action 'Kept' -Detail "Changed since it was installed, and $release doesn't ship it"
        Write-Warning "${to}: $($outcome.Detail)"
        $outcome
        continue
    }

    if ($PSCmdlet.ShouldProcess($to, "Remove $file, which $release doesn't ship")) {
        Remove-Item -LiteralPath $to

        # A skill's folder goes with its last file.
        $folder = Split-Path -Parent $to

        while ($folder.Length -gt $target.Length -and -not (Get-ChildItem -LiteralPath $folder -Force)) {
            Remove-Item -LiteralPath $folder
            $folder = Split-Path -Parent $folder
        }
    }

    New-Outcome -File $file -Action 'Removed'
}

if ($PSCmdlet.ShouldProcess($markerPath, "Record $release's instructions as installed")) {
    $null = New-Item -ItemType Directory -Force -Path $target
    $marker = [ordered]@{ release = $release; checkout = $checkout.Replace('\', '/'); files = $record }
    [System.IO.File]::WriteAllText($markerPath, ($marker | ConvertTo-Json) + "`n")
}

$previous = if ($installed.release -and $installed.release -cne $release) { ", in place of $($installed.release)" } else { '' }
$state = if ($WhatIfPreference) { 'would be' } else { 'are' }
Write-Host "Dev Workflows' instructions $release $state installed in $target$previous."
