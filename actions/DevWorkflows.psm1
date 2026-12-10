# The functions the checks, the release's packages and the release command share, and the commands a session runs
# while it works.

Set-StrictMode -Version Latest

$moduleFile = $PSCommandPath

$semanticVersionPattern = '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)' +
    '(?:-((?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(?:\.(?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*))?' +
    '(?:\+[0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*)?$'
$months = 'January|February|March|April|May|June|July|August|September|October|November|December'

# Whether a version is one the version rules allow: X.Y.Z, X.Y.Z-preview.N or X.Y.Z-rc.N.
function Test-VersionRule {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Version)

    $Version -cmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-(preview|rc)\.[1-9]\d*)?$'
}

# A Semantic Versioning 2.0.0 version's parts, or nothing for text that isn't one.
function ConvertTo-SemanticVersion {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Version)

    $match = [regex]::Match($Version, $semanticVersionPattern)

    if ($match.Success) {
        [pscustomobject]@{
            Major      = [bigint]::Parse($match.Groups[1].Value)
            Minor      = [bigint]::Parse($match.Groups[2].Value)
            Patch      = [bigint]::Parse($match.Groups[3].Value)
            PreRelease = @(if ($match.Groups[4].Success) { $match.Groups[4].Value -split '\.' })
        }
    }
}

# Compares two versions by Semantic Versioning's precedence: below zero, zero or above zero.
function Compare-Version {
    param([Parameter(Mandatory)] [string] $Left, [Parameter(Mandatory)] [string] $Right)

    $first = ConvertTo-SemanticVersion -Version $Left
    $second = ConvertTo-SemanticVersion -Version $Right

    if (-not $first -or -not $second) {
        throw "Only Semantic Versioning versions compare: $Left, $Right."
    }

    foreach ($part in 'Major', 'Minor', 'Patch') {
        if ($first.$part -ne $second.$part) {
            return $(if ($first.$part -lt $second.$part) { -1 } else { 1 })
        }
    }

    # A version without pre-release identifiers is higher than any pre-release of it.
    if ($first.PreRelease.Count -eq 0 -or $second.PreRelease.Count -eq 0) {
        return [math]::Sign($second.PreRelease.Count - $first.PreRelease.Count)
    }

    $count = [math]::Min($first.PreRelease.Count, $second.PreRelease.Count)

    for ($index = 0; $index -lt $count; $index++) {
        $one = $first.PreRelease[$index]
        $other = $second.PreRelease[$index]
        $oneIsNumber = $one -match '^\d+$'
        $otherIsNumber = $other -match '^\d+$'

        $order = if ($oneIsNumber -and $otherIsNumber) {
            [bigint]::Parse($one).CompareTo([bigint]::Parse($other))
        }
        elseif ($oneIsNumber) {
            -1
        }
        elseif ($otherIsNumber) {
            1
        }
        else {
            [string]::CompareOrdinal($one, $other)
        }

        if ($order -ne 0) {
            return [math]::Sign($order)
        }
    }

    [math]::Sign($first.PreRelease.Count - $second.PreRelease.Count)
}

# A GitHub API response, or nothing for a resource GitHub doesn't hold where that's allowed. A body is sent as JSON.
function Invoke-GitHubApi {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [ValidateSet('GET', 'POST', 'PUT', 'PATCH', 'DELETE')] [string] $Method = 'GET',
        [object] $Body,
        [switch] $AllowNotFound
    )

    $arguments = @('api', $Path)

    if ($Method -ne 'GET') {
        $arguments += '-X', $Method
    }

    $output = if ($null -ne $Body) {
        $Body | ConvertTo-Json -Depth 20 -Compress | gh @arguments --input - 2>&1
    }
    else {
        gh @arguments 2>&1
    }

    $text = ($output | ForEach-Object { "$_" }) -join "`n"

    if ($LASTEXITCODE -ne 0) {
        if ($AllowNotFound -and $text -match 'HTTP 404') {
            return $null
        }

        throw "gh api $Method $Path failed: $text"
    }

    ($output | Where-Object { $_ -is [string] }) -join "`n" | ConvertFrom-Json
}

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

# The highest of a set of versions by precedence, or nothing for an empty set.
function Get-HighestVersion {
    param([AllowEmptyCollection()] [string[]] $Version = @())

    $highest = $null

    foreach ($candidate in $Version) {
        if (-not $highest -or (Compare-Version -Left $candidate -Right $highest) -gt 0) {
            $highest = $candidate
        }
    }

    $highest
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

# The latest run of the full-gate workflow that passed on a push to candidate for a commit, or nothing.
function Find-GateRun {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Workflow,
        [Parameter(Mandatory)] [string] $Commit,
        [string] $Branch = 'candidate'
    )

    # GitHub's list filtered by status lags minutes behind a run's end, so each run's own conclusion is read instead.
    $runs = Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?branch=$([uri]::EscapeDataString($Branch))&event=push&head_sha=$Commit&per_page=100"
    $runs.workflow_runs | Where-Object { $_.head_sha -ceq $Commit -and $_.status -ceq 'completed' -and $_.conclusion -ceq 'success' } |
        Sort-Object -Property id -Descending | Select-Object -First 1
}

# A run's artifact of a name, while the run still holds it.
function Get-RunArtifact {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $RunId,
        [Parameter(Mandatory)] [string] $Name
    )

    $list = Invoke-GitHubApi -Path "repos/$Repository/actions/runs/$RunId/artifacts?name=$([uri]::EscapeDataString($Name))&per_page=100"
    $list.artifacts | Where-Object { $_.name -ceq $Name -and -not $_.expired } | Select-Object -First 1
}

# Saves a run's artifact into a directory.
function Save-RunArtifact {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $RunId,
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Directory
    )

    $output = gh run download $RunId --repo $Repository --name $Name --dir $Directory 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "Downloading the artifact $Name of run $RunId failed: $($output -join "`n")"
    }
}

# The packages in a directory, each with its ecosystem, id, version and the ids it depends on, read from the package
# itself.
function Get-PackageInventory {
    param([Parameter(Mandatory)] [string] $Directory)

    foreach ($file in Get-ChildItem -LiteralPath $Directory -File -Recurse | Sort-Object -Property Name) {
        if ($file.Name -like '*.nupkg') {
            $archive = [System.IO.Compression.ZipFile]::OpenRead($file.FullName)

            try {
                $entry = $archive.Entries | Where-Object { $_.FullName -notmatch '/' -and $_.Name -like '*.nuspec' } | Select-Object -First 1
                $reader = [System.IO.StreamReader]::new($entry.Open())

                try {
                    $nuspec = [xml]$reader.ReadToEnd()
                }
                finally {
                    $reader.Dispose()
                }

                $metadata = $nuspec.package.metadata
                $dependencies = @($nuspec.SelectNodes("//*[local-name()='dependency']") | ForEach-Object { $_.GetAttribute('id') } | Sort-Object -Unique)
                [pscustomobject]@{ Ecosystem = 'NuGet'; Id = $metadata.id; Version = $metadata.version; Dependencies = $dependencies; Path = $file.FullName }
            }
            finally {
                $archive.Dispose()
            }
        }
        elseif ($file.Name -like '*.tgz') {
            $stream = [System.IO.File]::OpenRead($file.FullName)
            $gzip = [System.IO.Compression.GZipStream]::new($stream, [System.IO.Compression.CompressionMode]::Decompress)
            $tar = [System.Formats.Tar.TarReader]::new($gzip)
            $manifest = $null

            try {
                while ($entry = $tar.GetNextEntry()) {
                    if ($entry.Name -ceq 'package/package.json' -and $entry.DataStream) {
                        $manifest = [System.IO.StreamReader]::new($entry.DataStream).ReadToEnd() | ConvertFrom-Json
                        break
                    }
                }
            }
            finally {
                $tar.Dispose()
                $gzip.Dispose()
                $stream.Dispose()
            }

            if (-not $manifest) {
                throw "$($file.Name) doesn't hold package/package.json, so it isn't an npm package."
            }

            $dependencies = @(@(foreach ($field in 'dependencies', 'peerDependencies', 'optionalDependencies') {
                        if ($manifest.PSObject.Properties[$field]) {
                            $manifest.$field.PSObject.Properties.Name
                        }
                    }) | Sort-Object -Unique)
            [pscustomobject]@{ Ecosystem = 'npm'; Id = $manifest.name; Version = $manifest.version; Dependencies = $dependencies; Path = $file.FullName }
        }
    }
}

# A release's packages in the order they publish, each after the packages of the release it depends on.
function Get-PublicationOrder {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Package)

    $remaining = [System.Collections.Generic.List[object]]::new()

    foreach ($item in $Package | Sort-Object -Property Ecosystem, Id) {
        $remaining.Add($item)
    }

    while ($remaining.Count -gt 0) {
        $ready = @(foreach ($item in $remaining) {
                $waiting = $false

                foreach ($dependency in $item.Dependencies) {
                    foreach ($other in $remaining) {
                        if ($other.Ecosystem -ceq $item.Ecosystem -and $other.Id -ieq $dependency) {
                            $waiting = $true
                        }
                    }
                }

                if (-not $waiting) {
                    $item
                }
            })

        if ($ready.Count -eq 0) {
            throw "The packages depend on each other in a cycle: $(($remaining | ForEach-Object { $_.Id }) -join ', ')."
        }

        foreach ($item in $ready) {
            $item
            $null = $remaining.Remove($item)
        }
    }
}

# Whether a push's output says the feed already held the version, as a feed answers a version it holds with a conflict:
# a warning where the push skips duplicates, an error where it doesn't.
function Test-DuplicatePush {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Output)

    ($Output -join "`n") -match '(?i)\bconflict\b|already exists|cannot publish over|EPUBLISHCONFLICT'
}

