#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Takes each new patch of the .NET SDK a repository pins into its dev, through an integration run, in each repository of
an owner that the SDK taker's GitHub App is installed in and that opts in.

.DESCRIPTION
A repository opts in by holding the file .github/sdk-taker.json on dev; the taker reads only that the file is there.
For each repository the token GH_TOKEN reaches that opts in, and whose global.json files on dev, at any depth, pin a
released SDK, the
taker reads Microsoft's release feed for the pinned channel, and finds the newest patch of the pinned feature band, as
Select-SdkPatch does. Files that pin different released versions fail the repository's take, and so does a Dockerfile,
a Containerfile, a compose file or a devcontainer.json that names the SDK's image, mcr.microsoft.com/dotnet/sdk, at a
fixed patch, since the take would leave it behind. Where the patch is newer than the pin, the taker takes it through
the branch integration/sdk-<version>:

- It makes the commit "build: take the .NET SDK <version>", which moves the pin in each of those files and changes
  nothing else, on dev's tip through GitHub's API, which signs it, and creates the branch at it. The push runs the
  project's full workflow there, the one the release workflow's release check names.
- Once that run passes, it fast-forwards dev to the commit and removes the branch. Where dev moved meanwhile, it makes
  the commit again on dev's tip, and the run repeats.
- Where the run failed having kept the lock files the patch moves, as the artifact sdk-locks that actions/sdk-locks
  keeps, and the branch's commit carries no lock file, it makes the commit again on dev's tip with them, and the run
  repeats.
- Any other run that doesn't pass leaves dev and the branch as they are, for the CI watcher to report.
- A branch of that name whose commit it didn't make is someone's take by hand, which it leaves alone. It removes its own
  branches of every other released version, which a newer patch or a take by hand superseded, and leaves every branch
  whose name holds no released version.

It waits up to WaitMinutes for the runs it's waiting on, reading them every PollSeconds, and its next run reads a run
still going at the end. Its log is public, so it masks the name of every repository it reaches before it prints
anything, and names none in what it prints. A repository it can't read or write fails the run, and so does a branch
the full workflow never ran on.

.PARAMETER Owner
The owner whose repositories it takes patches into, which the token reaches.

.PARAMETER AppSlug
The slug of the taker's GitHub App, whose bot authors the commits the taker makes, so its own branches are told apart.

.PARAMETER WaitMinutes
How long it waits for the full workflow's runs on the branches it started or found running.

.PARAMETER PollSeconds
How often it reads those runs while it waits.

.PARAMETER ReleaseWorkflow
The file name of each project's release workflow, whose release check names the project's full workflow.

.PARAMETER FeedUri
Microsoft's release feed for a channel, {channel} standing for the channel, as 11.0.

.EXAMPLE
./taker/Take-Sdk.ps1 -Owner sample-org -AppSlug sample-taker
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+$')] [string] $Owner,
    [Parameter(Mandatory)] [ValidatePattern('^[\w-]+$')] [string] $AppSlug,
    [ValidateRange(0, 300)] [int] $WaitMinutes = 90,
    [ValidateRange(0, 600)] [int] $PollSeconds = 120,
    [string] $ReleaseWorkflow = 'release.yml',
    [string] $FeedUri = 'https://builds.dotnet.microsoft.com/dotnet/release-metadata/{channel}/releases.json'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'actions' 'DevWorkflows.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'Taker.psm1') -Force

if (-not $env:GH_TOKEN) {
    throw 'GH_TOKEN holds no token for the owner''s repositories.'
}

$branchPrefix = 'integration/sdk-'
$lockArtifact = 'sdk-locks'
$bot = "$($AppSlug)[bot]"
$sandbox = Join-Path $PSScriptRoot '..' '.sandbox'

# The text of a file the contents API gives.
function ConvertFrom-ContentText {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Content)

    [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($Content -replace '\s', '')))
}

