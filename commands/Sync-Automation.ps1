#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Keeps Dev-Workflows' automation in step with the projects' dev-workflows.json files: the projects' default branches and
rulesets, and the automation repository, and checks that the App's installations reach the projects.

.DESCRIPTION
The maintainer runs it, as an owner of each account the App is installed on, from a released checkout. Each run:

1. Signs in to the App as the maintainer. The first run signs in through GitHub's device flow, which shows a code to
   enter at github.com/login/device, and keeps the token it gets in TokenPath. On Windows the token is protected for
   the user by the system's data protection; elsewhere it's a file only the user can read, as gh keeps its own token
   where no keyring is available. A later run refreshes it, and keeps the token the refresh returns. With -Unattended,
   a run that can't refresh it fails, naming the command to run once to sign in.
2. Reads the App's installations the maintainer can reach, and in each one's account, every repository but an archived
   one, through gh, with the maintainer's own sign-in, and each repository's dev-workflows.json, as Read-ProjectFile
   does.
3. Checks that each installation reaches the repositories whose files enable a job the App runs, the watcher or the
   SDK taker. An installation on all repositories reaches them all. GitHub lets no script add a repository to an
   installation on selected repositories, so each repository such an installation misses fails the run, named with
   the installation's settings page.
4. Holds the default branch and the rulesets of each repository whose file names its checks to the definitions,
   through Set-Rulesets.ps1 -Apply, with the App as the SDK taker's where the file enables sdkTaker. The definitions
   are those of the Dev-Workflows release the repository's .claude/dev-workflows.json records, from that release's
   checkout in DevWorkflowsHome, or this checkout's where it records none. A release missing from DevWorkflowsHome
   leaves the repository as it is, and fails the run, named. The run records this checkout's release and each one a
   repository follows in a pin record of the automation sync, through Set-ReleasePin, so Remove-Leftover keeps their
   checkouts. A run that couldn't list an installation's repositories or read a repository's release keeps the
   releases the record already names.
5. Keeps the automation repository: its workflows are the templates in automation/workflows of the Dev-Workflows commit
   they pin, read from GitHub at that commit and pinned to it; its variable APP_CLIENT_ID holds ClientId; and with
   PrivateKeyPath, its secret APP_PRIVATE_KEY holds the App's private key, checked against the App, and the key's file
   is deleted. The pin is the commit Commit names, or else the one the automation repository's workflows pin, or else,
   on a first run, this checkout's commit. Each has to be on GitHub, where the workflows check it out. A pin the
   workflows hold moves to the newest Dev-Workflows release where that release holds it, so a release deploys the
   automation; a pin past the newest release, as a fix Commit gave, stays.

Each change goes through ShouldProcess, so -WhatIf describes it. -WhatIf still signs in, and keeps the token a refresh
returns, since a refresh spends the token it replaces. A run that finds everything in step changes nothing, and says
so. The run writes what it changed and what failed in last-run.json, beside TokenPath. A file it can't read, a ruleset
that still differs, a step GitHub refused and a missing key each fail the run, named, after the other steps ran.

.PARAMETER Repository
The automation repository, as owner/name, whose workflows run the watcher and the SDK taker.

.PARAMETER ClientId
The App's client ID.

.PARAMETER Commit
The Dev-Workflows commit the automation repository's workflows are to run the watcher's and the taker's scripts from,
which moves the pin, so a fix goes live before its release.

.PARAMETER PrivateKeyPath
The path of a private key of the App, as GitHub downloads it, to keep as the automation repository's secret.

.PARAMETER TokenPath
Where the App's sign-in is kept: ~/.dev-workflows/automation/<client ID>.token unless given.

.PARAMETER Unattended
Fails where the App's sign-in can't be refreshed, rather than signing in through the device flow.

.PARAMETER Register
Registers a daily run of the command, with -Unattended and the same Repository and ClientId, in Windows' Task
Scheduler as the task Dev-Workflows automation, writing its output to sync.log beside TokenPath, before it runs.

.PARAMETER DevWorkflowsHome
The machine's Dev-Workflows home, which holds each release's checkout as a folder named for its tag.

.PARAMETER ApiUri
GitHub's API.