# Whether an ecosystem's public registry holds a version of a package.
function Test-FeedVersion {
    param(
        [Parameter(Mandatory)] [ValidateSet('NuGet', 'npm')] [string] $Ecosystem,
        [Parameter(Mandatory)] [string] $Id,
        [Parameter(Mandatory)] [string] $Version
    )

    $uri = if ($Ecosystem -eq 'NuGet') {
        "https://api.nuget.org/v3-flatcontainer/$($Id.ToLowerInvariant())/index.json"
    }
    else {
        "https://registry.npmjs.org/$($Id -replace '/', '%2F')"
    }

    try {
        $document = Invoke-RestMethod -Uri $uri -Headers @{ Accept = 'application/vnd.npm.install-v1+json, application/json' }
    }
    catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) {
            return $false
        }

        throw
    }

    if ($Ecosystem -eq 'NuGet') {
        @($document.versions) -contains $Version.ToLowerInvariant()
    }
    else {
        @($document.versions.PSObject.Properties.Name) -ccontains $Version
    }
}

# Writes a digests file naming each file in a directory with its SHA-256, as sha256sum writes one.
function New-DigestFile {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Path)

    $files = @(Get-ChildItem -LiteralPath $Directory -File -Recurse | Where-Object { $_.FullName -ne $Path } | Sort-Object -Property Name)
    $duplicate = $files | Group-Object -Property Name | Where-Object { $_.Count -gt 1 } | Select-Object -First 1

    if ($duplicate) {
        throw "Two packages share the file name $($duplicate.Name), which a release's assets can't hold."
    }

    $lines = foreach ($file in $files) {
        '{0}  {1}' -f (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant(), $file.Name
    }

    [System.IO.File]::WriteAllText($Path, (($lines -join "`n") + "`n"))
}

# The problems with a directory's files against the digests file in it: a file it lists that's missing or differs,
# and a file it doesn't list.
function Test-DigestFile {
    param([Parameter(Mandatory)] [string] $Directory, [string] $Name = 'SHA256SUMS')

    $path = Join-Path $Directory $Name

    if (-not (Test-Path -LiteralPath $path)) {
        return "$Name is missing"
    }

    $listed = @{}

    foreach ($line in [System.IO.File]::ReadAllLines($path) | Where-Object { $_ }) {
        $match = [regex]::Match($line, '^([0-9a-f]{64})  (.+)$')

        if (-not $match.Success) {
            "$Name has a line that isn't a digest and a file name: $line"
            continue
        }

        $listed[$match.Groups[2].Value] = $match.Groups[1].Value
    }

    foreach ($file in $listed.Keys | Sort-Object) {
        $filePath = Join-Path $Directory $file

        if (-not (Test-Path -LiteralPath $filePath)) {
            "$file is missing"
        }
        elseif ((Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $listed[$file]) {
            "$file doesn't match its digest"
        }
    }

    foreach ($file in Get-ChildItem -LiteralPath $Directory -File | Where-Object { $_.Name -cne $Name }) {
        if (-not $listed.ContainsKey($file.Name)) {
            "$($file.Name) isn't in $Name"
        }
    }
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

# The parts of a workflow a change can reach, read from one part a line as name: pattern pattern, each pattern a path
# as -clike takes it, where * crosses folders. A blank line, or one starting #, is skipped.
function Read-ReachPart {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $parts = [ordered]@{}
    $number = 0

    foreach ($line in $Text -split '\r?\n') {
        $number++
        $trimmed = $line.Trim()

        if (-not $trimmed -or $trimmed.StartsWith('#')) {
            continue
        }

        if ($trimmed -notmatch '^(?<name>[A-Za-z][\w-]*)\s*:\s*(?<patterns>\S.*)$') {
            throw "Line $number of the parts isn't a name and its patterns, as tests: src/* tests/*."
        }

        if ($parts.Contains($Matches['name'])) {
            throw "Line $number names the part $($Matches['name']) a second time."
        }

        $parts[$Matches['name']] = @($Matches['patterns'] -split '\s+')
    }

    if ($parts.Count -eq 0) {
        throw 'The parts name no part.'
    }

    $parts
}

# Whether a branch matches a pattern as GitHub's branch filters read one: * stands for any characters but /, ** for
# any characters, / among them, and every other character for itself.
function Test-BranchPattern {
    param([Parameter(Mandatory)] [string] $Branch, [Parameter(Mandatory)] [string] $Pattern)

    $expression = [regex]::Escape($Pattern) -replace '\\\*\\\*', '.*' -replace '\\\*', '[^/]*'
    $Branch -cmatch "^$expression$"
}

# The commit a change is counted from: the newest commit a workflow's run passed on that the commit being checked holds.
# A run checked the commit -CheckedCommit gives for it, its own head commit unless the run named another, as a
# scheduled run checking a branch other than the default does, or the commit a run that skipped its own recorded as
# passed. A run it gives no commit for is passed over. A pull request's run checked a merge of the pull request rather
# than the commit it names, so it's passed over too. Nothing where the repository holds no such commit.
function Find-ReachBase {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Runs,
        [scriptblock] $CheckedCommit = { param($Run) $Run.head_sha }
    )

    $passed = $Runs | Where-Object { $_.conclusion -eq 'success' -and $_.event -ne 'pull_request' } |
        Sort-Object -Property { [datetimeoffset] $_.created_at } -Descending

    foreach ($run in $passed) {
        $checked = & $CheckedCommit $run

        if (-not $checked) {
            continue
        }

        $null = & git -C $Path merge-base --is-ancestor $checked $Commit 2>&1

        if ($LASTEXITCODE -eq 0) {
            return $checked
        }
    }
}

# Why a scheduled run skips a commit earlier scheduled runs checked without passing on it, or nothing where it checks
# the commit. The workflow's completed scheduled runs are read newest first, back to the first that checked another
# commit or passed on this one. A run that failed on the commit settles it, and so does one that skipped it. A run that
# ended without a verdict, cancelled or failed in the infrastructure as -InfrastructureFailure tells, gives the commit one
# retry, so a second such run settles it too. -Record gives the commit a run checked, and whether it skipped it.
function Find-EarlierCheck {
    param(
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Runs,
        [scriptblock] $Record = { param($Run) [pscustomobject]@{ Commit = $Run.head_sha; Skipped = $false } },
        [scriptblock] $InfrastructureFailure = { param($Run) $false }
    )

    $scheduled = $Runs | Where-Object { $_.event -ceq 'schedule' -and $_.conclusion } |
        Sort-Object -Property { [datetimeoffset] $_.created_at } -Descending
    $withoutVerdict = [System.Collections.Generic.List[string]]::new()

    foreach ($run in $scheduled) {
        $checked = & $Record $run

        if (-not $checked -or $checked.Commit -cne $Commit) {
            return
        }

        if ($checked.Skipped) {
            return "run $($run.id) skipped it"
        }

        if ($run.conclusion -ceq 'success') {
            return
        }

        if ($run.conclusion -ceq 'failure' -and -not (& $InfrastructureFailure $run)) {
            return "run $($run.id) failed on it"
        }

        $withoutVerdict.Add("$($run.id)")

        if ($withoutVerdict.Count -ge 2) {
            return "runs $($withoutVerdict[1]) and $($withoutVerdict[0]) ended without a verdict on it, the second as its retry"
        }
    }
}

# Whether a run failed in the infrastructure: a job of it failed without a step of its own failing, as where its runner
# was lost, or where GitHub's Set up job failed before its first step.
function Test-InfrastructureFailure {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Jobs)

    @($Jobs | Where-Object {
            $_.conclusion -ceq 'failure' -and
            @($_.steps | Where-Object { $_.conclusion -ceq 'failure' -and $_.name -cne 'Set up job' }).Count -eq 0
        }).Count -gt 0
}

