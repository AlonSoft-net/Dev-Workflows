# The landing of a change on dev once its affected set passes, the records of the reviews and walks a landing needs,
# and the integration branch a batch of agents' work lands on together.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'AffectedSet.psm1')

# The worktree slot a landing works in, in the main working tree, unless -Snapshot names another.
$landingSlot = '.sandbox', 'worktrees', 'landing'

# The oldest git a landing runs with: its rebase drops a commit its target already holds through cherry-pick's
# --empty=drop, which git 2.45 added.
$minimumGitVersion = [version]'2.45.0'

# Reads the version git reports, as in "git version 2.51.0.windows.2". A test replaces it in the module's scope, to give
# a version no git installed here has.
$readGitVersion = { Invoke-GitCommand -Path (Get-Location).Path -Arguments '--version' }

# Runs git, and returns what it gave; throws where git fails, naming what failed and what git said.
function Invoke-LandingGit {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Arguments, [Parameter(Mandatory)] [string] $What)

    $called = Invoke-GitCommand -Path $Path -Arguments $Arguments

    if ($called.Code -ne 0) {
        throw "$What failed: $($called.Text)"
    }

    $called
}

function Start-IntegrationBranch {
    <#
    .SYNOPSIS
    Starts an integration branch, integration/<name>, at dev's tip, on which a batch of agents' work lands together.

    .DESCRIPTION
    Fetches dev from the remote and makes integration/<name> at its tip, in the repository the agents' worktrees
    share. The branch stays on the machine. Each agent works on a branch of its own from it, and once the agent's items
    pass their checks, the orchestrator lands its branch on the integration branch, which rebases it where the
    integration branch moved and builds each commit the rebase changed:

        Complete-Landing -Branch feature/item -Onto integration/<name>

    Once every agent's branch is on it, the orchestrator lands the integration branch on dev, which runs the combined
    result's affected set before dev moves:

        Complete-Landing -Branch integration/<name>

    .PARAMETER Name
    What the integration merges, which names its branch.

    .PARAMETER Path
    The repository, or any worktree of it.

    .PARAMETER Remote
    The remote dev is fetched from.

    .EXAMPLE
    Start-IntegrationBranch -Name rc-11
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
        $null = Invoke-LandingGit -Path $Path -Arguments 'branch', '--no-track', $branch, $dev -What "Making $branch"
    }

    [pscustomobject]@{ Branch = $branch; Commit = $dev }
}

# The working tree that has a branch checked out, or nothing where none has.
function Get-BranchWorktree {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Branch)

    $listed = Invoke-LandingGit -Path $Path -Arguments 'worktree', 'list', '--porcelain' -What 'Listing the working trees'
    $current = ''

    foreach ($line in $listed.Text -split "`n") {
        if ($line.StartsWith('worktree ')) { $current = $line.Substring('worktree '.Length) }
        elseif ($line -ceq "branch refs/heads/$Branch") { return $current }
    }
}

# Why a working tree holds a branch while it's detached: it's rebasing the branch or bisecting from it, as git branch -D
# reads it. Nothing where none does.
function Get-BranchHold {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Branch)

    $ref = "refs/heads/$Branch"
    $common = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--path-format=absolute', '--git-common-dir'

    if ($common.Code -ne 0) {
        return "git can't read the repository's folder: $($common.Text)"
    }

    $linkedFolders = Join-Path $common.Text 'worktrees'

    foreach ($gitFolder in @($common.Text) + @(if ([System.IO.Directory]::Exists($linkedFolders)) { [System.IO.Directory]::GetDirectories($linkedFolders) })) {
        foreach ($rebase in 'rebase-merge', 'rebase-apply') {
            $headName = Join-Path $gitFolder $rebase 'head-name'
            if ([System.IO.File]::Exists($headName) -and "$([System.IO.File]::ReadAllLines($headName) | Select-Object -First 1)".Trim() -ceq $ref) { return 'a working tree is rebasing it' }
        }

        # A rebase with --update-refs lists each branch it moves as it ends, by name, each followed by two commits.
        $updateRefs = Join-Path $gitFolder 'rebase-merge' 'update-refs'
        if ([System.IO.File]::Exists($updateRefs) -and @([System.IO.File]::ReadAllLines($updateRefs) | ForEach-Object { $_.Trim() }) -ccontains $ref) { return 'a working tree is rebasing it' }

        $bisectStart = Join-Path $gitFolder 'BISECT_START'
        if ([System.IO.File]::Exists((Join-Path $gitFolder 'BISECT_LOG')) -and [System.IO.File]::Exists($bisectStart) -and "$([System.IO.File]::ReadAllLines($bisectStart) | Select-Object -First 1)".Trim() -ceq $Branch) { return 'a working tree is bisecting from it' }
    }
}

