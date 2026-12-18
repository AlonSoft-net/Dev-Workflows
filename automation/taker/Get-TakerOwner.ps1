#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Reads the owners the SDK taker serves: the accounts its GitHub App is installed on.

.DESCRIPTION
It signs a JSON web token with the App's private key, the environment variable TAKER_PRIVATE_KEY, as the App its client
ID names, the variable TAKER_CLIENT_ID, and lists the App's installations through GitHub's API. The account of each
installation that isn't suspended is an owner, and the owners, as a JSON list, are written as the output owners of the
step running it, in the file GITHUB_OUTPUT names. It prints how many owners there are, and names none. An App with no
installation gives an empty list.

.PARAMETER ApiUri
GitHub's API.

.EXAMPLE
./automation/taker/Get-TakerOwner.ps1
#>

[CmdletBinding()]
param(
    [string] $ApiUri = 'https://api.github.com'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Taker.psm1') -Force

foreach ($name in 'TAKER_CLIENT_ID', 'TAKER_PRIVATE_KEY', 'GITHUB_OUTPUT') {
    if (-not [Environment]::GetEnvironmentVariable($name)) {
        throw "$name is empty, so the App's installations can't be read."
    }
}

$jwt = New-AppJwt -ClientId $env:TAKER_CLIENT_ID -PrivateKey $env:TAKER_PRIVATE_KEY
$headers = @{ Authorization = "Bearer $jwt"; Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
$installations = [System.Collections.Generic.List[object]]::new()

for ($page = 1; ; $page++) {
    $listed = @(Invoke-RestMethod -Uri "$ApiUri/app/installations?per_page=100&page=$page" -Headers $headers |
            ForEach-Object { $_ } | Where-Object { $null -ne $_ })

    foreach ($installation in $listed) {
        $installations.Add($installation)
    }

    if ($listed.Count -lt 100) {
        break
    }
}

$owners = @(Select-TakerOwner -Installation @($installations))
Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "owners=$(ConvertTo-Json -InputObject $owners -Compress)"
Write-Host "The taker's App is installed on $($owners.Count) $(if ($owners.Count -eq 1) { 'owner' } else { 'owners' })."