# The files a change between two commits adds, changes or removes, a renamed file under both its names.
function Get-ChangedFile {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Base, [Parameter(Mandatory)] [string] $Commit)

    $output = & git -C $Path diff --name-only --no-renames $Base $Commit 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "Listing the files changed since $Base failed: $($output -join "`n")"
    }

    $output | ForEach-Object { "$_" } | Where-Object { $_ }
}

# Whether a change reaches each part: whether a file it changed matches one of the part's patterns.
function Get-ReachedPart {
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Parts, [AllowEmptyCollection()] [string[]] $File = @())

    $reached = [ordered]@{}

    foreach ($name in $Parts.Keys) {
        $reached[$name] = @($File | Where-Object { $changed = $_; @($Parts[$name] | Where-Object { $changed -clike $_ }).Count -gt 0 }).Count -gt 0
    }

    $reached
}

# The rulesets Dev-Workflows defines, read from rulesets/, with the project's own names for its gate's and its
# promotion's status checks in place of {gate} and {promotion}. A repository under a user, where an organization's
# admins can't be named, is bypassed by its own admins instead. Where the project takes SDK patches through the SDK
# taker, the taker's App, by its ID, also bypasses each ruleset that asks dev for a pull request.
function Get-RulesetDefinition {
    param(
        [Parameter(Mandatory)] [string] $GateCheck,
        [Parameter(Mandatory)] [string] $PromotionCheck,
        [ValidateSet('Organization', 'User')] [string] $OwnerType = 'Organization',
        [ValidateRange(0, [long]::MaxValue)] [long] $TakerApp = 0,
        [string] $Directory = (Join-Path (Split-Path -Parent (Split-Path -Parent $moduleFile)) 'rulesets')
    )

    $checks = @{ '{gate}' = $GateCheck; '{promotion}' = $PromotionCheck }

    foreach ($file in Get-ChildItem -LiteralPath $Directory -Filter '*.json' -File | Sort-Object -Property Name) {
        $definition = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable

        foreach ($rule in @($definition['rules'])) {
            if ($rule.Contains('parameters') -and $rule['parameters'].Contains('required_status_checks')) {
                foreach ($check in @($rule['parameters']['required_status_checks'])) {
                    if (-not $checks.ContainsKey($check['context'])) {
                        throw "$($file.Name) requires the check $($check['context']), which isn't {gate} or {promotion}."
                    }

                    $check['context'] = $checks[$check['context']]
                }
            }
        }

        if ($OwnerType -eq 'User') {
            foreach ($actor in @($definition['bypass_actors'])) {
                if ($actor['actor_type'] -ceq 'OrganizationAdmin') {
                    $actor['actor_type'] = 'RepositoryRole'
                    $actor['actor_id'] = 5
                }
            }
        }

        $asksForPullRequest = @($definition['rules'] | Where-Object { $_['type'] -ceq 'pull_request' }).Count -gt 0

        if ($TakerApp -gt 0 -and $asksForPullRequest -and @($definition['conditions']['ref_name']['include']) -ccontains 'refs/heads/dev') {
            $definition['bypass_actors'] = @($definition['bypass_actors']) + [ordered]@{ actor_id = $TakerApp; actor_type = 'Integration'; bypass_mode = 'always' }
        }

        $definition
    }
}

# Whether a ruleset as GitHub holds it asks dev for a pull request: it's an active branch ruleset with a pull_request
# rule, and its refs take in refs/heads/dev, ~ALL taking in every branch and ~DEFAULT_BRANCH the repository's default.
function Test-PullRequestToDev {
    param([Parameter(Mandatory)] [object] $Ruleset, [string] $DefaultBranch = '')

    $held = $Ruleset | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable

    if ("$($held['target'])" -cne 'branch' -or "$($held['enforcement'])" -cne 'active' -or
        @($held['rules'] | Where-Object { $_ -and $_['type'] -ceq 'pull_request' }).Count -eq 0) {
        return $false
    }

    $refs = if ($held['conditions'] -and $held['conditions']['ref_name']) { $held['conditions']['ref_name'] } else { @{} }
    $takesIn = {
        param($Ref)
        $Ref -ceq '~ALL' -or ($Ref -ceq '~DEFAULT_BRANCH' -and $DefaultBranch -ceq 'dev') -or
        ($Ref -notlike '~*' -and (Test-BranchPattern -Branch 'refs/heads/dev' -Pattern $Ref))
    }

    @($refs['include'] | Where-Object { $_ -and (& $takesIn $_) }).Count -gt 0 -and
    @($refs['exclude'] | Where-Object { $_ -and (& $takesIn $_) }).Count -eq 0
}

# A ruleset's refs, rules and bypass in a line, as a report names them.
function Format-RulesetSummary {
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Ruleset)

    $rules = foreach ($rule in @($Ruleset['rules'])) {
        $checks = if ($rule.Contains('parameters') -and $rule['parameters'].Contains('required_status_checks')) {
            ' ' + ((@($rule['parameters']['required_status_checks']) | ForEach-Object { $_['context'] }) -join ', ')
        }

        "$($rule['type'])$checks"
    }

    $bypass = @($Ruleset['bypass_actors'] | ForEach-Object { $_['actor_type'] + $(if ($null -ne $_['actor_id'] -and $_['actor_type'] -cne 'OrganizationAdmin') { " $($_['actor_id'])" }) })
    "$($Ruleset['target']) $($Ruleset['conditions']['ref_name']['include'] -join ', '): $($rules -join '; '); bypassed by $(if ($bypass) { $bypass -join ', ' } else { 'nobody' })"
}

# The differences between a ruleset as GitHub holds it and its definition, one line each: its target, enforcement,
# refs, rules and bypass. ~DEFAULT_BRANCH is read as the repository's default branch, so a ruleset naming it holds
# only where that's the branch the definition names. A rule's parameters are compared as far as the definition states
# them, so a parameter GitHub adds later isn't a difference, and an organization's admins match whatever id GitHub
# gives them.
function Compare-Ruleset {
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Definition,
        [Parameter(Mandatory)] [object] $Actual,
        [string] $DefaultBranch = ''
    )

    $held = $Actual | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
    $show = { param($Value) if ($Value -is [string]) { $Value } else { ConvertTo-Json -InputObject $Value -Depth 10 -Compress } }

    foreach ($field in 'target', 'enforcement') {
        if ("$($held[$field])" -cne "$($Definition[$field])") {
            "its $field is $($held[$field]) rather than $($Definition[$field])"
        }
    }

    $resolve = { param($Ref) if ($Ref -ceq '~DEFAULT_BRANCH' -and $DefaultBranch) { "refs/heads/$DefaultBranch" } else { $Ref } }
    $name = { param($Ref) if ($Ref -ceq '~DEFAULT_BRANCH' -and $DefaultBranch) { "~DEFAULT_BRANCH (refs/heads/$DefaultBranch here)" } else { $Ref } }

    foreach ($side in 'include', 'exclude') {
        $wanted = @($Definition['conditions']['ref_name'][$side])
        $heldRefs = @(if ($held['conditions'] -and $held['conditions']['ref_name']) { $held['conditions']['ref_name'][$side] })
        $want = @($wanted | ForEach-Object { & $resolve $_ } | Sort-Object -Unique)
        $have = @($heldRefs | ForEach-Object { & $resolve $_ } | Sort-Object -Unique)

        if (($have -join ',') -cne ($want -join ',')) {
            $haveText = @($heldRefs | ForEach-Object { & $name $_ }) -join ', '
            "it $(if ($side -eq 'include') { 'applies to' } else { 'leaves out' }) $(if ($haveText) { $haveText } else { 'nothing' }) rather than $(if ($want) { $want -join ', ' } else { 'nothing' })"
        }
    }

    $heldRules = @{}

    foreach ($rule in @($held['rules'])) {
        $heldRules[$rule['type']] = $rule
    }

    foreach ($rule in @($Definition['rules'])) {
        $type = $rule['type']

        if (-not $heldRules.ContainsKey($type)) {
            "it lacks the rule $type"
            continue
        }

        if (-not $rule.Contains('parameters')) {
            continue
        }

        $parameters = $heldRules[$type]['parameters']

        foreach ($name in $rule['parameters'].Keys) {
            # Assigned directly, so a list of one stays a list.
            $want = $rule['parameters'][$name]
            $have = $null

            if ($parameters -and $parameters.Contains($name)) {
                $have = $parameters[$name]
            }

            # A list compares as a set, and a list of status checks by their names.
            $wantText, $haveText = foreach ($value in $want, $have) {
                if ($value -is [System.Collections.IList]) {
                    (@($value | ForEach-Object { if ($_ -is [System.Collections.IDictionary]) { $_['context'] } else { "$_" } }) | Sort-Object) -join ', '
                }
                else {
                    & $show $value
                }
            }

            if ($haveText -cne $wantText) {
                "its rule ${type}'s $name is $(if ($null -eq $have) { 'unset' } else { $haveText }) rather than $wantText"
            }
        }
    }

    $definedTypes = @($Definition['rules'] | ForEach-Object { $_['type'] })

    foreach ($type in $heldRules.Keys | Sort-Object) {
        if ($definedTypes -cnotcontains $type) {
            "it holds the rule $type, which the definition doesn't"
        }
    }

    $actorOf = { param($Actor) "$($Actor['actor_type']):$(if ($Actor['actor_type'] -ceq 'OrganizationAdmin') { '' } else { $Actor['actor_id'] }):$($Actor['bypass_mode'])" }
    $wantActors = @($Definition['bypass_actors'] | ForEach-Object { & $actorOf $_ } | Sort-Object)
    $haveActors = @($held['bypass_actors'] | Where-Object { $_ } | ForEach-Object { & $actorOf $_ } | Sort-Object)

    if (($haveActors -join ',') -cne ($wantActors -join ',')) {
        "it's bypassed by $(if ($haveActors) { $haveActors -join ', ' } else { 'nobody' }) rather than $(if ($wantActors) { $wantActors -join ', ' } else { 'nobody' })"
    }
}
# The lines of a Markdown document outside its fenced code blocks, which hold neither headings nor links.
function Get-ProseLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $fenced = $false

    foreach ($text in $Line) {
        if ($text -match '^\s*(```|~~~)') {
            $fenced = -not $fenced
        }
        elseif (-not $fenced) {
            $text
        }
    }
}

# The anchors GitHub gives a Markdown document, from its lines: each heading's slug, numbered from the second time it
# repeats, and each explicit id.
function Get-MarkdownAnchor {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $anchors = [System.Collections.Generic.HashSet[string]]::new()
    $repeats = @{}

    foreach ($prose in Get-ProseLine -Line $Line) {
        if ($prose -match '^#{1,6}\s+(.+?)\s*#*\s*$') {
            $heading = $Matches[1] -replace '\[([^\]]*)\]\([^)]*\)', '$1'
            $slug = ($heading.ToLowerInvariant() -replace '[^\p{L}\p{Mn}\p{Nd}\p{Pc} -]', '') -replace ' ', '-'
            $count = if ($repeats.ContainsKey($slug)) { $repeats[$slug] } else { 0 }
            $repeats[$slug] = $count + 1
            $null = $anchors.Add($(if ($count -eq 0) { $slug } else { "$slug-$count" }))
        }

        foreach ($match in [regex]::Matches($prose, '<a\s+(?:id|name)="([^"]+)"')) {
            $null = $anchors.Add($match.Groups[1].Value)
        }
    }

    , $anchors
}

