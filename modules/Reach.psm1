# A change's reach: the parts it reaches, the base it's measured from and the earlier checks it can count.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')

# The parts of a workflow a change can reach, read from one part a line as name: pattern pattern, each pattern a path
# as -clike takes it, where * crosses folders. A blank line, or one starting #, is skipped.
function Read-ReachPart {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $parts = [ordered]@{}
    $number = 0

    foreach ($line in $Text -split '\r?\n') {
        $number++
        $trimmed = $line.Trim()

        if (-not $trimmed -or $trimmed.StartsWith('#')) {
            continue
        }

        if ($trimmed -notmatch '^(?<name>[A-Za-z][\w-]*)\s*:\s*(?<patterns>\S.*)$') {
            throw "Line $number of the parts isn't a name and its patterns, as tests: src/* tests/*."
        }

        if ($parts.Contains($Matches['name'])) {
            throw "Line $number names the part $($Matches['name']) a second time."
        }

        $parts[$Matches['name']] = @($Matches['patterns'] -split '\s+')
    }

    if ($parts.Count -eq 0) {
        throw 'The parts name no part.'
    }

    $parts
}

# Whether a branch matches a pattern as GitHub's branch filters read one: * stands for any characters but /, ** for
# any characters, / among them, and every other character for itself.
function Test-BranchPattern {
    param([Parameter(Mandatory)] [string] $Branch, [Parameter(Mandatory)] [string] $Pattern)

    $expression = [regex]::Escape($Pattern) -replace '\\\*\\\*', '.*' -replace '\\\*', '[^/]*'
    $Branch -cmatch "^$expression$"
}

# The commit a change is counted from: the newest commit a workflow's run passed on that the commit being checked holds.
# A run checked the commit -CheckedCommit gives for it, its own head commit unless the run named another, as a
# scheduled run checking a branch other than the default does, or the commit a run that skipped its own recorded as
# passed. A run it gives no commit for is passed over. A pull request's run checked a merge of the pull request rather
# than the commit it names, so it's passed over too. Nothing where the repository holds no such commit.
function Find-ReachBase {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Runs,
        [scriptblock] $CheckedCommit = { param($Run) $Run.head_sha }
    )

    $passed = $Runs | Where-Object { $_.conclusion -eq 'success' -and $_.event -ne 'pull_request' } |
        Sort-Object -Property { [datetimeoffset] $_.created_at } -Descending

    foreach ($run in $passed) {
        $checked = & $CheckedCommit $run

        if (-not $checked) {
            continue
        }

        if ((Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $checked, $Commit).Code -eq 0) {
            return $checked
        }
    }
}

# Where a landing rebased the commit a workflow's run passed on, that commit and the landing, read from the remote's
# landings' record, which Complete-IntegrationBranch writes: a note on the landed commit, of a verified <commit> line
# and a run <id> line. The notes read are those on the commits -Commit holds that -Base doesn't, or on every commit it
# holds where -Base is empty, newest first. A note counts where its run is among -Runs, passed, on a push rather than a
# pull request, and checked the commit the note names, as -CheckedCommit gives, and where that commit is in the
# repository or the remote serves it by its SHA, which fetches it. The newest note that counts gives the landed commit,
# the verified one and the run; nothing where none counts, or where the remote has no record.
function Find-LandingBase {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Commit,
        [AllowEmptyString()] [string] $Base = '',
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Runs,
        [scriptblock] $CheckedCommit = { param($Run) $Run.head_sha },
        [string] $Remote = 'origin'
    )

    $record = Sync-LandingRecord -Path $Path -Remote $Remote

    if (-not $record.Commit) {
        return
    }

    $listed = Invoke-GitCommand -Path $Path -Arguments 'notes', "--ref=$($record.Into)", 'list'

    if ($listed.Code -ne 0) {
        throw "Listing the notes in $($record.Ref) failed with exit code $($listed.Code): $($listed.Text)"
    }

    # Each note's blob, by the commit it's on.
    $noted = @{}

    foreach ($line in @($listed.Output | Where-Object { $_ })) {
        $blob, $annotated = "$line" -split ' ', 2
        $noted[$annotated] = $blob
    }

    $held = Invoke-GitCommand -Path $Path -Arguments (@('rev-list', $Commit) + @(if ($Base) { "^$Base" }))

    if ($held.Code -ne 0) {
        throw "Listing the commits $Commit holds$(if ($Base) { " that $Base doesn't" }) failed with exit code $($held.Code): $($held.Text)"
    }

    $passed = @($Runs | Where-Object { $_.conclusion -eq 'success' -and $_.event -ne 'pull_request' })

    foreach ($landed in @($held.Output | Where-Object { $noted.ContainsKey($_) })) {
        $note = Invoke-GitCommand -Path $Path -Arguments 'cat-file', 'blob', $noted[$landed]

        if ($note.Code -ne 0) {
            throw "Reading the landing note on $landed in $($record.Ref) failed with exit code $($note.Code): $($note.Text)"
        }

        $verified = @($note.Output | Where-Object { $_ -cmatch '^verified [0-9a-f]{40,64}$' } | ForEach-Object { $_.Substring('verified '.Length) })
        $runId = @($note.Output | Where-Object { $_ -cmatch '^run \d+$' } | ForEach-Object { $_.Substring('run '.Length) })

        if ($verified.Count -ne 1 -or $runId.Count -ne 1) {
            Write-Host "The note on $landed in $($record.Ref) isn't a landing's record, a verified line and a run line, so it's passed over."
            continue
        }

        $run = $passed | Where-Object { "$($_.id)" -ceq $runId[0] } | Select-Object -First 1

        if (-not $run -or (& $CheckedCommit $run) -cne $verified[0]) {
            Write-Host "The landing of $landed names run $($runId[0]), which isn't a passing run of the workflow on $($verified[0]), so it's passed over."
            continue
        }

        if ((Invoke-GitCommand -Path $Path -Arguments 'cat-file', '-e', "$($verified[0])^{commit}").Code -ne 0) {
            $fetched = Invoke-GitCommand -Path $Path -Arguments 'fetch', '--quiet', '--no-tags', $Remote, $verified[0]

            if ($fetched.Code -ne 0) {
                Write-Host "The landing of $landed names $($verified[0]), which $Remote doesn't serve, so it's passed over: $($fetched.Text)"
                continue
            }
        }

        return [pscustomobject]@{ Landed = $landed; Verified = $verified[0]; Run = $run.id }
    }
}