.PARAMETER WebUri
GitHub's web address, where the App's sign-in is made.

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Sync-Automation.ps1 -Repository <owner>/automation -ClientId <client ID> -PrivateKeyPath ~/Downloads/<app>.private-key.pem -Register

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Sync-Automation.ps1 -Repository <owner>/automation -ClientId <client ID> -WhatIf
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+$')] [string] $ClientId,
    [ValidatePattern('^[0-9a-f]{40}$')] [string] $Commit,
    [string] $PrivateKeyPath,
    [string] $TokenPath,
    [switch] $Unattended,
    [switch] $Register,
    [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows'),
    [string] $ApiUri = 'https://api.github.com',
    [string] $WebUri = 'https://github.com'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'modules' 'Dev-Workflows.psd1') -Force
Import-Module (Join-Path $root 'automation' 'taker' 'Taker.psm1') -Force

if (-not $TokenPath) {
    $TokenPath = Join-Path $HOME '.dev-workflows' 'automation' "$ClientId.token"
}

# .NET reads a relative path from the process's directory, so each file is resolved from PowerShell's location.
$TokenPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($TokenPath)

if ($PrivateKeyPath) {
    $PrivateKeyPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($PrivateKeyPath)
}

$command = $PSCmdlet
$folder = Split-Path -Parent $TokenPath
$changes = [System.Collections.Generic.List[string]]::new()
$described = [System.Collections.Generic.List[string]]::new()
$problems = [System.Collections.Generic.List[string]]::new()
$startedAt = [datetimeoffset]::UtcNow
$script:userToken = $null

# Makes a change where ShouldProcess allows it, and records it, or records that -WhatIf described it.
function Invoke-Change {
    param([Parameter(Mandatory)] [string] $Target, [Parameter(Mandatory)] [string] $Action, [Parameter(Mandatory)] [scriptblock] $Change)

    if ($command.ShouldProcess($Target, $Action)) {
        & $Change
        $changes.Add("$Action, on $Target")
    }
    else {
        $described.Add("$Action, on $Target")
    }
}

# Keeps the App's sign-in in TokenPath: on Windows protected for the user, elsewhere readable by the user alone.
function Save-UserToken {
    param([Parameter(Mandatory)] [object] $Answer)

    $kept = if ($Answer.PSObject.Properties['refresh_token'] -and $Answer.refresh_token) { @{ refreshToken = $Answer.refresh_token } } else { @{ accessToken = $Answer.access_token } }
    $text = $kept | ConvertTo-Json -Compress
    $null = New-Item -ItemType Directory -Force -Path $folder -WhatIf:$false

    if ($IsWindows) {
        $sealed = [System.Security.Cryptography.ProtectedData]::Protect([System.Text.Encoding]::UTF8.GetBytes($text), $null, 'CurrentUser')
        [System.IO.File]::WriteAllText($TokenPath, [Convert]::ToBase64String($sealed))
    }
    else {
        [System.IO.File]::WriteAllText($TokenPath, '')
        [System.IO.File]::SetUnixFileMode($TokenPath, [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite)
        [System.IO.File]::WriteAllText($TokenPath, $text)
    }
}

# The App's sign-in TokenPath keeps, or nothing where it keeps none.
function Read-UserToken {
    if (-not (Test-Path -LiteralPath $TokenPath -PathType Leaf)) {
        return $null
    }

    try {
        $stored = [System.IO.File]::ReadAllText($TokenPath)
        $text = if ($IsWindows) {
            [System.Text.Encoding]::UTF8.GetString([System.Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($stored), $null, 'CurrentUser'))
        }
        else {
            $stored
        }

        $text | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "The App's sign-in at $TokenPath can't be read, as $($_.Exception.Message) Delete the file and run the command without -Unattended to sign in again."
    }
}

# A POST to GitHub's sign-in endpoints, answered in JSON.
function Invoke-SignInApi {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [hashtable] $Body)

    try {
        Invoke-RestMethod -Method POST -Uri "$WebUri/$Path" -Headers @{ Accept = 'application/json' } -Body $Body
    }
    catch [Microsoft.PowerShell.Commands.HttpResponseException] {
        $response = $_.Exception.Response
        throw [System.Net.Http.HttpRequestException]::new("GitHub's sign-in at $Path answered $([int] $response.StatusCode) ($($response.ReasonPhrase)).", $_.Exception, $response.StatusCode)
    }
}

