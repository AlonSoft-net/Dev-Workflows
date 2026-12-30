# A change's affected set: the check map a project names its checks in, the checks a change reaches, the run of them,
# and the record of their passes.

Set-StrictMode -Version Latest

# This module's functions take no -WhatIf, so a command's, which pwsh -File makes global, never reaches them.
$WhatIfPreference = $false

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'Machine.psm1')
Import-Module (Join-Path $PSScriptRoot 'WorkRegistry.psm1')

# The check map's path in its repository.
$checkMapPath = '.config/checks.json'

# The project files whose folders hold a .NET project.
$projectExtensions = '.csproj', '.fsproj', '.vbproj'

# The files a change of versions alone places by what it changes, by their names.
$versionFileNames = 'Directory.Build.props', 'Directory.Packages.props'

# The record of passes, in the main working tree's .sandbox, and how long a pass is kept once a run next writes it.
$passRecordPath = '.sandbox', 'gate', 'check-passes.txt'
$passLifetime = [timespan]::FromDays(14)

# How long a run waits for another run's lock on the record before it fails.
$recordLockWait = [timespan]::FromMinutes(1)

# The release of Dev-Workflows the module is from, part of every check's configuration.
$versionFile = Join-Path $PSScriptRoot '..' 'VERSION'
$moduleRelease = if (Test-Path -LiteralPath $versionFile -PathType Leaf) { (Get-Content -LiteralPath $versionFile -Raw).Trim() } else { (Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'Dev-Workflows.psd1')).ModuleVersion }

