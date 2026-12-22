# The links and anchors a repository's documents give, and whether each resolves, and whether each Mermaid diagram
# they hold parses.

Set-StrictMode -Version Latest

# The code blocks of a Markdown document's lines, fenced and indented, at any depth of lists and quotes, as Markdig
# reads them: the CommonMark parser PowerShell ships. Each with the indexes of its first and last lines, the first word
# of a fenced block's info string, and each line it holds, with its index and its text past the markers of the lists
# and quotes it's in.
function Get-CodeBlock {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    if (-not ('Markdig.Markdown' -as [type])) {
        $markdig = Join-Path $PSHOME 'Markdig.Signed.dll'

        if (-not (Test-Path -LiteralPath $markdig -PathType Leaf)) {
            throw "Markdig, the Markdown parser PowerShell ships, isn't at $markdig, and it reads the documents' code blocks"
        }

        Add-Type -LiteralPath $markdig
    }

    # The offset each line starts at in the text parsed, which holds the lines joined.
    $starts = [System.Collections.Generic.List[int]]::new()
    $offset = 0

    foreach ($text in $Line) {
        $starts.Add($offset)
        $offset += $text.Length + 1
    }

    $document = [Markdig.Markdown]::Parse($Line -join "`n")

    foreach ($block in [Markdig.Syntax.MarkdownObjectExtensions]::Descendants($document)) {
        if ($block -isnot [Markdig.Syntax.CodeBlock]) {
            continue
        }

        $last = $starts.BinarySearch($block.Span.End)

        if ($last -lt 0) {
            $last = (-bnot $last) - 1
        }

        # Markdig ends the span of a fence its container or the document closes on the fence's opening line.
        if ($block.Lines.Count -gt 0) {
            $last = [Math]::Max($last, $block.Lines.Lines[$block.Lines.Count - 1].Line)
        }

        [pscustomobject]@{
            Opening  = $block.Line
            Closing  = $last
            Language = if ($block -is [Markdig.Syntax.FencedCodeBlock] -and $block.Info) { $block.Info } else { '' }
            Lines    = @($block.Lines.Lines | Select-Object -First $block.Lines.Count | ForEach-Object { [pscustomobject]@{ Index = $_.Line; Text = $_.Slice.ToString() } })
        }
    }
}

# The lines of a Markdown document outside its code blocks, which hold neither headings nor links.
function Get-ProseLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $code = [bool[]]::new($Line.Count)

    foreach ($block in Get-CodeBlock -Line $Line) {
        for ($index = $block.Opening; $index -le $block.Closing -and $index -lt $Line.Count; $index++) {
            $code[$index] = $true
        }
    }

    for ($index = 0; $index -lt $Line.Count; $index++) {
        if (-not $code[$index]) {
            $Line[$index]
        }
    }
}

# The links a Markdown document's lines give, outside their inline code: each inline link and image, and each reference
# link or image whose definition the lines hold, with its label, its whitespace made single spaces, and its target. A
# label runs across the lines it wraps over, never past a blank line.
function Get-MarkdownLink {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    # A link written inside inline code is text, as an example address is.
    $text = @($Line | ForEach-Object { $_ -replace '`[^`]*`', '' }) -join "`n"
    $keyOf = { param($label) ($label -replace '\s+', ' ').Trim().ToUpperInvariant() }
    $definitions = @{}

    # A definition names its label once; the first wins, as CommonMark reads it. A footnote's label opens with ^.
    foreach ($match in [regex]::Matches($text, '(?m)^ {0,3}\[(?<label>[^\]\^\n][^\]\n]*)\]:[ \t]*<?(?<target>[^\s>]+)>?')) {
        $key = & $keyOf $match.Groups['label'].Value

        if (-not $definitions.ContainsKey($key)) {
            $definitions[$key] = $match.Groups['target'].Value
        }
    }

    # A reference is read ahead of the match, so a bracket after a label no definition names can open a link itself.
    $pattern = '(?<image>!?)\[(?<label>(?:[^\]\n]|\n(?!\s*\n))*)\](?:\((?<target>[^)\s]+)(?:\s+"[^"]*")?\)|(?=\[(?<reference>[^\]\n]*)\])|(?![(:]))'
    $readTo = 0

    foreach ($match in [regex]::Matches($text, $pattern)) {
        if ($match.Index -lt $readTo) {
            continue
        }

        $label = ($match.Groups['label'].Value -replace '\s+', ' ').Trim()
        $reference = $match.Groups['reference']
        $target = if ($match.Groups['target'].Success) {
            $match.Groups['target'].Value
        }
        else {
            $definitions[(& $keyOf $(if ($reference.Success -and $reference.Value.Trim()) { $reference.Value } else { $label }))]
        }

        if ($target -and $reference.Success) {
            $readTo = $match.Index + $match.Length + $reference.Length + 2
        }

        if ($target) {
            [pscustomobject]@{ Image = $match.Groups['image'].Value -ceq '!'; Label = $label; Target = $target }
        }
    }
}

# The anchors GitHub gives a Markdown document, from its lines: each heading's slug, numbered from the second time it
# repeats, and each explicit id.
function Get-MarkdownAnchor {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $anchors = [System.Collections.Generic.HashSet[string]]::new()
    $repeats = @{}

    foreach ($prose in Get-ProseLine -Line $Line) {
        if ($prose -match '^#{1,6}\s+(.+?)\s*#*\s*$') {
            $heading = $Matches[1] -replace '\[([^\]]*)\]\([^)]*\)', '$1'
            $slug = ($heading.ToLowerInvariant() -replace '[^\p{L}\p{Mn}\p{Nd}\p{Pc} -]', '') -replace ' ', '-'
            $count = if ($repeats.ContainsKey($slug)) { $repeats[$slug] } else { 0 }
            $repeats[$slug] = $count + 1
            $null = $anchors.Add($(if ($count -eq 0) { $slug } else { "$slug-$count" }))
        }

        foreach ($match in [regex]::Matches($prose, '<a\s+(?:id|name)="([^"]+)"')) {
            $null = $anchors.Add($match.Groups[1].Value)
        }
    }

    , $anchors
}

