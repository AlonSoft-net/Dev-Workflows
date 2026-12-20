#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Holds a run of the release workflow's fill to the fill's rules, and saves the released packages it publishes.

.DESCRIPTION
Refuses a run that isn't a workflow_dispatch on the repository's default branch, and a default branch whose
.github/workflows/release.yml isn't the release workflow template of the Dev-Workflows release whose fill runs, rendered
from its dev-workflows.json, and a release environment with no deployment rules or with one that admits anything but the
default branch and the release tags, v*. The configuration commit has to be a full SHA that candidate holds, with the
project's full-gate workflow passed on a push to candidate at it, and its dev-workflows.json has to list the
destination. The version's release tag and GitHub release have to exist, with no upload left unfinished. The files the
GitHub release holds are saved into the directory, each checked against its digest, and the directory, how the tag's
dev-workflows.json versions the packages, and the configuration commit are written to the step's outputs. Nothing from
the configuration commit or the tag is checked out or run.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER Version
The released version whose packages fill the destination, such as 1.2.0.

.PARAMETER ConfigurationCommit
The full SHA of the candidate commit whose dev-workflows.json lists the destination.

.PARAMETER Destination
The address of the destination the fill puts the release's packages at.

.PARAMETER EventName
The event that started the run, as GITHUB_EVENT_NAME gives it.

.PARAMETER Ref
The ref the run is for, as GITHUB_REF gives it.

.PARAMETER DefaultBranch
The repository's default branch, as the event names it.

.PARAMETER Directory
The directory the packages are saved in, which doesn't exist yet.

.PARAMETER Workspace
The top of the repository's checkout, at the default branch's commit, with candidate and the tags fetched.

.PARAMETER ActionCommit
The commit the release workflow calls Dev-Workflows' actions at: by default, the name of the folder GitHub fetched them
into, which is the ref the workflow names.