# A path pattern as a regular expression: * stands for any characters within a folder's name, ** for any characters
# across folders, a leading or inner **/ for no folder too, and {name} in a narrowing rule for one folder's name.
function ConvertTo-PathExpression {
    param([Parameter(Mandatory)] [string] $Pattern)

    $expression = [regex]::Escape($Pattern).Replace('\{name}', '(?<name>[^/]+)')
    $expression = $expression.Replace('\*\*/', '(?:.*/)?').Replace('\*\*', '.*').Replace('\*', '[^/]*')
    [regex]::new("^$expression$", [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)
}

# Whether a path matches one of the patterns' expressions.
function Test-PathMatch {
    param([Parameter(Mandatory)] [string] $Path, [AllowEmptyCollection()] [regex[]] $Expressions = @())

    foreach ($expression in $Expressions) {
        if ($expression.IsMatch($Path)) {
            return $true
        }
    }

    $false
}

# A value as JSON with each object's properties in ordinal order, so two definitions that say the same compare equal.
function ConvertTo-CanonicalJson {
    param([AllowNull()] [object] $Value)

    if ($null -eq $Value) {
        return 'null'
    }

    if ($Value -is [System.Collections.IDictionary]) {
        [string[]] $keys = @($Value.Keys)
        [Array]::Sort($keys, [StringComparer]::Ordinal)
        return '{' + (@($keys | ForEach-Object { (ConvertTo-Json -InputObject $_ -Compress) + ':' + (ConvertTo-CanonicalJson -Value $Value[$_]) }) -join ',') + '}'
    }

    if ($Value -is [string]) {
        return ConvertTo-Json -InputObject $Value -Compress
    }

    if ($Value -is [System.Collections.IEnumerable]) {
        return '[' + (@($Value | ForEach-Object { ConvertTo-CanonicalJson -Value $_ }) -join ',') + ']'
    }

    if ($Value -is [bool]) {
        return $(if ($Value) { 'true' } else { 'false' })
    }

    [System.Convert]::ToString($Value, [cultureinfo]::InvariantCulture)
}

# Whether a value read from JSON is a list of strings, none of them empty.
function Test-StringList {
    param([AllowNull()] [object] $Value)

    $Value -is [System.Collections.IList] -and @($Value | Where-Object { $_ -isnot [string] -or -not $_ }).Count -eq 0
}

# A script the map names, as a path in the repository: refused where it isn't a PowerShell script the repository holds.
function Test-MapScript {
    param([Parameter(Mandatory)] [string] $Root, [AllowNull()] [object] $Script, [Parameter(Mandatory)] [string] $Where)

    if ($Script -isnot [string] -or -not $Script) {
        throw "$Where names no script, as a path in the repository."
    }

    if ([System.IO.Path]::IsPathRooted($Script) -or @($Script -split '[\\/]') -contains '..' -or $Script -notlike '*.ps1') {
        throw "$Where names $Script, which isn't a PowerShell script's path inside the repository."
    }

    if (-not (Test-Path -LiteralPath (Join-Path $Root $Script) -PathType Leaf)) {
        throw "$Where names $Script, which doesn't exist."
    }

    $Script.Replace('\', '/')
}

# Reads a repository's check map, .config/checks.json, and checks it: each property one the map takes, of its kind, and
# each script it names one the repository holds. Throws, naming the map and what's wrong, where it isn't such a map.
function Read-CheckMap {
    param([Parameter(Mandatory)] [string] $Root)

    $file = Join-Path $Root $checkMapPath
    $name = "The check map $checkMapPath"

    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "$Root has no check map: $checkMapPath doesn't exist."
    }

    try {
        $map = [System.IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable
    }
    catch {
        throw "$name isn't JSON: $($_.Exception.Message)"
    }

    if ($map -isnot [System.Collections.IDictionary]) {
        throw "$name isn't an object."
    }

    foreach ($property in $map.Keys) {
        if ($property -cnotin 'everyCheck', 'noCheck', 'configuration', 'checks') {
            throw "$name names the property $property, which a check map doesn't take."
        }
    }

    foreach ($property in 'everyCheck', 'noCheck', 'configuration') {
        if ($map.Contains($property) -and -not (Test-StringList -Value $map[$property])) {
            throw "$name's $property isn't a list of strings, none of them empty."
        }
    }

    if (-not $map.Contains('checks') -or $map['checks'] -isnot [System.Collections.IList] -or $map['checks'].Count -eq 0) {
        throw "$name lists no checks."
    }

    $allowed = @{
        always  = 'name', 'runs', 'paths', 'script', 'arguments', 'configuration', 'builds'
        reached = 'name', 'runs', 'paths', 'script', 'arguments', 'configuration', 'builds', 'projects', 'narrow', 'select'
        ci      = 'name', 'runs', 'paths'
    }
    $checks = [System.Collections.Generic.List[object]]::new()
    $number = 0

    foreach ($entry in $map['checks']) {
        $number++
        $where = "$name's check $number"

        if ($entry -isnot [System.Collections.IDictionary]) {
            throw "$where isn't an object."
        }

        if ($entry['name'] -isnot [string] -or $entry['name'] -notmatch '^[^\p{C}]+$') {
            throw "$where has no name, or a name with a control character."
        }

        $where = "$name's check $($entry['name'])"

        if (@($checks | Where-Object { $_.Name -ceq $entry['name'] }).Count -gt 0) {
            throw "$name names the check $($entry['name']) twice."
        }

        $runs = $entry['runs']

        if ($runs -ceq 'integration') {
            throw "$where runs 'integration', which a check no longer runs: a check the machine can't run runs 'ci', and one it can, however long it takes, runs always or reached."
        }

        if ($runs -isnot [string] -or $runs -cnotin 'always', 'reached', 'ci') {
            throw "$where runs '$runs', where a check runs always, reached or ci."
        }

        if ($entry.Contains('limit')) {
            throw "$where names limit, which a check no longer takes: a check the machine can run runs wherever the change reaches it, whatever it costs. Remove limit, and make a check the machine can't run one that runs 'ci'."
        }

        foreach ($property in $entry.Keys) {
            if ($property -cnotin $allowed[$runs]) {
                throw "$where names the property $property, which a check that runs $runs doesn't take."
            }
        }

        foreach ($property in 'paths', 'configuration') {
            if ($entry.Contains($property) -and -not (Test-StringList -Value $entry[$property])) {
                throw "$where's $property isn't a list of strings, none of them empty."
            }
        }

        $script = if ($runs -cne 'ci') { Test-MapScript -Root $Root -Script $entry['script'] -Where $where } else { $null }
        $arguments = [ordered]@{}

        if ($entry.Contains('arguments')) {
            if ($entry['arguments'] -isnot [System.Collections.IDictionary]) {
                throw "$where's arguments aren't an object."
            }

            foreach ($argument in $entry['arguments'].Keys) {
                $value = $entry['arguments'][$argument]

                if ($argument -notmatch '^[A-Za-z]\w*$' -or $argument -in 'Project', 'Selection') {
                    throw "$where gives the argument $argument, which isn't a parameter's name the map can give: the tooling gives -Project and -Selection itself."
                }

                if ($null -eq $value -or $value -is [System.Collections.IDictionary] -or ($value -is [System.Collections.IList] -and @($value | Where-Object { $_ -is [System.Collections.IEnumerable] -and $_ -isnot [string] }).Count -gt 0)) {
                    throw "$where gives its argument $argument a value that isn't a string, a number, a boolean or a list of them."
                }

                $arguments[$argument] = $value
            }
        }

        if ($entry.Contains('builds') -and $entry['builds'] -isnot [bool]) {
            throw "$where's builds isn't true or false."
        }

        if ($entry.Contains('projects') -and $entry.Contains('select')) {
            throw "$where names both projects and a select command, where a check names one or the other."
        }

        if ($entry.Contains('projects') -and ($entry['projects'] -isnot [string] -or -not $entry['projects'])) {
            throw "$where's projects isn't a path pattern."
        }

        if ($entry.Contains('narrow') -and -not $entry.Contains('projects')) {
            throw "$where narrows, and names no projects to narrow."
        }

        $select = $null

        if ($entry.Contains('select')) {
            if ($entry['select'] -isnot [System.Collections.IDictionary] -or @($entry['select'].Keys | Where-Object { $_ -cne 'script' }).Count -gt 0) {
                throw "$where's select isn't an object that names its script alone."
            }

            $select = Test-MapScript -Root $Root -Script $entry['select']['script'] -Where "$where's select command"
        }

        $narrow = [System.Collections.Generic.List[object]]::new()

        if ($entry.Contains('narrow')) {
            if ($entry['narrow'] -isnot [System.Collections.IList] -or $entry['narrow'].Count -eq 0) {
                throw "$where's narrow isn't a list of rules."
            }

            foreach ($rule in $entry['narrow']) {
                if ($rule -isnot [System.Collections.IDictionary] -or @($rule.Keys | Where-Object { $_ -cnotin 'from', 'to', 'uses' }).Count -gt 0 -or $rule['from'] -isnot [string] -or $rule['to'] -isnot [string] -or -not $rule['from'] -or -not $rule['to']) {
                    throw "$where has a narrowing rule that isn't from, to and uses."
                }

                $hasName = $rule['to'].Contains('{name}')

                if ($rule['to'].Contains('*') -or $rule['to'].StartsWith('/') -or $rule['to'].EndsWith('/') -or ($hasName -and -not $rule['from'].Contains('{name}')) -or ([regex]::Matches($rule['from'], '\{name\}').Count -gt 1) -or ([regex]::Matches($rule['to'], '\{name\}').Count -gt 1)) {
                    throw "$where narrows from $($rule['from']) to $($rule['to']), where to is a folder in the project, without *, and {name} stands for one folder's name, once on each side."
                }

                $uses = @{}

                if ($rule.Contains('uses')) {
                    if ($rule['uses'] -isnot [System.Collections.IDictionary] -or @($rule['uses'].Values | Where-Object { -not (Test-StringList -Value $_) }).Count -gt 0) {
                        throw "$where's uses, in its rule from $($rule['from']), isn't an object of names, each with a list of the names it uses."
                    }

                    foreach ($user in $rule['uses'].Keys) { $uses[$user] = @($rule['uses'][$user]) }
                }

                $toExpression = [regex]::new('^' + [regex]::Escape($rule['to']).Replace('\{name}', '(?<name>[^/]+)') + '/', [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)
                $narrow.Add([pscustomobject]@{ From = ConvertTo-PathExpression -Pattern $rule['from']; To = $rule['to']; ToExpression = $toExpression; Uses = $uses })
            }
        }

        $checks.Add([pscustomobject]@{
                Name          = $entry['name']
                Runs          = $runs
                Paths         = [regex[]] @(if ($entry.Contains('paths')) { $entry['paths'] | ForEach-Object { ConvertTo-PathExpression -Pattern $_ } })
                Projects      = if ($entry.Contains('projects')) { ConvertTo-PathExpression -Pattern $entry['projects'] } else { $null }
                ProjectsPattern = $entry['projects']
                Narrow        = $narrow.ToArray()
                Select        = $select
                Configuration = [string[]] @(if ($entry.Contains('configuration')) { $entry['configuration'] })
                Script        = $script
                Arguments     = $arguments
                Builds        = $entry.Contains('builds') -and $entry['builds']
                Definition    = ConvertTo-CanonicalJson -Value $entry
            })
    }

    $patterns = { param([string] $Property) [regex[]] @(if ($map.Contains($Property)) { $map[$Property] | ForEach-Object { ConvertTo-PathExpression -Pattern $_ } }) }

    [pscustomobject]@{
        EveryCheck    = & $patterns 'everyCheck'
        NoCheck       = & $patterns 'noCheck'
        Configuration = [string[]] @(if ($map.Contains('configuration')) { $map['configuration'] })
        Checks        = $checks.ToArray()
    }
}

# Each check's definition in a map's text, by its name, or nothing where the text isn't a map with a list of checks.
function Get-CheckDefinition {
    param([AllowEmptyString()] [string] $Text)

    try {
        $map = $Text | ConvertFrom-Json -AsHashtable
    }
    catch {
        return $null
    }

    if ($map -isnot [System.Collections.IDictionary] -or $map['checks'] -isnot [System.Collections.IList]) {
        return $null
    }

    $definitions = @{}

    foreach ($entry in $map['checks']) {
        if ($entry -is [System.Collections.IDictionary] -and $entry['name'] -is [string]) {
            $definitions[$entry['name']] = ConvertTo-CanonicalJson -Value $entry
        }
    }

    $definitions
}

# Runs git in the repository and returns its output's lines; fails where git fails, naming what it ran.
function Invoke-SetGit {
    param([Parameter(Mandatory)] [string] $Root, [Parameter(Mandatory)] [string[]] $Arguments, [string[]] $StandardInput)

    $call = @{ Path = $Root; Arguments = $Arguments }

    if ($PSBoundParameters.ContainsKey('StandardInput')) {
        $call.StandardInput = $StandardInput
    }

    $called = Invoke-GitCommand @call

    if ($called.Code -ne 0) {
        throw "git $($Arguments -join ' ') failed in $Root with exit code $($called.Code): $($called.Text)"
    }

    [string[]] @($called.Output | Where-Object { $_ })
}

# The repository a folder is in: the top of its git working tree, its main working tree, which holds the record of
# passes, and the commit checked out. Fails where the folder is in no git working tree or no commit is checked out.
function Get-SetRoot {
    param([Parameter(Mandatory)] [string] $Path)

    $resolved = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
    $read = Invoke-GitCommand -Path $resolved -Arguments 'rev-parse', '--show-toplevel', '--path-format=absolute', '--git-common-dir', '--verify', 'HEAD'

    if ($read.Code -ne 0 -or $read.Output.Count -ne 3) {
        throw "$resolved isn't in a git working tree with a commit checked out, so it has no change to work out: $($read.Text)"
    }

    [pscustomobject]@{
        Root   = [System.IO.Path]::GetFullPath($read.Output[0])
        Main   = Split-Path -Parent ([System.IO.Path]::GetFullPath($read.Output[1]))
        Commit = $read.Output[2]
    }
}

# The base a change runs from: -Base where it's given, or else the remote's dev, or its default branch where it has
# no dev. The remote is origin, or the repository's one remote. Returns the base's name and the merge base of -Commit,
# the commit checked out unless given, with it.
function Resolve-SetBase {
    param([Parameter(Mandatory)] [string] $Root, [string] $Base, [string] $Commit = 'HEAD')

    if (-not $Base) {
        $remotes = @(Invoke-SetGit -Root $Root -Arguments 'remote')
        $remote = if ($remotes -ccontains 'origin') { 'origin' } elseif ($remotes.Count -eq 1) { $remotes[0] } else { $null }

        if (-not $remote) {
            throw "$Root has $(if ($remotes.Count -eq 0) { 'no remote' } else { "the remotes $($remotes -join ', '), none of them origin" }), so the change has no default base. Give -Base."
        }

        $references = @{}
        foreach ($line in Invoke-SetGit -Root $Root -Arguments 'for-each-ref', '--format=%(refname)%09%(symref)', "refs/remotes/$remote/dev", "refs/remotes/$remote/HEAD") {
            $fields = $line.Split("`t")
            $references[$fields[0]] = $fields[1]
        }

        $Base = if ($references.ContainsKey("refs/remotes/$remote/dev")) {
            "$remote/dev"
        }
        elseif ($references["refs/remotes/$remote/HEAD"]) {
            $references["refs/remotes/$remote/HEAD"] -replace '^refs/remotes/', ''
        }
        else {
            throw "$remote has no dev, and git records no default branch for it, so the change has no default base. Give -Base, or record the default branch with git remote set-head $remote --auto."
        }
    }

    $mergeBase = Invoke-GitCommand -Path $Root -Arguments 'merge-base', $Commit, $Base

    if ($mergeBase.Code -ne 0) {
        if ((Invoke-GitCommand -Path $Root -Arguments 'rev-parse', '--verify', '--quiet', "$Base^{commit}").Code -ne 0) {
            throw "-Base names $Base, which isn't a commit in $Root."
        }

        throw "$(if ($Commit -ceq 'HEAD') { "The commit checked out in $Root" } else { "$Commit in $Root" }) and $Base share no history, so the change has no merge base to run from."
    }

    [pscustomobject]@{ Name = $Base; MergeBase = $mergeBase.Output -join '' }
}

# The change from a merge base to the working tree, and every path the working tree holds that git doesn't ignore,
# each with its git blob id: the index's for a file the working tree holds as the index does, and its content's
# otherwise. The change holds the files changed since the merge base, committed or not, and the files git doesn't track
# or ignore. Its state is a hash of the index, the status and the blobs it read.
function Get-SetChange {
    param([Parameter(Mandatory)] [string] $Root, [Parameter(Mandatory)] [string] $MergeBase)

    $content = [System.Collections.Generic.SortedDictionary[string, string]]::new([StringComparer]::Ordinal)

    $indexLines = @(Invoke-SetGit -Root $Root -Arguments 'ls-files', '--stage')

    foreach ($line in $indexLines) {
        $tab = $line.IndexOf("`t")
        $content[$line.Substring($tab + 1)] = $line.Split(' ')[1]
    }

    # The working tree's state against the index: Y, the second letter, is what changed in the working tree.
    $changed = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
    $hashed = [System.Collections.Generic.List[string]]::new()

    $statusLines = @(Invoke-SetGit -Root $Root -Arguments 'status', '--porcelain', '--untracked-files=all', '--no-renames')

    foreach ($line in $statusLines) {
        $file = $line.Substring(3)

        if ($line.StartsWith('??')) {
            if (-not $file.EndsWith('/')) { $hashed.Add($file); $null = $changed.Add($file) }
        }
        elseif ($line[1] -ceq 'D') {
            $null = $content.Remove($file)
        }
        elseif ($line[1] -cne ' ') {
            $hashed.Add($file)
        }
    }

    foreach ($file in Invoke-SetGit -Root $Root -Arguments 'diff', '--name-only', '--no-renames', $MergeBase, '--') {
        $null = $changed.Add($file)
    }

    if ($hashed.Count -gt 0) {
        $blobs = @(Invoke-SetGit -Root $Root -Arguments 'hash-object', '--stdin-paths' -StandardInput $hashed.ToArray())

        if ($blobs.Count -ne $hashed.Count) {
            throw "git hash-object gave $($blobs.Count) blob ids for the $($hashed.Count) files the working tree changed in $Root."
        }

        for ($index = 0; $index -lt $hashed.Count; $index++) {
            $content[$hashed[$index]] = $blobs[$index]
        }
    }

    # What the working tree held as the change was read: its index, its status and each changed file's blob, so a run
    # tells a tree that changed since from the one its inputs were hashed from.
    $blobLines = @(for ($index = 0; $index -lt $hashed.Count; $index++) { "$($hashed[$index]) $($content[$hashed[$index]])" })
    $stateText = "index`n$($indexLines -join "`n")`nstatus`n$($statusLines -join "`n")`nblobs`n$($blobLines -join "`n")`n"
    $state = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($stateText))).ToLowerInvariant()

    [pscustomobject]@{ Changed = [string[]] @($changed); Content = $content; State = $state }
}

# The .NET projects the repository holds, each with its folder and the projects it depends on through project
# references, directly or not, itself among them. A reference the tooling can't resolve, one through an MSBuild
# property or a wildcard, makes the project depend on every project.
function Get-SetProject {
    param([Parameter(Mandatory)] [string] $Root, [Parameter(Mandatory)] [System.Collections.IDictionary] $Content)

    $projects = [ordered]@{}

    foreach ($path in $Content.Keys) {
        if ([System.IO.Path]::GetExtension($path) -cin $projectExtensions) {
            $folder = $path.Substring(0, [Math]::Max($path.LastIndexOf('/'), 0))
            $projects[$path] = [pscustomobject]@{ Path = $path; Folder = $folder; Prefix = if ($folder) { "$folder/" } else { '' }; References = [System.Collections.Generic.List[string]]::new(); Unresolved = $false; Depends = $null }
        }
    }

    foreach ($project in $projects.Values) {
        try {
            $xml = [xml] [System.IO.File]::ReadAllText((Join-Path $Root $project.Path))
        }
        catch {
            throw "The project file $($project.Path) isn't XML, so its project references can't be read: $($_.Exception.Message)"
        }

        foreach ($reference in @($xml.SelectNodes('//*[local-name()="ProjectReference"]/@Include'))) {
            $include = $reference.Value.Trim()

            if ($include -match '[$@%*?]') {
                $project.Unresolved = $true
                continue
            }

            $segments = [System.Collections.Generic.List[string]]::new()
            foreach ($segment in @(($project.Prefix + $include.Replace('\', '/')) -split '/')) {
                if ($segment -ceq '..') { if ($segments.Count -gt 0) { $segments.RemoveAt($segments.Count - 1) } }
                elseif ($segment -and $segment -cne '.') { $segments.Add($segment) }
            }

            $resolved = $segments -join '/'

            if ($projects.Contains($resolved)) {
                $project.References.Add($resolved)
            }
        }
    }

    foreach ($project in $projects.Values) {
        if ($project.Unresolved) {
            $project.Depends = [System.Collections.Generic.HashSet[string]]::new([string[]] @($projects.Keys), [StringComparer]::Ordinal)
            continue
        }

        $depends = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $waiting = [System.Collections.Generic.Queue[string]]::new()
        $waiting.Enqueue($project.Path)

        while ($waiting.Count -gt 0) {
            $next = $waiting.Dequeue()

            if ($depends.Add($next)) {
                foreach ($reference in $projects[$next].References) { $waiting.Enqueue($reference) }
            }
        }

        $project.Depends = $depends
    }

    $projects
}

# The checks a map's checks make: a check that names projects makes one for each project it matches that no earlier
# check matched, named by its check and its project, and every other check makes one.
function Get-SetUnit {
    param([Parameter(Mandatory)] [object] $Map, [Parameter(Mandatory)] [System.Collections.IDictionary] $Projects)

    $taken = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $units = [System.Collections.Generic.List[object]]::new()

    foreach ($check in $Map.Checks) {
        if ($check.Projects) {
            $matched = @($Projects.Keys | Where-Object { $check.Projects.IsMatch($_) })

            if ($matched.Count -eq 0) {
                throw "The check map $checkMapPath's check $($check.Name) names the projects $($check.ProjectsPattern), and no project file the repository holds matches them."
            }

            foreach ($path in $matched) {
                if ($taken.Add($path)) {
                    $units.Add([pscustomobject]@{ Name = "$($check.Name): $([System.IO.Path]::GetFileNameWithoutExtension($path))"; Check = $check; Project = $Projects[$path] })
                }
            }
        }
        else {
            $units.Add([pscustomobject]@{ Name = $check.Name; Check = $check; Project = $null })
        }
    }

    $names = @($units | Group-Object -Property Name -CaseSensitive | Where-Object Count -gt 1)

    if ($names.Count -gt 0) {
        throw "The check map $checkMapPath makes the check $($names[0].Name) twice, by a check's name and a project's."
    }

    $units.ToArray()
}

# The names a narrowing rule's name reaches: the name itself, and each name that uses it, directly or not.
function Get-NarrowUser {
    param([Parameter(Mandatory)] [hashtable] $Uses, [Parameter(Mandatory)] [string] $Name)

    $reached = [System.Collections.Generic.List[string]]::new()
    $waiting = [System.Collections.Generic.Queue[string]]::new()
    $waiting.Enqueue($Name)

    while ($waiting.Count -gt 0) {
        $next = $waiting.Dequeue()

        if ($reached -ccontains $next) {
            continue
        }

        $reached.Add($next)
        foreach ($user in $Uses.Keys) { if ($Uses[$user] -ccontains $next) { $waiting.Enqueue($user) } }
    }

    $reached.ToArray()
}

# What one path reaches by the map's rules, apart from a select command's answer and a change to the map: Every, where
# everyCheck names it; Placed, where a check places it; and Reach, each check's name with $true where the path reaches
# it whole, or the set of the folders it's narrowed to. A check that runs always is in Reach where its paths name it,
# for its record. A path no check places, and noCheck doesn't name, reaches every check whole. A lock file a package
# version's change stands for, -StandIn, is placed whatever noCheck names.
function Get-PathReach {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [object] $Set, [switch] $StandIn)

    $reach = @{}
    $map = $Set.Map

    if (Test-PathMatch -Path $Path -Expressions $map.EveryCheck) {
        foreach ($unit in $Set.Units) { $reach[$unit.Name] = $true }
        return [pscustomobject]@{ Every = $true; Placed = $true; Unplaced = $false; Reach = $reach }
    }

    $placed = $false
    $owners = @(if ($Set.ProjectFolders.Count -gt 0) {
            $deepest = $Set.ProjectFolders | Where-Object { -not $_.Prefix -or $Path.StartsWith($_.Prefix, [StringComparison]::Ordinal) } | Select-Object -First 1
            if ($deepest) { $deepest.Projects }
        })

    if ($owners.Count -gt 0 -and $Set.NamesProjects) {
        $placed = $true
    }

    $noCheck = -not $StandIn -and (Test-PathMatch -Path $Path -Expressions $map.NoCheck)

    if ($Set.Selects -and -not $noCheck) {
        $placed = $true
    }

    foreach ($unit in $Set.Units) {
        $check = $unit.Check

        if (Test-PathMatch -Path $Path -Expressions $check.Paths) {
            $reach[$unit.Name] = $true

            if ($check.Runs -cne 'always') {
                $placed = $true
            }

            continue
        }

        if (-not $unit.Project -or @($owners | Where-Object { $unit.Project.Depends.Contains($_) }).Count -eq 0) {
            continue
        }

        $folders = $null
        $fromMatched = $false

        foreach ($rule in $check.Narrow) {
            $matched = $rule.From.Match($Path)

            if (-not $matched.Success) {
                continue
            }

            # A narrowing to a folder the project doesn't hold reaches the project whole.
            $fromMatched = $true
            $names = if ($matched.Groups['name'].Success) { Get-NarrowUser -Uses $rule.Uses -Name $matched.Groups['name'].Value } else { , $null }
            $folders = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)

            foreach ($name in $names) {
                $folder = if ($null -ne $name) { $rule.To.Replace('{name}', $name) } else { $rule.To }

                if (-not $Set.Folders.Contains("$($unit.Project.Prefix)$folder/")) {
                    $folders = $null
                    break
                }

                $null = $folders.Add($folder)
            }

            break
        }

        if (-not $fromMatched -and $Path.StartsWith($unit.Project.Prefix, [StringComparison]::Ordinal)) {
            $relative = $Path.Substring($unit.Project.Prefix.Length)

            foreach ($rule in $check.Narrow) {
                $matched = $rule.ToExpression.Match($relative)

                if ($matched.Success) {
                    $folders = [System.Collections.Generic.HashSet[string]]::new([string[]] @($matched.Value.TrimEnd('/')), [StringComparer]::Ordinal)
                    break
                }
            }
        }

        $reach[$unit.Name] = if ($folders) { $folders } else { $true }
    }

    if (-not $placed -and -not $noCheck) {
        foreach ($unit in $Set.Units) { $reach[$unit.Name] = $true }
        return [pscustomobject]@{ Every = $false; Placed = $false; Unplaced = $true; Reach = $reach }
    }

    [pscustomobject]@{ Every = $false; Placed = $placed; Unplaced = $false; Reach = $reach }
}

# An MSBuild file's XML with its versions set aside, and the versions it held, in the file's order: for
# Directory.Build.props, the text of each Version, VersionPrefix and VersionSuffix element of a PropertyGroup, and for
# Directory.Packages.props, each PackageVersion item's Version attribute, with the package its Include names. The line
# endings and the whitespace at the text's end are set aside too, a byte order mark with them. Nothing where the text
# isn't XML or holds a DTD.
function Get-VersionlessXml {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text, [Parameter(Mandatory)] [string] $Name)

    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $document = [System.Xml.XmlDocument]::new()
    $document.PreserveWhitespace = $true
    $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($Text.TrimStart([char] 0xFEFF).Replace("`r`n", "`n").TrimEnd()), $settings)

    try {
        $document.Load($reader)
    }
    catch [System.Xml.XmlException] {
        return $null
    }
    finally {
        $reader.Dispose()
    }

    $versions = [System.Collections.Generic.List[object]]::new()

    if ($Name -ceq 'Directory.Build.props') {
        foreach ($element in @($document.SelectNodes('//*[local-name()="PropertyGroup"]/*[(local-name()="Version" or local-name()="VersionPrefix" or local-name()="VersionSuffix") and not(*)]'))) {
            $versions.Add([pscustomobject]@{ Package = $null; Version = $element.InnerText })
            $element.InnerText = ''
        }
    }
    else {
        foreach ($item in @($document.SelectNodes('//*[local-name()="PackageVersion"][@Version]'))) {
            $versions.Add([pscustomobject]@{ Package = $item.GetAttribute('Include'); Version = $item.GetAttribute('Version') })
            $item.SetAttribute('Version', '')
        }
    }

    [pscustomobject]@{ Xml = $document.OuterXml; Versions = $versions.ToArray() }
}

