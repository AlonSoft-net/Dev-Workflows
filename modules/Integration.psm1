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

    The local dev isn't moved; a clone with it checked out fast-forwards it with git merge --ff-only.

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

    if ($PSCmdlet.ShouldProcess($Remote, "Fast-forward dev from $dev to $($tip.Text), which run $($run.id) of $Workflow passed on, and remove $branch")) {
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
    }

    [pscustomobject]@{ Branch = $branch; Commit = $tip.Text; Previous = $dev; Run = $run.id }
}

Export-ModuleMember -Function Start-IntegrationBranch, Complete-IntegrationBranch
