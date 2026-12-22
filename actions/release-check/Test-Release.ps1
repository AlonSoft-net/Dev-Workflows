#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Holds a release tag to the release check.

.DESCRIPTION
Checks the tag the workflow runs for, with the repository checked out at its commit: the tag is named v and a version
by the version rules, it's annotated, and GitHub verifies its signature; main's history holds its commit, or, for a
patch of a long-term line, the line's branch, release/X.Y, holds it and the version follows every release of its line;
the project's full-gate workflow passed on that commit on a push to candidate, or to the line's branch; the full
gate's record names that commit and the tag's version; the tag's version is the one the commit declares; the changelog
holds the version's entry, dated; the release's packages are held by the full-gate run or attached to the tag's GitHub
release; and the commit's .github/workflows/release.yml is the release workflow template of the Dev-Workflows release
whose release check runs, rendered from the commit's dev-workflows.json. Where the project publishes packages, the
environment its release workflow publishes them from has deployment rules, and each admits the default branch or the
release tags, v*. Where the tag's dev-workflows.json versions the packages individually, the release manifest beside
the packages names the commit and the tag's version, the packages are exactly those it publishes, each package it
carries forward matches the digest its own GitHub release recorded and is held, with that file's content, at every
destination the tag's publishing configuration lists for its ecosystem, and the baseline the release manifest records
is the release's baseline still, its release manifest matching the digest recorded, until the packages are attached to
the tag's GitHub release. The release's version, the full-gate run and how the project versions its packages are
written to the step's outputs. Every result is written to the log and the job's summary, and any check that fails
fails the step.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER Tag
The release tag.

.PARAMETER GateWorkflow
The file name of the project's full-gate workflow, such as full.yml.

.PARAMETER VersionCommand
PowerShell that prints the product version the checked-out commit declares.

.PARAMETER Changelog
The changelog's path in the repository.

.PARAMETER PackagesArtifact
The name of the artifact the full-gate run keeps the packages it built in; empty for a project that publishes none.

.PARAMETER RegistryCredentials
The credential of each configured destination that's read with one, one line each: the destination's address, a space
and the secret.

.PARAMETER GitHubToken
The token GitHub Packages is read with.

.PARAMETER ActionCommit
The commit the release workflow calls Dev-Workflows' actions at: by default, the name of the folder GitHub fetched them
into, which is the ref the workflow names.

