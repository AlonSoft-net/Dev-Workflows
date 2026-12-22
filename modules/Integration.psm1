# The integration branch several agents' work lands through.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')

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
    it, and removes the branch.

    .DESCRIPTION
    Holds the landing to what the integration run proved, read from CI: the integration branch is pushed, the
    remote's branch is at the local branch's tip, the project's full workflow passed on a push of the branch at that
    commit, and that commit is a fast-forward of the remote's dev. It then pushes the commit to the remote's dev, which
    moves by fast-forward alone, and removes the integration branch, on the remote and locally. Nothing moves where a
    condition fails: a branch not pushed, or moved since it was, is pushed and run again, and a dev that moved since is
    rebased onto, and the run repeats.

    The local dev follows it where nothing local is lost: it's fast-forwarded in the working tree that has it checked
    out, where that working tree holds no change to a tracked file, and moved as a branch where none has it checked
    out. It stays where it holds a commit the landed one doesn't, where its working tree holds changes or an ignored
    file the landing would overwrite, or where a working tree is rebasing it or bisecting from it, and a warning says
    why.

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

    .EXAMPLE
    Complete-IntegrationBranch -Name preview-28 -Workflow full.yml
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')] [string] $Name,
        [Parameter(Mandatory)] [string] $Workflow,
        [string] $Repository = '',
        [string] $Path = (Get-Location).Path,
        [string] $Remote = 'origin'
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

    if ((Invoke-GitCommand -Path $Path -Arguments 'merge-base', '--is-ancestor', $dev, $tip.Text).Code -ne 0) {
        throw "dev is at $dev, which $branch doesn't hold; rebase the branch onto dev, push it, and the integration run repeats."
    }

    if ($PSCmdlet.ShouldProcess($Remote, "Fast-forward dev from $dev to $($tip.Text), which run $($run.id) of $Workflow passed on, with the local dev, and remove $branch")) {
        $moved = Invoke-GitCommand -Path $Path -Arguments 'push', '--quiet', $Remote, "$($tip.Text):refs/heads/dev"

        if ($moved.Code -ne 0) {
            throw "Pushing dev failed, so it stays at ${dev}: $($moved.Text)"
        }

        foreach ($removal in @(@('push', '--quiet', $Remote, '--delete', $branch), @('branch', '--delete', '--force', $branch))) {
            $removed = Invoke-GitCommand -Path $Path -Arguments $removal

            if ($removed.Code -ne 0) {
                Write-Warning "dev is at $($tip.Text), and $branch stays: $($removed.Text)"
            }
        }

        $stays = Update-LocalDev -Path $Path -Commit $tip.Text

        if ($stays) {
            Write-Warning "$Remote's dev is at $($tip.Text), and the local dev stays where it is, since $stays"
        }
    }

    [pscustomobject]@{ Branch = $branch; Commit = $tip.Text; Previous = $dev; Run = $run.id }
}

Export-ModuleMember -Function Start-IntegrationBranch, Complete-IntegrationBranch
