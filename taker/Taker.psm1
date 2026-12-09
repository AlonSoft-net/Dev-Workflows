#Requires -Version 7

Set-StrictMode -Version Latest

# The SDK version a global.json's text pins, or nothing where it pins none. A pin that isn't an SDK version is refused.
function Get-SdkPin {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $settings = $Text.TrimStart([char] 0xFEFF) | ConvertFrom-Json -AsHashtable

    if ($settings -isnot [System.Collections.IDictionary] -or -not $settings.Contains('sdk') -or
        $settings['sdk'] -isnot [System.Collections.IDictionary] -or -not $settings['sdk'].Contains('version')) {
        return $null
    }

    $version = "$($settings['sdk']['version'])"

    if ($version -notmatch '^\d+\.\d+\.\d{3}(-[0-9A-Za-z.-]+)?$') {
        throw "global.json pins the SDK '$version', which isn't an SDK version."
    }

    $version
}

# The released SDK version a repository's global.json files pin, and the files that pin it, from each file's Path and
# Text, or nothing where none pins a released SDK. A file that pins no SDK, or a preview, is left out. Files that pin
# different released versions are refused, since the one to move can't be told.
function Get-SdkPinSet {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $File)

    $pinning = @(foreach ($file in $File) {
            $pin = Get-SdkPin -Text $file.Text

            if ($pin -match '^\d+\.\d+\.\d{3}$') {
                $file
            }
        })

    if ($pinning.Count -eq 0) {
        return $null
    }

    $versions = @($pinning | ForEach-Object { Get-SdkPin -Text $_.Text } | Sort-Object -Unique)

    if ($versions.Count -gt 1) {
        $pins = "$($pinning.Count) global.json files pin $($versions.Count) different released SDKs, $($versions -join ', ')"
        throw "$pins, so the one to move can't be told."
    }

    [pscustomobject]@{ Pinned = $versions[0]; Files = $pinning }
}

# Each file, from its Path and Text, that names the .NET SDK's container image at a fixed patch, as a Dockerfile's
# FROM mcr.microsoft.com/dotnet/sdk:11.0.100 does.
function Get-SdkImagePin {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $File)

    foreach ($file in $File) {
        if ($file.Text -match 'mcr\.microsoft\.com/dotnet/(nightly/)?sdk:\d+\.\d+\.\d+') {
            $file
        }
    }
}

# The SDK versions a channel's release feed lists: each release's SDKs, as Microsoft's releases.json gives them.
function Get-FeedSdkVersion {
    param([Parameter(Mandatory)] [object] $Feed)

    $versions = foreach ($release in @($Feed.releases)) {
        if ($release.PSObject.Properties['sdk'] -and $release.sdk) {
            "$($release.sdk.version)"
        }

        if ($release.PSObject.Properties['sdks']) {
            foreach ($sdk in @($release.sdks)) {
                "$($sdk.version)"
            }
        }
    }

    @($versions | Where-Object { $_ } | Sort-Object -Unique)
}

# The newest released patch of the pinned SDK's feature band among the versions given, where it's newer than the pin,
# or nothing. A feature band is the hundreds of the patch number, as 11.0.1xx is, and a pin of a preview is left as it
# is.
function Select-SdkPatch {
    param(
        [Parameter(Mandatory)] [string] $Pinned,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Available
    )

    if ($Pinned -notmatch '^(?<major>\d+)\.(?<minor>\d+)\.(?<patch>\d{3})$') {
        return $null
    }

    $major = [int] $Matches['major']
    $minor = [int] $Matches['minor']
    $newestPatch = [int] $Matches['patch']
    $band = [math]::Floor($newestPatch / 100)
    $newest = $null

    foreach ($version in $Available) {
        if ($version -match '^(?<major>\d+)\.(?<minor>\d+)\.(?<patch>\d{3})$' -and [int] $Matches['major'] -eq $major -and
            [int] $Matches['minor'] -eq $minor) {
            $patch = [int] $Matches['patch']

            if ([math]::Floor($patch / 100) -eq $band -and $patch -gt $newestPatch) {
                $newest = $version
                $newestPatch = $patch
            }
        }
    }

    $newest
}

# A global.json's text with its SDK pin moved to a version, and nothing else changed, so its layout and line endings
# hold.
function Set-SdkPin {
    param(
        [Parameter(Mandatory)] [string] $Text,
        [Parameter(Mandatory)] [string] $Version
    )

    $pinned = Get-SdkPin -Text $Text

    if (-not $pinned) {
        throw 'global.json pins no SDK.'
    }

    $pattern = '("version"\s*:\s*")' + [regex]::Escape($pinned) + '(")'
    $found = [regex]::Matches($Text, $pattern).Count

    if ($found -ne 1) {
        throw "global.json gives the version $pinned $found times, so the SDK's pin can't be told from the rest."
    }

    $moved = $Text -replace $pattern, { $_.Groups[1].Value + $Version + $_.Groups[2].Value }
    $movedPin = Get-SdkPin -Text $moved

    if ($movedPin -cne $Version) {
        throw "global.json pins $movedPin once the SDK's pin moved, rather than $Version."
    }

    $moved
}