function Test-DocumentLink {
    <#
    .SYNOPSIS
    Checks that every Markdown document's links and anchors resolve: the documents found, the links they give, and
    each problem.

    .DESCRIPTION
    Reads each Markdown document under the root, past the folders excluded, in folders whose names start with a dot
    too, outside its fenced code blocks and its inline code, and checks each link it gives:

    - A relative link names a file or a folder that exists, and an anchor in it names a heading or an id its
      document holds, as GitHub gives them.
    - A link into the repository, as https://github.com/<repository>/blob/<ref>/<path> or /tree/<ref>/<path>, at the
      release given or at a branch -Branch names, is checked as a relative link is, since the documents reach that
      branch with the commit checked. One at any other ref, a tag or a commit, is checked as the repository's history
      holds it: the history holds the ref, the ref holds the path, and the path's document the anchor.
    - A document in a pinned folder, one read where it's installed rather than in the repository, links into the
      repository at the release alone.
    - Any other address is left alone.

    .PARAMETER Root
    The repository's root.

    .PARAMETER Repository
    The repository, as owner/name, whose links are checked.

    .PARAMETER Release
    The tag a link into the repository is checked at as a relative link is, such as v1.0.0-preview.1, and the one a
    pinned document links at; empty names none.

    .PARAMETER Branch
    The branches a link into the repository is checked at as a relative link is: main by default.

    .PARAMETER PinnedPath
    The folders, relative to the root, whose documents link into the repository at the release alone.

    .PARAMETER Exclude
    The folders whose documents aren't checked, at any depth.

    .EXAMPLE
    (Test-DocumentLink -Root . -Repository <owner>/<repository> -Release v1.0.0-preview.1 -PinnedPath instructions).Problems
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

    $rootPath = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Root))
    $problems = [System.Collections.Generic.List[string]]::new()
    $anchorCache = @{}
    $commitCache = @{}
    $linkCount = 0
    $pinned = @($PinnedPath | ForEach-Object { $_.Replace('\', '/').TrimEnd('/') + '/' })
    $ownPattern = if ($Repository) { '^https://github\.com/' + [regex]::Escape($Repository) + '/(?:blob|tree)/(?<ref>[^/#]+)/?(?<path>[^#]*)(?:#(?<fragment>.*))?$' }

    # Each folder is listed with -Force, since PowerShell hides a name starting with a dot on Linux without it, and an
    # excluded folder is never entered.
    $folders = [System.Collections.Generic.Stack[string]]::new()
    $folders.Push($rootPath)
    $found = while ($folders.Count -gt 0) {
        foreach ($entry in Get-ChildItem -LiteralPath $folders.Pop() -Force) {
            if ($entry.PSIsContainer) {
                if ($Exclude -notcontains $entry.Name -and -not $entry.LinkType) {
                    $folders.Push($entry.FullName)
                }
            }
            elseif ($entry.Extension -eq '.md') {
                $entry
            }
        }
    }

    $documents = @($found | Sort-Object -Property FullName)

    foreach ($document in $documents) {
        $name = [System.IO.Path]::GetRelativePath($rootPath, $document.FullName).Replace('\', '/')
        $isPinned = @($pinned | Where-Object { $name.StartsWith($_) }).Count -gt 0

        foreach ($line in Get-ProseLine -Line ([System.IO.File]::ReadAllLines($document.FullName))) {
            # A link written inside inline code is text, as an example address is.
            $prose = $line -replace '`[^`]*`', ''

            foreach ($match in [regex]::Matches($prose, '\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)')) {
                $target = $match.Groups[1].Value
                $linkCount++
                $own = if ($ownPattern) { [regex]::Match($target, $ownPattern, 'IgnoreCase') }

                if ($own -and $own.Success) {
                    $ref = $own.Groups['ref'].Value
                    $path = $own.Groups['path'].Value
                    $fragment = $own.Groups['fragment'].Value

                    if ($isPinned -and (-not $Release -or $ref -cne $Release)) {
                        $problems.Add("$name links to $target, and a pinned document links into $Repository at its release, $Release, alone")
                        continue
                    }

                    if (-not ($Release -and $ref -ceq $Release) -and $Branch -cnotcontains $ref) {
                        $problem = Test-HistoryLink -Root $rootPath -Ref $ref -Path $path -Fragment $fragment -CommitCache $commitCache -AnchorCache $anchorCache

                        if ($problem) {
                            $problems.Add("$name links to $target, and $problem")
                        }

                        continue
                    }

                    $resolved = [System.IO.Path]::GetFullPath((Join-Path $rootPath ([uri]::UnescapeDataString($path))))
                }
                elseif ($target -match '^[a-z][a-z0-9+.-]*:') {
                    continue
                }
                else {
                    $path, $fragment = $target -split '#', 2
                    $resolved = if ($path) {
                        [System.IO.Path]::GetFullPath((Join-Path $document.DirectoryName ([uri]::UnescapeDataString($path))))
                    }
                    else {
                        $document.FullName
                    }
                }

                if (-not (Test-Path -LiteralPath $resolved)) {
                    $problems.Add("$name links to $target, and $path doesn't exist")
                }
                elseif ($fragment -and $resolved.EndsWith('.md')) {
                    if (-not $anchorCache.ContainsKey($resolved)) {
                        $anchorCache[$resolved] = Get-MarkdownAnchor -Line ([System.IO.File]::ReadAllLines($resolved))
                    }

                    if (-not $anchorCache[$resolved].Contains($fragment)) {
                        $problems.Add("$name links to $target, and its document doesn't have a heading or id #$fragment")
                    }
                }
            }
        }
    }

    [pscustomobject]@{ Documents = $documents.Count; Links = $linkCount; Problems = @($problems) }
}

# What's wrong with a link into the repository at a ref its history is read at, a tag or a commit, or nothing where
# the history holds the ref, the ref the path, and the path's document the anchor. The commit each ref names, and the
# anchors of each document read, are kept in the caches given.
function Test-HistoryLink {
    param(
        [Parameter(Mandatory)] [string] $Root,
        [Parameter(Mandatory)] [string] $Ref,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Path,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Fragment,
        [Parameter(Mandatory)] [hashtable] $CommitCache,
        [Parameter(Mandatory)] [hashtable] $AnchorCache
    )

    if (-not $CommitCache.ContainsKey($Ref)) {
        # A ref that starts with a dash would be read as an option, and names no commit.
        $commit = if (-not $Ref.StartsWith('-')) { & git -C $Root rev-parse --verify --quiet "$Ref^{commit}" 2>$null }
        $CommitCache[$Ref] = if ($LASTEXITCODE -eq 0 -and $commit) { "$commit".Trim() } else { '' }
    }

    if (-not $CommitCache[$Ref]) {
        return "the repository's history doesn't hold $Ref"
    }

    $object = "$($CommitCache[$Ref]):$([uri]::UnescapeDataString($Path).TrimEnd('/'))"
    $type = & git -C $Root cat-file -t $object 2>$null

    if ($LASTEXITCODE -ne 0) {
        return "$Path doesn't exist at $Ref"
    }

    if ($Fragment -and $type -ceq 'blob' -and $Path.EndsWith('.md')) {
        if (-not $AnchorCache.ContainsKey($object)) {
            # Read as UTF-8, as every document is written, whatever the console's encoding.
            $encoding = [Console]::OutputEncoding
            [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

            try {
                $AnchorCache[$object] = Get-MarkdownAnchor -Line @(& git -C $Root cat-file blob $object)
            }
            finally {
                [Console]::OutputEncoding = $encoding
            }
        }

        if (-not $AnchorCache[$object].Contains($Fragment)) {
            return "its document at $Ref doesn't have a heading or id #$Fragment"
        }
    }
}

# The version of a daily build of the release in development: its version without a pre-release identifier, followed
# by -daily., the build's UTC date and the run's number, as 1.3.0-daily.20261205.17. Numeric identifiers compare as
# numbers, so a later run of the same day sorts above an earlier one, and the build sorts below every pre-release and
# release of that version, in Semantic Versioning, npm and NuGet alike, since daily precedes preview and rc.
function Get-DailyVersion {
    param(
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [datetimeoffset] $Date,
        [Parameter(Mandatory)] [ValidateRange(1, [int]::MaxValue)] [int] $Number
    )

    if (-not (Test-VersionRule -Version $Version)) {
        throw "$Version isn't a version by the version rules, so a daily build can't follow it."
    }

    "$($Version -replace '-.*$', '')-daily.$($Date.UtcDateTime.ToString('yyyyMMdd', [cultureinfo]::InvariantCulture)).$Number"
}

# The problems with a daily build's packages: each that doesn't carry the daily version, which a daily build never
# publishes.
function Test-DailyPackage {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Version)

    $packages = @(Get-PackageInventory -Directory $Directory)

    if ($packages.Count -eq 0) {
        "$Directory holds no package"
    }

    foreach ($package in $packages) {
        if ($package.Version -cne $Version) {
            "$($package.Id) is $($package.Version), not the daily version $Version"
        }
    }
}

# Why a version can't be a patch of its long-term line, release/X.Y, given the versions released: it's a stable
# patch, X.Y.Z with Z above zero, higher than every release of its line. Nothing where it can be.
function Test-LineVersion {
    param([Parameter(Mandatory)] [string] $Version, [AllowEmptyCollection()] [string[]] $Released = @())

    if ($Version -notmatch '^(?<line>(0|[1-9]\d*)\.(0|[1-9]\d*))\.(?<patch>[1-9]\d*)$') {
        return "$Version isn't a patch of a long-term line, which is X.Y.Z with Z above zero and no pre-release"
    }

    $line = $Matches['line']
    $newest = Get-HighestVersion -Version @($Released | Where-Object { $_ -match "^$([regex]::Escape($line))\.\d+$" })

    if (-not $newest) {
        "No release of $line has been made, so $Version has no line to follow"
    }
    elseif ((Compare-Version -Left $Version -Right $newest) -le 0) {
        "$Version doesn't follow $newest, the newest release of $line"
    }
}

# One check's result: whether it holds, and what it found.
function New-CheckResult {
    param([Parameter(Mandatory)] [string] $Check, [Parameter(Mandatory)] [bool] $Holds, [Parameter(Mandatory)] [string] $Detail)

    [pscustomobject]@{ Check = $Check; Holds = $Holds; Detail = $Detail }
}

# Writes a check's results to the log and the job's summary, and returns how many failed.
function Write-CheckResult {
    param([Parameter(Mandatory)] [string] $Title, [Parameter(Mandatory)] [object[]] $Result)

    Write-Host $Title

    foreach ($item in $Result) {
        Write-Host ('  {0}  {1,-10} {2}' -f $(if ($item.Holds) { 'holds' } else { 'FAILS' }), $item.Check, $item.Detail)
    }

    if ($env:GITHUB_STEP_SUMMARY) {
        $rows = foreach ($item in $Result) {
            '| {0} | {1} | {2} |' -f $item.Check, $(if ($item.Holds) { 'Holds' } else { '**Fails**' }), ($item.Detail -replace '\|', '\|')
        }

        $summary = @("### $Title", '', '| Check | Result | What it found |', '| --- | --- | --- |') + $rows + ''
        Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $summary
    }

    @($Result | Where-Object { -not $_.Holds }).Count
}

# Text quoted as a PowerShell string literal.
function ConvertTo-QuotedLiteral {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    "'" + ($Text -replace "'", "''") + "'"
}

function Start-VisibleRun {
    <#
    .SYNOPSIS
    Runs a long command in a window of its own, titled with what it is, so its progress shows as it happens.

    .DESCRIPTION
    Opens a PowerShell window that runs the command in the working directory, shows its output live and keeps a copy
    of it in the log. When the command ends, the window adds a closing line to the log, writes the command's exit code
    to the log's path with .exit added, and closes. The caller waits for the exit file rather than for the window.

    The command's exit code is the one it exits with; otherwise $LASTEXITCODE as the command left it, the code of the
    last native command or script it ran, where that isn't 0; otherwise 1 where its last statement failed or a
    terminating error stopped it, and 0 where it succeeded.

    The command runs in a PowerShell of its own with this module imported, so it can hold one of the machine's run
    slots through Invoke-HeavyRun. Starting a run removes the log and the exit file an earlier run left. On a platform
    without console windows, and with -Hidden, the run goes on in the background, its output in the log alone.

    .PARAMETER Title
    What the run is, shown as the window's title and in the log's closing line.

    .PARAMETER Command
    The PowerShell command to run.

    .PARAMETER Log
    The file the run's output is kept in.

    .PARAMETER WorkingDirectory
    The directory the command runs in.

    .PARAMETER Hidden
    Runs the command without a window.

    .EXAMPLE
    Start-VisibleRun -Title 'Gate on 4d36708e' -Command 'Invoke-HeavyRun { ./build.ps1 }' -Log .sandbox/logs/gate.log
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string] $Title,
        [Parameter(Mandatory)] [string] $Command,
        [Parameter(Mandatory)] [string] $Log,
        [string] $WorkingDirectory = (Get-Location).Path,
        [switch] $Hidden
    )

    $logPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Log)
    $exitPath = "$logPath.exit"
    $directory = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($WorkingDirectory)

    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        throw "The working directory $directory doesn't exist."
    }

    if (-not $PSCmdlet.ShouldProcess($directory, "Run '$Command' in a window titled '$Title', its output kept in $logPath")) {
        return
    }

    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $logPath)
    Remove-Item -LiteralPath $logPath, $exitPath -Force -ErrorAction SilentlyContinue

    # The command runs in a PowerShell of its own, so an exit or a terminating error in it ends that PowerShell alone
    # and gives the run its exit code. Otherwise that PowerShell exits with the command's $LASTEXITCODE, or with 1 where
    # its last statement failed.
    $pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
    $inner = @"
