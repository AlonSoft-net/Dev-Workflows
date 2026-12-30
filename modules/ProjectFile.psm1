# A project's dev-workflows.json, read from its repository and checked, and the running sessions of each project by the
# name its file gives.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Destinations.psm1')
Import-Module (Join-Path $PSScriptRoot 'Versions.psm1')

# The release of Dev-Workflows the module is from, which a refusal of a setting it no longer takes names, and a
# project's release is compared with.
$toolingVersionFile = Join-Path $PSScriptRoot '..' 'VERSION'
$toolingRelease = if (Test-Path -LiteralPath $toolingVersionFile -PathType Leaf) { (Get-Content -LiteralPath $toolingVersionFile -Raw).Trim() } else { (Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'Dev-Workflows.psd1')).ModuleVersion }

# Each setting an earlier release took and this one doesn't, with what took its place, which a refusal gives.
$removedSettings = [ordered]@{
    packageVersioning = "every project's packages carry versions of their own"
}

function ConvertFrom-ProjectFile {
    <#
    .SYNOPSIS
    Reads a project's dev-workflows.json: the jobs of Dev-Workflows' automation the project enables, their settings,
    and where its packages are published.

    .DESCRIPTION
    Reads the text of the file a project keeps at its repository's root, and returns the jobs it enables and its
    publishing destinations, or throws, naming the repository or the file and what's wrong, where the text isn't such
    a file.

    The property name is the name the project goes by, which its sessions are found by: text with no space at either
    end and no control character. The result's ProjectName holds it, or nothing where the file gives none.

    Each job is a property of the file's object, and a job the file leaves out is off:

    - watcher: the CI watcher watches the repository's runs. Its schedules each name a workflow file and the period it
      runs at, as 30m, 6h or 1d, and minutesBudget is the count of CI minutes a month the repository keeps within.
    - sdkTaker: the SDK taker takes each new patch of the .NET SDK the project pins.
    - rulesets: the automation sync command keeps the repository's rulesets as Set-Rulesets defines them, with the name
      of the gate's check as gateCheck, and of the promotion's as promotionCheck for an earlier release's definitions,
      which require it.

    - records: decisionFields lists the fields the project's own rules require of a decision, each a name of its own
      beside the decision template's six, which the documents check allows after Supersedes. The result's
      DecisionFields holds them, or none.

    A setting an earlier release took, packageVersioning, is checked as that release checked it, since a project that
    follows that release keeps it validly, and the result's RemovedSettings names it. Each operation that releases a
    project refuses such a file through Assert-CurrentProjectFile.

    The property publishing lists where the project's packages are published: nuget, a list of NuGet service indexes,
    and npm, a list of npm registries, each address listed once and of a kind ConvertTo-PublishingDestination reads.
    The result's Publishing holds them, with Configured true. A file without publishing publishes to nuget.org and the
    npm registry, as Get-DefaultPublishing gives them, and one that lists only one ecosystem gives the other none.

    The property release gives the values of the release workflow's template: gateWorkflow, the full-gate workflow's
    file name; versionCommand, one line of PowerShell that writes the product version; runner, a runner's label or a
    list of labels; packagesArtifact, the artifact the full-gate run keeps the packages in, which a project that
    publishes none leaves out, and with it name, the project's name on its GitHub releases, and environment, the
    environment its publishing jobs run in; nugetUser, the nuget.org account whose trusted-publishing policy names the
    workflow, which the result's Publishing holds as NuGetUser; and timeoutMinutes, the minutes each of the workflow's
    jobs runs before GitHub cancels it, a whole number from 1 to 2147483647, and at least 60 where the project
    publishes packages, the hour a registry can take to list a package it accepted. The result holds it as 0 where the
    file leaves it out. The result's Release holds them, or nothing where the file has no release.

    The result's Enrolled holds where the file enables a job the App runs, the watcher or the SDK taker, so the
    App's installation is to reach the repository.

    .PARAMETER Text
    The file's text.

    .PARAMETER Repository
    The repository the file is read from, as owner/name, which a refusal names.

    .PARAMETER FilePath
    The path of the file on the machine, which a refusal names, where it's read from a working tree. The result's
    Repository, Owner and Name are then empty.

    .EXAMPLE
    ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text '{ "name": "Sample", "watcher": { "schedules": [{ "workflow": "ci.yml", "period": "1d" }] }, "sdkTaker": {} }'
    #>
    [CmdletBinding(DefaultParameterSetName = 'Repository')]
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [Parameter(Mandatory, ParameterSetName = 'Repository')] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory, ParameterSetName = 'File')] [string] $FilePath
    )

    $name = if ($PSCmdlet.ParameterSetName -ceq 'File') { $FilePath } else { "$Repository's dev-workflows.json" }

    try {
        $file = $Text | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "$name isn't JSON: $($_.Exception.Message)"
    }

    if ($file -isnot [System.Collections.IDictionary]) {
        throw "$name isn't an object."
    }

    $removed = @($file.Keys | Where-Object { $removedSettings.Contains($_) })

    if ($file.Contains('packageVersioning') -and ($file['packageVersioning'] -isnot [string] -or $file['packageVersioning'] -cnotin 'single', 'individual')) {
        throw "$name gives packageVersioning as $(ConvertTo-Json -InputObject $file['packageVersioning'] -Compress), where the release that took it took single or individual."
    }

    $unknown = @($file.Keys | Where-Object { $_ -cnotin 'name', 'watcher', 'sdkTaker', 'rulesets', 'publishing', 'release', 'records' -and -not $removedSettings.Contains($_) })

    if ($unknown.Count -gt 0) {
        throw "$name holds $($unknown -join ', '), where it takes name, watcher, sdkTaker, rulesets, publishing, release and records."
    }

    $projectName = $null

    if ($file.Contains('name')) {
        $given = $file['name']

        if ($given -isnot [string] -or -not $given.Trim() -or $given -cne $given.Trim() -or $given -match '\p{Cc}') {
            throw "$name gives name as $(ConvertTo-Json -InputObject $given -Compress), where it takes the name the project goes by: text with no space at either end and no control character."
        }

        $projectName = $given
    }

    foreach ($job in @($file.Keys | Where-Object { $_ -cne 'name' -and -not $removedSettings.Contains($_) })) {
        if ($file[$job] -isnot [System.Collections.IDictionary]) {
            throw "$name gives $job as something other than an object."
        }
    }

    $publishing = Get-DefaultPublishing

    if ($file.Contains('publishing')) {
        $settings = $file['publishing']
        $unknown = @($settings.Keys | Where-Object { $_ -cnotin 'nuget', 'npm' })

        if ($unknown.Count -gt 0) {
            throw "$name gives publishing $($unknown -join ', '), where it takes nuget and npm."
        }

        if ($settings.Count -eq 0) {
            throw "$name gives publishing no destination."
        }

        $lists = @{}

        foreach ($key in 'nuget', 'npm') {
            $lists[$key] = @()

            if (-not $settings.Contains($key)) {
                continue
            }

            if ($settings[$key] -isnot [System.Collections.IList] -or $settings[$key].Count -eq 0) {
                throw "$name gives publishing $key as something other than a list of destinations."
            }

            $ecosystem = if ($key -ceq 'nuget') { 'NuGet' } else { 'npm' }
            $lists[$key] = @(foreach ($address in $settings[$key]) {
                if ($address -isnot [string]) {
                    throw "$name gives publishing $key $(ConvertTo-Json -InputObject $address -Compress), which isn't an address."
                }

                try {
                    ConvertTo-PublishingDestination -Ecosystem $ecosystem -Address $address
                }
                catch {
                    throw "$name gives publishing $key a destination it can't publish to: $($_.Exception.Message)"
                }
            })

            $repeated = @($lists[$key] | Group-Object -Property Address -CaseSensitive | Where-Object Count -gt 1 | ForEach-Object Name)

            if ($repeated.Count -gt 0) {
                throw "$name lists $($repeated -join ', ') more than once under publishing $key."
            }
        }

        $publishing = [pscustomobject]@{ Configured = $true; NuGet = $lists['nuget']; Npm = $lists['npm']; NuGetUser = '' }
    }

    $release = $null

    if ($file.Contains('release')) {
        $settings = $file['release']
        $known = 'gateWorkflow', 'versionCommand', 'runner', 'packagesArtifact', 'name', 'environment', 'nugetUser', 'timeoutMinutes'
        $unknown = @($settings.Keys | Where-Object { $_ -cnotin $known })

        if ($unknown.Count -gt 0) {
            throw "$name gives release $($unknown -join ', '), where it takes $($known -join ', ')."
        }

        # A value is a string of one line that holds no ${{, and one that's a name matches a name's pattern, so nothing
        # it gives the template adds YAML of its own or an expression GitHub Actions evaluates.
        $label = '^[A-Za-z0-9._-]+$'
        $value = {
            param([string] $Key, [string] $Pattern, [string] $Format)

            $given = $settings[$Key]

            if ($given -isnot [string] -or -not $given.Trim() -or $given -match '[\r\n\u0085\u2028\u2029]' -or ($Pattern -and $given -cnotmatch $Pattern)) {
                throw "$name gives release $Key as $(ConvertTo-Json -InputObject $given -Compress), where it takes $Format."
            }

            if ($given.Contains('${{')) {
                throw "$name gives release $Key as $(ConvertTo-Json -InputObject $given -Compress), which holds `${{, the start of an expression GitHub Actions evaluates in the workflow."
            }

            $given
        }

        foreach ($key in 'gateWorkflow', 'versionCommand', 'runner') {
            if (-not $settings.Contains($key)) {
                throw "$name gives release no $key."
            }
        }

        $runner = @(if ($settings['runner'] -is [System.Collections.IList]) {
            $labels = @($settings['runner'])

            if ($labels.Count -eq 0 -or @($labels | Where-Object { $_ -isnot [string] -or $_ -cnotmatch $label }).Count -gt 0) {
                throw "$name gives release runner as $(ConvertTo-Json -InputObject $settings['runner'] -Compress), where it takes a runner's label or a list of labels, each of letters, digits, '.', '_' and '-'."
            }

            $labels
        }
        else {
            & $value 'runner' $label "a runner's label or a list of labels, each of letters, digits, '.', '_' and '-'"
        })

        $packagesArtifact = ''
        $releaseName = ''
        $environment = ''

        if ($settings.Contains('packagesArtifact')) {
            $packagesArtifact = & $value 'packagesArtifact' $label "an artifact's name, of letters, digits, '.', '_' and '-'"

            foreach ($key in 'name', 'environment') {
                if (-not $settings.Contains($key)) {
                    throw "$name gives release a packagesArtifact and no $key, which a project that publishes packages gives."
                }
            }

            $releaseName = & $value 'name' '' 'one line of text'
            $environment = & $value 'environment' $label "an environment's name, of letters, digits, '.', '_' and '-'"
        }
        else {
            foreach ($key in 'name', 'environment') {
                if ($settings.Contains($key)) {
                    throw "$name gives release $key, which a project gives only with the packagesArtifact it publishes."
                }
            }
        }

        $nugetUser = if ($settings.Contains('nugetUser')) { & $value 'nugetUser' $label "a nuget.org account's name, of letters, digits, '.', '_' and '-'" } else { '' }
        $timeoutMinutes = 0

        if ($settings.Contains('timeoutMinutes')) {
            $given = $settings['timeoutMinutes']

            if (($given -isnot [long] -and $given -isnot [int]) -or $given -lt 1 -or $given -gt [int]::MaxValue) {
                throw "$name gives release timeoutMinutes as $(ConvertTo-Json -InputObject $given -Compress), where it takes a whole number of minutes from 1 to 2147483647."
            }

            $timeoutMinutes = [int] $given

            if ($packagesArtifact -and $timeoutMinutes -lt 60) {
                throw "$name gives release timeoutMinutes as $timeoutMinutes, where a project that publishes packages gives at least 60, the hour a registry can take to list a package it accepted, or leaves it out."
            }
        }

        $release = [pscustomobject]@{
            GateWorkflow     = & $value 'gateWorkflow' '^[A-Za-z0-9._-]+\.ya?ml$' "a workflow's file name, ending in .yml or .yaml"
            VersionCommand   = & $value 'versionCommand' '' 'one line of PowerShell'
            Runner           = $runner
            PackagesArtifact = $packagesArtifact
            Name             = $releaseName
            Environment      = $environment
            NuGetUser        = $nugetUser
            TimeoutMinutes   = $timeoutMinutes
        }
        $publishing.NuGetUser = $nugetUser
    }

    $watcher = $null

    if ($file.Contains('watcher')) {
        $settings = $file['watcher']
        $unknown = @($settings.Keys | Where-Object { $_ -cnotin 'schedules', 'minutesBudget' })

        if ($unknown.Count -gt 0) {
            throw "$name gives watcher $($unknown -join ', '), where it takes schedules and minutesBudget."
        }

        $budget = $null

        if ($settings.Contains('minutesBudget')) {
            if (($settings['minutesBudget'] -isnot [long] -and $settings['minutesBudget'] -isnot [int]) -or $settings['minutesBudget'] -lt 1) {
                throw "$name gives watcher a minutesBudget that isn't a count of minutes."
            }

            $budget = [int] $settings['minutesBudget']
        }

        $listed = @()

        if ($settings.Contains('schedules')) {
            if ($settings['schedules'] -isnot [System.Collections.IList]) {
                throw "$name gives watcher schedules that aren't a list."
            }

            $listed = $settings['schedules']
        }

        $schedules = foreach ($schedule in $listed) {
            if ($schedule -isnot [System.Collections.IDictionary] -or @($schedule.Keys | Where-Object { $_ -cnotin 'workflow', 'period' }).Count -gt 0 -or
                $schedule['workflow'] -isnot [string] -or $schedule['workflow'] -notmatch '^[\w.-]+\.ya?ml$' -or
                $schedule['period'] -isnot [string] -or $schedule['period'] -notmatch '^([1-9]\d*)([mhd])$') {
                throw "$name names a schedule that isn't a workflow file and its period, as {`"workflow`": `"ci.yml`", `"period`": `"6h`"}."
            }

            $count = [int] $Matches[1]
            $period = switch -CaseSensitive ($Matches[2]) {
                'm' { [timespan]::FromMinutes($count) }
                'h' { [timespan]::FromHours($count) }
                'd' { [timespan]::FromDays($count) }
            }

            [pscustomobject]@{ Workflow = $schedule['workflow']; Period = $period }
        }

        $watcher = [pscustomobject]@{ Schedules = @($schedules); MinutesBudget = $budget }
    }

    $sdkTaker = $null

    if ($file.Contains('sdkTaker')) {
        if ($file['sdkTaker'].Count -gt 0) {
            throw "$name gives sdkTaker $(@($file['sdkTaker'].Keys) -join ', '), where it takes no setting."
        }

        $sdkTaker = [pscustomobject]@{}
    }

    $rulesets = $null

    if ($file.Contains('rulesets')) {
        $settings = $file['rulesets']
        $unknown = @($settings.Keys | Where-Object { $_ -cnotin 'gateCheck', 'promotionCheck' })

        if ($unknown.Count -gt 0) {
            throw "$name gives rulesets $($unknown -join ', '), where it takes gateCheck and promotionCheck."
        }

        if ($settings['gateCheck'] -isnot [string] -or -not $settings['gateCheck'].Trim()) {
            throw "$name gives rulesets no gateCheck, the name of the check."
        }

        # The promotion check is named only by a project whose release's definitions require it.
        if ($settings.Contains('promotionCheck') -and ($settings['promotionCheck'] -isnot [string] -or -not $settings['promotionCheck'].Trim())) {
            throw "$name gives rulesets a promotionCheck that names no check."
        }

        $rulesets = [pscustomobject]@{ GateCheck = $settings['gateCheck']; PromotionCheck = $(if ($settings.Contains('promotionCheck')) { $settings['promotionCheck'] } else { '' }) }
    }

    $decisionFields = @()

    if ($file.Contains('records')) {
        $settings = $file['records']
        $unknown = @($settings.Keys | Where-Object { $_ -cne 'decisionFields' })

        if ($unknown.Count -gt 0) {
            throw "$name gives records $($unknown -join ', '), where it takes decisionFields."
        }

        $fields = $settings['decisionFields']

        if ($fields -isnot [System.Collections.IList] -or $fields.Count -eq 0) {
            throw "$name gives records no decisionFields, a list of the fields its decisions give beside the template's."
        }

        # A field's name is a label a bold field opens with, of letters, digits, spaces, hyphens and apostrophes, and
        # none of the template's own six.
        $template = 'Decision', 'Why', 'Alternatives', 'Applies to', 'Review', 'Supersedes'
        $decisionFields = @(foreach ($field in $fields) {
            if ($field -isnot [string] -or $field -cnotmatch "^\p{L}[\p{L}\p{N} '’-]{0,38}[\p{L}\p{N}]\z" -or $field -match '  ') {
                throw "$name gives records decisionFields $(ConvertTo-Json -InputObject $field -Compress), where each is a field's name of letters, digits, single spaces, hyphens and apostrophes, at most 40 characters."
            }

            if ($field -in $template) {
                throw "$name gives records decisionFields $field, which is one of the decision template's own fields."
            }

            $field
        })

        $repeated = @($decisionFields | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name)

        if ($repeated.Count -gt 0) {
            throw "$name lists $($repeated -join ', ') more than once under records decisionFields."
        }
    }

    $owner, $repositoryName = if ($Repository) { $Repository.Split('/') } else { $null, $null }

    [pscustomobject]@{
        Repository      = $(if ($Repository) { $Repository } else { $null })
        Owner           = $owner
        Name            = $repositoryName
        ProjectName     = $projectName
        Watcher         = $watcher
        SdkTaker        = $sdkTaker
        Rulesets        = $rulesets
        Publishing      = $publishing
        Release         = $release
        DecisionFields  = $decisionFields
        RemovedSettings = $removed
        Enrolled        = [bool] ($watcher -or $sdkTaker)
    }
}

function Assert-CurrentProjectFile {
    <#
    .SYNOPSIS
    Refuses a project's dev-workflows.json that sets a setting this release of Dev-Workflows no longer takes.

    .DESCRIPTION
    Throws, naming the file, the setting and what took its place, where what ConvertFrom-ProjectFile read names a
    setting among its RemovedSettings, and returns nothing otherwise. Each operation that releases a project calls it:
    the release check, the release command, the comparison pass and the install. The other readers of a project's file
    serve a project that keeps such a setting while it follows the earlier release that took it.

    .PARAMETER Project
    What ConvertFrom-ProjectFile read from the file.

    .EXAMPLE
    Assert-CurrentProjectFile -Project (ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text '{}')
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [object] $Project)

    foreach ($setting in @($Project.RemovedSettings)) {
        throw "$($Project.Repository)'s dev-workflows.json sets $setting, which Dev-Workflows $toolingRelease doesn't take: $($removedSettings[$setting]). Remove $setting from the file."
    }
}

function Read-ProjectFile {
    <#
    .SYNOPSIS
    Reads a repository's dev-workflows.json from GitHub: from dev where the repository has that branch, and from its
    default branch where it doesn't.

    .DESCRIPTION
    Reads through gh, with the token gh is given, and returns what ConvertFrom-ProjectFile makes of the file, with Ref,
    the branch it was read from. It returns nothing where that branch holds no dev-workflows.json, and throws where
    GitHub refuses a call or the file isn't one ConvertFrom-ProjectFile reads.

    .PARAMETER Repository
    The repository, as owner/name.

    .PARAMETER DefaultBranch
    The repository's default branch, read from GitHub where it isn't given.

    .EXAMPLE
    Read-ProjectFile -Repository 'sample-org/sample'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [string] $DefaultBranch
    )

    $ref = if ($null -ne (Invoke-GitHubApi -Path "repos/$Repository/branches/dev" -AllowNotFound)) {
        'dev'
    }
    elseif ($DefaultBranch) {
        $DefaultBranch
    }
    else {
        "$((Invoke-GitHubApi -Path "repos/$Repository").default_branch)"
    }

    # The contents API answers a folder with the list of its entries, which a single entry leaves unwrapped.
    $listed = @(Invoke-GitHubApi -Path "repos/$Repository/contents/dev-workflows.json?ref=$([uri]::EscapeDataString($ref))" -AllowNotFound | Where-Object { $null -ne $_ })

    if ($listed.Count -eq 0) {
        return
    }

    $file = $listed[0]

    if ($listed.Count -ne 1 -or "$($file.type)" -cne 'file' -or "$($file.path)" -cne 'dev-workflows.json' -or $null -eq $file.PSObject.Properties['content']) {
        throw "$Repository's dev-workflows.json on $ref isn't a file."
    }

    $text = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(("$($file.content)" -replace '\s', ''))).TrimStart([char] 0xFEFF)
    $project = ConvertFrom-ProjectFile -Text $text -Repository $Repository
    $project | Add-Member -NotePropertyName Ref -NotePropertyValue $ref -PassThru
}

function Read-CheckoutProjectFile {
    <#
    .SYNOPSIS
    Reads the dev-workflows.json a step works by, from the top of the repository's checkout, or from one commit in it
    without checking that commit out.

    .DESCRIPTION
    Returns what ConvertFrom-ProjectFile reads from dev-workflows.json, or nothing where the checkout, or the commit,
    holds no dev-workflows.json. The workspace has to be the top of a git checkout, so a job that checked nothing out is
    refused rather than read as having no dev-workflows.json. A commit is read with git ls-tree and git show, and
    nothing from it is checked out or run. What git writes to stderr, such as a warning or a trace, is never read as its
    answer.

    .PARAMETER Workspace
    The top of the repository's checkout.

    .PARAMETER Commit
    The full SHA of the commit whose dev-workflows.json gives the configuration; empty reads the checkout's.

    .PARAMETER Repository
    The repository, as owner/name, which a dev-workflows.json is read for.

    .PARAMETER Reader
    The step that reads the configuration, which a refusal names.

    .EXAMPLE
    Read-CheckoutProjectFile -Workspace $env:GITHUB_WORKSPACE -Repository $env:GITHUB_REPOSITORY -Reader fill-check
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Workspace,
        [string] $Commit = '',
        [AllowEmptyString()] [string] $Repository = '',
        [Parameter(Mandatory)] [string] $Reader
    )

    # Runs git in the workspace: Succeeded, whether it exited with success, Answer, the lines it wrote to stdout, and
    # Said, its exit code and everything it wrote, for a failure's message.
    $git = {
        param([string[]] $Arguments)

        $called = Invoke-GitCommand -Path $Workspace -Arguments $Arguments

        [pscustomobject]@{
            Succeeded = $called.Code -eq 0
            Answer    = $called.Output
            Said      = "exit code $($called.Code): $($called.Text)"
        }
    }

    $top = & $git 'rev-parse', '--show-cdup'

    if (-not $top.Succeeded) {
        throw "$Reader reads dev-workflows.json from the repository's checkout, and git finds none at ${Workspace}: $($top.Said)"
    }

    if ("$($top.Answer -join '')".Trim()) {
        throw "$Reader reads dev-workflows.json from the top of the repository's checkout, and $Workspace is a folder inside one."
    }

    $text = $null

    if ($Commit) {
        if ($Commit -cnotmatch '^[0-9a-f]{40}$') {
            throw "The configuration commit $Commit isn't a full commit SHA."
        }

        $listed = & $git 'ls-tree', '--name-only', $Commit, '--', 'dev-workflows.json'

        if (-not $listed.Succeeded) {
            throw "Reading the configuration commit $Commit in $Workspace failed: $($listed.Said)"
        }

        if ($listed.Answer.Count -gt 0) {
            $shown = & $git 'show', "${Commit}:dev-workflows.json"

            if (-not $shown.Succeeded) {
                throw "Reading dev-workflows.json at $Commit failed: $($shown.Said)"
            }

            $text = $shown.Answer -join "`n"
        }
    }
    elseif (Test-Path -LiteralPath (Join-Path $Workspace 'dev-workflows.json') -PathType Leaf) {
        $text = [System.IO.File]::ReadAllText((Join-Path $Workspace 'dev-workflows.json'))
    }

    if ($null -eq $text) {
        return
    }

    if ($Repository -notmatch '^[\w.-]+/[\w.-]+$') {
        throw "$Reader reads the repository as owner/name, as GITHUB_REPOSITORY gives it, where it was given $Repository."
    }

    ConvertFrom-ProjectFile -Text $text -Repository $Repository
}

