# What a project's sessions left behind and no longer need: the leftovers in .sandbox, the branches and the worktrees,
# found under the guards and removed.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Machine.psm1')

# How long nothing has written to a thing before it can be a leftover.
$leftoverWindow = [timespan]::FromDays(7)

# The folders at the top of a .sandbox that the tooling writes and reads again, each kept whole, with what writes it.
$toolingFolders = [ordered]@{
    tools    = 'Test-DocumentDiagram installs the Mermaid parser in it'
    gate     = 'the gate records its passes in it'
    upgrade  = 'Update-ProductRelease works in it'
    packages = 'Update-ProductRelease restores a candidate''s packages in it, and Install-CandidateTool installs a candidate''s tool'
}

# The tooling folder of the main working tree's .sandbox whose entries holding a consumer file are each an item of their
# own: a pre-test's package folder, which Update-ProductRelease and Install-CandidateTool make, and whose consumer file's
# first line names the consumer that reads it.
$preTestFolder = 'packages'
$consumerFile = '.consumer'

# The folders at the top of a .sandbox whose entries are each an item of their own. An entry, in them or at the top,
# that's a worktree of this repository is decided by the worktree rule.
$entryFolders = 'tmp', 'logs', 'worktrees'

# The folder at the top of a .sandbox a removal moves a thing into before removing it.
$removingFolder = '.removing'

# The file in the main working tree's removing folder a run holds open, so one run at a time works on a project.
$runLockFile = '.lock'

# The end of the name of a thing moved aside that changed as it was removed and couldn't be moved back. Every run keeps
# it for the maintainer.
$heldBackSuffix = '.kept'

# The oldest git the cleanup runs with: its listing reads what a prune would remove through fetch --porcelain, which
# git 2.41 added.
$minimumGitVersion = [version]'2.41.0'

# Reads the version git reports, as in "git version 2.51.0.windows.2". A test replaces it in the module's scope, to give
# a version no git installed here has.
$readGitVersion = { Invoke-NativeCommand -Command git -Arguments '--version' }

# Reads this process's clock. A test replaces it in the module's scope, to give a clock ahead of the file system's.
$readClock = { [datetime]::UtcNow }

# The file at the top of an item that keeps it, its first line saying what needs it.
$keepFile = '.keep'

# What git status reads of a working tree: each change and each file git doesn't ignore, whatever the repository's own
# configuration hides.
$statusArguments = 'status', '--porcelain', '--untracked-files=all', '--ignore-submodules=none'

# What a removal does between a thing's verdict and its move aside, between the move and the check that follows it, and
# between a local branch's verdict and its removal: nothing. A test replaces them in the module's scope, to change the
# thing in those moments.
$removalSteps = @{
    BeforeMove         = { param([string] $Path) }
    AfterMove          = { param([string] $Path, [string] $Aside) }
    BeforeBranchDelete = { param([string] $Branch) }
}

# The names of the files that hold a secret by their kind: certificates and keys, a package registry's credentials, and
# an environment's variables.
$sensitiveFilePatterns = @(
    '*.pem', '*.key', '*.pfx', '*.p12', '*.p8', '*.crt', '*.cer', '*.der', '*.jks', '*.keystore', '*.ppk', '*.snk',
    'id_rsa', 'id_dsa', 'id_ecdsa', 'id_ed25519',
    '.npmrc', '.yarnrc.yml', '.pypirc', '.netrc', '_netrc', '.git-credentials', 'nuget.config',
    '.env', '.env.*', '*.env'
)

# The files whose folder holds a browser's profile: Chromium's user data and profile, and Firefox's profile.
$browserProfileFiles = 'Local State', 'Cookies', 'cookies.sqlite'

# The permanent branches, which nothing removes and no linked worktree checks out.
$permanentBranchPattern = '^(dev|candidate|main|release/\d+\.\d+)$'

$pathComparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }

# A path in full, without a trailing separator.
function ConvertTo-FullPath {
    param([Parameter(Mandatory)] [string] $Path)

    [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Path))
}

# Whether a path is a folder or sits inside it.
function Test-PathWithin {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Path, [Parameter(Mandatory)] [string] $Folder)

    $Path -and ([string]::Equals($Path, $Folder, $pathComparison) -or
        $Path.StartsWith($Folder + [System.IO.Path]::DirectorySeparatorChar, $pathComparison))
}

# A path in full with each link along it resolved to what it links to, so two spellings of one folder compare equal.
function Resolve-LinkPath {
    param([Parameter(Mandatory)] [string] $Path, [int] $Depth = 0)

    if ($Depth -gt 40) {
        throw "Resolving the links along $Path took more than 40 steps, so they loop."
    }

    $full = ConvertTo-FullPath $Path
    $root = [System.IO.Path]::GetPathRoot($full)
    $resolved = $root

    foreach ($part in $full.Substring($root.Length).Split([System.IO.Path]::DirectorySeparatorChar, [System.StringSplitOptions]::RemoveEmptyEntries)) {
        $resolved = Join-Path $resolved $part
        $info = if ([System.IO.Directory]::Exists($resolved)) { [System.IO.DirectoryInfo]::new($resolved) } else { [System.IO.FileInfo]::new($resolved) }

        if ($null -ne $info.LinkTarget) {
            $target = $info.ResolveLinkTarget($true)
            if ($target) { $resolved = Resolve-LinkPath -Path $target.FullName -Depth ($Depth + 1) }
        }
    }

    ConvertTo-FullPath $resolved
}

# Text with the user's part of each URL in it left out, such as the token in https://user:token@host/. git prints some
# URLs without their scheme, so the part is found after the two slashes alone.
function Hide-UrlUserInfo {
    param([AllowEmptyString()] [string] $Text)

    $Text -replace '(?<=//)[^/@\s''"]+@', ''
}

# Runs git through Invoke-GitCommand, without the optional locks, so a read never writes the index, and without the file
# system monitor, so git starts no command a repository configures for it. Any lines given reach git on its input.
# Returns its exit code, all it wrote, and what it wrote to its error stream on one line, with the user's part of each
# URL left out.
function Invoke-LeftoverGit {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [AllowEmptyCollection()] [string[]] $StandardInput
    )

    $call = @{ Path = $Path; Arguments = @('--no-optional-locks', '-c', 'core.fsmonitor=false') + $Arguments }

    if ($PSBoundParameters.ContainsKey('StandardInput')) {
        $call.StandardInput = $StandardInput
    }

    $called = Invoke-GitCommand @call
    [pscustomobject]@{
        Code = $called.Code
        Text = Hide-UrlUserInfo -Text $called.Text
        Error = Hide-UrlUserInfo -Text ($called.ErrorOutput -join ' ').Trim()
    }
}

# What git reported as a command of Invoke-LeftoverGit's failed or warned: what it wrote to its error stream, or all it
# wrote where it wrote nothing there.
function Get-GitErrorText {
    param([Parameter(Mandatory)] [object] $Result)

    if ($Result.Error) { $Result.Error } else { $Result.Text }
}

# Whether a folder is a bare repository: it holds HEAD, objects and refs and no .git. It counts as one whether or not
# git agrees, so a folder git refuses to read, as under safe.bareRepository=explicit, is guarded rather than removed.
function Test-BareRepository {
    param([Parameter(Mandatory)] [string] $Path)

    -not [System.IO.File]::Exists((Join-Path $Path '.git')) -and -not [System.IO.Directory]::Exists((Join-Path $Path '.git')) -and
    [System.IO.File]::Exists((Join-Path $Path 'HEAD')) -and [System.IO.Directory]::Exists((Join-Path $Path 'objects')) -and
    [System.IO.Directory]::Exists((Join-Path $Path 'refs'))
}

# The arguments that point git at a repository: a bare one by its git folder, which git reads even where it refuses to
# find a bare repository on its own, and nothing for one git finds from its folder.
function Get-RepositoryArgument {
    param([Parameter(Mandatory)] [string] $Repository, [switch] $Bare)

    if ($Bare) { @("--git-dir=$Repository") } else { @() }
}

# The filters a repository's own configuration names a command for, its local and worktree scopes with the files they
# include: each filter.<name>.clean or filter.<name>.process, which git status runs. The system's and the user's
# configuration are left out, since they hold what every repository on the machine uses.
function Get-ConfiguredFilter {
    param([Parameter(Mandatory)] [string] $Repository, [switch] $Bare)

    $read = Invoke-LeftoverGit -Path $Repository -Arguments (@(Get-RepositoryArgument -Repository $Repository -Bare:$Bare) +
        @('config', '--show-scope', '--includes', '--name-only', '--get-regexp', '^filter\..+\.(clean|process)$'))

    # git config exits 1 where nothing matches.
    if ($read.Code -eq 1 -and -not $read.Text) {
        return
    }

    if ($read.Code -ne 0) {
        throw "git couldn't read the configuration of ${Repository}: $(Get-GitErrorText $read)"
    }

    foreach ($line in $read.Text -split "`n") {
        if ($line -match '^(local|worktree)\t(?<name>.+)$') { $Matches['name'] }
    }
}

# The latest of the times given, or the earliest time where none is given.
function Get-LatestTime {
    param([AllowEmptyCollection()] [datetime[]] $Time = @())

    $latest = [datetime]::MinValue

    foreach ($each in $Time) {
        if ($each -gt $latest) { $latest = $each }
    }

    $latest
}

# The time a reference last moved, as its reflog records it, or the earliest time where it has no reflog.
function Get-ReferenceMoveTime {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Reference)

    $entry = Invoke-LeftoverGit -Path $Path -Arguments 'log', '--walk-reflogs', '-1', '--format=%gd', '--date=unix', $Reference, '--'

    if ($entry.Code -eq 0 -and $entry.Text -match '@\{(?<time>\d+)\}$') {
        [DateTimeOffset]::FromUnixTimeSeconds([long] $Matches['time']).UtcDateTime
    }
    else {
        [datetime]::MinValue
    }
}

# The time a commit was made, by its committer's date.
function Get-CommitTime {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Commit)

    $read = Invoke-LeftoverGit -Path $Path -Arguments 'log', '-1', '--format=%ct', $Commit, '--'

    if ($read.Code -ne 0) {
        throw "git couldn't read the commit $Commit in ${Path}: $(Get-GitErrorText $read)"
    }

    [DateTimeOffset]::FromUnixTimeSeconds([long] $read.Text).UtcDateTime
}

