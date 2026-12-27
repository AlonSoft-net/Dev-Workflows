#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Checks that every Markdown document's links and anchors resolve, that every Mermaid diagram it holds parses, and that
the documents meet the documentation standard.

.DESCRIPTION
Checks each Markdown document under the root, as Test-DocumentLink sets out: each relative link names a file that
exists, each anchor names a heading or an id its document holds, and each link into the repository at the release
given or at a branch named resolves as a relative link does, and each one at another ref, a tag or a commit, as the
repository's history holds it. A pinned document links into the repository absolutely, at that release alone, but to
an anchor of its own or within the pinned folder that holds it, and a pinned path that names no document, or the
root, fails. A link into another repository resolves as the checkout given for it holds it, at the release given with
it. In any repository but Dev-Workflows, a link into Dev-Workflows and a path into a release's checkout name the
release of this tooling, the one the project follows, but in an entry of CHANGELOG.md, docs/decisions.md,
docs/requests.md or a root <SUBJECT>-HISTORY.md, and each call of Dev-Workflows' actions and workflows under .github pins that release's
commit, with its tag beside it. It reads folders whose names start with a dot too, and in a git working tree only the
documents git doesn't ignore, and fails a root that holds none.

Each Mermaid diagram the documents hold is parsed by Mermaid's own parser, as Test-DocumentDiagram sets out, which
Node.js runs, installed into the root's .sandbox/tools only where a document holds a diagram.

The documents are held to the documentation standard too, as Test-DocumentStandard sets out: the
structure's places and filenames, and the shape of the README's links, the roadmap and the changelog, and the
decision record's entries and index. A proposal its records don't trace is listed apart, as unrecorded: a rejected
one no decision links, one of an item being implemented or verified, on dev or released, that no decision links,
and one outside docs/proposals/rejected that neither the roadmap nor a changelog's Work table links.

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
The folders and documents, relative to the root, whose documents link into the repository at the release alone.

.PARAMETER Checkout
The checkouts of other repositories the documents link into, each a git working tree whose origin remote names its
GitHub repository, as <path>, or as <path>=<release> where its links name that release.

.PARAMETER Exclude
The folders whose documents aren't checked, at any depth.

.EXAMPLE
./Test-Document.ps1 -Root . -Repository <owner>/<repository> -Release v1.0.0-preview.1 -PinnedPath instructions

.EXAMPLE
./Test-Document.ps1 -Root .
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Root,
    [string] $Repository = '',
    [string] $Release = '',
    [string[]] $Branch = @('main'),
    [string[]] $PinnedPath = @(),
    [string[]] $Checkout = @(),
    [string[]] $Exclude = @('.git', '.sandbox', 'node_modules')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

$links = Test-DocumentLink -Root $Root -Repository $Repository -Release $Release -Branch $Branch -PinnedPath $PinnedPath -Checkout $Checkout -Exclude $Exclude
$diagrams = Test-DocumentDiagram -Root $Root -Exclude $Exclude
$standard = Test-DocumentStandard -Root $Root -Repository $Repository -Exclude $Exclude
$problems = @($links.Problems) + @($diagrams.Problems) + @($standard.Problems)
$unrecorded = @($standard.Unrecorded)
$findings = @($standard.Findings)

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