# The Markdown documents under a root, past the folders excluded, sorted by path: in a git working tree, those git
# doesn't ignore, and elsewhere every one, in folders whose names start with a dot too. A root its repository ignores
# is read as a folder of its own.
function Get-RepositoryDocument {
    param(
        [Parameter(Mandatory)] [string] $RootPath,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Exclude
    )

    # git names a folder outside any working tree in its own words, which it writes in English where LC_ALL is C.
    $language = $env:LC_ALL
    $env:LC_ALL = 'C'

    try {
        $answer = @(& git -C $RootPath rev-parse --is-inside-work-tree 2>&1 | ForEach-Object { "$_" })
        $answerCode = $LASTEXITCODE
    }
    finally {
        $env:LC_ALL = $language
    }

    if ($answerCode -ne 0 -and ($answer -join ' ') -notmatch 'not a git repository') {
        throw "git couldn't tell whether $RootPath is in a working tree: $($answer -join ' ')"
    }

    $inWorkTree = $answerCode -eq 0 -and ($answer -join '') -ceq 'true'

    # A root its repository ignores, such as a copy under an ignored folder, is read as a folder of its own.
    if ($inWorkTree) {
        $ignoredAnswer = @(& git -C $RootPath check-ignore -q -- . 2>&1 | ForEach-Object { "$_" })

        switch ($LASTEXITCODE) {
            0 { $inWorkTree = $false }
            1 { }
            default { throw "git couldn't tell whether its repository ignores ${RootPath}: $($ignoredAnswer -join ' ')" }
        }
    }

    $found = if ($inWorkTree) {
        # git writes the paths as UTF-8, which the console's own code page would misread.
        $encoding = [Console]::OutputEncoding
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

        try {
            $output = @(& git -C $RootPath ls-files -z --cached --others --exclude-standard 2>&1)
            $code = $LASTEXITCODE
        }
        finally {
            [Console]::OutputEncoding = $encoding
        }

        $written = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
        $listed = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })

        if ($code -ne 0) {
            throw "git couldn't list the files under ${RootPath}: $($written -join ' ')"
        }

        # A tracked document deleted from the working tree is listed too, and left out.
        foreach ($relative in ($listed -join "`n").Split([char] 0, [System.StringSplitOptions]::RemoveEmptyEntries)) {
            $folderNames = @($relative.Split('/') | Select-Object -SkipLast 1)
            $path = Join-Path $RootPath $relative

            if ([System.IO.Path]::GetExtension($relative) -eq '.md' -and -not @($folderNames | Where-Object { $Exclude -contains $_ }) -and
                (Test-Path -LiteralPath $path -PathType Leaf)) {
                Get-Item -LiteralPath $path -Force
            }
        }
    }
    else {
        # Each folder is listed with -Force, since PowerShell hides a name starting with a dot on Linux without it, and
        # an excluded folder is never entered.
        $folders = [System.Collections.Generic.Stack[string]]::new()
        $folders.Push($RootPath)

        while ($folders.Count -gt 0) {
            foreach ($entry in Get-ChildItem -LiteralPath $folders.Pop() -Force) {
                if ($entry.PSIsContainer) {
                    if ($Exclude -notcontains $entry.Name -and -not $entry.LinkType) {
                        $folders.Push($entry.FullName)
                    }
                }
                elseif ($entry.Extension -eq '.md') {
                    $entry
                }
            }
        }
    }

    @($found | Sort-Object -Property FullName)
}

