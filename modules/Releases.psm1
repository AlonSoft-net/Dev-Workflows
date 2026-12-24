# The changelog and a release's steps: its versions, entries and dates, and the step the release and candidate
# commands take next.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'Versions.psm1')
Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')

$months = 'January|February|March|April|May|June|July|August|September|October|November|December'

# The versions of the repository's releases: every tag that is a version, with or without a leading v.
function Get-ReleaseVersion {
    param([Parameter(Mandatory)] [string] $Repository)

    $listed = Invoke-NativeCommand -Command gh -Arguments 'api', "repos/$Repository/git/matching-refs/tags", '--paginate', '--jq', '.[].ref'

    if ($listed.Code -ne 0) {
        throw "Listing $Repository's tags failed with exit code $($listed.Code): $($listed.Text)"
    }

    foreach ($ref in $listed.Output) {
        $version = "$ref" -replace '^refs/tags/v?', ''

        if (ConvertTo-SemanticVersion -Version $version) {
            $version
        }
    }
}

# The changelog's entry for a version: whether it has one, and whether the entry is dated.
function Get-ChangelogEntry {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Version)

    $entry = [pscustomobject]@{ Found = $false; Dated = $false; Line = $null }

    if (-not (Test-Path -LiteralPath $Path)) {
        return $entry
    }

    $lines = [System.IO.File]::ReadAllLines((Convert-Path -LiteralPath $Path))
    $heading = "## ``$Version``"

    for ($index = 0; $index -lt $lines.Count; $index++) {
        if ($lines[$index].TrimEnd() -cne $heading) {
            continue
        }

        $entry.Found = $true
        $next = $lines | Select-Object -Skip ($index + 1) | Where-Object { $_.Trim() } | Select-Object -First 1
        $entry.Line = $next
        $entry.Dated = [bool]($next -and $next -cmatch "^\*($months) [1-9]\d?, \d{4}(\*| ·)")
        break
    }

    $entry
}

