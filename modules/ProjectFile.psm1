# A project's dev-workflows.json, read from its repository and checked.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Destinations.psm1')

function ConvertFrom-ProjectFile {
    <#
    .SYNOPSIS
    Reads a project's dev-workflows.json: the jobs of Dev-Workflows' automation the project enables, their settings,
    how its packages are versioned, and where they're published.

    .DESCRIPTION
    Reads the text of the file a project keeps at its repository's root, and returns the jobs it enables and its
    package versioning and its publishing destinations, or throws, naming the repository and what's wrong, where the
    text isn't such a file. Each job
    is a property of the file's object, and a job the file leaves out is off:

    - watcher: the CI watcher watches the repository's runs. Its schedules each name a workflow file and the period it
      runs at, as 30m, 6h or 1d, and minutesBudget is the count of CI minutes a month the repository keeps within.
    - sdkTaker: the SDK taker takes each new patch of the .NET SDK the project pins.
    - rulesets: the automation sync command keeps the repository's rulesets as Set-Rulesets defines them, with the name
      of the gate's check as gateCheck, and of the promotion's as promotionCheck for an earlier release's definitions,
      which require it.

    The property packageVersioning is how the release tooling versions the project's packages: single, the default,
    where every package carries the product version, or individual, where each package carries the product version of
    the most recent release that changed it.

    The property publishing lists where the project's packages are published: nuget, a list of NuGet service indexes,
    and npm, a list of npm registries, each address listed once and of a kind ConvertTo-PublishingDestination reads.
    The result's Publishing holds them, with Configured true. A file without publishing publishes to nuget.org and the
    npm registry, as Get-DefaultPublishing gives them, and one that lists only one ecosystem gives the other none.

    The result's Enrolled holds where the file enables a job the App runs, the watcher or the SDK taker, so the
    App's installation is to reach the repository.

    .PARAMETER Text
    The file's text.

    .PARAMETER Repository
    The repository the file is read from, as owner/name, which a refusal names.

    .EXAMPLE
    ConvertFrom-ProjectFile -Repository 'sample-org/sample' -Text '{ "watcher": { "schedules": [{ "workflow": "ci.yml", "period": "1d" }] }, "sdkTaker": {} }'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository
    )

    $name = "$Repository's dev-workflows.json"

    try {
        $file = $Text | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "$name isn't JSON: $($_.Exception.Message)"
    }

    if ($file -isnot [System.Collections.IDictionary]) {
        throw "$name isn't an object."
    }

    $unknown = @($file.Keys | Where-Object { $_ -cnotin 'watcher', 'sdkTaker', 'rulesets', 'packageVersioning', 'publishing' })

    if ($unknown.Count -gt 0) {
        throw "$name holds $($unknown -join ', '), where it takes watcher, sdkTaker, rulesets, packageVersioning and publishing."
    }

    foreach ($job in @($file.Keys | Where-Object { $_ -cne 'packageVersioning' })) {
        if ($file[$job] -isnot [System.Collections.IDictionary]) {
            throw "$name gives $job as something other than an object."
        }
    }

    $packageVersioning = 'single'

    if ($file.Contains('packageVersioning')) {
        if ($file['packageVersioning'] -isnot [string] -or $file['packageVersioning'] -cnotin 'single', 'individual') {
            throw "$name gives packageVersioning as $(ConvertTo-Json -InputObject $file['packageVersioning'] -Compress), where it takes single or individual."
        }

        $packageVersioning = $file['packageVersioning']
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

        $publishing = [pscustomobject]@{ Configured = $true; NuGet = $lists['nuget']; Npm = $lists['npm'] }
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

    $owner, $repositoryName = $Repository.Split('/')

    [pscustomobject]@{
        Repository        = $Repository
        Owner             = $owner
        Name              = $repositoryName
        Watcher           = $watcher
        SdkTaker          = $sdkTaker
        Rulesets          = $rulesets
        PackageVersioning = $packageVersioning
        Publishing        = $publishing
        Enrolled          = [bool] ($watcher -or $sdkTaker)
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

Export-ModuleMember -Function ConvertFrom-ProjectFile, Read-ProjectFile