function Test-DocumentLink {
    <#
    .SYNOPSIS
    Checks that every Markdown document's links and anchors resolve: the documents found, the links they give, and
    each problem.

    .DESCRIPTION
    Reads each Markdown document under the root, past the folders excluded, in folders whose names start with a dot
    too, outside its code blocks and its inline code, as Markdig, the CommonMark parser PowerShell ships, reads its
    code blocks, and checks each link it gives, inline or by reference, its label wrapped across lines too:

    - A relative link names a file or a folder that exists, and an anchor in it names a heading or an id its
      document holds, as GitHub gives them.
    - A link into the repository, as https://github.com/<repository>/blob/<ref>/<path> or /tree/<ref>/<path>, at the
      release given or at a branch -Branch names, is checked as a relative link is, since the documents reach that
      branch with the commit checked. One at any other ref, a tag or a commit, is checked as the repository's history
      holds it: the history holds the ref, the ref holds the path, and the path's document the anchor.
    - A document in a pinned folder, one read where it's installed rather than in the repository, links into the
      repository at the release alone.
    - Any other address is left alone.

    Where the root is in a git working tree, the documents it reads are those git doesn't ignore: each one git tracks,
    and each untracked one it doesn't ignore. A root its repository ignores is read as a folder of its own, and a root
    holding no Markdown document is a problem.

    .PARAMETER Root
    The repository's root.

    .PARAMETER Repository
    The repository, as owner/name, whose links are checked.

    .PARAMETER Release
    The tag a link into the repository is checked at as a relative link is, such as v1.0.0-preview.1, and the one a
    pinned document links at; empty names none.

    .PARAMETER Branch
    The branches a link into the repository is checked at as a relative link is: main by default.

    .PARAMETER PinnedPath
    The folders, relative to the root, whose documents link into the repository at the release alone.

    .PARAMETER Exclude
    The folders whose documents aren't checked, at any depth.

    .EXAMPLE
    (Test-DocumentLink -Root . -Repository <owner>/<repository> -Release v1.0.0-preview.1 -PinnedPath instructions).Problems
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Root,
        [string] $Repository = '',
        [string] $Release = '',
        [string[]] $Branch = @('main'),
        [string[]] $PinnedPath = @(),
        [string[]] $Exclude = @('.git', '.sandbox', 'node_modules')
    )

    $rootPath = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Root))
    $problems = [System.Collections.Generic.List[string]]::new()
    $anchorCache = @{}
    $commitCache = @{}
    $linkCount = 0
    $pinned = @($PinnedPath | ForEach-Object { $_.Replace('\', '/').TrimEnd('/') + '/' })
    $ownPattern = if ($Repository) { '^https://github\.com/' + [regex]::Escape($Repository) + '/(?:blob|tree)/(?<ref>[^/#]+)/?(?<path>[^#]*)(?:#(?<fragment>.*))?$' }

    $documents = @(Get-RepositoryDocument -RootPath $rootPath -Exclude $Exclude)

    if ($documents.Count -eq 0) {
        $problems.Add("$rootPath holds no Markdown document to check")
    }

    foreach ($document in $documents) {
        $name = [System.IO.Path]::GetRelativePath($rootPath, $document.FullName).Replace('\', '/')
        $isPinned = @($pinned | Where-Object { $name.StartsWith($_) }).Count -gt 0

        foreach ($link in Get-MarkdownLink -Line @(Get-ProseLine -Line ([System.IO.File]::ReadAllLines($document.FullName)))) {
            $target = $link.Target
            $linkCount++
            $own = if ($ownPattern) { [regex]::Match($target, $ownPattern, 'IgnoreCase') }

            if ($own -and $own.Success) {
                $ref = $own.Groups['ref'].Value
                $path = $own.Groups['path'].Value
                $fragment = $own.Groups['fragment'].Value

                if ($isPinned -and (-not $Release -or $ref -cne $Release)) {
                    $problems.Add("$name links to $target, and a pinned document links into $Repository at its release, $Release, alone")
                    continue
                }

                if (-not ($Release -and $ref -ceq $Release) -and $Branch -cnotcontains $ref) {
                    $problem = Test-HistoryLink -Root $rootPath -Ref $ref -Path $path -Fragment $fragment -CommitCache $commitCache -AnchorCache $anchorCache

                    if ($problem) {
                        $problems.Add("$name links to $target, and $problem")
                    }

                    continue
                }

                $resolved = [System.IO.Path]::GetFullPath((Join-Path $rootPath ([uri]::UnescapeDataString($path))))
            }
            elseif ($target -match '^[a-z][a-z0-9+.-]*:') {
                continue
            }
            else {
                $path, $fragment = $target -split '#', 2
                $resolved = if ($path) {
                    [System.IO.Path]::GetFullPath((Join-Path $document.DirectoryName ([uri]::UnescapeDataString($path))))
                }
                else {
                    $document.FullName
                }
            }

            if (-not (Test-Path -LiteralPath $resolved)) {
                $problems.Add("$name links to $target, and $path doesn't exist")
            }
            elseif ($fragment -and $resolved.EndsWith('.md')) {
                if (-not $anchorCache.ContainsKey($resolved)) {
                    $anchorCache[$resolved] = Get-MarkdownAnchor -Line ([System.IO.File]::ReadAllLines($resolved))
                }

                if (-not $anchorCache[$resolved].Contains($fragment)) {
                    $problems.Add("$name links to $target, and its document doesn't have a heading or id #$fragment")
                }
            }
        }
    }

    [pscustomobject]@{ Documents = $documents.Count; Links = $linkCount; Problems = @($problems) }
}

# What's wrong with a link into the repository at a ref its history is read at, a tag or a commit, or nothing where
# the history holds the ref, the ref the path, and the path's document the anchor. The commit each ref names, and the
# anchors of each document read, are kept in the caches given.
function Test-HistoryLink {
    param(
        [Parameter(Mandatory)] [string] $Root,
        [Parameter(Mandatory)] [string] $Ref,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Path,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Fragment,
        [Parameter(Mandatory)] [hashtable] $CommitCache,
        [Parameter(Mandatory)] [hashtable] $AnchorCache
    )

    if (-not $CommitCache.ContainsKey($Ref)) {
        # A ref that starts with a dash would be read as an option, and names no commit.
        $commit = if (-not $Ref.StartsWith('-')) { & git -C $Root rev-parse --verify --quiet "$Ref^{commit}" 2>$null }
        $CommitCache[$Ref] = if ($LASTEXITCODE -eq 0 -and $commit) { "$commit".Trim() } else { '' }
    }

    if (-not $CommitCache[$Ref]) {
        return "the repository's history doesn't hold $Ref"
    }

    $object = "$($CommitCache[$Ref]):$([uri]::UnescapeDataString($Path).TrimEnd('/'))"
    $type = & git -C $Root cat-file -t $object 2>$null

    if ($LASTEXITCODE -ne 0) {
        return "$Path doesn't exist at $Ref"
    }

    if ($Fragment -and $type -ceq 'blob' -and $Path.EndsWith('.md')) {
        if (-not $AnchorCache.ContainsKey($object)) {
            # Read as UTF-8, as every document is written, whatever the console's encoding.
            $encoding = [Console]::OutputEncoding
            [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

            try {
                $AnchorCache[$object] = Get-MarkdownAnchor -Line @(& git -C $Root cat-file blob $object)
            }
            finally {
                [Console]::OutputEncoding = $encoding
            }
        }

        if (-not $AnchorCache[$object].Contains($Fragment)) {
            return "its document at $Ref doesn't have a heading or id #$Fragment"
        }
    }
}

# The Mermaid diagrams a Markdown document's lines hold: each fenced code block whose info string's first word is
# mermaid, in a list or a quote too, with its source and the line that source starts on, counted from 1.
function Get-MermaidBlock {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    foreach ($block in Get-CodeBlock -Line $Line) {
        if ($block.Language -eq 'mermaid') {
            $first = if ($block.Lines.Count -gt 0) { $block.Lines[0].Index } else { $block.Opening + 1 }
            [pscustomobject]@{ Line = $first + 1; Source = @($block.Lines | ForEach-Object { $_.Text }) -join "`n" }
        }
    }
}

# The Mermaid parser, installed under the folder given where it isn't already: Node.js, and the script that parses,
# with the package and the script in the module's mermaid folder and the packages its lock pins. The install's folder
# is named for those files' hash, so a change to any of them installs afresh. One run at a time makes it in place, each
# holding the lock file beside it, and it's complete once its mark, written last, is in its folder. The install and its
# lock file stay until the folder they're in is removed. An install that fails leaves no folder behind it, and one that
# stopped is made afresh by the next run.
function Install-MermaidParser {
    param([Parameter(Mandatory)] [string] $ToolRoot)

    $node = Get-Command -Name node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1

    if (-not $node) {
        throw "Node.js isn't installed, and it runs the parser of the documents' Mermaid diagrams: install Node.js 20.19 or later in 20, 22.13 or later in 22, or 24 or later"
    }

    $written = "$(& $node.Source --version)".Trim()

    if ($LASTEXITCODE -ne 0 -or $written -notmatch '^v(\d+)\.(\d+)\.') {
        throw "Node.js at $($node.Source) didn't give its version: $written"
    }

    # The parser's packages need Node.js 20.19 or later in 20, 22.13 or later in 22, or 24 or later.
    $major = [int] $Matches[1]
    $minor = [int] $Matches[2]

    if (-not (($major -eq 20 -and $minor -ge 19) -or ($major -eq 22 -and $minor -ge 13) -or $major -ge 24)) {
        throw "Node.js $written is installed, and the parser of the documents' Mermaid diagrams needs 20.19 or later in 20, 22.13 or later in 22, or 24 or later"
    }

    $package = Join-Path $PSScriptRoot 'mermaid'
    $files = 'package.json', 'package-lock.json', 'parse.mjs'
    $hasher = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::SHA256)

    try {
        foreach ($file in $files) {
            $hasher.AppendData([System.IO.File]::ReadAllBytes((Join-Path $package $file)))
        }

        $hash = [System.Convert]::ToHexString($hasher.GetHashAndReset()).Substring(0, 16).ToLowerInvariant()
    }
    finally {
        $hasher.Dispose()
    }

    $folder = Join-Path $ToolRoot "mermaid-$hash"
    $installed = Join-Path $folder '.installed'

    if (-not (Test-Path -LiteralPath $installed -PathType Leaf)) {
        $npm = Get-Command -Name npm -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1

        if (-not $npm) {
            throw "npm isn't installed beside Node.js, and it installs the parser of the documents' Mermaid diagrams"
        }

        # The install is made in place, by one run at a time, each holding the lock file beside it.
        $null = New-Item -ItemType Directory -Force -Path $ToolRoot -ErrorAction Stop
        $lock = Enter-InstallLock -Path "$folder.lock"

        try {
            # A run beside this one may have installed the parser while this one waited for the lock.
            if (-not (Test-Path -LiteralPath $installed -PathType Leaf)) {
                # A stopped install left its folder without its mark, and it's made afresh.
                if (Test-Path -LiteralPath $folder) {
                    Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction Stop
                }

                $null = New-Item -ItemType Directory -Path $folder -ErrorAction Stop

                foreach ($file in $files) {
                    Copy-Item -LiteralPath (Join-Path $package $file) -Destination $folder -ErrorAction Stop
                }

                $output = @(& $npm.Source ci --prefix $folder --ignore-scripts --no-audit --no-fund --loglevel=error 2>&1 | ForEach-Object { "$_" })

                if ($LASTEXITCODE -ne 0) {
                    throw "npm couldn't install the parser of the documents' Mermaid diagrams into ${folder}: $($output -join ' ')"
                }

                # The mark is written last, so a folder that holds it holds a complete install.
                $null = New-Item -ItemType File -Path $installed -ErrorAction Stop
            }
        }
        catch {
            if (Test-Path -LiteralPath $folder) {
                Remove-Item -LiteralPath $folder -Recurse -Force
            }

            throw
        }
        finally {
            $lock.Dispose()
        }
    }

    [pscustomobject]@{ Node = $node.Source; Script = Join-Path $folder 'parse.mjs' }
}

# The lock file at the path given, held open once no other run holds it, until its holder disposes of it. The system
# frees it however its holder ends. The file stays at its path, so every run locks the same file. While another run
# holds it, the call waits, and says so once.
function Enter-InstallLock {
    param([Parameter(Mandatory)] [string] $Path)

    $hasSaidWaiting = $false

    while ($true) {
        try {
            return [System.IO.FileStream]::new($Path, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        }
        catch [System.IO.IOException] {
            if (-not $hasSaidWaiting) {
                Write-Host "Another run holds $Path while it installs, so this run waits for it."
                $hasSaidWaiting = $true
            }

            Start-Sleep -Milliseconds 200
        }
    }
}

# Mermaid's verdict on each diagram given, each with its Source and the Line of its document the source starts on, in
# order, from the parser installed: whether it parses, and where it doesn't, the line of its document its error is on
# and Mermaid's message.
function Get-MermaidVerdict {
    param(
        [Parameter(Mandatory)] [pscustomobject] $Parser,
        [Parameter(Mandatory)] [object[]] $Diagram
    )

    $sources = ConvertTo-Json -InputObject @($Diagram | ForEach-Object { [ordered]@{ source = $_.Source; firstLine = $_.Line } }) -Compress

    # The sources and the verdicts pass as UTF-8, which the console's own code page would misread.
    $consoleEncoding = [Console]::OutputEncoding
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $OutputEncoding = [System.Text.UTF8Encoding]::new($false)

    try {
        $output = @($sources | & $Parser.Node $Parser.Script 2>&1)
        $code = $LASTEXITCODE
    }
    finally {
        [Console]::OutputEncoding = $consoleEncoding
    }

    $written = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
    $listed = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })

    if ($code -ne 0) {
        throw "The parser of the documents' Mermaid diagrams failed: $($written -join ' ')"
    }

    $verdicts = @(($listed -join "`n") | ConvertFrom-Json)

    if ($verdicts.Count -ne $Diagram.Count) {
        throw "The parser of the documents' Mermaid diagrams gave $($verdicts.Count) verdicts for $($Diagram.Count) diagrams"
    }

    $verdicts
}

function Test-DocumentDiagram {
    <#
    .SYNOPSIS
    Checks that every Mermaid diagram in a repository's Markdown documents parses: the documents read, the diagrams
    they hold, and each problem.

    .DESCRIPTION
    Reads the documents Test-DocumentLink reads, and parses each fenced code block whose info string's first word is
    mermaid, in a list or a quote too, with Mermaid's own parser, at the versions the lock in the module's mermaid
    folder pins, run by Node.js. A diagram that doesn't parse is named by its document, the line of its error, and
    Mermaid's message.

    The parser is installed only where a document holds a diagram: by npm, into a folder under -ToolRoot named for the
    parser's files, and reused while they're unchanged. npm and Node.js are needed then, 20.19 or later in 20, 22.13 or
    later in 22, or 24 or later, and a missing or older Node.js, or an install that fails, stops the check, naming
    what's wrong. One run at a time installs the parser, and a run that finds another installing it waits for it.

    .PARAMETER Root
    The repository's root.

    .PARAMETER Exclude
    The folders whose documents aren't checked, at any depth.

    .PARAMETER ToolRoot
    The folder the parser is installed under: the root's .sandbox/tools by default.

    .EXAMPLE
    (Test-DocumentDiagram -Root .).Problems
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Root,
        [string[]] $Exclude = @('.git', '.sandbox', 'node_modules'),
        [string] $ToolRoot = ''
    )

    $rootPath = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Root))
    $documents = @(Get-RepositoryDocument -RootPath $rootPath -Exclude $Exclude)
    $diagrams = [System.Collections.Generic.List[object]]::new()
    $problems = [System.Collections.Generic.List[string]]::new()

    foreach ($document in $documents) {
        $name = [System.IO.Path]::GetRelativePath($rootPath, $document.FullName).Replace('\', '/')

        foreach ($block in Get-MermaidBlock -Line ([System.IO.File]::ReadAllLines($document.FullName))) {
            $diagrams.Add([pscustomobject]@{ Document = $name; Line = $block.Line; Source = $block.Source })
        }
    }

    if ($diagrams.Count -gt 0) {
        $toolPath = if ($ToolRoot) { [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($ToolRoot)) } else { Join-Path $rootPath '.sandbox' 'tools' }
        $verdicts = @(Get-MermaidVerdict -Parser (Install-MermaidParser -ToolRoot $toolPath) -Diagram @($diagrams))

        for ($index = 0; $index -lt $diagrams.Count; $index++) {
            if (-not $verdicts[$index].parses) {
                $problems.Add("$($diagrams[$index].Document) holds a Mermaid diagram that doesn't parse, at line $($verdicts[$index].line): $($verdicts[$index].message)")
            }
        }
    }

    [pscustomobject]@{ Documents = $documents.Count; Diagrams = $diagrams.Count; Problems = @($problems) }
}