# Whether the taker made a commit: its App's bot authored it.
function Test-OwnCommit {
    param([Parameter(Mandatory)] [object] $Commit)

    $null -ne $Commit.author -and "$($Commit.author.login)" -ceq $bot
}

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

# Each entry of a tree, at any depth.
function Get-TreeEntry {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Tree)

    $listing = Invoke-GitHubApi -Path "repos/$Repository/git/trees/$($Tree)?recursive=1"

    if ($listing.truncated) {
        throw "dev's tree is too large for GitHub to list whole, so its global.json files can't all be found."
    }

    @($listing.tree)
}

# Each global.json among a tree's entries, at any depth, with its Path, Mode and Text.
function Get-GlobalJsonFile {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Entry)

    foreach ($file in $Entry) {
        if ($file.type -ceq 'blob' -and $file.path -cmatch '(^|/)global\.json$') {
            $blob = Invoke-GitHubApi -Path "repos/$Repository/git/blobs/$($file.sha)"
            [pscustomobject]@{ Path = $file.path; Mode = $file.mode; Text = ConvertFrom-ContentText -Content $blob.content }
        }
    }
}

# Each file among a tree's entries, at any depth, that can name a container image, a Dockerfile, a Containerfile, a
# compose file or a devcontainer.json, with its Path and Text.
function Get-ImageFile {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Entry)

    $named = '(^|/)((Dockerfile|Containerfile)[^/]*|[^/]+\.(dockerfile|containerfile)|(docker-)?compose[^/]*\.ya?ml|\.?devcontainer\.json)$'

    foreach ($file in $Entry) {
        if ($file.type -ceq 'blob' -and $file.path -imatch $named) {
            $blob = Invoke-GitHubApi -Path "repos/$Repository/git/blobs/$($file.sha)"
            [pscustomobject]@{ Path = $file.path; Text = ConvertFrom-ContentText -Content $blob.content }
        }
    }
}

