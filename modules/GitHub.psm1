# GitHub's API and git, and the gate runs and their artifacts read through them.

Set-StrictMode -Version Latest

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

    $output = if ($null -ne $Body) {
        $Body | ConvertTo-Json -Depth 20 -Compress | gh @arguments --input - 2>&1
    }
    else {
        gh @arguments 2>&1
    }

    $text = ($output | ForEach-Object { "$_" }) -join "`n"

    if ($LASTEXITCODE -ne 0) {
        if ($AllowNotFound -and $text -match 'HTTP 404') {
            return $null
        }

        throw "gh api $Method $Path failed: $text"
    }

    ($output | Where-Object { $_ -is [string] }) -join "`n" | ConvertFrom-Json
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

    $output = gh run download $RunId --repo $Repository --name $Name --dir $Directory 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "Downloading the artifact $Name of run $RunId failed: $($output -join "`n")"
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

# Runs git in a repository: what it wrote, and its exit code.
function Invoke-GitCommand {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Arguments)

    $output = & git -C $Path @Arguments 2>&1
    [pscustomobject]@{ Code = $LASTEXITCODE; Text = (($output | ForEach-Object { "$_" }) -join "`n").Trim() }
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

Export-ModuleMember -Function Invoke-GitHubApi, Find-GateRun, Get-RunArtifact, Save-RunArtifact, Read-GateRecord, Invoke-GitCommand,
    Get-RemoteDev