# The lines of a Markdown document outside its code blocks, with its HTML comments taken out: each comment runs from
# a <!-- outside inline code to the --> that closes it, on its line or a later one. A line a comment leaves blank is
# left out.
function Get-UncommentedProseLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $inComment = $false

    foreach ($prose in Get-ProseLine -Line $Line) {
        $hadComment = $inComment
        $kept = [System.Text.StringBuilder]::new()
        $rest = $prose

        while ($rest) {
            if ($inComment) {
                $close = $rest.IndexOf('-->')
                $rest = if ($close -ge 0) { $rest.Substring($close + 3) } else { '' }
                $inComment = $close -lt 0
                continue
            }

            $open = @([regex]::Matches($rest, '`[^`]*`|<!--') | Where-Object Value -CEQ '<!--' | Select-Object -First 1)

            if ($open.Count -eq 0) {
                $null = $kept.Append($rest)
                break
            }

            $null = $kept.Append($rest.Substring(0, $open[0].Index))
            $rest = $rest.Substring($open[0].Index + 4)
            $inComment = $true
            $hadComment = $true
        }

        if (-not $hadComment -or $kept.ToString().Trim()) {
            $kept.ToString()
        }
    }
}

# The sections of a Markdown document, from its lines outside code and HTML comments: each heading's level and title,
# and the lines up to the next heading of its level or above, the headings of the sections it holds included.
function Get-MarkdownSection {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $sections = [System.Collections.Generic.List[object]]::new()
    $open = [System.Collections.Generic.List[object]]::new()

    foreach ($prose in Get-UncommentedProseLine -Line $Line) {
        if ($prose -match '^(#{1,6})\s+(.+?)\s*#*\s*$') {
            $level = $Matches[1].Length
            $section = [pscustomobject]@{ Level = $level; Title = $Matches[2]; Lines = [System.Collections.Generic.List[string]]::new() }

            # A heading closes every open section at its level or below it.
            for ($index = $open.Count - 1; $index -ge 0; $index--) {
                if ($open[$index].Level -ge $level) {
                    $open.RemoveAt($index)
                }
            }

            foreach ($outer in $open) {
                $outer.Lines.Add($prose)
            }

            $open.Add($section)
            $sections.Add($section)
            continue
        }

        foreach ($outer in $open) {
            $outer.Lines.Add($prose)
        }
    }

    @($sections)
}