# Brings a local branch level with a landed commit where nothing local is lost: fast-forwards it where the landed commit
# holds it, and where the landing rebased it from -From, moves it to the landed commit, or rebases onto it the commits it
# gained since. It moves in the working tree that has it checked out, or as a branch where none has. Returns why it
# stays: the working tree that has it checked out holds a change to a tracked file or an ignored file the move would
# overwrite, a working tree is rebasing it or bisecting from it, the rebase of its own commits conflicts, or it holds a
# commit the landed one doesn't. Returns nothing where it moved, was there already, or doesn't exist.
function Update-LocalBranch {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Branch, [Parameter(Mandatory)] [string] $Commit, [string] $From)

    $ref = "refs/heads/$Branch"
    $local = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', "$ref^{commit}"

    if ($local.Code -ne 0 -or $local.Text -ceq $Commit) {
        return
    }

    $isHeld = (Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $local.Text, $Commit).Code -eq 0
    $isRebased = -not $isHeld -and $From -and (Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $From, $local.Text).Code -eq 0

    if (-not $isHeld -and -not $isRebased) {
        return "it holds commits $Commit doesn't"
    }

    try {
        $worktree = Get-BranchWorktree -Path $Path -Branch $Branch
    }
    catch {
        return "git can't list the working trees: $($_.Exception.Message)"
    }

    $hold = Get-BranchHold -Path $Path -Branch $Branch

    if ($hold) {
        return $hold
    }

    $gained = $isRebased -and $local.Text -cne $From

    if (-not $worktree) {
        if ($gained) {
            return "it gained commits since the landing's tip, $From, and no working tree has it checked out to rebase them in: git rebase --onto $Commit $From $Branch"
        }

        # Moved only from the commit read above, so a commit made on it meanwhile keeps it where it is.
        $moved = Invoke-GitCommand -Path $Path -Arguments 'update-ref', $ref, $Commit, $local.Text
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

    if ($gained) {
        $rebased = Invoke-GitCommand -Path $worktree -Arguments 'rebase', '--quiet', '--no-update-refs', '--onto', $Commit, $From

        if ($rebased.Code -ne 0) {
            $conflicts = @((Invoke-GitCommand -Path $worktree -Arguments 'diff', '--name-only', '--diff-filter=U').Output | Where-Object { $_ })
            $null = Invoke-GitCommand -Path $worktree -Arguments 'rebase', '--abort'
            return "rebasing the commits it gained since $From onto it in $worktree conflicts in $(if ($conflicts.Count -gt 0) { $conflicts -join ', ' } else { "what git says: $($rebased.Text)" })"
        }

        return
    }

    # A fast-forward, or a move to the commit its tip was rebased to, which overwrites no ignored file.
    $moved = if ($isHeld) {
        Invoke-GitCommand -Path $worktree -Arguments 'merge', '--ff-only', '--no-overwrite-ignore', '--quiet', $Commit
    }
    else {
        Invoke-GitCommand -Path $worktree -Arguments 'checkout', '--quiet', '--no-overwrite-ignore', '-B', $Branch, $Commit
    }

    if ($moved.Code -ne 0) {
        return "git refused to move it in ${worktree}: $($moved.Text)"
    }
}