# What an item holds, read without following a link: when anything in it was last written or made, the folders in it
# that are repositories, the bare ones apart, the folders that are linked worktrees, each with its repository's git
# folder, and the files and the browsers' profile folders in it that hold a secret by their kind. A .git file makes its
# folder a linked worktree where its git folder isn't its repository's common one, and a repository otherwise, as a
# submodule's is. A file a repository in it tracks isn't counted as a secret. The entries at its top named to exclude are
# passed over, and with -InsideOnly a folder's own times are, which a move into another folder can change.
function Read-ItemContent {
    param([Parameter(Mandatory)] [string] $Path, [string[]] $Exclude = @(), [switch] $InsideOnly)

    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]0
    $options.IgnoreInaccessible = $false
    $repositories = [System.Collections.Generic.List[string]]::new()
    $bare = [System.Collections.Generic.List[string]]::new()
    $linked = [System.Collections.Generic.List[object]]::new()
    $sensitive = [System.Collections.Generic.List[string]]::new()
    $profiles = [System.Collections.Generic.List[string]]::new()
    $top = if ([System.IO.Directory]::Exists($Path)) { [System.IO.DirectoryInfo]::new($Path) } else { [System.IO.FileInfo]::new($Path) }
    $isFolder = $top -is [System.IO.DirectoryInfo] -and ($top.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0
    # An extraction or a copy can give a file a write time in the past, and its creation time then says when it came.
    $newest = if ($InsideOnly -and $isFolder) { [datetime]::MinValue }
    elseif ($top.CreationTimeUtc -gt $top.LastWriteTimeUtc) { $top.CreationTimeUtc }
    else { $top.LastWriteTimeUtc }
    $isSensitiveName = { param([string] $Name) @($sensitiveFilePatterns | Where-Object { $Name -like $_ }).Count -gt 0 }

    if (-not $isFolder) {
        if (& $isSensitiveName $top.Name) { $sensitive.Add($top.FullName) }
    }
    else {
        # Each folder is read with whether it's inside a .git folder, where nothing is a secret by its name.
        $pending = [System.Collections.Generic.Stack[object]]::new()
        $pending.Push(@($top, $false))

        while ($pending.Count -gt 0) {
            $folder, $inGit = $pending.Pop()

            # Nothing in a bare repository is a secret by its name, as in a .git folder.
            if (-not $inGit -and (Test-BareRepository -Path $folder.FullName)) {
                $bare.Add($folder.FullName)
                $inGit = $true
            }

            foreach ($entry in $folder.EnumerateFileSystemInfos('*', $options)) {
                if ([object]::ReferenceEquals($folder, $top) -and $Exclude -ccontains $entry.Name) {
                    continue
                }

                $time = $entry.LastWriteTimeUtc
                if ($time -gt $newest) { $newest = $time }
                $time = $entry.CreationTimeUtc
                if ($time -gt $newest) { $newest = $time }

                $isLink = ($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0

                if ($entry.Name -ceq '.git' -and -not $inGit) {
                    if ($entry -is [System.IO.DirectoryInfo]) {
                        $repositories.Add($folder.FullName)
                    }
                    else {
                        $read = Invoke-LeftoverGit -Path $folder.FullName -Arguments 'rev-parse', '--path-format=absolute', '--git-dir', '--git-common-dir'
                        $directories = @($read.Text -split "`n")

                        if ($read.Code -ne 0 -or $directories.Count -ne 2) {
                            $linked.Add([pscustomobject]@{ Path = $folder.FullName; Common = ''; Problem = "git can't read its .git file: $(Get-GitErrorText $read)" })
                        }
                        elseif ([string]::Equals((Resolve-LinkPath $directories[0]), (Resolve-LinkPath $directories[1]), $pathComparison)) {
                            $repositories.Add($folder.FullName)
                        }
                        else {
                            $linked.Add([pscustomobject]@{ Path = $folder.FullName; Common = (Resolve-LinkPath $directories[1]); Problem = '' })
                        }
                    }
                }

                if ($entry -is [System.IO.DirectoryInfo]) {
                    if (-not $isLink) { $pending.Push(@($entry, ($inGit -or $entry.Name -ceq '.git'))) }
                }
                elseif (-not $inGit) {
                    if (@($browserProfileFiles | Where-Object { $entry.Name -eq $_ }).Count -gt 0) {
                        $profiles.Add($folder.FullName)
                    }
                    elseif (& $isSensitiveName $entry.Name) {
                        $sensitive.Add($entry.FullName)
                    }
                }
            }
        }
    }

    # A browser's profile is named by its outermost folder, and the secrets in it go with it.
    $outermost = [System.Collections.Generic.List[string]]::new()

    foreach ($candidate in @($profiles | Select-Object -Unique | Sort-Object -Property { $_.Length })) {
        if (-not @($outermost | Where-Object { Test-PathWithin -Path $candidate -Folder $_ })) { $outermost.Add($candidate) }
    }

    $files = @($sensitive | Where-Object { $file = $_; -not @($outermost | Where-Object { Test-PathWithin -Path $file -Folder $_ }) })

    $checkouts = @($repositories) + @($linked | Where-Object { -not $_.Problem } | ForEach-Object { $_.Path })

    if ($files.Count -gt 0 -and $checkouts.Count -gt 0) {
        $tracked = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::FromComparison($pathComparison))

        foreach ($repository in $checkouts) {
            $listed = Invoke-LeftoverGit -Path $repository -Arguments 'ls-files', '-z', '--cached'

            if ($listed.Code -eq 0) {
                foreach ($file in $listed.Text -split "`0" | Where-Object { $_ }) {
                    $null = $tracked.Add((ConvertTo-FullPath (Join-Path $repository $file)))
                }
            }
        }

        $files = @($files | Where-Object { -not $tracked.Contains($_) })
    }

    [pscustomobject]@{
        Newest       = $newest
        Repositories = @($repositories)
        Bare         = @($bare)
        Worktrees    = @($linked)
        Sensitive    = @(@($outermost) + @($files) | Sort-Object)
    }
}

# The linked worktrees in folders, found by their .git files: each one's folder, and the git folder its .git file names,
# read as git reads it, a relative path from the folder that holds the file. Each folder given is read through its links,
# and one inside another, so resolved, is searched once. Below them the search follows no link and enters no .git
# folder. A folder that goes during the search held nothing, and one that can't be listed for any other reason stops it.
function Find-WorktreeGitFile {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Path)

    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
    $options.IgnoreInaccessible = $false
    $searched = [System.Collections.Generic.List[string]]::new()

    foreach ($top in @($Path | ForEach-Object { Resolve-LinkPath $_ } | Sort-Object -Property Length)) {
        if (@($searched | Where-Object { Test-PathWithin -Path $top -Folder $_ }).Count -gt 0) { continue }
        $searched.Add($top)
        $pending = [System.Collections.Generic.Stack[string]]::new()
        $pending.Push($top)

        while ($pending.Count -gt 0) {
            $folder = $pending.Pop()
            $gitFile = [System.IO.Path]::Join($folder, '.git')

            if ([System.IO.File]::Exists($gitFile)) {
                $lines = try { [System.IO.File]::ReadAllLines($gitFile) } catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] { @() }
                $named = @($lines | Where-Object { $_ -clike 'gitdir: *' } | Select-Object -First 1)
                if ($named) { [pscustomobject]@{ Path = $folder; GitDirectory = (Resolve-LinkPath ([System.IO.Path]::GetFullPath($named[0].Substring('gitdir: '.Length).Trim(), $folder))) } }
            }

            $children = try { [System.IO.Directory]::GetDirectories($folder, '*', $options) } catch [System.IO.DirectoryNotFoundException] { @() }

            foreach ($child in $children) {
                if ([System.IO.Path]::GetFileName($child) -cne '.git') { $pending.Push($child) }
            }
        }
    }
}

# Why a worktree stays once its .sandbox is read again, after the worktree was moved aside: another process changed it
# after the run started. Every item of a leftover worktree's .sandbox is gone by then, so an entry where an item would
# be is a change, as is an entry at its top that wasn't there at the worktree's verdict, named in -Entries, and so is
# anything else made or written after the run started. The run's own changes are passed over:
# the times of the folders it moved items out of, named by their paths in the .sandbox, the .sandbox's own as '', and
# its .removing folder. Nothing where it shows no change.
function Find-SandboxChange {
    param(
        [Parameter(Mandatory)] [string] $Sandbox,
        [Parameter(Mandatory)] [datetime] $Since,
        [AllowEmptyCollection()] [string[]] $Touched = @(),
        [AllowEmptyCollection()] [string[]] $Entries = @(),
        [Parameter(Mandatory)] [string] $ShownSandbox
    )

    if (-not [System.IO.Directory]::Exists($Sandbox)) { return }

    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]0
    $options.IgnoreInaccessible = $false
    $isFolder = { param([System.IO.FileSystemInfo] $Entry) $Entry -is [System.IO.DirectoryInfo] -and ($Entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0 }
    # A folder the run moved items out of has times the run set, and its entries are read instead.
    $changedAt = { param([System.IO.FileSystemInfo] $Entry, [bool] $ByTheRun) -not $ByTheRun -and ($Entry.CreationTimeUtc -gt $Since -or $Entry.LastWriteTimeUtc -gt $Since) }
    $top = [System.IO.DirectoryInfo]::new($Sandbox)
    $pending = [System.Collections.Generic.Stack[object]]::new()
    # A folder whose own times changed is named only where nothing in it shows what changed.
    $changedFolder = if (& $changedAt $top ($Touched -ccontains '')) { "its .sandbox changed as the run removed it" } else { '' }

    foreach ($entry in $top.GetFileSystemInfos('*', $options)) {
        if ($entry.Name -ceq $removingFolder) { continue }
        $shown = "$ShownSandbox/$($entry.Name)"

        # A folder moved in keeps its times, so it's known by its name, whatever it's named.
        if ($Entries -cnotcontains $entry.Name) {
            return "its .sandbox holds $shown, which the run didn't remove"
        }
        elseif ((& $isFolder $entry) -and $toolingFolders.Contains($entry.Name)) {
            if (-not $changedFolder -and (& $changedAt $entry $false)) { $changedFolder = "$shown changed as the run removed it" }
            $pending.Push(@($entry, $shown))
        }
        elseif ((& $isFolder $entry) -and $entryFolders -ccontains $entry.Name) {
            foreach ($inner in $entry.GetFileSystemInfos('*', $options)) { return "its .sandbox holds $shown/$($inner.Name), which the run didn't remove" }
            if (-not $changedFolder -and (& $changedAt $entry ($Touched -ccontains $entry.Name))) { $changedFolder = "$shown changed as the run removed it" }
        }
        else {
            return "its .sandbox holds $shown, which the run didn't remove"
        }
    }

    # The tooling's folders are read whole, past no link.
    while ($pending.Count -gt 0) {
        $folder, $shownFolder = $pending.Pop()

        foreach ($entry in $folder.GetFileSystemInfos('*', $options)) {
            $shown = "$shownFolder/$($entry.Name)"

            if (& $isFolder $entry) {
                if (-not $changedFolder -and (& $changedAt $entry $false)) { $changedFolder = "$shown changed as the run removed it" }
                $pending.Push(@($entry, $shown))
            }
            elseif (& $changedAt $entry $false) {
                return "$shown was written as the run removed it"
            }
        }
    }

    $changedFolder
}

# What one side of a refspec gives for a reference: the part its * stands for, or '' where the side names the reference
# whole. Nothing where the side doesn't match the reference.
function Get-RefspecMatch {
    param([Parameter(Mandatory)] [string] $Pattern, [Parameter(Mandatory)] [string] $Reference)

    $star = $Pattern.IndexOf('*')

    if ($star -lt 0) {
        if ($Pattern -ceq $Reference) { return '' }
        return $null
    }

    $prefix = $Pattern.Substring(0, $star)
    $suffix = $Pattern.Substring($star + 1)

    if ($Reference.Length -ge $prefix.Length + $suffix.Length -and $Reference.StartsWith($prefix, [System.StringComparison]::Ordinal) -and
        $Reference.EndsWith($suffix, [System.StringComparison]::Ordinal)) {
        return $Reference.Substring($prefix.Length, $Reference.Length - $prefix.Length - $suffix.Length)
    }

    $null
}

# Why a repository may hold work saved nowhere else: a change, a file git doesn't ignore, a stash, or any commit any of
# its references or their reflogs holds, HEAD and its own tracking references included, since the cleanup reads no
# remote but the project's, so those tracking references can't show a commit saved. A warning git gives as it reads
# those commits keeps it too. A bare repository has no changes to hold. Nothing where it holds none.
function Get-UnsavedWork {
    param([Parameter(Mandatory)] [string] $Repository, [switch] $Bare)

    $at = @(Get-RepositoryArgument -Repository $Repository -Bare:$Bare)

    if (-not $Bare) {
        $status = Invoke-LeftoverGit -Path $Repository -Arguments $statusArguments

        if ($status.Code -ne 0) {
            return "git can't read it: $(Get-GitErrorText $status)"
        }

        if ($status.Text) {
            return "it holds changes or files git doesn't ignore"
        }
    }

    if ((Invoke-LeftoverGit -Path $Repository -Arguments ($at + @('rev-parse', '--verify', '--quiet', 'refs/stash'))).Code -eq 0) {
        return 'it holds stashes'
    }

    $held = Invoke-LeftoverGit -Path $Repository -Arguments ($at + @('rev-list', '--max-count=1', '--all', '--reflog'))

    if ($held.Code -ne 0) {
        return "git can't read its commits: $(Get-GitErrorText $held)"
    }

    if (@($held.Text -split "`n" | Where-Object { $_ -match '^[0-9a-f]{40,64}$' })) {
        return "it holds commits, which the cleanup can't show are on a remote, since it reads none but the project's"
    }

    if ($held.Text) {
        return "git warns as it reads its commits: $(Get-GitErrorText $held)"
    }
}

