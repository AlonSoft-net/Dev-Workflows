#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Takes each new patch of the .NET SDK a repository pins into its dev, through an integration run, in each repository of
an owner that the SDK taker's GitHub App is installed in and that opts in, with the lock files a restore moved.

.DESCRIPTION
A repository opts in where its dev-workflows.json on dev enables sdkTaker, as Get-TakerRepository reads it.
For each repository the token GH_TOKEN reaches that opts in, and whose global.json files on dev, at any depth, pin a
released SDK, the taker reads Microsoft's release feed for the pinned channel, and finds the newest patch of the pinned
feature band, as Select-SdkPatch does. Files that pin different released versions fail the repository's take, and so
does a Dockerfile, a Containerfile, a compose file or a devcontainer.json that names the SDK's image,
mcr.microsoft.com/dotnet/sdk, at a fixed patch, since the take would leave it behind. Where the patch is newer than the
pin, the taker takes it through the branch integration/sdk-<version>:

- It makes the commit "build: take the .NET SDK <version>", which moves the pin in each of those files and carries the
  lock files Restore-SdkLock.ps1 saved for dev's tip and that version, and changes nothing else, on dev's tip through
  GitHub's API, which signs it, and creates the branch at it. The push runs the project's full workflow there, the one
  the release workflow's release check names. Where no restore was saved for dev's tip, or the restore failed, the
  take waits for the next run, whose restore reads dev's tip again.
- Once that run passes, it fast-forwards dev to the commit and removes the branch. Where dev moved meanwhile, it makes
  the commit again on dev's tip, with the lock files of a restore of that tip.
- Any other run that doesn't pass leaves dev and the branch as they are, for the CI watcher to report.
- A branch of that name whose commit it didn't make is someone's take by hand, which it leaves alone. It removes its own
  branches of every other released version, which a newer patch or a take by hand superseded, and leaves every branch
  whose name holds no released version.

It runs no project code: it reads and writes through GitHub's API alone. It waits up to WaitMinutes for the runs it's
waiting on, reading them every PollSeconds, and its next run reads a run still going at the end. Its log can be public,
so it masks the name of every repository it reaches before it prints anything, and names none in what it prints. A
repository it can't read or write fails the run, and so does a branch the full workflow never ran on, and a restore
that saved anything but lock files dev holds.

.PARAMETER Owner
The owner whose repositories it takes patches into, which the token reaches.

.PARAMETER AppSlug
The slug of the taker's GitHub App, whose bot authors the commits the taker makes, so its own branches are told apart.

.PARAMETER RestoredPath
The folder Restore-SdkLock.ps1 wrote: restored.json, and the lock files each restore moved.

.PARAMETER WaitMinutes
How long it waits for the full workflow's runs on the branches it started or found running.

.PARAMETER PollSeconds
How often it reads those runs while it waits.

.PARAMETER ReleaseWorkflow
The file name of each project's release workflow, whose release check names the project's full workflow.

.PARAMETER FeedUri
Microsoft's release feed for a channel, {channel} standing for the channel, as 11.0.

.EXAMPLE
./automation/taker/Take-Sdk.ps1 -Owner sample-org -AppSlug sample-taker -RestoredPath ./locks
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+$')] [string] $Owner,
    [Parameter(Mandatory)] [ValidatePattern('^[\w-]+$')] [string] $AppSlug,
    [Parameter(Mandatory)] [string] $RestoredPath,
    [ValidateRange(0, 300)] [int] $WaitMinutes = 90,
    [ValidateRange(0, 600)] [int] $PollSeconds = 120,
    [string] $ReleaseWorkflow = 'release.yml',
    [string] $FeedUri = 'https://builds.dotnet.microsoft.com/dotnet/release-metadata/{channel}/releases.json'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force
Import-Module (Join-Path $PSScriptRoot 'Taker.psm1') -Force

if (-not $env:GH_TOKEN) {
    throw 'GH_TOKEN holds no token for the owner''s repositories.'
}

$restoredList = Join-Path $RestoredPath 'restored.json'

if (-not (Test-Path -LiteralPath $restoredList -PathType Leaf)) {
    throw "$RestoredPath holds no restored.json, so the lock files a restore moved can't be read."
}

$branchPrefix = 'integration/sdk-'
$bot = "$($AppSlug)[bot]"
$sandbox = Join-Path $PSScriptRoot '..' '.sandbox'
$restores = @(Get-Content -Raw -LiteralPath $restoredList | ConvertFrom-Json | ForEach-Object { $_ })

