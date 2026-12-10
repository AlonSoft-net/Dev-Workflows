#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Holds a repository's default branch and rulesets to Dev-Workflows' definitions, and with -Apply makes them so.

.DESCRIPTION
Holds the repository's default branch to main, as the branches rules set it. Where it differs, -Apply switches it to
main, and a repository with no main yet is named. It then reads the rulesets that apply to the repository,
its own and those its organization applies to it, and compares each ruleset the definitions in rulesets/ hold with
the one of the same name, reading ~DEFAULT_BRANCH in a ruleset as the repository's default branch. Each one's result
is written, and so is what -Apply makes of it:

- It holds: the repository's ruleset, or its organization's, is as the definition states.
- It's missing: -Apply creates it.
- It differs: each difference is named, and -Apply updates the repository's ruleset to the definition. An
  organization's ruleset that differs is changed in the organization's settings, which the command leaves alone.

An organization's ruleset serves every repository it covers, so an App it lets through that the definition doesn't
name, as the SDK taker's App for the repositories that take SDK patches, is named in its result rather than counted
as a difference.

A ruleset of the repository's own that the definitions don't hold is listed and kept: the command never deletes one.
With -TakerApp, every ruleset that asks dev for a pull request, its own or its organization's, whatever its name, is
held to the App's bypass, and one the definitions don't hold that lacks it is named, with the settings it's changed
in. The command fails while a difference remains, so it checks a repository's settings as well as setting them.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER GateCheck
The name of the status check the project's gate reports, which the Gate ruleset requires, such as Gate.

.PARAMETER PromotionCheck
The name of the status check the project's promotion check reports, which the Promotion ruleset of a release before
1.0.0-preview.21 requires; none for definitions that require none.

.PARAMETER TakerApp
The ID of the SDK taker's GitHub App, where the project takes SDK patches through it, which then bypasses each ruleset
that asks dev for a pull request, the definitions' and every other that applies to the repository.

.PARAMETER DefinitionsDirectory
The folder of ruleset definitions the repository is held to, as rulesets/ holds them in a Dev-Workflows release's
checkout: this checkout's rulesets/ unless given.

.PARAMETER Apply
Switches the default branch to main where the repository has one, before the rulesets, so a ruleset naming
~DEFAULT_BRANCH applies to main. Creates each ruleset that's missing, and updates each of the repository's own that
differs.

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-preview.22/commands/Set-Rulesets.ps1 -Repository <owner>/<repository> -GateCheck Gate

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-preview.22/commands/Set-Rulesets.ps1 -Repository <owner>/<repository> -GateCheck Gate -Apply -WhatIf
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
    [Parameter(Mandatory)] [string] $GateCheck,
    [string] $PromotionCheck = '',
    [ValidateRange(0, [long]::MaxValue)] [long] $TakerApp = 0,
    [string] $DefinitionsDirectory = (Join-Path $PSScriptRoot '..' 'rulesets'),
    [switch] $Apply
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'modules' 'Dev-Workflows.psd1') -Force

if (-not (Test-Path -LiteralPath $DefinitionsDirectory -PathType Container)) {
    throw "The ruleset definitions' folder $DefinitionsDirectory doesn't exist."
}

$details = Invoke-GitHubApi -Path "repos/$Repository"
$defaultBranch = $details.default_branch
$definitions = @(Get-RulesetDefinition -GateCheck $GateCheck -PromotionCheck $PromotionCheck -OwnerType $details.owner.type -TakerApp $TakerApp -Directory $DefinitionsDirectory)
$listed = @(Invoke-GitHubApi -Path "repos/$Repository/rulesets?includes_parents=true&per_page=100")
$results = [System.Collections.Generic.List[object]]::new()
$remaining = 0

if ($defaultBranch -ceq 'main') {
    $results.Add((New-CheckResult -Check 'Default branch' -Holds $true -Detail 'Holds: main'))
}
elseif ($Apply -and $null -eq (Invoke-GitHubApi -Path "repos/$Repository/branches/main" -AllowNotFound)) {
    $remaining++
    $results.Add((New-CheckResult -Check 'Default branch' -Holds $false -Detail "Differs: $defaultBranch rather than main, and the repository has no main for -Apply to switch it to"))
}
elseif ($Apply -and $PSCmdlet.ShouldProcess("$Repository's default branch", "Switch it from $defaultBranch to main")) {
    $null = Invoke-GitHubApi -Path "repos/$Repository" -Method PATCH -Body @{ default_branch = 'main' }
    $results.Add((New-CheckResult -Check 'Default branch' -Holds $true -Detail "Switched from $defaultBranch to main"))
    $defaultBranch = 'main'
}
else {
    $remaining++
    $results.Add((New-CheckResult -Check 'Default branch' -Holds $false -Detail "Differs: $defaultBranch rather than main; -Apply switches it to main"))
}