# A user access token of the App for the maintainer: the kept one refreshed, or a new sign-in through the device flow.
function Get-UserAccessToken {
    $stored = Read-UserToken

    if ($null -ne $stored -and $stored['refreshToken']) {
        $answer = Invoke-SignInApi -Path 'login/oauth/access_token' -Body @{ client_id = $ClientId; grant_type = 'refresh_token'; refresh_token = $stored['refreshToken'] }

        if (-not $answer.PSObject.Properties['error']) {
            Save-UserToken -Answer $answer
            return $answer.access_token
        }

        Write-Host "The App's kept sign-in couldn't be refreshed: GitHub answered $($answer.error)."
    }
    elseif ($null -ne $stored -and $stored['accessToken']) {
        return $stored['accessToken']
    }

    if ($Unattended) {
        throw "The App's sign-in at $TokenPath can't be refreshed. Run the command once without -Unattended to sign in."
    }

    $code = Invoke-SignInApi -Path 'login/device/code' -Body @{ client_id = $ClientId }

    if ($code.PSObject.Properties['error']) {
        $hint = if ("$($code.error)" -ceq 'device_flow_disabled') { ' Enable Device Flow in the App''s settings.' } else { '' }
        throw "GitHub refused to start the App's sign-in, as $($code.error).$hint"
    }

    Write-Host "Sign in to the App as the maintainer: open $($code.verification_uri) and enter the code $($code.user_code)."
    $interval = [int] $code.interval
    $deadline = [datetimeoffset]::UtcNow.AddSeconds([int] $code.expires_in)

    while ([datetimeoffset]::UtcNow -lt $deadline) {
        # GitHub's device flow asks a client to wait this interval between its polls.
        Start-Sleep -Seconds $interval

        try {
            $answer = Invoke-SignInApi -Path 'login/oauth/access_token' -Body @{ client_id = $ClientId; device_code = $code.device_code; grant_type = 'urn:ietf:params:oauth:grant-type:device_code' }
        }
        catch [System.Net.Http.HttpRequestException] {
            # A server's error leaves the code waiting for its user, so the wait goes on while the code lasts.
            if ($null -eq $_.Exception.StatusCode -or [int] $_.Exception.StatusCode -lt 500) {
                throw
            }

            Write-Host "$($_.Exception.Message) The command asks again while the code lasts."
            continue
        }

        if (-not $answer.PSObject.Properties['error']) {
            Save-UserToken -Answer $answer
            return $answer.access_token
        }

        switch -CaseSensitive ("$($answer.error)") {
            'authorization_pending' { }
            'slow_down' { $interval = if ($answer.PSObject.Properties['interval']) { [int] $answer.interval } else { $interval + 5 } }
            default { throw "GitHub refused the App's sign-in, as $($answer.error)." }
        }
    }

    throw 'The sign-in''s code expired before it was entered. Run the command again to get a new one.'
}

# The Dev-Workflows release a repository follows, as its .claude/dev-workflows.json records it on Ref, or nothing where
# the repository records none.
function Read-FollowedRelease {
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Ref)

    # The contents API answers a folder with the list of its entries, which a single entry leaves unwrapped.
    $listed = @(Invoke-GitHubApi -Path "repos/$Repository/contents/.claude/dev-workflows.json?ref=$([uri]::EscapeDataString($Ref))" -AllowNotFound | Where-Object { $null -ne $_ })

    if ($listed.Count -eq 0) {
        return
    }

    $file = $listed[0]

    if ($listed.Count -ne 1 -or "$($file.type)" -cne 'file' -or "$($file.path)" -cne '.claude/dev-workflows.json' -or $null -eq $file.PSObject.Properties['content']) {
        throw "$Repository's .claude/dev-workflows.json on $Ref isn't a file."
    }

    $text = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(("$($file.content)" -replace '\s', ''))).TrimStart([char] 0xFEFF)
    $record = try { $text | ConvertFrom-Json } catch { $null }
    $release = if ($null -ne $record -and $record.PSObject.Properties['release']) { "$($record.release)" } else { '' }

    if ($release -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$') {
        throw "$Repository's .claude/dev-workflows.json on $Ref records no release, as `"release`": `"1.0.0-preview.19`"."
    }

    $release
}

# A GitHub API call with the App's user token in place of gh's own sign-in.
function Invoke-AppUserApi {
    param([Parameter(Mandatory)] [string] $Path, [string] $Method = 'GET', [switch] $AllowNotFound)

    $saved = $env:GH_TOKEN
    $env:GH_TOKEN = $script:userToken

    try {
        Invoke-GitHubApi -Path $Path -Method $Method -AllowNotFound:$AllowNotFound
    }
    finally {
        $env:GH_TOKEN = $saved
    }
}

