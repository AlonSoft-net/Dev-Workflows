# The integration branch several agents' work lands through.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Documents.psm1')

function Start-IntegrationBranch {
    <#
    .SYNOPSIS
    Starts an integration branch, integration/<name>, through which several agents' work lands on dev together.

    .DESCRIPTION
    Fetches dev from the remote and makes integration/<name> at its tip, in the repository the agents' worktrees
    share. Each agent works on a branch of its own from it; once its items pass their checks, it rebases its branch
    onto the integration branch's tip and fast-forwards the integration branch to its head:

        git rebase integration/<name>
        git push . HEAD:integration/<name>

    A push to the repository itself moves the branch only by fast-forward, so an agent that finds the branch moved
    rebases again. Once every agent's branch is on it, the branch is pushed, the project's full workflow runs on it in
    CI, and Complete-IntegrationBranch moves dev to the commit that run passed on.

    .PARAMETER Name
    What the integration merges, which names its branch.

    .PARAMETER Path
    The repository, or any worktree of it.

    .PARAMETER Remote
    The remote dev is fetched from.

    .EXAMPLE
    Start-IntegrationBranch -Name preview-28
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')] [string] $Name,
        [string] $Path = (Get-Location).Path,
        [string] $Remote = 'origin'
    )

    $branch = "integration/$Name"
    $existing = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', "refs/heads/$branch"

    if ($existing.Code -eq 0) {
        throw "$branch already exists, at $($existing.Text)."
    }

    $dev = Get-RemoteDev -Path $Path -Remote $Remote

    if ($PSCmdlet.ShouldProcess($Path, "Start $branch at dev's tip, $dev")) {
        $made = Invoke-GitCommand -Path $Path -Arguments 'branch', '--no-track', $branch, $dev

        if ($made.Code -ne 0) {
            throw "Making $branch failed: $($made.Text)"
        }
    }

    [pscustomobject]@{ Branch = $branch; Commit = $dev }
}

# Fast-forwards the local dev to a commit: in the working tree that has it checked out, or as a branch where none has.
# Returns why it stays: the working tree that has it checked out holds a change to a tracked file or an ignored file
# the commit would overwrite, a working tree is rebasing it or bisecting from it, or it holds a commit the given one
# doesn't. Returns nothing where it moved, was there already, or doesn't exist.
function Update-LocalDev {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Commit)

    $local = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', 'refs/heads/dev^{commit}'

    if ($local.Code -ne 0 -or $local.Text -ceq $Commit) {
        return
    }

    if ((Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $local.Text, $Commit).Code -ne 0) {
        return "it holds commits $Commit doesn't"
    }

    $listed = Invoke-GitCommand -Path $Path -Arguments 'worktree', 'list', '--porcelain'

    if ($listed.Code -ne 0) {
        return "git can't list the working trees: $($listed.Text)"
    }

    $worktree = ''
    $current = ''

    foreach ($line in $listed.Text -split "`n") {
        if ($line.StartsWith('worktree ')) { $current = $line.Substring('worktree '.Length) }
        elseif ($line -ceq 'branch refs/heads/dev') { $worktree = $current }
    }

    # A working tree rebasing dev or bisecting from it holds it too, detached, as git branch -D reads it.
    $common = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--path-format=absolute', '--git-common-dir'

    if ($common.Code -ne 0) {
        return "git can't read the repository's folder: $($common.Text)"
    }

    $linkedFolders = Join-Path $common.Text 'worktrees'

    foreach ($gitFolder in @($common.Text) + @(if ([System.IO.Directory]::Exists($linkedFolders)) { [System.IO.Directory]::GetDirectories($linkedFolders) })) {
        foreach ($rebase in 'rebase-merge', 'rebase-apply') {
            $headName = Join-Path $gitFolder $rebase 'head-name'
            if ([System.IO.File]::Exists($headName) -and "$([System.IO.File]::ReadAllLines($headName) | Select-Object -First 1)".Trim() -ceq 'refs/heads/dev') { return 'a working tree is rebasing it' }
        }

        # A rebase with --update-refs lists each branch it moves as it ends, by name, each followed by two commits.
        $updateRefs = Join-Path $gitFolder 'rebase-merge' 'update-refs'
        if ([System.IO.File]::Exists($updateRefs) -and @([System.IO.File]::ReadAllLines($updateRefs) | ForEach-Object { $_.Trim() }) -ccontains 'refs/heads/dev') { return 'a working tree is rebasing it' }

        $bisectStart = Join-Path $gitFolder 'BISECT_START'
        if ([System.IO.File]::Exists((Join-Path $gitFolder 'BISECT_LOG')) -and [System.IO.File]::Exists($bisectStart) -and "$([System.IO.File]::ReadAllLines($bisectStart) | Select-Object -First 1)".Trim() -ceq 'dev') { return 'a working tree is bisecting from it' }
    }

    if (-not $worktree) {
        # Moved only from the commit read above, so a commit made on it meanwhile keeps it where it is.
        $moved = Invoke-GitCommand -Path $Path -Arguments 'update-ref', 'refs/heads/dev', $Commit, $local.Text
        if ($moved.Code -ne 0) { return "git refused to move it: $($moved.Text)" }
        return
    }

    $changes = Invoke-GitCommand -Path $worktree -Arguments 'status', '--porcelain', '--untracked-files=no'

    if ($changes.Code -ne 0) {
        return "git can't read the changes in $worktree, which has it checked out: $($changes.Text)"
    }

    if ($changes.Text) {
        return "$worktree, which has it checked out, holds changes"
    }

    $merged = Invoke-GitCommand -Path $worktree -Arguments 'merge', '--ff-only', '--no-overwrite-ignore', '--quiet', $Commit

    if ($merged.Code -ne 0) {
        return "git refused to fast-forward it in ${worktree}: $($merged.Text)"
    }
}

