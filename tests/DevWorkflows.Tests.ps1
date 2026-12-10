#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Runs the cases of the module's functions.

.DESCRIPTION
Each case runs the functions for real against values or files made for it, and names what it found wrong. The script
writes each case's result and returns one line for each problem, so the gate can fail on them.
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'actions' 'DevWorkflows.psm1') -Force

$root = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path $root '.sandbox' 'tmp' "tests-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Force -Path $scratch
$module = Join-Path $PSScriptRoot '..' 'actions' 'DevWorkflows.psm1'
$pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
$installer = Join-Path $root 'commands' 'Install-Instructions.ps1'
$release = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
# The files a project install writes in the project's .claude folder: the project rules, then each skill's files.
$skillSource = Join-Path $root '.claude' 'skills'
$projectFiles = @('dev-workflows/rules.md') + @(Get-ChildItem -LiteralPath $skillSource -File -Recurse | Sort-Object -Property FullName |
        ForEach-Object { 'skills/' + [System.IO.Path]::GetRelativePath($skillSource, $_.FullName).Replace('\', '/') })
# Waits for a state the case reads, and fails once it hasn't come in a minute, naming what didn't happen; the minute
# guards against a stall alone.
function Wait-State {
    param([Parameter(Mandatory)] [scriptblock] $Condition, [Parameter(Mandatory)] [string] $What)

    $deadline = [datetime]::UtcNow.AddMinutes(1)

    while (-not (& $Condition)) {
        if ([datetime]::UtcNow -gt $deadline) {
            throw "$What didn't happen in a minute."
        }

        Start-Sleep -Milliseconds 50
    }
}

# Starts a PowerShell of its own, without a window, running a command.
function Start-PowerShell {
    param([Parameter(Mandatory)] [string] $Command)

    $info = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
    foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', $Command) { $info.ArgumentList.Add($argument) }
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    [System.Diagnostics.Process]::Start($info)
}

# Defines the gh command the integration cases read CI through: the full workflow passed on a push of each commit
# $global:IntegrationPassed lists, in a run numbered 7.
$useIntegrationGh = {
    function global:gh {
        $global:LASTEXITCODE = 0
        $commit = if ("$($args[1])" -match 'head_sha=([0-9a-f]+)') { $Matches[1] } else { '' }
        $runs = @(if ($global:IntegrationPassed -ccontains $commit) { @{ id = 7; head_sha = $commit; status = 'completed'; conclusion = 'success' } })
        @{ workflow_runs = $runs } | ConvertTo-Json -Depth 5 -Compress
    }
}
# Writes a NuGet package holding only its nuspec, of an id and a version, and returns its path.
function New-TestNuGetPackage {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Id, [Parameter(Mandatory)] [string] $Version)

    $null = New-Item -ItemType Directory -Force -Path $Directory
    $path = Join-Path $Directory "$Id.$Version.nupkg"
    $archive = [System.IO.Compression.ZipFile]::Open($path, 'Create')

    try {
        $writer = [System.IO.StreamWriter]::new($archive.CreateEntry("$Id.nuspec").Open())
        $writer.Write("<?xml version=`"1.0`"?><package xmlns=`"http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd`"><metadata><id>$Id</id><version>$Version</version></metadata></package>")
        $writer.Dispose()
    }
    finally {
        $archive.Dispose()
    }

    $path
}
# Writes an npm package holding only its package.json, of a name and a version, and returns its path, named as npm pack
# names it.
function New-TestNpmPackage {
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Id, [Parameter(Mandatory)] [string] $Version)

    $null = New-Item -ItemType Directory -Force -Path $Directory
    $path = Join-Path $Directory "$($Id.TrimStart('@').Replace('/', '-'))-$Version.tgz"
    $tarball = [System.IO.File]::Create($path)
    $gzip = [System.IO.Compression.GZipStream]::new($tarball, [System.IO.Compression.CompressionMode]::Compress)
    $tar = [System.Formats.Tar.TarWriter]::new($gzip)

    try {
        $entry = [System.Formats.Tar.PaxTarEntry]::new([System.Formats.Tar.TarEntryType]::RegularFile, 'package/package.json')
        $entry.DataStream = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes("{ `"name`": `"$Id`", `"version`": `"$Version`" }"))
        $tar.WriteEntry($entry)
    }
    finally {
        $tar.Dispose()
        $gzip.Dispose()
        $tarball.Dispose()
    }

    $path
}
# Runs git in a repository the cases made, and fails the case where git fails.
function Invoke-TestGit {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Arguments)

    $output = & git -C $Path @Arguments 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "git $($Arguments -join ' ') failed: $($output -join "`n")"
    }

    (($output | ForEach-Object { "$_" }) -join "`n").Trim()
}

# Makes a commit of one new file in a repository, and returns its id.
function New-TestCommit {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Name)

    [System.IO.File]::WriteAllText((Join-Path $Path "$Name.txt"), $Name)
    $null = Invoke-TestGit -Path $Path -Arguments 'add', '--', "$Name.txt"
    $null = Invoke-TestGit -Path $Path -Arguments 'commit', '--quiet', '-m', $Name
    Invoke-TestGit -Path $Path -Arguments 'rev-parse', 'HEAD'
}

# A remote with dev at a first commit, and a clone of it.
function New-TestRepository {
    param([Parameter(Mandatory)] [string] $Name)

    $directory = Join-Path $scratch $Name
    $remote = Join-Path $directory 'remote.git'
    $clone = Join-Path $directory 'clone'
    $null = New-Item -ItemType Directory -Path $remote, $clone
    $null = Invoke-TestGit -Path $remote -Arguments 'init', '--quiet', '--bare', '--initial-branch=dev'
    $null = Invoke-TestGit -Path $clone -Arguments 'init', '--quiet', '--initial-branch=dev'
    $null = Invoke-TestGit -Path $clone -Arguments 'remote', 'add', 'origin', $remote
    $first = New-TestCommit -Path $clone -Name 'first'
    $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'

    [pscustomobject]@{ Directory = $directory; Remote = $remote; Clone = $clone; First = $first }
}

# Runs the reach action's script in a clone for an event, with gh answering the workflow's runs from $global:ReachRuns,
# each run's reach artifact from $global:ReachRecords and each run's jobs from $global:ReachJobs, and returns the commit
# it counted from, the parts it reached and the file it recorded the commit it checked in.
function Invoke-Reach {
    param([string] $Clone, [string] $EventName, [string] $Ref, [string] $Commit, [string] $RunCommit = $Commit)

    function global:gh {
        $global:LASTEXITCODE = 0

        if ($args[0] -ceq 'api' -and "$($args[1])" -match '/actions/runs/(?<run>\d+)/jobs') {
            return @{ jobs = @($global:ReachJobs[$Matches['run']] | Where-Object { $_ }) } | ConvertTo-Json -Depth 5 -Compress
        }

        if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
            $directory = $args[[array]::IndexOf($args, '--dir') + 1]

            if (-not $global:ReachRecords.ContainsKey("$($args[2])")) {
                $global:LASTEXITCODE = 1
                return 'no valid artifacts found to download'
            }

            $null = New-Item -ItemType Directory -Force -Path $directory
            [System.IO.File]::WriteAllText((Join-Path $directory 'reach-commit.txt'), $global:ReachRecords["$($args[2])"])
            return
        }

        @{ workflow_runs = @($global:ReachRuns) } | ConvertTo-Json -Depth 5 -Compress
    }

    foreach ($name in 'ReachRecords', 'ReachJobs') {
        if (-not (Test-Path -LiteralPath "variable:global:$name")) {
            Set-Variable -Scope Global -Name $name -Value @{}
        }
    }

    $outputPath = Join-Path $scratch "reach-$([guid]::NewGuid().ToString('N'))"
    $saved = @{ GITHUB_OUTPUT = $env:GITHUB_OUTPUT; GITHUB_STEP_SUMMARY = $env:GITHUB_STEP_SUMMARY; RUNNER_TEMP = $env:RUNNER_TEMP }
    $env:GITHUB_OUTPUT = $outputPath
    $env:GITHUB_STEP_SUMMARY = $null
    $env:RUNNER_TEMP = $scratch
    Push-Location -LiteralPath $Clone

    try {
        $null = & (Join-Path $root 'actions' 'reach' 'Get-Reach.ps1') -Parts "documents: docs/* *.md`ncode: src/*`nbuild: build/*" -Repository 'sample-org/Sample' -Workflow 'ci.yml' -EventName $EventName -Ref $Ref -Commit $Commit -RunCommit $RunCommit 6>$null
    }
    finally {
        Pop-Location
        Remove-Item -Path Function:\gh

        foreach ($name in $saved.Keys) {
            [Environment]::SetEnvironmentVariable($name, $saved[$name])
        }
    }

    $values = @{}

    foreach ($line in [System.IO.File]::ReadAllLines($outputPath)) {
        $key, $value = $line -split '=', 2
        $values[$key] = $value
    }

    [pscustomobject]@{ Base = $values['base']; Parts = ($values['parts'] | ConvertFrom-Json -AsHashtable); Record = $values['record'] }
}
# The gh command for the rulesets' cases, as text a PowerShell of its own can define too: it answers each call from
# the responses in the file RULESET_RESPONSES names, keyed by method and path, records each call in the file
# RULESET_CALLS names, and answers a write it holds no response for with a new ruleset.
$rulesetGh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $method = 'GET'

    for ($index = 2; $index -lt $args.Count; $index++) {
        if ($args[$index] -ceq '-X') { $method = $args[$index + 1] }
    }

    $key = "$method $($args[1])"
    # Written past PowerShell's cmdlets, which a described run would describe rather than run.
    [System.IO.File]::AppendAllText($env:RULESET_CALLS, (@{ Call = $key; Body = (@($input) -join '') } | ConvertTo-Json -Compress -Depth 20) + "`n")
    $responses = Get-Content -LiteralPath $env:RULESET_RESPONSES -Raw | ConvertFrom-Json -AsHashtable

    if ($responses.Contains($key)) { $responses[$key] }
    elseif ($method -ne 'GET') { '{"id":900}' }
    else { $global:LASTEXITCODE = 1; 'gh: Not Found (HTTP 404)' }
}
'@

# Runs the rulesets command against the responses given, and returns its log, its exit code and the calls it made.
function Invoke-SetRuleset {
    param([hashtable] $Responses, [hashtable] $Parameters, [switch] $Separately)

    $directory = Join-Path $scratch "rulesets-$([guid]::NewGuid().ToString('N'))"
    $null = New-Item -ItemType Directory -Path $directory
    $saved = @{ RULESET_RESPONSES = $env:RULESET_RESPONSES; RULESET_CALLS = $env:RULESET_CALLS }
    $savedCode = $global:LASTEXITCODE
    $env:RULESET_RESPONSES = Join-Path $directory 'responses.json'
    $env:RULESET_CALLS = Join-Path $directory 'calls.log'
    [System.IO.File]::WriteAllText($env:RULESET_RESPONSES, ($Responses | ConvertTo-Json -Depth 5))
    [System.IO.File]::WriteAllText($env:RULESET_CALLS, '')
    $command = Join-Path $root 'commands' 'Set-Rulesets.ps1'

    try {
        if ($Separately) {
            # A described run writes what it would do to the host, so it runs in a PowerShell of its own.
            $quoted = ($Parameters.Keys | ForEach-Object { if ($Parameters[$_] -is [bool]) { "-$_" } else { "-$_ '" + ($Parameters[$_] -replace "'", "''") + "'" } }) -join ' '
            $log = @(& $pwsh -NoProfile -NonInteractive -Command "$rulesetGh`n& '$command' $quoted; exit `$LASTEXITCODE" 2>&1 | ForEach-Object { "$_" })
            $code = $LASTEXITCODE
        }
        else {
            Invoke-Expression $rulesetGh
            $global:LASTEXITCODE = 0
            $log = @(& $command @Parameters 6>&1 | ForEach-Object { "$_" })
            $code = $LASTEXITCODE
            Remove-Item -Path Function:\gh
        }
    }
    finally {
        foreach ($name in $saved.Keys) {
            [Environment]::SetEnvironmentVariable($name, $saved[$name])
        }

        $global:LASTEXITCODE = $savedCode
    }

    $calls = @(Get-Content -LiteralPath (Join-Path $directory 'calls.log') | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json })
    [pscustomobject]@{ Log = $log; Code = $code; Calls = $calls }
}

