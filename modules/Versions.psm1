# Versions by the version rules and by Semantic Versioning: checking, comparing and choosing them.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

$semanticVersionPattern = '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)' +
    '(?:-((?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(?:\.(?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*))?' +
    '(?:\+[0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*)?$'

# Whether a version is one the version rules allow: X.Y.Z, X.Y.Z-alpha.N, X.Y.Z-beta.N, X.Y.Z-preview.N or X.Y.Z-rc.N.
function Test-VersionRule {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Version)

    $Version -cmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-(alpha|beta|preview|rc)\.[1-9]\d*)?$'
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

# The version of a tip build of the release in development: its version without a pre-release identifier, followed by
# -0.tip., the build's UTC date and the run's number, as 1.3.0-0.tip.20261205.17. Numeric identifiers compare as
# numbers, so a later run of the same day sorts above an earlier one, and below identifiers of letters, so the build
# sorts below every pre-release and release of that version, in Semantic Versioning, npm and NuGet alike.
function Get-TipVersion {
    param(
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [datetimeoffset] $Date,
        [Parameter(Mandatory)] [ValidateRange(1, [int]::MaxValue)] [int] $Number
    )

    if (-not (Test-VersionRule -Version $Version)) {
        throw "$Version isn't a version by the version rules, so a tip build can't follow it."
    }

    "$($Version -replace '-.*$', '')-0.tip.$($Date.UtcDateTime.ToString('yyyyMMdd', [cultureinfo]::InvariantCulture)).$Number"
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

Export-ModuleMember -Function Test-VersionRule, ConvertTo-SemanticVersion, Compare-Version, Get-HighestVersion,
    Get-TipVersion, Test-LineVersion
