#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Saves a release's packages, as its GitHub release holds them, into a directory to publish from.

.DESCRIPTION
The first run for a tag takes the packages the full-gate run built, attaches them to the tag's GitHub release with a
SHA256SUMS file naming each package's digest, the digests last, and saves what the release then holds. A later run
for the same tag saves the attached packages again. A GitHub release that exists without its digests, as one an
earlier run left partway or one created by hand, has each file it holds checked before anything on it changes: a file
the release attaches, by name and digest, is kept, and any other file, or one an upload left unfinished, refuses the
run. The workflow writes its part of the notes between markers of its own, so notes written by hand beside it stay.
Notes that name dev-workflows:notes anywhere but in one start marker followed by one end marker refuse the run. Every
saved package is checked against its digest, and the directory is written to the step's outputs. An alpha's release
is its tag alone, so its run attaches nothing, and saves no package beside an empty digests file. The packages are
attached only where the baseline the release manifest records is the release's baseline still. The GitHub release's
notes list the packages the release publishes, from its release manifest, or say it publishes none, say why it
publishes every package where its baseline holds no release manifest or one of another fingerprint algorithm, and name
each package that baseline listed that it no longer lists.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER Tag
The release tag.

.PARAMETER GateRunId
The full-gate run the release check found, which holds the packages it built.

.PARAMETER PackagesArtifact
The name of the artifact the full-gate run keeps the packages in.

.PARAMETER Directory
The directory the packages are saved in.

.PARAMETER Name
The project's name, which titles the GitHub release with the version.

.PARAMETER Changelog
The changelog's path in the repository, which the GitHub release links to at the tag.

.EXAMPLE
./Save-ReleasePackage.ps1 -Repository <owner>/<repository> -Tag v1.0.0-preview.1 -GateRunId 123 -PackagesArtifact packages -Directory release -Name <Project>
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Repository,
    [Parameter(Mandatory)] [string] $Tag,
    [Parameter(Mandatory)] [string] $GateRunId,
    [Parameter(Mandatory)] [string] $PackagesArtifact,
    [Parameter(Mandatory)] [string] $Directory,
    [Parameter(Mandatory)] [string] $Name,
    [string] $Changelog = 'CHANGELOG.md'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

# The release manifest among the files of the full-gate run's packages, checked against the release.
function Read-ArtifactManifest {
    param([Parameter(Mandatory)] [System.IO.FileInfo[]] $Files)

    $manifestFile = @($Files | Where-Object Name -CEQ 'release-manifest.json')

    if ($manifestFile.Count -ne 1) {
        $holds = "holds $($manifestFile.Count) release-manifest.json files"
        throw "The artifact $PackagesArtifact of run $GateRunId $holds, where a release with packages has one, which the full gate's job that gathers the packages writes through actions/release-manifest."
    }

    $manifest = try { Get-Content -LiteralPath $manifestFile[0].FullName -Raw | ConvertFrom-Json -NoEnumerate } catch { $null }
    $problems = @(Test-ReleaseManifest -Manifest $manifest -Repository $Repository -Version $version)

    if ($problems.Count -gt 0) {
        throw "The release manifest in the artifact $PackagesArtifact of run $GateRunId $($problems -join ', ')."
    }

    $manifest
}

# The part of the GitHub release's notes that lists the packages the release publishes, from its release manifest, or
# says it publishes none, says why it publishes every package where the baseline it records holds no release manifest or
# one of another fingerprint algorithm, and names each package that baseline listed that it no longer lists.
function Get-ReleaseNote {
    param([Parameter(Mandatory)] [object] $Manifest, [Parameter(Mandatory)] [string] $Baseline)

    $listed = @($Manifest.packages.PSObject.Properties | ForEach-Object Name)
    $published = @($Manifest.packages.PSObject.Properties | Where-Object { "$($_.Value)" -ceq $version })
    $rows = @($published | ForEach-Object { "| $($_.Name) | $version |" })
    $lines = @(
        if ($published.Count -eq 0) {
            'It publishes no package, and carries every package it lists forward, at the version its release manifest gives.'
        }
        else {
            @('The packages it publishes:', '', '| Package | Version |', '| --- | --- |') + $rows + @('', 'It carries every other package it lists forward, at the version its release manifest gives.')
        }
    )
    $before = Read-RecordedBaseline -Repository $Repository -Manifest $Manifest -Directory $Baseline

    if ($before.Version -and -not $before.Manifest) {
        $lines += @('', "It publishes every package, since $($before.Version), the release it compares against, holds no release manifest.")
    }
    elseif ($before.Manifest -and $before.Manifest.fingerprints.algorithm -ne $Manifest.fingerprints.algorithm) {
        $algorithms = "algorithm $($before.Manifest.fingerprints.algorithm), and its own by algorithm $($Manifest.fingerprints.algorithm)"
        $lines += @('', "It publishes every package, since $($before.Version), the release it compares against, takes its fingerprints by $algorithms.")
    }

    if ($before.Manifest) {
        $removed = @($before.Manifest.packages.PSObject.Properties | ForEach-Object Name | Where-Object { $listed -notcontains $_ })

        if ($removed.Count -gt 0) {
            $lines += @('', "It no longer lists $($removed -join ', '), which $($before.Version) listed.")
        }
    }

    $lines -join "`n"
}

