#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs a pack job's comparison pass: packs its packages twice at the comparison version, holds the two builds'
fingerprints to each other, and decides each package's version against the release the product version compares
against.

.DESCRIPTION
It runs the pack command twice, in turn, each time in a fresh checkout at one fixed path, dev-workflows-comparison
beside the project's own checkout, so a repository checked out beside the project resolves from it as it does from the
checkout: first of the commit, then of another commit of the same tree on a branch of its own. Each build packs into
a folder of its own under the comparison folder, with the MSBuild properties of a .NET comparison build in
PACKAGE_PROPERTIES and the comparison version in PACKAGE_VERSION. Each package is fingerprinted with its documentation's
links into the repository at the product version's tag read as version-neutral, and the pass fails where any package's
two fingerprints differ. The version command and the pack command each run in a PowerShell of their own, as a
workflow's pwsh step runs its script, without GH_TOKEN, which carries the step's token. A commit that holds submodules
is refused, since the builds check out the commit without them. A worktree an earlier pass left at the builds' path is
removed, and the pass refuses where that path is the checkout itself or holds anything else.

It reads the release manifest of the release the product version compares against from its GitHub release, and decides
each package's version and its reason after the decisions of the pack jobs this one follows. It writes the job's
decisions to package-decisions.json, and the versions of this job's and the earlier jobs' packages, as a release
manifest lists them, to package-versions.json. It refuses a package that depends on another of the project's
packages, one the release manifest lists or one at the comparison version, where neither this job nor an earlier job's
decisions hold it.

Where the product version is released already, or is an alpha, which publishes no package, it names each package that
changed since the release it compares against and decides nothing, reading no earlier job's decisions.

The step's outputs name the paths of the two files and the module the pass ran with.

.PARAMETER Commit
The commit the run checks, which the workflow has checked out.

.PARAMETER VersionCommand
PowerShell that prints the product version the checked-out commit declares.

.PARAMETER PackCommand
PowerShell that packs the job's packages into the folder PACKAGES_DIRECTORY names, passing the MSBuild arguments
PACKAGE_PROPERTIES holds to .NET's pack and packing npm's packages at the version PACKAGE_VERSION holds.

.PARAMETER Earlier
A folder holding the decisions of the pack jobs this one follows, each a package-decisions.json; empty for a job that
follows none.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER Directory
The folder the job's decisions and versions are written to.

.PARAMETER Comparison
The folder the comparison builds pack into and the baseline's release manifest is read into.

.EXAMPLE
./Invoke-ComparisonPass.ps1 -Commit (git rev-parse HEAD) -VersionCommand '(Get-Content VERSION -Raw).Trim()' -PackCommand 'dotnet pack -c Release -o $env:PACKAGES_DIRECTORY ($env:PACKAGE_PROPERTIES -split " ")' -Repository sample-org/sample -Directory .sandbox/decisions -Comparison .sandbox/comparison
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[0-9a-f]{40}$')] [string] $Commit,
    [Parameter(Mandatory)] [string] $VersionCommand,
    [Parameter(Mandatory)] [string] $PackCommand,
    [string] $Earlier = '',
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
    [Parameter(Mandatory)] [string] $Directory,
    [Parameter(Mandatory)] [string] $Comparison
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$module = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1'))
Import-Module $module -Force

# A relative path is read from PowerShell's location, the checkout. .NET writes the files, and reads a relative path from
# the process's directory, so each is resolved in full.
$Directory = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Directory)
$Comparison = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Comparison)
$Earlier = if ($Earlier) { $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Earlier) } else { '' }
$checkout = (Get-Location).Path

# Runs git in the checkout, and returns what it wrote to stdout, or throws with what it wrote where it fails.
function Invoke-PassGit {
    param([Parameter(Mandatory)] [string[]] $Arguments)

    $called = Invoke-GitCommand -Path $checkout -Arguments $Arguments

    if ($called.Code -ne 0) {
        throw "git $($Arguments -join ' ') failed in $checkout with exit code $($called.Code): $($called.Text)"
    }

    @($called.Output | ForEach-Object { $_.Trim() })
}

# Writes a step output for each name and value.
function Write-PassOutput {
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Value)

    if ($env:GITHUB_OUTPUT) {
        Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value @($Value.Keys | ForEach-Object { "$_=$($Value[$_])" })
    }
}

