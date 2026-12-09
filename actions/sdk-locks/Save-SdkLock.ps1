#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
On an SDK taker's integration branch, restores the project with the SDK patch the branch takes, and saves each lock file
the restore moves.

.DESCRIPTION
On the ref of a branch integration/sdk-<version>, the SDK taker's, where the version is a released SDK's such as
11.0.101, it restores each project or solution given with dotnet restore, evaluating every package afresh and out of
locked mode, so each lock file is written as the SDK patch has it. Each restore runs in the folder of the project or
solution it restores, so the global.json nearest above that folder chooses the SDK. It copies each lock file the restore
moved, a packages.lock.json the repository tracks, into the directory at its path in the repository, and writes their
count and the directory to the step's outputs, as moved and directory. A checkout that isn't a repository, or a project
or solution that doesn't exist, fails before anything is restored. On any other ref it restores nothing, and moved is 0.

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

# Writes a value to the step's outputs, where the step has them.
function Write-StepOutput {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Value)

    if ($env:GITHUB_OUTPUT) {
        Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "$Name=$Value"
    }
}

$moved = @()

if ($Ref -cnotmatch '^refs/heads/integration/sdk-\d+\.\d+\.\d{3}$') {
    Write-Host "$Ref isn't an SDK taker's branch, so nothing is restored."
}
else {
    $checkout = Join-Path $Workspace $Path
    $top = @(git -C $checkout rev-parse --show-toplevel 2>$null)

    if ($LASTEXITCODE -ne 0 -or $top.Count -ne 1) {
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
            dotnet restore $targetPath '--force-evaluate' '-p:RestoreLockedMode=false'
            $exitCode = $LASTEXITCODE
        }
        finally {
            Pop-Location
        }

        if ($exitCode -ne 0) {
            throw "dotnet restore $target exited with $exitCode."
        }
    }

    $listed = @(git -C $repositoryRoot -c core.quotepath=off diff --name-only -- ':(glob)**/packages.lock.json')

    if ($LASTEXITCODE -ne 0) {
        throw "git couldn't list the lock files the restore moved, and exited with $LASTEXITCODE."
    }

    $moved = @($listed | Where-Object { $_ })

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
}

Write-StepOutput -Name 'moved' -Value "$($moved.Count)"
Write-StepOutput -Name 'directory' -Value $Directory