# Why the repositories and linked worktrees a thing holds keep it, read from its content: a linked worktree other than
# those given, which the worktree rule decides; a filter command a repository configures, which git status would run;
# or work a repository may hold saved nowhere else. Nothing where none of these holds. Names are shown through the
# scriptblock given.
function Get-HeldWork {
    param([Parameter(Mandatory)] [object] $Content, [Parameter(Mandatory)] [scriptblock] $ShownName, [string[]] $Registered = @())

    foreach ($worktree in $Content.Worktrees) {
        $isRegistered = @($Registered | Where-Object { [string]::Equals($_, (Resolve-LinkPath $worktree.Path), $pathComparison) }).Count -gt 0
        if ($isRegistered) { continue }
        if ($worktree.Problem) { return "it holds $(& $ShownName $worktree.Path), whose $($worktree.Problem)" }
        return "it holds $(& $ShownName $worktree.Path), a worktree git doesn't list for this project, whose repository's git folder is $($worktree.Common)"
    }

    $all = @($Content.Repositories | ForEach-Object { [pscustomobject]@{ Path = $_; Bare = $false } }) + @($Content.Bare | ForEach-Object { [pscustomobject]@{ Path = $_; Bare = $true } })

    # Every configuration is read before any status runs, since a repository's status runs its submodules' filters too.
    foreach ($repository in $all) {
        try {
            $filters = @(Get-ConfiguredFilter -Repository $repository.Path -Bare:$repository.Bare)
        }
        catch {
            return "the repository $(& $ShownName $repository.Path) can't be read: $($_.Exception.Message)"
        }

        if ($filters) { return "the repository $(& $ShownName $repository.Path) configures a filter command, $($filters -join ', '), which git status would run" }
    }

    foreach ($repository in $all) {
        $why = Get-UnsavedWork -Repository $repository.Path -Bare:$repository.Bare
        if ($why) { return "the repository $(& $ShownName $repository.Path) may hold work saved nowhere else: $why" }
    }
}

# Whether every commit a tip reaches is reachable from the commits given, or else on the remote's dev as an equivalent
# patch, which a rebase landing leaves. The commits reach git on its input, so their number has no limit.
function Test-CommitSaved {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Tip,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $On,
        [AllowEmptyString()] [string] $Dev
    )

    # The commits the tip reaches that none given reaches, read with the arguments given.
    $readMissing = {
        param([string[]] $Arguments)
        Invoke-LeftoverGit -Path $Path -Arguments (@('rev-list', '--stdin') + $Arguments + @($Tip)) -StandardInput @($On | ForEach-Object { "^$_" })
    }

    $missing = & $readMissing @()

    if ($missing.Code -ne 0) {
        throw "git couldn't read the commits $Tip reaches in ${Path}: $(Get-GitErrorText $missing)"
    }

    $commits = @($missing.Text -split "`n" | Where-Object { $_ })

    if ($commits.Count -eq 0) {
        return $true
    }

    if (-not $Dev) {
        return $false
    }

    # A merge has no patch of its own to compare.
    if ((& $readMissing @('--merges', '--max-count=1')).Text) {
        return $false
    }

    $unmatched = Invoke-LeftoverGit -Path $Path -Arguments 'rev-list', '--cherry-pick', '--right-only', '--no-merges', "$Dev...$Tip"

    if ($unmatched.Code -ne 0) {
        throw "git couldn't compare $Tip with $Dev in ${Path}: $(Get-GitErrorText $unmatched)"
    }

    $unmatchedCommits = @($unmatched.Text -split "`n" | Where-Object { $_ })
    @($commits | Where-Object { $unmatchedCommits -ccontains $_ }).Count -eq 0
}

# Moves a thing aside, into a .sandbox's removing folder, in one rename, and returns where it went. Throws where the
# system refuses the rename, as Windows does while a process holds a file in it or works in it.
function Move-Aside {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Removing)

    $null = New-Item -ItemType Directory -Force -Path $Removing -WhatIf:$false
    $target = Join-Path $Removing ([guid]::NewGuid().ToString('N'))

    if ([System.IO.Directory]::Exists($Path)) {
        [System.IO.Directory]::Move($Path, $target)
    }
    else {
        [System.IO.File]::Move($Path, $target)
    }

    $target
}

