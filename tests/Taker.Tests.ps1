#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs the cases of the SDK taker.

.DESCRIPTION
Each case runs the taker's functions, or the taker's scripts against stand-ins for the gh command, GitHub's downloads,
Microsoft's release feed and the dotnet command, and names what it found wrong. Each script runs from a folder of its
own, beside environment variables that name another repository, so a script that leans on the repository running it
fails. The script writes each case's result and returns one line for each problem, so the gate can fail on them.
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'automation' 'taker' 'Taker.psm1') -Force
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.ZipFile

$root = Split-Path -Parent $PSScriptRoot
$takerScript = Join-Path $root 'automation' 'taker' 'Take-Sdk.ps1'
$exportScript = Join-Path $root 'automation' 'taker' 'Export-SdkSource.ps1'
$restoreScript = Join-Path $root 'automation' 'taker' 'Restore-SdkLock.ps1'
$now =[datetimeoffset]::new(2026, 12, 9, 12, 0, 0, [timespan]::Zero)
$bot = 'sample-taker[bot]'
$pinnedJson = "{`r`n  `"sdk`": {`r`n    `"version`": `"11.0.100`",`r`n    `"rollForward`": `"latestPatch`"`r`n  }`r`n}`r`n"
$releaseWorkflow = "jobs:`n  release:`n    steps:`n      - uses: AlonSoft-net/Dev-Workflows/actions/release-check@0123456789abcdef0123456789abcdef01234567 # v1.0.0`n        with:`n          gate-workflow: full.yml`n"