function Read-PublishingConfiguration {
    <#
    .SYNOPSIS
    Reads the publishing configuration a step works by, from the top of the repository's checkout, or from one commit
    in it without checking that commit out.

    .DESCRIPTION
    Returns the Publishing that Read-CheckoutProjectFile reads, or Get-DefaultPublishing's where the checkout, or the
    commit, holds no dev-workflows.json.

    .PARAMETER Workspace
    The top of the repository's checkout.

    .PARAMETER Commit
    The full SHA of the commit whose dev-workflows.json gives the configuration; empty reads the checkout's.

    .PARAMETER Repository
    The repository, as owner/name, which a dev-workflows.json is read for.

    .PARAMETER Reader
    The step that reads the configuration, which a refusal names.

    .EXAMPLE
    Read-PublishingConfiguration -Workspace $env:GITHUB_WORKSPACE -Repository $env:GITHUB_REPOSITORY -Reader publish-packages
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Workspace,
        [string] $Commit = '',
        [AllowEmptyString()] [string] $Repository = '',
        [Parameter(Mandatory)] [string] $Reader
    )

    $project = Read-CheckoutProjectFile -Workspace $Workspace -Commit $Commit -Repository $Repository -Reader $Reader
    if ($project) { $project.Publishing } else { Get-DefaultPublishing }
}

