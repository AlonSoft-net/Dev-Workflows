# The rulesets Dev-Workflows defines, and how a repository's rulesets compare with them.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

$rulesetDirectory = Join-Path (Split-Path -Parent $PSScriptRoot) 'rulesets'

# The rulesets Dev-Workflows defines, read from rulesets/, with the project's own names for its gate's and its
# promotion's status checks in place of {gate} and {promotion}, the latter only in an earlier release's definitions,
# which fail without its name. A repository under a user, where an organization's
# admins can't be named, is bypassed by its own admins instead. Where the project takes SDK patches through the SDK
# taker, the taker's App, by its ID, also bypasses each ruleset that asks dev for a pull request.
function Get-RulesetDefinition {
    param(
        [Parameter(Mandatory)] [string] $GateCheck,
        [string] $PromotionCheck = '',
        [ValidateSet('Organization', 'User')] [string] $OwnerType = 'Organization',
        [ValidateRange(0, [long]::MaxValue)] [long] $TakerApp = 0,
        [string] $Directory = $rulesetDirectory
    )

    $checks = @{ '{gate}' = $GateCheck; '{promotion}' = $PromotionCheck }

    foreach ($file in Get-ChildItem -LiteralPath $Directory -Filter '*.json' -File | Sort-Object -Property Name) {
        $definition = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable

        foreach ($rule in @($definition['rules'])) {
            if ($rule.Contains('parameters') -and $rule['parameters'].Contains('required_status_checks')) {
                foreach ($check in @($rule['parameters']['required_status_checks'])) {
                    if (-not $checks.ContainsKey($check['context'])) {
                        throw "$($file.Name) requires the check $($check['context']), which isn't {gate} or {promotion}."
                    }

                    if (-not $checks[$check['context']]) {
                        throw "$($file.Name) requires the project's check $($check['context']), and none is named for it."
                    }

                    $check['context'] = $checks[$check['context']]
                }
            }
        }

        if ($OwnerType -eq 'User') {
            foreach ($actor in @($definition['bypass_actors'])) {
                if ($actor['actor_type'] -ceq 'OrganizationAdmin') {
                    $actor['actor_type'] = 'RepositoryRole'
                    $actor['actor_id'] = 5
                }
            }
        }

        $asksForPullRequest = @($definition['rules'] | Where-Object { $_['type'] -ceq 'pull_request' }).Count -gt 0

        if ($TakerApp -gt 0 -and $asksForPullRequest -and @($definition['conditions']['ref_name']['include']) -ccontains 'refs/heads/dev') {
            $definition['bypass_actors'] = @($definition['bypass_actors']) + [ordered]@{ actor_id = $TakerApp; actor_type = 'Integration'; bypass_mode = 'always' }
        }

        $definition
    }
}

# Whether a ruleset as GitHub holds it asks dev for a pull request: it's an active branch ruleset with a pull_request
# rule, and its refs take in refs/heads/dev, ~ALL taking in every branch and ~DEFAULT_BRANCH the repository's default.
function Test-PullRequestToDev {
    param([Parameter(Mandatory)] [object] $Ruleset, [string] $DefaultBranch = '')

    $held = $Ruleset | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable

    if ("$($held['target'])" -cne 'branch' -or "$($held['enforcement'])" -cne 'active' -or
        @($held['rules'] | Where-Object { $_ -and $_['type'] -ceq 'pull_request' }).Count -eq 0) {
        return $false
    }

    $refs = if ($held['conditions'] -and $held['conditions']['ref_name']) { $held['conditions']['ref_name'] } else { @{} }
    $takesIn = {
        param($Ref)
        $Ref -ceq '~ALL' -or ($Ref -ceq '~DEFAULT_BRANCH' -and $DefaultBranch -ceq 'dev') -or
        ($Ref -notlike '~*' -and (Test-BranchPattern -Branch 'refs/heads/dev' -Pattern $Ref))
    }

    @($refs['include'] | Where-Object { $_ -and (& $takesIn $_) }).Count -gt 0 -and
    @($refs['exclude'] | Where-Object { $_ -and (& $takesIn $_) }).Count -eq 0
}

# A ruleset's refs, rules and bypass in a line, as a report names them.
function Format-RulesetSummary {
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Ruleset)

    $rules = foreach ($rule in @($Ruleset['rules'])) {
        $checks = if ($rule.Contains('parameters') -and $rule['parameters'].Contains('required_status_checks')) {
            ' ' + ((@($rule['parameters']['required_status_checks']) | ForEach-Object { $_['context'] }) -join ', ')
        }

        "$($rule['type'])$checks"
    }

    $bypass = @($Ruleset['bypass_actors'] | ForEach-Object { $_['actor_type'] + $(if ($null -ne $_['actor_id'] -and $_['actor_type'] -cne 'OrganizationAdmin') { " $($_['actor_id'])" }) })
    "$($Ruleset['target']) $($Ruleset['conditions']['ref_name']['include'] -join ', '): $($rules -join '; '); bypassed by $(if ($bypass) { $bypass -join ', ' } else { 'nobody' })"
}