Import-Module $(ConvertTo-QuotedLiteral $moduleFile)
`$global:LASTEXITCODE = 0
$Command
`$commandSucceeded = `$?
exit `$(if (`$global:LASTEXITCODE) { `$global:LASTEXITCODE } elseif (`$commandSucceeded) { 0 } else { 1 })
"@
    $innerEncoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($inner))
    $logLiteral = ConvertTo-QuotedLiteral $logPath
    $titleLiteral = ConvertTo-QuotedLiteral $Title
    $exitPartLiteral = ConvertTo-QuotedLiteral "$exitPath.part"

    $script = @"
try { `$Host.UI.RawUI.WindowTitle = $titleLiteral } catch { }
Set-Location -LiteralPath $(ConvertTo-QuotedLiteral $directory)
`$started = [datetime]::UtcNow
`$global:LASTEXITCODE = 0

try {
    & $(ConvertTo-QuotedLiteral $pwsh) -NoProfile -NonInteractive -OutputFormat Text -EncodedCommand $innerEncoded *>&1 | Tee-Object -FilePath $logLiteral
    `$code = `$LASTEXITCODE
}
catch {
    `$_ | Out-String | Tee-Object -FilePath $logLiteral -Append
    `$code = 1
}

`$outcome = if (`$code -eq 0) { 'passed' } else { "failed (`$code)" }
'== {0}: {1} after {2:hh\:mm\:ss}' -f $titleLiteral, `$outcome, ([datetime]::UtcNow - `$started) | Tee-Object -FilePath $logLiteral -Append
[System.IO.File]::WriteAllText($exitPartLiteral, "`$code")
Move-Item -LiteralPath $exitPartLiteral -Destination $(ConvertTo-QuotedLiteral $exitPath) -Force
"@

    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($script))
    $arguments = '-NoProfile', '-EncodedCommand', $encoded

    $process = if ($IsWindows) {
        Start-Process -FilePath $pwsh -ArgumentList $arguments -WindowStyle $(if ($Hidden) { 'Hidden' } else { 'Normal' }) -PassThru
    }
    else {
        Start-Process -FilePath $pwsh -ArgumentList $arguments -RedirectStandardOutput '/dev/null' -PassThru
    }

    [pscustomobject]@{ Log = $logPath; ExitPath = $exitPath; ProcessId = $process.Id }
}

# Takes the first free run slot: its number, the lock held open on it and the file naming its holder, or nothing while
# every slot is held.
function Enter-RunSlot {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [int] $Count)

    for ($number = 1; $number -le $Count; $number++) {
        $lockPath = Join-Path $Directory "slot-$number.lock"

        try {
            $lock = [System.IO.FileStream]::new($lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        }
        catch [System.IO.IOException] {
            continue
        }

        $holderPath = Join-Path $Directory "slot-$number.json"
        $holder = [ordered]@{ ProcessId = $PID; Directory = (Get-Location).Path; Started = [datetime]::UtcNow.ToString('o') }
        [System.IO.File]::WriteAllText($holderPath, ($holder | ConvertTo-Json -Compress))

        return [pscustomobject]@{ Number = $number; Lock = $lock; HolderPath = $holderPath }
    }
}

# Frees a run slot taken with Enter-RunSlot.
function Exit-RunSlot {
    param([Parameter(Mandatory)] [object] $Slot)

    Remove-Item -LiteralPath $Slot.HolderPath -Force -ErrorAction SilentlyContinue
    $Slot.Lock.Dispose()
}

function Get-RunSlot {
    <#
    .SYNOPSIS
    Lists the machine's run slots: whether each is held, and by which process, from which directory, since when.

    .PARAMETER Count
    The machine's number of run slots.

    .PARAMETER Directory
    The folder the machine's run slots are in.

    .EXAMPLE
    Get-RunSlot
    #>
    [CmdletBinding()]
    param(
        [ValidateRange(1, 64)] [int] $Count = 2,
        [string] $Directory = (Join-Path $HOME '.dev-workflows' 'slots')
    )

    for ($number = 1; $number -le $Count; $number++) {
        $lockPath = Join-Path $Directory "slot-$number.lock"
        $isHeld = $false

        if (Test-Path -LiteralPath $lockPath) {
            try {
                [System.IO.FileStream]::new($lockPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None).Dispose()
            }
            catch [System.IO.IOException] {
                $isHeld = $true
            }
        }

        # A slot's holder file is read only while its lock is held, since a holder that ended without freeing it
        # leaves the file behind.
        $holder = $null

        if ($isHeld) {
            try {
                $holder = [System.IO.File]::ReadAllText((Join-Path $Directory "slot-$number.json")) | ConvertFrom-Json
            }
            catch {
                $holder = $null
            }
        }

        [pscustomobject]@{
            Slot      = $number
            Held      = $isHeld
            ProcessId = if ($holder) { $holder.ProcessId } else { $null }
            Directory = if ($holder) { $holder.Directory } else { $null }
            Started   = if ($holder) { $holder.Started } else { $null }
        }
    }
}

