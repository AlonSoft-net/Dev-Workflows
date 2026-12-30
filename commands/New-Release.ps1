#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Releases the commit a project's consumers tested: moves main to it and pushes its signed release tag.

.DESCRIPTION
The maintainer runs it once they've decided to release, in a clone of the project, from a checkout of a released
Dev-Workflows tag outside that clone, so what's being released can't change what the command does. A session runs it
only within a release the maintainer started, as Permissions sets out. It reads nothing from the commit but text and
the full gate's record, and runs none of its code.

The commit is the one the known consumers tested, the commit candidate pointed at as they tested it. dev keeps moving
meanwhile, since the release takes that commit and nothing later. Before anything is pushed, it holds the release to
every rule:

- Candidate: candidate still points at the commit.
- Gate: the project's full-gate workflow passed on the commit, in a run on a push to candidate.
- Record: the full gate's record, which the run keeps through actions/gate-record, names the commit, the version
  being released and the packages the run holds, each file by name and digest.
- Version: the version is higher than every release before it, the packages carry it, and on the release's first
  attempt, before its tag is pushed, every feed lacks them at it.
- Baseline: where the commit's dev-workflows.json versions the packages individually, the baseline the release
  manifest beside the packages records is the version's baseline still, its release manifest matching the digest
  recorded. An alpha's release is its tag alone, which has no release manifest.
- Changelog: the changelog's newest entry at the commit names the version, dated.
- Release workflow: the release workflow at the commit is the release workflow template of the Dev-Workflows release
  the commit's .claude/dev-workflows.json names, read from that release's checkout in DevWorkflowsHome and rendered
  from the commit's dev-workflows.json; Dev-Workflows' own is its commit's template. A release from before the template
  holds the workflow to its own rules.
- Destinations: where the full-gate run holds packages, the commit's publishing configuration lists a destination for
  each of their ecosystems.

The project's release workflow at the commit names the full-gate workflow, the changelog and the packages' artifact,
which the command reads as text.

A patch of a long-term line, X.Y.Z where the repository has the line's branch, release/X.Y, is released from that
branch: the branch points at the commit, its full-gate workflow passed on it on a push to the branch, its version
follows every release of its line, and only the tag is pushed, main staying where it is.

It then signs the tag in the clone and verifies its signature, so a signature that fails pushes nothing, and pushes
main and the tag in one atomic push, so both land or neither does. A release that stopped partway resumes: a signed tag
the clone already holds for the commit is pushed as it is, and main already at the commit isn't pushed again. A
release whose tag is pushed, with main at its commit, is reported done.

An application's release ends in its deployment: given the project's deployment command, the command names it for the
tag once main and the tag have landed, and never runs it, since deploying is a step of its own at the maintainer's
word.

.PARAMETER Repository
The project's repository, as owner/name, whose name the tag's message carries.

.PARAMETER Version
The version being released, which the tag is named for.

.PARAMETER Commit
The commit the known consumers tested, in full, which the release tags.

.PARAMETER Path
The clone of the project the tag is signed in and pushed from.

.PARAMETER ReleaseWorkflow
The file name of the project's release workflow, which calls the release check.

.PARAMETER Deploy
For an application, its deployment command, {tag} standing for the release's tag, named once the release has landed.

.PARAMETER DevWorkflowsHome
The machine's Dev-Workflows home, which holds each release's checkout as a folder named for its tag.

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-rc.11/commands/New-Release.ps1 -Repository <owner>/<repository> -Version 1.0.0-preview.1 -Commit <the tested commit> -Path <clone>

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-rc.11/commands/New-Release.ps1 -Repository <owner>/<repository> -Version 1.0.0-preview.1 -Commit <the tested commit> -Path <clone> -Deploy './scripts/Deploy.ps1 -Release {tag}'
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [ValidatePattern('^[0-9a-f]{40}$')] [string] $Commit,
    [string] $Path = (Get-Location).Path,
    [string] $ReleaseWorkflow = 'release.yml',
    [string] $Deploy,
    [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'modules' 'Dev-Workflows.psd1') -Force