# The differences between a ruleset as GitHub holds it and its definition, one line each: its target, enforcement,
# refs, rules and bypass. ~DEFAULT_BRANCH is read as the repository's default branch, so a ruleset naming it holds
# only where that's the branch the definition names. A rule's parameters are compared as far as the definition states
# them, so a parameter GitHub adds later isn't a difference, and an organization's admins match whatever id GitHub
# gives them.
function Compare-Ruleset {
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Definition,
        [Parameter(Mandatory)] [object] $Actual,
        [string] $DefaultBranch = ''
    )

    $held = $Actual | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
    $show = { param($Value) if ($Value -is [string]) { $Value } else { ConvertTo-Json -InputObject $Value -Depth 10 -Compress } }

    foreach ($field in 'target', 'enforcement') {
        if ("$($held[$field])" -cne "$($Definition[$field])") {
            "its $field is $($held[$field]) rather than $($Definition[$field])"
        }
    }

    $resolve = { param($Ref) if ($Ref -ceq '~DEFAULT_BRANCH' -and $DefaultBranch) { "refs/heads/$DefaultBranch" } else { $Ref } }
    $name = { param($Ref) if ($Ref -ceq '~DEFAULT_BRANCH' -and $DefaultBranch) { "~DEFAULT_BRANCH (refs/heads/$DefaultBranch here)" } else { $Ref } }

    foreach ($side in 'include', 'exclude') {
        $wanted = @($Definition['conditions']['ref_name'][$side])
        $heldRefs = @(if ($held['conditions'] -and $held['conditions']['ref_name']) { $held['conditions']['ref_name'][$side] })
        $want = @($wanted | ForEach-Object { & $resolve $_ } | Sort-Object -Unique)
        $have = @($heldRefs | ForEach-Object { & $resolve $_ } | Sort-Object -Unique)

        if (($have -join ',') -cne ($want -join ',')) {
            $haveText = @($heldRefs | ForEach-Object { & $name $_ }) -join ', '
            "it $(if ($side -eq 'include') { 'applies to' } else { 'leaves out' }) $(if ($haveText) { $haveText } else { 'nothing' }) rather than $(if ($want) { $want -join ', ' } else { 'nothing' })"
        }
    }

    $heldRules = @{}

    foreach ($rule in @($held['rules'])) {
        $heldRules[$rule['type']] = $rule
    }

    foreach ($rule in @($Definition['rules'])) {
        $type = $rule['type']

        if (-not $heldRules.ContainsKey($type)) {
            "it lacks the rule $type"
            continue
        }

        if (-not $rule.Contains('parameters')) {
            continue
        }

        $parameters = $heldRules[$type]['parameters']

        foreach ($name in $rule['parameters'].Keys) {
            # Assigned directly, so a list of one stays a list.
            $want = $rule['parameters'][$name]
            $have = $null

            if ($parameters -and $parameters.Contains($name)) {
                $have = $parameters[$name]
            }
            elseif ($want -is [bool]) {
                # GitHub leaves a boolean parameter out at false, its default.
                $have = $false
            }

            # A list compares as a set, and a list of status checks by their names.
            $wantText, $haveText = foreach ($value in $want, $have) {
                if ($value -is [System.Collections.IList]) {
                    (@($value | ForEach-Object { if ($_ -is [System.Collections.IDictionary]) { $_['context'] } else { "$_" } }) | Sort-Object) -join ', '
                }
                else {
                    & $show $value
                }
            }

            if ($haveText -cne $wantText) {
                "its rule ${type}'s $name is $(if ($null -eq $have) { 'unset' } else { $haveText }) rather than $wantText"
            }
        }
    }

    $definedTypes = @($Definition['rules'] | ForEach-Object { $_['type'] })

    foreach ($type in $heldRules.Keys | Sort-Object) {
        if ($definedTypes -cnotcontains $type) {
            "it holds the rule $type, which the definition doesn't"
        }
    }

    $actorOf = { param($Actor) "$($Actor['actor_type']):$(if ($Actor['actor_type'] -ceq 'OrganizationAdmin') { '' } else { $Actor['actor_id'] }):$($Actor['bypass_mode'])" }
    $wantActors = @($Definition['bypass_actors'] | ForEach-Object { & $actorOf $_ } | Sort-Object)
    $haveActors = @($held['bypass_actors'] | Where-Object { $_ } | ForEach-Object { & $actorOf $_ } | Sort-Object)

    if (($haveActors -join ',') -cne ($wantActors -join ',')) {
        "it's bypassed by $(if ($haveActors) { $haveActors -join ', ' } else { 'nobody' }) rather than $(if ($wantActors) { $wantActors -join ', ' } else { 'nobody' })"
    }
}

# Whether a branch matches a pattern as GitHub's branch filters read one: * stands for any characters but /, ** for
# any characters, / among them, and every other character for itself.
function Test-BranchPattern {
    param([Parameter(Mandatory)] [string] $Branch, [Parameter(Mandatory)] [string] $Pattern)

    $expression = [regex]::Escape($Pattern) -replace '\\\*\\\*', '.*' -replace '\\\*', '[^/]*'
    $Branch -cmatch "^$expression$"
}

Export-ModuleMember -Function Get-RulesetDefinition, Test-PullRequestToDev, Format-RulesetSummary, Compare-Ruleset, Test-BranchPattern