# Writes an object as JSON, its lines ended by LF.
function Write-PassFile {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [object] $Value)

    [System.IO.File]::WriteAllText($Path, (($Value | ConvertTo-Json -Depth 10) -replace '\r\n', "`n") + "`n")
}

$checkedOut = @(Invoke-PassGit -Arguments 'rev-parse', 'HEAD')[0]

if ($checkedOut -cne $Commit) {
    throw "The workflow checked out $checkedOut in $checkout; the comparison pass is of the commit the run checks, $Commit."
}

# The comparison builds, at one path beside the checkout in turn: the commit, then another commit of its tree on a branch
# of its own. The path is removed before each build, so it's never the checkout's.
$source = Join-Path (Split-Path -Parent $checkout) 'dev-workflows-comparison'

if ([System.IO.Path]::GetFullPath($source) -eq [System.IO.Path]::GetFullPath($checkout)) {
    throw "The checkout is at $checkout, where the comparison pass builds beside it; check the repository out at another path."
}

# The project releases with this release, so its file holds none of the settings an earlier release took and this one
# doesn't.
$project = Read-CheckoutProjectFile -Workspace $checkout -Repository $Repository -Reader 'The comparison pass'
if ($project) { Assert-CurrentProjectFile -Project $project }

$outputs = [ordered]@{ decisions = ''; versions = ''; module = $module }

if ((Invoke-GitCommand -Path $checkout -Arguments 'cat-file', '-e', "$Commit`:.gitmodules").Code -eq 0) {
    throw "$Commit holds submodules, as its .gitmodules lists them, and the comparison pass's builds check out the commit without them, so a package built from a submodule's files would be fingerprinted without them."
}

$version = (Invoke-ProjectCommand -Name 'The version command' -Command $VersionCommand -Folder $checkout -Withhold 'GH_TOKEN' -ReadOutput).Trim()

if (-not (Test-VersionRule -Version $version)) {
    throw "The version command printed '$version', which isn't a version by the version rules."
}

# A version released already, or an alpha, publishes no package, so the pass decides nothing for it.
$released = @(Get-ReleaseVersion -Repository $Repository) -ccontains $version
$decides = -not $released -and $version -cnotmatch '-alpha\.'

# How the comparison builds pack and fingerprint, which every pack job of the release shares.
$setting = Get-ComparisonBuildSetting

# The decisions of the pack jobs this one follows.
$earlierFiles = @(
    if ($decides -and $Earlier) {
        if (-not (Test-Path -LiteralPath $Earlier -PathType Container)) {
            throw "The folder of earlier pack jobs' decisions, $Earlier, doesn't exist."
        }

        Get-ChildItem -LiteralPath $Earlier -File -Recurse -Filter 'package-decisions.json' | Sort-Object -Property FullName
    }
)

if ($decides -and $Earlier -and $earlierFiles.Count -eq 0) {
    throw "$Earlier holds no package-decisions.json of an earlier pack job."
}

# Each earlier job's decisions, read whole, so a file that can't be read is named.
$earlierParts = @(foreach ($file in $earlierFiles) { Read-PackageDecision -Path $file.FullName })

foreach ($item in $earlierParts) {
    if ($item.Version -cne $version) {
        throw "The earlier pack job's decisions in $($item.Path) are of $($item.Version), where this job packs $version."
    }

    if ($item.Algorithm -ne $setting.Algorithm) {
        $algorithms = "the algorithm $($item.Algorithm), where this job takes them by $($setting.Algorithm)"
        throw "The earlier pack job's decisions in $($item.Path) take fingerprints by $algorithms."
    }
}

$earlierDecisions = @($earlierParts | ForEach-Object { $_.Decisions })

# The release the product version compares against: the release before it, or the version's own where it's released.
$baselineFolder = Join-Path $Comparison 'baseline'
$baseline = if ($released) {
    [pscustomobject]@{ Version = $version; Manifest = Read-ReleaseManifest -Repository $Repository -Version $version -Directory $baselineFolder }
}
else {
    Read-BaselineManifest -Repository $Repository -Version $version -Directory $baselineFolder
}

foreach ($item in $earlierParts) {
    if ($item.Baseline -cne "$($baseline.Version)") {
        throw "The earlier pack job's decisions in $($item.Path) compare against '$($item.Baseline)', where this job compares against '$($baseline.Version)'."
    }

    if (-not $released -and $item.BaselineManifest -cne "$($baseline.Digest)") {
        $theirs = if ($item.BaselineManifest) { $item.BaselineManifest } else { 'none' }
        $ours = if ($baseline.Digest) { $baseline.Digest } else { 'none' }
        throw "The earlier pack job's decisions in $($item.Path) read $($baseline.Version)'s release manifest as $theirs, where this job reads it as $ours."
    }
}