# The file name of the project's full workflow, which its release workflow's release check names.
function Get-FullWorkflow {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Commit)

    $file = Invoke-GitHubApi -Path "repos/$Repository/contents/.github/workflows/$($ReleaseWorkflow)?ref=$Commit" -AllowNotFound

    if (-not $file) {
        throw "$ReleaseWorkflow isn't on dev, so the full workflow can't be read."
    }

    $null = New-Item -ItemType Directory -Force -Path $sandbox
    $path = Join-Path $sandbox "take-sdk-$([guid]::NewGuid().ToString('N')).yml"

    try {
        [System.IO.File]::WriteAllText($path, (ConvertFrom-ContentText -Content $file.content))
        $inputs = Get-ReleaseCheckInput -Path $path
    }
    finally {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }

    if ($null -eq $inputs -or -not $inputs.Contains('gate-workflow')) {
        throw "$ReleaseWorkflow calls no release check with a gate-workflow, so the full workflow can't be read."
    }

    $inputs['gate-workflow']
}

# The restore saved for a repository's dev commit and the SDK version it takes, or nothing.
function Find-Restore {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $DevCommit, [Parameter(Mandatory)] [string] $Version)

    $restores | Where-Object {
        "$($_.repository)" -ieq $Repository -and "$($_.devCommit)" -ceq $DevCommit -and "$($_.version)" -ceq $Version
    } | Select-Object -First 1
}

# Each lock file a restore saved, with its Path, Mode and Text. Every file it saved is a packages.lock.json that dev's tree
# holds at the same path, or the restore is refused.
function Get-RestoredLock {
    param([Parameter(Mandatory)] [object] $Restore, [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Entry)

    if ("$($Restore.folder)" -notmatch '^\d+$') {
        throw "The restore names the folder '$($Restore.folder)', which isn't a number, so the taker reads none of it."
    }

    $folder = Join-Path $RestoredPath $Restore.folder

    if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
        return
    }

    $held = @{}

    foreach ($file in $Entry) {
        if ($file.type -ceq 'blob' -and $file.path -cmatch '(^|/)packages\.lock\.json$') {
            $held[$file.path] = $file.mode
        }
    }

    $files = @(foreach ($file in Get-ChildItem -LiteralPath $folder -Recurse -File -Force) {
            $path = [System.IO.Path]::GetRelativePath($folder, $file.FullName).Replace('\', '/')
            [pscustomobject]@{ Path = $path; FullName = $file.FullName }
        })
    $strangers = @($files | Where-Object { -not $held.ContainsKey($_.Path) })

    if ($strangers.Count -gt 0) {
        $counts = "$($files.Count) files, $($strangers.Count) of them no lock file dev holds"
        throw "The restore saved $counts, so the taker commits none of them."
    }

    $encoding = [System.Text.UTF8Encoding]::new($false, $true)

    foreach ($file in $files) {
        $text = $encoding.GetString([System.IO.File]::ReadAllBytes($file.FullName))
        [pscustomobject]@{ Path = $file.Path; Mode = $held[$file.Path]; Text = $text }
    }
}

# The commit taking an SDK version on dev's tip, which moves the pin in each global.json given and carries each lock
# file given, made through GitHub's API so GitHub signs it.
function New-TakeCommit {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $DevCommit,
        [Parameter(Mandatory)] [string] $DevTree,
        [Parameter(Mandatory)] [object[]] $PinFile,
        [AllowEmptyCollection()] [object[]] $LockFile = @(),
        [Parameter(Mandatory)] [string] $Version
    )

    $entries = @(foreach ($file in $PinFile) {
            @{ path = $file.Path; mode = $file.Mode; type = 'blob'; content = (Set-SdkPin -Text $file.Text -Version $Version) }
        }) + @(foreach ($file in $LockFile) {
            @{ path = $file.Path; mode = $file.Mode; type = 'blob'; content = $file.Text }
        })
    $tree = Invoke-GitHubApi -Path "repos/$Repository/git/trees" -Method POST -Body @{ base_tree = $DevTree; tree = $entries }
    $commit = Invoke-GitHubApi -Path "repos/$Repository/git/commits" -Method POST -Body @{
        message = "build: take the .NET SDK $Version"
        tree    = $tree.sha
        parents = @($DevCommit)
    }

    if (-not $commit.verification.verified) {
        $reason = $commit.verification.reason
        throw "GitHub didn't sign the commit taking the .NET SDK $Version, as $reason, so dev's rulesets would refuse it."
    }

    $commit.sha
}