.EXAMPLE
./Save-FillPackage.ps1 -Repository <owner>/<repository> -Version 1.2.0 -ConfigurationCommit <SHA> -Destination https://npm.example.org/ -EventName workflow_dispatch -Ref refs/heads/main -DefaultBranch main
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Repository,
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $ConfigurationCommit,
    [Parameter(Mandatory)] [string] $Destination,
    [Parameter(Mandatory)] [AllowEmptyString()] [string] $EventName,
    [Parameter(Mandatory)] [AllowEmptyString()] [string] $Ref,
    [Parameter(Mandatory)] [AllowEmptyString()] [string] $DefaultBranch,
    [string] $Directory = 'fill-packages',
    [string] $Workspace = (Get-Location).Path,
    [string] $ActionCommit = (Split-Path -Leaf (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

# Runs git in the workspace: its exit code, and the lines it wrote to stdout apart from what it wrote to stderr.
function Invoke-WorkspaceGit {
    param([Parameter(Mandatory)] [string[]] $Arguments)

    $written = @(& git -C $Workspace @Arguments 2>&1)

    [pscustomobject]@{
        Code   = $LASTEXITCODE
        Answer = @($written | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
        Said   = @($written | ForEach-Object { "$_" }) -join "`n"
    }
}

if (-not $DefaultBranch -or $EventName -cne 'workflow_dispatch' -or $Ref -cne "refs/heads/$DefaultBranch") {
    throw "The fill runs from a workflow_dispatch on the default branch, $DefaultBranch, and this run is a $EventName on $Ref."
}

# The default branch's release workflow is the template of the Dev-Workflows release whose fill runs.
$actionRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$templateVersion = (Get-Content -LiteralPath (Join-Path $actionRoot 'VERSION') -Raw).Trim()
$template = [System.IO.File]::ReadAllText((Join-Path $actionRoot 'templates' 'release.yml'))
$project = Read-CheckoutProjectFile -Workspace $Workspace -Repository $Repository -Reader fill-check
$workflowFile = Join-Path $Workspace '.github' 'workflows' 'release.yml'
$text = if (Test-Path -LiteralPath $workflowFile -PathType Leaf) { [System.IO.File]::ReadAllText($workflowFile) } else { $null }
$problem = Test-ProjectReleaseWorkflow -Project $project -Text $text -Template $template -Version $templateVersion -Commit $ActionCommit

if ($problem) {
    throw "The fill runs from the default branch's release workflow as Dev-Workflows v$templateVersion's template renders it, and $($problem.TrimEnd('.'))."
}

# The fill publishes from the release environment, whose deployment rules admit only the default branch and the release
# tags.
$environmentProblem = Test-ReleaseEnvironment -Repository $Repository -Environment $project.Release.Environment -DefaultBranch $DefaultBranch

if ($environmentProblem) {
    throw $environmentProblem
}

# The configuration commit is on candidate, with its full gate passed there, and lists the destination.
if ($ConfigurationCommit -cnotmatch '^[0-9a-f]{40}$') {
    throw "The configuration commit $ConfigurationCommit isn't a full commit SHA."
}

$held = Invoke-WorkspaceGit -Arguments 'merge-base', '--is-ancestor', $ConfigurationCommit, 'refs/remotes/origin/candidate'

if ($held.Code -eq 1) {
    throw "The configuration commit $ConfigurationCommit isn't on candidate."
}

if ($held.Code -ne 0) {
    throw "Reading whether candidate holds the configuration commit $ConfigurationCommit failed: $($held.Said)"
}

$gateWorkflow = $project.Release.GateWorkflow
$run = Find-GateRun -Repository $Repository -Workflow $gateWorkflow -Commit $ConfigurationCommit

if (-not $run) {
    throw "$gateWorkflow hasn't passed on a push to candidate for the configuration commit $ConfigurationCommit."
}

# The fill publishes only by a dev-workflows.json that gives publishing, so a commit without one never reads as the
# public defaults.
$configured = Read-CheckoutProjectFile -Workspace $Workspace -Commit $ConfigurationCommit -Repository $Repository -Reader fill-check

if (-not $configured -or -not $configured.Publishing.Configured) {
    throw "The fill publishes by the publishing configuration in dev-workflows.json, and the configuration commit $ConfigurationCommit gives none."
}

$target = Resolve-ListedDestination -Address $Destination -Publishing $configured.Publishing -Reader "The fill's destination input"

# The version's tag and GitHub release, whose files are saved, each checked against its digest.
if ($Version -cnotmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$') {
    throw "The fill's version input, $Version, isn't a version, such as 1.2.0."
}

$tag = "v$Version"
$tagged = Invoke-WorkspaceGit -Arguments 'rev-parse', '--verify', '--quiet', "refs/tags/$tag^{commit}"

if ($tagged.Code -ne 0 -or $tagged.Answer.Count -ne 1) {
    throw "The repository has no release tag $tag."
}

$release = Invoke-GitHubApi -Path "repos/$Repository/releases/tags/$tag" -AllowNotFound

if (-not $release) {
    throw "$tag has no GitHub release, which holds the packages the fill publishes."
}

$unfinished = @(Get-ReleaseAttachment -Release $release -Unfinished)

if ($unfinished.Count -gt 0) {
    throw "The GitHub release $tag holds files an upload left unfinished: $($unfinished -join ', '). Remove them, and run the release again, before the fill."
}

$directory = [System.IO.Path]::GetFullPath($Directory, $Workspace)

if (Test-Path -LiteralPath $directory) {
    throw "The fill saves the release's packages into $directory, which exists already."
}

$output = gh release download $tag --repo $Repository --dir $directory 2>&1

if ($LASTEXITCODE -ne 0) {
    throw "Downloading the files of the GitHub release $tag failed: $(($output | ForEach-Object { "$_" }) -join "`n")"
}

$digestProblems = @(Test-DigestFile -Directory $directory)

if ($digestProblems.Count -gt 0) {
    throw "The files of the GitHub release $tag don't match their digests: $($digestProblems -join '; ')."
}

$tagProject = Read-CheckoutProjectFile -Workspace $Workspace -Commit $tagged.Answer[0].Trim() -Repository $Repository -Reader fill-check
$versioning = if ($tagProject) { $tagProject.PackageVersioning } else { 'single' }

Write-Host "Saved $tag's packages into $directory, to fill $($target.Address) by the configuration of $ConfigurationCommit, which $gateWorkflow passed on candidate in run $($run.id)"

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "directory=$directory", "versioning=$versioning", "configuration-commit=$ConfigurationCommit"
}