# Each lock file the artifact sdk-locks holds, with its Path, Mode and Text. Every file it holds is a packages.lock.json
# that dev's tree holds at the same path, or the artifact is refused.
function Get-MovedLock {
    param([Parameter(Mandatory)] [object] $Artifact, [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Entry)

    $held = @{}

    foreach ($file in $Entry) {
        if ($file.type -ceq 'blob' -and $file.path -cmatch '(^|/)packages\.lock\.json$') {
            $held[$file.path] = $file.mode
        }
    }

    $null = New-Item -ItemType Directory -Force -Path $sandbox
    $folder = Join-Path $sandbox "take-sdk-$([guid]::NewGuid().ToString('N'))"
    $archive = "$folder.zip"

    try {
        $headers = @{ Authorization = "Bearer $env:GH_TOKEN"; Accept = 'application/vnd.github+json' }
        $ProgressPreference = 'SilentlyContinue'
        $null = Invoke-WebRequest -Uri $Artifact.archive_download_url -Headers $headers -OutFile $archive
        Add-Type -AssemblyName System.IO.Compression.ZipFile
        [System.IO.Compression.ZipFile]::ExtractToDirectory($archive, $folder)
        $files = @(foreach ($file in Get-ChildItem -LiteralPath $folder -Recurse -File -Force) {
                $path = [System.IO.Path]::GetRelativePath($folder, $file.FullName).Replace('\', '/')
                [pscustomobject]@{ Path = $path; FullName = $file.FullName }
            })
        $strangers = @($files | Where-Object { -not $held.ContainsKey($_.Path) })

        if ($files.Count -eq 0 -or $strangers.Count -gt 0) {
            $counts = "$($files.Count) files, $($strangers.Count) of them no lock file dev holds"
            throw "The artifact $lockArtifact holds $counts, so the taker commits none of them."
        }

        $encoding = [System.Text.UTF8Encoding]::new($false, $true)

        foreach ($file in $files) {
            $text = $encoding.GetString([System.IO.File]::ReadAllBytes($file.FullName))
            [pscustomobject]@{ Path = $file.Path; Mode = $held[$file.Path]; Text = $text }
        }
    }
    finally {
        Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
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
# Failed, NeverStarted or NotOwn.
function Invoke-TakePass {
    param([Parameter(Mandatory)] [string] $Repository)

    $dev = Invoke-GitHubApi -Path "repos/$Repository/git/ref/heads/dev" -AllowNotFound

    if (-not $dev) {
        return 'Nothing'
    }

    $devCommit = $dev.object.sha
    $devTree = (Invoke-GitHubApi -Path "repos/$Repository/git/commits/$devCommit").tree.sha
    $entries = @(Get-TreeEntry -Repository $Repository -Tree $devTree)
    $pins = Get-SdkPinSet -File @(Get-GlobalJsonFile -Repository $Repository -Entry $entries)
    $newest = $null

    if ($pins -and $pins.Pinned -match '^(?<channel>\d+\.\d+)\.\d{3}$') {
        $feed = Invoke-RestMethod -Uri $FeedUri.Replace('{channel}', $Matches['channel'])
        $newest = Select-SdkPatch -Pinned $pins.Pinned -Available @(Get-FeedSdkVersion -Feed $feed)
    }

    foreach ($ref in @(Invoke-GitHubApi -Path "repos/$Repository/git/matching-refs/heads/$branchPrefix")) {
        $version = $ref.ref.Substring("refs/heads/$branchPrefix".Length)

        if ($version -cmatch '^\d+\.\d+\.\d{3}$' -and $version -cne $newest -and
            (Test-OwnCommit -Commit (Invoke-GitHubApi -Path "repos/$Repository/commits/$($ref.object.sha)"))) {
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/$branchPrefix$version" -Method DELETE
        }
    }

    if (-not $newest) {
        return 'Nothing'
    }

    $imagePins = @(Get-SdkImagePin -File @(Get-ImageFile -Repository $Repository -Entry $entries))

    if ($imagePins.Count -gt 0) {
        $naming = if ($imagePins.Count -eq 1) { '1 file names' } else { "$($imagePins.Count) files name" }
        throw ("$naming the SDK's image, mcr.microsoft.com/dotnet/sdk, at a fixed patch, which a take of $newest would leave " +
            'behind, so the take waits until the image''s tag is read from global.json.')
    }

    $branch = "$branchPrefix$newest"
    $ref = Invoke-GitHubApi -Path "repos/$Repository/git/ref/heads/$branch" -AllowNotFound
    $tip = if ($ref) { Invoke-GitHubApi -Path "repos/$Repository/commits/$($ref.object.sha)" } else { $null }
    $isOwn = $null -ne $tip -and (Test-OwnCommit -Commit $tip)
    $holdsDev = $null -ne $tip -and @($tip.parents).Count -eq 1 -and $tip.parents[0].sha -ceq $devCommit
    $run = $null

    if ($isOwn -and $holdsDev) {
        $workflow = Get-FullWorkflow -Repository $Repository -Commit $devCommit
        $query = "branch=$([uri]::EscapeDataString($branch))&event=push&head_sha=$($tip.sha)&per_page=20"
        $runs = Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$workflow/runs?$query"
        $run = @($runs.workflow_runs) | Where-Object { $_.head_sha -ceq $tip.sha } | Sort-Object -Property id -Descending |
            Select-Object -First 1
    }

    $artifact = $null

    if ($run -and $run.status -ceq 'completed' -and $run.conclusion -cne 'success') {
        $kept = Invoke-GitHubApi -Path "repos/$Repository/actions/runs/$($run.id)/artifacts?name=$lockArtifact"
        $artifact = @($kept.artifacts) | Where-Object { $_.name -ceq $lockArtifact -and -not $_.expired } | Select-Object -First 1
    }

    $changed = if ($tip -and $tip.PSObject.Properties['files']) { @($tip.files) } else { @() }
    $carriesLocks = @($changed | Where-Object { "$($_.filename)" -cmatch '(^|/)packages\.lock\.json$' }).Count -gt 0
    $committedAt = if ($tip) { $tip.commit.committer.date } else { $null }
    $step = Get-SdkTakeStep -BranchExists ($null -ne $ref) -IsOwnBranch $isOwn -HoldsDev $holdsDev -Run $run `
        -MovedLocks ($null -ne $artifact) -CarriesLocks $carriesLocks -CommittedAt $committedAt -Now ([datetimeoffset]::UtcNow)

    switch ($step) {
        'Start' {
            $commit = New-TakeCommit -Repository $Repository -DevCommit $devCommit -DevTree $devTree -PinFile $pins.Files -Version $newest
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs" -Method POST -Body @{ ref = "refs/heads/$branch"; sha = $commit }
            return 'Started'
        }
        'Rebuild' {
            $commit = New-TakeCommit -Repository $Repository -DevCommit $devCommit -DevTree $devTree -PinFile $pins.Files -Version $newest
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/$branch" -Method PATCH -Body @{ sha = $commit; force = $true }
            return 'Started'
        }
        'Relock' {
            $locks = @(Get-MovedLock -Artifact $artifact -Entry $entries)
            $commit = New-TakeCommit -Repository $Repository -DevCommit $devCommit -DevTree $devTree -PinFile $pins.Files -LockFile $locks `
                -Version $newest
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/$branch" -Method PATCH -Body @{ sha = $commit; force = $true }
            return 'Started'
        }
        'Land' {
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/dev" -Method PATCH -Body @{ sha = $tip.sha; force = $false }
            $null = Invoke-GitHubApi -Path "repos/$Repository/git/refs/heads/$branch" -Method DELETE
            return 'Landed'
        }
        default {
            return $step
        }
    }
}

$reached = [System.Collections.Generic.List[object]]::new()

for ($page = 1; ; $page++) {
    $listed = @((Invoke-GitHubApi -Path "installation/repositories?per_page=100&page=$page").repositories)

    foreach ($repository in $listed) {
        Write-Host "::add-mask::$($repository.full_name)"
        Write-Host "::add-mask::$($repository.name)"

        if ($repository.owner.login -ieq $Owner) {
            $reached.Add($repository)
        }
    }

    if ($listed.Count -lt 100) {
        break
    }
}

$counts = @{ Commit = 0; Landed = 0; Failed = 0; NotOwn = 0; NeverStarted = 0; Unread = 0 }
$repositories = [System.Collections.Generic.List[object]]::new()

# A repository opts in by holding .github/sdk-taker.json on dev, which a repository without dev can't.
foreach ($repository in $reached) {
    try {
        $optIn = Invoke-GitHubApi -Path "repos/$($repository.full_name)/contents/.github/sdk-taker.json?ref=dev" -AllowNotFound
    }
    catch {
        $counts.Unread++
        $message = $_.Exception.Message.Replace($repository.full_name, '<repository>').Replace($repository.name, '<repository>')
        Write-Host "A repository's opt-in couldn't be read: $message"
        continue
    }

    if ($optIn -and "$($optIn.type)" -ceq 'file') {
        $repositories.Add($repository)
    }
}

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
            $message = $_.Exception.Message.Replace($repository.full_name, '<repository>').Replace($repository.name, '<repository>')
            Write-Host "A repository's take failed: $message"
            continue
        }

        switch ($outcome) {
            'Started' { $counts.Commit++; $waiting.Add($repository) }
            'Wait' { $waiting.Add($repository) }
            'Landed' { $counts.Landed++ }
            'Failed' { $counts.Failed++ }
            'NotOwn' { $counts.NotOwn++ }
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
    NeverStartedCount = $counts.NeverStarted
    UnreadCount       = $counts.Unread
}
Write-Host (Format-TakeSummary @summary)

if ($counts.Unread -gt 0 -or $counts.NeverStarted -gt 0) {
    exit 1
}

# The taker's own result, whatever exit code a refused call left behind.
exit 0
