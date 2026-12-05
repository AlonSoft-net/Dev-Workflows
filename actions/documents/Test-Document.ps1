#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Checks that every Markdown document's links and anchors resolve.

.DESCRIPTION
Checks each Markdown document under the root, as Test-DocumentLink sets out: each relative link names a file that
exists, each anchor names a heading or an id its document holds, and each link into the repository at the release
given resolves as a relative link does. A document in a pinned folder links into the repository at that release
alone. Every problem is listed, and any problem fails the check.

.PARAMETER Root
The repository's root.

.PARAMETER Repository
The repository, as owner/name, whose links at the release are checked.

.PARAMETER Release
The tag a link into the repository is checked at; empty checks none.

.PARAMETER PinnedPath
The folders, relative to the root, whose documents link into the repository at the release alone.

.PARAMETER Exclude
The folders whose documents aren't checked, at any depth.

.EXAMPLE
./Test-Document.ps1 -Root . -Repository <owner>/<repository> -Release v1.0.0-preview.1 -PinnedPath instructions
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Root,
    [string] $Repository = '',
    [string] $Release = '',
    [string[]] $PinnedPath = @(),
    [string[]] $Exclude = @('.git', '.sandbox', 'node_modules')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'DevWorkflows.psm1') -Force

$result = Test-DocumentLink -Root $Root -Repository $Repository -Release $Release -PinnedPath $PinnedPath -Exclude $Exclude
Write-Host "Checked $($result.Documents) documents and the $($result.Links) links they give."

foreach ($problem in $result.Problems) {
    Write-Host "  $problem"
}

if ($result.Problems.Count -gt 0) {
    Write-Host "The documents' check failed: $($result.Problems.Count) $(if ($result.Problems.Count -eq 1) { 'problem' } else { 'problems' })."
    exit 1
}
