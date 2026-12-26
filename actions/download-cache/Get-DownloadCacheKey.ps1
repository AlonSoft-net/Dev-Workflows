#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Works out the key a pinned download is cached under, the folders the cache holds, and whether the run saves it.

.DESCRIPTION
Reads the pins of the kind of download from the checkout and the runner, and writes to the step's output:

- key: download-<kind>-<operating system>-<SHA-256 of the kind, the operating system, the architecture, the command,
  the runner's image where the kind reads it, and the pins>;
- paths: the folders the cache holds, one to a line;
- cached: true where the checkout and the runner hold the kind's pins, and false otherwise, which it says why;
- save: true where the run is a push or a dispatch on the repository's default branch, or a scheduled run, which runs
  on it, and the download is cached;
- system-packages: for Playwright on Linux, the folder that holds the system packages apt downloaded.

The pins of each kind:

- nuget: every packages.lock.json in the checkout. The cache holds NuGet's global packages folder.
- npm: every package-lock.json in the checkout. The cache holds npm's cache folder.
- playwright: Playwright's version, from the lock files that pin it, and the runner's image. The cache holds the
  browsers' folder, and on Linux the system packages.
- dotnet: the SDK and the workload set global.json pins, as sdk.version and sdk.workloadVersion, and the runner's
  image. The cache holds the folder DOTNET_INSTALL_DIR names.

A lock file under node_modules, .git, bin or obj isn't read.

.PARAMETER Kind
What the command downloads: nuget, npm, playwright or dotnet.

.PARAMETER Command
The command that downloads, which the key holds.

.PARAMETER Path
The repository's checkout.

.PARAMETER OperatingSystem
The runner's operating system, as RUNNER_OS gives it: Linux, Windows or macOS.

.PARAMETER Architecture
The runner's architecture, as RUNNER_ARCH gives it: X64 or ARM64.

.PARAMETER ImageOS
The runner's image, as a GitHub-hosted runner's ImageOS gives it.

.PARAMETER ImageVersion
The image's version, as a GitHub-hosted runner's ImageVersion gives it.

.PARAMETER Ref
The ref the run is on, as GITHUB_REF gives it.

.PARAMETER EventName
The event that started the run, as GITHUB_EVENT_NAME gives it.

.PARAMETER EventPath
The event's payload, as GITHUB_EVENT_PATH gives it, which names the repository's default branch.

.EXAMPLE
./Get-DownloadCacheKey.ps1 -Kind nuget -Command 'dotnet restore --locked-mode' -Path .
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateSet('nuget', 'npm', 'playwright', 'dotnet')] [string] $Kind,
    [Parameter(Mandatory)] [string] $Command,
    [string] $Path = (Get-Location).Path,
    [string] $OperatingSystem = $(if ($env:RUNNER_OS) { $env:RUNNER_OS } elseif ($IsWindows) { 'Windows' } elseif ($IsMacOS) { 'macOS' } else { 'Linux' }),
    [string] $Architecture = $env:RUNNER_ARCH,
    [string] $ImageOS = $env:ImageOS,
    [string] $ImageVersion = $env:ImageVersion,
    [string] $Ref = $env:GITHUB_REF,
    [string] $EventName = $env:GITHUB_EVENT_NAME,
    [string] $EventPath = $env:GITHUB_EVENT_PATH
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Kind = $Kind.ToLowerInvariant()

if (-not $Architecture) {
    $Architecture = "$([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture)".ToUpperInvariant()
}

$checkout = [System.IO.Path]::GetFullPath($Path, (Get-Location).Path)
$userFolder = [Environment]::GetFolderPath('UserProfile')

