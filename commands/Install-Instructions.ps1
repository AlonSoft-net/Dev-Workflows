#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Installs Dev-Workflows' instructions: the machine rules at the user level, or a release's project rules, skills and
agent definitions in a project.

.DESCRIPTION
Without -Project, it installs the machine rules of the Dev-Workflows checkout it runs from at the user level:
instructions/machine.md as CLAUDE.md. Every session on the machine reads them, so the release installed is the newest
any project on the machine follows, and the command refuses an older one unless -Force. A Dev-Workflows skill an
earlier release installed at the user level is removed, since Claude Code runs a user-level skill over a project's
skill of the same name; one the user changed is kept beside its place, as its copy.

With -Project, it installs a release's project rules, skills and agent definitions in the project's .claude folder:
the rules as dev-workflows/rules.md, which the project's CLAUDE.md imports with the line
@.claude/dev-workflows/rules.md, each skill in skills, and each agent definition in agents. The agent definitions are
installed in the project alone, never at the user level. The release is this checkout's, or the one -Release names,
read from its checkout in the Dev-Workflows home. A release from before 1.0.0-preview.18 ships its working rules as
instructions/CLAUDE.md and its skills in instructions/skills, and they're installed the same way. The rules' tooling
section is written for the release installed, so the project's sessions import that release's module:
modules/Dev-Workflows.psd1, or actions/DevWorkflows.psm1 in a release whose checkout has no
modules/Dev-Workflows.psd1, one from before 1.0.0-preview.19. The command warns where the project's CLAUDE.md lacks
the import or names another release, and leaves CLAUDE.md as it is.

With -Project, a release from 1.0.0-rc.12 on is installed only in a project whose dev-workflows.json, at its root,
gives the name the project goes by, which its sessions are found by. The command stops before it changes anything
where the file gives none, or the project has none, naming the property to add.

With -Project, it also writes the project's .github/workflows/release.yml: the release's release workflow template,
rendered from the release values of the project's dev-workflows.json, its actions called at the release's tag, or,
with a warning, at the checkout's HEAD where the checkout holds no tag of its release, as a candidate's doesn't. A
checkout that isn't a repository of its own, or holds no commit, is refused. It
writes the file where the release has the template and the project has a dev-workflows.json or a release workflow, and
warns, writing nothing there, where the project's origin isn't a GitHub repository or its dev-workflows.json gives no
release. The file's outcome is Added, Updated or Unchanged.

Beside the files it installs, it writes dev-workflows.json, which names the release installed, the checkout it came
from at the user level, and the digest of each file it installed, and it reports each file's outcome:

- Added: the file wasn't there.
- Updated: the file was as an earlier release installed it, and this release's replaced it.
- Unchanged: the file already holds this release's.
- Kept: the file was changed since it was installed, or wasn't installed by Dev-Workflows, so it stays as it is.
- Replaced: with -Force, a file kept otherwise is replaced, and its copy is kept beside it.
- Removed: an earlier release installed the file, unchanged since, and this release doesn't ship it there.
- Moved: a skill an earlier release installed at the user level, changed since, is moved beside its place.

It also writes a pin record in the Dev-Workflows home's pins folder, through Set-ReleasePin, one for each folder it
installs instructions in, naming that folder and the release installed there. Remove-Leftover keeps each release
checkout a pin record names.

The rules themselves are never kept beside another release's skills: where the rules in place were changed since they
were installed, or weren't installed by Dev-Workflows, the install stops before it changes anything, and -Force
installs them, keeping the copy beside them.

.PARAMETER Path
The folder the machine rules are installed in.

.PARAMETER Project
The project the release's project rules and skills are installed in.

.PARAMETER Release
The release installed in the project, as its tag, such as v1.0.0-preview.17; this checkout's where none is given.

.PARAMETER DevWorkflowsHome
The machine's Dev-Workflows home, which holds each release's checkout as a folder named for its tag, and the pin
records.

.PARAMETER Force
Replaces the files a user changed, keeping each one's copy beside it, and installs a release older than the one
installed.

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Install-Instructions.ps1 -WhatIf

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Install-Instructions.ps1 -Project <project> -Release v1.0.0-preview.17
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $Path,
    [string] $Project,
    [ValidatePattern('^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-[0-9A-Za-z.-]+)?$')] [string] $Release,
    [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows'),
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'modules' 'Dev-Workflows.psd1') -Force

if ($Path -and $Project) {
    throw '-Path names where the machine rules go and -Project the project the project rules go in; give one.'
}

