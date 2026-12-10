# The changelog and a release's steps: its versions, entries and dates, and the step the release and candidate
# commands take next.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'Versions.psm1')

$months = 'January|February|March|April|May|June|July|August|September|October|November|December'

# The versions of the repository's releases: every tag that is a version, with or without a leading v.
function Get-ReleaseVersion {
    param([Parameter(Mandatory)] [string] $Repository)

    $refs = gh api "repos/$Repository/git/matching-refs/tags" --paginate --jq '.[].ref' 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "Listing $Repository's tags failed: $($refs -join "`n")"
    }

    foreach ($ref in $refs) {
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

    $lines = [System.IO.File]::ReadAllLines($Path)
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

    $lines = [System.IO.File]::ReadAllLines($Path)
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

    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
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

# What making a candidate of dev still needs, from where dev, candidate and the promotion stand: the steps left, in
# order, whether it waits on the candidate's full gate, or the reason it can't go on. Dating the changelog makes a new
# commit, so candidate moves after it and its full gate runs again before the promotion opens. A candidate that's empty
# is one the remote doesn't have yet, which the first candidate creates as it moves an existing one.
function Get-CandidateStep {
    param(
        [Parameter(Mandatory)] [string] $Dev,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Candidate,
        [Parameter(Mandatory)] [bool] $CandidateIsBehind,
        [Parameter(Mandatory)] [bool] $IsNewestEntry,
        [Parameter(Mandatory)] [bool] $IsDated,
        [Parameter(Mandatory)] [bool] $GatePassed,
        [Parameter(Mandatory)] [bool] $PullIsOpen
    )

    $state = [pscustomobject]@{ Steps = @(); WaitsForGate = $false; Problem = $null }

    if (-not $IsNewestEntry) {
        $state.Problem = "The changelog's newest entry isn't the version being released"
        return $state
    }

    if ($Candidate -cne $Dev -and -not $CandidateIsBehind) {
        $state.Problem = "candidate is at $Candidate, which isn't behind dev, so it can't fast-forward to it"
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
    elseif (-not $PullIsOpen) {
        $state.Steps = @('Open')
    }

    $state
}

Export-ModuleMember -Function Get-ReleaseVersion, Get-ChangelogEntry, Get-ReleaseCheckInput, Get-ChangelogVersion,
    Get-ReleaseStep, Set-ChangelogDate, Get-CandidateStep