# A section's table, read as the standard's records give one: the header's cells and each row's of the first table in
# it, a header row, its delimiter row and the rows that follow without a break, or None where it holds no table and
# opens with None.
function Get-SectionTable {
    param([Parameter(Mandatory)] [object] $Section)

    $cellsOf = { param($row) , @($row.Trim().Trim('|') -split '(?<!\\)\|' | ForEach-Object { $_.Trim() }) }
    $lines = @($Section.Lines)
    $header = @()
    $rows = [System.Collections.Generic.List[object]]::new()

    for ($index = 0; $index + 1 -lt $lines.Count; $index++) {
        if ($lines[$index].Contains('|') -and $lines[$index + 1].Contains('|') -and $lines[$index + 1] -match '^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$') {
            $header = & $cellsOf $lines[$index]

            for ($row = $index + 2; $row -lt $lines.Count -and $lines[$row].Contains('|') -and $lines[$row].Trim(); $row++) {
                $rows.Add((& $cellsOf $lines[$row]))
            }

            break
        }
    }

    $first = @($lines | Where-Object { $_.Trim() } | Select-Object -First 1)

    [pscustomobject]@{
        IsNone = $header.Count -eq 0 -and $first.Count -eq 1 -and $first[0].Trim() -cmatch '^\*?None\.?\*?$'
        Header = $header
        Rows   = @($rows)
    }
}

