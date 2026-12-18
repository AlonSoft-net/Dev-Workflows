#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Starts a run of the SDK taker's workflow for each owner the App is installed on.

.DESCRIPTION
It dispatches the workflow file -Workflow names, in the repository GITHUB_REPOSITORY names, at the ref GITHUB_REF_NAME
names, once for each owner in the JSON list the environment variable TAKER_OWNERS holds, through the token GH_TOKEN.
Each run's inputs are the reason TAKER_REASON gives and the owner, so the run reads, restores and takes for that owner
alone. It prints how many runs it started, and names no owner. It dispatches every owner even where one fails, and then
fails, naming each owner whose run didn't start by its number in the list. It refuses a list holding an empty owner,
whose run would start a run for each owner again, and dispatches nothing.

.PARAMETER Workflow
The workflow file dispatched, as take-sdk.yml.

.EXAMPLE
./automation/taker/Start-OwnerTake.ps1 -Workflow take-sdk.yml
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Workflow
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

foreach ($name in 'GH_TOKEN', 'GITHUB_REPOSITORY', 'GITHUB_REF_NAME', 'TAKER_OWNERS', 'TAKER_REASON') {
    if (-not [Environment]::GetEnvironmentVariable($name)) {
        throw "$name is empty, so no owner's run can be started."
    }
}

$owners = @($env:TAKER_OWNERS | ConvertFrom-Json | ForEach-Object { "$_" })

if (@($owners | Where-Object { -not $_ }).Count -gt 0) {
    throw "TAKER_OWNERS holds an empty owner, whose run would start a run for each owner again, so no run was started."
}
$failed = [System.Collections.Generic.List[string]]::new()

for ($index = 0; $index -lt $owners.Count; $index++) {
    $body = @{ ref = $env:GITHUB_REF_NAME; inputs = @{ reason = $env:TAKER_REASON; owner = $owners[$index] } }

    try {
        $null = Invoke-GitHubApi -Path "repos/$env:GITHUB_REPOSITORY/actions/workflows/$Workflow/dispatches" -Method POST -Body $body
    }
    catch {
        $failed.Add("owner $($index + 1): $($_.Exception.Message)")
    }
}

$started = $owners.Count - $failed.Count
Write-Host "Started $started $(if ($started -eq 1) { 'run' } else { 'runs' }) of $($owners.Count) $(if ($owners.Count -eq 1) { 'owner' } else { 'owners' })."

if ($failed.Count -gt 0) {
    throw "The run of $($failed.Count) of $($owners.Count) owners didn't start: $($failed -join '; ')"
}
