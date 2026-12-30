#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Runs the cases of the commands: the automation sync, install, candidate, release and rulesets commands.

.DESCRIPTION
Each case runs its subject for real against values or files made for it, and names what it found wrong. The script
writes each case's result and returns one line for each problem, so the gate can fail on them.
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
# Loads the type of Invoke-RestMethod's failure, which the stand-ins throw, before PowerShell's startup has loaded it.
Import-Module Microsoft.PowerShell.Utility
Import-Module (Join-Path $PSScriptRoot '..' 'modules' 'Dev-Workflows.psd1') -Force

$root = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path $root '.sandbox' 'tmp' "tests-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Force -Path $scratch
$pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
$installer = Join-Path $root 'commands' 'Install-Instructions.ps1'
# The Dev-Workflows home the install cases write their pin records in, so none writes the machine's.
$installHome = Join-Path $scratch 'install-home'
$release = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
# A project the install cases install in: a folder whose dev-workflows.json gives the name the project goes by.
function New-TestProject {
    param([Parameter(Mandatory)] [string[]] $Path)

    foreach ($folder in $Path) {
        $null = New-Item -ItemType Directory -Path $folder
        [System.IO.File]::WriteAllText((Join-Path $folder 'dev-workflows.json'), "{ `"name`": `"Sample`" }`n")
    }
}
# The files a project install writes in the project's .claude folder: the project rules, then each skill's files, then
# each agent definition.
$skillSource = Join-Path $root '.claude' 'skills'
$agentSource = Join-Path $root '.claude' 'agents'
$projectFiles = @('dev-workflows/rules.md') + @(Get-ChildItem -LiteralPath $skillSource -File -Recurse | Sort-Object -Property FullName |
        ForEach-Object { 'skills/' + [System.IO.Path]::GetRelativePath($skillSource, $_.FullName).Replace('\', '/') }) +
    @(Get-ChildItem -LiteralPath $agentSource -File -Recurse | Sort-Object -Property FullName |
        ForEach-Object { 'agents/' + [System.IO.Path]::GetRelativePath($agentSource, $_.FullName).Replace('\', '/') })
# The releases each pin record in a home gives for what it names, which has one where the install recorded it.
function Get-PinnedRelease {
    param([Parameter(Mandatory)] [string] $Folder, [string] $DevWorkflowsHome = $installHome)

    $pins = Join-Path $DevWorkflowsHome 'pins'

    foreach ($file in @(if (Test-Path -LiteralPath $pins) { Get-ChildItem -LiteralPath $pins -Filter '*.json' })) {
        $pin = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable
        if ((@($pin.Keys | Sort-Object) -join ',') -cne 'pinnedBy,releases') { "a pin record with $(@($pin.Keys) -join ', ')" }
        elseif ($pin['pinnedBy'] -ceq $Folder.Replace('\', '/')) { $pin['releases'] }
    }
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

# Points a clone's git at hooks, and an fsmonitor hook, that each write their name to ran-hooks.txt beside the clone, and
# returns that file.
function Enable-TestHook {
    param([Parameter(Mandatory)] [string] $Path)

    $folder = Split-Path -Parent $Path
    $hooks = Join-Path $folder 'hooks'
    $ran = Join-Path $folder 'ran-hooks.txt'
    $null = New-Item -ItemType Directory -Force -Path $hooks

    foreach ($hook in 'pre-push', 'reference-transaction', 'fsmonitor') {
        $file = Join-Path $hooks $hook
        [System.IO.File]::WriteAllText($file, "#!/bin/sh`necho $hook >> '$($ran.Replace('\', '/'))'`n")

        if (-not $IsWindows) {
            & chmod +x $file
        }
    }

    $null = Invoke-TestGit -Path $Path -Arguments 'config', 'core.hooksPath', $hooks
    # git runs the fsmonitor hook through a shell, which reads a backslash as an escape and a space as a break.
    $null = Invoke-TestGit -Path $Path -Arguments 'config', 'core.fsmonitor', "'$((Join-Path $hooks 'fsmonitor').Replace('\', '/'))'"
    $ran
}

# Takes the hooks Enable-TestHook gave a clone away, and returns the names of those that ran, and whether they run for
# the clone's own git, which an update of a ref and a read of the status show first.
function Disable-TestHook {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Ran)

    $names = @(if (Test-Path -LiteralPath $Ran) { Get-Content -LiteralPath $Ran })
    Remove-Item -LiteralPath $Ran -ErrorAction Ignore
    $null = Invoke-TestGit -Path $Path -Arguments 'update-ref', 'refs/hooks/check', 'HEAD'
    $null = Invoke-TestGit -Path $Path -Arguments 'status', '--porcelain'
    $ranOwn = @(if (Test-Path -LiteralPath $Ran) { Get-Content -LiteralPath $Ran })
    $works = $ranOwn -contains 'reference-transaction' -and $ranOwn -contains 'fsmonitor'
    $null = Invoke-TestGit -Path $Path -Arguments 'update-ref', '-d', 'refs/hooks/check'
    $null = Invoke-TestGit -Path $Path -Arguments 'config', '--unset', 'core.fsmonitor'
    $null = Invoke-TestGit -Path $Path -Arguments 'config', '--unset', 'core.hooksPath'
    Remove-Item -LiteralPath $Ran -ErrorAction Ignore
    [pscustomobject]@{ Ran = $names; Works = $works }
}

# The machine's Dev-Workflows home of the release command's cases, which holds each release's checkout as a folder
# named for its tag.
$testHome = Join-Path $scratch 'home'

# Makes the checkout of a Dev-Workflows release in the cases' home, where it isn't there yet: a repository whose tag
# names the release, holding this checkout's release workflow template and version with -Template, as a release from
# the template on holds them, and neither without, as a release from before it. Returns the tag's commit.
function New-TestReleaseCheckout {
    param([Parameter(Mandatory)] [string] $Version, [switch] $Template)

    $checkout = Join-Path $testHome "v$Version"

    if (-not (Test-Path -LiteralPath $checkout)) {
        $null = New-Item -ItemType Directory -Force -Path $checkout
        $null = Invoke-TestGit -Path $checkout -Arguments 'init', '--quiet'
        [System.IO.File]::WriteAllText((Join-Path $checkout 'VERSION'), "$Version`n")

        if ($Template) {
            $null = New-Item -ItemType Directory -Path (Join-Path $checkout 'templates')
            Copy-Item -LiteralPath (Join-Path $root 'templates' 'release.yml') -Destination (Join-Path $checkout 'templates')
        }

        $null = Invoke-TestGit -Path $checkout -Arguments 'add', '--all'
        $null = Invoke-TestGit -Path $checkout -Arguments 'commit', '--quiet', '-m', "chore: release $Version"
        $null = Invoke-TestGit -Path $checkout -Arguments 'tag', '-a', "v$Version", '-m', "Dev-Workflows $Version"
    }

    Invoke-TestGit -Path $checkout -Arguments 'rev-parse', "refs/tags/v$Version^{commit}"
}