if ($Release -and -not $Project) {
    throw "-Release names the release a project's rules come from, so it takes -Project."
}

$checkout = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$inProject = [bool] $Project
$source = $checkout

if ($Release) {
    $source = [System.IO.Path]::GetFullPath((Join-Path $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DevWorkflowsHome) $Release))

    if (-not (Test-Path -LiteralPath (Join-Path $source 'VERSION'))) {
        throw "$Release has no checkout at $source. This makes it: git clone --quiet --depth 1 --branch $Release https://github.com/AlonSoft-net/Dev-Workflows $source"
    }
}

$version = (Get-Content -LiteralPath (Join-Path $source 'VERSION') -Raw).Trim()
$tag = "v$version"

if ($Release -and $Release -cne $tag) {
    throw "The checkout at $source declares $version, not $Release."
}

$projectRoot = if ($inProject) { $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Project) } else { $null }
$target = if ($inProject) { Join-Path $projectRoot '.claude' } else { $PSCmdlet.GetUnresolvedProviderPathFromPSPath($(if ($Path) { $Path } else { Join-Path $HOME '.claude' })) }
$markerPath = Join-Path $target 'dev-workflows.json'
$utf8 = [System.Text.UTF8Encoding]::new($false)

# A project goes by the name its dev-workflows.json gives, which its sessions are found by, from the release that
# takes the name on, so an install of such a release in a project that gives none stops before anything changes.
$namedFrom = '1.0.0-rc.12'

if ($inProject -and (Compare-Version -Left $version -Right $namedFrom) -ge 0) {
    $projectFile = Join-Path $projectRoot 'dev-workflows.json'
    $hasProjectFile = [System.IO.File]::Exists($projectFile)
    $projectName = if ($hasProjectFile) { (ConvertFrom-ProjectFile -Text ([System.IO.File]::ReadAllText($projectFile)) -FilePath $projectFile).ProjectName }

    if (-not $projectName) {
        throw "$projectRoot $(if ($hasProjectFile) { "has a dev-workflows.json that gives no name" } else { 'has no dev-workflows.json' }), the name the project goes by, which Dev-Workflows $version requires. Add `"name`": `"<the project's name>`" to $(if ($hasProjectFile) { 'it' } else { 'a dev-workflows.json at its root' }), and install again."
    }
}

# The SHA-256 digest of a file's bytes.
function Get-Digest {
    param([Parameter(Mandatory)] [byte[]] $Bytes)

    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
}

# One file's outcome.
function New-Outcome {
    param([Parameter(Mandatory)] [string] $File, [Parameter(Mandatory)] [string] $Action, [string] $Detail = '')

    [pscustomobject]@{ File = $File; Action = $Action; Detail = $Detail }
}

# Project rules with their tooling section written for the release installed, importing the module at its path in the
# release's checkout, in place of the section they ship with, or after them where they ship none.
function Set-ToolingSection {
    param([Parameter(Mandatory)] [string] $Text, [Parameter(Mandatory)] [string] $Tag, [Parameter(Mandatory)] [string] $Module)

    $newline = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $lines = [System.Collections.Generic.List[string]]::new([string[]] ($Text -split '\r?\n'))
    $start = $lines.FindIndex([Predicate[string]] { param($line) $line -cmatch '^## The tooling\s*$' })
    $section = @(
        '## The tooling'
        ''
        "The tooling's commands are in the module ``$Module`` of the checkout of ``$Tag``, the release this project"
        "follows, in the machine's Dev-Workflows home:"
        ''
        '```powershell'
        "Import-Module ~/.dev-workflows/$Tag/$Module"
        '```'
        ''
        'Where the checkout is missing, this makes it:'
        ''
        '```powershell'
        "git clone --quiet --depth 1 --branch $Tag https://github.com/AlonSoft-net/Dev-Workflows ~/.dev-workflows/$Tag"
        '```'
    )

    if ($start -lt 0) {
        $before = @($lines)
        $after = @()
    }
    else {
        $end = $lines.FindIndex($start + 1, [Predicate[string]] { param($line) $line.StartsWith('## ') })
        $before = @($lines.GetRange(0, $start))
        $after = if ($end -lt 0) { @() } else { @($lines.GetRange($end, $lines.Count - $end)) }
    }

    $head = ($before -join $newline).TrimEnd()
    $tail = ($after -join $newline).TrimEnd()
    $body = $head + $newline + $newline + ($section -join $newline)

    if ($tail) {
        $body += $newline + $newline + $tail
    }

    $body + $newline
}

# What the install writes, each file's path in the target with its content.
$planned = [ordered]@{}

