#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs the cases of the gate itself: how it runs its parts, and the parts a change reaches.

.DESCRIPTION
Each case runs build.ps1 for real, in a runspace of its own, or in a PowerShell of its own where the case stops the
gate or its process, in a repository made for it: this checkout's build.ps1 and module, a changelog and a document,
and for each part's cases a stand-in that says it ran. It names what it found wrong. The script writes each case's
result and returns one line for each problem, so the gate can fail on them.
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

# The roadmap the documentation standard asks of a repository: its Progress names the version on dev, its tables and
# its other sections each a known empty one.
function New-BuildRoadmap {
    param([Parameter(Mandatory)] [string] $Version)

    $tables = ('In progress', 'Next', 'Blocked' | ForEach-Object { "### $_`n`n*None.*`n" }) -join "`n"
    $names = 'Needs a decision', 'On dev', 'Outstanding work', 'Work details', 'Proposed', 'Deferred'
    $sections = ($names | ForEach-Object { "## $_`n`n*None.*`n" }) -join "`n"
    "# Roadmap`n`n## Progress`n`n**Latest release** No release yet · **[On dev](#on-dev)** ``$Version```n`n" +
    "**Current focus** Nothing is open.`n`n" + $tables + "`n" + $sections
}

# A repository holding this checkout's build.ps1, module and .config, its check map holding the gate's check alone, since
# the repository holds no other check's files, VERSION, a changelog naming it, a document and the documents build.ps1
# pins, and for each part's cases a stand-in that says it ran, in one commit.
function New-BuildRepository {
    param([Parameter(Mandatory)] [string] $Name)

    $path = Join-Path $scratch $Name
    $null = New-Item -ItemType Directory -Path $path
    Copy-Item -LiteralPath (Join-Path $root 'build.ps1'), (Join-Path $root 'VERSION') -Destination $path
    Copy-Item -LiteralPath (Join-Path $root 'modules'), (Join-Path $root '.config') -Destination $path -Recurse
    $map = Join-Path $path '.config' 'checks.json'
    $checks = Get-Content -LiteralPath $map -Raw | ConvertFrom-Json -AsHashtable
    $checks.checks = @($checks.checks | Where-Object { $_.name -ceq 'Gate' })
    [System.IO.File]::WriteAllText($map, ($checks | ConvertTo-Json -Depth 10) + "`n")
    $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
    $null = Invoke-TestGit -Path $path -Arguments 'init', '--quiet', '--initial-branch=dev'
    $files = @{ '.gitignore' = ".sandbox/`n"; 'CHANGELOG.md' = New-BuildChangelog -Version $version; 'docs/guide.md' = "# Guide`n" }

    # The records the documentation standard asks of a repository, in their templates' form.
    $files['README.md'] = "# Sample`n`nSample is a project.`n`n## First use`n`nInstall it.`n`n## Example`n`nRun it.`n`n## Project`n`n" +
    "[Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) · [Decisions](docs/decisions.md) · [Requests](docs/requests.md)`n"
    $files['docs/decisions.md'] = "# Decisions`n`n[Roadmap](roadmap.md)`n"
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

# Runs PowerShell in a runspace of its own in this process, at this location, and returns what it wrote to the console's
# output and error writers, to Out-Host and to each of its streams, as one text in the order written, as a PowerShell of
# its own writes them to its output, and its exit code: what -ExitCode gives once -Body ends, or 1 where -Body throws,
# its message written whole, where PowerShell's view of an error would wrap it. The process's environment, current
# directory, console encodings and console writers are restored once it ends.
function Invoke-CaseRunspace {
    param([Parameter(Mandatory)] [string] $Body, [string] $ExitCode = 'if ($LASTEXITCODE) { $LASTEXITCODE } else { 0 }')

    $console = [Console]::Out
    $consoleError = [Console]::Error
    $outputEncoding = [Console]::OutputEncoding
    $inputEncoding = [Console]::InputEncoding
    $directory = [Environment]::CurrentDirectory
    $writer = [System.IO.StringWriter]::new()
    $environment = [Environment]::GetEnvironmentVariables()
    $state = [initialsessionstate]::CreateDefault2()
    # A runspace has no host to show what Out-Host is given, so Out-Host writes it to the console, formatted as it comes.
    $state.Commands.Add([System.Management.Automation.Runspaces.SessionStateFunctionEntry]::new('Out-Host', @'
[CmdletBinding()]
param([switch] $Paging, [Parameter(ValueFromPipeline)] [psobject] $InputObject)
begin { $pipeline = { Out-String -Stream | ForEach-Object { [Console]::Out.WriteLine($_) } }.GetSteppablePipeline(); $pipeline.Begin($PSCmdlet) }
process { $pipeline.Process($InputObject) }
end { $pipeline.End() }
'@))
    $runspace = [runspacefactory]::CreateRunspace($state)
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace

    try {
        $synchronized = [System.IO.TextWriter]::Synchronized($writer)
        [Console]::SetOut($synchronized)
        [Console]::SetError($synchronized)
        $location = (Get-Location).ProviderPath
        [Environment]::CurrentDirectory = $location
        $runspace.Open()
        $null = $shell.AddScript("Set-Location -LiteralPath '$($location -replace "'", "''")'; try { & { $Body } *>&1 | ForEach-Object { [Console]::Out.WriteLine(`"`$_`") }; $ExitCode } catch { [Console]::Out.WriteLine(`$_.Exception.Message); 1 }")
        $result = @($shell.Invoke())

        foreach ($record in $shell.Streams.Error) {
            [Console]::Out.WriteLine("$record")
        }
    }
    finally {
        if (-not [Console]::OutputEncoding.Equals($outputEncoding)) { [Console]::OutputEncoding = $outputEncoding }
        if (-not [Console]::InputEncoding.Equals($inputEncoding)) { [Console]::InputEncoding = $inputEncoding }
        [Console]::SetOut($console)
        [Console]::SetError($consoleError)
        [Environment]::CurrentDirectory = $directory
        $shell.Dispose()
        $runspace.Dispose()

        foreach ($name in @([Environment]::GetEnvironmentVariables().Keys)) {
            if (-not $environment.Contains($name)) { [Environment]::SetEnvironmentVariable($name, [NullString]::Value) }
        }

        foreach ($name in $environment.Keys) {
            if ([Environment]::GetEnvironmentVariable($name) -cne $environment[$name]) { [Environment]::SetEnvironmentVariable($name, ($environment[$name] ?? [NullString]::Value)) }
        }
    }

    [pscustomobject]@{ Output = @($writer.ToString().TrimEnd() -split '\r?\n'); Code = $(if ($result.Count -eq 1) { [int] $result[0] } else { 1 }) }
}

# Runs a repository's build.ps1, or a copy of it at -Script, with the arguments given, in a runspace of its own, and
# returns its output, its exit code and the parts whose stand-ins ran.
function Invoke-Build {
    param([Parameter(Mandatory)] [string] $Path, [string] $Arguments = '', [string] $Script = (Join-Path $Path 'build.ps1'))

    # The gate runs outside GitHub Actions, so a case's output carries none of its workflow commands into CI's log.
    $run = Invoke-CaseRunspace -Body "`$env:GITHUB_ACTIONS = `$null; & '$($Script -replace "'", "''")' $Arguments"
    [pscustomobject]@{ Text = $run.Output -join "`n"; Code = $run.Code; Ran = @($parts | Where-Object { $run.Output -ccontains "ran $_" }) }
}

# Runs the parts' select command of a repository with the changed paths given, and returns the JSON it printed, read as
# a hashtable.
function Select-BuildPart {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Changed)

    (@(& (Join-Path $Path '.config' 'select-parts.ps1') -Path $Changed) -join "`n") | ConvertFrom-Json -AsHashtable
}

# Runs the groups' select command of a repository with the changed paths given, and returns the JSON it printed, read
# as a hashtable.
function Select-BuildGroup {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Changed)

    (@(& (Join-Path $Path '.config' 'select-groups.ps1') -Path $Changed) -join "`n") | ConvertFrom-Json -AsHashtable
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

# Runs Invoke-AffectedSet on a repository's change since the commit it holds, in a runspace of its own with the
# repository's module, as a heavy run nested in the gate's so it never waits on the gate's load, and returns its
# output, its exit code and the parts whose stand-ins ran.
function Invoke-BuildSet {
    param([Parameter(Mandatory)] [string] $Path)

    $quoted = $Path -replace "'", "''"
    $run = Invoke-CaseRunspace -Body "`$env:DEV_WORKFLOWS_HEAVY_RUN = '1'; Import-Module '$quoted/modules/Dev-Workflows.psd1'; Invoke-AffectedSet -Path '$quoted' -Base HEAD | Out-String -Stream" -ExitCode '0'
    [pscustomobject]@{ Text = $run.Output -join "`n"; Code = $run.Code; Ran = @($parts | Where-Object { $run.Output -ccontains "ran $_" }) }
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
    # The gate runs outside GitHub Actions, as Invoke-Build's does.
    $null = $info.Environment.Remove('GITHUB_ACTIONS')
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
    'the parts'' select command selects the documents'' check for every path, each part a path''s patterns name, and every part for a path no part names, then the groups the path reaches' = {
        $path = New-BuildRepository -Name 'select'
        $cases = [ordered]@{
            'docs/guide.md'           = 'Documents'
            'docs/examples/roadmap.md' = 'Documents,Modules'
            '.github/workflows/ci.yml' = 'Documents,Actions'
            '.github/workflows/release.yml' = 'Documents,Modules,Actions'
            'tests/Watcher.Tests.ps1' = 'Documents,Watcher'
            'tests/Modules.Tests.ps1' = 'Documents,Modules,Build'
            'instructions/project.md' = 'Documents,Commands'
            'engine/src/Program.cs'   = 'Documents'
            'engine/build.ps1'        = 'Documents,Modules'
            'docs/tool.ps1'           = 'Documents,Modules,Actions,Commands,Watcher,Taker,Build'
            'modules/Machine.psm1'    = 'Documents,Modules,Actions,Commands,Watcher,Taker,Build'
        }

        foreach ($changed in $cases.Keys) {
            $answer = Select-BuildPart -Path $path -Changed $changed
            $groups = Select-BuildGroup -Path $path -Changed $changed
            $reached = (@($cases[$changed] -split ',') + @($groups.selection)) -join ','
            if (($answer.selection -join ',') -cne $reached -or $answer.whole -or $answer.count -ne $answer.selection.Count) { "$changed selected $($answer.selection -join ', '), whole $($answer.whole), count $($answer.count), where it reaches $reached" }
            foreach ($group in $groups.inputs.Keys) { if ($answer.inputs[$group] -cne $groups.inputs[$group]) { "$changed gave the group $group the digest $($answer.inputs[$group]), where the groups' command gives $($groups.inputs[$group])" } }
        }

        if (@((Select-BuildGroup -Path $path -Changed 'modules/Machine.psm1').selection).Count -eq 0) { 'a change to a module reached no group, so the case shows no group after the parts' }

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

        if (@((Select-BuildPart -Path $path -Changed @()).inputs.Keys).Count -ne $parts.Count + 1 + @((Select-BuildGroup -Path $path -Changed @()).inputs.Keys).Count) { 'the command gave no digest for some part or group' }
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

    'the affected set runs the full tier''s groups a change reaches beside the parts in one run of the gate, and skips a group whose inputs match its recorded pass' = {
        $path = New-BuildRepository -Name 'affected-groups'
        $integration = Join-Path $path 'modules' 'Integration.psm1'
        [System.IO.File]::WriteAllText($integration, [System.IO.File]::ReadAllText($integration) + "# Changed.`n")
        $first = Invoke-BuildSet -Path $path
        # A file the comparison pass's group alone reads, which changes none of the other groups' inputs.
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $path 'actions' 'comparison-pass')
        [System.IO.File]::WriteAllText((Join-Path $path 'actions' 'comparison-pass' 'Changed.ps1'), "'the comparison pass'`n")
        $second = Invoke-BuildSet -Path $path

        if ($first.Code -ne 0 -or -not $first.Text.Contains('Gate runs for Documents, Modules, Actions, Commands, Watcher, Taker, Build, Leftover, Landing, ReleasePipeline, Comparison, Sync, ReleaseCommand.') -or @($first.Text -split "`n" | Where-Object { $_ -ceq 'The gate passed.' }).Count -ne 1) { "the run after a change to the integration module ended $($first.Code): $($first.Text)" }
        if ($second.Code -ne 0 -or -not $second.Text.Contains('Gate skips Landing, Leftover, ReleaseCommand, ReleasePipeline, Sync: their inputs match the passes recorded on ') -or -not $second.Text.Contains('Gate runs for Documents, Modules, Actions, Commands, Watcher, Taker, Build, Comparison.')) { "the run after a change to the comparison pass ended $($second.Code): $($second.Text)" }
    }

    'the affected set runs the gate whole, every part and every group, where a change reaches the gate''s own entry of the check map' = {
        $path = New-BuildRepository -Name 'affected-whole'
        # The stand-ins of the parts that hold groups name each share's patterns, so the run shows which groups ran.
        $standIn = { param([string] $Part) "param([string[]] `$Case = @(), [string[]] `$Except = @())`nWrite-Host 'ran $Part'`nforeach (`$pattern in `$Case) { Write-Host ""share `$pattern"" }`n" }
        $null = New-BuildCommit -Path $path -File @{ 'tests/Modules.Tests.ps1' = (& $standIn 'Modules'); 'tests/Actions.Tests.ps1' = (& $standIn 'Actions'); 'tests/Commands.Tests.ps1' = (& $standIn 'Commands') }
        $map = Join-Path $path '.config' 'checks.json'
        [System.IO.File]::WriteAllText($map, [System.IO.File]::ReadAllText($map).Replace('"script": "build.ps1"', '"configuration": ["git --version"], "script": "build.ps1"'))
        $upgrade = Join-Path $path 'modules' 'Upgrade.psm1'
        [System.IO.File]::WriteAllText($upgrade, [System.IO.File]::ReadAllText($upgrade) + "# Changed.`n")
        $run = Invoke-BuildSet -Path $path
        $tier = Read-ScriptTable -Path (Join-Path $path 'build.ps1') -Name 'fullTier'
        $missing = @($tier.Keys | Where-Object { $group = $_; @($tier[$group].Shares | Where-Object { -not $run.Text.Contains("share $($_[0])`n") -and -not $run.Text.EndsWith("share $($_[0])") }).Count -gt 0 })

        if ($run.Code -ne 0 -or -not $run.Text.Contains("Gate runs.`n") -or ($run.Ran -join ',') -cne ($parts -join ',') -or -not $run.Text.Contains('Checked ')) { "the run of the changed map ran $($run.Ran -join ', ') and ended $($run.Code): $($run.Text)" }
        if ($missing.Count -gt 0) { "the run of the changed map ran none of the shares of $($missing -join ', '): $($run.Text)" }
    }

    'the documents'' check holds VERSION to the version rules, so an alpha and a beta pass and a tip build''s version fails' = {
        $path = New-BuildRepository -Name 'version-rule'
        $manifestPath = Join-Path $path 'modules' 'Dev-Workflows.psd1'
        $current = [version](Import-PowerShellDataFile -LiteralPath $manifestPath).ModuleVersion
        # A release the repository never declared, so each version below changes what the repository holds.
        $release = "$($current.Major + 1).0.0"
        $manifest = [System.IO.File]::ReadAllText($manifestPath) -replace "ModuleVersion = '[^']*'", "ModuleVersion = '$release'"

        foreach ($version in "$release-alpha.1", "$release-beta.1", "$release-0.tip.20261205.17") {
            $null = New-BuildCommit -Path $path -File @{ 'VERSION' = "$version`n"; 'CHANGELOG.md' = New-BuildChangelog -Version $version; 'docs/roadmap.md' = New-BuildRoadmap -Version $version; 'modules/Dev-Workflows.psd1' = $manifest }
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

    'each share of the parts'' cases runs on a console of its own, so a code page one share''s cases set never reaches another share' = {
        # A console's code page is a Windows console's alone.
        if (-not $IsWindows) { return }

        $path = New-BuildRepository -Name 'own-console'
        # Watcher's share sets its console's code page to UTF-8 and holds until Taker's, beside it, has set its own to
        # Latin-1, then reads its console's again, as a native command it starts would read it.
        $standIn = @'
param([string] $Part, [ValidateSet('Reader', 'Changer', '')] [string] $Role = '')
Add-Type -Namespace OwnConsole -Name Kernel -MemberDefinition '[DllImport("kernel32.dll", SetLastError = true)] public static extern bool SetConsoleOutputCP(uint codePage); [DllImport("kernel32.dll")] public static extern uint GetConsoleOutputCP();'
$signals = Join-Path $PSScriptRoot '..' '.sandbox' 'signals'
$null = New-Item -ItemType Directory -Force -Path $signals
$switched = Join-Path $signals 'switched'
$changed = Join-Path $signals 'changed'
$deadline = [datetime]::UtcNow.AddMinutes(1)
Write-Host "ran $Part"

if ($Role -ceq 'Reader') {
    if (-not [OwnConsole.Kernel]::SetConsoleOutputCP(65001)) { "$Part couldn't set its console's code page: error $([System.Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    [System.IO.File]::WriteAllText($switched, '')
    while (-not (Test-Path -LiteralPath $changed) -and [datetime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
    if (-not (Test-Path -LiteralPath $changed)) { "$Part held a minute, and Taker didn't set its console's code page beside it" }
    $read = [OwnConsole.Kernel]::GetConsoleOutputCP()
    if ($read -ne 65001) { "$Part's console read code page $read once Taker had set its own" }
}

if ($Role -ceq 'Changer') {
    while (-not (Test-Path -LiteralPath $switched) -and [datetime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
    if (-not [OwnConsole.Kernel]::SetConsoleOutputCP(28591)) { "$Part couldn't set its console's code page: error $([System.Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    [System.IO.File]::WriteAllText($changed, '')
}
'@
        $files = @{ 'tests/standin.ps1' = $standIn }

        foreach ($part in $parts) {
            $role = switch ($part) { 'Watcher' { 'Reader' } 'Taker' { 'Changer' } default { '' } }
            $files["tests/$part.Tests.ps1"] = "param([string[]] `$Case, [string[]] `$Except)`n& (Join-Path `$PSScriptRoot 'standin.ps1') -Part $part -Role '$role'`n"
        }

        $null = New-BuildCommit -Path $path -File $files
        $run = Invoke-Build -Path $path -Arguments '-Part Watcher, Taker'
        if ($run.Code -ne 0 -or (@($run.Ran) -join ',') -cne 'Watcher,Taker') { "the gate of Watcher and Taker ended $($run.Code): $($run.Text)" }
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
            $all = (Invoke-CaseRunspace -Body "& '$((Join-Path $root 'tests' "$part.Tests.ps1") -replace "'", "''")' -List" -ExitCode '0').Output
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

    'the fast gate runs the groups -Group or -Selection names beside its parts, or alone where no part is named, -Selection whatever -Gate says, the full gate every group of its parts, and a full-tier pattern that names no case fails each, named once' = {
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
            '-Selection Slow'                 = 'a slow case'
            '-Selection Slow, Slow'           = 'a slow case'
            '-Selection Watcher, Slow'        = 'a fast case, a slow case'
            '-Gate Full -Selection Watcher'   = 'a fast case'
            '-Gate Full -Selection Slow'      = 'a slow case'
        }

        if ($grouped -ceq $build) { 'the gate names no full tier, so the case groups none' }

        foreach ($arguments in $expected.Keys) {
            $run = Invoke-Build -Path $path -Arguments $arguments
            if ($run.Code -ne 0 -or (& $ranCases $run) -cne $expected[$arguments] -or $run.Ran.Count -ne 0 -or $run.Text.Contains('Checked ')) { "the run with $arguments ran $(& $ranCases $run), the parts $($run.Ran -join ', '), and ended $($run.Code): $($run.Text)" }
        }

        $refusals = [ordered]@{
            '-Group Nope'                   = '-Group names Nope, which isn''t a group of the full tier: Slow.'
            '-Gate Full -Group Slow'        = '-Gate Full runs every group of the parts it runs, so it takes no -Group.'
            '-Selection Nope'               = '-Selection names Nope, which is neither a part of the gate nor a group of the full tier: Documents, Modules, Actions, Commands, Watcher, Taker, Build, Slow.'
            '-Gate full'                    = 'Cannot validate argument on parameter ''Gate''. The argument "full" does not belong to the set "Fast,Full"'
            '-Gate Full -Part watcher'      = 'Cannot validate argument on parameter ''Part''. The argument "watcher" does not belong to the set'
            '-Selection Slow -Gate full'    = 'Cannot validate argument on parameter ''Gate''.'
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
        $run = Invoke-Build -Path $path -Arguments '-Selection Slow'
        if ($run.Code -ne 1 -or -not $run.Text.Contains("  The Watcher part's cases for the Slow group's share of 'a slow *' stopped: the slow share broke")) { "the group's one share failed without its group's name: $($run.Text)" }
    }

    'the groups'' select command selects each group a path''s patterns name, none for a path only the patterns of no group name, and every group for a path no pattern names, and changes a group''s digest exactly where a path that reaches it changes' = {
        $path = New-BuildRepository -Name 'select-groups'
        $every = 'Upgrade,Leftover,Landing,ReleasePass,ReleasePipeline,Comparison,Sync,ReleaseCommand'
        $cases = [ordered]@{
            'modules/Upgrade.psm1'                 = 'Upgrade,Leftover,ReleasePass,ReleasePipeline,Comparison,Sync,ReleaseCommand'
            'modules/Integration.psm1'             = 'Leftover,Landing,ReleasePipeline,Comparison,Sync,ReleaseCommand'
            'actions/comparison-pass/action.yml'   = 'Comparison'
            'tests/Commands.Tests.ps1'             = 'Sync,ReleaseCommand'
            'docs/guide.md'                        = ''
            'tests/Watcher.Tests.ps1'              = ''
            'actions/tip-pack/Save-TipPackage.ps1' = ''
            'actions/schedule-plan/action.yml'     = ''
            'automation/taker/Take-Sdk.ps1'        = ''
            'engine/src/Program.cs'                = ''
            'engine/build.ps1'                     = ''
            'modules/Dev-Workflows.psd1'           = $every
            'templates/release.md'                 = $every
            'src/tool.ps1'                         = $every
        }

        foreach ($changed in $cases.Keys) {
            $answer = Select-BuildGroup -Path $path -Changed $changed
            if (($answer.selection -join ',') -cne $cases[$changed] -or $answer.whole -or $answer.count -ne $answer.selection.Count) { "$changed selected $($answer.selection -join ', '), whole $($answer.whole), count $($answer.count), where it reaches $($cases[$changed])" }
        }

        $both = Select-BuildGroup -Path $path -Changed 'tests/Commands.Tests.ps1', 'actions/comparison-pass/action.yml'
        if (($both.selection -join ',') -cne 'Comparison,Sync,ReleaseCommand') { "two paths selected $($both.selection -join ', '), out of build.ps1's order or with a group neither reaches" }

        $changes = [ordered]@{
            'modules/Integration.psm1' = $null
            'docs/guide.md'            = "# Guide`n`nMore.`n"
            'src/new.ps1'              = "'a new file git doesn''t track'`n"
            '.config/checks.json'      = $null
            '.sandbox/ignored.txt'     = "ignored`n"
        }

        foreach ($changed in $changes.Keys) {
            $before = Select-BuildGroup -Path $path -Changed $changed
            $file = Join-Path $path $changed
            $text = if ($null -ne $changes[$changed]) { $changes[$changed] } else { [System.IO.File]::ReadAllText($file) + "`n" }
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $file)
            [System.IO.File]::WriteAllText($file, $text)
            $after = Select-BuildGroup -Path $path -Changed $changed
            $moved = @($after.inputs.Keys | Where-Object { $after.inputs[$_] -cne $before.inputs[$_] })
            $reached = if ($changed -ceq '.config/checks.json' -or $changed.StartsWith('.sandbox/')) { @() } else { @($after.selection) }
            if (($moved -join ',') -cne ($reached -join ',')) { "changing $changed moved the digests of $($moved -join ', '), where it reaches $($reached -join ', ')" }
        }
    }

    'the groups'' select command names build.ps1''s groups in its order, and each group every file its cases, the scripts it names and what those import read of the repository' = {
        $tier = Read-ScriptTable -Path (Join-Path $root 'build.ps1') -Name 'fullTier'
        $selectText = [System.IO.File]::ReadAllText((Join-Path $root '.config' 'select-groups.ps1'))
        $reach = Read-ScriptTable -Path (Join-Path $root '.config' 'select-groups.ps1') -Name 'groupReach'
        $digests = (Select-BuildGroup -Path $root -Changed @()).inputs

        if ((@($tier.Keys) -join ',') -cne (@($reach.Keys) -join ',') -or (@($digests.Keys) -join ',') -cne (@($tier.Keys) -join ',')) { "build.ps1 names the groups $(@($tier.Keys) -join ', '), and the select command $(@($reach.Keys) -join ', ') with digests for $(@($digests.Keys) -join ', ')" }
        foreach ($group in @($tier.Keys | Where-Object { $parts -cnotcontains $tier[$_].Part })) { "the group $group is of $($tier[$group].Part), which isn't a part that runs cases" }
        # The one check's selection places each name as a part or a group, so no group is named as a part is.
        foreach ($group in @($tier.Keys | Where-Object { (@('Documents') + $parts) -icontains $_ })) { "the group $group is named as a part is, so the gate's selection would place it as both" }

        # The select command's own rule, which places a path in its groups.
        $definitions = @('(?ms)^\$groupReach = .*?^\}$', '(?ms)^\$noGroup = @\(.*?^\)$', '(?ms)^function Get-PathGroup \{.*?^\}$' | ForEach-Object { [regex]::Match($selectText, $_).Value })
        $groupsOf = [scriptblock]::Create("param([string] `$File)`n$($definitions -join "`n")`nGet-PathGroup -File `$File")
        $tracked = @(& git -C $root -c core.quotePath=false ls-files --cached --others --exclude-standard)

        # The tracked files a path names relative to a folder of the repository, a folder naming every file in it.
        $filesAt = {
            param([string] $Base, [string[]] $Segment)
            $full = [System.IO.Path]::GetFullPath((Join-Path $root $Base @Segment))
            $relative = [System.IO.Path]::GetRelativePath($root, $full).Replace('\', '/')
            if ($relative.StartsWith('..') -or $relative.StartsWith('.sandbox')) { return }
            @($tracked | Where-Object { $_ -clike $relative -or $_.StartsWith("$relative/") })
        }

        $segmentsOf = { param([string] $Text) @([regex]::Matches($Text, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value }) }

        # What a script reads beside itself: each path it joins to its folder, its folder's parent or the checkout's root
        # it names, and every module of a manifest it imports.
        $readBy = {
            param([string] $File)
            $folder = Split-Path -Parent $File
            $text = [System.IO.File]::ReadAllText((Join-Path $root $File))
            $rootIsParent = $text -match '(?m)^\$root = Split-Path -Parent \$PSScriptRoot$'
            $joins = [regex]::Matches($text, "(Import-Module[^\r\n]*?)?Join-Path (\`$PSScriptRoot|\(Split-Path -Parent \`$PSScriptRoot\)|\`$root)((?: +'[^']+')+)(?! +['`$(\[])")

            foreach ($join in $joins) {
                $base = switch ($join.Groups[2].Value) { '$PSScriptRoot' { $folder } '$root' { if ($rootIsParent) { Split-Path -Parent $folder } else { $null } } default { Split-Path -Parent $folder } }
                if ($null -eq $base) { continue }
                foreach ($named in & $filesAt $base (& $segmentsOf $join.Groups[3].Value)) {
                    $named
                    if ($named -clike '*.psd1' -and ($join.Groups[1].Success -or $File -cnotlike 'modules/*')) {
                        $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $root $named)
                        foreach ($module in @($manifest['RootModule']) + @($manifest['NestedModules']) | Where-Object { $_ }) { & $filesAt (Split-Path -Parent $named) $module }
                    }
                }
            }
        }

        # What a group's cases read of the repository: each path they, and the test file's functions they call, join to
        # the checkout's root or to the test file's own folder, and each action whose step they read. It reads names
        # written out, so it doesn't see a path built at run time, a path joined in a script block or a variable a test
        # file holds outside its cases and functions, or a path joined to Split-Path $PSScriptRoot -Parent.
        $caseReads = {
            param([string] $TestFile, [string[]] $Pattern)
            $lines = [System.IO.File]::ReadAllLines((Join-Path $root $TestFile))
            $functions = @{}
            for ($index = 0; $index -lt $lines.Count; $index++) {
                if ($lines[$index] -match '^function ([\w-]+)') {
                    $name = $Matches[1]; $start = $index
                    while ($lines[$index] -cne '}') { $index++ }
                    $functions[$name] = $lines[$start..$index] -join "`n"
                }
            }

            # Each case runs from its name's line to the next case's, or to the end of the table of cases.
            $starts = @(for ($index = 0; $index -lt $lines.Count; $index++) { if ($lines[$index] -match "^    '(.+)' = \{$") { $index } })
            $bodies = @(for ($at = 0; $at -lt $starts.Count; $at++) {
                    $name = ([regex]::Match($lines[$starts[$at]], "^    '(.+)' = \{$")).Groups[1].Value.Replace("''", "'")
                    $end = if ($at + 1 -lt $starts.Count) { $starts[$at + 1] - 1 } else { [array]::IndexOf($lines, '}', $starts[$at]) }
                    if (@($Pattern | Where-Object { $name -clike $_ }).Count -gt 0) { $lines[$starts[$at]..$end] -join "`n" }
                })

            $called = [System.Collections.Generic.HashSet[string]]::new()
            $pending = [System.Collections.Generic.Queue[string]]::new()
            foreach ($body in $bodies) { $pending.Enqueue($body) }
            $texts = [System.Collections.Generic.List[string]]::new()
            while ($pending.Count -gt 0) {
                $text = $pending.Dequeue()
                $texts.Add($text)
                foreach ($name in @($functions.Keys)) { if ($text -match "(?<![\w-])$([regex]::Escape($name))(?![\w-])" -and $called.Add($name)) { $pending.Enqueue($functions[$name]) } }
            }

            foreach ($text in $texts) {
                foreach ($join in [regex]::Matches($text, "Join-Path \`$root((?: +'[^']+')+)(?! +['`$(\[])")) { & $filesAt '.' (& $segmentsOf $join.Groups[1].Value) }
                foreach ($join in [regex]::Matches($text, "Join-Path \`$PSScriptRoot((?: +'[^']+')+)(?! +['`$(\[])")) { & $filesAt (Split-Path -Parent $TestFile) (& $segmentsOf $join.Groups[1].Value) }
                foreach ($step in [regex]::Matches($text, "-Action '([\w-]+)'")) { & $filesAt 'actions' $step.Groups[1].Value }
            }
        }

        $testFiles = @{ Modules = 'tests/Modules.Tests.ps1'; Actions = 'tests/Actions.Tests.ps1'; Commands = 'tests/Commands.Tests.ps1' }

        foreach ($group in $tier.Keys) {
            $reached = @($tracked | Where-Object { (& $groupsOf $_) -ccontains $group })
            $needs = [ordered]@{}
            foreach ($file in & $caseReads $testFiles[$tier[$group].Part] @($tier[$group].Shares | ForEach-Object { $_ })) { $needs[$file] = 'its cases' }
            foreach ($script in @($reached | Where-Object { $_ -match '\.ps(m)?1$' -and $_ -cnotlike 'tests/*' })) {
                foreach ($file in & $readBy $script) { if (-not $needs.Contains($file)) { $needs[$file] = $script } }
            }
            foreach ($file in @($needs.Keys | Where-Object { $reached -cnotcontains $_ })) { "the group $group reads $file through $($needs[$file]), which doesn't reach it" }
        }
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

    'a share that fails beside the .NET runtime''s bare stack overflow alone runs once more, its first run''s output kept and its second run deciding, and every other share runs once' = {
        $path = New-BuildRepository -Name 'runtime-crash'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        # Every part is one share, so each part's stand-in runs once in each of its share's runs, and the gate runs as
        # in GitHub Actions.
        $undivided = [regex]::Replace($build, '(?ms)^\$partShares = @\{.*?^\}$', '$partShares = @{}').Replace('$gateClock = [System.Diagnostics.Stopwatch]::StartNew()', "`$env:GITHUB_ACTIONS = 'true'`n`$gateClock = [System.Diagnostics.Stopwatch]::StartNew()")
        # Each stand-in counts its runs in a file. It prints its crash and exits with 134, the runtime's code, on as
        # many runs as it's given, and gives its problems on its first run alone.
        $standIn = {
            param([string] $Part, [int] $Crashes = 0, [string] $Crash = 'Stack overflow.', [string[]] $Problems = @(), [string] $Line = '', [switch] $Empties)
            $quoted = { param([string] $Text) "'" + ($Text -replace "'", "''") + "'" }
            $lines = @(
                "Write-Host 'ran $Part'"
                if ($Line) { "Write-Host $(& $quoted $Line)" }
                "`$runs = Join-Path `$PSScriptRoot '..' '.sandbox' 'runs-$Part'"
                "`$null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent `$runs)"
                "Add-Content -LiteralPath `$runs -Value 'run'"
                "`$run = @(Get-Content -LiteralPath `$runs).Count"
                # It leaves its result empty, as a crash while the result is written does.
                if ($Empties) {
                    "`$out = @(Get-ChildItem -LiteralPath (Join-Path `$PSScriptRoot '..' '.sandbox' 'tmp') -Recurse -Filter '$Part-*.out')"
                    "if (`$run -le $Crashes -and `$out.Count -eq 1) { [System.IO.File]::WriteAllText([System.IO.Path]::ChangeExtension(`$out[0].FullName, '.json'), ''); Set-Content -LiteralPath (Join-Path `$PSScriptRoot '..' '.sandbox' 'emptied-$Part') -Value 'emptied' }"
                }
                "if (`$run -le $Crashes) { [Console]::Error.WriteLine($(& $quoted $Crash)); [Environment]::Exit(134) }"
                foreach ($problem in $Problems) { "if (`$run -eq 1) { $(& $quoted $problem) }" }
            )
            ($lines -join "`n") + "`n"
        }
        $runsOf = {
            param([string] $Part)
            $file = Join-Path $path '.sandbox' "runs-$Part"
            if (Test-Path -LiteralPath $file) { @(Get-Content -LiteralPath $file).Count } else { 0 }
        }
        $notice = { param([string] $Part, [string] $Lines) "The $Part part's PowerShell ran once more, after the .NET runtime's bare stack overflow in its first run: $Lines`n" }
        # Modules passes beside the bare line. Actions overflows in managed code, which prints its frames. Commands'
        # problems each show a child's crash. Watcher's PowerShell crashes once, leaving its result empty, and Taker's
        # crashes twice. Build finds a problem of another kind beside one that shows the crash.
        $null = New-BuildCommit -Path $path -File @{
            'build.ps1'               = $undivided
            'tests/Modules.Tests.ps1' = & $standIn 'Modules' -Line 'Stack overflow.'
            'tests/Actions.Tests.ps1' = & $standIn 'Actions' -Crashes 2 -Crash "Stack overflow.`nRepeated 3 times:`n   at Probe.Recurse()"
            'tests/Commands.Tests.ps1' = & $standIn 'Commands' -Problems "case C: the release check read: Stack overflow.", "case D: the version command read: Stack overflow.`nException: The version command exited with 134."
            'tests/Watcher.Tests.ps1' = & $standIn 'Watcher' -Crashes 1 -Empties
            'tests/Taker.Tests.ps1'   = & $standIn 'Taker' -Crashes 2
            'tests/Build.Tests.ps1'   = & $standIn 'Build' -Problems 'case A: Stack overflow.', 'case B: a real failure'
        }
        $run = Invoke-Build -Path $path
        $listed = @($run.Text -split "`n" | Where-Object { $_.StartsWith('  ') })

        if ($undivided -ceq $build) { 'the gate divides no part into shares, so the case undivides none' }

        foreach ($expected in ([ordered]@{ Modules = 1; Actions = 1; Commands = 2; Watcher = 2; Taker = 2; Build = 1 }).GetEnumerator()) {
            if ((& $runsOf $expected.Key) -ne $expected.Value) { "the $($expected.Key) part's stand-in ran $(& $runsOf $expected.Key) times, where it runs $($expected.Value): $($run.Text)" }
        }

        if (-not (Test-Path -LiteralPath (Join-Path $path '.sandbox' 'emptied-Watcher'))) { "the Watcher part's stand-in didn't find its result to leave it empty: $($run.Text)" }
        if (-not $run.Text.Contains("ran Watcher`nStack overflow.`n$(& $notice 'Watcher' 'Stack overflow.')::warning title=The .NET runtime's bare stack overflow::$(& $notice 'Watcher' 'Stack overflow.')ran Watcher`n")) { "the Watcher part's two runs weren't written in turn, with the crash named and warned of between them: $($run.Text)" }
        if (-not $run.Text.Contains((& $notice 'Taker' 'Stack overflow.')) -or $listed -cnotcontains "  The Taker part's PowerShell ended with exit code 134 and gave no result.") { "the Taker part's second crash wasn't its result: $($run.Text)" }
        if (-not $run.Text.Contains((& $notice 'Commands' 'case C: the release check read: Stack overflow. | case D: the version command read: Stack overflow.')) -or @($listed | Where-Object { $_ -clike '  case [CD]:*' }).Count -gt 0) { "the Commands part's problems that each show a child's crash didn't run it once more: $($run.Text)" }
        if ($listed -cnotcontains "  The Actions part's PowerShell ended with exit code 134 and gave no result.") { "the overflow in managed code didn't fail the gate: $($run.Text)" }
        if ($listed -cnotcontains '  case A: Stack overflow.' -or $listed -cnotcontains '  case B: a real failure') { "the problem of another kind beside the crash wasn't listed with it: $($run.Text)" }

        foreach ($part in 'Modules', 'Actions', 'Build') {
            if ($run.Text.Contains("The $part part's PowerShell ran once more")) { "the $part part ran once more: $($run.Text)" }
        }

        if ($run.Code -ne 1 -or -not $run.Text.Contains('The gate failed: 4 problems.')) { "the gate ended $($run.Code), where Actions' overflow, Taker's second crash and Build's two problems fail it: $($run.Text)" }

        # A case that fails before the PowerShell crashes fails the share at once.
        $null = New-BuildCommit -Path $path -File @{ 'tests/Modules.Tests.ps1' = & $standIn 'Modules' -Line '  FAIL case E (2.0 s)' -Crashes 2 }
        $failed = Invoke-Build -Path $path -Arguments '-Part Modules'

        if ((& $runsOf 'Modules') -ne 2 -or $failed.Text.Contains("The Modules part's PowerShell ran once more") -or $failed.Code -ne 1 -or -not $failed.Text.Contains("  The Modules part's PowerShell ended with exit code 134 and gave no result.`n")) { "the share whose case failed before its PowerShell crashed ran $((& $runsOf 'Modules') - 1) times and ended $($failed.Code): $($failed.Text)" }
    }

    'a gate stopped while a share waits to run once more after the .NET runtime''s bare stack overflow writes its first run''s output and names it as waiting' = {
        $path = New-BuildRepository -Name 'crash-waiting'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        # The gate breaks as it queues the share's second run, so the share is still waiting as the gate ends.
        $broken = $build.Replace('$waiting.Enqueue($share)', '$waiting.Enqueue($share); throw ''the gate broke while a share waited''')
        $standIn = "Write-Host 'ran Watcher'`n[Console]::Error.WriteLine('Stack overflow.')`n[Environment]::Exit(134)`n"
        $null = New-BuildCommit -Path $path -File @{ 'build.ps1' = $broken; 'tests/Watcher.Tests.ps1' = $standIn }
        $run = Invoke-Build -Path $path

        if ($broken -ceq $build) { 'the gate queues no second run, so the case breaks none' }
        if ($run.Code -eq 0 -or -not $run.Text.Contains('the gate broke while a share waited')) { "the gate that broke ended $($run.Code): $($run.Text)" }
        if (-not $run.Text.Contains("The cases of the CI watcher:`nran Watcher`nStack overflow.`nThe Watcher part's PowerShell was waiting to run once more, after the .NET runtime's bare stack overflow in its first run: Stack overflow.`n")) { "the share waiting to run once more wasn't written and named: $($run.Text)" }
        if ($run.Text.Contains("The Watcher part's PowerShell was stopped before it ended.")) { "the share waiting to run once more was named as stopped: $($run.Text)" }
        if ($run.Text.Contains('::warning')) { "the gate outside GitHub Actions wrote a warning for it: $($run.Text)" }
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
# Its PowerShell crashes as the .NET runtime's bare stack overflow does, and a share whose output is held runs once.
[Console]::Error.WriteLine('Stack overflow.')
[Environment]::Exit(134)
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
        if (@($text -split "`n" | Where-Object { $_ -ceq 'ran Watcher' }).Count -ne 1) { "the share whose output was held ran once more after the runtime's crash: $text" }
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

    'a gate whose process ends without its cleanup, as when its window closes, leaves none of its shares running' = {
        # A share's console is its own on Windows alone, so elsewhere the gate's terminal reaches it.
        if (-not $IsWindows) { return }

        $path = New-BuildRepository -Name 'gate-ended'
        $build = [System.IO.File]::ReadAllText((Join-Path $path 'build.ps1'))
        $started = Join-Path $path '.sandbox' 'modules-started'
        # Modules' stand-in, its part's one share, names its PowerShell once it runs, and would outlive the case.
        $undivided = [regex]::Replace($build, '(?ms)^\$partShares = @\{.*?^\}$', '$partShares = @{}')
        $standIn = @'
$started = Join-Path $PSScriptRoot '..' '.sandbox' 'modules-started'
[System.IO.File]::WriteAllText("$started.new", "$PID")
[System.IO.File]::Move("$started.new", $started)
Start-Sleep -Seconds 120
'@
        $null = New-BuildCommit -Path $path -File @{ 'build.ps1' = $undivided; 'tests/Modules.Tests.ps1' = $standIn }
        $gate = Start-Build -Path $path
        $share = $null

        try {
            # The deadlines only end a run that stalled.
            $deadline = [datetime]::UtcNow.AddSeconds(50)
            while (-not (Test-Path -LiteralPath $started) -and -not $gate.Process.HasExited -and [datetime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
            if (Test-Path -LiteralPath $started) { $share = Get-Process -Id ([int][System.IO.File]::ReadAllText($started)) -ErrorAction Ignore }
            # The gate's process alone is stopped, so none of its cleanup runs.
            if (-not $gate.Process.HasExited) { $gate.Process.Kill() }
            $stopped = $gate.Process.WaitForExit(10000) -and (-not $share -or $share.WaitForExit(10000))
        }
        finally {
            if (-not $gate.Process.HasExited) { $gate.Process.Kill($true) }
            if ($share -and -not $share.HasExited) { $share.Kill($true) }
        }

        if ($undivided -ceq $build) { 'the gate names no share of a part''s cases, so the case divides none' }
        if (-not $share) { "Modules' stand-in didn't start: $(Read-BuildText -Build $gate)" }
        elseif (-not $stopped) { 'a share was still running once the gate''s process had ended' }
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
    foreach ($name in $gitEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name, ($gitEnvironment[$name] ?? [NullString]::Value)) }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}