$branch = 'dev-workflows/comparison'
$builds = @((Join-Path $Comparison 'first'), (Join-Path $Comparison 'second'))
$listed = @(if ($baseline.Manifest) { $baseline.Manifest.packages.PSObject.Properties.Name })
$related = @(@($earlierDecisions | ForEach-Object Id) + $listed | Sort-Object -Unique)

foreach ($index in 0, 1) {
    $name = @('first', 'second')[$index]

    $null = Invoke-PassGit -Arguments 'worktree', 'prune'

    # A worktree an earlier pass left at the builds' path is removed as a worktree, and anything else there is left.
    if (Test-Path -LiteralPath $source) {
        $worktrees = @(Invoke-PassGit -Arguments 'worktree', 'list', '--porcelain' | Where-Object { $_ -clike 'worktree *' } | ForEach-Object { [System.IO.Path]::GetFullPath($_.Substring(9)) })

        if ($worktrees -notcontains [System.IO.Path]::GetFullPath($source)) {
            throw "$source, where the comparison pass builds, holds something other than a worktree of $checkout, which the pass leaves as it is."
        }

        $null = Invoke-PassGit -Arguments 'worktree', 'remove', '--force', '--force', $source
    }

    if (Test-Path -LiteralPath $builds[$index]) {
        Remove-Item -LiteralPath $builds[$index] -Recurse -Force
    }

    if ($index -eq 0) {
        $null = Invoke-PassGit -Arguments 'worktree', 'add', '--quiet', '--detach', $source, $Commit
    }
    else {
        $other = @(Invoke-PassGit -Arguments '-c', 'user.name=Dev-Workflows', '-c', 'user.email=dev-workflows@users.noreply.github.com', 'commit-tree', "$Commit^{tree}", '-p', $Commit, '-m', "The comparison pass's second build of $Commit")[0]
        $null = Invoke-PassGit -Arguments 'worktree', 'add', '--quiet', '-B', $branch, $source, $other
    }

    $null = New-Item -ItemType Directory -Force -Path $builds[$index]
    $failures = [System.Collections.Generic.List[string]]::new()

    try {
        Invoke-ProjectCommand -Name "The pack command of the comparison pass's $name build" -Command $PackCommand -Folder $source -Environment @{ PACKAGES_DIRECTORY = $builds[$index]; PACKAGE_PROPERTIES = $setting.Properties -join ' '; PACKAGE_VERSION = $setting.Version } -Withhold 'GH_TOKEN'
    }
    catch {
        $failures.Add($_.Exception.Message)
    }

    # Each cleanup step runs whatever failed before it, and its failure is named with the build's.
    $cleanup = [System.Collections.Generic.List[string[]]]::new()
    $cleanup.Add(@('worktree', 'remove', '--force', $source))

    if ($index -eq 1) {
        $cleanup.Add(@('branch', '--delete', '--force', $branch))
    }

    foreach ($step in $cleanup) {
        try {
            $null = Invoke-PassGit -Arguments $step
        }
        catch {
            $failures.Add($_.Exception.Message)
        }
    }

    if ($failures.Count -gt 0) {
        throw ($failures -join ' ')
    }
}

$fingerprints = @(foreach ($build in $builds) { , @(Get-PackageFingerprint -Directory $build -Repository $Repository -Version $version -Related $related) })
$differences = @(Test-PackageFingerprint -Reference $fingerprints[0] -Difference $fingerprints[1])

if ($differences.Count -gt 0) {
    throw "The comparison pass's two builds of $Commit differ, so a package isn't reproducible or names its commit: $($differences -join '; ')."
}

$packages = $fingerprints[0]