if (-not $inProject) {
    $rules = Join-Path $source 'instructions' 'machine.md'

    if (-not (Test-Path -LiteralPath $rules)) {
        throw "$source ships no machine rules, instructions/machine.md."
    }

    $planned['CLAUDE.md'] = [System.IO.File]::ReadAllBytes($rules)
}
else {
    $layouts = @(
        @{ Rules = Join-Path $source 'instructions' 'project.md'; Skills = Join-Path $source '.claude' 'skills' }
        @{ Rules = Join-Path $source 'instructions' 'CLAUDE.md'; Skills = Join-Path $source 'instructions' 'skills' }
    )
    $layout = $layouts | Where-Object { Test-Path -LiteralPath $_.Rules } | Select-Object -First 1

    if (-not $layout) {
        throw "$source ships no project rules, as instructions/project.md or, before 1.0.0-preview.18, instructions/CLAUDE.md."
    }

    # The release's module: its manifest, or the one module of a release from before 1.0.0-preview.19.
    $manifest = Join-Path $source 'modules' 'Dev-Workflows.psd1'
    $module = if (Test-Path -LiteralPath $manifest -PathType Leaf) { 'modules/Dev-Workflows.psd1' } else { 'actions/DevWorkflows.psm1' }
    $text = Set-ToolingSection -Text ([System.IO.File]::ReadAllText($layout.Rules)) -Tag $tag -Module $module
    $planned['dev-workflows/rules.md'] = $utf8.GetBytes($text)

    # The skills, then the agent definitions.
    foreach ($folder in @{ Source = $layout.Skills; Target = 'skills' }, @{ Source = (Join-Path $source '.claude' 'agents'); Target = 'agents' }) {
        if (Test-Path -LiteralPath $folder.Source) {
            foreach ($file in Get-ChildItem -LiteralPath $folder.Source -File -Recurse | Sort-Object -Property FullName) {
                $planned[$folder.Target + '/' + [System.IO.Path]::GetRelativePath($folder.Source, $file.FullName).Replace('\', '/')] = [System.IO.File]::ReadAllBytes($file.FullName)
            }
        }
    }
}

# The project's release workflow, rendered from its dev-workflows.json by the release's template before anything is
# written, or nothing where the release has no template or the project doesn't release through one.
$workflowText = $null
$workflowPath = if ($inProject) { Join-Path $projectRoot '.github' 'workflows' 'release.yml' } else { $null }
$templatePath = Join-Path $source 'templates' 'release.yml'
$settingsPath = if ($inProject) { Join-Path $projectRoot 'dev-workflows.json' } else { $null }

if ($inProject -and (Test-Path -LiteralPath $templatePath -PathType Leaf) -and ((Test-Path -LiteralPath $workflowPath) -or (Test-Path -LiteralPath $settingsPath))) {
    $origin = Invoke-GitCommand -Path $projectRoot -Arguments 'remote', 'get-url', 'origin'
    $repository = if ($origin.Code -eq 0 -and $origin.Text -match 'github\.com[:/](?<repository>[\w.-]+/[\w.-]+?)(\.git)?$') { $Matches['repository'] } else { '' }
    $settings = if ($repository -and (Test-Path -LiteralPath $settingsPath)) { ConvertFrom-ProjectFile -Text ([System.IO.File]::ReadAllText($settingsPath)) -Repository $repository } else { $null }

    # The project takes this release, so its file holds none of the settings an earlier release took and this one doesn't.
    if ($settings) { Assert-CurrentProjectFile -Project $settings }

    if (-not $repository) {
        Write-Warning "$projectRoot's origin names no GitHub repository, which its release workflow is rendered for, so .github/workflows/release.yml isn't written."
    }
    elseif (-not $settings -or -not $settings.Release) {
        Write-Warning "$projectRoot's dev-workflows.json gives no release, the values its release workflow is rendered with, so .github/workflows/release.yml isn't written. Add them, and install again."
    }
    else {
        # The tag and the HEAD are read only where the checkout is a repository of its own, never of one around it.
        $prefix = Invoke-GitCommand -Path $source -Arguments 'rev-parse', '--show-prefix'
        $own = $prefix.Code -eq 0 -and -not "$($prefix.Text)".Trim()
        $tagged = if ($own) { Invoke-GitCommand -Path $source -Arguments 'rev-parse', '--verify', '--quiet', "refs/tags/$tag^{commit}" }
        $head = if ($own) { Invoke-GitCommand -Path $source -Arguments 'rev-parse', '--verify', '--quiet', 'HEAD^{commit}' }

        $actionCommit = if ($tagged -and $tagged.Code -eq 0) { $tagged.Text }
        elseif ($repository -ceq 'AlonSoft-net/Dev-Workflows') { '' }
        elseif ($head -and $head.Code -eq 0) {
            # A candidate's checkout holds no tag until its release.
            Write-Warning "$source holds no tag $tag, so the release workflow calls Dev-Workflows' actions at its HEAD, $($head.Text), as a pre-test of a candidate takes them. A take installs from the release's tagged checkout, since the project's release command refuses a pin at any other commit."
            $head.Text
        }
        else {
            throw "$source holds no tag $tag, and isn't a repository of its own with a commit, so its release workflow has no commit to call Dev-Workflows' actions at."
        }

        $workflowText = Get-ReleaseWorkflowText -Template ([System.IO.File]::ReadAllText($templatePath)) -Project $settings -Version $version -Commit $actionCommit
    }
}

$installed = @{ release = $null; files = @{} }

if (Test-Path -LiteralPath $markerPath) {
    $marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable
    $installed.release = $marker['release']
    $installed.files = if ($marker['files']) { $marker['files'] } else { @{} }
}

if ($installed.release -and -not $Force -and (Compare-Version -Left $version -Right $installed.release) -lt 0) {
    $why = if ($inProject) { "The project's instructions move to an earlier release only by choice" } else { "The machine's rules are the newest release any of its projects follows" }
    throw "$target holds the instructions of $($installed.release), which is newer than $version. $why; -Force installs $version over them."
}

$record = [ordered]@{}
$verbs = @{ Added = 'Add'; Updated = 'Update'; Replaced = 'Replace' }
$stamp = [datetime]::UtcNow.ToString('yyyyMMddHHmmss')

# Each file's outcome, decided before anything is written.
$steps = foreach ($file in $planned.Keys) {
    $to = Join-Path $target $file
    $digest = Get-Digest -Bytes $planned[$file]
    $recorded = if ($installed.files.Contains($file)) { $installed.files[$file] } else { $null }
    $current = if (Test-Path -LiteralPath $to) { Get-Digest -Bytes ([System.IO.File]::ReadAllBytes($to)) } else { $null }
    $backup = $null

    $outcome = if (-not $current) {
        New-Outcome -File $file -Action 'Added'
    }
    elseif ($current -ceq $digest) {
        New-Outcome -File $file -Action 'Unchanged'
    }
    elseif ($recorded -and $current -ceq $recorded) {
        New-Outcome -File $file -Action 'Updated'
    }
    elseif ($Force) {
        $backup = "$to.$stamp.bak"
        New-Outcome -File $file -Action 'Replaced' -Detail "Your copy is kept as $backup"
    }
    else {
        $why = if ($recorded) { 'Changed since it was installed' } else { 'Yours, from before the instructions were installed' }
        New-Outcome -File $file -Action 'Kept' -Detail "$why; -Force replaces it, keeping your copy beside it"
    }

    [pscustomobject]@{ Outcome = $outcome; To = $to; Digest = $digest; Recorded = $recorded; Backup = $backup }
}

# The rules name the skills and the tooling they go with, so an install that keeps changed rules installs nothing
# beside them, and the instructions in place stay as they are, whole.
$rulesFile = if ($inProject) { 'dev-workflows/rules.md' } else { 'CLAUDE.md' }
$keptRules = $steps | Where-Object { $_.Outcome.File -ceq $rulesFile -and $_.Outcome.Action -ceq 'Kept' }

if ($keptRules) {
    throw "$($keptRules.To): $($keptRules.Outcome.Detail.Split(';')[0]), so $version's rules can't replace it, and the install changes nothing. -Force installs them, keeping your copy beside them."
}

foreach ($step in $steps) {
    $outcome = $step.Outcome
    $to = $step.To

    if ($outcome.Action -in 'Added', 'Updated', 'Replaced' -and $PSCmdlet.ShouldProcess($to, "$($verbs[$outcome.Action]) it with $version's $($outcome.File)")) {
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to)

        if ($step.Backup) {
            Copy-Item -LiteralPath $to -Destination $step.Backup
        }

        [System.IO.File]::WriteAllBytes($to, $planned[$outcome.File])
    }

    # A file kept stays recorded as it was installed, so a later install still finds it changed.
    if ($outcome.Action -ne 'Kept') {
        $record[$outcome.File] = $step.Digest
    }
    else {
        Write-Warning "${to}: $($outcome.Detail)"

        if ($step.Recorded) {
            $record[$outcome.File] = $step.Recorded
        }
    }

    $outcome
}

foreach ($file in @($installed.files.Keys | Where-Object { -not $planned.Contains($_) } | Sort-Object)) {
    $to = Join-Path $target $file

    if (-not (Test-Path -LiteralPath $to)) {
        continue
    }

    if ((Get-Digest -Bytes ([System.IO.File]::ReadAllBytes($to))) -cne $installed.files[$file]) {
        # A user-level copy of a skill would hide the project's own, so a changed one is moved aside rather than kept.
        if (-not $inProject -and $file -like 'skills/*') {
            $backup = "$to.$stamp.bak"

            if ($PSCmdlet.ShouldProcess($to, "Move $file, which $version doesn't install at the user level, to $backup")) {
                Move-Item -LiteralPath $to -Destination $backup
            }

            New-Outcome -File $file -Action 'Moved' -Detail "Changed since it was installed, and a user-level skill hides a project's own; your copy is kept as $backup"
            continue
        }

        $outcome = New-Outcome -File $file -Action 'Kept' -Detail "Changed since it was installed, and $version doesn't ship it"
        Write-Warning "${to}: $($outcome.Detail)"
        $outcome
        continue
    }

    if ($PSCmdlet.ShouldProcess($to, "Remove $file, which $version doesn't ship there")) {
        Remove-Item -LiteralPath $to

        # A skill's folder, or the agent definitions' folder, goes with its last file.
        $folder = Split-Path -Parent $to

        while ($folder.Length -gt $target.Length -and -not (Get-ChildItem -LiteralPath $folder -Force)) {
            Remove-Item -LiteralPath $folder
            $folder = Split-Path -Parent $folder
        }
    }

    New-Outcome -File $file -Action 'Removed'
}

if ($PSCmdlet.ShouldProcess($markerPath, "Record $version's instructions as installed")) {
    $null = New-Item -ItemType Directory -Force -Path $target
    $marker = if ($inProject) { [ordered]@{ release = $version; files = $record } } else { [ordered]@{ release = $version; checkout = $checkout.Replace('\', '/'); files = $record } }
    # Written with LF alone, as it's stored, since ConvertTo-Json joins its lines with the platform's newline.
    [System.IO.File]::WriteAllText($markerPath, (($marker | ConvertTo-Json) -replace '\r\n', "`n") + "`n")
}

# The pin record of the folder installed in, which keeps its release's checkout.
Set-ReleasePin -PinnedBy ([System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($target)).Replace('\', '/')) -Release $version -DevWorkflowsHome $DevWorkflowsHome -WhatIf:([bool] $WhatIfPreference)

if ($null -ne $workflowText) {
    $current = if (Test-Path -LiteralPath $workflowPath) { [System.IO.File]::ReadAllText($workflowPath) } else { $null }

    if ($current -ceq $workflowText) {
        New-Outcome -File '.github/workflows/release.yml' -Action 'Unchanged'
    }
    else {
        if ($PSCmdlet.ShouldProcess($workflowPath, "Write the release workflow $version's template renders from dev-workflows.json")) {
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $workflowPath)
            [System.IO.File]::WriteAllText($workflowPath, $workflowText)
        }

        New-Outcome -File '.github/workflows/release.yml' -Action $(if ($null -eq $current) { 'Added' } else { 'Updated' })
    }
}

if ($inProject) {
    $claudePath = Join-Path $projectRoot 'CLAUDE.md'

    if (-not (Test-Path -LiteralPath $claudePath)) {
        Write-Warning "$projectRoot has no CLAUDE.md. Add one that names $tag and imports the rules with the line @.claude/dev-workflows/rules.md."
    }
    else {
        $claude = Get-Content -LiteralPath $claudePath -Raw

        if ($claude -notmatch '(?m)^\s*@\.claude/dev-workflows/rules\.md\s*$') {
            Write-Warning "$claudePath doesn't import the rules. Add the line @.claude/dev-workflows/rules.md."
        }

        if ($claude -match 'Dev-Workflows/(?:blob|tree)/(v[0-9][^/\s)]*)/' -and $Matches[1] -cne $tag) {
            Write-Warning "$claudePath names $($Matches[1]), and $tag's instructions are installed."
        }
    }
}

$previous = if ($installed.release -and $installed.release -cne $version) { ", in place of $($installed.release)" } else { '' }
$state = if ($WhatIfPreference) { 'would be' } else { 'are' }
$what = if ($inProject) { 'project rules, skills and agent definitions' } else { 'machine rules' }
Write-Host "Dev-Workflows' $what $version $state installed in $target$previous."
