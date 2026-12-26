# The native commands the tooling runs, git and gh among them; GitHub's API and git, the gate runs and their artifacts
# read through them; and a project's commands run as a workflow's step runs them.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

# Runs a native command, such as git or gh, by its name or its path, the same way whatever the caller's preferences and
# console. Its exit code is the caller's to read: $PSNativeCommandUseErrorActionPreference never turns it into an error
# of PowerShell's. Any lines given reach it on its input, written as UTF-8 without a byte order mark, and what it writes
# is read as UTF-8, whatever the session's output encoding and the console's code page, which are as they were
# afterwards. Returns its exit code as Code, the lines it wrote to its output as Output and to its error stream as
# ErrorOutput, and every line in the order written, joined and trimmed, as Text, and leaves $LASTEXITCODE at 0. With
# -ShowOutput, each line is also written to the host as the command writes it. Throws where the command isn't found,
# naming it. A function of the command's name, as a test defines, runs in its place.
function Invoke-NativeCommand {
    param(
        [Parameter(Mandatory)] [string] $Command,
        [AllowEmptyCollection()] [string[]] $Arguments = @(),
        [AllowEmptyCollection()] [string[]] $StandardInput,
        [switch] $ShowOutput
    )

    $PSNativeCommandUseErrorActionPreference = $false
    $OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $consoleEncoding = [Console]::OutputEncoding
    $switched = $consoleEncoding.CodePage -ne 65001

    if ($switched) {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    }

    try {
        $hasInput = $PSBoundParameters.ContainsKey('StandardInput')
        $running = { if ($hasInput) { $StandardInput | & $Command @Arguments 2>&1 } else { & $Command @Arguments 2>&1 } }
        $written = @(if ($ShowOutput) { & $running | ForEach-Object { "$_" | Out-Host; $_ } } else { & $running })
        $code = $LASTEXITCODE
        # The exit code is the result's to give, so a failure its caller handles doesn't end a workflow step, whose
        # PowerShell exits with the last exit code a script leaves.
        $global:LASTEXITCODE = 0
    }
    catch [System.Management.Automation.CommandNotFoundException] {
        if ($_.Exception.CommandName -cne $Command) {
            throw
        }

        throw "$Command couldn't run, since it isn't installed or isn't on the PATH."
    }
    finally {
        if ($switched) {
            [Console]::OutputEncoding = $consoleEncoding
        }
    }

    [pscustomobject]@{
        Code        = $code
        Output      = [string[]] @($written | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
        ErrorOutput = [string[]] @($written | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
        Text        = (@($written | ForEach-Object { "$_" }) -join "`n").Trim()
    }
}

# A GitHub API response, or nothing for a resource GitHub doesn't hold where that's allowed. A body is sent as JSON.
function Invoke-GitHubApi {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [ValidateSet('GET', 'POST', 'PUT', 'PATCH', 'DELETE')] [string] $Method = 'GET',
        [object] $Body,
        [switch] $AllowNotFound
    )

    $arguments = @('api', $Path)

    if ($Method -ne 'GET') {
        $arguments += '-X', $Method
    }

    $called = if ($null -ne $Body) {
        Invoke-NativeCommand -Command gh -Arguments ($arguments + @('--input', '-')) -StandardInput ($Body | ConvertTo-Json -Depth 20 -Compress)
    }
    else {
        Invoke-NativeCommand -Command gh -Arguments $arguments
    }

    if ($called.Code -ne 0) {
        if ($AllowNotFound -and $called.Text -match 'HTTP 404') {
            return $null
        }

        throw "gh api $Method $Path failed with exit code $($called.Code): $($called.Text)"
    }

    $called.Output -join "`n" | ConvertFrom-Json
}

# The latest run of the full-gate workflow that passed on a push to candidate for a commit, or nothing.
function Find-GateRun {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Workflow,
        [Parameter(Mandatory)] [string] $Commit,
        [string] $Branch = 'candidate'
    )

    # GitHub's list filtered by status lags minutes behind a run's end, so each run's own conclusion is read instead.
    $runs = Invoke-GitHubApi -Path "repos/$Repository/actions/workflows/$Workflow/runs?branch=$([uri]::EscapeDataString($Branch))&event=push&head_sha=$Commit&per_page=100"
    $runs.workflow_runs | Where-Object { $_.head_sha -ceq $Commit -and $_.status -ceq 'completed' -and $_.conclusion -ceq 'success' } |
        Sort-Object -Property id -Descending | Select-Object -First 1
}

# A run's artifact of a name, while the run still holds it.
function Get-RunArtifact {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $RunId,
        [Parameter(Mandatory)] [string] $Name
    )

    $list = Invoke-GitHubApi -Path "repos/$Repository/actions/runs/$RunId/artifacts?name=$([uri]::EscapeDataString($Name))&per_page=100"
    $list.artifacts | Where-Object { $_.name -ceq $Name -and -not $_.expired } | Select-Object -First 1
}

