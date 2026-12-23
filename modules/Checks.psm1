# The checks' results, and the check of the CI watcher.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')

# One check's result: whether it holds, and what it found.
function New-CheckResult {
    param([Parameter(Mandatory)] [string] $Check, [Parameter(Mandatory)] [bool] $Holds, [Parameter(Mandatory)] [string] $Detail)

    [pscustomobject]@{ Check = $Check; Holds = $Holds; Detail = $Detail }
}

# Writes a check's results to the log and the job's summary, and returns how many failed.
function Write-CheckResult {
    param([Parameter(Mandatory)] [string] $Title, [Parameter(Mandatory)] [object[]] $Result)

    Write-Host $Title

    foreach ($item in $Result) {
        Write-Host ('  {0}  {1,-10} {2}' -f $(if ($item.Holds) { 'holds' } else { 'FAILS' }), $item.Check, $item.Detail)
    }

    if ($env:GITHUB_STEP_SUMMARY) {
        $rows = foreach ($item in $Result) {
            '| {0} | {1} | {2} |' -f $item.Check, $(if ($item.Holds) { 'Holds' } else { '**Fails**' }), ($item.Detail -replace '\|', '\|')
        }

        $summary = @("### $Title", '', '| Check | Result | What it found |', '| --- | --- | --- |') + $rows + ''
        Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $summary
    }

    @($Result | Where-Object { -not $_.Holds }).Count
}

function Test-CIWatcher {
    <#
    .SYNOPSIS
    Checks the CI watcher: that its latest successful run started within the last day, and where this machine runs the
    automation sync command, that its last run passed within two days.

    .DESCRIPTION
    Reads the latest successful run of the CI watcher's workflow through gh, and returns its result, which
    Write-CheckResult writes. It holds where that run started within the last day, and fails where it started earlier,
    where the workflow has no successful run, or where its runs can't be read.

    Where SyncRecord exists, as the automation sync command, Sync-Automation.ps1, writes it on this machine, a second
    result holds where the command's last run passed and finished within two days, and fails where it failed, naming
    what failed, where it finished earlier, or where the record can't be read.

    .PARAMETER Repository
    The repository the watcher's workflow runs in, as owner/name.

    .PARAMETER Workflow
    The file name of the watcher's workflow.

    .PARAMETER SyncRecord
    The record of the automation sync command's last run, last-run.json in ~/.dev-workflows/automation unless given.

    .PARAMETER Now
    The time the runs' ages are read from.

    .EXAMPLE
    Write-CheckResult -Title 'The CI watcher' -Result (Test-CIWatcher)
    #>
    [CmdletBinding()]
    param(
        [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository = 'AlonSoft-net/automation',
        [ValidatePattern('^[\w.-]+\.ya?ml$')] [string] $Workflow = 'watch-ci.yml',
        [string] $SyncRecord = (Join-Path $HOME '.dev-workflows' 'automation' 'last-run.json'),
        [datetimeoffset] $Now = [datetimeoffset]::UtcNow
    )

    & {
        try {
            $runs = Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?status=success&per_page=1"
        }
        catch {
            return New-CheckResult -Check 'CI watcher' -Holds $false -Detail "The runs of $Workflow in $Repository couldn't be read: $($_.Exception.Message)"
        }

        $latest = @($runs.workflow_runs) | Select-Object -First 1

        if (-not $latest) {
            return New-CheckResult -Check 'CI watcher' -Holds $false -Detail "$Workflow in $Repository has no successful run"
        }

        $started = [datetimeoffset] $latest.run_started_at
        $hours = ($Now - $started).TotalHours.ToString('0.0', [cultureinfo]::InvariantCulture)
        $at = $started.UtcDateTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)

        if ($started -lt $Now.AddDays(-1)) {
            return New-CheckResult -Check 'CI watcher' -Holds $false -Detail "Its latest successful run started at $at UTC, $hours hours ago, more than a day: $($latest.html_url)"
        }

        New-CheckResult -Check 'CI watcher' -Holds $true -Detail "Its latest successful run started at $at UTC, $hours hours ago: $($latest.html_url)"
    }

    if (-not (Test-Path -LiteralPath $SyncRecord -PathType Leaf)) {
        return
    }

    try {
        $record = Get-Content -LiteralPath $SyncRecord -Raw | ConvertFrom-Json -AsHashtable
        $finished = [datetimeoffset]::Parse("$($record['finishedAt'])", [cultureinfo]::InvariantCulture)
        $passed = $record['passed']

        if ($passed -isnot [bool]) {
            throw 'its passed isn''t true or false.'
        }
    }
    catch {
        return New-CheckResult -Check 'Automation sync' -Holds $false -Detail "Its record $SyncRecord can't be read: $($_.Exception.Message)"
    }

    $at = $finished.UtcDateTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)

    if (-not $passed) {
        New-CheckResult -Check 'Automation sync' -Holds $false -Detail "Its last run, finished at $at UTC, failed: $(@($record['problems']) -join ' ')"
    }
    elseif ($finished -lt $Now.AddDays(-2)) {
        New-CheckResult -Check 'Automation sync' -Holds $false -Detail "Its last run finished at $at UTC, more than two days ago, so its daily run stopped: $SyncRecord"
    }
    else {
        New-CheckResult -Check 'Automation sync' -Holds $true -Detail "Its last run passed, finished at $at UTC"
    }
}

Export-ModuleMember -Function New-CheckResult, Write-CheckResult, Test-CIWatcher