# The inputs a workflow gives the release check, read as text from the workflow's file: each key of the step's with
# mapping, a block scalar's lines joined, a quoted scalar unquoted. Nothing where the file calls no release check.
function Get-ReleaseCheckInput {
    param([Parameter(Mandatory)] [string] $Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    $lines = [System.IO.File]::ReadAllLines((Convert-Path -LiteralPath $Path))
    $indentOf = { param($line) $line.Length - $line.TrimStart().Length }
    $use = -1

    for ($index = 0; $index -lt $lines.Count; $index++) {
        if ($lines[$index] -match '^(?<lead>\s*(?:-\s+)?)uses:\s*\S*actions/release-check(?:@\S+)?\s*(?:#.*)?$') {
            $use = $index
            $keyIndent = $Matches['lead'].Length
            break
        }
    }

    if ($use -lt 0) {
        return $null
    }

    # The step runs from its dash to the next line that is less indented than its keys or opens the next step.
    $start = $use

    while ($start -gt 0 -and $lines[$start] -notmatch "^\s{$($keyIndent - 2)}-\s") {
        $start--
    }

    $end = $start + 1

    while ($end -lt $lines.Count -and -not ($lines[$end].Trim() -and ((& $indentOf $lines[$end]) -lt $keyIndent -or $lines[$end] -match "^\s{$($keyIndent - 2)}-\s"))) {
        $end++
    }

    $inputs = [ordered]@{}
    $with = -1

    for ($index = $start; $index -lt $end; $index++) {
        if ($lines[$index] -match "^\s{$keyIndent}with:\s*$") {
            $with = $index
            break
        }
    }

    if ($with -lt 0) {
        return $inputs
    }

    $index = $with + 1

    while ($index -lt $end) {
        $line = $lines[$index]

        if (-not $line.Trim() -or $line.TrimStart().StartsWith('#')) {
            $index++
            continue
        }

        $entryIndent = & $indentOf $line

        if ($entryIndent -le $keyIndent -or $line -notmatch '^\s*(?<key>[\w-]+):\s*(?<value>.*)$') {
            break
        }

        $key = $Matches['key']
        $value = $Matches['value']
        $index++

        if ($value -match '^[|>][+-]?\s*(?:#.*)?$') {
            $block = [System.Collections.Generic.List[string]]::new()

            while ($index -lt $end -and (-not $lines[$index].Trim() -or (& $indentOf $lines[$index]) -gt $entryIndent)) {
                $block.Add($lines[$index])
                $index++
            }

            while ($block.Count -gt 0 -and -not $block[$block.Count - 1].Trim()) {
                $block.RemoveAt($block.Count - 1)
            }

            $common = ($block | Where-Object { $_.Trim() } | ForEach-Object { & $indentOf $_ } | Measure-Object -Minimum).Minimum
            $inputs[$key] = ($block | ForEach-Object { if ($_.Length -ge $common) { $_.Substring($common) } else { '' } }) -join "`n"
        }
        elseif ($value -match "^'(?<text>(?:[^']|'')*)'\s*(?:#.*)?$") {
            $inputs[$key] = $Matches['text'] -replace "''", "'"
        }
        elseif ($value -match '^"(?<text>[^"]*)"\s*(?:#.*)?$') {
            $inputs[$key] = $Matches['text']
        }
        else {
            $inputs[$key] = ($value -replace '\s+#.*$', '').Trim()
        }
    }

    $inputs
}

# The versions a changelog's entries name, newest first, as their headings give them.
function Get-ChangelogVersion {
    param([Parameter(Mandatory)] [string] $Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    foreach ($line in [System.IO.File]::ReadAllLines((Convert-Path -LiteralPath $Path))) {
        if ($line.TrimEnd() -cmatch '^## `(?<version>[^`]+)`$') {
            $Matches['version']
        }
    }
}

# What a release of a candidate still needs, from where main and the tag stand: the steps left, in order, or the reason
# it can't go on. A tag already pushed for the candidate, with main at it, leaves nothing; a tag pushed for another
# commit is never moved; a signed tag made in the clone for the candidate is pushed as it is.
function Get-ReleaseStep {
    param(
        [Parameter(Mandatory)] [string] $Candidate,
        [Parameter(Mandatory)] [string] $Main,
        [Parameter(Mandatory)] [bool] $MainIsBehind,
        [AllowEmptyString()] [string] $PushedTag = '',
        [AllowEmptyString()] [string] $ClonedTag = ''
    )

    $state = [pscustomobject]@{ Steps = @(); Problem = $null }

    if ($PushedTag) {
        if ($PushedTag -cne $Candidate) {
            $state.Problem = "The tag is already pushed for $PushedTag, and a pushed tag is never moved"
        }
        elseif ($Main -cne $Candidate) {
            $state.Problem = "The tag is pushed for $Candidate, and main is at $Main"
        }

        return $state
    }

    if ($Main -cne $Candidate -and -not $MainIsBehind) {
        $state.Problem = "main is at $Main, which isn't behind $Candidate, so it can't fast-forward to it"
        return $state
    }

    if ($ClonedTag -and $ClonedTag -cne $Candidate) {
        $state.Problem = "The clone's tag marks $ClonedTag rather than $Candidate"
        return $state
    }

    $state.Steps = @(
        if (-not $ClonedTag) { 'Sign' }
        if ($Main -cne $Candidate) { 'Promote' }
        'Push'
    )

    $state
}

# A changelog's text with a version's entry dated: the first line under its heading reading Unreleased takes the date
# in its place, anything after it on the line kept. An entry dated already leaves the text as it was; an entry missing,
# or one neither dated nor reading Unreleased, is refused.
function Set-ChangelogDate {
    param([Parameter(Mandatory)] [string] $Text, [Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [datetime] $Date)

    $newline = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $lines = $Text -split '\r?\n'
    $heading = [array]::FindIndex($lines, [Predicate[string]] { param($line) $line.TrimEnd() -ceq "## ``$Version``" })

    if ($heading -lt 0) {
        throw "The changelog has no entry for $Version."
    }

    $index = $heading + 1

    while ($index -lt $lines.Count -and -not $lines[$index].Trim()) {
        $index++
    }

    $line = if ($index -lt $lines.Count) { $lines[$index] } else { '' }

    if ($line -cmatch "^\*($months) [1-9]\d?, \d{4}(\*| ·)") {
        return $Text
    }

    if ($line -cnotmatch '^\*Unreleased(\*| ·)') {
        throw "The entry for $Version reads neither a date nor Unreleased: $line"
    }

    $lines[$index] = '*' + $Date.ToString('MMMM d, yyyy', [cultureinfo]::InvariantCulture) + $line.Substring('*Unreleased'.Length)
    $lines -join $newline
}

# What making a candidate of dev still needs, from where dev and candidate stand: the steps left, in order, whether it
# waits on the candidate's full gate, whether it waits on the maintainer's selection of dev's tip, or the reason it
# can't go on. Dating the changelog makes a new commit, so candidate moves after it and its full gate runs again. A
# candidate that's empty is one the remote doesn't have yet, which the first candidate creates as it moves an existing
# one. A candidate cut already, one main hasn't taken, is under its consumers' tests, so it moves only to the dev tip
# the maintainer selects.
function Get-CandidateStep {
    param(
        [Parameter(Mandatory)] [string] $Dev,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Candidate,
        [Parameter(Mandatory)] [bool] $CandidateIsBehind,
        [Parameter(Mandatory)] [bool] $IsCut,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Selected,
        [Parameter(Mandatory)] [bool] $IsNewestEntry,
        [Parameter(Mandatory)] [bool] $IsDated,
        [Parameter(Mandatory)] [bool] $GatePassed
    )

    $state = [pscustomobject]@{ Steps = @(); WaitsForGate = $false; NeedsSelection = $false; Problem = $null }

    if (-not $IsNewestEntry) {
        $state.Problem = "The changelog's newest entry isn't the version being released"
        return $state
    }

    if ($Candidate -cne $Dev -and -not $CandidateIsBehind) {
        $state.Problem = "candidate is at $Candidate, which isn't behind dev, so it can't fast-forward to it"
        return $state
    }

    if ($Selected -and $Selected -cne $Dev) {
        $state.Problem = "dev's tip is $Dev, not $Selected, the commit selected"
        return $state
    }

    $moves = -not $IsDated -or $Candidate -cne $Dev

    if ($moves -and $IsCut -and -not $Selected) {
        $state.NeedsSelection = $true
        return $state
    }

    if (-not $IsDated) {
        $state.Steps = @('Date', 'Move')
        $state.WaitsForGate = $true
    }
    elseif ($Candidate -cne $Dev) {
        $state.Steps = @('Move')
        $state.WaitsForGate = $true
    }
    elseif (-not $GatePassed) {
        $state.WaitsForGate = $true
    }

    $state
}

# The full gate's record of the commit it checked: the commit, the version it declares, and each file of the packages
# the run keeps, by name, with its SHA-256. A run that keeps no packages records none.
function New-GateRecord {
    param(
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [string] $Version,
        [AllowEmptyString()] [string] $PackagesDirectory = ''
    )

    # The files are ordered by name ordinally, so a record reads the same on every machine.
    $files = [System.IO.FileInfo[]]@(if ($PackagesDirectory) { Get-ChildItem -LiteralPath $PackagesDirectory -File -Recurse })
    [Array]::Sort([string[]]@($files | ForEach-Object { $_.Name }), $files, [StringComparer]::Ordinal)
    $duplicate = $files | Group-Object -Property Name | Where-Object { $_.Count -gt 1 } | Select-Object -First 1

    if ($duplicate) {
        throw "Two packages share the file name $($duplicate.Name), which a record names a file by."
    }

    $packages = @(foreach ($file in $files) {
            [ordered]@{ name = $file.Name; sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
        })

    [ordered]@{ commit = $Commit; version = $Version; packages = $packages }
}

# The problems with a full gate's record, as its JSON reads, against the release it's read for: the commit and the
# version it names, and each file of the packages the run holds, by name and SHA-256, the files it lacks and the ones
# it doesn't name included.
function Test-GateRecord {
    param(
        [Parameter(Mandatory)] [object] $Record,
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [string] $Version,
        [AllowEmptyString()] [string] $PackagesDirectory = ''
    )

    $field = { param([string] $Name) $property = $Record.PSObject.Properties[$Name]; if ($property) { $property.Value } }
    $recordedCommit = "$(& $field 'commit')"
    $recordedVersion = "$(& $field 'version')"
    $recordedPackages = & $field 'packages'

    if ($recordedCommit -cne $Commit) {
        "the record names the commit '$recordedCommit', not $Commit"
    }

    if ($recordedVersion -cne $Version) {
        "the record names the version '$recordedVersion', not $Version"
    }

    if ($null -eq $recordedPackages -and -not $Record.PSObject.Properties['packages']) {
        'the record names no packages field'
        return
    }

    $recorded = @{}

    foreach ($package in @($recordedPackages)) {
        $recorded["$($package.name)"] = "$($package.sha256)"
    }

    $held = @((New-GateRecord -Commit $Commit -Version $Version -PackagesDirectory $PackagesDirectory)['packages'])

    foreach ($package in $held) {
        if (-not $recorded.ContainsKey($package['name'])) {
            "the run holds $($package['name']), which the record doesn't name"
        }
        elseif ($recorded[$package['name']] -cne $package['sha256']) {
            "$($package['name']) differs from the digest the record names"
        }
    }

    $recordedNames = [string[]]@($recorded.Keys)
    [Array]::Sort($recordedNames, [StringComparer]::Ordinal)

    foreach ($name in $recordedNames) {
        if (-not @($held | Where-Object { $_['name'] -ceq $name })) {
            "the run doesn't hold $name, which the record names"
        }
    }
}
# The release workflow a project's dev-workflows.json renders from the template of a Dev-Workflows release: the
# template's text, the project as ConvertFrom-ProjectFile reads it, and the release's Version and the Commit its actions
# are called at. Dev-Workflows' own release workflow calls its actions from the tag's checkout. A part of the template
# is rendered where the project needs it: packages where it publishes them, and trusted, github-packages and servers
# where it does and its configuration lists nuget.org or the npm registry, GitHub Packages, or another registry.
function Get-ReleaseWorkflowText {
    param(
        [Parameter(Mandatory)] [string] $Template,
        [Parameter(Mandatory)] [object] $Project,
        [Parameter(Mandatory)] [ValidatePattern('^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$')] [string] $Version,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Commit
    )

    $release = $Project.Release

    if (-not $release) {
        throw "$($Project.Repository)'s dev-workflows.json gives no release, the values its release workflow is rendered with."
    }

    $local = $Project.Repository -ceq 'AlonSoft-net/Dev-Workflows'

    if (-not $local -and $Commit -cnotmatch '^[0-9a-f]{40}$') {
        throw "A release workflow calls Dev-Workflows' actions at a full commit SHA, where it was given '$Commit'."
    }

    $quote = { param([string] $Text) "'$($Text.Replace("'", "''"))'" }
    $destinations = @(@($Project.Publishing.NuGet) + @($Project.Publishing.Npm))
    $packages = [bool] $release.PackagesArtifact
    $parts = @{
        'packages'        = $packages
        'trusted'         = $packages -and @($destinations | Where-Object { $_.Kind -cin 'NuGetOrg', 'NpmRegistry' }).Count -gt 0
        'github-packages' = $packages -and @($destinations | Where-Object { $_.Kind -ceq 'GitHubPackages' }).Count -gt 0
        'servers'         = $packages -and @($destinations | Where-Object { $_.Kind -cin 'NuGetServer', 'NpmServer' }).Count -gt 0
        # A template from before 1.0.0-rc.5, which a project that follows that release is held to, renders each job's
        # timeout only where the project gives one.
        'timeout'         = $release.TimeoutMinutes -gt 0
        'fill-timeout'    = $packages -and $release.TimeoutMinutes -gt 0
    }
    $runner = if (@($release.Runner).Count -eq 1) { & $quote @($release.Runner)[0] } else { "[$((@($release.Runner) | ForEach-Object { & $quote $_ }) -join ', ')]" }
    $values = @{
        'version'           = "v$Version"
        'actions'           = if ($local) { './actions' } else { 'AlonSoft-net/Dev-Workflows/actions' }
        'ref'               = if ($local) { '' } else { "@$Commit # v$Version" }
        'runner'            = $runner
        'gate-workflow'     = & $quote $release.GateWorkflow
        'version-command'   = & $quote $release.VersionCommand
        'packages-artifact' = & $quote $release.PackagesArtifact
        'name'              = & $quote $release.Name
        'environment'       = & $quote $release.Environment
        'destinations'      = & $quote (@($destinations | ForEach-Object Address) -join ' ')
        'timeout-minutes'   = "$(if ($release.TimeoutMinutes -gt 0) { $release.TimeoutMinutes } else { 120 })"
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $part = ''

    foreach ($line in $Template.Replace("`r`n", "`n").TrimEnd("`n").Split("`n")) {
        if ($line.StartsWith('##')) {
            continue
        }

        if ($line -cmatch '^#if (\S+)$') {
            if ($part -or -not $parts.ContainsKey($Matches[1])) {
                throw "The release workflow template opens a part, $($Matches[1]), that the rendering doesn't switch, or inside the part $part."
            }

            $part = $Matches[1]
            continue
        }

        if ($line -ceq '#endif') {
            $part = ''
            continue
        }

        if ($part -and -not $parts[$part]) {
            continue
        }

        foreach ($match in [regex]::Matches($line, '\{\{([a-z-]+)\}\}')) {
            if (-not $values.ContainsKey($match.Groups[1].Value)) {
                throw "The release workflow template names a value, $($match.Groups[1].Value), that the rendering doesn't give."
            }
        }

        $lines.Add([regex]::Replace($line, '\{\{([a-z-]+)\}\}', { param($match) $values[$match.Groups[1].Value] }))
    }

    ($lines -join "`n") + "`n"
}

# The problem with a project's release workflow against the one the template of Dev-Workflows' Version renders:
# nothing where they're the same once their line endings are, else the first line where they part.
function Test-ReleaseWorkflow {
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [Parameter(Mandatory)] [string] $Expected,
        [Parameter(Mandatory)] [string] $Version
    )

    $actual = $Text.Replace("`r`n", "`n").TrimEnd("`n").Split("`n")
    $wanted = $Expected.Replace("`r`n", "`n").TrimEnd("`n").Split("`n")
    $template = "Dev-Workflows v$Version's release workflow template"
    $fix = 'the install command writes the file from the template'

    for ($index = 0; $index -lt [Math]::Max($actual.Count, $wanted.Count); $index++) {
        if ($index -ge $actual.Count) {
            return "the release workflow ends at line $index, where $template goes on with ``$($wanted[$index])``; $fix"
        }

        if ($index -ge $wanted.Count) {
            return "the release workflow goes on at line $($index + 1) with ``$($actual[$index])``, past the end of $template; $fix"
        }

        if ($actual[$index] -cne $wanted[$index]) {
            return "line $($index + 1) of the release workflow reads ``$($actual[$index])``, where $template gives ``$($wanted[$index])``; $fix"
        }
    }
}

# The problem with a project's release workflow, or nothing where it's the release workflow template of a Dev-Workflows
# release rendered from the project's dev-workflows.json: the Project as ConvertFrom-ProjectFile reads that file, or
# nothing where the commit holds none, the workflow's Text, or nothing where the commit holds none, and the release's
# Template, its Version and the Commit its actions are called at.
function Test-ProjectReleaseWorkflow {
    param(
        [AllowNull()] [object] $Project,
        [AllowNull()] [object] $Text,
        [Parameter(Mandatory)] [string] $Template,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Commit
    )

    if (-not $Project) {
        return 'the commit holds no dev-workflows.json, whose release gives the values the release workflow is rendered with'
    }

    if ($null -eq $Text) {
        return "the commit holds no .github/workflows/release.yml, which the install command writes from Dev-Workflows v$Version's release workflow template"
    }

    $expected = try {
        Get-ReleaseWorkflowText -Template $Template -Project $Project -Version $Version -Commit $Commit
    }
    catch {
        return $_.Exception.Message
    }

    Test-ReleaseWorkflow -Text "$Text" -Expected $expected -Version $Version
}

Export-ModuleMember -Function Get-ReleaseWorkflowText, Test-ReleaseWorkflow, Test-ProjectReleaseWorkflow, Get-ReleaseVersion, Get-ChangelogEntry, Get-ReleaseCheckInput, Get-ChangelogVersion,
    Get-ReleaseStep, Set-ChangelogDate, Get-CandidateStep, New-GateRecord, Test-GateRecord