foreach ($definition in $definitions) {
    $name = $definition['name']
    $own = $listed | Where-Object { $_.source_type -ceq 'Repository' -and $_.name -ceq $name } | Select-Object -First 1
    $inherited = $listed | Where-Object { $_.source_type -cne 'Repository' -and $_.name -ceq $name } | Select-Object -First 1

    if ($own) {
        $differences = @(Compare-Ruleset -Definition $definition -Actual (Invoke-GitHubApi -Path "repos/$Repository/rulesets/$($own.id)") -DefaultBranch $defaultBranch)

        if ($differences.Count -eq 0) {
            $results.Add((New-CheckResult -Check $name -Holds $true -Detail 'Holds'))
        }
        elseif ($Apply -and $PSCmdlet.ShouldProcess("$Repository's ruleset $name", "Update it to the definition: $($differences -join '; ')")) {
            $null = Invoke-GitHubApi -Path "repos/$Repository/rulesets/$($own.id)" -Method PUT -Body $definition
            $results.Add((New-CheckResult -Check $name -Holds $true -Detail "Updated, as $($differences -join '; ')"))
        }
        else {
            $remaining++
            $results.Add((New-CheckResult -Check $name -Holds $false -Detail "Differs, as $($differences -join '; '); -Apply updates it"))
        }
    }
    elseif ($inherited) {
        $held = Invoke-GitHubApi -Path "repos/$Repository/rulesets/$($inherited.id)?includes_parents=true"
        # An organization's ruleset serves every repository it covers, so an App it lets through that the definition
        # doesn't name, as the SDK taker's for the repositories that take SDK patches, is named rather than a difference.
        $definedActors = @($definition['bypass_actors'] | ForEach-Object { "$($_['actor_type']):$($_['actor_id'])" })
        $apps = @($held.bypass_actors | Where-Object {
                $_ -and $_.actor_type -ceq 'Integration' -and $definedActors -cnotcontains "Integration:$($_.actor_id)"
            })
        $wanted = $definition

        if ($apps.Count -gt 0) {
            $wanted = $definition | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
            $wanted['bypass_actors'] = @($wanted['bypass_actors']) +
                @($apps | ForEach-Object { [ordered]@{ actor_id = $_.actor_id; actor_type = 'Integration'; bypass_mode = $_.bypass_mode } })
        }

        $differences = @(Compare-Ruleset -Definition $wanted -Actual $held -DefaultBranch $defaultBranch)
        $through = if ($apps.Count -gt 0) { ", which also lets through the App $(@($apps | ForEach-Object { $_.actor_id }) -join ', ')" } else { '' }

        if ($differences.Count -eq 0) {
            $results.Add((New-CheckResult -Check $name -Holds $true -Detail "Holds, as $($inherited.source)'s ruleset$through"))
        }
        else {
            $remaining++
            $results.Add((New-CheckResult -Check $name -Holds $false -Detail "$($inherited.source)'s ruleset$(if ($through) { "$through," }) differs, as $($differences -join '; '); it's changed in $($inherited.source)'s settings"))
        }
    }
    elseif ($Apply -and $PSCmdlet.ShouldProcess("$Repository's rulesets", "Create $name, $(Format-RulesetSummary -Ruleset $definition)")) {
        $null = Invoke-GitHubApi -Path "repos/$Repository/rulesets" -Method POST -Body $definition
        $results.Add((New-CheckResult -Check $name -Holds $true -Detail "Created: $(Format-RulesetSummary -Ruleset $definition)"))
    }
    else {
        $remaining++
        $results.Add((New-CheckResult -Check $name -Holds $false -Detail "Missing; -Apply creates it: $(Format-RulesetSummary -Ruleset $definition)"))
    }
}

$defined = @($definitions | ForEach-Object { $_['name'] })

foreach ($ruleset in $listed | Where-Object { $defined -cnotcontains $_.name }) {
    $own = $ruleset.source_type -ceq 'Repository'
    $blocksTaker = $false

    if ($TakerApp -gt 0) {
        $held = Invoke-GitHubApi -Path "repos/$Repository/rulesets/$($ruleset.id)$(if (-not $own) { '?includes_parents=true' })"
        $bypassed = @($held.bypass_actors | Where-Object {
                $_ -and $_.actor_type -ceq 'Integration' -and "$($_.actor_id)" -ceq "$TakerApp" -and $_.bypass_mode -ceq 'always'
            }).Count -gt 0
        $blocksTaker = (Test-PullRequestToDev -Ruleset $held -DefaultBranch $defaultBranch) -and -not $bypassed
    }

    if ($blocksTaker) {
        $remaining++
        $settings = if ($own) { "the repository's settings" } else { "$($ruleset.source)'s settings" }
        $detail = "Asks dev for a pull request, and the taker's App $TakerApp doesn't bypass it always; -Apply leaves it, as the " +
            "definitions hold no ruleset of its name, and it's changed in $settings"
        $results.Add((New-CheckResult -Check $ruleset.name -Holds $false -Detail $detail))
    }
    elseif ($own) {
        $results.Add((New-CheckResult -Check $ruleset.name -Holds $true -Detail 'Kept: the definitions hold no ruleset of its name'))
    }
}

$null = Write-CheckResult -Title "$Repository's rulesets" -Result $results.ToArray()

if ($remaining -gt 0) {
    Write-Host "$remaining $(if ($remaining -eq 1) { 'setting differs' } else { 'settings differ' }) from the definitions."
    exit 1
}