# The markers the workflow writes its part of a GitHub release's notes between.
$script:NotesStart = '<!-- dev-workflows:notes -->'
$script:NotesEnd = '<!-- /dev-workflows:notes -->'

# A GitHub release's notes with the workflow's part in them, between its markers: in place of the part the notes hold,
# or before the notes where they hold none. Fails where the markers are malformed or given more than once.
function Merge-ReleaseNote {
    param([AllowEmptyString()] [string] $Body, [Parameter(Mandatory)] [string] $Part)

    $block = "$script:NotesStart`n$Part`n$script:NotesEnd"
    $named = [regex]::Matches($Body, 'dev-workflows:notes').Count

    if ($named -eq 0) {
        if ($Body.Trim()) { return "$block`n`n$($Body.TrimStart())" }
        return $block
    }

    $from = $Body.IndexOf($script:NotesStart, [StringComparison]::Ordinal)
    $to = $Body.IndexOf($script:NotesEnd, [StringComparison]::Ordinal)
    $once = [regex]::Matches($Body, [regex]::Escape($script:NotesStart)).Count -eq 1 -and [regex]::Matches($Body, [regex]::Escape($script:NotesEnd)).Count -eq 1

    if ($named -ne 2 -or -not $once -or $from -gt $to) {
        $markers = "one $script:NotesStart followed by one $script:NotesEnd"
        throw "The GitHub release $Tag's notes name dev-workflows:notes other than in $markers, so the workflow's part can't be told from notes written by hand. Correct the markers in its notes, and run the release again."
    }

    $Body.Substring(0, $from) + $block + $Body.Substring($to + $script:NotesEnd.Length)
}

function Invoke-GitHubCli {
    param([Parameter(Mandatory)] [string[]] $Argument)

    $called = Invoke-NativeCommand -Command gh -Arguments $Argument

    if ($called.Code -ne 0) {
        throw "gh $($Argument -join ' ') failed with exit code $($called.Code): $($called.Text)"
    }
}

$version = $Tag -replace '^v', ''

if ($version -cmatch '-alpha\.') {
    $null = New-Item -ItemType Directory -Path $Directory -Force
    New-DigestFile -Directory $Directory -Path (Join-Path $Directory 'SHA256SUMS')
    Write-Host "$Tag is an alpha, whose release is its tag alone, so no package is attached or saved."

    if ($env:GITHUB_OUTPUT) {
        Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "directory=$((Resolve-Path -LiteralPath $Directory).Path)"
    }

    return
}

$release = Invoke-GitHubApi -Path "repos/$Repository/releases/tags/$Tag" -AllowNotFound
$attached = @(Get-ReleaseAttachment -Release $release) -ccontains 'SHA256SUMS'
$unfinished = @(Get-ReleaseAttachment -Release $release -Unfinished)

# A release whose digests were attached holds no file an upload left unfinished, which would hold nothing to read.
if ($attached -and $unfinished.Count -gt 0) {
    throw "The GitHub release $Tag holds files the release can't keep: $(($unfinished | ForEach-Object { "$_, which an upload left unfinished" }) -join '; '). Remove them from the GitHub release, and run the release again."
}