function Invoke-HeavyRun {
    <#
    .SYNOPSIS
    Runs a heavy run once one of the machine's run slots is free, holding the slot until the run ends.

    .DESCRIPTION
    A heavy run is one that loads the machine: a gate, a whole test project, a browser suite, or anything that starts
    database servers, browsers or an emulator. Every project on the machine takes its slots in one folder, so no more
    heavy runs go at once than the machine has slots. A slot is a lock file the run holds open, which the system frees
    however the run ends. While every slot is held, the run waits, and says once what holds them.

    The run's output is the command's, and $LASTEXITCODE is left as the command left it.

    .PARAMETER Command
    The run.

    .PARAMETER Count
    The machine's number of run slots.

    .PARAMETER Directory
    The folder the machine's run slots are in.

    .EXAMPLE
    Invoke-HeavyRun { ./build.ps1 }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [scriptblock] $Command,
        [ValidateRange(1, 64)] [int] $Count = 2,
        [string] $Directory = (Join-Path $HOME '.dev-workflows' 'slots')
    )

    $null = New-Item -ItemType Directory -Force -Path $Directory
    $slot = Enter-RunSlot -Directory $Directory -Count $Count

    if (-not $slot) {
        $holders = foreach ($held in Get-RunSlot -Count $Count -Directory $Directory | Where-Object Held) {
            if ($held.ProcessId) { "slot $($held.Slot) by process $($held.ProcessId) in $($held.Directory)" } else { "slot $($held.Slot)" }
        }

        Write-Host "Every run slot is held, so this run waits for one: $($holders -join '; ')."
    }

    while (-not $slot) {
        Start-Sleep -Seconds 1
        $slot = Enter-RunSlot -Directory $Directory -Count $Count
    }

    Write-Host "Holding run slot $($slot.Number)."

    try {
        & $Command
    }
    finally {
        Exit-RunSlot -Slot $slot
    }
}

# Runs git in a repository: what it wrote, and its exit code.
function Invoke-GitCommand {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Arguments)

    $output = & git -C $Path @Arguments 2>&1
    [pscustomobject]@{ Code = $LASTEXITCODE; Text = (($output | ForEach-Object { "$_" }) -join "`n").Trim() }
}

# Fetches a remote's dev, and returns the commit it's at.
function Get-RemoteDev {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Remote)

    $fetched = Invoke-GitCommand -Path $Path -Arguments 'fetch', '--quiet', $Remote, "+refs/heads/dev:refs/remotes/$Remote/dev"

    if ($fetched.Code -ne 0) {
        throw "Fetching dev from $Remote failed: $($fetched.Text)"
    }

    (Invoke-GitCommand -Path $Path -Arguments 'rev-parse', "refs/remotes/$Remote/dev").Text
}

function Start-IntegrationBranch {
    <#
    .SYNOPSIS
    Starts an integration branch, integration/<name>, through which several agents' work lands on dev together.

    .DESCRIPTION
    Fetches dev from the remote and makes integration/<name> at its tip, in the repository the agents' worktrees
    share. Each agent works on a branch of its own from it; once its items pass their checks, it rebases its branch
    onto the integration branch's tip and fast-forwards the integration branch to its head:

        git rebase integration/<name>
        git push . HEAD:integration/<name>

    A push to the repository itself moves the branch only by fast-forward, so an agent that finds the branch moved
    rebases again. Once every agent's branch is on it, the branch is pushed, the project's full workflow runs on it in
    CI, and Complete-IntegrationBranch moves dev to the commit that run passed on.

    .PARAMETER Name
    What the integration merges, which names its branch.

    .PARAMETER Path
    The repository, or any worktree of it.

    .PARAMETER Remote
    The remote dev is fetched from.

    .EXAMPLE
    Start-IntegrationBranch -Name preview-28
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')] [string] $Name,
        [string] $Path = (Get-Location).Path,
        [string] $Remote = 'origin'
    )

    $branch = "integration/$Name"
    $existing = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', "refs/heads/$branch"

    if ($existing.Code -eq 0) {
        throw "$branch already exists, at $($existing.Text)."
    }

    $dev = Get-RemoteDev -Path $Path -Remote $Remote

    if ($PSCmdlet.ShouldProcess($Path, "Start $branch at dev's tip, $dev")) {
        $made = Invoke-GitCommand -Path $Path -Arguments 'branch', '--no-track', $branch, $dev

        if ($made.Code -ne 0) {
            throw "Making $branch failed: $($made.Text)"
        }
    }

    [pscustomobject]@{ Branch = $branch; Commit = $dev }
}

function Complete-IntegrationBranch {
    <#
    .SYNOPSIS
    Lands an integration branch: moves dev to the commit the project's full workflow passed on there, as CI records
    it, and removes the branch.

    .DESCRIPTION
    Holds the landing to what the integration run proved, read from CI: the integration branch is pushed, the
    remote's branch is at the local branch's tip, the project's full workflow passed on a push of the branch at that
    commit, and that commit is a fast-forward of the remote's dev. It then pushes the commit to the remote's dev, which
    moves by fast-forward alone, and removes the integration branch, on the remote and locally. Nothing moves where a
    condition fails: a branch not pushed, or moved since it was, is pushed and run again, and a dev that moved since is
    rebased onto, and the run repeats.

    The local dev isn't moved; a clone with it checked out fast-forwards it with git merge --ff-only.

    .PARAMETER Name
    What the integration merges, which names its branch.

    .PARAMETER Workflow
    The file name of the project's full workflow, which runs on a push of the integration branch, such as full.yml.

    .PARAMETER Repository
    The repository on GitHub, as owner/name: the remote's by default.

    .PARAMETER Path
    The repository, or any worktree of it.

    .PARAMETER Remote
    The remote whose dev moves.

    .EXAMPLE
    Complete-IntegrationBranch -Name preview-28 -Workflow full.yml
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')] [string] $Name,
        [Parameter(Mandatory)] [string] $Workflow,
        [string] $Repository = '',
        [string] $Path = (Get-Location).Path,
        [string] $Remote = 'origin'
    )

    $branch = "integration/$Name"
    $tip = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', "refs/heads/$branch^{commit}"

    if ($tip.Code -ne 0) {
        throw "$branch doesn't exist."
    }

    $fetched = Invoke-GitCommand -Path $Path -Arguments 'fetch', '--quiet', $Remote, "+refs/heads/${branch}:refs/remotes/$Remote/$branch"

    if ($fetched.Code -ne 0) {
        throw "$branch isn't pushed to $Remote; push it, and the integration run runs on it."
    }

    $pushed = (Invoke-GitCommand -Path $Path -Arguments 'rev-parse', "refs/remotes/$Remote/$branch").Text

    if ($pushed -cne $tip.Text) {
        throw "$Remote's $branch is at $pushed, and the local one at $($tip.Text); push it, and the integration run runs on its tip."
    }

    if (-not $Repository) {
        $url = (Invoke-GitCommand -Path $Path -Arguments 'remote', 'get-url', $Remote).Text

        if ($url -notmatch 'github\.com[:/](?<repository>[^/]+/[^/]+?)(\.git)?$') {
            throw "$Remote's address, $url, isn't a GitHub repository's; give -Repository."
        }

        $Repository = $Matches['repository']
    }

    $run = Find-GateRun -Repository $Repository -Workflow $Workflow -Commit $tip.Text -Branch $branch

    if (-not $run) {
        throw "$Workflow hasn't passed on a push of $branch at $($tip.Text); the integration run is that workflow on the branch's tip."
    }

    $dev = Get-RemoteDev -Path $Path -Remote $Remote

    if ((Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $dev, $tip.Text).Code -ne 0) {
        throw "dev is at $dev, which $branch doesn't hold; rebase the branch onto dev, push it, and the integration run repeats."
    }

    if ($PSCmdlet.ShouldProcess($Remote, "Fast-forward dev from $dev to $($tip.Text), which run $($run.id) of $Workflow passed on, and remove $branch")) {
        $moved = Invoke-GitCommand -Path $Path -Arguments 'push', '--quiet', $Remote, "$($tip.Text):refs/heads/dev"

        if ($moved.Code -ne 0) {
            throw "Pushing dev failed, so it stays at ${dev}: $($moved.Text)"
        }

        foreach ($removal in @(@('push', '--quiet', $Remote, '--delete', $branch), @('branch', '--delete', '--force', $branch))) {
            $removed = Invoke-GitCommand -Path $Path -Arguments $removal

            if ($removed.Code -ne 0) {
                Write-Warning "dev is at $($tip.Text), and $branch stays: $($removed.Text)"
            }
        }
    }

    [pscustomobject]@{ Branch = $branch; Commit = $tip.Text; Previous = $dev; Run = $run.id }
}
# A number of seconds as the checks write it, with one decimal, whatever the machine's culture.
function Format-Second {
    param([Parameter(Mandatory)] [double] $Seconds)

    [Math]::Abs($Seconds).ToString('0.0', [cultureinfo]::InvariantCulture)
}