# Checks out a commit in the landing's snapshot, detached: a worktree slot of the repository, made where it's missing,
# locked and kept for its build output. Throws where the slot is another repository's or holds anything beyond its
# commit, which would widen the change.
function Enter-LandingSnapshot {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Snapshot, [Parameter(Mandatory)] [string] $Commit, [Parameter(Mandatory)] [string] $Common)

    if (-not (Test-Path -LiteralPath $Snapshot)) {
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Snapshot) -ErrorAction Stop -WhatIf:$false
        $null = Invoke-LandingGit -Path $Path -Arguments 'worktree', 'add', '--quiet', '--lock', '--reason', 'the landing''s snapshot, kept for its build output', '--detach', $Snapshot, $Commit -What "Making the landing's snapshot at $Snapshot"
        return
    }

    $own = Invoke-GitCommand -Path $Snapshot -Arguments 'rev-parse', '--path-format=absolute', '--git-common-dir'

    if ($own.Code -ne 0 -or [System.IO.Path]::GetFullPath($own.Text) -cne [System.IO.Path]::GetFullPath($Common)) {
        throw "The landing's snapshot, $Snapshot, isn't a worktree of the repository at $Path."
    }

    $held = Invoke-LandingGit -Path $Snapshot -Arguments 'status', '--porcelain', '--untracked-files=all' -What "Reading the changes in the landing's snapshot, $Snapshot"

    if ($held.Text) {
        throw "The landing's snapshot, $Snapshot, holds what its commit doesn't: $(@($held.Output | Where-Object { $_ } | ForEach-Object { $_.Substring(3) }) -join ', '). A landing works only where nothing widens the change."
    }

    $null = Invoke-LandingGit -Path $Snapshot -Arguments 'checkout', '--quiet', '--detach', $Commit -What "Checking out $Commit in the landing's snapshot"
}