# What the taker does next with a repository's integration branch for an SDK patch:
# - Start: there's no branch, so it makes the commit on dev's tip and creates the branch at it.
# - Rebuild: its branch doesn't hold dev's tip, so it makes the commit again on dev's tip, and the run repeats.
# - Wait: the full workflow hasn't finished on the branch's tip.
# - Land: the full workflow passed there, so dev fast-forwards to it.
# - Relock: the full workflow didn't pass there and kept the lock files the patch moves, which the branch's commit
#   doesn't carry, so it makes the commit again on dev's tip with them, and the run repeats.
# - Failed: the full workflow didn't pass there.
# - NeverStarted: the full workflow hasn't run on a commit made more than an hour ago.
# - NotOwn: the branch's commit isn't the taker's, so it's someone's take by hand.
function Get-SdkTakeStep {
    param(
        [Parameter(Mandatory)] [bool] $BranchExists,
        [bool] $IsOwnBranch,
        [bool] $HoldsDev,
        [AllowNull()] [object] $Run,
        [bool] $MovedLocks,
        [bool] $CarriesLocks,
        [AllowNull()] [object] $CommittedAt,
        [Parameter(Mandatory)] [datetimeoffset] $Now
    )

    if (-not $BranchExists) {
        return 'Start'
    }

    if (-not $IsOwnBranch) {
        return 'NotOwn'
    }

    if (-not $HoldsDev) {
        return 'Rebuild'
    }

    if ($null -eq $Run) {
        if ($null -ne $CommittedAt -and ([datetimeoffset] $CommittedAt) -lt $Now.AddHours(-1)) {
            return 'NeverStarted'
        }

        return 'Wait'
    }

    if ($Run.status -cne 'completed') {
        return 'Wait'
    }

    if ($Run.conclusion -ceq 'success') {
        return 'Land'
    }

    if ($MovedLocks -and -not $CarriesLocks) {
        return 'Relock'
    }

    'Failed'
}

# The taker's counts in a line, which name no repository, since its log is public.
function Format-TakeSummary {
    param(
        [Parameter(Mandatory)] [int] $RepositoryCount,
        [int] $CommitCount,
        [int] $LandedCount,
        [int] $WaitingCount,
        [int] $FailedCount,
        [int] $NotOwnCount,
        [int] $NeverStartedCount,
        [int] $UnreadCount
    )

    $parts = @(
        "$CommitCount $(if ($CommitCount -eq 1) { 'commit' } else { 'commits' }) made"
        "$LandedCount landed"
        "$WaitingCount still running"
        "$FailedCount failed"
        "$NotOwnCount taken by hand"
    )

    if ($NeverStartedCount -gt 0) {
        $parts += "$NeverStartedCount never started"
    }

    if ($UnreadCount -gt 0) {
        $parts += "$UnreadCount unread"
    }

    "Read $RepositoryCount $(if ($RepositoryCount -eq 1) { 'repository' } else { 'repositories' }): $($parts -join ', ')."
}

# The JSON web token a GitHub App signs with its private key to call GitHub as itself, issued by its client ID and
# valid from a minute before Now for ten minutes, as GitHub allows.
function New-AppJwt {
    param(
        [Parameter(Mandatory)] [string] $ClientId,
        [Parameter(Mandatory)] [string] $PrivateKey,
        [datetimeoffset] $Now = [datetimeoffset]::UtcNow
    )

    $encode = { param([byte[]] $Bytes) [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
    $issuedAt = $Now.ToUnixTimeSeconds() - 60
    $header = & $encode ([System.Text.Encoding]::UTF8.GetBytes('{"alg":"RS256","typ":"JWT"}'))
    $claims = [ordered]@{ iat = $issuedAt; exp = $issuedAt + 600; iss = $ClientId } | ConvertTo-Json -Compress
    $payload = & $encode ([System.Text.Encoding]::UTF8.GetBytes($claims))
    $rsa = [System.Security.Cryptography.RSA]::Create()

    try {
        $rsa.ImportFromPem($PrivateKey)
        $signature = $rsa.SignData([System.Text.Encoding]::UTF8.GetBytes("$header.$payload"),
            [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    }
    finally {
        $rsa.Dispose()
    }

    "$header.$payload.$(& $encode $signature)"
}

# The owners the taker serves: the account of each of its App's installations that isn't suspended, once each.
function Select-TakerOwner {
    param([Parameter(Mandatory)] [AllowNull()] [AllowEmptyCollection()] [object[]] $Installation)

    @($Installation | Where-Object { $_ -and -not $_.suspended_at } | ForEach-Object { "$($_.account.login)" } |
            Where-Object { $_ } | Sort-Object -Unique)
}

Export-ModuleMember -Function Get-SdkPin, Get-SdkPinSet, Get-SdkImagePin, Get-FeedSdkVersion, Select-SdkPatch, Set-SdkPin,
    Get-SdkTakeStep, Format-TakeSummary, New-AppJwt, Select-TakerOwner
