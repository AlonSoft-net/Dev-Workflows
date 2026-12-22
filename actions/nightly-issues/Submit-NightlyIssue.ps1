#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Files each job the nightly run failed as an issue, or adds the night to the issue open for it.

.DESCRIPTION
Reads the run's jobs and their results, as the workflow's needs context gives them. A job that failed has one issue,
titled for it and labeled, while it fails: a failure without an open issue opens one, and a failure that comes back
adds a comment to the issue open for it. Each names the commit of the branch that failed, and the run. A run without
a failure files nothing. The repository is the one GH_REPO names, read and written through gh, and the label is
created where the repository lacks it. A call gh refuses fails the step, naming what it was and what gh said.

.PARAMETER Results
The run's jobs and their results, as JSON, as toJSON(needs) gives them.

.PARAMETER Commit
The commit the run checked; empty where the run failed before it read one.

.PARAMETER Branch
The branch the run checked.

.PARAMETER Run
The run's address.

.PARAMETER Label
The label each issue carries, by which the open ones are found.

.EXAMPLE
./Submit-NightlyIssue.ps1 -Results '{"tests":{"result":"failure"}}' -Commit 0123abc -Run https://github.com/<owner>/<repository>/actions/runs/1 -WhatIf
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $Results,
    [string] $Commit = '',
    [string] $Branch = 'dev',
    [Parameter(Mandatory)] [string] $Run,
    [string] $Label = 'nightly'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' '..' 'modules' 'Dev-Workflows.psd1') -Force

# Runs gh and returns what it printed to its output, or fails where gh fails, naming what was being done, what gh said
# and its exit code.
function Invoke-Gh {
    param([Parameter(Mandatory)] [string] $What, [Parameter(Mandatory)] [string[]] $Arguments)

    $called = Invoke-NativeCommand -Command gh -Arguments $Arguments

    if ($called.Code -ne 0) {
        throw "$What failed with exit code $($called.Code): $($called.Text -replace '\s+', ' ')"
    }

    $called.Output -join "`n"
}

$jobs = $Results | ConvertFrom-Json -AsHashtable
$failed = @($jobs.Keys | Where-Object { $jobs[$_]['result'] -ceq 'failure' } | Sort-Object)

if ($failed.Count -eq 0) {
    Write-Host "The nightly run's failures: none."
    return
}

$labels = @(Invoke-Gh -What 'Reading the labels' -Arguments 'label', 'list', '--limit', '500', '--json', 'name' | ConvertFrom-Json)

if (@($labels | Where-Object { $_.name -ceq $Label }).Count -eq 0 -and $PSCmdlet.ShouldProcess("the label $Label", 'Create')) {
    $null = Invoke-Gh -What "Creating the label $Label" -Arguments 'label', 'create', $Label, '--description', 'A check the nightly run failed', '--color', 'B60205'
}

$open = @(Invoke-Gh -What 'Reading the open issues' -Arguments 'issue', 'list', '--state', 'open', '--label', $Label, '--limit', '500', '--json', 'number,title' | ConvertFrom-Json)
$checked = if ($Commit) { "$Branch's commit $Commit" } else { "$Branch, before the run read its commit" }

foreach ($job in $failed) {
    $title = "The nightly run fails in $job"
    $body = "The nightly run failed in $job on $checked, in $Run."
    $issue = $open | Where-Object { $_.title -ceq $title } | Select-Object -First 1

    if ($issue) {
        if ($PSCmdlet.ShouldProcess("issue #$($issue.number)", "Add the failure of $job")) {
            $null = Invoke-Gh -What "Adding the failure of $job to issue #$($issue.number)" -Arguments 'issue', 'comment', "$($issue.number)", '--body', $body
        }
    }
    elseif ($PSCmdlet.ShouldProcess('the open issues', "Open an issue for the failure of $job")) {
        $null = Invoke-Gh -What "Opening an issue for the failure of $job" -Arguments 'issue', 'create', '--title', $title, '--body', $body, '--label', $Label
    }
}

Write-Host "The nightly run's failures: $($failed -join ', ')."