# Runs the nightly-issues action's script for a run's jobs and their results, with gh answering the repository's
# labels and its open issues from those given, and failing the call that starts with -Failing, and returns each call
# gh took.
function Invoke-NightlyIssue {
    param([Parameter(Mandatory)] [string] $Results, [hashtable[]] $Open = @(), [string[]] $Labels = @(), [string] $Failing = '')

    $global:NightlyCalls = [System.Collections.Generic.List[string]]::new()
    $global:NightlyAnswers = @{ Open = $Open; Labels = $Labels; Failing = $Failing }
    $savedCode = $global:LASTEXITCODE

    function global:gh {
        $call = ($args | ForEach-Object { "$_" }) -join ' '
        $global:NightlyCalls.Add($call)
        $global:LASTEXITCODE = 0

        if ($global:NightlyAnswers.Failing -and $call.StartsWith($global:NightlyAnswers.Failing)) { $global:LASTEXITCODE = 1; return 'gh: HTTP 403' }
        if ($call.StartsWith('label list')) { return ConvertTo-Json -InputObject @($global:NightlyAnswers.Labels | ForEach-Object { @{ name = $_ } }) -Compress }
        if ($call.StartsWith('issue list')) { return ConvertTo-Json -InputObject @($global:NightlyAnswers.Open) -Compress }
    }

    try {
        $null = & (Join-Path $root 'actions' 'nightly-issues' 'Submit-NightlyIssue.ps1') -Results $Results -Commit '0123abc' -Run 'https://github.com/sample-org/sample/actions/runs/7' 6>$null
    }
    finally {
        Remove-Item -Path Function:\gh
        $global:LASTEXITCODE = $savedCode
    }

    $global:NightlyCalls
}
# The cases' git reads a configuration of their own, rather than the machine's.
$gitEnvironment = @{ GIT_CONFIG_GLOBAL = $env:GIT_CONFIG_GLOBAL; GIT_CONFIG_NOSYSTEM = $env:GIT_CONFIG_NOSYSTEM }
$env:GIT_CONFIG_GLOBAL = Join-Path $scratch 'gitconfig'
$env:GIT_CONFIG_NOSYSTEM = '1'
# Long paths let git write past Windows' 260 characters, which a case's objects reach in a worktree under .sandbox.
[System.IO.File]::WriteAllText($env:GIT_CONFIG_GLOBAL, "[user]`n`tname = Dev Workflows`n`temail = cases@dev-workflows.invalid`n[commit]`n`tgpgsign = false`n[core]`n`tlongpaths = true`n")
$cases = [ordered]@{
    'a version the version rules allow passes, and any other fails' = {
        foreach ($version in '1.0.0', '1.0.0-preview.1', '1.0.0-rc.10', '10.20.30', '2.0.0-preview.12') {
            if (-not (Test-VersionRule -Version $version)) { "$version was refused" }
        }

        foreach ($version in '', '1.0', '01.0.0', 'v1.0.0', '1.0.0-beta.1', '1.0.0-preview10', '1.0.0-preview.0', '1.0.0-Preview.1', '1.0.0-preview.1+build') {
            if (Test-VersionRule -Version $version) { "$version was allowed" }
        }
    }

    'versions compare by Semantic Versioning precedence' = {
        $ascending = '1.0.0-alpha', '1.0.0-alpha.1', '1.0.0-alpha.beta', '1.0.0-beta', '1.0.0-beta.2', '1.0.0-beta.11',
        '1.0.0-preview.1', '1.0.0-preview.9', '1.0.0-preview.10', '1.0.0-rc.1', '1.0.0', '1.0.1', '1.1.0', '2.0.0-preview.1', '2.0.0'

        for ($index = 0; $index -lt $ascending.Count - 1; $index++) {
            $lower = $ascending[$index]
            $higher = $ascending[$index + 1]

            if ((Compare-Version -Left $lower -Right $higher) -ne -1) { "$lower didn't compare below $higher" }
            if ((Compare-Version -Left $higher -Right $lower) -ne 1) { "$higher didn't compare above $lower" }
        }

        if ((Compare-Version -Left '1.0.0-preview.1' -Right '1.0.0-preview.1') -ne 0) { 'a version didn''t compare equal to itself' }
        if ((Compare-Version -Left '1.0.0+build.5' -Right '1.0.0') -ne 0) { 'build metadata took part in precedence' }
    }

    'the highest of a set of versions is found, and an empty set has none' = {
        $highest = Get-HighestVersion -Version '1.0.0-preview.9', '1.0.0-preview.10', '1.0.0-beta.2'

        if ($highest -cne '1.0.0-preview.10') { "the highest was $highest" }
        if ($null -ne (Get-HighestVersion -Version @())) { 'an empty set had a highest version' }
    }

    'a changelog entry is found, and it''s dated only by a date' = {
        $path = Join-Path $scratch 'CHANGELOG.md'
        $text = @(
            '# Changelog', '', '<a id="v1-0-0-preview-3"></a>', '', '## `1.0.0-preview.3`', '',
            '*November 4, 2026 · language `1.0.0-preview.2` · definition format 38*', '', '- A change.', '',
            '## `1.0.0-preview.2`', '', '*Unreleased*', '', '## `1.0.0-preview.1`', '', '*November 5, 2026*', ''
        ) -join "`n"
        [System.IO.File]::WriteAllText($path, $text)

        $suffixed = Get-ChangelogEntry -Path $path -Version '1.0.0-preview.3'
        $unreleased = Get-ChangelogEntry -Path $path -Version '1.0.0-preview.2'
        $dated = Get-ChangelogEntry -Path $path -Version '1.0.0-preview.1'
        $missing = Get-ChangelogEntry -Path $path -Version '1.0.0-rc.1'

        if (-not ($suffixed.Found -and $suffixed.Dated)) { 'an entry dated before the versions it names wasn''t dated' }
        if (-not $unreleased.Found -or $unreleased.Dated) { 'an unreleased entry was dated' }
        if (-not ($dated.Found -and $dated.Dated)) { 'a dated entry wasn''t dated' }
        if ($missing.Found) { 'a version the changelog lacks was found' }
        if ((Get-ChangelogEntry -Path (Join-Path $scratch 'none.md') -Version '1.0.0').Found) { 'a missing changelog held an entry' }
    }

    'a directory''s packages are read from the packages themselves' = {
        $directory = Join-Path $scratch 'packages'
        $null = New-Item -ItemType Directory -Path $directory

        $nuspec = '<?xml version="1.0"?><package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd">' +
            '<metadata><id>Sample.Package</id><version>1.0.0-preview.1</version><dependencies><group targetFramework="net11.0">' +
            '<dependency id="Sample.Core" version="[1.0.0-preview.1]" /><dependency id="Other.Library" version="2.0.0" />' +
            '</group></dependencies></metadata></package>'
        $nupkg = Join-Path $directory 'Sample.Package.1.0.0-preview.1.nupkg'
        $archive = [System.IO.Compression.ZipFile]::Open($nupkg, 'Create')

        try {
            $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('Sample.Package.nuspec').Open())
            $writer.Write($nuspec)
            $writer.Dispose()
        }
        finally {
            $archive.Dispose()
        }

        $tarball = [System.IO.File]::Create((Join-Path $directory 'sample-package-1.0.0-preview.1.tgz'))
        $gzip = [System.IO.Compression.GZipStream]::new($tarball, [System.IO.Compression.CompressionMode]::Compress)
        $tar = [System.Formats.Tar.TarWriter]::new($gzip)

        try {
            $entry = [System.Formats.Tar.PaxTarEntry]::new([System.Formats.Tar.TarEntryType]::RegularFile, 'package/package.json')
            $entry.DataStream = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes('{ "name": "@sample/package", "version": "1.0.0-preview.1" }'))
            $tar.WriteEntry($entry)
        }
        finally {
            $tar.Dispose()
            $gzip.Dispose()
            $tarball.Dispose()
        }
        [System.IO.File]::WriteAllText((Join-Path $directory 'Sample.Package.1.0.0-preview.1.snupkg'), 'symbols')

        $packages = @(Get-PackageInventory -Directory $directory)

        if ($packages.Count -ne 2) { "$($packages.Count) packages were read" }
        $nuget = $packages | Where-Object { $_.Ecosystem -ceq 'NuGet' -and $_.Id -ceq 'Sample.Package' -and $_.Version -ceq '1.0.0-preview.1' }
        $npm = $packages | Where-Object { $_.Ecosystem -ceq 'npm' -and $_.Id -ceq '@sample/package' -and $_.Version -ceq '1.0.0-preview.1' }

        if (-not $nuget) { 'the NuGet package wasn''t read' }
        elseif (($nuget.Dependencies -join ',') -cne 'Other.Library,Sample.Core') { "the NuGet package's dependencies were read as $($nuget.Dependencies -join ',')" }
        if (-not $npm) { 'the npm package wasn''t read' }
        elseif ($npm.Dependencies.Count -ne 0) { "the npm package without dependencies was read with $($npm.Dependencies.Count)" }
    }

    'packages publish after the packages of the release they depend on, and a cycle is refused' = {
        $package = { param($Ecosystem, $Id, [string[]] $Dependencies) [pscustomobject]@{ Ecosystem = $Ecosystem; Id = $Id; Dependencies = @($Dependencies) } }
        $order = @(Get-PublicationOrder -Package @(
                (& $package NuGet 'Sample.Ui' 'sample.core.culture', 'Sample.Core', 'Microsoft.JSInterop'),
                (& $package NuGet 'Sample.Core.Culture' 'Sample.Core'),
                (& $package NuGet 'Sample.Core' @()),
                (& $package npm '@sample/ui' '@sample/core'),
                (& $package npm '@sample/core' @())
            ) | ForEach-Object { $_.Id })

        foreach ($pair in @('Sample.Core', 'Sample.Core.Culture'), @('Sample.Core.Culture', 'Sample.Ui'), @('@sample/core', '@sample/ui')) {
            if ([array]::IndexOf($order, $pair[0]) -gt [array]::IndexOf($order, $pair[1])) { "$($pair[1]) published before $($pair[0]), which it depends on: $($order -join ', ')" }
        }

        if ($order.Count -ne 5) { "$($order.Count) packages were ordered" }

        $cycle = $null

        try {
            $null = Get-PublicationOrder -Package @((& $package NuGet 'A' 'B'), (& $package NuGet 'B' 'A'))
        }
        catch {
            $cycle = $_.Exception.Message
        }

        if (-not $cycle) { 'packages depending on each other in a cycle were ordered' }
    }

    'the release check''s settings are read as text from a release workflow, a block scalar''s lines kept' = {
        $workflow = Join-Path $scratch 'release.yml'
        [System.IO.File]::WriteAllText($workflow, @'
jobs:
  release:
    steps:
      - uses: actions/checkout@v7

      - name: Hold the tag to the release check
        id: check
        uses: AlonSoft-net/Dev-Workflows/actions/release-check@0123456789abcdef0123456789abcdef01234567 # v1.0.0-preview.4
        with:
          gate-workflow: full.yml
          # The packages the gate kept.
          packages-artifact: 'packages'
          version-command: |
            $properties = [xml](Get-Content Directory.Build.props -Raw)

            if ($properties) { 'x' }

      - name: Attach the packages
        with:
          changelog: elsewhere.md
'@)
        $inputs = Get-ReleaseCheckInput -Path $workflow

        if (-not $inputs) { 'no settings were read' }
        elseif ($inputs['gate-workflow'] -cne 'full.yml') { "the gate workflow read as '$($inputs['gate-workflow'])'" }
        elseif ($inputs['packages-artifact'] -cne 'packages') { "a quoted scalar read as '$($inputs['packages-artifact'])'" }
        elseif ($inputs['version-command'] -cne "`$properties = [xml](Get-Content Directory.Build.props -Raw)`n`nif (`$properties) { 'x' }") { "the block scalar read as '$($inputs['version-command'])'" }
        elseif ($inputs.Contains('changelog')) { 'a later step''s setting was read as the release check''s' }

        $own = Join-Path $scratch 'own.yml'
        [System.IO.File]::WriteAllText($own, "jobs:`n  release:`n    steps:`n      - uses: ./actions/release-check`n        with:`n          gate-workflow: ci.yml`n          version-command: (Get-Content VERSION -Raw).Trim()`n")
        $ownInputs = Get-ReleaseCheckInput -Path $own

        if (-not $ownInputs -or $ownInputs['gate-workflow'] -cne 'ci.yml' -or $ownInputs['version-command'] -cne '(Get-Content VERSION -Raw).Trim()') { 'a step opening with uses read wrong' }

        $none = Join-Path $scratch 'none.yml'
        [System.IO.File]::WriteAllText($none, "jobs:`n  build:`n    steps:`n      - run: echo`n")

        if ($null -ne (Get-ReleaseCheckInput -Path $none)) { 'a workflow calling no release check gave settings' }
    }

    'a changelog''s versions are read newest first' = {
        $changelog = Join-Path $scratch 'versions.md'
        [System.IO.File]::WriteAllText($changelog, "# Changelog`n`n## ``1.0.0-preview.2```n`n*Unreleased*`n`n## ``1.0.0-preview.1```n`n*November 5, 2026*`n")
        $versions = @(Get-ChangelogVersion -Path $changelog)

        if (($versions -join ',') -cne '1.0.0-preview.2,1.0.0-preview.1') { "the versions read as '$($versions -join ',')'" }
    }

    'a release''s steps follow from where main and the tag stand' = {
        $candidate = 'c' * 40
        $main = 'm' * 40
        $other = 'o' * 40
        $states = @(
            @{ Name = 'a fresh release'; Main = $main; Behind = $true; Pushed = ''; Cloned = ''; Steps = 'Sign,Promote,Push'; Problem = $false }
            @{ Name = 'a release signed but not pushed'; Main = $main; Behind = $true; Pushed = ''; Cloned = $candidate; Steps = 'Promote,Push'; Problem = $false }
            @{ Name = 'a release with main promoted and the tag unpushed'; Main = $candidate; Behind = $true; Pushed = ''; Cloned = ''; Steps = 'Sign,Push'; Problem = $false }
            @{ Name = 'a release done'; Main = $candidate; Behind = $true; Pushed = $candidate; Cloned = $candidate; Steps = ''; Problem = $false }
            @{ Name = 'a tag pushed for another commit'; Main = $main; Behind = $true; Pushed = $other; Cloned = ''; Steps = ''; Problem = $true }
            @{ Name = 'main ahead of the candidate'; Main = $main; Behind = $false; Pushed = ''; Cloned = ''; Steps = ''; Problem = $true }
            @{ Name = 'a cloned tag for another commit'; Main = $main; Behind = $true; Pushed = ''; Cloned = $other; Steps = ''; Problem = $true }
        )

        foreach ($state in $states) {
            $step = Get-ReleaseStep -Candidate $candidate -Main $state.Main -MainIsBehind $state.Behind -PushedTag $state.Pushed -ClonedTag $state.Cloned

            if (($step.Steps -join ',') -cne $state.Steps) { "$($state.Name) took the steps '$($step.Steps -join ',')'" }
            if ([bool]$step.Problem -ne $state.Problem) { "$($state.Name) $(if ($state.Problem) { 'went on' } else { "stopped: $($step.Problem)" })" }
        }
    }

    'a changelog entry reading Unreleased is dated, keeping its line''s rest, and a dated one is left' = {
        $date = [datetime]::new(2026, 12, 4)
        $text = "# Changelog`n`n## ``1.0.0-preview.2```n`n*Unreleased · language ``1.0.0``*`n`n- A change.`n`n## ``1.0.0-preview.1```n`n*Unreleased*`n"
        $dated = Set-ChangelogDate -Text $text -Version '1.0.0-preview.2' -Date $date
        $again = Set-ChangelogDate -Text $dated -Version '1.0.0-preview.2' -Date ([datetime]::new(2027, 1, 1))
        $windows = Set-ChangelogDate -Text ($text -replace "`n", "`r`n") -Version '1.0.0-preview.2' -Date $date

        if ($dated -notmatch '(?m)^\*December 4, 2026 · language `1\.0\.0`\*$') { 'the entry wasn''t dated with its line''s rest kept' }
        if ($dated -notmatch '(?m)^\*Unreleased\*$') { 'another entry was dated' }
        if ($again -cne $dated) { 'a dated entry was dated again' }
        if ($windows -notmatch "December 4, 2026" -or $windows -match "[^`r]`n") { 'a changelog with Windows line endings lost them' }

        foreach ($refused in @(
                @{ Text = $text; Version = '2.0.0' }
                @{ Text = "## ``1.0.0```n`n- A change without a date line.`n"; Version = '1.0.0' }
            )) {
            try {
                $null = Set-ChangelogDate -Text $refused.Text -Version $refused.Version -Date $date
                "the entry for $($refused.Version) was dated where it should be refused"
            }
            catch { }
        }
    }

    'a gate run counts once the run itself says it completed with success, whatever GitHub''s status filter lists' = {
        $commit = 'a' * 40
        $global:GateRunsListed = @()
        $global:GateRunPaths = [System.Collections.Generic.List[string]]::new()
        function global:gh {
            $global:LASTEXITCODE = 0
            $global:GateRunPaths.Add("$($args[1])")
            @{ workflow_runs = @($global:GateRunsListed) } | ConvertTo-Json -Depth 5 -Compress
        }

        try {
            $global:GateRunsListed = @(
                @{ id = 4; head_sha = $commit; status = 'in_progress'; conclusion = $null }
                @{ id = 3; head_sha = $commit; status = 'completed'; conclusion = 'failure' }
                @{ id = 9; head_sha = 'b' * 40; status = 'completed'; conclusion = 'success' }
            )
            $none = Find-GateRun -Repository 'sample-org/sample' -Workflow 'ci.yml' -Commit $commit
            $global:GateRunsListed += @(@{ id = 5; head_sha = $commit; status = 'completed'; conclusion = 'success' })
            $found = Find-GateRun -Repository 'sample-org/sample' -Workflow 'ci.yml' -Commit $commit
        }
        finally {
            Remove-Item -Path Function:\gh -ErrorAction SilentlyContinue
            Remove-Variable -Name GateRunsListed -Scope Global -ErrorAction SilentlyContinue
        }

        if ($null -ne $none) { "a run that failed, ran still or ran another commit counted, as run $($none.id)" }
        if (-not $found -or $found.id -ne 5) { 'the run that passed on the commit wasn''t found' }
        if (@($global:GateRunPaths | Where-Object { $_ -match '[?&]status=' }).Count -gt 0) { "the runs were asked for through GitHub's status filter: $($global:GateRunPaths[0])" }
        if (@($global:GateRunPaths | Where-Object { $_ -notmatch "branch=candidate&event=push&head_sha=$commit" }).Count -gt 0) { "the runs were asked for as $($global:GateRunPaths[0])" }
        Remove-Variable -Name GateRunPaths -Scope Global -ErrorAction SilentlyContinue
    }

    'a candidate''s steps follow from where dev, candidate and the promotion stand' = {
        $dev = 'd' * 40
        $candidate = 'c' * 40
        $states = @(
            @{ Name = 'an undated entry'; Candidate = $candidate; Behind = $true; Newest = $true; Dated = $false; Gate = $false; Pull = $false; Steps = 'Date,Move'; Waits = $true; Problem = $false }
            @{ Name = 'a dated entry, candidate behind'; Candidate = $candidate; Behind = $true; Newest = $true; Dated = $true; Gate = $false; Pull = $false; Steps = 'Move'; Waits = $true; Problem = $false }
            @{ Name = 'an undated entry, no candidate yet'; Candidate = ''; Behind = $true; Newest = $true; Dated = $false; Gate = $false; Pull = $false; Steps = 'Date,Move'; Waits = $true; Problem = $false }
            @{ Name = 'a dated entry, no candidate yet'; Candidate = ''; Behind = $true; Newest = $true; Dated = $true; Gate = $false; Pull = $false; Steps = 'Move'; Waits = $true; Problem = $false }
            @{ Name = 'candidate at dev, its gate running'; Candidate = $dev; Behind = $true; Newest = $true; Dated = $true; Gate = $false; Pull = $false; Steps = ''; Waits = $true; Problem = $false }
            @{ Name = 'candidate passed, no promotion yet'; Candidate = $dev; Behind = $true; Newest = $true; Dated = $true; Gate = $true; Pull = $false; Steps = 'Open'; Waits = $false; Problem = $false }
            @{ Name = 'the promotion open'; Candidate = $dev; Behind = $true; Newest = $true; Dated = $true; Gate = $true; Pull = $true; Steps = ''; Waits = $false; Problem = $false }
            @{ Name = 'another version newest'; Candidate = $candidate; Behind = $true; Newest = $false; Dated = $false; Gate = $false; Pull = $false; Steps = ''; Waits = $false; Problem = $true }
            @{ Name = 'candidate ahead of dev'; Candidate = $candidate; Behind = $false; Newest = $true; Dated = $true; Gate = $false; Pull = $false; Steps = ''; Waits = $false; Problem = $true }
        )

        foreach ($state in $states) {
            $step = Get-CandidateStep -Dev $dev -Candidate $state.Candidate -CandidateIsBehind $state.Behind -IsNewestEntry $state.Newest -IsDated $state.Dated -GatePassed $state.Gate -PullIsOpen $state.Pull

            if (($step.Steps -join ',') -cne $state.Steps) { "$($state.Name) took the steps '$($step.Steps -join ',')'" }
            if ($step.WaitsForGate -ne $state.Waits) { "$($state.Name) $(if ($state.Waits) { 'didn''t wait' } else { 'waited' }) for the gate" }
            if ([bool]$step.Problem -ne $state.Problem) { "$($state.Name) $(if ($state.Problem) { 'went on' } else { "stopped: $($step.Problem)" })" }
        }
    }

    'a digests file names every package, and a changed, missing or unlisted one is found' = {
        $directory = Join-Path $scratch 'digests'
        $null = New-Item -ItemType Directory -Path $directory
        [System.IO.File]::WriteAllText((Join-Path $directory 'a.nupkg'), 'a')
        [System.IO.File]::WriteAllText((Join-Path $directory 'b.tgz'), 'b')
        New-DigestFile -Directory $directory -Path (Join-Path $directory 'SHA256SUMS')

        $whole = @(Test-DigestFile -Directory $directory)
        if ($whole.Count -gt 0) { "the packages as written failed: $($whole -join '; ')" }

        [System.IO.File]::WriteAllText((Join-Path $directory 'a.nupkg'), 'changed')
        [System.IO.File]::WriteAllText((Join-Path $directory 'c.nupkg'), 'c')
        Remove-Item -LiteralPath (Join-Path $directory 'b.tgz')
        $found = @(Test-DigestFile -Directory $directory)

        if (-not ($found -ccontains "a.nupkg doesn't match its digest")) { 'a changed package wasn''t found' }
        if (-not ($found -ccontains 'b.tgz is missing')) { 'a missing package wasn''t found' }
        if (-not ($found -ccontains "c.nupkg isn't in SHA256SUMS")) { 'an unlisted package wasn''t found' }
    }

    'a visible run keeps its output in the log and its exit code beside it, in place of what a run before it left' = {
        $directory = Join-Path $scratch 'visible'
        $failingLog = Join-Path $directory 'failing.log'
        $passingLog = Join-Path $directory 'passing.log'
        $null = New-Item -ItemType Directory -Path $directory
        [System.IO.File]::WriteAllText($passingLog, 'left by an earlier run')
        [System.IO.File]::WriteAllText("$passingLog.exit", '7')

        $failing = Start-VisibleRun -Hidden -Title 'A failing run' -Command "Write-Output 'from the failing run'; exit 3" -Log $failingLog -WorkingDirectory $scratch
        $passing = Start-VisibleRun -Hidden -Title 'A passing run' -Command 'Write-Output "in $((Get-Location).Path) with $((Get-Command Start-VisibleRun).Source)"' -Log $passingLog -WorkingDirectory $scratch
        Wait-Process -Id $failing.ProcessId, $passing.ProcessId -Timeout 120

        $failingCode = Get-Content -LiteralPath $failing.ExitPath -Raw
        $failingText = Get-Content -LiteralPath $failingLog -Raw
        $passingCode = Get-Content -LiteralPath $passing.ExitPath -Raw
        $passingText = Get-Content -LiteralPath $passingLog -Raw

        if ($failingCode -cne '3') { "the failing run's exit code read as '$failingCode'" }
        if ($failingText -cnotmatch 'from the failing run') { "the failing run's log didn't hold its output: $failingText" }
        if ($failingText -cnotmatch '== A failing run: failed \(3\) after \d\d:\d\d:\d\d') { "the failing run's log didn't close with its result: $failingText" }
        if ($passingCode -cne '0') { "the passing run's exit code read as '$passingCode'" }
        if (-not $passingText.Contains("in $scratch with DevWorkflows")) { "the passing run didn't run in its directory with the module: $passingText" }
        if ($passingText -cmatch 'earlier run') { 'the passing run''s log kept what an earlier run left' }
        if ($passingText -cnotmatch '== A passing run: passed after') { "the passing run's log didn't close with its result: $passingText" }
    }

    'a visible run''s exit code is its command''s own: a native command''s, inside a heavy run too, or a terminating error''s' = {
        $directory = Join-Path $scratch 'visible-codes'
        $slots = Join-Path $directory 'slots'
        $null = New-Item -ItemType Directory -Path $directory
        $pwshLiteral = "'" + ($pwsh -replace "'", "''") + "'"
        $native = "& $pwshLiteral -NoProfile -NonInteractive -Command 'exit 3'"
        $cases = [ordered]@{
            'a native command last'                   = @{ Command = $native; Code = '3' }
            'a native command in a heavy run'         = @{ Command = "Invoke-HeavyRun -Directory '$slots' { $native }"; Code = '3' }
            'a heavy run that exits with its code'    = @{ Command = "Invoke-HeavyRun -Directory '$slots' { $native }; exit `$LASTEXITCODE"; Code = '3' }
            'a terminating error'                     = @{ Command = "throw 'stopped'"; Code = '1' }
            'a failing statement after a native pass' = @{ Command = "& $pwshLiteral -NoProfile -NonInteractive -Command 'exit 0'; Write-Error 'failed'"; Code = '1' }
        }

        $number = 0
        $runs = foreach ($name in $cases.Keys) {
            $number++
            [pscustomobject]@{ Name = $name; Run = (Start-VisibleRun -Hidden -Title $name -Command $cases[$name].Command -Log (Join-Path $directory "$number.log") -WorkingDirectory $directory) }
        }

        Wait-Process -Id ($runs | ForEach-Object { $_.Run.ProcessId }) -Timeout 120

        foreach ($run in $runs) {
            $code = Get-Content -LiteralPath $run.Run.ExitPath -Raw
            if ($code -cne $cases[$run.Name].Code) { "$($run.Name) wrote '$code', where its command's code is $($cases[$run.Name].Code)" }
        }
    }

    'a heavy run holds a run slot while it runs, naming its holder, and frees it when it ends' = {
        $slots = Join-Path $scratch 'slots'
        $during = @(Invoke-HeavyRun -Directory $slots { Get-RunSlot -Directory $slots } 6>$null)
        $after = @(Get-RunSlot -Directory $slots)

        if ($during.Count -ne 2) { "$($during.Count) slots were listed" }
        elseif (-not $during[0].Held -or $during[0].ProcessId -ne $PID -or $during[0].Directory -cne (Get-Location).Path) { "slot 1 read as $($during[0] | ConvertTo-Json -Compress) while the run held it" }
        elseif ($during[1].Held) { 'slot 2 was held as well' }
        if (@($after | Where-Object Held).Count -ne 0) { 'a slot stayed held after the run' }
    }

    'a heavy run waits while every run slot is held, and takes the first one freed' = {
        $slots = Join-Path $scratch 'busy-slots'
        $null = New-Item -ItemType Directory -Path $slots
        $locks = foreach ($number in 1, 2) {
            [System.IO.FileStream]::new((Join-Path $slots "slot-$number.lock"), [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        }

        $job = Start-ThreadJob -ArgumentList $module, $slots -ScriptBlock {
            param($Module, $Slots)
            Import-Module $Module
            Invoke-HeavyRun -Directory $Slots { 'it ran' }
        }

        try {
            $isWaiting = { @($job.Information | Where-Object { "$_" -like 'Every run slot is held*' }).Count -gt 0 }
            Wait-State -What 'The run saying it waits, or ending' -Condition { (& $isWaiting) -or $job.State -in 'Completed', 'Failed', 'Stopped' }

            if (@($job.Output).Count -gt 0 -or -not (& $isWaiting)) {
                return 'the run went on while both slots were held'
            }

            $locks[1].Dispose()
            $null = Wait-Job -Job $job -Timeout 60
            $output = @(Receive-Job -Job $job -Keep 6>$null)

            if (($output -join ',') -cne 'it ran') { "the run gave '$($output -join ',')' once slot 2 was freed" }
            if (-not ($job.Information | Where-Object { "$_" -ceq 'Holding run slot 2.' })) { 'the run didn''t take slot 2, the one freed' }
        }
        finally {
            $locks | ForEach-Object { $_.Dispose() }
            Remove-Job -Job $job -Force
        }
    }

    'a run slot whose holder ended without freeing it is free' = {
        $slots = Join-Path $scratch 'abandoned-slots'
        $ready = Join-Path $scratch 'abandoned-ready'
        $holder = Start-PowerShell "Import-Module '$module'; Invoke-HeavyRun -Directory '$slots' { Set-Content -LiteralPath '$ready' -Value 'held'; Start-Sleep -Seconds 600 }"

        try {
            Wait-State -What 'The holder taking its slot' -Condition { Test-Path -LiteralPath $ready }
            $held = @(Get-RunSlot -Directory $slots)[0]

            if (-not $held.Held -or $held.ProcessId -ne $holder.Id) { "slot 1 read as $($held | ConvertTo-Json -Compress) while its holder ran" }
        }
        finally {
            $holder.Kill()
            $holder.WaitForExit()
        }

        $freed = @(Get-RunSlot -Directory $slots)[0]
        $taken = Invoke-HeavyRun -Directory $slots { @(Get-RunSlot -Directory $slots)[0].ProcessId } 6>$null

        if ($freed.Held) { 'slot 1 stayed held after its holder ended' }
        if ($taken -ne $PID) { "the next run didn't take slot 1: its holder read as $taken" }
    }

    'an integration branch starts at dev''s tip, takes agents'' work, and lands where CI''s full workflow passed on its pushed tip' = {
        $repository = New-TestRepository -Name 'integration'
        $started = Start-IntegrationBranch -Name 'work' -Path $repository.Clone

        if ($started.Branch -cne 'integration/work' -or $started.Commit -cne $repository.First) { "the branch started as $($started | ConvertTo-Json -Compress)" }

        $again = try { $null = Start-IntegrationBranch -Name 'work' -Path $repository.Clone } catch { $_.Exception.Message }
        if (-not $again) { 'a second integration branch of the same name was started' }

        $agent = Join-Path $repository.Directory 'agent'
        $null = Invoke-TestGit -Path $repository.Clone -Arguments 'worktree', 'add', '--quiet', '-b', 'feature/item', $agent, 'integration/work'
        $item = New-TestCommit -Path $agent -Name 'item'
        $null = Invoke-TestGit -Path $agent -Arguments 'push', '--quiet', '.', 'HEAD:integration/work'
        $land = { try { $null = Complete-IntegrationBranch -Name 'work' -Workflow 'full.yml' -Repository 'sample-org/sample' -Path $repository.Clone; $null } catch { $_.Exception.Message } }

        try {
            . $useIntegrationGh
            $global:IntegrationPassed = @($item)
            $unpushed = & $land

            $null = Invoke-TestGit -Path $repository.Clone -Arguments 'push', '--quiet', 'origin', 'integration/work'
            $global:IntegrationPassed = @($repository.First)
            $unpassed = & $land

            $global:IntegrationPassed = @($item)
            $landed = Complete-IntegrationBranch -Name 'work' -Workflow 'full.yml' -Repository 'sample-org/sample' -Path $repository.Clone
        }
        finally {
            $global:IntegrationPassed = @()
            Remove-Item -Path Function:\gh -ErrorAction SilentlyContinue
        }

        $dev = Invoke-TestGit -Path $repository.Remote -Arguments 'rev-parse', 'dev'
        $branches = Invoke-TestGit -Path $repository.Clone -Arguments 'branch', '--list', 'integration/*'
        $remoteBranches = Invoke-TestGit -Path $repository.Remote -Arguments 'branch', '--list', 'integration/*'

        if ($unpushed -notmatch "isn't pushed") { "a branch CI never saw landed, or was refused as: $unpushed" }
        if ($unpassed -notmatch "full.yml hasn't passed") { "a tip the full workflow didn't pass on landed, or was refused as: $unpassed" }
        if ($dev -cne $item -or $landed.Commit -cne $item -or $landed.Previous -cne $repository.First -or $landed.Run -ne 7) { "dev is at $dev after landing $item, which was reported as $($landed | ConvertTo-Json -Compress)" }
        if ($branches -or $remoteBranches) { "the integration branch stayed: $branches $remoteBranches" }
    }

    'an integration branch doesn''t land where its pushed tip isn''t its own, or once dev has moved past where it started' = {
        $repository = New-TestRepository -Name 'integration-moved'
        $null = Start-IntegrationBranch -Name 'work' -Path $repository.Clone
        $null = Invoke-TestGit -Path $repository.Clone -Arguments 'switch', '--quiet', 'integration/work'
        $item = New-TestCommit -Path $repository.Clone -Name 'item'
        $null = Invoke-TestGit -Path $repository.Clone -Arguments 'push', '--quiet', 'origin', 'integration/work'
        $later = New-TestCommit -Path $repository.Clone -Name 'later'
        $null = Invoke-TestGit -Path $repository.Clone -Arguments 'switch', '--quiet', '--detach', 'dev'
        $land = { try { $null = Complete-IntegrationBranch -Name 'work' -Workflow 'full.yml' -Repository 'sample-org/sample' -Path $repository.Clone; $null } catch { $_.Exception.Message } }

        try {
            . $useIntegrationGh
            $global:IntegrationPassed = @($item, $later)
            $behind = & $land

            $null = Invoke-TestGit -Path $repository.Clone -Arguments 'push', '--quiet', 'origin', 'integration/work'
            $other = Join-Path $repository.Directory 'other'
            $null = Invoke-TestGit -Path $repository.Directory -Arguments 'clone', '--quiet', '--branch', 'dev', $repository.Remote, $other
            $moved = New-TestCommit -Path $other -Name 'moved'
            $null = Invoke-TestGit -Path $other -Arguments 'push', '--quiet', 'origin', 'dev'
            $refused = & $land
        }
        finally {
            $global:IntegrationPassed = @()
            Remove-Item -Path Function:\gh -ErrorAction SilentlyContinue
        }

        $dev = Invoke-TestGit -Path $repository.Remote -Arguments 'rev-parse', 'dev'

        if ($behind -notmatch 'and the local one at') { "a local branch past its pushed tip landed, or was refused as: $behind" }
        if ($refused -notmatch 'rebase the branch onto dev') { "a branch over a dev that had moved landed, or was refused as: $refused" }
        if ($dev -cne $moved) { "dev is at $dev rather than where it moved, $moved" }
    }
    'the machine check finds a process left running and a volume short of space, and passes a clear machine' = {
        $left = Start-PowerShell 'Start-Sleep -Seconds 600'

        try {
            $busy = @(Test-Machine -ClockReference '' -Process 'pwsh' -MinimumFreeSpace ([long]::MaxValue) -Path $scratch)
            $clear = @(Test-Machine -ClockReference '' -Process "dev-workflows-absent-$($left.Id)" -MinimumFreeSpace 1 -Path $scratch)
        }
        finally {
            $left.Kill()
            $left.WaitForExit()
        }

        $busyChecks = ($busy | ForEach-Object { "$($_.Check):$($_.Holds)" }) -join ','
        $clearChecks = ($clear | ForEach-Object { "$($_.Check):$($_.Holds)" }) -join ','

        if ($busyChecks -cne 'Disk:False,Processes:False') { "the busy machine's checks read $busyChecks" }
        elseif (-not $busy[1].Detail.Contains("pwsh ($($left.Id))")) { "the process left running wasn't named: $($busy[1].Detail)" }
        if ($clearChecks -cne 'Disk:True,Processes:True') { "the clear machine's checks read $clearChecks" }
    }

    'the machine check reads the machine''s clock against a server''s Date, allowing for its second' = {
        $servers = foreach ($skew in 0, 3600, -3600) {
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
            $listener.Start()
            $job = Start-ThreadJob -ArgumentList $listener, $skew -ScriptBlock {
                param($Listener, $Skew)

                # The server answers until its listener stops, which ends the wait for the next client.
                while ($true) {
                    try {
                        $client = $Listener.AcceptTcpClient()
                    }
                    catch {
                        break
                    }

                    try {
                        $stream = $client.GetStream()
                        $reader = [System.IO.StreamReader]::new($stream)
                        while ($reader.ReadLine()) { }
                        $date = [DateTimeOffset]::UtcNow.AddSeconds($Skew).ToString('r', [cultureinfo]::InvariantCulture)
                        $answer = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nDate: $date`r`nContent-Length: 0`r`nConnection: close`r`n`r`n")
                        $stream.Write($answer, 0, $answer.Length)
                    }
                    finally {
                        $client.Dispose()
                    }
                }
            }

            [pscustomobject]@{ Skew = $skew; Listener = $listener; Job = $job; Address = "http://127.0.0.1:$($listener.LocalEndpoint.Port)/" }
        }

        try {
            foreach ($server in $servers) {
                $clock = @(Test-Machine -ClockReference $server.Address -MinimumFreeSpace 1 -Path $scratch) | Where-Object Check -ceq 'Clock'
                $expected = switch ($server.Skew) { 0 { 'within' } 3600 { 'behind' } -3600 { 'ahead of' } }

                if (-not $clock) { "a server $($server.Skew) s off gave no clock result" }
                elseif ($clock.Holds -ne ($server.Skew -eq 0) -or -not $clock.Detail.Contains($expected)) { "a server $($server.Skew) s off read as: $($clock.Detail)" }
            }
        }
        finally {
            foreach ($server in $servers) {
                $server.Listener.Stop()
                $null = Wait-Job -Job $server.Job -Timeout 60
                Remove-Job -Job $server.Job -Force
            }
        }
    }

    'the machine check reads Docker''s clock and the containers earlier runs left' = {
        $global:DevWorkflowsDocker = @{ Answers = $true; Skew = 0; Names = @('app-test-1', 'app-other') }

        # Docker, as the cases make it answer.
        function global:docker {
            $global:LASTEXITCODE = 0

            if (-not $global:DevWorkflowsDocker.Answers) {
                $global:LASTEXITCODE = 1
                return 'Cannot connect to the Docker daemon.'
            }

            if ($args[0] -ceq 'info') {
                [DateTimeOffset]::UtcNow.AddSeconds($global:DevWorkflowsDocker.Skew).ToString("yyyy-MM-dd'T'HH:mm:ss.fffffff", [cultureinfo]::InvariantCulture) + '89Z'
            }
            elseif ($args[0] -ceq 'ps') {
                $global:DevWorkflowsDocker.Names
            }
        }

        $read = { (@(Test-Machine -ClockReference '' -Container 'app-test-*' -MinimumFreeSpace 1 -Path $scratch) | Where-Object Check -cne 'Disk' | ForEach-Object { "$($_.Check):$($_.Holds):$($_.Detail)" }) -join ' | ' }

        try {
            $left = & $read
            $global:DevWorkflowsDocker.Names = @('app-other')
            $clear = & $read
            $global:DevWorkflowsDocker.Skew = -3600
            $behind = & $read
            $global:DevWorkflowsDocker.Answers = $false
            $down = & $read
        }
        finally {
            Remove-Item -LiteralPath 'function:global:docker'
            Remove-Variable -Name DevWorkflowsDocker -Scope Global
        }

        if ($left -notlike 'Docker:True:*Containers:False:Left: app-test-1') { "containers left read as: $left" }
        if ($clear -notlike 'Docker:True:*Containers:True:*') { "no containers left read as: $clear" }
        if ($behind -notlike "Docker:False:Docker's clock is 36*s behind the machine's*") { "Docker's clock an hour behind read as: $behind" }
        if ($down -notlike "Docker:False:Docker's engine doesn't answer*" -or $down -like '*Containers*') { "Docker not answering read as: $down" }
    }

    'the CI watcher check holds for a successful run within a day, and fails for an older one, none, or runs it can''t read' = {
        $now = [datetimeoffset]::new(2026, 12, 10, 12, 0, 0, [timespan]::Zero)
        $global:WatcherCheck = [pscustomobject]@{ Runs = @(); Refused = $false; Paths = [System.Collections.Generic.List[string]]::new() }

        # The gh command, answering the watcher's runs list with the runs $global:WatcherCheck holds.
        function global:gh {
            $global:WatcherCheck.Paths.Add("$($args[1])")

            if ($global:WatcherCheck.Refused) {
                $global:LASTEXITCODE = 1
                return 'gh: Not Found (HTTP 404)'
            }

            $global:LASTEXITCODE = 0
            @{ total_count = $global:WatcherCheck.Runs.Count; workflow_runs = @($global:WatcherCheck.Runs) } | ConvertTo-Json -Depth 5 -Compress
        }

        $successAgo = { param([double] $Hours) @{ id = 5; status = 'completed'; conclusion = 'success'; run_started_at = $now.AddHours(-$Hours).ToString('o'); html_url = 'https://github.com/owner/automation/actions/runs/5' } }
        $absentRecord = Join-Path $scratch 'no-setup' 'last-run.json'
        $read = { param([hashtable] $Arguments = @{}) @(Test-CIWatcher -Now $now -SetupRecord $absentRecord @Arguments) }

        try {
            $global:WatcherCheck.Runs = @(& $successAgo 23)
            $recent = & $read
            $global:WatcherCheck.Runs = @(& $successAgo 25)
            $old = & $read
            $failures = Write-CheckResult -Title 'The CI watcher' -Result $old 6>$null
            $global:WatcherCheck.Runs = @()
            $none = & $read
            $global:WatcherCheck.Refused = $true
            $refused = & $read
            $global:WatcherCheck.Refused = $false
            $global:WatcherCheck.Runs = @(& $successAgo 1)
            $elsewhere = & $read @{ Repository = 'sample-org/scheduler'; Workflow = 'watch.yml' }
        }
        finally {
            $paths = @($global:WatcherCheck.Paths)
            Remove-Item -Path Function:\gh -ErrorAction SilentlyContinue
            Remove-Variable -Name WatcherCheck -Scope Global -ErrorAction SilentlyContinue
        }

        $describe = { param($Result) ($Result | ForEach-Object { "$($_.Check):$($_.Holds):$($_.Detail)" }) -join ' | ' }

        if ((& $describe $recent) -cne 'CI watcher:True:Its latest successful run started at 2026-12-09 13:00 UTC, 23.0 hours ago: https://github.com/owner/automation/actions/runs/5') { "a success 23 hours old read as: $(& $describe $recent)" }
        if ((& $describe $old) -cne 'CI watcher:False:Its latest successful run started at 2026-12-09 11:00 UTC, 25.0 hours ago, more than a day: https://github.com/owner/automation/actions/runs/5') { "a success 25 hours old read as: $(& $describe $old)" }
        if ($failures -ne 1) { "Write-CheckResult counted $failures failures in a success more than a day old" }
        if ((& $describe $none) -cne 'CI watcher:False:watch-ci.yml in AlonSoft-net/automation has no successful run') { "a watcher with no success read as: $(& $describe $none)" }
        if ((& $describe $refused) -notlike "CI watcher:False:The runs of watch-ci.yml in AlonSoft-net/automation couldn't be read: *HTTP 404*") { "runs gh couldn't read read as: $(& $describe $refused)" }
        if (-not (& $describe $elsewhere).StartsWith('CI watcher:True:')) { "a recent success of another watcher read as: $(& $describe $elsewhere)" }

        $expected = @('repos/AlonSoft-net/automation/actions/workflows/watch-ci.yml/runs?status=success&per_page=1') * 4 + @('repos/sample-org/scheduler/actions/workflows/watch.yml/runs?status=success&per_page=1')
        if (($paths -join ' ') -cne ($expected -join ' ')) { "the watcher's runs were read as $($paths -join ', ')" }

        # The setup command's record, where this machine keeps one, adds a result of its own.
        $records = Join-Path $scratch 'setup-records'
        $null = New-Item -ItemType Directory -Force -Path $records
        $setup = {
            param([string] $Text)
            $path = Join-Path $records "$([guid]::NewGuid().ToString('N')).json"
            [System.IO.File]::WriteAllText($path, $Text)
            function global:gh { $global:LASTEXITCODE = 0; @{ workflow_runs = @(@{ id = 5; status = 'completed'; conclusion = 'success'; run_started_at = $now.AddHours(-1).ToString('o'); html_url = 'https://github.com/owner/automation/actions/runs/5' }) } | ConvertTo-Json -Depth 5 -Compress }
            try { $result = @(Test-CIWatcher -Now $now -SetupRecord $path) } finally { Remove-Item -Path Function:\gh -ErrorAction SilentlyContinue }
            ($result | Select-Object -Skip 1 | ForEach-Object { "$($_.Check):$($_.Holds):$($_.Detail)" }) -join ' | '
        }
        $passedRecent = & $setup '{ "finishedAt": "2026-12-10T06:31:00+00:00", "passed": true, "changes": [], "problems": [] }'
        $failedRecent = & $setup '{ "finishedAt": "2026-12-10T06:31:00+00:00", "passed": false, "changes": [], "problems": ["One thing failed.", "Another did."] }'
        $passedOld = & $setup '{ "finishedAt": "2026-12-08T06:31:00+00:00", "passed": true, "changes": [], "problems": [] }'
        $unreadable = & $setup '{ "finishedAt": "yesterday", "passed": true }'

        if ($passedRecent -cne 'Automation setup:True:Its last run passed, finished at 2026-12-10 06:31 UTC') { "a recent setup run that passed read as: $passedRecent" }
        if ($failedRecent -cne 'Automation setup:False:Its last run, finished at 2026-12-10 06:31 UTC, failed: One thing failed. Another did.') { "a recent setup run that failed read as: $failedRecent" }
        if ($passedOld -notlike 'Automation setup:False:Its last run finished at 2026-12-08 06:31 UTC, more than two days ago, so its daily run stopped: *') { "a setup run older than two days read as: $passedOld" }
        if ($unreadable -notlike 'Automation setup:False:Its record * can''t be read: *') { "an unreadable setup record read as: $unreadable" }
        if (@($recent).Count -ne 1) { "a machine without a setup record had $(@($recent).Count) results" }
    }

    'a project''s dev-workflows.json enables the jobs it names with their settings, and a file of any other shape is refused' = {
        $full = ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text '{ "watcher": { "schedules": [{ "workflow": "ci.yml", "period": "1d" }, { "workflow": "canary.yaml", "period": "30m" }], "minutesBudget": 3000 }, "sdkTaker": {}, "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
        $watcherOnly = ConvertFrom-ProjectFile -Repository 'sample-org/watched' -Text '{ "watcher": {} }'
        $nothing = ConvertFrom-ProjectFile -Repository 'sample-org/idle' -Text '{}'
        $rulesetsOnly = ConvertFrom-ProjectFile -Repository 'sample-org/ruled' -Text '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'

        if ($full.Repository -cne 'sample-org/sample' -or $full.Owner -cne 'sample-org' -or $full.Name -cne 'sample' -or -not $full.Enrolled) { "the full file read as $($full | ConvertTo-Json -Compress -Depth 4)" }
        if ((($full.Watcher.Schedules | ForEach-Object { "$($_.Workflow)@$($_.Period)" }) -join ',') -cne 'ci.yml@1.00:00:00,canary.yaml@00:30:00') { "the schedules read as $(($full.Watcher.Schedules | ForEach-Object { "$($_.Workflow)@$($_.Period)" }) -join ',')" }
        if ($full.Watcher.MinutesBudget -ne 3000) { "the budget read as $($full.Watcher.MinutesBudget)" }
        if ($null -eq $full.SdkTaker) { 'sdkTaker read as off' }
        if ($full.Rulesets.GateCheck -cne 'Gate' -or $full.Rulesets.PromotionCheck -cne 'Promotion') { "the rulesets read as $($full.Rulesets | ConvertTo-Json -Compress)" }
        if (-not $watcherOnly.Enrolled -or $null -eq $watcherOnly.Watcher -or $watcherOnly.Watcher.Schedules.Count -ne 0 -or $null -ne $watcherOnly.Watcher.MinutesBudget) { "a watcher with no settings read as $($watcherOnly.Watcher | ConvertTo-Json -Compress)" }
        if ($null -ne $watcherOnly.SdkTaker -or $null -ne $watcherOnly.Rulesets) { 'a file naming the watcher alone enabled another job' }
        if ($nothing.Enrolled) { 'a file enabling no job read as enrolled' }
        if ($rulesetsOnly.Enrolled -or $null -eq $rulesetsOnly.Rulesets) { 'a file enabling the rulesets alone read as enrolled in the App, or without its rulesets' }

        $refusals = [ordered]@{
            'not JSON'                  = @('{ watcher', "isn't JSON")
            'a list'                    = @('[]', "isn't an object")
            'an unknown job'            = @('{ "deploy": {} }', 'holds deploy, where it takes watcher, sdkTaker and rulesets')
            'a job that is no object'   = @('{ "sdkTaker": true }', 'gives sdkTaker as something other than an object')
            'an unknown watcher key'    = @('{ "watcher": { "period": "1d" } }', 'gives watcher period, where it takes schedules and minutesBudget')
            'a budget of no minutes'    = @('{ "watcher": { "minutesBudget": 0 } }', "gives watcher a minutesBudget that isn't a count of minutes")
            'a budget as text'          = @('{ "watcher": { "minutesBudget": "3000" } }', "gives watcher a minutesBudget that isn't a count of minutes")
            'schedules as an object'    = @('{ "watcher": { "schedules": {} } }', "gives watcher schedules that aren't a list")
            'a period without a unit'   = @('{ "watcher": { "schedules": [{ "workflow": "ci.yml", "period": "6" }] } }', "names a schedule that isn't a workflow file and its period")
            'a workflow that is no file' = @('{ "watcher": { "schedules": [{ "workflow": "ci", "period": "6h" }] } }', "names a schedule that isn't a workflow file and its period")
            'a taker setting'           = @('{ "sdkTaker": { "branch": "dev" } }', 'gives sdkTaker branch, where it takes no setting')
            'a ruleset without a gate'  = @('{ "rulesets": { "promotionCheck": "Promotion" } }', 'gives rulesets no gateCheck, the name of the check')
        }

        foreach ($case in $refusals.Keys) {
            $text, $expected = $refusals[$case]

            try {
                $null = ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text $text
                "$case was read"
            }
            catch {
                if (-not $_.Exception.Message.StartsWith("sample-org/sample's dev-workflows.json ") -or -not $_.Exception.Message.Contains($expected)) { "$case was refused as: $($_.Exception.Message)" }
            }
        }
    }

    'a repository''s dev-workflows.json is read from dev where it has that branch, else from its default branch, and a branch without one reads as nothing' = {
        $encode = { param([string] $Text) [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Text)) }
        $global:ProjectFiles = [pscustomobject]@{
            Branches = @{ 'sample-org/with-dev' = 'dev'; 'sample-org/absent' = 'dev'; 'sample-org/folder' = 'dev' }
            Defaults = @{ 'sample-org/no-dev' = 'trunk' }
            Files    = @{
                'sample-org/with-dev@dev'  = @{ type = 'file'; path = 'dev-workflows.json'; content = (& $encode "$([char] 0xFEFF){ `"watcher`": {} }`n") }
                'sample-org/no-dev@trunk'  = @{ type = 'file'; path = 'dev-workflows.json'; content = (& $encode '{ "sdkTaker": {} }') }
                'sample-org/given@main'    = @{ type = 'file'; path = 'dev-workflows.json'; content = (& $encode '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }') }
                'sample-org/folder@dev'    = @(@{ type = 'file'; path = 'dev-workflows.json/a.json'; name = 'a.json' })
            }
            Paths    = [System.Collections.Generic.List[string]]::new()
        }

        # The gh command, answering the branches, the repositories and the files $global:ProjectFiles holds, and Not Found
        # for anything else.
        function global:gh {
            $path = "$($args[1])"
            $global:ProjectFiles.Paths.Add($path)
            $global:LASTEXITCODE = 0

            if ($path -match '^repos/([^/]+/[^/]+)/branches/(.+)$' -and $global:ProjectFiles.Branches[$Matches[1]] -ceq $Matches[2]) { return "{`"name`":`"$($Matches[2])`"}" }
            if ($path -match '^repos/([^/]+/[^/]+)$' -and $global:ProjectFiles.Defaults.ContainsKey($Matches[1])) { return "{`"default_branch`":`"$($global:ProjectFiles.Defaults[$Matches[1]])`"}" }
            if ($path -match '^repos/([^/]+/[^/]+)/contents/dev-workflows\.json\?ref=(.+)$' -and $global:ProjectFiles.Files.ContainsKey("$($Matches[1])@$($Matches[2])")) {
                return ConvertTo-Json -InputObject $global:ProjectFiles.Files["$($Matches[1])@$($Matches[2])"] -Compress -Depth 4
            }

            $global:LASTEXITCODE = 1
            'gh: Not Found (HTTP 404)'
        }

        try {
            $onDev = Read-ProjectFile -Repository 'sample-org/with-dev'
            $onDefault = Read-ProjectFile -Repository 'sample-org/no-dev'
            $given = Read-ProjectFile -Repository 'sample-org/given' -DefaultBranch 'main'
            $absent = @(Read-ProjectFile -Repository 'sample-org/absent')
            $folder = try { $null = Read-ProjectFile -Repository 'sample-org/folder'; $null } catch { $_.Exception.Message }
        }
        finally {
            $paths = @($global:ProjectFiles.Paths)
            Remove-Item -Path Function:\gh -ErrorAction SilentlyContinue
            Remove-Variable -Name ProjectFiles -Scope Global -ErrorAction SilentlyContinue
        }

        if ($onDev.Ref -cne 'dev' -or $null -eq $onDev.Watcher -or $onDev.Repository -cne 'sample-org/with-dev') { "a file on dev, after a byte order mark, read as $($onDev | ConvertTo-Json -Compress -Depth 4)" }
        if ($onDefault.Ref -cne 'trunk' -or $null -eq $onDefault.SdkTaker) { "a file on the default branch of a repository without dev read as $($onDefault | ConvertTo-Json -Compress -Depth 4)" }
        if ($given.Ref -cne 'main' -or $null -eq $given.Rulesets) { "a file on a default branch given read as $($given | ConvertTo-Json -Compress -Depth 4)" }
        if ($absent.Count -ne 0) { "a branch without the file read as $($absent | ConvertTo-Json -Compress -Depth 4)" }
        if ($folder -cne "sample-org/folder's dev-workflows.json on dev isn't a file.") { "a folder of the file's name was read as: $folder" }
        if ($paths -ccontains 'repos/sample-org/given') { 'the default branch was read from GitHub where it was given' }
        if (-not ($paths -ccontains 'repos/sample-org/no-dev')) { 'the default branch wasn''t read from GitHub where it wasn''t given' }
    }

    'the setup command keeps the App''s installations, the rulesets and the automation repository in step with the projects'' files, goes on past each step GitHub refuses, and a run with nothing to change changes nothing' = {
        # GitHub as a PowerShell of its own reads it: gh and the sign-in endpoints answer from the state in the file
        # SYNC_STATE names, keep what each write changes there, and record each call there, so each run of the command
        # sees what the runs before it changed. A call with a token other than the App's latest refuses.
        $fake = @'
$env:GH_TOKEN = $null
function Read-SyncState { Get-Content -LiteralPath $env:SYNC_STATE -Raw | ConvertFrom-Json -AsHashtable }
function Save-SyncState { param($State) [System.IO.File]::WriteAllText($env:SYNC_STATE, ($State | ConvertTo-Json -Depth 20)) }
function global:gh {
    $global:LASTEXITCODE = 0
    $state = Read-SyncState
    $stdin = @($input) -join "`n"

    if ($args[0] -ceq 'secret') {
        $state.secrets[$args[2]] = $stdin
        $state.calls += "SECRET $($args[2]) in $($args[4])"
        Save-SyncState $state
        return
    }

    $path = "$($args[1])"
    $method = 'GET'
    for ($index = 2; $index -lt $args.Count; $index++) { if ("$($args[$index])" -ceq '-X') { $method = "$($args[$index + 1])" } }
    $asApp = [bool] $env:GH_TOKEN

    if ($asApp -and $env:GH_TOKEN -cne $state.access) {
        $global:LASTEXITCODE = 1
        return 'gh: Bad credentials (HTTP 401)'
    }

    $state.calls += "$method $path$(if ($asApp) { ' as the App' })"
    $body = if ($stdin) { $stdin | ConvertFrom-Json -AsHashtable } else { $null }
    $firstPage = $path -notmatch '[?&]page=([2-9]|\d\d)'
    $ref = if ($path -match '[?&]ref=([^&]+)') { [uri]::UnescapeDataString($Matches[1]) } else { '' }
    $all = @($state.repositories.Values | ForEach-Object { $_ })
    $answer = $null
    $status = 404

    switch -Regex ("$method $($path -replace '\?.*$', '')") {
        { $state.refused -ccontains $_ } { $status = 403; break }
        '^GET user$' { $answer = @{ login = 'maintainer' }; break }
        '^GET repos/[^/]+/[^/]+/commits/[0-9a-f]{40}$' { $answer = @{ sha = 'found' }; break }
        '^GET user/installations$' { if ($asApp) { $answer = @{ total_count = $state.installations.Count; installations = @(if ($firstPage) { $state.installations }) } }; break }
        '^GET orgs/([^/]+)/repos$' { if (-not $asApp) { $answer = @(if ($firstPage) { $state.repositories[$Matches[1]] }) }; break }
        '^GET repos/([^/]+/[^/]+)/branches/dev$' { if ($state.branches -ccontains $Matches[1]) { $answer = @{ name = 'dev' } }; break }
        '^GET repos/([^/]+/[^/]+)/contents/\.claude/dev-workflows\.json$' {
            $key = "$($Matches[1])@$ref"
            if ($state.releases.Contains($key)) { $answer = @{ type = 'file'; path = '.claude/dev-workflows.json'; content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($state.releases[$key])) } }
            break
        }
        '^GET repos/([^/]+/[^/]+)/contents/dev-workflows\.json$' {
            $key = "$($Matches[1])@$ref"
            if ($state.files.Contains($key)) { $answer = @{ type = 'file'; path = 'dev-workflows.json'; content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($state.files[$key])) } }
            break
        }
        '^GET user/installations/(\d+)/repositories$' {
            if ($asApp) { $held = @($state.installed[$Matches[1]]); $answer = @{ total_count = $held.Count; repositories = @(if ($firstPage) { $all | Where-Object { $held -contains $_.id } }) } }
            break
        }
        '^PUT user/installations/(\d+)/repositories/(\d+)$' { if ($asApp) { $state.installed[$Matches[1]] = @($state.installed[$Matches[1]]) + [long] $Matches[2]; $answer = '' }; break }
        '^DELETE user/installations/(\d+)/repositories/(\d+)$' {
            if ($asApp) {
                $left = @($state.installed[$Matches[1]] | Where-Object { $_ -ne [long] $Matches[2] })
                if ($left.Count -eq 0) { $status = 422 } else { $state.installed[$Matches[1]] = $left; $answer = '' }
            }
            break
        }
        '^GET repos/([^/]+/[^/]+)/branches/main$' { $answer = @{ name = 'main' }; break }
        '^GET repos/([^/]+/[^/]+)$' { $held = $all | Where-Object { $_.full_name -ceq $Matches[1] } | Select-Object -First 1; $answer = @{ default_branch = $(if ($held) { $held.default_branch } else { 'main' }); owner = @{ type = 'Organization' } }; break }
        '^PATCH repos/([^/]+/[^/]+)$' { $held = $all | Where-Object { $_.full_name -ceq $Matches[1] } | Select-Object -First 1; if ($held) { $held.default_branch = $body.default_branch; $answer = @{ default_branch = $body.default_branch } }; break }
        '^GET repos/([^/]+/[^/]+)/rulesets$' { $repository = $Matches[1]; $answer = @(@($state.rulesets[$repository]) | Where-Object { $_ } | ForEach-Object { @{ id = $_.id; name = $_.body.name; source_type = 'Repository'; source = $repository } }); break }
        '^GET repos/([^/]+/[^/]+)/rulesets/(\d+)$' { $held = @($state.rulesets[$Matches[1]]) | Where-Object { $_ -and $_.id -eq [long] $Matches[2] }; if ($held) { $answer = $held.body }; break }
        '^POST repos/([^/]+/[^/]+)/rulesets$' { $state.nextRuleset++; $state.rulesets[$Matches[1]] = @(@($state.rulesets[$Matches[1]]) | Where-Object { $_ }) + @{ id = $state.nextRuleset; body = $body }; $answer = @{ id = $state.nextRuleset }; break }
        '^PUT repos/([^/]+/[^/]+)/rulesets/(\d+)$' { $answer = @{ id = [long] $Matches[2] }; break }
        '^GET repos/[^/]+/[^/]+/contents/\.github/workflows$' { if ($state.workflows.Count -gt 0) { $answer = @($state.workflows.Keys | Sort-Object | ForEach-Object { @{ name = $_.Split('/')[-1]; path = $_; type = 'file' } }) }; break }
        '^GET repos/[^/]+/[^/]+/contents/(\.github/workflows/.+)$' { if ($state.workflows.Contains($Matches[1])) { $answer = $state.workflows[$Matches[1]] }; break }
        '^GET repos/[^/]+/[^/]+/contents/automation/workflows$' { if ($ref -match '^[0-9a-f]{40}$') { $answer = @($state.templates.Keys | Sort-Object | ForEach-Object { @{ name = $_; path = "automation/workflows/$_"; type = 'file' } }) }; break }
        '^GET repos/[^/]+/[^/]+/contents/automation/workflows/([^/]+)$' { $name = $Matches[1]; if ($ref -match '^[0-9a-f]{40}$' -and $state.templates.Contains($name)) { $answer = @{ content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($state.templates[$name])) } }; break }
        '^PUT repos/[^/]+/[^/]+/contents/(\.github/workflows/.+)$' { $state.written++; $state.workflows[$Matches[1]] = @{ content = $body.content; sha = "workflow-$($state.written)" }; $answer = @{ content = @{ sha = "workflow-$($state.written)" } }; break }
        '^GET repos/[^/]+/[^/]+/actions/variables/(\w+)$' { if ($state.variables.Contains($Matches[1])) { $answer = @{ name = $Matches[1]; value = $state.variables[$Matches[1]] } }; break }
        '^POST repos/[^/]+/[^/]+/actions/variables$' { $state.variables[$body.name] = $body.value; $answer = ''; break }
        '^PATCH repos/[^/]+/[^/]+/actions/variables/(\w+)$' { $state.variables[$Matches[1]] = $body.value; $answer = ''; break }
        '^GET repos/[^/]+/[^/]+/actions/secrets/(\w+)$' { if ($state.secrets.Contains($Matches[1])) { $answer = @{ name = $Matches[1] } }; break }
    }

    Save-SyncState $state

    if ($null -eq $answer) {
        $global:LASTEXITCODE = 1
        return "gh: the stand-in refused $method $path (HTTP $status)"
    }

    if ($answer -is [string]) { return $answer }
    ConvertTo-Json -InputObject $answer -Depth 20 -Compress
}
function global:Invoke-RestMethod {
    param([string] $Method = 'GET', [string] $Uri, [hashtable] $Headers, [hashtable] $Body)
    $state = Read-SyncState
    $state.calls += "SIGN-IN $Method $Uri$(if ($Body -and $Body['grant_type']) { " $($Body['grant_type'])" })"

    try {
        if ($Uri -ceq 'https://web.example/login/device/code' -and $Body['client_id'] -ceq 'Iv-sample') {
            return [pscustomobject]@{ device_code = 'device-1'; user_code = 'ABCD-1234'; verification_uri = 'https://github.com/login/device'; expires_in = 900; interval = 0 }
        }

        if ($Uri -ceq 'https://web.example/login/oauth/access_token' -and $Body['client_id'] -ceq 'Iv-sample') {
            if ($Body['grant_type'] -ceq 'urn:ietf:params:oauth:grant-type:device_code' -and $Body['device_code'] -ceq 'device-1') {
                if ($state.unavailable -gt 0) {
                    $state.unavailable--
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 503 (Service Unavailable).', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::ServiceUnavailable))
                }
                if ($state.pending -gt 0) { $state.pending--; return [pscustomobject]@{ error = 'authorization_pending' } }
            }
            elseif ($Body['grant_type'] -ceq 'refresh_token') {
                if ($Body['refresh_token'] -cne $state.refresh) { return [pscustomobject]@{ error = 'bad_refresh_token' } }
            }
            else {
                throw "The stand-in can't sign in with $($Body | ConvertTo-Json -Compress)"
            }

            $state.issued++
            $state.access = "user-token-$($state.issued)"
            $state.refresh = "refresh-token-$($state.issued)"
            return [pscustomobject]@{ access_token = $state.access; refresh_token = $state.refresh; expires_in = 28800 }
        }

        if ($Uri -ceq 'https://api.example/app' -and $Headers['Authorization'] -like 'Bearer *.*.*') {
            return [pscustomobject]@{ client_id = 'Iv-sample' }
        }

        throw "The stand-in has no answer for $Method $Uri"
    }
    finally {
        Save-SyncState $state
    }
}
'@
        $directory = Join-Path $scratch 'sync'
        $null = New-Item -ItemType Directory -Force -Path $directory
        $statePath = Join-Path $directory 'state.json'
        $tokenPath = Join-Path $directory 'automation' 'Iv-sample.token'
        $keyPath = Join-Path $directory 'app.private-key.pem'
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $pem = $rsa.ExportRSAPrivateKeyPem()
        $rsa.Dispose()
        [System.IO.File]::WriteAllText($keyPath, $pem)
        # A Dev Workflows home holding release 9.9.9 alone, whose Gate definition also covers marker/* branches.
        $devWorkflowsHome = Join-Path $directory 'home'
        $pinnedRulesets = Join-Path $devWorkflowsHome 'v9.9.9' 'rulesets'
        $null = New-Item -ItemType Directory -Force -Path $pinnedRulesets
        Copy-Item -Path (Join-Path $root 'rulesets' '*.json') -Destination $pinnedRulesets
        $pinnedGate = Get-Content -LiteralPath (Join-Path $pinnedRulesets 'gate.json') -Raw | ConvertFrom-Json -AsHashtable
        $pinnedGate['conditions']['ref_name']['include'] = @($pinnedGate['conditions']['ref_name']['include']) + 'refs/heads/marker/*'
        [System.IO.File]::WriteAllText((Join-Path $pinnedRulesets 'gate.json'), ($pinnedGate | ConvertTo-Json -Depth 20))
        $repository = { param([long] $Id, [string] $Name, [string] $Owner = 'sample-org', [switch] $Archived, [string] $DefaultBranch = 'main') @{ id = $Id; full_name = "$Owner/$Name"; name = $Name; default_branch = $DefaultBranch; archived = [bool] $Archived; owner = @{ login = $Owner } } }
        $refused = @('GET orgs/third-org/repos', 'GET repos/sample-org/Broken.App', 'PUT user/installations/11/repositories/14')
        $state = @{
            installations = @(
                @{ id = 15; app_id = 77; account = @{ login = 'third-org'; type = 'Organization' }; repository_selection = 'selected'; suspended_at = $null }
                @{ id = 11; app_id = 77; account = @{ login = 'sample-org'; type = 'Organization' }; repository_selection = 'selected'; suspended_at = $null }
                @{ id = 12; app_id = 77; account = @{ login = 'other-org'; type = 'Organization' }; repository_selection = 'all'; suspended_at = $null }
            )
            installed     = @{ '11' = @(1, 2, 3) }
            repositories  = @{
                'sample-org' = @((& $repository 1 'Kept.App'), (& $repository 2 'Dropped.App'), (& $repository 3 'Unread.App'), (& $repository 14 'Refused.App'), (& $repository 4 'New.App'), (& $repository 5 'Bare.App'), (& $repository 13 'Broken.App'), (& $repository 6 'Ruled.App' -DefaultBranch 'trunk'), (& $repository 7 'Old.App' -Archived), (& $repository 9 'Pinned.App'), (& $repository 10 'Stale.App'))
                'other-org'  = @((& $repository 8 'Wide.App' -Owner 'other-org'))
            }
            branches      = @('sample-org/Kept.App', 'sample-org/Dropped.App', 'sample-org/Unread.App', 'sample-org/New.App', 'other-org/Wide.App')
            files         = @{
                'sample-org/Kept.App@dev'     = '{ "watcher": {} }'
                'sample-org/Unread.App@dev'   = '{ "watcher": { "period": "1d" } }'
                'sample-org/New.App@dev'      = '{ "watcher": {} }'
                'sample-org/Refused.App@main' = '{ "watcher": {} }'
                'sample-org/Broken.App@main'  = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Ruled.App@trunk'  = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Ruled.App@main'   = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Pinned.App@main'  = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Stale.App@main'   = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Old.App@main'     = '{ "watcher": {} }'
                'other-org/Wide.App@dev'      = '{ "sdkTaker": {} }'
            }
            # The Dev Workflows release each repository's .claude/dev-workflows.json records.
            releases      = @{ 'sample-org/Pinned.App@main' = '{ "release": "9.9.9", "files": {} }'; 'sample-org/Stale.App@main' = '{ "release": "0.0.1", "files": {} }' }
            # The calls GitHub refuses: listing the first installation's account, adding a repository to the next
            # installation, and reading a repository the rulesets command holds. The run records each as a problem and goes
            # on to the steps after it.
            refused       = $refused
            rulesets      = @{}
            nextRuleset   = 900
            workflows     = @{}
            templates     = @{ 'take-sdk.yml' = [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' 'take-sdk.yml')); 'watch-ci.yml' = [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' 'watch-ci.yml')) }
            written       = 0
            variables     = @{}
            secrets       = @{}
            calls         = @()
            unavailable   = 1
            pending       = 1
            issued        = 0
            access        = ''
            refresh       = ''
        }
        [System.IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 20))
        $command = Join-Path $root 'commands' 'Sync-Automation.ps1'
        $readState = { Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable }
        $sync = {
            param([string] $Switches)
            $before = @((& $readState).calls).Count
            $log = @(& $pwsh -NoProfile -NonInteractive -Command "$fake`n& '$command' -Repository sample-org/automation -ClientId Iv-sample -TokenPath '$tokenPath' -DevWorkflowsHome '$devWorkflowsHome' -ApiUri https://api.example -WebUri https://web.example $Switches; exit `$LASTEXITCODE" 2>&1 | ForEach-Object { "$_" })
            $code = $LASTEXITCODE
            $calls = @(@((& $readState).calls) | Select-Object -Skip $before)
            [pscustomobject]@{ Text = $log -join "`n"; Code = $code; Calls = $calls; Writes = @($calls | Where-Object { $_ -match '^(PUT|POST|PATCH|DELETE|SECRET) ' -and $refused -cnotcontains ($_ -replace ' as the App$', '') }) }
        }
        $saved = $env:SYNC_STATE
        $env:SYNC_STATE = $statePath
        $commit = (& git -C $root rev-parse HEAD) -join ''
        $lastRun = Join-Path $directory 'automation' 'last-run.json'

        try {
            $described = & $sync "-PrivateKeyPath '$keyPath' -WhatIf$(if ($IsWindows) { ' -Register' })"
            $keptAfterDescribed = Test-Path -LiteralPath $tokenPath
            $keyAfterDescribed = Test-Path -LiteralPath $keyPath
            $recordAfterDescribed = Test-Path -LiteralPath $lastRun
            $applied = & $sync "-PrivateKeyPath '$keyPath'"
            $afterApplied = & $readState
            $appliedRecord = if (Test-Path -LiteralPath $lastRun) { Get-Content -LiteralPath $lastRun -Raw | ConvertFrom-Json } else { $null }
            $tokenText = if (Test-Path -LiteralPath $tokenPath) { [System.IO.File]::ReadAllText($tokenPath) } else { '' }
            $tokenMode = if ($IsWindows -or -not (Test-Path -LiteralPath $tokenPath)) { $null } else { (Get-Item -LiteralPath $tokenPath).UnixFileMode }
            $again = & $sync '-Unattended'
            $againRecord = if (Test-Path -LiteralPath $lastRun) { Get-Content -LiteralPath $lastRun -Raw | ConvertFrom-Json } else { $null }
            $other = 'abcdef0123456789abcdef0123456789abcdef01'
            $moved = & $sync "-Unattended -Commit $other"
            $afterMoved = & $readState
            $kept = & $sync '-Unattended'
            $afterKept = & $readState
            # GitHub refuses one template's write, and then the templates' listing and the variable, and each run goes on to
            # the steps after the refused one.
            $changeState = { param([scriptblock] $Change) $held = & $readState; & $Change $held; [System.IO.File]::WriteAllText($statePath, ($held | ConvertTo-Json -Depth 20)) }
            $third = '0123456789abcdef0123456789abcdef01234567'
            $takeSdkWrite = 'PUT repos/sample-org/automation/contents/.github/workflows/take-sdk.yml'
            $variableRead = 'GET repos/sample-org/automation/actions/variables/APP_CLIENT_ID'
            $templatesListing = @($applied.Calls | Where-Object { $_ -match '^GET repos/[^/]+/[^/]+/contents/automation/workflows\?' } | Select-Object -First 1) -replace '\?.*$', ''
            & $changeState { param($held) $held.refused = @($held.refused) + $takeSdkWrite; $held.variables.Remove('APP_CLIENT_ID') }
            $halfWritten = & $sync "-Unattended -Commit $third"
            $afterHalfWritten = & $readState
            & $changeState { param($held) $held.refused = @(@($held.refused) | Where-Object { $_ -cne $takeSdkWrite }) + $templatesListing + $variableRead; $held.secrets.Remove('APP_PRIVATE_KEY') }
            $unlistedTemplates = & $sync '-Unattended'
            Remove-Item -LiteralPath $tokenPath -ErrorAction SilentlyContinue
            $signedOut = & $sync '-Unattended'
            $registerElsewhere = if ($IsWindows) { $null } else { & $sync '-Register' }
        }
        finally {
            $env:SYNC_STATE = $saved
        }

        $unread = "Failed: sample-org/Unread.App's dev-workflows.json gives watcher period, where it takes schedules and minutesBudget."
        $stale = "Failed: sample-org/Stale.App follows Dev Workflows 0.0.1, whose checkout $(Join-Path $devWorkflowsHome 'v0.0.1') isn't on this machine, so its default branch and rulesets were left as they are. Install that release there, as the README's Dev Workflows home section says."
        $unlisted = "Failed: The App's installation on third-org couldn't be kept in step: gh api GET orgs/third-org/repos?type=all&per_page=100&page=1 failed: gh: the stand-in refused GET orgs/third-org/repos?type=all&per_page=100&page=1 (HTTP 403)"
        $refusedAdd = "Failed: the App's installation on sample-org couldn't add sample-org/Refused.App: gh api PUT user/installations/11/repositories/14 failed: gh: the stand-in refused PUT user/installations/11/repositories/14 (HTTP 403)"
        $broken = "Failed: sample-org/Broken.App's default branch and rulesets couldn't be held: gh api GET repos/sample-org/Broken.App failed: gh: the stand-in refused GET repos/sample-org/Broken.App (HTTP 403)"
        $failedLines = { param($Run) @($Run.Text -split "`n" | Where-Object { $_ -like 'Failed: *' }) -join ' | ' }
        $gateOf = { param($State, $Name) $made = @($State.rulesets[$Name]) | Where-Object { $_ -and $_.body.name -ceq 'Gate' } | Select-Object -First 1; if ($made) { @($made.body.conditions.ref_name.include | Sort-Object) -join ', ' } }

        # The described run signs in and keeps the sign-in, and changes nothing else.
        if ($described.Writes.Count -gt 0) { "the described run wrote: $($described.Writes -join ', ')" }
        if (-not $described.Text.Contains('Sign in to the App as the maintainer: open https://github.com/login/device and enter the code ABCD-1234.')) { "the described run didn't show the sign-in's code: $($described.Text)" }
        if (-not $described.Text.Contains("GitHub's sign-in at login/oauth/access_token answered 503 (Service Unavailable). The command asks again while the code lasts.")) { "the described run didn't wait past GitHub's unavailable sign-in, naming it: $($described.Text)" }
        foreach ($action in 'Add sample-org/New.App', 'Remove sample-org/Dropped.App', 'Write .github/workflows/take-sdk.yml', 'Write .github/workflows/watch-ci.yml', 'Create the variable APP_CLIENT_ID', 'Set the secret APP_PRIVATE_KEY', 'Switch it from trunk to main') {
            if (-not $described.Text.Contains($action)) { "the described run didn't describe '$action': $($described.Text)" }
        }
        if ((& $failedLines $described) -cne "$unlisted | $unread | $broken | $stale") { "the described run failed for more than the account it couldn't list, the file it couldn't read, the repository it couldn't read and the release missing from the home: $(& $failedLines $described)" }
        if ($IsWindows -and -not $described.Text.Contains('Register a daily run at 06:30')) { "the described run didn't describe registering the daily run: $($described.Text)" }
        if (-not $keptAfterDescribed -or -not $keyAfterDescribed -or $recordAfterDescribed) { "after the described run, the sign-in was kept: $keptAfterDescribed, the key was kept: $keyAfterDescribed, a record was written: $recordAfterDescribed" }

        # The applied run refreshes the kept sign-in, enrolls and removes as the files say, and sets the rest up.
        # Each refused step is named, and the run goes on: sample-org's installation is kept after third-org's, New.App is
        # added after Refused.App, and Ruled.App and Pinned.App are held after Broken.App.
        if ($applied.Code -ne 1 -or (& $failedLines $applied) -cne "$unlisted | $unread | $refusedAdd | $broken | $stale") { "the applied run didn't fail on the file it couldn't read, the refused steps and the release missing from the home alone, ending with $($applied.Code): $(& $failedLines $applied)" }
        if (@($applied.Calls | Where-Object { $_ -like 'SIGN-IN * https://web.example/login/device/code*' }).Count -gt 0) { 'the applied run signed in afresh where it kept a sign-in' }
        if ((@($afterApplied.installed['11'] | Sort-Object) -join ',') -cne '1,3,4') { "the installation holds $(@($afterApplied.installed['11'] | Sort-Object) -join ','), where it should hold the repositories enabling a job of the App and the one whose file wasn't read" }
        if (@($afterApplied.rulesets['sample-org/Ruled.App']).Count -ne 6) { "$(@($afterApplied.rulesets['sample-org/Ruled.App']).Count) rulesets were made for the repository whose file names its checks" }
        if ((@($afterApplied.rulesets.Keys | Sort-Object) -join ', ') -cne 'sample-org/Pinned.App, sample-org/Ruled.App') { "rulesets were made for $(@($afterApplied.rulesets.Keys) -join ', ')" }

        # A repository's rulesets follow the release its .claude/dev-workflows.json records, or this checkout's where it records none.
        if ((& $gateOf $afterApplied 'sample-org/Pinned.App') -cne 'refs/heads/dev, refs/heads/main, refs/heads/marker/*, refs/heads/release/*') { "the repository following 9.9.9 got a Gate ruleset covering $(& $gateOf $afterApplied 'sample-org/Pinned.App'), rather than 9.9.9's" }
        if ((& $gateOf $afterApplied 'sample-org/Ruled.App') -cne 'refs/heads/dev, refs/heads/main, refs/heads/release/*') { "the repository recording no release got a Gate ruleset covering $(& $gateOf $afterApplied 'sample-org/Ruled.App'), rather than this checkout's" }
        foreach ($line in "sample-org/Pinned.App follows Dev Workflows 9.9.9, so it's held to that release's rulesets.", "sample-org/Ruled.App records no Dev Workflows release, so it's held to this checkout's rulesets.") {
            if (-not $applied.Text.Contains($line)) { "the applied run didn't say '$line': $($applied.Text)" }
        }
        foreach ($name in 'take-sdk.yml', 'watch-ci.yml') {
            $held = $afterApplied.workflows[".github/workflows/$name"]
            $text = if ($held) { [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($held.content)) } else { '' }
            $template = [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' $name)).Replace('PINNED_DEV_WORKFLOWS_COMMIT', $commit)
            if ($text -cne $template) { "$name wasn't written as its template pinned to $commit" }
        }
        if ($afterApplied.variables['APP_CLIENT_ID'] -cne 'Iv-sample') { "APP_CLIENT_ID holds '$($afterApplied.variables['APP_CLIENT_ID'])'" }
        if ($afterApplied.secrets['APP_PRIVATE_KEY'].Trim() -cne $pem.Trim()) { 'APP_PRIVATE_KEY doesn''t hold the App''s key' }
        if (Test-Path -LiteralPath $keyPath) { 'the key''s file was kept after it was stored' }
        if (-not $applied.Text.Contains("The App's installation on other-org reaches every repository there, so the command leaves it.")) { "an installation on every repository wasn't named: $($applied.Text)" }
        if (@($applied.Calls | Where-Object { $_ -match 'Old\.App' }).Count -gt 0) { 'the archived repository was read' }
        if (@($applied.Calls | Where-Object { ($_ -match '^\w+ user/installations') -xor ($_ -like '* as the App') }).Count -gt 0) { "a call took the wrong sign-in: $(@($applied.Calls | Where-Object { ($_ -match '^\w+ user/installations') -xor ($_ -like '* as the App') }) -join ', ')" }
        if ($null -eq $appliedRecord) { "the applied run wrote no record: $($applied.Text)" }
        elseif ($appliedRecord.passed -or @($appliedRecord.changes).Count -ne 19 -or @($appliedRecord.problems).Count -ne 5) { "the applied run's record read as $($appliedRecord | ConvertTo-Json -Compress)" }
        elseif (@($appliedRecord.changes) -cnotcontains "sample-org/Ruled.App's default branch switched from trunk to main") { "the applied run didn't record switching the default branch: $($appliedRecord.changes -join ' | ')" }
        $ruledDefault = (@($afterApplied.repositories['sample-org']) | Where-Object { $_.name -ceq 'Ruled.App' }).default_branch
        if ($ruledDefault -cne 'main') { "the repository whose file names its checks kept $ruledDefault as its default branch" }
        if ($tokenText.Contains('refresh-token-')) { if ($IsWindows) { 'the kept sign-in wasn''t protected' } }
        if ($null -ne $tokenMode -and $tokenMode -ne ([System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite)) { "the kept sign-in's file mode is $tokenMode, where its owner alone reads and writes it" }

        # A run with nothing to change changes nothing, and says so.
        if ($again.Writes.Count -gt 0) { "the run with nothing to change wrote: $($again.Writes -join ', ')" }
        if ($again.Code -ne 1 -or -not $again.Text.Contains('Changed nothing.') -or -not $again.Text.Contains($unread)) { "the run with nothing to change read as $($again.Code): $($again.Text)" }
        if ($null -eq $againRecord -or @($againRecord.changes).Count -ne 0) { "the run with nothing to change recorded changes: $($againRecord.changes -join ', ')" }

        # A run given a commit moves the workflows' pin to it, and a later run keeps the pin.
        $pinned = { param($State, $Name) $held = $State.workflows[".github/workflows/$Name"]; if ($held) { [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($held.content)) } else { '' } }
        if (($moved.Writes -join ',') -cne 'PUT repos/sample-org/automation/contents/.github/workflows/take-sdk.yml,PUT repos/sample-org/automation/contents/.github/workflows/watch-ci.yml') { "the run given a commit wrote: $($moved.Writes -join ', ')" }
        foreach ($name in 'take-sdk.yml', 'watch-ci.yml') {
            $template = [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' $name)).Replace('PINNED_DEV_WORKFLOWS_COMMIT', $other)
            if ((& $pinned $afterMoved $name) -cne $template) { "the run given a commit didn't pin $name to it" }
            if ((& $pinned $afterKept $name) -cne $template) { "the run after it didn't keep $name's pin" }
        }
        if ($kept.Writes.Count -gt 0) { "the run after the pin moved wrote: $($kept.Writes -join ', ')" }

        # A refused template's write is named, and the next template and the variable are still kept.
        $refusedTemplate = "Failed: the automation repository sample-org/automation couldn't keep .github/workflows/take-sdk.yml: gh api $takeSdkWrite failed: gh: the stand-in refused $takeSdkWrite (HTTP 403)"
        if (-not $halfWritten.Text.Contains($refusedTemplate)) { "the run whose template write GitHub refused didn't name it: $(& $failedLines $halfWritten)" }
        if ((& $pinned $afterHalfWritten 'take-sdk.yml') -cne (& $pinned $afterKept 'take-sdk.yml')) { 'the template whose write GitHub refused changed' }
        if ((& $pinned $afterHalfWritten 'watch-ci.yml') -cne [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' 'watch-ci.yml')).Replace('PINNED_DEV_WORKFLOWS_COMMIT', $third)) { 'the template after the refused one wasn''t written' }
        if ($afterHalfWritten.variables['APP_CLIENT_ID'] -cne 'Iv-sample') { 'the variable wasn''t kept after a template''s write was refused' }

        # A refused templates' listing and a refused variable are each named, and the secret is still checked after them.
        if (-not $templatesListing) { "the applied run didn't list the templates: $($applied.Calls -join ', ')" }
        foreach ($line in "Failed: the automation repository sample-org/automation's workflows couldn't be kept: gh api $($templatesListing)?ref=", "Failed: the automation repository sample-org/automation couldn't keep its variable APP_CLIENT_ID: gh api $variableRead failed: gh: the stand-in refused $variableRead (HTTP 403)", 'Failed: sample-org/automation has no secret APP_PRIVATE_KEY') {
            if (-not $unlistedTemplates.Text.Contains($line)) { "the run whose templates' listing and variable GitHub refused didn't say '$line': $(& $failedLines $unlistedTemplates)" }
        }

        # An unattended run with no sign-in to refresh fails, naming the command to run, and asks for no sign-in.
        if ($signedOut.Code -ne 1 -or -not $signedOut.Text.Contains("can't be refreshed. Run the command once without -Unattended to sign in.")) { "the unattended run without a sign-in read as $($signedOut.Code): $($signedOut.Text)" }
        if ($signedOut.Writes.Count -gt 0 -or @($signedOut.Calls | Where-Object { $_ -like '*login/device/code*' }).Count -gt 0) { "the unattended run without a sign-in wrote or signed in: $($signedOut.Calls -join ', ')" }
        if ($null -ne $registerElsewhere -and -not $registerElsewhere.Text.Contains('Registering the daily run takes Windows'' Task Scheduler')) { "registering off Windows wasn't refused: $($registerElsewhere.Text)" }
    }

    'the machine rules install with a record of their release, and a described install changes nothing' = {
        $target = Join-Path $scratch 'instructions-fresh'
        # A described install writes what it would do to the host, so it runs in a PowerShell of its own.
        $described = (& $pwsh -NoProfile -NonInteractive -File $installer -Path $target -WhatIf 2>&1) -join "`n"

        if ($LASTEXITCODE -ne 0) { "the described install failed: $described" }
        if (Test-Path -LiteralPath $target) { 'a described install wrote to its target' }
        if (-not $described.Contains("Add it with $release's CLAUDE.md")) { "the described install didn't describe adding CLAUDE.md" }

        $outcomes = @(& $installer -Path $target 6>$null)
        $marker = Get-Content -LiteralPath (Join-Path $target 'dev-workflows.json') -Raw | ConvertFrom-Json -AsHashtable
        $installedRules = Join-Path $target 'CLAUDE.md'

        if (($outcomes | ForEach-Object { "$($_.File):$($_.Action)" }) -join ',' -cne 'CLAUDE.md:Added') { "the install read as $(($outcomes | ForEach-Object { "$($_.File):$($_.Action)" }) -join ',')" }
        if ($marker['release'] -cne $release -or $marker['checkout'] -cne $root.Replace('\', '/')) { "the marker read as release $($marker['release']), checkout $($marker['checkout'])" }
        if ([System.IO.File]::ReadAllText((Join-Path $target 'dev-workflows.json')).Contains("`r")) { 'the marker was written with a carriage return' }
        if ((Get-FileHash -LiteralPath $installedRules).Hash -cne (Get-FileHash -LiteralPath (Join-Path $root 'instructions' 'machine.md')).Hash) { 'CLAUDE.md wasn''t installed as the machine rules' }
        elseif ($marker['files']['CLAUDE.md'] -cne (Get-FileHash -LiteralPath $installedRules -Algorithm SHA256).Hash.ToLowerInvariant()) { 'CLAUDE.md''s digest wasn''t recorded' }
        if (@($marker['files'].Keys).Count -ne 1) { "the marker recorded $(@($marker['files'].Keys) -join ', ')" }
    }

    'the machine rules remove the skills an earlier release installed at the user level, moving aside one the user changed' = {
        $target = Join-Path $scratch 'instructions-machine-skills'
        $null = & $installer -Path $target 6>$null
        $markerPath = Join-Path $target 'dev-workflows.json'
        $marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        foreach ($name in 'dev-workflows-kept', 'dev-workflows-changed') {
            $file = Join-Path $target 'skills' $name 'SKILL.md'
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $file)
            [System.IO.File]::WriteAllText($file, "The $name skill.")
            $marker['files']["skills/$name/SKILL.md"] = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
        }

        [System.IO.File]::AppendAllText((Join-Path $target 'skills' 'dev-workflows-changed' 'SKILL.md'), ' Changed by the user.')
        [System.IO.File]::WriteAllText($markerPath, ($marker | ConvertTo-Json))
        $outcomes = @(& $installer -Path $target 6>$null 3>$null)
        $after = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable
        $moved = @(Get-ChildItem -LiteralPath (Join-Path $target 'skills' 'dev-workflows-changed') -Filter 'SKILL.md.*.bak' -ErrorAction SilentlyContinue)

        if (($outcomes | Where-Object File -ceq 'skills/dev-workflows-kept/SKILL.md').Action -cne 'Removed') { 'the unchanged user-level skill wasn''t removed' }
        elseif (Test-Path -LiteralPath (Join-Path $target 'skills' 'dev-workflows-kept')) { 'the removed skill''s folder stayed' }
        if (($outcomes | Where-Object File -ceq 'skills/dev-workflows-changed/SKILL.md').Action -cne 'Moved') { 'the changed user-level skill wasn''t moved aside' }
        elseif (Test-Path -LiteralPath (Join-Path $target 'skills' 'dev-workflows-changed' 'SKILL.md')) { 'the changed user-level skill stayed where Claude Code loads it' }
        elseif ($moved.Count -ne 1 -or -not (Get-Content -LiteralPath $moved[0].FullName -Raw).Contains('Changed by the user.')) { 'the user''s copy of the changed skill wasn''t kept beside it' }
        if (@($after['files'].Keys | Where-Object { $_ -like 'skills/*' }).Count -gt 0) { 'a user-level skill stayed recorded as installed' }
    }

    'a machine install that would keep changed machine rules changes nothing, and -Force completes it' = {
        $target = Join-Path $scratch 'instructions-machine-kept'
        $null = & $installer -Path $target 6>$null
        $rules = Join-Path $target 'CLAUDE.md'
        $skill = Join-Path $target 'skills' 'dev-workflows-earlier' 'SKILL.md'
        $markerPath = Join-Path $target 'dev-workflows.json'

        # An earlier release's skill at the user level, unchanged, and the user's own line in the rules beside it.
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $skill)
        [System.IO.File]::WriteAllText($skill, 'The earlier skill.')
        $marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable
        $marker['release'] = '1.0.0-preview.1'
        $marker['files']['skills/dev-workflows-earlier/SKILL.md'] = (Get-FileHash -LiteralPath $skill -Algorithm SHA256).Hash.ToLowerInvariant()
        [System.IO.File]::WriteAllText($markerPath, ($marker | ConvertTo-Json))
        [System.IO.File]::AppendAllText($rules, "`nThe user's own rule.`n")

        $stopped = try { $null = & $installer -Path $target 6>$null 3>$null; $null } catch { $_.Exception.Message }
        $after = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        if (-not $stopped) { 'a machine install that keeps changed rules went on' }
        elseif (-not $stopped.Contains('-Force')) { "the stopped install didn't name -Force: $stopped" }
        if (-not (Test-Path -LiteralPath $skill)) { 'the stopped install removed the skill the rules name' }
        if ($after['release'] -cne '1.0.0-preview.1') { "the stopped install recorded $($after['release'])" }
        if (-not (Get-Content -LiteralPath $rules -Raw).Contains("The user's own rule.")) { 'the stopped install lost the user''s rule' }

        $forced = @(& $installer -Path $target -Force 6>$null 3>$null)
        $copies = @(Get-ChildItem -LiteralPath $target -Filter 'CLAUDE.md.*.bak')
        $completed = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        if (($forced | Where-Object File -ceq 'CLAUDE.md').Action -cne 'Replaced') { "-Force left the changed rules $(($forced | Where-Object File -ceq 'CLAUDE.md').Action)" }
        elseif ($copies.Count -ne 1 -or -not (Get-Content -LiteralPath $copies[0].FullName -Raw).Contains("The user's own rule.")) { 'the user''s copy of the rules wasn''t kept beside them' }
        elseif ((Get-FileHash -LiteralPath $rules).Hash -cne (Get-FileHash -LiteralPath (Join-Path $root 'instructions' 'machine.md')).Hash) { '-Force didn''t install the machine rules' }
        if (($forced | Where-Object File -ceq 'skills/dev-workflows-earlier/SKILL.md').Action -cne 'Removed') { '-Force didn''t remove the user-level skill' }
        if ($completed['release'] -cne $release) { "-Force recorded $($completed['release'])" }
    }

    'a project install writes the release''s rules with their tooling, its skills and a record, and names what CLAUDE.md lacks' = {
        $project = Join-Path $scratch 'instructions-project'
        $null = New-Item -ItemType Directory -Path $project
        [System.IO.File]::WriteAllText((Join-Path $project 'CLAUDE.md'), "# A project`n`nFollows [Dev Workflows](https://github.com/AlonSoft-net/Dev-Workflows/blob/v0.1.0/README.md).`n")
        $output = @(& $installer -Project $project 3>&1 6>$null)
        $outcomes = @($output | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] })
        $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object Message)
        $target = Join-Path $project '.claude'
        $marker = Get-Content -LiteralPath (Join-Path $target 'dev-workflows.json') -Raw | ConvertFrom-Json -AsHashtable
        $rules = Get-Content -LiteralPath (Join-Path $target 'dev-workflows' 'rules.md') -Raw
        $source = Get-Content -LiteralPath (Join-Path $root 'instructions' 'project.md') -Raw

        if ([System.IO.File]::ReadAllText((Join-Path $target 'dev-workflows.json')).Contains("`r")) { 'the marker was written with a carriage return' }

        if (($outcomes | ForEach-Object { "$($_.File):$($_.Action)" }) -join ',' -cne (($projectFiles | ForEach-Object { "${_}:Added" }) -join ',')) { "the install read as $(($outcomes | ForEach-Object { "$($_.File):$($_.Action)" }) -join ',')" }
        if ($marker['release'] -cne $release -or $marker.Contains('checkout')) { "the project's marker read as release $($marker['release']), with a checkout: $($marker.Contains('checkout'))" }
        if (-not $rules.StartsWith($source.TrimEnd())) { 'the project rules don''t hold the release''s project rules' }
        if (-not $rules.Contains("Import-Module ~/.dev-workflows/v$release/actions/DevWorkflows.psm1")) { 'the project rules don''t import the release''s tooling' }

        foreach ($file in $projectFiles | Where-Object { $_ -like 'skills/*' }) {
            $installedFile = Join-Path $target $file
            $sourceFile = Join-Path $skillSource $file.Substring('skills/'.Length)

            if (-not (Test-Path -LiteralPath $installedFile)) { "$file wasn't installed" }
            elseif ((Get-FileHash -LiteralPath $installedFile).Hash -cne (Get-FileHash -LiteralPath $sourceFile).Hash) { "$file was installed with other content" }
        }

        if (-not ($warnings -match "doesn't import the rules")) { "a CLAUDE.md without the import went unnamed: $($warnings -join ' | ')" }
        if (-not ($warnings -match "names v0\.1\.0, and v$([regex]::Escape($release))'s instructions are installed")) { "a CLAUDE.md naming another release went unnamed: $($warnings -join ' | ')" }

        [System.IO.File]::WriteAllText((Join-Path $project 'CLAUDE.md'), "# A project`n`nFollows [Dev Workflows](https://github.com/AlonSoft-net/Dev-Workflows/blob/v$release/README.md).`n`n@.claude/dev-workflows/rules.md`n")
        $again = @(& $installer -Project $project 3>&1 6>$null)

        if (@($again | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count -gt 0) { "a CLAUDE.md that imports the rules and names the release drew: $(($again | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Message -join ' | ')" }
        if (@($again | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] -and $_.Action -cne 'Unchanged' }).Count -gt 0) { 'installing the same release again changed a file' }
    }

    'a project install of a release from before project rules keeps its working rules and points their tooling at its checkout' = {
        $devWorkflowsHome = Join-Path $scratch 'dev-workflows-home'
        $older = Join-Path $devWorkflowsHome 'v0.9.0'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $older 'instructions' 'skills' 'dev-workflows-older')
        [System.IO.File]::WriteAllText((Join-Path $older 'VERSION'), "0.9.0`n")
        [System.IO.File]::WriteAllText((Join-Path $older 'instructions' 'skills' 'dev-workflows-older' 'SKILL.md'), 'The older skill.')
        [System.IO.File]::WriteAllText((Join-Path $older 'instructions' 'CLAUDE.md'), (@(
                    '# Working rules', '', 'The older rule.', '', '## The tooling', '',
                    'Import-Module (Join-Path (Get-Content ~/.claude/dev-workflows.json -Raw | ConvertFrom-Json).checkout ''actions'' ''DevWorkflows.psm1'')',
                    '', '## After', '', 'The rule after the tooling.', '') -join "`n"))
        $project = Join-Path $scratch 'instructions-project-older'
        $null = New-Item -ItemType Directory -Path $project
        $outcomes = @(& $installer -Project $project -Release v0.9.0 -DevWorkflowsHome $devWorkflowsHome 3>$null 6>$null)
        $target = Join-Path $project '.claude'
        $marker = Get-Content -LiteralPath (Join-Path $target 'dev-workflows.json') -Raw | ConvertFrom-Json -AsHashtable
        $rules = Get-Content -LiteralPath (Join-Path $target 'dev-workflows' 'rules.md') -Raw

        if (($outcomes | ForEach-Object { "$($_.File):$($_.Action)" }) -join ',' -cne 'dev-workflows/rules.md:Added,skills/dev-workflows-older/SKILL.md:Added') { "the install read as $(($outcomes | ForEach-Object { "$($_.File):$($_.Action)" }) -join ',')" }
        if ($marker['release'] -cne '0.9.0') { "the marker read as release $($marker['release'])" }
        if (-not $rules.StartsWith("# Working rules`n`nThe older rule.`n`n## The tooling")) { "the older working rules weren't kept ahead of the tooling: $rules" }
        if (-not $rules.Contains('Import-Module ~/.dev-workflows/v0.9.0/actions/DevWorkflows.psm1')) { 'the older rules don''t import their release''s tooling' }
        if ($rules.Contains('dev-workflows.json')) { 'the older rules still import the tooling the machine''s install names' }
        if (-not $rules.TrimEnd().EndsWith("## After`n`nThe rule after the tooling.")) { 'the section after the older tooling section was lost' }
        if ((Get-Content -LiteralPath (Join-Path $target 'skills' 'dev-workflows-older' 'SKILL.md') -Raw) -cne 'The older skill.') { 'the older release''s skill wasn''t installed' }
    }

    'a project install updates what an earlier release installed and keeps a skill the user changed, and changed rules stop it until -Force' = {
        $project = Join-Path $scratch 'instructions-again'
        $reference = Join-Path $scratch 'instructions-reference'
        $null = New-Item -ItemType Directory -Path $project, $reference
        $null = & $installer -Project $project 3>$null 6>$null
        $null = & $installer -Project $reference 3>$null 6>$null
        $target = Join-Path $project '.claude'
        $rules = Join-Path $target 'dev-workflows' 'rules.md'
        $skills = @($projectFiles | Where-Object { $_ -like 'skills/*' })
        $earlier = $skills[0]
        $changed = $skills[1]
        $earlierPath = Join-Path $target $earlier
        $changedPath = Join-Path $target $changed
        $markerPath = Join-Path $target 'dev-workflows.json'
        $actionOf = { param($Outcomes, $File) ($Outcomes | Where-Object File -ceq $File).Action }

        # A skill as an earlier release installed it, recorded as installed, and the release recorded as that one.
        $setEarlier = {
            [System.IO.File]::WriteAllText($earlierPath, 'As an earlier release shipped it.')
            $marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable
            $marker['release'] = '1.0.0-preview.1'
            $marker['files'][$earlier] = (Get-FileHash -LiteralPath $earlierPath -Algorithm SHA256).Hash.ToLowerInvariant()
            [System.IO.File]::WriteAllText($markerPath, ($marker | ConvertTo-Json))
        }

        & $setEarlier
        [System.IO.File]::AppendAllText($changedPath, "`nThe user's own line.`n")
        $again = @(& $installer -Project $project 6>$null 3>$null)

        if ((& $actionOf $again 'dev-workflows/rules.md') -cne 'Unchanged') { "the project rules were $(& $actionOf $again 'dev-workflows/rules.md')" }
        if ((& $actionOf $again $earlier) -cne 'Updated') { "the earlier release's skill was $(& $actionOf $again $earlier)" }
        elseif ((Get-FileHash -LiteralPath $earlierPath).Hash -cne (Get-FileHash -LiteralPath (Join-Path $skillSource $earlier.Substring('skills/'.Length))).Hash) { 'the earlier release''s skill wasn''t replaced' }
        if ((& $actionOf $again $changed) -cne 'Kept') { "the skill the user changed was $(& $actionOf $again $changed)" }
        elseif (-not (Get-Content -LiteralPath $changedPath -Raw).Contains("The user's own line.")) { 'the skill the user changed lost the user''s line' }

        # Rules the user changed stop the install before it changes anything.
        & $setEarlier
        [System.IO.File]::AppendAllText($rules, "`nThe user's own rule.`n")
        $stopped = try { $null = & $installer -Project $project 6>$null 3>$null; $null } catch { $_.Exception.Message }
        $after = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        if (-not $stopped) { 'an install that keeps changed project rules went on' }
        elseif (-not $stopped.Contains('-Force')) { "the stopped install didn't name -Force: $stopped" }
        if ((Get-Content -LiteralPath $earlierPath -Raw) -cne 'As an earlier release shipped it.') { 'the stopped install changed a skill' }
        if ($after['release'] -cne '1.0.0-preview.1') { "the stopped install recorded $($after['release'])" }
        if (-not (Get-Content -LiteralPath $rules -Raw).Contains("The user's own rule.")) { 'the stopped install lost the user''s rule' }

        $forced = @(& $installer -Project $project -Force 6>$null 3>$null)
        $copies = @(Get-ChildItem -LiteralPath (Split-Path -Parent $rules) -Filter 'rules.md.*.bak')

        if ((& $actionOf $forced 'dev-workflows/rules.md') -cne 'Replaced') { "-Force left the changed project rules $(& $actionOf $forced 'dev-workflows/rules.md')" }
        elseif ($copies.Count -ne 1 -or -not (Get-Content -LiteralPath $copies[0].FullName -Raw).Contains("The user's own rule.")) { 'the user''s copy of the project rules wasn''t kept beside them' }
        elseif ((Get-FileHash -LiteralPath $rules).Hash -cne (Get-FileHash -LiteralPath (Join-Path $reference '.claude' 'dev-workflows' 'rules.md')).Hash) { '-Force didn''t install the release''s project rules' }
        if ((& $actionOf $forced $earlier) -cne 'Updated') { "-Force left the earlier release's skill $(& $actionOf $forced $earlier)" }
        if ((& $actionOf $forced $changed) -cne 'Replaced') { "-Force left the skill the user changed $(& $actionOf $forced $changed)" }
    }

    'a project install removes a skill an earlier release shipped and this one doesn''t, unless the user changed it' = {
        $project = Join-Path $scratch 'instructions-retired'
        $null = New-Item -ItemType Directory -Path $project
        $null = & $installer -Project $project 3>$null 6>$null
        $target = Join-Path $project '.claude'
        $markerPath = Join-Path $target 'dev-workflows.json'
        $marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        foreach ($name in 'retired', 'retired-changed') {
            $file = Join-Path $target 'skills' $name 'SKILL.md'
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $file)
            [System.IO.File]::WriteAllText($file, "The $name skill.")
            $marker['files']["skills/$name/SKILL.md"] = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
        }

        [System.IO.File]::AppendAllText((Join-Path $target 'skills' 'retired-changed' 'SKILL.md'), ' Changed by the user.')
        [System.IO.File]::WriteAllText($markerPath, ($marker | ConvertTo-Json))
        $outcomes = @(& $installer -Project $project 6>$null 3>$null)
        $after = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        if (($outcomes | Where-Object File -ceq 'skills/retired/SKILL.md').Action -cne 'Removed') { 'the retired skill wasn''t removed' }
        elseif (Test-Path -LiteralPath (Join-Path $target 'skills' 'retired')) { 'the retired skill''s folder stayed' }
        if (($outcomes | Where-Object File -ceq 'skills/retired-changed/SKILL.md').Action -cne 'Kept') { 'the retired skill the user changed wasn''t kept' }
        elseif (-not (Test-Path -LiteralPath (Join-Path $target 'skills' 'retired-changed' 'SKILL.md'))) { 'the retired skill the user changed was removed' }
        if ($after['files'].Contains('skills/retired/SKILL.md') -or $after['files'].Contains('skills/retired-changed/SKILL.md')) { 'a retired skill stayed recorded as installed' }
    }

    'an install refuses a release older than the one installed, unless -Force' = {
        $target = Join-Path $scratch 'instructions-newer'
        $null = New-Item -ItemType Directory -Path $target
        [System.IO.File]::WriteAllText((Join-Path $target 'dev-workflows.json'), '{ "release": "99.0.0", "checkout": "", "files": {} }')

        $refused = try { $null = & $installer -Path $target 6>$null } catch { $_.Exception.Message }

        if (-not $refused) { 'an older release was installed over a newer one' }
        elseif (Test-Path -LiteralPath (Join-Path $target 'CLAUDE.md')) { 'the refused install wrote the machine rules' }

        $null = & $installer -Path $target -Force 6>$null
        $marker = Get-Content -LiteralPath (Join-Path $target 'dev-workflows.json') -Raw | ConvertFrom-Json -AsHashtable

        if ($marker['release'] -cne $release) { "-Force left the marker at $($marker['release'])" }
    }

    'an install refuses arguments that don''t fit together, and a release with no checkout, naming how to make it' = {
        $project = Join-Path $scratch 'instructions-refused'
        $refusals = [ordered]@{
            'both -Path and -Project' = { & $installer -Path (Join-Path $scratch 'unused') -Project $project 6>$null }
            '-Release without -Project' = { & $installer -Release v0.9.0 6>$null }
            'a release with no checkout' = { & $installer -Project $project -Release v0.8.0 -DevWorkflowsHome (Join-Path $scratch 'empty-home') 6>$null }
        }

        foreach ($what in $refusals.Keys) {
            $message = try { $null = & $refusals[$what]; $null } catch { $_.Exception.Message }

            if (-not $message) { "$what was accepted" }
        }

        $missing = try { $null = & $refusals['a release with no checkout']; '' } catch { $_.Exception.Message }

        if (-not $missing.Contains('git clone --quiet --depth 1 --branch v0.8.0 https://github.com/AlonSoft-net/Dev-Workflows')) { "the missing checkout's refusal didn't say how to make it: $missing" }
        if (Test-Path -LiteralPath $project) { 'a refused install wrote to the project' }
    }

    'a branch matches a pattern as GitHub''s branch filters do, * within a name''s segment and ** across them' = {
        $cases = @(
            @{ Branch = 'candidate'; Pattern = 'candidate'; Matches = $true }
            @{ Branch = 'candidates'; Pattern = 'candidate'; Matches = $false }
            @{ Branch = 'integration/work'; Pattern = 'integration/**'; Matches = $true }
            @{ Branch = 'integration/team/work'; Pattern = 'integration/**'; Matches = $true }
            @{ Branch = 'integration'; Pattern = 'integration/**'; Matches = $false }
            @{ Branch = 'integrations/work'; Pattern = 'integration/**'; Matches = $false }
            @{ Branch = 'feature/integration/work'; Pattern = 'integration/**'; Matches = $false }
            @{ Branch = 'release/1.4'; Pattern = 'release/*'; Matches = $true }
            @{ Branch = 'release/1.4/fix'; Pattern = 'release/*'; Matches = $false }
        )

        foreach ($case in $cases) {
            if ((Test-BranchPattern -Branch $case.Branch -Pattern $case.Pattern) -ne $case.Matches) { "$($case.Branch) $(if ($case.Matches) { 'didn''t match' } else { 'matched' }) $($case.Pattern)" }
        }
    }

    'a workflow''s parts are read one a line, and a line that isn''t a part is refused' = {
        $parts = Read-ReachPart -Text "# the parts`n`ndocuments: docs/* *.md`ncode:src/*  tests/*"

        if (($parts.Keys -join ',') -cne 'documents,code') { "the parts read as $($parts.Keys -join ',')" }
        elseif (($parts['code'] -join ',') -cne 'src/*,tests/*') { "a part's patterns read as $($parts['code'] -join ',')" }

        foreach ($text in 'documents', "code: src/*`ncode: tests/*", '# no part', ': src/*') {
            $refused = try { $null = Read-ReachPart -Text $text } catch { $_.Exception.Message }
            if (-not $refused) { "'$text' was read as parts" }
        }

        $reached = Get-ReachedPart -Parts $parts -File 'src/deep/folder/file.cs', 'README.md'
        $missed = Get-ReachedPart -Parts $parts -File 'SRC/file.cs', 'build/out.txt'

        if (-not $reached['code'] -or -not $reached['documents']) { 'a pattern''s * didn''t cross folders' }
        if ($missed['code'] -or $missed['documents']) { 'a file reached a part its patterns don''t match, as their case differs' }
    }

    'a change reaches the parts its files match, counted from the newest commit the workflow passed on that it holds' = {
        $repository = New-TestRepository -Name 'reach'
        $clone = $repository.Clone
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'docs'), (Join-Path $clone 'src')
        $passed = New-TestCommit -Path $clone -Name 'docs/old'
        $failed = New-TestCommit -Path $clone -Name 'src/code'
        $latest = New-TestCommit -Path $clone -Name 'docs/new'
        $at = { param($Minutes) [datetimeoffset]::new(2026, 12, 5, 12, 0, 0, [timespan]::Zero).AddMinutes($Minutes).ToString('o') }
        $run = { param($Commit, $Conclusion, $Event, $Minutes) [pscustomobject]@{ id = $Minutes; head_sha = $Commit; conclusion = $Conclusion; event = $Event; created_at = (& $at $Minutes) } }

        # A run the repository holds no commit of, a pull request's run on the latest commit, and a failed run, newer
        # than the commit the workflow last passed on.
        $global:ReachRuns = @(
            (& $run ('f' * 40) 'success' 'push' 40)
            (& $run $latest 'success' 'pull_request' 30)
            (& $run $failed 'failure' 'push' 20)
            (& $run $passed 'success' 'push' 10)
        )
        $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/dev' -Commit $latest

        if ($answer.Base -cne $passed) { "the change was counted from $($answer.Base), where $passed was the newest commit passed on" }
        if (($answer.Parts.Keys | ForEach-Object { "${_}:$($answer.Parts[$_])" }) -join ',' -cne 'documents:True,code:True,build:False') { "the parts reached read as $($answer.Parts | ConvertTo-Json -Compress)" }

        $global:ReachRuns = @((& $run $failed 'success' 'push' 20), (& $run $passed 'success' 'push' 10))
        $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/dev' -Commit $latest

        if ($answer.Base -cne $failed -or $answer.Parts['code'] -or -not $answer.Parts['documents']) { "a change of documents alone read as $($answer.Parts | ConvertTo-Json -Compress), from $($answer.Base)" }
    }

    'a scheduled run checking dev counts from the commit the last passing run checked, and records the one it checks' = {
        $repository = New-TestRepository -Name 'reach-schedule'
        $clone = $repository.Clone
        $release = $repository.First
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'docs'), (Join-Path $clone 'src')
        $checked = New-TestCommit -Path $clone -Name 'src/code'
        $latest = New-TestCommit -Path $clone -Name 'docs/new'

        # A scheduled run carries the default branch's commit, the release, and recorded the dev commit it checked.
        $global:ReachRuns = @([pscustomobject]@{ id = 41; head_sha = $release; conclusion = 'success'; event = 'schedule'; created_at = '2026-12-05T02:00:00Z' })
        $global:ReachRecords = @{ '41' = $checked }

        try {
            $answer = Invoke-Reach -Clone $clone -EventName 'schedule' -Ref 'refs/heads/dev' -Commit $latest -RunCommit $release
        }
        finally {
            $global:ReachRecords = @{}
        }

        if ($answer.Base -cne $checked) { "the scheduled run counted from $($answer.Base), where the last passing run checked $checked" }
        if ($answer.Parts['code'] -or -not $answer.Parts['documents']) { "the scheduled run reached $($answer.Parts | ConvertTo-Json -Compress), where dev changed only documents since the commit last checked" }
        if (-not $answer.Record -or -not (Test-Path -LiteralPath $answer.Record) -or (Get-Content -LiteralPath $answer.Record -Raw).Trim() -cne $latest) { "the run didn't record the commit it checked, $latest" }

        $own = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/dev' -Commit $latest
        if ($own.Record) { 'a run checking its own commit recorded it' }
    }

    'a scheduled run skips a commit scheduled runs checked without passing on it, retries one left without a verdict once, and counts a newer commit from the last that passed' = {
        $repository = New-TestRepository -Name 'reach-checked'
        $clone = $repository.Clone
        $release = $repository.First
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'docs'), (Join-Path $clone 'src')
        $passed = New-TestCommit -Path $clone -Name 'docs/old'
        $failed = New-TestCommit -Path $clone -Name 'src/code'
        $latest = New-TestCommit -Path $clone -Name 'docs/new'
        $at = { param($Minutes) [datetimeoffset]::new(2026, 12, 5, 2, 0, 0, [timespan]::Zero).AddMinutes($Minutes).ToString('o') }
        $run = { param($Id, $Conclusion) [pscustomobject]@{ id = $Id; head_sha = $release; conclusion = $Conclusion; event = 'schedule'; created_at = (& $at $Id) } }
        $step = { param($Name, $Conclusion) [pscustomobject]@{ name = $Name; conclusion = $Conclusion } }

        # A check that failed, a runner lost partway through a check while the gate failed on its result, and a job whose
        # setup failed before its first step.
        $checkFailed = @([pscustomobject]@{ conclusion = 'failure'; steps = @((& $step 'Set up job' 'success'), (& $step 'Run the cases' 'failure')) })
        $runnerLost = @(
            [pscustomobject]@{ conclusion = 'failure'; steps = @((& $step 'Set up job' 'success'), (& $step 'Run the cases' 'cancelled')) }
            [pscustomobject]@{ conclusion = 'failure'; steps = @((& $step 'Set up job' 'success'), (& $step 'Hold the run to its jobs' 'failure')) }
        )
        $setupFailed = @([pscustomobject]@{ conclusion = 'failure'; steps = @(& $step 'Set up job' 'failure') })
        $earlier = @{ Runs = @(& $run 10 'success'); Records = @{ '10' = $passed } }

        $cases = @(
            @{ Name = 'a commit a run failed on'; Commit = $failed; Runs = @(& $run 20 'failure'); Records = @{ '20' = $failed }; Jobs = @{ '20' = $checkFailed }; Skips = $true }
            @{ Name = 'a commit a run skipped'; Commit = $failed; Runs = @((& $run 30 'success'), (& $run 20 'failure')); Records = @{ '30' = "$failed`nskipped`n$passed"; '20' = $failed }; Jobs = @{ '20' = $checkFailed }; Skips = $true }
            @{ Name = 'a commit two runs left without a verdict'; Commit = $failed; Runs = @((& $run 30 'cancelled'), (& $run 20 'failure')); Records = @{ '30' = $failed; '20' = $failed }; Jobs = @{ '20' = $runnerLost }; Skips = $true }
            @{ Name = 'a commit a run was cancelled on'; Commit = $failed; Runs = @(& $run 20 'cancelled'); Records = @{ '20' = $failed }; Jobs = @{}; Skips = $false }
            @{ Name = 'a commit a run lost its runner on'; Commit = $failed; Runs = @(& $run 20 'failure'); Records = @{ '20' = $failed }; Jobs = @{ '20' = $runnerLost }; Skips = $false }
            @{ Name = 'a commit a run failed to set up on'; Commit = $failed; Runs = @(& $run 20 'failure'); Records = @{ '20' = $failed }; Jobs = @{ '20' = $setupFailed }; Skips = $false }
            @{ Name = 'a newer commit past a run that skipped without recording a commit passed on'; Commit = $latest; Runs = @((& $run 30 'success'), (& $run 20 'failure')); Records = @{ '30' = "$failed`nskipped"; '20' = $failed }; Jobs = @{ '20' = $checkFailed }; Skips = $false }
        )

        try {
            foreach ($case in $cases) {
                $global:ReachRuns = @($case.Runs) + $earlier.Runs
                $global:ReachRecords = $case.Records + $earlier.Records
                $global:ReachJobs = $case.Jobs
                $answer = Invoke-Reach -Clone $clone -EventName 'schedule' -Ref 'refs/heads/dev' -Commit $case.Commit -RunCommit $release
                $reached = ($answer.Parts.Keys | ForEach-Object { "${_}:$($answer.Parts[$_])" }) -join ','
                $recorded = @(if ($answer.Record) { Get-Content -LiteralPath $answer.Record }) -join ','

                if ($case.Skips) {
                    if ($reached -cne 'documents:False,code:False,build:False' -or $answer.Base) { "$($case.Name) reached $reached, counted from $($answer.Base), where it's checked already" }
                    if ($recorded -cne "$($case.Commit),skipped,$passed") { "$($case.Name) was recorded as $recorded, where the run skipped it" }
                }
                else {
                    $expected = if ($case.Commit -ceq $latest) { 'documents:True,code:True,build:False' } else { 'documents:False,code:True,build:False' }

                    if ($answer.Base -cne $passed) { "$($case.Name) was counted from $($answer.Base), where $passed was the last commit passed on" }
                    if ($reached -cne $expected) { "$($case.Name) reached $reached, where $expected was its change since $passed" }
                    if ($recorded -cne $case.Commit) { "$($case.Name) was recorded as $recorded, where the run checked it" }
                }
            }

            $global:ReachRuns = $earlier.Runs
            $global:ReachRecords = $earlier.Records
            $global:ReachJobs = @{}
            $answer = Invoke-Reach -Clone $clone -EventName 'schedule' -Ref 'refs/heads/dev' -Commit $passed -RunCommit $release
            $recorded = @(if ($answer.Record) { Get-Content -LiteralPath $answer.Record }) -join ','

            if ($answer.Base -cne $passed -or @($answer.Parts.Values | Where-Object { $_ }).Count -gt 0) { "a commit a run passed on reached $($answer.Parts | ConvertTo-Json -Compress), counted from $($answer.Base)" }
            if ($recorded -cne $passed) { "a commit a run passed on was recorded as $recorded, where the run checked it" }

            # Runs that skipped the failed commit stand where the last passing run fell out of the runs read, so only
            # their records give the commit passed on.
            $global:ReachRuns = @((& $run 50 'success'), (& $run 40 'success'), (& $run 30 'success'), (& $run 20 'failure'))
            $global:ReachRecords = @{ '50' = "$failed`nskipped`n$passed"; '40' = "$failed`nskipped`n$passed"; '30' = "$failed`nskipped`n$passed"; '20' = $failed }
            $global:ReachJobs = @{ '20' = $checkFailed }
            $answer = Invoke-Reach -Clone $clone -EventName 'schedule' -Ref 'refs/heads/dev' -Commit $latest -RunCommit $release
            $reached = ($answer.Parts.Keys | ForEach-Object { "${_}:$($answer.Parts[$_])" }) -join ','

            if ($answer.Base -cne $passed -or $reached -cne 'documents:True,code:True,build:False') { "a newer commit past runs that skipped reached $reached, counted from $($answer.Base), where they recorded $passed as passed on" }
        }
        finally {
            $global:ReachRecords = @{}
            $global:ReachJobs = @{}
        }
    }

    'a run reaches every part where dispatched, on a full branch, with no commit passed on, or with its workflow changed; a schedule on one reaches none' = {
        $repository = New-TestRepository -Name 'reach-all'
        $clone = $repository.Clone
        $passed = $repository.First
        $global:ReachRuns = @([pscustomobject]@{ id = 1; head_sha = $passed; conclusion = 'success'; event = 'push'; created_at = '2026-12-05T12:00:00Z' })

        foreach ($case in @(
                @{ Name = 'a dispatched run'; Event = 'workflow_dispatch'; Ref = 'refs/heads/dev'; Runs = $global:ReachRuns; All = $true }
                @{ Name = 'a push to candidate'; Event = 'push'; Ref = 'refs/heads/candidate'; Runs = $global:ReachRuns; All = $true }
                @{ Name = 'a push of an integration branch'; Event = 'push'; Ref = 'refs/heads/integration/work'; Runs = $global:ReachRuns; All = $true }
                @{ Name = 'a push to a long-term line''s branch'; Event = 'push'; Ref = 'refs/heads/release/1.4'; Runs = $global:ReachRuns; All = $true }
                @{ Name = 'a push to a feature branch on the commit the workflow passed on'; Event = 'push'; Ref = 'refs/heads/feature/integration/work'; Runs = $global:ReachRuns; All = $false }
                @{ Name = 'a push to a branch the workflow never passed on'; Event = 'push'; Ref = 'refs/heads/dev'; Runs = @(); All = $true }
                @{ Name = 'a scheduled run on the commit it passed on'; Event = 'schedule'; Ref = 'refs/heads/dev'; Runs = $global:ReachRuns; All = $false }
            )) {
            $global:ReachRuns = $case.Runs
            $answer = Invoke-Reach -Clone $clone -EventName $case.Event -Ref $case.Ref -Commit $passed
            $values = @($answer.Parts.Values | Sort-Object -Unique)

            if ($values.Count -ne 1 -or $values[0] -ne $case.All) { "$($case.Name) reached $($answer.Parts | ConvertTo-Json -Compress)" }
            if ($case.All -and $answer.Base) { "$($case.Name) was counted from $($answer.Base)" }
        }

        $null = New-Item -ItemType Directory -Path (Join-Path $clone '.github' 'workflows')
        [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'ci.yml'), 'name: CI')
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/ci.yml'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'workflow'
        $workflowChange = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $answer = Invoke-Reach -Clone $clone -EventName 'push' -Ref 'refs/heads/dev' -Commit $workflowChange

        if (@($answer.Parts.Values | Where-Object { -not $_ }).Count -gt 0 -or $answer.Base) { "a change to the workflow's own file reached $($answer.Parts | ConvertTo-Json -Compress)" }
    }

    'a daily build''s version follows the release in development and the run, below its every pre-release and release' = {
        $date = [datetimeoffset]::new(2026, 12, 5, 23, 30, 0, [timespan]::FromHours(-3))

        foreach ($declared in '1.3.0', '1.3.0-preview.2', '1.3.0-rc.1') {
            $daily = Get-DailyVersion -Version $declared -Date $date -Number 17
            if ($daily -cne '1.3.0-daily.20261206.17') { "$declared's daily build read as $daily, where the UTC date is the 6th and the run the 17th" }
        }

        $ascending = '1.2.9', '1.3.0-daily.20261205.9', '1.3.0-daily.20261205.10', '1.3.0-daily.20261206.1', '1.3.0-preview.1', '1.3.0-rc.1', '1.3.0'

        for ($index = 0; $index -lt $ascending.Count - 1; $index++) {
            if ((Compare-Version -Left $ascending[$index] -Right $ascending[$index + 1]) -ne -1) { "$($ascending[$index]) didn't sort below $($ascending[$index + 1])" }
        }

        $refused = try { $null = Get-DailyVersion -Version '1.3' -Date $date -Number 17 } catch { $_.Exception.Message }
        if (-not $refused) { 'a daily build followed a version the version rules refuse' }

        $directory = Join-Path $scratch 'daily-packages'
        $null = New-TestNuGetPackage -Directory $directory -Id 'Sample.Core' -Version '1.3.0-daily.20261206.17'

        if (@(Test-DailyPackage -Directory $directory -Version '1.3.0-daily.20261206.17').Count -gt 0) { 'a package at the daily version was refused' }

        $null = New-TestNuGetPackage -Directory $directory -Id 'Sample.Ui' -Version '1.3.0'
        $problems = @(Test-DailyPackage -Directory $directory -Version '1.3.0-daily.20261206.17')

        if (($problems -join '; ') -cne 'Sample.Ui is 1.3.0, not the daily version 1.3.0-daily.20261206.17') { "a package at a release's version read as: $($problems -join '; ')" }
    }

    'a daily build publishes its own version alone, to the owner''s GitHub feed' = {
        $directory = Join-Path $scratch 'daily-build'
        $daily = New-TestNuGetPackage -Directory (Join-Path $directory 'daily') -Id 'Sample.Core' -Version '1.3.0-daily.20261205.17'
        $release = New-TestNuGetPackage -Directory (Join-Path $directory 'release') -Id 'Sample.Core' -Version '1.3.0'
        $script = Join-Path $root 'actions' 'daily-build' 'Publish-DailyBuild.ps1'
        $savedTemp = $env:RUNNER_TEMP
        $env:RUNNER_TEMP = $directory

        try {
            $published = (& $pwsh -NoProfile -NonInteractive -Command "try { & '$script' -Owner sample-org -VersionCommand `"'1.3.0-preview.2'`" -PackCommand 'Copy-Item -LiteralPath ''$daily'' -Destination `$env:DAILY_PACKAGES' -Token none -Date 2026-12-05T12:00:00Z -Number 17 -WhatIf } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
            $publishedCode = $LASTEXITCODE
            $refused = (& $pwsh -NoProfile -NonInteractive -Command "try { & '$script' -Owner sample-org -VersionCommand `"'1.3.0-preview.2'`" -PackCommand 'Copy-Item -LiteralPath ''$release'' -Destination `$env:DAILY_PACKAGES' -Token none -Date 2026-12-05T12:00:00Z -Number 17 -WhatIf } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }" 2>&1) -join "`n"
            $refusedCode = $LASTEXITCODE
        }
        finally {
            $env:RUNNER_TEMP = $savedTemp
        }

        if ($publishedCode -ne 0) { "the daily build failed: $published" }
        elseif ($published -notmatch 'Push Sample\.Core 1\.3\.0-daily\.20261205\.17.*https://nuget\.pkg\.github\.com/sample-org/index\.json') { "the daily build didn't describe pushing its package to the owner's feed: $published" }
        if ($published -match 'nuget\.org|registry\.npmjs\.org') { 'the daily build named a public registry' }
        if ($refusedCode -eq 0 -or $refused -notmatch 'Refused: The daily build 1\.3\.0-daily\.20261205\.17 publishes only packages at its version' -or $refused -match 'What if: .*Push') { "a build that packed a release's version wasn't refused before publishing: $refused" }
    }

    'a daily build reports a package the feed already held as skipped, and a run that published nothing new says so' = {
        $directory = Join-Path $scratch 'daily-held'
        $packed = Join-Path $directory 'packed'
        $null = New-TestNuGetPackage -Directory $packed -Id 'Sample.Core' -Version '1.3.0-daily.20261205.17'
        $null = New-TestNuGetPackage -Directory $packed -Id 'Sample.Ui' -Version '1.3.0-daily.20261205.17'
        $null = New-TestNpmPackage -Directory $packed -Id '@sample/web' -Version '1.3.0-daily.20261205.17'
        $script = Join-Path $root 'actions' 'daily-build' 'Publish-DailyBuild.ps1'

        # The feeds, as a PowerShell of its own reads them: each package DAILY_HELD names is held already, and a push of
        # it answers as each feed answers a version it holds.
        $feeds = @'
function global:dotnet {
    $global:LASTEXITCODE = 0
    if ($env:DAILY_HELD -split ',' -ccontains [System.IO.Path]::GetFileName($args[2])) { 'warn : Response status code does not indicate success: 409 (Conflict).' } else { 'Your package was pushed.' }
}
function global:npm {
    $global:LASTEXITCODE = 0
    if ($env:DAILY_HELD -split ',' -ccontains [System.IO.Path]::GetFileName($args[1])) { $global:LASTEXITCODE = 1; 'npm error 409 Conflict - PUT https://npm.pkg.github.com/@sample%2fweb - Cannot publish over existing version' } else { '+ @sample/web@1.3.0-daily.20261205.17' }
}
'@ + "`n& '$script' -Owner sample-org -VersionCommand `"'1.3.0-preview.2'`" -PackCommand 'Copy-Item -Path ''$packed/*'' -Destination `$env:DAILY_PACKAGES' -Token none -Npm:`$true -Date 2026-12-05T12:00:00Z -Number 17; exit `$LASTEXITCODE"
        $saved = @{ RUNNER_TEMP = $env:RUNNER_TEMP; DAILY_HELD = $env:DAILY_HELD }
        $env:RUNNER_TEMP = $directory

        try {
            $env:DAILY_HELD = 'Sample.Core.1.3.0-daily.20261205.17.nupkg'
            $some = (& $pwsh -NoProfile -NonInteractive -Command $feeds 2>&1) -join "`n"
            $someCode = $LASTEXITCODE
            $env:DAILY_HELD = 'Sample.Core.1.3.0-daily.20261205.17.nupkg,Sample.Ui.1.3.0-daily.20261205.17.nupkg,sample-web-1.3.0-daily.20261205.17.tgz'
            $none = (& $pwsh -NoProfile -NonInteractive -Command $feeds 2>&1) -join "`n"
            $noneCode = $LASTEXITCODE
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }

        if ($someCode -ne 0) { "a build the feed held part of failed: $some" }
        if ($some -notmatch 'Skipped Sample\.Core 1\.3\.0-daily\.20261205\.17: https://nuget\.pkg\.github\.com/sample-org/index\.json already holds it' -or $some -match 'Pushed Sample\.Core') { "a package the feed held wasn't reported as skipped: $some" }
        if ($some -notmatch 'Pushed Sample\.Ui 1\.3\.0-daily\.20261205\.17' -or $some -notmatch 'Published @sample/web 1\.3\.0-daily\.20261205\.17') { "a package the feed lacked wasn't reported as published: $some" }
        if ($some -notmatch 'The daily build 1\.3\.0-daily\.20261205\.17 published 2 new packages, and skipped 1 the feeds already held') { "the build didn't say what it published: $some" }
        if ($noneCode -ne 0) { "a build the feed held whole failed: $none" }
        if ($none -match 'Pushed |Published @' -or $none -notmatch 'Skipped @sample/web 1\.3\.0-daily\.20261205\.17: https://npm\.pkg\.github\.com already holds it') { "a build the feed held whole reported a package as published: $none" }
        if ($none -notmatch 'The daily build 1\.3\.0-daily\.20261205\.17 published nothing new: the feeds already held all 3 of its packages') { "a build that published nothing new didn't say so: $none" }
    }

    'a long-term line''s patch follows every release of its line, and nothing else does' = {
        $released = '1.4.0', '1.4.1', '1.5.0', '1.6.0-preview.1'

        if (Test-LineVersion -Version '1.4.2' -Released $released) { "1.4.2 didn't follow 1.4.1: $(Test-LineVersion -Version '1.4.2' -Released $released)" }

        foreach ($version in '1.4.1', '1.4.0', '1.4.2-rc.1', '1.7.1') {
            if (-not (Test-LineVersion -Version $version -Released $released)) { "$version was taken as a patch of its line" }
        }
    }

    'a long-term line''s patch is released from its branch, its tag alone pushed, once its gate passed there' = {
        # A remote whose address names github.com, as the release command's clone check reads it.
        $directory = Join-Path $scratch 'line' 'github.com' 'sample-org'
        $remote = (Join-Path $directory 'sample.git').Replace('\', '/')
        $clone = Join-Path $scratch 'line' 'clone'
        $null = New-Item -ItemType Directory -Force -Path $remote, $clone
        $null = Invoke-TestGit -Path $remote -Arguments 'init', '--quiet', '--bare', '--initial-branch=main'
        $null = Invoke-TestGit -Path $clone -Arguments 'init', '--quiet', '--initial-branch=main'
        $null = Invoke-TestGit -Path $clone -Arguments 'remote', 'add', 'origin', $remote
        $release = New-TestCommit -Path $clone -Name 'release'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'main', 'main:candidate', 'main:dev'
        $null = Invoke-TestGit -Path $clone -Arguments 'switch', '--quiet', '-c', 'release/1.4'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.github' 'workflows')
        [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'release.yml'), "jobs:`n  release:`n    steps:`n      - uses: ./actions/release-check`n        with:`n          gate-workflow: ci.yml`n")
        [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.4.1```n`n*December 5, 2026*`n`n- A fix.`n")
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/release.yml', 'CHANGELOG.md'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'backport'
        $tip = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'release/1.4'

        # GitHub, as a PowerShell of its own reads it: the releases LINE_TAGS lists, and the full gate passed on a push
        # of release/1.4 at its tip.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    if ($path -like '*/git/matching-refs/tags') { $env:LINE_TAGS -split ',' | ForEach-Object { "refs/tags/v$_" }; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=release%2F1.4*' -and $path -like "*head_sha=$env:LINE_TIP*") { '{"workflow_runs":[{"id":11,"head_sha":"' + $env:LINE_TIP + '","status":"completed","conclusion":"success"}]}'; return }
    '{"workflow_runs":[]}'
}
'@
        $command = Join-Path $root 'commands' 'New-Release.ps1'
        $saved = @{ LINE_TAGS = $env:LINE_TAGS; LINE_TIP = $env:LINE_TIP }
        $env:LINE_TIP = $tip
        $release = { param($Tags) $env:LINE_TAGS = $Tags; (& $pwsh -NoProfile -NonInteractive -Command "$gh`n& '$command' -Repository sample-org/sample -Version 1.4.1 -Path '$clone' -WhatIf; exit `$LASTEXITCODE" 2>&1) -join "`n" }

        try {
            $described = & $release '1.4.0,1.5.0'
            $describedCode = $LASTEXITCODE
            $refused = & $release '1.4.0,1.4.1,1.5.0'
            $refusedCode = $LASTEXITCODE
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }

        if ($describedCode -ne 0) { "the patch's release failed: $described" }
        elseif ($described -notmatch 'holds\s+Line' -or $described -notmatch 'holds\s+Gate') { "the patch wasn't held to its line and its gate: $described" }
        elseif ($described -notmatch "What if: .*Push refs/tags/v1\.4\.1 in one atomic push") { "the release didn't describe pushing the tag: $described" }
        if ($described -match 'refs/heads/main') { 'the release of a long-term patch moved main' }
        if ($refusedCode -eq 0 -or $refused -notmatch "doesn't follow 1\.4\.1") { "a patch its line had released already wasn't refused: $refused" }
    }
    'a first candidate creates candidate at dev''s tip where the remote has none, opens the promotion once its gate passed, and a later one moves it' = {
        # A remote whose address names github.com, as the candidate command's clone check reads it, with main and dev and
        # no candidate.
        $directory = Join-Path $scratch 'first-candidate' 'github.com' 'sample-org'
        $remote = (Join-Path $directory 'sample.git').Replace('\', '/')
        $clone = Join-Path $scratch 'first-candidate' 'clone'
        $null = New-Item -ItemType Directory -Force -Path $remote, $clone
        $null = Invoke-TestGit -Path $remote -Arguments 'init', '--quiet', '--bare', '--initial-branch=main'
        $null = Invoke-TestGit -Path $clone -Arguments 'init', '--quiet', '--initial-branch=dev'
        $null = Invoke-TestGit -Path $clone -Arguments 'remote', 'add', 'origin', $remote
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.github' 'workflows')
        [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'release.yml'), "jobs:`n  release:`n    steps:`n      - uses: ./actions/release-check`n        with:`n          gate-workflow: ci.yml`n")
        [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.0.0-preview.1```n`n*Unreleased*`n`n- A change.`n")
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/release.yml', 'CHANGELOG.md'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'first'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev', 'dev:main'

        # GitHub, as a PowerShell of its own reads it: no promotion open, the full gate passed on candidate at the commit
        # CANDIDATE_PASSED names, and a promotion opened as asked, each call recorded in CANDIDATE_CALLS.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    [System.IO.File]::AppendAllText($env:CANDIDATE_CALLS, "$($args -join ' ')`n")
    $path = "$($args[1])"
    if ($args[0] -ceq 'pr' -and $args[1] -ceq 'create') { 'https://github.com/sample-org/sample/pull/1'; return }
    if ($path -like '*/pulls?*') { '[]'; return }
    if ($env:CANDIDATE_PASSED -and $path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=candidate*' -and $path -like "*head_sha=$env:CANDIDATE_PASSED*") { '{"workflow_runs":[{"id":21,"head_sha":"' + $env:CANDIDATE_PASSED + '","status":"completed","conclusion":"success"}]}'; return }
    '{"workflow_runs":[]}'
}
'@
        $command = Join-Path $root 'commands' 'New-Candidate.ps1'
        $saved = @{ CANDIDATE_CALLS = $env:CANDIDATE_CALLS; CANDIDATE_PASSED = $env:CANDIDATE_PASSED }
        $env:CANDIDATE_CALLS = Join-Path $scratch 'first-candidate' 'calls.log'
        $env:CANDIDATE_PASSED = ''
        [System.IO.File]::WriteAllText($env:CANDIDATE_CALLS, '')
        $candidate = { param([string] $Version, [string] $Switches) (& $pwsh -NoProfile -NonInteractive -Command "$gh`n& '$command' -Repository sample-org/sample -Version $Version -Path '$clone' -Date 2026-12-05 $Switches; exit `$LASTEXITCODE" 2>&1) -join "`n" }
        $remoteCandidate = { (& git -C $remote rev-parse --verify --quiet refs/heads/candidate) -join '' }

        try {
            $described = & $candidate '1.0.0-preview.1' '-WhatIf'
            $describedCode = $LASTEXITCODE

            if ($describedCode -ne 0) { "a described first candidate failed: $described" }
            elseif ($described -notmatch 'What if: .*Date the entry for 1\.0\.0-preview\.1' -or $described -notmatch 'What if: .*Push dev and candidate at [0-9a-f]{40} in one atomic push') { "a described first candidate didn't describe dating the entry and creating candidate: $described" }
            if (& $remoteCandidate) { 'a described first candidate created candidate' }

            # The entry dated as the command dates it, in a commit of the case's own, which the command would sign.
            [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.0.0-preview.1```n`n*December 5, 2026*`n`n- A change.`n")
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.0.0-preview.1', '--', 'CHANGELOG.md'
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'
            $dev = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'

            $moved = & $candidate '1.0.0-preview.1' ''
            $movedCode = $LASTEXITCODE

            if ($movedCode -ne 0) { "a first candidate failed: $moved" }
            elseif ((& $remoteCandidate) -cne $dev) { "a first candidate left the remote's candidate at '$(& $remoteCandidate)', where dev is at ${dev}: $moved" }
            elseif ($moved -notmatch "candidate is at $dev" -or $moved -notmatch 'Run this again once ci\.yml has passed on candidate') { "a first candidate didn't say it waits for the gate: $moved" }

            $env:CANDIDATE_PASSED = $dev
            $opened = & $candidate '1.0.0-preview.1' ''
            $openedCode = $LASTEXITCODE
            $calls = Get-Content -LiteralPath $env:CANDIDATE_CALLS

            if ($openedCode -ne 0 -or $opened -notmatch 'The promotion is open: https://github\.com/sample-org/sample/pull/1') { "the first candidate's promotion wasn't opened once its gate passed: $opened" }
            if (-not ($calls -match '^pr create --repo sample-org/sample --base main --head candidate --title Release 1\.0\.0-preview\.1')) { "the promotion wasn't opened from candidate into main: $($calls -join ' | ')" }

            # The next release finds candidate on the remote, and moves it.
            [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.0.0-preview.2```n`n*December 6, 2026*`n`n- Another change.`n`n## ``1.0.0-preview.1```n`n*December 5, 2026*`n`n- A change.`n")
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.0.0-preview.2', '--', 'CHANGELOG.md'
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'
            $next = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $env:CANDIDATE_PASSED = ''
            $later = & $candidate '1.0.0-preview.2' ''

            if ($LASTEXITCODE -ne 0 -or (& $remoteCandidate) -cne $next) { "a later candidate didn't move candidate from $dev to ${next}: $later" }
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name])
            }
        }
    }

    'every document''s links and anchors resolve, a broken one is named, and a pinned document links at its release alone' = {
        $directory = Join-Path $scratch 'documents'
        $fence = '`' * 3

        foreach ($folder in 'docs', 'instructions', (Join-Path 'node_modules' 'package')) {
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $directory $folder)
        }

        [System.IO.File]::WriteAllText((Join-Path $directory 'guide.md'), "# Guide`n`n## Using it`n`n## Using it`n`n<a id=`"kept`"></a>`n")
        [System.IO.File]::WriteAllText((Join-Path $directory 'README.md'), (@(
                    '[a](guide.md#using-it) [b](guide.md#using-it-1) [c](guide.md#kept) [d](docs) [e](https://example.com/x)'
                    '[f](https://github.com/sample-org/sample/blob/v1.0.0/guide.md#using-it) [g](https://github.com/sample-org/sample/blob/main/guide.md#kept)'
                    'An example, `[x](nothing.md)`, is text.'
                    $fence, '[y](nothing.md)', $fence
                    '[broken](missing.md) [anchor](guide.md#no-such) [release](https://github.com/sample-org/sample/blob/v1.0.0/missing.md)'
                ) -join "`n"))
        [System.IO.File]::WriteAllText((Join-Path $directory 'instructions' 'rules.md'), '[older](https://github.com/sample-org/sample/blob/v0.9.0/guide.md) [held](https://github.com/sample-org/sample/blob/v1.0.0/guide.md#kept)')
        [System.IO.File]::WriteAllText((Join-Path $directory 'node_modules' 'package' 'notes.md'), '[elsewhere](nothing.md)')

        $result = Test-DocumentLink -Root $directory -Repository 'sample-org/sample' -Release 'v1.0.0' -PinnedPath 'instructions'
        $expected = @(
            'README.md links to missing.md, and missing.md doesn''t exist'
            'README.md links to guide.md#no-such, and its document doesn''t have a heading or id #no-such'
            'README.md links to https://github.com/sample-org/sample/blob/v1.0.0/missing.md, and missing.md doesn''t exist'
            'instructions/rules.md links to https://github.com/sample-org/sample/blob/v0.9.0/guide.md, and a pinned document links into sample-org/sample at its release, v1.0.0, alone'
        )

        if ($result.Documents -ne 3) { "$($result.Documents) documents were checked, where node_modules' is left out of three" }
        if ($result.Links -ne 12) { "$($result.Links) links were counted, where twelve outside code are given" }

        foreach ($problem in $expected) {
            if ($result.Problems -cnotcontains $problem) { "the problem wasn't named: $problem" }
        }

        foreach ($problem in $result.Problems) {
            if ($expected -cnotcontains $problem) { "a link that resolves was named: $problem" }
        }
    }

    'a document under a folder whose name starts with a dot is checked on every platform, and .git''s is left out' = {
        $directory = Join-Path $scratch 'dot-folders'

        foreach ($folder in (Join-Path '.claude' 'skills' 'sample'), (Join-Path '.github' 'docs'), '.git') {
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $directory $folder)
        }

        [System.IO.File]::WriteAllText((Join-Path $directory 'README.md'), '# Sample')
        [System.IO.File]::WriteAllText((Join-Path $directory '.claude' 'skills' 'sample' 'SKILL.md'), '[broken](missing.md)')
        [System.IO.File]::WriteAllText((Join-Path $directory '.github' 'docs' 'notes.md'), '[readme](../../README.md)')
        [System.IO.File]::WriteAllText((Join-Path $directory '.git' 'notes.md'), '[elsewhere](nothing.md)')

        $result = Test-DocumentLink -Root $directory
        $expected = '.claude/skills/sample/SKILL.md links to missing.md, and missing.md doesn''t exist'

        if ($result.Documents -ne 3) { "$($result.Documents) documents were checked, where three are given outside .git" }
        if ((@($result.Problems) -join ' | ') -cne $expected) { "the problems named were: $(@($result.Problems) -join ' | ')" }
    }

    'a link into the repository at a branch is checked as this commit holds it, and at a tag or a commit as its history holds it' = {
        $clone = (New-TestRepository -Name 'document-history').Clone
        [System.IO.File]::WriteAllText((Join-Path $clone 'old.md'), "# Old`n`n## Kept`n")
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'old.md'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'old'
        $old = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'tag', 'v0.9.0'
        $null = Invoke-TestGit -Path $clone -Arguments 'rm', '--quiet', '--', 'old.md'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'removed'
        $null = New-Item -ItemType Directory -Path (Join-Path $clone 'docs')
        [System.IO.File]::WriteAllText((Join-Path $clone 'docs' 'guide.md'), "# Guide`n`n## Using it`n")
        $address = 'https://github.com/sample-org/sample'
        [System.IO.File]::WriteAllText((Join-Path $clone 'README.md'), (@(
                    "[a]($address/blob/main/docs/guide.md#using-it) [b]($address/tree/main/docs) [c]($address/blob/v0.9.0/old.md#kept) [d]($address/blob/$old/old.md)"
                    "[e]($address/blob/main/old.md) [f]($address/blob/main/docs/guide.md#no-such) [g]($address/tree/main/missing)"
                    "[h]($address/blob/v0.9.0/docs/guide.md) [i]($address/blob/v0.9.0/old.md#gone) [j]($address/blob/v0.8.0/old.md)"
                ) -join "`n"))

        $result = Test-DocumentLink -Root $clone -Repository 'sample-org/sample'
        $expected = @(
            "README.md links to $address/blob/main/old.md, and old.md doesn't exist"
            "README.md links to $address/blob/main/docs/guide.md#no-such, and its document doesn't have a heading or id #no-such"
            "README.md links to $address/tree/main/missing, and missing doesn't exist"
            "README.md links to $address/blob/v0.9.0/docs/guide.md, and docs/guide.md doesn't exist at v0.9.0"
            "README.md links to $address/blob/v0.9.0/old.md#gone, and its document at v0.9.0 doesn't have a heading or id #gone"
            "README.md links to $address/blob/v0.8.0/old.md, and the repository's history doesn't hold v0.8.0"
        )

        foreach ($problem in $expected) {
            if ($result.Problems -cnotcontains $problem) { "the problem wasn't named: $problem" }
        }

        foreach ($problem in $result.Problems) {
            if ($expected -cnotcontains $problem) { "a link that resolves was named: $problem" }
        }
    }

    'the nightly run files each job that failed as an issue labeled nightly, or adds the night to the one open for it' = {
        $results = '{"plan":{"result":"success"},"documents":{"result":"failure"},"module":{"result":"skipped"},"watcher":{"result":"failure"}}'
        $calls = @(Invoke-NightlyIssue -Results $results -Open @(@{ number = 4; title = 'The nightly run fails in watcher' }; @{ number = 5; title = 'The nightly run fails in module' }))
        $written = @($calls | Where-Object { $_ -notmatch '^(label|issue) list' })
        $run = 'https://github.com/sample-org/sample/actions/runs/7'

        if ($written.Count -ne 3) { "the run wrote $($written.Count) times: $($written -join ' | ')" }
        if (-not ($written -match '^label create nightly ')) { "the label nightly wasn't created where the repository lacked it: $($written -join ' | ')" }
        if (-not ($written -clike "issue create --title The nightly run fails in documents --body The nightly run failed in documents on dev's commit 0123abc, in $run. --label nightly")) { "documents' failure wasn't filed as an issue labeled nightly: $($written -join ' | ')" }
        if (-not ($written -clike "issue comment 4 --body The nightly run failed in watcher on dev's commit 0123abc, in $run.")) { "watcher's failure wasn't added to the issue open for it: $($written -join ' | ')" }
        if ($written -match 'module|plan') { "a job that didn't fail was filed: $($written -join ' | ')" }
        if (-not ($calls -match '^issue list .*--label nightly')) { "the open issues weren't read by their label: $($calls -join ' | ')" }
    }

    'a nightly run without a failure files nothing, and one that can''t file a failure fails, naming it' = {
        $quiet = @(Invoke-NightlyIssue -Results '{"plan":{"result":"success"},"documents":{"result":"skipped"}}')
        if ($quiet.Count -gt 0) { "a run without a failure called gh: $($quiet -join ' | ')" }

        $refused = try { $null = Invoke-NightlyIssue -Results '{"documents":{"result":"failure"}}' -Labels 'nightly' -Failing 'issue create'; 'nothing' } catch { $_.Exception.Message }
        if ($refused -cne 'Opening an issue for the failure of documents failed: gh: HTTP 403') { "a failure to open the issue gave: $refused" }
    }

    'the ruleset definitions require the project''s own checks, and a repository under a user is bypassed by its admins' = {
        $organization = @(Get-RulesetDefinition -GateCheck 'CI / gate' -PromotionCheck 'promotion')
        $user = @(Get-RulesetDefinition -GateCheck 'CI / gate' -PromotionCheck 'promotion' -OwnerType User)
        $checkOf = { param($Definitions, $Name) ($Definitions | Where-Object { $_['name'] -ceq $Name })['rules'][0]['parameters']['required_status_checks'][0]['context'] }
        $bypassOf = { param($Definitions) @($Definitions | ForEach-Object { $_['bypass_actors'] } | ForEach-Object { "$($_['actor_type']):$($_['actor_id'])" } | Sort-Object -Unique) -join ',' }

        if ((@($organization | ForEach-Object { $_['name'] }) -join ',') -cne 'Branch history,Gate,Promotion,Pull requests,Release tag creation,Release tags') { "the definitions read as $(@($organization | ForEach-Object { $_['name'] }) -join ', ')" }
        if ((& $checkOf $organization 'Gate') -cne 'CI / gate' -or (& $checkOf $organization 'Promotion') -cne 'promotion') { 'a definition didn''t require the project''s own check' }
        if ((& $bypassOf $organization) -cne 'OrganizationAdmin:') { "an organization's repository is bypassed by $(& $bypassOf $organization)" }
        if ((& $bypassOf $user) -cne 'RepositoryRole:5') { "a user's repository is bypassed by $(& $bypassOf $user)" }

        # A definition names its branches, so it means the same branches whatever a repository's default is.
        $refsOf = { param($Name) @(($organization | Where-Object { $_['name'] -ceq $Name })['conditions']['ref_name']['include'] | Sort-Object) -join ',' }
        $leaning = @($organization | Where-Object { @($_['conditions']['ref_name']['include']) -match '^~' })

        if ($leaning.Count -gt 0) { "a definition leans on a repository's setting: $(@($leaning | ForEach-Object { $_['name'] }) -join ', ')" }
        if ((& $refsOf 'Gate') -cne 'refs/heads/dev,refs/heads/main,refs/heads/release/*') { "the Gate ruleset covers $(& $refsOf 'Gate')" }
        if ((& $refsOf 'Promotion') -cne 'refs/heads/main') { "the Promotion ruleset covers $(& $refsOf 'Promotion')" }
    }

    'a ruleset naming the default branch holds only where the default is the branch its definition names' = {
        $definition = @(Get-RulesetDefinition -GateCheck 'Gate' -PromotionCheck 'Promotion') | Where-Object { $_['name'] -ceq 'Promotion' }
        $held = $definition | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
        $held['conditions']['ref_name']['include'] = @('~DEFAULT_BRANCH')
        $actual = $held | ConvertTo-Json -Depth 20 | ConvertFrom-Json

        $onMain = @(Compare-Ruleset -Definition $definition -Actual $actual -DefaultBranch 'main')
        $onDev = @(Compare-Ruleset -Definition $definition -Actual $actual -DefaultBranch 'dev')

        if ($onMain.Count -gt 0) { "~DEFAULT_BRANCH differed where the default is main: $($onMain -join '; ')" }
        if (($onDev -join '; ') -cne 'it applies to ~DEFAULT_BRANCH (refs/heads/dev here) rather than refs/heads/main') { "~DEFAULT_BRANCH where the default is dev read as: $($onDev -join '; ')" }
    }

    'a repository whose default isn''t main differs, and -Apply switches it to main before the rulesets, where the repository has a main' = {
        $definitions = @(Get-RulesetDefinition -GateCheck 'Gate' -PromotionCheck 'Promotion')
        $repository = 'repos/sample-org/sample'

        # The Gate and Promotion rulesets as they were first defined, on the default branch, in a repository whose
        # default is dev.
        $copied = foreach ($name in 'Gate', 'Promotion') {
            $ruleset = ($definitions | Where-Object { $_['name'] -ceq $name }) | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
            $ruleset['conditions']['ref_name']['include'] = @(@('~DEFAULT_BRANCH') + @(if ($name -ceq 'Gate') { 'refs/heads/dev' }))
            $ruleset
        }

        $responses = @{
            "GET $repository" = '{"owner":{"type":"Organization"},"default_branch":"dev"}'
            "GET $repository/rulesets?includes_parents=true&per_page=100" = (@(
                    @{ id = 1; name = 'Gate'; source_type = 'Repository'; source = 'sample-org/sample' }
                    @{ id = 2; name = 'Promotion'; source_type = 'Repository'; source = 'sample-org/sample' }
                ) | ConvertTo-Json -Depth 5 -AsArray)
            "GET $repository/rulesets/1" = $copied[0] | ConvertTo-Json -Depth 20
            "GET $repository/rulesets/2" = $copied[1] | ConvertTo-Json -Depth 20
        }
        $parameters = @{ Repository = 'sample-org/sample'; GateCheck = 'Gate'; PromotionCheck = 'Promotion' }

        $compared = Invoke-SetRuleset -Responses $responses -Parameters $parameters
        $text = $compared.Log -join "`n"

        $coversOf = { param($Run) @($Run.Calls | Where-Object { $_.Call -like 'PUT *' } | ForEach-Object { $body = $_.Body | ConvertFrom-Json; "$($body.name): $(@($body.conditions.ref_name.include | Sort-Object) -join ',')" } | Sort-Object) -join '; ' }

        if ($compared.Code -ne 1) { "a repository whose default is dev exited $($compared.Code)" }
        if (@($compared.Calls | Where-Object { $_.Call -notlike 'GET *' }).Count -gt 0) { "a comparison wrote: $(@($compared.Calls | Where-Object { $_.Call -notlike 'GET *' }).Call -join ', ')" }
        foreach ($expected in 'Default branch Differs: dev rather than main; -Apply switches it to main', 'Gate       Differs, as it applies to ~DEFAULT_BRANCH (refs/heads/dev here), refs/heads/dev rather than refs/heads/dev, refs/heads/main, refs/heads/release/*', 'Promotion  Differs, as it applies to ~DEFAULT_BRANCH (refs/heads/dev here) rather than refs/heads/main') {
            if (-not $text.Contains($expected)) { "the comparison didn't say '$expected': $text" }
        }

        # Without a main, -Apply leaves the default, names why, and holds the rulesets to the branches as they stand.
        $noMain = Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ Apply = $true })
        if (@($noMain.Calls | Where-Object { $_.Call -like 'PATCH *' }).Count -gt 0) { '-Apply switched the default branch of a repository with no main' }
        if (-not ($noMain.Log -join "`n").Contains('Default branch Differs: dev rather than main, and the repository has no main for -Apply to switch it to')) { "-Apply without a main didn't name it: $($noMain.Log -join ' | ')" }
        if ((& $coversOf $noMain) -cne 'Gate: refs/heads/dev,refs/heads/main,refs/heads/release/*; Promotion: refs/heads/main') { "-Apply without a main updated the rulesets to cover $(& $coversOf $noMain)" }
        if ($noMain.Code -ne 1) { "-Apply exited $($noMain.Code) with the default branch still dev" }

        # With a main, -Apply switches the default first, so ~DEFAULT_BRANCH reads as main and Promotion holds.
        $responses["GET $repository/branches/main"] = '{"name":"main"}'
        $applied = Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ Apply = $true })
        $writes = @($applied.Calls | Where-Object { $_.Call -notlike 'GET *' })

        if ($writes.Count -eq 0 -or $writes[0].Call -cne "PATCH $repository" -or ($writes[0].Body | ConvertFrom-Json).default_branch -cne 'main') { "-Apply didn't switch the default branch to main before the rulesets: $($writes.Call -join ', ')" }
        if (@($writes | Where-Object { $_.Call -like 'PATCH *' }).Count -ne 1) { "-Apply patched $(@($writes | Where-Object { $_.Call -like 'PATCH *' }).Count) times" }
        if (-not ($applied.Log -join "`n").Contains('Default branch Switched from dev to main')) { "-Apply didn't say it switched the default branch: $($applied.Log -join ' | ')" }
        if ((& $coversOf $applied) -cne 'Gate: refs/heads/dev,refs/heads/main,refs/heads/release/*') { "-Apply after the switch updated the rulesets to cover $(& $coversOf $applied)" }
        if ($applied.Code -ne 0) { "-Apply exited $($applied.Code) after switching the default branch: $($applied.Log -join ' | ')" }

        $described = Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ Apply = $true; WhatIf = $true }) -Separately
        if (@($described.Calls | Where-Object { $_.Call -notlike 'GET *' }).Count -gt 0) { "a described -Apply wrote: $(@($described.Calls | Where-Object { $_.Call -notlike 'GET *' }).Call -join ', ')" }
        if (-not ($described.Log -match 'What if: .*Switch it from dev to main')) { "a described -Apply didn't describe switching the default branch: $($described.Log -join ' | ')" }
    }

    'the rulesets command holds a repository to the definitions -DefinitionsDirectory names, and refuses a folder that isn''t there' = {
        $folder = Join-Path $scratch "definitions-$([guid]::NewGuid().ToString('N'))"
        $null = New-Item -ItemType Directory -Path $folder
        Copy-Item -Path (Join-Path $root 'rulesets' '*.json') -Destination $folder
        $gate = Get-Content -LiteralPath (Join-Path $folder 'gate.json') -Raw | ConvertFrom-Json -AsHashtable
        $gate['conditions']['ref_name']['include'] = @($gate['conditions']['ref_name']['include']) + 'refs/heads/marker/*'
        [System.IO.File]::WriteAllText((Join-Path $folder 'gate.json'), ($gate | ConvertTo-Json -Depth 20))
        $repository = 'repos/sample-org/sample'
        $responses = @{
            "GET $repository" = '{"owner":{"type":"Organization"},"default_branch":"main"}'
            "GET $repository/rulesets?includes_parents=true&per_page=100" = '[]'
        }
        $parameters = @{ Repository = 'sample-org/sample'; GateCheck = 'Gate'; PromotionCheck = 'Promotion'; Apply = $true }
        $gateOf = { param($Run) $made = $Run.Calls | Where-Object { $_.Call -ceq "POST $repository/rulesets" -and ($_.Body | ConvertFrom-Json).name -ceq 'Gate' } | Select-Object -First 1; if ($made) { @(($made.Body | ConvertFrom-Json).conditions.ref_name.include | Sort-Object) -join ', ' } }

        $given = Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ DefinitionsDirectory = $folder })
        if ($given.Code -ne 0) { "-Apply with a folder of definitions exited $($given.Code): $($given.Log -join ' | ')" }
        if ((& $gateOf $given) -cne 'refs/heads/dev, refs/heads/main, refs/heads/marker/*, refs/heads/release/*') { "the Gate ruleset was made to cover $(& $gateOf $given), rather than the folder's definition" }

        $own = Invoke-SetRuleset -Responses $responses -Parameters $parameters
        if ((& $gateOf $own) -cne 'refs/heads/dev, refs/heads/main, refs/heads/release/*') { "without a folder, the Gate ruleset was made to cover $(& $gateOf $own)" }

        $absent = Join-Path $folder 'absent'
        $refusal = try { $null = Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ DefinitionsDirectory = $absent }); '' } catch { $_.Exception.Message }
        if ($refusal -cne "The ruleset definitions' folder $absent doesn't exist.") { "a folder that isn't there was answered with '$refusal'" }
    }

    'a ruleset as its definition states it holds, past what GitHub adds, and each difference is named' = {
        $definition = @(Get-RulesetDefinition -GateCheck 'Gate' -PromotionCheck 'Promotion') | Where-Object { $_['name'] -ceq 'Pull requests' }
        $held = $definition | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
        $held['id'] = 7
        $held['rules'][0]['parameters']['require_extra_approval_for_unattributed_changes'] = $true
        $held['bypass_actors'][0]['actor_id'] = 1

        $holds = @(Compare-Ruleset -Definition $definition -Actual ($held | ConvertTo-Json -Depth 20 | ConvertFrom-Json))
        if ($holds.Count -gt 0) { "a ruleset as defined differed: $($holds -join '; ')" }

        $held['conditions']['ref_name']['include'] = @('refs/heads/main')
        $held['rules'][0]['parameters']['allowed_merge_methods'] = @('merge', 'rebase')
        $held['rules'] += @{ type = 'creation' }
        $held['bypass_actors'] = @()
        $differences = @(Compare-Ruleset -Definition $definition -Actual ($held | ConvertTo-Json -Depth 20 | ConvertFrom-Json))

        foreach ($expected in 'applies to refs/heads/main rather than refs/heads/dev, refs/heads/main, refs/heads/release/*', 'allowed_merge_methods is merge, rebase rather than rebase', 'holds the rule creation', 'bypassed by nobody rather than OrganizationAdmin::always') {
            if (-not ($differences | Where-Object { $_.Contains($expected) })) { "the difference '$expected' wasn't named: $($differences -join '; ')" }
        }

        if ($differences.Count -ne 4) { "$($differences.Count) differences were named: $($differences -join '; ')" }
    }

    'the SDK taker''s App bypasses each ruleset that asks dev for a pull request, where -TakerApp names it' = {
        $plain = @(Get-RulesetDefinition -GateCheck 'Gate' -PromotionCheck 'Promotion')
        $taking = @(Get-RulesetDefinition -GateCheck 'Gate' -PromotionCheck 'Promotion' -TakerApp 4242)
        $bypassOf = { param($Definitions, $Name) @(($Definitions | Where-Object { $_['name'] -ceq $Name })['bypass_actors'] | ForEach-Object { "$($_['actor_type']):$($_['actor_id']):$($_['bypass_mode'])" } | Sort-Object) -join ',' }

        if ((& $bypassOf $taking 'Pull requests') -cne 'Integration:4242:always,OrganizationAdmin::always') { "the Pull requests ruleset is bypassed by $(& $bypassOf $taking 'Pull requests')" }

        foreach ($name in @($plain | ForEach-Object { $_['name'] } | Where-Object { $_ -cne 'Pull requests' })) {
            if ((& $bypassOf $taking $name) -cne (& $bypassOf $plain $name)) { "the $name ruleset is bypassed by $(& $bypassOf $taking $name)" }
        }

        # The organization's Pull requests ruleset, with the App among its bypass actors.
        $held = ($taking | Where-Object { $_['name'] -ceq 'Pull requests' }) | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
        $held['id'] = 9
        $repository = 'repos/sample-org/sample'
        $responses = @{
            "GET $repository" = '{"owner":{"type":"Organization"},"default_branch":"main"}'
            "GET $repository/rulesets?includes_parents=true&per_page=100" = (@(@{ id = 9; name = 'Pull requests'; source_type = 'Organization'; source = 'sample-org' }) | ConvertTo-Json -Depth 5 -AsArray)
            "GET $repository/rulesets/9?includes_parents=true" = $held | ConvertTo-Json -Depth 20
        }
        $parameters = @{ Repository = 'sample-org/sample'; GateCheck = 'Gate'; PromotionCheck = 'Promotion' }

        $withApp = (Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ TakerApp = 4242 })).Log -join "`n"
        $withoutApp = (Invoke-SetRuleset -Responses $responses -Parameters $parameters).Log -join "`n"

        if (-not $withApp.Contains("Pull requests Holds, as sample-org's ruleset")) { "the ruleset bypassed by the App named didn't hold: $withApp" }
        if ($withApp.Contains('also lets through')) { "the App -TakerApp names was named as beyond the definition: $withApp" }
        if (-not $withoutApp.Contains("Pull requests Holds, as sample-org's ruleset, which also lets through the App 4242")) { "an organization's ruleset letting an App through didn't hold, naming it, without -TakerApp: $withoutApp" }

        # Beyond an App, an organization's ruleset holds to its definition, and a repository's own ruleset to the App -TakerApp names.
        $loosened = $held | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
        $loosened['bypass_actors'] = @($loosened['bypass_actors']) + @{ actor_id = 5; actor_type = 'RepositoryRole'; bypass_mode = 'always' }
        $responses["GET $repository/rulesets/9?includes_parents=true"] = $loosened | ConvertTo-Json -Depth 20
        $loosenedText = (Invoke-SetRuleset -Responses $responses -Parameters $parameters).Log -join "`n"
        if (-not $loosenedText.Contains("sample-org's ruleset, which also lets through the App 4242, differs, as it's bypassed by")) { "an organization's ruleset bypassed by a role beyond its definition held: $loosenedText" }

        $ownResponses = @{
            "GET $repository" = $responses["GET $repository"]
            "GET $repository/rulesets?includes_parents=true&per_page=100" = (@(@{ id = 9; name = 'Pull requests'; source_type = 'Repository'; source = 'sample-org/sample' }) | ConvertTo-Json -Depth 5 -AsArray)
            "GET $repository/rulesets/9" = $held | ConvertTo-Json -Depth 20
        }
        $ownText = (Invoke-SetRuleset -Responses $ownResponses -Parameters $parameters).Log -join "`n"
        if (-not $ownText.Contains('Pull requests Differs, as it''s bypassed by Integration:4242:always, OrganizationAdmin::always rather than OrganizationAdmin::always')) { "a repository's own ruleset letting an App through held without -TakerApp: $ownText" }
        $responses["GET $repository/rulesets/9?includes_parents=true"] = $held | ConvertTo-Json -Depth 20

        # Rulesets the definitions don't hold: each that asks dev for a pull request holds only where the App bypasses it.
        $extra = {
            param($Name, $Include, $Bypass, $Enforcement = 'active', $Exclude = @())
            @{
                name = $Name; target = 'branch'; enforcement = $Enforcement; bypass_actors = @($Bypass)
                conditions = @{ ref_name = @{ include = @($Include); exclude = @($Exclude) } }
                rules = @(@{ type = 'pull_request'; parameters = @{ required_approving_review_count = 0 } })
            }
        }
        $app = @{ actor_id = 4242; actor_type = 'Integration'; bypass_mode = 'always' }
        $admins = @{ actor_id = $null; actor_type = 'OrganizationAdmin'; bypass_mode = 'always' }
        $responses["GET $repository/rulesets?includes_parents=true&per_page=100"] = (@(
                @{ id = 9; name = 'Pull requests'; source_type = 'Organization'; source = 'sample-org' }
                @{ id = 10; name = 'Pull requests into dev'; source_type = 'Repository'; source = 'sample-org/sample' }
                @{ id = 11; name = 'Reviews everywhere'; source_type = 'Organization'; source = 'sample-org' }
                @{ id = 12; name = 'Main reviews'; source_type = 'Repository'; source = 'sample-org/sample' }
                @{ id = 13; name = 'Trial reviews'; source_type = 'Repository'; source = 'sample-org/sample' }
                @{ id = 14; name = 'Reviewed with the App'; source_type = 'Repository'; source = 'sample-org/sample' }
                @{ id = 15; name = 'The App by pull request'; source_type = 'Repository'; source = 'sample-org/sample' }
            ) | ConvertTo-Json -Depth 5 -AsArray)
        $responses["GET $repository/rulesets/10"] = (& $extra 'Pull requests into dev' 'refs/heads/dev' @($admins)) | ConvertTo-Json -Depth 10
        $responses["GET $repository/rulesets/11?includes_parents=true"] = (& $extra 'Reviews everywhere' '~ALL' @($admins)) | ConvertTo-Json -Depth 10
        $responses["GET $repository/rulesets/12"] = (& $extra 'Main reviews' 'refs/heads/main' @($admins)) | ConvertTo-Json -Depth 10
        $responses["GET $repository/rulesets/13"] = (& $extra 'Trial reviews' 'refs/heads/*' @($admins) 'evaluate') | ConvertTo-Json -Depth 10
        $responses["GET $repository/rulesets/14"] = (& $extra 'Reviewed with the App' 'refs/heads/*' @($admins, $app)) | ConvertTo-Json -Depth 10
        $byPullRequest = @{ actor_id = 4242; actor_type = 'Integration'; bypass_mode = 'pull_request' }
        $responses["GET $repository/rulesets/15"] = (& $extra 'The App by pull request' 'refs/heads/dev' @($byPullRequest)) | ConvertTo-Json -Depth 10

        $checked = (Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ TakerApp = 4242 })).Log -join "`n"
        $unchecked = (Invoke-SetRuleset -Responses $responses -Parameters $parameters).Log -join "`n"
        $blocking = "Asks dev for a pull request, and the taker's App 4242 doesn't bypass it always; -Apply leaves it, as the definitions hold no ruleset of its name, and it's changed in"

        foreach ($expected in "Pull requests into dev $blocking the repository's settings", "Reviews everywhere $blocking sample-org's settings", "The App by pull request $blocking the repository's settings", 'Main reviews Kept', 'Trial reviews Kept', 'Reviewed with the App Kept') {
            if (-not $checked.Contains($expected)) { "the rulesets beyond the definitions didn't read '$expected' with -TakerApp: $checked" }
        }

        if ($unchecked.Contains('Asks dev') -or $unchecked.Contains('Reviews everywhere') -or -not $unchecked.Contains('Pull requests into dev Kept')) { "the rulesets beyond the definitions were held to the App without -TakerApp: $unchecked" }

        $onDefault = & $extra 'On the default' '~DEFAULT_BRANCH' @()
        $leavingDev = & $extra 'Leaving dev out' 'refs/heads/**' @() -Exclude 'refs/heads/dev'
        if (-not (Test-PullRequestToDev -Ruleset $onDefault -DefaultBranch 'dev')) { 'a ruleset on the default branch didn''t ask dev, the default, for a pull request' }
        if (Test-PullRequestToDev -Ruleset $onDefault -DefaultBranch 'main') { 'a ruleset on the default branch asked dev, which isn''t the default, for a pull request' }
        if (Test-PullRequestToDev -Ruleset $leavingDev) { 'a ruleset leaving dev out asked dev for a pull request' }
    }

    'a repository''s rulesets are compared without a change, and -Apply creates and updates them but never deletes one' = {
        $definitions = @(Get-RulesetDefinition -GateCheck 'CI / gate' -PromotionCheck 'promotion')
        $definitionOf = { param($Name) $definitions | Where-Object { $_['name'] -ceq $Name } }
        $asHeld = { param($Name, $Id) $ruleset = (& $definitionOf $Name) | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable; $ruleset['id'] = $Id; $ruleset }
        $history = & $asHeld 'Branch history' 2
        $history['conditions']['ref_name']['include'] = @('refs/heads/dev', 'refs/heads/main')
        $repository = 'repos/sample-org/sample'
        $responses = @{
            "GET $repository" = '{"owner":{"type":"Organization"},"default_branch":"main"}'
            "GET $repository/rulesets?includes_parents=true&per_page=100" = (@(
                    @{ id = 1; name = 'Gate'; source_type = 'Repository'; source = 'sample-org/sample' }
                    @{ id = 2; name = 'Branch history'; source_type = 'Repository'; source = 'sample-org/sample' }
                    @{ id = 3; name = 'Custom'; source_type = 'Repository'; source = 'sample-org/sample' }
                    @{ id = 4; name = 'Release tags'; source_type = 'Organization'; source = 'sample-org' }
                ) | ConvertTo-Json -Depth 5 -AsArray)
            "GET $repository/rulesets/1" = (& $asHeld 'Gate' 1) | ConvertTo-Json -Depth 20
            "GET $repository/rulesets/2" = $history | ConvertTo-Json -Depth 20
            "GET $repository/rulesets/4?includes_parents=true" = (& $asHeld 'Release tags' 4) | ConvertTo-Json -Depth 20
        }
        $parameters = @{ Repository = 'sample-org/sample'; GateCheck = 'CI / gate'; PromotionCheck = 'promotion' }

        $compared = Invoke-SetRuleset -Responses $responses -Parameters $parameters
        $written = @($compared.Calls | Where-Object { $_.Call -notlike 'GET *' })
        $text = $compared.Log -join "`n"

        if ($compared.Code -ne 1) { "a comparison with differences exited $($compared.Code)" }
        if ($written.Count -gt 0) { "a comparison wrote: $($written.Call -join ', ')" }
        foreach ($expected in 'Gate       Holds', "Release tags Holds, as sample-org's ruleset", 'Branch history Differs, as it applies to refs/heads/dev, refs/heads/main rather than refs/heads/candidate, refs/heads/dev, refs/heads/main, refs/heads/release/*', 'Promotion  Missing; -Apply creates it', 'Custom     Kept') {
            if (-not $text.Contains($expected)) { "the comparison didn't say '$expected': $text" }
        }

        $applied = Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ Apply = $true })
        $created = @($applied.Calls | Where-Object { $_.Call -ceq "POST $repository/rulesets" } | ForEach-Object { ($_.Body | ConvertFrom-Json).name } | Sort-Object)
        $updated = @($applied.Calls | Where-Object { $_.Call -like 'PUT *' } | ForEach-Object { $_.Call })
        $promotion = $applied.Calls | Where-Object { $_.Call -ceq "POST $repository/rulesets" -and ($_.Body | ConvertFrom-Json).name -ceq 'Promotion' } | Select-Object -First 1

        if ($applied.Code -ne 0) { "-Apply exited $($applied.Code): $($applied.Log -join ' | ')" }
        if (($created -join ',') -cne 'Promotion,Pull requests,Release tag creation') { "-Apply created $($created -join ', ')" }
        elseif (($promotion.Body | ConvertFrom-Json).rules[0].parameters.required_status_checks[0].context -cne 'promotion') { 'the Promotion ruleset was created without the project''s check' }
        if (($updated -join ',') -cne "PUT $repository/rulesets/2") { "-Apply updated $($updated -join ', ')" }
        if (@($applied.Calls | Where-Object { $_.Call -notlike 'GET *' -and ($_.Call -like 'DELETE *' -or $_.Call -match '/rulesets/(3|4)(\?|$)') }).Count -gt 0) { '-Apply touched a ruleset it doesn''t define, or the organization''s' }

        $described = Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ Apply = $true; WhatIf = $true }) -Separately
        $describedWrites = @($described.Calls | Where-Object { $_.Call -notlike 'GET *' })

        if ($describedWrites.Count -gt 0) { "a described -Apply wrote: $($describedWrites.Call -join ', ')" }
        if (-not ($described.Log -match 'What if: .*Create Promotion')) { "a described -Apply didn't describe creating Promotion: $($described.Log -join ' | ')" }
    }
}

try {
    foreach ($name in $cases.Keys) {
        # A case that throws reports what it threw, and the cases after it still run.
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $problems = @(try { & $cases[$name] } catch { "it threw: $($_.Exception.Message)" })
        $seconds = $watch.Elapsed.TotalSeconds.ToString('0.0', [cultureinfo]::InvariantCulture)
        Write-Host ('  {0} {1} ({2} s)' -f $(if ($problems.Count -eq 0) { 'ok  ' } else { 'FAIL' }), $name, $seconds)

        foreach ($problem in $problems) {
            Write-Host "        $problem"
            "$name`: $problem"
        }
    }
}
finally {
    foreach ($name in $gitEnvironment.Keys) { Set-Item -Path "env:$name" -Value $gitEnvironment[$name] }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}
