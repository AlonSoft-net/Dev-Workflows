#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Exports the source of each repository whose SDK take needs a new commit, at dev's tip, for Restore-SdkLock.ps1 to
restore with the patch it takes.

.DESCRIPTION
It reads, through the token GH_TOKEN, each repository of the owner that opts in, as Take-Sdk.ps1 does, and where the
taker's next step makes the commit taking a patch, on a branch it doesn't have yet or one that doesn't hold dev's tip,
it downloads dev's tip as an archive. It writes into OutputPath, which it creates and which must hold nothing, each
archive as <folder>.zip, where the folder is the take's number, and takes.json, a list of the takes: each one's
repository, dev commit, pinned SDK, the version it takes, the global.json files that pin it, and its folder. It writes
nothing to GitHub.

A repository whose take can't be read is left out, for Take-Sdk.ps1, which reads it again, to report. An archive it
can't download fails the run once every other is written. Its log can be public, so it masks the name of every
repository it reaches before it prints anything, and names none in what it prints.

.PARAMETER Owner
The owner whose repositories it reads, which the token reaches.

.PARAMETER AppSlug
The slug of the taker's GitHub App, whose bot authors the commits the taker makes, so its own branches are told apart.

.PARAMETER OutputPath
The folder the archives and takes.json are written into.

.PARAMETER ApiUri
GitHub's API.

.PARAMETER FeedUri
Microsoft's release feed for a channel, {channel} standing for the channel, as 11.0.

.EXAMPLE
./automation/taker/Export-SdkSource.ps1 -Owner sample-org -AppSlug sample-taker -OutputPath ./sources
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+$')] [string] $Owner,
    [Parameter(Mandatory)] [ValidatePattern('^[\w-]+$')] [string] $AppSlug,
    [Parameter(Mandatory)] [string] $OutputPath,
    [string] $ApiUri = 'https://api.github.com',
    [string] $FeedUri = 'https://builds.dotnet.microsoft.com/dotnet/release-metadata/{channel}/releases.json'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Taker.psm1') -Force

if (-not $env:GH_TOKEN) {
    throw 'GH_TOKEN holds no token for the owner''s repositories.'
}

if ((Test-Path -LiteralPath $OutputPath) -and @(Get-ChildItem -LiteralPath $OutputPath -Force).Count -gt 0) {
    throw "$OutputPath holds files already, so the sources to restore can't be told from them."
}

$null = New-Item -ItemType Directory -Force -Path $OutputPath
$bot = "$($AppSlug)[bot]"
$listing = Get-TakerRepository -Owner $Owner
$takes = [System.Collections.Generic.List[object]]::new()
$failedCount = 0

foreach ($repository in $listing.Repositories) {
    $name = $repository.full_name

    try {
        $patch = Read-SdkPatch -Repository $name -FeedUri $FeedUri

        if (-not $patch -or -not $patch.Newest -or $patch.ImagePinCount -gt 0) {
            continue
        }

        $state = Read-TakeBranch -Repository $name -Branch "integration/sdk-$($patch.Newest)" -DevCommit $patch.DevCommit -Bot $bot
        $step = Get-SdkTakeStep -BranchExists ($null -ne $state.Ref) -IsOwnBranch $state.IsOwn -HoldsDev $state.HoldsDev `
            -Now ([datetimeoffset]::UtcNow)
    }
    catch {
        Write-Host "A repository's take couldn't be read, so its source isn't exported: $(Hide-RepositoryName -Text $_.Exception.Message -Repository $repository)"
        continue
    }

    if ($step -cnotin 'Start', 'Rebuild') {
        continue
    }

    $folder = "$($takes.Count + 1)"
    $archive = "$folder.zip"

    try {
        $headers = @{ Authorization = "Bearer $env:GH_TOKEN"; Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
        $ProgressPreference = 'SilentlyContinue'
        $null = Invoke-WebRequest -Uri "$ApiUri/repos/$name/zipball/$($patch.DevCommit)" -Headers $headers -OutFile (Join-Path $OutputPath $archive)
    }
    catch {
        $failedCount++
        Remove-Item -LiteralPath (Join-Path $OutputPath $archive) -Force -ErrorAction SilentlyContinue
        Write-Host "A repository's source couldn't be exported: $(Hide-RepositoryName -Text $_.Exception.Message -Repository $repository)"
        continue
    }

    $takes.Add([ordered]@{
            repository = $name
            devCommit  = $patch.DevCommit
            pinned     = $patch.Pins.Pinned
            version    = $patch.Newest
            pinFiles   = @($patch.Pins.Files | ForEach-Object { $_.Path })
            folder     = $folder
        })
}

$json = ConvertTo-Json -InputObject @($takes) -Depth 4
[System.IO.File]::WriteAllText((Join-Path $OutputPath 'takes.json'), "$json`n")
$sources = if ($takes.Count -eq 1) { 'source' } else { 'sources' }
$optedIn = $listing.Repositories.Count
Write-Host "Exported $($takes.Count) $sources to restore, of $optedIn $(if ($optedIn -eq 1) { 'repository' } else { 'repositories' }) opted in."

if ($failedCount -gt 0) {
    Write-Host "$failedCount $(if ($failedCount -eq 1) { 'source' } else { 'sources' }) couldn't be exported."
    exit 1
}

exit 0
