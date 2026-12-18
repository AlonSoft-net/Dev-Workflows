#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs the cases of the gate's own -Since.

.DESCRIPTION
Each case runs build.ps1 for real, in a PowerShell of its own, in a repository made for it: this checkout's build.ps1
and module, a changelog and a document, and for each part's cases a stand-in that says it ran. It names what it found
wrong. The script writes each case's result and returns one line for each problem, so the gate can fail on them.
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path $root '.sandbox' 'tmp' "build-tests-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Force -Path $scratch
$pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
# The parts whose cases a stand-in holds; the documents' check runs on the repository's own document.
$parts = 'Modules', 'Actions', 'Commands', 'Watcher', 'Taker', 'Build'

# Runs git in a repository the cases made, and fails the case where git fails.
function Invoke-TestGit {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Arguments)

    $output = & git -C $Path @Arguments 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "git $($Arguments -join ' ') failed: $($output -join "`n")"
    }

    (($output | ForEach-Object { "$_" }) -join "`n").Trim()
}

# Commits each file given with its text, and returns the commit.
function New-BuildCommit {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $File)

    foreach ($name in $File.Keys) {
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent (Join-Path $Path $name))
        [System.IO.File]::WriteAllText((Join-Path $Path $name), $File[$name])
    }

    $null = Invoke-TestGit -Path $Path -Arguments 'add', '--all'
    $null = Invoke-TestGit -Path $Path -Arguments 'commit', '--quiet', '-m', "change $(@($File.Keys) -join ', ')"
    Invoke-TestGit -Path $Path -Arguments 'rev-parse', 'HEAD'
}

# A repository holding this checkout's build.ps1 and module, VERSION, a changelog naming it and a document, and for
# each part's cases a stand-in that says it ran, in one commit.
function New-BuildRepository {
    param([Parameter(Mandatory)] [string] $Name)

    $path = Join-Path $scratch $Name
    $null = New-Item -ItemType Directory -Path $path
    Copy-Item -LiteralPath (Join-Path $root 'build.ps1'), (Join-Path $root 'VERSION') -Destination $path
    Copy-Item -LiteralPath (Join-Path $root 'modules') -Destination $path -Recurse
    $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
    $null = Invoke-TestGit -Path $path -Arguments 'init', '--quiet', '--initial-branch=dev'
    $files = @{ '.gitignore' = ".sandbox/`n"; 'CHANGELOG.md' = "# Changelog`n`n## ``$version```n"; 'docs/guide.md' = "# Guide`n" }

    foreach ($part in $parts) {
        $files["tests/$part.Tests.ps1"] = "Write-Host 'ran $part'`n"
    }

    $null = New-BuildCommit -Path $path -File $files
    $path
}

# Runs a repository's build.ps1, or a copy of it at -Script, in a PowerShell of its own with the arguments given, and
# returns its output, its exit code and the parts whose stand-ins ran.
function Invoke-Build {
    param([Parameter(Mandatory)] [string] $Path, [string] $Arguments = '', [string] $Script = (Join-Path $Path 'build.ps1'))

    # A refusal's message is written whole, where PowerShell's view of an error would wrap it.
    $output = @(& $pwsh -NoProfile -NonInteractive -Command "try { & '$Script' $Arguments; exit `$LASTEXITCODE } catch { [Console]::Out.WriteLine(`$_.Exception.Message); exit 1 }" 2>&1 | ForEach-Object { "$_" })
    [pscustomobject]@{ Text = $output -join "`n"; Code = $LASTEXITCODE; Ran = @($parts | Where-Object { $output -ccontains "ran $_" }) }
}

# The cases' git reads a configuration of their own, rather than the machine's, and finds no repository above the
# scratch folder, so a case's folder is a repository only where the case makes it one.
$gitEnvironment = @{ GIT_CONFIG_GLOBAL = $env:GIT_CONFIG_GLOBAL; GIT_CONFIG_NOSYSTEM = $env:GIT_CONFIG_NOSYSTEM; GIT_CEILING_DIRECTORIES = $env:GIT_CEILING_DIRECTORIES }
$env:GIT_CONFIG_GLOBAL = Join-Path $scratch 'gitconfig'
$env:GIT_CONFIG_NOSYSTEM = '1'
$env:GIT_CEILING_DIRECTORIES = $scratch
[System.IO.File]::WriteAllText($env:GIT_CONFIG_GLOBAL, "[user]`n`tname = Dev-Workflows`n`temail = cases@dev-workflows.invalid`n[commit]`n`tgpgsign = false`n[core]`n`tlongpaths = true`n")