# Where git looks for the clone's hooks: below this script's own file, where no folder can be.
$noHooks = Join-Path $PSCommandPath 'no-hooks'

# Runs git in the clone, with none of the clone's hooks, its fsmonitor hook included, and returns what it wrote and its
# code.
function Invoke-Git {
    param([Parameter(Mandatory)] [string[]] $Arguments)

    Invoke-GitCommand -Path $Path -Arguments (@('-c', "core.hooksPath=$noHooks", '-c', 'core.fsmonitor=false') + $Arguments)
}

# Names the application's deployment of the tag, where a deployment command is given.
function Write-DeployStep {
    if ($Deploy) {
        Write-Host "Deploy $tag at the maintainer's word: $($Deploy.Replace('{tag}', $tag))"
    }
}

if (-not (Test-VersionRule -Version $Version)) {
    throw "$Version isn't a version by the version rules."
}

$tag = "v$Version"
$name = ($Repository -split '/')[1]
$origin = Invoke-Git @('remote', 'get-url', 'origin')

if ($origin.Code -ne 0 -or $origin.Text -notmatch "github\.com[:/]$([regex]::Escape($Repository))(\.git)?$") {
    throw "$Path isn't a clone of $Repository; its origin is '$($origin.Text)'."
}

$fetched = Invoke-Git @('fetch', '--quiet', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main', '+refs/heads/candidate:refs/remotes/origin/candidate', '+refs/heads/dev:refs/remotes/origin/dev')

if ($fetched.Code -ne 0) {
    throw "Fetching main, candidate and dev failed: $($fetched.Text)"
}

# A patch of a long-term line is released from the line's branch, where the repository has one.
$lineBranch = if ($Version -match '^(?<line>(0|[1-9]\d*)\.(0|[1-9]\d*))\.[1-9]\d*$') { "release/$($Matches['line'])" } else { '' }
$isLine = $lineBranch -and (Invoke-Git @('fetch', '--quiet', '--no-tags', 'origin', "+refs/heads/${lineBranch}:refs/remotes/origin/$lineBranch")).Code -eq 0
$pointerBranch = if ($isLine) { $lineBranch } else { 'candidate' }
$pointer = (Invoke-Git @('rev-parse', "refs/remotes/origin/$pointerBranch")).Text

if ((Invoke-Git @('cat-file', '-e', "$Commit^{commit}")).Code -ne 0) {
    throw "The clone holds no commit $Commit, in main, candidate, dev or $pointerBranch."
}

if ($isLine) {
    $main = $Commit
    $mainIsBehind = $true
}
else {
    $main = (Invoke-Git @('rev-parse', 'refs/remotes/origin/main')).Text
    $mainIsBehind = (Invoke-Git @('merge-base', '--is-ancestor', $main, $Commit)).Code -eq 0
}

$released = if ($isLine) { "the tag marks $Commit, on $lineBranch" } else { "main and the tag mark $Commit" }

# The commit the pushed tag marks, peeled where it's annotated.
$pushedTag = ''
$listed = Invoke-Git @('ls-remote', 'origin', "refs/tags/$tag", "refs/tags/$tag^{}")

foreach ($line in ($listed.Text -split "`n" | Where-Object { $_ })) {
    $sha, $ref = $line -split "`t"

    if ($ref -ceq "refs/tags/$tag^{}" -or -not $pushedTag) {
        $pushedTag = $sha
    }
}

$cloned = Invoke-Git @('rev-parse', '--verify', '--quiet', "refs/tags/$tag^{commit}")
$clonedTag = if ($cloned.Code -eq 0) { $cloned.Text } else { '' }
$step = Get-ReleaseStep -Candidate $Commit -Main $main -MainIsBehind $mainIsBehind -PushedTag $pushedTag -ClonedTag $clonedTag

if ($step.Problem) {
    throw $step.Problem
}

if ($step.Steps.Count -eq 0) {
    Write-Host "$tag is released: $released."
    Write-DeployStep
    return
}

$results = [System.Collections.Generic.List[object]]::new()

# The consumers tested the commit candidate pointed at, so a candidate that moved since points at something untested.
$candidateDetail = if ($pointer -ceq $Commit) {
    "$pointerBranch points at $Commit, the commit the consumers tested"
}
else {
    "$pointerBranch has moved to $pointer, off $Commit; release the commit $pointerBranch points at once its consumers have tested it"
}

$results.Add((New-CheckResult -Check 'Candidate' -Holds ($pointer -ceq $Commit) -Detail $candidateDetail))

# The commit's files the release reads, each as git holds it at the commit, and the gate's artifacts, written to a
# folder of their own in the checkout's ignored .sandbox.
$tree = Join-Path $PSScriptRoot '..' '.sandbox' "release-$([guid]::NewGuid().ToString('N'))"

function Save-CandidateFile {
    param([Parameter(Mandatory)] [string] $RelativePath)

    $target = Join-Path $tree 'files' $RelativePath
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) -WhatIf:$false

    $read = Invoke-GitCommand -Path $Path -Arguments 'show', "$($Commit):$($RelativePath -replace '\\', '/')"

    if ($read.Code -ne 0) {
        return $null
    }

    [System.IO.File]::WriteAllText($target, ($read.Output -join "`n") + "`n")
    $target
}