# Whether the project of a working tree follows a later Dev-Workflows release than the module's, as the install records
# it in the tree's .claude/dev-workflows.json, so the project's dev-workflows.json is that release's to read. Throws,
# naming the file, where the record isn't a JSON object.
function Test-FollowsLaterRelease {
    param([Parameter(Mandatory)] [string] $Folder)

    $path = Join-Path $Folder '.claude' 'dev-workflows.json'

    try {
        $stream = [System.IO.FileStream]::new($path, 'Open', 'Read', [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
    }
    catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
        return $false
    }

    try {
        $text = [System.IO.StreamReader]::new($stream, [System.Text.UTF8Encoding]::new($false)).ReadToEnd()
    }
    finally {
        $stream.Dispose()
    }

    try {
        $record = $text | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "$path isn't JSON: $($_.Exception.Message)"
    }

    if ($record -isnot [System.Collections.IDictionary]) { throw "$path isn't a JSON object." }
    $release = if ($record.Contains('release')) { "$($record['release'])" } else { '' }
    (Test-VersionRule -Version $release) -and (Test-VersionRule -Version $toolingRelease) -and (Compare-Version -Left $release -Right $toolingRelease) -gt 0
}

# The full path of the main working tree of the repository a folder is in, read from that folder alone, or nothing
# where git reads no repository there.
function Get-MainWorkingTree {
    param([Parameter(Mandatory)] [string] $Folder)

    $listed = Invoke-GitCommand -Path $Folder -Arguments 'worktree', 'list', '--porcelain'

    if ($listed.Code -eq 0 -and ($listed.Text -split '\r?\n')[0] -cmatch '^worktree (?<folder>.+)$') {
        [System.IO.Path]::GetFullPath($Matches['folder'])
    }
}

# The name the dev-workflows.json of a project's main working tree gives, or nothing where it gives none, where there's
# no such file, or where the project follows a later Dev-Workflows release than the module's.
function Read-ProjectName {
    param([Parameter(Mandatory)] [string] $Folder)

    if (Test-FollowsLaterRelease -Folder $Folder) { return }
    $file = Join-Path $Folder 'dev-workflows.json'
    if ([System.IO.File]::Exists($file)) { (ConvertFrom-ProjectFile -Text ([System.IO.File]::ReadAllText($file)) -FilePath $file).ProjectName }
}

function Get-ProjectSession {
    <#
    .SYNOPSIS
    Lists the running Claude Code sessions on the machine, each with the project it works in, by the name the
    project's dev-workflows.json gives, and the address a message reaches it at.

    .DESCRIPTION
    Reads the record Claude Code keeps for each running session, each .json file in the session folder, and never
    the .key files beside them. A record is listed while its session runs: a process with the record's ID runs, and
    on Windows that process started at the record's start time, since a record can outlive its session and another
    process can take its ID. A record whose session ended, or that's gone by the time it's read, is passed over
    before its other fields are read.

    A session's project is the repository its folder is in, read from that folder alone, whatever repository the
    caller's environment names for git, and for a linked worktree, that repository's main working tree, whose
    dev-workflows.json gives the project's name. A session is listed without a name where its folder is in no
    repository, where its project's file gives none, or where its project follows a later Dev-Workflows release than
    the command's, as the project's .claude/dev-workflows.json records, since that file is then the later release's to
    read. The command throws, naming the file, where a running session's record can't be read or gives no folder or
    address, or where the command's release refuses a project's file, since a list that leaves a session out sends its
    messages elsewhere.

    Each session is listed with Project, the project's name; Folder, the full path of the project's main working tree;
    WorkingFolder, the session's own folder; Session, its display name; Address, uds: and its messaging address, the
    address a message is sent to; ProcessId; and Kind.

    .PARAMETER Name
    Keeps the sessions of the project that goes by this name, case aside. It throws where projects in two folders give
    the name, naming both.

    .PARAMETER Folder
    Keeps the sessions of the project this folder is in, any folder of it, whether the project gives a name or not. It
    throws where the folder is in no repository.

    .PARAMETER Address
    Keeps the session at this address, given with uds: or without it.

    .PARAMETER SessionFolder
    The folder of Claude Code's session records, ~/.claude/sessions where it isn't given.

    .EXAMPLE
    Get-ProjectSession -Name Locali

    .EXAMPLE
    Get-ProjectSession -Folder C:\Projects\Forma

    .EXAMPLE
    Get-ProjectSession -Address 'uds:\\.\pipe\LOCAL\cc-msg-0123456789abcdef0123456789abcdef'
    #>
    [CmdletBinding(DefaultParameterSetName = 'All')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Name')] [ValidateNotNullOrEmpty()] [string] $Name,
        [Parameter(Mandatory, ParameterSetName = 'Folder')] [ValidateNotNullOrEmpty()] [string] $Folder,
        [Parameter(Mandatory, ParameterSetName = 'Address')] [ValidateNotNullOrEmpty()] [string] $Address,
        [string] $SessionFolder = (Join-Path $HOME '.claude' 'sessions')
    )

    $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    $comparer = if ($IsWindows) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }

    if ($PSCmdlet.ParameterSetName -ceq 'Folder') {
        $wantedFolder = Get-MainWorkingTree -Folder $Folder
        if (-not $wantedFolder) { throw "$Folder is in no git repository, so it names no project's sessions." }
    }

    $records = if ([System.IO.Directory]::Exists($SessionFolder)) {
        [System.IO.Directory]::GetFiles($SessionFolder) | Where-Object { [System.IO.Path]::GetExtension($_) -ceq '.json' } | Sort-Object
    }
    # Each project's name, by its main working tree, so one call reads each project's file once.
    $projectNames = [System.Collections.Generic.Dictionary[string, object]]::new($comparer)

    $sessions = foreach ($path in @($records)) {
        try {
            $stream = [System.IO.FileStream]::new($path, 'Open', 'Read', [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
        }
        catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
            continue
        }

        try {
            $text = [System.IO.StreamReader]::new($stream, [System.Text.UTF8Encoding]::new($false)).ReadToEnd()
        }
        finally {
            $stream.Dispose()
        }

        try {
            $record = $text | ConvertFrom-Json -AsHashtable
        }
        catch {
            throw "The session record $path isn't JSON: $($_.Exception.Message)"
        }

        if ($record -isnot [System.Collections.IDictionary]) {
            throw "The session record $path isn't an object."
        }

        if (-not $record.Contains('pid') -or "$($record['pid'])" -ceq '') {
            throw "The session record $path gives no pid, so whether its session runs can't be read."
        }

        if (($record['pid'] -isnot [long] -and $record['pid'] -isnot [int]) -or $record['pid'] -lt 1 -or $record['pid'] -gt [int]::MaxValue) {
            throw "The session record $path gives a pid that isn't a process ID."
        }

        $process = Get-Process -Id $record['pid'] -ErrorAction Ignore

        if (-not $process) {
            continue
        }

        if ($IsWindows -and $record.Contains('procStart')) {
            # A process whose start time can't be read runs under another account, so it isn't the user's session.
            $started = try { "$($process.StartTime.ToFileTimeUtc())" } catch { '' }

            if ($started -cne "$($record['procStart'])") {
                continue
            }
        }

        foreach ($field in 'cwd', 'messagingSocketPath') {
            if (-not $record.Contains($field) -or "$($record[$field])" -ceq '') {
                throw "The session record $path gives no $field, so its session's project or address can't be read."
            }
        }

        $workingFolder = "$($record['cwd'])"
        $mainTree = Get-MainWorkingTree -Folder $workingFolder

        if ($mainTree -and -not $projectNames.ContainsKey($mainTree)) {
            $projectNames[$mainTree] = Read-ProjectName -Folder $mainTree
        }

        [pscustomobject]@{
            Project       = $(if ($mainTree) { $projectNames[$mainTree] } else { $null })
            Folder        = $mainTree
            WorkingFolder = $workingFolder
            Session       = $(if ($record.Contains('name')) { "$($record['name'])" } else { $null })
            Address       = "uds:$($record['messagingSocketPath'])"
            ProcessId     = [int] $record['pid']
            Kind          = $(if ($record.Contains('kind')) { "$($record['kind'])" } else { $null })
        }
    }

    switch ($PSCmdlet.ParameterSetName) {
        'Name' {
            $named = @($sessions | Where-Object { $_.Project -and [string]::Equals($_.Project, $Name, [System.StringComparison]::OrdinalIgnoreCase) })
            $folders = @($named | ForEach-Object Folder | Select-Object -Unique)

            if ($folders.Count -gt 1) {
                throw "The projects in $($folders -join ' and ') both go by $Name, so a message to one could reach the other. Find the session meant by -Folder, or give one of them another name in its dev-workflows.json."
            }

            $named
        }
        'Folder' {
            @($sessions | Where-Object { $_.Folder -and [string]::Equals($_.Folder, $wantedFolder, $comparison) })
        }
        'Address' {
            $wanted = if ($Address.StartsWith('uds:', [System.StringComparison]::Ordinal)) { $Address } else { "uds:$Address" }
            @($sessions | Where-Object { [string]::Equals($_.Address, $wanted, $comparison) })
        }
        default {
            @($sessions)
        }
    }
}

Export-ModuleMember -Function ConvertFrom-ProjectFile, Assert-CurrentProjectFile, Read-ProjectFile, Read-CheckoutProjectFile, Read-PublishingConfiguration,
    Get-ProjectSession, Test-FollowsLaterRelease