# Saves a run's artifact into a directory.
function Save-RunArtifact {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $RunId,
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Directory
    )

    $downloaded = Invoke-NativeCommand -Command gh -Arguments 'run', 'download', $RunId, '--repo', $Repository, '--name', $Name, '--dir', $Directory

    if ($downloaded.Code -ne 0) {
        throw "Downloading the artifact $Name of run $RunId failed with exit code $($downloaded.Code): $($downloaded.Text)"
    }
}

# The full gate's record a run keeps, as its JSON reads, downloaded into a directory; nothing where the run holds none.
function Read-GateRecord {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $RunId,
        [Parameter(Mandatory)] [string] $Directory
    )

    if (-not (Get-RunArtifact -Repository $Repository -RunId $RunId -Name 'gate-record')) {
        return
    }

    Save-RunArtifact -Repository $Repository -RunId $RunId -Name 'gate-record' -Directory $Directory
    $path = Join-Path $Directory 'gate-record.json'

    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Run $RunId's artifact gate-record holds no gate-record.json."
    }

    Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
}

# The names of the files a GitHub release holds whose upload finished, as its API lists them, or with -Unfinished the
# names of those an upload left unfinished, which hold no file to read. None where there's no release.
function Get-ReleaseAttachment {
    param([AllowNull()] [object] $Release, [switch] $Unfinished)

    foreach ($asset in @(if ($Release) { $Release.assets })) {
        if (($asset.state -ceq 'uploaded') -ne [bool] $Unfinished) {
            "$($asset.name)"
        }
    }
}

# The problem with the GitHub environment a release publishes from, or nothing where the environment exists and its
# deployment rules admit the default branch, the release tags, v*, or both, and nothing else.
function Test-ReleaseEnvironment {
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Environment,
        [Parameter(Mandatory)] [string] $DefaultBranch
    )

    $fix = "Its deployment rules are to admit only the default branch, $DefaultBranch, and the release tags, v*, as selected branches and tags."
    $found = Invoke-GitHubApi -Path "repos/$Repository/environments/$Environment" -AllowNotFound

    if (-not $found) {
        return "The release environment $Environment doesn't exist, so GitHub would create it with no deployment rules. $fix"
    }

    $policy = $found.deployment_branch_policy

    if (-not $policy) {
        return "The release environment $Environment admits every branch and tag. $fix"
    }

    if ($policy.protected_branches) {
        return "The release environment $Environment admits every protected branch. $fix"
    }

    if (-not $policy.custom_branch_policies) {
        return "The release environment $Environment selects no branches or tags. $fix"
    }

    $policies = [System.Collections.Generic.List[object]]::new()

    for ($page = 1; ; $page++) {
        $listed = @((Invoke-GitHubApi -Path "repos/$Repository/environments/$Environment/deployment-branch-policies?per_page=100&page=$page").branch_policies)

        foreach ($listing in $listed) {
            $policies.Add($listing)
        }

        if ($listed.Count -lt 100) {
            break
        }
    }

    # A policy without a type is a branch's, as GitHub's API gave them before tags had policies.
    $others = @(foreach ($listing in $policies) {
        $type = if ($listing.PSObject.Properties['type'] -and $listing.type) { "$($listing.type)" } else { 'branch' }

        if (-not (($type -ceq 'branch' -and "$($listing.name)" -ceq $DefaultBranch) -or ($type -ceq 'tag' -and "$($listing.name)" -ceq 'v*'))) {
            "the $type pattern $($listing.name)"
        }
    })

    if ($others.Count -gt 0) {
        $named = if ($others.Count -gt 1) { "$($others[0..($others.Count - 2)] -join ', ') and $($others[-1])" } else { $others[0] }
        return "The release environment $Environment admits $named too. $fix"
    }

    ''
}

# Runs git in a repository through Invoke-NativeCommand, with any lines given on its input, and returns what that does.
# git writes each path as it is, rather than quoting one with a letter outside ASCII.
function Invoke-GitCommand {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [AllowEmptyCollection()] [string[]] $StandardInput
    )

    $call = @{ Command = 'git'; Arguments = @('-C', $Path, '-c', 'core.quotePath=false') + $Arguments }

    if ($PSBoundParameters.ContainsKey('StandardInput')) {
        $call.StandardInput = $StandardInput
    }

    Invoke-NativeCommand @call
}

# Fetches a remote's dev, and returns the commit it's at.
function Get-RemoteDev {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Remote)

    $fetched = Invoke-GitCommand -Path $Path -Arguments 'fetch', '--quiet', $Remote, "+refs/heads/dev:refs/remotes/$Remote/dev"

    if ($fetched.Code -ne 0) {
        throw "Fetching dev from $Remote failed: $($fetched.Text)"
    }

    (Invoke-GitCommand -Path $Path -Arguments 'rev-parse', "refs/remotes/$Remote/dev").Text
}