# Reading the commit's files and the gate's artifacts is no change, so a described run reads them too.
$null = New-Item -ItemType Directory -Path $tree -WhatIf:$false

try {
    $workflowPath = Save-CandidateFile -RelativePath ".github/workflows/$ReleaseWorkflow"
    $inputs = if ($workflowPath) { Get-ReleaseCheckInput -Path $workflowPath } else { $null }

    if ($null -eq $inputs -or -not $inputs.Contains('gate-workflow')) {
        throw "$ReleaseWorkflow at $Commit calls no release check with a gate-workflow, so the release's rules can't be read."
    }

    $gateWorkflow = $inputs['gate-workflow']
    $changelog = if ($inputs.Contains('changelog') -and $inputs['changelog']) { $inputs['changelog'] } else { 'CHANGELOG.md' }
    $packagesArtifact = if ($inputs.Contains('packages-artifact')) { $inputs['packages-artifact'] } else { '' }

    $run = Find-GateRun -Repository $Repository -Workflow $gateWorkflow -Commit $Commit -Branch $pointerBranch
    $gateDetail = if ($run) { "$gateWorkflow passed on $Commit, in run $($run.id)" } else { "$gateWorkflow hasn't passed on a push to $pointerBranch for $Commit" }
    $results.Add((New-CheckResult -Check 'Gate' -Holds ([bool]$run) -Detail $gateDetail))

    # The record names what the gate checked, and the run's packages are held to it file by file.
    $packagesDirectory = ''
    $packages = @()
    $recordProblems = [System.Collections.Generic.List[string]]::new()

    if (-not $run) {
        $recordProblems.Add('the record is read from the full-gate run, which has to pass first')
    }
    else {
        $record = Read-GateRecord -Repository $Repository -RunId $run.id -Directory (Join-Path $tree 'record')

        if ($packagesArtifact) {
            if (Get-RunArtifact -Repository $Repository -RunId $run.id -Name $packagesArtifact) {
                $packagesDirectory = Join-Path $tree 'packages'
                Save-RunArtifact -Repository $Repository -RunId $run.id -Name $packagesArtifact -Directory $packagesDirectory
                $packages = @(Get-PackageInventory -Directory $packagesDirectory)
            }
            else {
                $recordProblems.Add("run $($run.id) doesn't hold the artifact $packagesArtifact")
            }
        }

        if (-not $record) {
            $recordProblems.Add("run $($run.id) keeps no gate record, which its workflow writes through actions/gate-record on a push to $pointerBranch")
        }
        elseif ($recordProblems.Count -eq 0) {
            foreach ($problem in @(Test-GateRecord -Record $record -Commit $Commit -Version $Version -PackagesDirectory $packagesDirectory)) {
                $recordProblems.Add($problem)
            }
        }
    }

    # The record names each file of the packages, a symbols package beside its package included, and each is checked.
    $recordDetail = if ($recordProblems.Count -gt 0) { $recordProblems -join '; ' }
    elseif (@($record.packages).Count -eq 0) { "Run $($run.id)'s record names $Commit and $Version, and the run holds no package" }
    else { "Run $($run.id)'s record names $Commit, $Version and each of the $(@($record.packages).Count) files of the packages the run holds, by digest" }
    $results.Add((New-CheckResult -Check 'Record' -Holds ($recordProblems.Count -eq 0) -Detail $recordDetail))

    # A long-term line's patch follows every release of its line; anything else is higher than every release. The
    # packages carry the version, and before the tag is pushed no feed holds them at it, since a release that stopped
    # after publishing finds its own packages there.
    $versionProblems = [System.Collections.Generic.List[string]]::new()
    $releasedVersions = @(Get-ReleaseVersion -Repository $Repository)

    if ($isLine) {
        $lineProblem = Test-LineVersion -Version $Version -Released $releasedVersions

        if ($lineProblem) {
            $versionProblems.Add($lineProblem)
        }
    }
    else {
        $highest = Get-HighestVersion -Version $releasedVersions

        if ($highest -and (Compare-Version -Left $Version -Right $highest) -le 0) {
            $versionProblems.Add("$Version isn't higher than the release $highest")
        }
    }

    $mismatched = @($packages | Where-Object { $_.Version -cne $Version })

    if ($mismatched.Count -gt 0) {
        $versionProblems.Add("packages that don't carry $($Version): $(($mismatched | ForEach-Object { "$($_.Id) $($_.Version)" }) -join ', ')")
    }

    if (-not $pushedTag) {
        foreach ($package in $packages | Where-Object { Test-FeedVersion -Ecosystem $_.Ecosystem -Id $_.Id -Version $Version }) {
            $versionProblems.Add("$($package.Ecosystem) already holds $($package.Id) $Version")
        }
    }

    $versionDetail = if ($versionProblems.Count -gt 0) {
        $versionProblems -join '; '
    }
    elseif ($isLine) {
        "$Version follows every release of its line"
    }
    else {
        "$Version, higher than $(if ($highest) { "the release $highest" } else { 'every release, as the first' })"
    }

    $results.Add((New-CheckResult -Check 'Version' -Holds ($versionProblems.Count -eq 0) -Detail $versionDetail))

    # The project's file, which the release workflow is rendered from. A file that can't be read fails the release
    # workflow's check.
    $project = $null
    $projectProblem = ''

    try {
        $projectPath = Save-CandidateFile -RelativePath 'dev-workflows.json'

        if ($projectPath) {
            $project = ConvertFrom-ProjectFile -Text ([System.IO.File]::ReadAllText($projectPath)) -Repository $Repository
            Assert-CurrentProjectFile -Project $project
        }
    }
    catch {
        $projectProblem = $_.Exception.Message
    }

    # A release with packages was decided against a baseline, which the release manifest records. That has to be the
    # version's baseline still, as the release check holds it too.
    if ($packagesArtifact) {
        # An alpha's release is its tag alone, which has no release manifest.
        $isAlpha = $Version -cmatch '-alpha\.'
        $baselineProblem = ''
        $manifest = $null
        $manifestPath = if ($packagesDirectory) { Join-Path $packagesDirectory 'release-manifest.json' } else { '' }

        if (-not $isAlpha) {
            if (-not $packagesDirectory) {
                $baselineProblem = "the release manifest is read from the full-gate run's packages, which weren't read"
            }
            elseif (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
                $baselineProblem = "the release manifest is read from the full-gate run's packages, which hold none. The full gate writes it where each pack job runs actions/comparison-pass and packs through its module, and the job that gathers the packages runs actions/release-manifest"
            }
        }

        if (-not $baselineProblem -and -not $isAlpha) {
            $manifest = try { Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -NoEnumerate } catch { $null }
            $manifestProblems = @(Test-ReleaseManifest -Manifest $manifest -Repository $Repository -Version $Version)

            $baselineProblem = if ($manifestProblems.Count -gt 0) {
                "the release manifest beside the packages $($manifestProblems -join ', ')"
            }
            else {
                try { Test-ReleaseBaseline -Repository $Repository -Manifest $manifest -Directory (Join-Path $tree 'baseline') }
                catch { $_.Exception.Message }
            }
        }

        # A release that changes no package publishes none, and says so before it's approved.
        $publishesNone = -not $baselineProblem -and -not $isAlpha -and @($manifest.packages.PSObject.Properties | Where-Object { "$($_.Value)" -ceq $Version }).Count -eq 0
        $baselineDetail = if ($baselineProblem) { $baselineProblem }
        elseif ($isAlpha) { "$Version is an alpha, whose release is its tag alone, so it has no release manifest" }
        elseif ($manifest.baseline) { "$Version's release manifest was decided against $($manifest.baseline.version), its baseline still" }
        else { "No release is below $Version still, as when its release manifest was decided" }

        if ($publishesNone) {
            $baselineDetail += "; $Version publishes no package, and carries every package it lists forward"
        }

        $results.Add((New-CheckResult -Check 'Baseline' -Holds (-not $baselineProblem) -Detail $baselineDetail))
    }

    $changelogPath = Save-CandidateFile -RelativePath $changelog

    if (-not $changelogPath) {
        $changelogPath = Join-Path $tree 'files' $changelog
    }

    $newest = @(Get-ChangelogVersion -Path $changelogPath) | Select-Object -First 1
    $entry = Get-ChangelogEntry -Path $changelogPath -Version $Version
    $isNewest = $newest -ceq $Version -and $entry.Found -and $entry.Dated
    $changelogDetail = if ($newest -cne $Version) {
        "$changelog's newest entry is $newest, not $Version"
    }
    elseif (-not $entry.Dated) {
        "The entry for $Version isn't dated: $($entry.Line)"
    }
    else {
        "$changelog's newest entry is $Version, dated: $($entry.Line)"
    }

    $results.Add((New-CheckResult -Check 'Changelog' -Holds $isNewest -Detail $changelogDetail))

    # The release workflow is the template of the release the commit follows, from that release's checkout, or of the
    # commit itself for Dev-Workflows, read as text and rendered from the commit's dev-workflows.json.
    $workflowProblem = ''
    $workflowDetail = try {
        if ($projectProblem) {
            throw "dev-workflows.json can't be read: $projectProblem"
        }

        if ($Repository -ceq 'AlonSoft-net/Dev-Workflows') {
            $followed = (Get-Content -LiteralPath (Save-CandidateFile -RelativePath 'VERSION') -Raw).Trim()
            $templatePath = Save-CandidateFile -RelativePath 'templates/release.yml'
            $templateCommit = ''
        }
        else {
            $recordPath = Save-CandidateFile -RelativePath '.claude/dev-workflows.json'
            $record = if ($recordPath) { try { Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json } catch { $null } }
            $followed = if ($null -ne $record -and $record.PSObject.Properties['release']) { "$($record.release)" } else { '' }

            if (-not (Test-VersionRule -Version $followed)) {
                throw "the commit's .claude/dev-workflows.json records no Dev-Workflows release, whose release workflow template the release workflow is held to"
            }

            $releaseCheckout = Join-Path $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DevWorkflowsHome) "v$followed"
            $tagged = Invoke-GitCommand -Path $releaseCheckout -Arguments 'rev-parse', '--verify', '--quiet', "refs/tags/v$followed^{commit}"

            if ($tagged.Code -ne 0) {
                throw "Dev-Workflows v$followed, which the commit follows, has no checkout of its tag at $releaseCheckout, where its release workflow template is read"
            }

            $templatePath = Join-Path $releaseCheckout 'templates' 'release.yml'
            $templateCommit = $tagged.Text.Trim()

            if (-not (Test-Path -LiteralPath $templatePath -PathType Leaf)) {
                $templatePath = $null
            }
        }

        if (-not $templatePath) {
            "The commit follows Dev-Workflows v$followed, from before the release workflow template, whose own rules hold the release workflow"
        }
        else {
            $text = if ($workflowPath) { [System.IO.File]::ReadAllText($workflowPath) } else { $null }
            $workflowProblem = Test-ProjectReleaseWorkflow -Project $project -Text $text -Template ([System.IO.File]::ReadAllText($templatePath)) -Version $followed -Commit $templateCommit
            if ($workflowProblem) { $workflowProblem } else { "$ReleaseWorkflow is Dev-Workflows v$followed's release workflow template, rendered from dev-workflows.json" }
        }
    }
    catch {
        $workflowProblem = $_.Exception.Message
        $workflowProblem
    }

    $results.Add((New-CheckResult -Check 'Release workflow' -Holds (-not $workflowProblem) -Detail $workflowDetail))

    # Each ecosystem of the packages has a destination, so the release can publish what it tags.
    if ($packages.Count -gt 0 -and -not $projectProblem) {
        $publishing = if ($project) { $project.Publishing } else { Get-DefaultPublishing }
        $placementProblems = @(Test-PackagePlacement -Package $packages -Publishing $publishing)
        $placementDetail = if ($placementProblems.Count -gt 0) { $placementProblems -join '; ' } else { "The publishing configuration lists a destination for each package's ecosystem" }
        $results.Add((New-CheckResult -Check 'Destinations' -Holds ($placementProblems.Count -eq 0) -Detail $placementDetail))
    }
}
finally {
    Remove-Item -LiteralPath $tree -Recurse -Force -ErrorAction SilentlyContinue -WhatIf:$false
}
$failed = Write-CheckResult -Title "Releasing $tag at $Commit" -Result $results.ToArray()