# What a change to a file everyCheck names reaches where it changes versions alone, beside the checks whose paths name
# it: the lock files the repository holds that name a package whose version changed, and none for a product version's
# change. Nothing where the file isn't Directory.Build.props or Directory.Packages.props, where it's added or removed,
# where its change isn't one of versions alone, where a changed version's Include names something other than one
# package, or where a package's version changed and a project file, one whose extension ends in proj, has no lock file
# in its folder.
function Get-VersionChange {
    param(
        [Parameter(Mandatory)] [string] $Root,
        [Parameter(Mandatory)] [string] $MergeBase,
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Content
    )

    $name = $Path.Substring($Path.LastIndexOf('/') + 1)

    if ($name -cnotin $versionFileNames -or -not $Content.ContainsKey($Path) -or -not (Invoke-SetGit -Root $Root -Arguments 'ls-tree', '--name-only', $MergeBase, '--', $Path)) {
        return $null
    }

    $before = Invoke-GitCommand -Path $Root -Arguments 'show', "$($MergeBase):$Path"

    if ($before.Code -ne 0) {
        throw "git show $($MergeBase):$Path failed in $Root with exit code $($before.Code): $($before.Text)"
    }

    $old = Get-VersionlessXml -Text ($before.Output -join "`n") -Name $name
    $new = Get-VersionlessXml -Text ([System.IO.File]::ReadAllText((Join-Path $Root $Path))) -Name $name

    if (-not $old -or -not $new -or $old.Xml -cne $new.Xml) {
        return $null
    }

    $packages = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

    for ($index = 0; $index -lt $new.Versions.Count; $index++) {
        if ($old.Versions[$index].Version -cne $new.Versions[$index].Version -and $null -ne $new.Versions[$index].Package) {
            # MSBuild splits an Include at its semicolons, trims it, and expands its properties, items and wildcards.
            if ($new.Versions[$index].Package -cnotmatch '^[^\s;$@%*?]+$') {
                return $null
            }

            $null = $packages.Add($new.Versions[$index].Package)
        }
    }

    if ($packages.Count -eq 0) {
        return [pscustomobject]@{ LockFiles = [string[]] @() }
    }

    $lockFiles = @($Content.Keys | Where-Object { $_ -match '(^|/)packages(\.[^/]+)?\.lock\.json$' })

    foreach ($projectFile in @($Content.Keys | Where-Object { $_ -match '\.[^./]*proj$' })) {
        $prefix = $projectFile.Substring(0, $projectFile.LastIndexOf('/') + 1)
        $own = @("$($prefix)packages.lock.json", "$($prefix)packages.$([System.IO.Path]::GetFileNameWithoutExtension($projectFile)).lock.json")

        if (@($lockFiles | Where-Object { $_ -in $own }).Count -eq 0) {
            return $null
        }
    }

    $naming = [System.Collections.Generic.List[string]]::new()

    foreach ($lockFile in $lockFiles) {
        $lockText = [System.IO.File]::ReadAllText((Join-Path $Root $lockFile))

        try {
            $lock = $lockText | ConvertFrom-Json -AsHashtable
        }
        catch {
            throw "The lock file $lockFile isn't JSON, so the packages its project resolves can't be read: $($_.Exception.Message)"
        }

        $dependencies = if ($lock -is [System.Collections.IDictionary]) { $lock['dependencies'] }

        if ($dependencies -isnot [System.Collections.IDictionary]) {
            throw "The lock file $lockFile gives no dependencies, as NuGet writes them, so the packages its project resolves can't be read."
        }

        foreach ($framework in $dependencies.Keys) {
            if ($dependencies[$framework] -isnot [System.Collections.IDictionary]) {
                throw "The lock file $lockFile gives the dependencies of $framework as something other than an object, as NuGet writes them, so the packages its project resolves can't be read."
            }

            if (@($dependencies[$framework].Keys | Where-Object { $packages.Contains($_) }).Count -gt 0 -and -not $naming.Contains($lockFile)) {
                $naming.Add($lockFile)
            }
        }
    }

    [pscustomobject]@{ LockFiles = $naming.ToArray() }
}

