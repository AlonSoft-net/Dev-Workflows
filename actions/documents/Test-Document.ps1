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
Node.js runs, installed into the root's .sandbox/tools only where a document holds a diagram.

With -Standard, the documents are held to the documentation standard too, as Test-DocumentStandard sets out: the
structure's places and filenames, and the shape of the README's links, the features status, the roadmap and the
changelog, and the decision record's entries and index. A document in docs/accepted or docs/rejected that no decision
links is listed apart, as unrecorded.

Every problem and every unrecorded document is listed, and any of them fails the check. Each advisory finding, where a
reader may struggle, is listed after them, and fails nothing.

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

.PARAMETER Standard
Holds the documents to the documentation standard too.

.EXAMPLE
./Test-Document.ps1 -Root . -Repository <owner>/<repository> -Release v1.0.0-preview.1 -PinnedPath instructions

.EXAMPLE
./Test-Document.ps1 -Root . -Standard
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Root,
    [string] $Repository = '',
    [string] $Release = '',
    [string[]] $Branch = @('main'),
    [string[]] $PinnedPath = @(),
    [string[]] $Exclude = @('.git', '.sandbox', 'node_modules'),
    [switch] $Standard
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$links = Test-DocumentLink -Root $Root -Repository $Repository -Release $Release -Branch $Branch -PinnedPath $PinnedPath -Exclude $Exclude
$diagrams = Test-DocumentDiagram -Root $Root -Exclude $Exclude
$problems = @($links.Problems) + @($diagrams.Problems)
$unrecorded = @()
$findings = @()

if ($Standard) {
    $standardResult = Test-DocumentStandard -Root $Root -Repository $Repository -Exclude $Exclude
    $problems += @($standardResult.Problems)
    $unrecorded = @($standardResult.Unrecorded)
    $findings = @($standardResult.Findings)
}

$isOneDocument = $links.Documents -eq 1
Write-Host "Checked $($links.Documents) $(if ($isOneDocument) { 'document' } else { 'documents' }), the $($links.Links) $(if ($links.Links -eq 1) { 'link' } else { 'links' }) $(if ($isOneDocument) { 'it gives' } else { 'they give' }) and the $($diagrams.Diagrams) Mermaid $(if ($diagrams.Diagrams -eq 1) { 'diagram' } else { 'diagrams' }) $(if ($isOneDocument) { 'it holds' } else { 'they hold' })."

foreach ($problem in $problems) {
    Write-Host "  $problem"
}

foreach ($document in $unrecorded) {
    Write-Host "  Unrecorded: $document"
}

# An advisory finding marks where a reader may struggle, and never fails the check.
foreach ($finding in $findings) {
    Write-Host "  Finding: $finding"
}

if ($problems.Count -gt 0 -or $unrecorded.Count -gt 0) {
    $counts = @(
        if ($problems.Count -gt 0) { "$($problems.Count) $(if ($problems.Count -eq 1) { 'problem' } else { 'problems' })" }
        if ($unrecorded.Count -gt 0) { "$($unrecorded.Count) unrecorded $(if ($unrecorded.Count -eq 1) { 'document' } else { 'documents' })" }
    )
    Write-Host "The documents' check failed: $($counts -join ' and ')."
    exit 1
}
