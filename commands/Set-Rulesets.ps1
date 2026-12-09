#!/usr/bin/env pwsh
#Requires -Version 7

<#
.SYNOPSIS
Holds a repository's default branch and rulesets to Dev Workflows' definitions, and with -Apply makes the rulesets so.

.DESCRIPTION
Holds the repository's default branch to main, as the branches rules set it, and says how to change it where it
differs; -Apply leaves it, since it's a setting of its own. It then reads the rulesets that apply to the repository,
its own and those its organization applies to it, and compares each ruleset the definitions in rulesets/ hold with
the one of the same name, reading ~DEFAULT_BRANCH in a ruleset as the repository's default branch. Each one's result
is written, and so is what -Apply makes of it:

- It holds: the repository's ruleset, or its organization's, is as the definition states.
- It's missing: -Apply creates it.
- It differs: each difference is named, and -Apply updates the repository's ruleset to the definition. An
  organization's ruleset that differs is changed in the organization's settings, which the command leaves alone.

A ruleset of the repository's own that the definitions don't hold is listed and kept: the command never deletes one.
The command fails while a difference remains, so it checks a repository's settings as well as setting them.

.PARAMETER Repository
The repository, as owner/name.

.PARAMETER GateCheck
The name of the status check the project's gate reports, which the Gate ruleset requires, such as Gate.

.PARAMETER PromotionCheck
The name of the status check the project's promotion check reports, which the Promotion ruleset requires.

.PARAMETER TakerApp
The ID of the SDK taker's GitHub App, where the project takes SDK patches through it, which then bypasses each ruleset
that asks dev for a pull request.

.PARAMETER Apply
Creates each ruleset that's missing, and updates each of the repository's own that differs.

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-preview.14/commands/Set-Rulesets.ps1 -Repository <owner>/<repository> -GateCheck Gate -PromotionCheck Promotion

.EXAMPLE
pwsh -NoProfile -File ~/.dev-workflows/v1.0.0-preview.14/commands/Set-Rulesets.ps1 -Repository <owner>/<repository> -GateCheck Gate -PromotionCheck Promotion -Apply -WhatIf
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
    [Parameter(Mandatory)] [string] $GateCheck,
    [Parameter(Mandatory)] [string] $PromotionCheck,
    [ValidateRange(0, [long]::MaxValue)] [long] $TakerApp = 0,
    [switch] $Apply
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'actions' 'DevWorkflows.psm1') -Force

$details = Invoke-GitHubApi -Path "repos/$Repository"
$defaultBranch = $details.default_branch
$definitions = @(Get-RulesetDefinition -GateCheck $GateCheck -PromotionCheck $PromotionCheck -OwnerType $details.owner.type -TakerApp $TakerApp)
$listed = @(Invoke-GitHubApi -Path "repos/$Repository/rulesets?includes_parents=true&per_page=100")
$results = [System.Collections.Generic.List[object]]::new()
$remaining = 0

if ($defaultBranch -ceq 'main') {
    $results.Add((New-CheckResult -Check 'Default branch' -Holds $true -Detail 'Holds: main'))
}
else {
    $remaining++
    $results.Add((New-CheckResult -Check 'Default branch' -Holds $false -Detail "Differs: $defaultBranch rather than main. -Apply leaves it; it's changed in the repository's settings, or by gh repo edit $Repository --default-branch main"))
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
        $differences = @(Compare-Ruleset -Definition $definition -Actual (Invoke-GitHubApi -Path "repos/$Repository/rulesets/$($inherited.id)?includes_parents=true") -DefaultBranch $defaultBranch)

        if ($differences.Count -eq 0) {
            $results.Add((New-CheckResult -Check $name -Holds $true -Detail "Holds, as $($inherited.source)'s ruleset"))
        }
        else {
            $remaining++
            $results.Add((New-CheckResult -Check $name -Holds $false -Detail "$($inherited.source)'s ruleset differs, as $($differences -join '; '); it's changed in $($inherited.source)'s settings"))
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

foreach ($ruleset in $listed | Where-Object { $_.source_type -ceq 'Repository' -and $defined -cnotcontains $_.name }) {
    $results.Add((New-CheckResult -Check $ruleset.name -Holds $true -Detail 'Kept: the definitions hold no ruleset of its name'))
}

$null = Write-CheckResult -Title "$Repository's rulesets" -Result $results.ToArray()

if ($remaining -gt 0) {
    Write-Host "$remaining $(if ($remaining -eq 1) { 'setting differs' } else { 'settings differ' }) from the definitions."
    exit 1
}