# Runs a script of the check map, a check's or its select command, given as its path, or a configuration command, given
# as a block, in a session state of its own linked to the global scope, with the parameters given. A module the script
# imports lands there: imported into this module's session state, the tooling's own manifest would import into a module
# it holds, and the second such import overflows the stack. The script runs as it would in this module's: in strict
# mode, without -WhatIf, and with the error, warning, verbose, information and debug preferences its caller set, or the
# variables -Variable gives, and with no variable of this code's.
function Invoke-MapScript {
    param(
        [Parameter(Mandatory)] [object] $Command,
        [System.Collections.IDictionary] $Parameter = @{},
        [System.Collections.IDictionary] $Variable = @{}
    )

    $state = [psmoduleinfo]::new($true)
    . $state { Set-StrictMode -Version Latest }
    $state.SessionState.PSVariable.Set('WhatIfPreference', $false)

    foreach ($name in 'ErrorActionPreference', 'WarningPreference', 'VerbosePreference', 'InformationPreference', 'DebugPreference') {
        $state.SessionState.PSVariable.Set($name, (Get-Variable -Name $name -ValueOnly))
    }

    foreach ($name in $Variable.Keys) {
        $state.SessionState.PSVariable.Set($name, $Variable[$name])
    }

    & $state $Command @Parameter
}

# Runs one of the map's configuration commands as PowerShell in the repository's root, as the map's configuration
# rule sets out, and returns its output. Throws, naming the command, where it throws.
function Invoke-ConfigurationCommand {
    param([Parameter(Mandatory)] [string] $Root, [Parameter(Mandatory)] [string] $Command)

    Push-Location -LiteralPath $Root

    try {
        $output = Invoke-MapScript ([scriptblock]::Create($Command)) -Variable @{ ErrorActionPreference = 'Stop'; PSNativeCommandUseErrorActionPreference = $false }

        (@($output | ForEach-Object { "$_" }) -join "`n").Trim()
    }
    catch {
        throw "The configuration command '$Command' failed: $($_.Exception.Message)"
    }
    finally {
        Pop-Location
    }
}

# The configuration every check shares, as lines: the machine's, the release's, and the output of each configuration
# command the map names for every check.
function Get-MapConfiguration {
    param([Parameter(Mandatory)] [string] $Root, [Parameter(Mandatory)] [object] $Map)

    $information = [System.Runtime.InteropServices.RuntimeInformation]
    "system: $($information::OSDescription) $($information::OSArchitecture)"
    "powershell: $($PSVersionTable.PSVersion)"
    "dev-workflows: $moduleRelease"
    "culture: $([cultureinfo]::CurrentCulture.Name)"
    "time zone: $([TimeZoneInfo]::Local.Id)"

    foreach ($command in $Map.Configuration) {
        "command $command`: $(Invoke-ConfigurationCommand -Root $Root -Command $command)"
    }
}