# Each file of a name in the checkout, by its path from the checkout with forward slashes, in ordinal order.
function Find-CheckoutFile {
    param([Parameter(Mandatory)] [string] $Name)

    $pending = [System.Collections.Generic.Stack[string]]::new()
    $pending.Push($checkout)
    $found = [System.Collections.Generic.List[string]]::new()

    while ($pending.Count -gt 0) {
        $folder = $pending.Pop()
        $file = Join-Path $folder $Name

        if ([System.IO.File]::Exists($file)) {
            $found.Add([System.IO.Path]::GetRelativePath($checkout, $file).Replace('\', '/'))
        }

        foreach ($child in [System.IO.DirectoryInfo]::new($folder).EnumerateDirectories()) {
            if ($child.Name -cnotin 'node_modules', '.git', 'bin', 'obj' -and -not $child.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint)) {
                $pending.Push($child.FullName)
            }
        }
    }

    $sorted = $found.ToArray()
    [System.Array]::Sort($sorted, [System.StringComparer]::Ordinal)
    $sorted
}

# A pin line for each file: its path and the SHA-256 of its content.
function Get-FilePin {
    param([string[]] $Relative)

    foreach ($file in $Relative) {
        "file $file $((Get-FileHash -LiteralPath (Join-Path $checkout $file) -Algorithm SHA256).Hash.ToLowerInvariant())"
    }
}

# The versions of Playwright the checkout's lock files pin, as <package>@<version>.
function Get-PlaywrightPin {
    foreach ($file in @(Find-CheckoutFile -Name 'packages.lock.json')) {
        $lock = Get-Content -LiteralPath (Join-Path $checkout $file) -Raw | ConvertFrom-Json -AsHashtable

        foreach ($framework in @(if ($lock['dependencies']) { $lock['dependencies'].Values })) {
            if ($framework.ContainsKey('Microsoft.Playwright') -and $framework['Microsoft.Playwright']['resolved']) {
                "Microsoft.Playwright@$($framework['Microsoft.Playwright']['resolved'])"
            }
        }
    }

    foreach ($file in @(Find-CheckoutFile -Name 'package-lock.json')) {
        $lock = Get-Content -LiteralPath (Join-Path $checkout $file) -Raw | ConvertFrom-Json -AsHashtable

        foreach ($entry in @(if ($lock['packages']) { $lock['packages'].GetEnumerator() })) {
            if ($entry.Key -cmatch '(^|/)node_modules/(playwright|playwright-core|@playwright/test)$' -and $entry.Value['version']) {
                "$($Matches[2])@$($entry.Value['version'])"
            }
        }
    }
}

$missing = $null
$pins = @()
$folders = @()
$systemPackages = ''
$image = if ($ImageOS -and $ImageVersion) { "$ImageOS $ImageVersion" } else { '' }

switch ($Kind) {
    'nuget' {
        $locks = @(Find-CheckoutFile -Name 'packages.lock.json')
        if ($locks.Count -eq 0) { $missing = 'no packages.lock.json in the checkout pins its NuGet packages' }
        $pins = @(Get-FilePin -Relative $locks)
        $folders = @(if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES } else { Join-Path $userFolder '.nuget' 'packages' })
    }
    'npm' {
        $locks = @(Find-CheckoutFile -Name 'package-lock.json')
        if ($locks.Count -eq 0) { $missing = 'no package-lock.json in the checkout pins its npm packages' }
        $pins = @(Get-FilePin -Relative $locks)
        $configured = @($env:npm_config_cache, $env:NPM_CONFIG_CACHE | Where-Object { $_ })
        $folders = @(if ($configured) { $configured[0] } elseif ($OperatingSystem -ceq 'Windows') { Join-Path $env:LOCALAPPDATA 'npm-cache' } else { Join-Path $userFolder '.npm' })
    }
    'playwright' {
        $pins = @(Get-PlaywrightPin | Sort-Object -Unique -CaseSensitive)
        if ($pins.Count -eq 0) { $missing = "no lock file in the checkout pins Playwright's version" }
        elseif (-not $image) { $missing = "the runner's image isn't known, as ImageOS and ImageVersion give it on a GitHub-hosted runner" }
        elseif ($env:PLAYWRIGHT_BROWSERS_PATH -ceq '0') { $missing = 'PLAYWRIGHT_BROWSERS_PATH keeps the browsers in node_modules' }

        $browsers = if ($env:PLAYWRIGHT_BROWSERS_PATH) { $env:PLAYWRIGHT_BROWSERS_PATH }
        elseif ($OperatingSystem -ceq 'Windows') { Join-Path $env:LOCALAPPDATA 'ms-playwright' }
        elseif ($OperatingSystem -ceq 'macOS') { Join-Path $userFolder 'Library' 'Caches' 'ms-playwright' }
        else { Join-Path $(if ($env:XDG_CACHE_HOME) { $env:XDG_CACHE_HOME } else { Join-Path $userFolder '.cache' }) 'ms-playwright' }

        $systemPackages = if ($OperatingSystem -ceq 'Linux') { Join-Path $userFolder '.cache' 'dev-workflows' 'system-packages' } else { '' }
        $folders = @($browsers; $systemPackages | Where-Object { $_ })
    }
    'dotnet' {
        $global = Join-Path $checkout 'global.json'
        $sdk = if ([System.IO.File]::Exists($global)) { (Get-Content -LiteralPath $global -Raw | ConvertFrom-Json -AsHashtable)['sdk'] } else { $null }

        if (-not $env:DOTNET_INSTALL_DIR) { $missing = "the job installs the SDK into the runner's own folder, where DOTNET_INSTALL_DIR would give it one of its own" }
        elseif (-not $sdk -or -not $sdk['version']) { $missing = "global.json pins no SDK, as sdk.version does" }
        elseif (-not $sdk['workloadVersion']) { $missing = 'global.json pins no workload set, as sdk.workloadVersion does' }
        elseif (-not $image) { $missing = "the runner's image isn't known, as ImageOS and ImageVersion give it on a GitHub-hosted runner" }

        $pins = @(if ($sdk) { "sdk $($sdk['version'])"; "workloads $($sdk['workloadVersion'])" })
        $folders = @($env:DOTNET_INSTALL_DIR | Where-Object { $_ })
    }
}