# Deletes a file, or a link as the link, that has the read-only attribute, leaving the attribute as it is, so a file
# hard-linked from elsewhere keeps it there. Compiled only where a read-only file is met.
$readOnlyDeletionSource = @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace DevWorkflows
{
    public static class ReadOnlyDeletion
    {
        private const uint DeleteAccess = 0x00010000;
        private const uint ShareAll = 0x7;
        private const uint OpenExisting = 3;
        private const uint OpenReparsePoint = 0x00200000;
        private const uint BackupSemantics = 0x02000000;
        private const int FileDispositionInfoEx = 21;
        // FILE_DISPOSITION_FLAG_DELETE, FILE_DISPOSITION_FLAG_POSIX_SEMANTICS and
        // FILE_DISPOSITION_FLAG_IGNORE_READONLY_ATTRIBUTE.
        private const uint DispositionFlags = 0x1 | 0x2 | 0x10;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetFileInformationByHandle(SafeFileHandle handle, int informationClass, ref uint flags, uint size);

        public static void Delete(string path)
        {
            string extended = path.StartsWith(@"\\?\") ? path : path.StartsWith(@"\\") ? @"\\?\UNC\" + path.Substring(2) : @"\\?\" + path;

            using (SafeFileHandle handle = CreateFileW(extended, DeleteAccess, ShareAll, IntPtr.Zero, OpenExisting, OpenReparsePoint | BackupSemantics, IntPtr.Zero))
            {
                if (handle.IsInvalid)
                {
                    throw new IOException("Opening " + path + " to delete it failed: " + new Win32Exception(Marshal.GetLastWin32Error()).Message);
                }

                uint flags = DispositionFlags;

                if (!SetFileInformationByHandle(handle, FileDispositionInfoEx, ref flags, sizeof(uint)))
                {
                    throw new IOException("Deleting " + path + " failed: " + new Win32Exception(Marshal.GetLastWin32Error()).Message);
                }
            }
        }
    }
}
'@

# Deletes one file, or one link as the link, leaving its attributes as they are, since a file's attributes are shared by
# each of its hard links. On Windows a read-only one is deleted through the system's own call, which ignores the
# attribute; elsewhere a file's own mode doesn't stop its removal.
function Remove-AsideEntry {
    param([Parameter(Mandatory)] [System.IO.FileSystemInfo] $Entry)

    if ($IsWindows -and ($Entry.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
        if (-not ('DevWorkflows.ReadOnlyDeletion' -as [type])) {
            Add-Type -TypeDefinition $readOnlyDeletionSource
        }

        [DevWorkflows.ReadOnlyDeletion]::Delete($Entry.FullName)
    }
    elseif ($Entry -is [System.IO.DirectoryInfo]) {
        [System.IO.Directory]::Delete($Entry.FullName, $false)
    }
    else {
        [System.IO.File]::Delete($Entry.FullName)
    }
}

# Removes a thing moved aside, its read-only files included, removing a link, in it or as it, rather than what it links
# to. It changes nothing outside the thing: it sets no attribute on a file or a link, and makes only the thing's own
# folders writable, the read-only attribute cleared on Windows and the owner's write bit added elsewhere.
function Remove-Aside {
    param([Parameter(Mandatory)] [string] $Path)

    $top = if ([System.IO.Directory]::Exists($Path)) { [System.IO.DirectoryInfo]::new($Path) } else { [System.IO.FileInfo]::new($Path) }

    if ($top -is [System.IO.FileInfo] -or ($top.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        Remove-AsideEntry -Entry $top
        return
    }

    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]0
    $options.IgnoreInaccessible = $false
    $pending = [System.Collections.Generic.Stack[System.IO.DirectoryInfo]]::new()
    $pending.Push($top)
    $readOnly = [System.Collections.Generic.List[System.IO.FileSystemInfo]]::new()

    while ($pending.Count -gt 0) {
        $folder = $pending.Pop()

        if ($IsWindows) {
            if (($folder.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                $folder.Attributes = $folder.Attributes -band -bnot [System.IO.FileAttributes]::ReadOnly
            }
        }
        elseif (($folder.UnixFileMode -band [System.IO.UnixFileMode]::UserWrite) -eq 0) {
            $folder.UnixFileMode = $folder.UnixFileMode -bor [System.IO.UnixFileMode]::UserWrite
        }

        foreach ($entry in $folder.EnumerateFileSystemInfos('*', $options)) {
            $isLink = ($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0

            if ($entry -is [System.IO.DirectoryInfo] -and -not $isLink) {
                $pending.Push($entry)
            }
            elseif ($IsWindows -and ($entry.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                $readOnly.Add($entry)
            }
        }
    }

    # What the system's removal refuses goes first, and the system's removal takes the rest without following a link.
    foreach ($entry in $readOnly) {
        Remove-AsideEntry -Entry $entry
    }

    [System.IO.Directory]::Delete($Path, $true)
}

# One thing the cleanup found: what it is, whether it's a leftover and was removed, why, the secrets it holds by their
# kind, and whether it's a fault the maintainer needs to hear of.
function New-LeftoverResult {
    param(
        [Parameter(Mandatory)] [string] $Kind,
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [bool] $Leftover,
        [Parameter(Mandatory)] [string] $Reason,
        [bool] $Removed = $false,
        [string[]] $Sensitive = @(),
        [bool] $Fault = $false
    )

    [pscustomobject]@{
        Kind      = $Kind
        Name      = $Name
        Leftover  = $Leftover
        Removed   = $Removed
        Reason    = $Reason
        Sensitive = @($Sensitive)
        Fault     = $Fault
    }
}

function Remove-Leftover {
    <#
    .SYNOPSIS
    Finds what a project's sessions left behind and no longer need, and removes it: the items in .sandbox, the local
    and remote branches, and the worktrees.

    .DESCRIPTION
    Acts on one project: the repository the path is in, its worktrees, the .sandbox of each working tree, and the
    remote dev tracks. A thing is a leftover only where its rule finds it so and every guard holds, as the cleanup
    rules in Agents set out. The window is seven days in which nothing wrote to the thing or made anything in it.

    - An item is an entry at the top of a .sandbox, or an entry of its tmp, logs or worktrees folder. It's a leftover
      once the window has passed since anything in it was written, unless a .keep file sits at its top, whose first
      line says what needs it. The folders the tooling writes and reads again, tools, gate, upgrade and packages, are
      kept whole. In the main working tree's packages, each folder holding a .consumer file is a pre-test's package
      folder and an item of its own, kept while the folder the file's first line names is there, in the main working
      tree or a worktree git lists, unless a later pre-test of that consumer and of the tool its second line names
      replaced it; every other entry there is kept whole. A folder with a .git file whose git folder
      isn't the common one is a linked worktree, at any depth: one git lists for this project is left to the worktree
      rule, and an item that holds any other is kept.
    - A local branch is a leftover where it's no permanent branch, no working tree has it checked out, is rebasing it,
      has a rebase that updates it or is bisecting from it, every commit on it is on the remote's dev, as an ancestor or
      as an equivalent patch, and it hasn't moved within the window. It's removed only at the commit it was judged at,
      with its configuration.
    - A remote branch is a leftover by the same rule, where no open pull request has it as its head or its base. The
      remote-tracking references to what the remote no longer has are pruned.
    - A linked worktree is a leftover where it isn't locked, holds no change and no file git doesn't ignore, every
      commit its HEAD reaches is on the remote, nothing was committed, checked out, staged or written in it within the
      window, its .sandbox's tooling folders included, no repository nested in it, in those tooling folders too, holds
      unsaved work, and its .sandbox holds nothing kept. Its content is read as an item's is, and its secrets named, its
      .sandbox's tooling folders' too. One whose HEAD names no commit stays. A worktree record whose folder is gone is
      removed on its own where every commit its HEAD reaches is on the remote and its record shows nothing done in it
      within the window. One that a worktree in a .sandbox still uses, moved there by hand, stays as a fault naming git
      worktree repair.

    The guards: a repository an item holds keeps it while it holds a change, a file git doesn't ignore, a stash, any
    commit that any of its references or their reflogs holds, HEAD and its own tracking references included, since the
    cleanup reads no remote but the project's and so can't show the commit saved, a warning git gives as it reads those
    commits, or a filter command its own configuration names, which git status would run. A bare repository counts, read
    through its git folder, so a scratch bare remote stays, as does one git refuses to read. A thing a run slot is held
    from inside, or that holds the session's location, stays. A thing is moved aside into its .sandbox's .removing
    folder in one rename before it's removed, so on Windows a thing a process holds a file in, or works in, stays. A
    removal that stops partway leaves its remnant there, and the next run removes it. A thing moved aside is read again,
    and moved back where something in it was written after the run started, a .keep file is now at its top or a worktree
    is now locked. The run's start is the earlier of its own clock's and the file system's, less a minute. A worktree is
    read again with its .sandbox, past the run's own changes there, and stays where another process put or wrote
    anything in it. One whose path was made again meanwhile waits there as a .kept folder for the maintainer. One run at
    a time works on a project, and a second one started meanwhile stops.

    A leftover that holds a secret by its kind, a certificate or key file, a package registry's credential file, an
    environment file or a browser's profile, is removed first and names each one. A thing kept once it was read whole
    names its secrets too, and with -WhatIf so does an item a .keep file keeps. A linked worktree that has a permanent branch checked out and stays is a fault, whose reason
    names the remedy.

    It needs git 2.41 or later, and refuses an older one before it reads or changes anything.

    It reads the remote once, in one fetch, and with -WhatIf once more, in that fetch's dry run. It reads the open pull
    requests in one call where a remote branch could be a leftover. It fetches by the configured refspecs that fetch
    into the remote's tracking references, whatever they fetch from, with the negative ones, or by the standard one for
    its branches where none does, and never a submodule. So a prune removes a tracking reference alone, and no tag,
    whatever the configuration says. A tracking reference is a remote branch only where every refspec that fetches into
    it names a branch. The remote's dev is the one tracking reference fetched from its dev, whatever its name, and every
    branch stays where none is, or more than one. Where a tracking reference can't be read, as where its object is
    missing, it fetches nothing, and every branch and worktree stays, as they do where a read of them fails after the
    fetch. The removal still reports each tracking reference its prune removed, read by name, where its fetch or a later
    read fails, and warns where those names can't be read. A worktree's commits are saved only where a tracking
    reference holds them that a configured refspec fetches into from no source a negative refspec leaves out, that isn't
    symbolic, and that the prune doesn't remove, since git's prune passes over a symbolic reference and one with any
    source left out. With -WhatIf, the fetch prunes nothing, and the same fetch, run dry, names the tracking references
    the removal would prune, which the listing leaves out too.

    .PARAMETER Path
    The repository, or any worktree of it.

    .PARAMETER Remote
    The project's remote: the one dev tracks by default, or origin where dev tracks none.

    .PARAMETER Repository
    The repository on GitHub, as owner/name, whose open pull requests are read: the remote's by default.

    .PARAMETER RunSlotDirectory
    The folder the machine's run slots are in.

    .OUTPUTS
    One result for each thing found: its Kind (Item, Worktree, WorktreeRecord, Branch, RemoteBranch or
    TrackingReference), its Name, whether it's a Leftover and was Removed, the Reason, the Sensitive files and folders
    it holds, and whether it's a Fault.

    .EXAMPLE
    Remove-Leftover -WhatIf

    .EXAMPLE
    Remove-Leftover | Where-Object { ($_.Removed -and $_.Sensitive) -or $_.Fault }
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [string] $Path = (Get-Location).Path,
        [string] $Remote = '',
        [string] $Repository = '',
        [string] $RunSlotDirectory = (Join-Path $HOME '.dev-workflows' 'slots')
    )

    # git's version is read before anything else, so a git too old for the listing's dry run reads and changes nothing.
    $reported = & $readGitVersion
    if ($reported.Code -ne 0 -or $reported.Text -notmatch '^git version (?<version>\d+\.\d+(\.\d+)?)') { throw "Remove-Leftover couldn't read git's version: $($reported.Text)" }
    $gitVersion = [version]$Matches['version']
    if ($gitVersion -lt $minimumGitVersion) { throw "Remove-Leftover needs git $minimumGitVersion or later, whose fetch --porcelain its listing reads, and found git $gitVersion." }

    $Path = ConvertTo-FullPath $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    $isListing = [bool] $WhatIfPreference
    # The time after which a write counts as made while the run works: its start, less a minute, so a clock that steps
    # back meanwhile, as a virtual machine's does when it's synced, can't hide a write. Everything the run removes is
    # older than the window, so the minute keeps nothing that would go. A removal takes the earlier of this process's
    # start and the file system's, which it reads from its lock as it writes it.
    $changedSince = (& $readClock).AddMinutes(-1)
    $since = [datetime]::UtcNow - $leftoverWindow
    $windowText = "the last $($leftoverWindow.TotalDays) days"
    $formatDate = { param([datetime] $Time) $Time.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture) }

    # The repository's worktrees, the main working tree first.
    $listed = Invoke-LeftoverGit -Path $Path -Arguments 'worktree', 'list', '--porcelain'

    if ($listed.Code -ne 0) {
        throw "$Path isn't in a git repository: $(Get-GitErrorText $listed)"
    }

    $worktrees = [System.Collections.Generic.List[object]]::new()

    foreach ($block in $listed.Text -split "`n`n") {
        $worktree = [ordered]@{ Path = ''; Head = ''; Branch = ''; Locked = $null; Prunable = $false; Bare = $false }

        foreach ($line in $block -split "`n") {
            switch -Regex ($line) {
                '^worktree (?<path>.+)$' { $worktree.Path = ConvertTo-FullPath $Matches['path'] }
                '^HEAD (?<commit>[0-9a-f]+)$' { $worktree.Head = $Matches['commit'] }
                '^branch refs/heads/(?<branch>.+)$' { $worktree.Branch = $Matches['branch'] }
                '^locked ?(?<reason>.*)$' { $worktree.Locked = $Matches['reason'] }
                '^prunable' { $worktree.Prunable = $true }
                '^bare$' { $worktree.Bare = $true }
            }
        }

        if ($worktree.Path) { $worktrees.Add([pscustomobject] $worktree) }
    }

    $main = $worktrees[0]

    if ($main.Bare) {
        throw "The repository at $($main.Path) is bare, so it has no main working tree to clean."
    }

    $devWorkflowsHome = ConvertTo-FullPath (Join-Path $HOME '.dev-workflows')

    if (Test-PathWithin -Path $main.Path -Folder $devWorkflowsHome) {
        throw "$($main.Path) is in the machine's Dev-Workflows home, whose checkouts the cleanup never touches."
    }

    if (-not $Remote) {
        $tracked = Invoke-LeftoverGit -Path $main.Path -Arguments 'config', '--get', 'branch.dev.remote'
        $Remote = if ($tracked.Code -eq 0 -and $tracked.Text) { $tracked.Text } else { 'origin' }
    }

    if ((Invoke-LeftoverGit -Path $main.Path -Arguments 'remote', 'get-url', $Remote).Code -ne 0) {
        throw "The repository at $($main.Path) has no remote $Remote; give -Remote, the project's own."
    }

    $shownName = {
        param([string] $Full)
        if (Test-PathWithin -Path $Full -Folder $main.Path) { [System.IO.Path]::GetRelativePath($main.Path, $Full) -replace '\\', '/' } else { $Full }
    }
    # The paths a thing is compared with are read with their links resolved, so a linked folder can't hide a match.
    $location = Resolve-LinkPath (Get-Location).ProviderPath
    $slotHolders = @(Get-RunSlot -Count 64 -Directory $RunSlotDirectory | Where-Object { $_.Held -and $_.Directory } |
            ForEach-Object { [pscustomobject]@{ Slot = $_.Slot; Directory = Resolve-LinkPath $_.Directory } })
    $registered = @($worktrees | ForEach-Object { [pscustomobject]@{ Path = $_.Path; Resolved = Resolve-LinkPath $_.Path } })
    $commonDirectory = Invoke-LeftoverGit -Path $main.Path -Arguments 'rev-parse', '--path-format=absolute', '--git-common-dir'

    if ($commonDirectory.Code -ne 0) {
        throw "git couldn't read the git folder of the repository at $($main.Path): $(Get-GitErrorText $commonDirectory)"
    }

    $commonDirectory = Resolve-LinkPath $commonDirectory.Text

    # Why a thing stays whatever its rule finds: it holds another worktree, the session's location, or where a run slot
    # is held from. Nothing where none of these holds.
    $heldBy = {
        param([string] $Full)
        $resolved = Resolve-LinkPath $Full
        $worktree = @($registered | Where-Object { -not [string]::Equals($_.Resolved, $resolved, $pathComparison) -and (Test-PathWithin -Path $_.Resolved -Folder $resolved) } | Select-Object -First 1)
        if ($worktree) { return "it holds the worktree $(& $shownName $worktree[0].Path), which its own rule decides" }
        if (Test-PathWithin -Path $location -Folder $resolved) { return 'this session works in it' }
        $slot = @($slotHolders | Where-Object { Test-PathWithin -Path $_.Directory -Folder $resolved } | Select-Object -First 1)
        if ($slot) { return "run slot $($slot[0].Slot) is held from inside it" }
    }

    # Whether a folder is a registered worktree, which the worktree rule decides.
    $isRegistered = {
        param([System.IO.FileSystemInfo] $Entry)
        $resolved = Resolve-LinkPath $Entry.FullName
        @($registered | Where-Object { [string]::Equals($_.Resolved, $resolved, $pathComparison) }).Count -gt 0
    }
    $registeredPaths = @($registered | ForEach-Object { $_.Resolved })

    # Moves a thing aside, reads it again, and removes it. The check gives why it stays where it changed after the run
    # started, and the thing is moved back. Returns why it stays, and whether that's a fault, where the move is refused
    # or the thing changed, and nothing otherwise.
    $remove = {
        param([string] $Full, [string] $Removing, [scriptblock] $Check)
        & $removalSteps.BeforeMove $Full
        try {
            $aside = Move-Aside -Path $Full -Removing $Removing
        }
        catch {
            $cause = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
            return [pscustomobject]@{ Reason = "the system refused to move it aside, as it does while a process holds a file in it or works in it: $cause"; Fault = $false }
        }
        & $removalSteps.AfterMove $Full $aside
        $changed = try { & $Check $aside } catch { "it couldn't be read again as the run removed it: $($_.Exception.Message)" }
        # A write that makes the path again after the move is a change too, and the thing can't then go back there.
        if (-not $changed -and ([System.IO.Directory]::Exists($Full) -or [System.IO.File]::Exists($Full))) { $changed = 'its path was made again as the run removed it' }
        if ($changed) {
            try {
                if ([System.IO.Directory]::Exists($aside)) { [System.IO.Directory]::Move($aside, $Full) } else { [System.IO.File]::Move($aside, $Full) }
                return [pscustomobject]@{ Reason = $changed; Fault = $false }
            }
            catch {
                $kept = "$aside$heldBackSuffix"
                if ([System.IO.Directory]::Exists($aside)) { [System.IO.Directory]::Move($aside, $kept) } else { [System.IO.File]::Move($aside, $kept) }
                return [pscustomobject]@{ Reason = "$changed, and moving it back failed, so it waits in $(& $shownName $kept) for the maintainer: $($_.Exception.Message)"; Fault = $true }
            }
        }
        try {
            Remove-Aside -Path $aside
        }
        catch {
            Write-Warning "$(& $shownName $Full) was moved aside to $aside, and removing it stopped partway; the next run removes the rest: $($_.Exception.Message)"
        }
    }

    # The .sandbox of each working tree there is.
    $sandboxes = @(foreach ($worktree in $worktrees) {
            $sandbox = Join-Path $worktree.Path '.sandbox'
            if ([System.IO.Directory]::Exists($sandbox)) { [pscustomobject]@{ Worktree = $worktree.Path; Path = $sandbox } }
        })

    # One run at a time works on a project, so no run removes what another moved aside and is moving back.
    $lock = $null

    if (-not $isListing) {
        $lockFolder = Join-Path $main.Path '.sandbox' $removingFolder
        $null = New-Item -ItemType Directory -Force -Path $lockFolder -WhatIf:$false

        $lockPath = Join-Path $lockFolder $runLockFile

        try {
            $lock = [System.IO.FileStream]::new($lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        }
        catch {
            $cause = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
            # A sharing or lock violation on Windows, and the lock's EAGAIN or EWOULDBLOCK elsewhere, mean another process
            # holds the file.
            $isHeld = $cause -is [System.IO.IOException] -and $(if ($IsWindows) { ($cause.HResult -band 0xFFFF) -in 32, 33 } else { $cause.HResult -in 11, 35 })
            if ($isHeld) { throw "Another run of Remove-Leftover holds the project's lock, $lockPath; run it again once that one ends: $($cause.Message)" }
            # Elsewhere than Windows, a lock that another system's run holds through a shared drive, as Windows holds
            # one WSL opens through its drive mount, gives a denied access, as a lock without the permission does.
            $mayBeHeld = if (-not $IsWindows -and $cause -is [System.UnauthorizedAccessException]) { " Its access is denied, as it is where a run on another system holds it, such as Windows beside WSL; run it again once any such run ends, or else check the lock's permissions." }
            throw "The project's lock, $lockPath, can't be opened: $($cause.Message)$mayBeHeld"
        }
    }

    try {
        # The file system's clock can differ from this process's, as a host's does from its virtual machine's once the
        # host has slept, and the file times a write leaves come from it.
        if ($lock) {
            try {
                $stamp = [System.Text.Encoding]::UTF8.GetBytes("$PID`n")
                $lock.SetLength(0)
                $lock.Write($stamp, 0, $stamp.Length)
                $lock.Flush($true)
                $started = [System.IO.File]::GetLastWriteTimeUtc($lock.SafeFileHandle).AddMinutes(-1)
            }
            catch {
                throw "The project's lock, $lockPath, can't be written, whose time says when the run started: $($_.Exception.Message)"
            }

            if ($started -lt $changedSince) { $changedSince = $started }
        }

        # What a removal that stopped partway left goes first. What a run couldn't move back stays for the maintainer.
        foreach ($sandbox in $sandboxes) {
            $removing = Join-Path $sandbox.Path $removingFolder

            foreach ($remnant in @(if ([System.IO.Directory]::Exists($removing)) { Get-ChildItem -LiteralPath $removing -Force | Where-Object { $_.Name -cne $runLockFile } })) {
                $name = & $shownName $remnant.FullName

                if ($remnant.Name.EndsWith($heldBackSuffix, [System.StringComparison]::Ordinal)) {
                    New-LeftoverResult -Kind 'Item' -Name $name -Leftover $false -Fault $true -Reason 'it changed as a run removed it, and moving it back failed, so the maintainer decides where it goes'
                    continue
                }

                $removed = $false

                if ($PSCmdlet.ShouldProcess($name, 'Remove what a removal that stopped partway left')) {
                    try { Remove-Aside -Path $remnant.FullName; $removed = $true }
                    catch { Write-Warning "Removing $name stopped partway again: $($_.Exception.Message)" }
                }

                New-LeftoverResult -Kind 'Item' -Name $name -Leftover $true -Removed $removed -Reason 'a removal that stopped partway left it'
            }
        }

        # Each item's verdict, read before anything is removed.
        $toolingResults = [System.Collections.Generic.List[object]]::new()
        $items = [System.Collections.Generic.List[object]]::new()

        foreach ($sandbox in $sandboxes) {
            $entries = [System.Collections.Generic.List[System.IO.FileSystemInfo]]::new()
            # The pre-test package folders, by their full paths, each with the consumer and the tool its consumer file
            # names, and when that file was written.
            $preTests = @{}

            foreach ($entry in Get-ChildItem -LiteralPath $sandbox.Path -Force) {
                if ($entry.Name -ceq $removingFolder) {
                    continue
                }

                # In the main working tree's packages folder, a folder holding a consumer file is a pre-test's, an item of
                # its own, and every other entry is kept whole.
                if ($entry.PSIsContainer -and $entry.Name -ceq $preTestFolder -and $sandbox.Worktree -ceq $main.Path -and ($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
                    foreach ($inner in Get-ChildItem -LiteralPath $entry.FullName -Force) {
                        $marker = Join-Path $inner.FullName $consumerFile

                        if ($inner.PSIsContainer -and ($inner.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0 -and [System.IO.File]::Exists($marker)) {
                            $lines = [System.IO.File]::ReadAllLines($marker)
                            $preTests[(ConvertTo-FullPath $inner.FullName)] = [pscustomobject]@{
                                Consumer = if ($lines.Count -gt 0) { $lines[0].Trim() } else { '' }
                                Tool     = if ($lines.Count -gt 1) { $lines[1].Trim() } else { '' }
                                Written  = [System.IO.File]::GetLastWriteTimeUtc($marker)
                            }
                            $entries.Add($inner)
                        }
                        else {
                            $toolingResults.Add((New-LeftoverResult -Kind 'Item' -Name (& $shownName $inner.FullName) -Leftover $false -Reason "the tooling writes it and reads it again: $($toolingFolders[$entry.Name])"))
                        }
                    }
                }
                elseif ($entry.PSIsContainer -and $toolingFolders.Contains($entry.Name)) {
                    $toolingResults.Add((New-LeftoverResult -Kind 'Item' -Name (& $shownName $entry.FullName) -Leftover $false -Reason "the tooling writes it and reads it again: $($toolingFolders[$entry.Name])"))
                }
                elseif ($entry.PSIsContainer -and $entryFolders -ccontains $entry.Name) {
                    foreach ($inner in Get-ChildItem -LiteralPath $entry.FullName -Force) { $entries.Add($inner) }
                }
                else {
                    $entries.Add($entry)
                }
            }

            # When the newest consumer file of each consumer and tool was written: a later pre-test of the consumer
            # restores into a folder of its own, which the consumer reads from then on.
            $newestPreTest = [System.Collections.Generic.Dictionary[string, datetime]]::new([System.StringComparer]::FromComparison($pathComparison))

            foreach ($preTest in $preTests.Values) {
                $group = "$($preTest.Consumer)`n$($preTest.Tool)"
                if (-not $newestPreTest.ContainsKey($group) -or $preTest.Written -gt $newestPreTest[$group]) { $newestPreTest[$group] = $preTest.Written }
            }

            foreach ($entry in $entries) {
                $full = ConvertTo-FullPath $entry.FullName
                if (& $isRegistered $entry) {
                    continue
                }

                $verdict = [pscustomobject]@{ Sandbox = $sandbox; Path = $full; Name = (& $shownName $full); Leftover = $false; Gone = $false; Reported = $false; Reason = ''; Sensitive = @(); Fault = $false }
                $items.Add($verdict)
                $keep = Join-Path $full $keepFile

                if ($entry.PSIsContainer -and [System.IO.File]::Exists($keep)) {
                    $need = "$([System.IO.File]::ReadAllLines($keep) | Select-Object -First 1)".Trim()
                    $verdict.Reason = "it's kept: $(if ($need) { $need } else { "its $keepFile file doesn't say what needs it" })"
                    if ($isListing) { $verdict.Sensitive = @((Read-ItemContent -Path $full).Sensitive | ForEach-Object { & $shownName $_ }) }
                    continue
                }

                # A pre-test's package folder stays while the folder its consumer file names is there, in one of the
                # repository's working trees, and no later pre-test of that consumer and tool replaced it.
                if ($preTests.ContainsKey($full) -and $preTests[$full].Written -ge $newestPreTest["$($preTests[$full].Consumer)`n$($preTests[$full].Tool)"]) {
                    $consumer = $preTests[$full].Consumer
                    $resolvedConsumer = if ($consumer -and [System.IO.Path]::IsPathFullyQualified($consumer) -and [System.IO.Directory]::Exists($consumer)) { Resolve-LinkPath $consumer } else { '' }
                    # The working tree named is the innermost that holds the folder, as a snapshot worktree sits in the
                    # main working tree's .sandbox.
                    $holder = @(if ($resolvedConsumer) { $registered | Where-Object { Test-PathWithin -Path $resolvedConsumer -Folder $_.Resolved } | Sort-Object -Property { $_.Resolved.Length } -Descending })

                    if ($holder.Count -gt 0) {
                        $verdict.Reason = "a pre-test of $(& $shownName $consumer) reads it, and that folder is in the working tree $(& $shownName $holder[0].Path)"
                        continue
                    }
                }

                $held = & $heldBy $full

                if ($held) {
                    $verdict.Reason = $held
                    continue
                }

                try {
                    $content = Read-ItemContent -Path $full
                }
                catch {
                    $verdict.Reason = "it can't be read whole: $($_.Exception.Message)"
                    continue
                }

                $verdict.Sensitive = @($content.Sensitive | ForEach-Object { & $shownName $_ })

                if ($content.Newest -gt $since) {
                    $verdict.Reason = "something in it was written within $windowText, on $(& $formatDate $content.Newest)"
                    continue
                }

                $verdict.Reason = "$(Get-HeldWork -Content $content -ShownName $shownName -Registered $registeredPaths)"

                if (-not $verdict.Reason) {
                    $verdict.Leftover = $true
                    $verdict.Reason = "nothing in it was written within $windowText, and nothing keeps it"
                }
            }
        }

        # Why an item moved aside stays: a .keep file now at its top, or something in it written after the run started.
        $checkItem = {
            param([string] $Aside)
            if ([System.IO.File]::Exists((Join-Path $Aside $keepFile))) { return "a $keepFile file was put at its top as the run removed it" }
            if ((Read-ItemContent -Path $Aside -InsideOnly).Newest -gt $changedSince) { return 'something in it was written as the run removed it' }
        }

        # The sensitive leftovers are removed first, then the rest, and then the kept items are listed.
        $leftovers = @($items | Where-Object { $_.Leftover -and $_.Sensitive.Count -gt 0 }) + @($items | Where-Object { $_.Leftover -and $_.Sensitive.Count -eq 0 })

        # The folders of each .sandbox a removal moved an item out of, by their paths in it, the .sandbox's own as '':
        # the run's own changes, which a worktree's check passes over.
        $touchedFolders = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.HashSet[string]]]::new([System.StringComparer]::FromComparison($pathComparison))

        foreach ($item in $leftovers) {
            $removed = $false

            if ($PSCmdlet.ShouldProcess($item.Name, 'Remove the leftover')) {
                if (-not $touchedFolders.ContainsKey($item.Sandbox.Path)) { $touchedFolders[$item.Sandbox.Path] = [System.Collections.Generic.HashSet[string]]::new() }
                $parent = Split-Path -Parent $item.Path
                $null = $touchedFolders[$item.Sandbox.Path].Add('')
                if (-not [string]::Equals($parent, $item.Sandbox.Path, $pathComparison)) { $null = $touchedFolders[$item.Sandbox.Path].Add((Split-Path -Leaf $parent)) }
                $refused = & $remove $item.Path (Join-Path $item.Sandbox.Path $removingFolder) $checkItem

                if ($refused) {
                    $item.Leftover = $false
                    $item.Reason = "it stays, since $($refused.Reason)"
                    $item.Fault = $refused.Fault
                }
                else {
                    $removed = $true
                }
            }

            $item.Gone = $removed -or ($isListing -and $item.Leftover)
            $item.Reported = $true
            New-LeftoverResult -Kind 'Item' -Name $item.Name -Leftover $item.Leftover -Removed $removed -Reason $item.Reason -Sensitive $item.Sensitive -Fault $item.Fault
        }

        foreach ($item in @($items | Where-Object { -not $_.Reported })) {
            New-LeftoverResult -Kind 'Item' -Name $item.Name -Leftover $false -Reason $item.Reason -Sensitive $item.Sensitive
        }

        $toolingResults

        # The remote is fetched once, and with -WhatIf read once more in the dry run below. Where the fetch fails, or a
        # tracking reference can't be read before it, every branch and worktree stays, since what's on the remote can't
        # be read. With -WhatIf the fetch prunes nothing, whatever the configuration says. It fetches by the configured
        # refspecs that fetch into the remote's tracking references, whatever they fetch from, with the negative ones,
        # or by the standard one for its branches where none does. Tag following and tag pruning take no part, so a
        # prune removes a tracking reference alone. It never fetches a submodule, whose own fetch would prune by the
        # submodule's refspecs.
        $trackingPrefix = "refs/remotes/$Remote/"
        $configuredFetch = Invoke-LeftoverGit -Path $main.Path -Arguments 'config', '--get-all', "remote.$Remote.fetch"
        $refspecProblem = if ($configuredFetch.Code -notin 0, 1) { "git couldn't read $Remote's refspecs, so what's on it can't be read: $(Get-GitErrorText $configuredFetch)" } else { '' }
        $refspecs = @(if ($configuredFetch.Code -eq 0) { $configuredFetch.Text -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ } })
        $negativeRefspecs = @($refspecs | Where-Object { $_.StartsWith('^', [System.StringComparison]::Ordinal) })
        $trackingRefspecs = @(foreach ($refspec in @($refspecs | Where-Object { -not $_.StartsWith('^', [System.StringComparison]::Ordinal) })) {
                $source, $destination = $refspec.TrimStart('+') -split ':', 2
                if ($destination -and $destination.StartsWith($trackingPrefix, [System.StringComparison]::Ordinal)) {
                    [pscustomobject]@{ Refspec = $refspec; Source = $source; Destination = $destination }
                }
            })
        if (-not $trackingRefspecs) { $trackingRefspecs = @([pscustomobject]@{ Refspec = "+refs/heads/*:$trackingPrefix*"; Source = 'refs/heads/*'; Destination = "$trackingPrefix*" }) }
        $fetchArguments = @('--no-tags', '--no-prune-tags', '--no-recurse-submodules', '--refmap=', $Remote) + @($trackingRefspecs | ForEach-Object { $_.Refspec }) + $negativeRefspecs

        # The sources that the refspecs fetching into a tracking reference name for it, and whether a negative refspec
        # leaves a source out.
        $sourcesOf = {
            param([string] $Reference)
            @(foreach ($refspec in $trackingRefspecs) {
                    $part = Get-RefspecMatch -Pattern $refspec.Destination -Reference $Reference
                    if ($null -ne $part) { $refspec.Source.Replace('*', $part) }
                })
        }
        $isLeftOut = {
            param([string] $Source)
            @($negativeRefspecs | Where-Object { $null -ne (Get-RefspecMatch -Pattern $_.Substring(1) -Reference $Source) }).Count -gt 0
        }
        # The remote's branch a tracking reference holds: the one every refspec that fetches into it names under
        # refs/heads/, and that no negative refspec leaves out. Nothing where it holds anything else, such as a pull
        # request's head.
        $remoteBranchOf = {
            param([string] $Reference)
            $sources = @(& $sourcesOf $Reference | Sort-Object -CaseSensitive -Unique)
            if ($sources.Count -ne 1 -or -not $sources[0].StartsWith('refs/heads/', [System.StringComparison]::Ordinal) -or (& $isLeftOut $sources[0])) { return '' }
            $sources[0].Substring('refs/heads/'.Length)
        }
        # The remote's tracking references, each with the commit it holds, less HEAD and the symbolic ones, which no
        # prune removes. Each object is read for its type, so a reference whose object is missing fails the read. A
        # failed read, given by git's error lines, or anything else git writes as it reads them, goes to the unread
        # list. An entry there keeps every branch and worktree, in the listing and the removal alike: before the fetch,
        # since the removal's prune would drop the reference that the listing's fetch fails on, and after it, since the
        # remote's branches can't be judged from a read that failed.
        $unreadTracking = [System.Collections.Generic.List[string]]::new()
        $readTracking = {
            $read = Invoke-LeftoverGit -Path $main.Path -Arguments 'for-each-ref', '--format=%(if)%(symref)%(then)%(else)%(objectname) %(objecttype) %(refname)%(end)', $trackingPrefix
            if ($read.Code -ne 0) { $unreadTracking.Add((Get-GitErrorText $read)) }
            @(foreach ($line in @($read.Text -split "`n" | Where-Object { $_ -and $read.Code -eq 0 })) {
                    $object, $type, $name = $line -split ' ', 3
                    if ($object -notmatch '^[0-9a-f]+$' -or -not $type -or -not "$name".StartsWith($trackingPrefix, [System.StringComparison]::Ordinal)) { $unreadTracking.Add($line) }
                    elseif ($name -cne "${trackingPrefix}HEAD") { [pscustomobject]@{ Name = $name; Object = $object } }
                })
        }
        # Why what's on the remote can't be read, where a read of its tracking references failed or left a line unread.
        # Nothing where none did.
        $unreadProblem = { if ($unreadTracking.Count) { "git can't read every one of $Remote's tracking references, so what's on it can't be read: $($unreadTracking[0])" } }
        # The names of the remote's tracking references, less HEAD and the symbolic ones, read without their objects, so
        # one whose object is missing is named too. A failed read, or a line that names none, goes to the unread list.
        $readTrackingNames = {
            $read = Invoke-LeftoverGit -Path $main.Path -Arguments 'for-each-ref', '--format=%(if)%(symref)%(then)%(else)%(refname)%(end)', $trackingPrefix
            if ($read.Code -ne 0) { $unreadTracking.Add((Get-GitErrorText $read)) }
            @(foreach ($name in @($read.Text -split "`n" | Where-Object { $_ -and $read.Code -eq 0 })) {
                    if (-not $name.StartsWith($trackingPrefix, [System.StringComparison]::Ordinal)) { $unreadTracking.Add($name) }
                    elseif ($name -cne "${trackingPrefix}HEAD") { $name }
                })
        }
        $trackingBefore = @(& $readTrackingNames)
        $null = & $readTracking
        $remoteProblem = if ($refspecProblem) { $refspecProblem } else { "$(& $unreadProblem)" }
        $fetched = $null

        if (-not $remoteProblem) {
            $fetched = Invoke-LeftoverGit -Path $main.Path -Arguments (@('fetch', '--quiet', $(if ($isListing) { '--no-prune' } else { '--prune' })) + $fetchArguments)
            if ($fetched.Code -ne 0) { $remoteProblem = "fetching $Remote failed, so what's on it can't be read: $(Get-GitErrorText $fetched)" }
        }

        $stale = @()

        # What the removal's prune removed: the names gone once its fetch ran, whether or not the fetch failed after it.
        if ($fetched -and -not $isListing) {
            $unreadBefore = $unreadTracking.Count
            $trackingAfter = @(& $readTrackingNames)

            if ($unreadTracking.Count -gt $unreadBefore) {
                Write-Warning "What the fetch from $Remote pruned can't be read: $($unreadTracking[$unreadBefore])"
            }
            else {
                $stale = @($trackingBefore | Where-Object { $trackingAfter -cnotcontains $_ })
            }
        }

        if ($remoteProblem) {
            Write-Warning "Every branch and worktree stays: $remoteProblem"
        }
        elseif ($isListing) {
            # The same fetch, pruning, run dry, names what the removal would prune: a line whose flag is - per reference.
            $pruned = Invoke-LeftoverGit -Path $main.Path -Arguments (@('fetch', '--porcelain', '--dry-run', '--prune') + $fetchArguments)

            if ($pruned.Code -ne 0) {
                $remoteProblem = "reading which of $Remote's branches are gone failed, so what's on it can't be read: $(Get-GitErrorText $pruned)"
                Write-Warning "Every branch and worktree stays: $remoteProblem"
            }
            else {
                $stale = @(foreach ($line in $pruned.Text -split "`n") { if ($line -match '^- \S+ \S+ (?<reference>\S+)$') { $Matches['reference'] } })
            }
        }

        foreach ($reference in $stale) {
            New-LeftoverResult -Kind 'TrackingReference' -Name $reference.Substring('refs/remotes/'.Length) -Leftover $true -Removed (-not $isListing) -Reason "$Remote no longer has what it tracks"
        }

        # What the remote holds, as this run read it: each tracking reference that a configured refspec fetches into, from
        # no source a negative refspec leaves out, since git's prune passes over a reference with any such source, less
        # the symbolic ones and those the prune removed or, with -WhatIf, would remove. Only the commits these hold show
        # that a worktree's commits are saved, so the listing and the removal judge alike. The remote's dev is the commit
        # of the one of them fetched from its dev, whatever its name, and none where none is, or more than one.
        $fetchedInto = {
            param([string] $Reference)
            $sources = @(& $sourcesOf $Reference)
            $sources.Count -gt 0 -and @($sources | Where-Object { & $isLeftOut $_ }).Count -eq 0
        }
        $tracking = @(if (-not $remoteProblem) { & $readTracking })

        if (-not $remoteProblem) {
            $remoteProblem = "$(& $unreadProblem)"
            if ($remoteProblem) { Write-Warning "Every branch and worktree stays: $remoteProblem" }
        }

        $onRemote = @(if (-not $remoteProblem) { $tracking | Where-Object { $stale -cnotcontains $_.Name -and (& $fetchedInto $_.Name) } })
        $onRemoteCommits = @($onRemote | ForEach-Object { $_.Object } | Sort-Object -Unique)
        $devs = @($onRemote | Where-Object { (& $remoteBranchOf $_.Name) -ceq 'dev' })
        $dev = if ($devs.Count -eq 1) { $devs[0].Object } else { '' }
        $noDev = "no tracking reference, or more than one, is fetched from $Remote's dev, so what's on it can't be read"

        # The worktrees go before the branches, so a branch a removed worktree had checked out is judged by the branch rule.
        $remaining = [System.Collections.Generic.List[object]]::new()
        $remaining.Add($main)
        New-LeftoverResult -Kind 'Worktree' -Name $main.Path -Leftover $false -Reason 'it''s the main working tree'
        $records = @($worktrees | Select-Object -Skip 1 | Where-Object { $_.Prunable -and $null -eq $_.Locked })

        # The folder in the repository's git folder that holds a worktree's record, read from the path its gitdir file
        # names, which a relative path names from that folder, or nothing where none names the worktree.
        $recordFolder = {
            param([string] $Path)
            $resolved = Resolve-LinkPath $Path
            foreach ($folder in @(if ([System.IO.Directory]::Exists((Join-Path $commonDirectory 'worktrees'))) { Get-ChildItem -LiteralPath (Join-Path $commonDirectory 'worktrees') -Directory -Force })) {
                $gitdir = Join-Path $folder.FullName 'gitdir'
                if (-not [System.IO.File]::Exists($gitdir)) { continue }
                $named = "$([System.IO.File]::ReadAllLines($gitdir) | Select-Object -First 1)".Trim()
                if ($named -and [string]::Equals((Resolve-LinkPath (Split-Path -Parent ([System.IO.Path]::GetFullPath($named, $folder.FullName)))), $resolved, $pathComparison)) { return $folder.FullName }
            }
        }

        # Removes a worktree's record, its folder gone, through git, which removes that record alone. Returns why it
        # stays where git refuses, and nothing otherwise.
        $removeRecord = {
            param([string] $Path)
            $removedRecord = Invoke-LeftoverGit -Path $main.Path -Arguments 'worktree', 'remove', $Path
            if ($removedRecord.Code -ne 0) { "git refused to remove its record: $(Get-GitErrorText $removedRecord)" }
        }

        # Why a linked worktree stays, read before anything is removed: nothing where it's a leftover. Its content is read
        # as an item's is, past its own .git file and its .sandbox, whose items have their own rule.
        $judgeWorktree = {
            param([object] $Verdict)
            $worktree = $Verdict.Worktree

            if ($null -ne $worktree.Locked) {
                return "it's locked: $(if ($worktree.Locked) { $worktree.Locked } else { 'no reason is given' })"
            }

            $held = & $heldBy $worktree.Path
            if ($held) { return $held }
            $keptItem = @($items | Where-Object { [string]::Equals($_.Sandbox.Worktree, $worktree.Path, $pathComparison) -and -not $_.Gone } | Select-Object -First 1)
            if ($keptItem) { return "its .sandbox holds $($keptItem[0].Name), which stays" }
            $removing = Join-Path $worktree.Path '.sandbox' $removingFolder
            $heldBack = @(if ([System.IO.Directory]::Exists($removing)) { Get-ChildItem -LiteralPath $removing -Force | Where-Object { $_.Name.EndsWith($heldBackSuffix, [System.StringComparison]::Ordinal) } })
            if ($heldBack) { return "its .sandbox holds $(& $shownName $heldBack[0].FullName), which waits for the maintainer" }
            # The entries at its .sandbox's top, whose items are gone by now, which its check after the move reads again.
            $sandboxFolder = Join-Path $worktree.Path '.sandbox'
            $Verdict.SandboxEntries = @(if ([System.IO.Directory]::Exists($sandboxFolder)) { [System.IO.Directory]::GetFileSystemEntries($sandboxFolder) | ForEach-Object { [System.IO.Path]::GetFileName($_) } })

            try {
                $content = Read-ItemContent -Path $worktree.Path -Exclude '.sandbox'
            }
            catch {
                return "it can't be read whole: $($_.Exception.Message)"
            }

            $Verdict.Sensitive = @($content.Sensitive | ForEach-Object { & $shownName $_ })
            # What it holds is read before its own status, which runs its submodules' filters.
            $heldWork = Get-HeldWork -Content $content -ShownName $shownName -Registered $registeredPaths
            if ($heldWork) { return $heldWork }
            # Its .sandbox's tooling folders, which no item rule reads, are read whole too, for the work they hold,
            # their secrets and their times.
            $toolingNewest = [System.Collections.Generic.List[object]]::new()

            foreach ($toolingFolder in $toolingFolders.Keys) {
                $tooling = Join-Path $worktree.Path '.sandbox' $toolingFolder
                if (-not [System.IO.Directory]::Exists($tooling)) { continue }
                $toolingContent = try { Read-ItemContent -Path $tooling } catch { return "$(& $shownName $tooling) can't be read whole: $($_.Exception.Message)" }
                $Verdict.Sensitive = @($Verdict.Sensitive) + @($toolingContent.Sensitive | ForEach-Object { & $shownName $_ })
                $heldWork = Get-HeldWork -Content $toolingContent -ShownName $shownName -Registered $registeredPaths
                if ($heldWork) { return $heldWork }
                $toolingNewest.Add([pscustomobject]@{ Path = $tooling; Newest = $toolingContent.Newest })
            }

            if ($remoteProblem) { return $remoteProblem }
            $gitDirectory = Invoke-LeftoverGit -Path $worktree.Path -Arguments 'rev-parse', '--absolute-git-dir'
            $unsaved = Invoke-LeftoverGit -Path $worktree.Path -Arguments $statusArguments

            if ($gitDirectory.Code -ne 0 -or $unsaved.Code -ne 0) {
                return "git can't read it: $(@($gitDirectory, $unsaved | Where-Object { $_.Code } | ForEach-Object { Get-GitErrorText $_ })[0])"
            }

            $Verdict.GitDirectory = $gitDirectory.Text

            # A worktree on a branch that has no commit yet has a HEAD that names none.
            if ((Invoke-LeftoverGit -Path $worktree.Path -Arguments 'rev-parse', '--verify', '--quiet', 'HEAD^{commit}').Code -ne 0) {
                return "git can't read its commit, since its HEAD names none"
            }

            $latest = Get-LatestTime @(
                Get-ReferenceMoveTime -Path $worktree.Path -Reference 'HEAD'
                Get-CommitTime -Path $worktree.Path -Commit $worktree.Head
                foreach ($file in 'index', 'HEAD') {
                    $state = Join-Path $gitDirectory.Text $file
                    if ([System.IO.File]::Exists($state)) { [System.IO.File]::GetLastWriteTimeUtc($state) }
                }
            )

            if ($latest -gt $since) { return "something was committed, checked out or staged in it within $windowText, on $(& $formatDate $latest)" }
            if ($content.Newest -gt $since) { return "something in it was written within $windowText, on $(& $formatDate $content.Newest)" }

            foreach ($tooling in $toolingNewest) {
                if ($tooling.Newest -gt $since) { return "something in $(& $shownName $tooling.Path) was written within $windowText, on $(& $formatDate $tooling.Newest)" }
            }
            if ($unsaved.Text) { return "it holds changes or files git doesn't ignore" }
            if (-not (Test-CommitSaved -Path $main.Path -Tip $worktree.Head -On $onRemoteCommits -Dev $dev)) { return "its HEAD reaches commits that aren't on $Remote" }
        }

        $worktreeVerdicts = @(foreach ($worktree in @($worktrees | Select-Object -Skip 1 | Where-Object { $records -notcontains $_ })) {
                $verdict = [pscustomobject]@{ Worktree = $worktree; Name = (& $shownName $worktree.Path); Reason = ''; Sensitive = @(); GitDirectory = ''; SandboxEntries = @() }
                $verdict.Reason = "$(& $judgeWorktree $verdict)"
                $verdict
            })

        # The sensitive leftover worktrees are removed first, as the items are, then the rest, and then the kept ones are
        # listed.
        $ordered = @($worktreeVerdicts | Where-Object { -not $_.Reason -and $_.Sensitive.Count -gt 0 }) +
        @($worktreeVerdicts | Where-Object { -not $_.Reason -and $_.Sensitive.Count -eq 0 }) + @($worktreeVerdicts | Where-Object { $_.Reason })

        foreach ($verdict in $ordered) {
            $worktree = $verdict.Worktree
            $name = $verdict.Name
            $reason = $verdict.Reason
            $fault = $false

            if (-not $reason) {
                $removed = $false

                if ($PSCmdlet.ShouldProcess($name, 'Remove the leftover worktree')) {
                    # A worktree moved aside stays where it was locked, or something was staged, checked out or written in it
                    # after the run started, its .sandbox included past the run's own changes there.
                    $gitDirectory = $verdict.GitDirectory
                    $checkWorktree = {
                        param([string] $Aside)
                        if ([System.IO.File]::Exists((Join-Path $gitDirectory 'locked'))) { return 'it was locked as the run removed it' }
                        foreach ($file in 'index', 'HEAD') {
                            $state = Join-Path $gitDirectory $file
                            if ([System.IO.File]::Exists($state) -and [System.IO.File]::GetLastWriteTimeUtc($state) -gt $changedSince) { return 'something was staged or checked out in it as the run removed it' }
                        }
                        if ((Read-ItemContent -Path $Aside -Exclude '.sandbox' -InsideOnly).Newest -gt $changedSince) { return 'something in it was written as the run removed it' }
                        $sandbox = Join-Path $worktree.Path '.sandbox'
                        $touched = if ($touchedFolders.ContainsKey($sandbox)) { @($touchedFolders[$sandbox]) } else { @() }
                        Find-SandboxChange -Sandbox (Join-Path $Aside '.sandbox') -Since $changedSince -Touched $touched -Entries $verdict.SandboxEntries -ShownSandbox (& $shownName $sandbox)
                    }
                    $refused = & $remove $worktree.Path (Join-Path $main.Path '.sandbox' $removingFolder) $checkWorktree
                    if ($refused) {
                        $reason = "it stays, since $($refused.Reason)"
                        $fault = $refused.Fault
                    }
                    else {
                        $removed = $true
                        # Its record goes with its folder.
                        $refusedRecord = & $removeRecord $worktree.Path
                        if ($refusedRecord) { Write-Warning "The worktree $name was removed, and its record stays, since $refusedRecord" }
                    }
                }

                if (-not $reason) {
                    New-LeftoverResult -Kind 'Worktree' -Name $name -Leftover $true -Removed $removed -Reason "it holds nothing unsaved, and nothing was done in it within $windowText" -Sensitive $verdict.Sensitive
                    continue
                }
            }

            $remaining.Add($worktree)

            if ($worktree.Branch -match $permanentBranchPattern) {
                New-LeftoverResult -Kind 'Worktree' -Name $name -Leftover $false -Fault $true -Reason "$reason; it has the permanent branch $($worktree.Branch) checked out, which keeps the main checkout from switching to it, so the session that works there runs git switch --detach in it" -Sensitive $verdict.Sensitive
            }
            else {
                New-LeftoverResult -Kind 'Worktree' -Name $name -Leftover $false -Reason $reason -Sensitive $verdict.Sensitive -Fault $fault
            }
        }

        # The worktrees in each .sandbox, by the record folder their .git file names, read once a record's folder is gone:
        # a worktree moved there by hand still uses its record. The folders the item rule lists are searched, each through
        # its link where it's one. A relative path in a .git file misses once its worktree moves to another depth, and git
        # worktree repair then finds the record by the name the path ends in. Where a .sandbox can't be searched whole, the
        # records stay.
        $movedWorktrees = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::FromComparison($pathComparison))
        $unreadSandbox = ''

        if ($records) {
            try {
                $searchFolders = @(foreach ($sandbox in $sandboxes) {
                        $sandbox.Path
                        foreach ($entryFolder in $entryFolders) {
                            $inner = Join-Path $sandbox.Path $entryFolder
                            if ([System.IO.Directory]::Exists($inner)) { $inner }
                        }
                    })

                foreach ($found in Find-WorktreeGitFile -Path $searchFolders) {
                    $movedWorktrees[$found.GitDirectory] = $found.Path
                    $byName = Join-Path $commonDirectory 'worktrees' (Split-Path -Leaf $found.GitDirectory)
                    if (-not [System.IO.Directory]::Exists($found.GitDirectory) -and [System.IO.Directory]::Exists($byName)) { $movedWorktrees[(Resolve-LinkPath $byName)] = $found.Path }
                }
            }
            catch {
                $cause = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
                $unreadSandbox = "a .sandbox can't be searched whole for a worktree moved into it, which could still use the record: $cause"
            }
        }

        # A record whose folder is gone is judged as its worktree would be, by its HEAD and by what its record folder says
        # was committed, checked out or staged in it, since the folder may have been moved rather than removed.
        foreach ($record in $records) {
            $name = & $shownName $record.Path
            $folder = & $recordFolder $record.Path
            $movedTo = if ($folder -and $movedWorktrees.ContainsKey((Resolve-LinkPath $folder))) { $movedWorktrees[(Resolve-LinkPath $folder)] } else { '' }
            $reason = if ($remoteProblem) {
                $remoteProblem
            }
            elseif (-not $folder) {
                "its record can't be found in $(Join-Path $commonDirectory 'worktrees')"
            }
            elseif ($movedTo) {
                "its worktree was moved to $(& $shownName $movedTo), which still uses this record, so the session that moved it runs git worktree repair $movedTo"
            }
            elseif ($unreadSandbox) {
                $unreadSandbox
            }
            elseif (-not $record.Head -or $record.Head -match '^0+$') {
                "git can't read its commit, since its HEAD names none"
            }
            else {
                $latest = Get-LatestTime @(foreach ($file in 'HEAD', 'index', (Join-Path 'logs' 'HEAD')) {
                        $state = Join-Path $folder $file
                        if ([System.IO.File]::Exists($state)) { [System.IO.File]::GetLastWriteTimeUtc($state) }
                    })

                if ($latest -gt $since) {
                    "something was committed, checked out or staged in it within $windowText, on $(& $formatDate $latest)"
                }
                else {
                    $saved = try { Test-CommitSaved -Path $main.Path -Tip $record.Head -On $onRemoteCommits -Dev $dev } catch { $_.Exception.Message }
                    if ($saved -is [string]) { "git can't read its commits: $saved" }
                    elseif (-not $saved) { "its HEAD reaches commits that aren't on $Remote" }
                }
            }

            $removed = $false

            if (-not $reason -and $PSCmdlet.ShouldProcess($name, 'Remove the record of the worktree whose folder is gone')) {
                $refused = & $removeRecord $record.Path
                if ($refused) { $reason = "it stays, since $refused" } else { $removed = $true }
            }

            $leftover = -not $reason
            New-LeftoverResult -Kind 'WorktreeRecord' -Name $name -Leftover $leftover -Removed $removed -Fault ([bool] $movedTo) -Reason $(if ($leftover) { "its folder is gone, every commit its HEAD reaches is on $Remote, and nothing was done in it within $windowText" } else { $reason })
        }

        # The local branches.
        $checkedOut = @($remaining | Where-Object { $_.Branch } | ForEach-Object { $_.Branch })

        # Why a working tree holds a local branch, as git branch -D reads it: one has it checked out, read afresh with
        # -Fresh, is rebasing it, has a rebase that updates it, or is bisecting from it. Nothing where none does.
        $holdBranch = {
            param([string] $Branch, [switch] $Fresh)
            $reference = "refs/heads/$Branch"

            if ($Fresh) {
                $listed = Invoke-LeftoverGit -Path $main.Path -Arguments 'worktree', 'list', '--porcelain'
                if ($listed.Code -ne 0) { return "git couldn't list the working trees: $(Get-GitErrorText $listed)" }
                if (@($listed.Text -split "`n") -ccontains "branch $reference") { return 'a working tree has it checked out' }
            }

            $linkedFolders = Join-Path $commonDirectory 'worktrees'
            $gitFolders = @($commonDirectory) + @(if ([System.IO.Directory]::Exists($linkedFolders)) { [System.IO.Directory]::GetDirectories($linkedFolders) })

            foreach ($gitFolder in $gitFolders) {
                foreach ($rebase in 'rebase-merge', 'rebase-apply') {
                    $headName = Join-Path $gitFolder $rebase 'head-name'
                    if ([System.IO.File]::Exists($headName) -and "$([System.IO.File]::ReadAllLines($headName) | Select-Object -First 1)".Trim() -ceq $reference) { return 'a working tree is rebasing it' }
                }

                # A rebase with --update-refs lists each branch it updates by its reference, each followed by two commits.
                $updateRefs = Join-Path $gitFolder 'rebase-merge' 'update-refs'
                if ([System.IO.File]::Exists($updateRefs) -and @([System.IO.File]::ReadAllLines($updateRefs) | ForEach-Object { $_.Trim() }) -ccontains $reference) { return 'a working tree''s rebase updates it' }

                # A bisect is in progress where its log is, and it started from the branch its start file names.
                $bisectStart = Join-Path $gitFolder 'BISECT_START'
                if ([System.IO.File]::Exists((Join-Path $gitFolder 'BISECT_LOG')) -and [System.IO.File]::Exists($bisectStart) -and "$([System.IO.File]::ReadAllLines($bisectStart) | Select-Object -First 1)".Trim() -ceq $Branch) { return 'a working tree is bisecting from it' }
            }
        }
        $heads = (Invoke-LeftoverGit -Path $main.Path -Arguments 'for-each-ref', '--format=%(refname)%09%(objectname)', 'refs/heads/').Text

        foreach ($line in @($heads -split "`n" | Where-Object { $_ })) {
            $reference, $tip = $line -split "`t"
            $branch = $reference.Substring('refs/heads/'.Length)
            $reason = if ($branch -match $permanentBranchPattern) {
                "it's a permanent branch"
            }
            elseif ($checkedOut -ccontains $branch) {
                'a working tree has it checked out'
            }
            elseif ($held = & $holdBranch $branch) {
                $held
            }
            elseif ($remoteProblem) {
                $remoteProblem
            }
            elseif (-not $dev) {
                $noDev
            }
            elseif (-not (Test-CommitSaved -Path $main.Path -Tip $tip -On $dev -Dev $dev)) {
                "it holds commits that aren't on $Remote's dev"
            }
            else {
                $moved = Get-LatestTime @((Get-ReferenceMoveTime -Path $main.Path -Reference $reference), (Get-CommitTime -Path $main.Path -Commit $tip))
                if ($moved -gt $since) { "it moved within $windowText, on $(& $formatDate $moved)" }
            }

            $removed = $false

            # It's removed only at the tip it was judged at, in one step, so a commit that lands after its verdict keeps it.
            # A branch that's a symbolic reference is removed itself, never the branch it names. Its configuration goes
            # with it, as git branch -D removes it.
            if (-not $reason -and $PSCmdlet.ShouldProcess($branch, 'Remove the leftover branch')) {
                & $removalSteps.BeforeBranchDelete $branch
                $held = & $holdBranch $branch -Fresh

                if ($held) {
                    $reason = "it stays, since $held"
                }
                else {
                    $deleted = Invoke-LeftoverGit -Path $main.Path -Arguments 'update-ref', '--no-deref', '-d', $reference, $tip

                    if ($deleted.Code -ne 0) {
                        $reason = "it stays, since it isn't at the commit it was judged at, $tip, or git refused to remove it: $(Get-GitErrorText $deleted)"
                    }
                    else {
                        $removed = $true
                        $names = Invoke-LeftoverGit -Path $main.Path -Arguments 'config', '--local', '--name-only', '--list'

                        if ($names.Code -ne 0) {
                            Write-Warning "The branch $branch was removed, and its configuration couldn't be read: $(Get-GitErrorText $names)"
                        }
                        elseif (@($names.Text -split "`n" | Where-Object { $_.StartsWith("branch.$branch.", [System.StringComparison]::Ordinal) })) {
                            $section = Invoke-LeftoverGit -Path $main.Path -Arguments 'config', '--local', '--remove-section', "branch.$branch"
                            if ($section.Code -ne 0) { Write-Warning "The branch $branch was removed, and its configuration stays: $(Get-GitErrorText $section)" }
                        }
                    }
                }
            }

            $leftover = -not $reason
            New-LeftoverResult -Kind 'Branch' -Name $branch -Leftover $leftover -Removed $removed -Reason $(if ($leftover) { "every commit on it is on $Remote's dev, and it hasn't moved within $windowText" } else { $reason })
        }

        if ($remoteProblem) {
            return
        }

        # The remote's branches. Their open pull requests are read only where one could be a leftover.
        $candidates = [System.Collections.Generic.List[object]]::new()

        foreach ($tracked in $onRemote) {
            $branch = & $remoteBranchOf $tracked.Name
            if (-not $branch) { continue }
            $reference = $tracked.Name
            $tip = $tracked.Object
            $reason = if ($branch -match $permanentBranchPattern) {
                "it's a permanent branch"
            }
            elseif (-not $dev) {
                $noDev
            }
            elseif (-not (Test-CommitSaved -Path $main.Path -Tip $tip -On $dev -Dev $dev)) {
                "it holds commits that aren't on dev"
            }
            else {
                $moved = Get-LatestTime @((Get-ReferenceMoveTime -Path $main.Path -Reference $reference), (Get-CommitTime -Path $main.Path -Commit $tip))
                if ($moved -gt $since) { "it moved within $windowText, on $(& $formatDate $moved)" }
            }

            if ($reason) { New-LeftoverResult -Kind 'RemoteBranch' -Name "$Remote/$branch" -Leftover $false -Reason $reason }
            else { $candidates.Add([pscustomobject]@{ Branch = $branch; Tip = $tip }) }
        }

        if ($candidates.Count -eq 0) {
            return
        }

        $pullProblem = ''

        if (-not $Repository) {
            $url = (Invoke-LeftoverGit -Path $main.Path -Arguments 'remote', 'get-url', $Remote).Text
            if ($url -match 'github\.com[:/](?<repository>[^/]+/[^/]+?)(\.git)?$') { $Repository = $Matches['repository'] }
            else { $pullProblem = "$Remote's address, $url, isn't a GitHub repository's, so its open pull requests can't be read" }
        }

        # An open pull request protects its base, and its head where the head is in the base's repository, which the
        # repository's id says however it was renamed.
        $openHeads = [System.Collections.Generic.List[string]]::new()
        $openBases = [System.Collections.Generic.List[string]]::new()

        if (-not $pullProblem) {
            try {
                for ($page = 1; ; $page++) {
                    $pulls = @(Invoke-GitHubApi -Path "repos/$Repository/pulls?state=open&per_page=100&page=$page")

                    foreach ($pull in $pulls) {
                        $openBases.Add("$($pull.base.ref)")
                        $headRepository = if ($pull.head.PSObject.Properties['repo'] -and $pull.head.repo) { $pull.head.repo.id } else { $null }
                        if ($null -ne $headRepository -and $headRepository -eq $pull.base.repo.id) { $openHeads.Add("$($pull.head.ref)") }
                    }

                    if ($pulls.Count -lt 100) { break }
                }
            }
            catch {
                $pullProblem = "its open pull requests couldn't be read: $($_.Exception.Message)"
            }
        }

        if ($pullProblem) {
            Write-Warning "The remote branches stay: $pullProblem."
        }

        foreach ($candidate in $candidates) {
            $name = "$Remote/$($candidate.Branch)"
            $reason = if ($pullProblem) { $pullProblem }
            elseif ($openHeads -ccontains $candidate.Branch) { 'an open pull request has it as its head' }
            elseif ($openBases -ccontains $candidate.Branch) { 'an open pull request has it as its base' }
            else { '' }
            $removed = $false

            if (-not $reason -and $PSCmdlet.ShouldProcess($name, 'Remove the leftover remote branch')) {
                $deleted = Invoke-LeftoverGit -Path $main.Path -Arguments 'push', '--quiet', "--force-with-lease=refs/heads/$($candidate.Branch):$($candidate.Tip)", $Remote, ":refs/heads/$($candidate.Branch)"
                if ($deleted.Code -eq 0) { $removed = $true } else { $reason = "it stays, since git refused to remove it: $(Get-GitErrorText $deleted)" }
            }

            $leftover = -not $reason
            New-LeftoverResult -Kind 'RemoteBranch' -Name $name -Leftover $leftover -Removed $removed -Reason $(if ($leftover) { "every commit on it is on dev, it hasn't moved within $windowText, and no open pull request has it as its head or its base" } else { $reason })
        }
    }
    finally {
        if ($lock) { $lock.Dispose() }
    }
}

Export-ModuleMember -Function Remove-Leftover