.EXAMPLE
./Test-Release.ps1 -Repository AlonSoft-net/Dev-Workflows -Tag v1.0.0-preview.1 -GateWorkflow ci.yml -VersionCommand '(Get-Content VERSION -Raw).Trim()'
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Repository,
    [Parameter(Mandatory)] [string] $Tag,
    [Parameter(Mandatory)] [string] $GateWorkflow,
    [Parameter(Mandatory)] [string] $VersionCommand,
    [string] $Changelog = 'CHANGELOG.md',
    [string] $PackagesArtifact = '',
    [string] $RegistryCredentials = '',
    [string] $GitHubToken = '',
    [string] $ActionCommit = (Split-Path -Leaf (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$results = [System.Collections.Generic.List[object]]::new()
$checkout = (Get-Location).Path

# The object a name resolves to in the checkout, or a failure naming it and what git said where git can't read it.
function Read-CheckoutObject {
    param([Parameter(Mandatory)] [string] $Name)

    $read = Invoke-GitCommand -Path $checkout -Arguments 'rev-parse', '--verify', $Name

    if ($read.Code -ne 0) {
        throw "git can't read $Name in $checkout, and exited with $($read.Code): $($read.ErrorOutput -join ' ')"
    }

    ($read.Output -join '').Trim()
}

$tagVersion = if ($Tag -cmatch '^v(.+)$') { $Matches[1] } else { '' }

# A checkout can leave the tag lightweight, so the tag object is fetched as the repository holds it.
$null = Invoke-GitCommand -Path $checkout -Arguments 'fetch', '--quiet', '--force', '--no-tags', 'origin', "+refs/tags/$($Tag):refs/tags/$($Tag)"
$tagProblems = [System.Collections.Generic.List[string]]::new()

if (-not (Test-VersionRule -Version $tagVersion)) {
    $tagProblems.Add("$Tag isn't v and a version by the version rules")
}

if (((Invoke-GitCommand -Path $checkout -Arguments 'cat-file', '-t', "refs/tags/$Tag").Output -join '') -cne 'tag') {
    $tagProblems.Add("$Tag is lightweight; a release tag is annotated")
}
else {
    $tagObject = Invoke-GitHubApi -Path "repos/$Repository/git/tags/$(Read-CheckoutObject -Name "refs/tags/$Tag")"

    if (-not $tagObject.verification.verified) {
        $tagProblems.Add("GitHub doesn't verify $Tag's signature: $($tagObject.verification.reason)")
    }
}

$tagDetail = if ($tagProblems.Count -gt 0) { $tagProblems -join '; ' } else { "$Tag, annotated, with a signature GitHub verifies" }
$results.Add((New-CheckResult -Check 'Tag' -Holds ($tagProblems.Count -eq 0) -Detail $tagDetail))

$commit = Read-CheckoutObject -Name "refs/tags/$Tag^{commit}"
$commitProblems = [System.Collections.Generic.List[string]]::new()
$head = Read-CheckoutObject -Name 'HEAD'

if ($head -cne $commit) {
    $commitProblems.Add("the workflow checked out $head; the check reads the tag's commit, $commit")
}

$null = Invoke-GitCommand -Path $checkout -Arguments 'fetch', '--quiet', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main'
$onMain = (Invoke-GitCommand -Path $checkout -Arguments 'merge-base', '--is-ancestor', $commit, 'refs/remotes/origin/main').Code -eq 0

# A patch of a long-term line is released from the line's branch, release/X.Y, rather than promoted to main.
$lineBranch = if (-not $onMain -and $tagVersion -match '^(?<line>(0|[1-9]\d*)\.(0|[1-9]\d*))\.[1-9]\d*$') { "release/$($Matches['line'])" } else { '' }
$onLine = $false

if ($lineBranch) {
    $null = Invoke-GitCommand -Path $checkout -Arguments 'fetch', '--quiet', '--no-tags', 'origin', "+refs/heads/${lineBranch}:refs/remotes/origin/$lineBranch"
    $onLine = (Invoke-GitCommand -Path $checkout -Arguments 'merge-base', '--is-ancestor', $commit, "refs/remotes/origin/$lineBranch").Code -eq 0
}

if ($onLine) {
    $released = @(Get-ReleaseVersion -Repository $Repository | Where-Object { $_ -cne $tagVersion })
    $lineProblem = Test-LineVersion -Version $tagVersion -Released $released

    if ($lineProblem) {
        $commitProblems.Add($lineProblem)
    }

    $commitDetail = if ($commitProblems.Count -gt 0) { $commitProblems -join '; ' } else { "$commit, on $lineBranch, a patch that follows every release of its line" }
}
else {
    if (-not $onMain) {
        $commitProblems.Add("main's history doesn't hold $commit")
    }

    $commitDetail = if ($commitProblems.Count -gt 0) { $commitProblems -join '; ' } else { "$commit, which main's history holds" }
}

$results.Add((New-CheckResult -Check 'Commit' -Holds ($commitProblems.Count -eq 0) -Detail $commitDetail))

$gateBranch = if ($onLine) { $lineBranch } else { 'candidate' }
$run = Find-GateRun -Repository $Repository -Workflow $GateWorkflow -Commit $commit -Branch $gateBranch
$gateDetail = if ($run) { "$GateWorkflow passed on $commit, in run $($run.id)" } else { "$GateWorkflow hasn't passed on a push to $gateBranch for $commit" }
$results.Add((New-CheckResult -Check 'Gate' -Holds ([bool]$run) -Detail $gateDetail))

# The full gate's record names the commit it checked and the version that commit declared, which the tag names.
$recordDetail = if (-not $run) {
    'The record is read from the full-gate run, which has to pass first'
}
else {
    # The record is downloaded into the runner's temporary folder, or the checkout's ignored .sandbox off a runner.
    $staging = Join-Path $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $PSScriptRoot '..' '..' '.sandbox' }) "release-record-$([guid]::NewGuid().ToString('N'))"

    try {
        $record = Read-GateRecord -Repository $Repository -RunId $run.id -Directory $staging
    }
    finally {
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    }

    if (-not $record) {
        "Run $($run.id) keeps no gate record, which its workflow writes through actions/gate-record"
    }
    else {
        $recorded = @{}

        foreach ($name in 'commit', 'version') {
            $recorded[$name] = if ($record.PSObject.Properties[$name]) { "$($record.$name)" } else { '' }
        }

        $recordProblems = @(
            if ($recorded['commit'] -cne $commit) { "the record names the commit '$($recorded['commit'])', not $commit" }
            if ($recorded['version'] -cne $tagVersion) { "the record names the version '$($recorded['version'])', not $tagVersion" }
        )

        if ($recordProblems.Count -gt 0) { $recordProblems -join '; ' } else { $null }
    }
}