if ($failed -gt 0) {
    throw 'The release holds to the rules only once every check holds. Nothing was signed or pushed.'
}

# The tag is signed first, so a signature that fails leaves nothing pushed.
if ($step.Steps -contains 'Sign') {
    if ($PSCmdlet.ShouldProcess("$Commit, in $Path", "Sign the tag $tag")) {
        $signed = Invoke-Git @('tag', '-s', $tag, $Commit, '-m', "$name $Version")

        if ($signed.Code -ne 0) {
            throw "Signing $tag failed, and nothing was pushed: $($signed.Text)"
        }
    }
}

if (-not $WhatIfPreference) {
    $verified = Invoke-Git @('tag', '-v', $tag)

    if ($verified.Code -ne 0 -or (Invoke-Git @('cat-file', '-t', "refs/tags/$tag")).Text -cne 'tag') {
        throw "$tag isn't an annotated tag with a signature that verifies, and nothing was pushed: $($verified.Text)"
    }
}

$refs = @(
    if ($step.Steps -contains 'Promote') { "$($Commit):refs/heads/main" }
    "refs/tags/$tag"
)

if ($PSCmdlet.ShouldProcess($Repository, "Push $($refs -join ' and ') in one atomic push")) {
    $pushed = Invoke-Git (@('push', '--atomic', 'origin') + $refs)

    if ($pushed.Code -ne 0) {
        throw "The atomic push failed, so neither main nor the tag moved: $($pushed.Text)"
    }

    Write-Host "$tag is pushed, and $released; the release workflow runs at https://github.com/$Repository/actions"
    Write-DeployStep
}