# A check's configuration, as lines: what every check shares, the check's definition, and the output of each of its
# own configuration commands.
function Get-CheckConfiguration {
    param([Parameter(Mandatory)] [string] $Root, [Parameter(Mandatory)] [string[]] $Shared, [Parameter(Mandatory)] [object] $Check)

    $Shared
    "check: $($Check.Definition)"

    foreach ($command in $Check.Configuration) {
        "check command $command`: $(Invoke-ConfigurationCommand -Root $Root -Command $command)"
    }
}

# The SHA-256 hash of a configuration and inputs: each input path with its blob id, sorted, and a selected item's digest.
function Get-InputHash {
    param(
        [Parameter(Mandatory)] [string[]] $Configuration,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Inputs,
        [string] $Digest
    )

    $sorted = [string[]] @($Inputs)
    [Array]::Sort($sorted, [StringComparer]::Ordinal)
    $text = "configuration`n$($Configuration -join "`n")`ninputs`n$($sorted -join "`n")$(if ($Digest) { "`ndigest $Digest" })`n"
    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
}

# The passes a record holds, one a line: the hash, the check, its folder or selected item, empty for a check run
# whole, the commit and the time, separated by tabs. A last line not yet ended, which a run is writing, isn't read.
# Throws, naming the line, where a line isn't a pass.
function Read-PassRecord {
    param([Parameter(Mandatory)] [string] $File)

    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) {
        return
    }

    $stream = [System.IO.FileStream]::new($File, 'Open', 'Read', [System.IO.FileShare] 'ReadWrite, Delete')

    try {
        $text = [System.IO.StreamReader]::new($stream, [System.Text.UTF8Encoding]::new($false)).ReadToEnd()
    }
    finally {
        $stream.Dispose()
    }

    $lines = @($text -split "`n" | Select-Object -SkipLast 1)
    $number = 0

    foreach ($line in $lines) {
        $number++
        $fields = $line.Split("`t")
        $time = [datetimeoffset]::MinValue

        if ($fields.Count -ne 5 -or $fields[0] -notmatch '^[0-9a-f]{64}$' -or -not $fields[1] -or $fields[3] -notmatch '^[0-9a-f]{40,64}$' -or -not [datetimeoffset]::TryParse($fields[4], [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref] $time)) {
            throw "Line $number of the record of passes $File isn't a pass: the hash, the check, its item, the commit and the time. Removing the file releases every pass."
        }

        [pscustomobject]@{ Hash = $fields[0]; Check = $fields[1]; Item = $fields[2]; Commit = $fields[3]; Time = $time }
    }
}

# Adds passes to the record under its lock, and releases each pass older than 14 days as it writes.
function Add-PassRecord {
    param([Parameter(Mandatory)] [string] $File, [Parameter(Mandatory)] [object[]] $Passes)

    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $File)
    $lockFile = "$File.lock"
    $deadline = [datetime]::UtcNow + $recordLockWait
    $lock = $null

    while (-not $lock) {
        try {
            $lock = [System.IO.FileStream]::new($lockFile, 'OpenOrCreate', 'ReadWrite', 'None')
        }
        catch [System.IO.IOException] {
            if ([datetime]::UtcNow -gt $deadline) {
                throw "Another run held the lock on the record of passes $File for $($recordLockWait.TotalMinutes) minute, so the passes weren't recorded."
            }

            Start-Sleep -Milliseconds 100
        }
    }

    try {
        $format = { param($Pass) "$($Pass.Hash)`t$($Pass.Check)`t$($Pass.Item)`t$($Pass.Commit)`t$($Pass.Time.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture))`n" }
        $held = @(Read-PassRecord -File $File)
        $released = [datetimeoffset]::UtcNow - $passLifetime
        $kept = @($held | Where-Object { $_.Time -ge $released })
        $added = (@($Passes | ForEach-Object { & $format $_ }) -join '')

        if ($kept.Count -lt $held.Count) {
            # The record is written whole beside itself and moved into place, so a run reading it never reads it in part.
            $written = "$File.$([guid]::NewGuid().ToString('N'))"
            [System.IO.File]::WriteAllText($written, (@($kept | ForEach-Object { & $format $_ }) -join '') + $added)
            Move-FileIntoPlace -Source $written -Destination $File
        }
        else {
            [System.IO.File]::AppendAllText($File, $added)
        }
    }
    finally {
        $lock.Dispose()
    }
}

# Runs a check's select command in the repository's root with the paths given, and reads the JSON it prints. Throws,
# naming the command, where it fails or prints anything else.
function Invoke-SelectCommand {
    param([Parameter(Mandatory)] [string] $Root, [Parameter(Mandatory)] [object] $Check, [Parameter(Mandatory)] [string[]] $Path)

    $name = "The check $($Check.Name)'s select command $($Check.Select)"
    Push-Location -LiteralPath $Root

    try {
        $global:LASTEXITCODE = 0
        $printed = @(Invoke-MapScript (Join-Path $Root $Check.Select) -Parameter @{ Path = $Path } | ForEach-Object { "$_" })
        $code = $global:LASTEXITCODE
    }
    catch {
        throw "$name failed: $($_.Exception.Message)"
    }
    finally {
        Pop-Location
    }

    if ($code -ne 0) {
        throw "$name failed with exit code $code."
    }

    $text = $printed -join "`n"

    try {
        $answer = $text | ConvertFrom-Json -AsHashtable
    }
    catch {
        $answer = $null
    }

    $isList = { param($Value) $Value -is [System.Collections.IList] -and @($Value | Where-Object { $_ -isnot [string] -or $_ -notmatch '^[^\p{C}]+$' }).Count -eq 0 }

    if ($answer -isnot [System.Collections.IDictionary] -or @($answer.Keys | Where-Object { $_ -cnotin 'selection', 'whole', 'count', 'inputs' }).Count -gt 0 -or
        -not (& $isList $answer['selection']) -or $answer['whole'] -isnot [bool] -or ($answer['count'] -isnot [long] -and $answer['count'] -isnot [int]) -or $answer['count'] -lt 0 -or
        ($answer.Contains('inputs') -and ($answer['inputs'] -isnot [System.Collections.IDictionary] -or @($answer['inputs'].Values | Where-Object { $_ -isnot [string] -or -not $_ }).Count -gt 0))) {
        throw "$name printed something other than its JSON, the selection, whole, the count and the inputs where it gives them: $text"
    }

    $inputs = @{}
    if ($answer.Contains('inputs')) { foreach ($item in $answer['inputs'].Keys) { $inputs[$item] = $answer['inputs'][$item] } }
    $missing = @($answer['selection'] | Where-Object { $answer.Contains('inputs') -and -not $inputs.ContainsKey($_) })

    if ($missing.Count -gt 0) {
        throw "$name gave inputs, and none for $($missing -join ', '), which it selected."
    }

    $selection = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $answer['selection']) { if (-not $selection.Contains($item)) { $selection.Add($item) } }

    [pscustomobject]@{ Selection = $selection.ToArray(); Whole = $answer['whole']; Count = [int] $answer['count']; Inputs = $inputs; HasInputs = $answer.Contains('inputs') }
}