$recordHolds = $run -and $record -and -not $recordDetail
$results.Add((New-CheckResult -Check 'Record' -Holds ([bool]$recordHolds) -Detail $(if ($recordHolds) { "Run $($run.id)'s record names $commit at $tagVersion" } else { $recordDetail })))

$declared = (Invoke-ProjectCommand -Name 'The version command' -Command $VersionCommand -Withhold 'GH_TOKEN' -ReadOutput).Trim()
$versionDetail = if ($declared -ceq $tagVersion) { "$Tag names $declared, the version $commit declares" } else { "$Tag names $tagVersion, and $commit declares $declared" }
$results.Add((New-CheckResult -Check 'Version' -Holds ($declared -ceq $tagVersion) -Detail $versionDetail))

$entry = Get-ChangelogEntry -Path $Changelog -Version $tagVersion
$changelogDetail = if (-not $entry.Found) { "$Changelog doesn't hold an entry for $tagVersion" } elseif (-not $entry.Dated) { "The entry for $tagVersion isn't dated: $($entry.Line)" } else { "The entry for $tagVersion is dated: $($entry.Line)" }
$results.Add((New-CheckResult -Check 'Changelog' -Holds ($entry.Found -and $entry.Dated) -Detail $changelogDetail))

if (-not $PackagesArtifact) {
    $results.Add((New-CheckResult -Check 'Packages' -Holds $true -Detail 'The project publishes no package, so the tag is the release'))
}
else {
    $release = Invoke-GitHubApi -Path "repos/$Repository/releases/tags/$Tag" -AllowNotFound
    $unfinished = @(Get-ReleaseAttachment -Release $release -Unfinished)
    $attached = @(Get-ReleaseAttachment -Release $release) -ccontains 'SHA256SUMS'
    $held = $run -and (Get-RunArtifact -Repository $Repository -RunId $run.id -Name $PackagesArtifact)

    # A file an upload left unfinished refuses the release, as release-packages refuses it, until it's removed.
    $packagesDetail = if ($unfinished.Count -gt 0) {
        "The GitHub release $Tag holds files the release can't keep: $(($unfinished | ForEach-Object { "$_, which an upload left unfinished" }) -join '; '). Remove them from the GitHub release, and run the release again"
    }
    elseif ($attached) {
        "An earlier run attached the packages to the GitHub release $Tag"
    }
    elseif ($held) {
        "Run $($run.id) holds the artifact $PackagesArtifact"
    }
    else {
        "Neither the full-gate run nor the GitHub release $Tag holds the packages"
    }

    $results.Add((New-CheckResult -Check 'Packages' -Holds ([bool]($unfinished.Count -eq 0 -and ($attached -or $held))) -Detail $packagesDetail))
}

# How the project versions its packages, and where it publishes them, as the tag's dev-workflows.json sets it.
$projectFile = Join-Path (Get-Location).Path 'dev-workflows.json'
$project = $null
$versioning = 'single'
$versioningProblem = ''
$publishing = Get-DefaultPublishing

if (Test-Path -LiteralPath $projectFile -PathType Leaf) {
    try {
        $project = ConvertFrom-ProjectFile -Text ([System.IO.File]::ReadAllText($projectFile)) -Repository $Repository
        $versioning = $project.PackageVersioning
        $publishing = $project.Publishing
    }
    catch {
        $versioning = ''
        $versioningProblem = $_.Exception.Message
    }
}

# The release workflow is the template of the Dev-Workflows release whose release check runs, which its checkout holds
# with its version, rendered from the tag's dev-workflows.json.
$actionRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$workflowVersion = (Get-Content -LiteralPath (Join-Path $actionRoot 'VERSION') -Raw).Trim()
$workflowFile = Join-Path (Get-Location).Path '.github' 'workflows' 'release.yml'
$workflowProblem = if ($versioningProblem) {
    "dev-workflows.json can't be read: $versioningProblem"
}
else {
    $text = if (Test-Path -LiteralPath $workflowFile -PathType Leaf) { [System.IO.File]::ReadAllText($workflowFile) } else { $null }
    $template = [System.IO.File]::ReadAllText((Join-Path $actionRoot 'templates' 'release.yml'))
    Test-ProjectReleaseWorkflow -Project $project -Text $text -Template $template -Version $workflowVersion -Commit $ActionCommit
}