function Test-Machine {
    <#
    .SYNOPSIS
    Checks the machine before a gate: its clock, its free disk, and the processes and containers earlier runs left.

    .DESCRIPTION
    Returns one result for each check, which Write-CheckResult writes, so a fault of the machine is found before the
    gate rather than hunted as a bug in it:

    - Clock: the machine's clock against a server's, read from the Date its HTTP answer carries.
    - Docker: with -Docker or -Container, that Docker's engine answers, and its clock against the machine's.
    - Disk: the space free on the volume the path is on.
    - Processes: with -Process, that no process of those names runs.
    - Containers: with -Container, that no Docker container of those names exists, running or stopped.

    A clock reading allows for how long the reading took, and a server's Date for the second it's rounded to, so a
    clock fails only where it's certainly further off than the skew allowed.

    .PARAMETER Process
    The names of the processes the project's runs start, which a gate needs gone; wildcards match.

    .PARAMETER Container
    The names of the Docker containers the project's runs make; wildcards match.

    .PARAMETER Docker
    Checks Docker's engine and its clock, for a project whose runs use Docker.

    .PARAMETER Path
    A path on the volume the gate writes to.

    .PARAMETER MinimumFreeSpace
    The free space, in bytes, the gate needs on that volume.

    .PARAMETER MaximumClockSkew
    How far apart, in seconds, a clock may be from the machine's.

    .PARAMETER ClockReference
    The server the machine's clock is read against; empty leaves the machine's clock unchecked.

    .EXAMPLE
    Write-CheckResult -Title 'The machine' -Result (Test-Machine -Process 'MyApp.Host' -Container 'myapp-test-*')
    #>
    [CmdletBinding()]
    param(
        [string[]] $Process = @(),
        [string[]] $Container = @(),
        [switch] $Docker,
        [string] $Path = (Get-Location).Path,
        [long] $MinimumFreeSpace = 10GB,
        [double] $MaximumClockSkew = 1,
        [AllowEmptyString()] [string] $ClockReference = 'https://www.google.com'
    )

    if ($ClockReference) {
        $server = ([uri] $ClockReference).Host
        $lowest = [double]::MinValue
        $highest = [double]::MinValue
        $problem = $null

        # Each reading bounds how far the server's clock is from the machine's, allowing for the time the reading took
        # and the second the server's Date is rounded down to. A cache's Date only lags the server's clock, so the
        # bounds are the highest any reading gives.
        foreach ($reading in 1..3) {
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            $before = [DateTimeOffset]::UtcNow

            try {
                $response = Invoke-WebRequest -Uri $ClockReference -Method Head -SkipHttpErrorCheck -TimeoutSec 30 -ErrorAction Stop
            }
            catch {
                $problem = "$server's time couldn't be read: $($_.Exception.Message)"
                break
            }

            $half = $watch.Elapsed.TotalSeconds / 2
            $date = @($response.Headers['Date'])[0]

            if (-not $date) {
                $problem = "$server answered without a Date"
                break
            }

            $offset = ([DateTimeOffset]::ParseExact($date, 'r', [cultureinfo]::InvariantCulture) - $before.AddSeconds($half)).TotalSeconds
            $lowest = [Math]::Max($lowest, $offset - $half)
            $highest = [Math]::Max($highest, $offset + 1 + $half)
        }

        if ($problem) {
            New-CheckResult -Check 'Clock' -Holds $false -Detail $problem
        }
        elseif ($lowest -gt $MaximumClockSkew) {
            New-CheckResult -Check 'Clock' -Holds $false -Detail "The machine's clock is at least $(Format-Second $lowest) s behind $server's"
        }
        elseif ($highest -lt -$MaximumClockSkew) {
            New-CheckResult -Check 'Clock' -Holds $false -Detail "The machine's clock is at least $(Format-Second $highest) s ahead of $server's"
        }
        else {
            New-CheckResult -Check 'Clock' -Holds $true -Detail "The machine's clock is within $(Format-Second $MaximumClockSkew) s of $server's"
        }
    }

    $dockerAnswers = $false

    if ($Docker -or $Container) {
        if (-not (Get-Command -Name docker -ErrorAction SilentlyContinue)) {
            New-CheckResult -Check 'Docker' -Holds $false -Detail "Docker isn't installed"
        }
        else {
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            $before = [DateTimeOffset]::UtcNow
            $output = & docker info --format '{{.SystemTime}}' 2>&1
            $code = $LASTEXITCODE
            $half = $watch.Elapsed.TotalSeconds / 2
            $text = (($output | ForEach-Object { "$_" }) -join "`n").Trim()
            $time = [DateTimeOffset]::MinValue
            $isTime = $code -eq 0 -and [DateTimeOffset]::TryParse($text, [cultureinfo]::InvariantCulture,
                [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref] $time)

            if (-not $isTime) {
                New-CheckResult -Check 'Docker' -Holds $false -Detail "Docker's engine doesn't answer: $text"
            }
            else {
                $dockerAnswers = $true
                $offset = ($time - $before.AddSeconds($half)).TotalSeconds

                if ([Math]::Abs($offset) - $half -gt $MaximumClockSkew) {
                    $direction = if ($offset -gt 0) { 'ahead of' } else { 'behind' }
                    New-CheckResult -Check 'Docker' -Holds $false -Detail "Docker's clock is $(Format-Second $offset) s $direction the machine's"
                }
                else {
                    New-CheckResult -Check 'Docker' -Holds $true -Detail "Docker's engine answers, its clock within $(Format-Second $MaximumClockSkew) s of the machine's"
                }
            }
        }
    }

    $fullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    $volume = [System.IO.DriveInfo]::GetDrives() | Where-Object { $fullPath.StartsWith($_.RootDirectory.FullName, $comparison) -and $_.IsReady } |
        Sort-Object -Property { $_.RootDirectory.FullName.Length } -Descending | Select-Object -First 1

    if (-not $volume) {
        New-CheckResult -Check 'Disk' -Holds $false -Detail "The volume $fullPath is on couldn't be read"
    }
    else {
        $free = ($volume.AvailableFreeSpace / 1GB).ToString('0.0', [cultureinfo]::InvariantCulture)
        $needed = ($MinimumFreeSpace / 1GB).ToString('0.0', [cultureinfo]::InvariantCulture)
        New-CheckResult -Check 'Disk' -Holds ($volume.AvailableFreeSpace -ge $MinimumFreeSpace) -Detail "$free GB free on $($volume.RootDirectory.FullName), of the $needed GB a gate needs"
    }

    if ($Process) {
        $running = @(Get-Process -Name $Process -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID } | Sort-Object -Property Id)
        $detail = if ($running) { "Running: $(($running | ForEach-Object { "$($_.ProcessName) ($($_.Id))" }) -join ', ')" } else { "None of $($Process -join ', ') runs" }
        New-CheckResult -Check 'Processes' -Holds ($running.Count -eq 0) -Detail $detail
    }

    if ($Container -and $dockerAnswers) {
        $output = & docker ps --all --format '{{.Names}}' 2>&1
        $names = @($output | ForEach-Object { "$_".Trim() } | Where-Object { $_ })

        if ($LASTEXITCODE -ne 0) {
            New-CheckResult -Check 'Containers' -Holds $false -Detail "Docker's containers couldn't be listed: $($names -join ' ')"
        }
        else {
            $left = @($names | Where-Object { $name = $_; @($Container | Where-Object { $name -like $_ }).Count -gt 0 } | Sort-Object)
            $detail = if ($left) { "Left: $($left -join ', ')" } else { "None of $($Container -join ', ') exists" }
            New-CheckResult -Check 'Containers' -Holds ($left.Count -eq 0) -Detail $detail
        }
    }
}

function Test-CIWatcher {
    <#
    .SYNOPSIS
    Checks the CI watcher: that its latest successful run started within the last day, and where this machine runs the
    setup command, that its last run passed within two days.

    .DESCRIPTION
    Reads the latest successful run of the CI watcher's workflow through gh, and returns its result, which
    Write-CheckResult writes. It holds where that run started within the last day, and fails where it started earlier,
    where the workflow has no successful run, or where its runs can't be read.

    Where SetupRecord exists, as the setup command, Sync-Automation.ps1, writes it on this machine, a second result
    holds where the command's last run passed and finished within two days, and fails where it failed, naming what
    failed, where it finished earlier, or where the record can't be read.

    .PARAMETER Repository
    The repository the watcher's workflow runs in, as owner/name.

    .PARAMETER Workflow
    The file name of the watcher's workflow.

    .PARAMETER SetupRecord
    The record of the setup command's last run, last-run.json in ~/.dev-workflows/automation unless given.

    .PARAMETER Now
    The time the runs' ages are read from.

    .EXAMPLE
    Write-CheckResult -Title 'The CI watcher' -Result (Test-CIWatcher)
    #>
    [CmdletBinding()]
    param(
        [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository = 'AlonSoft-net/automation',
        [ValidatePattern('^[\w.-]+\.ya?ml$')] [string] $Workflow = 'watch-ci.yml',
        [string] $SetupRecord = (Join-Path $HOME '.dev-workflows' 'automation' 'last-run.json'),
        [datetimeoffset] $Now = [datetimeoffset]::UtcNow
    )

    & {
        try {
            $runs = Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?status=success&per_page=1"
        }
        catch {
            return New-CheckResult -Check 'CI watcher' -Holds $false -Detail "The runs of $Workflow in $Repository couldn't be read: $($_.Exception.Message)"
        }

        $latest = @($runs.workflow_runs) | Select-Object -First 1

        if (-not $latest) {
            return New-CheckResult -Check 'CI watcher' -Holds $false -Detail "$Workflow in $Repository has no successful run"
        }

        $started = [datetimeoffset] $latest.run_started_at
        $hours = ($Now - $started).TotalHours.ToString('0.0', [cultureinfo]::InvariantCulture)
        $at = $started.UtcDateTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)

        if ($started -lt $Now.AddDays(-1)) {
            return New-CheckResult -Check 'CI watcher' -Holds $false -Detail "Its latest successful run started at $at UTC, $hours hours ago, more than a day: $($latest.html_url)"
        }

        New-CheckResult -Check 'CI watcher' -Holds $true -Detail "Its latest successful run started at $at UTC, $hours hours ago: $($latest.html_url)"
    }

    if (-not (Test-Path -LiteralPath $SetupRecord -PathType Leaf)) {
        return
    }

    try {
        $record = Get-Content -LiteralPath $SetupRecord -Raw | ConvertFrom-Json -AsHashtable
        $finished = [datetimeoffset]::Parse("$($record['finishedAt'])", [cultureinfo]::InvariantCulture)
        $passed = $record['passed']

        if ($passed -isnot [bool]) {
            throw 'its passed isn''t true or false.'
        }
    }
    catch {
        return New-CheckResult -Check 'Automation setup' -Holds $false -Detail "Its record $SetupRecord can't be read: $($_.Exception.Message)"
    }

    $at = $finished.UtcDateTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)

    if (-not $passed) {
        New-CheckResult -Check 'Automation setup' -Holds $false -Detail "Its last run, finished at $at UTC, failed: $(@($record['problems']) -join ' ')"
    }
    elseif ($finished -lt $Now.AddDays(-2)) {
        New-CheckResult -Check 'Automation setup' -Holds $false -Detail "Its last run finished at $at UTC, more than two days ago, so its daily run stopped: $SetupRecord"
    }
    else {
        New-CheckResult -Check 'Automation setup' -Holds $true -Detail "Its last run passed, finished at $at UTC"
    }
}

