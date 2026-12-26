#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs the cases of the gate itself: how it runs its parts, and the parts a change reaches.

.DESCRIPTION
Each case runs build.ps1 for real, in a PowerShell of its own, in a repository made for it: this checkout's build.ps1
and module, a changelog and a document, and for each part's cases a stand-in that says it ran. It names what it found
wrong. The script writes each case's result and returns one line for each problem, so the gate can fail on them.
#>

[CmdletBinding()]
param(
    # The cases it runs, by wildcard patterns of their names; every case unless named.
    [string[]] $Case = @(),

    # The cases it leaves out, by wildcard patterns of their names.
    [string[]] $Except = @(),

    # Returns the names of the cases it would run, and runs none.
    [switch] $List
)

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

# A changelog in its template's form, whose one entry is the version given, unreleased.
function New-BuildChangelog {
    param([Parameter(Mandatory)] [string] $Version)

    "# Changelog`n`n[Roadmap](docs/roadmap.md) · [Decisions](docs/decisions.md)`n`n## ``$Version```n`n*Unreleased*`n"
}

# The roadmap the documentation standard asks of a repository, its navigation line linking the changelog's entry for
# the version on dev, and each section a known empty one.
function New-BuildRoadmap {
    param([Parameter(Mandatory)] [string] $Version)

    $anchor = $Version.ToLowerInvariant() -replace '[^a-z0-9_ -]', ''
    $sections = ('Progress', 'Needs a decision', 'The work', 'Outstanding work', 'Proposed', 'Deferred', 'Rejected proposals' | ForEach-Object { "## $_`n`nNone.`n" }) -join "`n"
    "# Roadmap`n`nNo release yet · **On dev** [``$Version``](../CHANGELOG.md#$anchor) · [Changelog](../CHANGELOG.md) · " +
    "[Decisions](decisions.md) · [Requests](requests.md)`n`n" + $sections
}

# A repository holding this checkout's build.ps1, module and check map, VERSION, a changelog naming it, a document and the
# documents build.ps1 pins, and for each part's cases a stand-in that says it ran, in one commit.
function New-BuildRepository {
    param([Parameter(Mandatory)] [string] $Name)

    $path = Join-Path $scratch $Name
    $null = New-Item -ItemType Directory -Path $path
    Copy-Item -LiteralPath (Join-Path $root 'build.ps1'), (Join-Path $root 'VERSION') -Destination $path
    Copy-Item -LiteralPath (Join-Path $root 'modules'), (Join-Path $root '.config') -Destination $path -Recurse
    $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
    $null = Invoke-TestGit -Path $path -Arguments 'init', '--quiet', '--initial-branch=dev'
    $files = @{ '.gitignore' = ".sandbox/`n"; 'CHANGELOG.md' = New-BuildChangelog -Version $version; 'docs/guide.md' = "# Guide`n" }

    # The records the documentation standard asks of a repository, in their templates' form.
    $files['README.md'] = "# Sample`n`nSample is a project.`n`n## First use`n`nInstall it.`n`n## Example`n`nRun it.`n`n## Project`n`n" +
    "[Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) · [Decisions](docs/decisions.md) · [Requests](docs/requests.md)`n"
    $files['docs/decisions.md'] = "# Decisions`n`n[Roadmap](roadmap.md) · [Rejected proposals](roadmap.md#rejected-proposals)`n"
    $files['docs/requests.md'] = "# Requests`n`n[Roadmap](roadmap.md) · [Changelog](../CHANGELOG.md)`n"
    $files['docs/roadmap.md'] = New-BuildRoadmap -Version $version

    foreach ($pinned in 'instructions/project.md', 'instructions/machine.md', '.claude/skills/sample/SKILL.md', '.claude/agents/sample.md') {
        $files[$pinned] = "# Pinned`n"
    }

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

# Runs the parts' select command of a repository with the changed paths given, and returns the JSON it printed, read as
# a hashtable.
function Select-BuildPart {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Changed)

    (@(& (Join-Path $Path '.config' 'select-parts.ps1') -Path $Changed) -join "`n") | ConvertFrom-Json -AsHashtable
}

# Reads an ordered table a script assigns at its top, such as build.ps1's full tier, by running its assignment alone.
function Read-ScriptTable {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Name)

    $assignment = [regex]::Match([System.IO.File]::ReadAllText($Path), "(?ms)^\`$$Name = \[ordered\]@\{.*?^\}$").Value

    if (-not $assignment) {
        throw "$Path assigns no `$$Name."
    }

    & ([scriptblock]::Create("$assignment`n`$$Name"))
}

# Runs Invoke-AffectedSet on a repository's change since the commit it holds, in a PowerShell of its own with the
# repository's module, as a heavy run nested in the gate's so it never waits on the gate's load, and returns its
# output, its exit code and the parts whose stand-ins ran.
function Invoke-BuildSet {
    param([Parameter(Mandatory)] [string] $Path)

    $quoted = $Path -replace "'", "''"
    $output = @(& $pwsh -NoProfile -NonInteractive -Command "try { `$env:DEV_WORKFLOWS_HEAVY_RUN = '1'; Import-Module '$quoted/modules/Dev-Workflows.psd1'; Invoke-AffectedSet -Path '$quoted' -Base HEAD | Out-Host; exit 0 } catch { [Console]::Out.WriteLine(`$_.Exception.Message); exit 1 }" 2>&1 | ForEach-Object { "$_" })
    [pscustomobject]@{ Text = $output -join "`n"; Code = $LASTEXITCODE; Ran = @($parts | Where-Object { $output -ccontains "ran $_" }) }
}

