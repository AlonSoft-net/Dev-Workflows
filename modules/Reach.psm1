# A change's reach: the parts it reaches, the base it's measured from and the earlier checks it can count.

Set-StrictMode -Version Latest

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

        $null = & git -C $Path merge-base --is-ancestor $checked $Commit 2>&1

        if ($LASTEXITCODE -eq 0) {
            return $checked
        }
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

# The files a change adds, changes or removes, a renamed file under both its names. -Commit names the commit the change
# ends at; without it, the change ends at the working tree, its untracked files among them.
function Get-ChangedFile {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Base, [string] $Commit)

    $output = if ($Commit) { & git -C $Path diff --name-only --no-renames $Base $Commit 2>&1 } else { & git -C $Path diff --name-only --no-renames $Base 2>&1 }

    if ($LASTEXITCODE -ne 0) {
        throw "Listing the files changed since $Base failed: $($output -join "`n")"
    }

    $output | ForEach-Object { "$_" } | Where-Object { $_ }

    if (-not $Commit) {
        $untracked = & git -C $Path ls-files --others --exclude-standard --full-name 2>&1

        if ($LASTEXITCODE -ne 0) {
            throw "Listing the untracked files failed: $($untracked -join "`n")"
        }

        $untracked | ForEach-Object { "$_" } | Where-Object { $_ }
    }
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

Export-ModuleMember -Function Read-ReachPart, Test-BranchPattern, Find-ReachBase, Find-EarlierCheck,
    Test-InfrastructureFailure, Get-ChangedFile, Get-ReachedPart
