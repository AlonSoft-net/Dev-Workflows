#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Checks that every Markdown document's links and anchors resolve, and that every Mermaid diagram it holds parses.

.DESCRIPTION
Checks each Markdown document under the root, as Test-DocumentLink sets out: each relative link names a file that
exists, each anchor names a heading or an id its document holds, and each link into the repository at the release
given or at a branch named resolves as a relative link does, and each one at another ref, a tag or a commit, as the
repository's history holds it. A document in a pinned folder links into the repository at that release alone. It
reads folders whose names start with a dot too, and in a git working tree only the documents git doesn't ignore, and
fails a root that holds none.

Each Mermaid diagram the documents hold is parsed by Mermaid's own parser, as Test-DocumentDiagram sets out, which
Node.js runs, installed into the root's .sandbox/tools only where a document holds a diagram. Every problem is listed,
and any problem fails the check.

.PARAMETER Root
The repository's root.

.PARAMETER Repository
The repository, as owner/name, whose links are checked.

.PARAMETER Release
The tag a link into the repository is checked at as a relative link is, and the one a pinned document links at;
empty names none.

.PARAMETER Branch
The branches a link into the repository is checked at as a relative link is: main by default.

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
    [string[]] $Branch = @('main'),
    [string[]] $PinnedPath = @(),
    [string[]] $Exclude = @('.git', '.sandbox', 'node_modules')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$links = Test-DocumentLink -Root $Root -Repository $Repository -Release $Release -Branch $Branch -PinnedPath $PinnedPath -Exclude $Exclude
$diagrams = Test-DocumentDiagram -Root $Root -Exclude $Exclude
$problems = @($links.Problems) + @($diagrams.Problems)
$isOneDocument = $links.Documents -eq 1
Write-Host "Checked $($links.Documents) $(if ($isOneDocument) { 'document' } else { 'documents' }), the $($links.Links) $(if ($links.Links -eq 1) { 'link' } else { 'links' }) $(if ($isOneDocument) { 'it gives' } else { 'they give' }) and the $($diagrams.Diagrams) Mermaid $(if ($diagrams.Diagrams -eq 1) { 'diagram' } else { 'diagrams' }) $(if ($isOneDocument) { 'it holds' } else { 'they hold' })."

foreach ($problem in $problems) {
    Write-Host "  $problem"
}

if ($problems.Count -gt 0) {
    Write-Host "The documents' check failed: $($problems.Count) $(if ($problems.Count -eq 1) { 'problem' } else { 'problems' })."
    exit 1
}