function Test-DocumentStandard {
    <#
    .SYNOPSIS
    Checks a repository's documents against the documentation standard: the structure's places, filenames and records,
    and the shape of the README's links, the features status, the roadmap and the changelog.

    .DESCRIPTION
    Reads the Markdown documents under the root, past the folders excluded, as Test-DocumentLink reads them, outside
    their code blocks and HTML comments, and checks:

    - The structure: docs holds no folder but proposals, accepted, rejected, templates and examples, and none of them
      nests another but a proposal's own folder in proposals. A design or an implementation plan sits in proposals,
      accepted or rejected, never at the root of docs, and the features status and the roadmap sit at the root. Each
      document in those three is named in lowercase words joined by hyphens, and an implementation plan has a design of
      its subject.
    - The README gives a link labeled Features status, Roadmap, Changelog, Decisions and Requests, an image aside.
    - docs/features-status.md holds its five sections in order, each its table with its columns or None, and each stage
      under In progress is Designing, Awaiting approval, Implementing or Verifying, which " · Blocked" may follow.
    - docs/roadmap.md holds its five sections in order, and each deferral gives its reason and the trigger that reopens
      it.
    - The changelog holds an entry headed by its version. Its unreleased entry, the one that reads *Unreleased*, and
      each entry that uses a category, gives its changes under the standard's eight categories, in order, each once
      and none empty, with no change outside them, and a migration with each breaking change.
    - No document outside docs/templates leaves a template's placeholder, text in double braces that no $ opens.

    Each document in docs/accepted or docs/rejected is held apart to a decision in DECISIONS.md that links it, and one
    no decision links is named as unrecorded. A document's folder is never read as its approval.

    A link is read as Test-DocumentLink reads it: an inline or a reference link, its label wrapped across lines too.

    .PARAMETER Root
    The repository's root.

    .PARAMETER Repository
    The repository, as owner/name, whose address a decision's link into the repository gives, at any ref.

    .PARAMETER Exclude
    The folders whose documents aren't checked, at any depth.

    .EXAMPLE
    $standard = Test-DocumentStandard -Root .
    @($standard.Problems) + @($standard.Unrecorded)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Root,
        [string] $Repository = '',
        [string[]] $Exclude = @('.git', '.sandbox', 'node_modules')
    )

    $rootPath = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Root))
    $problems = [System.Collections.Generic.List[string]]::new()
    $unrecorded = [System.Collections.Generic.List[string]]::new()
    $documents = @(Get-RepositoryDocument -RootPath $rootPath -Exclude $Exclude)
    $names = @($documents | ForEach-Object { [System.IO.Path]::GetRelativePath($rootPath, $_.FullName).Replace('\', '/') })
    $linesOf = { param($name) Get-UncommentedProseLine -Line ([System.IO.File]::ReadAllLines((Join-Path $rootPath $name))) }
    $linksOf = { param($name) Get-MarkdownLink -Line @(& $linesOf $name) }
    $ownPattern = if ($Repository) { '^https://github\.com/' + [regex]::Escape($Repository) + '/(?:blob|tree)/[^/#]+/(?<path>[^#]*)' }

    # The structure. A link from a decision counts wherever it points in the document, its anchor aside.
    $folders = 'proposals', 'accepted', 'rejected', 'templates', 'examples'
    $lifecycle = 'proposals', 'accepted', 'rejected'
    $strayFolders = [System.Collections.Generic.HashSet[string]]::new()
    $decided = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    if ($names -ccontains 'DECISIONS.md') {
        foreach ($link in & $linksOf 'DECISIONS.md') {
            $own = if ($ownPattern) { [regex]::Match($link.Target, $ownPattern, 'IgnoreCase') }
            $target = if ($own -and $own.Success) { $own.Groups['path'].Value } else { ($link.Target -split '#', 2)[0] }

            if ($target -and $target -notmatch '^[a-z][a-z0-9+.-]*:') {
                $null = $decided.Add([System.IO.Path]::GetFullPath((Join-Path $rootPath ([uri]::UnescapeDataString($target)))))
            }
        }
    }
    else {
        $problems.Add('DECISIONS.md doesn''t exist')
    }

    foreach ($name in $names | Where-Object { $_ -clike 'docs/*' }) {
        $parts = @($name.Split('/') | Select-Object -Skip 1)
        $file = $parts[-1]

        if ($parts.Count -eq 1) {
            if ($file -cmatch '-(?<type>design|implementation-plan)\.md$') {
                $type = if ($Matches['type'] -ceq 'design') { 'a design' } else { 'an implementation plan' }
                $problems.Add("$name is $type, which sits in docs/proposals, docs/accepted or docs/rejected, never at the root of docs")
            }

            continue
        }

        $folder = $parts[0]

        if ($folders -cnotcontains $folder) {
            if ($strayFolders.Add($folder)) {
                $problems.Add("docs/$folder isn't one of the structure's folders: proposals, accepted, rejected, templates and examples")
            }

            continue
        }

        if ($parts.Count -gt 2) {
            if ($folder -cne 'proposals' -or $parts.Count -gt 3) {
                $problems.Add("$name nests a folder in docs/$folder, which holds its documents directly$(if ($folder -ceq 'proposals') { ', apart from a proposal''s own folder' })")
            }

            continue
        }

        if ($lifecycle -ccontains $folder) {
            if ($file -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*\.md$') {
                $problems.Add("$name isn't named in lowercase words joined by hyphens")
            }
            elseif ('features-status.md', 'roadmap.md' -ccontains $file) {
                $problems.Add("$name is a general document, which sits at the root of docs")
            }
            elseif ($file -cmatch '^(?<subject>.+)-implementation-plan\.md$') {
                $design = "$($Matches['subject'])-design.md"

                if (-not @($lifecycle | Where-Object { $names -ccontains "docs/$_/$design" })) {
                    $problems.Add("$name has no design of its subject, $design")
                }
            }

            if ($folder -cne 'proposals' -and -not $decided.Contains([System.IO.Path]::GetFullPath((Join-Path $rootPath $name)))) {
                $unrecorded.Add("$name is in docs/$folder, and no decision in DECISIONS.md links it")
            }
        }
    }

    # The README's links to the records.
    if ($names -ccontains 'README.md') {
        $labels = [System.Collections.Generic.HashSet[string]]::new()

        foreach ($link in & $linksOf 'README.md' | Where-Object { -not $_.Image }) {
            $null = $labels.Add($link.Label)
        }

        foreach ($label in 'Features status', 'Roadmap', 'Changelog', 'Decisions', 'Requests') {
            if (-not $labels.Contains($label)) {
                $problems.Add("README.md gives no link labeled $label")
            }
        }
    }
    else {
        $problems.Add('README.md doesn''t exist')
    }

    # The features status and the roadmap: their sections, in order, and the tables the standard gives them.
    $records = @(
        [pscustomobject]@{
            Name    = 'docs/features-status.md'
            Columns = [ordered]@{
                'Needs a decision' = @('Question', 'Recommendation', 'What it affects')
                'In progress'      = @('Work', 'Stage', 'Next step or blocker', 'Target')
                'Outstanding work' = @('Gap', 'What closes it', 'Dependency')
                'Awaiting release' = @('Outcome', 'Target release', 'Evidence')
                'Available'        = @('Released capability or area', 'Availability', 'Reference')
            }
        }
        [pscustomobject]@{
            Name    = 'docs/roadmap.md'
            Columns = [ordered]@{ 'Next' = @(); 'Later' = @(); 'Proposed' = @(); 'Deferred' = @('Work', 'Why it waits', 'Reconsider when'); 'Rejected proposals' = @() }
        }
    )

    foreach ($record in $records) {
        if ($names -cnotcontains $record.Name) {
            $problems.Add("$($record.Name) doesn't exist")
            continue
        }

        $sections = @(Get-MarkdownSection -Line ([System.IO.File]::ReadAllLines((Join-Path $rootPath $record.Name))) | Where-Object Level -EQ 2)
        $titles = @($sections | ForEach-Object Title)
        $expected = @($record.Columns.Keys)

        if (($titles -join "`n") -cne ($expected -join "`n")) {
            $found = if ($titles.Count -gt 0) { $titles -join ', ' } else { 'none' }
            $problems.Add("$($record.Name)'s sections are $found, where the standard gives $(@($expected | Select-Object -SkipLast 1) -join ', ') and $($expected[-1]), in that order")
        }

        foreach ($section in $sections | Where-Object { $expected -ccontains $_.Title }) {
            $columns = @($record.Columns[$section.Title])
            $table = Get-SectionTable -Section $section

            if ($columns.Count -eq 0 -or $table.IsNone) {
                continue
            }

            if (($table.Header -join "`n") -cne ($columns -join "`n")) {
                $problems.Add("$($record.Name)'s $($section.Title) holds neither its table, with the columns $($columns -join ', '), nor None")
                continue
            }

            foreach ($row in $table.Rows) {
                if ($section.Title -ceq 'In progress' -and ($row.Count -lt 2 -or $row[1] -cnotmatch '^(Designing|Awaiting approval|Implementing|Verifying)( · Blocked)?$')) {
                    $stage = if ($row.Count -ge 2) { $row[1] } else { '' }
                    $problems.Add("docs/features-status.md gives the stage '$stage' under In progress, where a stage is Designing, Awaiting approval, Implementing or Verifying, which ' · Blocked' may follow")
                }

                if ($section.Title -ceq 'Deferred') {
                    if ($row.Count -lt 2 -or -not $row[1]) {
                        $problems.Add("docs/roadmap.md defers $($row[0]) without its reason")
                    }

                    if ($row.Count -lt 3 -or -not $row[2]) {
                        $problems.Add("docs/roadmap.md defers $($row[0]) without the trigger that reopens it")
                    }
                }
            }
        }
    }

    # The changelog's entries: the unreleased one, and each that uses a category. A change is an item of a list.
    $changePattern = '^(?:[-*+]|\d+[.)])\s+(?<change>.*)$'
    $categories = @('Breaking changes', 'Security', 'Added', 'Changed', 'Deprecated', 'Removed', 'Fixed', 'Performance')

    if ($names -ccontains 'CHANGELOG.md') {
        $entries = [System.Collections.Generic.List[object]]::new()

        foreach ($section in Get-MarkdownSection -Line ([System.IO.File]::ReadAllLines((Join-Path $rootPath 'CHANGELOG.md')))) {
            if ($section.Level -eq 2 -and $section.Title -cmatch '^`(?<version>[^`]+)`$') {
                $entries.Add([pscustomobject]@{ Version = $Matches['version']; Section = $section; Categories = [System.Collections.Generic.List[object]]::new() })
            }
            elseif ($section.Level -eq 2) {
                $entries.Add($null)
            }
            elseif ($section.Level -eq 3 -and $entries.Count -gt 0 -and $entries[-1]) {
                $entries[-1].Categories.Add($section)
            }
        }

        $versioned = @($entries | Where-Object { $_ })

        if ($versioned.Count -eq 0) {
            $problems.Add('CHANGELOG.md holds no entry headed by its version, as ## `1.0.0`')
        }

        foreach ($entry in $versioned) {
            $label = "CHANGELOG.md's entry for $($entry.Version)"

            if ($entry.Categories.Count -eq 0) {
                $first = @($entry.Section.Lines | Where-Object { $_.Trim() } | Select-Object -First 1)

                if ($first.Count -eq 1 -and $first[0].Trim() -ceq '*Unreleased*' -and @($entry.Section.Lines | Where-Object { $_.TrimStart() -match $changePattern }).Count -gt 0) {
                    $problems.Add("CHANGELOG.md's unreleased entry, $($entry.Version), gives its changes outside the standard's categories")
                }

                continue
            }

            foreach ($text in $entry.Section.Lines) {
                if ($text -match '^#{3,6}\s') {
                    break
                }

                if ($text -match $changePattern) {
                    $problems.Add("$label gives a change before its first category: $($Matches['change'].Substring(0, [Math]::Min(80, $Matches['change'].Length)))")
                }
            }

            $last = -1

            foreach ($category in $entry.Categories) {
                $position = [array]::IndexOf($categories, $category.Title)

                if ($position -lt 0) {
                    $problems.Add("$label has the category $($category.Title), which isn't one of the standard's eight")
                    continue
                }

                if ($position -le $last) {
                    $problems.Add("$label gives $($category.Title) out of the standard's order, or twice")
                }

                $last = [Math]::Max($last, $position)

                if (@($category.Lines | Where-Object { $_.Trim() }).Count -eq 0) {
                    $problems.Add("$label has an empty $($category.Title)")
                }

                if ($category.Title -ceq 'Breaking changes') {
                    # Each change, a bullet at the category's own level, gives its migration before the next one.
                    $change = $null
                    $hasMigration = $true

                    foreach ($text in @($category.Lines) + @('#')) {
                        if ($text -match $changePattern -or $text -match '^#') {
                            if ($null -ne $change -and -not $hasMigration) {
                                $problems.Add("$label gives a breaking change without its migration: $($change.Substring(0, [Math]::Min(80, $change.Length)))")
                            }

                            $change = if ($text -match $changePattern) { $Matches['change'] } else { $null }
                            $hasMigration = $text -match '\*\*Migration\b'
                        }
                        elseif ($text -match '\*\*Migration\b') {
                            $hasMigration = $true
                        }
                    }
                }
            }
        }
    }
    else {
        $problems.Add('CHANGELOG.md doesn''t exist')
    }

    # A template's placeholder left in a document a repository wrote.
    foreach ($name in $names | Where-Object { $_ -cnotlike 'docs/templates/*' }) {
        foreach ($prose in & $linesOf $name) {
            foreach ($match in [regex]::Matches(($prose -replace '`[^`]*`', ''), '(?<!\$)\{\{[^{}]*\}\}')) {
                $problems.Add("$name leaves a template's placeholder, $($match.Value)")
            }
        }
    }

    [pscustomobject]@{ Documents = $documents.Count; Problems = @($problems); Unrecorded = @($unrecorded) }
}

Export-ModuleMember -Function Test-DocumentLink, Test-DocumentDiagram, Test-DocumentStandard