$cases = [ordered]@{
    'a run from a recorded pass runs the documents'' check and each part a change since reaches, and counts the pass for the rest' = {
        $path = New-BuildRepository -Name 'reach'
        $first = Invoke-Build -Path $path
        $base = Invoke-TestGit -Path $path -Arguments 'rev-parse', 'HEAD'
        $document = New-BuildCommit -Path $path -File @{ 'docs/guide.md' = "# Guide`n`nMore.`n" }
        $fromDocument = Invoke-Build -Path $path -Arguments "-Since $base"
        $watcher = New-BuildCommit -Path $path -File @{ 'tests/Watcher.Tests.ps1' = "Write-Host 'ran Watcher'`n# Changed.`n" }
        $fromWatcher = Invoke-Build -Path $path -Arguments "-Since $document"
        $null = New-BuildCommit -Path $path -File @{ 'docs/tool.ps1' = "'a script among the documents'`n" }
        $fromScript = Invoke-Build -Path $path -Arguments "-Since $watcher"

        if ($first.Code -ne 0 -or ($first.Ran -join ',') -cne ($parts -join ',')) { "the first run ran $($first.Ran -join ', ') and ended $($first.Code): $($first.Text)" }
        if ($fromDocument.Code -ne 0 -or $fromDocument.Ran.Count -ne 0 -or -not $fromDocument.Text.Contains('Checked 2 documents')) { "a change to a document ran $($fromDocument.Ran -join ', ') and ended $($fromDocument.Code): $($fromDocument.Text)" }
        if ($fromWatcher.Code -ne 0 -or ($fromWatcher.Ran -join ',') -cne 'Watcher') { "a change to the watcher's cases ran $($fromWatcher.Ran -join ', ') and ended $($fromWatcher.Code)" }
        if ($fromScript.Code -ne 0 -or ($fromScript.Ran -join ',') -cne ($parts -join ',')) { "a script among the documents, a path no part names, ran $($fromScript.Ran -join ', ')" }
    }

    'a run counts no pass of a commit the gate ran only some parts on, failed on, or passed under another configuration' = {
        $path = New-BuildRepository -Name 'unrecorded'
        $partial = Invoke-TestGit -Path $path -Arguments 'rev-parse', 'HEAD'
        $documentsOnly = Invoke-Build -Path $path -Arguments '-Part Documents'
        $null = New-BuildCommit -Path $path -File @{ 'docs/guide.md' = "# Guide`n`nMore.`n" }
        $fromPartial = Invoke-Build -Path $path -Arguments "-Since $partial"
        $passed = Invoke-TestGit -Path $path -Arguments 'rev-parse', 'HEAD'
        $failing = New-BuildCommit -Path $path -File @{ 'tests/Taker.Tests.ps1' = "Write-Host 'ran Taker'`n'the taker''s stand-in failed'`n" }
        $failed = Invoke-Build -Path $path -Arguments "-Since $passed"
        $null = New-BuildCommit -Path $path -File @{ 'tests/Taker.Tests.ps1' = "Write-Host 'ran Taker'`n" }
        $fromFailed = Invoke-Build -Path $path -Arguments "-Since $failing"
        $restored = Invoke-TestGit -Path $path -Arguments 'rev-parse', 'HEAD'
        $passes = Join-Path $path '.sandbox' 'gate' 'passes.txt'
        $recorded = @(Get-Content -LiteralPath $passes)
        [System.IO.File]::WriteAllLines($passes, @($recorded | ForEach-Object { $_ -replace "^$restored .*$", "$restored another configuration" }))
        $null = New-BuildCommit -Path $path -File @{ 'docs/guide.md' = "# Guide`n`nMore again.`n" }
        $fromElsewhere = Invoke-Build -Path $path -Arguments "-Since $restored"

        if ($documentsOnly.Code -ne 0 -or $documentsOnly.Ran.Count -ne 0) { "the run of the documents' check alone ran $($documentsOnly.Ran -join ', ') and ended $($documentsOnly.Code): $($documentsOnly.Text)" }
        if ($fromPartial.Code -ne 0 -or ($fromPartial.Ran -join ',') -cne ($parts -join ',') -or -not $fromPartial.Text.Contains("This machine recorded no pass of the gate on $partial")) { "a run from a commit the gate ran only the documents' check on ran $($fromPartial.Ran -join ', '): $($fromPartial.Text)" }
        if ($failed.Code -ne 1 -or ($failed.Ran -join ',') -cne 'Taker') { "the run whose part failed ran $($failed.Ran -join ', ') and ended $($failed.Code)" }
        if (@($recorded | Where-Object { $_ -like "$failing *" }).Count -gt 0) { 'the commit the gate failed on was recorded as passed' }
        if ($fromFailed.Code -ne 0 -or ($fromFailed.Ran -join ',') -cne ($parts -join ',')) { "a run from the commit the gate failed on ran $($fromFailed.Ran -join ', ')" }
        if (($fromElsewhere.Ran -join ',') -cne ($parts -join ',')) { "a run from a pass under another configuration ran $($fromElsewhere.Ran -join ', ')" }
    }

    'the documents'' check holds VERSION to the version rules, so an alpha and a beta pass and a tip build''s version fails' = {
        $path = New-BuildRepository -Name 'version-rule'
        $release = (Import-PowerShellDataFile -LiteralPath (Join-Path $path 'modules' 'Dev-Workflows.psd1')).ModuleVersion

        foreach ($version in "$release-alpha.1", "$release-beta.1", "$release-0.tip.20261205.17") {
            $null = New-BuildCommit -Path $path -File @{ 'VERSION' = "$version`n"; 'CHANGELOG.md' = "# Changelog`n`n## ``$version```n" }
            $run = Invoke-Build -Path $path -Arguments '-Part Documents'
            $refused = $run.Text.Contains("VERSION declares $version, which isn't a version by the version rules")

            if ($version -like '*-0.tip.*') {
                if ($run.Code -eq 0 -or -not $refused) { "VERSION declaring $version wasn't refused: $($run.Text)" }
            }
            elseif ($run.Code -ne 0 -or $refused) { "VERSION declaring $version failed the documents' check: $($run.Text)" }
        }
    }

    'a part the gate names no path for runs on any change' = {
        $path = New-BuildRepository -Name 'unnamed-part'
        $null = Invoke-Build -Path $path
        $base = Invoke-TestGit -Path $path -Arguments 'rev-parse', 'HEAD'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        $unmapped = New-BuildCommit -Path $path -File @{ 'build.ps1' = ($build -replace '(?m)^Watcher: .*\r?\n', '') }
        $fromBuild = Invoke-Build -Path $path -Arguments "-Since $base"
        $null = New-BuildCommit -Path $path -File @{ 'docs/guide.md' = "# Guide`n`nMore.`n" }
        $fromDocument = Invoke-Build -Path $path -Arguments "-Since $unmapped"

        if ($build -notmatch '(?m)^Watcher: ') { 'the gate names no path for the watcher''s part, so the case changes nothing' }
        if (($fromBuild.Ran -join ',') -cne ($parts -join ',')) { "a change to build.ps1 ran $($fromBuild.Ran -join ', ')" }
        if ($fromDocument.Code -ne 0 -or ($fromDocument.Ran -join ',') -cne 'Watcher') { "with no path named for the watcher's part, a change to a document ran $($fromDocument.Ran -join ', '): $($fromDocument.Text)" }
    }

    'a run from an earlier commit refuses a working tree that holds changes or isn''t the top of its repository, and a commit that isn''t one' = {
        $path = New-BuildRepository -Name 'refused'
        [System.IO.File]::WriteAllText((Join-Path $path 'docs' 'draft.md'), "# Draft`n")
        $changed = Invoke-Build -Path $path -Arguments '-Since HEAD'
        Remove-Item -LiteralPath (Join-Path $path 'docs' 'draft.md')
        $unknown = Invoke-Build -Path $path -Arguments '-Since no-such-commit'
        $nested = Join-Path $path 'nested'
        $null = New-Item -ItemType Directory -Path $nested
        Copy-Item -LiteralPath (Join-Path $path 'build.ps1') -Destination $nested
        Copy-Item -LiteralPath (Join-Path $path 'modules') -Destination $nested -Recurse
        $inside = Invoke-Build -Path $path -Script (Join-Path $nested 'build.ps1') -Arguments '-Since HEAD'

        if ($changed.Code -eq 0 -or $changed.Ran.Count -ne 0 -or -not $changed.Text.Contains('the working tree holds changes')) { "a working tree holding a change ran $($changed.Ran -join ', ') and ended $($changed.Code): $($changed.Text)" }
        if ($unknown.Code -eq 0 -or -not $unknown.Text.Contains("-Since names no-such-commit, which isn't a commit.")) { "a commit that isn't one ended $($unknown.Code): $($unknown.Text)" }
        if ($inside.Code -eq 0 -or -not $inside.Text.Contains("isn't the top of a git working tree")) { "a gate below the top of its repository ended $($inside.Code): $($inside.Text)" }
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
    foreach ($name in $gitEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name, $gitEnvironment[$name]) }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}
