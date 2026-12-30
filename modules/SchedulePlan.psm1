# The schedule plan: whether a scheduled run has a commit to check, one no run of its workflow settled.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

# Why a scheduled run skips the commit it would check, as a run of its workflow settled it, or nothing where none did. A
# run settled the commit where it passed or failed on it, or skipped it as settled already. A run that ended without a
# verdict, cancelled or failed in the infrastructure as -InfrastructureFailure tells, gives the commit one retry, so a
# second such run settles it too. The runs read, newest first, are each completed run that checked its own commit, on
# any event but a pull request, whose run checks a merge, and the scheduled runs back to the first that checked another
# commit. -Record gives the commit a scheduled run checked, and whether it skipped it, and is called for no run older
# than the one that settles the commit.
function Find-SettlingRun {
    param(
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Runs,
        [scriptblock] $Record = { param($Run) [pscustomobject]@{ Commit = $Run.head_sha; Skipped = $false } },
        [scriptblock] $InfrastructureFailure = { param($Run) $false }
    )

    $completed = @($Runs | Where-Object { $_.conclusion } | Sort-Object -Property { [datetimeoffset] $_.created_at } -Descending)
    $withoutVerdict = [System.Collections.Generic.List[string]]::new()
    $readsSchedule = $true

    foreach ($run in $completed) {
        $isSkipped = $false

        if ($run.event -ceq 'schedule') {
            if (-not $readsSchedule) {
                continue
            }

            $checked = & $Record $run

            if (-not $checked -or $checked.Commit -cne $Commit) {
                $readsSchedule = $false
                continue
            }

            $isSkipped = $checked.Skipped
        }
        elseif ($run.event -ceq 'pull_request' -or $run.head_sha -cne $Commit) {
            continue
        }

        if ($isSkipped) {
            return "run $($run.id) skipped it"
        }

        if ($run.conclusion -ceq 'success') {
            return "run $($run.id) passed on it"
        }

        if ($run.conclusion -ceq 'failure' -and -not (& $InfrastructureFailure $run)) {
            return "run $($run.id) failed on it"
        }

        $withoutVerdict.Add("$($run.id)")

        if ($withoutVerdict.Count -ge 2) {
            return "runs $($withoutVerdict[1]) and $($withoutVerdict[0]) ended without a verdict on it, the second as its retry"
        }
    }
}

# Whether a run failed in the infrastructure: a job of it failed without a step of its own failing, as where its runner
# was lost, or where GitHub's Set up job failed before its first step.
function Test-InfrastructureFailure {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Jobs)

    @($Jobs | Where-Object {
            $_.conclusion -ceq 'failure' -and
            @($_.steps | Where-Object { $_.conclusion -ceq 'failure' -and $_.name -cne 'Set up job' }).Count -eq 0
        }).Count -gt 0
}

Export-ModuleMember -Function Find-SettlingRun, Test-InfrastructureFailure