$cached = -not $missing
$key = ''
$save = $false

if ($cached) {
    $lines = @(
        "kind $Kind"; "os $OperatingSystem"; "arch $Architecture"; "command $Command"
        if ($Kind -cin 'playwright', 'dotnet') { "image $image" }
        $pins
    )
    $digest = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($lines -join "`n"))).ToLowerInvariant()
    $key = "download-$Kind-$OperatingSystem-$digest"

    # A scheduled run runs on the default branch alone. A push or a dispatch names the default branch in its payload.
    # A run of any other event saves nothing, since pull_request_target and workflow_run carry the default branch's ref
    # while running code a pull request can change.
    $payloadPath = if ($EventPath) { [System.IO.Path]::GetFullPath($EventPath, (Get-Location).Path) } else { '' }
    $default = if ($payloadPath -and [System.IO.File]::Exists($payloadPath)) {
        $payload = Get-Content -LiteralPath $payloadPath -Raw | ConvertFrom-Json -AsHashtable
        if ($payload['repository']) { $payload['repository']['default_branch'] }
    }
    $save = $EventName -ceq 'schedule' -or ($EventName -cin 'push', 'workflow_dispatch' -and $default -and $Ref -ceq "refs/heads/$default")

    Write-Host "The $Kind download's key is $key."
    $saves = 'a push, a dispatch or a scheduled run on the default branch'

    if ($save) { Write-Host "A miss saves the download, since the run is $saves." }
    else { Write-Host "The $EventName run on $Ref reads the default branch's caches and saves none: only $saves saves one." }
}
else {
    Write-Host "The $Kind download runs uncached: $missing."
}

if ($env:GITHUB_OUTPUT) {
    $delimiter = "paths_$([guid]::NewGuid().ToString('N'))"
    $output = @(
        "key=$key"
        "cached=$($cached.ToString().ToLowerInvariant())"
        "save=$($save.ToString().ToLowerInvariant())"
        "system-packages=$(if ($cached) { $systemPackages })"
        "paths<<$delimiter"
        $(if ($cached) { $folders })
        $delimiter
    )
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value $output
}