# One pass of a repository's take, from where it stands on GitHub, and what came of it: Nothing, Started, Wait, Landed,
# Failed, NeverStarted, NotOwn or Unrestored.
function Invoke-TakePass {
    param([Parameter(Mandatory)] [string] $Repository)

    $patch = Read-SdkPatch -Repository $Repository -FeedUri $FeedUri

    if (-not $patch) {
        return 'Nothing'
    }

    foreach ($ref in @(Invoke-GitHubApi -Path "repos/$Repository/git/matching-refs/heads/$branchPrefix")) {
        $version = $ref.ref.Substring("refs/heads/$branchPrefix".Length)

        if ($version -cmatch '^\d+\.\d+\.\d{3}$' -and $version -cne $patch.Newest -and
            (Test-OwnCommit -Commit (Invoke-GitHubApi -Path "repos/$Repository/commits/$($ref.object.sha)") -Bot $bot)) {
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/$branchPrefix$version" -Method DELETE
        }
    }

    if (-not $patch.Newest) {
        return 'Nothing'
    }

    if ($patch.ImagePinCount -gt 0) {
        throw (Format-SdkImageRefusal -Count $patch.ImagePinCount -Version $patch.Newest)
    }

    $branch = "$branchPrefix$($patch.Newest)"
    $state = Read-TakeBranch -Repository $Repository -Branch $branch -DevCommit $patch.DevCommit -Bot $bot
    $run = $null

    if ($state.IsOwn -and $state.HoldsDev) {
        $workflow = Get-FullWorkflow -Repository $Repository -Commit $patch.DevCommit
        $query = "branch=$([uri]::EscapeDataString($branch))&event=push&head_sha=$($state.Tip.sha)&per_page=20"
        $runs = Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$workflow/runs?$query"
        $run = @($runs.workflow_runs) | Where-Object { $_.head_sha -ceq $state.Tip.sha } | Sort-Object -Property id -Descending |
            Select-Object -First 1
    }

    $committedAt = if ($state.Tip) { $state.Tip.commit.committer.date } else { $null }
    $step = Get-SdkTakeStep -BranchExists ($null -ne $state.Ref) -IsOwnBranch $state.IsOwn -HoldsDev $state.HoldsDev -Run $run `
        -CommittedAt $committedAt -Now ([datetimeoffset]::UtcNow)

    switch ($step) {
        { $_ -in 'Start', 'Rebuild' } {
            $restore = Find-Restore -Repository $Repository -DevCommit $patch.DevCommit -Version $patch.Newest

            if (-not $restore -or ($restore.PSObject.Properties['failure'] -and $restore.failure)) {
                return 'Unrestored'
            }

            $locks = @(Get-RestoredLock -Restore $restore -Entry $patch.Entries)
            $commit = New-TakeCommit -Repository $Repository -DevCommit $patch.DevCommit -DevTree $patch.DevTree -PinFile $patch.Pins.Files `
                -LockFile $locks -Version $patch.Newest

            if ($step -ceq 'Start') {
                $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs" -Method POST -Body @{ ref = "refs/heads/$branch"; sha = $commit }
            }
            else {
                $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/$branch" -Method PATCH -Body @{ sha = $commit; force = $true }
            }

            return 'Started'
        }
        'Land' {
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/dev" -Method PATCH -Body @{ sha = $state.Tip.sha; force = $false }
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/$branch" -Method DELETE
            return 'Landed'
        }
        default {
            return $step
        }
    }
}

$listing = Get-TakerRepository -Owner $Owner
$repositories = $listing.Repositories
$counts = @{ Commit = 0; Landed = 0; Failed = 0; NotOwn = 0; Unrestored = 0; NeverStarted = 0; Unread = $listing.UnreadCount }
$deadline = [datetimeoffset]::UtcNow.AddMinutes($WaitMinutes)
$pending = @($repositories)

while ($true) {
    $waiting = [System.Collections.Generic.List[object]]::new()

    foreach ($repository in $pending) {
        try {
            $outcome = Invoke-TakePass -Repository $repository.full_name
        }
        catch {
            $counts.Unread++
            Write-Host "A repository's take failed: $(Hide-RepositoryName -Text $_.Exception.Message -Repository $repository)"
            continue
        }

        switch ($outcome) {
            'Started' { $counts.Commit++; $waiting.Add($repository) }
            'Wait' { $waiting.Add($repository) }
            'Landed' { $counts.Landed++ }
            'Failed' { $counts.Failed++ }
            'NotOwn' { $counts.NotOwn++ }
            'Unrestored' { $counts.Unrestored++ }
            'NeverStarted' { $counts.NeverStarted++ }
        }
    }

    $pending = @($waiting)

    if ($pending.Count -eq 0 -or [datetimeoffset]::UtcNow -ge $deadline) {
        break
    }

    Start-Sleep -Seconds $PollSeconds
}

$summary = @{
    RepositoryCount   = $repositories.Count
    CommitCount       = $counts.Commit
    LandedCount       = $counts.Landed
    WaitingCount      = $pending.Count
    FailedCount       = $counts.Failed
    NotOwnCount       = $counts.NotOwn
    UnrestoredCount   = $counts.Unrestored
    NeverStartedCount = $counts.NeverStarted
    UnreadCount       = $counts.Unread
}
Write-Host (Format-TakeSummary @summary)

if ($counts.Unread -gt 0 -or $counts.NeverStarted -gt 0) {
    exit 1
}

# The taker's own result, whatever exit code a refused call left behind.
exit 0