function Complete-IntegrationBranch {
    <#
    .SYNOPSIS
    Lands an integration branch: moves dev to the commit the project's full workflow passed on there, as CI records
    it, or to that commit rebased onto a dev that gained only roadmap changes since, and removes the branch.

    .DESCRIPTION
    Holds the landing to what the integration run proved, read from CI: the integration branch is pushed, the
    remote's branch is at the local branch's tip, and the project's full workflow passed on a push of the branch at
    that commit. Where that commit is a fast-forward of the remote's dev, it pushes the commit to the remote's dev,
    which moves by fast-forward alone.

    Where the remote's dev moved since the branch's base, and every commit it gained since changes the roadmap alone,
    the command makes the rebase itself, since the primary session commits the roadmap's status straight to dev as
    work starts and ends, while the branch waits:

    1. It makes a detached worktree at the branch's tip, under the repository's .sandbox.
    2. It rebases onto the remote's dev there, moving no branch, which needs git 2.38 or later. A conflict refuses the
       landing, naming the files it's in.
    3. It checks that the rebased tree differs from the verified tip's in the roadmap alone.
    4. It runs the documents check there: Test-DocumentLink, and Test-DocumentStandard with -Standard, given what the
       repository's own documents check gives them.
    5. It removes the worktree, however the landing ends.
    6. It records the landing as a git note on the rebased tip, under refs/notes/landings, which a later run's
       actions/reach counts its change from. The note names the verified commit and the run, a line each:

           verified <the verified tip's full SHA>
           run <the run's id>

       It fetches the remote's refs/notes/landings into a notes ref of the landing's own, adds the note on top there,
       and removes that ref however the landing ends, so the local refs/notes/landings, and another landing from the
       same repository, never change the note it pushes.
    7. It pushes the rebased tip to the remote's dev, and the note's commit to refs/notes/landings, in one atomic
       push. dev moves by fast-forward alone, and so does the notes ref, so where another landing moved the ref
       meanwhile, neither moves, and the command refuses, saying so; the landing is run again. The rebased branch itself is never pushed.

    A landing that needs no rebase writes no note, since dev holds the commit the run passed on.

    It then removes the integration branch, on the remote and locally. Nothing moves where a condition fails: a branch
    not pushed, or moved since it was, is pushed and run again, and a dev that gained any other change, or a rebase
    the documents check fails on, is rebased onto by hand and pushed, and the run repeats.

    The local dev follows it where nothing local is lost: it's fast-forwarded in the working tree that has it checked
    out, where that working tree holds no change to a tracked file, and moved as a branch where none has it checked
    out. It stays where it holds a commit the landed one doesn't, where its working tree holds changes or an ignored
    file the landing would overwrite, or where a working tree is rebasing it or bisecting from it, and a warning says
    why.

    It returns the branch, the commit dev moved to, the commit the run verified, dev's commit before, and the run.

    .PARAMETER Name
    What the integration merges, which names its branch.

    .PARAMETER Workflow
    The file name of the project's full workflow, which runs on a push of the integration branch, such as full.yml.

    .PARAMETER Repository
    The repository on GitHub, as owner/name: the remote's by default.

    .PARAMETER Path
    The repository, or any worktree of it.

    .PARAMETER Remote
    The remote whose dev moves.

    .PARAMETER RoadmapPath
    The roadmap, relative to the repository's root, the one file dev's commits may change while the branch waits:
    docs/roadmap.md by default.

    .PARAMETER Release
    The tag the documents check reads a link into the repository at as a relative link, as Test-DocumentLink takes
    it; empty names none.

    .PARAMETER LinkBranch
    The branches the documents check reads a link into the repository at as a relative link: main by default.

    .PARAMETER PinnedPath
    The folders whose documents link into the repository at the release alone, as Test-DocumentLink takes them.

    .PARAMETER Exclude
    The folders whose documents the documents check leaves out, at any depth.

    .PARAMETER Standard
    Holds the rebased tip's documents to the documentation standard too, as the repository's documents check does
    where its standard input is true.

    .EXAMPLE
    Complete-IntegrationBranch -Name preview-28 -Workflow full.yml -Standard
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')] [string] $Name,
        [Parameter(Mandatory)] [string] $Workflow,
        [string] $Repository = '',
        [string] $Path = (Get-Location).Path,
        [string] $Remote = 'origin',
        [string] $RoadmapPath = 'docs/roadmap.md',
        [string] $Release = '',
        [string[]] $LinkBranch = @('main'),
        [string[]] $PinnedPath = @(),
        [string[]] $Exclude = @('.git', '.sandbox', 'node_modules'),
        [switch] $Standard
    )

    $branch = "integration/$Name"
    $tip = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', "refs/heads/$branch^{commit}"

    if ($tip.Code -ne 0) {
        throw "$branch doesn't exist."
    }

    $fetched = Invoke-GitCommand -Path $Path -Arguments 'fetch', '--quiet', $Remote, "+refs/heads/${branch}:refs/remotes/$Remote/$branch"

    if ($fetched.Code -ne 0) {
        throw "$branch isn't pushed to $Remote; push it, and the integration run runs on it."
    }

    $pushed = (Invoke-GitCommand -Path $Path -Arguments 'rev-parse', "refs/remotes/$Remote/$branch").Text

    if ($pushed -cne $tip.Text) {
        throw "$Remote's $branch is at $pushed, and the local one at $($tip.Text); push it, and the integration run runs on its tip."
    }

    if (-not $Repository) {
        $url = (Invoke-GitCommand -Path $Path -Arguments 'remote', 'get-url', $Remote).Text

        if ($url -notmatch 'github\.com[:/](?<repository>[^/]+/[^/]+?)(\.git)?$') {
            throw "$Remote's address, $url, isn't a GitHub repository's; give -Repository."
        }

        $Repository = $Matches['repository']
    }

    $run = Find-GateRun -Repository $Repository -Workflow $Workflow -Commit $tip.Text -Branch $branch

    if (-not $run) {
        throw "$Workflow hasn't passed on a push of $branch at $($tip.Text); the integration run is that workflow on the branch's tip."
    }

    $dev = Get-RemoteDev -Path $Path -Remote $Remote
    $landing = $tip.Text
    $roadmap = $RoadmapPath.Replace('\', '/').TrimStart('/')
    $remedy = "rebase the branch onto dev, push it, and the integration run repeats"

    if ((Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $dev, $tip.Text).Code -ne 0) {
        $base = Invoke-GitCommand -Path $Path -Arguments 'merge-base', $dev, $tip.Text
        $gained = Invoke-GitCommand -Path $Path -Arguments 'rev-list', "$($base.Text)..$dev"

        if ($base.Code -ne 0 -or $gained.Code -ne 0) {
            throw "dev is at $dev, which $branch doesn't hold, and git couldn't read what dev gained since the branch's base: $($base.Text) $($gained.Text)"
        }

        # Each commit dev gained, a merge against each of its parents, changes the roadmap alone.
        foreach ($commit in @($gained.Output | Where-Object { $_ })) {
            $changed = Invoke-GitCommand -Path $Path -Arguments 'diff-tree', '--no-commit-id', '--name-only', '-r', '-m', '--root', $commit

            if ($changed.Code -ne 0) {
                throw "git couldn't read what $commit on dev changes: $($changed.Text)"
            }

            $others = @($changed.Output | Where-Object { $_ -and $_ -cne $roadmap } | Select-Object -Unique)

            if ($others.Count -gt 0) {
                throw "dev is at $dev, which $branch doesn't hold, and its commit $commit changes $($others -join ', ') beside the roadmap, $roadmap; $remedy."
            }
        }

        $top = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--show-toplevel'

        if ($top.Code -ne 0) {
            throw "git couldn't read the root of the working tree at ${Path}: $($top.Text)"
        }

        $worktree = Join-Path $top.Text '.sandbox' "integration-$Name-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $worktree) -ErrorAction Stop
        $added = Invoke-GitCommand -Path $Path -Arguments 'worktree', 'add', '--quiet', '--detach', $worktree, $tip.Text

        if ($added.Code -ne 0) {
            throw "git couldn't make a worktree at $worktree to rebase $branch onto dev: $($added.Text)"
        }

        try {
            # The rebase moves no branch, whatever git's settings ask, so a refused landing leaves each in place.
            $rebased = Invoke-GitCommand -Path $worktree -Arguments 'rebase', '--quiet', '--no-update-refs', $dev

            if ($rebased.Code -ne 0) {
                $conflicts = @((Invoke-GitCommand -Path $worktree -Arguments 'diff', '--name-only', '--diff-filter=U').Output | Where-Object { $_ })
                $null = Invoke-GitCommand -Path $worktree -Arguments 'rebase', '--abort'
                throw "Rebasing $branch onto dev at $dev conflicts in $(if ($conflicts.Count -gt 0) { $conflicts -join ', ' } else { "what git says: $($rebased.Text)" }); $remedy."
            }

            $landing = (Invoke-GitCommand -Path $worktree -Arguments 'rev-parse', 'HEAD').Text
            $differs = Invoke-GitCommand -Path $Path -Arguments 'diff', '--name-only', $tip.Text, $landing

            if ($differs.Code -ne 0) {
                throw "git couldn't compare the rebased tip, $landing, with the verified one, $($tip.Text): $($differs.Text)"
            }

            $others = @($differs.Output | Where-Object { $_ -and $_ -cne $roadmap })

            if ($others.Count -gt 0) {
                throw "$branch rebased onto dev at $landing differs from the verified tip, $($tip.Text), in $($others -join ', ') beside the roadmap; $remedy."
            }

            $problems = @((Test-DocumentLink -Root $worktree -Repository $Repository -Release $Release -Branch $LinkBranch -PinnedPath $PinnedPath -Exclude $Exclude).Problems)

            if ($Standard) {
                $standardResult = Test-DocumentStandard -Root $worktree -Repository $Repository -Exclude $Exclude
                $problems += @($standardResult.Problems) + @($standardResult.Unrecorded)
            }

            if ($problems.Count -gt 0) {
                throw "The documents check fails on $branch rebased onto dev, at ${landing}: $($problems -join '; '); fix the roadmap on dev, or $remedy."
            }
        }
        finally {
            $removedWorktree = Invoke-GitCommand -Path $Path -Arguments 'worktree', 'remove', '--force', $worktree

            if ($removedWorktree.Code -ne 0) {
                Write-Warning "The worktree the landing rebased $branch in stays at ${worktree}: $($removedWorktree.Text)"
            }
        }
    }

    $rebasedLanding = $landing -cne $tip.Text
    $what = if (-not $rebasedLanding) { "$landing, which run $($run.id) of $Workflow passed on" } else { "$landing, $branch rebased onto dev's roadmap changes from $($tip.Text), which run $($run.id) of $Workflow passed on, with the landing's note naming them" }

    if ($PSCmdlet.ShouldProcess($Remote, "Fast-forward dev from $dev to $what, with the local dev, and remove $branch")) {
        if (-not $rebasedLanding) {
            $moved = Invoke-GitCommand -Path $Path -Arguments 'push', '--quiet', $Remote, "${landing}:refs/heads/dev"

            if ($moved.Code -ne 0) {
                throw "Pushing dev failed, so it stays at ${dev}: $($moved.Text)"
            }
        }
        else {
            # The record of a rebased landing, which a later run counts its reach from: a note on the landed commit
            # naming the commit the run passed on and the run, added on top of the remote's notes and pushed with dev in
            # one atomic push, so a record that moved meanwhile moves neither. The note is made in a notes ref of this
            # landing's own and pushed by its commit, so another landing from the same repository can't change it.
            $own = "refs/notes/landing-$([guid]::NewGuid().ToString('N'))"

            try {
                $record = Sync-LandingRecord -Path $Path -Remote $Remote -Into $own
                $noted = Invoke-GitCommand -Path $Path -Arguments 'notes', "--ref=$own", 'add', '-m', "verified $($tip.Text)`nrun $($run.id)", $landing

                if ($noted.Code -ne 0) {
                    throw "Noting the landing of $landing for $($record.Ref) failed, so dev stays at ${dev}: $($noted.Text)"
                }

                $notes = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', "$own^{commit}"

                if ($notes.Code -ne 0) {
                    throw "Reading the note's commit for $($record.Ref) failed, so dev stays at ${dev}: $($notes.Text)"
                }

                $moved = Invoke-GitCommand -Path $Path -Arguments 'push', '--quiet', '--atomic', $Remote, "${landing}:refs/heads/dev", "$($notes.Text):$($record.Ref)"
            }
            finally {
                $removedOwn = Invoke-GitCommand -Path $Path -Arguments 'update-ref', '-d', $own

                if ($removedOwn.Code -ne 0) {
                    Write-Warning "The notes ref the landing made its note in stays at ${own}: $($removedOwn.Text)"
                }
            }

            if ($moved.Code -ne 0) {
                $now = try { Read-RemoteRef -Path $Path -Remote $Remote -Ref $record.Ref } catch { throw "Pushing dev with $($record.Ref) failed, so neither moved, and dev stays at ${dev}: $($moved.Text); and then $($_.Exception.Message)" }

                if ("$now" -cne $record.Commit) {
                    throw "$Remote's $($record.Ref) moved since the landing read it, from $(if ($record.Commit) { $record.Commit } else { 'none' }) to $(if ($now) { $now } else { 'none' }), so neither it nor dev moved, and dev stays at ${dev}; land the branch again: $($moved.Text)"
                }

                throw "Pushing dev with $($record.Ref) failed, so neither moved, and dev stays at ${dev}: $($moved.Text)"
            }
        }

        foreach ($removal in @(@('push', '--quiet', $Remote, '--delete', $branch), @('branch', '--delete', '--force', $branch))) {
            $removed = Invoke-GitCommand -Path $Path -Arguments $removal

            if ($removed.Code -ne 0) {
                Write-Warning "dev is at $landing, and $branch stays: $($removed.Text)"
            }
        }

        $stays = Update-LocalDev -Path $Path -Commit $landing

        if ($stays) {
            Write-Warning "$Remote's dev is at $landing, and the local dev stays where it is, since $stays"
        }
    }

    [pscustomobject]@{ Branch = $branch; Commit = $landing; Verified = $tip.Text; Previous = $dev; Run = $run.id }
}

Export-ModuleMember -Function Start-IntegrationBranch, Complete-IntegrationBranch