if (-not $attached) {
    # The run's packages are staged in the runner's temporary folder, or the checkout's ignored .sandbox off a runner.
    $staging = Join-Path $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $PSScriptRoot '..' '..' '.sandbox' }) "release-packages-$([guid]::NewGuid().ToString('N'))"
    $baseline = "$staging-baseline"
    $existing = "$staging-existing"

    try {
        Save-RunArtifact -Repository $Repository -RunId $GateRunId -Name $PackagesArtifact -Directory $staging
        $files = @(Get-ChildItem -LiteralPath $staging -File -Recurse)

        if ($files.Count -eq 0) {
            throw "The artifact $PackagesArtifact of run $GateRunId holds no file."
        }

        $digests = Join-Path $staging 'SHA256SUMS'
        New-DigestFile -Directory $staging -Path $digests

        $notes = "What $Name $version changed is in the [changelog](https://github.com/$Repository/blob/$Tag/$Changelog)."

        # The release is held to the baseline its release manifest records until its packages are attached, which starts
        # its publication.
        $manifest = Read-ArtifactManifest -Files $files
        $baselineProblem = Test-ReleaseBaseline -Repository $Repository -Manifest $manifest -Directory $baseline

        if ($baselineProblem) {
            throw "$baselineProblem."
        }

        $notes += "`n`n" + (Get-ReleaseNote -Manifest $manifest -Baseline $baseline)

        $kept = @()

        if (-not $release) {
            $prerelease = if ($version.Contains('-')) { '--prerelease' } else { '--latest' }
            Invoke-GitHubCli -Argument 'release', 'create', $Tag, '--repo', $Repository, '--verify-tag', '--title', "$Name $version", '--notes', (Merge-ReleaseNote -Body '' -Part $notes), $prerelease
        }
        else {
            # A release whose digests were never attached published nothing. Each file it holds is kept where the release
            # attaches it, by name and digest, and refuses the run otherwise, every one checked before anything changes.
            $attaches = [System.Collections.Generic.Dictionary[string, System.IO.FileInfo]]::new([StringComparer]::Ordinal)
            foreach ($file in $files) { $attaches[$file.Name] = $file }
            $uploaded = @(Get-ReleaseAttachment -Release $release)
            $kept = @($uploaded | Where-Object { $attaches.ContainsKey($_) })
            $problems = [System.Collections.Generic.List[string]]::new()

            foreach ($asset in $release.assets) {
                if ($uploaded -cnotcontains $asset.name) {
                    $problems.Add("$($asset.name), which an upload left unfinished")
                }
                elseif (-not $attaches.ContainsKey($asset.name)) {
                    $problems.Add("$($asset.name), which the release doesn't attach")
                }
            }

            if ($kept.Count -gt 0) {
                $patterns = @($kept | ForEach-Object { '--pattern', $_ })
                Invoke-GitHubCli -Argument (@('release', 'download', $Tag, '--repo', $Repository, '--dir', $existing, '--clobber') + $patterns)

                foreach ($name in $kept) {
                    $theirs = (Get-FileHash -LiteralPath (Join-Path $existing $name) -Algorithm SHA256).Hash.ToLowerInvariant()
                    $ours = (Get-FileHash -LiteralPath $attaches[$name].FullName -Algorithm SHA256).Hash.ToLowerInvariant()

                    if ($theirs -cne $ours) {
                        $problems.Add("$name, whose digest $theirs isn't the full-gate run's $ours")
                    }
                }
            }

            if ($problems.Count -gt 0) {
                throw "The GitHub release $Tag holds files the release can't keep: $($problems -join '; '). Remove them from the GitHub release, and run the release again."
            }

            $body = if ($release.PSObject.Properties['body'] -and $release.body) { "$($release.body)" } else { '' }
            Invoke-GitHubCli -Argument 'release', 'edit', $Tag, '--repo', $Repository, '--notes', (Merge-ReleaseNote -Body $body -Part $notes)
        }

        $unattached = @($files | Where-Object { $kept -cnotcontains $_.Name })

        if ($unattached.Count -gt 0) {
            Invoke-GitHubCli -Argument (@('release', 'upload', $Tag, '--repo', $Repository) + $unattached.FullName)
        }

        Invoke-GitHubCli -Argument 'release', 'upload', $Tag, '--repo', $Repository, $digests
    }
    finally {
        Remove-Item -LiteralPath $staging, $baseline, $existing -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$null = New-Item -ItemType Directory -Path $Directory -Force
Invoke-GitHubCli -Argument 'release', 'download', $Tag, '--repo', $Repository, '--dir', $Directory, '--clobber'
$problems = @(Test-DigestFile -Directory $Directory)

if ($problems.Count -gt 0) {
    throw "The packages attached to $Tag don't match their digests: $($problems -join '; ')."
}

$saved = @(Get-ChildItem -LiteralPath $Directory -File | Where-Object { $_.Name -cne 'SHA256SUMS' })
Write-Host "Saved $($saved.Count) packages of $Tag to $Directory, each matching its digest."

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "directory=$((Resolve-Path -LiteralPath $Directory).Path)"
}