# Makes a commit of one new file in a repository, and returns its id.
function New-TestCommit {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Name)

    [System.IO.File]::WriteAllText((Join-Path $Path "$Name.txt"), $Name)
    $null = Invoke-TestGit -Path $Path -Arguments 'add', '--', "$Name.txt"
    $null = Invoke-TestGit -Path $Path -Arguments 'commit', '--quiet', '-m', $Name
    Invoke-TestGit -Path $Path -Arguments 'rev-parse', 'HEAD'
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
    # The exit code to restore, which a process that has run no native command hasn't set.
    $savedCode = Get-Variable -Scope Global -Name LASTEXITCODE -ValueOnly -ErrorAction Ignore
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
            [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value))
        }

        if ($null -eq $savedCode) { Remove-Variable -Scope Global -Name LASTEXITCODE -ErrorAction Ignore } else { $global:LASTEXITCODE = $savedCode }
    }

    $calls = @(Get-Content -LiteralPath (Join-Path $directory 'calls.log') | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json })
    [pscustomobject]@{ Log = $log; Code = $code; Calls = $calls }
}
# The cases' git reads a configuration of their own, rather than the machine's.
$gitEnvironment = @{ GIT_CONFIG_GLOBAL = $env:GIT_CONFIG_GLOBAL; GIT_CONFIG_NOSYSTEM = $env:GIT_CONFIG_NOSYSTEM }
$env:GIT_CONFIG_GLOBAL = Join-Path $scratch 'gitconfig'
$env:GIT_CONFIG_NOSYSTEM = '1'
# Long paths let git write past Windows' 260 characters, which a case's objects reach in a worktree under .sandbox.
[System.IO.File]::WriteAllText($env:GIT_CONFIG_GLOBAL, "[user]`n`tname = Dev-Workflows`n`temail = cases@dev-workflows.invalid`n[commit]`n`tgpgsign = false`n[core]`n`tlongpaths = true`n")
$cases = [ordered]@{
    'the automation sync command keeps the rulesets and the automation repository in step with the projects'' files, moves the automation''s pin to a newer release that holds it, names each project an installation on selected repositories misses, goes on past each step GitHub refuses, and a run with nothing to change changes nothing' = {
        # GitHub as a PowerShell of its own reads it: gh and the sign-in endpoints answer from the state in the file
        # SYNC_STATE names, keep what each write changes there, and record each call there, so each run of the command
        # sees what the runs before it changed. The process reads the state once, as it starts, and writes it back once,
        # as the run ends. A call with a token other than the App's latest refuses.
        $fake = @'
Import-Module Microsoft.PowerShell.Utility
$env:GH_TOKEN = $null
$global:syncState = Get-Content -LiteralPath $env:SYNC_STATE -Raw | ConvertFrom-Json -AsHashtable
function Save-SyncState { [System.IO.File]::WriteAllText($env:SYNC_STATE, ($global:syncState | ConvertTo-Json -Depth 20)) }
function global:gh {
    $global:LASTEXITCODE = 0
    $state = $global:syncState
    $stdin = @($input) -join "`n"

    if ($args[0] -ceq 'secret') {
        $state.secrets[$args[2]] = $stdin
        $state.calls += "SECRET $($args[2]) in $($args[4])"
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
        '^GET repos/[^/]+/[^/]+/git/matching-refs/tags/v$' { $answer = @($state.tags.Keys | Sort-Object | ForEach-Object { @{ ref = "refs/tags/v$_" } }); break }
        '^GET repos/[^/]+/[^/]+/commits/v(.+)$' { if ($state.tags.Contains($Matches[1])) { $answer = @{ sha = $state.tags[$Matches[1]] } }; break }
        '^GET repos/[^/]+/[^/]+/compare/([0-9a-f]{40})\.\.\.([0-9a-f]{40})$' { $answer = @{ status = $(if ($Matches[1] -ceq $Matches[2]) { 'identical' } elseif ($state.ahead -ccontains "$($Matches[1])...$($Matches[2])") { 'ahead' } else { 'behind' }) }; break }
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

    if ($null -eq $answer) {
        $global:LASTEXITCODE = 1
        return "gh: the stand-in refused $method $path (HTTP $status)"
    }

    if ($answer -is [string]) { return $answer }
    ConvertTo-Json -InputObject $answer -Depth 20 -Compress
}
function global:Invoke-RestMethod {
    param([string] $Method = 'GET', [string] $Uri, [hashtable] $Headers, [hashtable] $Body)
    $state = $global:syncState
    $state.calls += "SIGN-IN $Method $Uri$(if ($Body -and $Body['grant_type']) { " $($Body['grant_type'])" })"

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
'@
        $directory = Join-Path $scratch 'sync'
        $null = New-Item -ItemType Directory -Force -Path $directory
        $statePath = Join-Path $directory 'state.json'
        $tokenPath = Join-Path $directory 'automation' 'Iv-sample.token'
        $keyPath = Join-Path $directory 'app.private-key.pem'
        $elsewhere = Join-Path $directory 'elsewhere'
        $null = New-Item -ItemType Directory -Path $elsewhere
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $pem = $rsa.ExportRSAPrivateKeyPem()
        $rsa.Dispose()
        [System.IO.File]::WriteAllText($keyPath, $pem)
        # A Dev-Workflows home holding release 9.9.9 alone, whose Gate definition also covers marker/* branches.
        $devWorkflowsHome = Join-Path $directory 'home'
        $pinnedRulesets = Join-Path $devWorkflowsHome 'v9.9.9' 'rulesets'
        $null = New-Item -ItemType Directory -Force -Path $pinnedRulesets
        Copy-Item -Path (Join-Path $root 'rulesets' '*.json') -Destination $pinnedRulesets
        $pinnedGate = Get-Content -LiteralPath (Join-Path $pinnedRulesets 'gate.json') -Raw | ConvertFrom-Json -AsHashtable
        $pinnedGate['conditions']['ref_name']['include'] = @($pinnedGate['conditions']['ref_name']['include']) + 'refs/heads/marker/*'
        [System.IO.File]::WriteAllText((Join-Path $pinnedRulesets 'gate.json'), ($pinnedGate | ConvertTo-Json -Depth 20))
        $repository = { param([long] $Id, [string] $Name, [string] $Owner = 'sample-org', [switch] $Archived, [string] $DefaultBranch = 'main') @{ id = $Id; full_name = "$Owner/$Name"; name = $Name; default_branch = $DefaultBranch; archived = [bool] $Archived; owner = @{ login = $Owner } } }
        $refused = @('GET orgs/third-org/repos', 'GET repos/sample-org/Broken.App')
        $state = @{
            installations = @(
                @{ id = 15; app_id = 77; account = @{ login = 'third-org'; type = 'Organization' }; repository_selection = 'selected'; suspended_at = $null }
                @{ id = 11; app_id = 77; account = @{ login = 'sample-org'; type = 'Organization' }; repository_selection = 'selected'; suspended_at = $null }
                @{ id = 12; app_id = 77; account = @{ login = 'other-org'; type = 'Organization' }; repository_selection = 'all'; suspended_at = $null }
            )
            installed     = @{ '11' = @(1, 2, 3) }
            repositories  = @{
                'sample-org' = @((& $repository 1 'Kept.App'), (& $repository 2 'Dropped.App'), (& $repository 3 'Unread.App'), (& $repository 4 'New.App'), (& $repository 5 'Bare.App'), (& $repository 13 'Broken.App'), (& $repository 6 'Ruled.App' -DefaultBranch 'trunk'), (& $repository 7 'Old.App' -Archived), (& $repository 9 'Pinned.App'), (& $repository 10 'Stale.App'))
                'other-org'  = @((& $repository 8 'Wide.App' -Owner 'other-org'))
            }
            branches      = @('sample-org/Kept.App', 'sample-org/Dropped.App', 'sample-org/Unread.App', 'sample-org/New.App', 'other-org/Wide.App')
            files         = @{
                'sample-org/Kept.App@dev'     = '{ "watcher": {} }'
                'sample-org/Unread.App@dev'   = '{ "watcher": { "period": "1d" } }'
                'sample-org/New.App@dev'      = '{ "watcher": {} }'
                'sample-org/Broken.App@main'  = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Ruled.App@trunk'  = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Ruled.App@main'   = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Pinned.App@main'  = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Stale.App@main'   = '{ "rulesets": { "gateCheck": "Gate", "promotionCheck": "Promotion" } }'
                'sample-org/Old.App@main'     = '{ "watcher": {} }'
                'other-org/Wide.App@dev'      = '{ "sdkTaker": {} }'
            }
            # The Dev-Workflows release each repository's .claude/dev-workflows.json records.
            releases      = @{ 'sample-org/Pinned.App@main' = '{ "release": "9.9.9", "files": {} }'; 'sample-org/Stale.App@main' = '{ "release": "0.0.1", "files": {} }' }
            # The calls GitHub refuses: listing the first installation's account, and reading a repository the rulesets
            # command holds. The run records each as a problem and goes on to the steps after it.
            refused       = $refused
            rulesets      = @{}
            nextRuleset   = 900
            workflows     = @{}
            # Dev-Workflows' releases, each with its commit, and each pair of commits whose second holds the first.
            tags          = @{}
            ahead         = @()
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
            # The token and the key are named relative to PowerShell's location, which the process's own directory isn't.
            $log = @(& $pwsh -NoProfile -NonInteractive -Command "$fake`n[Environment]::CurrentDirectory = '$elsewhere'`nSet-Location -LiteralPath '$directory'`ntry { & '$command' -Repository sample-org/automation -ClientId Iv-sample -TokenPath $(Join-Path 'automation' 'Iv-sample.token') -DevWorkflowsHome '$devWorkflowsHome' -ApiUri https://api.example -WebUri https://web.example $Switches } finally { Save-SyncState }`nexit `$LASTEXITCODE" 2>&1 | ForEach-Object { "$_" })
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
            $pinsAfterDescribed = @(Get-PinnedRelease -Folder 'the automation sync' -DevWorkflowsHome $devWorkflowsHome)
            # A release recorded before stays, since the run can't list every installation's repositories.
            Set-ReleasePin -PinnedBy 'the automation sync' -Release '5.5.5' -DevWorkflowsHome $devWorkflowsHome
            $applied = & $sync "-PrivateKeyPath 'app.private-key.pem'"
            $pinsAfterApplied = @(Get-PinnedRelease -Folder 'the automation sync' -DevWorkflowsHome $devWorkflowsHome)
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
            # A newer release that holds the pin moves it there, an alpha that holds it doesn't, and a fix given past the
            # newest release stays.
            $changeState = { param([scriptblock] $Change) $held = & $readState; & $Change $held; [System.IO.File]::WriteAllText($statePath, ($held | ConvertTo-Json -Depth 20)) }
            $release = 'fedcba9876543210fedcba9876543210fedcba98'
            $hotfix = '1111111111111111111111111111111111111111'
            $alpha = 'a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1'
            & $changeState { param($held) $held.tags = @{ '9.9.9' = 'c0ffee0000000000000000000000000000000000'; '9.9.10' = $release; '9.9.11-alpha.1' = $alpha; 'not-a-version' = $hotfix }; $held.ahead = @("$other...$release", "$other...$alpha") }
            $followed = & $sync '-Unattended'
            $afterFollowed = & $readState
            $hotfixed = & $sync "-Unattended -Commit $hotfix"
            $stayed = & $sync '-Unattended'
            $afterStayed = & $readState
            # GitHub refuses one template's write, and then the templates' listing, the releases and the variable, and each
            # run goes on to the steps after the refused one.
            $third = '0123456789abcdef0123456789abcdef01234567'
            $takeSdkWrite = 'PUT repos/sample-org/automation/contents/.github/workflows/take-sdk.yml'
            $variableRead = 'GET repos/sample-org/automation/actions/variables/APP_CLIENT_ID'
            $templatesListing = @($applied.Calls | Where-Object { $_ -match '^GET repos/[^/]+/[^/]+/contents/automation/workflows\?' } | Select-Object -First 1) -replace '\?.*$', ''
            & $changeState { param($held) $held.refused = @($held.refused) + $takeSdkWrite; $held.variables.Remove('APP_CLIENT_ID') }
            $halfWritten = & $sync "-Unattended -Commit $third"
            $afterHalfWritten = & $readState
            $tagsListing = @($stayed.Calls | Where-Object { $_ -match '^GET repos/[^/]+/[^/]+/git/matching-refs/tags/v$' } | Select-Object -First 1)
            & $changeState { param($held) $held.refused = @(@($held.refused) | Where-Object { $_ -cne $takeSdkWrite }) + $templatesListing + $variableRead + $tagsListing; $held.secrets.Remove('APP_PRIVATE_KEY') }
            $unlistedTemplates = & $sync '-Unattended'
            Remove-Item -LiteralPath $tokenPath -ErrorAction SilentlyContinue
            $signedOut = & $sync '-Unattended'
            $registerElsewhere = if ($IsWindows) { $null } else { & $sync '-Register' }
        }
        finally {
            $env:SYNC_STATE = $saved
        }

        $unread = "Failed: sample-org/Unread.App's dev-workflows.json gives watcher period, where it takes schedules and minutesBudget."
        $stale = "Failed: sample-org/Stale.App follows Dev-Workflows 0.0.1, whose checkout $(Join-Path $devWorkflowsHome 'v0.0.1') isn't on this machine, so its default branch and rulesets were left as they are. Install that release there, as the README's Dev-Workflows home section says."
        $unlisted = "Failed: The App's installation on third-org couldn't be kept in step: gh api GET orgs/third-org/repos?type=all&per_page=100&page=1 failed with exit code 1: gh: the stand-in refused GET orgs/third-org/repos?type=all&per_page=100&page=1 (HTTP 403)"
        $missing = "Failed: sample-org/New.App takes a job of the App, which its installation on sample-org doesn't reach. GitHub lets no script add a repository to an installation on selected repositories, so choose All repositories, or add sample-org/New.App, at https://web.example/organizations/sample-org/settings/installations/11."
        $broken = "Failed: sample-org/Broken.App's default branch and rulesets couldn't be held: gh api GET repos/sample-org/Broken.App failed with exit code 1: gh: the stand-in refused GET repos/sample-org/Broken.App (HTTP 403)"
        $failedLines = { param($Run) @($Run.Text -split "`n" | Where-Object { $_ -like 'Failed: *' }) -join ' | ' }
        $gateOf = { param($State, $Name) $made = @($State.rulesets[$Name]) | Where-Object { $_ -and $_.body.name -ceq 'Gate' } | Select-Object -First 1; if ($made) { @($made.body.conditions.ref_name.include | Sort-Object) -join ', ' } }

        # The described run signs in and keeps the sign-in, and changes nothing else.
        if ($described.Writes.Count -gt 0) { "the described run wrote: $($described.Writes -join ', ')" }
        if (-not $described.Text.Contains('Sign in to the App as the maintainer: open https://github.com/login/device and enter the code ABCD-1234.')) { "the described run didn't show the sign-in's code: $($described.Text)" }
        if (-not $described.Text.Contains("GitHub's sign-in at login/oauth/access_token answered 503 (Service Unavailable). The command asks again while the code lasts.")) { "the described run didn't wait past GitHub's unavailable sign-in, naming it: $($described.Text)" }
        foreach ($action in 'Write .github/workflows/take-sdk.yml', 'Write .github/workflows/watch-ci.yml', 'Create the variable APP_CLIENT_ID', 'Set the secret APP_PRIVATE_KEY', 'Switch it from trunk to main') {
            if (-not $described.Text.Contains($action)) { "the described run didn't describe '$action': $($described.Text)" }
        }
        if ((& $failedLines $described) -cne "$unlisted | $unread | $missing | $broken | $stale") { "the described run failed for more than the account it couldn't list, the file it couldn't read, the project the installation misses, the repository it couldn't read and the release missing from the home: $(& $failedLines $described)" }
        if ($IsWindows -and -not $described.Text.Contains('Register a daily run at 06:30')) { "the described run didn't describe registering the daily run: $($described.Text)" }
        if ($pinsAfterDescribed) { "the described run recorded the releases it reads: $($pinsAfterDescribed -join ', ')" }
        # The run's own release, each one a repository follows, its checkout there or not, and the one recorded before.
        $readReleases = @((Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim(), '9.9.9', '0.0.1', '5.5.5' | Sort-Object -Unique)
        if (($pinsAfterApplied -join ', ') -cne ($readReleases -join ', ')) { "the run recorded the releases it reads as $($pinsAfterApplied -join ', '), rather than $($readReleases -join ', ')" }
        if (-not $keptAfterDescribed -or -not $keyAfterDescribed -or $recordAfterDescribed) { "after the described run, the sign-in was kept: $keptAfterDescribed, the key was kept: $keyAfterDescribed, a record was written: $recordAfterDescribed" }

        # The applied run refreshes the kept sign-in, names the project the installation on selected repositories misses,
        # and sets the rest up. Each refused step is named, and the run goes on: sample-org's installation is read after
        # third-org's, and Ruled.App and Pinned.App are held after Broken.App.
        if ($applied.Code -ne 1 -or (& $failedLines $applied) -cne "$unlisted | $unread | $missing | $broken | $stale") { "the applied run didn't fail on the file it couldn't read, the project the installation misses, the refused steps and the release missing from the home alone, ending with $($applied.Code): $(& $failedLines $applied)" }
        if (@($applied.Calls | Where-Object { $_ -like 'SIGN-IN * https://web.example/login/device/code*' }).Count -gt 0) { 'the applied run signed in afresh where it kept a sign-in' }
        if (@($described.Calls + $applied.Calls + $again.Calls | Where-Object { $_ -match '^(PUT|DELETE) user/installations' }).Count -gt 0) { "a run changed an installation's repositories: $(@($described.Calls + $applied.Calls + $again.Calls | Where-Object { $_ -match '^(PUT|DELETE) user/installations' }) -join ', ')" }
        if (@($afterApplied.rulesets['sample-org/Ruled.App']).Count -ne 6) { "$(@($afterApplied.rulesets['sample-org/Ruled.App']).Count) rulesets were made for the repository whose file names its checks" }
        if ((@($afterApplied.rulesets.Keys | Sort-Object) -join ', ') -cne 'sample-org/Pinned.App, sample-org/Ruled.App') { "rulesets were made for $(@($afterApplied.rulesets.Keys) -join ', ')" }

        # A repository's rulesets follow the release its .claude/dev-workflows.json records, or this checkout's where it records none.
        if ((& $gateOf $afterApplied 'sample-org/Pinned.App') -cne 'refs/heads/dev, refs/heads/main, refs/heads/marker/*, refs/heads/release/*') { "the repository following 9.9.9 got a Gate ruleset covering $(& $gateOf $afterApplied 'sample-org/Pinned.App'), rather than 9.9.9's" }
        if ((& $gateOf $afterApplied 'sample-org/Ruled.App') -cne 'refs/heads/dev, refs/heads/main, refs/heads/release/*') { "the repository recording no release got a Gate ruleset covering $(& $gateOf $afterApplied 'sample-org/Ruled.App'), rather than this checkout's" }
        foreach ($line in "sample-org/Pinned.App follows Dev-Workflows 9.9.9, so it's held to that release's rulesets.", "sample-org/Ruled.App records no Dev-Workflows release, so it's held to this checkout's rulesets.") {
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
        if (@($applied.Calls | Where-Object { $_ -like '* user/installations/12/*' }).Count -gt 0) { "the installation on all repositories was read or changed: $(@($applied.Calls | Where-Object { $_ -like '* user/installations/12/*' }) -join ', ')" }
        if (@($applied.Calls | Where-Object { $_ -like 'GET repos/other-org/Wide.App/contents/dev-workflows.json*' }).Count -eq 0) { 'the files of the installation on all repositories weren''t read' }
        if (@($applied.Calls | Where-Object { $_ -match 'Old\.App' }).Count -gt 0) { 'the archived repository was read' }
        if (@($applied.Calls | Where-Object { ($_ -match '^\w+ user/installations') -xor ($_ -like '* as the App') }).Count -gt 0) { "a call took the wrong sign-in: $(@($applied.Calls | Where-Object { ($_ -match '^\w+ user/installations') -xor ($_ -like '* as the App') }) -join ', ')" }
        if ($null -eq $appliedRecord) { "the applied run wrote no record: $($applied.Text)" }
        elseif ($appliedRecord.passed -or @($appliedRecord.changes).Count -ne 17 -or @($appliedRecord.problems).Count -ne 5) { "the applied run's record read as $($appliedRecord | ConvertTo-Json -Compress)" }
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

        # A newer release that holds the pin moves it there; a version-less tag, an alpha and an older release don't
        # count, and a fix given past the newest release stays.
        foreach ($name in 'take-sdk.yml', 'watch-ci.yml') {
            if ((& $pinned $afterFollowed $name).Contains($alpha)) { "the run after alpha 9.9.11-alpha.1, which holds the pin, moved $name to it" }
            if ((& $pinned $afterFollowed $name) -cne [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' $name)).Replace('PINNED_DEV_WORKFLOWS_COMMIT', $release)) { "the run after release 9.9.10 didn't pin $name to it" }
            if ((& $pinned $afterStayed $name) -cne [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' $name)).Replace('PINNED_DEV_WORKFLOWS_COMMIT', $hotfix)) { "the run after a fix past the newest release didn't keep $name pinned to the fix" }
        }
        if (-not $followed.Text.Contains("Dev-Workflows v9.9.10 holds the commit the automation's workflows pin, $($other.Substring(0, 7)), so they move to v9.9.10, $($release.Substring(0, 7)).")) { "the run after release 9.9.10 didn't say it moved the pin: $($followed.Text)" }
        if (($hotfixed.Writes -join ',') -cne 'PUT repos/sample-org/automation/contents/.github/workflows/take-sdk.yml,PUT repos/sample-org/automation/contents/.github/workflows/watch-ci.yml') { "the run given a fix wrote: $($hotfixed.Writes -join ', ')" }
        if ($stayed.Writes.Count -gt 0) { "the run after a fix past the newest release wrote: $($stayed.Writes -join ', ')" }

        # A refused template's write is named, and the next template and the variable are still kept.
        $refusedTemplate = "Failed: the automation repository sample-org/automation couldn't keep .github/workflows/take-sdk.yml: gh api $takeSdkWrite failed with exit code 1: gh: the stand-in refused $takeSdkWrite (HTTP 403)"
        if (-not $halfWritten.Text.Contains($refusedTemplate)) { "the run whose template write GitHub refused didn't name it: $(& $failedLines $halfWritten)" }
        if ((& $pinned $afterHalfWritten 'take-sdk.yml') -cne (& $pinned $afterStayed 'take-sdk.yml')) { 'the template whose write GitHub refused changed' }
        if ((& $pinned $afterHalfWritten 'watch-ci.yml') -cne [System.IO.File]::ReadAllText((Join-Path $root 'automation' 'workflows' 'watch-ci.yml')).Replace('PINNED_DEV_WORKFLOWS_COMMIT', $third)) { 'the template after the refused one wasn''t written' }
        if ($afterHalfWritten.variables['APP_CLIENT_ID'] -cne 'Iv-sample') { 'the variable wasn''t kept after a template''s write was refused' }

        # A refused templates' listing, a refused variable and refused releases are each named, and the secret is still
        # checked after them.
        if (-not $templatesListing) { "the applied run didn't list the templates: $($applied.Calls -join ', ')" }
        if (-not $tagsListing) { "the run after the fix didn't read the releases: $($stayed.Calls -join ', ')" }
        elseif (-not $unlistedTemplates.Text.Contains("Failed: The newest Dev-Workflows release couldn't be read, so the automation's workflows keep their pin, $($hotfix.Substring(0, 7)): gh api GET $($tagsListing -replace '^GET ', '') failed with exit code 1: gh: the stand-in refused $tagsListing (HTTP 403)")) { "the run whose releases GitHub refused didn't name it: $(& $failedLines $unlistedTemplates)" }
        foreach ($line in "Failed: the automation repository sample-org/automation's workflows couldn't be kept: gh api $($templatesListing)?ref=", "Failed: the automation repository sample-org/automation couldn't keep its variable APP_CLIENT_ID: gh api $variableRead failed with exit code 1: gh: the stand-in refused $variableRead (HTTP 403)", 'Failed: sample-org/automation has no secret APP_PRIVATE_KEY') {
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
        $described = (& $pwsh -NoProfile -NonInteractive -File $installer -DevWorkflowsHome $installHome -Path $target -WhatIf 2>&1) -join "`n"

        if ($LASTEXITCODE -ne 0) { "the described install failed: $described" }
        if (Test-Path -LiteralPath $target) { 'a described install wrote to its target' }
        if (Get-PinnedRelease -Folder $target) { 'a described install wrote a pin record' }
        if (-not $described.Contains("Add it with $release's CLAUDE.md")) { "the described install didn't describe adding CLAUDE.md" }

        $outcomes = @(& $installer -DevWorkflowsHome $installHome -Path $target 6>$null)
        $marker = Get-Content -LiteralPath (Join-Path $target 'dev-workflows.json') -Raw | ConvertFrom-Json -AsHashtable
        $installedRules = Join-Path $target 'CLAUDE.md'

        if (($outcomes | ForEach-Object { "$($_.File):$($_.Action)" }) -join ',' -cne 'CLAUDE.md:Added') { "the install read as $(($outcomes | ForEach-Object { "$($_.File):$($_.Action)" }) -join ',')" }
        if ($marker['release'] -cne $release -or $marker['checkout'] -cne $root.Replace('\', '/')) { "the marker read as release $($marker['release']), checkout $($marker['checkout'])" }
        if ([System.IO.File]::ReadAllText((Join-Path $target 'dev-workflows.json')).Contains("`r")) { 'the marker was written with a carriage return' }
        if ((Get-FileHash -LiteralPath $installedRules).Hash -cne (Get-FileHash -LiteralPath (Join-Path $root 'instructions' 'machine.md')).Hash) { 'CLAUDE.md wasn''t installed as the machine rules' }
        elseif ($marker['files']['CLAUDE.md'] -cne (Get-FileHash -LiteralPath $installedRules -Algorithm SHA256).Hash.ToLowerInvariant()) { 'CLAUDE.md''s digest wasn''t recorded' }
        if (@($marker['files'].Keys).Count -ne 1) { "the marker recorded $(@($marker['files'].Keys) -join ', ')" }
        $pinned = @(Get-PinnedRelease -Folder $target)
        if (($pinned -join ',') -cne $release) { "the pin record of the machine rules read as $($pinned -join ', ')" }
    }

    'the machine rules remove the skills an earlier release installed at the user level, moving aside one the user changed' = {
        $target = Join-Path $scratch 'instructions-machine-skills'
        $null = & $installer -DevWorkflowsHome $installHome -Path $target 6>$null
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
        $outcomes = @(& $installer -DevWorkflowsHome $installHome -Path $target 6>$null 3>$null)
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
        $null = & $installer -DevWorkflowsHome $installHome -Path $target 6>$null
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

        $stopped = try { $null = & $installer -DevWorkflowsHome $installHome -Path $target 6>$null 3>$null; $null } catch { $_.Exception.Message }
        $after = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        if (-not $stopped) { 'a machine install that keeps changed rules went on' }
        elseif (-not $stopped.Contains('-Force')) { "the stopped install didn't name -Force: $stopped" }
        if (-not (Test-Path -LiteralPath $skill)) { 'the stopped install removed the skill the rules name' }
        if ($after['release'] -cne '1.0.0-preview.1') { "the stopped install recorded $($after['release'])" }
        if (-not (Get-Content -LiteralPath $rules -Raw).Contains("The user's own rule.")) { 'the stopped install lost the user''s rule' }

        $forced = @(& $installer -DevWorkflowsHome $installHome -Path $target -Force 6>$null 3>$null)
        $copies = @(Get-ChildItem -LiteralPath $target -Filter 'CLAUDE.md.*.bak')
        $completed = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        if (($forced | Where-Object File -ceq 'CLAUDE.md').Action -cne 'Replaced') { "-Force left the changed rules $(($forced | Where-Object File -ceq 'CLAUDE.md').Action)" }
        elseif ($copies.Count -ne 1 -or -not (Get-Content -LiteralPath $copies[0].FullName -Raw).Contains("The user's own rule.")) { 'the user''s copy of the rules wasn''t kept beside them' }
        elseif ((Get-FileHash -LiteralPath $rules).Hash -cne (Get-FileHash -LiteralPath (Join-Path $root 'instructions' 'machine.md')).Hash) { '-Force didn''t install the machine rules' }
        if (($forced | Where-Object File -ceq 'skills/dev-workflows-earlier/SKILL.md').Action -cne 'Removed') { '-Force didn''t remove the user-level skill' }
        if ($completed['release'] -cne $release) { "-Force recorded $($completed['release'])" }
    }

    'a project install writes the release''s rules with their tooling, its skills, its agent definitions and a record, and names what CLAUDE.md lacks' = {
        $project = Join-Path $scratch 'instructions-project'
        New-TestProject -Path $project
        [System.IO.File]::WriteAllText((Join-Path $project 'CLAUDE.md'), "# A project`n`nFollows [Dev-Workflows](https://github.com/AlonSoft-net/Dev-Workflows/blob/v0.1.0/README.md).`n")
        $output = @(& $installer -DevWorkflowsHome $installHome -Project $project 3>&1 6>$null)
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
        if (-not $rules.Contains("Import-Module ~/.dev-workflows/v$release/modules/Dev-Workflows.psd1")) { 'the project rules don''t import the release''s tooling' }
        if ($rules.Contains('DevWorkflows.psm1')) { 'the project rules name the module of a release from before the modules' }

        if (@($projectFiles | Where-Object { $_ -like 'agents/*.md' }).Count -eq 0) { 'the release ships no agent definition to install' }

        foreach ($file in $projectFiles | Where-Object { $_ -like 'skills/*' -or $_ -like 'agents/*' }) {
            $installedFile = Join-Path $target $file
            $sourceFile = if ($file -like 'skills/*') { Join-Path $skillSource $file.Substring('skills/'.Length) } else { Join-Path $agentSource $file.Substring('agents/'.Length) }

            if (-not (Test-Path -LiteralPath $installedFile)) { "$file wasn't installed" }
            elseif ((Get-FileHash -LiteralPath $installedFile).Hash -cne (Get-FileHash -LiteralPath $sourceFile).Hash) { "$file was installed with other content" }
            elseif ($marker['files'][$file] -cne (Get-FileHash -LiteralPath $installedFile -Algorithm SHA256).Hash.ToLowerInvariant()) { "$file's digest wasn't recorded" }
        }

        if (-not ($warnings -match "doesn't import the rules")) { "a CLAUDE.md without the import went unnamed: $($warnings -join ' | ')" }
        if (-not ($warnings -match "names v0\.1\.0, and v$([regex]::Escape($release))'s instructions are installed")) { "a CLAUDE.md naming another release went unnamed: $($warnings -join ' | ')" }

        [System.IO.File]::WriteAllText((Join-Path $project 'CLAUDE.md'), "# A project`n`nFollows [Dev-Workflows](https://github.com/AlonSoft-net/Dev-Workflows/blob/v$release/README.md).`n`n@.claude/dev-workflows/rules.md`n")
        $again = @(& $installer -DevWorkflowsHome $installHome -Project $project 3>&1 6>$null)

        # The project has no GitHub origin, which its release workflow's warning names, so only CLAUDE.md's are counted.
        $named = @($again | Where-Object { $_ -is [System.Management.Automation.WarningRecord] -and $_.Message -notlike '*release.yml*' })
        if ($named.Count -gt 0) { "a CLAUDE.md that imports the rules and names the release drew: $(($named).Message -join ' | ')" }
        if (@($again | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] -and $_.Action -cne 'Unchanged' }).Count -gt 0) { 'installing the same release again changed a file' }
        # Each install in a folder writes its one pin record again.
        $pinned = @(Get-PinnedRelease -Folder $target)
        if (($pinned -join ',') -cne $release) { "the project's pin record read as $($pinned -join ', ')" }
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
        if ((@(Get-PinnedRelease -Folder $target -DevWorkflowsHome $devWorkflowsHome) -join ',') -cne '0.9.0') { 'the older release''s install didn''t record its pin in the home it read' }
        if (-not $rules.StartsWith("# Working rules`n`nThe older rule.`n`n## The tooling")) { "the older working rules weren't kept ahead of the tooling: $rules" }
        if (-not $rules.Contains('Import-Module ~/.dev-workflows/v0.9.0/actions/DevWorkflows.psm1')) { 'the older rules don''t import their release''s tooling' }
        if ($rules.Contains('Dev-Workflows.psd1')) { 'the older rules name a manifest their release doesn''t have' }
        if ($rules.Contains('dev-workflows.json')) { 'the older rules still import the tooling the machine''s install names' }
        if (-not $rules.TrimEnd().EndsWith("## After`n`nThe rule after the tooling.")) { 'the section after the older tooling section was lost' }
        if ((Get-Content -LiteralPath (Join-Path $target 'skills' 'dev-workflows-older' 'SKILL.md') -Raw) -cne 'The older skill.') { 'the older release''s skill wasn''t installed' }
    }

    'a project install updates what an earlier release installed and keeps a skill the user changed, and changed rules stop it until -Force' = {
        $project = Join-Path $scratch 'instructions-again'
        $reference = Join-Path $scratch 'instructions-reference'
        New-TestProject -Path $project, $reference
        $null = & $installer -DevWorkflowsHome $installHome -Project $project 3>$null 6>$null
        $null = & $installer -DevWorkflowsHome $installHome -Project $reference 3>$null 6>$null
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
        $again = @(& $installer -DevWorkflowsHome $installHome -Project $project 6>$null 3>$null)

        if ((& $actionOf $again 'dev-workflows/rules.md') -cne 'Unchanged') { "the project rules were $(& $actionOf $again 'dev-workflows/rules.md')" }
        if ((& $actionOf $again $earlier) -cne 'Updated') { "the earlier release's skill was $(& $actionOf $again $earlier)" }
        elseif ((Get-FileHash -LiteralPath $earlierPath).Hash -cne (Get-FileHash -LiteralPath (Join-Path $skillSource $earlier.Substring('skills/'.Length))).Hash) { 'the earlier release''s skill wasn''t replaced' }
        if ((& $actionOf $again $changed) -cne 'Kept') { "the skill the user changed was $(& $actionOf $again $changed)" }
        elseif (-not (Get-Content -LiteralPath $changedPath -Raw).Contains("The user's own line.")) { 'the skill the user changed lost the user''s line' }

        # Rules the user changed stop the install before it changes anything.
        & $setEarlier
        [System.IO.File]::AppendAllText($rules, "`nThe user's own rule.`n")
        $stopped = try { $null = & $installer -DevWorkflowsHome $installHome -Project $project 6>$null 3>$null; $null } catch { $_.Exception.Message }
        $after = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        if (-not $stopped) { 'an install that keeps changed project rules went on' }
        elseif (-not $stopped.Contains('-Force')) { "the stopped install didn't name -Force: $stopped" }
        if ((Get-Content -LiteralPath $earlierPath -Raw) -cne 'As an earlier release shipped it.') { 'the stopped install changed a skill' }
        if ($after['release'] -cne '1.0.0-preview.1') { "the stopped install recorded $($after['release'])" }
        if (-not (Get-Content -LiteralPath $rules -Raw).Contains("The user's own rule.")) { 'the stopped install lost the user''s rule' }

        $forced = @(& $installer -DevWorkflowsHome $installHome -Project $project -Force 6>$null 3>$null)
        $copies = @(Get-ChildItem -LiteralPath (Split-Path -Parent $rules) -Filter 'rules.md.*.bak')

        if ((& $actionOf $forced 'dev-workflows/rules.md') -cne 'Replaced') { "-Force left the changed project rules $(& $actionOf $forced 'dev-workflows/rules.md')" }
        elseif ($copies.Count -ne 1 -or -not (Get-Content -LiteralPath $copies[0].FullName -Raw).Contains("The user's own rule.")) { 'the user''s copy of the project rules wasn''t kept beside them' }
        elseif ((Get-FileHash -LiteralPath $rules).Hash -cne (Get-FileHash -LiteralPath (Join-Path $reference '.claude' 'dev-workflows' 'rules.md')).Hash) { '-Force didn''t install the release''s project rules' }
        if ((& $actionOf $forced $earlier) -cne 'Updated') { "-Force left the earlier release's skill $(& $actionOf $forced $earlier)" }
        if ((& $actionOf $forced $changed) -cne 'Replaced') { "-Force left the skill the user changed $(& $actionOf $forced $changed)" }
    }

    'a project install removes a skill an earlier release shipped and this one doesn''t, unless the user changed it' = {
        $project = Join-Path $scratch 'instructions-retired'
        New-TestProject -Path $project
        $null = & $installer -DevWorkflowsHome $installHome -Project $project 3>$null 6>$null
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
        $outcomes = @(& $installer -DevWorkflowsHome $installHome -Project $project 6>$null 3>$null)
        $after = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -AsHashtable

        if (($outcomes | Where-Object File -ceq 'skills/retired/SKILL.md').Action -cne 'Removed') { 'the retired skill wasn''t removed' }
        elseif (Test-Path -LiteralPath (Join-Path $target 'skills' 'retired')) { 'the retired skill''s folder stayed' }
        if (($outcomes | Where-Object File -ceq 'skills/retired-changed/SKILL.md').Action -cne 'Kept') { 'the retired skill the user changed wasn''t kept' }
        elseif (-not (Test-Path -LiteralPath (Join-Path $target 'skills' 'retired-changed' 'SKILL.md'))) { 'the retired skill the user changed was removed' }
        if ($after['files'].Contains('skills/retired/SKILL.md') -or $after['files'].Contains('skills/retired-changed/SKILL.md')) { 'a retired skill stayed recorded as installed' }
    }

    'a project install writes the release workflow its release''s template renders from dev-workflows.json, and warns where it can''t' = {
        $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
        $releaseCommit = New-TestReleaseCheckout -Version $version -Template
        $checkout = Join-Path $testHome "v$version"
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $checkout 'instructions')
        [System.IO.File]::WriteAllText((Join-Path $checkout 'instructions' 'project.md'), "# Project rules`n")
        $project = Join-Path $scratch 'instructions-project-workflow'
        $null = New-Item -ItemType Directory -Path $project
        $null = Invoke-TestGit -Path $project -Arguments 'init', '--quiet'
        $settings = '{ "name": "Sample", "release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04" } }'
        [System.IO.File]::WriteAllText((Join-Path $project 'dev-workflows.json'), $settings)
        $workflow = Join-Path $project '.github' 'workflows' 'release.yml'
        $install = {
            $output = @(& $installer -Project $project -Release "v$version" -DevWorkflowsHome $testHome 3>&1 6>$null)
            $outcome = @($output | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] -and $_.File -ceq '.github/workflows/release.yml' } | ForEach-Object Action)
            $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] -and $_.Message -like '*release.yml*' } | ForEach-Object Message)
            "$(if ($outcome) { $outcome -join ', ' } else { 'no outcome' })$(if ($warnings) { "; warned: $($warnings -join ' | ')" })"
        }
        $expected = [ordered]@{}

        # A project whose origin isn't a GitHub repository is named, and its workflow isn't written.
        $expected['no GitHub origin'] = @((& $install), "no outcome; warned: $project's origin names no GitHub repository, which its release workflow is rendered for, so .github/workflows/release.yml isn't written.")
        $null = Invoke-TestGit -Path $project -Arguments 'remote', 'add', 'origin', 'https://github.com/sample-org/sample.git'

        # The release's template renders the workflow from the release values, its actions called at the release's tag,
        # and installs again unchanged; a changed workflow is written over.
        $rendered = Get-ReleaseWorkflowText -Template ([System.IO.File]::ReadAllText((Join-Path $checkout 'templates' 'release.yml'))) -Project (ConvertFrom-ProjectFile -Text $settings -Repository sample-org/sample) -Version $version -Commit $releaseCommit
        $expected['a first install'] = @((& $install), 'Added')
        $expected['the workflow written'] = @(([System.IO.File]::ReadAllText($workflow) -ceq $rendered), $true)
        $expected['the workflow calls the actions at the release''s tag'] = @(([System.IO.File]::ReadAllText($workflow).Contains("/release-check@$releaseCommit # v$version")), $true)
        $expected['an install again'] = @((& $install), 'Unchanged')
        [System.IO.File]::WriteAllText($workflow, $rendered.Replace('name: Release', 'name: Changed'))
        $expected['a changed workflow'] = @((& $install), 'Updated')
        $expected['the workflow written over'] = @(([System.IO.File]::ReadAllText($workflow) -ceq $rendered), $true)

        # A dev-workflows.json without release values is named, and the workflow stays as it is.
        [System.IO.File]::WriteAllText((Join-Path $project 'dev-workflows.json'), '{ "name": "Sample" }')
        $expected['no release values'] = @((& $install), "no outcome; warned: $project's dev-workflows.json gives no release, the values its release workflow is rendered with, so .github/workflows/release.yml isn't written. Add them, and install again.")
        $expected['the workflow left'] = @(([System.IO.File]::ReadAllText($workflow) -ceq $rendered), $true)

        # A dev-workflows.json naming a setting an earlier release took and this one doesn't is refused, and the install
        # writes nothing.
        [System.IO.File]::WriteAllText($workflow, $rendered.Replace('name: Release', 'name: Changed'))
        [System.IO.File]::WriteAllText((Join-Path $project 'dev-workflows.json'), '{ "packageVersioning": "individual", ' + $settings.Substring(2))
        $refused = try { $null = & $installer -Project $project -Release "v$version" -DevWorkflowsHome $testHome 3>$null 6>$null; 'installed' } catch { $_.Exception.Message }
        $refusal = "sample-org/sample's dev-workflows.json sets packageVersioning, which Dev-Workflows $version doesn't take"
        $expected['a removed setting'] = @($refused, "$refusal`: every project's packages carry versions of their own. Remove packageVersioning from the file.")
        $expected['the workflow left as it was'] = @(([System.IO.File]::ReadAllText($workflow) -ceq $rendered.Replace('name: Release', 'name: Changed')), $true)

        # A project that publishes packages installs again unchanged where pwsh -File describes the install.
        $publishing = '{ "name": "Sample", "release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample", "environment": "release" } }'
        [System.IO.File]::WriteAllText((Join-Path $project 'dev-workflows.json'), $publishing)
        $expected['a project that publishes'] = @((& $install), 'Updated')
        $described = (& $pwsh -NoProfile -NonInteractive -File $installer -Project $project -Release "v$version" -DevWorkflowsHome $testHome -WhatIf 2>&1 | ForEach-Object { "$_" }) -join "`n"
        $expected['its install described through pwsh -File'] = @([regex]::Match($described, '(?m)^\.github/workflows/release\.yml +(\S+)').Groups[1].Value, 'Unchanged')
        $expected['its workflow publishes to the default destinations'] = @(([System.IO.File]::ReadAllText($workflow).Contains("destinations: 'https://api.nuget.org/v3/index.json https://registry.npmjs.org/'")), $true)

        foreach ($name in $expected.Keys) {
            $actual, $wanted = $expected[$name]
            if ($actual -cne $wanted) { "$name gave: $actual" }
        }
    }

    'a project install calls the actions at its checkout''s tag, or, warning, at the HEAD of one that holds none, as a candidate''s, and refuses a checkout that isn''t a repository of its own or holds no commit' = {
        $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
        $project = Join-Path $scratch 'instructions-project-candidate'
        $workflowPath = Join-Path $project '.github' 'workflows' 'release.yml'
        $null = New-Item -ItemType Directory -Path $project
        $null = Invoke-TestGit -Path $project -Arguments 'init', '--quiet'
        $null = Invoke-TestGit -Path $project -Arguments 'remote', 'add', 'origin', 'https://github.com/sample-org/sample.git'
        [System.IO.File]::WriteAllText((Join-Path $project 'dev-workflows.json'), '{ "name": "Sample", "release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04" } }')

        # A checkout of the release in a home of its own, a repository where -Repository is given, which commits it.
        $newCheckout = {
            param([string] $ReleaseHome, [switch] $Repository, [switch] $Commit)
            $checkout = Join-Path $ReleaseHome "v$version"
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $checkout 'templates'), (Join-Path $checkout 'instructions')
            [System.IO.File]::WriteAllText((Join-Path $checkout 'VERSION'), "$version`n")
            Copy-Item -LiteralPath (Join-Path $root 'templates' 'release.yml') -Destination (Join-Path $checkout 'templates')
            [System.IO.File]::WriteAllText((Join-Path $checkout 'instructions' 'project.md'), "# Project rules`n")
            if ($Repository) { $null = Invoke-TestGit -Path $checkout -Arguments 'init', '--quiet' }
            if ($Commit) {
                $null = Invoke-TestGit -Path $checkout -Arguments 'add', '--all'
                $null = Invoke-TestGit -Path $checkout -Arguments 'commit', '--quiet', '-m', "chore: release $version"
            }
            $checkout
        }
        $install = {
            param([string] $ReleaseHome)
            $output = @(& $installer -Project $project -Release "v$version" -DevWorkflowsHome $ReleaseHome 3>&1 6>$null)
            @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] -and $_.Message -like '*release workflow*' } | ForEach-Object Message)
        }

        # A checkout that holds no tag of its release, as a candidate's: the actions at its HEAD, with a warning.
        $candidateHome = Join-Path $scratch 'candidate-home'
        $checkout = & $newCheckout -ReleaseHome $candidateHome -Repository -Commit
        $head = Invoke-TestGit -Path $checkout -Arguments 'rev-parse', 'HEAD'
        $warnings = @(& $install -ReleaseHome $candidateHome)
        $warning = "holds no tag v$version, so the release workflow calls Dev-Workflows' actions at its HEAD, $head, as a pre-test of a candidate takes them. A take installs from the release's tagged checkout, since the project's release command refuses a pin at any other commit."

        if (-not [System.IO.File]::ReadAllText($workflowPath).Contains("/release-check@$head # v$version")) { "the workflow doesn't call the actions at the checkout's HEAD, $head" }
        if ($warnings.Count -ne 1 -or -not $warnings[0].EndsWith($warning)) { "the untagged checkout's install warned: $($warnings -join ' | ')" }

        # Once the checkout holds its tag, the actions are called at the tag's commit, though HEAD moved past it.
        $null = Invoke-TestGit -Path $checkout -Arguments 'tag', '-a', "v$version", '-m', "Dev-Workflows $version"
        $later = New-TestCommit -Path $checkout -Name 'later'
        $warnings = @(& $install -ReleaseHome $candidateHome)

        if (-not [System.IO.File]::ReadAllText($workflowPath).Contains("/release-check@$head # v$version")) { "the tagged checkout's workflow doesn't call the actions at the tag's commit, $head, rather than HEAD, $later" }
        if ($warnings) { "the tagged checkout's install warned: $($warnings -join ' | ')" }

        # A checkout that isn't a repository of its own, though one holds it, and one that holds no commit are refused,
        # and the workflow isn't written.
        $outer = Join-Path $scratch 'candidate-outer'
        $null = New-Item -ItemType Directory -Path $outer
        $null = Invoke-TestGit -Path $outer -Arguments 'init', '--quiet'
        $null = New-TestCommit -Path $outer -Name 'outer'
        $refusals = [ordered]@{
            'a checkout inside another repository' = & $newCheckout -ReleaseHome (Join-Path $outer 'home')
            'a checkout that holds no commit' = & $newCheckout -ReleaseHome (Join-Path $scratch 'candidate-empty') -Repository
        }

        foreach ($what in $refusals.Keys) {
            Remove-Item -LiteralPath $workflowPath -ErrorAction Ignore
            $refused = try { $null = & $install -ReleaseHome (Split-Path $refusals[$what] -Parent); 'installed' } catch { $_.Exception.Message }

            if ($refused -cne "$($refusals[$what]) holds no tag v$version, and isn't a repository of its own with a commit, so its release workflow has no commit to call Dev-Workflows' actions at.") { "$what gave: $refused" }
            if (Test-Path -LiteralPath $workflowPath) { "$what wrote the workflow" }
        }
    }

    'an install refuses a release older than the one installed, unless -Force' = {
        $target = Join-Path $scratch 'instructions-newer'
        $null = New-Item -ItemType Directory -Path $target
        [System.IO.File]::WriteAllText((Join-Path $target 'dev-workflows.json'), '{ "release": "99.0.0", "checkout": "", "files": {} }')

        $refused = try { $null = & $installer -DevWorkflowsHome $installHome -Path $target 6>$null } catch { $_.Exception.Message }

        if (-not $refused) { 'an older release was installed over a newer one' }
        elseif (Test-Path -LiteralPath (Join-Path $target 'CLAUDE.md')) { 'the refused install wrote the machine rules' }

        $null = & $installer -DevWorkflowsHome $installHome -Path $target -Force 6>$null
        $marker = Get-Content -LiteralPath (Join-Path $target 'dev-workflows.json') -Raw | ConvertFrom-Json -AsHashtable

        if ($marker['release'] -cne $release) { "-Force left the marker at $($marker['release'])" }
    }

    'a project install of a release that takes a project''s name stops before it writes anything where the project gives none' = {
        foreach ($given in 'no file', 'no name') {
            $project = Join-Path $scratch "instructions-unnamed-$($given.Replace(' ', '-'))"
            $null = New-Item -ItemType Directory -Path $project

            if ($given -ceq 'no name') {
                [System.IO.File]::WriteAllText((Join-Path $project 'dev-workflows.json'), '{ "sdkTaker": {} }')
            }

            $message = try { $null = & $installer -DevWorkflowsHome $installHome -Project $project 3>$null 6>$null; 'installed' } catch { $_.Exception.Message }
            $state = if ($given -ceq 'no file') { 'has no dev-workflows.json' } else { 'has a dev-workflows.json that gives no name' }
            $place = if ($given -ceq 'no file') { 'a dev-workflows.json at its root' } else { 'it' }
            $expected = "$project $state, the name the project goes by, which Dev-Workflows $release requires. Add `"name`": `"<the project's name>`" to $place, and install again."

            if ($message -cne $expected) { "a project with $given gave: $message" }
            if (Test-Path -LiteralPath (Join-Path $project '.claude')) { "a project with $given was written to" }
            if (@(Get-PinnedRelease -Folder (Join-Path $project '.claude') -DevWorkflowsHome $installHome).Count -ne 0) { "a project with $given had its pin recorded" }
        }

        # The release before the one that takes a project's name installs in a project that gives none.
        $devWorkflowsHome = Join-Path $scratch 'unnamed-home'
        $earlier = Join-Path $devWorkflowsHome 'v1.0.0-rc.11'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $earlier 'instructions')
        [System.IO.File]::WriteAllText((Join-Path $earlier 'VERSION'), "1.0.0-rc.11`n")
        [System.IO.File]::WriteAllText((Join-Path $earlier 'instructions' 'CLAUDE.md'), "# Working rules`n`nThe earlier rule.`n")
        $project = Join-Path $scratch 'instructions-unnamed-earlier'
        $null = New-Item -ItemType Directory -Path $project
        $installed = try { $null = & $installer -DevWorkflowsHome $devWorkflowsHome -Project $project -Release v1.0.0-rc.11 3>$null 6>$null; '' } catch { $_.Exception.Message }
        if ($installed) { "the release before 1.0.0-rc.12 refused a project that gives no name: $installed" }
        if ((@(Get-PinnedRelease -Folder (Join-Path $project '.claude') -DevWorkflowsHome $devWorkflowsHome) -join ',') -cne '1.0.0-rc.11') { 'the release before 1.0.0-rc.12 didn''t record its pin' }
    }

    'an install refuses arguments that don''t fit together, and a release with no checkout, naming how to make it' = {
        $project = Join-Path $scratch 'instructions-refused'
        $refusals = [ordered]@{
            'both -Path and -Project' = { & $installer -DevWorkflowsHome $installHome -Path (Join-Path $scratch 'unused') -Project $project 6>$null }
            '-Release without -Project' = { & $installer -DevWorkflowsHome $installHome -Release v0.9.0 6>$null }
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

    'a long-term line''s patch is released from its branch, its tag alone pushed, once its gate passed there and recorded it' = {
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
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.claude')
        [System.IO.File]::WriteAllText((Join-Path $clone '.claude' 'dev-workflows.json'), "{ `"release`": `"1.0.0-rc.2`" }`n")
        $null = New-TestReleaseCheckout -Version 1.0.0-rc.2
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/release.yml', 'CHANGELOG.md', '.claude/dev-workflows.json'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'backport'
        $tip = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'release/1.4'

        # GitHub, as a PowerShell of its own reads it: the releases LINE_TAGS lists, and the full gate passed on a push
        # of release/1.4 at its tip, keeping its record of the tip at 1.4.1.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    if ($path -like '*/git/matching-refs/tags') { $env:LINE_TAGS -split ',' | ForEach-Object { "refs/tags/v$_" }; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=release%2F1.4*' -and $path -like "*head_sha=$env:LINE_TIP*") { '{"workflow_runs":[{"id":11,"head_sha":"' + $env:LINE_TIP + '","status":"completed","conclusion":"success"}]}'; return }
    if ($path -like '*/actions/runs/11/artifacts?name=gate-record*') { '{"artifacts":[{"name":"gate-record","expired":false}]}'; return }
    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
        $directory = $args[$args.IndexOf('--dir') + 1]
        $null = New-Item -ItemType Directory -Force -Path $directory -WhatIf:$false
        [System.IO.File]::WriteAllText((Join-Path $directory 'gate-record.json'), '{ "commit": "' + $env:LINE_TIP + '", "version": "1.4.1", "packages": [] }')
        return
    }
    '{"workflow_runs":[]}'
}
'@
        $command = Join-Path $root 'commands' 'New-Release.ps1'
        $saved = @{ LINE_TAGS = $env:LINE_TAGS; LINE_TIP = $env:LINE_TIP }
        $env:LINE_TIP = $tip
        $release = { param($Tags) $env:LINE_TAGS = $Tags; (& $pwsh -NoProfile -NonInteractive -Command "$gh`n& '$command' -Repository sample-org/sample -Version 1.4.1 -Commit $tip -Path '$clone' -DevWorkflowsHome '$testHome' -WhatIf; exit `$LASTEXITCODE" 2>&1) -join "`n" }

        try {
            $described = & $release '1.4.0,1.5.0'
            $describedCode = $LASTEXITCODE
            $refused = & $release '1.4.0,1.4.1,1.5.0'
            $refusedCode = $LASTEXITCODE
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value))
            }
        }

        if ($describedCode -ne 0) { "the patch's release failed: $described" }
        else {
            foreach ($check in 'Candidate', 'Gate', 'Record', 'Version', 'Changelog') {
                if ($described -notmatch "holds\s+$check") { "the patch's release didn't hold its $check check: $described" }
            }
        }

        if ($described -notmatch "holds\s+Record\s+Run 11's record names $tip and 1\.4\.1, and the run holds no package") { "the patch's record of no package wasn't named: $described" }
        if ($described -notmatch 'release/1\.4 points at [0-9a-f]{40}, the commit the consumers tested') { "the patch wasn't held to its line's branch: $described" }
        if ($described -notmatch "What if: .*Push refs/tags/v1\.4\.1 in one atomic push") { "the release didn't describe pushing the tag: $described" }
        if ($described -match 'refs/heads/main') { 'the release of a long-term patch moved main' }
        if ($refusedCode -eq 0 -or $refused -notmatch "doesn't follow 1\.4\.1") { "a patch its line had released already wasn't refused: $refused" }
    }

    'a release takes the commit its consumers tested while dev moves on, held to the gate''s record of its packages, refuses once candidate moved off it, and runs none of the clone''s hooks' = {
        # A remote whose address names github.com, as the release command's clone check reads it: main at the project's
        # first commit, candidate at the release's commit, and dev moved past it.
        $directory = Join-Path $scratch 'release' 'github.com' 'sample-org'
        $remote = (Join-Path $directory 'sample.git').Replace('\', '/')
        $clone = Join-Path $scratch 'release' 'clone'
        $null = New-Item -ItemType Directory -Force -Path $remote, $clone
        $null = Invoke-TestGit -Path $remote -Arguments 'init', '--quiet', '--bare', '--initial-branch=main'
        $null = Invoke-TestGit -Path $clone -Arguments 'init', '--quiet', '--initial-branch=dev'
        $null = Invoke-TestGit -Path $clone -Arguments 'remote', 'add', 'origin', $remote
        $null = New-TestCommit -Path $clone -Name 'first'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:main'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.github' 'workflows')
        [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'release.yml'), "jobs:`n  release:`n    steps:`n      - uses: ./actions/release-check`n        with:`n          gate-workflow: ci.yml`n          packages-artifact: packages`n")
        [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.0.0```n`n*December 5, 2026*`n`n- A change.`n")
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.claude')
        [System.IO.File]::WriteAllText((Join-Path $clone '.claude' 'dev-workflows.json'), "{ `"release`": `"1.0.0-rc.2`" }`n")
        $null = New-TestReleaseCheckout -Version 1.0.0-rc.2
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/release.yml', 'CHANGELOG.md', '.claude/dev-workflows.json'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.0.0'
        $tested = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:candidate'
        $later = New-TestCommit -Path $clone -Name 'later'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'

        # The package the full gate built at 1.0.0, a NuGet package of one manifest, and its record.
        $built = Join-Path $scratch 'release' 'built'
        $null = New-Item -ItemType Directory -Force -Path $built
        $package = Join-Path $built 'Sample.1.0.0.nupkg'
        $archive = [System.IO.Compression.ZipFile]::Open($package, [System.IO.Compression.ZipArchiveMode]::Create)

        try {
            $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('Sample.nuspec').Open())
            $writer.Write('<?xml version="1.0"?><package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd"><metadata><id>Sample</id><version>1.0.0</version></metadata></package>')
            $writer.Dispose()
        }
        finally {
            $archive.Dispose()
        }

        # Its symbols package, a file of the release beside the package.
        $symbols = Join-Path $built 'Sample.1.0.0.snupkg'
        [System.IO.File]::WriteAllBytes($symbols, [byte[]](1, 2, 3))
        $symbolsDigest = (Get-FileHash -LiteralPath $symbols -Algorithm SHA256).Hash.ToLowerInvariant()

        # The release manifest beside them, decided against the release 0.9.0, made before release manifests.
        $manifest = Join-Path $built 'release-manifest.json'
        $baseline = [ordered]@{ version = '0.9.0'; manifest = $null }
        $fields = [ordered]@{ manifest = 1; repository = 'sample-org/sample'; version = '1.0.0'; commit = $tested; baseline = $baseline }
        $fields['packages'] = [ordered]@{ Sample = '1.0.0' }
        $fields['fingerprints'] = [ordered]@{ algorithm = 2; packages = [ordered]@{ Sample = "sha256:$('a' * 64)" } }
        [System.IO.File]::WriteAllText($manifest, ($fields | ConvertTo-Json -Depth 5) + "`n")
        $manifestDigest = (Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash.ToLowerInvariant()
        $digest = (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash.ToLowerInvariant()
        $record = { param([string] $Digest) '{ "commit": "' + $tested + '", "version": "1.0.0", "packages": [{ "name": "Sample.1.0.0.nupkg", "sha256": "' + $Digest + '" }, { "name": "Sample.1.0.0.snupkg", "sha256": "' + $symbolsDigest + '" }, { "name": "release-manifest.json", "sha256": "' + $manifestDigest + '" }] }' }

        # GitHub and the feeds, as a PowerShell of its own reads them: the release 0.9.0, made before release manifests,
        # the full gate passed on a push of candidate at the tested commit, keeping the package and the record
        # RELEASE_RECORD holds, where it holds one, and NuGet holding the versions RELEASE_FEED lists.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    if ($path -like '*/git/matching-refs/tags') { 'refs/tags/v0.9.0'; return }
    if ($path -like '*/releases/tags/v0.9.0') { '{"assets":[]}'; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=candidate*' -and $path -like "*head_sha=$env:RELEASE_TESTED*") { '{"workflow_runs":[{"id":21,"head_sha":"' + $env:RELEASE_TESTED + '","status":"completed","conclusion":"success"}]}'; return }
    if ($path -like '*/actions/runs/21/artifacts?name=packages*') { '{"artifacts":[{"name":"packages","expired":false}]}'; return }
    if ($path -like '*/actions/runs/21/artifacts?name=gate-record*') { if ($env:RELEASE_RECORD) { '{"artifacts":[{"name":"gate-record","expired":false}]}' } else { '{"artifacts":[]}' }; return }
    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
        $directory = $args[$args.IndexOf('--dir') + 1]
        $null = New-Item -ItemType Directory -Force -Path $directory -WhatIf:$false
        if ($args[$args.IndexOf('--name') + 1] -ceq 'packages') { Copy-Item -LiteralPath ($env:RELEASE_PACKAGE -split ';') -Destination $directory -WhatIf:$false }
        else { [System.IO.File]::WriteAllText((Join-Path $directory 'gate-record.json'), $env:RELEASE_RECORD) }
        return
    }
    '{"workflow_runs":[]}'
}
function global:Invoke-RestMethod { [pscustomobject]@{ versions = @($env:RELEASE_FEED -split ',' | Where-Object { $_ }) } }
'@
        $command = Join-Path $root 'commands' 'New-Release.ps1'
        $saved = @{ RELEASE_TESTED = $env:RELEASE_TESTED; RELEASE_RECORD = $env:RELEASE_RECORD; RELEASE_PACKAGE = $env:RELEASE_PACKAGE; RELEASE_FEED = $env:RELEASE_FEED }
        $env:RELEASE_TESTED = $tested
        $env:RELEASE_PACKAGE = "$package;$symbols;$manifest"
        $env:RELEASE_FEED = '0.9.0'
        # A refusal is written as its message alone, which the console would wrap to its width and color.
        $release = { (& $pwsh -NoProfile -NonInteractive -Command "$gh`ntry { & '$command' -Repository sample-org/sample -Version 1.0.0 -Commit $tested -Path '$clone' -DevWorkflowsHome '$testHome' -WhatIf } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }; exit `$LASTEXITCODE" 2>&1) -join "`n" }

        try {
            $env:RELEASE_RECORD = & $record $digest
            # Without the remote's branches, the command's fetch updates refs, which runs a hook the clone configures.
            foreach ($branch in 'main', 'candidate', 'dev') {
                $null = Invoke-TestGit -Path $clone -Arguments 'update-ref', '-d', "refs/remotes/origin/$branch"
            }

            $ranHooks = Enable-TestHook -Path $clone
            $described = & $release
            $describedCode = $LASTEXITCODE
            $hooks = Disable-TestHook -Path $clone -Ran $ranHooks

            if (-not $hooks.Works) { "the case's hooks didn't run for the clone's own git" }
            elseif ($hooks.Ran) { "the release command ran the clone's hooks: $($hooks.Ran -join ', ')" }

            if ($describedCode -ne 0) { "the tested commit's release failed: $described" }
            else {
                foreach ($check in 'Candidate', 'Gate', 'Record', 'Version', 'Changelog') {
                    if ($described -notmatch "holds\s+$check") { "the release didn't hold its $check check: $described" }
                }
            }

            if ($described -notmatch "What if: .*Push ${tested}:refs/heads/main and refs/tags/v1\.0\.0 in one atomic push") { "the release didn't describe pushing main and the tag at the tested commit: $described" }
            if ($described -notmatch "holds\s+Record\s+Run 21's record names $tested, 1\.0\.0 and each of the 3 files of the packages the run holds, by digest") { "the record's files weren't counted: $described" }
            if ($described -match $later) { "the release reached for dev's later commit: $described" }

            $env:RELEASE_RECORD = & $record ('0' * 64)
            $differs = & $release
            if ($LASTEXITCODE -eq 0 -or $differs -notmatch 'FAILS\s+Record\s+Sample\.1\.0\.0\.nupkg differs from the digest the record names') { "a package that differs from the record wasn't refused: $differs" }

            $env:RELEASE_RECORD = ''
            $unrecorded = & $release
            if ($LASTEXITCODE -eq 0 -or $unrecorded -notmatch 'FAILS\s+Record\s+run 21 keeps no gate record') { "a run without a record wasn't refused: $unrecorded" }

            $env:RELEASE_RECORD = & $record $digest
            $env:RELEASE_FEED = '0.9.0,1.0.0'
            $published = & $release
            if ($LASTEXITCODE -eq 0 -or $published -notmatch 'FAILS\s+Version\s+NuGet already holds Sample 1\.0\.0') { "a version the feed already held wasn't refused: $published" }

            # candidate moves on to dev's later commit, which the consumers didn't test.
            $env:RELEASE_FEED = '0.9.0'
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:candidate'
            $moved = & $release
            if ($LASTEXITCODE -eq 0 -or $moved -notmatch "FAILS\s+Candidate\s+candidate has moved to $later, off $tested") { "a release once candidate moved off the tested commit wasn't refused: $moved" }
            if ($moved -match 'What if: .*Push') { 'a refused release described a push' }
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value))
            }
        }
    }

    'a release holds its release workflow to the template of the release the commit follows, and its packages to a destination of their ecosystem' = {
        # A remote whose address names github.com, main at the project's first commit, and the checkouts of this
        # release, which holds the template, and of 1.0.0-rc.2, from before it.
        $directory = Join-Path $scratch 'template-release' 'github.com' 'sample-org'
        $remote = (Join-Path $directory 'sample.git').Replace('\', '/')
        $clone = Join-Path $scratch 'template-release' 'clone'
        $null = New-Item -ItemType Directory -Force -Path $remote, $clone
        $null = Invoke-TestGit -Path $remote -Arguments 'init', '--quiet', '--bare', '--initial-branch=main'
        $null = Invoke-TestGit -Path $clone -Arguments 'init', '--quiet', '--initial-branch=dev'
        $null = Invoke-TestGit -Path $clone -Arguments 'remote', 'add', 'origin', $remote
        $null = New-TestCommit -Path $clone -Name 'first'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:main'
        $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
        $releaseCommit = New-TestReleaseCheckout -Version $version -Template
        $null = New-TestReleaseCheckout -Version 1.0.0-rc.2
        $template = [System.IO.File]::ReadAllText((Join-Path $root 'templates' 'release.yml'))
        $values = '"release": { "gateWorkflow": "ci.yml", "versionCommand": "1", "runner": "ubuntu-24.04", "packagesArtifact": "packages", "name": "Sample", "environment": "release", "nugetUser": "sample-owner" }'
        [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.0.0```n`n*December 5, 2026*`n`n- A change.`n")
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.github' 'workflows'), (Join-Path $clone '.claude')

        # The package the full gate built at 1.0.0, a NuGet package of one manifest.
        $built = Join-Path $scratch 'template-release' 'built'
        $null = New-Item -ItemType Directory -Force -Path $built
        $package = Join-Path $built 'Sample.1.0.0.nupkg'
        $archive = [System.IO.Compression.ZipFile]::Open($package, [System.IO.Compression.ZipArchiveMode]::Create)

        try {
            $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('Sample.nuspec').Open())
            $writer.Write('<?xml version="1.0"?><package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd"><metadata><id>Sample</id><version>1.0.0</version></metadata></package>')
            $writer.Dispose()
        }
        finally {
            $archive.Dispose()
        }

        # GitHub and the feeds: the release 0.9.0, and the full gate passed on a push of candidate at RELEASE_TESTED,
        # keeping the package and its record.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    if ($path -like '*/git/matching-refs/tags') { 'refs/tags/v0.9.0'; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=candidate*' -and $path -like "*head_sha=$env:RELEASE_TESTED*") { '{"workflow_runs":[{"id":21,"head_sha":"' + $env:RELEASE_TESTED + '","status":"completed","conclusion":"success"}]}'; return }
    if ($path -like '*/actions/runs/21/artifacts?name=*') { '{"artifacts":[{"name":"' + ($path -replace '^.*name=([^&]+).*$', '$1') + '","expired":false}]}'; return }
    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
        $directory = $args[$args.IndexOf('--dir') + 1]
        $null = New-Item -ItemType Directory -Force -Path $directory -WhatIf:$false
        if ($args[$args.IndexOf('--name') + 1] -ceq 'packages') { Copy-Item -LiteralPath $env:RELEASE_PACKAGE -Destination $directory -WhatIf:$false }
        else { [System.IO.File]::WriteAllText((Join-Path $directory 'gate-record.json'), '{ "commit": "' + $env:RELEASE_TESTED + '", "version": "1.0.0", "packages": [{ "name": "Sample.1.0.0.nupkg", "sha256": "' + $env:RELEASE_DIGEST + '" }] }') }
        return
    }
    '{"workflow_runs":[]}'
}
function global:Invoke-RestMethod { [pscustomobject]@{ versions = @('0.9.0') } }
'@
        $command = Join-Path $root 'commands' 'New-Release.ps1'
        $saved = @{ RELEASE_TESTED = $env:RELEASE_TESTED; RELEASE_PACKAGE = $env:RELEASE_PACKAGE; RELEASE_DIGEST = $env:RELEASE_DIGEST }
        $env:RELEASE_PACKAGE = $package
        $env:RELEASE_DIGEST = (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash.ToLowerInvariant()

        # The candidate commit of a dev-workflows.json, the release its .claude/dev-workflows.json names, where it names
        # one, and its release workflow, the one the template renders unless given, and the release command's lines for
        # the release workflow and the destinations.
        $release = {
            param([string] $Project, [string] $Followed, [string] $Workflow = '')
            [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), $Project)
            $record = Join-Path $clone '.claude' 'dev-workflows.json'
            if ($Followed) { [System.IO.File]::WriteAllText($record, "{ `"release`": `"$Followed`" }`n") } elseif (Test-Path -LiteralPath $record) { Remove-Item -LiteralPath $record }
            if (-not $Workflow) { $Workflow = Get-ReleaseWorkflowText -Template $template -Project (ConvertFrom-ProjectFile -Text $Project -Repository sample-org/sample) -Version $version -Commit $releaseCommit }
            [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'release.yml'), $Workflow)
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--all'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '--allow-empty', '-m', 'chore: release 1.0.0'
            $env:RELEASE_TESTED = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', '--force', 'origin', 'dev', 'dev:candidate'
            $output = @(& $pwsh -NoProfile -NonInteractive -Command "$gh`ntry { & '$command' -Repository sample-org/sample -Version 1.0.0 -Commit $env:RELEASE_TESTED -Path '$clone' -DevWorkflowsHome '$testHome' -WhatIf } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }; exit `$LASTEXITCODE" 2>&1 | ForEach-Object { "$_" })
            $lines = @($output | ForEach-Object { if ($_ -match '^\s+(holds|FAILS)\s+(Release workflow|Destinations)\s+(.*)$') { "$($Matches[2]) $($Matches[1]) $($Matches[3].Trim())" } })
            if ($lines.Count -gt 0) { $lines -join ' | ' } else { "no line for the release workflow in: $($output -join ' / ')" }
        }
        $rendered = Get-ReleaseWorkflowText -Template $template -Project (ConvertFrom-ProjectFile -Text "{ $values }" -Repository sample-org/sample) -Version $version -Commit $releaseCommit
        $line = @($rendered.Split("`n")).IndexOf('      - id: check') + 1
        $destinations = "Destinations holds The publishing configuration lists a destination for each package's ecosystem"
        $expected = [ordered]@{}

        try {
            $expected['the rendered workflow'] = @((& $release "{ $values }" $version), "Release workflow holds release.yml is Dev-Workflows v$version's release workflow template, rendered from dev-workflows.json | $destinations")
            $expected['a workflow with a step of its own'] = @((& $release "{ $values }" $version $rendered.Replace('      - id: check', "      - run: echo`n      - id: check")), "Release workflow FAILS line $line of the release workflow reads ``      - run: echo``, where Dev-Workflows v$version's release workflow template gives ``      - id: check``; the install command writes the file from the template | $destinations")
            $handWritten = "jobs:`n  release:`n    steps:`n      - uses: ./actions/release-check`n        with:`n          gate-workflow: ci.yml`n          packages-artifact: packages`n"
            $expected['a release from before the template'] = @((& $release '{}' '1.0.0-rc.2' $handWritten), "Release workflow holds The commit follows Dev-Workflows v1.0.0-rc.2, from before the release workflow template, whose own rules hold the release workflow | $destinations")
            # The next major release, which the home never holds beside the version the checkout declares.
            $unheld = "$([int] $version.Split('.')[0] + 1).0.0"
            $expected['a release the home holds no checkout of'] = @((& $release "{ $values }" $unheld), "Release workflow FAILS Dev-Workflows v$unheld, which the commit follows, has no checkout of its tag at $(Join-Path $testHome "v$unheld"), where its release workflow template is read | $destinations")
            $expected['no release the commit follows'] = @((& $release "{ $values }" ''), "Release workflow FAILS the commit's .claude/dev-workflows.json records no Dev-Workflows release, whose release workflow template the release workflow is held to | $destinations")
            $refusal = "sample-org/sample's dev-workflows.json sets packageVersioning, which Dev-Workflows $version doesn't take"
            $expected['a removed setting'] = @((& $release "{ `"packageVersioning`": `"individual`", $values }" $version), "Release workflow FAILS dev-workflows.json can't be read: $refusal`: every project's packages carry versions of their own. Remove packageVersioning from the file.")
            $expected['packages of an ecosystem the configuration lists no destination for'] = @((& $release "{ `"publishing`": { `"npm`": [`"https://registry.npmjs.org/`"] }, $values }" $version), "Release workflow holds release.yml is Dev-Workflows v$version's release workflow template, rendered from dev-workflows.json | Destinations FAILS the publishing configuration lists no NuGet destination, and the release holds Sample 1.0.0")

            foreach ($name in $expected.Keys) {
                $actual, $wanted = $expected[$name]
                if ($actual -cne $wanted) { "$name, the release read: $actual" }
            }
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value))
            }
        }
    }

    'a release with packages is held to the baseline its release manifest records, and one that publishes none says so' = {
        # A remote whose address names github.com: main at the project's first commit, and candidate at the release's
        # commit, whose release workflow names the full gate's packages artifact.
        $directory = Join-Path $scratch 'individual-release' 'github.com' 'sample-org'
        $remote = (Join-Path $directory 'sample.git').Replace('\', '/')
        $clone = Join-Path $scratch 'individual-release' 'clone'
        $null = New-Item -ItemType Directory -Force -Path $remote, $clone
        $null = Invoke-TestGit -Path $remote -Arguments 'init', '--quiet', '--bare', '--initial-branch=main'
        $null = Invoke-TestGit -Path $clone -Arguments 'init', '--quiet', '--initial-branch=dev'
        $null = Invoke-TestGit -Path $clone -Arguments 'remote', 'add', 'origin', $remote
        $null = New-TestCommit -Path $clone -Name 'first'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:main'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.github' 'workflows')
        [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'release.yml'), "jobs:`n  release:`n    steps:`n      - uses: ./actions/release-check`n        with:`n          gate-workflow: ci.yml`n          packages-artifact: packages`n")
        [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.1.0```n`n*December 18, 2026*`n`n- A change.`n")
        [System.IO.File]::WriteAllText((Join-Path $clone 'dev-workflows.json'), "{}`n")
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.claude')
        [System.IO.File]::WriteAllText((Join-Path $clone '.claude' 'dev-workflows.json'), "{ `"release`": `"1.0.0-rc.2`" }`n")
        $null = New-TestReleaseCheckout -Version 1.0.0-rc.2
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/release.yml', 'CHANGELOG.md', 'dev-workflows.json', '.claude/dev-workflows.json'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.1.0'
        $tested = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev:candidate', 'dev'

        # The release before, 1.0.0, as its GitHub release holds it: its release manifest and their digests.
        $manifestOf = {
            param([string] $Version, [string] $Commit, [object] $Baseline, [string] $Listed = $Version)
            $packages = [ordered]@{ Sample = $Listed }
            $fields = [ordered]@{ manifest = 1; repository = 'sample-org/sample'; version = $Version; commit = $Commit; baseline = $Baseline; packages = $packages }
            $fields['fingerprints'] = [ordered]@{ algorithm = 1; packages = [ordered]@{ Sample = "sha256:$('a' * 64)" } }
            ($fields | ConvertTo-Json -Depth 5) + "`n"
        }
        $releaseOf = {
            param([string] $Name, [string] $Commit)
            $folder = Join-Path $scratch 'individual-release' $Name
            $null = New-Item -ItemType Directory -Force -Path $folder
            [System.IO.File]::WriteAllText((Join-Path $folder 'release-manifest.json'), (& $manifestOf '1.0.0' $Commit $null))
            New-DigestFile -Directory $folder -Path (Join-Path $folder 'SHA256SUMS')
            $folder
        }
        $before = & $releaseOf 'v1.0.0' ('b' * 40)
        $digestOf = { param([string] $Folder) "sha256:$((Get-FileHash -LiteralPath (Join-Path $Folder 'release-manifest.json') -Algorithm SHA256).Hash.ToLowerInvariant())" }
        $baselineDigest = & $digestOf $before

        # The full gate's packages: Sample at 1.1.0, or with -Carried none, as Sample is carried forward at 1.0.0, beside
        # the release manifest decided against the baseline it's given, or none, and the gate's record of them.
        $packagesOf = {
            param([string] $Name, [object] $Baseline, [switch] $NoManifest, [switch] $Carried)
            $folder = Join-Path $scratch 'individual-release' $Name
            $null = New-Item -ItemType Directory -Force -Path $folder

            if ($Carried) {
                [System.IO.File]::WriteAllText((Join-Path $folder 'release-manifest.json'), (& $manifestOf '1.1.0' $tested $Baseline '1.0.0'))
                return $folder
            }

            $archive = [System.IO.Compression.ZipFile]::Open((Join-Path $folder 'Sample.1.1.0.nupkg'), [System.IO.Compression.ZipArchiveMode]::Create)

            try {
                $writer = [System.IO.StreamWriter]::new($archive.CreateEntry('Sample.nuspec').Open())
                $writer.Write('<?xml version="1.0"?><package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd"><metadata><id>Sample</id><version>1.1.0</version></metadata></package>')
                $writer.Dispose()
            }
            finally {
                $archive.Dispose()
            }

            if (-not $NoManifest) { [System.IO.File]::WriteAllText((Join-Path $folder 'release-manifest.json'), (& $manifestOf '1.1.0' $tested $Baseline)) }
            $folder
        }

        # GitHub and NuGet, as a PowerShell of its own reads them: the release 1.0.0, holding what RELEASE_BEFORE holds,
        # the full gate passed on a push of candidate at the tested commit, keeping the packages RELEASE_PACKAGES holds,
        # unless RELEASE_ARTIFACTS is 'none', and the record RELEASE_RECORD holds, and NuGet holding Sample 1.0.0 alone.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    $path = "$($args[1])"
    $after = { param([object[]] $List, [string] $Name) $List[[array]::IndexOf($List, $Name) + 1] }
    if ($path -like '*/git/matching-refs/tags') { 'refs/tags/v1.0.0'; return }
    if ($path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=candidate*' -and $path -like "*head_sha=$env:RELEASE_TESTED*") { '{"workflow_runs":[{"id":21,"head_sha":"' + $env:RELEASE_TESTED + '","status":"completed","conclusion":"success"}]}'; return }
    if ($path -match '/actions/runs/21/artifacts\?name=([^&]+)') { if ($env:RELEASE_ARTIFACTS -ceq 'none') { '{"artifacts":[]}' } else { '{"artifacts":[{"name":"' + [uri]::UnescapeDataString($Matches[1]) + '","expired":false}]}' }; return }
    if ($path -like '*/releases/tags/v1.0.0') { '{"assets":[' + (@(Get-ChildItem -LiteralPath $env:RELEASE_BEFORE -File | ForEach-Object { '{"name":"' + $_.Name + '","state":"uploaded"}' }) -join ',') + ']}'; return }
    if ($path -like '*/releases/tags/*') { $global:LASTEXITCODE = 1; 'gh: Not Found (HTTP 404)'; return }
    if ($args[0] -ceq 'run' -and $args[1] -ceq 'download') {
        $directory = & $after $args '--dir'
        $null = New-Item -ItemType Directory -Force -Path $directory -WhatIf:$false
        if ((& $after $args '--name') -ceq 'packages') { Copy-Item -Path (Join-Path $env:RELEASE_PACKAGES '*') -Destination $directory -WhatIf:$false }
        else { [System.IO.File]::WriteAllText((Join-Path $directory 'gate-record.json'), $env:RELEASE_RECORD) }
        return
    }
    if ($args[0] -ceq 'release' -and $args[1] -ceq 'download' -and $args[2] -ceq 'v1.0.0') {
        $directory = & $after $args '--dir'
        $patterns = @(for ($index = 0; $index -lt $args.Count; $index++) { if ($args[$index] -ceq '--pattern') { $args[$index + 1] } })
        $null = New-Item -ItemType Directory -Force -Path $directory -WhatIf:$false
        foreach ($pattern in $patterns) { Copy-Item -Path (Join-Path $env:RELEASE_BEFORE $pattern) -Destination $directory -Force -WhatIf:$false }
        return
    }
    $global:LASTEXITCODE = 1
    "the stand-in has no answer for gh $($args -join ' ')"
}
function global:Invoke-RestMethod { [pscustomobject]@{ versions = @('1.0.0') } }
'@
        $command = Join-Path $root 'commands' 'New-Release.ps1'
        $names = 'RELEASE_TESTED', 'RELEASE_PACKAGES', 'RELEASE_RECORD', 'RELEASE_BEFORE', 'RELEASE_ARTIFACTS'
        $saved = @{}
        foreach ($name in $names) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
        # The release, described, given the packages a folder holds: its exit code, its Baseline line, and whether it
        # described pushing the tag.
        $release = {
            param([string] $Packages, [string] $Version = '1.1.0')
            $env:RELEASE_PACKAGES = $Packages
            $env:RELEASE_RECORD = New-GateRecord -Commit $tested -Version $Version -PackagesDirectory $Packages | ConvertTo-Json -Depth 5
            $output = @(& $pwsh -NoProfile -NonInteractive -Command "$gh`ntry { & '$command' -Repository sample-org/sample -Version $Version -Commit $tested -Path '$clone' -DevWorkflowsHome '$testHome' -WhatIf } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }; exit `$LASTEXITCODE" 2>&1 | ForEach-Object { "$_" })
            $code = $LASTEXITCODE
            $line = @($output | Where-Object { $_ -match '^\s+(holds|FAILS)\s+Baseline ' } | ForEach-Object { $_.Trim() -replace '^(holds|FAILS)\s+Baseline\s+', '$1 Baseline ' })
            [pscustomobject]@{
                Code   = $code
                Line   = $(if ($line.Count -le 1) { "$line" } else { "$($line.Count) Baseline lines in: $($output -join "`n")" })
                Pushes = [bool]($output -match 'What if: .*Push')
                Output = $output -join "`n"
            }
        }

        try {
            $env:RELEASE_TESTED = $tested
            $env:RELEASE_BEFORE = $before
            $decided = & $packagesOf 'packages' ([ordered]@{ version = '1.0.0'; manifest = $baselineDigest })
            $result = & $release $decided
            if ($result.Code -ne 0 -or $result.Line -cne "holds Baseline 1.1.0's release manifest was decided against 1.0.0, its baseline still" -or -not $result.Pushes) { "the release decided against its baseline ended with $($result.Code), and read: $($result.Output)" }

            # A candidate that changes no package publishes none, and the release command names it.
            $result = & $release (& $packagesOf 'carried' ([ordered]@{ version = '1.0.0'; manifest = $baselineDigest }) -Carried)
            if ($result.Code -ne 0 -or $result.Line -cne "holds Baseline 1.1.0's release manifest was decided against 1.0.0, its baseline still; 1.1.0 publishes no package, and carries every package it lists forward" -or -not $result.Pushes) { "the release that publishes no package ended with $($result.Code), and read: $($result.Output)" }

            # Each release refused, with its Baseline line.
            $rerun = "so the candidate's gate runs again to decide against it"
            $replaced = & $releaseOf 'v1.0.0-replaced' ('d' * 40)
            $replacedDigest = & $digestOf $replaced
            $refusals = [ordered]@{}
            $env:RELEASE_BEFORE = $replaced
            $refusals['a baseline whose release manifest was replaced'] = @((& $release $decided), "FAILS Baseline 1.1.0's release manifest was decided against 1.0.0, whose release manifest is $baselineDigest, where its baseline is now 1.0.0, whose release manifest is $replacedDigest, $rerun")
            $env:RELEASE_BEFORE = $before
            $refusals['a release manifest decided where no release was below it'] = @((& $release (& $packagesOf 'decided-against-none' $null)), "FAILS Baseline 1.1.0's release manifest was decided against no release, where its baseline is now 1.0.0, whose release manifest is $baselineDigest, $rerun")
            $refusals['no release manifest beside the packages'] = @((& $release (& $packagesOf 'no-manifest' $null -NoManifest)), "FAILS Baseline the release manifest is read from the full-gate run's packages, which hold none. The full gate writes it where each pack job runs actions/comparison-pass and packs through its module, and the job that gathers the packages runs actions/release-manifest")
            $malformed = & $packagesOf 'malformed' ([ordered]@{ version = '1.0.0'; manifest = 'none' })
            $refusals['a release manifest whose baseline is malformed'] = @((& $release $malformed), "FAILS Baseline the release manifest beside the packages records the baseline {`"version`":`"1.0.0`",`"manifest`":`"none`"}, where a baseline is a release below 1.1.0 that isn't an alpha, as its version and its release manifest's digest, sha256: and 64 hexadecimal digits, or null where that release holds none")

            $env:RELEASE_ARTIFACTS = 'none'
            $refusals['a full-gate run whose packages weren''t read'] = @((& $release $decided), "FAILS Baseline the release manifest is read from the full-gate run's packages, which weren't read")
            $env:RELEASE_ARTIFACTS = ''

            foreach ($name in $refusals.Keys) {
                $result, $expected = $refusals[$name]
                if ($result.Code -eq 0 -or $result.Line -cne $expected -or $result.Pushes) { "$name, the release ended with $($result.Code), read: $($result.Line), and described a push: $($result.Pushes)" }
            }

            # An alpha's release is its tag alone, whose full gate writes no release manifest.
            $result = & $release (& $packagesOf 'alpha' $null -NoManifest) '1.1.0-alpha.1'
            if ($result.Line -cne 'holds Baseline 1.1.0-alpha.1 is an alpha, whose release is its tag alone, so it has no release manifest') { "an alpha's release read: $($result.Output)" }
        }
        finally {
            foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value)) }
        }
    }

    'a first candidate creates candidate at dev''s tip where the remote has none and opens no pull request, a cut one moves only to the dev tip selected, a released one moves freely, and none runs the clone''s hooks' = {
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

        # GitHub, as a PowerShell of its own reads it: the full gate passed on candidate at the commit CANDIDATE_PASSED
        # names, each call recorded in CANDIDATE_CALLS.
        $gh = @'
function global:gh {
    $global:LASTEXITCODE = 0
    [System.IO.File]::AppendAllText($env:CANDIDATE_CALLS, "$($args -join ' ')`n")
    $path = "$($args[1])"
    if ($env:CANDIDATE_PASSED -and $path -like '*/actions/workflows/ci.yml/runs*' -and $path -like '*branch=candidate*' -and $path -like "*head_sha=$env:CANDIDATE_PASSED*") { '{"workflow_runs":[{"id":21,"head_sha":"' + $env:CANDIDATE_PASSED + '","status":"completed","conclusion":"success"}]}'; return }
    '{"workflow_runs":[]}'
}
'@
        $command = Join-Path $root 'commands' 'New-Candidate.ps1'
        $saved = @{ CANDIDATE_CALLS = $env:CANDIDATE_CALLS; CANDIDATE_PASSED = $env:CANDIDATE_PASSED }
        $env:CANDIDATE_CALLS = Join-Path $scratch 'first-candidate' 'calls.log'
        $env:CANDIDATE_PASSED = ''
        [System.IO.File]::WriteAllText($env:CANDIDATE_CALLS, '')
        # A refusal is written as its message alone, which the console would wrap to its width and color.
        $candidate = { param([string] $Version, [string] $Switches) (& $pwsh -NoProfile -NonInteractive -Command "$gh`ntry { & '$command' -Repository sample-org/sample -Version $Version -Path '$clone' -Date 2026-12-05 $Switches } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }; exit `$LASTEXITCODE" 2>&1) -join "`n" }
        $remoteCandidate = { (& git -C $remote rev-parse --verify --quiet refs/heads/candidate) -join '' }

        try {
            $described = & $candidate '1.0.0-preview.1' '-WhatIf'
            $describedCode = $LASTEXITCODE

            if ($describedCode -ne 0) { "a described first candidate failed: $described" }
            elseif ($described -notmatch 'What if: .*Date the entry for 1\.0\.0-preview\.1' -or $described -notmatch 'What if: .*Push dev and candidate at [0-9a-f]{40} in one atomic push') { "a described first candidate didn't describe dating the entry and creating candidate: $described" }
            if (& $remoteCandidate) { 'a described first candidate created candidate' }

            # A relative path is read from PowerShell's location, which the process's own directory isn't.
            $elsewhere = Join-Path $scratch 'first-candidate' 'elsewhere'
            $null = New-Item -ItemType Directory -Path $elsewhere
            $relative = (& $pwsh -NoProfile -NonInteractive -Command "$gh`n[Environment]::CurrentDirectory = '$elsewhere'`nSet-Location -LiteralPath '$clone'`ntry { & '$command' -Repository sample-org/sample -Version 1.0.0-preview.1 -Path . -Date 2026-12-05 -WhatIf } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }; exit `$LASTEXITCODE" 2>&1) -join "`n"
            if ($LASTEXITCODE -ne 0 -or $relative -notmatch 'What if: .*Date the entry for 1\.0\.0-preview\.1') { "a clone given relative to PowerShell's location wasn't read there: $relative" }

            # The entry dated as the command dates it, in a commit of the case's own, which the command would sign.
            [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.0.0-preview.1```n`n*December 5, 2026*`n`n- A change.`n")
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.0.0-preview.1', '--', 'CHANGELOG.md'
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'
            $dev = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'

            $ranHooks = Enable-TestHook -Path $clone
            $moved = & $candidate '1.0.0-preview.1' ''
            $movedCode = $LASTEXITCODE
            $hooks = Disable-TestHook -Path $clone -Ran $ranHooks

            if (-not $hooks.Works) { "the case's hooks didn't run for the clone's own git" }
            elseif ($hooks.Ran) { "the candidate command ran the clone's hooks: $($hooks.Ran -join ', ')" }

            if ($movedCode -ne 0) { "a first candidate failed: $moved" }
            elseif ((& $remoteCandidate) -cne $dev) { "a first candidate left the remote's candidate at '$(& $remoteCandidate)', where dev is at ${dev}: $moved" }
            elseif ($moved -notmatch "candidate is at $dev" -or $moved -notmatch 'Run this again once ci\.yml has passed on candidate at [0-9a-f]{40}, and the known consumers test that commit') { "a first candidate didn't say it waits for the gate: $moved" }

            $env:CANDIDATE_PASSED = $dev
            $passed = & $candidate '1.0.0-preview.1' ''

            if ($LASTEXITCODE -ne 0 -or $passed -notmatch "ci\.yml passed on it\. Once the known consumers have tested $dev, release it with New-Release\.ps1 -Version 1\.0\.0-preview\.1 -Commit $dev") { "a candidate whose gate passed didn't name its release: $passed" }
            if ((Get-Content -LiteralPath $env:CANDIDATE_CALLS) -match '^pr ') { "the candidate command called gh pr: $((Get-Content -LiteralPath $env:CANDIDATE_CALLS) -join ' | ')" }

            # A fix lands on dev while the consumers test the candidate.
            [System.IO.File]::WriteAllText((Join-Path $clone 'fix.txt'), "A fix.`n")
            $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', 'fix.txt'
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'fix: a fix'
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'
            $fixed = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'

            $listed = & $candidate '1.0.0-preview.1' ''
            if ($LASTEXITCODE -eq 0 -or $listed -notmatch "Refused: candidate is at $dev, cut for its consumers' tests, and dev has moved to $fixed since" -or $listed -notmatch 'fix: a fix' -or $listed -notmatch "-Replace $fixed") { "a cut candidate under a moved dev wasn't held for a selection, listing what landed: $listed" }
            if ((& $remoteCandidate) -cne $dev) { 'a cut candidate moved without a selection' }

            $other = & $candidate '1.0.0-preview.1' "-Replace $('a' * 40)"
            if ($LASTEXITCODE -eq 0 -or $other -notmatch "dev's tip is $fixed, not a{40}, the commit selected") { "a selection other than dev's tip wasn't refused: $other" }

            $replaced = & $candidate '1.0.0-preview.1' "-Replace $fixed"
            if ($LASTEXITCODE -ne 0 -or (& $remoteCandidate) -cne $fixed) { "a candidate replaced by dev's selected tip didn't move from $dev to ${fixed}: $replaced" }

            # The release moves main to the candidate, and the next release finds candidate released, and moves it.
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', "$($fixed):refs/heads/main"
            [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "# Changelog`n`n## ``1.0.0-preview.2```n`n*December 6, 2026*`n`n- Another change.`n`n## ``1.0.0-preview.1```n`n*December 5, 2026*`n`n- A change.`n")
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'chore: release 1.0.0-preview.2', '--', 'CHANGELOG.md'
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'
            $next = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $env:CANDIDATE_PASSED = ''
            $later = & $candidate '1.0.0-preview.2' ''

            if ($LASTEXITCODE -ne 0 -or (& $remoteCandidate) -cne $next) { "a later candidate didn't move candidate from $fixed to ${next}: $later" }
        }
        finally {
            foreach ($name in $saved.Keys) {
                [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value))
            }
        }
    }

    'a candidate''s dated entry is committed only once the documents check passes it: one it refuses dated, or whose commit fails, is restored with nothing committed or pushed, a sound one is signed and pushed with candidate, and neither runs the clone''s hooks' = {
        # A remote whose address names github.com, with main and dev and no candidate, and a clone that signs its commits
        # with an SSH key of the case's own.
        $directory = Join-Path $scratch 'dated-candidate' 'github.com' 'sample-org'
        $remote = (Join-Path $directory 'sample.git').Replace('\', '/')
        $clone = Join-Path $scratch 'dated-candidate' 'clone'
        $key = Join-Path $scratch 'dated-candidate' 'signing' 'key'
        $null = New-Item -ItemType Directory -Force -Path $remote, $clone, (Split-Path -Parent $key)
        $null = Invoke-TestGit -Path $remote -Arguments 'init', '--quiet', '--bare', '--initial-branch=main'
        $null = Invoke-TestGit -Path $clone -Arguments 'init', '--quiet', '--initial-branch=dev'
        $null = Invoke-TestGit -Path $clone -Arguments 'remote', 'add', 'origin', $remote
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $clone '.github' 'workflows'), (Join-Path $clone 'docs')
        # The roadmap names no release, so every dated entry is published, and a published entry closes with its Work:
        # the unreleased entry passes the documents check, and the same entry dated doesn't.
        [System.IO.File]::WriteAllText((Join-Path $clone 'docs' 'roadmap.md'), "# Roadmap`n`n## Progress`n`n**[On dev](#on-dev)** ``1.0.0-preview.1```n")
        $heading = "# Changelog`n`n[Roadmap](docs/roadmap.md) · [Decisions](docs/decisions.md)`n`n## ``1.0.0-preview.1```n`n*Unreleased*`n`n"
        [System.IO.File]::WriteAllText((Join-Path $clone 'CHANGELOG.md'), "$heading### Added features`n`n- **A change** does what it does.`n")
        [System.IO.File]::WriteAllText((Join-Path $clone '.github' 'workflows' 'release.yml'), "jobs:`n  release:`n    steps:`n      - uses: ./actions/release-check`n        with:`n          gate-workflow: ci.yml`n")
        $null = Invoke-TestGit -Path $clone -Arguments 'add', '--', '.github/workflows/release.yml', 'docs/roadmap.md', 'CHANGELOG.md'
        $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'first'
        $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev', 'dev:main'
        $gh = "function global:gh { `$global:LASTEXITCODE = 0; '{`"workflow_runs`":[]}' }"
        $command = Join-Path $root 'commands' 'New-Candidate.ps1'
        $candidate = { (& $pwsh -NoProfile -NonInteractive -Command "$gh`ntry { & '$command' -Repository sample-org/sample -Version 1.0.0-preview.1 -Path '$clone' -Date 2026-12-05 } catch { 'Refused: ' + `$_.Exception.Message; exit 1 }; exit `$LASTEXITCODE" 2>&1) -join "`n" }
        $remoteCandidate = { (& git -C $remote rev-parse --verify --quiet refs/heads/candidate) -join '' }

        try {
            # An entry the documents check passes unreleased and refuses dated, since dating publishes it.
            $before = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $original = [System.IO.File]::ReadAllText((Join-Path $clone 'CHANGELOG.md'))
            $ranHooks = Enable-TestHook -Path $clone
            $refused = & $candidate
            $refusedCode = $LASTEXITCODE
            $hooks = Disable-TestHook -Path $clone -Ran $ranHooks

            if (-not $hooks.Works) { "the case's hooks didn't run for the clone's own git" }
            elseif ($hooks.Ran) { "the candidate command ran the clone's hooks as it checked the dated entry: $($hooks.Ran -join ', ')" }
            if ($refusedCode -eq 0 -or -not $refused.Contains("Refused: The documents check refuses CHANGELOG.md with its entry for 1.0.0-preview.1 dated, so it's restored, and nothing was committed or pushed:") -or -not $refused.Contains("CHANGELOG.md:5's entry for 1.0.0-preview.1 is published and gives no ### Work")) { "an entry the documents check refuses dated was answered with: $refused" }
            if ([System.IO.File]::ReadAllText((Join-Path $clone 'CHANGELOG.md')) -cne $original -or (Invoke-TestGit -Path $clone -Arguments 'status', '--porcelain')) { 'the refused entry left the changelog changed' }
            if ((Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD') -cne $before -or (& $remoteCandidate) -or (Invoke-TestGit -Path $remote -Arguments 'rev-parse', 'dev') -cne $before) { 'the refused entry committed or pushed something' }

            # A sound entry, once the roadmap says no release is published yet, whose commit fails, signed with a key that
            # isn't there.
            [System.IO.File]::WriteAllText((Join-Path $clone 'docs' 'roadmap.md'), "# Roadmap`n`n## Progress`n`n**Latest release** No release yet · **[On dev](#on-dev)** ``1.0.0-preview.1```n")
            $null = Invoke-TestGit -Path $clone -Arguments 'commit', '--quiet', '-m', 'docs: say no release is published yet', '--', 'docs/roadmap.md'
            $null = Invoke-TestGit -Path $clone -Arguments 'push', '--quiet', 'origin', 'dev'
            $before = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'
            $original = [System.IO.File]::ReadAllText((Join-Path $clone 'CHANGELOG.md'))
            $null = Invoke-TestGit -Path $clone -Arguments 'config', 'gpg.format', 'ssh'
            $null = Invoke-TestGit -Path $clone -Arguments 'config', 'user.signingkey', $key.Replace('\', '/')
            $unsigned = & $candidate
            if ($LASTEXITCODE -eq 0 -or -not $unsigned.Contains('Refused: Committing the dated entry failed, so CHANGELOG.md is restored, and nothing was committed or pushed:')) { "a dated entry whose commit failed was answered with: $unsigned" }
            if ([System.IO.File]::ReadAllText((Join-Path $clone 'CHANGELOG.md')) -cne $original -or (Invoke-TestGit -Path $clone -Arguments 'status', '--porcelain')) { 'the failed commit left the changelog changed' }
            if ((Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD') -cne $before -or (& $remoteCandidate)) { 'the failed commit committed or pushed something' }

            # The sound entry dated, signed with the key, and pushed with candidate.
            $made = & ssh-keygen -q -t ed25519 -N '' -C 'the case''s signing key' -f $key 2>&1
            if ($LASTEXITCODE -ne 0) { return "ssh-keygen couldn't make the case's signing key: $made" }
            $ranHooks = Enable-TestHook -Path $clone
            $moved = & $candidate
            $movedCode = $LASTEXITCODE
            $hooks = Disable-TestHook -Path $clone -Ran $ranHooks
            $dev = Invoke-TestGit -Path $clone -Arguments 'rev-parse', 'HEAD'

            if ($hooks.Ran) { "the candidate command ran the clone's hooks as it dated a sound entry: $($hooks.Ran -join ', ')" }
            if ($movedCode -ne 0) { "a sound entry was refused: $moved" }
            elseif ((Invoke-TestGit -Path $clone -Arguments 'log', '-1', '--format=%s') -cne 'chore: release 1.0.0-preview.1' -or (Invoke-TestGit -Path $clone -Arguments 'show', 'HEAD:CHANGELOG.md') -notmatch '\*December 5, 2026\*' -or (Invoke-TestGit -Path $clone -Arguments 'cat-file', 'commit', 'HEAD') -notmatch '(?m)^gpgsig ') { "a sound entry wasn't dated in a signed commit of its own: $moved" }
            elseif ((& $remoteCandidate) -cne $dev -or (Invoke-TestGit -Path $remote -Arguments 'rev-parse', 'dev') -cne $dev) { "a sound entry didn't push dev and candidate to ${dev}: $moved" }
        }
        finally {
            Remove-Item -LiteralPath (Split-Path -Parent $key) -Recurse -Force -ErrorAction Ignore
        }
    }

    'a repository whose default isn''t main differs, and -Apply switches it to main before the rulesets, where the repository has a main' = {
        $definitions = @(Get-RulesetDefinition -GateCheck 'Gate')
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
        $parameters = @{ Repository = 'sample-org/sample'; GateCheck = 'Gate' }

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
        $parameters = @{ Repository = 'sample-org/sample'; GateCheck = 'Gate'; Apply = $true }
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

    'the SDK taker''s App bypasses each ruleset that asks dev for a pull request, where -TakerApp names it' = {
        $plain = @(Get-RulesetDefinition -GateCheck 'Gate')
        $taking = @(Get-RulesetDefinition -GateCheck 'Gate' -TakerApp 4242)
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
        $parameters = @{ Repository = 'sample-org/sample'; GateCheck = 'Gate' }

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
        $definitions = @(Get-RulesetDefinition -GateCheck 'CI / gate')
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
        $parameters = @{ Repository = 'sample-org/sample'; GateCheck = 'CI / gate' }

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
        elseif (@(($promotion.Body | ConvertFrom-Json).rules | ForEach-Object { $_.type }) -join ',' -cne 'update') { 'the Promotion ruleset was created with rules other than the update restriction on main' }
        if (($updated -join ',') -cne "PUT $repository/rulesets/2") { "-Apply updated $($updated -join ', ')" }
        if (@($applied.Calls | Where-Object { $_.Call -notlike 'GET *' -and ($_.Call -like 'DELETE *' -or $_.Call -match '/rulesets/(3|4)(\?|$)') }).Count -gt 0) { '-Apply touched a ruleset it doesn''t define, or the organization''s' }

        $described = Invoke-SetRuleset -Responses $responses -Parameters ($parameters + @{ Apply = $true; WhatIf = $true }) -Separately
        $describedWrites = @($described.Calls | Where-Object { $_.Call -notlike 'GET *' })

        if ($describedWrites.Count -gt 0) { "a described -Apply wrote: $($describedWrites.Call -join ', ')" }
        if (-not ($described.Log -match 'What if: .*Create Promotion')) { "a described -Apply didn't describe creating Promotion: $($described.Log -join ' | ')" }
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
    foreach ($name in $gitEnvironment.Keys) { Set-Item -Path "env:$name" -Value $gitEnvironment[$name] }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}