$workflowDetail = if ($workflowProblem) { $workflowProblem } else { "The release workflow is Dev-Workflows v$workflowVersion's release workflow template, rendered from dev-workflows.json" }
$results.Add((New-CheckResult -Check 'Release workflow' -Holds (-not $workflowProblem) -Detail $workflowDetail))

# A project that publishes packages publishes them from its release environment, whose deployment rules admit only the
# default branch and the release tags.
if ($project -and $project.Release -and $project.Release.Environment) {
    $environment = $project.Release.Environment
    $defaultBranch = ''
    $environmentProblem = try {
        $defaultBranch = "$((Invoke-GitHubApi -Path "repos/$Repository").default_branch)"

        if (-not $defaultBranch) {
            "GitHub names no default branch for $Repository, which the release environment's deployment rules admit"
        }
        else {
            Test-ReleaseEnvironment -Repository $Repository -Environment $environment -DefaultBranch $defaultBranch
        }
    }
    catch {
        "The release environment $environment can't be read: $($_.Exception.Message)"
    }

    $environmentDetail = if ($environmentProblem) { $environmentProblem } else { "The release environment $environment admits only the default branch, $defaultBranch, and the release tags, v*" }
    $results.Add((New-CheckResult -Check 'Environment' -Holds (-not $environmentProblem) -Detail $environmentDetail))
}