function ConvertFrom-ProjectFile {
    <#
    .SYNOPSIS
    Reads a project's dev-workflows.json: the jobs of Dev-Workflows' automation the project enables, and their settings.

    .DESCRIPTION
    Reads the text of the file a project keeps at its repository's root, and returns the jobs it enables, or throws,
    naming the repository and what's wrong, where the text isn't such a file. Each job is a property of the file's
    object, and a job the file leaves out is off:

    - watcher: the CI watcher watches the repository's runs. Its schedules each name a workflow file and the period it
      runs at, as 30m, 6h or 1d, and minutesBudget is the count of CI minutes a month the repository keeps within.
    - sdkTaker: the SDK taker takes each new patch of the .NET SDK the project pins.
    - rulesets: the setup command keeps the repository's rulesets as Set-Rulesets defines them, with the names of the
      gate's and the promotion's checks as gateCheck and promotionCheck.

    The result's Enrolled holds where the file enables a job the App runs, the watcher or the SDK taker, so the
    App's installation is to reach the repository.

    .PARAMETER Text
    The file's text.

    .PARAMETER Repository
    The repository the file is read from, as owner/name, which a refusal names.

    .EXAMPLE
    ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text '{ "watcher": { "schedules": [{ "workflow": "ci.yml", "period": "1d" }] }, "sdkTaker": {} }'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository
    )

    $name = "$Repository's dev-workflows.json"

    try {
        $file = $Text | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "$name isn't JSON: $($_.Exception.Message)"
    }

    if ($file -isnot [System.Collections.IDictionary]) {
        throw "$name isn't an object."
    }

    $unknown = @($file.Keys | Where-Object { $_ -cnotin 'watcher', 'sdkTaker', 'rulesets' })

    if ($unknown.Count -gt 0) {
        throw "$name holds $($unknown -join ', '), where it takes watcher, sdkTaker and rulesets."
    }

    foreach ($job in $file.Keys) {
        if ($file[$job] -isnot [System.Collections.IDictionary]) {
            throw "$name gives $job as something other than an object."
        }
    }

    $watcher = $null

    if ($file.Contains('watcher')) {
        $settings = $file['watcher']
        $unknown = @($settings.Keys | Where-Object { $_ -cnotin 'schedules', 'minutesBudget' })

        if ($unknown.Count -gt 0) {
            throw "$name gives watcher $($unknown -join ', '), where it takes schedules and minutesBudget."
        }

        $budget = $null

        if ($settings.Contains('minutesBudget')) {
            if (($settings['minutesBudget'] -isnot [long] -and $settings['minutesBudget'] -isnot [int]) -or $settings['minutesBudget'] -lt 1) {
                throw "$name gives watcher a minutesBudget that isn't a count of minutes."
            }

            $budget = [int] $settings['minutesBudget']
        }

        $listed = @()

        if ($settings.Contains('schedules')) {
            if ($settings['schedules'] -isnot [System.Collections.IList]) {
                throw "$name gives watcher schedules that aren't a list."
            }

            $listed = $settings['schedules']
        }

        $schedules = foreach ($schedule in $listed) {
            if ($schedule -isnot [System.Collections.IDictionary] -or @($schedule.Keys | Where-Object { $_ -cnotin 'workflow', 'period' }).Count -gt 0 -or
                $schedule['workflow'] -isnot [string] -or $schedule['workflow'] -notmatch '^[\w.-]+\.ya?ml$' -or
                $schedule['period'] -isnot [string] -or $schedule['period'] -notmatch '^([1-9]\d*)([mhd])$') {
                throw "$name names a schedule that isn't a workflow file and its period, as {`"workflow`": `"ci.yml`", `"period`": `"6h`"}."
            }

            $count = [int] $Matches[1]
            $period = switch -CaseSensitive ($Matches[2]) {
                'm' { [timespan]::FromMinutes($count) }
                'h' { [timespan]::FromHours($count) }
                'd' { [timespan]::FromDays($count) }
            }

            [pscustomobject]@{ Workflow = $schedule['workflow']; Period = $period }
        }

        $watcher = [pscustomobject]@{ Schedules = @($schedules); MinutesBudget = $budget }
    }

    $sdkTaker = $null

    if ($file.Contains('sdkTaker')) {
        if ($file['sdkTaker'].Count -gt 0) {
            throw "$name gives sdkTaker $(@($file['sdkTaker'].Keys) -join ', '), where it takes no setting."
        }

        $sdkTaker = [pscustomobject]@{}
    }

    $rulesets = $null

    if ($file.Contains('rulesets')) {
        $settings = $file['rulesets']
        $unknown = @($settings.Keys | Where-Object { $_ -cnotin 'gateCheck', 'promotionCheck' })

        if ($unknown.Count -gt 0) {
            throw "$name gives rulesets $($unknown -join ', '), where it takes gateCheck and promotionCheck."
        }

        foreach ($check in 'gateCheck', 'promotionCheck') {
            if ($settings[$check] -isnot [string] -or -not $settings[$check].Trim()) {
                throw "$name gives rulesets no $check, the name of the check."
            }
        }

        $rulesets = [pscustomobject]@{ GateCheck = $settings['gateCheck']; PromotionCheck = $settings['promotionCheck'] }
    }

    $owner, $repositoryName = $Repository.Split('/')

    [pscustomobject]@{
        Repository = $Repository
        Owner      = $owner
        Name       = $repositoryName
        Watcher    = $watcher
        SdkTaker   = $sdkTaker
        Rulesets   = $rulesets
        Enrolled   = [bool] ($watcher -or $sdkTaker)
    }
}

function Read-ProjectFile {
    <#
    .SYNOPSIS
    Reads a repository's dev-workflows.json from GitHub: from dev where the repository has that branch, and from its
    default branch where it doesn't.

    .DESCRIPTION
    Reads through gh, with the token gh is given, and returns what ConvertFrom-ProjectFile makes of the file, with Ref,
    the branch it was read from. It returns nothing where that branch holds no dev-workflows.json, and throws where
    GitHub refuses a call or the file isn't one ConvertFrom-ProjectFile reads.

    .PARAMETER Repository
    The repository, as owner/name.

    .PARAMETER DefaultBranch
    The repository's default branch, read from GitHub where it isn't given.

    .EXAMPLE
    Read-ProjectFile -Repository 'sample-org/sample'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [string] $DefaultBranch
    )

    $ref = if ($null -ne (Invoke-GitHubApi -Path "repos/$Repository/branches/dev" -AllowNotFound)) {
        'dev'
    }
    elseif ($DefaultBranch) {
        $DefaultBranch
    }
    else {
        "$((Invoke-GitHubApi -Path "repos/$Repository").default_branch)"
    }

    # The contents API answers a folder with the list of its entries, which a single entry leaves unwrapped.
    $listed = @(Invoke-GitHubApi -Path "repos/$Repository/contents/dev-workflows.json?ref=$([uri]::EscapeDataString($ref))" -AllowNotFound | Where-Object { $null -ne $_ })

    if ($listed.Count -eq 0) {
        return
    }

    $file = $listed[0]

    if ($listed.Count -ne 1 -or "$($file.type)" -cne 'file' -or "$($file.path)" -cne 'dev-workflows.json' -or $null -eq $file.PSObject.Properties['content']) {
        throw "$Repository's dev-workflows.json on $ref isn't a file."
    }

    $text = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(("$($file.content)" -replace '\s', ''))).TrimStart([char] 0xFEFF)
    $project = ConvertFrom-ProjectFile -Text $text -Repository $Repository
    $project | Add-Member -NotePropertyName Ref -NotePropertyValue $ref -PassThru
}

Export-ModuleMember -Function Test-VersionRule, Compare-Version, Invoke-GitHubApi, Get-ReleaseVersion, Get-HighestVersion,
    Get-ChangelogEntry, Get-ChangelogVersion, Find-GateRun, Get-RunArtifact, Save-RunArtifact, Get-PackageInventory,
    Get-PublicationOrder, Test-DuplicatePush, Test-FeedVersion, New-DigestFile, Test-DigestFile, Get-ReleaseCheckInput,
    Get-ReleaseStep, Set-ChangelogDate, Get-CandidateStep, Invoke-GitCommand, New-CheckResult, Write-CheckResult,
    Start-VisibleRun, Get-RunSlot, Invoke-HeavyRun, Start-IntegrationBranch, Complete-IntegrationBranch, Test-Machine,
    Test-CIWatcher, ConvertFrom-ProjectFile, Read-ProjectFile, Read-ReachPart, Test-BranchPattern, Find-ReachBase, Find-EarlierCheck, Test-InfrastructureFailure, Get-ChangedFile,
    Get-ReachedPart, Get-RulesetDefinition, Format-RulesetSummary, Compare-Ruleset, Test-PullRequestToDev, Test-DocumentLink,
    Get-DailyVersion, Test-DailyPackage, Test-LineVersion