# Every item of a listing, read a hundred to a page, as the App's user where AsAppUser says so.
function Read-Listing {
    param([Parameter(Mandatory)] [string] $Path, [string] $Property, [switch] $AsAppUser)

    $separator = if ($Path.Contains('?')) { '&' } else { '?' }

    for ($page = 1; ; $page++) {
        $paged = "$Path$($separator)per_page=100&page=$page"
        $response = if ($AsAppUser) { Invoke-AppUserApi -Path $paged } else { Invoke-GitHubApi -Path $paged }
        $items = @(@(if ($Property) { $response.$Property } else { $response }) | Where-Object { $null -ne $_ })
        $items

        if ($items.Count -lt 100) {
            break
        }
    }
}

if ($Register) {
    if (-not $IsWindows) {
        throw 'Registering the daily run takes Windows'' Task Scheduler. On another platform, schedule the command with -Unattended in the system''s own scheduler.'
    }

    $log = Join-Path $folder 'sync.log'
    $arguments = "-NoProfile -NonInteractive -Command `"& '$PSCommandPath' -Repository '$Repository' -ClientId '$ClientId' -Unattended *> '$log'`""

    if ($command.ShouldProcess("the scheduled task Dev-Workflows automation", "Register a daily run at 06:30 of pwsh $arguments")) {
        $null = New-Item -ItemType Directory -Force -Path $folder
        $action = New-ScheduledTaskAction -Execute (Get-Process -Id $PID).Path -Argument $arguments
        $trigger = New-ScheduledTaskTrigger -Daily -At '06:30'
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable
        $null = Register-ScheduledTask -TaskName 'Dev-Workflows automation' -Action $action -Trigger $trigger -Settings $settings -Force
        Write-Host "Registered the daily run, writing its output to $log."
    }
}

try {
    $maintainer = "$((Invoke-GitHubApi -Path 'user').login)"

    $originRead = Invoke-GitCommand -Path $root -Arguments 'remote', 'get-url', 'origin'
    $origin = $originRead.Text

    if ($originRead.Code -ne 0 -or $origin -notmatch 'github\.com[:/]([\w.-]+/[\w.-]+?)(\.git)?/?$') {
        throw "The checkout at $root has no origin on GitHub: $origin"
    }

    $devWorkflows = $Matches[1]

    # The commit the automation's workflows run Dev-Workflows' scripts from, which they check out from GitHub: the one
    # given, else the one they pin, else this checkout's.
    $pin = $Commit
    $pinnedBy = 'the commit given'

    if (-not $pin) {
        foreach ($held in @(Invoke-GitHubApi -Path "repos/$Repository/contents/.github/workflows" -AllowNotFound | Where-Object { $null -ne $_ -and "$($_.name)" -match '\.ya?ml$' } | Sort-Object -Property name)) {
            $file = Invoke-GitHubApi -Path "repos/$Repository/contents/$($held.path)"
            $text = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(("$($file.content)" -replace '\s', '')))

            if ($text -match '(?m)^\s*DEV_WORKFLOWS_COMMIT:\s*([0-9a-f]{40})\s*$') {
                $pin = $Matches[1]
                $pinnedBy = "the commit $($held.path) pins"
                break
            }
        }
    }

    # A newer release that holds the pin the workflows hold moves it there. Reading the releases is a step of its own:
    # where GitHub refuses it, the pin stays, and the run fails, named, once the other steps ran.
    if ($pin -and -not $Commit) {
        try {
            $versions = @(Invoke-GitHubApi -Path "repos/$devWorkflows/git/matching-refs/tags/v" | Where-Object { $null -ne $_ } |
                    ForEach-Object { "$($_.ref)" -replace '^refs/tags/v', '' } | Where-Object { (Test-VersionRule -Version $_) -and $_ -cnotmatch '-alpha\.' })

            if ($versions.Count -gt 0) {
                $newest = Get-HighestVersion -Version $versions
                $released = "$((Invoke-GitHubApi -Path "repos/$devWorkflows/commits/v$newest").sha)"

                if ($released -cne $pin -and "$((Invoke-GitHubApi -Path "repos/$devWorkflows/compare/$pin...$released").status)" -ceq 'ahead') {
                    Write-Host "Dev-Workflows v$newest holds the commit the automation's workflows pin, $($pin.Substring(0, 7)), so they move to v$newest, $($released.Substring(0, 7))."
                    $pin = $released
                    $pinnedBy = "Dev-Workflows v$newest"
                }
            }
        }
        catch {
            $problems.Add("The newest Dev-Workflows release couldn't be read, so the automation's workflows keep their pin, $($pin.Substring(0, 7)): $($_.Exception.Message)")
        }
    }

    if (-not $pin) {
        $pinRead = Invoke-GitCommand -Path $root -Arguments 'rev-parse', 'HEAD'
        $pin = $pinRead.Text
        $pinnedBy = 'this checkout''s commit'

        if ($pinRead.Code -ne 0 -or $pin -notmatch '^[0-9a-f]{40}$') {
            throw "The checkout at $root has no commit git can read: $pin"
        }
    }

    if ($null -eq (Invoke-GitHubApi -Path "repos/$devWorkflows/commits/$pin" -AllowNotFound)) {
        throw "$pinnedBy, $pin, isn't on GitHub's $devWorkflows, so the automation's workflows couldn't check it out."
    }

    $script:userToken = Get-UserAccessToken
    $installations = @(Read-Listing -Path 'user/installations' -Property 'installations' -AsAppUser | Where-Object { -not $_.suspended_at })
    $ruled = [System.Collections.Generic.List[object]]::new()
    $listingProblems = $problems.Count

    foreach ($installation in $installations) {
        try {
            $account = "$($installation.account.login)"
            $listing = if ("$($installation.account.type)" -ceq 'Organization') {
                "orgs/$account/repos?type=all"
            }
            elseif ($account -ieq $maintainer) {
                'user/repos?affiliation=owner'
            }
            else {
                $problems.Add("The App is installed on $account, a user other than the maintainer, $maintainer, whose repositories the command can't list.")
                continue
            }

            $wanted = [ordered]@{}

            foreach ($candidate in @(Read-Listing -Path $listing | Where-Object { -not $_.archived })) {
                try {
                    $project = Read-ProjectFile -Repository $candidate.full_name -DefaultBranch $candidate.default_branch
                }
                catch {
                    $problems.Add($_.Exception.Message)
                    continue
                }

                if ($null -eq $project) {
                    continue
                }

                if ($project.Enrolled) {
                    $wanted[[string] $candidate.id] = $candidate.full_name
                }

                if ($null -ne $project.Rulesets) {
                    $ruled.Add([pscustomobject]@{ Project = $project; AppId = [long] $installation.app_id })
                }
            }

            # An installation on all repositories reaches every project. GitHub refuses a script's add to an installation on
            # selected repositories, an owner's included, so each project such an installation misses is named.
            if ("$($installation.repository_selection)" -cne 'selected') {
                continue
            }

            $current = @(Read-Listing -Path "user/installations/$($installation.id)/repositories" -Property 'repositories' -AsAppUser)
            $currentIds = @($current | ForEach-Object { [string] $_.id })
            $settings = if ("$($installation.account.type)" -ceq 'Organization') { "$WebUri/organizations/$account/settings/installations/$($installation.id)" } else { "$WebUri/settings/installations/$($installation.id)" }

            foreach ($id in @($wanted.Keys | Where-Object { $currentIds -cnotcontains $_ })) {
                $problems.Add("$($wanted[$id]) takes a job of the App, which its installation on $account doesn't reach. GitHub lets no script add a repository to an installation on selected repositories, so choose All repositories, or add $($wanted[$id]), at $settings.")
            }
        }
        catch {
            $problems.Add("The App's installation on $($installation.account.login) couldn't be kept in step: $($_.Exception.Message)")
        }
    }

    # The releases whose checkouts the run reads: this checkout's, and each one a repository follows. A run that couldn't
    # list an installation's repositories, or read a repository's release, keeps the releases the record names.
    $allRead = $problems.Count -eq $listingProblems
    $followed = [System.Collections.Generic.List[string]]::new()
    $followed.Add((Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim())

    foreach ($entry in $ruled) {
        $project = $entry.Project
        $arguments = @{ Repository = $project.Repository; GateCheck = $project.Rulesets.GateCheck; PromotionCheck = $project.Rulesets.PromotionCheck; Apply = $true; WhatIf = [bool] $WhatIfPreference }

        if ($null -ne $project.SdkTaker) {
            $arguments['TakerApp'] = $entry.AppId
        }

        try {
            $release = Read-FollowedRelease -Repository $project.Repository -Ref $project.Ref
        }
        catch {
            $problems.Add("$($_.Exception.Message) Its default branch and rulesets were left as they are.")
            $allRead = $false
            continue
        }

        if ($release) {
            $followed.Add($release)
            $checkout = Join-Path $DevWorkflowsHome "v$release"

            if (-not (Test-Path -LiteralPath (Join-Path $checkout 'rulesets') -PathType Container)) {
                $problems.Add("$($project.Repository) follows Dev-Workflows $release, whose checkout $checkout isn't on this machine, so its default branch and rulesets were left as they are. Install that release there, as the README's Dev-Workflows home section says.")
                continue
            }

            $arguments['DefinitionsDirectory'] = Join-Path $checkout 'rulesets'
            Write-Host "$($project.Repository) follows Dev-Workflows $release, so it's held to that release's rulesets."
        }
        else {
            Write-Host "$($project.Repository) records no Dev-Workflows release, so it's held to this checkout's rulesets."
        }

        $global:LASTEXITCODE = 0

        try {
            $output = @(& (Join-Path $PSScriptRoot 'Set-Rulesets.ps1') @arguments *>&1 | ForEach-Object { "$_" })
        }
        catch {
            $problems.Add("$($project.Repository)'s default branch and rulesets couldn't be held: $($_.Exception.Message)")
            continue
        }

        $code = $global:LASTEXITCODE
        $output | ForEach-Object { Write-Host $_ }

        # Set-Rulesets names each ruleset it made Created, each it changed Updated, and a default branch it changed Switched.
        foreach ($line in $output) {
            if ($line -match '(Created: .*|Updated, as .*)$') {
                $changes.Add("$($Matches[1]), on $($project.Repository)'s rulesets")
            }
            elseif ($line -match 'Switched from (\S+) to main$') {
                $changes.Add("$($project.Repository)'s default branch switched from $($Matches[1]) to main")
            }
        }

        # A described run's rulesets differ until they're applied, as Set-Rulesets names each.
        if ($code -ne 0 -and -not $WhatIfPreference) {
            $problems.Add("$($project.Repository)'s rulesets differ from the definitions where -Apply can't change them, as Set-Rulesets named above.")
        }
    }

    try {
        Set-ReleasePin -PinnedBy 'the automation sync' -Release $followed -DevWorkflowsHome $DevWorkflowsHome -Add:(-not $allRead) -WhatIf:([bool] $WhatIfPreference)
    }
    catch {
        $problems.Add("The releases the automation sync reads couldn't be recorded in $DevWorkflowsHome, so the cleanup may remove their checkouts: $($_.Exception.Message)")
    }

    $target = "the automation repository $Repository"
    $templates = @()

    try {
        $templates = @(Invoke-GitHubApi -Path "repos/$devWorkflows/contents/automation/workflows?ref=$pin" | Where-Object { $null -ne $_ -and "$($_.type)" -ceq 'file' -and "$($_.name)" -match '\.ya?ml$' } | Sort-Object -Property name)

        if ($templates.Count -eq 0) {
            throw "Dev-Workflows' commit $pin holds no workflow templates in automation/workflows."
        }
    }
    catch {
        $problems.Add("$target's workflows couldn't be kept: $($_.Exception.Message)")
    }

    foreach ($template in $templates) {
        $path = ".github/workflows/$($template.name)"

        try {
            $source = Invoke-GitHubApi -Path "repos/$devWorkflows/contents/$($template.path)?ref=$pin"
            $text = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(("$($source.content)" -replace '\s', ''))).Replace("`r`n", "`n").Replace('PINNED_DEV_WORKFLOWS_COMMIT', $pin)
            $held = Invoke-GitHubApi -Path "repos/$Repository/contents/$path" -AllowNotFound
            $heldText = if ($null -ne $held) { [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(("$($held.content)" -replace '\s', ''))) } else { $null }

            if ($heldText -cne $text) {
                $body = @{ message = "ci: run Dev-Workflows at $($pin.Substring(0, 7))"; content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($text)) }

                if ($null -ne $held) {
                    $body['sha'] = $held.sha
                }

                Invoke-Change -Target $target -Action "Write $path at Dev-Workflows' $($pin.Substring(0, 7))" -Change { $null = Invoke-GitHubApi -Path "repos/$Repository/contents/$path" -Method PUT -Body $body }
            }
        }
        catch {
            $problems.Add("$target couldn't keep $path`: $($_.Exception.Message)")
        }
    }

    try {
        $variable = Invoke-GitHubApi -Path "repos/$Repository/actions/variables/APP_CLIENT_ID" -AllowNotFound

        if ($null -eq $variable) {
            Invoke-Change -Target $target -Action 'Create the variable APP_CLIENT_ID' -Change { $null = Invoke-GitHubApi -Path "repos/$Repository/actions/variables" -Method POST -Body @{ name = 'APP_CLIENT_ID'; value = $ClientId } }
        }
        elseif ("$($variable.value)" -cne $ClientId) {
            Invoke-Change -Target $target -Action 'Set the variable APP_CLIENT_ID to the App''s client ID' -Change { $null = Invoke-GitHubApi -Path "repos/$Repository/actions/variables/APP_CLIENT_ID" -Method PATCH -Body @{ name = 'APP_CLIENT_ID'; value = $ClientId } }
        }
    }
    catch {
        $problems.Add("$target couldn't keep its variable APP_CLIENT_ID: $($_.Exception.Message)")
    }

    if ($PrivateKeyPath) {
        if (-not (Test-Path -LiteralPath $PrivateKeyPath -PathType Leaf)) {
            throw "The App's private key $PrivateKeyPath doesn't exist."
        }

        $key = [System.IO.File]::ReadAllText($PrivateKeyPath)

        try {
            $jwt = New-AppJwt -ClientId $ClientId -PrivateKey $key
            $app = Invoke-RestMethod -Uri "$ApiUri/app" -Headers @{ Authorization = "Bearer $jwt"; Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
        }
        catch {
            throw "GitHub didn't take $PrivateKeyPath as a private key of the App $ClientId, as $($_.Exception.Message)"
        }

        if ("$($app.client_id)" -cne $ClientId) {
            throw "$PrivateKeyPath is a private key of the App $($app.client_id), where the App's client ID is $ClientId."
        }

        Invoke-Change -Target $target -Action "Set the secret APP_PRIVATE_KEY to the App's key, and delete $PrivateKeyPath" -Change {
            $set = Invoke-NativeCommand -Command gh -Arguments 'secret', 'set', 'APP_PRIVATE_KEY', '--repo', $Repository -StandardInput $key

            if ($set.Code -ne 0) {
                throw "gh couldn't set the secret APP_PRIVATE_KEY in ${Repository}, exiting with $($set.Code): $($set.Text -replace '\s+', ' ')"
            }

            Remove-Item -LiteralPath $PrivateKeyPath
        }
    }
    elseif ($null -eq (Invoke-GitHubApi -Path "repos/$Repository/actions/secrets/APP_PRIVATE_KEY" -AllowNotFound)) {
        $problems.Add("$Repository has no secret APP_PRIVATE_KEY, which its workflows sign the App's tokens with. Generate a private key in the App's settings, and run the command with -PrivateKeyPath.")
    }
}
catch {
    $problems.Add($_.Exception.Message)
}
finally {
    $script:userToken = $null
}

if ($described.Count -gt 0) {
    Write-Host "-WhatIf described $($described.Count) $(if ($described.Count -eq 1) { 'change' } else { 'changes' })."
}

if ($changes.Count -eq 0) {
    Write-Host 'Changed nothing.'
}
else {
    Write-Host "Changed $($changes.Count) $(if ($changes.Count -eq 1) { 'thing' } else { 'things' }):"
    $changes | ForEach-Object { Write-Host "- $_" }
}

foreach ($problem in $problems) {
    Write-Host "Failed: $problem"
}

if (-not $WhatIfPreference) {
    $null = New-Item -ItemType Directory -Force -Path $folder
    $record = [ordered]@{ startedAt = $startedAt.ToString('o'); finishedAt = [datetimeoffset]::UtcNow.ToString('o'); passed = $problems.Count -eq 0; changes = @($changes); problems = @($problems) }
    [System.IO.File]::WriteAllText((Join-Path $folder 'last-run.json'), ($record | ConvertTo-Json -Depth 4) + "`n")
}

if ($problems.Count -gt 0) {
    exit 1
}