# Works out a change's affected set, as Get-AffectedSet sets out, and returns it with what a run needs to record its
# passes: each check's items with their inputs' hashes. -Builds holds every check that builds, whole, whatever the change
# reaches, and no other.
function Resolve-AffectedSet {
    param([Parameter(Mandatory)] [string] $Path, [string] $Base, [switch] $Builds)

    $repository = Get-SetRoot -Path $Path
    $root = $repository.Root
    $commit = $repository.Commit
    $map = Read-CheckMap -Root $root
    $resolvedBase = Resolve-SetBase -Root $root -Base $Base
    $change = Get-SetChange -Root $root -MergeBase $resolvedBase.MergeBase
    $changed = $change.Changed
    $content = $change.Content
    $projects = Get-SetProject -Root $root -Content $content
    $units = @(Get-SetUnit -Map $map -Projects $projects)

    # Each folder the repository holds, as a prefix, and each project's folder, deepest first, so a path belongs to the
    # project whose folder holds it most deeply.
    $folders = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($file in $content.Keys) {
        $at = $file.LastIndexOf('/')
        while ($at -gt 0) { $null = $folders.Add($file.Substring(0, $at + 1)); $at = $file.LastIndexOf('/', $at - 1) }
    }

    $projectFolders = @($projects.Values | Group-Object -Property Prefix -CaseSensitive | Sort-Object -Property { $_.Name.Length } -Descending | ForEach-Object { [pscustomobject]@{ Prefix = $_.Name; Projects = @($_.Group | ForEach-Object Path) } })
    $set = [pscustomobject]@{
        Map            = $map
        Units          = $units
        Folders        = $folders
        ProjectFolders = $projectFolders
        NamesProjects  = @($map.Checks | Where-Object { $_.Projects }).Count -gt 0
        Selects        = @($map.Checks | Where-Object { $_.Select }).Count -gt 0
    }

    # What the change reaches, each check by its name: Whole, or the folders it's narrowed to, and the paths that
    # reached it.
    $reached = @{}
    foreach ($unit in $units) { $reached[$unit.Name] = [pscustomobject]@{ Whole = $false; Folders = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal); Paths = [System.Collections.Generic.List[string]]::new() } }
    $given = [System.Collections.Generic.List[string]]::new()
    # The changed path each lock file a version-only change gives stands for, by the lock file.
    $standsFor = @{}

    foreach ($changedPath in $changed) {
        if ($changedPath -ceq $checkMapPath) {
            continue
        }

        # A change of versions alone to Directory.Build.props or Directory.Packages.props reaches the checks whose paths
        # name the file, and a package version's change also what the lock files that name the package reach.
        $versionChange = if (Test-PathMatch -Path $changedPath -Expressions $map.EveryCheck) { Get-VersionChange -Root $root -MergeBase $resolvedBase.MergeBase -Path $changedPath -Content $content }
        $reaches = if ($versionChange) {
            @(foreach ($unit in $units) { if (Test-PathMatch -Path $changedPath -Expressions $unit.Check.Paths) { [pscustomobject]@{ Path = $changedPath; Reach = @{ $unit.Name = $true } } } })
            @(foreach ($lockFile in $versionChange.LockFiles) { if ($changed -cnotcontains $lockFile) { $standsFor[$lockFile] = $changedPath }; [pscustomobject]@{ Path = $lockFile; Reach = (Get-PathReach -Path $lockFile -Set $set -StandIn).Reach } })
        }
        else {
            [pscustomobject]@{ Path = $changedPath; Reach = (Get-PathReach -Path $changedPath -Set $set).Reach }
        }

        foreach ($reach in $reaches) {
            foreach ($unitName in $reach.Reach.Keys) {
                $value = $reach.Reach[$unitName]
                $entry = $reached[$unitName]
                if (-not $entry.Paths.Contains($changedPath)) { $entry.Paths.Add($changedPath) }
                if ($value -is [bool]) { $entry.Whole = $true } else { foreach ($folder in $value) { $null = $entry.Folders.Add($folder) } }
            }

            # A select command is given a changed path noCheck doesn't name, or each lock file a version-only change stands
            # for, whatever noCheck names.
            $isGiven = if ($versionChange) { $reach.Path -cne $changedPath } else { -not (Test-PathMatch -Path $changedPath -Expressions $map.NoCheck) }

            if ($set.Selects -and $isGiven -and -not $given.Contains($reach.Path)) {
                $given.Add($reach.Path)
            }
        }
    }

    # A change to the map reaches each check whose own definition it changes, whole.
    if ($changed -ccontains $checkMapPath) {
        $baseMap = Invoke-GitCommand -Path $root -Arguments 'show', "$($resolvedBase.MergeBase):$checkMapPath"
        $before = if ($baseMap.Code -eq 0) { Get-CheckDefinition -Text ($baseMap.Output -join "`n") } else { $null }

        foreach ($unit in $units) {
            if (-not $before -or -not $before.ContainsKey($unit.Check.Name) -or $before[$unit.Check.Name] -cne $unit.Check.Definition) {
                $reached[$unit.Name].Whole = $true
                $reached[$unit.Name].Paths.Add($checkMapPath)
            }
        }
    }

    # What each path the repository holds reaches, for each check's inputs.
    $everyInputs = [System.Collections.Generic.List[string]]::new()
    $unitInputs = @{}
    foreach ($unit in $units) { $unitInputs[$unit.Name] = [pscustomobject]@{ Whole = [System.Collections.Generic.List[string]]::new(); Folders = @{} } }

    foreach ($file in $content.Keys) {
        $line = "$file`t$($content[$file])"
        $pathReach = Get-PathReach -Path $file -Set $set

        if ($pathReach.Every) {
            $everyInputs.Add($line)
        }

        foreach ($unitName in $pathReach.Reach.Keys) {
            $value = $pathReach.Reach[$unitName]
            $inputs = $unitInputs[$unitName]

            if ($value -is [bool]) {
                $inputs.Whole.Add($line)
            }
            else {
                foreach ($folder in $value) {
                    if (-not $inputs.Folders.ContainsKey($folder)) { $inputs.Folders[$folder] = [System.Collections.Generic.List[string]]::new() }
                    $inputs.Folders[$folder].Add($line)
                }
            }
        }
    }

    $everyLine = @($content.Keys | ForEach-Object { "$_`t$($content[$_])" })
    $record = Join-Path $repository.Main @passRecordPath
    $passes = @{}
    foreach ($pass in @(Read-PassRecord -File $record)) { $passes["$($pass.Hash)`t$($pass.Check)`t$($pass.Item)"] = $pass }
    $shared = $null
    $checks = [System.Collections.Generic.List[object]]::new()

    foreach ($unit in $units) {
        $check = $unit.Check
        $entry = $reached[$unit.Name]
        $selection = $null
        $count = $null
        $answer = $null

        if ($Builds) {
            if (-not $check.Builds) { continue }
            $entry.Whole = $true
        }

        $isReached = $entry.Whole -or $entry.Folders.Count -gt 0

        if ($check.Select -and -not $entry.Whole -and $given.Count -gt 0) {
            $answer = Invoke-SelectCommand -Root $root -Check $check -Path $given.ToArray()

            if ($answer.Whole -or $answer.Selection.Count -gt 0) {
                $isReached = $true
                foreach ($givenPath in $given) { $shown = if ($standsFor.ContainsKey($givenPath)) { $standsFor[$givenPath] } else { $givenPath }; if (-not $entry.Paths.Contains($shown)) { $entry.Paths.Add($shown) } }
            }

            $entry.Whole = $answer.Whole
        }

        # A check that builds stays in the set, whole, where the change doesn't reach it, so it runs where a check
        # after it runs and reads what it builds.
        $isUnreached = $false

        if ($check.Runs -cne 'always' -and -not $isReached) {
            if (-not $check.Builds -or $check.Runs -ceq 'ci') { continue }
            $isUnreached = $true
            $entry.Whole = $true
        }

        if ($check.Runs -ceq 'always' -or $entry.Whole) {
            $whole = $true
            if ($answer) { $count = $answer.Count }
        }
        elseif ($answer) {
            $whole = $false
            $selection = $answer.Selection
            $count = $answer.Count
        }
        else {
            $whole = $false
            $selection = [string[]] @($entry.Folders)
            $count = $selection.Count
        }

        # A check that runs in CI is never run on the machine, so it has no items to record.
        if ($check.Runs -ceq 'ci') {
            $checks.Add([pscustomobject]@{ Unit = $unit; Whole = $whole; Selection = $selection; Count = $count; Paths = $entry.Paths.ToArray(); Items = @(); Configuration = $null; Unreached = $false })
            continue
        }

        if ($null -eq $shared) {
            $shared = [string[]] @(Get-MapConfiguration -Root $root -Map $map)
        }

        $configuration = [string[]] @(Get-CheckConfiguration -Root $root -Shared $shared -Check $check)

        # The check's items: the whole check, and each folder or selected item it can be recorded for. A narrowed folder
        # reads the paths that reach its project whole, and those narrowed to it; a selected item reads its digest and
        # the paths everyCheck names, or every path where its command gave no digest.
        $items = [System.Collections.Generic.List[object]]::new()
        $wholeInputs = if ($check.Select) { $everyLine } else { @($unitInputs[$unit.Name].Whole) + @($unitInputs[$unit.Name].Folders.Values | ForEach-Object { $_ }) | Sort-Object -Unique -CaseSensitive }
        $items.Add([pscustomobject]@{ Entry = ''; Inputs = [string[]] @($wholeInputs); Digest = $null })

        if ($unit.Project -and $check.Narrow.Count -gt 0) {
            $projectFolders = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)

            foreach ($folder in $folders) {
                if ($folder.StartsWith($unit.Project.Prefix, [StringComparison]::Ordinal)) {
                    $relative = $folder.Substring($unit.Project.Prefix.Length)
                    foreach ($rule in $check.Narrow) { $matched = $rule.ToExpression.Match($relative); if ($matched.Success) { $null = $projectFolders.Add($matched.Value.TrimEnd('/')) } }
                }
            }

            foreach ($folder in @($selection) + @($projectFolders) | Where-Object { $_ } | Sort-Object -Unique -CaseSensitive) {
                $narrowed = if ($unitInputs[$unit.Name].Folders.ContainsKey($folder)) { @($unitInputs[$unit.Name].Folders[$folder]) } else { @() }
                $items.Add([pscustomobject]@{ Entry = $folder; Inputs = [string[]] @(@($unitInputs[$unit.Name].Whole) + $narrowed); Digest = $null })
            }
        }
        elseif ($answer) {
            foreach ($item in @(@($answer.Selection) + @($answer.Inputs.Keys) | Sort-Object -Unique -CaseSensitive)) {
                $items.Add([pscustomobject]@{ Entry = $item; Inputs = [string[]] @(if ($answer.HasInputs) { $everyInputs } else { $everyLine }); Digest = if ($answer.HasInputs) { $answer.Inputs[$item] } else { $null } })
            }
        }

        foreach ($item in $items) {
            $item | Add-Member -NotePropertyName Hash -NotePropertyValue (Get-InputHash -Configuration $configuration -Inputs $item.Inputs -Digest $item.Digest)
            $item | Add-Member -NotePropertyName Pass -NotePropertyValue $passes["$($item.Hash)`t$($unit.Name)`t$($item.Entry)"]
        }

        $checks.Add([pscustomobject]@{ Unit = $unit; Whole = $whole; Selection = $selection; Count = $count; Paths = $entry.Paths.ToArray(); Items = $items.ToArray(); Configuration = $configuration; Unreached = $isUnreached })
    }

    [pscustomobject]@{
        Root      = $root
        Base      = $resolvedBase.Name
        MergeBase = $resolvedBase.MergeBase
        Commit    = $commit
        State     = $change.State
        Content   = $change.Content
        Paths     = [string[]] $changed
        Map       = $map
        Record    = $record
        Checks    = $checks.ToArray()
    }
}

