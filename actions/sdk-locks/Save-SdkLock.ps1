#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Restores the project, evaluating every package afresh, and saves each lock file the restore moves.

.DESCRIPTION
It restores each project or solution given with dotnet restore, evaluating every package afresh and out of locked mode,
so each lock file is written as the SDK has it. Each restore runs in the folder of the project or solution it restores,
so the global.json nearest above that folder chooses the SDK: on the ref of a branch integration/sdk-<version>, the SDK
taker's, where the version is a released SDK's such as 11.0.101, the patch the branch takes, and on any other ref the
pin the run installs. It copies each lock file the restore moved, a packages.lock.json the repository tracks, into the
directory at its path in the repository, and writes to the step's outputs their count as moved, their paths as files,
the directory as directory, and whether the ref is the taker's as taker. A checkout that isn't a repository, or a
project or solution that doesn't exist, fails before anything is restored.

.PARAMETER Workspace
The folder the workflow's checkouts sit in.

.PARAMETER Path
The repository's checkout, relative to the workspace.

.PARAMETER Ref
The ref the run checks.

.PARAMETER Restore
The projects or solutions to restore, relative to the repository's checkout.

.PARAMETER Directory
The directory the moved lock files are copied into, emptied first.

.EXAMPLE
./Save-SdkLock.ps1 -Workspace . -Path . -Ref refs/heads/integration/sdk-11.0.101 -Restore . -Directory .sandbox/sdk-locks
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Workspace,
    [string] $Path = '.',
    [Parameter(Mandatory)] [string] $Ref,
    [Parameter(Mandatory)] [string[]] $Restore,
    [Parameter(Mandatory)] [string] $Directory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

# Writes a value to the step's outputs, where the step has them.
function Write-StepOutput {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Value)

    if ($env:GITHUB_OUTPUT) {
        Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "$Name=$Value"
    }
}

$isTaker = $Ref -cmatch '^refs/heads/integration/sdk-\d+\.\d+\.\d{3}$'
$branch = if ($isTaker) { "is an SDK taker's branch, so the restore runs with the patch it takes" } else { "isn't an SDK taker's branch, so the restore runs with the pinned SDK" }
Write-Host "$Ref $branch."

$checkout = Join-Path $Workspace $Path
$top = @((Invoke-GitCommand -Path $checkout -Arguments 'rev-parse', '--show-toplevel').Output)

if ($top.Count -ne 1) {
    throw "$Path in the workspace isn't a checkout of a repository, so the lock files a restore moves can't be told."
}

$repositoryRoot = $top[0]

foreach ($target in $Restore) {
    if (-not (Test-Path -LiteralPath (Join-Path $checkout $target))) {
        throw "$target doesn't exist in the checkout, so it can't be restored."
    }
}

foreach ($target in $Restore) {
    $targetPath = Join-Path $checkout $target
    # dotnet takes the SDK from the global.json above its working directory, whatever path it's given.
    $folder = if (Test-Path -LiteralPath $targetPath -PathType Container) { $targetPath } else { Split-Path -Parent $targetPath }
    Push-Location -LiteralPath $folder

    try {
        $restored = Invoke-NativeCommand -Command dotnet -Arguments 'restore', $targetPath, '--force-evaluate', '-p:RestoreLockedMode=false'
        $restored.Text | Out-Host
        $exitCode = $restored.Code
    }
    finally {
        Pop-Location
    }

    if ($exitCode -ne 0) {
        throw "dotnet restore $target exited with $exitCode."
    }
}

$listed = Invoke-GitCommand -Path $repositoryRoot -Arguments 'diff', '--name-only', '--', ':(glob)**/packages.lock.json'

if ($listed.Code -ne 0) {
    throw "git couldn't list the lock files the restore moved, and exited with $($listed.Code): $($listed.ErrorOutput -join ' ')"
}

$moved = @($listed.Output | Where-Object { $_ })

if (Test-Path -LiteralPath $Directory) {
    Remove-Item -LiteralPath $Directory -Recurse -Force
}

foreach ($movedPath in $moved) {
    $copy = Join-Path $Directory $movedPath
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $copy)
    Copy-Item -LiteralPath (Join-Path $repositoryRoot $movedPath) -Destination $copy
}

$files = if ($moved.Count -eq 1) { 'file' } else { 'files' }
Write-Host "The restore moved $($moved.Count) lock $files$(if ($moved.Count) { ': ' + ($moved -join ', ') })."

Write-StepOutput -Name 'moved' -Value "$($moved.Count)"
Write-StepOutput -Name 'files' -Value ($moved -join ', ')
Write-StepOutput -Name 'directory' -Value $Directory
Write-StepOutput -Name 'taker' -Value $(if ($isTaker) { 'true' } else { 'false' })
