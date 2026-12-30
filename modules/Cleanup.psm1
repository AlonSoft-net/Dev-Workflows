# What a project's sessions left behind and no longer need: the leftovers in .sandbox, the branches and the worktrees,
# found under the guards and removed.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Machine.psm1')
Import-Module (Join-Path $PSScriptRoot 'WorkRegistry.psm1')

# How long nothing has written to a thing before it can be a leftover.
$leftoverWindow = [timespan]::FromDays(7)

# How long a merged branch stays once its tip is on the remote's dev and it last moved: a local branch, and a remote one.
$localBranchRetention = [timespan]::FromHours(24)
$remoteBranchRetention = [timespan]::FromDays(21)

# What a .sandbox holds, as the work registry names it: the tooling's folders, each kept whole, the entry folders,
# whose entries are each an item of their own, the registry's folder, the keep file and the folder a removal moves a
# thing into. An entry, in an entry folder or at the top, that's a worktree of this repository is decided by the
# worktree rule.
$layout = Get-SandboxLayout
$toolingFolders = $layout.ToolingFolders
$entryFolders = $layout.EntryFolders
$registryFolder = $layout.Registry
$keepFile = $layout.Keep
$removingFolder = $layout.Removing

# The tooling folder of the main working tree's .sandbox whose entries holding a consumer file are each an item of their
# own: a pre-test's package folder, which Update-ProductRelease and Install-CandidateTool make, and whose consumer file's
# first line names the consumer that reads it.
$preTestFolder = 'packages'
$consumerFile = '.consumer'

# The file in the main working tree's removing folder a run holds open, so one run at a time works on a project, and in
# the Dev-Workflows home's, so one run at a time works on the home.
$runLockFile = '.lock'

# The machine's Dev-Workflows home holds each release's checkout in a folder named for the release's tag. Its pins
# folder holds the install command's pin records, one for each folder it installed instructions in, naming the release
# installed there. The confirmation file in the pins folder records the maintainer's word on the home's first listing,
# and no checkout goes before it's there.
$releaseTagPattern = [regex]::new('^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-[0-9A-Za-z.-]+)?$')
$pinFolder = 'pins'
$confirmationFile = '.confirmed'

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

# What git status reads of a working tree: each change and each file git doesn't ignore, whatever the repository's own
# configuration hides.
$statusArguments = 'status', '--porcelain', '--untracked-files=all', '--ignore-submodules=none'

# What a removal does between a thing's verdict and its move aside, between the move and the check that follows it,
# after an item's holds are read again once it's moved aside, and between a local branch's verdict and its removal:
# nothing. A test replaces them in the module's scope, to change the thing in those moments.
$removalSteps = @{
    BeforeMove         = { param([string] $Path) }
    AfterMove          = { param([string] $Path, [string] $Aside) }
    AfterHoldRead      = { param([string] $Path, [string] $Aside) }
    BeforeBranchDelete = { param([string] $Branch) }
}

# The names of the files that hold a secret by their kind alone: private keys and key stores, a package registry's
# credentials, and an environment's variables. A template of an environment's variables holds none.
$secretFilePattern = [regex]::new('^(.*\.(key|pfx|p12|p8|jks|keystore|ppk|snk)|id_(rsa|dsa|ecdsa|ed25519)|\.npmrc|\.yarnrc\.yml|\.pypirc|\.netrc|_netrc|\.git-credentials|(?!.*\.(example|sample|template|dist|defaults)$)(\.env|.*\.env|\.env\..+))$', 'IgnoreCase, CultureInvariant')

# The names of the files that hold a secret only where their content says so: a certificate's, which holds one where it
# holds a private key too, and NuGet's configuration, which holds one where it gives packageSourceCredentials.
$certificateFilePattern = [regex]::new('^.*\.(pem|crt|cer|der)$', 'IgnoreCase, CultureInvariant')
$nugetConfigurationName = 'nuget.config'

# A small file whose name says it holds a secret, in a type that holds data rather than code or prose, holds one. Its
# name's words are read apart, so a password.txt or a github-token holds one, and a token-parser.ps1 or a keyboard.md
# doesn't. A public key's name, a public-key or a key.public at the name's end as in browser-tools-key.public.json,
# holds none, where its key is no api-key's, private-key's, access-key's or secret-key's.
$secretKeyKinds = 'api|private|access|secret'
$secretNameWords = [regex]::new("(^|[^a-z0-9])(passwords?|passwd|secrets?|tokens?|credentials?|creds|($secretKeyKinds)[-_]?keys?|keys?)([^a-z0-9]|$)", 'IgnoreCase, CultureInvariant')
$publicKeyWords = [regex]::new("(^|[^a-z0-9])(?<!($secretKeyKinds)[-_]?)(public[-_.]?keys?(?=[^a-z0-9]|$)|keys?[-_.]public$)", 'IgnoreCase, CultureInvariant')
$secretDataExtensions = [System.Collections.Generic.HashSet[string]]::new([string[]] @('', '.txt', '.json', '.xml', '.yml', '.yaml', '.ini', '.conf', '.cfg', '.config', '.properties', '.toml', '.dat', '.bin', '.secret', '.secrets', '.token', '.cred', '.creds', '.pass'), [System.StringComparer]::OrdinalIgnoreCase)
$secretFileSize = 64KB

# The files whose folder holds a browser's profile: Chromium's user data and profile, and Firefox's profile.
$browserProfileFiles = [System.Collections.Generic.HashSet[string]]::new([string[]] @('Local State', 'Cookies', 'cookies.sqlite'), [System.StringComparer]::OrdinalIgnoreCase)

# Whether a file holds a secret by its kind, its content or its name: a private key or a key store, a package registry's
# credentials, an environment's variables but not their template, a certificate that holds a private key, a NuGet
# configuration that gives credentials, and a small data file whose name says it holds a secret. A certificate or a
# configuration that can't be read counts as one.
function Test-SecretFile {
    param([Parameter(Mandatory)] [System.IO.FileSystemInfo] $File)

    $name = $File.Name
    if ($secretFilePattern.IsMatch($name)) { return $true }

    $readText = {
        if ($File.Length -gt 1MB) { return $null }
        try { [System.IO.File]::ReadAllText($File.FullName) } catch { $null }
    }

    if ($certificateFilePattern.IsMatch($name)) {
        $text = & $readText
        if ($null -eq $text) { return $true }
        if ($text -match 'PRIVATE KEY') { return $true }
        if ($text -match '-----BEGIN ') { return $false }
        # A binary certificate is public where it loads as one without a key.
        try {
            $certificate = [System.Security.Cryptography.X509Certificates.X509CertificateLoader]::LoadCertificate([System.IO.File]::ReadAllBytes($File.FullName))
            $hasKey = $certificate.HasPrivateKey
            $certificate.Dispose()
            return $hasKey
        }
        catch {
            return $true
        }
    }

    if ([string]::Equals($name, $nugetConfigurationName, [System.StringComparison]::OrdinalIgnoreCase)) {
        $text = & $readText
        return $null -eq $text -or $text -match '(?i)<packageSourceCredentials'
    }

    $stem = $publicKeyWords.Replace([System.IO.Path]::GetFileNameWithoutExtension($name), '$1')
    $File -is [System.IO.FileInfo] -and $File.Length -le $secretFileSize -and $secretDataExtensions.Contains($File.Extension) -and $secretNameWords.IsMatch($stem)
}

# The permanent branches, which nothing removes and no linked worktree checks out.
$permanentBranchPattern = '^(dev|candidate|main|release/\d+\.\d+)$'

# Paths are compared exactly, each in the spelling the file system gives, as Resolve-PathSpelling and Resolve-LinkPath
# read it, so two spellings of one item compare equal on a volume of either case rule, and two items whose names differ
# in case alone stay two where the volume tells them apart.
$pathComparison = [System.StringComparison]::Ordinal

# A path in full, without a trailing separator, as it's given. A path read from the file system's own listing is in its
# spelling already.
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