# Under individual package versioning, the release manifest beside the packages lists the release's whole set: the
# packages it publishes at its version, and each it carries forward from the release its version names.
if ($versioningProblem) {
    $versioningDetail = "The release check can't read how the project versions its packages: $versioningProblem"
    $results.Add((New-CheckResult -Check 'Release manifest' -Holds $false -Detail $versioningDetail))
}
elseif ($versioning -ceq 'individual') {
    $manifestProblems = [System.Collections.Generic.List[string]]::new()
    $manifestDetail = ''

    if ($tagVersion -cmatch '-alpha\.') {
        $manifestDetail = "$Tag is an alpha, whose release is its tag alone, so it has no release manifest"
    }
    elseif (-not $PackagesArtifact) {
        $manifestProblems.Add('the project versions its packages individually, and the release check is given no packages artifact')
    }
    elseif (-not ($attached -or ($held -and $record))) {
        $holders = 'neither the GitHub release nor a recorded full-gate run holds'
        $manifestProblems.Add("the release manifest is read with the packages, which $holders")
    }
    else {
        # The packages are read in the runner's temporary folder, or the checkout's ignored .sandbox off a runner.
        $temporary = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $PSScriptRoot '..' '..' '.sandbox' }
        # The folder is resolved as New-CandidateFeed resolves it, so a refusal names it as the check names it.
        $staging = Join-Path $temporary "release-manifest-$([guid]::NewGuid().ToString('N'))"
        $staging = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($staging)
        $folder = Join-Path $staging 'packages'
        $feed = Join-Path $staging 'feed'

        try {
            $null = New-Item -ItemType Directory -Force -Path $folder

            if ($attached) {
                $downloaded = Invoke-NativeCommand -Command gh -Arguments 'release', 'download', $Tag, '--repo', $Repository, '--dir', $folder

                if ($downloaded.Code -ne 0) {
                    throw "Downloading the packages attached to $Tag failed with exit code $($downloaded.Code): $($downloaded.Text)"
                }

                $digestProblems = @(Test-DigestFile -Directory $folder)

                if ($digestProblems.Count -gt 0) {
                    throw "The packages attached to $Tag don't match their digests: $($digestProblems -join '; ')."
                }

                Remove-Item -LiteralPath (Join-Path $folder 'SHA256SUMS')
            }
            else {
                Save-RunArtifact -Repository $Repository -RunId $run.id -Name $PackagesArtifact -Directory $folder
            }

            if ($run -and $record) {
                foreach ($problem in Test-GateRecord -Record $record -Commit $commit -Version $tagVersion -PackagesDirectory $folder) {
                    $manifestProblems.Add($problem)
                }
            }

            # The candidate's feed holds the release to its release manifest: the packages it publishes, exactly, and each it
            # carries forward, taken from the GitHub release its version names and checked by the digest recorded there. Its
            # refusal names the packages by where the check took them from.
            $source = if ($attached) { "the GitHub release $Tag" } else { "the artifact $PackagesArtifact of run $($run.id)" }
            $set = @(
                try {
                    New-CandidateFeed -Repository $Repository -Version $tagVersion -Packages $folder -Path $feed
                }
                catch {
                    throw $_.Exception.Message.Replace($folder, $source)
                }
            )

            $manifest = Get-Content -LiteralPath (Join-Path $folder 'release-manifest.json') -Raw | ConvertFrom-Json

            if ("$($manifest.commit)" -cne $commit) {
                $manifestProblems.Add("the release manifest names the commit '$($manifest.commit)', not $commit")
            }

            $carried = @($set | Where-Object Release)
            $inventory = @(Get-PackageInventory -Directory $feed)
            $credentials = ConvertFrom-RegistryCredentialInput -Text $RegistryCredentials -Destination (@($publishing.NuGet) + @($publishing.Npm))

            # The configuration lists every ecosystem the release packs.
            foreach ($problem in @(Test-PackagePlacement -Package $inventory -Publishing $publishing)) {
                $manifestProblems.Add($problem)
            }

            # Each package the release carries forward is held at every destination the configuration lists for its
            # ecosystem, with the content of the file its own release recorded.
            $carriedFiles = @(foreach ($package in $carried) { @($inventory | Where-Object { $_.Id -eq $package.Id -and $_.Version -ceq $package.Version })[0] })
            $compared = @(Compare-DestinationSet -Package $carriedFiles -Destination (@($publishing.NuGet) + @($publishing.Npm)) -Credential $credentials -GitHubToken $GitHubToken -Scratch (Join-Path $staging 'compared'))

            foreach ($result in $compared) {
                $address = $result.Destination.Address

                foreach ($copy in $result.Differing) {
                    $manifestProblems.Add("the copy of $($copy.Label) at $address, which the release carries forward, isn't the file its release recorded: $($copy.Differences -join '; ')")
                }

                if ($result.Lacks.Count -gt 0) {
                    $them = if ($result.Lacks.Count -eq 1) { 'it' } else { 'them' }
                    $manifestProblems.Add("$address lacks $($result.Lacks -join ', '), which the release carries forward: the release workflow's fill job puts $them there, run from a default branch that uses a Dev-Workflows release with the fill")
                }

                if ($result.Failed) {
                    $manifestProblems.Add($result.Failed)
                }
            }

            # Until its packages are attached, which starts its publication, the release is held to the baseline it has now.
            # A publication run again goes on from what was attached. The baseline is read last, so a refusal of it follows
            # every problem the checks before it found.
            $baselineDetail = if ($attached) {
                'its baseline was held when its packages were attached'
            }
            else {
                $baselineProblem = Test-ReleaseBaseline -Repository $Repository -Manifest $manifest -Directory (Join-Path $staging 'baseline')

                if ($baselineProblem) {
                    $manifestProblems.Add($baselineProblem)
                }

                if ($manifest.baseline) { "its baseline is still $($manifest.baseline.version), as when it was decided" }
                else { 'no release is below it still, as when it was decided' }
            }

            $published = $set.Count - $carried.Count
            $counted = "$published published at $tagVersion, and $($carried.Count) carried forward"
            $manifestDetail = "The release manifest names $commit and lists $($set.Count) packages: $counted, " +
                "each matching the digest its own release recorded and held with that content at every destination of its " +
                "ecosystem, and $baselineDetail"
        }
        catch {
            $manifestProblems.Add($_.Exception.Message)
        }
        finally {
            Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $manifestHolds = $manifestProblems.Count -eq 0
    $manifestDetail = if ($manifestHolds) { $manifestDetail } else { $manifestProblems -join '; ' }
    $results.Add((New-CheckResult -Check 'Release manifest' -Holds $manifestHolds -Detail $manifestDetail))
}

if ($env:GITHUB_OUTPUT) {
    $gateRunId = if ($run) { $run.id }
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "version=$tagVersion", "gate-run-id=$gateRunId", "versioning=$versioning"
}

$failed = Write-CheckResult -Title 'The release check' -Result $results.ToArray()

if ($failed -gt 0) {
    exit 1
}