# The commit a remote's ref is at, as the remote lists it, or nothing where the remote has no such ref.
function Read-RemoteRef {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Remote, [Parameter(Mandatory)] [string] $Ref)

    $listed = Invoke-GitCommand -Path $Path -Arguments 'ls-remote', '--exit-code', $Remote, $Ref

    # git ls-remote --exit-code exits 2 where the remote has no ref that matches.
    if ($listed.Code -eq 2) {
        return
    }

    if ($listed.Code -ne 0) {
        throw "Reading $Ref on $Remote failed with exit code $($listed.Code): $($listed.Text)"
    }

    foreach ($line in @($listed.Output)) {
        $commit, $name = "$line" -split '\t', 2

        if ($name -ceq $Ref) {
            return $commit
        }
    }
}

# The notes ref that records each landing an integration branch rebased: a note on the landed commit, naming the commit
# the integration run passed on and the run, as verified <commit> and run <id> lines.
$landingRecordRef = 'refs/notes/landings'

# Makes a local ref the remote's landings' record: fetched into -Into, the local record by default, where the remote has
# one, and -Into removed where it has none. Returns the record's ref and the commit -Into is at, empty where the remote
# has none, and -Into.
function Sync-LandingRecord {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Remote, [string] $Into = $landingRecordRef)

    if (-not (Read-RemoteRef -Path $Path -Remote $Remote -Ref $landingRecordRef)) {
        $removed = Invoke-GitCommand -Path $Path -Arguments 'update-ref', '-d', $Into

        if ($removed.Code -ne 0) {
            throw "Removing the local $Into, as $Remote has no $landingRecordRef, failed: $($removed.Text)"
        }

        return [pscustomobject]@{ Ref = $landingRecordRef; Commit = ''; Into = $Into }
    }

    $fetched = Invoke-GitCommand -Path $Path -Arguments 'fetch', '--quiet', '--no-tags', $Remote, "+${landingRecordRef}:$Into"

    if ($fetched.Code -ne 0) {
        throw "Fetching $landingRecordRef from $Remote failed with exit code $($fetched.Code): $($fetched.Text)"
    }

    [pscustomobject]@{ Ref = $landingRecordRef; Commit = (Invoke-GitCommand -Path $Path -Arguments 'rev-parse', $Into).Text; Into = $Into }
}

# Runs a project's PowerShell command in a PowerShell of its own, as a workflow's pwsh step runs its script: it stops at
# an error, and exits with its last native command's exit code. Its process takes the environment variables given, and
# none of those withheld, such as the one that carries the step's token. Returns what the command wrote to its output
# where that's read, while what it writes to the host, its warnings and its other messages go to its error stream. Throws
# where it doesn't start or exits with any code but 0, naming the command.
function Invoke-ProjectCommand {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Command,
        [string] $Folder = (Get-Location).Path,
        [System.Collections.IDictionary] $Environment = @{},
        [string[]] $Withhold = @(),
        [switch] $ReadOutput
    )

    $body = if ($ReadOutput) {
        "& {`n$Command`n} 3>&1 4>&1 5>&1 6>&1 | ForEach-Object { if (`$_ -is [System.Management.Automation.WarningRecord]) { [Console]::Error.WriteLine(`"WARNING: `$_`") } elseif (`$_ -is [System.Management.Automation.InformationalRecord] -or `$_ -is [System.Management.Automation.InformationRecord]) { [Console]::Error.WriteLine(`"`$_`") } else { `$_ } }"
    }
    else {
        $Command
    }

    $script = "[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new(`$false)`n`$ErrorActionPreference = 'Stop'`n$body`nif ((Test-Path -LiteralPath variable:\LASTEXITCODE)) { exit `$LASTEXITCODE }"
    $start = [System.Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)

    foreach ($argument in '-NoProfile', '-NonInteractive', '-OutputFormat', 'Text', '-EncodedCommand', [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($script))) {
        $start.ArgumentList.Add($argument)
    }

    $start.WorkingDirectory = $Folder
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = [bool] $ReadOutput
    $start.StandardOutputEncoding = if ($ReadOutput) { [System.Text.UTF8Encoding]::new($false) } else { $null }

    foreach ($variable in $Withhold) {
        $null = $start.Environment.Remove($variable)
    }

    foreach ($variable in $Environment.Keys) {
        $start.Environment[$variable] = "$($Environment[$variable])"
    }

    $process = try {
        [System.Diagnostics.Process]::Start($start)
    }
    catch {
        throw "$Name didn't start: $($_.Exception.GetBaseException().Message)"
    }

    try {
        $output = if ($ReadOutput) { $process.StandardOutput.ReadToEnd() }
        $process.WaitForExit()

        if ($process.ExitCode -ne 0) {
            throw "$Name exited with $($process.ExitCode)."
        }

        if ($ReadOutput) {
            $output
        }
    }
    finally {
        $process.Dispose()
    }
}

Export-ModuleMember -Function Invoke-NativeCommand, Invoke-GitHubApi, Find-GateRun, Get-RunArtifact, Save-RunArtifact,
    Read-GateRecord, Get-ReleaseAttachment, Test-ReleaseEnvironment, Invoke-GitCommand, Get-RemoteDev, Read-RemoteRef,
    Sync-LandingRecord, Invoke-ProjectCommand