function Complete-Landing {
    <#
    .SYNOPSIS
    Lands a branch on dev once its affected set passes on the machine, or an agent's branch on its batch's integration
    branch, rebasing it where its target moved and building each commit the rebase changed.

    .DESCRIPTION
    Works in a snapshot: a worktree slot detached at the branch's tip, .sandbox/worktrees/landing in the main working
    tree unless -Snapshot names another, made where it's missing, locked, and kept for its build output. The slot
    holds nothing beyond its commit, so no file a working tree holds widens the change. One landing at a time holds a
    slot, from checking out its commit to moving its target, and another landing that names it refuses. The landing:

    1. Rebases the branch onto its target where the target moved: the remote's dev, fetched, or the branch -Onto
       names. It replays each of the branch's commits in turn in the snapshot, so it knows the commit each one became,
       and moves no branch. A commit whose change the target already holds is dropped. A conflict refuses the landing,
       naming its files, and so does a merge among the branch's commits.
    2. Builds each commit the rebase rewrote whose build inputs it changed: for each check that builds, it compares
       the hash of its inputs at the commit, as the record of passes reads them, with the hash at the commit it was
       rewritten from, and where they differ and no recorded pass covers them, runs the check whole and records its
       pass. A rebase that brings in only what no build reads builds nothing. On dev, the tip builds in its affected
       set.
    3. On dev, reads the records of each kind -Require names, as Add-ReviewRecord makes them, and refuses where one
       doesn't cover a path the change holds at the content the tip holds, naming the paths.
    4. On dev, runs the tip's affected set in the snapshot, from dev, through Invoke-AffectedSet: a check a recorded
       pass covers skips, every other check the machine can run runs, and a check that runs in CI is named. A check
       that fails refuses the landing, and so does a snapshot that holds anything but the tip once the set has run.
    5. Moves its target to the tip, by fast-forward alone: it pushes the tip to the remote's dev, which refuses where
       dev moved meanwhile, and the landing is run again; or it moves -Onto from the commit it read, where no working
       tree has that branch checked out.
    6. Removes the branch it landed where it's an integration branch landed on dev, or a branch landed on -Onto, at
       the commit that landed: a branch that moved meanwhile, or that a working tree has checked out, is rebasing or
       is bisecting from, stays, and a warning says why.
    7. Brings the local branch level otherwise, and the local dev with a landing on dev, where nothing local is lost:
       each is fast-forwarded where the landed commit holds it, moved to the landed commit where the landing rebased
       its tip, and its own commits since rebased onto the landed commit, in the working tree that has it checked out,
       where that working tree holds no change to a tracked file, or as a branch where none has it checked out. Each
       stays where it holds a commit the landing doesn't, where its working tree holds changes or an ignored file the
       move would overwrite, or where a working tree is rebasing it or bisecting from it, and a warning says why.

    It reads no CI run and writes no note. -WhatIf rebases, builds and checks, and says what it would move. It needs
    git 2.45 or later, and refuses an older one before it reads or changes anything.

    It returns the branch, its target, the commit the target moved to, the target's commit before, whether it
    rebased, the rewritten commits it built, and the checks that run in CI the change reaches.

    .PARAMETER Branch
    The local branch that lands; the one checked out at -Path unless given.

    .PARAMETER Onto
    The local integration branch, integration/<name>, an agent's branch lands on, in place of dev.

    .PARAMETER Require
    The records the change needs before it lands on dev: Review, for a risky change, and Walk, for a change a person
    sees.

    .PARAMETER Path
    The repository, or any worktree of it.

    .PARAMETER Remote
    The remote whose dev moves.

    .PARAMETER Snapshot
    The worktree slot the landing works in.

    .EXAMPLE
    Complete-Landing -Require Review

    .EXAMPLE
    Complete-Landing -Branch feature/item -Onto integration/rc-11
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string] $Branch = '',
        [string] $Onto = '',
        [ValidateSet('Review', 'Walk')] [string[]] $Require = @(),
        [string] $Path = (Get-Location).Path,
        [string] $Remote = 'origin',
        [string] $Snapshot = ''
    )

    # git's version is read before anything else, so a git too old for the rebase reads and changes nothing.
    $reported = & $readGitVersion
    if ($reported.Code -ne 0 -or $reported.Text -notmatch '^git version (?<version>\d+\.\d+(\.\d+)?)') { throw "Complete-Landing couldn't read git's version: $($reported.Text)" }
    $gitVersion = [version]$Matches['version']
    if ($gitVersion -lt $minimumGitVersion) { throw "Complete-Landing needs git $minimumGitVersion or later, whose cherry-pick --empty=drop its rebase runs, and found git $gitVersion." }

    if (-not $Branch) {
        $current = Invoke-GitCommand -Path $Path -Arguments 'symbolic-ref', '--quiet', '--short', 'HEAD'

        if ($current.Code -ne 0) {
            throw "$Path has no branch checked out, so give -Branch."
        }

        $Branch = $current.Text
    }

    $read = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', "refs/heads/$Branch^{commit}"

    if ($read.Code -ne 0) {
        throw "$Branch isn't a local branch."
    }

    $tip = $read.Text

    if ($Onto) {
        if ($Onto -ceq $Branch) {
            throw "$Branch can't land on itself."
        }

        $read = Invoke-GitCommand -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', "refs/heads/$Onto^{commit}"

        if ($read.Code -ne 0) {
            throw "-Onto names $Onto, which isn't a local branch."
        }

        $target = $read.Text
        $targetName = $Onto
        $holder = Get-BranchWorktree -Path $Path -Branch $Onto

        if ($holder) {
            throw "$Onto is checked out in $holder, and the landing moves it only where no working tree has it checked out."
        }
    }
    else {
        $target = Get-RemoteDev -Path $Path -Remote $Remote
        $targetName = 'dev'
    }

    if ((Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $tip, $target).Code -eq 0) {
        throw "$Branch, at $tip, holds nothing $targetName, at $target, doesn't."
    }

    $common = (Invoke-LandingGit -Path $Path -Arguments 'rev-parse', '--path-format=absolute', '--git-common-dir' -What "Reading the repository of $Path").Text

    if (-not $Snapshot) {
        $Snapshot = Join-Path (Split-Path -Parent $common) @landingSlot
    }

    # One landing at a time holds a snapshot, from checking out its commit to moving its target, so no other landing's
    # checkout reaches the tree its checks run on. The operating system releases the lock however the process ends.
    $lockFile = Join-Path $common "dev-workflows-snapshot-$(Split-Path -Leaf $Snapshot).lock"
    $lock = try { [System.IO.FileStream]::new($lockFile, 'OpenOrCreate', 'ReadWrite', 'None') }
    catch [System.IO.IOException] { throw "Another landing holds the landing's snapshot, $Snapshot, so $Branch doesn't land: land it again once that landing ends, or give -Snapshot another slot." }

    try {
        Enter-LandingSnapshot -Path $Path -Snapshot $Snapshot -Commit $tip -Common $common
        $landing = $tip
        $pairs = @()
        $isRebased = (Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $target, $tip).Code -ne 0

        if ($isRebased) {
            $merges = @((Invoke-LandingGit -Path $Path -Arguments 'rev-list', '--merges', "$target..$tip" -What "Listing the merges of $Branch").Output | Where-Object { $_ })

            if ($merges.Count -gt 0) {
                throw "$Branch holds the merge $($merges[-1]), and the landing rebases a branch of commits without merges; rebase it onto $targetName, and land it again."
            }

            $commits = @((Invoke-LandingGit -Path $Path -Arguments 'rev-list', '--reverse', "$target..$tip" -What "Listing the commits of $Branch").Output | Where-Object { $_ })
            Write-Host "$Branch rebases onto $targetName at $target, $($commits.Count) $(if ($commits.Count -eq 1) { 'commit' } else { 'commits' })."
            $null = Invoke-LandingGit -Path $Snapshot -Arguments 'checkout', '--quiet', '--detach', $target -What "Checking out $target in the landing's snapshot"

            $pairs = @(foreach ($commit in $commits) {
                    $before = (Invoke-LandingGit -Path $Snapshot -Arguments 'rev-parse', 'HEAD' -What 'Reading the snapshot''s commit').Text
                    $picked = Invoke-GitCommand -Path $Snapshot -Arguments 'cherry-pick', '--allow-empty', '--empty=drop', $commit

                    if ($picked.Code -ne 0) {
                        $conflicts = @((Invoke-GitCommand -Path $Snapshot -Arguments 'diff', '--name-only', '--diff-filter=U').Output | Where-Object { $_ })
                        $null = Invoke-GitCommand -Path $Snapshot -Arguments 'cherry-pick', '--abort'
                        throw "Rebasing $Branch onto $targetName at $target conflicts at its commit $commit, in $(if ($conflicts.Count -gt 0) { $conflicts -join ', ' } else { "what git says: $($picked.Text)" }); rebase it onto $targetName, and land it again."
                    }

                    $after = (Invoke-LandingGit -Path $Snapshot -Arguments 'rev-parse', 'HEAD' -What 'Reading the snapshot''s commit').Text
                    [pscustomobject]@{ Old = $commit; New = if ($after -cne $before) { $after } else { $null } }
                })

            $landing = (Invoke-LandingGit -Path $Snapshot -Arguments 'rev-parse', 'HEAD' -What 'Reading the rebased tip').Text
        }

        # Each rewritten commit builds where the rebase changed its build inputs and no recorded pass covers them; on dev,
        # the tip builds in its affected set.
        $built = [System.Collections.Generic.List[string]]::new()
        $rewritten = @($pairs | Where-Object { $_.New -and ($Onto -or $_.New -cne $landing) })

        if ($rewritten.Count -gt 0 -and (Get-BuildInput -Path $Snapshot).Count -gt 0) {
            foreach ($pair in $rewritten) {
                $null = Invoke-LandingGit -Path $Snapshot -Arguments 'checkout', '--quiet', '--detach', $pair.Old -What "Checking out $($pair.Old) in the landing's snapshot"
                $before = Get-BuildInput -Path $Snapshot
                $null = Invoke-LandingGit -Path $Snapshot -Arguments 'checkout', '--quiet', '--detach', $pair.New -What "Checking out $($pair.New) in the landing's snapshot"
                $after = Get-BuildInput -Path $Snapshot
                $changed = [string[]] @($after.Keys | Where-Object { -not $after[$_].Covered -and (-not $before.Contains($_) -or $before[$_].Hash -cne $after[$_].Hash) })

                if ($changed.Count -gt 0) {
                    Write-Host "$($pair.New), rewritten from $($pair.Old), builds: the rebase changed the inputs of $($changed -join ', ')."
                    try { Invoke-BuildCheck -Path $Snapshot -Name $changed }
                    catch { throw "The rebase of $Branch onto $targetName rewrote $($pair.Old) as $($pair.New), which doesn't build: $($_.Exception.Message) So $targetName stays at $target." }
                    $built.Add($pair.New)
                }
            }

            $null = Invoke-LandingGit -Path $Snapshot -Arguments 'checkout', '--quiet', '--detach', $landing -What "Checking out $landing in the landing's snapshot"
        }

        $ci = @()

        if (-not $Onto) {
            foreach ($kind in $Require) {
                $unrecorded = @(Get-UnreviewedPath -Path $Snapshot -Base $target -Commit $landing -Kind $kind)

                if ($unrecorded.Count -gt 0) {
                    throw "No record of a $($kind.ToLowerInvariant()) covers $($unrecorded -join ', ') at the content $landing holds, so dev stays at $target; once it's done at $landing, record it with Add-ReviewRecord -Kind $kind -Commit $landing, and land the branch again."
                }
            }

            $outcomes = try { @(Invoke-AffectedSet -Path $Snapshot -Base $target) } catch { throw "$($_.Exception.Message) So dev stays at $target." }
            $ci = [string[]] @($outcomes | Where-Object { $_.Outcome -ceq 'left' } | ForEach-Object { $_.Name })

            # The set ran on the commit the landing checked out, and on nothing beside it.
            $held = Invoke-LandingGit -Path $Snapshot -Arguments 'rev-parse', 'HEAD' -What "Reading the commit of the landing's snapshot, $Snapshot"
            $changes = Invoke-LandingGit -Path $Snapshot -Arguments 'status', '--porcelain', '--untracked-files=all' -What "Reading the changes in the landing's snapshot, $Snapshot"

            if ($held.Text -cne $landing -or $changes.Text) {
                $found = @(if ($held.Text -cne $landing) { "is at $($held.Text)" }) + @(if ($changes.Text) { "holds changes to $(@($changes.Output | Where-Object { $_ } | ForEach-Object { "$_".Substring(3) }) -join ', ')" })
                throw "The landing's snapshot, $Snapshot, no longer holds $landing alone once its affected set has run, since it $($found -join ' and '), so dev stays at ${target}: land the branch again."
            }
        }

        $what = "Move $targetName from $target to $landing$(if ($isRebased) { ", $Branch rebased from $tip" }), and bring the local branches level"

        if ($PSCmdlet.ShouldProcess($Path, $what)) {
            if ($Onto) {
                $null = Invoke-LandingGit -Path $Path -Arguments 'update-ref', "refs/heads/$Onto", $landing, $target -What "Moving $Onto from $target to $landing"
            }
            else {
                $pushed = Invoke-GitCommand -Path $Path -Arguments 'push', '--quiet', $Remote, "${landing}:refs/heads/dev"

                if ($pushed.Code -ne 0) {
                    throw "Pushing $landing to $Remote's dev failed, so dev stays where it was; where dev moved meanwhile, land the branch again: $($pushed.Text)"
                }
            }

            if ($Onto -or $Branch -clike 'integration/*') {
                # The branch goes only at the commit that landed, so a commit it gained meanwhile stays on it, and only where
                # no working tree has it checked out, rebases it or bisects from it.
                $hold = try {
                    $holder = Get-BranchWorktree -Path $Path -Branch $Branch
                    if ($holder) { "$holder has it checked out" } else { Get-BranchHold -Path $Path -Branch $Branch }
                }
                catch { "git can't list the working trees: $($_.Exception.Message)" }

                if ($hold) {
                    Write-Warning "$targetName is at $landing, and $Branch stays, since $hold."
                }
                else {
                    $removed = Invoke-GitCommand -Path $Path -Arguments 'update-ref', '-d', "refs/heads/$Branch", $tip

                    if ($removed.Code -ne 0) {
                        Write-Warning "$targetName is at $landing, and $Branch stays, since it no longer points at $tip, the commit that landed: $($removed.Text)"
                    }
                }
            }
            else {
                $stays = Update-LocalBranch -Path $Path -Branch $Branch -Commit $landing -From $(if ($isRebased) { $tip } else { '' })

                if ($stays) {
                    Write-Warning "$targetName is at $landing, and $Branch stays where it is, since $stays"
                }
            }

            if (-not $Onto -and $Branch -cne 'dev') {
                $stays = Update-LocalBranch -Path $Path -Branch 'dev' -Commit $landing

                if ($stays) {
                    Write-Warning "$Remote's dev is at $landing, and the local dev stays where it is, since $stays"
                }
            }
        }

        [pscustomobject]@{ Branch = $Branch; Target = $targetName; Commit = $landing; Previous = $target; Rebased = $isRebased; Built = $built.ToArray(); CI = $ci }
    }
    finally {
        $lock.Dispose()
    }
}