# Starts a repository's build.ps1 in a PowerShell of its own and returns it, with its output and its errors as they're
# read, so a case can tell the gate's end from the end of its output, which a process the gate started can hold open.
function Start-Build {
    param([Parameter(Mandatory)] [string] $Path)

    $info = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
    foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', "try { & '$(Join-Path $Path 'build.ps1')'; exit `$LASTEXITCODE } catch { [Console]::Out.WriteLine(`$_.Exception.Message); exit 1 }") { $info.ArgumentList.Add($argument) }
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = [System.Diagnostics.Process]::Start($info)
    [pscustomobject]@{ Process = $process; Output = $process.StandardOutput.ReadToEndAsync(); Errors = $process.StandardError.ReadToEndAsync() }
}

# Reads what a gate Start-Build started wrote, once its output has closed, or nothing after half a minute.
function Read-BuildText {
    param([Parameter(Mandatory)] [object] $Build)

    if ([System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]] @($Build.Output, $Build.Errors), 30000)) { ($Build.Output.Result + $Build.Errors.Result) -replace '\r\n', "`n" } else { '' }
}

# The cases' git reads a configuration of their own, rather than the machine's, and finds no repository above the
# scratch folder, so a case's folder is a repository only where the case makes it one.
$gitEnvironment = @{ GIT_CONFIG_GLOBAL = $env:GIT_CONFIG_GLOBAL; GIT_CONFIG_NOSYSTEM = $env:GIT_CONFIG_NOSYSTEM; GIT_CEILING_DIRECTORIES = $env:GIT_CEILING_DIRECTORIES }
$env:GIT_CONFIG_GLOBAL = Join-Path $scratch 'gitconfig'
$env:GIT_CONFIG_NOSYSTEM = '1'
$env:GIT_CEILING_DIRECTORIES = $scratch
[System.IO.File]::WriteAllText($env:GIT_CONFIG_GLOBAL, "[user]`n`tname = Dev-Workflows`n`temail = cases@dev-workflows.invalid`n[commit]`n`tgpgsign = false`n[core]`n`tlongpaths = true`n")