# Why a scheduled run skips a commit earlier scheduled runs checked without passing on it, or nothing where it checks
# the commit. The workflow's completed scheduled runs are read newest first, back to the first that checked another
# commit or passed on this one. A run that failed on the commit settles it, and so does one that skipped it. A run that
# ended without a verdict, cancelled or failed in the infrastructure as -InfrastructureFailure tells, gives the commit one
# retry, so a second such run settles it too. -Record gives the commit a run checked, and whether it skipped it.
function Find-EarlierCheck {
    param(
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Runs,
        [scriptblock] $Record = { param($Run) [pscustomobject]@{ Commit = $Run.head_sha; Skipped = $false } },
        [scriptblock] $InfrastructureFailure = { param($Run) $false }
    )

    $scheduled = $Runs | Where-Object { $_.event -ceq 'schedule' -and $_.conclusion } |
        Sort-Object -Property { [datetimeoffset] $_.created_at } -Descending
    $withoutVerdict = [System.Collections.Generic.List[string]]::new()

    foreach ($run in $scheduled) {
        $checked = & $Record $run

        if (-not $checked -or $checked.Commit -cne $Commit) {
            return
        }

        if ($checked.Skipped) {
            return "run $($run.id) skipped it"
        }

        if ($run.conclusion -ceq 'success') {
            return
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

# The files a change between two commits adds, changes or removes, a renamed file under both its names.
function Get-ChangedFile {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Base, [Parameter(Mandatory)] [string] $Commit)

    $listed = Invoke-GitCommand -Path $Path -Arguments 'diff', '--name-only', '--no-renames', $Base, $Commit

    if ($listed.Code -ne 0) {
        throw "Listing the files changed since $Base failed with exit code $($listed.Code): $($listed.Text)"
    }

    $listed.Output | Where-Object { $_ }
}

# Whether a change reaches each part: whether a file it changed matches one of the part's patterns. With
# -UnnamedReachesAll, a file no part's patterns match reaches every part; without it, that file reaches none.
function Get-ReachedPart {
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Parts,
        [AllowEmptyCollection()] [string[]] $File = @(),
        [switch] $UnnamedReachesAll
    )

    $patterns = @($Parts.Values | ForEach-Object { $_ })
    $unnamed = $UnnamedReachesAll -and @($File | Where-Object { $changed = $_; @($patterns | Where-Object { $changed -clike $_ }).Count -eq 0 }).Count -gt 0
    $reached = [ordered]@{}

    foreach ($name in $Parts.Keys) {
        $reached[$name] = $unnamed -or @($File | Where-Object { $changed = $_; @($Parts[$name] | Where-Object { $changed -clike $_ }).Count -gt 0 }).Count -gt 0
    }

    $reached
}

Export-ModuleMember -Function Read-ReachPart, Test-BranchPattern, Find-ReachBase, Find-LandingBase, Find-EarlierCheck,
    Test-InfrastructureFailure, Get-ChangedFile, Get-ReachedPart