function Add-ReviewRecord {
    <#
    .SYNOPSIS
    Records that a change was reviewed or walked: each path the change holds, at the content a commit gives it.

    .DESCRIPTION
    Records a review, the independent review a risky change takes, or a walk, the manual check of what a change shows a
    person, once it's done. The change runs from the merge base of -Commit, the commit reviewed or walked, and -Base, to
    -Commit. Each path it holds is recorded at the content -Commit gives it, its git blob id, or as removed, in the
    record of passes in the main working tree's .sandbox/gate/check-passes.txt, beside the checks' passes, and released
    as they are after 14 days. What the working tree holds beyond the commit is never recorded.

    Complete-Landing reads the records of the kinds the change needs: it lands only where a record of each covers every
    path the change holds, at the content its tip holds. A path changed after its record is uncovered, so a fix made
    after a review is reviewed again, and a page changed after its walk is walked again. Where a landing's rebase
    changed a path, its refusal names the rebased commit, which the review or the walk reads and the record names.

    It returns the paths it recorded.

    .PARAMETER Kind
    Review, for an independent review, or Walk, for a manual check.

    .PARAMETER Path
    A folder of the repository; the current one unless given.

    .PARAMETER Base
    The branch or commit the change runs from, as Get-AffectedSet takes it.

    .PARAMETER Commit
    The commit reviewed or walked; the one checked out unless given.

    .EXAMPLE
    Add-ReviewRecord -Kind Review
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [ValidateSet('Review', 'Walk')] [string] $Kind,
        [string] $Path = (Get-Location).Path,
        [string] $Base,
        [string] $Commit = 'HEAD'
    )

    $change = Get-ReviewedChange -Path $Path -Base $Base -Commit $Commit -Kind $Kind

    if ($change.Files.Count -eq 0) {
        throw "The change holds no path, so there's no $($Kind.ToLowerInvariant()) to record."
    }

    if ($PSCmdlet.ShouldProcess($change.Record, "Record a $($Kind.ToLowerInvariant()) of $($change.Files.Count) paths")) {
        Add-ReviewPass -Change $change -Kind $Kind
    }

    @($change.Files | ForEach-Object { $_.File })
}

Export-ModuleMember -Function Start-IntegrationBranch, Complete-Landing, Add-ReviewRecord