# What the reflog of the remote's dev, its tracking reference given, says of the tips on it a retention ago: the newest
# entry at least that old, as Base, the tips of the branches and the tracking references that entry and
# every entry after it hold, as Merged, so a tip a rewind took off dev counts from its return, and the reflog's oldest
# time. Base is empty where no entry is that old. Problem says why the reflog can't be read, where it holds no entry or
# its newest entry isn't where the reference stands.
function Read-BranchRetention {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [object] $Dev, [Parameter(Mandatory)] [datetime] $Since, [Parameter(Mandatory)] [string] $Remote)

    $result = [pscustomobject]@{ Problem = ''; Base = ''; Oldest = [datetime]::MinValue; Merged = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal) }
    $read = Invoke-LeftoverGit -Path $Path -Arguments 'log', '--walk-reflogs', '--format=%H %gd', '--date=unix', $Dev.Name, '--'

    if ($read.Code -ne 0) {
        $result.Problem = "the reflog of $Remote's dev couldn't be read, so when a tip came onto it can't be: $(Get-GitErrorText $read)"
        return $result
    }

    $entries = @(foreach ($line in @($read.Text -split "`n" | Where-Object { $_ })) {
            if ($line -match '^(?<commit>[0-9a-f]+) .*@\{(?<time>\d+)\}$') { [pscustomobject]@{ Commit = $Matches['commit']; Time = [DateTimeOffset]::FromUnixTimeSeconds([long] $Matches['time']).UtcDateTime } }
        })

    if ($entries.Count -eq 0 -or $entries[0].Commit -cne $Dev.Object) {
        $result.Problem = "the reflog of $Remote's dev doesn't reach where it stands, so when a tip came onto it can't be read"
        return $result
    }

    $result.Oldest = $entries[-1].Time
    $baseIndex = -1
    for ($index = 0; $index -lt $entries.Count; $index++) { if ($entries[$index].Time -le $Since) { $baseIndex = $index; break } }
    if ($baseIndex -lt 0) { return $result }

    $result.Base = $entries[$baseIndex].Commit

    # The commits every entry from Base on holds are those their common ancestors hold. Base alone holds them where dev
    # only moved forward. The entries are taken a few hundred at a time, within a command line's length, each pass
    # keeping the common ancestors of what the passes before it kept and of its own entries.
    $later = @($entries[0..$baseIndex] | ForEach-Object { $_.Commit } | Select-Object -Unique)
    $common = @($later[0])

    for ($start = 1; $start -lt $later.Count -and $common.Count -gt 0; $start += 400) {
        $chunk = @($later[$start..([math]::Min($start + 399, $later.Count - 1))])
        $kept = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

        foreach ($commit in $common) {
            $ancestors = Invoke-LeftoverGit -Path $Path -Arguments (@('merge-base', '--octopus', '--all', $commit) + $chunk)

            if ($ancestors.Code -gt 1) {
                $result.Problem = "the commits $Remote's dev held throughout a retention couldn't be read: $(Get-GitErrorText $ancestors)"
                return $result
            }

            foreach ($ancestor in @($ancestors.Text -split "`n" | Where-Object { $_ })) { $null = $kept.Add($ancestor.Trim()) }
        }

        $common = @($kept)
    }

    if ($common.Count -eq 0) { return $result }
    $merged = Invoke-LeftoverGit -Path $Path -Arguments (@('for-each-ref') + @($common | ForEach-Object { "--merged=$_" }) + @('--format=%(objectname)', 'refs/heads/', 'refs/remotes/'))

    if ($merged.Code -ne 0) {
        $result.Problem = "the branches $Remote's dev held a retention ago couldn't be read: $(Get-GitErrorText $merged)"
        return $result
    }

    foreach ($object in @($merged.Text -split "`n" | Where-Object { $_ })) { $null = $result.Merged.Add($object) }
    $result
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
    # Whether a file may hold a secret, read by its name alone, before Test-SecretFile reads what it needs.
    $mayHoldSecret = { param([string] $Name) $secretFilePattern.IsMatch($Name) -or $certificateFilePattern.IsMatch($Name) -or $secretNameWords.IsMatch($Name) -or [string]::Equals($Name, $nugetConfigurationName, [System.StringComparison]::OrdinalIgnoreCase) }

    if (-not $isFolder) {
        # A link is read by its name alone, never through it.
        $isLink = ($top.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0
        if ((& $mayHoldSecret $top.Name) -and $(if ($isLink -or $top -isnot [System.IO.FileInfo]) { $secretFilePattern.IsMatch($top.Name) } else { Test-SecretFile -File $top })) { $sensitive.Add($top.FullName) }
    }
    else {
        # Each folder is read with whether it's inside a .git folder, where nothing is a secret by its name.
        $pending = [System.Collections.Generic.Stack[object]]::new()
        $pending.Push(@($top, $false))

        while ($pending.Count -gt 0) {
            $folder, $inGit = $pending.Pop()
            $listed = $folder.GetFileSystemInfos('*', $options)

            # Nothing in a bare repository is a secret by its name, as in a .git folder. A bare repository holds a HEAD
            # file, so only a folder that holds one is read for it.
            if (-not $inGit -and @($listed | Where-Object { $_.Name -ceq 'HEAD' }).Count -gt 0 -and (Test-BareRepository -Path $folder.FullName)) {
                $bare.Add($folder.FullName)
                $inGit = $true
            }

            foreach ($entry in $listed) {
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
                    if ($browserProfileFiles.Contains($entry.Name)) {
                        $profiles.Add($folder.FullName)
                    }
                    elseif ((& $mayHoldSecret $entry.Name) -and $(if ($isLink) { $secretFilePattern.IsMatch($entry.Name) } else { Test-SecretFile -File $entry })) {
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
# the times of the folders it moved items out of, named by their paths in the .sandbox, the .sandbox's own as '', its
# .removing folder, and the registry's files it wrote, named by their paths in the .sandbox in -Written, with the
# registry's folders. A hold in the registry is a change, whenever it was written. An entry at the top whose identity
# isn't the one the verdict read, given in -Identities, was replaced, and one whose identity the verdict couldn't
# confirm can't be told from a replacement, so the worktree stays. Nothing where it shows no change.
function Find-SandboxChange {
    param(
        [Parameter(Mandatory)] [string] $Sandbox,
        [Parameter(Mandatory)] [datetime] $Since,
        [AllowEmptyCollection()] [string[]] $Touched = @(),
        [AllowEmptyCollection()] [string[]] $Entries = @(),
        [System.Collections.IDictionary] $Identities = @{},
        [AllowEmptyCollection()] [string[]] $Written = @(),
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

        # A folder moved in keeps its times, so it's known by its name, whatever it's named, and one moved in under the
        # name of one that was there by its identity.
        if ($Entries -cnotcontains $entry.Name) {
            return "its .sandbox holds $shown, which the run didn't remove"
        }

        if ($Identities.ContainsKey($entry.Name)) {
            $before = $Identities[$entry.Name]
            if ($before.Problem -or -not $before.Confirmed) { return "the identity of $shown can't be confirmed on its file system, so the run can't tell whether it was replaced as the run removed it" }
            $after = @(Get-ItemIdentity -Path $entry.FullName)[0]
            if ($after.Problem -or $after.Value -cne $before.Value) { return "$shown was replaced as the run removed it" }
        }

        if ((& $isFolder $entry) -and $entry.Name -ceq $registryFolder) {
            # The registry's folders change as the run writes and deletes its files, so its files are read instead.
            $readOptions = [System.IO.EnumerationOptions]::new()
            $readOptions.AttributesToSkip = [System.IO.FileAttributes]0
            $readOptions.RecurseSubdirectories = $true

            foreach ($file in $entry.EnumerateFiles('*', $readOptions)) {
                $relative = "$registryFolder/$([System.IO.Path]::GetRelativePath($entry.FullName, $file.FullName).Replace('\', '/'))"
                if ($relative.StartsWith("$registryFolder/holds/", [System.StringComparison]::Ordinal)) { return "$ShownSandbox/$relative, a hold, was written as the run removed it" }
                if ($Written -cnotcontains $relative -and (& $changedAt $file $false)) { return "$ShownSandbox/$relative was written as the run removed it" }
            }

            continue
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
#
# A disposable reference clone New-WorkItem made gives the commits its references held once it was made, as its record
# lists them. Its commits are its own work only where its references or their reflogs reach one beyond those, so it
# holds none where they reach none, whatever its reflogs record.
function Get-UnsavedWork {
    param([Parameter(Mandatory)] [string] $Repository, [switch] $Bare, [string[]] $CloneTips = @())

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

    $held = if ($CloneTips.Count) {
        Invoke-LeftoverGit -Path $Repository -Arguments ($at + @('rev-list', '--max-count=1', '--stdin', '--all', '--reflog')) -StandardInput @($CloneTips | ForEach-Object { "^$_" })
    }
    else {
        Invoke-LeftoverGit -Path $Repository -Arguments ($at + @('rev-list', '--max-count=1', '--all', '--reflog'))
    }

    if ($held.Code -ne 0) {
        return "git can't read its commits: $(Get-GitErrorText $held)"
    }

    if (@($held.Text -split "`n" | Where-Object { $_ -match '^[0-9a-f]{40,64}$' })) {
        if ($CloneTips.Count) { return "it holds commits beyond those its record lists from its clone, which the cleanup can't show are on a remote" }
        return "it holds commits, which the cleanup can't show are on a remote, since it reads none but the project's"
    }

    if ($held.Text) {
        return "git warns as it reads its commits: $(Get-GitErrorText $held)"
    }
}

# Why the repositories and linked worktrees a thing holds keep it, read from its content: a linked worktree other than
# those given, which the worktree rule decides; a filter command a repository configures, which git status would run;
# or work a repository may hold saved nowhere else. Nothing where none of these holds. Names are shown through the
# scriptblock given. The Reference given, a disposable reference clone's path with the tips its record lists, is read
# by those tips.
function Get-HeldWork {
    param([Parameter(Mandatory)] [object] $Content, [Parameter(Mandatory)] [scriptblock] $ShownName, [string[]] $Registered = @(), [object] $Reference = $null)

    foreach ($worktree in $Content.Worktrees) {
        if ($Registered -ccontains (Resolve-LinkPath $worktree.Path)) { continue }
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
        $tips = @(if ($Reference -and [string]::Equals($repository.Path, $Reference.Path, $pathComparison)) { $Reference.Tips })
        $why = Get-UnsavedWork -Repository $repository.Path -Bare:$repository.Bare -CloneTips $tips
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

# The format of the run's start in the name of a thing moved aside, in UTC.
$asideTimeFormat = 'yyyyMMdd\THHmmssfffffff\Z'

# Moves a thing aside, into a .sandbox's removing folder, in one rename, under a name that gives the run's start, and
# returns where it went. Throws where the system refuses the rename, as Windows does while a process holds a file in it
# or works in it.
function Move-Aside {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Removing, [Parameter(Mandatory)] [datetime] $Since)

    $null = New-Item -ItemType Directory -Force -Path $Removing -WhatIf:$false
    $target = Join-Path $Removing "$($Since.ToUniversalTime().ToString($asideTimeFormat, [cultureinfo]::InvariantCulture))-$([guid]::NewGuid().ToString('N'))"

    if ([System.IO.Directory]::Exists($Path)) {
        [System.IO.Directory]::Move($Path, $target)
    }
    else {
        [System.IO.File]::Move($Path, $target)
    }

    $target
}

# Why a remnant of a removal that stopped partway can't be finished, or nothing where it can: its name gives no run's
# start, or something in it was written or made after that start. On Windows, a file counts by when it was made and
# last written, and a folder by when it was made, since the removal's own deletions change its write time. On Linux,
# which records no time a thing was made, and on macOS, which sets a file's back with a back-dated write, a file counts
# by when its status last changed, which a copy keeping its source's times can't set back, and a folder doesn't count,
# since the removal's deletions change every time it has. A remnant that's one file counts there by its last write,
# since its move changed its status. A link counts by its own times, and isn't followed.
function Get-RemnantWrite {
    param([Parameter(Mandatory)] [System.IO.FileSystemInfo] $Remnant)

    $since = [datetime]::MinValue
    $stamp = if ($Remnant.Name -match '^(\d{8}T\d{13}Z)-[0-9a-f]{32}$') { $Matches[1] }

    if (-not $stamp -or -not [datetime]::TryParseExact($stamp, $asideTimeFormat, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref] $since)) {
        return 'its name gives no start of the run that moved it aside, so the run can''t tell whether something wrote into it since'
    }

    $written = { param([string] $Full) "something in it was written since the run that moved it aside started, at $($since.ToString('u', [cultureinfo]::InvariantCulture)): $([System.IO.Path]::GetRelativePath($Remnant.FullName, $Full).Replace('\', '/'))" }
    $isFolder = { param([System.IO.FileSystemInfo] $Entry) $Entry -is [System.IO.DirectoryInfo] -and ($Entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0 }
    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]0
    $options.IgnoreInaccessible = $false
    $options.RecurseSubdirectories = $true
    $entries = if (& $isFolder $Remnant) { @($Remnant.EnumerateFileSystemInfos('*', $options)) } else { @($Remnant) }

    if ($IsWindows) {
        foreach ($entry in $entries) {
            if ($entry.CreationTimeUtc -gt $since -or (-not (& $isFolder $entry) -and $entry.LastWriteTimeUtc -gt $since)) { return & $written $entry.FullName }
        }

        return
    }

    if (-not (& $isFolder $Remnant)) {
        if ($Remnant.LastWriteTimeUtc -gt $since) { return & $written $Remnant.FullName }
        return
    }

    foreach ($identity in @(Get-ItemIdentity -Path @($entries | Where-Object { -not (& $isFolder $_) } | ForEach-Object { $_.FullName }))) {
        if ($identity.Problem) { return "$([System.IO.Path]::GetRelativePath($Remnant.FullName, $identity.Path).Replace('\', '/')) in it can't be read for when its status last changed: $($identity.Problem)" }
        if ($identity.StatusChanged -gt $since) { return & $written $identity.Path }
    }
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

# The first line of a keep file, which says what needs what it keeps, or nothing where it says nothing.
function Read-KeepLine {
    param([Parameter(Mandatory)] [string] $Path)

    "$([System.IO.File]::ReadLines($Path) | Select-Object -First 1)".Trim()
}

# The items of a .sandbox and the tooling's folders in it, as the item rule reads them: each entry at its top, and each
# entry of an entry folder that no keep file keeps whole, past the registry and the removing folder. In the main working
# tree's packages folder, each folder holding a consumer file is a pre-test's item, and every other entry is the
# tooling's. A file beside a link, named for the link with .keep after it, belongs to the link and keeps it. Each item
# gives its Entry, its full Path, its Relative path in the .sandbox, and its Keep: the keep file that keeps it, at its
# top, beside it or at its entry folder's top, with that file's first line.
function Get-SandboxEntry {
    param([Parameter(Mandatory)] [string] $Sandbox, [switch] $IsMain)

    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]0
    $options.IgnoreInaccessible = $false
    $items = [System.Collections.Generic.List[object]]::new()
    $tooling = [System.Collections.Generic.List[object]]::new()
    $isLink = { param([System.IO.FileSystemInfo] $Entry) ($Entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0 }
    # The files in a folder that keep the links beside them.
    $linkKeeps = {
        param([System.IO.FileSystemInfo[]] $Listed)
        $links = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        foreach ($each in $Listed) { if (& $isLink $each) { $null = $links.Add($each.Name) } }
        $keeps = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        foreach ($each in $Listed) {
            if ($each -is [System.IO.FileInfo] -and $each.Name.EndsWith($keepFile, [System.StringComparison]::Ordinal) -and $links.Contains($each.Name.Substring(0, $each.Name.Length - $keepFile.Length))) { $null = $keeps.Add($each.Name) }
        }
        , $keeps
    }
    $newItem = {
        param([System.IO.FileSystemInfo] $Entry, [string] $Relative, [object] $FolderKeep, [object] $PreTest)
        $keep = $null

        if (& $isLink $Entry) {
            $beside = "$($Entry.FullName)$keepFile"
            if ([System.IO.File]::Exists($beside)) { $keep = [pscustomobject]@{ File = $beside; Line = Read-KeepLine $beside; How = 'Beside' } }
        }

        if (-not $keep -and $Entry -is [System.IO.DirectoryInfo]) {
            $atTop = [System.IO.Path]::Join($Entry.FullName, $keepFile)
            if ([System.IO.File]::Exists($atTop)) { $keep = [pscustomobject]@{ File = $atTop; Line = Read-KeepLine $atTop; How = 'Top' } }
        }

        if (-not $keep -and $FolderKeep) { $keep = $FolderKeep }
        $items.Add([pscustomobject]@{ Entry = $Entry; Path = $Entry.FullName; Relative = $Relative; IsLink = (& $isLink $Entry); Keep = $keep; PreTest = $PreTest })
    }

    $top = [System.IO.DirectoryInfo]::new($Sandbox).GetFileSystemInfos('*', $options)
    $topKeeps = & $linkKeeps $top

    foreach ($entry in $top) {
        if ($entry.Name -ceq $removingFolder -or $entry.Name -ceq $registryFolder -or $topKeeps.Contains($entry.Name)) { continue }
        $isFolder = $entry -is [System.IO.DirectoryInfo]

        if ($isFolder -and $IsMain -and $entry.Name -ceq $preTestFolder -and -not (& $isLink $entry)) {
            foreach ($inner in $entry.GetFileSystemInfos('*', $options)) {
                $marker = [System.IO.Path]::Join($inner.FullName, $consumerFile)

                if ($inner -is [System.IO.DirectoryInfo] -and -not (& $isLink $inner) -and [System.IO.File]::Exists($marker)) {
                    $lines = @([System.IO.File]::ReadAllLines($marker))
                    $preTest = [pscustomobject]@{
                        Consumer = if ($lines.Count -gt 0) { $lines[0].Trim() } else { '' }
                        Tool     = if ($lines.Count -gt 1) { $lines[1].Trim() } else { '' }
                        Written  = [System.IO.File]::GetLastWriteTimeUtc($marker)
                    }
                    & $newItem $inner "$($entry.Name)/$($inner.Name)" $null $preTest
                }
                else {
                    $tooling.Add([pscustomobject]@{ Path = $inner.FullName; Folder = $entry.Name })
                }
            }
        }
        elseif ($isFolder -and $toolingFolders.Contains($entry.Name)) {
            $tooling.Add([pscustomobject]@{ Path = $entry.FullName; Folder = $entry.Name })
        }
        elseif ($isFolder -and $entryFolders -ccontains $entry.Name) {
            $folderKeep = [System.IO.Path]::Join($entry.FullName, $keepFile)

            # A keep file at an entry folder's top keeps it whole, and at the top of worktrees it keeps the folder's
            # other entries, each worktree keeping its own rule, as the registry names its items.
            if (-not (Test-EntryFolder -Sandbox $Sandbox -Name $entry.Name)) {
                & $newItem $entry $entry.Name $null $null
                continue
            }

            $kept = if ([System.IO.File]::Exists($folderKeep)) { [pscustomobject]@{ File = $folderKeep; Line = Read-KeepLine $folderKeep; How = 'Folder' } }
            $inner = $entry.GetFileSystemInfos('*', $options)
            $innerKeeps = & $linkKeeps $inner

            foreach ($each in $inner) {
                if ($innerKeeps.Contains($each.Name) -or ($kept -and $each.Name -ceq $keepFile)) { continue }
                & $newItem $each "$($entry.Name)/$($each.Name)" $kept $null
            }
        }
        else {
            & $newItem $entry $entry.Name $null $null
        }
    }

    [pscustomobject]@{ Items = $items; Tooling = $tooling }
}

# What the work registry says of an item, as the cleanup or Get-WorkItem reads it, changing nothing: its State, New,
# Held, Uncertain, Completed or Released; the Reason it stays, where its state keeps it; the Floor its window counts
# from, and what that is; the holds, as this run judges them; and what a run without -WhatIf writes: a record to
# Register, with the GUID Carried from the holds of a record lost or damaged, one to Replace first, an identity to add,
# and the holds to end, each with when it ended.
function Get-RegistryVerdict {
    param(
        [Parameter(Mandatory)] [object] $Registry,
        [Parameter(Mandatory)] [string] $Relative,
        [Parameter(Mandatory)] [object] $Identity,
        [Parameter(Mandatory)] [object] $Observer,
        [Parameter(Mandatory)] [datetime] $Now,
        [Parameter(Mandatory)] [scriptblock] $FormatDate
    )

    $key = Get-WorkItemKey -Relative $Relative
    $entry = if ($Registry.Entries.ContainsKey($key)) { $Registry.Entries[$key] } else { $null }
    $verdict = [pscustomobject]@{
        Key = $key; Relative = $Relative; State = ''; Reason = ''; Floor = [datetime]::MinValue; FloorWhat = ''; Record = $null; Guid = ''; Carried = ''; Purpose = ''
        Registered = $null; Completed = $null; Ended = $null; Register = $false; Replace = $false; AddIdentity = $false
        Holds = [System.Collections.Generic.List[object]]::new(); EndHolds = [System.Collections.Generic.List[object]]::new()
    }
    $eligible = { "it can become eligible on $(& $FormatDate ($Now + $leftoverWindow))" }

    if ($Identity.Problem) {
        $verdict.State = 'Uncertain'
        $verdict.Reason = "it's uncertain, since its identity can't be read: $($Identity.Problem)"
        return $verdict
    }

    $record = if ($entry) { $entry.Record }

    # An item whose record is lost or damaged is registered afresh. Its new record takes the GUID its holds name, so
    # each hold stays in force and is judged as any other.
    if (-not $record) {
        $damaged = @($Registry.Damaged | Where-Object { $_.Key -ceq $key } | Select-Object -First 1)
        $verdict.Register = $true
        $verdict.Replace = $damaged.Count -gt 0
        $verdict.Carried = Get-CarriedGuid -Entry $entry
        $verdict.Guid = $verdict.Carried
        $verdict.Floor = $Now
        $verdict.FloorWhat = 'it was registered'
        $newReason = { if ($damaged) { "it's new, since its record $($damaged[0].File) $($damaged[0].Problem), and the run replaces that record; $(& $eligible)" } else { "it's new, since the registry has no record of it, so its window counts from now; $(& $eligible)" } }

        if (-not $verdict.Carried) {
            $verdict.State = 'New'
            $verdict.Reason = & $newReason
            return $verdict
        }
    }

    $verdict.Record = $record
    $compared = [pscustomobject]@{ State = 'Carried'; Read = $null }

    if ($record) {
        $verdict.Guid = "$(Get-RegistryValue $record 'guid')"
        $verdict.Purpose = "$(Get-RegistryValue $record 'purpose')"
        $verdict.Registered = ConvertFrom-RegistryTime (Get-RegistryValue $record 'registered')
        $compared = Compare-WorkItemIdentity -Entry $entry -Identity $Identity
    }

    switch -CaseSensitive ($compared.State) {
        'Carried' { }
        'Unconfirmed' {
            $verdict.State = 'Uncertain'
            $verdict.Reason = "it's uncertain, since its identity can't be confirmed on its file system, $($Identity.FileSystem), where $($Identity.Kind) reads none that an item made again can't repeat; a run on a system that confirms it there judges it"
            return $verdict
        }
        'Replaced' {
            $verdict.State = 'New'
            $verdict.Register = $true
            $verdict.Replace = $true
            $verdict.Floor = $Now
            $verdict.FloorWhat = 'it was registered'
            $verdict.Reason = "it's new, since its identity isn't the one its record holds, so it was made again at its path, and the run replaces its record; $(& $eligible)"
            return $verdict
        }
        'FirstRead' {
            $verdict.AddIdentity = $true
            $verdict.Floor = $Now
            $verdict.FloorWhat = "$($Identity.Kind) first read it on $($Identity.FileSystem)"
        }
        default {
            $verdict.Floor = if ($compared.Read -gt $verdict.Registered) { $compared.Read } else { $verdict.Registered }
            $verdict.FloorWhat = if ($compared.Read -gt $verdict.Registered) { "$($Identity.Kind) first read it on $($Identity.FileSystem)" } else { 'it was registered' }
        }
    }

    $judged = Get-HoldVerdict -Entry $entry -Guid $verdict.Guid -Observer $Observer -Now $Now
    $verdict.Holds = $judged.Holds
    $verdict.EndHolds = $judged.EndHolds
    $verdict.Ended = $judged.Ended
    $verdict.Completed = Get-NewestRegistryTime -Listed $entry.Completions -Guid $verdict.Guid -Field 'completed'

    if ($verdict.Ended -and $verdict.Ended -gt $verdict.Floor) { $verdict.Floor = $verdict.Ended; $verdict.FloorWhat = 'its last hold ended' }
    if ($verdict.Completed -and $verdict.Completed -gt $verdict.Floor) { $verdict.Floor = $verdict.Completed; $verdict.FloorWhat = 'its work was completed' }

    if ($judged.Held) {
        $verdict.State = 'Held'
        $verdict.Reason = "it's held: $($judged.Held)"
    }
    elseif ($judged.Uncertain) {
        $verdict.State = 'Uncertain'
        $verdict.Reason = "it's uncertain, since $($judged.Uncertain)"
    }
    elseif ($verdict.Register) {
        # The holds a lost or damaged record left, carried to the record the run writes, hold it no longer.
        $verdict.State = 'New'
        $verdict.Reason = & $newReason
    }
    else {
        # The newest event decides: a completion later than every hold's start, or work held again since.
        $verdict.State = if ($verdict.Completed -and @($judged.Starts | Where-Object { $_ -ge $verdict.Completed }).Count -eq 0) { 'Completed' } else { 'Released' }
    }

    $verdict
}

# What an item's holds say, as this run judges them, for the record's GUID: each hold, with its State and Reason; the
# holds that ended, to end with when each ended; why the item is Held or Uncertain, where a hold says so; when each hold
# started, its ended ones' included; and when its last hold Ended, from the ends recorded and the holds that ended. A
# hold that names another GUID is an earlier item's at the path, passed over. A hold that can't be parsed counts.
function Get-HoldVerdict {
    param([AllowNull()] [object] $Entry, [AllowEmptyString()] [string] $Guid, [Parameter(Mandatory)] [object] $Observer, [Parameter(Mandatory)] [datetime] $Now)

    $verdict = [pscustomobject]@{
        Holds = [System.Collections.Generic.List[object]]::new(); EndHolds = [System.Collections.Generic.List[object]]::new()
        Held = ''; Uncertain = ''; Starts = [System.Collections.Generic.List[datetime]]::new(); Ended = $null
    }
    if (-not $Entry) { return $verdict }

    foreach ($hold in $Entry.Holds) {
        if (-not $hold.Problem -and (Get-RegistryValue $hold.Data 'guid') -cne $Guid) { continue }
        $judged = Test-WorkItemHold -Hold $hold -Observer $Observer -Now $Now
        $taken = ConvertFrom-RegistryTime (Get-RegistryValue $hold.Data 'taken')
        if ($taken) { $verdict.Starts.Add($taken) }
        $process = Get-RegistryValue $hold.Data 'process'
        $verdict.Holds.Add([pscustomobject]@{ Id = $hold.Id; Session = "$(Get-RegistryValue $hold.Data 'session')"; Taken = $taken; Until = ConvertFrom-RegistryTime (Get-RegistryValue $hold.Data 'until'); Process = Get-RegistryValue $process 'id'; State = $judged.State; Reason = $judged.Reason })

        switch -CaseSensitive ($judged.State) {
            'Held' { if (-not $verdict.Held) { $verdict.Held = $judged.Reason } }
            'Uncertain' { if (-not $verdict.Uncertain) { $verdict.Uncertain = $judged.Reason } }
            'Ended' { $verdict.EndHolds.Add([pscustomobject]@{ Hold = $hold; Ended = $judged.Ended }) }
        }
    }

    foreach ($end in $Entry.Ends) {
        if (-not $end.Problem -and (Get-RegistryValue $end.Data 'guid') -ceq $Guid) {
            $taken = ConvertFrom-RegistryTime (Get-RegistryValue $end.Data 'taken')
            if ($taken) { $verdict.Starts.Add($taken) }
        }
    }

    $verdict.Ended = if ($Guid) { Get-NewestRegistryTime -Listed $Entry.Ends -Guid $Guid -Field 'ended' }
    foreach ($ending in $verdict.EndHolds) { if (-not $verdict.Ended -or $ending.Ended -gt $verdict.Ended) { $verdict.Ended = $ending.Ended } }
    $verdict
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

# Opens a run's lock, holding it so no other process opens it, and writes the process's id to it. Returns the open
# file, with the run's start as the file system's clock gives it, a minute before the lock was written; or, where
# another process holds the lock, what the system reported.
function Open-RunLock {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Owner)

    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) -WhatIf:$false

    try {
        $stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    }
    catch {
        $cause = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
        # A sharing or lock violation on Windows, and the lock's EAGAIN or EWOULDBLOCK elsewhere, mean another process
        # holds the file.
        $isHeld = $cause -is [System.IO.IOException] -and $(if ($IsWindows) { ($cause.HResult -band 0xFFFF) -in 32, 33 } else { $cause.HResult -in 11, 35 })
        if ($isHeld) { return [pscustomobject]@{ Stream = $null; Started = $null; Held = $cause.Message } }
        # Elsewhere than Windows, a lock that another system's run holds through a shared drive, as Windows holds
        # one WSL opens through its drive mount, gives a denied access, as a lock without the permission does.
        $mayBeHeld = if (-not $IsWindows -and $cause -is [System.UnauthorizedAccessException]) { " Its access is denied, as it is where a run on another system holds it, such as Windows beside WSL; run it again once any such run ends, or else check the lock's permissions." }
        throw "The $Owner's lock, $Path, can't be opened: $($cause.Message)$mayBeHeld"
    }

    # The file system's clock can differ from this process's, as a host's does from its virtual machine's once the
    # host has slept, and the file times a write leaves come from it.
    try {
        $stamp = [System.Text.Encoding]::UTF8.GetBytes("$PID`n")
        $stream.SetLength(0)
        $stream.Write($stamp, 0, $stamp.Length)
        $stream.Flush($true)
        $started = [System.IO.File]::GetLastWriteTimeUtc($stream.SafeFileHandle).AddMinutes(-1)
    }
    catch {
        $stream.Dispose()
        throw "The $Owner's lock, $Path, can't be written, whose time says when the run started: $($_.Exception.Message)"
    }

    [pscustomobject]@{ Stream = $stream; Started = $started; Held = '' }
}

# Records in the machine's Dev-Workflows home the releases something keeps the checkouts of, a folder instructions are
# installed in or a command that reads them, named by PinnedBy. The record replaces the one PinnedBy had, written whole
# before it takes the record's place.
function Set-ReleasePin {
    <#
    .SYNOPSIS
    Records in the machine's Dev-Workflows home the releases whose checkouts something needs, so Remove-Leftover keeps
    them.

    .PARAMETER PinnedBy
    What needs the releases: the folder instructions were installed in, or the command that reads their checkouts.

    .PARAMETER Release
    The releases it needs, each as its version, such as 1.0.0-rc.5.

    .PARAMETER DevWorkflowsHome
    The machine's Dev-Workflows home, whose pins folder holds the record.

    .PARAMETER Add
    Keeps the releases the record already names beside those given, as a run that couldn't read everything it needs
    does.

    .EXAMPLE
    Set-ReleasePin -PinnedBy C:/Projects/Sample/.claude -Release 1.0.0-rc.5
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string] $PinnedBy,
        [Parameter(Mandatory)] [string[]] $Release,
        [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows'),
        [switch] $Add
    )

    $folder = Join-Path $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DevWorkflowsHome) $pinFolder
    # Windows spells a path in either case, so the record's name reads it in one.
    $key = if ($IsWindows) { $PinnedBy.ToUpperInvariant() } else { $PinnedBy }
    $digest = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($key))).ToLowerInvariant()
    $path = Join-Path $folder "$($digest.Substring(0, 16)).json"

    $kept = @()
    if ($Add -and [System.IO.File]::Exists($path)) {
        $earlier = try { [System.IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable } catch { throw "The pin record $path can't be read, so the releases it names can't be kept: $($_.Exception.Message)" }
        if ($earlier -isnot [hashtable] -or $earlier['releases'] -isnot [array]) { throw "The pin record $path gives no releases to keep." }
        $kept = @($earlier['releases'])
    }

    $releases = @(@($Release) + $kept | Sort-Object -Unique)
    $unnamed = @($releases | Where-Object { $_ -isnot [string] -or -not $releaseTagPattern.IsMatch("v$_") })
    if ($unnamed) { throw "A pin record names releases by their versions, and $($unnamed -join ', ') isn't one." }

    if ($PSCmdlet.ShouldProcess($path, "Record that $PinnedBy needs $($releases -join ', ')")) {
        $null = New-Item -ItemType Directory -Force -Path $folder
        $record = [ordered]@{ pinnedBy = $PinnedBy; releases = $releases }
        $written = "$path.$([guid]::NewGuid().ToString('N')).tmp"
        # Written with LF alone, as it's stored, since ConvertTo-Json joins its lines with the platform's newline.
        [System.IO.File]::WriteAllText($written, ((ConvertTo-Json -InputObject $record) -replace '\r\n', "`n") + "`n")
        Move-FileIntoPlace -Source $written -Destination $path
    }
}

# Why a release checkout holds something its release doesn't, or nothing where it holds nothing else: a filter command
# its configuration names, which git status would run, a change, a file its release didn't ship, ignored or not, a
# branch, a stash or a note, a commit in a reflog that neither its tag nor its remote's branches hold, another
# worktree, or a HEAD other than its tag's commit.
function Get-CheckoutWork {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Tag)

    $filters = @(Get-ConfiguredFilter -Repository $Path)
    if ($filters) { return "it configures a filter command, $($filters -join ', '), which git status would run" }

    $status = Invoke-LeftoverGit -Path $Path -Arguments ($statusArguments + '--ignored')
    if ($status.Code -ne 0) { return "git couldn't read its status: $(Get-GitErrorText $status)" }
    if ($status.Text) { return "it holds a change or a file its release didn't ship: $(($status.Text -split "`n")[0])" }

    $references = Invoke-LeftoverGit -Path $Path -Arguments 'for-each-ref', '--format=%(refname)', 'refs/heads', 'refs/stash', 'refs/notes'
    if ($references.Code -ne 0) { return "git couldn't read its references: $(Get-GitErrorText $references)" }
    if ($references.Text) { return "it holds $(($references.Text -split "`n")[0]), which its release doesn't" }

    # A commit its own tag and its remote's branches don't hold, which a reflog holds, was made in it, even where a tag
    # made there holds it too.
    $logged = Invoke-LeftoverGit -Path $Path -Arguments 'rev-list', '--reflog', '--max-count=1', '--not', "refs/tags/$Tag", '--remotes'
    if ($logged.Code -ne 0) { return "git couldn't read its reflogs: $(Get-GitErrorText $logged)" }
    if ($logged.Text) { return "a reflog holds the commit $($logged.Text), which its release doesn't" }

    $listed = Invoke-LeftoverGit -Path $Path -Arguments 'worktree', 'list', '--porcelain'
    if ($listed.Code -ne 0) { return "git couldn't read its worktrees: $(Get-GitErrorText $listed)" }
    if (@($listed.Text -split "`n" | Where-Object { $_.StartsWith('worktree ') }).Count -gt 1) { return 'another worktree of it is there' }

    $tagged = Invoke-LeftoverGit -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', "refs/tags/$Tag^{commit}"
    if ($tagged.Code -ne 0) { return "it holds no tag $Tag, so its HEAD can't be read as the release's" }
    $head = Invoke-LeftoverGit -Path $Path -Arguments 'rev-parse', '--verify', '--quiet', 'HEAD'
    if ($head.Code -ne 0 -or $head.Text -cne $tagged.Text) { return "its HEAD isn't the commit of $Tag" }
}

function Remove-Leftover {
    <#
    .SYNOPSIS
    Finds what a project's sessions left behind and no longer need, and removes it: the items in .sandbox, the local
    and remote branches, and the worktrees.

    .DESCRIPTION
    Acts on one project: the repository the path is in, its worktrees, the .sandbox of each working tree, and the
    remote dev tracks. A thing is a leftover only where its rule finds it so and every guard holds, as the cleanup
    rules in Agents set out. The window is seven days in which nothing wrote to the thing or made anything in it. A
    branch has a retention of its own instead: 24 hours for a local branch and 21 days for a remote one, from the later
    of when its tip came onto the remote's dev, as the reflog of the remote's dev shows it, and when it last moved.
    Where no entry of that reflog is as old as the retention, the oldest entry that holds the tip stands for when it
    came, and the branch stays. A tip counts as on dev from an entry only where every later entry holds it too, so one a
    rewind took off dev counts from its return. When a branch last moved is the later of its reflog's latest entry and
    its tip's commit time, and a branch with no reflog stays. The reflog's times are read as written.

    - An item is an entry at the top of a .sandbox, or an entry of its tmp, logs, probes, clones or worktrees folder.
      It's a leftover once the window has passed since the latest of its registration in the work registry, its last
      hold's end, its work's completion, anything in it written, and on Linux and macOS its top's status change, unless
      a session holds it or a .keep file sits at its top, whose first line says what needs it. An item the registry
      doesn't hold yet is new: the run registers it, and its window counts from then. The folders the tooling writes and
      reads again, tools, gate, upgrade and packages, are kept whole. In the main working tree's packages, each folder
      holding a .consumer file is a pre-test's package folder and an item of its own, kept while the folder the file's
      first line names is there, in the main working tree or a worktree git lists, unless a later pre-test of that
      consumer and of the tool its second line names replaced it; every other entry there is kept whole. A folder
      with a .git file whose git folder isn't the common one is a linked worktree, at any depth: one git lists for this
      project is left to the worktree rule, and an item that holds any other is kept.
    - A local branch is a leftover where it's no permanent branch, no working tree has it checked out, is rebasing it,
      has a rebase that updates it or is bisecting from it, every commit on it is reachable from the remote's dev, and
      its retention has run. It's removed only at the commit it was judged at, with its configuration, once its
      working trees and its tip on dev are read again.
    - A remote branch is a leftover by the same rule, where no open pull request has it as its head or its base. Its
      open pull requests are read again before one atomic push removes it, whose leases name the tip it was judged at
      and the remote's dev it was judged on, so a branch or a dev that moved on the remote since stays. The
      remote-tracking references to what the remote no longer has are pruned.
    - A linked worktree is a leftover where it isn't locked, holds no change and no file git doesn't ignore, every
      commit its HEAD reaches is on the remote, nothing was committed, checked out, staged or written in it within the
      window, its .sandbox's tooling folders included, no repository nested in it, in those tooling folders too, holds
      unsaved work, and its .sandbox holds nothing kept. Its content is read as an item's is, and its secrets named, its
      .sandbox's tooling folders' too. One whose HEAD names no commit stays. A worktree record whose folder is gone is
      removed on its own where every commit its HEAD reaches is on the remote and its record shows nothing done in it
      within the window. One that a worktree in a .sandbox still uses, moved there by hand, stays as a fault naming git
      worktree repair.
    - A release checkout in the machine's Dev-Workflows home, a folder named for a release's tag that holds that
      release's VERSION, is a leftover where no pin record in the home's pins folder names its release, nothing wrote
      to its top within the window, and it holds nothing its release doesn't: no change, no file its release didn't
      ship, ignored or not, no branch, no stash, no other worktree, and a HEAD at its tag's commit. The install command
      writes a pin record for each folder it installs instructions in. A checkout the running Remove-Leftover comes
      from, or that holds the session's location, stays. A pin record that can't be read keeps every checkout. No
      checkout goes until the pins folder holds the file .confirmed, the record of the maintainer's word on the home's
      first listing. One run at a time works on the home, which moves a checkout into its own .removing folder.

    The guards: a repository an item holds keeps it while it holds a change, a file git doesn't ignore, a stash, any
    commit that any of its references or their reflogs holds, HEAD and its own tracking references included, since the
    cleanup reads no remote but the project's and so can't show the commit saved, a warning git gives as it reads those
    commits, or a filter command its own configuration names, which git status would run. A bare repository counts, read
    through its git folder, so a scratch bare remote stays, as does one git refuses to read. A thing that holds the
    session's location stays. A thing is moved aside into its .sandbox's .removing folder in one rename before it's
    removed, so on Windows a thing a process holds a file in, or works in, stays. A removal that stops partway leaves
    its remnant there, and the next run removes it, unless a file in it was written, or a folder made, after the run's
    start its name gives, which keeps it as a fault, as a name that gives no start does. A thing moved aside is read
    again, and moved back where something in it was written after the run started, a .keep file is now at its top or a
    worktree is now locked. The run's start is the earlier of its own clock's and the file system's, less a minute. A
    worktree is read again with its .sandbox, past the run's own changes there, and stays where another process put or
    wrote anything in it. One whose path was made again meanwhile waits there as a .kept folder for the maintainer. One
    run at a time works on a project, and a second one started meanwhile stops.

    A leftover that holds a secret by its kind, a certificate or key file, a package registry's credential file, an
    environment file or a browser's profile, is removed first and names each one. A thing kept once it was read whole
    names its secrets too, and with -WhatIf so does an item a .keep file keeps. A linked worktree that has a permanent branch checked out and stays is a fault, whose reason
    names the remedy.

    It needs git 2.41 or later, and refuses an older one before it reads or changes anything.

    It reads the remote once, in one fetch, and with -WhatIf once more, in that fetch's dry run. It reads the open pull
    requests where a remote branch could be a leftover, one call for each hundred of them, and again before each
    removal. It fetches by the configured refspecs that fetch into the remote's tracking references, whatever they fetch
    from, with the negative ones, or by the standard one for its branches where none does, and never a submodule. So a
    prune removes a tracking reference alone, and no tag, whatever the configuration says. A tracking reference is a
    remote branch only where every refspec that fetches into it names a branch. The remote's dev is the one tracking
    reference fetched from its dev, whatever its name, and every branch stays where none is, or more than one. Where a
    tracking reference can't be read, as where its object is missing, it fetches nothing, and every branch and worktree
    stays, as they do where a read of them fails after the fetch. The removal still reports each tracking reference its
    prune removed, read by name, where its fetch or a later read fails, and warns where those names can't be read. A
    worktree's commits are saved only where a tracking reference holds them that a configured refspec fetches into from
    no source a negative refspec leaves out, that isn't symbolic, and that the prune doesn't remove, since git's prune
    passes over a symbolic reference and one with any source left out. With -WhatIf, the fetch still runs, moving the
    tracking references and FETCH_HEAD as any fetch does, and prunes nothing, and the same fetch, run dry, names the
    tracking references the removal would prune, which the listing leaves out too.

    .PARAMETER Path
    The repository, or any worktree of it.

    .PARAMETER Remote
    The project's remote: the one dev tracks by default, or origin where dev tracks none.

    .PARAMETER Repository
    The repository on GitHub, as owner/name, whose open pull requests are read: the remote's by default.

    .PARAMETER DevWorkflowsHome
    The machine's Dev-Workflows home, whose release checkouts no install pins are leftovers.

    .OUTPUTS
    One result for each thing found: its Kind (Item, Worktree, WorktreeRecord, Branch, RemoteBranch,
    TrackingReference or ReleaseCheckout), its Name, whether it's a Leftover and was Removed, the Reason, the Sensitive files and folders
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
        [string] $DevWorkflowsHome = (Join-Path $HOME '.dev-workflows')
    )

    # git's version is read before anything else, so a git too old for the listing's dry run reads and changes nothing.
    $reported = & $readGitVersion
    if ($reported.Code -ne 0 -or $reported.Text -notmatch '^git version (?<version>\d+\.\d+(\.\d+)?)') { throw "Remove-Leftover couldn't read git's version: $($reported.Text)" }
    $gitVersion = [version]$Matches['version']
    if ($gitVersion -lt $minimumGitVersion) { throw "Remove-Leftover needs git $minimumGitVersion or later, whose fetch --porcelain its listing reads, and found git $gitVersion." }

    $Path = Resolve-PathSpelling -Path $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    $isListing = [bool] $WhatIfPreference
    # The time after which a write counts as made while the run works: its start, less a minute, so a clock that steps
    # back meanwhile, as a virtual machine's does when it's synced, can't hide a write. Everything the run removes is
    # older than the window, so the minute keeps nothing that would go. A removal takes the earlier of this process's
    # start and the file system's, which it reads from its lock as it writes it.
    $changedSince = (& $readClock).AddMinutes(-1)
    $since = [datetime]::UtcNow - $leftoverWindow
    $windowText = "the last $($leftoverWindow.TotalDays) days"
    # A date is shown as the local day.
    $formatDate = { param([datetime] $Time) $Time.ToLocalTime().ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture) }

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
                '^worktree (?<path>.+)$' { $worktree.Path = Resolve-PathSpelling -Path $Matches['path'] }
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

    $DevWorkflowsHome = Resolve-PathSpelling -Path $PSCmdlet.GetUnresolvedProviderPathFromPSPath($DevWorkflowsHome)

    if (Test-PathWithin -Path $main.Path -Folder $DevWorkflowsHome) {
        throw "$($main.Path) is in the machine's Dev-Workflows home, which is no project: the cleanup reads it only for its release checkouts."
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
    $registered = @($worktrees | ForEach-Object { [pscustomobject]@{ Path = $_.Path; Resolved = Resolve-LinkPath $_.Path } })
    $commonDirectory = Invoke-LeftoverGit -Path $main.Path -Arguments 'rev-parse', '--path-format=absolute', '--git-common-dir'

    if ($commonDirectory.Code -ne 0) {
        throw "git couldn't read the git folder of the repository at $($main.Path): $(Get-GitErrorText $commonDirectory)"
    }

    $commonDirectory = Resolve-LinkPath $commonDirectory.Text

    # Why a thing stays whatever its rule finds: it holds another worktree or the session's location. Nothing where
    # neither holds.
    $heldBy = {
        param([string] $Full, [string] $Resolved = '')
        if (-not $Resolved) { $Resolved = Resolve-LinkPath $Full }
        foreach ($worktree in $registered) {
            if (-not [string]::Equals($worktree.Resolved, $Resolved, $pathComparison) -and (Test-PathWithin -Path $worktree.Resolved -Folder $Resolved)) { return "it holds the worktree $(& $shownName $worktree.Path), which its own rule decides" }
        }
        if (Test-PathWithin -Path $location -Folder $Resolved) { return 'this session works in it' }
    }

    $registeredPaths = @($registered | ForEach-Object { $_.Resolved })
    # The worktrees found as entries of a .sandbox, by their resolved paths, each with the .sandbox and its path there,
    # whose registry can hold them.
    $worktreeItems = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::FromComparison($pathComparison))
    # The registry files this run wrote, which a worktree's check after its move passes over.
    $registryWritten = [System.Collections.Generic.List[string]]::new()

    # Moves a thing aside, reads it again, and removes it. The check gives why it stays where it changed after the run
    # started, and the thing is moved back. Returns why it stays, and whether that's a fault, where the move is refused
    # or the thing changed, and nothing otherwise.
    $remove = {
        param([string] $Full, [string] $Removing, [scriptblock] $Check)
        & $removalSteps.BeforeMove $Full
        try {
            $aside = Move-Aside -Path $Full -Removing $Removing -Since $changedSince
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
                $failure = $_.Exception.Message
                $kept = "$aside$heldBackSuffix"
                try {
                    if ([System.IO.Directory]::Exists($aside)) { [System.IO.Directory]::Move($aside, $kept) } else { [System.IO.File]::Move($aside, $kept) }
                    return [pscustomobject]@{ Reason = "$changed, and moving it back failed, so it waits in $(& $shownName $kept) for the maintainer: $failure"; Fault = $true }
                }
                catch {
                    $renameFailure = $_.Exception.Message
                    # A file of the held-back name beside it keeps it from a later run's removal of what a removal left.
                    try { [System.IO.File]::WriteAllText($kept, "$changed`n") }
                    catch { throw "$(& $shownName $Full) changed as the run removed it, and it can neither go back from $(& $shownName $aside), be renamed there, nor be marked: move it out of $(& $shownName $Removing) before the next run, which removes what a removal left there. $failure; $renameFailure; $($_.Exception.Message)" }
                    return [pscustomobject]@{ Reason = "$changed, and moving it back failed, so it waits in $(& $shownName $aside) for the maintainer, which $(& $shownName $kept) marks, since renaming it failed too: $failure; $renameFailure"; Fault = $true }
                }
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
            if ([System.IO.Directory]::Exists($sandbox)) { [pscustomobject]@{ Worktree = $worktree.Path; Path = $sandbox; Registry = $null; Relatives = $null } }
        })

    # One run at a time works on a project, so no run removes what another moved aside and is moving back.
    $lock = $null

    if (-not $isListing) {
        $lockPath = Join-Path $main.Path '.sandbox' $removingFolder $runLockFile
        $run = Open-RunLock -Path $lockPath -Owner 'project'
        if ($run.Held) { throw "Another run of Remove-Leftover holds the project's lock, $lockPath; run it again once that one ends: $($run.Held)" }
        $lock = $run.Stream
        if ($run.Started -lt $changedSince) { $changedSince = $run.Started }
    }

    try {

        # What a removal that stopped partway left in a removing folder goes first, each result of the kind given. What a
        # run couldn't move back stays for the maintainer.
        $finishRemnants = {
            param([string] $Removing, [string] $Kind)

            foreach ($remnant in @(if ([System.IO.Directory]::Exists($Removing)) { Get-ChildItem -LiteralPath $Removing -Force | Where-Object { $_.Name -cne $runLockFile } })) {
                $name = & $shownName $remnant.FullName

                if ($remnant.Name.EndsWith($heldBackSuffix, [System.StringComparison]::Ordinal)) {
                    $marked = $remnant.FullName.Substring(0, $remnant.FullName.Length - $heldBackSuffix.Length)

                    if (-not $remnant.PSIsContainer -and ([System.IO.Directory]::Exists($marked) -or [System.IO.File]::Exists($marked))) {
                        New-LeftoverResult -Kind $Kind -Name (& $shownName $marked) -Leftover $false -Fault $true -Reason "it changed as a run removed it, and moving it back and renaming it failed, so the maintainer decides where it goes; $name keeps it there, and once that file goes, a run removes it"
                    }
                    else {
                        New-LeftoverResult -Kind $Kind -Name $name -Leftover $false -Fault $true -Reason 'it changed as a run removed it, and moving it back failed, so the maintainer decides where it goes'
                    }

                    continue
                }

                # What a held-back file marks waits for the maintainer, as that file's result says.
                if ([System.IO.File]::Exists("$($remnant.FullName)$heldBackSuffix")) { continue }

                $remnantWrite = try { Get-RemnantWrite -Remnant $remnant } catch { "it couldn't be read for what was written into it: $($_.Exception.Message)" }

                if ($remnantWrite) {
                    New-LeftoverResult -Kind $Kind -Name $name -Leftover $false -Fault $true -Reason "a removal that stopped partway left it, and $remnantWrite, so the maintainer decides where it goes"
                    continue
                }

                $removed = $false

                if ($PSCmdlet.ShouldProcess($name, 'Remove what a removal that stopped partway left')) {
                    try { Remove-Aside -Path $remnant.FullName; $removed = $true }
                    catch { Write-Warning "Removing $name stopped partway again: $($_.Exception.Message)" }
                }

                New-LeftoverResult -Kind $Kind -Name $name -Leftover $true -Removed $removed -Reason 'a removal that stopped partway left it'
            }
        }

        foreach ($sandbox in $sandboxes) {
            & $finishRemnants (Join-Path $sandbox.Path $removingFolder) 'Item'
        }

        # Each item's verdict, read before anything is removed. The registry decides first where it keeps an item, and
        # the walk of its content only where its window could have passed.
        $toolingResults = [System.Collections.Generic.List[object]]::new()
        $items = [System.Collections.Generic.List[object]]::new()
        $now = [datetime]::UtcNow
        $observer = Get-HoldObserver

        foreach ($sandbox in $sandboxes) {
            $listing = Get-SandboxEntry -Sandbox $sandbox.Path -IsMain:($sandbox.Worktree -ceq $main.Path)
            $sandbox.Relatives = [System.Collections.Generic.HashSet[string]]::new([string[]] @($listing.Items | ForEach-Object { $_.Relative }), [System.StringComparer]::Ordinal)
            $resolvedSandbox = Resolve-LinkPath $sandbox.Path
            $resolvedFolders = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::FromComparison($pathComparison))

            foreach ($tooling in $listing.Tooling) {
                $toolingResults.Add((New-LeftoverResult -Kind 'Item' -Name (& $shownName $tooling.Path) -Leftover $false -Reason "the tooling writes it and reads it again: $($toolingFolders[$tooling.Folder])"))
            }

            try {
                $sandbox.Registry = Read-WorkRegistry -Sandbox $sandbox.Path
                $registryProblem = ''
            }
            catch {
                $registryProblem = "its registry, $(& $shownName (Join-Path $sandbox.Path $registryFolder)), can't be read: $($_.Exception.Message)"
            }

            # When the newest consumer file of each consumer and tool was written: a later pre-test of the consumer
            # restores into a folder of its own, which the consumer reads from then on.
            $newestPreTest = [System.Collections.Generic.Dictionary[string, datetime]]::new([System.StringComparer]::Ordinal)

            foreach ($preTest in @($listing.Items | Where-Object { $_.PreTest } | ForEach-Object { $_.PreTest })) {
                $group = "$($preTest.Consumer)`n$($preTest.Tool)"
                if (-not $newestPreTest.ContainsKey($group) -or $preTest.Written -gt $newestPreTest[$group]) { $newestPreTest[$group] = $preTest.Written }
            }

            # The items the registry judges, whose identities are read together.
            $judged = [System.Collections.Generic.List[object]]::new()

            foreach ($listed in $listing.Items) {
                $full = $listed.Path
                # A link is read through to what it links to; any other entry is where its folder lists it.
                $folder = if ($listed.Relative.Contains('/')) { $listed.Relative.Substring(0, $listed.Relative.IndexOf('/')) } else { '' }
                if ($folder -and -not $resolvedFolders.ContainsKey($folder)) { $resolvedFolders[$folder] = Resolve-LinkPath (Join-Path $sandbox.Path $folder) }
                $resolved = if ($listed.IsLink) { Resolve-LinkPath $full } elseif ($folder) { [System.IO.Path]::Join($resolvedFolders[$folder], $listed.Entry.Name) } else { [System.IO.Path]::Join($resolvedSandbox, $listed.Entry.Name) }

                if ($registeredPaths -ccontains $resolved) {
                    $worktreeItems[$resolved] = [pscustomobject]@{ Sandbox = $sandbox; Relative = $listed.Relative; Key = Get-WorkItemKey -Relative $listed.Relative; Guid = '' }
                    continue
                }

                $verdict = [pscustomobject]@{ Sandbox = $sandbox; Path = $full; Relative = $listed.Relative; Key = Get-WorkItemKey -Relative $listed.Relative; Guid = ''; IsLink = $listed.IsLink; Name = (& $shownName $full); Leftover = $false; Gone = $false; Reported = $false; Reason = ''; Sensitive = @(); Fault = $false }
                $items.Add($verdict)

                if ($listed.Keep) {
                    $need = if ($listed.Keep.Line) { $listed.Keep.Line } else { "its $keepFile file doesn't say what needs it" }
                    $verdict.Reason = switch -CaseSensitive ($listed.Keep.How) {
                        'Beside' { "it's kept: $need; it's a link to $($listed.Entry.LinkTarget), kept by $(& $shownName $listed.Keep.File) beside it" }
                        'Folder' { "it's kept: $need; the $keepFile file at the top of $(& $shownName (Split-Path -Parent $full)) keeps its entries" }
                        default { "it's kept: $need" }
                    }
                    if ($isListing -and -not $listed.IsLink) { $verdict.Sensitive = @((Read-ItemContent -Path $full).Sensitive | ForEach-Object { & $shownName $_ }) }
                    continue
                }

                # A pre-test's package folder stays while the folder its consumer file names is there, in one of the
                # repository's working trees, and no later pre-test of that consumer and tool replaced it.
                if ($listed.PreTest -and $listed.PreTest.Written -ge $newestPreTest["$($listed.PreTest.Consumer)`n$($listed.PreTest.Tool)"]) {
                    $consumer = $listed.PreTest.Consumer
                    $resolvedConsumer = if ($consumer -and [System.IO.Path]::IsPathFullyQualified($consumer) -and [System.IO.Directory]::Exists($consumer)) { Resolve-LinkPath $consumer } else { '' }
                    # The working tree named is the innermost that holds the folder, as a snapshot worktree sits in the
                    # main working tree's .sandbox.
                    $holder = @(if ($resolvedConsumer) { $registered | Where-Object { Test-PathWithin -Path $resolvedConsumer -Folder $_.Resolved } | Sort-Object -Property { $_.Resolved.Length } -Descending })

                    if ($holder.Count -gt 0) {
                        $verdict.Reason = "a pre-test of $(& $shownName $consumer) reads it, and that folder is in the working tree $(& $shownName $holder[0].Path)"
                        continue
                    }
                }

                $held = & $heldBy $full $resolved

                if ($held) {
                    $verdict.Reason = $held
                    continue
                }

                if ($registryProblem) {
                    $verdict.Reason = "it's uncertain, since $registryProblem"
                    continue
                }

                $judged.Add($verdict)
            }

            $identities = @(Get-ItemIdentity -Path @($judged | ForEach-Object { $_.Path }))

            for ($index = 0; $index -lt $judged.Count; $index++) {
                $verdict = $judged[$index]
                $identity = $identities[$index]
                $state = Get-RegistryVerdict -Registry $sandbox.Registry -Relative $verdict.Relative -Identity $identity -Observer $observer -Now $now -FormatDate $formatDate
                $verdict.Guid = $state.Guid

                # A run without -WhatIf writes what the registry's verdict needs: it registers a new item, replacing a
                # damaged or earlier item's record, with the GUID the holds of a lost or damaged one carry, adds this
                # system's first reading of an identity, and ends each hold whose process has ended or whose time has
                # passed, writing its end first.
                if (-not $isListing) {
                    try {
                        if ($state.Register) {
                            Remove-StaleWorkItemRecord -Sandbox $sandbox.Path -Key $state.Key -Guid $(if ($state.Record) { $state.Guid } else { '' }) -Carried $state.Carried
                            $verdict.Guid = "$(Get-RegistryValue (Add-WorkItemRecord -Sandbox $sandbox.Path -Relative $verdict.Relative -Identity $identity -Origin found -Guid $state.Carried -Time $now -Written $registryWritten).Record 'guid')"
                        }
                        if ($state.AddIdentity) { $null = Add-WorkItemIdentity -Sandbox $sandbox.Path -Key $state.Key -Guid $state.Guid -Identity $identity -Time $now -Written $registryWritten }
                        foreach ($ending in $state.EndHolds) { Stop-WorkItemHold -Sandbox $sandbox.Path -Key $state.Key -Hold $ending.Hold -Ended $ending.Ended -By cleanup -Written $registryWritten }
                    }
                    catch {
                        $verdict.Reason = "it's uncertain, since the run couldn't write its registry: $($_.Exception.Message)"
                        continue
                    }
                }

                if ($state.Reason) {
                    $verdict.Reason = $state.Reason
                    continue
                }

                if ($state.Floor -gt $since) {
                    $verdict.Reason = "it's $($state.State.ToLowerInvariant()), and its window counts from when $($state.FloorWhat), on $(& $formatDate $state.Floor), so it can become eligible on $(& $formatDate ($state.Floor + $leftoverWindow))"
                    continue
                }

                # On Linux and macOS, the status-change time of its top, which no extraction sets back.
                if ($identity.StatusChanged -and $identity.StatusChanged -gt $since) {
                    $verdict.Reason = "its top's status changed within $windowText, on $(& $formatDate $identity.StatusChanged)"
                    continue
                }

                try {
                    $content = Read-ItemContent -Path $verdict.Path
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

                $tips = @(Get-RegistryValue (Get-RegistryValue $state.Record 'reference') 'tips')
                $verdict.Reason = "$(Get-HeldWork -Content $content -ShownName $shownName -Registered $registeredPaths -Reference $(if ($state.Record -and (Get-RegistryValue $state.Record 'origin') -ceq 'made' -and $tips) { [pscustomobject]@{ Path = $verdict.Path; Tips = $tips } }))"

                if (-not $verdict.Reason) {
                    $verdict.Leftover = $true
                    $verdict.Reason = "it's $($state.State.ToLowerInvariant()), nothing in it was written within $windowText, and nothing keeps it"
                }
            }
        }

        # Why an item moved aside stays: a .keep file now at its top or beside it, a hold of it read again once it's
        # moved, or something in it written after the run started.
        $checkItem = {
            param([string] $Aside)
            if ([System.IO.File]::Exists((Join-Path $Aside $keepFile)) -or ($item.IsLink -and [System.IO.File]::Exists("$($item.Path)$keepFile"))) { return "a $keepFile file was put at its top as the run removed it" }
            $entry = (Read-WorkRegistry -Sandbox $item.Sandbox.Path -Key $item.Key).Entries[$item.Key]
            & $removalSteps.AfterHoldRead $item.Path $Aside

            if ($entry) {
                # A hold that names the GUID its verdict read, or that of its record now, as a command that replaced a
                # stale record holds it under, or one that can't be parsed.
                $guids = @($item.Guid, $(if ($entry.Record) { "$(Get-RegistryValue $entry.Record 'guid')" } else { Get-CarriedGuid -Entry $entry })) | Where-Object { $_ }
                $taken = @($entry.Holds | Where-Object { $_.Problem -or $guids -ccontains "$(Get-RegistryValue $_.Data 'guid')" } | Select-Object -First 1)
                if ($taken) { return "a session held it as the run removed it, through the hold $($taken[0].Id)" }
            }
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
                $null = $touchedFolders[$item.Sandbox.Path].Add($registryFolder)
                if (-not [string]::Equals($parent, $item.Sandbox.Path, $pathComparison)) { $null = $touchedFolders[$item.Sandbox.Path].Add((Split-Path -Leaf $parent)) }
                $refused = & $remove $item.Path (Join-Path $item.Sandbox.Path $removingFolder) $checkItem

                if ($refused) {
                    $item.Leftover = $false
                    $item.Reason = "it stays, since $($refused.Reason)"
                    $item.Fault = $refused.Fault
                }
                else {
                    $removed = $true
                    # Its record goes in the step that removes it.
                    try { Remove-WorkItemRecord -Sandbox $item.Sandbox.Path -Key $item.Key -Before $changedSince }
                    catch { Write-Warning "$($item.Name) was removed, and its record stays for the next run: $($_.Exception.Message)" }
                }
            }

            $item.Gone = $removed -or ($isListing -and $item.Leftover)
            $item.Reported = $true
            New-LeftoverResult -Kind 'Item' -Name $item.Name -Leftover $item.Leftover -Removed $removed -Reason $item.Reason -Sensitive $item.Sensitive -Fault $item.Fault
        }

        foreach ($item in @($items | Where-Object { -not $_.Reported })) {
            New-LeftoverResult -Kind 'Item' -Name $item.Name -Leftover $false -Reason $item.Reason -Sensitive $item.Sensitive
        }

        # What the registry holds that no item needs goes, under the one-run lock, each file written before the run
        # started: the record of an item that's gone, and everything filed under it, and what names no record's GUID or
        # is older than its item's newest end and completion, and what an interrupted write left.
        if (-not $isListing) {
            foreach ($sandbox in @($sandboxes | Where-Object { $_.Registry })) {
                try { Clear-WorkRegistry -Registry $sandbox.Registry -Relatives $sandbox.Relatives -Before $changedSince }
                catch { Write-Warning "The registry of $(& $shownName $sandbox.Path) couldn't be cleared of what no item needs; the next run tries again: $($_.Exception.Message)" }
            }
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

        # A branch's retention, read for every branch at once: why a branch whose commits are on the remote's dev
        # stays, where its tip hasn't been there for the retention given or it moved within it. Nothing where it goes.
        $now = [datetime]::UtcNow
        $retentionOf = @{}
        if ($dev) { foreach ($span in $localBranchRetention, $remoteBranchRetention) { $retentionOf[$span] = Read-BranchRetention -Path $main.Path -Dev $devs[0] -Since ($now - $span) -Remote $Remote } }
        $spanText = { param([timespan] $Span) if ($Span -lt [timespan]::FromDays(2)) { "$($Span.TotalHours) hours" } else { "$($Span.TotalDays) days" } }
        $retentionReason = {
            param([timespan] $Span, [string] $Tip, [string] $Reference)
            $read = $retentionOf[$Span]
            $within = "within the last $(& $spanText $Span)"
            if ($read.Problem) { return $read.Problem }
            if (-not $read.Base) { return "the reflog of $Remote's dev reaches back only to $(& $formatDate $read.Oldest), $within, so its tip's merge is first recorded within them" }
            if (-not $read.Merged.Contains($Tip)) { return "its tip hasn't been on $Remote's dev throughout the last $(& $spanText $Span)" }
            $logged = Get-ReferenceMoveTime -Path $main.Path -Reference $Reference
            if ($logged -eq [datetime]::MinValue -and (Invoke-LeftoverGit -Path $main.Path -Arguments 'reflog', 'exists', $Reference).Code -ne 0) { return 'it has no reflog, so when it last moved can''t be read' }
            $moved = Get-LatestTime @($logged, (Get-CommitTime -Path $main.Path -Commit $Tip))
            if ($moved -gt $now - $Span) { return "it moved $within, on $(& $formatDate $moved)" }
        }

        # Why a tip judged on the remote's dev can't go now, read again just before its removal: the reference no longer
        # stands, or no longer holds the tip. Nothing where it still holds it.
        $stillMerged = {
            param([string] $Tip)
            $standing = Invoke-LeftoverGit -Path $main.Path -Arguments 'rev-parse', '--verify', '--quiet', "$($devs[0].Name)^{commit}"
            if ($standing.Code -ne 0) { return "$Remote's dev couldn't be read again" }
            $held = Invoke-LeftoverGit -Path $main.Path -Arguments 'merge-base', '--is-ancestor', $Tip, $standing.Text.Trim()
            if ($held.Code -eq 1) { return "its tip is no longer on $Remote's dev" }
            if ($held.Code -ne 0) { return "whether its tip is on $Remote's dev couldn't be read again: $(Get-GitErrorText $held)" }
        }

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
            # A hold keeps it: one of the worktree itself, as an item of the .sandbox it's in, and any hold written in
            # its own .sandbox's registry. Its holds are judged as an item's are: one that ended has its end written
            # and goes, without -WhatIf, and its window counts from its last hold's end.
            $asItem = $worktreeItems[(Resolve-LinkPath $worktree.Path)]
            $Verdict.AsItem = $asItem

            if ($asItem -and $asItem.Sandbox.Registry) {
                $entry = if ($asItem.Sandbox.Registry.Entries.ContainsKey($asItem.Key)) { $asItem.Sandbox.Registry.Entries[$asItem.Key] }
                $asItem.Guid = if ($entry -and $entry.Record) { "$(Get-RegistryValue $entry.Record 'guid')" } else { Get-CarriedGuid -Entry $entry }
                $judged = Get-HoldVerdict -Entry $entry -Guid $asItem.Guid -Observer $observer -Now $now

                if (-not $isListing) {
                    try {
                        foreach ($ending in $judged.EndHolds) { Stop-WorkItemHold -Sandbox $asItem.Sandbox.Path -Key $asItem.Key -Hold $ending.Hold -Ended $ending.Ended -By cleanup -Written $registryWritten }
                    }
                    catch {
                        return "it's uncertain, since the run couldn't write its registry: $($_.Exception.Message)"
                    }
                }

                if ($judged.Held) { return "it's held: $($judged.Held)" }
                if ($judged.Uncertain) { return "it's uncertain, since $($judged.Uncertain)" }
                if ($judged.Ended -and $judged.Ended -gt $since) { return "its last hold ended within $windowText, on $(& $formatDate $judged.Ended)" }
            }

            $sandboxFolder = Join-Path $worktree.Path '.sandbox'
            $ownHolds = Join-Path $sandboxFolder $registryFolder 'holds'
            $ownHold = @(if ([System.IO.Directory]::Exists($ownHolds)) { [System.IO.Directory]::GetFiles($ownHolds, '*.json', [System.IO.SearchOption]::AllDirectories) })
            if ($ownHold) { return "its .sandbox's registry holds the hold $(& $shownName $ownHold[0])" }
            # The entries at its .sandbox's top, whose items are gone by now, each with its identity, which its check
            # after the move reads again.
            $Verdict.SandboxEntries = @(if ([System.IO.Directory]::Exists($sandboxFolder)) { [System.IO.Directory]::GetFileSystemEntries($sandboxFolder) | ForEach-Object { [System.IO.Path]::GetFileName($_) } })
            $Verdict.SandboxIdentities = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::FromComparison($pathComparison))

            foreach ($identity in @(Get-ItemIdentity -Path @($Verdict.SandboxEntries | Where-Object { $_ -cne $removingFolder } | ForEach-Object { Join-Path $sandboxFolder $_ }))) {
                $Verdict.SandboxIdentities[[System.IO.Path]::GetFileName($identity.Path)] = $identity
            }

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
                $verdict = [pscustomobject]@{ Worktree = $worktree; Name = (& $shownName $worktree.Path); Reason = ''; Sensitive = @(); GitDirectory = ''; SandboxEntries = @(); SandboxIdentities = @{}; AsItem = $null }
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
                        # A hold of it as an item, read once it's moved, as Enter-WorkItem checks it's there once its hold
                        # is written: one that names the GUID its verdict read, or that of its record now, or one that
                        # can't be parsed, as an item's check counts them.
                        $key = if ($verdict.AsItem) { $verdict.AsItem.Key }
                        $entry = if ($key) { (Read-WorkRegistry -Sandbox $verdict.AsItem.Sandbox.Path -Key $key).Entries[$key] }

                        if ($entry) {
                            $guids = @($verdict.AsItem.Guid, $(if ($entry.Record) { "$(Get-RegistryValue $entry.Record 'guid')" } else { Get-CarriedGuid -Entry $entry })) | Where-Object { $_ }
                            $taken = @($entry.Holds | Where-Object { $_.Problem -or $guids -ccontains "$(Get-RegistryValue $_.Data 'guid')" } | Select-Object -First 1)
                            if ($taken) { return "a session held it as the run removed it, through the hold $($taken[0].Id)" }
                        }
                        foreach ($file in 'index', 'HEAD') {
                            $state = Join-Path $gitDirectory $file
                            if ([System.IO.File]::Exists($state) -and [System.IO.File]::GetLastWriteTimeUtc($state) -gt $changedSince) { return 'something was staged or checked out in it as the run removed it' }
                        }
                        if ((Read-ItemContent -Path $Aside -Exclude '.sandbox' -InsideOnly).Newest -gt $changedSince) { return 'something in it was written as the run removed it' }
                        $sandbox = Join-Path $worktree.Path '.sandbox'
                        $touched = if ($touchedFolders.ContainsKey($sandbox)) { @($touchedFolders[$sandbox]) } else { @() }
                        $written = @($registryWritten | Where-Object { Test-PathWithin -Path $_ -Folder $sandbox } | ForEach-Object { [System.IO.Path]::GetRelativePath($sandbox, $_).Replace('\', '/') })
                        Find-SandboxChange -Sandbox (Join-Path $Aside '.sandbox') -Since $changedSince -Touched $touched -Entries $verdict.SandboxEntries -Identities $verdict.SandboxIdentities -Written $written -ShownSandbox (& $shownName $sandbox)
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
            elseif (-not (Test-CommitSaved -Path $main.Path -Tip $tip -On $dev)) {
                "it holds commits that aren't on $Remote's dev"
            }
            else {
                & $retentionReason $localBranchRetention $tip $reference
            }

            $removed = $false

            # It's removed only at the tip it was judged at, in one step, so a commit that lands after its verdict keeps it.
            # A branch that's a symbolic reference is removed itself, never the branch it names. Its configuration goes
            # with it, as git branch -D removes it.
            if (-not $reason -and $PSCmdlet.ShouldProcess($branch, 'Remove the leftover branch')) {
                & $removalSteps.BeforeBranchDelete $branch
                $held = & $holdBranch $branch -Fresh
                if (-not $held) { $held = & $stillMerged $tip }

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
            New-LeftoverResult -Kind 'Branch' -Name $branch -Leftover $leftover -Removed $removed -Reason $(if ($leftover) { "every commit on it is on $Remote's dev, where its tip has been for $(& $spanText $localBranchRetention), and it hasn't moved within them" } else { $reason })
        }

        # The release checkouts in the machine's Dev-Workflows home, under the home's own lock. A failure there keeps every
        # checkout, and the project's steps go on.
        if ([System.IO.Directory]::Exists($DevWorkflowsHome)) {
            $homeRemoving = Join-Path $DevWorkflowsHome $removingFolder
            $homeRun = $null

            try {
                $homeRun = if ($isListing) { $null } else { Open-RunLock -Path (Join-Path $homeRemoving $runLockFile) -Owner 'Dev-Workflows home' }

                if ($homeRun -and $homeRun.Held) {
                    Write-Warning "The release checkouts in $DevWorkflowsHome stay: another run of Remove-Leftover holds the home's lock, $(Join-Path $homeRemoving $runLockFile): $($homeRun.Held)"
                }
                else {
                    if ($homeRun -and $homeRun.Started -lt $changedSince) { $changedSince = $homeRun.Started }
                    & $finishRemnants $homeRemoving 'ReleaseCheckout'

                    # The releases the pin records name, each with what needs it. They're read again for a checkout once
                    # it's moved aside, so a record written meanwhile keeps it.
                    $pinsPath = Join-Path $DevWorkflowsHome $pinFolder
                    $readPins = {
                        $pins = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)

                        foreach ($pinFile in @(if ([System.IO.Directory]::Exists($pinsPath)) { [System.IO.Directory]::GetFiles($pinsPath, '*.json') | Sort-Object })) {
                            try {
                                $pin = [System.IO.File]::ReadAllText($pinFile) | ConvertFrom-Json -AsHashtable
                                $releases = @(if ($pin -is [hashtable] -and $pin['pinnedBy'] -is [string] -and $pin['pinnedBy'] -and $pin['releases'] -is [array]) { $pin['releases'] })
                                if ($releases.Count -eq 0 -or @($releases | Where-Object { $_ -isnot [string] -or -not $releaseTagPattern.IsMatch("v$_") }).Count -gt 0) { throw 'it gives no releases and what needs them' }
                                foreach ($each in $releases) { if (-not $pins.ContainsKey("v$each")) { $pins["v$each"] = $pin['pinnedBy'] } }
                            }
                            catch {
                                throw "the pin record $pinFile can't be read: $($_.Exception.Message)"
                            }
                        }

                        , $pins
                    }

                    $pinProblem = ''
                    $pinned = try { & $readPins } catch { $pinProblem = $_.Exception.Message; $null }
                    if ($pinProblem) { Write-Warning "The release checkouts in $DevWorkflowsHome stay: $pinProblem." }

                    $confirmationPath = Join-Path $pinsPath $confirmationFile
                    $isConfirmed = [System.IO.File]::Exists($confirmationPath) -and [bool] (Read-KeepLine -Path $confirmationPath)
                    $moduleCheckout = Resolve-LinkPath (Join-Path $PSScriptRoot '..')

                    foreach ($checkout in @(Get-ChildItem -LiteralPath $DevWorkflowsHome -Directory -Force | Where-Object { ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0 -and $releaseTagPattern.IsMatch($_.Name) } | Sort-Object -Property Name)) {
                        $tag = $checkout.Name
                        $versionPath = Join-Path $checkout.FullName 'VERSION'
                        if (-not [System.IO.File]::Exists($versionPath) -or "v$([System.IO.File]::ReadAllText($versionPath).Trim())" -cne $tag) { continue }

                        $name = $checkout.FullName
                        $resolved = Resolve-LinkPath $checkout.FullName
                        $latest = Get-LatestTime @($checkout.CreationTimeUtc, $checkout.LastWriteTimeUtc)
                        $reason = if ($pinProblem) { $pinProblem }
                        elseif ($pinned.ContainsKey($tag)) { "a pin record keeps it: $($pinned[$tag])" }
                        elseif (Test-PathWithin -Path $moduleCheckout -Folder $resolved) { 'the Remove-Leftover that runs comes from it' }
                        elseif (Test-PathWithin -Path $location -Folder $resolved) { 'this session works in it' }
                        elseif ($latest -gt $since) { "something was made or written at its top within $windowText, on $(& $formatDate $latest)" }
                        else { try { Get-CheckoutWork -Path $checkout.FullName -Tag $tag } catch { "it couldn't be read: $($_.Exception.Message)" } }
                        $removed = $false
                        $fault = $false

                        if (-not $reason -and $isConfirmed -and $PSCmdlet.ShouldProcess($name, 'Remove the release checkout no install pins')) {
                            $checkAside = {
                                param($Aside)
                                $pinnedNow = try { & $readPins } catch { return "the pin records can't be read again: $($_.Exception.Message)" }
                                if ($pinnedNow.ContainsKey($tag)) { return "a pin record written as the run removed it keeps it: $($pinnedNow[$tag])" }
                                Get-CheckoutWork -Path $Aside -Tag $tag
                            }
                            $refused = try { & $remove $checkout.FullName $homeRemoving $checkAside } catch { [pscustomobject]@{ Reason = $_.Exception.Message; Fault = $true } }
                            if ($refused) { $reason = $refused.Reason; $fault = $refused.Fault } else { $removed = $true }
                        }

                        $leftover = -not $reason
                        $why = if ($reason) { $reason }
                        else {
                            $found = "no install pins it, nothing was made or written at its top within $windowText, and it holds nothing its release doesn't"
                            if ($isConfirmed) { $found } else { "$found; it stays until the maintainer's word on the home's first listing is recorded in $confirmationPath" }
                        }
                        New-LeftoverResult -Kind 'ReleaseCheckout' -Name $name -Leftover $leftover -Removed $removed -Reason $why -Fault $fault
                    }
                }
            }
            catch {
                Write-Warning "The release checkouts in $DevWorkflowsHome stay: $($_.Exception.Message)"
            }
            finally {
                if ($homeRun -and $homeRun.Stream) { $homeRun.Stream.Dispose() }
            }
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
            elseif (-not (Test-CommitSaved -Path $main.Path -Tip $tip -On $dev)) {
                "it holds commits that aren't on dev"
            }
            else {
                & $retentionReason $remoteBranchRetention $tip $reference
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
        # repository's id says however it was renamed. Read the open pull requests, as heads and bases, or why they
        # can't be.
        $readOpenPulls = {
            $open = [pscustomobject]@{ Heads = [System.Collections.Generic.List[string]]::new(); Bases = [System.Collections.Generic.List[string]]::new(); Problem = '' }

            try {
                for ($page = 1; ; $page++) {
                    $pulls = @(Invoke-GitHubApi -Path "repos/$Repository/pulls?state=open&per_page=100&page=$page")

                    foreach ($pull in $pulls) {
                        $open.Bases.Add("$($pull.base.ref)")
                        $headRepository = if ($pull.head.PSObject.Properties['repo'] -and $pull.head.repo) { $pull.head.repo.id } else { $null }
                        if ($null -ne $headRepository -and $headRepository -eq $pull.base.repo.id) { $open.Heads.Add("$($pull.head.ref)") }
                    }

                    if ($pulls.Count -lt 100) { break }
                }
            }
            catch {
                $open.Problem = "its open pull requests couldn't be read: $($_.Exception.Message)"
            }

            $open
        }
        $pullOf = {
            param([object] $Open, [string] $Branch)
            if ($Open.Problem) { $Open.Problem }
            elseif ($Open.Heads -ccontains $Branch) { 'an open pull request has it as its head' }
            elseif ($Open.Bases -ccontains $Branch) { 'an open pull request has it as its base' }
        }

        $open = if ($pullProblem) { [pscustomobject]@{ Heads = @(); Bases = @(); Problem = $pullProblem } } else { & $readOpenPulls }

        if ($open.Problem) {
            Write-Warning "The remote branches stay: $($open.Problem)."
        }

        foreach ($candidate in $candidates) {
            $name = "$Remote/$($candidate.Branch)"
            $reason = "$(& $pullOf $open $candidate.Branch)"
            $removed = $false

            # Its open pull requests are read again just before it goes. The push is atomic, and its leases name the tip
            # it was judged at and the remote's dev it was judged on, which the push leaves as it stands, so a branch or a
            # dev that moved on the remote since refuses the whole push.
            if (-not $reason -and $PSCmdlet.ShouldProcess($name, 'Remove the leftover remote branch')) {
                $again = "$(& $pullOf (& $readOpenPulls) $candidate.Branch)"

                if ($again) {
                    $reason = "it stays, since $again"
                }
                else {
                    $deleted = Invoke-LeftoverGit -Path $main.Path -Arguments 'push', '--quiet', '--atomic', "--force-with-lease=refs/heads/dev:$dev", "--force-with-lease=refs/heads/$($candidate.Branch):$($candidate.Tip)", $Remote, "${dev}:refs/heads/dev", ":refs/heads/$($candidate.Branch)"
                    if ($deleted.Code -eq 0) { $removed = $true } else { $reason = "it stays, since git refused to remove it, as it does where the branch or $Remote's dev moved since they were read: $(Get-GitErrorText $deleted)" }
                }
            }

            $leftover = -not $reason
            New-LeftoverResult -Kind 'RemoteBranch' -Name $name -Leftover $leftover -Removed $removed -Reason $(if ($leftover) { "every commit on it is on dev, where its tip has been for $(& $spanText $remoteBranchRetention), it hasn't moved within them, and no open pull request has it as its head or its base" } else { $reason })
        }
    }
    finally {
        if ($lock) { $lock.Dispose() }
    }
}

function Get-WorkItem {
    <#
    .SYNOPSIS
    Lists each work item of a .sandbox with its state, purpose, holders, times, and the date it can become eligible.

    .DESCRIPTION
    Reads the .sandbox the path is in, or the one of the working tree that holds the path, and its work registry. Each
    item is an entry at the .sandbox's top, or in one of its entry folders, tmp, logs, probes, clones and worktrees,
    that no keep file at the folder's top keeps whole. It changes nothing: it registers nothing and ends no hold.

    An item's state comes from its record, its holds, its .keep file and the file system:
    - Held: a hold whose process runs, or whose end is ahead.
    - Persistent: a .keep file is at its top, or beside it where it's a link.
    - New: no record, or a record whose identity isn't the item's. Remove-Leftover registers it, and its window counts
      from then.
    - Completed: its newest completion is later than every hold's start, and nothing holds it.
    - Released: nothing holds it, and no completion is later than every hold's start.
    - Uncertain: a record or a hold can't be read, a hold can't be judged, or its identity can't be confirmed.
    - Worktree: a linked worktree the project's git lists, which keeps its own rules, read from git. Its holds, and
      the purpose and times of the record at its path, are given as an item's are.

    A Completed or Released item can become eligible once the window, seven days, has passed since the latest of when it
    was registered or first read by this kind of system, when its last hold ended, when its work was last completed,
    the newest write or creation time in it, and on Linux and macOS the status-change time of its top. It walks each such
    item for its newest write, as Remove-Leftover does. It reads git's list of worktrees and no other git state, and no
    remote, so the guards for unsaved work and the other guards Remove-Leftover -WhatIf names can keep an eligible item.

    .PARAMETER Path
    A path in the .sandbox, or in the working tree whose .sandbox is read.

    .OUTPUTS
    One result for each item: its Name and Path, its State, its Purpose, its Holders, each with its Id, Session, Taken,
    Until, Process, State and Reason, when it was Registered and its work Completed, when its last hold Ended, its Newest
    write where it was walked, the date it can become Eligible where it can, and the Reason for its state. Each time is
    in local time, as the reasons' dates are.

    .EXAMPLE
    Get-WorkItem | Format-Table Name, State, Eligible, Purpose
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([string] $Path = (Get-Location).Path)

    $full = Resolve-PathSpelling -Path $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    $sandbox = ''

    # The nearest of the .sandbox the path is in and the one of the working tree that holds it: a folder named .sandbox,
    # or one that holds a .git folder or file.
    for ($folder = $full; -not $sandbox -and $folder; $folder = [System.IO.Path]::GetDirectoryName($folder)) {
        $git = Join-Path $folder '.git'
        if ([System.IO.Path]::GetFileName($folder) -ceq '.sandbox') { $sandbox = $folder }
        elseif ([System.IO.Directory]::Exists($git) -or [System.IO.File]::Exists($git)) { $sandbox = Join-Path $folder '.sandbox' }
    }

    if (-not $sandbox) { throw "$full is in no working tree and no .sandbox." }
    if (-not [System.IO.Directory]::Exists($sandbox)) { return }

    $tree = Split-Path -Parent $sandbox
    $isMain = [System.IO.Directory]::Exists((Join-Path $tree '.git'))
    $listing = Get-SandboxEntry -Sandbox $sandbox -IsMain:$isMain
    $registry = Read-WorkRegistry -Sandbox $sandbox
    $observer = Get-HoldObserver
    $now = [datetime]::UtcNow
    $formatDate = { param([datetime] $Time) $Time.ToLocalTime().ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture) }
    # The worktrees the project's git lists, by their paths with links resolved: an item is a worktree only where git
    # lists it as one, so another repository's worktree, whose .git file is alike, is an item.
    $worktreePaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::FromComparison($pathComparison))

    if ([System.IO.Directory]::Exists((Join-Path $tree '.git')) -or [System.IO.File]::Exists((Join-Path $tree '.git'))) {
        $listedTrees = Invoke-LeftoverGit -Path $tree -Arguments 'worktree', 'list', '--porcelain'
        if ($listedTrees.Code -ne 0) { throw "git couldn't list the worktrees of $tree`: $(Get-GitErrorText $listedTrees)" }
        foreach ($line in $listedTrees.Text -split "`n") { if ($line -match '^worktree (?<path>.+)$') { $null = $worktreePaths.Add((Resolve-LinkPath $Matches['path'])) } }
    }

    $isWorktree = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::FromComparison($pathComparison))
    foreach ($listed in $listing.Items) { $isWorktree[$listed.Path] = $worktreePaths.Contains((Resolve-LinkPath $listed.Path)) }
    $identities = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::FromComparison($pathComparison))
    foreach ($identity in @(Get-ItemIdentity -Path @($listing.Items | Where-Object { -not $_.Keep -and -not $isWorktree[$_.Path] } | ForEach-Object { $_.Path }))) { $identities[$identity.Path] = $identity }

    foreach ($listed in $listing.Items) {
        $result = [pscustomobject]@{
            Name = ".sandbox/$($listed.Relative)"; Path = $listed.Path; State = ''; Purpose = ''; Holders = @(); Registered = $null; Completed = $null; Ended = $null
            Newest = $null; Eligible = $null; Reason = ''
        }

        if ($listed.Keep) {
            $result.State = 'Persistent'
            $result.Reason = "its $keepFile file keeps it: $(if ($listed.Keep.Line) { $listed.Keep.Line } else { "it doesn't say what needs it" })"
        }
        elseif ($isWorktree[$listed.Path]) {
            # A worktree's holds are judged as an item's are, though its own rules decide it.
            $key = Get-WorkItemKey -Relative $listed.Relative
            $entry = if ($registry.Entries.ContainsKey($key)) { $registry.Entries[$key] }
            $guid = if ($entry -and $entry.Record) { "$(Get-RegistryValue $entry.Record 'guid')" } else { Get-CarriedGuid -Entry $entry }
            $judged = Get-HoldVerdict -Entry $entry -Guid $guid -Observer $observer -Now $now
            $result.State = 'Worktree'
            $result.Holders = @($judged.Holds)
            $result.Ended = $judged.Ended
            if ($entry -and $entry.Record) {
                $result.Purpose = "$(Get-RegistryValue $entry.Record 'purpose')"
                $result.Registered = ConvertFrom-RegistryTime (Get-RegistryValue $entry.Record 'registered')
            }
            if ($entry) { $result.Completed = Get-NewestRegistryTime -Listed $entry.Completions -Guid $guid -Field 'completed' }
            $result.Reason = 'a linked worktree keeps its own rules, read from git'
            if ($judged.Held) { $result.Reason += "; it's held: $($judged.Held)" }
            elseif ($judged.Uncertain) { $result.Reason += "; it's uncertain, since $($judged.Uncertain)" }
        }
        else {
            $identity = $identities[$listed.Path]
            $verdict = Get-RegistryVerdict -Registry $registry -Relative $listed.Relative -Identity $identity -Observer $observer -Now $now -FormatDate $formatDate
            $result.State = $verdict.State
            $result.Purpose = $verdict.Purpose
            $result.Holders = @($verdict.Holds)
            $result.Registered = $verdict.Registered
            $result.Completed = $verdict.Completed
            $result.Ended = $verdict.Ended
            $result.Reason = $verdict.Reason

            if ($verdict.State -cin 'Completed', 'Released') {
                $content = $null
                $readProblem = ''
                try { $content = Read-ItemContent -Path $listed.Path } catch { $readProblem = $_.Exception.Message }

                if (-not $content) {
                    $result.Reason = "it can't be read whole, so when it was last written can't be read: $readProblem"
                }
                else {
                    $result.Newest = $content.Newest
                    $latest = Get-LatestTime @($verdict.Floor, $content.Newest, $(if ($identity.StatusChanged) { $identity.StatusChanged } else { [datetime]::MinValue }))
                    $result.Eligible = $latest + $leftoverWindow
                    $result.Reason = "its window counts from $(& $formatDate $latest)"
                }
            }
            elseif ($verdict.State -ceq 'New') {
                $result.Eligible = $now + $leftoverWindow
            }
        }

        # Each time in local time, as the reasons give their dates.
        foreach ($field in 'Registered', 'Completed', 'Ended', 'Newest', 'Eligible') {
            if ($result.$field -is [datetime]) { $result.$field = $result.$field.ToLocalTime() }
        }
        $result.Holders = @($result.Holders | ForEach-Object {
                $holder = $_.PSObject.Copy()
                foreach ($field in 'Taken', 'Until') {
                    if ($holder.PSObject.Properties[$field] -and $holder.$field -is [datetime]) { $holder.$field = $holder.$field.ToLocalTime() }
                }
                $holder
            })
        $result
    }
}

Export-ModuleMember -Function Remove-Leftover, Set-ReleasePin, Get-WorkItem