$cases = [ordered]@{
    'the parts'' select command selects the documents'' check for every path, each part a path''s patterns name, and every part for a path no part names' = {
        $path = New-BuildRepository -Name 'select'
        $cases = [ordered]@{
            'docs/guide.md'           = 'Documents'
            'docs/examples/roadmap.md' = 'Documents,Modules'
            '.github/workflows/ci.yml' = 'Documents,Actions'
            '.github/workflows/release.yml' = 'Documents,Modules,Actions'
            'tests/Watcher.Tests.ps1' = 'Documents,Watcher'
            'tests/Modules.Tests.ps1' = 'Documents,Modules,Build'
            'instructions/project.md' = 'Documents,Commands'
            'docs/tool.ps1'           = 'Documents,Modules,Actions,Commands,Watcher,Taker,Build'
            'modules/Machine.psm1'    = 'Documents,Modules,Actions,Commands,Watcher,Taker,Build'
        }

        foreach ($changed in $cases.Keys) {
            $answer = Select-BuildPart -Path $path -Changed $changed
            if (($answer.selection -join ',') -cne $cases[$changed] -or $answer.whole -or $answer.count -ne $answer.selection.Count) { "$changed selected $($answer.selection -join ', '), whole $($answer.whole), count $($answer.count), where it reaches $($cases[$changed])" }
        }

        $both = Select-BuildPart -Path $path -Changed 'tests/Taker.Tests.ps1', 'tests/Watcher.Tests.ps1'
        if (($both.selection -join ',') -cne 'Documents,Watcher,Taker') { "two paths selected $($both.selection -join ', '), out of the gate's order or with a part neither reaches" }
        $none = Select-BuildPart -Path $path -Changed @()
        if ($none.selection.Count -ne 0 -or $none.count -ne 0) { "no path selected $($none.selection -join ', ')" }
    }

    'the parts'' select command changes a part''s digest exactly where a path that reaches it changes, and leaves out the check map and what git ignores' = {
        $path = New-BuildRepository -Name 'digests'
        $changes = [ordered]@{
            'docs/guide.md'           = "# Guide`n`nMore.`n"
            'tests/Watcher.Tests.ps1' = "Write-Host 'ran Watcher'`n# Changed.`n"
            'tests/Modules.Tests.ps1' = "Write-Host 'ran Modules'`n# Changed.`n"
            'docs/new.ps1'            = "'a new file git doesn''t track'`n"
            '.config/checks.json'     = $null
            '.sandbox/ignored.txt'    = "ignored`n"
        }

        foreach ($changed in $changes.Keys) {
            $before = Select-BuildPart -Path $path -Changed $changed
            $file = Join-Path $path $changed
            $text = if ($null -ne $changes[$changed]) { $changes[$changed] } else { [System.IO.File]::ReadAllText($file) + "`n" }
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $file)
            [System.IO.File]::WriteAllText($file, $text)
            $after = Select-BuildPart -Path $path -Changed $changed
            $moved = @($after.inputs.Keys | Where-Object { $after.inputs[$_] -cne $before.inputs[$_] })
            $reached = if ($changed -ceq '.config/checks.json' -or $changed.StartsWith('.sandbox/')) { @() } else { @($after.selection) }
            if (($moved -join ',') -cne ($reached -join ',')) { "changing $changed moved the digests of $($moved -join ', '), where it reaches $($reached -join ', ')" }
        }

        if (@((Select-BuildPart -Path $path -Changed @()).inputs.Keys).Count -ne $parts.Count + 1) { 'the command gave no digest for some part' }
    }

    'the gate runs only the parts -Selection names, side by side' = {
        $path = New-BuildRepository -Name 'selection'
        $run = Invoke-Build -Path $path -Arguments '-Selection Watcher,Taker'
        $documents = Invoke-Build -Path $path -Arguments '-Selection Documents'

        if ($run.Code -ne 0 -or ($run.Ran -join ',') -cne 'Watcher,Taker' -or $run.Text.Contains('Checked ')) { "the run of Watcher and Taker ran $($run.Ran -join ', ') and ended $($run.Code): $($run.Text)" }
        if ($documents.Code -ne 0 -or $documents.Ran.Count -ne 0 -or -not $documents.Text.Contains('Checked ')) { "the run of the documents' check ran $($documents.Ran -join ', ') and ended $($documents.Code): $($documents.Text)" }
    }

    'the affected set runs the parts a change reaches in one run of the gate, and skips a part whose inputs match its recorded pass' = {
        $path = New-BuildRepository -Name 'affected'
        [System.IO.File]::WriteAllText((Join-Path $path 'tests' 'Watcher.Tests.ps1'), "Write-Host 'ran Watcher'`n# Changed.`n")
        [System.IO.File]::WriteAllText((Join-Path $path 'tests' 'Taker.Tests.ps1'), "Write-Host 'ran Taker'`n# Changed.`n")
        $first = Invoke-BuildSet -Path $path
        [System.IO.File]::WriteAllText((Join-Path $path 'tests' 'Taker.Tests.ps1'), "Write-Host 'ran Taker'`n# Changed again.`n")
        $second = Invoke-BuildSet -Path $path
        $third = Invoke-BuildSet -Path $path

        if ($first.Code -ne 0 -or ($first.Ran -join ',') -cne 'Watcher,Taker' -or @($first.Text -split "`n" | Where-Object { $_ -ceq 'The gate passed.' }).Count -ne 1 -or -not $first.Text.Contains('Gate runs for Documents, Watcher, Taker.')) { "the first run ran $($first.Ran -join ', ') and ended $($first.Code): $($first.Text)" }
        if ($second.Code -ne 0 -or ($second.Ran -join ',') -cne 'Taker' -or -not $second.Text.Contains('Gate skips Watcher: its inputs match the pass recorded on ') -or -not $second.Text.Contains('Gate runs for Documents, Taker.')) { "the run after a change to the taker's cases ran $($second.Ran -join ', ') and ended $($second.Code): $($second.Text)" }
        if ($third.Code -ne 0 -or $third.Ran.Count -ne 0 -or -not $third.Text.Contains('Gate skips: its inputs match the passes recorded for Documents on ') -or -not $third.Text.Contains('No check runs, so the run doesn''t wait for room.')) { "the run with nothing changed since ran $($third.Ran -join ', ') and ended $($third.Code): $($third.Text)" }
    }

    'the documents'' check holds VERSION to the version rules, so an alpha and a beta pass and a tip build''s version fails' = {
        $path = New-BuildRepository -Name 'version-rule'
        $release = (Import-PowerShellDataFile -LiteralPath (Join-Path $path 'modules' 'Dev-Workflows.psd1')).ModuleVersion

        foreach ($version in "$release-alpha.1", "$release-beta.1", "$release-0.tip.20261205.17") {
            $null = New-BuildCommit -Path $path -File @{ 'VERSION' = "$version`n"; 'CHANGELOG.md' = New-BuildChangelog -Version $version; 'docs/roadmap.md' = New-BuildRoadmap -Version $version }
            $run = Invoke-Build -Path $path -Arguments '-Part Documents'
            $refused = $run.Text.Contains("VERSION declares $version, which isn't a version by the version rules")

            if ($version -like '*-0.tip.*') {
                if ($run.Code -eq 0 -or -not $refused) { "VERSION declaring $version wasn't refused: $($run.Text)" }
            }
            elseif ($run.Code -ne 0 -or $refused) { "VERSION declaring $version failed the documents' check: $($run.Text)" }
        }
    }

    'the gate runs the parts'' cases side by side, its shares in turn, and writes each part''s output whole, its problems and its time in the parts'' order' = {
        $path = New-BuildRepository -Name 'side-by-side'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        # Modules is divided in two: the cases named held, and the rest, and the full tier holds none of its cases.
        $divided = [regex]::Replace([regex]::Replace($build, '(?ms)^\$partShares = @\{.*?^\}$', "`$partShares = @{`n    Modules = @(, @('held *'))`n}"), '(?ms)^\$fullTier = \[ordered\]@\{.*?^\}$', '$fullTier = [ordered]@{}')
        # Modules' share of the cases named held holds until Commands, which starts after it, has ended, so the two run
        # side by side and Commands ends first.
        $standIn = @'
param([string] $Part, [string[]] $Case, [string[]] $Except, [string] $Problem = '', [string] $Hold = '')
$name = "$Part$(if ($Case) { " share $($Case -join ', ')" } elseif ($Except) { " without $($Except -join ', ')" })"
$key = $name -replace '\W', '-'
$signals = Join-Path $PSScriptRoot '..' '.sandbox' 'signals'
$null = New-Item -ItemType Directory -Force -Path $signals
Write-Host "ran $name"

if ($Hold) {
    $deadline = [datetime]::UtcNow.AddMinutes(1)
    $ended = Join-Path $signals "ended-$Hold"

    while (-not (Test-Path -LiteralPath $ended) -and [datetime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
    $holder = if (Test-Path -LiteralPath $ended) { [int][System.IO.File]::ReadAllText($ended) } else { 0 }
    while ($holder -and (Get-Process -Id $holder -ErrorAction Ignore) -and [datetime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
    if ([datetime]::UtcNow -ge $deadline) { "$name held a minute, and $Hold didn't end beside it" }
}

Write-Host "$name's second line"
[System.IO.File]::WriteAllText((Join-Path $signals "ended-$key"), "$PID")
if ($Problem) { $Problem }
'@
        $files = @{ 'build.ps1' = $divided; 'tests/standin.ps1' = $standIn }

        foreach ($part in $parts) {
            $arguments = switch ($part) { 'Modules' { "if (`$Case) { @{ Hold = 'Commands'; Problem = 'a problem of Modules' } } else { @{} }" } 'Commands' { "@{ Problem = 'a problem of Commands' }" } default { '@{}' } }
            $files["tests/$part.Tests.ps1"] = "param([string[]] `$Case, [string[]] `$Except)`n`$more = $arguments`n& (Join-Path `$PSScriptRoot 'standin.ps1') -Part $part -Case `$Case -Except `$Except @more`n"
        }

        $null = New-BuildCommit -Path $path -File $files
        $run = Invoke-Build -Path $path
        $lines = @($run.Text -split "`n")
        $names = @(foreach ($part in $parts) { if ($part -ceq 'Modules') { 'Modules share held *'; 'Modules without held *' } else { $part } })
        $expected = @(foreach ($name in $names) { "ran $name"; "$name's second line" })
        $written = @($lines | Where-Object { $_ -like 'ran *' -or $_ -like "*'s second line" })
        $timeLine = @($lines | Where-Object { $_ -like "Each part's time: *" })
        $timed = @(if ($timeLine) { [regex]::Matches($timeLine[0], '(\w+) \d+\.\d s') | ForEach-Object { $_.Groups[1].Value } })

        if ($divided -ceq $build) { 'the gate names no share of a part''s cases, so the case divides none' }
        if ($run.Code -ne 1 -or -not $run.Text.Contains("The gate failed: 2 problems.")) { "the run whose two parts found a problem ended $($run.Code): $($run.Text)" }
        if (($written -join '|') -cne ($expected -join '|')) { "the parts' output read, in turn: $($written -join ' | ')" }
        if (-not $run.Text.Contains("`n  a problem of Modules`n  a problem of Commands`nThe gate failed")) { "the problems were listed as: $($run.Text)" }
        if ($run.Text.Contains('held a minute')) { "Modules and Commands didn't run side by side: $($run.Text)" }
        if (($timed -join ',') -cne ((@('Documents') + $parts) -join ',') -or $timeLine[0] -notmatch "; the gate's, \d+\.\d s\.$") { "each part's time read: $timeLine" }
    }

    'the gate runs as many shares of the parts'' cases at once as its bound, and no more' = {
        $path = New-BuildRepository -Name 'bounded'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        $bound = [int]([regex]::Match($build, '(?m)^\$partsAtOnce = (\d+)$').Groups[1].Value)
        $calls = Join-Path $path '.sandbox' 'starts.txt'
        $release = Join-Path $path '.sandbox' 'release'
        # Modules is divided into as many shares as the bound and one more, so the parts' shares outnumber the bound.
        $patterns = @(1..[Math]::Max($bound, 1) | ForEach-Object { "    , @('held $_ *')" }) -join "`n"
        $divided = [regex]::Replace($build, '(?ms)^\$partShares = @\{.*?^\}$', "`$partShares = @{`n    Modules = @(`n$patterns`n    )`n}")
        # The gate notes each time it has started the shares it would, so the case reads how many run only once the
        # gate has had its chance to start another.
        $hooked = [regex]::Replace($divided, '(?ms)^(function Start-WaitingShare \{\r?\n.*?)^\}', "`$1    [System.IO.File]::AppendAllText('$($calls -replace "'", "''")', '.')`n}")
        # Each stand-in holds until the case releases it, so no share ends while the case counts them.
        $standIn = @'
param([string] $Part, [string[]] $Case, [string[]] $Except)
$release = Join-Path $PSScriptRoot '..' '.sandbox' 'release'
$deadline = [datetime]::UtcNow.AddMinutes(2)
while (-not (Test-Path -LiteralPath $release) -and [datetime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
Write-Host "ran $Part$(if ($Case) { " share $($Case -join ', ')" })"
if (-not (Test-Path -LiteralPath $release)) { "$Part held two minutes, and the case didn't release it" }
'@
        $files = @{ 'build.ps1' = $hooked; 'tests/standin.ps1' = $standIn }

        foreach ($part in $parts) {
            $files["tests/$part.Tests.ps1"] = "param([string[]] `$Case, [string[]] `$Except)`n& (Join-Path `$PSScriptRoot 'standin.ps1') -Part $part -Case `$Case -Except `$Except`n"
        }

        $null = New-BuildCommit -Path $path -File $files
        $info = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
        foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', "& '$(Join-Path $path 'build.ps1')'; exit `$LASTEXITCODE") { $info.ArgumentList.Add($argument) }
        $info.UseShellExecute = $false
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $gate = [System.Diagnostics.Process]::Start($info)

        try {
            $output = $gate.StandardOutput.ReadToEndAsync()
            $errors = $gate.StandardError.ReadToEndAsync()
            # The gate starts its shares as it begins, and tries again once it waits on them, while every share it started
            # holds, so by its second try it has started every share it would. The deadline only ends a run that stalled.
            $deadline = [datetime]::UtcNow.AddMinutes(2)
            while (-not $gate.HasExited -and -not ((Test-Path -LiteralPath $calls) -and [System.IO.File]::ReadAllText($calls).Length -ge 2) -and [datetime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
            $called = (Test-Path -LiteralPath $calls) -and [System.IO.File]::ReadAllText($calls).Length -ge 2
            $started = @(Get-Process -Name pwsh -ErrorAction Ignore | Where-Object { $_.Parent -and $_.Parent.Id -eq $gate.Id }).Count
            [System.IO.File]::WriteAllText($release, '')
            $ended = $gate.WaitForExit(120000)
        }
        finally {
            if (-not $gate.HasExited) { $gate.Kill($true) }
        }

        $text = if ($ended) { ($output.Result + $errors.Result).TrimEnd() } else { '' }
        $ran = @($text -split '\r?\n' | Where-Object { $_ -like 'ran *' })

        if ($divided -ceq $build) { 'the gate names no share of a part''s cases, so the case divides none' }
        if ($hooked -ceq $divided) { 'the gate has no Start-WaitingShare, so the case can''t tell when it has started its shares' }
        if ($bound -lt 2) { "the gate's bound reads $bound, so its parts can't run side by side" }
        if (-not $called) { "the gate didn't wait on its shares in two minutes: $text" }
        elseif ($started -ne $bound) { "the gate ran $started of its shares at once, where its bound is $bound" }
        if (-not $ended) { 'the gate didn''t end in two minutes once its shares were released' }
        elseif ($gate.ExitCode -ne 0 -or $ran.Count -ne $bound + 1 + $parts.Count - 1) { "the gate ran $($ran.Count) shares and ended $($gate.ExitCode): $text" }
    }

    'the full gate runs each case of a divided part in exactly one of its shares, and the fast gate each case but the full tier''s' = {
        $path = New-BuildRepository -Name 'shares'
        # Each stand-in lists the cases its part's script would run for its share, and runs none.
        $standIn = @'
param([string] $Part, [string] $Script, [string[]] $Case, [string[]] $Except)
$listed = Join-Path $PSScriptRoot '..' '.sandbox' 'listed'
$null = New-Item -ItemType Directory -Force -Path $listed
$names = @(& $Script -List -Case $Case -Except $Except)
[System.IO.File]::WriteAllText((Join-Path $listed "$Part-$([guid]::NewGuid().ToString('N')).json"), (ConvertTo-Json -InputObject $names))
Write-Host "ran $Part"
'@
        $files = @{ 'tests/standin.ps1' = $standIn }

        foreach ($part in $parts) {
            $script = (Join-Path $root 'tests' "$part.Tests.ps1") -replace "'", "''"
            $files["tests/$part.Tests.ps1"] = "param([string[]] `$Case = @(), [string[]] `$Except = @())`nif (`$Case -or `$Except) { & (Join-Path `$PSScriptRoot 'standin.ps1') -Part $part -Script '$script' -Case `$Case -Except `$Except } else { Write-Host 'ran $part' }`n"
        }

        $null = New-BuildCommit -Path $path -File $files
        $tier = Read-ScriptTable -Path (Join-Path $root 'build.ps1') -Name 'fullTier'
        $listedFolder = Join-Path $path '.sandbox' 'listed'
        # Each run's lists, by part: every name its shares listed, a name once for each share that listed it.
        $runs = [ordered]@{}

        foreach ($gate in 'Full', 'Fast') {
            $run = Invoke-Build -Path $path -Arguments "-Gate $gate"
            if ($run.Code -ne 0) { "the $gate gate's run of the shares' lists ended $($run.Code): $($run.Text)" }
            $runs[$gate] = @{}
            foreach ($file in @(Get-ChildItem -LiteralPath $listedFolder -Filter '*.json' -ErrorAction Ignore)) { $runs[$gate][$file.Name -replace '-.*$', ''] += @(ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($file.FullName))) }
            Remove-Item -LiteralPath $listedFolder -Recurse -Force -ErrorAction Ignore
        }

        $divided = @($runs['Full'].Keys | Sort-Object)
        if ($divided.Count -eq 0) { 'the gate divides no part''s cases, so the case compares none' }
        if (@($tier.Keys).Count -eq 0) { 'the gate names no full tier, so the fast gate leaves out no case' }

        foreach ($part in $divided) {
            $all = @(& $pwsh -NoProfile -NonInteractive -Command "& '$((Join-Path $root 'tests' "$part.Tests.ps1") -replace "'", "''")' -List" 2>&1 | ForEach-Object { "$_" })
            $tierPatterns = @($tier.Keys | Where-Object { $tier[$_].Part -ceq $part } | ForEach-Object { $tier[$_].Shares | ForEach-Object { $_ } })

            foreach ($gate in $runs.Keys) {
                $ran = @($runs[$gate][$part])

                foreach ($name in $all) {
                    $times = @($ran | Where-Object { $_ -ceq $name }).Count
                    $expected = if ($gate -ceq 'Fast' -and @($tierPatterns | Where-Object { $name -like $_ }).Count -gt 0) { 0 } else { 1 }
                    if ($times -ne $expected) { "the $gate gate's shares of the $part part ran '$name' $times times" }
                }

                foreach ($name in @($ran | Where-Object { $all -cnotcontains $_ } | Sort-Object -Unique)) { "the $gate gate's shares of the $part part ran '$name', which isn't one of its cases" }
            }
        }
    }

    'the fast gate runs the groups -Group names beside its parts, the full gate with -Selection the groups named alone, and a full-tier pattern that names no case fails each' = {
        $path = New-BuildRepository -Name 'groups'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        # The full tier is one group of the watcher's: its slow case. The watcher's fast case is a share of its own, so
        # two of its shares leave the group's pattern out.
        $grouped = [regex]::Replace($build, '(?ms)^\$fullTier = \[ordered\]@\{.*?^\}$', '$fullTier = [ordered]@{ Slow = @{ Part = ''Watcher''; Shares = @(, @(''a slow *'')) } }')
        $grouped = [regex]::Replace($grouped, '(?ms)^\$partShares = @\{.*?^\}$', '$partShares = @{ Watcher = @(, @(''a fast *'')) }')
        # The watcher's stand-in runs the cases its patterns pick, as a part's script does, and names a pattern that names
        # no case as a problem.
        $standIn = @'
param([string[]] $Case = @(), [string[]] $Except = @())
$names = 'a fast case', 'a slow case'
foreach ($pattern in @($Case) + @($Except)) { if (-not @($names | Where-Object { $_ -like $pattern })) { "No case's name matches $pattern" } }
foreach ($name in $names) { if ((-not $Case -or @($Case | Where-Object { $name -like $_ })) -and -not @($Except | Where-Object { $name -like $_ })) { Write-Host "ran $name" } }
'@
        $null = New-BuildCommit -Path $path -File @{ 'build.ps1' = $grouped; 'tests/Watcher.Tests.ps1' = $standIn }
        $ranCases = { param($Run) @($Run.Text -split "`n" | Where-Object { $_ -like 'ran a * case' } | ForEach-Object { $_.Substring(4) } | Sort-Object) -join ', ' }
        $expected = [ordered]@{
            '-Part Watcher'              = 'a fast case'
            '-Part Watcher -Group Slow'       = 'a fast case, a slow case'
            '-Part Watcher -Group Slow, Slow' = 'a fast case, a slow case'
            '-Part Watcher -Gate Full'        = 'a fast case, a slow case'
            '-Gate Full -Selection Slow'      = 'a slow case'
            '-Gate Full -Selection Slow, Slow' = 'a slow case'
        }

        if ($grouped -ceq $build) { 'the gate names no full tier, so the case groups none' }

        foreach ($arguments in $expected.Keys) {
            $run = Invoke-Build -Path $path -Arguments $arguments
            if ($run.Code -ne 0 -or (& $ranCases $run) -cne $expected[$arguments] -or $run.Ran.Count -ne 0 -or $run.Text.Contains('Checked ')) { "the run with $arguments ran $(& $ranCases $run), the parts $($run.Ran -join ', '), and ended $($run.Code): $($run.Text)" }
        }

        $refusals = [ordered]@{
            '-Group Nope'                   = '-Group names Nope, which isn''t a group of the full tier: Slow.'
            '-Gate Full -Group Slow'        = '-Gate Full runs every group of the parts it runs, so it takes no -Group.'
            '-Gate Full -Selection Watcher' = '-Selection names Watcher, where it names the full tier''s groups: Slow.'
            '-Gate full'                    = 'Cannot validate argument on parameter ''Gate''. The argument "full" does not belong to the set "Fast,Full"'
            '-Gate Full -Part watcher'      = 'Cannot validate argument on parameter ''Part''. The argument "watcher" does not belong to the set'
            '-Gate full -Selection Slow'    = 'Cannot validate argument on parameter ''Gate''.'
        }

        foreach ($arguments in $refusals.Keys) {
            $run = Invoke-Build -Path $path -Arguments $arguments
            if ($run.Code -eq 0 -or -not $run.Text.Contains($refusals[$arguments])) { "the run with $arguments wasn't refused: $($run.Text)" }
        }

        # Once the slow case is renamed, the group's pattern names no case, in the fast gate and in the full gate.
        $null = New-BuildCommit -Path $path -File @{ 'tests/Watcher.Tests.ps1' = $standIn.Replace("'a slow case'", "'a slower case'") }

        foreach ($arguments in '-Part Watcher', '-Part Watcher -Gate Full') {
            $run = Invoke-Build -Path $path -Arguments $arguments
            if ($run.Code -ne 1 -or -not $run.Text.Contains("  No case's name matches a slow *`nThe gate failed: 1 problem.")) { "the run with $arguments passed a pattern that names no case, or named it more than once: $($run.Text)" }
        }

        # A group's share is named by its group in what the gate says of it, even where it's its part's one share.
        $null = New-BuildCommit -Path $path -File @{ 'tests/Watcher.Tests.ps1' = $standIn.Replace('$names = ', 'if ($Case -ccontains ''a slow *'') { throw ''the slow share broke'' }' + "`n" + '$names = ') }
        $run = Invoke-Build -Path $path -Arguments '-Gate Full -Selection Slow'
        if ($run.Code -ne 1 -or -not $run.Text.Contains("  The Watcher part's cases for the Slow group's share of 'a slow *' stopped: the slow share broke")) { "the group's one share failed without its group's name: $($run.Text)" }
    }

    'a part whose cases stop, or whose PowerShell ends without its result, fails the gate, naming the part and its share, and the other parts still run' = {
        $path = New-BuildRepository -Name 'stopped'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        # Taker and Watcher are each divided in two: the cases named held, and the rest.
        $divided = [regex]::Replace($build, '(?ms)^\$partShares = @\{.*?^\}$', "`$partShares = @{`n    Taker = @(, @('held *'))`n    Watcher = @(, @('held *'))`n}")
        $null = New-BuildCommit -Path $path -File @{ 'build.ps1' = $divided; 'tests/Taker.Tests.ps1' = "Write-Host 'ran Taker'`nthrow 'the stand-in stopped'`n"; 'tests/Watcher.Tests.ps1' = "Write-Host 'ran Watcher'`n[Environment]::Exit(3)`n" }
        $run = Invoke-Build -Path $path

        if ($divided -ceq $build) { 'the gate names no share of a part''s cases, so the case divides none' }
        if ($run.Code -ne 1 -or ($run.Ran -join ',') -cne ($parts -join ',')) { "the run whose parts stopped ran $($run.Ran -join ', ') and ended $($run.Code): $($run.Text)" }

        foreach ($share in "for the share of 'held *'", "for the share without 'held *'") {
            if (-not $run.Text.Contains("  The Taker part's cases $share stopped: the stand-in stopped`n")) { "a share whose cases threw wasn't named $share`: $($run.Text)" }
            if (-not $run.Text.Contains("  The Watcher part's PowerShell $share ended with exit code 3 and gave no result.`n")) { "a share whose PowerShell ended without its result wasn't named $share`: $($run.Text)" }
        }

        if (-not $run.Text.Contains('The gate failed: 4 problems.')) { "the run whose parts stopped passed: $($run.Text)" }
    }

    'a share whose output a process its cases started holds open past its end fails the gate, naming the share, and the gate ends' = {
        $path = New-BuildRepository -Name 'held-output'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        $shortened = $build.Replace('$outputGrace = [TimeSpan]::FromSeconds(10)', '$outputGrace = [TimeSpan]::FromSeconds(2)')
        $holderFile = Join-Path $path '.sandbox' 'holder'
        # The Watcher's stand-in starts a PowerShell that inherits its output and outlives it by a minute.
        $standIn = @'
Write-Host 'ran Watcher'
$pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
$holder = Start-Process -FilePath $pwsh -ArgumentList '-NoProfile', '-NonInteractive', '-Command', 'Start-Sleep -Seconds 60' -NoNewWindow -PassThru
[System.IO.File]::WriteAllText((Join-Path $PSScriptRoot '..' '.sandbox' 'holder'), "$($holder.Id)")
'@
        $null = New-BuildCommit -Path $path -File @{ 'build.ps1' = $shortened; 'tests/Watcher.Tests.ps1' = $standIn }

        # The holder can inherit the gate's own output too, so the case reads the gate's end from its process, and its
        # output once the holder is stopped. The deadline only ends a run that stalled.
        $gate = Start-Build -Path $path

        try {
            $ended = $gate.Process.WaitForExit(50000)
        }
        finally {
            if (-not $gate.Process.HasExited) { $gate.Process.Kill($true) }
            if (Test-Path -LiteralPath $holderFile) { Stop-Process -Id ([int][System.IO.File]::ReadAllText($holderFile)) -Force -ErrorAction Ignore }
        }

        $text = Read-BuildText -Build $gate

        if ($shortened -ceq $build) { 'the gate gives no time a share''s output may stay open, so the case shortens none' }
        if (-not (Test-Path -LiteralPath $holderFile)) { "the stand-in started no PowerShell to hold its output: $text" }
        if (-not $ended) { 'the gate waited on the process that held a share''s output' }
        elseif ($gate.Process.ExitCode -ne 1 -or -not $text.Contains("  The Watcher part's PowerShell ended, and a process its cases started still held its output open 2 s later.`n") -or -not $text.Contains("ran Watcher`n")) { "the run whose share's output was held ended $($gate.Process.ExitCode): $text" }
    }

    'a gate stopped while its shares run writes what each part''s shares wrote, names each one that didn''t end or start, and stops them' = {
        $path = New-BuildRepository -Name 'interrupted'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        # The documents' check fails once Modules' stand-in, its one share, has written its line, while it still runs. The
        # gate runs one share at once, so the other parts' shares are still waiting.
        $started = Join-Path $path '.sandbox' 'modules-started'
        $undivided = [regex]::Replace([regex]::Replace($build, '(?ms)^\$partShares = @\{.*?^\}$', '$partShares = @{}'), '(?m)^\$partsAtOnce = \d+$', '$partsAtOnce = 1')
        $broken = [regex]::Replace($undivided, '(?m)^(\s+)(\$documentCheck = Test-DocumentLink)', "`$1`$deadline = [datetime]::UtcNow.AddMinutes(1)`n`$1while (-not (Test-Path -LiteralPath '$($started -replace "'", "''")') -and [datetime]::UtcNow -lt `$deadline) { Start-Sleep -Milliseconds 50 }`n`$1throw 'the documents'' check broke'`n`$1`$2")
        $standIn = @'
Write-Host 'ran Modules'
[System.IO.File]::WriteAllText((Join-Path $PSScriptRoot '..' '.sandbox' 'modules-started'), "$PID")
Start-Sleep -Seconds 60
'@
        $null = New-BuildCommit -Path $path -File @{ 'build.ps1' = $broken; 'tests/Modules.Tests.ps1' = $standIn }
        # The share is read as the gate ends, before its own minute could end it. The deadlines only end a run that
        # stalled.
        $gate = Start-Build -Path $path
        $ended = $gate.Process.WaitForExit(50000)
        $holder = if (Test-Path -LiteralPath $started) { Get-Process -Id ([int][System.IO.File]::ReadAllText($started)) -ErrorAction Ignore } else { $null }
        $stopped = $ended -and (-not $holder -or $holder.WaitForExit(10000))
        if (-not $gate.Process.HasExited) { $gate.Process.Kill($true) }
        if ($holder -and -not $holder.HasExited) { $holder.Kill($true) }
        $text = Read-BuildText -Build $gate
        $left = @(Get-ChildItem -LiteralPath (Join-Path $path '.sandbox' 'tmp') -Filter 'gate-*' -ErrorAction Ignore)

        if ($broken -ceq $undivided) { 'the gate has no documents'' check, so the case breaks none' }
        if (-not (Test-Path -LiteralPath $started)) { "Modules' stand-in didn't start: $text" }
        if (-not $ended -or $gate.Process.ExitCode -eq 0 -or -not $text.Contains("the documents' check broke")) { "the gate whose documents' check broke ended $(if ($ended) { $gate.Process.ExitCode } else { 'not at all' }): $text" }
        if (-not $text.Contains("The cases of the Dev-Workflows module's functions:`nran Modules`nThe Modules part's PowerShell was stopped before it ended.`n")) { "the share that didn't end wasn't written and named: $text" }
        if (-not $stopped) { "the share that didn't end was still running once the gate ended: $text" }
        foreach ($part in @($parts | Select-Object -Skip 1)) { if (-not $text.Contains("The $part part's PowerShell didn't start.`n")) { "the $part part's share, still waiting, wasn't named: $text" } }
        if ($left.Count -gt 0) { "the gate left $($left.Name -join ', ')" }
    }

    'a share that can''t start fails the gate, naming each share that didn''t start, and the gate removes its folder' = {
        $path = New-BuildRepository -Name 'unstarted'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        # The gate's PowerShell for its shares is one that doesn't exist, and each part is one share.
        $undivided = [regex]::Replace($build, '(?ms)^\$partShares = @\{.*?^\}$', '$partShares = @{}')
        $missing = [regex]::Replace($undivided, '(?m)^\$pwsh = .*$', "`$pwsh = '$((Join-Path $path 'no-such-pwsh') -replace "'", "''")'")
        $null = New-BuildCommit -Path $path -File @{ 'build.ps1' = $missing }
        $run = Invoke-Build -Path $path
        $left = @(Get-ChildItem -LiteralPath (Join-Path $path '.sandbox' 'tmp') -Filter 'gate-*' -ErrorAction Ignore)

        if ($missing -ceq $undivided) { 'the gate names no PowerShell for its shares, so the case breaks none' }
        if ($run.Code -eq 0 -or $run.Ran.Count -ne 0) { "the gate whose shares can't start ran $($run.Ran -join ', ') and ended $($run.Code): $($run.Text)" }
        foreach ($part in $parts) { if (-not $run.Text.Contains("The $part part's PowerShell didn't start.")) { "the $part part's share wasn't named as not started: $($run.Text)" } }
        if ($run.Text.Contains("couldn't remove") -or $left.Count -gt 0) { "the gate left its folder: $($run.Text)" }
    }

    'each part''s time runs to its shares'' end while the documents'' check still runs' = {
        $path = New-BuildRepository -Name 'timed'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        # The documents' check goes on five seconds past the Taker's end: its stand-in writes its process's ID as it ends,
        # and the check waits for that process to be gone, by which time its exit time is taken.
        $ended = Join-Path $path '.sandbox' 'taker-ended'
        $quoted = $ended -replace "'", "''"
        $slowed = [regex]::Replace($build, '(?m)^(\s+)(\$documentCheck = Test-DocumentLink)', "`$1`$deadline = [datetime]::UtcNow.AddMinutes(1)`n`$1while (-not (Test-Path -LiteralPath '$quoted') -and [datetime]::UtcNow -lt `$deadline) { Start-Sleep -Milliseconds 50 }`n`$1`$taker = [int][System.IO.File]::ReadAllText('$quoted')`n`$1while ((Get-Process -Id `$taker -ErrorAction Ignore) -and [datetime]::UtcNow -lt `$deadline) { Start-Sleep -Milliseconds 50 }`n`$1Start-Sleep -Seconds 5`n`$1`$2")
        $standIn = "Write-Host 'ran Taker'`n`$null = New-Item -ItemType Directory -Force -Path (Join-Path `$PSScriptRoot '..' '.sandbox')`n`$signal = Join-Path `$PSScriptRoot '..' '.sandbox' 'taker-ended'`n[System.IO.File]::WriteAllText(`"`$signal.tmp`", `"`$PID`")`n[System.IO.File]::Move(`"`$signal.tmp`", `$signal)`n"
        $null = New-BuildCommit -Path $path -File @{ 'build.ps1' = $slowed; 'tests/Taker.Tests.ps1' = $standIn }
        $run = Invoke-Build -Path $path -Arguments '-Part Documents,Taker'
        $times = @{}
        foreach ($match in [regex]::Matches($run.Text, '(\w+) (\d+\.\d) s')) { $times[$match.Groups[1].Value] = [double]::Parse($match.Groups[2].Value, [cultureinfo]::InvariantCulture) }

        if ($slowed -ceq $build) { 'the gate has no documents'' check, so the case slows none' }
        if ($run.Code -ne 0 -or -not $times.ContainsKey('Documents') -or -not $times.ContainsKey('Taker')) { "the run ended $($run.Code): $($run.Text)" }
        elseif ($times['Taker'] + 4 -ge $times['Documents']) { "the Taker's time read $($times['Taker']) s, where it ended five seconds before the documents' check, which took $($times['Documents']) s" }
    }
}

# The cases named run, or else every case, apart from those left out. A pattern that names no case is a problem, so a
# share the gate runs on its own can't quietly run nothing.
$unmatched = @(@($Case) + @($Except) | Where-Object { $pattern = $_; -not @($cases.Keys | Where-Object { $_ -like $pattern }) })

foreach ($name in @($cases.Keys)) {
    $isNamed = $Case.Count -eq 0 -or @($Case | Where-Object { $name -like $_ }).Count -gt 0

    if (-not $isNamed -or @($Except | Where-Object { $name -like $_ }).Count -gt 0) {
        $cases.Remove($name)
    }
}

try {
    if ($List) {
        return @($cases.Keys)
    }

    foreach ($pattern in $unmatched) {
        Write-Host "  FAIL no case's name matches $pattern"
        "No case's name matches $pattern"
    }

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