# The gh command, answering each call the taker makes as GitHub would for the one repository TakeState holds.
function global:gh {
    $global:LASTEXITCODE = 0
    $state = $global:TakeState
    $path = "$($args[1])"
    $method = if ($args.Count -gt 3 -and "$($args[2])" -ceq '-X') { "$($args[3])" } else { 'GET' }
    $text = @($input) -join ''
    $body = if ($text) { $text | ConvertFrom-Json -AsHashtable } else { $null }
    $state.Calls.Add([pscustomobject]@{ Method = $method; Path = $path; Body = $body })
    $repository = 'repos/sample-org/Hidden.App'
    $encode = { param($Value) [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Value)) }
    $notFound = { $global:LASTEXITCODE = 1; 'gh: Not Found (HTTP 404)' }
    $commitOf = {
        param($Sha)
        $held = $state.Commits[$Sha]
        $changed = @(if ($held.Contains('Files')) { $held.Files | ForEach-Object { @{ filename = $_ } } })
        @{ sha = $Sha; author = @{ login = $held.Author }; parents = @($held.Parents | ForEach-Object { @{ sha = $_ } }); commit = @{ committer = @{ date = $held.Date } }; files = $changed } |
            ConvertTo-Json -Depth 6 -Compress
    }

    switch -Regex ("$method $path") {
        '^GET installation/repositories\?per_page=100&page=1$' {
            return '{"repositories":[{"full_name":"sample-org/Hidden.App","name":"Hidden.App","owner":{"login":"sample-org"},"default_branch":"main"}]}'
        }
        '^GET installation/repositories' { return '{"repositories":[]}' }
        "^GET $repository/git/ref/heads/dev$" { return (@{ object = @{ sha = $state.Dev } } | ConvertTo-Json -Compress) }
        "^GET $repository/git/trees/tree-[^?]+\?recursive=1$" {
            $paths = @($state.Files.Keys)
            $entries = @(for ($index = 0; $index -lt $paths.Count; $index++) { @{ path = $paths[$index]; mode = '100644'; type = 'blob'; sha = "blob$index" } }) +
            @(for ($index = 0; $index -lt $state.Locks.Count; $index++) { @{ path = $state.Locks[$index]; mode = '100644'; type = 'blob'; sha = "lock$index" } }) + @(
                @{ path = 'README.md'; mode = '100644'; type = 'blob'; sha = 'readme' }
                @{ path = 'docs'; mode = '040000'; type = 'tree'; sha = 'docs' }
                @{ path = 'docs/Global.json'; mode = '100644'; type = 'blob'; sha = 'other-case' }
                @{ path = 'vendor/global.json'; mode = '160000'; type = 'commit'; sha = 'submodule' }
            )
            return (ConvertTo-Json -InputObject @{ tree = $entries; truncated = $state.Truncated } -Depth 4 -Compress)
        }
        "^GET $repository/git/blobs/blob(?<index>\d+)$" {
            return (@{ content = (& $encode @($state.Files.Values)[[int] $Matches['index']]); encoding = 'base64' } | ConvertTo-Json -Compress)
        }
        "^GET $repository/branches/dev$" {
            if ($state.OptIn -ceq 'no-dev') { return (& $notFound) }
            return '{"name":"dev"}'
        }
        "^GET $repository/contents/dev-workflows\.json\?ref=(?<ref>.+)$" {
            $file = { param($Text) @{ type = 'file'; path = 'dev-workflows.json'; content = (& $encode $Text) } | ConvertTo-Json -Compress }

            switch ($state.OptIn) {
                'file' { return (& $file "{ `"sdkTaker`": {} }`n") }
                'no-dev' { return (& $file "{ `"sdkTaker`": {} }`n") }
                'watcher' { return (& $file "{ `"watcher`": {} }`n") }
                'none' { return (& $notFound) }
                default { $global:LASTEXITCODE = 1; return 'gh: Resource not accessible by integration (HTTP 403)' }
            }
        }
        "^GET $repository/contents/\.github/workflows/release\.yml\?ref=" { return (@{ content = (& $encode $state.ReleaseWorkflow) } | ConvertTo-Json -Compress) }
        "^GET $repository/git/matching-refs/heads/integration/sdk-$" {
            $refs = @($state.Branches.Keys | Where-Object { $_ -like 'integration/sdk-*' } | Sort-Object | ForEach-Object { @{ ref = "refs/heads/$_"; object = @{ sha = $state.Branches[$_] } } })
            return (ConvertTo-Json -InputObject $refs -Depth 4 -Compress)
        }
        "^GET $repository/git/ref/heads/(?<branch>.+)$" {
            if (-not $state.Branches.Contains($Matches['branch'])) { return (& $notFound) }
            return (@{ object = @{ sha = $state.Branches[$Matches['branch']] } } | ConvertTo-Json -Compress)
        }
        "^GET $repository/commits/(?<sha>.+)$" { return (& $commitOf $Matches['sha']) }
        "^GET $repository/actions/workflows/full\.yml/runs\?branch=(?<branch>[^&]+)&" {
            $runState = if ($state.RunStates.Count -gt 1) { $state.RunStates.Dequeue() } else { $state.RunStates.Peek() }
            $tip = $state.Branches[[uri]::UnescapeDataString($Matches['branch'])]
            $running = $runState -ceq 'in_progress'

            # dev moves on while the full workflow runs.
            if ($running -and $state.DevMovesWhileRunning) {
                $state.Dev = 'dev1'
            }
            $runs = @(if ($runState -cne 'none') {
                    @{ id = 1; head_sha = $tip; status = $(if ($running) { 'in_progress' } else { 'completed' }); conclusion = $(if ($running) { $null } else { $runState }) }
                })
            return (ConvertTo-Json -InputObject @{ workflow_runs = $runs } -Depth 4 -Compress)
        }
        # The artifact sdk-locks a project's own actions/sdk-locks keeps where a run moves a lock file.
        "^GET $repository/actions/runs/(?<id>\d+)/artifacts" {
            $artifacts = @(@{ id = 7; name = 'sdk-locks'; expired = $false; archive_download_url = 'https://api.github.com/repos/sample-org/Hidden.App/actions/artifacts/7/zip' })
            return (ConvertTo-Json -InputObject @{ total_count = $artifacts.Count; artifacts = $artifacts } -Depth 4 -Compress)
        }
        "^GET $repository/git/commits/(?<sha>.+)$" { return (@{ sha = $Matches['sha']; tree = @{ sha = "tree-$($Matches['sha'])" } } | ConvertTo-Json -Compress) }
        "^POST $repository/git/trees$" {
            $state.LastTree = @($body['tree'] | ForEach-Object { $_['path'] })
            return '{"sha":"tree-new"}'
        }
        "^POST $repository/git/commits$" {
            $state.Made++
            $sha = "take$($state.Made)"
            $state.Commits[$sha] = @{ Author = $state.Bot; Parents = @($body['parents']); Date = [datetimeoffset]::UtcNow.ToString('o'); Files = $state.LastTree }
            return (@{ sha = $sha; verification = @{ verified = $state.Signed; reason = $(if ($state.Signed) { 'valid' } else { 'unsigned' }) } } | ConvertTo-Json -Compress)
        }
        "^POST $repository/git/refs$" {
            $state.Branches[$body['ref'].Substring('refs/heads/'.Length)] = $body['sha']
            return (@{ ref = $body['ref']; object = @{ sha = $body['sha'] } } | ConvertTo-Json -Compress)
        }
        "^PATCH $repository/git/refs/heads/(?<branch>.+)$" {
            $branch = $Matches['branch']

            if ($branch -ceq 'dev') {
                if (-not $body['force'] -and @($state.Commits[$body['sha']].Parents) -notcontains $state.Dev) {
                    $global:LASTEXITCODE = 1
                    return 'gh: Update is not a fast forward (HTTP 422)'
                }

                $state.Dev = $body['sha']
            }
            else {
                $state.Branches[$branch] = $body['sha']
            }

            return '{}'
        }
        "^DELETE $repository/git/refs/heads/(?<branch>.+)$" {
            $state.Branches.Remove($Matches['branch'])
            return ''
        }
        '^POST repos/sample-org/automation/actions/workflows/take-sdk\.yml/dispatches$' {
            if ($body['inputs']['owner'] -ceq 'refused-org') {
                $global:LASTEXITCODE = 1
                return 'gh: Workflow does not have ''workflow_dispatch'' trigger (HTTP 422)'
            }

            return ''
        }
        default {
            $global:LASTEXITCODE = 1
            return "gh: the stand-in has no answer for $method $path (HTTP 500)"
        }
    }
}

# Microsoft's release feed for a channel, listing the SDK versions TakeFeedVersions holds, and GitHub's list of an App's
# installations, a page of TakeInstallations for each page asked.
function global:Invoke-RestMethod {
    param([string] $Uri, [hashtable] $Headers)

    if ($Uri -like 'https://api.github.com/app/installations*') {
        $global:TakeInstallationCalls.Add([pscustomobject]@{ Uri = $Uri; Authorization = "$($Headers.Authorization)" })
        $page = [int] [regex]::Match($Uri, '[?&]page=(\d+)$').Groups[1].Value
        $held = if ($page -ge 1 -and $page -le $global:TakeInstallations.Count) { @($global:TakeInstallations[$page - 1]) } else { @() }
        return , [object[]] $held
    }

    $global:TakeFeedAsked.Add($Uri)
    [pscustomobject]@{ releases = @($global:TakeFeedVersions | ForEach-Object { [pscustomobject]@{ sdk = [pscustomobject]@{ version = $_ }; sdks = @([pscustomobject]@{ version = $_ }) } }) }
}

# An archive of the paths and texts given, each below the folder given, or at the top where it's empty.
function New-TestArchive {
    param([Parameter(Mandatory)] [string] $Path, [string] $Folder = '', [Parameter(Mandatory)] [System.Collections.IDictionary] $File)

    $stream = [System.IO.File]::Create($Path)

    try {
        $archive = [System.IO.Compression.ZipArchive]::new($stream, [System.IO.Compression.ZipArchiveMode]::Create)

        foreach ($name in $File.Keys) {
            $writer = [System.IO.StreamWriter]::new($archive.CreateEntry("$(if ($Folder) { "$Folder/" })$name").Open())
            $writer.Write($File[$name])
            $writer.Dispose()
        }

        $archive.Dispose()
    }
    finally {
        $stream.Dispose()
    }
}

# GitHub's archive of a commit of the repository TakeState holds: its files, below a folder named for the repository, as
# a zipball holds them, or, where TakeState's ArchiveRefused is set, a refusal that leaves part of a download behind.
function global:Invoke-WebRequest {
    param([string] $Uri, [hashtable] $Headers, [string] $OutFile)

    $state = $global:TakeState
    $state.Downloads.Add([pscustomobject]@{ Uri = $Uri; Authorized = $Headers.Authorization -ceq 'Bearer a-token' })

    if ($state.ArchiveRefused -or $Uri -notmatch '^https://api\.github\.com/repos/sample-org/Hidden\.App/zipball/(?<sha>[^/]+)$') {
        [System.IO.File]::WriteAllText($OutFile, 'PK')
        throw "Response status code does not indicate success: 404 (Not Found) for $Uri."
    }

    $files = [ordered]@{}
    foreach ($path in $state.Files.Keys) { $files[$path] = $state.Files[$path] }
    foreach ($path in $state.Locks) { $files[$path] = "$path, as committed" }
    foreach ($path in $state.Projects) { $files[$path] = '<Project Sdk="Microsoft.NET.Sdk" />' }
    New-TestArchive -Path $OutFile -Folder "sample-org-Hidden.App-$($Matches['sha'])" -File $files
}

# A folder of its own in .sandbox, for a script to run in or write into.
function New-TestFolder {
    param([Parameter(Mandatory)] [string] $Purpose)

    $folder = Join-Path $root '.sandbox' "taker-$Purpose-$([guid]::NewGuid().ToString('N'))"
    $null = New-Item -ItemType Directory -Force -Path $folder
    $folder
}

# Runs a script from a folder of its own, beside GITHUB_REPOSITORY and GITHUB_WORKSPACE naming another repository and
# GH_TOKEN holding the token given, and gives what it printed and its exit code.
function Invoke-TestScript {
    param([Parameter(Mandatory)] [scriptblock] $Script, [AllowEmptyString()] [string] $Token = 'a-token')

    # The script block reads its caller's variables, so these names are the runner's own.
    $runnerSavedEnvironment = @{}
    foreach ($runnerName in 'GH_TOKEN', 'GITHUB_REPOSITORY', 'GITHUB_WORKSPACE') { $runnerSavedEnvironment[$runnerName] = [Environment]::GetEnvironmentVariable($runnerName) }
    $runnerLocation = New-TestFolder -Purpose 'location'
    $runnerSavedDirectory = [Environment]::CurrentDirectory
    $global:LASTEXITCODE = 0
    Push-Location -LiteralPath $runnerLocation

    try {
        # A relative path can resolve against the process's folder rather than the location, so both move.
        [Environment]::CurrentDirectory = $runnerLocation
        $env:GH_TOKEN = $Token
        $env:GITHUB_REPOSITORY = 'sample-org/automation'
        $env:GITHUB_WORKSPACE = $runnerLocation
        $runnerLog = @(& $Script *>&1 | ForEach-Object { "$_" })
        [pscustomobject]@{ Log = $runnerLog; ExitCode = $global:LASTEXITCODE }
    }
    finally {
        [Environment]::CurrentDirectory = $runnerSavedDirectory
        Pop-Location
        foreach ($runnerName in $runnerSavedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($runnerName, ($runnerSavedEnvironment[$runnerName] ?? [NullString]::Value)) }
        Remove-Item -LiteralPath $runnerLocation -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# GitHub's state for the one repository the stand-ins answer for, as the arguments give it.
function Set-TakeState {
    param(
        [AllowNull()] [object] $GlobalJson = $pinnedJson,
        [System.Collections.IDictionary] $OtherFiles = @{},
        [bool] $Truncated = $false,
        [string[]] $Locks = @(),
        [string[]] $Projects = @(),
        [hashtable] $Branches = @{},
        [hashtable] $Commits = @{},
        [string[]] $RunStates = @('success'),
        [bool] $DevMovesWhileRunning = $false,
        [bool] $Signed = $true,
        [ValidateSet('file', 'none', 'watcher', 'no-dev', 'unreadable')] [string] $OptIn = 'file',
        [bool] $ArchiveRefused = $false,
        [string[]] $FeedVersions = @('11.0.100', '11.0.101', '11.0.102', '11.0.200', '11.0.103-rc.1.26600.1', '12.0.100')
    )

    $files = [ordered]@{}

    if ($null -ne $GlobalJson) {
        $files['global.json'] = $GlobalJson
    }

    foreach ($path in $OtherFiles.Keys | Sort-Object) {
        $files[$path] = $OtherFiles[$path]
    }

    $global:TakeState = @{
        Dev                  = 'dev0'
        Bot                  = $bot
        ReleaseWorkflow      = $releaseWorkflow
        Files                = $files
        Truncated            = $Truncated
        Locks                = $Locks
        Projects             = $Projects
        LastTree             = @()
        Downloads            = [System.Collections.Generic.List[object]]::new()
        Branches             = $Branches
        Commits              = $Commits
        RunStates            = [System.Collections.Generic.Queue[string]]::new([string[]] $RunStates)
        DevMovesWhileRunning = $DevMovesWhileRunning
        Signed               = $Signed
        OptIn                = $OptIn
        ArchiveRefused       = $ArchiveRefused
        Made                 = 0
        Calls                = [System.Collections.Generic.List[object]]::new()
    }
    $global:TakeFeedVersions = $FeedVersions
    $global:TakeFeedAsked = [System.Collections.Generic.List[string]]::new()
}

# A restore's folder, as Restore-SdkLock.ps1 writes it, holding a restore of each take given: its Repository, DevCommit,
# Version, Folder and Failure, and the lock files it saved, as Locks, by their paths.
function New-TestRestore {
    param([AllowEmptyCollection()] [hashtable[]] $Take = @())

    $folder = New-TestFolder -Purpose 'restored'
    $restored = @(foreach ($entry in $Take) {
            $takeFolder = if ($entry.Contains('Folder')) { $entry.Folder } else { '1' }

            if ($entry.Contains('Locks')) {
                foreach ($path in $entry.Locks.Keys) {
                    $copy = Join-Path $folder $takeFolder $path
                    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $copy)
                    [System.IO.File]::WriteAllText($copy, $entry.Locks[$path])
                }
            }

            [ordered]@{
                repository = $(if ($entry.Contains('Repository')) { $entry.Repository } else { 'sample-org/Hidden.App' })
                devCommit  = $(if ($entry.Contains('DevCommit')) { $entry.DevCommit } else { 'dev0' })
                version    = $(if ($entry.Contains('Version')) { $entry.Version } else { '11.0.102' })
                folder     = $takeFolder
                failure    = $(if ($entry.Contains('Failure')) { $entry.Failure } else { $null })
            }
        })
    [System.IO.File]::WriteAllText((Join-Path $folder 'restored.json'), (ConvertTo-Json -InputObject @($restored) -Depth 4))
    $folder
}

# The taker's run against a repository whose state the arguments give, as Set-TakeState takes them, or as TakeState
# holds it already where KeepState is set, with the restore's folder given, or else a restore of dev0 for 11.0.102 that
# moved no lock file unless Restore gives the takes restored; and what it printed, its exit code and the calls it made.
function Invoke-Taker {
    param(
        [AllowNull()] [object] $GlobalJson = $pinnedJson,
        [System.Collections.IDictionary] $OtherFiles = @{},
        [bool] $Truncated = $false,
        [string[]] $Locks = @(),
        [hashtable] $Branches = @{},
        [hashtable] $Commits = @{},
        [string[]] $RunStates = @('success'),
        [bool] $DevMovesWhileRunning = $false,
        [bool] $Signed = $true,
        [ValidateSet('file', 'none', 'watcher', 'no-dev', 'unreadable')] [string] $OptIn = 'file',
        [hashtable[]] $Restore = @(@{}),
        [string] $RestoredPath = '',
        [switch] $KeepState,
        [int] $WaitMinutes = 1
    )

    if (-not $KeepState) {
        Set-TakeState -GlobalJson $GlobalJson -OtherFiles $OtherFiles -Truncated $Truncated -Locks $Locks -Branches $Branches -Commits $Commits `
            -RunStates $RunStates -DevMovesWhileRunning $DevMovesWhileRunning -Signed $Signed -OptIn $OptIn
    }

    $restored = if ($RestoredPath) { $RestoredPath } else { New-TestRestore -Take $Restore }

    try {
        $run = Invoke-TestScript -Script { & $takerScript -Owner 'sample-org' -AppSlug 'sample-taker' -RestoredPath $restored -WaitMinutes $WaitMinutes -PollSeconds 0 }
    }
    finally {
        if (-not $RestoredPath) { Remove-Item -LiteralPath $restored -Recurse -Force -ErrorAction SilentlyContinue }
    }

    [pscustomobject]@{
        Log      = $run.Log
        ExitCode = $run.ExitCode
        State    = $global:TakeState
        Writes   = @($global:TakeState.Calls | Where-Object { $_.Method -ne 'GET' })
        Summary  = @($run.Log | Where-Object { $_ -like 'Read *' }) | Select-Object -Last 1
    }
}

# The read job's run against the repository TakeState holds, writing into a folder of its own, which the caller removes:
# what it printed, its exit code, the takes it listed, the folder, and the calls it made that weren't reads.
function Invoke-Exporter {
    param([AllowEmptyString()] [string] $Token = 'a-token')

    $exporterOutput = New-TestFolder -Purpose 'sources'

    try {
        $run = Invoke-TestScript -Token $Token -Script { & $exportScript -Owner 'sample-org' -AppSlug 'sample-taker' -OutputPath $exporterOutput }
    }
    catch {
        Remove-Item -LiteralPath $exporterOutput -Recurse -Force -ErrorAction SilentlyContinue
        throw
    }

    $takesFile = Join-Path $exporterOutput 'takes.json'
    $takes = $null

    if (Test-Path -LiteralPath $takesFile) {
        $takes = @(Get-Content -Raw -LiteralPath $takesFile | ConvertFrom-Json | ForEach-Object { $_ })
    }

    [pscustomobject]@{
        Log        = $run.Log
        ExitCode   = $run.ExitCode
        Takes      = $takes
        OutputPath = $exporterOutput
        Writes     = @($global:TakeState.Calls | Where-Object { $_.Method -ne 'GET' })
    }
}

# A source folder, as Export-SdkSource.ps1 writes it, of the takes given: each one's Repository, DevCommit, Pinned,
# Version and PinFiles, and its Files, by their paths, in its archive below a folder named for its repository.
function New-TestSource {
    param([Parameter(Mandatory)] [hashtable[]] $Take)

    $folder = New-TestFolder -Purpose 'sources'
    $takes = for ($index = 0; $index -lt $Take.Count; $index++) {
        $entry = $Take[$index]
        $repository = if ($entry.Contains('Repository')) { $entry.Repository } else { 'sample-org/Hidden.App' }
        New-TestArchive -Path (Join-Path $folder "$($index + 1).zip") -Folder "$($repository.Replace('/', '-'))-0123456" -File $entry.Files
        [ordered]@{
            repository = $repository
            devCommit  = $(if ($entry.Contains('DevCommit')) { $entry.DevCommit } else { 'dev0' })
            pinned     = $(if ($entry.Contains('Pinned')) { $entry.Pinned } else { '11.0.100' })
            version    = $(if ($entry.Contains('Version')) { $entry.Version } else { '11.0.102' })
            pinFiles   = @(if ($entry.Contains('PinFiles')) { $entry.PinFiles } else { 'global.json' })
            folder     = "$($index + 1)"
        }
    }
    [System.IO.File]::WriteAllText((Join-Path $folder 'takes.json'), (ConvertTo-Json -InputObject @($takes) -Depth 4))
    $folder
}

# The dotnet command of a restore over the source folder RestoreState names. Its --version gives the SDK the global.json
# nearest above its folder pins, or the newest installed where none pins one, and fails for an SDK RestoreState doesn't
# install. Its restore writes each of RestoreState's Moves, by the take's folder and the path in the repository, below
# the take it runs in, and fails in RestoreState's FailingTake. Each call is recorded with the take's folder and the
# folder in the repository it ran in.
$restoreDotnet = {
    $state = $global:RestoreState
    $location = (Get-Location).ProviderPath
    $takeFolder = ([System.IO.Path]::GetRelativePath($state.SourcePath, $location).Replace('\', '/') -split '/')[0]
    $sourceRoot = Join-Path $state.SourcePath $takeFolder 'source'
    $inRepository = [System.IO.Path]::GetRelativePath($sourceRoot, $location).Replace('\', '/')
    $state.Calls.Add("$($takeFolder):$inRepository> $($args -join ' ')")

    if ($args[0] -ceq '--version') {
        $pin = $null

        for ($current = $location; ; $current = Split-Path -Parent $current) {
            if (Test-Path -LiteralPath (Join-Path $current 'global.json')) { $pin = Get-SdkPin -Text ([System.IO.File]::ReadAllText((Join-Path $current 'global.json'))); break }
            if ($current.Length -le $sourceRoot.Length) { break }
        }

        $resolved = if ($pin) { $pin } else { @($state.Installed)[-1] }
        $global:LASTEXITCODE = if (@($state.Installed) -ccontains $resolved) { 0 } else { 1 }
        return $(if ($global:LASTEXITCODE -eq 0) { $resolved } else { "A compatible .NET SDK was not found. Requested SDK version: $resolved" })
    }

    foreach ($path in $state.Moves.Keys) {
        if ($path.StartsWith("$takeFolder/")) {
            [System.IO.File]::WriteAllText((Join-Path $sourceRoot $path.Substring($takeFolder.Length + 1)), $state.Moves[$path])
        }
    }

    $global:LASTEXITCODE = if ($state.FailingTake -ceq $takeFolder) { 1 } else { 0 }
}

# The restore job's run over a source folder, without a token unless one is given, writing into a folder of its own,
# beside a dotnet command that installs the SDKs given and moves the lock files given, as the dotnet stand-in does: what
# it printed, its exit code, the takes it restored, the lock files it saved, by the take's folder and their paths, with
# their texts, the dotnet calls it made, and the restore's folder. The source folder is removed, and so is the restore's
# folder unless KeepOutput is set, when the caller removes it.
function Invoke-Restorer {
    param(
        [Parameter(Mandatory)] [string] $SourcePath,
        [System.Collections.IDictionary] $Moves = @{},
        [string] $FailingTake = '',
        [string[]] $Installed = @('11.0.102'),
        [AllowEmptyString()] [string] $Token = '',
        [switch] $KeepOutput
    )

    $restorerOutput = New-TestFolder -Purpose 'locks'
    $global:RestoreState = @{ SourcePath = $SourcePath; Moves = $Moves; FailingTake = $FailingTake; Installed = $Installed; Calls = [System.Collections.Generic.List[string]]::new() }
    $null = New-Item -Path Function:\global:dotnet -Value $restoreDotnet -Force

    try {
        $run = Invoke-TestScript -Token $Token -Script { & $restoreScript -SourcePath $SourcePath -OutputPath $restorerOutput }
        $restoredFile = Join-Path $restorerOutput 'restored.json'
        $restored = $null
        $saved = [ordered]@{}

        if (Test-Path -LiteralPath $restoredFile) {
            $restored = @(Get-Content -Raw -LiteralPath $restoredFile | ConvertFrom-Json | ForEach-Object { $_ })
        }

        foreach ($file in Get-ChildItem -LiteralPath $restorerOutput -Recurse -File -Force | Where-Object { $_.Name -cne 'restored.json' } | Sort-Object -Property FullName) {
            $saved[[System.IO.Path]::GetRelativePath($restorerOutput, $file.FullName).Replace('\', '/')] = [System.IO.File]::ReadAllText($file.FullName)
        }

        [pscustomobject]@{
            Log      = $run.Log
            ExitCode = $run.ExitCode
            Restored = $restored
            Saved      = $saved
            Calls      = @($global:RestoreState.Calls)
            OutputPath = $restorerOutput
        }
    }
    finally {
        Remove-Item -Path Function:\dotnet -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $SourcePath -Recurse -Force -ErrorAction SilentlyContinue
        if (-not $KeepOutput) { Remove-Item -LiteralPath $restorerOutput -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

$cases = [ordered]@{
    'a global.json''s SDK pin is read, and one that isn''t an SDK version is refused' = {
        if ((Get-SdkPin -Text $pinnedJson) -cne '11.0.100') { 'the pin wasn''t read' }
        if ((Get-SdkPin -Text "$([char] 0xFEFF){ // the SDK`n `"sdk`": { `"version`": `"11.0.100-rc.3.26522.148`" } }") -cne '11.0.100-rc.3.26522.148') { 'a preview pin, with a byte-order mark and a comment, wasn''t read' }
        if ($null -ne (Get-SdkPin -Text '{ "test": { "runner": "Microsoft.Testing.Platform" } }')) { 'a global.json pinning no SDK gave a pin' }
        if ($null -ne (Get-SdkPin -Text '')) { 'an empty global.json gave a pin' }

        try {
            $null = Get-SdkPin -Text '{ "sdk": { "version": "11.0" } }'
            'a pin that isn''t an SDK version was read'
        }
        catch {
            if ($_.Exception.Message -notmatch '11\.0') { "the refusal didn't name the pin: $($_.Exception.Message)" }
        }
    }

    'the global.json files that pin a released SDK are found together, and pins that differ are refused' = {
        $preview = $pinnedJson.Replace('11.0.100', '11.0.100-rc.3.26522.148')
        $noSdk = '{ "test": { "runner": "Microsoft.Testing.Platform" } }'
        $set = Get-SdkPinSet -File @(
            [pscustomobject]@{ Path = 'global.json'; Text = $pinnedJson }
            [pscustomobject]@{ Path = 'samples/global.json'; Text = $preview }
            [pscustomobject]@{ Path = 'tests/global.json'; Text = $noSdk }
            [pscustomobject]@{ Path = 'nuget/global.json'; Text = $pinnedJson }
        )

        if ($null -ne (Get-SdkPinSet -File @())) { 'no global.json gave a pin' }
        if ($null -ne (Get-SdkPinSet -File @([pscustomobject]@{ Path = 'global.json'; Text = $preview }))) { 'a preview''s pin was taken as released' }
        if (-not $set -or $set.Pinned -cne '11.0.100' -or (@($set.Files.Path) -join ',') -cne 'global.json,nuget/global.json') {
            "the files pinning a released SDK read as $(if ($set) { "$($set.Pinned) in $(@($set.Files.Path) -join ', ')" } else { 'none' })"
        }

        try {
            $null = Get-SdkPinSet -File @(
                [pscustomobject]@{ Path = 'global.json'; Text = $pinnedJson }
                [pscustomobject]@{ Path = 'nuget/global.json'; Text = $pinnedJson.Replace('11.0.100', '11.0.101') }
            )
            'files pinning different released SDKs were taken together'
        }
        catch {
            if ($_.Exception.Message -notmatch 'different released SDKs, 11\.0\.100, 11\.0\.101') { "the refusal didn't name the pins: $($_.Exception.Message)" }
        }
    }

    'a file naming the SDK''s image at a fixed patch is found, and one whose tag is a build argument or a band isn''t' = {
        $files = @(
            [pscustomobject]@{ Path = 'Dockerfile'; Text = "FROM mcr.microsoft.com/dotnet/sdk:11.0.100 AS build`nFROM mcr.microsoft.com/dotnet/aspnet:11.0.0" }
            [pscustomobject]@{ Path = 'src/Api/Dockerfile'; Text = "ARG SDK_VERSION`nFROM mcr.microsoft.com/dotnet/sdk:`${SDK_VERSION} AS build" }
            [pscustomobject]@{ Path = 'compose.yaml'; Text = "services:`n  build:`n    image: mcr.microsoft.com/dotnet/sdk:11.0.100-noble" }
            [pscustomobject]@{ Path = 'tools/Dockerfile.ci'; Text = 'FROM mcr.microsoft.com/dotnet/sdk:11.0' }
            [pscustomobject]@{ Path = '.devcontainer/devcontainer.json'; Text = '{ "image": "mcr.microsoft.com/dotnet/nightly/sdk:11.0.100" }' }
            [pscustomobject]@{ Path = 'runtime/Dockerfile'; Text = 'FROM mcr.microsoft.com/dotnet/aspnet:11.0.1' }
        )
        $found = @(Get-SdkImagePin -File $files | ForEach-Object { $_.Path }) -join ','

        if ($found -cne 'Dockerfile,compose.yaml,.devcontainer/devcontainer.json') { "the files naming the SDK's image at a fixed patch read as $found" }
        if (@(Get-SdkImagePin -File @()).Count -ne 0) { 'no file gave an image pin' }
    }

    'a feed''s SDKs are read from each release' = {
        $feed = [pscustomobject]@{ releases = @(
                [pscustomobject]@{ sdk = [pscustomobject]@{ version = '11.0.101' }; sdks = @([pscustomobject]@{ version = '11.0.101' }, [pscustomobject]@{ version = '11.0.200' }) }
                [pscustomobject]@{ sdk = [pscustomobject]@{ version = '11.0.100' } }
            )
        }
        $versions = @(Get-FeedSdkVersion -Feed $feed)

        if (($versions -join ',') -cne '11.0.100,11.0.101,11.0.200') { "the feed's SDKs read as $($versions -join ', ')" }
    }

    'the newest released patch of the pinned feature band is the one taken' = {
        $available = @('11.0.100', '11.0.101', '11.0.102', '11.0.200', '11.0.103-rc.1.26600.1', '12.0.100', '10.0.105')
        $pins = @(
            @{ Pinned = '11.0.100'; Taken = '11.0.102' }
            @{ Pinned = '11.0.102'; Taken = $null }
            @{ Pinned = '11.0.205'; Taken = $null }
            @{ Pinned = '11.0.100-rc.3.26522.148'; Taken = $null }
        )

        foreach ($case in $pins) {
            $taken = Select-SdkPatch -Pinned $case.Pinned -Available $available
            if ($taken -cne $case.Taken) { "a pin of $($case.Pinned) took $(if ($taken) { $taken } else { 'nothing' }), where $(if ($case.Taken) { $case.Taken } else { 'nothing' }) was due" }
        }

        if ((Select-SdkPatch -Pinned '11.0.204' -Available @('11.0.203', '11.0.206', '11.0.301')) -cne '11.0.206') { 'the second feature band''s patch wasn''t taken' }
    }

    'the SDK pin moves alone, its layout and line endings kept' = {
        $moved = Set-SdkPin -Text "$([char] 0xFEFF)$pinnedJson" -Version '11.0.102'

        if ($moved -cne "$([char] 0xFEFF)$($pinnedJson.Replace('11.0.100', '11.0.102'))") { "the pin moved to text of its own: $moved" }

        try {
            $null = Set-SdkPin -Text '{ "sdk": { "version": "11.0.100" }, "tool": { "version": "11.0.100" } }' -Version '11.0.102'
            'a pin given twice was moved'
        }
        catch {
            if ($_.Exception.Message -notmatch 'can''t be told') { "the refusal didn't say the pin can't be told apart: $($_.Exception.Message)" }
        }
    }

    'a take''s next step follows from its branch and the full workflow''s run there' = {
        $recent = $now.AddMinutes(-10)
        $old = $now.AddHours(-2)
        $steps = @(
            @{ Step = 'Start'; Arguments = @{ BranchExists = $false } }
            @{ Step = 'NotOwn'; Arguments = @{ BranchExists = $true; IsOwnBranch = $false; HoldsDev = $true } }
            @{ Step = 'Rebuild'; Arguments = @{ BranchExists = $true; IsOwnBranch = $true; HoldsDev = $false; Run = [pscustomobject]@{ status = 'completed'; conclusion = 'success' } } }
            @{ Step = 'Wait'; Arguments = @{ BranchExists = $true; IsOwnBranch = $true; HoldsDev = $true; CommittedAt = $recent } }
            @{ Step = 'NeverStarted'; Arguments = @{ BranchExists = $true; IsOwnBranch = $true; HoldsDev = $true; CommittedAt = $old } }
            @{ Step = 'Wait'; Arguments = @{ BranchExists = $true; IsOwnBranch = $true; HoldsDev = $true; Run = [pscustomobject]@{ status = 'in_progress'; conclusion = $null }; CommittedAt = $old } }
            @{ Step = 'Land'; Arguments = @{ BranchExists = $true; IsOwnBranch = $true; HoldsDev = $true; Run = [pscustomobject]@{ status = 'completed'; conclusion = 'success' } } }
            @{ Step = 'Failed'; Arguments = @{ BranchExists = $true; IsOwnBranch = $true; HoldsDev = $true; Run = [pscustomobject]@{ status = 'completed'; conclusion = 'cancelled' } } }
            @{ Step = 'Failed'; Arguments = @{ BranchExists = $true; IsOwnBranch = $true; HoldsDev = $true; Run = [pscustomobject]@{ status = 'completed'; conclusion = 'failure' } } }
            @{ Step = 'Rebuild'; Arguments = @{ BranchExists = $true; IsOwnBranch = $true; HoldsDev = $false; Run = [pscustomobject]@{ status = 'completed'; conclusion = 'failure' } } }
        )

        foreach ($case in $steps) {
            $arguments = $case.Arguments
            $step = Get-SdkTakeStep @arguments -Now $now
            if ($step -cne $case.Step) { "a branch as $(($arguments.Keys | Sort-Object | ForEach-Object { "$_=$($arguments[$_])" }) -join ', ') gave $step, where $($case.Step) was due" }
        }
    }

    'the taker takes a newer patch through its integration branch, lands it once the full workflow passes, and removes the branch it superseded, never one whose name holds no released version' = {
        $result = Invoke-Taker -Branches @{ 'integration/sdk-11.0.101' = 'old1'; 'integration/sdk-trial' = 'old1' } -Commits @{ 'old1' = @{ Author = $bot; Parents = @('dev-1'); Date = [datetimeoffset]::UtcNow.AddDays(-30).ToString('o') } } `
            -RunStates 'none', 'in_progress', 'success'
        $tree = @($result.Writes | Where-Object { $_.Path -like '*/git/trees' }) | Select-Object -First 1
        $commit = @($result.Writes | Where-Object { $_.Path -like '*/git/commits' }) | Select-Object -First 1
        $created = @($result.Writes | Where-Object { $_.Method -eq 'POST' -and $_.Path -like '*/git/refs' }) | Select-Object -First 1
        $landed = @($result.Writes | Where-Object { $_.Method -eq 'PATCH' -and $_.Path -like '*/git/refs/heads/dev' }) | Select-Object -First 1
        $removed = @($result.Writes | Where-Object { $_.Method -eq 'DELETE' } | ForEach-Object { $_.Path -replace '^.*/git/refs/heads/', '' })

        if ($result.ExitCode -ne 0) { "the taker failed: $($result.Log -join ' | ')" }
        if (@($global:TakeFeedAsked | Where-Object { $_ -cne 'https://builds.dotnet.microsoft.com/dotnet/release-metadata/11.0/releases.json' }).Count -gt 0) { "the feed was read from $($global:TakeFeedAsked -join ', ')" }
        if (-not $tree -or $tree.Body['tree'][0]['path'] -cne 'global.json' -or $tree.Body['tree'][0]['content'] -cne $pinnedJson.Replace('11.0.100', '11.0.102') -or $tree.Body['base_tree'] -cne 'tree-dev0') {
            'the commit''s tree didn''t move global.json''s pin alone, on dev''s tree'
        }
        if (-not $commit -or $commit.Body['message'] -cne 'build: take the .NET SDK 11.0.102' -or (@($commit.Body['parents']) -join ',') -cne 'dev0') { 'the commit wasn''t made on dev''s tip with its message' }
        if (-not $created -or $created.Body['ref'] -cne 'refs/heads/integration/sdk-11.0.102' -or $created.Body['sha'] -cne 'take1') { 'the integration branch wasn''t created at the commit' }
        if (-not $landed -or $landed.Body['sha'] -cne 'take1' -or $landed.Body['force']) { 'dev wasn''t fast-forwarded to the commit' }
        if ($result.State.Dev -cne 'take1') { "dev is at $($result.State.Dev)" }
        if ((($removed | Sort-Object) -join ',') -cne 'integration/sdk-11.0.101,integration/sdk-11.0.102') { "the branches removed were $($removed -join ', ')" }
        if ($result.Summary -cne 'Read 1 repository: 1 commit made, 1 landed, 0 still running, 0 failed, 0 taken by hand.') { "the summary read: $($result.Summary)" }
        if (@($result.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the log named the repository' }
    }

    'the taker moves the pin in every global.json on dev that pins it, at any depth, and fails where the pins differ' = {
        $preview = $pinnedJson.Replace('11.0.100', '11.0.100-rc.3.26522.148')
        $moved = $pinnedJson.Replace('11.0.100', '11.0.102')
        $nested = Invoke-Taker -GlobalJson $null -OtherFiles @{ 'nuget/global.json' = $pinnedJson; 'samples/preview/global.json' = $preview; 'tests/global.json' = '{ "test": {} }' }
        $both = Invoke-Taker -OtherFiles @{ 'nuget/global.json' = $pinnedJson }
        $differ = Invoke-Taker -OtherFiles @{ 'nuget/global.json' = $pinnedJson.Replace('11.0.100', '11.0.101') }
        $truncated = Invoke-Taker -Truncated $true
        $treeOf = { param($Result) @(@($Result.Writes | Where-Object { $_.Path -like '*/git/trees' }) | Select-Object -First 1 | ForEach-Object { $_.Body['tree'] }) }

        $entries = & $treeOf $nested
        if ($nested.ExitCode -ne 0 -or $nested.State.Dev -cne 'take1') { "a pin below the root wasn't taken: $($nested.Log -join ' | ')" }
        if ((@($entries | ForEach-Object { $_['path'] }) -join ',') -cne 'nuget/global.json' -or @($entries | Where-Object { $_['content'] -cne $moved }).Count -gt 0) {
            "the commit for a pin below the root changed $(@($entries | ForEach-Object { $_['path'] }) -join ', ')"
        }

        $entries = & $treeOf $both
        if ((@($entries | ForEach-Object { $_['path'] }) -join ',') -cne 'global.json,nuget/global.json' -or @($entries | Where-Object { $_['content'] -cne $moved }).Count -gt 0) {
            "the commit for two files pinning the SDK changed $(@($entries | ForEach-Object { $_['path'] }) -join ', ')"
        }

        if ($differ.ExitCode -eq 0 -or $differ.Writes.Count -ne 0 -or $differ.Summary -notmatch '1 unread') { "files pinning different SDKs didn't fail the take: $($differ.Summary)" }
        if (-not ($differ.Log -match 'different released SDKs')) { "the failure wasn't told: $($differ.Log -join ' | ')" }
        if (@($differ.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the failure named the repository' }
        if ($truncated.ExitCode -eq 0 -or $truncated.Writes.Count -ne 0) { "a tree GitHub couldn't list whole didn't fail the take: $($truncated.Summary)" }
    }

    'the taker fails a take a file naming the SDK''s image at a fixed patch would leave behind, and takes one reading the tag from global.json' = {
        $fixed = Invoke-Taker -OtherFiles @{ 'deploy/Dockerfile' = 'FROM mcr.microsoft.com/dotnet/sdk:11.0.100 AS build' }
        $argument = Invoke-Taker -OtherFiles @{
            'Dockerfile'    = "ARG SDK_VERSION`nFROM mcr.microsoft.com/dotnet/sdk:`${SDK_VERSION} AS build"
            'docs/build.md' = 'The image builds from mcr.microsoft.com/dotnet/sdk:11.0.100.'
        }

        if ($fixed.ExitCode -eq 0 -or $fixed.Writes.Count -ne 0 -or $fixed.Summary -notmatch '1 unread') { "a fixed image pin didn't fail the take: $($fixed.Summary)" }
        if (-not ($fixed.Log -match '1 file names the SDK''s image, mcr\.microsoft\.com/dotnet/sdk, at a fixed patch, which a take of 11\.0\.102')) {
            "the failure wasn't told: $($fixed.Log -join ' | ')"
        }
        if (@($fixed.Log | Where-Object { $_ -match 'Hidden|deploy/' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the failure named the repository or the file' }
        if ($argument.ExitCode -ne 0 -or $argument.State.Dev -cne 'take1') { "an image reading its tag from global.json held the take: $($argument.Log -join ' | ')" }
    }

    'the taker reads a repository only where its dev-workflows.json on dev enables it, and fails one whose opt-in it can''t read or that has no dev' = {
        $reads = { param($Result) @($Result.State.Calls | Where-Object { $_.Path -notlike 'installation/*' -and $_.Path -notlike '*/branches/dev' -and $_.Path -notlike '*/contents/dev-workflows.json*' }).Count + $global:TakeFeedAsked.Count }
        $absent = Invoke-Taker -OptIn 'none'
        $absentReads = & $reads $absent
        $watcherOnly = Invoke-Taker -OptIn 'watcher'
        $watcherOnlyReads = & $reads $watcherOnly
        $unreadable = Invoke-Taker -OptIn 'unreadable'
        $noDev = Invoke-Taker -OptIn 'no-dev'
        $present = Invoke-Taker

        if ($absent.ExitCode -ne 0 -or $absent.Summary -notlike 'Read 0 repositories:*' -or $absent.Writes.Count -ne 0) { "a repository without the file was taken: $($absent.Summary)" }
        if ($absentReads -gt 0) { "the taker read $absentReads more things of a repository without the file" }
        if ($watcherOnly.ExitCode -ne 0 -or $watcherOnly.Summary -notlike 'Read 0 repositories:*' -or $watcherOnly.Writes.Count -ne 0 -or $watcherOnlyReads -gt 0) { "a repository whose file enables the watcher alone was read or taken: $($watcherOnly.Summary)" }
        if ($noDev.ExitCode -eq 0 -or $noDev.Summary -notmatch '^Read 0 repositories:.*1 unread' -or -not ($noDev.Log -match '^A repository''s opt-in couldn''t be read: <repository>''s dev-workflows\.json enables sdkTaker, and the repository has no dev to take into\.$')) { "a repository enabling the taker without dev didn't fail the run: $($noDev.Summary) | $($noDev.Log -join ' | ')" }
        if ($unreadable.ExitCode -eq 0 -or $unreadable.Summary -notmatch '^Read 0 repositories:.*1 unread') { "an opt-in it couldn't read didn't fail the run: $($unreadable.Summary)" }
        if (-not ($unreadable.Log -match '^A repository''s opt-in couldn''t be read: .*HTTP 403')) { "the unreadable opt-in wasn't told: $($unreadable.Log -join ' | ')" }
        if (@($unreadable.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the failure named the repository' }
        if ($present.ExitCode -ne 0 -or $present.Summary -notlike 'Read 1 repository:*' -or $present.State.Dev -cne 'take1') { "a repository holding the file wasn't taken: $($present.Summary)" }
    }

    'the App''s token is signed by its key, and its owners are the accounts of its installations that aren''t suspended' = {
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $decode = {
            param($Part)
            $padded = $Part.Replace('-', '+').Replace('_', '/')
            [Convert]::FromBase64String($padded + ('=' * ((4 - $padded.Length % 4) % 4)))
        }

        try {
            $parts = (New-AppJwt -ClientId 'Iv-sample' -PrivateKey $rsa.ExportRSAPrivateKeyPem() -Now $now).Split('.')
            $header = [System.Text.Encoding]::UTF8.GetString((& $decode $parts[0])) | ConvertFrom-Json
            $claims = [System.Text.Encoding]::UTF8.GetString((& $decode $parts[1])) | ConvertFrom-Json
            $verified = $rsa.VerifyData([System.Text.Encoding]::UTF8.GetBytes("$($parts[0]).$($parts[1])"), (& $decode $parts[2]),
                [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        }
        finally {
            $rsa.Dispose()
        }

        $installations = @(
            [pscustomobject]@{ account = [pscustomobject]@{ login = 'sample-org' }; suspended_at = $null }
            [pscustomobject]@{ account = [pscustomobject]@{ login = 'paused-org' }; suspended_at = '2026-12-01T00:00:00Z' }
            [pscustomobject]@{ account = [pscustomobject]@{ login = 'first-org' }; suspended_at = $null }
            [pscustomobject]@{ account = [pscustomobject]@{ login = 'sample-org' }; suspended_at = $null }
            $null
        )
        $owners = @(Select-TakerOwner -Installation $installations)

        if ($parts.Count -ne 3 -or -not $verified -or $header.alg -cne 'RS256') { 'the token isn''t signed by the App''s key with RS256' }
        if ($claims.iss -cne 'Iv-sample' -or $claims.iat -ne ($now.ToUnixTimeSeconds() - 60) -or ($claims.exp - $claims.iat) -ne 600) {
            "the token's claims are $($claims | ConvertTo-Json -Compress)"
        }
        if (($owners -join ',') -cne 'first-org,sample-org') { "the owners are '$($owners -join ',')'" }
        if (@(Select-TakerOwner -Installation @()).Count -ne 0) { 'an App with no installation gave an owner' }
    }

    'the dispatch job starts a run for each owner, with the reason and the owner as its inputs, goes on past an owner whose run doesn''t start, names no owner, and runs on nothing without a token or for an empty owner' = {
        $dispatchScript = Join-Path $root 'automation' 'taker' 'Start-OwnerTake.ps1'
        $dispatch = { try { & $dispatchScript -Workflow take-sdk.yml; 'Finished' } catch { "Failed: $($_.Exception.Message)" } }
        $saved = @{}
        foreach ($name in 'GITHUB_REF_NAME', 'TAKER_OWNERS', 'TAKER_REASON') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }

        try {
            $env:GITHUB_REF_NAME = 'main'
            $env:TAKER_REASON = 'The daily take of SDK patches'
            $env:TAKER_OWNERS = '["first-org","refused-org","last-org"]'
            Set-TakeState
            $run = Invoke-TestScript -Script $dispatch
            $dispatched = @($global:TakeState.Calls)
            $env:TAKER_OWNERS = '["only-org"]'
            Set-TakeState
            $single = Invoke-TestScript -Script $dispatch
            Set-TakeState
            $tokenless = Invoke-TestScript -Token '' -Script $dispatch
            $tokenlessCalls = $global:TakeState.Calls.Count
            $env:TAKER_OWNERS = '["first-org",""]'
            Set-TakeState
            $empty = Invoke-TestScript -Script $dispatch
            $emptyCalls = $global:TakeState.Calls.Count
        }
        finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value)) }
        }

        $owners = @($dispatched | ForEach-Object { $_.Body['inputs']['owner'] })
        if (($owners -join ',') -cne 'first-org,refused-org,last-org') { "the runs were dispatched for '$($owners -join ',')'" }
        if (@($dispatched | Where-Object { $_.Method -cne 'POST' -or $_.Path -cne 'repos/sample-org/automation/actions/workflows/take-sdk.yml/dispatches' -or $_.Body['ref'] -cne 'main' -or $_.Body['inputs']['reason'] -cne 'The daily take of SDK patches' }).Count -gt 0) { "a dispatch wasn't of take-sdk.yml at main with the run's reason: $($dispatched | ConvertTo-Json -Depth 5 -Compress)" }
        if ($run.Log -notcontains 'Started 2 runs of 3 owners.') { "the job printed '$($run.Log -join ' | ')'" }
        if (($run.Log | Select-Object -Last 1) -notmatch '^Failed: The run of 1 of 3 owners didn''t start: owner 2: ') { "an owner whose run didn't start wasn't failed by its number: $($run.Log -join ' | ')" }
        if (($run.Log -join ' ') -match 'first-org|refused-org|last-org') { "the job named an owner: $($run.Log -join ' | ')" }
        if ($single.Log -notcontains 'Started 1 run of 1 owner.' -or ($single.Log | Select-Object -Last 1) -cne 'Finished') { "one owner's dispatch printed '$($single.Log -join ' | ')'" }
        if (($tokenless.Log | Select-Object -Last 1) -notmatch '^Failed: GH_TOKEN is empty' -or $tokenlessCalls -gt 0) { "without a token, the job ran: $($tokenless.Log -join ' | ')" }
        if (($empty.Log | Select-Object -Last 1) -notmatch '^Failed: TAKER_OWNERS holds an empty owner' -or $emptyCalls -gt 0) { "given an empty owner, the job ran: $($empty.Log -join ' | ')" }
    }
    'the taker''s workflow takes each owner''s patches in a run of its own, and only its dispatch job may write, to start those runs' = {
        $text = [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' 'take-sdk.yml'))
        $jobs = [ordered]@{}

        foreach ($match in [regex]::Matches($text.Substring($text.IndexOf("`njobs:`n")), '(?ms)^  (?<name>[a-z-]+):\n(?<body>.*?)(?=^  [a-z-]+:\n|\z)')) {
            $jobs[$match.Groups['name'].Value] = $match.Groups['body'].Value
        }

        if (($jobs.Keys -join ',') -cne 'owners,dispatch,read,restore,take') { "the jobs are '$($jobs.Keys -join ',')'" }
        if ($text -match 'matrix') { 'a job runs a matrix, which keeps several owners'' work in one run' }
        if ($text -notmatch '(?m)^permissions: \{\}$') { 'the workflow''s token doesn''t default to reading nothing' }
        if ([regex]::Matches($text, '(?m)^\s+permissions:').Count -ne 1 -or $jobs['dispatch'] -notmatch '(?m)^    permissions:\n      actions: write\n    steps:') { 'a job other than the dispatch job asks for permissions, or the dispatch job asks for more than to start runs' }
        if ($jobs['owners'] -notmatch '(?m)^    if: \$\{\{ !inputs\.owner && ') { 'the owners job runs in an owner''s run' }
        if ($jobs['dispatch'] -notmatch '(?m)^    needs: owners$') { 'the dispatch job doesn''t take the owners job''s list' }

        foreach ($name in 'read', 'restore', 'take') {
            if ($jobs[$name] -notmatch '(?m)^    if: \$\{\{ (!cancelled\(\) && )?inputs\.owner && ') { "the $name job runs in a run started without an owner" }
            if ($jobs[$name] -match 'needs\.owners|matrix\.') { "the $name job takes its owner from elsewhere than the run's input" }
        }

        if ($text -notmatch '(?m)^  group: \$\{\{ github\.workflow \}\}-\$\{\{ inputs\.owner \|\| ''owners'' \}\}$') { 'the runs don''t wait for each other by owner' }
    }
    'the owners job writes the App''s owners as a JSON list, reading every page of its installations, and runs on nothing without its key' = {
        $ownerScript = Join-Path $root 'automation' 'taker' 'Get-TakerOwner.ps1'
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $pem = $rsa.ExportRSAPrivateKeyPem()
        $rsa.Dispose()
        $firstPage = @(for ($index = 1; $index -le 100; $index++) {
                [pscustomobject]@{ account = [pscustomobject]@{ login = "org$($index % 3)" }; suspended_at = $null }
            })
        $firstPage[0] = [pscustomobject]@{ account = [pscustomobject]@{ login = 'paused-org' }; suspended_at = '2026-12-01T00:00:00Z' }
        $global:TakeInstallations = @(, $firstPage) + @(, @([pscustomobject]@{ account = [pscustomobject]@{ login = 'last-org' }; suspended_at = $null }))
        $global:TakeInstallationCalls = [System.Collections.Generic.List[object]]::new()
        $output = Join-Path $root '.sandbox' "taker-owners-$([guid]::NewGuid().ToString('N')).txt"
        $saved = @{}
        foreach ($name in 'TAKER_CLIENT_ID', 'TAKER_PRIVATE_KEY', 'GITHUB_OUTPUT') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }

        try {
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $output)
            $env:TAKER_CLIENT_ID = 'Iv-sample'
            $env:TAKER_PRIVATE_KEY = $pem
            $env:GITHUB_OUTPUT = $output
            $log = @(& $ownerScript *>&1 | ForEach-Object { "$_" })
            $written = [System.IO.File]::ReadAllText($output)
            $callCount = $global:TakeInstallationCalls.Count
            $env:TAKER_PRIVATE_KEY = ''
            $refusal = try { $null = & $ownerScript 6>$null; $null } catch { $_.Exception.Message }
        }
        finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value)) }
            Remove-Item -LiteralPath $output -Force -ErrorAction SilentlyContinue
        }

        if ($written.Trim() -cne 'owners=["last-org","org0","org1","org2"]') { "the job wrote '$($written.Trim())'" }
        if ($callCount -ne 2 -or $global:TakeInstallationCalls[1].Uri -notlike '*per_page=100&page=2') { "the installations were read in $callCount calls" }
        if (@($global:TakeInstallationCalls | Where-Object { $_.Authorization -notmatch '^Bearer [\w-]+\.[\w-]+\.[\w-]+$' }).Count -gt 0) { 'a call wasn''t made as the App' }
        if ($log -notcontains 'The taker''s App is installed on 4 owners.') { "the job printed '$($log -join ' | ')'" }
        if ($refusal -notmatch '^TAKER_PRIVATE_KEY is empty' -or $global:TakeInstallationCalls.Count -ne $callCount) { "without its key, the job ran: $refusal" }
    }

    'the taker makes its commit again on dev''s tip where dev moved, with the lock files a restore of that tip moved, and the run repeats' = {
        $lock = "{`n  `"version`": 2,`n  `"dependencies`": {}`n}`n"
        $result = Invoke-Taker -Branches @{ 'integration/sdk-11.0.102' = 'stale1' } -Commits @{ 'stale1' = @{ Author = $bot; Parents = @('dev-1'); Date = [datetimeoffset]::UtcNow.ToString('o') } } -RunStates 'none', 'success' `
            -Locks 'src/Web/packages.lock.json' -Restore @(@{ Locks = @{ 'src/Web/packages.lock.json' = $lock } })
        $rebuilt = @($result.Writes | Where-Object { $_.Method -eq 'PATCH' -and $_.Path -like '*/git/refs/heads/integration/sdk-11.0.102' }) | Select-Object -First 1
        $tree = @($result.Writes | Where-Object { $_.Path -like '*/git/trees' }) | Select-Object -First 1
        $paths = @(if ($tree) { $tree.Body['tree'] | ForEach-Object { $_['path'] } })

        if ($result.ExitCode -ne 0) { "the taker failed: $($result.Log -join ' | ')" }
        if (($paths -join ',') -cne 'global.json,src/Web/packages.lock.json') { "the commit made again changed $($paths -join ', ')" }
        if (-not $rebuilt -or $rebuilt.Body['sha'] -cne 'take1' -or -not $rebuilt.Body['force']) { 'the branch wasn''t moved to the commit made again' }
        if ($result.State.Dev -cne 'take1') { "dev is at $($result.State.Dev), where the run on the commit made again passed" }
    }

    'the taker''s one commit moves the pin and carries the lock files the restore moved, and lands once the full workflow passes' = {
        $lock = "{`n  `"version`": 2,`n  `"dependencies`": {}`n}`n"
        $result = Invoke-Taker -Locks 'src/Web/packages.lock.json', 'src/Lib/packages.lock.json' -Restore @(@{ Locks = @{ 'src/Web/packages.lock.json' = $lock } }) -RunStates 'none', 'success'
        $commits = @($result.Writes | Where-Object { $_.Path -like '*/git/commits' })
        $tree = @($result.Writes | Where-Object { $_.Path -like '*/git/trees' }) | Select-Object -First 1
        $entries = @(if ($tree) { $tree.Body['tree'] })
        $created = @($result.Writes | Where-Object { $_.Method -eq 'POST' -and $_.Path -like '*/git/refs' }) | Select-Object -First 1

        if ($result.ExitCode -ne 0) { "the taker failed: $($result.Log -join ' | ')" }
        if ($commits.Count -ne 1) { "the taker made $($commits.Count) commits" }
        if ((@($entries | ForEach-Object { $_['path'] }) -join ',') -cne 'global.json,src/Web/packages.lock.json') { "the commit changed $(@($entries | ForEach-Object { $_['path'] }) -join ', ')" }
        if (@($entries | Where-Object { $_['path'] -ceq 'global.json' -and $_['content'] -ceq $pinnedJson.Replace('11.0.100', '11.0.102') }).Count -ne 1) { 'the commit didn''t move the pin' }
        if (@($entries | Where-Object { $_['path'] -ceq 'src/Web/packages.lock.json' -and $_['content'] -ceq $lock -and $_['mode'] -ceq '100644' }).Count -ne 1) { 'the commit didn''t carry the lock file as the restore saved it' }
        if (-not $created -or $created.Body['sha'] -cne 'take1') { 'the integration branch wasn''t created at the commit' }
        if ($result.State.Dev -cne 'take1') { "dev is at $($result.State.Dev), where the run on the commit passed" }
        if (@($result.State.Calls | Where-Object { $_.Path -like '*/artifacts*' }).Count -gt 0 -or $result.State.Downloads.Count -gt 0) { 'the taker read an artifact of the project''s run' }
        if ($result.Summary -cne 'Read 1 repository: 1 commit made, 1 landed, 0 still running, 0 failed, 0 taken by hand.') { "the summary read: $($result.Summary)" }
    }

    'the taker leaves a take to its next run where no restore of dev''s tip and the version was saved, the restore failed, or dev moved on while the full workflow ran' = {
        foreach ($case in @(
                @{ Name = 'a restore of another dev commit'; Restore = @(@{ DevCommit = 'dev-1' }) }
                @{ Name = 'a restore of another version'; Restore = @(@{ Version = '11.0.101' }) }
                @{ Name = 'a restore of another repository'; Restore = @(@{ Repository = 'sample-org/Other.App' }) }
                @{ Name = 'a failed restore'; Restore = @(@{ Failure = 'dotnet restore exited with 1 for a project.'; Locks = @{ 'src/Web/packages.lock.json' = '{}' } }) }
                @{ Name = 'no restore'; Restore = @() }
            )) {
            $result = Invoke-Taker -Locks 'src/Web/packages.lock.json' -Restore $case.Restore

            if ($result.ExitCode -ne 0 -or $result.Writes.Count -ne 0) { "$($case.Name) made $($result.Writes.Count) writes: $($result.Log -join ' | ')" }
            if ($result.Summary -cne 'Read 1 repository: 0 commits made, 0 landed, 0 still running, 0 failed, 0 taken by hand, 1 not restored.') { "with $($case.Name), the summary read: $($result.Summary)" }
        }

        $moved = Invoke-Taker -RunStates 'none', 'in_progress', 'success' -DevMovesWhileRunning $true
        $commits = @($moved.Writes | Where-Object { $_.Path -like '*/git/commits' })

        if ($moved.ExitCode -ne 0 -or $commits.Count -ne 1) { "where dev moved on, the taker made $($commits.Count) commits: $($moved.Log -join ' | ')" }
        if ($moved.State.Dev -cne 'dev1' -or $moved.State.Branches['integration/sdk-11.0.102'] -cne 'take1') { "where dev moved on, dev is at $($moved.State.Dev)" }
        if ($moved.Summary -cne 'Read 1 repository: 1 commit made, 0 landed, 0 still running, 0 failed, 0 taken by hand, 1 not restored.') { "where dev moved on, the summary read: $($moved.Summary)" }
    }

    'the taker commits nothing from a restore holding anything but dev''s lock files' = {
        $lock = "{ `"version`": 2 }"

        foreach ($case in @(
                @{ Name = 'a file beside the lock'; Restore = @{ Locks = [ordered]@{ 'src/Web/packages.lock.json' = $lock; 'src/Web/Directory.Build.targets' = '<Project />' } } }
                @{ Name = 'a lock file dev doesn''t hold'; Restore = @{ Locks = @{ 'src/New/packages.lock.json' = $lock } } }
                @{ Name = 'a folder that isn''t a take''s'; Restore = @{ Folder = '../elsewhere' } }
            )) {
            $result = Invoke-Taker -Locks 'src/Web/packages.lock.json' -Restore @($case.Restore)

            if ($result.ExitCode -eq 0 -or $result.Writes.Count -ne 0 -or $result.Summary -notmatch '1 unread') { "a restore holding $($case.Name) wasn't refused: $($result.Summary)" }
            if (@($result.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { "the refusal of a restore holding $($case.Name) named the repository" }
        }
    }

    'the read job exports dev''s tip, with the token, for each take that needs a commit, and nothing where none does, writing nothing to GitHub' = {
        $made = { param($Author, $Parent) @{ Author = $Author; Parents = @($Parent); Date = [datetimeoffset]::UtcNow.ToString('o') } }
        $exported = [System.Collections.Generic.List[object]]::new()

        try {
            Set-TakeState -OtherFiles @{ 'nuget/global.json' = $pinnedJson } -Locks 'src/Web/packages.lock.json' -Branches @{ 'integration/sdk-11.0.101' = 'old1' } -Commits @{ 'old1' = (& $made $bot 'dev-1') }
            $start = Invoke-Exporter
            $exported.Add($start)
            $take = @($start.Takes) | Select-Object -First 1
            $archive = Join-Path $start.OutputPath '1.zip'
            $entries = @(if (Test-Path -LiteralPath $archive) {
                    $zip = [System.IO.Compression.ZipFile]::OpenRead($archive)
                    try { $zip.Entries | ForEach-Object { $_.FullName } } finally { $zip.Dispose() }
                })

            if ($start.ExitCode -ne 0 -or @($start.Takes).Count -ne 1) { "a take that needs its first commit wasn't exported: $($start.Log -join ' | ')" }
            if ($take -and ($take.repository -cne 'sample-org/Hidden.App' -or $take.devCommit -cne 'dev0' -or $take.pinned -cne '11.0.100' -or $take.version -cne '11.0.102' -or
                    (@($take.pinFiles) -join ',') -cne 'global.json,nuget/global.json' -or $take.folder -cne '1')) { "the take was listed as $($take | ConvertTo-Json -Compress)" }
            if ($entries -notcontains 'sample-org-Hidden.App-dev0/src/Web/packages.lock.json') { "the archive holds $($entries -join ', ')" }
            if ($global:TakeState.Downloads.Count -ne 1 -or -not $global:TakeState.Downloads[0].Authorized -or $global:TakeState.Downloads[0].Uri -cne 'https://api.github.com/repos/sample-org/Hidden.App/zipball/dev0') { 'dev''s tip wasn''t downloaded once, with the token' }
            if ($start.Writes.Count -ne 0) { "the read job wrote to GitHub: $(@($start.Writes | ForEach-Object { "$($_.Method) $($_.Path)" }) -join ', ')" }
            if (@($start.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the log named the repository' }

            Set-TakeState -Branches @{ 'integration/sdk-11.0.102' = 'stale1' } -Commits @{ 'stale1' = (& $made $bot 'dev-1') }
            $rebuild = Invoke-Exporter
            $exported.Add($rebuild)
            if ($rebuild.ExitCode -ne 0 -or @($rebuild.Takes).Count -ne 1) { "a branch that doesn't hold dev's tip wasn't exported again: $($rebuild.Log -join ' | ')" }

            foreach ($case in @(
                    @{ Name = 'a branch that holds dev''s tip'; State = @{ Branches = @{ 'integration/sdk-11.0.102' = 'take0' }; Commits = @{ 'take0' = (& $made $bot 'dev0') } } }
                    @{ Name = 'a branch made by hand'; State = @{ Branches = @{ 'integration/sdk-11.0.102' = 'hand1' }; Commits = @{ 'hand1' = (& $made 'a-maintainer' 'dev-1') } } }
                    @{ Name = 'the newest patch'; State = @{ GlobalJson = $pinnedJson.Replace('11.0.100', '11.0.102') } }
                    @{ Name = 'an image at a fixed patch'; State = @{ OtherFiles = @{ 'Dockerfile' = 'FROM mcr.microsoft.com/dotnet/sdk:11.0.100' } } }
                    @{ Name = 'no opt-in'; State = @{ OptIn = 'none' } }
                )) {
                $state = $case.State
                Set-TakeState @state
                $result = Invoke-Exporter
                $exported.Add($result)

                if ($result.ExitCode -ne 0 -or $null -eq $result.Takes -or @($result.Takes).Count -ne 0 -or $global:TakeState.Downloads.Count -ne 0) { "$($case.Name) was exported: $($result.Log -join ' | ')" }
                if (@(Get-ChildItem -LiteralPath $result.OutputPath -Filter '*.zip').Count -ne 0) { "$($case.Name) left an archive" }
            }
        }
        finally {
            foreach ($result in $exported) { Remove-Item -LiteralPath $result.OutputPath -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    'the read job fails where dev''s tip can''t be downloaded, listing no take and leaving no archive, and runs on nothing without a token' = {
        Set-TakeState -ArchiveRefused $true
        $refused = Invoke-Exporter

        try {
            if ($refused.ExitCode -eq 0) { 'a download that failed didn''t fail the run' }
            if ($null -eq $refused.Takes -or @($refused.Takes).Count -ne 0) { 'the take whose download failed was listed' }
            if (@(Get-ChildItem -LiteralPath $refused.OutputPath -Filter '*.zip').Count -ne 0) { 'the failed download left an archive' }
            if (-not ($refused.Log -match '^A repository''s source couldn''t be exported: .*404')) { "the failure wasn't told: $($refused.Log -join ' | ')" }
            if (@($refused.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the failure named the repository' }
        }
        finally {
            Remove-Item -LiteralPath $refused.OutputPath -Recurse -Force -ErrorAction SilentlyContinue
        }

        Set-TakeState
        $output = New-TestFolder -Purpose 'sources'

        try {
            $refusal = try { $null = Invoke-TestScript -Token '' -Script { & $exportScript -Owner 'sample-org' -AppSlug 'sample-taker' -OutputPath $output }; $null } catch { $_.Exception.Message }
        }
        finally {
            Remove-Item -LiteralPath $output -Recurse -Force -ErrorAction SilentlyContinue
        }

        if ($refusal -notmatch '^GH_TOKEN holds no token') { "without a token, the read job ran: $refusal" }
        if ($global:TakeState.Calls.Count -gt 0) { "the read job called GitHub $($global:TakeState.Calls.Count) times without a token" }
    }

    'the restore moves the pins, restores each project beside a lock file in its folder with the version taken, evaluating every package afresh, and saves the lock files it moved' = {
        $preview = $pinnedJson.Replace('11.0.100', '11.0.100-rc.3.26522.148')
        $source = New-TestSource -Take @(@{ PinFiles = 'global.json', 'nuget/global.json'; Files = [ordered]@{
                    'global.json'                               = $pinnedJson
                    'nuget/global.json'                         = $pinnedJson
                    'README.md'                                 = 'as committed'
                    'src/Web/Web.csproj'                        = '<Project />'
                    'src/Web/packages.lock.json'                = 'web, as committed'
                    'src/Lib/Lib.fsproj'                        = '<Project />'
                    'src/Lib/packages.lock.json'                = 'lib, as committed'
                    'samples/preview/global.json'               = $preview
                    'samples/preview/Sample/Sample.csproj'      = '<Project />'
                    'samples/preview/Sample/packages.lock.json' = 'sample, as committed'
                }
            })
        $result = Invoke-Restorer -SourcePath $source -Moves @{ '1/src/Web/packages.lock.json' = 'web, moved'; '1/README.md' = 'moved' }
        $restored = @($result.Restored) | Select-Object -First 1
        $expected = @(
            '1:src/Lib> --version'
            '1:src/Lib> restore *source?src?Lib?Lib.fsproj --force-evaluate -p:RestoreLockedMode=false'
            '1:src/Web> --version'
            '1:src/Web> restore *source?src?Web?Web.csproj --force-evaluate -p:RestoreLockedMode=false'
        )
        $calls = @($result.Calls | Sort-Object)

        if ($result.ExitCode -ne 0) { "the restore failed: $($result.Log -join ' | ')" }
        if ($calls.Count -ne $expected.Count -or @(for ($index = 0; $index -lt $calls.Count; $index++) { if ($calls[$index] -notlike $expected[$index]) { $index } }).Count -gt 0) { "dotnet ran as $($calls -join ' | ')" }
        if ((@($result.Saved.Keys) -join ',') -cne '1/src/Web/packages.lock.json' -or $result.Saved['1/src/Web/packages.lock.json'] -cne 'web, moved') { "the restore saved $(@($result.Saved.Keys) -join ', ')" }
        if (@($result.Restored).Count -ne 1 -or $restored.repository -cne 'sample-org/Hidden.App' -or $restored.devCommit -cne 'dev0' -or $restored.version -cne '11.0.102' -or
            $restored.folder -cne '1' -or $null -ne $restored.failure) { "restored.json reads $($result.Restored | ConvertTo-Json -Compress)" }
        if (@($result.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the log named the repository' }
        if ($result.Log -notcontains '::add-mask::sample-org/Hidden.App' -or $result.Log -notcontains '::add-mask::Hidden.App') { 'the repository''s name wasn''t masked' }
    }

    'the restore fails a take whose folder resolves another SDK, whose restore fails, or whose lock file has no one project beside it, and restores the others' = {
        $filesWith = {
            param([System.Collections.IDictionary] $Extra)
            $files = [ordered]@{ 'global.json' = $pinnedJson; 'src/Web/Web.csproj' = '<Project />'; 'src/Web/packages.lock.json' = 'web, as committed' }
            foreach ($path in $Extra.Keys) { $files[$path] = $Extra[$path] }
            $files
        }
        $source = New-TestSource -Take @(
            @{ Repository = 'sample-org/Hidden.App'; Files = (& $filesWith @{}) }
            @{ Repository = 'sample-org/Second.App'; Files = (& $filesWith @{ 'src/Web/Web.Tests.csproj' = '<Project />' }) }
            @{ Repository = 'sample-org/Third.App'; Files = (& $filesWith @{ 'tools/packages.lock.json' = 'tools, as committed' }) }
            @{ Repository = 'sample-org/Fourth.App'; Version = '11.0.103'; Files = (& $filesWith @{}) }
            @{ Repository = 'sample-org/Fifth.App'; Files = (& $filesWith @{}) }
        )
        $result = Invoke-Restorer -SourcePath $source -FailingTake '1' -Moves @{ '1/src/Web/packages.lock.json' = 'one, moved'; '5/src/Web/packages.lock.json' = 'five, moved' }
        $failures = @($result.Restored | ForEach-Object { "$($_.folder): $($_.failure)" })
        $expected = @(
            '1: dotnet restore exited with 1 for a project.'
            '2: A lock file''s folder holds 2 project files, rather than one, *'
            '3: A lock file''s folder holds 0 project files, rather than one, *'
            '4: A project''s folder resolves no SDK, as dotnet --version exited with 1, rather than 11.0.103, *'
            '5: '
        )

        if ($result.ExitCode -eq 0) { 'the failed takes didn''t fail the run' }
        if ($failures.Count -ne $expected.Count -or @(for ($index = 0; $index -lt $failures.Count; $index++) { if ($failures[$index] -notlike $expected[$index]) { $index } }).Count -gt 0) { "the takes ended as $($failures -join ' | ')" }
        if ((@($result.Saved.Keys) -join ',') -cne '5/src/Web/packages.lock.json') { "the restore saved $(@($result.Saved.Keys) -join ', ')" }
        if (@($result.Log | Where-Object { $_ -match 'Hidden|Second|Third|Fourth|Fifth' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the log named a repository' }
    }

    'the restore runs only where no token is in reach' = {
        foreach ($name in 'GH_TOKEN', 'GITHUB_TOKEN') {
            $source = New-TestSource -Take @(@{ Files = [ordered]@{ 'global.json' = $pinnedJson; 'src/Web/Web.csproj' = '<Project />'; 'src/Web/packages.lock.json' = 'web' } })
            $savedToken = [Environment]::GetEnvironmentVariable('GITHUB_TOKEN')

            try {
                if ($name -ceq 'GITHUB_TOKEN') { $env:GITHUB_TOKEN = 'a-token' }
                $refusal = try { $null = Invoke-Restorer -SourcePath $source -Token $(if ($name -ceq 'GH_TOKEN') { 'a-token' } else { '' }); $null } catch { $_.Exception.Message }
            }
            finally {
                $env:GITHUB_TOKEN = $savedToken
            }

            if ($refusal -notmatch "^$name holds a token") { "with $name set, the restore ran: $refusal" }
            if ($global:RestoreState.Calls.Count -gt 0) { "with $name set, dotnet ran $($global:RestoreState.Calls.Count) times" }
            if (Test-Path -LiteralPath $source) { 'the source folder was left' }
        }
    }

    'the read, restore and write jobs hand a take on through their folders alone, and its one commit carries the pin and the moved lock file' = {
        $lock = "{`n  `"version`": 2,`n  `"moved`": true`n}`n"
        Set-TakeState -Locks 'src/Web/packages.lock.json', 'src/Lib/packages.lock.json' -Projects 'src/Web/Web.csproj', 'src/Lib/Lib.csproj' -RunStates 'none', 'success'
        $export = Invoke-Exporter
        $restore = Invoke-Restorer -SourcePath $export.OutputPath -Moves @{ '1/src/Web/packages.lock.json' = $lock } -KeepOutput

        try {
            $take = Invoke-Taker -KeepState -RestoredPath $restore.OutputPath
        }
        finally {
            Remove-Item -LiteralPath $restore.OutputPath -Recurse -Force -ErrorAction SilentlyContinue
        }

        $tree = @($take.Writes | Where-Object { $_.Path -like '*/git/trees' }) | Select-Object -First 1
        $entries = @(if ($tree) { $tree.Body['tree'] })

        if ($export.ExitCode -ne 0 -or $restore.ExitCode -ne 0 -or $take.ExitCode -ne 0) { "a job failed: $(($export.Log + $restore.Log + $take.Log) -join ' | ')" }
        if ((@($entries | ForEach-Object { $_['path'] }) -join ',') -cne 'global.json,src/Web/packages.lock.json' -or
            @($entries | Where-Object { $_['path'] -ceq 'src/Web/packages.lock.json' -and $_['content'] -ceq $lock }).Count -ne 1) { "the commit changed $(@($entries | ForEach-Object { $_['path'] }) -join ', ')" }
        if ($take.State.Dev -cne 'take1') { "dev is at $($take.State.Dev)" }
        if ($take.Summary -cne 'Read 1 repository: 1 commit made, 1 landed, 0 still running, 0 failed, 0 taken by hand.') { "the summary read: $($take.Summary)" }
    }

    'each restore runs in its project''s folder, evaluating every package afresh, and the lock files it moves are saved at their paths in the repository, on an SDK taker''s branch and on any other, one whose name holds no released version included, each said apart' = {
        $workspace = Join-Path $root '.sandbox' "taker-tests-$([guid]::NewGuid().ToString('N'))"
        $repository = Join-Path $workspace 'checkout'
        $saved = "$workspace-saved"
        $outputs = "$workspace-outputs.txt"
        $savedOutput = $env:GITHUB_OUTPUT
        $savedCeiling = $env:GIT_CEILING_DIRECTORIES
        $savedLocation = (Get-Location).ProviderPath
        $env:GIT_CEILING_DIRECTORIES = Join-Path $root '.sandbox'
        $global:SdkLockRoot = $repository
        $global:SdkLockCalls = [System.Collections.Generic.List[string]]::new()
        $global:SdkLockExit = 0
        $global:SdkLockMoves = @{ 'src/Web/packages.lock.json' = 'web, moved'; '.config/packages.lock.json' = 'tools, moved'; 'README.md' = 'moved'; 'new/packages.lock.json' = 'untracked' }

        # The dotnet command, writing each file SdkLockMoves names as a restore would, and recording the folder it ran in.
        function global:dotnet {
            $folder = [System.IO.Path]::GetRelativePath($global:SdkLockRoot, (Get-Location).ProviderPath).Replace('\', '/')
            $global:SdkLockCalls.Add("$folder> $($args -join ' ')")

            foreach ($path in $global:SdkLockMoves.Keys) {
                $full = Join-Path $global:SdkLockRoot $path
                $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $full)
                [System.IO.File]::WriteAllText($full, $global:SdkLockMoves[$path])
            }

            $global:LASTEXITCODE = $global:SdkLockExit
        }

        try {
            foreach ($path in 'src/Web/packages.lock.json', 'src/Lib/Lib.csproj', 'src/Lib/packages.lock.json', '.config/packages.lock.json', 'README.md') {
                $full = Join-Path $repository $path
                $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $full)
                [System.IO.File]::WriteAllText($full, "$path, as committed")
            }

            $null = New-Item -ItemType Directory -Force -Path (Join-Path $workspace 'sibling')
            [System.IO.File]::WriteAllText((Join-Path $workspace 'sibling' 'packages.lock.json'), 'a sibling checkout''s lock')
            $null = git -C $repository init --quiet
            $null = git -C $repository add -A
            $null = git -C $repository -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false commit --quiet -m 'Add the project'
            $env:GITHUB_OUTPUT = $outputs
            $save = Join-Path $root 'actions' 'sdk-locks' 'Save-SdkLock.ps1'
            $refusal = try { $null = & $save -Workspace $workspace -Ref 'refs/heads/integration/sdk-11.0.102' -Restore '.' -Directory $saved 6>$null; $null } catch { $_.Exception.Message }

            if ($refusal -notmatch "isn't a checkout of a repository") { "a workspace that isn't a checkout wasn't refused: $refusal" }
            if ($global:SdkLockCalls.Count -ne 0) { 'a workspace that isn''t a checkout was restored' }

            $refusal = try { $null = & $save -Workspace $workspace -Path 'checkout' -Ref 'refs/heads/integration/sdk-11.0.102' -Restore 'src/Web', 'src/Gone' -Directory $saved 6>$null; $null } catch { $_.Exception.Message }

            if ($refusal -notmatch "src/Gone doesn't exist in the checkout") { "a project that doesn't exist wasn't refused: $refusal" }
            if ($global:SdkLockCalls.Count -ne 0) { "a restore ran before a missing project was refused: $($global:SdkLockCalls -join ' | ')" }

            $failure = try { $null = & $save -Workspace $workspace -Path 'checkout' -Ref 'refs/heads/integration/sdk-11.0.102' -Restore 'src/Web', 'src/Lib/Lib.csproj' -Directory $saved 6>$null; $null } catch { $_.Exception.Message }

            if ($failure) { "the restore in the checkout failed: $failure" }

            $copies = @(if (Test-Path -LiteralPath $saved) { Get-ChildItem -LiteralPath $saved -Recurse -File -Force | ForEach-Object { [System.IO.Path]::GetRelativePath($saved, $_.FullName).Replace('\', '/') } | Sort-Object })
            $written = @(if (Test-Path -LiteralPath $outputs) { Get-Content -LiteralPath $outputs })

            $ran = @($global:SdkLockCalls)
            $restoredWeb = $ran.Count -eq 2 -and $ran[0] -match '^src/Web> restore .+checkout.src.Web --force-evaluate -p:RestoreLockedMode=false$'
            $restoredLib = $ran.Count -eq 2 -and $ran[1] -match '^src/Lib> restore .+checkout.src.Lib.Lib\.csproj --force-evaluate -p:RestoreLockedMode=false$'

            if (-not ($restoredWeb -and $restoredLib)) { "the restores ran as $($ran -join ' | ')" }
            if (($copies -join ',') -cne '.config/packages.lock.json,src/Web/packages.lock.json') { "the files saved were $($copies -join ', ')" }
            if ((Test-Path -LiteralPath (Join-Path $saved 'src/Web/packages.lock.json')) -and [System.IO.File]::ReadAllText((Join-Path $saved 'src/Web/packages.lock.json')) -cne 'web, moved') { 'a saved lock file isn''t as the restore wrote it' }
            if (($written -join '|') -cne "moved=2|files=.config/packages.lock.json, src/Web/packages.lock.json|directory=$saved|taker=true") { "the step's outputs read $($written -join ' | ')" }

            $global:SdkLockCalls.Clear()
            Remove-Item -LiteralPath $outputs -Force -ErrorAction SilentlyContinue
            foreach ($other in 'refs/heads/dev', 'refs/heads/integration/sdk-taker', 'refs/heads/integration/sdk-11.0.102-trial') {
                $null = git -C $repository checkout --quiet -- .
                $null = git -C $repository clean -fdq
                $global:SdkLockCalls.Clear()
                Remove-Item -LiteralPath $outputs -Force -ErrorAction SilentlyContinue
                $failure = try { $null = & $save -Workspace $workspace -Path 'checkout' -Ref $other -Restore 'src/Web' -Directory $saved 6>$null; $null } catch { $_.Exception.Message }

                if ($failure) { "$other's run failed: $failure" }
                $ran = @($global:SdkLockCalls)
                if ($ran.Count -ne 1 -or $ran[0] -notmatch '^src/Web> restore .+checkout.src.Web --force-evaluate -p:RestoreLockedMode=false$') { "$other's restores ran as $($ran -join ' | ')" }
                $otherCopies = @(if (Test-Path -LiteralPath $saved) { Get-ChildItem -LiteralPath $saved -Recurse -File -Force | ForEach-Object { [System.IO.Path]::GetRelativePath($saved, $_.FullName).Replace('\', '/') } | Sort-Object })
                if (($otherCopies -join ',') -cne '.config/packages.lock.json,src/Web/packages.lock.json') { "$other's files saved were $($otherCopies -join ', ')" }
                $otherWritten = @(if (Test-Path -LiteralPath $outputs) { Get-Content -LiteralPath $outputs })
                if (($otherWritten -join '|') -cne "moved=2|files=.config/packages.lock.json, src/Web/packages.lock.json|directory=$saved|taker=false") { "$other's outputs read $($otherWritten -join ' | ')" }
            }

            $null = git -C $repository checkout --quiet -- .
            $null = git -C $repository clean -fdq
            $global:SdkLockMoves = @{}
            Remove-Item -LiteralPath $outputs -Force -ErrorAction SilentlyContinue
            $failure = try { $null = & $save -Workspace $workspace -Path 'checkout' -Ref 'refs/heads/dev' -Restore 'src/Web' -Directory $saved 6>$null; $null } catch { $_.Exception.Message }

            if ($failure) { "a restore that moved nothing failed: $failure" }
            if (Test-Path -LiteralPath $saved) { 'a restore that moved nothing saved files' }
            $stillWritten = @(if (Test-Path -LiteralPath $outputs) { Get-Content -LiteralPath $outputs })
            if (($stillWritten -join '|') -cne "moved=0|files=|directory=$saved|taker=false") { "a restore that moved nothing wrote outputs $($stillWritten -join ' | ')" }

            $global:SdkLockExit = 1
            $refusal = try { $null = & $save -Workspace $workspace -Path 'checkout' -Ref 'refs/heads/integration/sdk-11.0.102' -Restore 'src/Web' -Directory $saved 6>$null; $null } catch { $_.Exception.Message }

            if ($refusal -notmatch 'dotnet restore src/Web exited with 1') { "a failed restore wasn't told: $refusal" }
            if ((Get-Location).ProviderPath -cne $savedLocation) { "a failed restore left the location at $((Get-Location).ProviderPath)" }

            # A lock file in a folder named in Spanish and Hebrew, read under a console whose code page reads git's UTF-8
            # wrongly, in a session whose preference would stop it at a native command's failure.
            $named = "src/A$([char] 0xF1)o-$(-join [char[]] (0x05E9, 0x05DC, 0x05D5, 0x05DD))/packages.lock.json"
            $null = git -C $repository checkout --quiet -- .
            $null = git -C $repository clean -fdq
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent (Join-Path $repository $named))
            [System.IO.File]::WriteAllText((Join-Path $repository $named), 'as committed')
            $null = git -C $repository add -A
            $null = git -C $repository -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false commit --quiet -m 'Add a project named outside ASCII'
            $global:SdkLockExit = 0
            $global:SdkLockMoves = @{ $named = 'moved' }
            Remove-Item -LiteralPath $outputs -Force -ErrorAction SilentlyContinue
            $consoleEncoding = [Console]::OutputEncoding
            $nativeErrorAction = $global:PSNativeCommandUseErrorActionPreference

            try {
                [Console]::OutputEncoding = [System.Text.Encoding]::Latin1
                $global:PSNativeCommandUseErrorActionPreference = $true
                $failure = try { $null = & $save -Workspace $workspace -Path 'checkout' -Ref 'refs/heads/dev' -Restore 'src/Web' -Directory $saved 6>$null; $null } catch { $_.Exception.Message }
            }
            finally {
                [Console]::OutputEncoding = $consoleEncoding
                $global:PSNativeCommandUseErrorActionPreference = $nativeErrorAction
            }

            if ($failure) { "the restore that moved a lock file named outside ASCII failed: $failure" }
            $namedWritten = @(if (Test-Path -LiteralPath $outputs) { Get-Content -LiteralPath $outputs -Encoding utf8 })
            if (($namedWritten -join '|') -cne "moved=1|files=$named|directory=$saved|taker=false") { "the restore that moved a lock file named outside ASCII wrote outputs $($namedWritten -join ' | ')" }
        }
        finally {
            Set-Location -LiteralPath $savedLocation
            $env:GITHUB_OUTPUT = $savedOutput
            $env:GIT_CEILING_DIRECTORIES = $savedCeiling
            Remove-Item -Path Function:\dotnet -ErrorAction SilentlyContinue
            Remove-Variable -Name SdkLockRoot, SdkLockCalls, SdkLockExit, SdkLockMoves -Scope Global -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $workspace, $saved -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $outputs -Force -ErrorAction SilentlyContinue
        }
    }

    'the taker leaves dev where the full workflow failed, whatever the project''s run kept, and a branch it didn''t make' = {
        $failed = Invoke-Taker -Branches @{ 'integration/sdk-11.0.102' = 'take0' } -Commits @{ 'take0' = @{ Author = $bot; Parents = @('dev0'); Date = [datetimeoffset]::UtcNow.ToString('o'); Files = @('global.json') } } `
            -RunStates 'failure' -Locks 'src/Web/packages.lock.json' -Restore @(@{ Locks = @{ 'src/Web/packages.lock.json' = '{ "version": 2 }' } })
        $byHand = Invoke-Taker -Branches @{ 'integration/sdk-11.0.102' = 'hand1' } -Commits @{ 'hand1' = @{ Author = 'a-maintainer'; Parents = @('dev0'); Date = [datetimeoffset]::UtcNow.ToString('o') } }

        if ($failed.ExitCode -ne 0 -or $failed.Writes.Count -ne 0 -or $failed.Summary -notmatch '1 failed') { "a failed run wasn't left as it was: $($failed.Summary)" }
        if (@($failed.State.Calls | Where-Object { $_.Path -like '*/artifacts*' }).Count -gt 0 -or $failed.State.Downloads.Count -gt 0) { 'the taker read an artifact of the failed run' }
        if ($byHand.ExitCode -ne 0 -or $byHand.Writes.Count -ne 0 -or $byHand.Summary -notmatch '1 taken by hand') { "a branch made by hand wasn't left alone: $($byHand.Summary)" }
    }

    'the taker takes nothing where no newer patch of the band is out, or the pin is a preview or missing' = {
        foreach ($case in @(
                @{ Name = 'the newest patch'; GlobalJson = $pinnedJson.Replace('11.0.100', '11.0.102') }
                @{ Name = 'a preview'; GlobalJson = $pinnedJson.Replace('11.0.100', '11.0.100-rc.3.26522.148') }
                @{ Name = 'no global.json'; GlobalJson = $null }
            )) {
            $result = Invoke-Taker -GlobalJson $case.GlobalJson

            if ($result.ExitCode -ne 0 -or $result.Writes.Count -ne 0) { "a pin of $($case.Name) made $($result.Writes.Count) writes: $($result.Log -join ' | ')" }
        }

        if (@($global:TakeFeedAsked).Count -ne 0) { 'the feed was read for a repository with no global.json' }
    }

    'the taker fails, naming no repository, where GitHub doesn''t sign its commit or the full workflow never started' = {
        $unsigned = Invoke-Taker -Signed $false
        $neverStarted = Invoke-Taker -Branches @{ 'integration/sdk-11.0.102' = 'take0' } -Commits @{ 'take0' = @{ Author = $bot; Parents = @('dev0'); Date = [datetimeoffset]::UtcNow.AddHours(-30).ToString('o') } } -RunStates 'none'

        if ($unsigned.ExitCode -eq 0) { 'an unsigned commit didn''t fail the run' }
        if (@($unsigned.Writes | Where-Object { $_.Path -like '*/git/refs*' }).Count -gt 0) { 'a branch was created at an unsigned commit' }
        if (-not ($unsigned.Log -match 'didn''t sign')) { "the failure wasn't told: $($unsigned.Log -join ' | ')" }
        if (@($unsigned.Log | Where-Object { $_ -match 'Hidden' -and -not $_.StartsWith('::add-mask::') }).Count -gt 0) { 'the failure named the repository' }
        if ($neverStarted.ExitCode -eq 0 -or $neverStarted.Summary -notmatch '1 never started') { "a branch the full workflow never ran on didn't fail the run: $($neverStarted.Summary)" }
    }

    'the taker leaves a run still going at the end of its wait to its next run' = {
        $result = Invoke-Taker -RunStates 'in_progress' -WaitMinutes 0

        if ($result.ExitCode -ne 0 -or $result.Summary -notmatch '1 commit made, 0 landed, 1 still running') { "a run still going wasn't left: $($result.Summary)" }
        if ($result.State.Dev -cne 'dev0') { 'dev moved before the run passed' }
    }

    'the taker without a token reads nothing, and without a restore''s folder writes nothing' = {
        Set-TakeState
        $restored = New-TestRestore -Take @(@{})
        $missing = Join-Path $restored 'missing'

        try {
            $refusal = try { $null = Invoke-TestScript -Token '' -Script { & $takerScript -Owner 'sample-org' -AppSlug 'sample-taker' -RestoredPath $restored }; $null } catch { $_.Exception.Message }
            $calls = $global:TakeState.Calls.Count
            $unrestored = try { $null = Invoke-TestScript -Script { & $takerScript -Owner 'sample-org' -AppSlug 'sample-taker' -RestoredPath $missing }; $null } catch { $_.Exception.Message }
        }
        finally {
            Remove-Item -LiteralPath $restored -Recurse -Force -ErrorAction SilentlyContinue
        }

        if ($refusal -notmatch '^GH_TOKEN holds no token') { "the taker ran without a token: $refusal" }
        if ($calls -gt 0) { "the taker called GitHub $calls times without a token" }
        if ($unrestored -notmatch 'holds no restored\.json') { "the taker ran without a restore's folder: $unrestored" }
        if ($global:TakeState.Calls.Count -gt 0) { "the taker called GitHub $($global:TakeState.Calls.Count) times without a restore's folder" }
    }
}

try {
    foreach ($name in $cases.Keys) {
        $problems = @(try { & $cases[$name] } catch { "it threw: $($_.Exception.Message)" })
        Write-Host ('  {0} {1}' -f $(if ($problems.Count -eq 0) { 'ok  ' } else { 'FAIL' }), $name)

        foreach ($problem in $problems) {
            Write-Host "        $problem"
            "$name`: $problem"
        }
    }
}
finally {
    Remove-Item -Path Function:\gh, Function:\Invoke-RestMethod, Function:\Invoke-WebRequest, Function:\dotnet -ErrorAction SilentlyContinue
    Remove-Variable -Name TakeState, TakeFeedVersions, TakeFeedAsked, TakeInstallations, TakeInstallationCalls, RestoreState -Scope Global -ErrorAction SilentlyContinue
}