if (-not $decides) {
    $why = if ($released) { 'is released already' } else { 'is an alpha, which publishes no package' }
    $of = if ($released) { 'its' } elseif ($baseline.Version) { "$($baseline.Version)'s" } else { '' }
    $since = if (-not $of) {
        'no release before it holds a release manifest to compare with'
    }
    elseif (-not $baseline.Manifest) {
        "$of GitHub release holds no release manifest to compare with"
    }
    elseif ($baseline.Manifest.fingerprints.algorithm -ne $setting.Algorithm) {
        "$of release manifest's fingerprints are of algorithm $($baseline.Manifest.fingerprints.algorithm), where the pass's are of $($setting.Algorithm), so it can't name what changed"
    }
    else {
        $changed = @(foreach ($package in $packages) {
                $recorded = $baseline.Manifest.fingerprints.packages.PSObject.Properties[$package.Id]
                if (-not $recorded -or "$($recorded.Value)" -cne $package.Fingerprint) { $package.Id }
            })
        $after = if ($released) { 'since' } else { "since $($baseline.Version)" }
        if ($changed.Count -eq 0) { "no package changed $after" } else { "changed $after`: $($changed -join ', ')" }
    }

    Write-Host "$version $why, so the comparison pass decides nothing; $since."
    Write-PassOutput -Value $outputs
    return
}

# A package that depends on another of the project's packages, which neither this job nor an earlier job holds, would
# lose the version that package takes, such as where an earlier job's decisions are missing. Such a dependency names
# the comparison version, since the fingerprints refuse one on a package the baseline lists at any other. An npm alias
# depends on the package it names.
$held = @(@($packages | ForEach-Object Id) + @($earlierDecisions | ForEach-Object Id))
$unheld = @(foreach ($package in $packages) {
        foreach ($dependency in $package.ComparisonDependencies | Where-Object { $held -notcontains $_ }) {
            if ($listed -contains $dependency) { "$($package.Id) depends on $dependency, which $($baseline.Version)'s release manifest lists" }
            else { "$($package.Id) depends on $dependency at $($setting.Version), as on a package of its own project" }
        }
    })

if ($unheld.Count -gt 0) {
    $given = if ($earlierParts.Count -gt 0) { "the earlier pack jobs' decisions in $(($earlierParts | ForEach-Object Path) -join ', ') don't hold it" } else { 'no earlier pack job''s decisions were given' }
    throw "$($unheld -join '; '), where this pack job doesn't pack it and $given."
}

$decisions = @(Get-PackageDecision -Package $packages -Version $version -Baseline $baseline.Manifest -Earlier $earlierDecisions)
$problems = @(Test-PackageDecision -Decision (@($earlierDecisions) + $decisions))

if ($problems.Count -gt 0) {
    throw "The pack jobs' decisions can't stand together: $($problems -join '; ')."
}

$null = New-Item -ItemType Directory -Force -Path $Directory
$decisionsPath = Join-Path $Directory 'package-decisions.json'
$versionsPath = Join-Path $Directory 'package-versions.json'
Write-PassFile -Path $decisionsPath -Value ([ordered]@{
        version          = $version
        baseline         = $baseline.Version
        baselineManifest = $baseline.Digest
        algorithm        = $setting.Algorithm
        packages         = @(foreach ($decision in $decisions) { [ordered]@{ ecosystem = $decision.Ecosystem; id = $decision.Id; version = $decision.Version; reason = $decision.Reason; published = $decision.Published; fingerprint = $decision.Fingerprint; declaredPins = @($decision.DeclaredPins) } })
    })
$versioned = [ordered]@{}
$fingerprinted = [ordered]@{}

foreach ($decision in @($earlierDecisions) + $decisions | Sort-Object -Property Id) {
    $versioned[$decision.Id] = $decision.Version
    $fingerprinted[$decision.Id] = $decision.Fingerprint
}

Write-PassFile -Path $versionsPath -Value ([ordered]@{ packages = $versioned; fingerprints = [ordered]@{ algorithm = $setting.Algorithm; packages = $fingerprinted } })
$outputs['decisions'] = $decisionsPath
$outputs['versions'] = $versionsPath
Write-PassOutput -Value $outputs
$against = if ($baseline.Version) { "against $($baseline.Version)" } else { 'as its first release with a release manifest' }
$rows = @($decisions | ForEach-Object { "| $($_.Ecosystem) | $($_.Id) | $($_.Version) | $($_.Reason) |" })
Write-Host "The comparison pass decided $version's packages ${against}:"
$decisions | ForEach-Object { Write-Host "  $($_.Ecosystem) $($_.Id) $($_.Version) ($($_.Reason))" }

if ($env:GITHUB_STEP_SUMMARY) {
    Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value (@("### The packages of $version, decided $against", '', '| Ecosystem | Package | Version | Reason |', '| --- | --- | --- | --- |') + $rows + '')
}