# The passes that cover a check of the affected set: the whole check's, or each item's of its selection, where every
# item has one. Nothing where a check has no items, as one that runs in CI, or where any item it runs has none.
function Get-CoveringPass {
    param([Parameter(Mandatory)] [object] $Check)

    if ($Check.Items.Count -eq 0) {
        return @()
    }

    $whole = @($Check.Items | Where-Object { $_.Entry -ceq '' -and $_.Pass })

    if ($whole.Count -gt 0) {
        return $whole
    }

    if ($Check.Whole) {
        return @()
    }

    @($Check.Items | Where-Object { $Check.Selection -ccontains $_.Entry -and $_.Pass })
}

# The public view of a check of the affected set.
function ConvertTo-AffectedCheck {
    param([Parameter(Mandatory)] [object] $Check)

    $definition = $Check.Unit.Check
    $passes = @(Get-CoveringPass -Check $Check | ForEach-Object { [pscustomobject]@{ Item = if ($_.Entry) { $_.Entry } else { $null }; Commit = $_.Pass.Commit; Time = $_.Pass.Time } })

    [pscustomobject]@{
        Name      = $Check.Unit.Name
        Runs      = $definition.Runs
        Script    = $definition.Script
        Arguments = $definition.Arguments
        Project   = if ($Check.Unit.Project) { $Check.Unit.Project.Path } else { $null }
        Whole     = $Check.Whole
        Selection = $Check.Selection
        Count     = $Check.Count
        Paths     = $Check.Paths
        Passes    = $passes
    }
}

# Runs the checks given, each with its selection, as one heavy run, in their order: it stops at the first that fails,
# naming it, records each that passes, and marks its outcome passed.
function Invoke-SetRun {
    param([Parameter(Mandatory)] [object] $Set, [Parameter(Mandatory)] [object[]] $Runs, [Parameter(Mandatory)] [System.Collections.IDictionary] $Outcomes)

    Invoke-HeavyRun {
        foreach ($run in $Runs) {
            $check = $run.Check
            $name = $check.Unit.Name
            $definition = $check.Unit.Check
            $arguments = [ordered]@{}
            foreach ($argument in $definition.Arguments.Keys) { $arguments[$argument] = $definition.Arguments[$argument] }
            if ($check.Unit.Project) { $arguments['Project'] = $check.Unit.Project.Path }
            if ($null -ne $run.Selection) { $arguments['Selection'] = $run.Selection }
            Write-Host "$name runs$(if ($null -ne $run.Selection) { " for $($run.Selection -join ', ')" })."
            Push-Location -LiteralPath $Set.Root

            try {
                $global:LASTEXITCODE = 0
                Invoke-MapScript (Join-Path $Set.Root $definition.Script) -Parameter $arguments | Out-Host
                $code = $global:LASTEXITCODE
            }
            catch {
                throw "The affected set stopped at $name, whose script $($definition.Script) failed: $($_.Exception.Message)"
            }
            finally {
                Pop-Location
            }

            if ($code -ne 0) {
                throw "The affected set stopped at $name, whose script $($definition.Script) ended with exit code $code."
            }

            # A pass describes the tree its inputs were hashed from, so a tree that changed while the check ran records
            # none.
            $now = (Get-SetRoot -Path $Set.Root).Commit
            $after = Get-SetChange -Root $Set.Root -MergeBase $Set.MergeBase

            if ($now -cne $Set.Commit -or $after.State -cne $Set.State) {
                $files = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
                foreach ($file in @($Set.Content.Keys) + @($after.Content.Keys)) { $null = $files.Add($file) }
                $moved = @($files | Where-Object { -not $Set.Content.ContainsKey($_) -or -not $after.Content.ContainsKey($_) -or $Set.Content[$_] -cne $after.Content[$_] })
                $what = if ($now -cne $Set.Commit) { "the commit $($Set.Root) holds moved from $($Set.Commit) to $now" } elseif ($moved.Count -gt 0) { "$($moved -join ', ') changed in $($Set.Root)" } else { "the index of $($Set.Root) changed" }
                throw "The affected set stopped at $name, since $what while it ran, so its pass isn't recorded: have each check write only what git ignores, and run the set again on a tree nothing else changes while it runs."
            }

            $Outcomes[$name] = [pscustomobject]@{ Name = $name; Outcome = 'passed'; Selection = $run.Selection }

            # The configuration is read again once the check passes, so a check that fetched what it ran on records it.
            $configuration = [string[]] @(Get-CheckConfiguration -Root $Set.Root -Shared @(Get-MapConfiguration -Root $Set.Root -Map $Set.Map) -Check $definition)
            $ran = @($check.Items | Where-Object { $null -eq $run.Selection -or $run.Selection -ccontains $_.Entry })
            $time = [datetimeoffset]::UtcNow
            $passes = @($ran | ForEach-Object { [pscustomobject]@{ Hash = Get-InputHash -Configuration $configuration -Inputs $_.Inputs -Digest $_.Digest; Check = $name; Item = $_.Entry; Commit = $Set.Commit; Time = $time } })

            if ($passes.Count -gt 0) {
                Add-PassRecord -File $Set.Record -Passes $passes
            }
        }
    }
}

# Each check that builds, run whole, by its name: the hash of its inputs at what a working tree holds, and whether a
# recorded pass covers them.
function Get-BuildInput {
    param([Parameter(Mandatory)] [string] $Path)

    $inputs = [ordered]@{}

    foreach ($check in (Resolve-AffectedSet -Path $Path -Base HEAD -Builds).Checks) {
        $whole = @($check.Items | Where-Object { $_.Entry -ceq '' })[0]
        $inputs[$check.Unit.Name] = [pscustomobject]@{ Hash = $whole.Hash; Covered = $null -ne $whole.Pass }
    }

    $inputs
}

# Runs each check that builds whose name is given, whole, at what a working tree holds, as one heavy run, and records
# each pass.
function Invoke-BuildCheck {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string[]] $Name)

    $set = Resolve-AffectedSet -Path $Path -Base HEAD -Builds
    $runs = @($set.Checks | Where-Object { $Name -ccontains $_.Unit.Name } | ForEach-Object { [pscustomobject]@{ Check = $_; Selection = $null } })

    if ($runs.Count -gt 0) {
        Invoke-SetRun -Set $set -Runs $runs -Outcomes ([ordered]@{})
    }
}

