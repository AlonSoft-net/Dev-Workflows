#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
On an SDK taker's integration branch, restores the project with the SDK patch the branch takes, and saves each lock file
the restore moves.

.DESCRIPTION
On the ref of a branch integration/sdk-<version>, it restores each project or solution given with dotnet restore,
evaluating every package afresh and out of locked mode, so each lock file is written as the SDK patch has it. It copies
each lock file the restore moved, a packages.lock.json the repository tracks, into the directory at its path in the
repository, and writes their count and the directory to the step's outputs, as moved and directory. On any other ref
it restores nothing, and moved is 0.

.PARAMETER Root
The repository's checkout.

.PARAMETER Ref
The ref the run checks.

.PARAMETER Restore
The projects or solutions to restore, relative to the root.

.PARAMETER Directory
The directory the moved lock files are copied into, emptied first.

.EXAMPLE
./Save-SdkLock.ps1 -Root . -Ref refs/heads/integration/sdk-11.0.101 -Restore . -Directory .sandbox/sdk-locks
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Root,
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

if ($Ref -notlike 'refs/heads/integration/sdk-*') {
    Write-Host "$Ref isn't an SDK taker's branch, so nothing is restored."
}
else {
    foreach ($target in $Restore) {
        dotnet restore (Join-Path $Root $target) '--force-evaluate' '-p:RestoreLockedMode=false'

        if ($LASTEXITCODE -ne 0) {
            throw "dotnet restore $target exited with $LASTEXITCODE."
        }
    }

    $listed = @(git -C $Root -c core.quotepath=off diff --name-only -- ':(glob)**/packages.lock.json')

    if ($LASTEXITCODE -ne 0) {
        throw "git couldn't list the lock files the restore moved, and exited with $LASTEXITCODE."
    }

    $moved = @($listed | Where-Object { $_ })

    if (Test-Path -LiteralPath $Directory) {
        Remove-Item -LiteralPath $Directory -Recurse -Force
    }

    foreach ($path in $moved) {
        $target = Join-Path $Directory $path
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target)
        Copy-Item -LiteralPath (Join-Path $Root $path) -Destination $target
    }

    $files = if ($moved.Count -eq 1) { 'file' } else { 'files' }
    Write-Host "The restore moved $($moved.Count) lock $files$(if ($moved.Count) { ': ' + ($moved -join ', ') })."
}

Write-StepOutput -Name 'moved' -Value "$($moved.Count)"
Write-StepOutput -Name 'directory' -Value $Directory