# The hash a record of a review or a walk keeps for one path at its content: its blob id, or - where the change
# removes it.
function Get-ReviewHash {
    param([Parameter(Mandatory)] [string] $Kind, [Parameter(Mandatory)] [string] $File, [Parameter(Mandatory)] [string] $Content)

    $text = "review`n$Kind`n$File`n$Content`n"
    [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
}

# The paths of a change, from the merge base of a commit and a base to that commit, each with the hash of the content
# the commit gives it for a kind of review, and the commit and the record of passes. The commit is the one checked out
# unless given.
function Get-ReviewedChange {
    param([Parameter(Mandatory)] [string] $Path, [string] $Base, [string] $Commit = 'HEAD', [Parameter(Mandatory)] [string] $Kind)

    $repository = Get-SetRoot -Path $Path
    $read = Invoke-GitCommand -Path $repository.Root -Arguments 'rev-parse', '--verify', '--quiet', "$Commit^{commit}"

    if ($read.Code -ne 0) {
        throw "-Commit names $Commit, which isn't a commit in $($repository.Root)."
    }

    $reviewed = $read.Text
    $resolvedBase = Resolve-SetBase -Root $repository.Root -Base $Base -Commit $reviewed
    $content = @{}

    foreach ($line in Invoke-SetGit -Root $repository.Root -Arguments 'ls-tree', '-r', $reviewed) {
        $tab = $line.IndexOf("`t")
        $content[$line.Substring($tab + 1)] = $line.Substring(0, $tab).Split(' ')[2]
    }

    $files = @(foreach ($file in Invoke-SetGit -Root $repository.Root -Arguments 'diff', '--name-only', '--no-renames', $resolvedBase.MergeBase, $reviewed, '--') {
            if ($file -match '[\t\r\n]') {
                throw "The change's path '$file' holds a tab or a line break, which the record of reviews can't hold."
            }

            $blob = if ($content.ContainsKey($file)) { $content[$file] } else { '-' }
            [pscustomobject]@{ File = $file; Hash = Get-ReviewHash -Kind $Kind -File $file -Content $blob }
        })

    [pscustomobject]@{ Files = $files; Commit = $reviewed; Record = Join-Path $repository.Main @passRecordPath }
}

# The paths of a change, from the merge base of a commit and a base to that commit, that no record of the kind given
# covers at the content the commit gives them. The commit is the one checked out unless given.
function Get-UnreviewedPath {
    param([Parameter(Mandatory)] [string] $Path, [string] $Base, [string] $Commit = 'HEAD', [Parameter(Mandatory)] [ValidateSet('Review', 'Walk')] [string] $Kind)

    $change = Get-ReviewedChange -Path $Path -Base $Base -Commit $Commit -Kind $Kind
    $recorded = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($pass in @(Read-PassRecord -File $change.Record)) { $null = $recorded.Add("$($pass.Hash)`t$($pass.Check)`t$($pass.Item)") }
    @($change.Files | Where-Object { -not $recorded.Contains("$($_.Hash)`t$Kind`t$($_.File)") } | ForEach-Object { $_.File })
}

function Get-AffectedSet {
    <#
    .SYNOPSIS
    Works out a change's affected set from the project's check map: the checks that run always, and the checks the
    change reaches, each with its selection.

    .DESCRIPTION
    Reads the check map, .config/checks.json, and refuses it, naming what's wrong, where it's malformed, names a
    property it doesn't take, or names a script the repository doesn't hold. The change runs from the merge base of
    the commit checked out and -Base to the working tree: the files changed since, those not committed and those git
    doesn't ignore. What each path reaches follows the rules of the affected set's design, docs/proposals/affected-set-design.md:
    everyCheck, a check's paths, a .NET project's references and its narrowing, a select command, noCheck, a path no
    check places, a change of versions alone to Directory.Build.props or Directory.Packages.props, and a change to the
    map itself.

    It returns the base and the merge base, the changed paths, and the checks the run would hold, in the map's order,
    with each check that runs in CI the change reaches. Each check gives its name, how it runs, always, reached or ci,
    its script and arguments, its project where it has one, Whole or its selection, its count, the changed paths that
    reached it, and the recorded passes that cover it. A check that runs ci is one the machine never runs, left to the
    nightly run and the candidate.

    It changes nothing. It runs only the select and configuration commands the map names, and reads the record of
    passes in the main working tree's .sandbox/gate/check-passes.txt.

    .PARAMETER Path
    A folder of the repository; the current one unless given.

    .PARAMETER Base
    The branch or commit the change runs from, through its merge base with the commit checked out. By default the
    remote's dev, origin's or the repository's one remote's, or its default branch where it has no dev. An agent gives
    its integration branch, for its own changes alone.

    .PARAMETER Json
    Prints the affected set as JSON, in place of returning it.

    .EXAMPLE
    Get-AffectedSet

    .EXAMPLE
    Get-AffectedSet -Base integration/rc-5 -Json
    #>
    [CmdletBinding()]
    param(
        [string] $Path = (Get-Location).Path,
        [string] $Base,
        [switch] $Json
    )

    $set = Resolve-AffectedSet -Path $Path -Base $Base
    $result = [pscustomobject]@{
        Base      = $set.Base
        MergeBase = $set.MergeBase
        Paths     = $set.Paths
        Checks    = @($set.Checks | Where-Object { -not $_.Unreached } | ForEach-Object { ConvertTo-AffectedCheck -Check $_ })
    }

    if ($Json) {
        ConvertTo-Json -InputObject $result -Depth 6
    }
    else {
        $result
    }
}

function Invoke-AffectedSet {
    <#
    .SYNOPSIS
    Runs a change's affected set, as Get-AffectedSet works it out: the checks that run always, and the checks the
    change reaches, each with its selection, in the map's order.

    .DESCRIPTION
    Each check runs its script from the check map, in this PowerShell, in a session state of its own linked to the
    global scope, from the repository's root, with the map's arguments, and -Project and -Selection where it has them:
    a narrowed check's folders, relative to its project, or a selected check's items. It runs in strict mode, without
    -WhatIf, with the error, warning, verbose, information and debug preferences of the call. A check passes where its
    script ends with exit code 0 and throws nothing.

    - It stops between checks, at the first that fails, and throws, naming it. A check runs its whole selection.
    - It skips a check whose inputs and configuration match a recorded pass, naming the pass, and runs only the items
      of a selection that no pass covers.
    - A check that builds runs, though a pass covers it or the change doesn't reach it, where a check after it runs,
      since only the build establishes the output that check reads. Where no check after it runs, it runs only where
      the change reaches it and no pass covers it.
    - It runs as one heavy run through Invoke-HeavyRun where a check runs, so it starts once the machine has room. A run
      that skips every check doesn't wait.
    - A check that runs in CI is never run, and the run names it.
    - A map that can't be read, a select command that fails or prints something other than its JSON, and a
      configuration command that fails each stop the run, naming the command.

    Each check that passes is recorded, with each folder or selected item it ran, against the SHA-256 hash of its
    inputs and its configuration, read again once it passes, in the main working tree's .sandbox/gate/check-passes.txt,
    which every worktree reads. Runs append under a lock, and a pass is released after 14 days, when a run next writes
    the file. A failure, a skip and a check that runs in CI are never recorded.

    It returns a line for each check: its name, its outcome, passed, skipped or left to CI, and its selection.

    .PARAMETER Path
    A folder of the repository; the current one unless given.

    .PARAMETER Base
    The branch or commit the change runs from, as Get-AffectedSet takes it.

    .EXAMPLE
    Invoke-AffectedSet

    .EXAMPLE
    Invoke-AffectedSet -Base integration/rc-5
    #>
    [CmdletBinding()]
    param(
        [string] $Path = (Get-Location).Path,
        [string] $Base
    )

    $set = Resolve-AffectedSet -Path $Path -Base $Base
    # Each check's outcome, in the map's order, and what each check the machine runs needs: the passes that cover it,
    # the items of its selection they leave, and whether it runs.
    $outcomes = [ordered]@{}
    $plans = [System.Collections.Generic.List[object]]::new()

    foreach ($check in $set.Checks) {
        $name = $check.Unit.Name
        $outcomes[$name] = $null

        if ($check.Unit.Check.Runs -ceq 'ci') {
            Write-Host "$name runs in CI alone, so the nightly run and the candidate verify it."
            $outcomes[$name] = [pscustomobject]@{ Name = $name; Outcome = 'left'; Selection = $check.Selection }
            continue
        }

        $covering = @(Get-CoveringPass -Check $check)
        $coveredItems = [string[]] @($covering | ForEach-Object { $_.Entry })
        $remaining = [string[]] @($check.Selection | Where-Object { $coveredItems -cnotcontains $_ })
        $covered = $covering.Count -gt 0 -and ($check.Whole -or $coveredItems -ccontains '' -or $remaining.Count -eq 0)
        $plans.Add([pscustomobject]@{ Check = $check; Covering = $covering; Remaining = $remaining; Runs = -not $covered -and -not $check.Unreached; ForOutput = $false })
    }

    # A check that builds runs its whole selection, though passes cover it or the change doesn't reach it, where a check
    # after it runs, since only the build establishes the output that check reads.
    $laterRuns = $false

    for ($index = $plans.Count - 1; $index -ge 0; $index--) {
        $plan = $plans[$index]

        if ($plan.Check.Unit.Check.Builds -and $laterRuns -and ($plan.Covering.Count -gt 0 -or $plan.Check.Unreached)) {
            $plan.Runs = $true
            $plan.ForOutput = $true
        }

        $laterRuns = $laterRuns -or $plan.Runs
    }

    $runs = [System.Collections.Generic.List[object]]::new()

    foreach ($plan in $plans) {
        $check = $plan.Check
        $name = $check.Unit.Name
        $covering = $plan.Covering
        $named = @($covering | ForEach-Object { "$(if ($_.Entry) { "for $($_.Entry) " })on $($_.Pass.Commit.Substring(0, 12)) at $($_.Pass.Time.ToLocalTime().ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture))" }) -join ', '
        $passNoun = if ($covering.Count -eq 1) { 'pass' } else { 'passes' }

        if (-not $plan.Runs -and $check.Unreached) {
            $outcomes.Remove($name)
            continue
        }

        if (-not $plan.Runs) {
            Write-Host "$name skips: its inputs match the $passNoun recorded $named."
            $outcomes[$name] = [pscustomobject]@{ Name = $name; Outcome = 'skipped'; Selection = $check.Selection }
            continue
        }

        if ($plan.ForOutput -and $check.Unreached) {
            Write-Host "$name runs, though the change doesn't reach it, since a check after it runs and reads what it builds."
        }
        elseif ($plan.ForOutput) {
            Write-Host "$name runs, though its inputs match the $passNoun recorded $named, since a check after it runs and reads what it builds."
        }
        elseif ($covering.Count -gt 0) {
            Write-Host "$name skips $(@($covering | ForEach-Object { $_.Entry }) -join ', '): $(if ($covering.Count -eq 1) { 'its inputs match the pass' } else { 'their inputs match the passes' }) recorded $(@($covering | ForEach-Object { "on $($_.Pass.Commit.Substring(0, 12))" }) -join ', ')."
        }

        $run = [pscustomobject]@{ Check = $check; Selection = $null }
        if (-not $check.Whole) { $run.Selection = if ($plan.ForOutput) { $check.Selection } else { $plan.Remaining } }
        $runs.Add($run)
    }

    if ($runs.Count -gt 0) {
        Invoke-SetRun -Set $set -Runs $runs.ToArray() -Outcomes $outcomes
    }
    else {
        Write-Host 'No check runs, so the run doesn''t wait for room.'
    }

    @($outcomes.Values)
}

# Records each path of a change, as Get-ReviewedChange gives it, as reviewed or walked, in the record of passes.
function Add-ReviewPass {
    param([Parameter(Mandatory)] [object] $Change, [Parameter(Mandatory)] [ValidateSet('Review', 'Walk')] [string] $Kind)

    $time = [datetimeoffset]::UtcNow
    Add-PassRecord -File $Change.Record -Passes @($Change.Files | ForEach-Object { [pscustomobject]@{ Hash = $_.Hash; Check = $Kind; Item = $_.File; Commit = $Change.Commit; Time = $time } })
}

Export-ModuleMember -Function Get-AffectedSet, Invoke-AffectedSet, Get-BuildInput, Invoke-BuildCheck, Get-ReviewedChange, Get-UnreviewedPath, Add-ReviewPass
