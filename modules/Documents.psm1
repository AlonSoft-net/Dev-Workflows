# The links and anchors a repository's documents give, and whether each resolves, whether each Mermaid diagram they
# hold parses and whether they keep the documentation standard, and the conversion of the five records to the form their
# templates give them.

Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'GitHub.psm1')
Import-Module (Join-Path $PSScriptRoot 'ProjectFile.psm1')

# An HTML link: an a element's href or an img element's src, its value in double quotes, in single quotes or bare.
$script:HtmlLinkPattern = '<(?<element>a|img)\s(?:[^>]*?\s)?(?:(?<=<a\s(?:[^>]*?\s)?)href|(?<=<img\s(?:[^>]*?\s)?)src)\s*=\s*(?:"(?<target>[^"]*)"|''(?<target>[^'']*)''|(?<target>[^\s"''>]+))'

# An inline code span, as CommonMark reads one: a run of backticks no backslash escapes, and the text up to a run of
# the same length.
$script:CodeSpanPattern = '(?<![`\\])(?<run>`+)(?!`).+?(?<!`)\k<run>(?!`)'

# A link into a GitHub repository: the repository, as owner/name, the ref, the path, its query and its fragment.
$script:RepositoryLinkPattern = '^https://github\.com/(?<repository>[^/?#]+/[^/?#]+)/(?:blob|tree|raw)/(?<ref>[^/?#]+)/?(?<path>[^?#]*)(?:\?(?<query>[^#]*))?(?:#(?<fragment>.*))?$'

# The repository of the tooling, Dev-Workflows, whose documents a project links to and whose actions its workflows call.
$script:ToolingRepository = 'AlonSoft-net/Dev-Workflows'

# A workflow's call of one of the tooling's actions or workflows: what it calls, the ref it pins, and the comment beside it.
$script:ToolingCallPattern = '^\s*(?:-\s*)?uses:\s*[''"]?AlonSoft-net/Dev-Workflows/(?<called>[^@\s''"]+)@(?<ref>[^\s''"#]+)[''"]?(?:\s+#\s*(?<comment>\S+))?'

# A path into the checkout of one of the tooling's releases, as a command runs from one: the release's tag.
$script:ReleaseCheckoutPattern = '\.dev-workflows[/\\](?<tag>v\d[0-9A-Za-z.+-]*[0-9A-Za-z])'

# The records whose entries tell what happened, past each one's preamble, so a link in one keeps the release it names:
# these, and a history of the project's own at the root, such as VERSION-HISTORY.md.
$script:PastRecord = @('CHANGELOG.md', 'docs/decisions.md', 'docs/requests.md')

# The decision record and the record of requests, each by the path at the root a project kept it at before
# 1.0.0-rc.7, with its path now and what it is.
$script:MovedRecord = [ordered]@{
    'DECISIONS.md' = [pscustomobject]@{ Path = 'docs/decisions.md'; Record = 'the decision record' }
    'REQUESTS.md'  = [pscustomobject]@{ Path = 'docs/requests.md'; Record = 'the record of requests' }
}
$script:HistoryRecordPattern = '^[A-Z0-9]+(?:-[A-Z0-9]+)*-HISTORY\.md$'

# The folders of the documentation structure before 1.0.0-rc.7, each with the folder its documents belong in now.
$script:RetiredFolder = [ordered]@{ 'docs/accepted' = 'docs/proposals'; 'docs/rejected' = 'docs/proposals/rejected' }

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

# The indexes of a Markdown document's lines outside its code blocks, which hold neither headings nor links.
function Get-ProseLineIndex {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $code = [bool[]]::new($Line.Count)

    foreach ($block in Get-CodeBlock -Line $Line) {
        for ($index = $block.Opening; $index -le $block.Closing -and $index -lt $Line.Count; $index++) {
            $code[$index] = $true
        }
    }

    for ($index = 0; $index -lt $Line.Count; $index++) {
        if (-not $code[$index]) {
            $index
        }
    }
}

# The lines of a Markdown document outside its code blocks.
function Get-ProseLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    foreach ($index in Get-ProseLineIndex -Line $Line) {
        $Line[$index]
    }
}

# The links a Markdown document's lines give, outside their inline code: each inline link and image, and each reference
# link or image whose definition the lines hold, with its label, its whitespace made single spaces, its target, and the
# index of the line it starts on. A label holds no bracket, and runs across the lines it wraps over, never past a blank
# line. A target in angle brackets is read within them, spaces and all. Each HTML link follows, an a element's href or
# an img element's src, quoted or not, with no label and its character references decoded.
function Get-MarkdownLink {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    # A link written inside inline code is text, as an example address is.
    $text = @($Line | ForEach-Object { $_ -replace $script:CodeSpanPattern, '' }) -join "`n"
    $keyOf = { param($label) ($label -replace '\s+', ' ').Trim().ToUpperInvariant() }
    $definitions = @{}
    $starts = [System.Collections.Generic.List[int]]::new()
    $starts.Add(0)

    for ($at = $text.IndexOf("`n"); $at -ge 0; $at = $text.IndexOf("`n", $at + 1)) {
        $starts.Add($at + 1)
    }

    $lineOf = { param($offset) $found = $starts.BinarySearch($offset); if ($found -lt 0) { (-bnot $found) - 1 } else { $found } }

    # A definition names its label once; the first wins, as CommonMark reads it. A footnote's label opens with ^.
    foreach ($match in [regex]::Matches($text, '(?m)^ {0,3}\[(?<label>[^\]\^\n][^\]\n]*)\]:[ \t]*(?:<(?<target>[^<>\n]+)>|(?<target>[^\s<>]+))')) {
        $key = & $keyOf $match.Groups['label'].Value

        if (-not $definitions.ContainsKey($key)) {
            $definitions[$key] = $match.Groups['target'].Value
        }
    }

    # A reference is read ahead of the match, so a bracket after a label no definition names can open a link itself.
    $pattern = '(?<image>!?)\[(?<label>(?:[^\[\]\n]|\n(?!\s*\n))*)\](?:\((?:<(?<target>[^<>\n]+)>|(?<target>[^)\s<][^)\s]*))(?:\s+"[^"]*")?\)|(?=\[(?<reference>[^\]\n]*)\])|(?![(:]))'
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
            [pscustomobject]@{ Image = $match.Groups['image'].Value -ceq '!'; Label = $label; Target = $target; Line = & $lineOf $match.Index }
        }
    }

    foreach ($match in [regex]::Matches($text, $script:HtmlLinkPattern, 'IgnoreCase')) {
        [pscustomobject]@{
            Image  = $match.Groups['element'].Value -ieq 'img'
            Label  = ''
            Target = [System.Net.WebUtility]::HtmlDecode($match.Groups['target'].Value)
            Line   = & $lineOf $match.Index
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
            $slug = ConvertTo-HeadingSlug -Title $Matches[1]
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

# The Markdown documents under a root, or with -AnyFile every file, past the folders excluded, sorted by path: in a
# git working tree, those git doesn't ignore, and elsewhere every one, in folders whose names start with a dot too. A
# root its repository ignores is read as a folder of its own.
function Get-RepositoryDocument {
    param(
        [Parameter(Mandatory)] [string] $RootPath,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Exclude,
        [switch] $AnyFile
    )

    # git names a folder outside any working tree in its own words, which it writes in English where LC_ALL is C.
    $language = $env:LC_ALL
    $env:LC_ALL = 'C'

    try {
        $answer = Invoke-GitCommand -Path $RootPath -Arguments 'rev-parse', '--is-inside-work-tree'
    }
    finally {
        $env:LC_ALL = $language
    }

    if ($answer.Code -ne 0 -and $answer.Text -notmatch 'not a git repository') {
        throw "git couldn't tell whether $RootPath is in a working tree, exiting with $($answer.Code): $($answer.Text -replace '\s+', ' ')"
    }

    $inWorkTree = $answer.Code -eq 0 -and ($answer.Output -join '') -ceq 'true'

    # A root its repository ignores, such as a copy under an ignored folder, is read as a folder of its own.
    if ($inWorkTree) {
        $ignoredAnswer = Invoke-GitCommand -Path $RootPath -Arguments 'check-ignore', '-q', '--', '.'

        switch ($ignoredAnswer.Code) {
            0 { $inWorkTree = $false }
            1 { }
            default { throw "git couldn't tell whether its repository ignores ${RootPath}, exiting with $($ignoredAnswer.Code): $($ignoredAnswer.Text -replace '\s+', ' ')" }
        }
    }

    $found = if ($inWorkTree) {
        $listed = Invoke-GitCommand -Path $RootPath -Arguments 'ls-files', '-z', '--cached', '--others', '--exclude-standard'

        if ($listed.Code -ne 0) {
            throw "git couldn't list the files under ${RootPath}, exiting with $($listed.Code): $($listed.ErrorOutput -join ' ')"
        }

        # A tracked document deleted from the working tree is listed too, and left out.
        foreach ($relative in ($listed.Output -join "`n").Split([char] 0, [System.StringSplitOptions]::RemoveEmptyEntries)) {
            $folderNames = @($relative.Split('/') | Select-Object -SkipLast 1)
            $path = Join-Path $RootPath $relative

            if (($AnyFile -or [System.IO.Path]::GetExtension($relative) -eq '.md') -and -not @($folderNames | Where-Object { $Exclude -contains $_ }) -and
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
                elseif ($AnyFile -or $entry.Extension -eq '.md') {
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
    code blocks, and checks each link it gives, inline or by reference, its label wrapped across lines too, and each
    HTML link, an a element's href or an img element's src:

    - A relative link names a file or a folder that exists, and an anchor in it names a heading or an id its
      document holds, as GitHub gives them. Its path is read without a query. A line link, #L<n> or #L<n>-L<m>, into a
      file other than a Markdown document, or into one after a query that holds plain=1, names lines its file holds.
    - A link into the repository, as https://github.com/<repository>/blob/<ref>/<path>, /tree/<ref>/<path> or
      /raw/<ref>/<path>, the repository's name in any case, at the release given or at a branch -Branch names, is
      checked as a relative link is, since the documents reach that branch with the commit checked. One at any other
      ref is checked as the repository's history holds it: the history holds the ref, its origin's branch of that name
      or else a tag, a commit or a branch, the ref holds the path, and the path's document the anchor or the lines. Its path is read without a
      query, such as an image's ?raw=true.
    - A pinned document, one read where it's installed rather than in the repository, links into the repository at
      the release alone, as an absolute link does. A relative link in it fails, but one to an anchor of its own, or
      one within the pinned folder that holds it. A folder is pinned where it's installed whole, and any other
      document by its own path. A pinned path names a document, or a folder that holds one, and never the root.
    - A link into another repository a checkout is given for is checked as that checkout's history holds it, as a
      link into the repository at a tag is. Where the checkout is given with a release, a link into its repository
      names that release, except in an entry of a record of the past, which keeps the ref it names: CHANGELOG.md,
      docs/decisions.md, docs/requests.md or a history named <SUBJECT>-HISTORY.md at the root, such as
      VERSION-HISTORY.md, past the record's preamble, its first second-level heading.
    - In any repository but Dev-Workflows, a link into Dev-Workflows names the release the project follows: the
      release of this tooling, by its VERSION, since a project runs the tooling of the release it follows. A link at
      that release is checked against the tooling's own files, as a relative link is. One at another ref fails, except
      in an entry of a record of the past, and it's checked where a checkout of Dev-Workflows is given.
    - In any repository but Dev-Workflows, a path into the checkout of one of its releases, ~/.dev-workflows/<tag>/ as
      a command runs from one, names the release the project follows, in a document's code too, except in an entry of
      a record of the past.
    - In any repository but Dev-Workflows, each of Dev-Workflows' actions and workflows a file under .github calls is
      pinned to the commit of the release the project follows, with its tag in a comment beside it: the commit the
      tooling's checkout is at, or, where the tooling runs from files without their history, as an action does, one
      commit for every call, the one most calls name.
    - Any other address is left alone.

    Each problem in a link names the document and the line the link starts on, as <document>:<line>.

    Where the root is in a git working tree, the documents it reads are those git doesn't ignore: each one git tracks,
    and each untracked one it doesn't ignore. A root its repository ignores is read as a folder of its own, and a root
    holding no Markdown document is a problem.

    .PARAMETER Root
    The repository's root.

    .PARAMETER Repository
    The repository, as owner/name, whose links are checked: by default, the one the root's origin names, where it names
    one on GitHub.

    .PARAMETER Release
    The tag a link into the repository is checked at as a relative link is, such as v1.0.0-preview.1, and the one a
    pinned document links at; empty names none.

    .PARAMETER Branch
    The branches a link into the repository is checked at as a relative link is: main by default.

    .PARAMETER PinnedPath
    The folders and documents, relative to the root, whose documents link into the repository at the release alone.

    .PARAMETER Checkout
    The checkouts of other repositories the documents link into, each a git working tree whose origin remote names its
    GitHub repository, as <path>, or as <path>=<release> where its links name that release, as a project's links name
    the release it builds against. A path that names none, or a second checkout of one repository, is a problem.

    .PARAMETER Exclude
    The folders whose documents aren't checked, at any depth.

    .EXAMPLE
    (Test-DocumentLink -Root . -Repository <owner>/<repository> -Release v1.0.0-preview.1 -PinnedPath instructions).Problems

    .EXAMPLE
    (Test-DocumentLink -Root . -Repository <owner>/<repository> -Checkout ../<other-repository>=v1.2.0).Problems
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Root,
        [string] $Repository = '',
        [string] $Release = '',
        [string[]] $Branch = @('main'),
        [string[]] $PinnedPath = @(),
        [string[]] $Checkout = @(),
        [string[]] $Exclude = @('.git', '.sandbox', 'node_modules')
    )

    $rootPath = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Root))
    $problems = [System.Collections.Generic.List[string]]::new()
    $anchorCache = @{}
    $commitCache = @{}
    $linkCount = 0
    $pinned = @($PinnedPath | ForEach-Object { $_.Replace('\', '/').TrimEnd('/') -replace '^(?:\./)+', '' })
    $pinnedNamed = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $others = @{}

    foreach ($given in $Checkout) {
        $at = $given.LastIndexOf('=')
        $checkoutRelease = if ($at -gt 0) { $given.Substring($at + 1) } else { '' }
        $checkoutPath = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($(if ($at -gt 0) { $given.Substring(0, $at) } else { $given })))
        # A folder within a working tree would read that tree's origin, so a checkout is a working tree's top.
        $top = if (Test-Path -LiteralPath $checkoutPath -PathType Container) { Invoke-GitCommand -Path $checkoutPath -Arguments 'rev-parse', '--show-toplevel' }
        $isTop = $top -and $top.Code -eq 0 -and [System.IO.Path]::GetFullPath(($top.Output -join '').Trim()).TrimEnd('\', '/') -ieq $checkoutPath.TrimEnd('\', '/')
        $origin = if ($isTop) { Invoke-GitCommand -Path $checkoutPath -Arguments 'remote', 'get-url', 'origin' }
        $remote = Read-GitHubRemote -Url $(if ($origin -and $origin.Code -eq 0) { ($origin.Output -join '').Trim() } else { '' })
        $key = $remote.Repository.ToLowerInvariant()

        if (-not $remote.Url) {
            $problems.Add("The checkout $given is no git working tree's top with an origin remote, where each checkout given is another repository's")
        }
        elseif (-not $remote.Repository) {
            $problems.Add("The checkout $given has the origin $($remote.Url), which names no GitHub repository")
        }
        elseif ($others.ContainsKey($key)) {
            $problems.Add("The checkout $given is a second one of $($remote.Repository), where each repository has one")
        }
        else {
            $others[$key] = [pscustomobject]@{ Repository = $remote.Repository; Path = $checkoutPath; Release = $checkoutRelease; Commits = @{} }
        }
    }

    # A root given no repository is its origin's.
    if (-not $Repository) {
        $rootOrigin = Invoke-GitCommand -Path $rootPath -Arguments 'remote', 'get-url', 'origin'
        if ($rootOrigin.Code -eq 0) { $Repository = (Read-GitHubRemote -Url (($rootOrigin.Output -join '').Trim())).Repository }
    }

    # A project runs the tooling of the release it follows, so the tooling's own files are that release's.
    $follows = $Repository -ine $script:ToolingRepository
    $toolingCommit = ''

    if ($follows) {
        $toolingRoot = Split-Path $PSScriptRoot -Parent
        $versionPath = Join-Path $toolingRoot 'VERSION'

        if (-not (Test-Path -LiteralPath $versionPath -PathType Leaf)) {
            throw "The tooling at $toolingRoot holds no VERSION, which names the release a project that runs it follows."
        }

        $followed = "v$([System.IO.File]::ReadAllText($versionPath).Trim())"
        $toolingTop = Invoke-GitCommand -Path $toolingRoot -Arguments 'rev-parse', '--show-toplevel'

        if ($toolingTop.Code -eq 0 -and [System.IO.Path]::GetFullPath(($toolingTop.Output -join '').Trim()).TrimEnd('\', '/') -ieq $toolingRoot.TrimEnd('\', '/')) {
            $toolingCommit = (Invoke-GitCommand -Path $toolingRoot -Arguments 'rev-parse', 'HEAD').Text.Trim()
        }
    }

    $documents = @(Get-RepositoryDocument -RootPath $rootPath -Exclude $Exclude)

    if ($documents.Count -eq 0) {
        $problems.Add("$rootPath holds no Markdown document to check")
    }

    foreach ($document in $documents) {
        $name = [System.IO.Path]::GetRelativePath($rootPath, $document.FullName).Replace('\', '/')
        $pins = @($pinned | Where-Object { $name -ceq $_ -or $name.StartsWith("$_/", [System.StringComparison]::Ordinal) })
        $isPinned = $pins.Count -gt 0
        foreach ($pin in $pins) { $null = $pinnedNamed.Add($pin) }

        $documentLines = [System.IO.File]::ReadAllLines($document.FullName)
        $proseIndex = @(Get-ProseLineIndex -Line $documentLines)
        $prose = @($proseIndex | ForEach-Object { $documentLines[$_] })
        # A record of the past tells what happened from its first entry, the first second-level heading.
        $isPastRecord = $script:PastRecord -ccontains $name -or $name -cmatch $script:HistoryRecordPattern
        $entriesFrom = @(if ($isPastRecord -and $prose.Count -gt 0) { 0..($prose.Count - 1) | Where-Object { $prose[$_] -cmatch '^## ' } | Select-Object -First 1 })
        $linesBefore = if ($entriesFrom.Count -gt 0) { $proseIndex[$entriesFrom[0]] } else { $documentLines.Count }

        for ($index = 0; $follows -and $index -lt $linesBefore; $index++) {
            foreach ($match in [regex]::Matches($documentLines[$index], $script:ReleaseCheckoutPattern)) {
                if ($match.Groups['tag'].Value -cne $followed) {
                    $problems.Add(("$($name):$($index + 1) names the checkout of $($script:ToolingRepository) $($match.Groups['tag'].Value), where a document outside an " +
                            "entry of a record of the past names the checkout of the release the project follows, $followed"))
                }
            }
        }

        foreach ($link in Get-MarkdownLink -Line $prose) {
            $target = $link.Target
            $at = "$($name):$($proseIndex[$link.Line] + 1)"
            $linkCount++
            $linked = [regex]::Match($target, $script:RepositoryLinkPattern, 'IgnoreCase')
            $linkedRepository = $linked.Groups['repository'].Value
            $inEntry = $entriesFrom.Count -gt 0 -and $link.Line -ge $entriesFrom[0]

            if ($linked.Success) {
                $ref = $linked.Groups['ref'].Value
                $path = $linked.Groups['path'].Value
                $fragment = $linked.Groups['fragment'].Value
                $lastLine = Get-LinkedLine -Path $path -Query $linked.Groups['query'].Value -Fragment $fragment
            }

            if ($linked.Success -and $Repository -and $linkedRepository -ieq $Repository) {
                if ($isPinned -and (-not $Release -or $ref -cne $Release)) {
                    $problems.Add("$at links to $target, and a pinned document links into $Repository at its release, $Release, alone")
                    continue
                }

                if (-not ($Release -and $ref -ceq $Release) -and $Branch -cnotcontains $ref) {
                    $problem = Test-HistoryLink -Root $rootPath -Ref $ref -Path $path -Fragment $fragment -LastLine $lastLine -CommitCache $commitCache -AnchorCache $anchorCache

                    if ($problem) {
                        $problems.Add("$at links to $target, and $problem")
                    }

                    continue
                }

                $resolved = [System.IO.Path]::GetFullPath((Join-Path $rootPath ([uri]::UnescapeDataString($path))))
            }
            elseif ($linked.Success -and $follows -and $linkedRepository -ieq $script:ToolingRepository -and ($ref -ceq $followed -or -not $inEntry)) {
                if ($ref -cne $followed) {
                    $problems.Add(("$at links to $target, where a link into $($script:ToolingRepository) outside an entry " +
                            "of a record of the past names the release the project follows, $followed"))
                    continue
                }

                $resolved = [System.IO.Path]::GetFullPath((Join-Path $toolingRoot ([uri]::UnescapeDataString($path))))
            }
            elseif ($linked.Success -and $others.ContainsKey($linkedRepository.ToLowerInvariant())) {
                $other = $others[$linkedRepository.ToLowerInvariant()]

                if ($other.Release -and $ref -cne $other.Release -and -not $inEntry) {
                    $problems.Add("$at links to $target, where a link into $($other.Repository) outside an entry of a record of the past names the release its checkout is given at, $($other.Release)")
                    continue
                }

                $problem = Test-HistoryLink -Root $other.Path -Name $other.Repository -Ref $ref -Path $path -Fragment $fragment -LastLine $lastLine -CommitCache $other.Commits -AnchorCache $anchorCache

                if ($problem) {
                    $problems.Add("$at links to $target, and $problem")
                }

                continue
            }
            elseif ($target -match '^[a-z][a-z0-9+.-]*:') {
                continue
            }
            else {
                $path, $fragment = $target -split '#', 2
                $path, $query = $path -split '\?', 2
                $lastLine = Get-LinkedLine -Path $path -Query $query -Fragment $fragment
                $resolved = if ($path) {
                    [System.IO.Path]::GetFullPath((Join-Path $document.DirectoryName ([uri]::UnescapeDataString($path))))
                }
                else {
                    $document.FullName
                }

                if ($isPinned -and $path) {
                    $within = [System.IO.Path]::GetRelativePath($rootPath, $resolved).Replace('\', '/')
                    $folders = @($pins | Where-Object { $_ -cne $name -and $within.StartsWith("$_/", [System.StringComparison]::Ordinal) })

                    if ($folders.Count -eq 0) {
                        $inFolder = @($pins | Where-Object { $_ -cne $name }).Count -gt 0
                        $exception = if ($inFolder) { 'within the pinned folder that holds it' } else { 'to an anchor of its own' }
                        $problems.Add(("$at links to $target relatively, where a pinned document links into $Repository absolutely, " +
                                "at its release, $Release, except $exception"))
                        continue
                    }
                }
            }

            if (-not (Test-Path -LiteralPath $resolved)) {
                $problems.Add("$at links to $target, and $path doesn't exist")
            }
            elseif ($lastLine -gt 0) {
                $lineCount = if (Test-Path -LiteralPath $resolved -PathType Leaf) { [System.IO.File]::ReadAllLines($resolved).Count } else { 0 }

                if ($lineCount -lt $lastLine) {
                    $problems.Add("$at links to $target, and its document has $lineCount lines, fewer than line $lastLine")
                }
            }
            elseif ($fragment -and $resolved.EndsWith('.md')) {
                if (-not $anchorCache.ContainsKey($resolved)) {
                    $anchorCache[$resolved] = Get-MarkdownAnchor -Line ([System.IO.File]::ReadAllLines($resolved))
                }

                if (-not $anchorCache[$resolved].Contains($fragment)) {
                    $problems.Add("$at links to $target, and its document doesn't have a heading or id #$fragment")
                }
            }
        }
    }

    # Each call of the tooling's actions and workflows pins the release the project follows, by its commit.
    $github = Join-Path $rootPath '.github'
    $calls = @(if ($follows -and (Test-Path -LiteralPath $github -PathType Container)) {
            foreach ($workflow in Get-ChildItem -LiteralPath $github -Recurse -File | Where-Object Extension -In '.yml', '.yaml' | Sort-Object FullName) {
                $workflowName = [System.IO.Path]::GetRelativePath($rootPath, $workflow.FullName).Replace('\', '/')
                $workflowLines = [System.IO.File]::ReadAllLines($workflow.FullName)

                for ($index = 0; $index -lt $workflowLines.Count; $index++) {
                    $call = [regex]::Match($workflowLines[$index], $script:ToolingCallPattern, 'IgnoreCase')

                    if ($call.Success) {
                        [pscustomobject]@{ Where = "$($workflowName):$($index + 1)"; Called = $call.Groups['called'].Value; Ref = $call.Groups['ref'].Value; Comment = $call.Groups['comment'].Value }
                    }
                }
            }
        })
    # Without the tooling's history, the commit most calls name stands for the release's, so a call unlike it is named.
    $pinnedCommit = if ($toolingCommit) { $toolingCommit } elseif ($calls.Count -gt 0) { @($calls | Group-Object Ref -CaseSensitive -NoElement | Sort-Object Count -Descending -Stable)[0].Name }

    $unpinned = @($calls | Where-Object {
            $_.Ref -cnotmatch '^[0-9a-f]{40}$' -or $_.Ref -cne $pinnedCommit -or $_.Comment -cne $followed
        })

    foreach ($call in $unpinned) {
        $commitNamed = if ($toolingCommit) { "its commit, $toolingCommit" } else { "one commit, $pinnedCommit, which most calls name" }
        $comment = if ($call.Comment) { " # $($call.Comment)" } else { '' }
        $problems.Add(("$($call.Where) calls $($script:ToolingRepository)/$($call.Called)@$($call.Ref)$comment, where a call pins the release the project " +
                "follows, $followed, by $commitNamed, with the tag in a comment beside it"))
    }

    foreach ($pin in $pinned | Where-Object { -not $pinnedNamed.Contains($_) }) {
        $problem = if ($pin -cin '.', '') {
            'A pinned path names the root, which would pin every document, where it names each document that ships, or its folder'
        }
        else {
            "The pinned path $pin names no document the check reads, where a pinned path names a document, or a folder that holds one"
        }

        $problems.Add($problem)
    }

    [pscustomobject]@{ Documents = $documents.Count; Links = $linkCount; Problems = @($problems) }
}

# The GitHub repository a remote's URL names, as owner/name, empty where it names none, and the URL without the
# credentials an address can carry, so neither is shown with them.
function Read-GitHubRemote {
    param([AllowEmptyString()] [string] $Url)

    $shown = $Url -replace '^(https?://)[^/]*@', '$1'
    $named = [regex]::Match($shown, '^(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)(?<repository>[^/]+/[^/]+?)(?:\.git)?/?$', 'IgnoreCase')
    [pscustomobject]@{ Url = $shown; Repository = $(if ($named.Success) { $named.Groups['repository'].Value } else { '' }) }
}

# The extensions of the markup GitHub renders rather than shows as its source, as github/markup lists them.
$script:RenderedExtensions = @(
    '.md', '.markdown', '.mdown', '.mkdn', '.mkd', '.textile', '.rdoc', '.org', '.creole', '.mediawiki', '.wiki', '.rst',
    '.asciidoc', '.adoc', '.asc', '.pod'
)

# The last line a GitHub line link names, #L<n> or #L<n>-L<m>, into a file GitHub shows as its source with its lines:
# any file but one in a markup GitHub renders, and a rendered file after a query that holds plain=1. An empty path is
# the linking document itself, a Markdown document. 0 for any other link, whose fragment names a heading or an id.
function Get-LinkedLine {
    param(
        [AllowNull()] [AllowEmptyString()] [string] $Path,
        [AllowNull()] [AllowEmptyString()] [string] $Query,
        [AllowNull()] [AllowEmptyString()] [string] $Fragment
    )

    $rendered = -not $Path -or $script:RenderedExtensions -contains [System.IO.Path]::GetExtension("$Path")
    $showsSource = -not $rendered -or ($Query -and @($Query -split '&') -ccontains 'plain=1')

    if ($showsSource -and $Fragment -cmatch '^L(?<first>[1-9]\d*)(?:-L(?<last>[1-9]\d*))?$') {
        [Math]::Max([int] $Matches['first'], $(if ($Matches['last']) { [int] $Matches['last'] } else { 0 }))
    }
    else {
        0
    }
}

# What's wrong with a link into a repository at a ref its history is read at, or nothing where the history holds the
# ref, the ref the path, and the path's document the anchor, or the lines a line link names. A ref is read as the
# origin's branch of that name, as GitHub serves the branch and a checkout made for a run holds it, and otherwise as a
# tag, a commit or a local branch. The commit each ref names, and the anchors of each document read, are kept in the
# caches given.
function Test-HistoryLink {
    param(
        [Parameter(Mandatory)] [string] $Root,
        [string] $Name = 'the repository',
        [Parameter(Mandatory)] [string] $Ref,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Path,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Fragment,
        [int] $LastLine = 0,
        [Parameter(Mandatory)] [hashtable] $CommitCache,
        [Parameter(Mandatory)] [hashtable] $AnchorCache
    )

    if (-not $CommitCache.ContainsKey($Ref)) {
        $CommitCache[$Ref] = ''

        # A ref that starts with a dash would be read as an option, and names no commit.
        foreach ($revision in @(if (-not $Ref.StartsWith('-')) { "refs/remotes/origin/$Ref^{commit}", "$Ref^{commit}" })) {
            $commit = Invoke-GitCommand -Path $Root -Arguments 'rev-parse', '--verify', '--quiet', $revision

            if ($commit.Code -eq 0 -and $commit.Output) {
                $CommitCache[$Ref] = ($commit.Output -join '').Trim()
                break
            }
        }
    }

    if (-not $CommitCache[$Ref]) {
        return "$Name's history doesn't hold $Ref"
    }

    $object = "$($CommitCache[$Ref]):$([uri]::UnescapeDataString($Path).TrimEnd('/'))"
    $type = Invoke-GitCommand -Path $Root -Arguments 'cat-file', '-t', $object

    if ($type.Code -ne 0) {
        return "$Path doesn't exist at $Ref"
    }

    if ($LastLine -gt 0) {
        $lineCount = if (($type.Output -join '') -ceq 'blob') { @((Invoke-GitCommand -Path $Root -Arguments 'cat-file', 'blob', $object).Output).Count } else { 0 }

        if ($lineCount -lt $LastLine) {
            return "its document at $Ref has $lineCount lines, fewer than line $LastLine"
        }
    }
    elseif ($Fragment -and ($type.Output -join '') -ceq 'blob' -and $Path.EndsWith('.md')) {
        if (-not $AnchorCache.ContainsKey($object)) {
            $blob = Invoke-GitCommand -Path $Root -Arguments 'cat-file', 'blob', $object

            if ($blob.Code -ne 0) {
                throw "git couldn't read $Path at $Ref, exiting with $($blob.Code): $($blob.ErrorOutput -join ' ')"
            }

            $AnchorCache[$object] = Get-MarkdownAnchor -Line $blob.Output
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

    # The install is the check's own, which a command's -WhatIf, made global by pwsh -File, never describes.
    $WhatIfPreference = $false

    $node = Get-Command -Name node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1

    if (-not $node) {
        throw "Node.js isn't installed, and it runs the parser of the documents' Mermaid diagrams: install Node.js 20.19 or later in 20, 22.13 or later in 22, or 24 or later"
    }

    $version = Invoke-NativeCommand -Command $node.Source -Arguments '--version'
    $written = ($version.Output -join '').Trim()

    if ($version.Code -ne 0 -or $written -notmatch '^v(\d+)\.(\d+)\.') {
        throw "Node.js at $($node.Source) didn't give its version, exiting with $($version.Code): $($version.Text)"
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

                $installing = Invoke-NativeCommand -Command $npm.Source -Arguments 'ci', '--prefix', $folder, '--ignore-scripts', '--no-audit', '--no-fund', '--loglevel=error'

                if ($installing.Code -ne 0) {
                    throw "npm couldn't install the parser of the documents' Mermaid diagrams into ${folder}, exiting with $($installing.Code): $($installing.Text -replace '\s+', ' ')"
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

    $parsed = Invoke-NativeCommand -Command $Parser.Node -Arguments $Parser.Script -StandardInput $sources

    if ($parsed.Code -ne 0) {
        throw "The parser of the documents' Mermaid diagrams failed with exit code $($parsed.Code): $($parsed.ErrorOutput -join ' ')"
    }

    $verdicts = @(($parsed.Output -join "`n") | ConvertFrom-Json)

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

# The lines of a Markdown document outside its code blocks and its HTML comments, as CommonMark reads them: a comment
# that opens a line, past any indentation, runs to the line that closes it, and is left out with it, and one within
# a line, outside inline code, is taken out up to its --> on that line. A <!-- that no --> on its line closes is text.
function Get-UncommentedProseLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $masked = Get-MaskedProseLine -Line $Line

    foreach ($prose in $masked) {
        if ($null -ne $prose) {
            $prose
        }
    }
}

# The lines of a Markdown document as Get-UncommentedProseLine reads them, each in its place, and null for each line in
# a code block or an HTML comment, so every line keeps its index.
function Get-MaskedProseLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $masked = [object[]]::new($Line.Count)
    $inComment = $false
    $spanPattern = "(?<code>$script:CodeSpanPattern)|<!--.*?-->"

    foreach ($index in Get-ProseLineIndex -Line $Line) {
        $prose = $Line[$index]

        if ($inComment -or $prose -match '^\s*<!--') {
            $inComment = $prose -notmatch '-->'
            continue
        }

        # A line without a comment's opening reads as it is, and a script block per line would cost seconds in a long
        # document.
        $masked[$index] = if ($prose.Contains('<!--')) {
            [regex]::Replace($prose, $spanPattern, { param($match) if ($match.Groups['code'].Success) { $match.Value } else { '' } })
        }
        else {
            $prose
        }
    }

    , $masked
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

# A section's table, read as the standard's records give one: the header's cells of the first table in it, a header
# row, its delimiter row and the rows that follow without a break, and each row's of every table in it with that
# header, as a section grouped under lower headings holds one, or None or Unknown where it holds no table and opens
# with that word.
function Get-SectionTable {
    param([Parameter(Mandatory)] [object] $Section)

    $cellsOf = { param($row) , @($row.Trim().Trim('|') -split '(?<!\\)\|' | ForEach-Object { $_.Trim() }) }
    $lines = @($Section.Lines)
    $header = @()
    $rows = [System.Collections.Generic.List[object]]::new()

    for ($index = 0; $index + 1 -lt $lines.Count; $index++) {
        if ($lines[$index].Contains('|') -and $lines[$index + 1].Contains('|') -and $lines[$index + 1] -match '^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$') {
            $cells = & $cellsOf $lines[$index]

            if ($header.Count -eq 0) {
                $header = $cells
            }

            $isSame = ($cells -join "`n") -ceq ($header -join "`n")

            for ($row = $index + 2; $row -lt $lines.Count -and $lines[$row].Contains('|') -and $lines[$row].Trim(); $row++) {
                if ($isSame) {
                    $rows.Add((& $cellsOf $lines[$row]))
                }
            }

            $index = $row
        }
    }

    $first = @($lines | Where-Object { $_.Trim() } | Select-Object -First 1)

    [pscustomobject]@{
        IsNone    = $header.Count -eq 0 -and $first.Count -eq 1 -and $first[0].Trim() -cmatch '^\*?None\.?\*?$'
        IsUnknown = $header.Count -eq 0 -and $first.Count -eq 1 -and $first[0].Trim() -cmatch '^\*?Unknown\.?\*?$'
        Header    = $header
        Rows      = @($rows)
    }
}

# A link to an anchor of the same document, as a decision record's lifecycle line and index give one: its title, the
# text between its brackets, and its anchor.
$script:AnchorLinkPattern = '\[(?<title>[^\[\]]+)\]\(#(?<anchor>[^)\s]+)\)'
$script:RecordDatePattern = '(?:January|February|March|April|May|June|July|August|September|October|November|December) \d{1,2}, \d{4}'

# The anchor GitHub gives a heading's title, before it numbers a repeat.
function ConvertTo-HeadingSlug {
    param([Parameter(Mandatory)] [string] $Title)

    # A link gives its text and an HTML tag is dropped outside inline code alone, so a code span keeps its brackets'
    # text, and a link's text keeps its code spans.
    $linked = $Title -replace '(`[^`]*`)|\[([^\]]*)\]\([^)]*\)', { if ($_.Groups[1].Success) { $_.Value } else { $_.Groups[2].Value } }
    $heading = -join @($linked -split '(`[^`]*`)' | ForEach-Object { if ($_ -match '^`') { $_ } else { $_ -replace '<[^>]+>', '' } })
    ($heading.ToLowerInvariant() -replace '[^\p{L}\p{Mn}\p{Nd}\p{Pc} -]', '') -replace ' ', '-'
}

# A decision record, from its lines outside code and HTML comments: its sections at every level, each with its anchor,
# numbered from its second repeat as GitHub numbers it, and its second-level headings, each a section or an entry, in
# order. Index and Decisions by area are sections, and every other second-level heading is an entry, whose first
# paragraph, wholly emphasized, is its line, which ends with its force. Each entry carries its force, the entries that
# superseded it, the entries it supersedes, and what's wrong with its line.
function Read-DecisionRecord {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $all = @(Get-MarkdownSection -Line $Line)
    $repeats = @{}
    $full = "^Superseded(?: on $script:RecordDatePattern,|, its date not recorded,)? by $script:AnchorLinkPattern$"
    $partial = "^Superseded in part(?: on $script:RecordDatePattern,|, its date not recorded,)? by ${script:AnchorLinkPattern}: (?<part>\S.*)$"

    foreach ($section in $all) {
        $slug = ConvertTo-HeadingSlug -Title $section.Title
        $count = if ($repeats.ContainsKey($slug)) { $repeats[$slug] } else { 0 }
        $repeats[$slug] = $count + 1
        $section | Add-Member -NotePropertyName Slug -NotePropertyValue $slug
        $section | Add-Member -NotePropertyName Anchor -NotePropertyValue $(if ($count -eq 0) { $slug } else { "$slug-$count" })
    }

    $headings = foreach ($section in $all | Where-Object Level -EQ 2) {
        $lines = @($section.Lines)
        $first = [System.Collections.Generic.List[string]]::new()

        foreach ($text in $lines) {
            if ($text -match '^#{1,6}\s') { break }
            if (-not $text.Trim()) { if ($first.Count -gt 0) { break } else { continue } }
            $first.Add($text.Trim())
        }

        $paragraph = $first -join ' '
        $isEntry = $section.Title -cnotin 'Index', 'Decisions by area'
        $hasLine = $paragraph -match '^\*(?!\*)(?<inner>.*[^*\s])\*$'
        $entry = [pscustomobject]@{
            Title              = $section.Title
            Slug               = $section.Slug
            Anchor             = $section.Anchor
            Section            = $section
            IsEntry            = $isEntry
            Force              = ''
            By                 = @()
            Supersedes         = @()
            UnlinkedSupersedes = @()
            Fault              = ''
        }

        if ($isEntry -and -not $hasLine) {
            $entry.Fault = 'it gives no line: the first paragraph under its heading, wholly emphasized in single asterisks, ending with its force'
        }
        elseif ($isEntry) {
            # A part replaced may itself hold a middle dot, so a segment after a partial force that opens no force is
            # that part's.
            $segments = [System.Collections.Generic.List[string]]::new()

            foreach ($segment in $Matches['inner'] -split ' · ') {
                if ($segments.Count -gt 0 -and $segments[-1] -cmatch '^Superseded in part[ ,]' -and $segment -cnotmatch '^(In force$|Superseded[ ,])') {
                    $segments[$segments.Count - 1] = "$($segments[-1]) · $segment"
                }
                else {
                    $segments.Add($segment)
                }
            }

            $segments = @($segments)
            $by = [System.Collections.Generic.List[object]]::new()
            $taken = 0

            if ($segments[-1] -ceq 'In force') {
                $entry.Force = 'In force'
                $taken = 1
            }
            elseif ($segments[-1] -cmatch $full) {
                $entry.Force = 'Superseded'
                $by.Add([pscustomobject]@{ Anchor = $Matches['anchor']; Part = '' })
                $taken = 1
            }
            else {
                for ($index = $segments.Count - 1; $index -ge 0 -and $segments[$index] -cmatch $partial; $index--) {
                    $by.Insert(0, [pscustomobject]@{ Anchor = $Matches['anchor']; Part = $Matches['part'] })
                    $taken++
                }

                if ($taken -gt 0) {
                    $entry.Force = 'Superseded in part'
                }
            }

            $earlier = @($segments | Select-Object -SkipLast $taken | Where-Object { $_ -cmatch '^(In force$|Superseded[ ,])' })

            if (-not $entry.Force) {
                $entry.Fault = 'its line doesn''t end with its force: In force, Superseded by the entry that replaced it, or Superseded in part by each entry that replaced a part, naming the part'
            }
            elseif ($earlier.Count -gt 0) {
                $entry.Fault = "its line gives more than one force: $(@($earlier) + @($segments | Select-Object -Last $taken) -join ' · ')"
            }

            $entry.By = @($by)

            # Each Supersedes bullet, with its continuation lines, indented or not, and in part right after its colon for
            # every link it gives outside inline code.
            $supersedes = [System.Collections.Generic.List[object]]::new()
            $unlinked = [System.Collections.Generic.List[string]]::new()
            $continues = { param($following) $following.Trim() -and ($following -match '^\s' -or $following -notmatch '^(?:[-*+]|\d+[.)])\s|^#') }

            for ($index = 0; $index -lt $lines.Count; $index++) {
                if ($lines[$index] -cnotmatch '^- \*\*Supersedes:\*\*(?<rest>.*)$') { continue }

                $text = [System.Text.StringBuilder]::new($Matches['rest'])

                for ($next = $index + 1; $next -lt $lines.Count -and (& $continues $lines[$next]); $next++) {
                    $null = $text.Append(' ').Append($lines[$next].Trim())
                }

                $isPartial = $text.ToString() -cmatch '^\s*in part\b'
                $links = [regex]::Matches(($text.ToString() -replace $script:CodeSpanPattern, ''), '\]\(#(?<anchor>[^)\s]+)\)')

                foreach ($match in $links) {
                    $supersedes.Add([pscustomobject]@{ Anchor = $match.Groups['anchor'].Value; IsPartial = $isPartial })
                }

                if ($links.Count -eq 0) {
                    $unlinked.Add($text.ToString().Trim())
                }
            }

            $entry.Supersedes = @($supersedes)
            $entry.UnlinkedSupersedes = @($unlinked)
        }

        $entry
    }

    [pscustomobject]@{ Sections = $all; Headings = @($headings) }
}

# What's wrong with a decision record, from its lines outside code and HTML comments: each entry's force, each
# supersession linked both ways in agreeing forms, an entry superseded in full read as in force or indexed, the index
# where the record has one, and a repeated anchor.
function Get-DecisionRecordProblem {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line, [string] $Name = 'docs/decisions.md')

    $record = Read-DecisionRecord -Line $Line
    $headings = $record.Headings
    $entries = @($headings | Where-Object IsEntry)
    $byAnchor = @{}
    $all = $record.Sections

    foreach ($entry in $entries) {
        $byAnchor[$entry.Anchor] = $entry
    }

    # Each explicit id names the entry it stands in. An id on lines of its own just before a heading names that
    # heading's entry, as an id written above its heading does.
    $idPattern = '<a\s+(?:id|name)="([^"]+)"'
    $idsAlone = '^\s*(?:<a\s+(?:id|name)="[^"]+"[^>]*>\s*(?:</a>)?\s*)+$'
    $current = $null
    $pending = [System.Collections.Generic.List[string]]::new()
    $levelTwo = 0

    foreach ($prose in Get-UncommentedProseLine -Line $Line) {
        $ids = @(foreach ($match in [regex]::Matches($prose, $idPattern)) { $match.Groups[1].Value })

        if ($prose -match '^(#{1,6})\s+(.+?)\s*#*\s*$') {
            $level = $Matches[1].Length

            if ($level -le 2) {
                $current = if ($level -eq 2) { @($headings[$levelTwo++]) | Where-Object IsEntry }
            }
        }
        elseif ($prose -match $idsAlone) {
            $pending.AddRange([string[]] $ids)
            continue
        }
        elseif (-not $prose.Trim()) {
            continue
        }

        foreach ($id in @($pending) + $ids) {
            if ($current) {
                $byAnchor[$id] = $current
            }
        }

        $pending.Clear()
    }

    foreach ($id in $pending) {
        if ($current) {
            $byAnchor[$id] = $current
        }
    }

    $label = { param($entry) "$Name's entry '$($entry.Title)'" }

    # The lifecycle: each entry's force.
    foreach ($entry in $entries | Where-Object Fault) {
        "$(& $label $entry): $($entry.Fault)"
    }

    # Supersession pairs, from the superseded entry's force.
    foreach ($entry in $entries) {
        foreach ($by in $entry.By) {
            $replacement = $byAnchor[$by.Anchor]

            if (-not $replacement) {
                "$(& $label $entry) reads superseded by #$($by.Anchor), which names no entry"
                continue
            }

            $back = @($replacement.Supersedes | Where-Object { $byAnchor[$_.Anchor] -eq $entry })
            $kind = if ($by.Part) { 'in part' } else { 'in full' }

            if ($back.Count -eq 0) {
                "$(& $label $entry) reads superseded $kind by '$($replacement.Title)', whose Supersedes doesn't link it back"
            }
            elseif (@($back | Where-Object { $_.IsPartial -eq [bool] $by.Part }).Count -eq 0) {
                "$(& $label $entry) reads superseded $kind by '$($replacement.Title)', whose Supersedes names it $(if ($by.Part) { 'in full' } else { 'in part' })"
            }
        }
    }

    # Supersession pairs, from the replacement's Supersedes, and an entry superseded in full read as in force.
    foreach ($replacement in $entries) {
        foreach ($link in $replacement.Supersedes) {
            $entry = $byAnchor[$link.Anchor]

            if (-not $entry) {
                "$(& $label $replacement) supersedes #$($link.Anchor), which names no entry"
                continue
            }

            if (@($entry.By | Where-Object { $byAnchor[$_.Anchor] -eq $replacement }).Count -gt 0) {
                continue
            }

            if (-not $link.IsPartial -and $entry.Force -ceq 'In force') {
                "$(& $label $entry) reads In force, and '$($replacement.Title)' supersedes it in full"
            }
            else {
                "$(& $label $replacement) supersedes '$($entry.Title)' $(if ($link.IsPartial) { 'in part' } else { 'in full' }), and that entry's force doesn't link it"
            }
        }

        foreach ($text in $replacement.UnlinkedSupersedes) {
            "$(& $label $replacement) gives a Supersedes that links no entry as [<title>](#<anchor>): $text"
        }
    }

    # The index, where the record has one: the areas at the record's end, and the table of them.
    $index = @($headings | Where-Object { -not $_.IsEntry -and $_.Title -ceq 'Index' })
    $byArea = @($headings | Where-Object { -not $_.IsEntry -and $_.Title -ceq 'Decisions by area' })

    if ($index.Count -gt 0 -or $byArea.Count -gt 0) {
        if ($byArea.Count -eq 0) {
            "$Name has an Index and no Decisions by area section, where each area lists its entries"
        }

        if ($index.Count -eq 0) {
            "$Name has a Decisions by area section and no Index, whose table links each area"
        }

        $areas = [System.Collections.Generic.List[object]]::new()
        $isInByArea = $false

        foreach ($section in $all) {
            if ($section.Level -eq 2) { $isInByArea = $byArea.Count -gt 0 -and $section -eq $byArea[0].Section }
            elseif ($section.Level -eq 3 -and $isInByArea) { $areas.Add($section) }
        }

        $listed = @{}

        if ($byArea.Count -gt 0 -and $areas.Count -eq 0) {
            "$Name's Decisions by area holds no area, a third-level heading over a list of its entries"
        }

        foreach ($area in $areas) {
            $items = @($area.Lines | Where-Object { $_ -match '^\s*(?:[-*+]|\d+[.)])\s+' })

            if ($items.Count -eq 0) {
                "$Name's area '$($area.Title)' lists no entry"
            }

            foreach ($item in $items) {
                $anchors = @([regex]::Matches($item, '\]\(#(?<anchor>[^)\s]+)\)') | ForEach-Object { $_.Groups['anchor'].Value })

                if ($anchors.Count -eq 0) {
                    "$Name's area '$($area.Title)' lists an item that links no entry: $($item.Trim())"
                }

                foreach ($anchor in $anchors) {
                    $entry = $byAnchor[$anchor]

                    if (-not $entry) {
                        "$Name's area '$($area.Title)' links #$anchor, which names no entry"
                        continue
                    }

                    $listed[$entry.Anchor] = 1 + $(if ($listed.ContainsKey($entry.Anchor)) { $listed[$entry.Anchor] } else { 0 })
                }
            }
        }

        foreach ($entry in $entries) {
            $count = if ($listed.ContainsKey($entry.Anchor)) { $listed[$entry.Anchor] } else { 0 }

            if ($entry.Force -ceq 'Superseded') {
                if ($count -gt 0) { "$Name's index lists '$($entry.Title)', which is superseded in full" }
            }
            elseif ($count -eq 0) {
                "$Name's index doesn't list '$($entry.Title)'"
            }
            elseif ($count -gt 1) {
                "$Name's index lists '$($entry.Title)' $count times, where it lists an entry once"
            }
        }

        if ($index.Count -gt 0) {
            $table = Get-SectionTable -Section $index[0].Section
            $linked = [System.Collections.Generic.HashSet[string]]::new()

            foreach ($cell in @($table.Rows | ForEach-Object { $_ })) {
                foreach ($match in [regex]::Matches($cell, '\]\(#(?<anchor>[^)\s]+)\)')) {
                    $null = $linked.Add($match.Groups['anchor'].Value)
                }
            }

            foreach ($area in $areas | Where-Object { -not $linked.Contains($_.Anchor) }) {
                "$Name's Index table doesn't link the area '$($area.Title)'"
            }
        }
    }

    # Unique anchors: no two headings, one of them an entry, give one anchor, and no explicit id repeats.
    $entrySlugs = [System.Collections.Generic.HashSet[string]]::new([string[]] @($entries | ForEach-Object { $_.Slug }))

    $repeated = @($all | Group-Object -Property Slug -CaseSensitive | Where-Object {
            $_.Count -gt 1 -and $entrySlugs.Contains($_.Name)
        })

    foreach ($group in $repeated) {
        "$Name has $($group.Count) headings that give the anchor #$($group.Name), which GitHub numbers, so a link to one can reach another: $(@($group.Group | ForEach-Object { "'$($_.Title)'" }) -join ', ')"
    }

    $slugs = [System.Collections.Generic.HashSet[string]]::new([string[]] @($all | ForEach-Object { $_.Slug }))
    $ids = @(foreach ($prose in $Line) { foreach ($match in [regex]::Matches($prose, '<a\s+(?:id|name)="([^"]+)"')) { $match.Groups[1].Value } })

    foreach ($group in $ids | Group-Object -CaseSensitive | Where-Object Count -GT 1) {
        "$Name gives the id #$($group.Name) $($group.Count) times"
    }

    foreach ($id in $ids | Select-Object -Unique | Where-Object { $slugs.Contains($_) }) {
        "$Name gives the id #$id, which a heading gives too"
    }
}

# A Markdown text as plain text: a link's or an image's label in its place, without inline code's backticks, emphasis
# markers or HTML tags, its whitespace made single spaces.
function ConvertTo-PlainText {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $plain = $Text -replace '!?\[([^\]]*)\]\([^)]*\)', '$1' -replace '!?\[([^\]]*)\]\[[^\]]*\]', '$1' -replace '<[^>]+>', '' -replace '`', '' -replace '(\*\*|__|\*|~~)', ''
    ($plain -replace '\s+', ' ').Trim()
}

# The tables of a Markdown document, from its lines outside code and HTML comments: each with the heading it's under
# and the cells of each row, its header aside.
function Get-MarkdownTable {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $cellsOf = { param($row) , @($row.Trim().Trim('|') -split '(?<!\\)\|' | ForEach-Object { $_.Trim() }) }
    $heading = ''

    for ($index = 0; $index -lt $Line.Count; $index++) {
        if ($Line[$index] -match '^#{1,6}\s+(.+?)\s*#*\s*$') {
            $heading = $Matches[1]
            continue
        }

        if ($index + 1 -lt $Line.Count -and $Line[$index].Contains('|') -and $Line[$index + 1].Contains('|') -and $Line[$index + 1] -match '^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$') {
            $rows = [System.Collections.Generic.List[object]]::new()
            $row = $index + 2

            for (; $row -lt $Line.Count -and $Line[$row].Contains('|') -and $Line[$row].Trim(); $row++) {
                $rows.Add((& $cellsOf $Line[$row]))
            }

            [pscustomobject]@{ Heading = $heading; Header = & $cellsOf $Line[$index]; Rows = @($rows) }
            $index = $row - 1
        }
    }
}

# What's wrong with the shape of a repository's decision record, roadmap and changelog, each a problem: a table that
# holds decisions as its rows, one whose header names a Decision column; a decision record over 50 entries or 64 KB with
# no index; and a table cell over 400 characters of plain text in the decision record, the roadmap or a changelog
# entry's Work table.
function Get-RecordShapeProblem {
    param(
        [Parameter(Mandatory)] [string] $RootPath,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Name
    )

    $linesOf = { param($name) @(Get-UncommentedProseLine -Line ([System.IO.File]::ReadAllLines((Join-Path $RootPath $name)))) }
    $roadmap = 'docs/roadmap.md'
    $decisions = 'docs/decisions.md'

    # Decisions held as a table's rows, where each is an entry of its own.
    if ($Name -ccontains $decisions) {
        foreach ($table in Get-MarkdownTable -Line @(& $linesOf $decisions)) {
            if (@($table.Header | Where-Object { (ConvertTo-PlainText -Text $_) -ieq 'Decision' }).Count -gt 0) {
                "$decisions holds decisions as the $(@($table.Rows).Count) rows of the table under $($table.Heading), where each decision is an entry of its own"
            }
        }
    }

    # A long cell, in the roadmap's tables and the decision record's.
    foreach ($document in $roadmap, $decisions | Where-Object { $Name -ccontains $_ }) {
        foreach ($table in Get-MarkdownTable -Line @(& $linesOf $document)) {
            foreach ($row in $table.Rows) {
                foreach ($cell in $row) {
                    $length = (ConvertTo-PlainText -Text $cell).Length

                    if ($length -gt 400) {
                        "$document's table under $($table.Heading) has a cell of $length characters, over 400, in the row $(ConvertTo-PlainText -Text $row[0])"
                    }
                }
            }
        }
    }

    # A long cell in a changelog entry's Work table.
    if ($Name -ccontains 'CHANGELOG.md') {
        $version = ''

        foreach ($section in Get-MarkdownSection -Line ([System.IO.File]::ReadAllLines((Join-Path $RootPath 'CHANGELOG.md')))) {
            if ($section.Level -eq 2) { $version = $section.Title.Trim('`') }
            if ($section.Level -ne 3 -or $section.Title -cne 'Work') { continue }

            foreach ($table in Get-MarkdownTable -Line @($section.Lines)) {
                foreach ($row in $table.Rows) {
                    foreach ($cell in $row) {
                        $length = (ConvertTo-PlainText -Text $cell).Length

                        if ($length -gt 400) {
                            ("CHANGELOG.md's Work table of $version has a cell of $length characters, over 400, in the row " +
                                "$(ConvertTo-PlainText -Text $row[0])")
                        }
                    }
                }
            }
        }
    }

    # A large decision record without an index.
    if ($Name -ccontains $decisions) {
        $headings = (Read-DecisionRecord -Line @(& $linesOf $decisions)).Headings
        $entryCount = @($headings | Where-Object IsEntry).Count
        $size = [System.IO.FileInfo]::new((Join-Path $RootPath $decisions)).Length
        $hasIndex = @($headings | Where-Object { -not $_.IsEntry -and $_.Title -cin 'Index', 'Decisions by area' }).Count -gt 0

        if (-not $hasIndex -and ($entryCount -gt 50 -or $size -gt 64KB)) {
            "$decisions holds $entryCount entries in $([Math]::Round($size / 1KB)) KB, over 50 entries or 64 KB, with no index"
        }
    }
}

# The five records the record form holds to their templates' form, each with its template's navigation line: each
# segment's label, and whether it's a link or a bold label with its value. A bold label gives the form it's written in
# too, as a pattern and as the template shows it. The roadmap's navigation line is its Progress's first line.
$script:RecordNavigation = [ordered]@{
    'README.md'         = @(@{ Label = 'Roadmap'; Kind = 'link' }, @{ Label = 'Changelog'; Kind = 'link' }, @{ Label = 'Decisions'; Kind = 'link' }, @{ Label = 'Requests'; Kind = 'link' })
    'CHANGELOG.md'      = @(@{ Label = 'Roadmap'; Kind = 'link' }, @{ Label = 'Decisions'; Kind = 'link' })
    'docs/decisions.md' = @(@{ Label = 'Roadmap'; Kind = 'link' })
    'docs/requests.md'  = @(@{ Label = 'Roadmap'; Kind = 'link' }, @{ Label = 'Changelog'; Kind = 'link' })
    'docs/roadmap.md'   = @(
        @{ Label = 'Latest release'; Kind = 'bold'; Pattern = '^\*\*Latest release\*\* \S'
            Form = '**Latest release** <version or No release yet>' }
        @{ Label = 'On dev'; Kind = 'bold'; Pattern = '^\*\*\[On dev\]\(#on-dev\)\*\* \S'; Form = '**[On dev](#on-dev)** <version>' }
    )
}
$script:DecisionField = @('Decision', 'Why', 'Alternatives', 'Applies to', 'Review', 'Supersedes')
$script:RequestField = @('Need', 'Current workaround', 'Related record', 'Acceptance', 'Evidence', 'Answered in')
$script:RequestState = @('Open', 'Planned', 'In progress', 'Answered', 'Deferred', 'Rejected')
$script:ChangelogCategory = @('Breaking changes', 'Security', 'Added features', 'Changed behavior', 'Deprecated features', 'Removed features', 'Fixed issues', 'Performance improvements')
$script:ListItemPattern = '^(?:[-*+]|\d+[.)])\s+(?<rest>.*)$'
$script:IdsAlonePattern = '^\s*(?:<a\s+(?:id|name)="[^"]+"[^>]*>\s*(?:</a>)?\s*)+$'
# What a status line gives in place of Decided by <who>, where no record shows who took the decision.
$script:UnrecordedDecisionMaker = 'Decision-maker not recorded'
$script:TableSeparatorPattern = '^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$'

# A table row's cells, its outer pipes and each cell's padding aside, an escaped pipe kept within its cell.
function Split-TableRow {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Row)

    , @($Row.Trim().Trim('|') -split '(?<!\\)\|' | ForEach-Object { $_.Trim() })
}

# The parts of one of the five records, from its lines as Get-MaskedProseLine gives them: its title, a first-level
# heading as its first line of prose, the lines before its first second-level heading, and each second-level section,
# with its title, the index of its heading and its lines. Each line is its index and its text, and one in code, in a comment, or holding
# explicit ids alone reads as blank.
function Get-RecordPart {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowNull()] [object[]] $Masked)

    $title = $null
    $hasText = $false
    $preamble = [System.Collections.Generic.List[object]]::new()
    $sections = [System.Collections.Generic.List[object]]::new()
    $current = $preamble

    for ($index = 0; $index -lt $Masked.Count; $index++) {
        $text = if ($null -eq $Masked[$index] -or $Masked[$index] -match $script:IdsAlonePattern) { '' } else { [string] $Masked[$index] }

        if (-not $hasText -and $text.Trim()) {
            $hasText = $true

            if ($text -match '^#\s+(.+?)\s*#*\s*$') {
                $title = [pscustomobject]@{ Index = $index; Text = $Matches[1] }
                continue
            }
        }

        if ($text -match '^##\s+(.+?)\s*#*\s*$') {
            $section = [pscustomobject]@{ Title = $Matches[1]; Index = $index; Lines = [System.Collections.Generic.List[object]]::new() }
            $sections.Add($section)
            $current = $section.Lines
            continue
        }

        $current.Add([pscustomobject]@{ Index = $index; Text = $text })
    }

    [pscustomobject]@{ Title = $title; Preamble = @($preamble); Sections = @($sections) }
}

# The blocks of a record's lines, as Get-RecordPart gives them: each run of lines that holds text, with the index of its
# first line and its lines.
function Get-RecordBlock {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Item)

    $blocks = [System.Collections.Generic.List[object]]::new()
    $current = $null

    foreach ($line in $Item) {
        if ($line.Text.Trim()) {
            if (-not $current) {
                $current = [pscustomobject]@{ Index = $line.Index; Lines = [System.Collections.Generic.List[object]]::new() }
                $blocks.Add($current)
            }

            $current.Lines.Add($line)
        }
        else {
            $current = $null
        }
    }

    @($blocks)
}

# A navigation line's segments, the text between its middle dots: each a link, with its label, one of the roadmap's
# bold labels with its value, On dev's label linked to its section or not, or text. No release yet stands for the
# latest release.
function Read-NavigationLine {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    foreach ($segment in $Text -split ' · ') {
        $value = $segment.Trim()

        if ($value -cmatch '^\[(?<label>[^\]]+)\](?:\([^)\s]+\)|\[[^\]]*\])$') {
            [pscustomobject]@{ Kind = 'link'; Label = $Matches['label']; Text = $value }
        }
        elseif ($value -cmatch '^\*\*(?:(?<label>Latest release|On dev)|\[(?<label>On dev)\]\(#on-dev\))\*\* \S') {
            [pscustomobject]@{ Kind = 'bold'; Label = $Matches['label']; Text = $value }
        }
        elseif ($value -ceq 'No release yet') {
            [pscustomobject]@{ Kind = 'bold'; Label = 'Latest release'; Text = $value }
        }
        else {
            [pscustomobject]@{ Kind = 'text'; Label = $value; Text = $value }
        }
    }
}

# Whether a block's text is a navigation line, as the check reads one: its first segment a link or one of the roadmap's
# bold labels, the segments joined by middle dots.
function Test-NavigationLine {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    @(Read-NavigationLine -Text $Text)[0].Kind -cne 'text'
}

# What's wrong with a record's navigation line, its block given, or none where the record gives no block there: that it
# opens with its template's segments, in order, each bold label in its form, and adds only links after them.
function Get-NavigationProblem {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [AllowNull()] [object] $Block,
        [Parameter(Mandatory)] [int] $Fallback,
        [string] $Where = ' under its title'
    )

    $expected = @($script:RecordNavigation[$Name])
    $expectedText = @($expected | ForEach-Object { if ($_.Kind -ceq 'bold') { $_.Form } else { $_.Label } }) -join ' · '
    $segments = @(if ($Block) { Read-NavigationLine -Text (@($Block.Lines | ForEach-Object { $_.Text.Trim() }) -join ' ') })

    if ($segments.Count -eq 0 -or $segments[0].Kind -ceq 'text') {
        "$Name`:$(if ($Block) { $Block.Index + 1 } else { $Fallback }) gives no navigation line$Where, where the template gives $expectedText"
        return
    }

    $line = $Block.Index + 1

    # A release the line doesn't name is the session's to give, since no other record shows it was published.
    $missing = @($expected | Where-Object { $_.Kind -ceq 'bold' -and -not @($segments | Where-Object Kind -CEQ 'bold' | Where-Object Label -CEQ $_.Label) } | ForEach-Object { $_.Label })

    if ($missing.Count -gt 0) {
        "$Name`:$line's navigation line gives no $($missing -join ' or '): give $($missing -join ' and '), where the template's opens $expectedText"
        return
    }

    for ($index = 0; $index -lt $expected.Count; $index++) {
        $segment = if ($index -lt $segments.Count) { $segments[$index] } else { $null }
        $isForm = $segment -and $segment.Kind -ceq $expected[$index].Kind -and $segment.Label -ceq $expected[$index].Label -and
            ($expected[$index].Kind -cne 'bold' -or $segment.Text -cmatch $expected[$index].Pattern)

        if (-not $isForm) {
            $found = @($segments | Select-Object -First $expected.Count | ForEach-Object { if ($_.Kind -ceq 'link') { $_.Label } else { $_.Text } }) -join ' · '
            "$Name`:$line's navigation line opens $found, where the template's opens $expectedText"
            return
        }
    }

    foreach ($segment in $segments | Select-Object -Skip $expected.Count | Where-Object Kind -CNE 'link') {
        "$Name`:$line's navigation line gives '$($segment.Text)' after the template's links, where it adds only links"
    }
}

# A short quotation of a line, as a problem names it: its plain text, to 60 characters.
function Get-LineQuote {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $plain = ConvertTo-PlainText -Text $Text
    if ($plain.Length -gt 60) { "$($plain.Substring(0, 57))..." } else { $plain }
}

# What's wrong with the fields of a decision or a request, from its lines after its status line: each item a field of
# the template's, in its order, each once but those that may repeat, written in the record's form, and each field it
# requires given. Each problem names the line, as the label given for it reads.
function Get-RecordFieldProblem {
    param(
        [Parameter(Mandatory)] [scriptblock] $Label,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Item,
        [Parameter(Mandatory)] [string[]] $Field,
        [Parameter(Mandatory)] [ValidateSet('colon', 'dash')] [string] $Form,
        [string[]] $Repeatable = @(),
        [string[]] $Required = @(),
        [string[]] $Declared = @(),
        [Parameter(Mandatory)] [int] $HeadingLine,
        [Parameter(Mandatory)] [string] $Kind
    )

    $list = "$(@($Field | Select-Object -SkipLast 1) -join ', ') and $($Field[-1])"
    $among = if ($Declared.Count -gt 0) { "$list, and those dev-workflows.json declares, $($Declared -join ', ')" } else { $list }
    $sample = if ($Form -ceq 'colon') { '- **<Field>:** …' } else { '- **<Field>** — …' }
    $given = [System.Collections.Generic.List[string]]::new()
    $last = -1
    $previousBlank = $true

    foreach ($line in $Item) {
        $text = $line.Text

        if (-not $text.Trim()) {
            $previousBlank = $true
            continue
        }

        $isBlockStart = $previousBlank
        $previousBlank = $false

        if ($text -match '^\s') {
            continue
        }

        if ($text -notmatch $script:ListItemPattern) {
            if ($isBlockStart -or $text -match '^#') {
                "$(& $Label $line.Index) gives text outside its fields: $(Get-LineQuote -Text $text)"
            }

            continue
        }

        if ($Matches['rest'] -cnotmatch '^\*\*(?<label>[^*]+?)\*\*(?<after>.*)$') {
            "$(& $Label $line.Index) gives an item that isn't one of its fields: $(Get-LineQuote -Text $text)"
            continue
        }

        $written = $Matches['label']
        $after = $Matches['after']
        $name = $written.TrimEnd(':').Trim()

        $isDeclared = $Declared -ccontains $name
        $isKnown = $Field -ccontains $name -or $isDeclared
        $isWritten = if ($Form -ceq 'colon') { $written.EndsWith(':') -and ($after -ceq '' -or $after.StartsWith(' ')) } else { -not $written.EndsWith(':') -and ($after -ceq '' -or $after.StartsWith(' — ')) }

        if (-not $isKnown) {
            "$(& $Label $line.Index) gives the field '$name', where its fields are among $among"
        }

        if (-not $isWritten) {
            "$(& $Label $line.Index) writes its field $name as '$(Get-LineQuote -Text $text)', where a field is written $sample"
        }

        if (-not $isKnown) {
            continue
        }

        # A declared field comes after the template's, each once, in any order among the others declared.
        $position = if ($isDeclared) { $Field.Count } else { [array]::IndexOf($Field, $name) }

        if ($position -lt $last -or ($given -ccontains $name -and $Repeatable -cnotcontains $name)) {
            "$(& $Label $line.Index) gives $name out of its fields' order, or twice, where they come as $list, in that order$(if ($Declared.Count -gt 0) { ', then those dev-workflows.json declares' })"
        }

        $last = [Math]::Max($last, $position)
        $given.Add($name)
    }

    foreach ($name in $Required | Where-Object { $given -cnotcontains $_ }) {
        "$(& $Label ($HeadingLine - 1)) gives no $name, which every $Kind gives"
    }
}

# The fields a project's dev-workflows.json declares its decisions give beside the template's six, none where the root
# holds no such file. ConvertFrom-ProjectFile reads the file, and refuses one it doesn't take, naming the repository
# given, or the one the root's origin names.
function Get-DeclaredDecisionField {
    param([Parameter(Mandatory)] [string] $RootPath, [AllowEmptyString()] [string] $Repository = '')

    $file = Join-Path $RootPath 'dev-workflows.json'

    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        return , @()
    }

    if (-not $Repository) {
        $origin = Invoke-GitCommand -Path $RootPath -Arguments 'remote', 'get-url', 'origin'
        if ($origin.Code -eq 0) { $Repository = (Read-GitHubRemote -Url (($origin.Output -join '').Trim())).Repository }
    }

    if (-not $Repository) {
        throw "$file gives the project's settings, and neither the repository given nor the root's origin names the repository they're read for."
    }

    , @((ConvertFrom-ProjectFile -Text ([System.IO.File]::ReadAllText($file)) -Repository $Repository).DecisionFields)
}

# The roadmap's form: its sections, in order, Progress's three tables, each table's columns, the stages an item at work
# takes and those blocked work resumes at, and a Work details block's fields, in order.
$script:RoadmapSection = @('Progress', 'Needs a decision', 'On dev', 'Outstanding work', 'Work details', 'Proposed', 'Deferred')
$script:ProgressTable = @('In progress', 'Next', 'Blocked')
$script:RoadmapTable = [ordered]@{
    'In progress'      = @('#', 'Work', 'Target', 'Stage', 'Next step')
    'Next'             = @('#', 'Work', 'Target', 'Expected outcome')
    'Blocked'          = @('#', 'Work', 'Target', 'Paused at', 'What unblocks it')
    'Needs a decision' = @('Question', 'Recommendation', 'Affects')
    'On dev'           = @('#', 'Change', 'Target', 'Model time')
    'Outstanding work' = @('#', 'Work', 'Area', 'Expected outcome')
    'Proposed'         = @('Proposal', 'Expected benefit')
    'Deferred'         = @('Work', 'Why it waits', 'Revisit when')
}
$script:WorkStage = @('Designing', 'Awaiting approval', 'Implementing', 'Verifying')
$script:PausedAt = @($script:WorkStage) + @('Next', 'Outstanding')
$script:WorkDetailField = @('Goal', 'Scope', 'Done when', 'References')
$script:WorkColumn = @('#', 'Work', 'Proposal', 'Model time')
$script:UnknownCellPattern = '^\*?Unknown\.?\*?$'
$script:ItemNumberPattern = '^[0-9]+$'

# An item's number as one form, so 012 and 12 are one number, of any size; null where the text isn't a whole number.
function ConvertTo-ItemNumber {
    param([AllowEmptyString()] [string] $Text)

    if ($Text -cmatch $script:ItemNumberPattern) { [System.Numerics.BigInteger]::Parse($Text).ToString() }
}

# The numbers of the items a Deferred row groups, from its Work cell: the whole numbers and ranges, as 9–11 or 1, 3,
# after the cell's last middle dot, each range of at most 1,000 numbers. None where that part gives anything else.
function Read-DeferredNumber {
    param([AllowEmptyString()] [string] $Work)

    $plain = ConvertTo-PlainText -Text $Work
    $at = $plain.LastIndexOf(' · ')
    if ($at -lt 0) { return }

    $part = $plain.Substring($at + 3).Trim()
    $range = '[0-9]+(?:\s*[–-]\s*[0-9]+)?'
    if ($part -cnotmatch "^$range(?:\s*,\s*$range)*$") { return }

    $numbers = [System.Collections.Generic.List[string]]::new()

    foreach ($piece in $part -split '\s*,\s*') {
        $ends = @($piece -split '\s*[–-]\s*' | ForEach-Object { [System.Numerics.BigInteger]::Parse($_) })
        $last = $ends[-1]
        if ($last -lt $ends[0] -or $last - $ends[0] -ge 1000) { return }

        for ($number = $ends[0]; $number -le $last; $number = $number + 1) { $numbers.Add($number.ToString()) }
    }

    @($numbers)
}

# A roadmap, from its lines: its second-level sections, the third-level headings under Progress, each table the form
# gives it by its title, each item, a row of a table that numbers its rows under the table's columns, each item a
# Deferred row groups, and each Work details block, with its heading, its number, the explicit id on the line before it,
# that line where it opens an anchor, and its lines. Its latest release is the version Progress's first line gives,
# empty for No release yet, or null where that line gives none.
function Read-RoadmapRecord {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $all = @(Get-MarkdownSection -Line $Line)
    $sections = @($all | Where-Object Level -EQ 2)
    $progressTitles = [System.Collections.Generic.List[string]]::new()
    $tables = [ordered]@{}
    $parent = ''

    foreach ($section in $all) {
        if ($section.Level -le 2) {
            $parent = if ($section.Level -eq 2) { $section.Title } else { '' }
            $isTable = $script:RoadmapTable.Contains($section.Title) -and $script:ProgressTable -cnotcontains $section.Title

            if ($section.Level -eq 2 -and $isTable -and -not $tables.Contains($section.Title)) {
                $tables[$section.Title] = Get-SectionTable -Section $section
            }
        }
        elseif ($section.Level -eq 3 -and $parent -ceq 'Progress') {
            $progressTitles.Add($section.Title)
            if ($script:ProgressTable -ccontains $section.Title -and -not $tables.Contains($section.Title)) {
                $tables[$section.Title] = Get-SectionTable -Section $section
            }
        }
    }

    $items = [System.Collections.Generic.List[object]]::new()

    foreach ($title in @($tables.Keys)) {
        $columns = @($script:RoadmapTable[$title])
        $table = $tables[$title]

        if ($columns[0] -cne '#' -or ($table.Header -join "`n") -cne ($columns -join "`n")) {
            continue
        }

        foreach ($row in $table.Rows) {
            $cells = [ordered]@{}
            for ($column = 0; $column -lt $columns.Count; $column++) {
                $cells[$columns[$column]] = if ($row.Count -gt $column) { $row[$column] } else { '' }
            }

            $work = ConvertTo-PlainText -Text $cells[$columns[1]]
            $key = ConvertTo-ItemNumber -Text $cells['#']
            $items.Add([pscustomobject]@{ Number = $cells['#']; Key = $key; Title = $work; Table = $title; Cells = $cells; Row = $row })
        }
    }

    # The items each Deferred row groups, by the identifiers after its Work cell's last middle dot.
    $deferred = [System.Collections.Generic.List[object]]::new()
    $deferredTable = if ($tables.Contains('Deferred')) { $tables['Deferred'] } else { $null }

    if ($deferredTable -and ($deferredTable.Header -join "`n") -ceq ($script:RoadmapTable['Deferred'] -join "`n")) {
        foreach ($row in $deferredTable.Rows) {
            foreach ($key in @(Read-DeferredNumber -Work $row[0])) {
                $deferred.Add([pscustomobject]@{ Key = $key; Work = ConvertTo-PlainText -Text $row[0]; Row = $row })
            }
        }
    }

    # Each block under Work details: a third-level heading, and the explicit id on the last line of text before it.
    $blocks = [System.Collections.Generic.List[object]]::new()
    $details = @($sections | Where-Object Title -CEQ 'Work details' | Select-Object -First 1)
    $previous = ''
    $current = $null

    foreach ($text in @($details | ForEach-Object { $_.Lines })) {
        if ($text -match '^###\s+(.+?)\s*#*\s*$') {
            $heading = $Matches[1]
            $anchor = if ($previous -match '^\s*<a\s+id="(?<id>[^"]+)"\s*>\s*</a>\s*$') { $Matches['id'] } else { '' }
            $anchorText = if ($previous -match '^\s*<a\b') { $previous.Trim() } else { '' }
            $key = if ($heading -cmatch '^(?<number>[0-9]+)\.\s') { ConvertTo-ItemNumber -Text $Matches['number'] } else { $null }
            $current = [pscustomobject]@{
                Heading = $heading; Key = $key; Anchor = $anchor; AnchorText = $anchorText
                Lines = [System.Collections.Generic.List[string]]::new()
            }
            $blocks.Add($current)
        }
        elseif ($current) {
            $current.Lines.Add($text)
        }

        if ($text.Trim()) { $previous = $text }
    }

    $latest = $null
    $progress = @($sections | Where-Object Title -CEQ 'Progress' | Select-Object -First 1)
    $first = @($progress | ForEach-Object { $_.Lines } | Where-Object { $_.Trim() } | Select-Object -First 1)

    if ($first.Count -eq 1) {
        $segment = @(Read-NavigationLine -Text $first[0].Trim() | Where-Object { $_.Kind -ceq 'bold' -and $_.Label -ceq 'Latest release' })

        if ($segment.Count -eq 1) {
            $value = ConvertTo-PlainText -Text ($segment[0].Text -creplace '^\*\*Latest release\*\*', '')
            $latest = if ($value -ceq 'No release yet') { '' } else { $value }
        }
    }

    [pscustomobject]@{
        Sections       = $sections
        ProgressTitles = @($progressTitles)
        Tables         = $tables
        Items          = @($items)
        Deferred       = @($deferred)
        Blocks         = @($blocks)
        LatestRelease  = $latest
    }
}

# A changelog's entries, from its lines: each headed by its version, with its date line, whether it's published, and
# its Work table, as Get-SectionTable reads it, or null where it gives none. An entry is published from the one the
# roadmap's latest release names down, and each dated entry where the roadmap names none. None is where the roadmap
# gives No release yet or a release no entry heads, which leaves what's published unknown.
function Read-ChangelogWork {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line,
        [AllowNull()] [object] $LatestRelease = $null
    )

    $entries = [System.Collections.Generic.List[object]]::new()
    $entry = $null

    foreach ($section in Get-MarkdownSection -Line $Line) {
        if ($section.Level -eq 2) {
            $entry = $null

            if ($section.Title -cmatch '^`(?<version>[^`]+)`$') {
                $first = @($section.Lines | Where-Object { $_.Trim() } | Select-Object -First 1)
                $dateLine = if ($first.Count -eq 1) { $first[0].Trim() } else { '' }
                $entry = [pscustomobject]@{ Version = $Matches['version']; DateLine = $dateLine; IsPublished = $false; Work = $null }
                $entries.Add($entry)
            }
        }
        elseif ($section.Level -eq 3 -and $entry -and $section.Title -ceq 'Work' -and -not $entry.Work) {
            $entry.Work = Get-SectionTable -Section $section
        }
    }

    $isNoRelease = $null -ne $LatestRelease -and $LatestRelease -ceq ''
    $versions = @($entries | ForEach-Object { $_.Version })
    $from = if ($null -ne $LatestRelease -and -not $isNoRelease) { [array]::IndexOf($versions, $LatestRelease) } else { -1 }

    for ($index = 0; $index -lt $entries.Count; $index++) {
        $isDated = $entries[$index].DateLine -cmatch "^\*$script:RecordDatePattern\*$"
        $entries[$index].IsPublished = if ($null -eq $LatestRelease) { $isDated } elseif ($from -ge 0) { $index -ge $from } else { $false }
    }

    @($entries)
}

# What's wrong with a Work details block's fields, from its lines, as the label given names it, and the lines of its
# References, from its label to the block's end: each field among Goal, Scope, Done when and References, in that order,
# each once and its label without a colon, Done when over its list of observable results, no text before the first
# field, a project's own subsection or table only after Scope, or after the block's last field where it gives no
# Scope, and each field required given.
function Read-WorkDetailField {
    param(
        [Parameter(Mandatory)] [string] $Label,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line,
        [string[]] $Required = @()
    )

    $problems = [System.Collections.Generic.List[string]]::new()
    $references = [System.Collections.Generic.List[string]]::new()
    $given = [System.Collections.Generic.List[string]]::new()
    $fields = "$(@($script:WorkDetailField | Select-Object -SkipLast 1) -join ', ') and $($script:WorkDetailField[-1])"
    $last = -1
    $current = ''
    $isListWanted = $false
    $previousBlank = $true
    $ownParts = [System.Collections.Generic.List[object]]::new()

    for ($index = 0; $index -lt $Line.Count; $index++) {
        $text = $Line[$index]

        if (-not $text.Trim() -or $text -match $script:IdsAlonePattern) {
            if ($current -ceq 'References') { $references.Add('') }
            $previousBlank = $true
            continue
        }

        $isStart = $previousBlank
        $previousBlank = $false
        $field = ''
        $after = ''

        # A field's label, bold at the start of its paragraph, and one written with a colon, inside the bold or after it.
        if ($isStart -and $text -cmatch '^\*\*(?<label>[^*]+)\*\*(?<after>|[\s:].*)$') {
            $written = $Matches['label']
            $after = $Matches['after']
            $bare = $written.TrimEnd(':').TrimEnd()

            if ($script:WorkDetailField -ccontains $bare) {
                $field = $bare

                if ($written -cne $bare -or $after.StartsWith(':')) {
                    $problems.Add("$Label writes the label of $bare as '**$written**$(if ($after.StartsWith(':')) { ':' })', where it's " +
                        "**$bare**, without a colon")
                    $after = $after.TrimStart(':')
                }
            }
        }

        if ($field) {
            $current = $field
            $position = [array]::IndexOf($script:WorkDetailField, $current)

            if ($position -le $last) {
                $problems.Add("$Label gives $current out of its fields' order, or twice, where they come as $fields, in that order")
            }

            $last = [Math]::Max($last, $position)
            $given.Add($current)
            $isListWanted = $current -ceq 'Done when'
            if ($isListWanted -and $after.Trim()) {
                $problems.Add("$Label gives text after Done when, where a list of observable results follows it: " +
                    "$(Get-LineQuote -Text $text)")
            }

            if ($current -ceq 'References') { $references.Add($text) }
            continue
        }

        if ($isListWanted) {
            if ($text -notmatch $script:ListItemPattern) { $problems.Add("$Label gives Done when without its list of observable results") }
            $isListWanted = $false
        }

        if (-not $current -and $isStart) {
            $problems.Add("$Label gives text before its fields: $(Get-LineQuote -Text $text)")
        }
        elseif ($current -and ($text -match '^#{4,6}\s' -or ($text -match '^\s*\|' -and $index + 1 -lt $Line.Count -and
                    $Line[$index + 1] -match $script:TableSeparatorPattern))) {
            # A project's own subsection or table, a table being a row over its delimiter row, placed once the block's
            # fields are known. Either may open right after a paragraph's line, as each interrupts a paragraph.
            $kind = if ($text -match '^#') { 'subsection' } else { 'table' }
            $isAfterScope = $given -ccontains 'Scope'
            $ownParts.Add([pscustomobject]@{ Kind = $kind; Text = $text.Trim(); Before = $given.Count; IsAfterScope = $isAfterScope })
        }

        if ($current -ceq 'References') {
            $references.Add($text)
        }
    }

    if ($isListWanted) {
        $problems.Add("$Label gives Done when without its list of observable results")
    }

    foreach ($part in $ownParts) {
        $quote = Get-LineQuote -Text $part.Text

        if ($given -ccontains 'Scope' -and -not $part.IsAfterScope) {
            $problems.Add("$Label gives the $($part.Kind) '$quote' before Scope, where a project's own subsections and tables follow Scope")
        }
        elseif ($given -cnotcontains 'Scope' -and $part.Before -lt $given.Count) {
            $problems.Add("$Label gives the $($part.Kind) '$quote' before its last field, $($given[-1]), where a project's own " +
                "subsections and tables follow it in a block that gives no Scope")
        }
    }

    foreach ($field in $Required | Where-Object { $given -cnotcontains $_ }) {
        $problems.Add("$Label gives no $field, which an open item's block gives")
    }

    [pscustomobject]@{ Problems = @($problems); References = @($references) }
}

# What's wrong with a changelog entry's Work, its heading's line and its lines given, as the label given names a line:
# its table's columns, # · Work · Proposal · Model time, each row an item's number, in the order of their numbers, and
# its total row closing it, | | **Total** | | **<hours>** |.
function Get-ChangelogWorkProblem {
    param([Parameter(Mandatory)] [scriptblock] $Label, [Parameter(Mandatory)] [object] $Work)

    $lines = @($Work.Lines)
    $header = -1

    for ($index = 0; $index + 1 -lt $lines.Count; $index++) {
        if ($lines[$index].Text.Contains('|') -and $lines[$index + 1].Text -match $script:TableSeparatorPattern) {
            $header = $index
            break
        }
    }

    $columns = $script:WorkColumn -join ' · '

    if ($header -lt 0) {
        "$(& $Label $Work.Index) gives no table under its Work, where it gives $columns"
        return
    }

    $cells = Split-TableRow -Row $lines[$header].Text

    if (($cells -join "`n") -cne ($script:WorkColumn -join "`n")) {
        "$(& $Label $lines[$header].Index) gives its Work table the columns $($cells -join ' · '), where they're $columns"
        return
    }

    $rows = @(for ($row = $header + 2; $row -lt $lines.Count -and $lines[$row].Text.Contains('|') -and $lines[$row].Text.Trim(); $row++) {
            $lines[$row]
        })
    $total = '| | **Total** | | **<hours>** |'
    $previous = $null
    $isClosed = $false

    for ($index = 0; $index -lt $rows.Count; $index++) {
        $row = Split-TableRow -Row $rows[$index].Text
        $isTotal = $row.Count -ge 2 -and $row[0] -ceq '' -and (ConvertTo-PlainText -Text $row[1]) -ceq 'Total'
        $isClosed = $isTotal

        if ($isTotal) {
            if ($index -lt $rows.Count - 1) {
                "$(& $Label $rows[$index].Index) gives its Work's total row before its last row, where the total row closes the table"
            }
            elseif ($row.Count -ne 4 -or $row[1] -cne '**Total**' -or $row[2] -cne '' -or $row[3] -cnotmatch '^\*\*\S(.*\S)?\*\*$') {
                "$(& $Label $rows[$index].Index) gives the total row '$($rows[$index].Text.Trim())', where it reads $total"
            }

            continue
        }

        if ($row[0] -cnotmatch $script:ItemNumberPattern) {
            $where = "where each row gives an item's number, and the total row none"
            "$(& $Label $rows[$index].Index) gives a Work row numbered '$($row[0])', $where"
            continue
        }

        $number = [System.Numerics.BigInteger]::Parse($row[0])

        if ($null -ne $previous -and $number -le $previous) {
            "$(& $Label $rows[$index].Index) gives item $($row[0]) after item $previous, where the rows come in the order of their numbers"
        }

        if ($null -eq $previous -or $number -gt $previous) { $previous = $number }
    }

    if (-not $isClosed) {
        $at = if ($rows.Count -gt 0) { $rows[-1].Index } else { $lines[$header].Index }
        "$(& $Label $at) ends its Work table without its total row, $total"
    }
}

# What's wrong with a repository's five records, against the form their templates give them, each a problem or an
# advisory finding, naming the record and the line: each record's navigation line, the README's sections, each
# changelog entry's date line, categories, items and Work, each decision's status line and fields, each request's
# heading, status line and fields, and the roadmap's Progress lines. Each record is given by its name and its lines.
function Get-RecordFormProblem {
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Record, [string[]] $DecisionField = @())

    $problem = { param($text) [pscustomobject]@{ Text = $text; IsAdvisory = $false } }
    $datePattern = "^\*(?:Unreleased|$script:RecordDatePattern)\*$"
    $latestRelease = $null
    if ($Record.Contains('docs/roadmap.md')) {
        $latestRelease = (Read-RoadmapRecord -Line ([string[]] @($Record['docs/roadmap.md']))).LatestRelease
    }
    $published = [System.Collections.Generic.HashSet[string]]::new()

    if ($Record.Contains('CHANGELOG.md')) {
        $entries = @(Read-ChangelogWork -Line ([string[]] @($Record['CHANGELOG.md'])) -LatestRelease $latestRelease)

        foreach ($entry in $entries | Where-Object IsPublished) {
            $null = $published.Add($entry.Version)
        }
    }

    foreach ($name in @($script:RecordNavigation.Keys) | Where-Object { $Record.Contains($_) }) {
        $lines = [string[]] @($Record[$name])
        $part = Get-RecordPart -Masked (Get-MaskedProseLine -Line $lines)
        $preamble = @(Get-RecordBlock -Item $part.Preamble)
        $titleLine = if ($part.Title) { $part.Title.Index + 1 } else { 1 }

        if (-not $part.Title) {
            & $problem "$name`:1 opens without its title, a first-level heading"
        }

        if ($name -cnotin 'README.md', 'docs/roadmap.md') {
            foreach ($text in Get-NavigationProblem -Name $name -Block $(if ($preamble.Count -gt 0) { $preamble[0] }) -Fallback $titleLine) {
                & $problem $text
            }
        }

        switch ($name) {
            'README.md' {
                if ($preamble.Count -eq 0) {
                    & $problem "README.md:$titleLine gives no paragraph under its title, where one says what the project does, who uses it and what it makes possible"
                }

                $titles = @($part.Sections | ForEach-Object { $_.Title })

                foreach ($wanted in @(@{ Title = 'First use'; At = 0; Says = 'first' }, @{ Title = 'Example'; At = 1; Says = 'second, after First use' }, @{ Title = 'Project'; At = $titles.Count - 1; Says = 'last' })) {
                    $at = [array]::IndexOf($titles, $wanted.Title)

                    if ($at -lt 0) {
                        & $problem "README.md:$titleLine has no ## $($wanted.Title) section, where the template gives it as its $($wanted.Says)"
                    }
                    elseif ($at -ne $wanted.At) {
                        & $problem "README.md:$($part.Sections[$at].Index + 1) gives ## $($wanted.Title) as its section $($at + 1) of $($titles.Count), where the template gives it as its $($wanted.Says)"
                    }
                }

                $project = @($part.Sections | Where-Object Title -CEQ 'Project' | Select-Object -First 1)

                if ($project.Count -eq 1) {
                    $blocks = @(Get-RecordBlock -Item $project[0].Lines)

                    foreach ($text in Get-NavigationProblem -Name $name -Block $(if ($blocks.Count -gt 0) { $blocks[0] }) -Fallback ($project[0].Index + 1) -Where ' in its Project section') {
                        & $problem $text
                    }
                }
            }

            'CHANGELOG.md' {
                if ($preamble.Count -gt 1) {
                    & $problem "CHANGELOG.md:$($preamble[1].Index + 1) gives text between its navigation line and its first entry, where an introduction goes into the README or a link on the navigation line"
                }

                foreach ($section in $part.Sections) {
                    if ($section.Title -cnotmatch '^`(?<version>[^`]+)`$') {
                        & $problem "CHANGELOG.md:$($section.Index + 1) gives the heading '$($section.Title)', where each entry is headed by its version, as ## ``1.0.0``"
                        continue
                    }

                    $version = $Matches['version']
                    $label = { param($index) "CHANGELOG.md:$($index + 1)'s entry for $version" }
                    $blocks = @(Get-RecordBlock -Item $section.Lines)
                    $dateLine = if ($blocks.Count -gt 0) { $blocks[0].Lines[0].Text.Trim() } else { '' }

                    if ($dateLine -cnotmatch $datePattern) {
                        & $problem "$(& $label $section.Index) opens with '$(Get-LineQuote -Text $dateLine)', where its date line comes first, *Unreleased* or *Month D, YYYY*"
                    }

                    # The changes before the first category, and each change's bold lead and a breaking change's migration.
                    $category = ''
                    $categoryCount = 0
                    $paragraphs = 0
                    $hasChange = $false
                    $changes = [System.Collections.Generic.List[object]]::new()
                    $previousBlank = $true
                    $sectionLines = @($section.Lines)
                    # The Work section, which closes the entry and is no category: its heading's line and its lines.
                    $work = $null
                    $isInWork = $false

                    for ($lineAt = 0; $lineAt -lt $sectionLines.Count; $lineAt++) {
                        $line = $sectionLines[$lineAt]
                        $text = $line.Text

                        if (-not $text.Trim()) {
                            $previousBlank = $true
                            if ($isInWork) { $work.Lines.Add($line) }
                            continue
                        }

                        $isBlockStart = $previousBlank
                        $previousBlank = $false

                        if ($text -match '^###\s+(.+?)\s*#*\s*$') {
                            if ($work) {
                                & $problem ("$(& $label $line.Index) gives ### $($Matches[1]) after its Work, where Work closes the " +
                                    "entry, after its categories")
                            }

                            $isInWork = $Matches[1] -ceq 'Work' -and -not $work

                            if ($isInWork) {
                                $work = [pscustomobject]@{ Index = $line.Index; Lines = [System.Collections.Generic.List[object]]::new() }
                                continue
                            }

                            $category = $Matches[1]
                            $categoryCount++
                            continue
                        }

                        if ($isInWork) {
                            $work.Lines.Add($line)
                            continue
                        }

                        if ($text -match '^#{4,6}\s') {
                            continue
                        }

                        $isChange = $text -match $script:ListItemPattern

                        if ($isChange) {
                            $hasChange = $true
                            $changes.Add([pscustomobject]@{ Line = $line; Category = $category; Lines = [System.Collections.Generic.List[string]]::new() })

                            # A bold lead may wrap onto the change's next lines.
                            $opening = $Matches['rest']
                            for ($next = $lineAt + 1; $opening -cmatch '^\*\*(?=\S)' -and $opening -cnotmatch '^\*\*(?=\S).*?\S\*\*' -and $next -lt $sectionLines.Count -and $sectionLines[$next].Text -match '^\s+\S'; $next++) {
                                $opening += " $($sectionLines[$next].Text.Trim())"
                            }

                            if ($opening -cnotmatch '^\*\*(?=\S).*?\S\*\*') {
                                & $problem "$(& $label $line.Index) gives a change without its bold lead, where it opens - **The affected usage** what changes: $(Get-LineQuote -Text $text)"
                            }
                        }
                        elseif ($text -notmatch '^\s' -and $isBlockStart -and $line.Index -ne $blocks[0].Lines[0].Index -and $categoryCount -eq 0) {
                            $paragraphs++
                        }

                        if ($changes.Count -gt 0 -and ($isChange -or $text -match '^\s')) {
                            $changes[-1].Lines.Add($text)
                        }
                    }

                    if ($categoryCount -eq 0) {
                        $isUnreleased = $dateLine -cmatch '^\*Unreleased(\*| ·)'

                        if (($hasChange -and -not $isUnreleased) -or (-not $hasChange -and $paragraphs -gt 1)) {
                            & $problem "$(& $label $section.Index) gives its changes in none of the standard's categories, where every entry, a published one included, holds them"
                        }
                    }
                    else {
                        $early = @($changes | Where-Object { -not $_.Category } | Select-Object -First 1)

                        if ($early.Count -eq 1) {
                            & $problem "$(& $label $early[0].Line.Index) gives a change before its first category, where each change comes under one"
                        }

                        if ($paragraphs -gt 1) {
                            & $problem "$(& $label $section.Index) gives $paragraphs paragraphs before its categories, where one may follow its date line"
                        }
                    }

                    foreach ($change in $changes | Where-Object Category -CEQ 'Breaking changes') {
                        $text = $change.Lines -join "`n"

                        if ($text -match '\*\*Migration\b' -and $text -notmatch '(?m)^\s+(?:[-*+]|\d+[.)])\s+\*\*Migration\*\* — \S') {
                            & $problem "$(& $label $change.Line.Index) gives a breaking change's migration outside its sub-item, where it's written   - **Migration** — the steps"
                        }
                    }

                    if (-not $work) {
                        if ($published.Contains($version)) {
                            & $problem ("$(& $label $section.Index) is published and gives no ### Work, where a published entry closes " +
                                "with its Work, the roadmap's items the release delivered")
                        }

                        continue
                    }

                    foreach ($text in Get-ChangelogWorkProblem -Label $label -Work $work) {
                        & $problem $text
                    }
                }
            }

            'docs/decisions.md' {
                foreach ($section in $part.Sections | Where-Object { $_.Title -cnotin 'Index', 'Decisions by area' }) {
                    $title = $section.Title
                    $label = { param($index) "docs/decisions.md:$($index + 1)'s entry '$title'" }.GetNewClosure()
                    $blocks = @(Get-RecordBlock -Item $section.Lines)
                    $first = if ($blocks.Count -gt 0) { @($blocks[0].Lines | ForEach-Object { $_.Text.Trim() }) -join ' ' } else { '' }
                    $body = @($section.Lines)

                    if ($first -match '^\*(?!\*)(?<inner>.*[^*\s])\*$') {
                        $inner = $Matches['inner']
                        $body = @($section.Lines | Where-Object { $_.Index -gt $blocks[0].Lines[-1].Index })

                        # The date is the day the decision was taken, or the day it was recorded where its own is
                        # unknown, either with who took it or with no record of who did.
                        $decided = "^(?:Recorded on )?$script:RecordDatePattern · (?:Decided by [^·]*\S|$script:UnrecordedDecisionMaker) · "

                        if ($inner -cmatch "$decided(?!(?:Accepted|Rejected) · )\S") {
                            & $problem "$(& $label $blocks[0].Index) gives no outcome in its status line: give its outcome, Accepted or Rejected, after who took the decision"
                        }
                        elseif ($inner -cnotmatch "$decided(?:Accepted|Rejected) · \S") {
                            & $problem "$(& $label $blocks[0].Index) gives the status line '$(Get-LineQuote -Text $inner)', where it reads *<Month D, YYYY> · Decided by <who> · Accepted or Rejected · <force>*, its date Recorded on <Month D, YYYY> where only the day it was recorded is known, and $script:UnrecordedDecisionMaker in place of Decided by <who> where no record shows who took it"
                        }

                        if ($inner -cmatch 'Superseded (?<part>in part )?by ') {
                            $forms = if ($Matches['part']) { 'Superseded in part on <Month D, YYYY>, by the entry that replaced the part, or Superseded in part, its date not recorded, by it' } else { 'Superseded on <Month D, YYYY>, by the entry that replaced it, or Superseded, its date not recorded, by it' }
                            & $problem "$(& $label $blocks[0].Index) reads superseded without the date: give the date it was superseded, as $forms where no record gives the date"
                        }
                    }

                    foreach ($text in Get-RecordFieldProblem -Label $label -Item $body -Field $script:DecisionField -Form colon -Repeatable 'Supersedes' -Required 'Decision', 'Why' -Declared $DecisionField -HeadingLine ($section.Index + 1) -Kind 'entry') {
                        & $problem $text
                    }
                }
            }

            'docs/requests.md' {
                $masked = Get-MaskedProseLine -Line $lines

                for ($index = 0; $index + 1 -lt $masked.Count; $index++) {
                    # A table of requests stands at the margin; one indented within a request's field is the field's.
                    if ($null -ne $masked[$index] -and $null -ne $masked[$index + 1] -and $masked[$index] -match '^\S' -and $masked[$index].Contains('|') -and $masked[$index + 1] -match $script:TableSeparatorPattern) {
                        & $problem "docs/requests.md:$($index + 1) holds requests as a table's rows, where each request is an entry of its own, headed ## <number>. <the requested outcome>"
                        break
                    }
                }

                $numbers = [System.Collections.Generic.HashSet[string]]::new()

                foreach ($section in $part.Sections) {
                    if ($section.Title -cnotmatch '^(?<number>\d+)\. \S') {
                        & $problem "docs/requests.md:$($section.Index + 1) gives the heading '$($section.Title)', where each request is headed ## <number>. <the requested outcome>"
                        continue
                    }

                    $number = $Matches['number']
                    $label = { param($index) "docs/requests.md:$($index + 1)'s request $number" }.GetNewClosure()

                    if (-not $numbers.Add($number)) {
                        & $problem "$(& $label $section.Index) numbers a second request $number, where each number is used once"
                    }

                    $blocks = @(Get-RecordBlock -Item $section.Lines)
                    $first = if ($blocks.Count -gt 0) { @($blocks[0].Lines | ForEach-Object { $_.Text.Trim() }) -join ' ' } else { '' }
                    $body = @($section.Lines)
                    $state = ''
                    $statePattern = "^\*(?!\*)(?<state>$($script:RequestState -join '|')) · (?<target>[^·*]*[^·*\s])\*$"

                    if ($first -match '^\*(?!\*).*[^*\s]\*$') {
                        $body = @($section.Lines | Where-Object { $_.Index -gt $blocks[0].Lines[-1].Index })
                    }

                    if ($first -cmatch $statePattern) {
                        $state = $Matches['state']
                    }
                    else {
                        $at = if ($blocks.Count -gt 0) { $blocks[0].Index } else { $section.Index }
                        & $problem "$(& $label $at) gives the status line '$(Get-LineQuote -Text $first)', where it reads *<state> · <target>*: Open, Planned, In progress, Answered, Deferred or Rejected, then the agreed version or Unscheduled"
                    }

                    $required = @('Need') + @(if ($state -cin 'Answered', 'Deferred', 'Rejected') { 'Answered in' })

                    foreach ($text in Get-RecordFieldProblem -Label $label -Item $body -Field $script:RequestField -Form dash -Required $required -HeadingLine ($section.Index + 1) -Kind $(if ($required.Count -gt 1) { "$($state.ToLowerInvariant()) request" } else { 'request' })) {
                        & $problem $text
                    }
                }
            }

            'docs/roadmap.md' {
                # Progress's first line is the roadmap's navigation line, and its second its current focus.
                $progress = @($part.Sections | Where-Object Title -CEQ 'Progress' | Select-Object -First 1)

                if ($progress.Count -eq 0) {
                    break
                }

                # The lines come before Progress's first table's heading.
                $headings = @($progress[0].Lines | Where-Object { $_.Text -match '^#' })
                $tablesAt = if ($headings.Count -gt 0) { $headings[0].Index } else { [int]::MaxValue }
                $blocks = @(Get-RecordBlock -Item $progress[0].Lines | Where-Object { $_.Index -lt $tablesAt })
                $isLine = $blocks.Count -gt 0

                $navigation = if ($isLine) { $blocks[0] } else { $null }

                $where = ' in its Progress section'

                foreach ($text in Get-NavigationProblem -Name $name -Block $navigation -Fallback ($progress[0].Index + 1) -Where $where) {
                    & $problem $text
                }

                $focus = if ($isLine -and $blocks.Count -gt 1) { $blocks[1] } else { $null }

                if (-not $focus -or $focus.Lines[0].Text -cnotmatch '^\*\*Current focus\*\* \S') {
                    $at = if ($focus) { $focus.Index + 1 } elseif ($isLine) { $blocks[0].Index + 1 } else { $progress[0].Index + 1 }
                    & $problem ("docs/roadmap.md:$at gives no **Current focus** after Progress's navigation line, where it says the " +
                        "current goal in one sentence")
                }
            }
        }
    }
}

# Where a reader of a repository's documents may struggle, as the standard's advisory findings mark it: a large
# document with few headings, finished work in an active section of the roadmap, an active item that links none of its
# detail, a long Work details block, a current focus over one sentence, an item left Unknown, a repeated deferral, and
# released items that all give one model time.
function Get-DocumentFinding {
    param(
        [Parameter(Mandatory)] [string] $RootPath,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Name
    )

    $linesOf = { param($name) @(Get-UncommentedProseLine -Line ([System.IO.File]::ReadAllLines((Join-Path $RootPath $name)))) }
    $roadmap = 'docs/roadmap.md'

    # A large document with few headings.
    foreach ($document in $Name) {
        $size = [System.IO.FileInfo]::new((Join-Path $RootPath $document)).Length
        $headingCount = @(& $linesOf $document | Where-Object { $_ -match '^#{1,6}\s' }).Count

        if ($size -gt 32KB -and ($headingCount -eq 0 -or $size / $headingCount -gt 16KB)) {
            "$document is $([Math]::Round($size / 1KB)) KB with $headingCount $(if ($headingCount -eq 1) { 'heading' } else { 'headings' }), over 32 KB and over 16 KB to each heading"
        }
    }

    $record = $null
    if ($Name -ccontains $roadmap) { $record = Read-RoadmapRecord -Line ([System.IO.File]::ReadAllLines((Join-Path $RootPath $roadmap))) }

    if ($record) {
        $readsDone = { param($text) $plain = ConvertTo-PlainText -Text $text; $text -match '☑|~~' -or $plain -match '(?i)^\W*(done|released|landed|resolved|answered|closed|decided|fixed|finished|completed)\b' -or $plain -match '(?i)\((done|released|landed|resolved|answered|closed|decided|fixed|finished|completed)\)' }
        $wordsOf = { param([string[]] $text) @((ConvertTo-PlainText -Text (@($text) -join ' ')) -split ' ' | Where-Object { $_ }).Count }

        # Finished work in an active section.
        foreach ($title in 'Needs a decision', 'Outstanding work' | Where-Object { $record.Tables.Contains($_) }) {
            foreach ($row in $record.Tables[$title].Rows) {
                if (@($row | Where-Object { & $readsDone $_ }).Count -gt 0) {
                    $which = ConvertTo-PlainText -Text $row[0]
                    if ($title -ceq 'Outstanding work' -and $row.Count -gt 1) {
                        $which = "item $which, $(ConvertTo-PlainText -Text $row[1])"
                    }

                    "$roadmap's $title has a row that reads done: $which"
                }
            }
        }

        foreach ($block in $record.Blocks) {
            $paragraph = @($block.Lines | Where-Object { $_.Trim() -and $_ -notmatch $script:IdsAlonePattern } | Select-Object -First 1)

            if ((& $readsDone $block.Heading) -or ($paragraph.Count -gt 0 -and (& $readsDone $paragraph[0]))) {
                "$roadmap's Work details has a block that reads done: $($block.Heading)"
            }

            # A long Work details block.
            $words = & $wordsOf $block.Lines

            if ($words -gt 250) {
                "$roadmap's Work details block of $($block.Heading) is $words words, over 250"
            }
        }

        # An active item without a link to its design, plan, decision or request. An item at the stage Designing, or
        # paused at it, is exempt.
        $detailPattern = '(?i)(-design|-implementation-plan|-plan)\.md(#|$)|(^|/)(DECISIONS|REQUESTS)\.md(#|$)|(^|/)proposals/'

        foreach ($item in $record.Items | Where-Object { $_.Table -cin 'In progress', 'Next', 'Blocked', 'Outstanding work' }) {
            $isDesigning = ($item.Table -ceq 'In progress' -and $item.Cells['Stage'] -ceq 'Designing') -or
                ($item.Table -ceq 'Blocked' -and $item.Cells['Paused at'] -ceq 'Designing')

            if (-not $item.Key -or $isDesigning) {
                continue
            }

            $block = @($record.Blocks | Where-Object Key -CEQ $item.Key)
            $text = @($item.Row) + @($block | ForEach-Object { $_.Heading; $_.Lines })

            if (@(Get-MarkdownLink -Line $text | Where-Object { $_.Target -match $detailPattern }).Count -eq 0) {
                ("$roadmap's item $($item.Number), $($item.Title), links no design, plan, decision or " +
                    "request$(if ($block.Count -gt 0) { ', and neither does its Work details block' })")
            }
        }

        # A current focus over one sentence.
        $progress = @($record.Sections | Where-Object Title -CEQ 'Progress' | Select-Object -First 1 | ForEach-Object { $_.Lines })
        $focusAt = [array]::FindIndex([string[]] $progress, [Predicate[string]] { param($text) $text -cmatch '^\*\*Current focus\*\*' })

        if ($focusAt -ge 0) {
            $focus = @(for ($index = $focusAt; $index -lt $progress.Count -and $progress[$index].Trim(); $index++) { $progress[$index] })
            $plain = ConvertTo-PlainText -Text ((@($focus) -join ' ') -creplace '^\*\*Current focus\*\*', '')
            $sentences = @($plain -split '(?<=[.!?])\s+(?=[\p{Lu}\d])' | Where-Object { $_.Trim() }).Count

            if ($sentences -gt 1) {
                "$roadmap's current focus is $sentences sentences, where one says the current goal"
            }
        }

        # An item left Unknown.
        $blocked = @($record.Items | Where-Object Table -CEQ 'Blocked')
        $unknown = @($blocked | Where-Object { $_.Cells['Paused at'] -cmatch $script:UnknownCellPattern })

        foreach ($item in $unknown) {
            "$roadmap's item $($item.Number), $($item.Title), is paused at Unknown, for the maintainer to settle"
        }

        # A repeated deferral.
        if ($record.Tables.Contains('Deferred')) {
            $reasons = @{}

            foreach ($row in $record.Tables['Deferred'].Rows) {
                if ($row.Count -lt 3 -or -not $row[1] -or -not $row[2]) { continue }

                $key = "$(ConvertTo-PlainText -Text $row[1])`n$(ConvertTo-PlainText -Text $row[2])"
                $work = ConvertTo-PlainText -Text $row[0]

                if ($reasons.ContainsKey($key)) {
                    ("$roadmap's Deferred row '$work' repeats the reason and the condition of '$($reasons[$key])', where one row " +
                        "groups the work deferred for them")
                }
                else {
                    $reasons[$key] = $work
                }
            }
        }
    }

    # A released item's proposal left Unknown, and released items that all give one model time.
    if ($Name -ccontains 'CHANGELOG.md') {
        $times = [System.Collections.Generic.List[string]]::new()

        $changelog = [System.IO.File]::ReadAllLines((Join-Path $RootPath 'CHANGELOG.md'))

        foreach ($entry in Read-ChangelogWork -Line $changelog | Where-Object Work) {
            foreach ($row in $entry.Work.Rows) {
                if ($row.Count -lt 4 -or $row[0] -cnotmatch '^\d+$') { continue }

                $times.Add($row[3])

                if ($row[2] -cmatch $script:UnknownCellPattern) {
                    ("CHANGELOG.md's item $($row[0]), released in $($entry.Version), leaves its proposal Unknown, for the maintainer " +
                        "to settle")
                }
            }
        }

        if ($times.Count -gt 1 -and @($times | Select-Object -Unique).Count -eq 1) {
            "CHANGELOG.md's $($times.Count) released items all give the model time $($times[0]), where each gives the time its work took"
        }
    }
}

function Test-DocumentStandard {
    <#
    .SYNOPSIS
    Checks a repository's documents against the documentation standard: the structure's places, filenames and records,
    the shape of the README's links, the roadmap and the changelog's entries and Work, and the decision record's
    entries, and gives the advisory findings apart.

    .DESCRIPTION
    Reads the Markdown documents under the root, past the folders excluded, as Test-DocumentLink reads them, outside
    their code blocks and HTML comments, and checks:

    - The structure: docs holds no folder but proposals, templates and examples, and none of them nests another but
      proposals: its rejected folder, and a folder of a proposal of several files, in proposals or in its rejected
      folder. docs/accepted and docs/rejected, the folders before 1.0.0-rc.7, are named for where their documents go.
      A design or an implementation plan sits in docs/proposals, never at the root of docs, and the roadmap sits at
      the root. Each document directly in docs/proposals or its rejected folder is named in lowercase words joined by
      hyphens, and an implementation plan has a design of its subject there. A design, an implementation plan or a
      specification names its subject, as <subject>-design.md does.
    - The README gives a link labeled Roadmap, Changelog, Decisions and Requests, an image aside.
    - docs/roadmap.md holds its seven sections in order, Progress, Needs a decision, On dev, Outstanding work, Work
      details, Proposed and Deferred, and docs/features-status.md, which it replaces, is gone.
      - Progress holds its three tables, In progress, Next and Blocked, in that order, each under its third-level
        heading, and no table before them. Each table holds its columns, None or Unknown: In progress #, Work, Target, Stage and Next step; Next
        #, Work, Target and Expected outcome; Blocked #, Work, Target, Paused at and What unblocks it; Needs a decision
        Question, Recommendation and Affects; On dev #, Change, Target and Model time; Outstanding work #, Work, Area
        and Expected outcome; Proposed Proposal and Expected benefit; Deferred Work, Why it waits and Revisit when.
      - Each item's number is a whole number, used once across the roadmap's tables, the items each Deferred row
        groups and every changelog entry's Work table, 012 and 12 being one number. A Deferred row groups the items
        whose whole numbers and ranges, as 9–11 or 1, 3, follow its Work cell's last " · ". Stage is Designing,
        Awaiting approval, Implementing or Verifying, and Paused at one of those, Next, Outstanding or *Unknown.*.
        Each row gives its columns' cells and no more, each cell holds text, a dash where a target or a measurement is
        unassigned, and each deferral gives its reason and the condition that reopens it. An item's title links no
        block but its own. No On dev row targets a published release, and the latest release Progress names heads an
        entry of the changelog.
      - Each Work details block belongs to an item still on the roadmap, deferred ones included, once: it opens with
        <a id="work-<number>"></a> and "### <number>. <title>", its row's number and title, the text of the title's
        link to the block where it gives one. It gives its fields among Goal, Scope, Done when, over its list of
        observable results, and References, in that order, each once and its label without a colon, with no text
        before them. A project's own subsection or table follows Scope, or the block's last field where it gives no
        Scope. An open item's block gives Goal, Scope and Done when.
      - A link of an active item's row or of its block's References, from the References label to the block's end,
        into docs/proposals names a proposal, never a folder that holds them. A link into the repository at a commit
        or a release's tag reads as a relative link where the working tree holds its path, and is valid wherever it
        points where the tree no longer holds it.
    - The changelog holds an entry headed by its version. Its unreleased entry, the one that reads *Unreleased*, and
      each entry that uses a category, gives its changes under the standard's eight categories, in order, each once
      and none empty, and a migration with each breaking change. An entry's Work is no category. Each Work table's
      Proposal is empty, Unknown, or links its proposals, each relative link, from the root, into docs/proposals.
      An entry is published from the one the roadmap's latest release names down, every dated one where the roadmap
      names none, and none where it reads No release yet. Where it names a release no entry heads, which entries are
      published isn't known, and the checks that read it are left out.
    - docs/requests.md exists, and no REQUESTS.md at the root.
    - docs/decisions.md exists, and no DECISIONS.md at the root, and its entries keep the decision record's form.
      Every second-level heading but Index and Decisions by area is an entry, and gives its line: its first
      paragraph, wholly emphasized in single asterisks.
      - The lifecycle: an entry's line ends with its force, after " · ": In force; Superseded by [<title>](#<anchor>),
        alone; or one or more Superseded in part by [<title>](#<anchor>): <the part replaced>, joined by " · ".
        Either superseded form may give " on <Month D, YYYY>," before " by", or ", its date not recorded," where no
        record gives the date. An implementation state may come before the force, and an entry gives one force
        alone.
      - Supersession pairs: a replacement gives a bullet "- **Supersedes:**" linking each entry it replaces as
        [<title>](#<anchor>), outside inline code, and "in part" right after its colon makes every link it gives
        partial. A Supersedes bullet links at least one entry. Each superseded entry's force links its replacement,
        and the replacement's Supersedes links it back, full and partial agreeing.
      - Lifecycle consistency: an entry another one supersedes in full doesn't read In force, and the index doesn't
        list an entry superseded in full.
      - The index, where the record has one: the section Decisions by area holds a third-level heading for each area,
        each over a list of links to entries; each entry not superseded in full is listed once, and each link names
        an entry; and the Index section's table links each area's heading.
      - Unique anchors: no two headings, an entry's among them, give one anchor, and no explicit id repeats or
        repeats a heading's anchor.
      - The shape: no table holds decisions as its rows, one whose header names a Decision column, and a record over
        50 entries or 64 KB has an index.
    - No cell of a table in docs/decisions.md, docs/roadmap.md or a changelog entry's Work table is over 400 characters
      of plain text.
    - No document outside docs/templates leaves a template's placeholder, text in double braces that no $ opens.
    - The five records, README.md, CHANGELOG.md, docs/decisions.md, docs/requests.md and docs/roadmap.md, every entry
      included, take the form their templates give them, as docs/records.md sets out, each problem naming its record's
      line:
      - Each record's navigation line, the first block after its title, gives its template's links in order, and may
        add only links after them. A README gives it as the first block of its Project section, and the roadmap as
        its Progress's first line, "**Latest release** <version or No release yet> · **[On dev](#on-dev)** <version>",
        and "**Current focus** <one sentence>" after it.
      - The README gives a paragraph after its title, then First use, Example and Project as its first, second and
        last sections.
      - Each changelog entry is headed by its version in backticks, and its date line, *Unreleased* or
        *Month D, YYYY*, comes first, one paragraph after it at most. Every entry, a published one included, gives
        its changes under the categories, each opening with a bold lead, and a breaking change's migration as its
        sub-item, "  - **Migration** — …". No text stands between the navigation line and the first entry. Each
        published entry closes with its "### Work", after its categories, whose table's columns are #, Work, Proposal
        and Model time, its rows an item's number each, in the order of their numbers, and its total row,
        "| | **Total** | | **<hours>** |", closing it.
      - Each decision's status line reads *<Month D, YYYY> · Decided by <who> · Accepted or Rejected · <force>*, its
        date written Recorded on <Month D, YYYY> where only the day the decision was recorded is known, and
        Decision-maker not recorded in place of Decided by <who> where no record shows who took the decision, each
        date's form with either, an implementation state before the force where the entry gives one, and a
        superseded force gives its date, or its date not recorded where no record gives it. Its fields, written
        "- **<Field>:** …", are among Decision, Why, Alternatives, Applies to, Review and Supersedes, in that order,
        Supersedes alone repeated, then each field the root's dev-workflows.json declares under records
        decisionFields, once, in any order. Every entry gives Decision and Why, its Why "Not recorded." where no
        record gives the reason.
      - Each request is headed "## <number>. <outcome>", by a number no other request gives, and no table holds
        requests. Its status line reads *<state> · <target>*, the state Open, Planned, In progress, Answered,
        Deferred or Rejected. Its fields, written "- **<Field>** — …", are among Need, Current workaround, Related
        record, Acceptance, Evidence and Answered in, in that order. Every request gives Need, and an answered,
        deferred or rejected one gives Answered in.

    Apart from those, each proposal is held to the records that trace it, and one they don't is named as unrecorded:
    a proposal in docs/proposals/rejected to a decision in docs/decisions.md that links it; every other proposal to a
    link of docs/roadmap.md or of a changelog entry's Work table; and the proposal an item's row or its Work details
    References link, where its item is in progress at the stage Implementing or Verifying, blocked paused at either,
    or on dev, and the proposal a released item's Proposal links, to a decision that links it. A link at a commit or a
    release's tag names the proposal the working tree holds at its path, and none where the tree no longer holds it. A
    proposal is a document directly in docs/proposals or its rejected folder, or a folder of several files there,
    which a link to any of them counts for. A document's folder is never read as its approval.

    It gives the advisory findings apart too, where a reader may struggle, which fail nothing:

    - a document over 32 KB, and over 16 KB to each heading;
    - a row of the roadmap's Needs a decision or Outstanding work, or a Work details block, that reads done: one that
      holds ☑ or struck-through text, or opens with a word such as Done or Released;
    - an item of In progress, Next, Blocked or Outstanding work, but one at the stage Designing or paused at it, that
      links no design, plan, decision or request in its row or its Work details block;
    - a Work details block over 250 words;
    - the roadmap's current focus over one sentence, an item paused at Unknown, a released item whose proposal reads
      Unknown, a deferral whose reason and condition another repeats, and released items that all give one model
      time.

    A link is read as Test-DocumentLink reads it: an inline or a reference link, its label wrapped across lines too.

    .PARAMETER Root
    The repository's root.

    .PARAMETER Repository
    The repository, as owner/name, whose address a decision's link into the repository gives, at any ref. It names the
    repository whose dev-workflows.json is read too, the root's origin's where it's not given.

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

    # The structure. A link counts wherever it points in the document, its anchor aside.
    $folders = 'proposals', 'templates', 'examples'
    $strayFolders = [System.Collections.Generic.HashSet[string]]::new()

    # The path a link of a record points at, in full: a relative link resolves from the record's folder, docs unless
    # another is given, and one into the repository's address from its root. Nothing for a link elsewhere.
    $targetOf = {
        param([string] $Target, [string] $Folder = 'docs')

        $own = [regex]::Match($Target, $script:RepositoryLinkPattern, 'IgnoreCase')
        $isOwn = $Repository -and $own.Success -and $own.Groups['repository'].Value -ieq $Repository
        $path = if ($isOwn) { $own.Groups['path'].Value } else { ($Target -split '[?#]', 2)[0] }

        if ($path -and $path -notmatch '^[a-z][a-z0-9+.-]*:') {
            $from = if ($isOwn -or $path.StartsWith('/')) { $rootPath } else { Join-Path $rootPath $Folder }
            [System.IO.Path]::GetFullPath((Join-Path $from ([uri]::UnescapeDataString($path.TrimStart('/')))))
        }
    }
    $linkedFrom = {
        param([string] $Name)

        $linked = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        if ($names -ccontains $Name) { foreach ($link in & $linksOf $Name) { foreach ($path in & $targetOf $link.Target) { $null = $linked.Add($path) } } }
        , $linked
    }
    $decided = & $linkedFrom 'docs/decisions.md'

    # Each proposal, a document directly in docs/proposals or its rejected folder, or a folder of several files there,
    # by its name and its full path, and whether a link counts for it: one to it, or to anything in its folder.
    $proposals = [ordered]@{}
    $proposalsPath = [System.IO.Path]::GetFullPath((Join-Path $rootPath 'docs/proposals'))
    $isLinked = {
        param([object] $Proposal, [System.Collections.Generic.HashSet[string]] $Linked)

        if (-not $Proposal.IsFolder) { return $Linked.Contains($Proposal.Path) }
        foreach ($path in $Linked) { if ($path.TrimEnd('\', '/') -ieq $Proposal.Path -or $path.StartsWith($Proposal.Path + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) { return $true } }
        $false
    }

    # Each of the two records a project kept at the root before 1.0.0-rc.7 sits in docs.
    foreach ($old in $script:MovedRecord.Keys) {
        $moved = $script:MovedRecord[$old]

        if ($names -ccontains $old) {
            $problems.Add("$old holds $($moved.Record) at the root, where it belongs at $($moved.Path)")
        }
        elseif ($names -cnotcontains $moved.Path) {
            $problems.Add("$($moved.Path) doesn't exist")
        }
    }

    foreach ($name in $names | Where-Object { $_ -clike 'docs/*' }) {
        $parts = @($name.Split('/') | Select-Object -Skip 1)
        $file = $parts[-1]

        if ($parts.Count -eq 1) {
            if ($file -cmatch '(?:^|-)(?<type>design|implementation-plan)\.md$') {
                $type = if ($Matches['type'] -ceq 'design') { 'a design' } else { 'an implementation plan' }
                $problems.Add("$name is $type, which sits in docs/proposals, never at the root of docs")
            }

            if ($file -cmatch '^(?:design|implementation-plan|specification)\.md$') {
                $problems.Add("$name names no subject, where it's named <subject>-$file")
            }

            continue
        }

        $folder = $parts[0]

        if ($script:RetiredFolder.Contains("docs/$folder")) {
            if ($strayFolders.Add($folder)) {
                $problems.Add("docs/$folder is a folder the structure no longer has: its documents belong in $($script:RetiredFolder["docs/$folder"]), where Convert-RecordForm moves them")
            }

            continue
        }

        if ($folders -cnotcontains $folder) {
            if ($strayFolders.Add($folder)) {
                $problems.Add("docs/$folder isn't one of the structure's folders: proposals, templates and examples")
            }

            continue
        }

        if ($folder -cne 'proposals') {
            if ($parts.Count -gt 2) { $problems.Add("$name nests a folder in docs/$folder, which holds its documents directly") }
            continue
        }

        # In docs/proposals: its documents and its rejected folder's, and a folder of a proposal of several files in
        # either.
        $isRejected = $parts.Count -gt 2 -and $parts[1] -ceq 'rejected'
        $depth = if ($isRejected) { 3 } else { 2 }

        if ($parts.Count -gt $depth + 1) {
            $problems.Add("$name nests a folder in a proposal's own folder, which holds its documents directly")
            continue
        }

        $isFolder = $parts.Count -eq $depth + 1
        $proposalName = "docs/$(@($parts | Select-Object -First $depth) -join '/')"
        if (-not $proposals.Contains($proposalName)) { $proposals[$proposalName] = [pscustomobject]@{ Name = $proposalName; Path = [System.IO.Path]::GetFullPath((Join-Path $rootPath $proposalName)); IsFolder = $isFolder; IsRejected = $isRejected } }
        if ($isFolder) { continue }

        if ($file -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*\.md$') {
            $problems.Add("$name isn't named in lowercase words joined by hyphens")
        }
        elseif ($file -ceq 'roadmap.md') {
            $problems.Add("$name is a general document, which sits at the root of docs")
        }
        elseif ($file -cmatch '^(?:design|implementation-plan|specification)\.md$') {
            $problems.Add("$name names no subject, where it's named <subject>-$file")
        }
        elseif ($file -cmatch '^(?<subject>.+)-implementation-plan\.md$') {
            $design = "$($Matches['subject'])-design.md"

            if ($names -cnotcontains "docs/proposals/$design" -and $names -cnotcontains "docs/proposals/rejected/$design") {
                $problems.Add("$name has no design of its subject, $design")
            }
        }
    }

    # A rejected proposal is kept for its history, so the decision that rejected it links it.
    foreach ($proposal in $proposals.Values | Where-Object IsRejected) {
        if (-not (& $isLinked $proposal $decided)) {
            $unrecorded.Add("$($proposal.Name) is a rejected proposal, and no decision in docs/decisions.md links it")
        }
    }

    # The README's links to the records.
    if ($names -ccontains 'README.md') {
        $labels = [System.Collections.Generic.HashSet[string]]::new()

        foreach ($link in & $linksOf 'README.md' | Where-Object { -not $_.Image }) {
            $null = $labels.Add($link.Label)
        }

        foreach ($label in 'Roadmap', 'Changelog', 'Decisions', 'Requests') {
            if (-not $labels.Contains($label)) {
                $problems.Add("README.md gives no link labeled $label")
            }
        }
    }
    else {
        $problems.Add('README.md doesn''t exist')
    }

    # The roadmap: its sections, in order, Progress's tables, each table's columns, its items' numbers, stages and
    # cells, and its Work details, each block of an item still on it. The changelog's Work tables keep the released
    # items, whose numbers count with the roadmap's.
    if ($names -ccontains 'docs/features-status.md') {
        $problems.Add('docs/features-status.md is still there, where the roadmap holds what it held: move its rows to docs/roadmap.md and remove it')
    }

    $roadmap = $null
    if ($names -ccontains 'docs/roadmap.md') {
        $roadmap = Read-RoadmapRecord -Line ([System.IO.File]::ReadAllLines((Join-Path $rootPath 'docs/roadmap.md')))
    }
    $latestRelease = if ($roadmap) { $roadmap.LatestRelease } else { $null }
    $changelogLines = @(if ($names -ccontains 'CHANGELOG.md') { [System.IO.File]::ReadAllLines((Join-Path $rootPath 'CHANGELOG.md')) })
    $released = @(Read-ChangelogWork -Line $changelogLines -LatestRelease $latestRelease)
    $numbered = [ordered]@{}
    $addNumber = {
        param([string] $Number, [string] $Place)
        $key = ConvertTo-ItemNumber -Text $Number
        if (-not $numbered.Contains($key)) { $numbered[$key] = [System.Collections.Generic.List[string]]::new() }
        $numbered[$key].Add($Place)
    }
    # A link into the repository at a commit or a release's tag, which holds what it links as it was there.
    $isAtFixedRef = {
        param([string] $Target)
        $own = [regex]::Match($Target, $script:RepositoryLinkPattern, 'IgnoreCase')
        $Repository -and $own.Success -and $own.Groups['repository'].Value -ieq $Repository -and
        $own.Groups['ref'].Value -cmatch '^(?:v\d.*|[0-9a-f]{7,40})$'
    }
    # The proposals the links of the lines given name, where each link a relative one of which points into
    # docs/proposals, its target resolved from the folder of the document given, and the problems of a link elsewhere.
    # A reference definition given resolves a link and is no link of its own. A link at a fixed ref names what the
    # working tree holds at its path, as a relative link does, and is valid wherever it points where the tree no longer
    # holds that path.
    $proposalsOf = {
        param([string[]] $Text, [string[]] $Definitions, [string] $Folder, [string] $Owner, [switch] $AnyLink)

        $count = @($Text).Count

        foreach ($link in @(Get-MarkdownLink -Line (@($Text) + @($Definitions)) | Where-Object { $_.Line -lt $count -and -not $_.Image })) {
            $path = & $targetOf $link.Target $Folder
            if (-not $path) { continue }
            if ((& $isAtFixedRef $link.Target) -and -not (Test-Path -LiteralPath $path)) { continue }
            $path = $path.TrimEnd('\', '/')

            if ($path -ieq $proposalsPath) {
                $problems.Add("$Owner links $($link.Target) as its proposal, a folder that holds proposals rather than one")
                continue
            }

            $isInProposals = $path.StartsWith($proposalsPath + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)

            if (-not $isInProposals) {
                if (-not $AnyLink) {
                    $problems.Add("$Owner links $($link.Target) as its proposal, where a proposal sits in docs/proposals")
                }

                continue
            }

            $linked = [System.Collections.Generic.HashSet[string]]::new([string[]] @($path), [System.StringComparer]::OrdinalIgnoreCase)
            $named = @($proposals.Values | Where-Object { & $isLinked $_ $linked })

            if ($named.Count -eq 0 -and (Test-Path -LiteralPath $path -PathType Container)) {
                $problems.Add("$Owner links $($link.Target) as its proposal, a folder that holds proposals rather than one")
                continue
            }

            $named
        }
    }
    $notDecided = {
        param([object[]] $Named, [string] $Whose)

        foreach ($proposal in $Named | Where-Object { -not (& $isLinked $_ $decided) }) {
            $unrecorded.Add("$($proposal.Name) is the proposal of $Whose, and no decision in docs/decisions.md links it")
        }
    }
    # An item's title as a block's heading gives it: the text of the link to its block where the cell links one, its
    # escaped pipes read as pipes, and a closing period aside.
    $titleOf = {
        param([string] $Text)
        $toBlock = [regex]::Match($Text, '\[(?<label>[^\[\]]*)\]\(#work-[0-9]+\)')
        $title = if ($toBlock.Success) { $toBlock.Groups['label'].Value } else { $Text }
        (ConvertTo-PlainText -Text $title).Replace('\|', '|').TrimEnd('.').TrimEnd()
    }
    $workLinked = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $isPublishedKnown = $true

    if ($roadmap -and $roadmap.LatestRelease -and $changelogLines.Count -gt 0 -and
        @($released | Where-Object Version -CEQ $roadmap.LatestRelease).Count -eq 0) {
        $isPublishedKnown = $false
        $problems.Add("docs/roadmap.md's Progress gives the latest release $($roadmap.LatestRelease), which no entry of CHANGELOG.md " +
            "heads, so which entries are published isn't known")
    }

    if (-not $roadmap) {
        $problems.Add('docs/roadmap.md doesn''t exist')
    }
    else {
        $titles = @($roadmap.Sections | ForEach-Object { $_.Title })
        $expected = $script:RoadmapSection

        if (($titles -join "`n") -cne ($expected -join "`n")) {
            $found = if ($titles.Count -gt 0) { $titles -join ', ' } else { 'none' }
            $problems.Add("docs/roadmap.md's sections are $found, where the standard gives $(@($expected | Select-Object -SkipLast 1) -join ', ') and $($expected[-1]), in that order")
        }

        if ($titles -ccontains 'Progress' -and ($roadmap.ProgressTitles -join "`n") -cne ($script:ProgressTable -join "`n")) {
            $found = if ($roadmap.ProgressTitles.Count -gt 0) { $roadmap.ProgressTitles -join ', ' } else { 'none' }
            $problems.Add("docs/roadmap.md's Progress has the subsections $found, where the standard gives In progress, Next and " +
                "Blocked, in that order, each holding its table")
        }

        # A table in Progress before its first third-level heading, as a progress table before 1.0.0-rc.7 is.
        $progressLines = @($roadmap.Sections | Where-Object Title -CEQ 'Progress' | Select-Object -First 1 | ForEach-Object { $_.Lines })
        $progressMasked = Get-MaskedProseLine -Line ([string[]] $progressLines)

        for ($at = 0; $at + 1 -lt $progressMasked.Count; $at++) {
            if ($null -ne $progressMasked[$at] -and $progressMasked[$at] -match '^#{3,6}\s') { break }
            $isTable = $null -ne $progressMasked[$at] -and $progressMasked[$at].Trim().StartsWith('|') -and
            $null -ne $progressMasked[$at + 1] -and $progressMasked[$at + 1] -match $script:TableSeparatorPattern

            if ($isTable) {
                $problems.Add("docs/roadmap.md's Progress holds a table outside In progress, Next and Blocked, with the columns " +
                    "$((Split-TableRow -Row $progressMasked[$at]) -join ', '), where its work sits in those three tables")
                break
            }
        }

        $definitions = @(& $linesOf 'docs/roadmap.md' | Where-Object { $_ -match '^ {0,3}\[[^\]]+\]:' })

        foreach ($title in $roadmap.Tables.Keys) {
            $columns = @($script:RoadmapTable[$title])
            $table = $roadmap.Tables[$title]

            if ($table.IsNone -or $table.IsUnknown) {
                continue
            }

            if (($table.Header -join "`n") -cne ($columns -join "`n")) {
                $problems.Add("docs/roadmap.md's $title holds neither its table, with the columns $($columns -join ', '), nor None or " +
                    "Unknown")
                continue
            }

            foreach ($row in $table.Rows) {
                $cellAt = { param([int] $Column) if ($row.Count -gt $Column) { $row[$Column] } else { '' } }
                $first = & $cellAt 0
                $rowText = ConvertTo-PlainText -Text (@($row | Where-Object { $_ }) -join ' | ')
                $which = if ($columns[0] -ceq '#') { "item $first" } else { "row '$(ConvertTo-PlainText -Text $first)'" }

                if ($columns[0] -ceq '#') {
                    if (-not $first) {
                        $which = "the row '$rowText'"
                        $problems.Add("docs/roadmap.md's $title has a row with no number, '$rowText', where each row gives its " +
                            "item's number")
                    }
                    elseif ($first -cnotmatch $script:ItemNumberPattern) {
                        $problems.Add("docs/roadmap.md's $title has a row numbered '$first', where an item's number is a whole number")
                    }
                    else {
                        & $addNumber $first "docs/roadmap.md's $title"

                        $toBlocks = @(Get-MarkdownLink -Line (@(& $cellAt 1) + $definitions) |
                                Where-Object { $_.Line -eq 0 -and $_.Target -cmatch '^#work-[0-9]+$' })

                        foreach ($link in $toBlocks) {
                            if ((ConvertTo-ItemNumber -Text $link.Target.Substring(6)) -cne (ConvertTo-ItemNumber -Text $first)) {
                                $problems.Add("docs/roadmap.md's $title gives $which a link to $($link.Target), where an item's " +
                                    "title links its own block, #work-$first")
                            }
                        }
                    }
                }

                if ($row.Count -gt $columns.Count) {
                    $problems.Add("docs/roadmap.md's $title gives $which a row of $($row.Count) cells, where its table has " +
                        "$($columns.Count) columns")
                }

                for ($column = [int] ($columns[0] -ceq '#'); $column -lt $columns.Count; $column++) {
                    $cell = & $cellAt $column

                    if ($cell) { continue }

                    $deferred = "docs/roadmap.md defers $(ConvertTo-PlainText -Text $first)"

                    if ($title -ceq 'Deferred' -and $column -eq 1) { $problems.Add("$deferred without its reason") }
                    elseif ($title -ceq 'Deferred' -and $column -eq 2) { $problems.Add("$deferred without the condition that reopens it") }
                    else { $problems.Add("docs/roadmap.md's $title gives $which with no $($columns[$column]), for the session to fill") }
                }

                $stage = & $cellAt 3

                if ($title -ceq 'In progress' -and $stage -and $script:WorkStage -cnotcontains $stage) {
                    $problems.Add("docs/roadmap.md's In progress gives $which the stage '$stage', where Stage is Designing, Awaiting " +
                        "approval, Implementing or Verifying")
                }

                $isPausedAt = $script:PausedAt -ccontains $stage -or $stage -cmatch $script:UnknownCellPattern

                if ($title -ceq 'Blocked' -and $stage -and -not $isPausedAt) {
                    $problems.Add("docs/roadmap.md's Blocked gives $which as paused at '$stage', where Paused at is Designing, " +
                        "Awaiting approval, Implementing, Verifying, Next, Outstanding or *Unknown.*")
                }

                if ($title -ceq 'On dev' -and $isPublishedKnown -and $first -cmatch $script:ItemNumberPattern) {
                    $target = ConvertTo-PlainText -Text (& $cellAt 2)

                    if (@($released | Where-Object { $_.IsPublished -and $_.Version -ceq $target }).Count -gt 0) {
                        $problems.Add("docs/roadmap.md's On dev gives $which, which targets $target, a published release, where " +
                            "released work leaves the roadmap for its changelog entry's Work")
                    }
                }
            }
        }

        # The items a Deferred row groups count among the roadmap's numbers.
        foreach ($item in $roadmap.Deferred) {
            & $addNumber $item.Key "docs/roadmap.md's Deferred"
        }

        # Each Work details block, of an item still on the roadmap, under its anchor, its row's number and title, with
        # its fields, and the proposals its References link.
        $blocked = [System.Collections.Generic.HashSet[string]]::new()
        $blockNamed = @{}

        foreach ($block in $roadmap.Blocks) {
            if ($block.Heading -cnotmatch '^(?<number>[0-9]+)\.\s+(?<title>\S.*)$') {
                $problems.Add("docs/roadmap.md's Work details give the heading '$($block.Heading)', where a block's heading gives its " +
                    "row's number and title, as '12. The outcome'")
                continue
            }

            $number = $Matches['number']
            $heading = (ConvertTo-PlainText -Text $Matches['title']).Replace('\|', '|').TrimEnd('.').TrimEnd()
            $owner = "docs/roadmap.md's Work details block of item $number"
            $item = @($roadmap.Items | Where-Object Key -CEQ $block.Key | Select-Object -First 1)
            $isDeferred = @($roadmap.Deferred | Where-Object Key -CEQ $block.Key).Count -gt 0

            if ($block.Anchor -cne "work-$number") {
                $opens = if ($block.Anchor) { "opens with the anchor '$($block.Anchor)'" }
                elseif ($block.AnchorText) { "opens with the anchor '$($block.AnchorText)'" }
                else { 'opens with no anchor' }
                $problems.Add("$owner $opens, where it opens with <a id=`"work-$number`"></a>")
            }

            if (-not $blocked.Add($block.Key)) {
                $problems.Add("docs/roadmap.md's Work details give item $number twice")
                continue
            }

            if ($item.Count -eq 0 -and -not $isDeferred) {
                $problems.Add("docs/roadmap.md's Work details give item $number, which no row of the roadmap numbers, where a block " +
                    "belongs to an item still on the roadmap")
                continue
            }

            if ($item.Count -eq 1) {
                $rowTitle = & $titleOf $item[0].Cells[@($script:RoadmapTable[$item[0].Table])[1]]

                if ($heading -cne $rowTitle) {
                    $problems.Add("$owner is headed '$heading', where its row names it '$rowTitle'")
                }
            }

            $isOpen = $item.Count -eq 0 -or $item[0].Table -cne 'On dev'
            $fields = Read-WorkDetailField -Label $owner -Line @($block.Lines) -Required @(if ($isOpen) { 'Goal', 'Scope', 'Done when' })

            foreach ($text in $fields.Problems) {
                $problems.Add($text)
            }

            $blockNamed[$block.Key] = @(& $proposalsOf @($fields.References) $definitions 'docs' $owner -AnyLink)
        }

        # Each active item's proposals, those its row links and those its block's References link, each of which a
        # decision links once the item is at Implementing or Verifying, or on dev.
        foreach ($item in $roadmap.Items | Where-Object { $_.Key -and $_.Table -cin 'In progress', 'Blocked', 'On dev' }) {
            $stage = switch ($item.Table) {
                'In progress' { $item.Cells['Stage'] }
                'Blocked' { $item.Cells['Paused at'] }
                default { '' }
            }

            if ($item.Table -cne 'On dev' -and $stage -cnotin 'Implementing', 'Verifying') { continue }

            $fromRow = @(& $proposalsOf @($item.Row) $definitions 'docs' "docs/roadmap.md's item $($item.Number)" -AnyLink)
            $fromBlock = if ($blockNamed.ContainsKey($item.Key)) { @($blockNamed[$item.Key]) } else { @() }
            $named = @(@($fromRow) + @($fromBlock) | Group-Object -Property Name | ForEach-Object { $_.Group[0] })
            $whose = if ($item.Table -ceq 'On dev') { "docs/roadmap.md's item $($item.Number), on dev" }
            else { "docs/roadmap.md's item $($item.Number), at the stage $stage" }

            & $notDecided $named $whose
        }
    }

    # Each released item's proposals, in its changelog entry's Work table: none, Unknown, or the links a relative one of
    # which points into docs/proposals, each of which a decision links.
    $changelogDefinitions = @(Get-UncommentedProseLine -Line $changelogLines | Where-Object { $_ -match '^ {0,3}\[[^\]]+\]:' })

    foreach ($entry in $released | Where-Object Work) {
        foreach ($row in $entry.Work.Rows) {
            if ($row.Count -eq 0 -or $row[0] -cnotmatch $script:ItemNumberPattern) { continue }

            & $addNumber $row[0] "CHANGELOG.md's Work of $($entry.Version)"
            $cell = if ($row.Count -gt 2) { $row[2].Trim() } else { '' }
            if (-not $cell -or $cell -cmatch $script:UnknownCellPattern) { continue }

            $owner = "CHANGELOG.md's item $($row[0]) in the Work of $($entry.Version)"
            $links = @(Get-MarkdownLink -Line (@($cell) + $changelogDefinitions) | Where-Object { $_.Line -eq 0 -and -not $_.Image })

            if ($links.Count -eq 0) {
                $problems.Add("$owner gives '$cell' as its proposal, where the cell links its proposals, reads Unknown, or is empty")
                continue
            }

            foreach ($link in $links) { foreach ($path in & $targetOf $link.Target '.') { $null = $workLinked.Add($path) } }
            $named = @(& $proposalsOf @($cell) $changelogDefinitions '.' $owner)
            & $notDecided $named "CHANGELOG.md's item $($row[0]), released in $($entry.Version)"
        }
    }

    foreach ($number in $numbered.Keys | Where-Object { $numbered[$_].Count -gt 1 }) {
        $places = @($numbered[$number])
        $problems.Add("the number $number is given to $($places.Count) items, in $(@($places | Select-Object -SkipLast 1) -join ', ') " +
            "and $($places[-1]), where each item's number is used once across the roadmap's tables and the changelog's Work tables")
    }

    # Every proposal not rejected is linked from the roadmap, wherever it links it, or from a changelog's Work table.
    $onRoadmap = & $linkedFrom 'docs/roadmap.md'

    foreach ($proposal in $proposals.Values | Where-Object { -not $_.IsRejected }) {
        if (-not (& $isLinked $proposal $onRoadmap) -and -not (& $isLinked $proposal $workLinked)) {
            $unrecorded.Add("$($proposal.Name) is a proposal neither docs/roadmap.md nor a Work table of CHANGELOG.md links")
        }
    }

    # The changelog's entries: the unreleased one, and each that uses a category. A change is an item of a list.
    $changePattern = '^(?:[-*+]|\d+[.)])\s+(?<change>.*)$'
    $categories = $script:ChangelogCategory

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
            # An entry's Work closes it and is no category.
            $entryCategories = @($entry.Categories | Where-Object Title -CNE 'Work')

            if ($entryCategories.Count -eq 0) {
                $first = @($entry.Section.Lines | Where-Object { $_.Trim() } | Select-Object -First 1)

                if ($first.Count -eq 1 -and $first[0].Trim() -cmatch '^\*Unreleased(\*| ·)' -and @($entry.Section.Lines | Where-Object { $_.TrimStart() -match $changePattern }).Count -gt 0) {
                    $problems.Add("CHANGELOG.md's unreleased entry, $($entry.Version), gives its changes outside the standard's categories")
                }

                continue
            }

            $last = -1

            foreach ($category in $entryCategories) {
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

    # The decision record's entries: each one's force, its supersessions linked both ways, its index and its anchors.
    if ($names -ccontains 'docs/decisions.md') {
        foreach ($problem in Get-DecisionRecordProblem -Line @(& $linesOf 'docs/decisions.md')) {
            $problems.Add($problem)
        }
    }

    # A template's placeholder left in a document a repository wrote.
    foreach ($name in $names | Where-Object { $_ -cnotlike 'docs/templates/*' }) {
        foreach ($prose in & $linesOf $name) {
            foreach ($match in [regex]::Matches(($prose -replace $script:CodeSpanPattern, ''), '(?<!\$)\{\{[^{}]*\}\}')) {
                $problems.Add("$name leaves a template's placeholder, $($match.Value)")
            }
        }
    }

    # The decision record's and the roadmap's shape.
    foreach ($problem in Get-RecordShapeProblem -RootPath $rootPath -Name $names) {
        $problems.Add($problem)
    }

    # The five records' form, as their templates give it.
    $records = [ordered]@{}

    foreach ($name in @($script:RecordNavigation.Keys) | Where-Object { $names -ccontains $_ }) {
        $records[$name] = [System.IO.File]::ReadAllLines((Join-Path $rootPath $name))
    }

    $form = @(Get-RecordFormProblem -Record $records -DecisionField (Get-DeclaredDecisionField -RootPath $rootPath -Repository $Repository))

    foreach ($item in $form | Where-Object { -not $_.IsAdvisory }) {
        $problems.Add($item.Text)
    }

    $findings = @(Get-DocumentFinding -RootPath $rootPath -Name $names) + @($form | Where-Object IsAdvisory | ForEach-Object { $_.Text })

    [pscustomobject]@{ Documents = $documents.Count; Problems = @($problems); Unrecorded = @($unrecorded); Findings = $findings }
}

# The words of a text, as the conversion of a record keeps them: each run of letters and digits, its case kept.
function Get-RecordWord {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    foreach ($match in [regex]::Matches($Text, '[\p{L}\p{N}]+')) {
        $match.Value
    }
}

# A record's lines split at its title and its second-level headings, read outside code and comments: the preamble
# before its first second-level heading, the title's line included, then each section from its heading, each with
# its title, the index of its first line and its lines.
function Split-RecordLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $part = Get-RecordPart -Masked (Get-MaskedProseLine -Line $Line)
    $starts = @(0) + @($part.Sections | ForEach-Object { $_.Index }) + @($Line.Count)
    $titles = @('') + @($part.Sections | ForEach-Object { $_.Title })

    for ($index = 0; $index + 1 -lt $starts.Count; $index++) {
        [pscustomobject]@{
            Title = $titles[$index]
            Index = $starts[$index]
            Lines = @(if ($starts[$index + 1] -gt $starts[$index]) { $Line[$starts[$index]..($starts[$index + 1] - 1)] })
        }
    }
}

# The field names a record's conversion renames, each to its template's, and the names it keeps.
$script:DecisionFieldRename = [ordered]@{
    'Decided' = 'Decision'; 'Decision' = 'Decision'; 'Why' = 'Why'; 'Turned down' = 'Alternatives'; 'Declined' = 'Alternatives'
    'Alternatives' = 'Alternatives'; 'Applies to' = 'Applies to'; 'Review' = 'Review'; 'Supersedes' = 'Supersedes'
}
$script:RequestFieldRename = [ordered]@{
    'Needed' = 'Need'; 'Need' = 'Need'; 'Current workaround' = 'Current workaround'
    "Producer's record" = 'Related record'; 'Related record' = 'Related record'; 'Done when' = 'Acceptance'
    'Acceptance' = 'Acceptance'; 'Evidence' = 'Evidence'; 'Answer' = 'Answered in'; 'Answered in' = 'Answered in'
}
$script:FieldItemPattern = '^(?<marker>[-*+])\s+\*\*(?<label>[^*]+?)\*\*(?<after>.*)$'

# A field's label read against the names a conversion knows: the name it opens with, the longest known, and what the
# label adds after it, such as a qualifier, or nothing where it names no known field.
function Read-FieldLabel {
    param([Parameter(Mandatory)] [string] $Label, [Parameter(Mandatory)] [System.Collections.IDictionary] $Rename)

    foreach ($name in @($Rename.Keys) | Sort-Object Length -Descending) {
        if ($Label.StartsWith($name, [System.StringComparison]::Ordinal)) {
            $suffix = $Label.Substring($name.Length)

            if ($suffix -ceq '' -or $suffix -match '^[:,]') {
                return [pscustomobject]@{ Name = $name; Qualifier = $suffix.TrimStart(',', ':').Trim().TrimEnd(':').Trim() }
            }
        }
    }
}

# A field's line in its template's form: its name renamed, written as - **<Field>:** for a decision or - **<Field>** —
# for a request, and what its label added kept after it. A line that holds no known field stays as it is, but with
# -Unknown, where a field the template has no place for, written - **<Label>:** or - **<Label>** — or as one of them
# with its colon outside the bold, takes the template's form with its label kept.
function ConvertTo-FieldLine {
    param(
        [Parameter(Mandatory)] [string] $Line,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Rename,
        [Parameter(Mandatory)] [ValidateSet('colon', 'dash')] [string] $Form,
        [switch] $Unknown
    )

    if ($Line -cnotmatch $script:FieldItemPattern) {
        return $Line
    }

    $marker = $Matches['marker']
    $after = $Matches['after']
    $written = $Matches['label'].Trim()
    $label = Read-FieldLabel -Label $written -Rename $Rename

    if (-not $label) {
        $isField = ($written.EndsWith(':') -and ($after -ceq '' -or $after -match '^\s')) -or $after -match '^(?::(?:\s|$)| (?:—|–)(?:\s|$))'

        if (-not $Unknown -or -not $isField -or $written.TrimEnd(':').Trim() -ceq '') {
            return $Line
        }

        $label = [pscustomobject]@{ Name = $written.TrimEnd(':').Trim(); Qualifier = '' }
        $Rename = @{ $label.Name = $label.Name }
    }

    $rest = ($after -replace '^\s*(?::|—|–)?\s*', '')
    $name = $Rename[$label.Name]
    $head = if ($Form -ceq 'colon') { "$marker **${name}:**" } else { "$marker **$name**" }
    $tail = @(if ($label.Qualifier) { "$($label.Qualifier):" }) + @(if ($rest) { $rest }) -join ' '

    if (-not $tail) { $head }
    elseif ($Form -ceq 'colon') { "$head $tail" }
    else { "$head — $tail" }
}

# The items of an entry's body, its lines after its status line: each top-level list item with the lines that
# continue it and the blank lines after it, and whether the body holds only items, the lines before the first, the
# lines after the last, and whether the items are separated by blank lines. Each line is its text and its text
# outside code and comments.
function Read-EntryItem {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Line)

    $items = [System.Collections.Generic.List[object]]::new()
    $leading = [System.Collections.Generic.List[object]]::new()
    $onlyItems = $true
    $isLoose = $false
    $previousBlank = $true

    # The lines of explicit ids alone that end the body, with the blank lines among them, belong to the next entry.
    $end = $Line.Count
    while ($end -gt 0 -and $null -ne $Line[$end - 1].Prose -and (-not $Line[$end - 1].Prose.Trim() -or $Line[$end - 1].Text -match $script:IdsAlonePattern)) { $end-- }
    $next = @($Line | Select-Object -Skip $end)

    foreach ($current in $Line | Select-Object -First $end) {
        $prose = $current.Prose
        $isBlank = $null -ne $prose -and -not $prose.Trim()

        if ($null -ne $prose -and -not $isBlank -and $prose -notmatch '^\s' -and $prose -match $script:ListItemPattern) {
            if ($items.Count -gt 0 -and $previousBlank) { $isLoose = $true }
            $items.Add([pscustomobject]@{ Lines = [System.Collections.Generic.List[object]]::new() })
            $items[-1].Lines.Add($current)
        }
        elseif ($items.Count -eq 0) {
            $leading.Add($current)
            if (-not $isBlank -and $null -ne $prose) { $onlyItems = $false }
        }
        else {
            if ($null -ne $prose -and -not $isBlank -and $prose -notmatch '^\s' -and ($previousBlank -or $prose -match '^#')) { $onlyItems = $false }
            $items[-1].Lines.Add($current)
        }

        if ($null -ne $prose) { $previousBlank = $isBlank }
    }

    # The blank lines after each item belong between the items, and those after the last end the body.
    $trailing = [System.Collections.Generic.List[object]]::new()

    foreach ($item in $items) {
        $kept = [System.Collections.Generic.List[object]]::new()
        $blanks = [System.Collections.Generic.List[object]]::new()

        foreach ($current in $item.Lines) {
            if ($null -ne $current.Prose -and -not $current.Prose.Trim()) { $blanks.Add($current) }
            else { $kept.AddRange($blanks); $blanks.Clear(); $kept.Add($current) }
        }

        $item.Lines = $kept
        $item | Add-Member -NotePropertyName After -NotePropertyValue @()
        if ($item -eq $items[-1]) { $trailing.AddRange($blanks) } else { $item.After = @($blanks) }
    }

    foreach ($current in $next) { $trailing.Add($current) }

    [pscustomobject]@{ Leading = @($leading); Items = @($items); Trailing = @($trailing); OnlyItems = $onlyItems; IsLoose = $isLoose }
}

# The lines of an entry's body with its items in its template's order, where every item is a field the template
# names or the project declares and the body holds nothing else, and as they are otherwise. Where no item moves, each
# keeps the blank lines that followed it; where any moves, the items are separated by one blank line each where the
# body's list is loose.
function Write-EntryItem {
    param([Parameter(Mandatory)] [object] $Body, [Parameter(Mandatory)] [string[]] $Order, [string[]] $Declared = @())

    $items = @($Body.Items)
    $names = @($items | ForEach-Object { if ($_.Lines[0].Text -cmatch $script:FieldItemPattern) { $Matches['label'].TrimEnd(':').Trim() } else { '' } })
    $isOrdered = $Body.OnlyItems -and @($names | Where-Object { $Order -cnotcontains $_ -and $Declared -cnotcontains $_ }).Count -eq 0
    $isMoved = $false

    if ($isOrdered) {
        # A declared field follows the template's, the declared ones in the order the entry gives them.
        $keyOf = { param($name) if ($Declared -ccontains $name) { $Order.Count } else { [array]::IndexOf($Order, $name) } }
        $positions = @(for ($index = 0; $index -lt $items.Count; $index++) { [pscustomobject]@{ Item = $items[$index]; Key = (& $keyOf $names[$index]) * 10000 + $index } })
        $sorted = @($positions | Sort-Object Key)
        $isMoved = (@($positions | ForEach-Object { $_.Key }) -join ',') -cne (@($sorted | ForEach-Object { $_.Key }) -join ',')
        $items = @($sorted | ForEach-Object { $_.Item })
    }

    @($Body.Leading | ForEach-Object { $_.Text })

    for ($index = 0; $index -lt $items.Count; $index++) {
        if ($index -gt 0 -and $isMoved -and $Body.IsLoose) { '' }
        @($items[$index].Lines | ForEach-Object { $_.Text })
        if (-not $isMoved -and $index + 1 -lt $items.Count -and $items[$index].PSObject.Properties['After']) { @($items[$index].After | ForEach-Object { $_.Text }) }
    }

    @($Body.Trailing | ForEach-Object { $_.Text })
}

# A record's navigation line in its template's form: the template's segments, in order, each taken from the line the
# record gives where it gives one and from the template's own otherwise, then the record's other segments but those
# its template no longer gives. A segment the record lacks and the template gives no default for is left out.
function ConvertTo-NavigationLine {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [AllowEmptyString()] [string] $Existing = '',
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Default
    )

    $segments = @(if ($Existing) { Read-NavigationLine -Text $Existing })
    $used = [System.Collections.Generic.HashSet[int]]::new()
    $output = [System.Collections.Generic.List[string]]::new()

    $retired = @(if ($script:NavigationRetired.Contains($Name)) { $script:NavigationRetired[$Name] })

    foreach ($expected in $script:RecordNavigation[$Name] | Where-Object { $_.Label -cnotin $retired }) {
        $found = -1

        for ($index = 0; $index -lt $segments.Count; $index++) {
            if (-not $used.Contains($index) -and $segments[$index].Kind -ceq $expected.Kind -and $segments[$index].Label -ceq $expected.Label) {
                $found = $index
                break
            }
        }

        if ($found -ge 0) {
            $null = $used.Add($found)
            $output.Add($segments[$found].Text)
        }
        elseif ($Default[$expected.Label]) {
            $output.Add($Default[$expected.Label])
        }
    }

    for ($index = 0; $index -lt $segments.Count; $index++) {
        if (-not $used.Contains($index) -and -not ($segments[$index].Kind -ceq 'link' -and $segments[$index].Label -cin $retired)) {
            $output.Add($segments[$index].Text)
        }
    }

    $output -join ' · '
}

# The navigation line's segments the template gives each record by default, at the record's own place. The roadmap's
# navigation is Progress's first line, which ConvertTo-RoadmapForm writes.
$script:NavigationDefault = @{
    'README.md'         = @{ 'Roadmap' = '[Roadmap](docs/roadmap.md)'; 'Changelog' = '[Changelog](CHANGELOG.md)'; 'Decisions' = '[Decisions](docs/decisions.md)'; 'Requests' = '[Requests](docs/requests.md)' }
    'CHANGELOG.md'      = @{ 'Roadmap' = '[Roadmap](docs/roadmap.md)'; 'Decisions' = '[Decisions](docs/decisions.md)' }
    'docs/decisions.md' = @{ 'Roadmap' = '[Roadmap](roadmap.md)' }
    'docs/requests.md'  = @{ 'Roadmap' = '[Roadmap](roadmap.md)'; 'Changelog' = '[Changelog](../CHANGELOG.md)' }
}

# The links a record's navigation line gave before 1.0.0-rc.7 that its template no longer gives, by their labels:
# the decision record's link to the roadmap's rejected proposals, which leave the roadmap from then.
$script:NavigationRetired = @{ 'docs/decisions.md' = @('Rejected proposals') }

# A record's lines with its navigation line in its template's form: the first block after its title, or after its
# Project section's heading in a README, rewritten where it's a navigation line, and the template's line put before it
# where it's text. A README without a Project section, and a record without a title, stay as they are.
function Update-NavigationLine {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Default,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [System.Collections.Generic.List[string]] $Change
    )

    $part = Get-RecordPart -Masked (Get-MaskedProseLine -Line $Line)

    if ($Name -ceq 'README.md') {
        $project = @($part.Sections | Where-Object Title -CEQ 'Project' | Select-Object -First 1)
        if ($project.Count -eq 0) { return , $Line }
        $after = $project[0].Index
        $blocks = @(Get-RecordBlock -Item $project[0].Lines)
    }
    else {
        if (-not $part.Title) { return , $Line }
        $after = $part.Title.Index
        $blocks = @(Get-RecordBlock -Item $part.Preamble)
    }

    $block = if ($blocks.Count -gt 0) { $blocks[0] } else { $null }
    $existing = if ($block) { @($block.Lines | ForEach-Object { $_.Text.Trim() }) -join ' ' } else { '' }
    $isNavigation = $block -and (Test-NavigationLine -Text $existing)
    $segments = @(if ($isNavigation) { Read-NavigationLine -Text $existing })
    $links = @($segments | Where-Object Kind -CNE 'text' | ForEach-Object { $_.Text }) -join ' · '
    $text = @($segments | Where-Object Kind -CEQ 'text' | ForEach-Object { $_.Text }) -join ' · '
    $navigation = ConvertTo-NavigationLine -Name $Name -Existing $links -Default $Default

    if ($isNavigation) {
        $first = $block.Lines[0].Index
        $last = $block.Lines[-1].Index

        if ($first -eq $last -and $Line[$first] -ceq $navigation) {
            return , $Line
        }

        # Text the line gave among its links follows it, as a paragraph of its own.
        $Change.Add("line $($first + 1): its navigation line in the template's form$(if ($text) { ', the text it gave after it' })")
        return , [string[]] (@($Line | Select-Object -First $first) + @($navigation) + @(if ($text) { '', $text }) + @($Line | Select-Object -Skip ($last + 1)))
    }

    if ($block) {
        $Change.Add("line $($block.Lines[0].Index + 1): the template's navigation line, before the text there")
    }
    else {
        $Change.Add("line $($after + 1): the template's navigation line after its $(if ($Name -ceq 'README.md') { 'heading' } else { 'title' })")
    }

    # A blank line sets the navigation line apart from what follows it.
    $rest = @($Line | Select-Object -Skip ($after + 1))
    $isApart = $rest.Count -gt 0 -and $rest[0].Trim() -ceq ''
    , [string[]] (@($Line | Select-Object -First ($after + 1)) + @('', $navigation) + @(if (-not $isApart -and $rest.Count -gt 0) { '' }) + $rest)
}

# Each line of a record paired with its text outside code and comments, null for a line in either.
function Get-PairedLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $masked = Get-MaskedProseLine -Line $Line

    for ($index = 0; $index -lt $Line.Count; $index++) {
        [pscustomobject]@{ Index = $index; Text = $Line[$index]; Prose = $(if ($null -ne $masked[$index]) { [string] $masked[$index] } else { $null }) }
    }
}

# An entry's lines from its heading: the heading, the blank lines after it, its status block, the first paragraph
# after them, and its body, the lines after that block. A section without a status block, its first paragraph wholly
# emphasized, has none, and its body is every line after its heading.
function Split-EntryLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Paired)

    $at = 1
    while ($at -lt $Paired.Count -and $null -ne $Paired[$at].Prose -and -not $Paired[$at].Prose.Trim()) { $at++ }
    $end = $at
    while ($end -lt $Paired.Count -and $null -ne $Paired[$end].Prose -and $Paired[$end].Prose.Trim() -and $Paired[$end].Prose -notmatch '^#') { $end++ }

    $text = @($Paired | Select-Object -Skip $at -First ($end - $at) | ForEach-Object { $_.Prose.Trim() }) -join ' '
    $isStatus = $end -gt $at -and $text -match '^\*(?!\*)(?<inner>.*[^*\s])\*$'

    [pscustomobject]@{
        Heading = @($Paired | Select-Object -First $at)
        Status  = if ($isStatus) { $Matches['inner'] } else { $null }
        StatusAt = $at
        Body    = @($Paired | Select-Object -Skip $(if ($isStatus) { $end } else { $at }))
    }
}

# The anchors of a record's second-level headings, each with its section: the heading's own, numbered from its second
# repeat as GitHub numbers it, the ids within it, and those on the lines of ids alone just before it.
function Get-SectionAnchor {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Unit)

    $repeats = @{}
    $pending = [System.Collections.Generic.List[string]]::new()

    foreach ($section in $Unit) {
        $anchors = [System.Collections.Generic.List[string]]::new()

        if ($section.Title) {
            $slug = ConvertTo-HeadingSlug -Title $section.Title
            $count = if ($repeats.ContainsKey($slug)) { $repeats[$slug] } else { 0 }
            $repeats[$slug] = $count + 1
            $anchors.Add($(if ($count -eq 0) { $slug } else { "$slug-$count" }))
            $anchors.AddRange($pending)
            foreach ($match in [regex]::Matches($section.Lines[0], '<a\s+(?:id|name)="([^"]+)"')) { $anchors.Add($match.Groups[1].Value) }
            $section | Add-Member -NotePropertyName Anchors -NotePropertyValue @($anchors) -Force
        }

        $pending.Clear()

        for ($index = $section.Lines.Count - 1; $index -ge 1; $index--) {
            if ($section.Lines[$index] -match $script:IdsAlonePattern) {
                foreach ($match in [regex]::Matches($section.Lines[$index], '<a\s+(?:id|name)="([^"]+)"')) { $pending.Insert(0, $match.Groups[1].Value) }
            }
            elseif ($section.Lines[$index].Trim()) {
                break
            }
        }
    }
}

# The areas a decision record's index lists each entry under, by the anchor its item links.
function Get-IndexArea {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Unit)

    $areas = @{}

    foreach ($section in $Unit | Where-Object Title -CEQ 'Decisions by area') {
        $area = ''

        foreach ($text in $section.Lines) {
            if ($text -match '^###\s+(.+?)\s*#*\s*$') { $area = $Matches[1]; continue }

            foreach ($match in [regex]::Matches($text, '\]\(#(?<anchor>[^)\s]+)\)')) {
                $anchor = $match.Groups['anchor'].Value
                if (-not $areas.ContainsKey($anchor)) { $areas[$anchor] = [System.Collections.Generic.List[string]]::new() }
                $areas[$anchor].Add($area)
            }
        }
    }

    $areas
}

# A decision's Kind field read against the areas its index lists the entry under: the area it opens with, in emphasis
# or code or not, and what follows it and its separator as the entry writes it, or nothing where it opens with none of
# them.
function Read-KindArea {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Value, [AllowEmptyCollection()] [string[]] $Area = @())

    foreach ($name in $Area | Where-Object { $_ } | Sort-Object Length -Descending) {
        if ($Value -match "^\s*[*_``]*$([regex]::Escape($name))[*_``]*(?<rest>.*)$") {
            $rest = $Matches['rest']

            if ($rest -match '^\s*[.,;:]?\s*$') {
                return [pscustomobject]@{ Area = $name; Qualifier = '' }
            }

            if ($rest -match '^\s*[,;:]\s*(?<qualifier>\S.*)$') {
                return [pscustomobject]@{ Area = $name; Qualifier = $Matches['qualifier'].TrimEnd() }
            }
        }
    }
}

# A decision's status line in its template's form, where it's one the conversion reads: <date>, by <who>, with an
# approval it links, <date>, by <who> or <date> · Decided by <who>, or a line no record shows the decision-maker of,
# <date>[. Introduced in <release>]. Original decision-maker unrecorded[. Confirmed by <whom> on <date>], each before
# its force. Each date may read Recorded on <date>, the day the decision was recorded where its own is unknown, and
# keeps it. An approval accepts the proposal it links; any other line keeps the outcome it gives, or
# gives none, and its force as it is. Gives the line's inner text, the link an approval gives and what a line says of
# the release that introduced the entry and of its confirmation, for its Review, or nothing where the line stays as it
# is. A line whose decision-maker or confirmation runs past a sentence's end into another sentence, outside a link's
# text, stays as it is: a full stop, a question mark or an exclamation mark, before a space or a capital letter.
function ConvertTo-DecisionStatus {
    param([Parameter(Mandatory)] [string] $Inner)

    $datePattern = $script:RecordDatePattern
    $link = $null
    $review = $null
    $converted = $Inner
    $runsOn = { param([string] $part) [regex]::IsMatch(($part.TrimEnd('.') -replace '\[[^\]]*\]\([^)\s]*\)', ''), '[.?!](?:\s|\p{Lu})') }

    if ($Inner -cmatch "^(?<date>(?:Recorded on )?$datePattern), by (?<who>[^·;]+?), approving (?<link>\[[^\]]+\]\([^)\s]+\)) · (?<force>(?:In force|Superseded).*)$" -and -not (& $runsOn $Matches['who'])) {
        $link = $Matches['link']
        $converted = "$($Matches['date']) · Decided by $($Matches['who'].TrimEnd('.')) · Accepted · $($Matches['force'])"
    }
    elseif ($Inner -cmatch "^(?<date>(?:Recorded on )?$datePattern)(?:, by |\. Decided by | · Decided by )(?<who>[^·;]+?) · (?:(?<outcome>Accepted|Rejected) · )?(?:(?<state>(?!In force|Superseded)[^·]+?) · )?(?<force>(?:In force|Superseded).*)$" -and $Matches['who'] -cnotmatch '\sby\s' -and -not (& $runsOn $Matches['who'])) {
        $outcome = if ($Matches['outcome']) { "$($Matches['outcome']) · " } else { '' }
        $state = if ($Matches['state']) { "$($Matches['state']) · " } else { '' }
        $converted = "$($Matches['date']) · Decided by $($Matches['who'].TrimEnd('.')) · $outcome$state$($Matches['force'])"
    }
    elseif ($Inner -cmatch "^(?<date>(?:Recorded on )?$datePattern)(?:\.| ·) (?:Introduced in (?<introduced>``[^``]+``|[^.·]+?)\. )?Original decision-maker unrecorded(?:\. (?<confirmed>(?:Reasons confirmed|Confirmed) by [^·]+?))?\.?(?: · (?<outcome>Accepted|Rejected))?(?: · (?<state>(?!In force|Superseded)[^·]+?))? · (?<force>(?:In force|Superseded).*)$" -and -not ($Matches['confirmed'] -and (& $runsOn $Matches['confirmed']))) {
        $outcome = if ($Matches['outcome']) { "$($Matches['outcome']) · " } else { '' }
        $state = if ($Matches['state']) { "$($Matches['state']) · " } else { '' }
        $parts = @(if ($Matches['introduced']) { "Introduced in $($Matches['introduced'])." }) + @(if ($Matches['confirmed']) { "$($Matches['confirmed'])." })
        if ($parts.Count -gt 0) { $review = $parts -join ' ' }
        $converted = "$($Matches['date']) · $script:UnrecordedDecisionMaker · $outcome$state$($Matches['force'])"
    }

    if ($converted -cne $Inner -or $link) {
        [pscustomobject]@{ Inner = $converted; AppliesTo = $link; Review = $review }
    }
}

# A note on a line a conversion wrote, for the worklist: the note, its {line} the line's number in the converted
# record, and the line, marked so Convert-RecordForm finds where it ends up and takes the mark away.
function Add-RecordNote {
    param([Parameter(Mandatory)] [object] $Context, [Parameter(Mandatory)] [string] $Line, [Parameter(Mandatory)] [string] $Note)

    $Context.Note.Add($Note)
    "$Line$([char] 0)$($Context.Note.Count - 1)$([char] 0)"
}

# A decision record in its template's form, as far as its lines can be rewritten without a reader: each entry's status
# line, its fields' names and order, a Kind its index gives, and the record's navigation line.
function ConvertTo-DecisionForm {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line, [Parameter(Mandatory)] [object] $Context)

    $units = @(Split-RecordLine -Line $Line)
    Get-SectionAnchor -Unit $units
    $areas = Get-IndexArea -Unit $units
    $paired = @(Get-PairedLine -Line $Line)

    $output = [System.Collections.Generic.List[string]]::new()

    foreach ($unit in $units) {
        $lines = @($paired | Select-Object -Skip $unit.Index -First $unit.Lines.Count)

        if (-not $unit.Title -or $unit.Title -cin 'Index', 'Decisions by area') {
            $output.AddRange([string[]] @($lines | ForEach-Object { $_.Text }))
            continue
        }

        $entry = Split-EntryLine -Paired $lines
        $output.AddRange([string[]] @($entry.Heading | ForEach-Object { $_.Text }))
        $appliesTo = $null
        $review = $null

        if ($entry.Status) {
            $status = ConvertTo-DecisionStatus -Inner $entry.Status

            if ($status) {
                $Context.Change.Add("line $($unit.Index + $entry.StatusAt + 1): the status line of '$($unit.Title)'")
                $output.Add("*$($status.Inner)*")
                $appliesTo = $status.AppliesTo
                $review = $status.Review
            }
            else {
                $output.AddRange([string[]] @($lines | Select-Object -Skip $entry.StatusAt -First ($lines.Count - $entry.Body.Count - $entry.StatusAt) | ForEach-Object { $_.Text }))
            }
        }

        # Each field renamed, and a Kind the index gives removed where it's its line alone, its qualifier kept. A Kind
        # that opens the body or follows a blank line takes the blank lines after it too, so the fields around it stay
        # as far apart as they were.
        $body = [System.Collections.Generic.List[object]]::new()
        $isTakingBlanks = $false
        $position = -1

        # Whether the item at a position of the body holds more than its line: a line right after it that no item
        # opens, or an indented line after the blank lines that follow it.
        $holdsMore = {
            param([int] $At)
            $after = @($entry.Body | Select-Object -Skip ($At + 1))
            if ($after.Count -eq 0) { return $false }
            $next = $after[0]
            if ($null -eq $next.Prose -or ($next.Prose.Trim() -and ($next.Prose -match '^\s' -or $next.Prose -notmatch $script:ListItemPattern))) { return $true }
            $index = 0
            while ($index -lt $after.Count -and $null -ne $after[$index].Prose -and -not $after[$index].Prose.Trim()) { $index++ }
            $index -lt $after.Count -and $after[$index].Text -match '^\s+\S'
        }

        foreach ($current in $entry.Body) {
            $position++

            if ($isTakingBlanks) {
                if ($null -ne $current.Prose -and -not $current.Prose.Trim()) { continue }
                $isTakingBlanks = $false
            }

            $text = $current.Text

            if ($null -ne $current.Prose -and $current.Prose -notmatch '^\s' -and $text -cmatch $script:FieldItemPattern) {
                $label = $Matches['label'].Trim()

                if ($label -ceq 'Kind:') {
                    $marker = $Matches['marker']
                    $kind = Read-KindArea -Value $Matches['after'] -Area @(foreach ($anchor in $unit.Anchors) { if ($areas.ContainsKey($anchor)) { $areas[$anchor] } })

                    if ($kind -and -not $kind.Qualifier -and -not (& $holdsMore $position)) {
                        $Context.Change.Add("line $($current.Index + 1): the Kind of '$($unit.Title)' removed, since the index lists it under $($kind.Area)")
                        $isTakingBlanks = $body.Count -eq 0 -or ($null -ne $body[-1].Prose -and -not $body[-1].Prose.Trim())
                        continue
                    }

                    # A Kind that holds more than its line stays, since what it holds would join the field before it.
                    if ($kind -and -not $kind.Qualifier) {
                        $kept = Add-RecordNote -Context $Context -Line $text -Note "docs/decisions.md:{line}'s entry '$($unit.Title)' keeps its Kind, which holds more than its line, for its session to place, since the index lists it under $($kind.Area)"
                        $current = [pscustomobject]@{ Index = $current.Index; Text = $kept; Prose = $kept }
                    }
                    elseif ($kind) {
                        $Context.Change.Add("line $($current.Index + 1): the Kind of '$($unit.Title)' reduced to its qualifier, since the index lists it under $($kind.Area)")
                        $kept = Add-RecordNote -Context $Context -Line "$marker **Kind:** $($kind.Qualifier)" -Note "docs/decisions.md:{line}'s entry '$($unit.Title)' keeps the qualifier of its Kind, $($kind.Qualifier), for its session to place, since the index gives its area"
                        $current = [pscustomobject]@{ Index = $current.Index; Text = $kept; Prose = $kept }
                    }
                }
                else {
                    $renamed = ConvertTo-FieldLine -Line $text -Rename $script:DecisionFieldRename -Form colon

                    if ($renamed -cne $text) {
                        $Context.Change.Add("line $($current.Index + 1): the field $($label -replace '[:,].*$', '') of '$($unit.Title)' in the template's form")
                        $current = [pscustomobject]@{ Index = $current.Index; Text = $renamed; Prose = $renamed }
                    }
                }
            }

            $body.Add($current)
        }

        $items = Read-EntryItem -Line @($body)

        # A field the status line gives ends the list, after a blank line where the list is loose.
        $addField = {
            param([string] $Field)
            $item = [pscustomobject]@{ Lines = [System.Collections.Generic.List[object]]::new(); After = @() }
            $item.Lines.Add([pscustomobject]@{ Index = -1; Text = $Field; Prose = $Field })
            if ($items.IsLoose -and @($items.Items).Count -gt 0) { $items.Items[-1].After = @([pscustomobject]@{ Index = -1; Text = ''; Prose = '' }) }
            $items.Items = @($items.Items) + @($item)
        }

        if ($appliesTo) { & $addField "- **Applies to:** $appliesTo" }

        # What the status line said of the release that introduced the entry and of its confirmation opens its Review.
        if ($review) {
            $given = @($items.Items | Where-Object { $_.Lines[0].Text -cmatch '^[-*+]\s+\*\*Review:\*\*' } | Select-Object -First 1)

            if ($given.Count -gt 0) {
                $first = $given[0].Lines[0]
                # The text the Review gave follows a full stop now, so it opens with a capital where its first word is
                # an ordinary one, ASCII letters alone before a space, a comma, a semicolon, a colon or its end, and
                # never code, a version or a name such as rc.3 or dev/next. The word compare takes that word back.
                $match = [regex]::Match($first.Text, '^(?<head>[-*+]\s+\*\*Review:\*\*)\s*(?<rest>.*)$')
                $rest = $match.Groups['rest'].Value
                $word = [regex]::Match($rest, '^(?<word>[a-z][a-z]*)(?=[,;:]?(?:\s|$))')

                if ($word.Success) {
                    $capital = $word.Value.Substring(0, 1).ToUpperInvariant() + $word.Value.Substring(1)
                    $rest = $capital + $rest.Substring($word.Length)
                    $Context.Capitalized.Add([pscustomobject]@{ Title = $unit.Title; From = $word.Value; To = $capital })
                }

                $text = "$($match.Groups['head'].Value) $review $rest"
                $given[0].Lines[0] = [pscustomobject]@{ Index = $first.Index; Text = $text.TrimEnd(); Prose = $text.TrimEnd() }
            }
            else { & $addField "- **Review:** $review" }
        }

        $written = @(Write-EntryItem -Body $items -Order $script:DecisionField -Declared $Context.DecisionField)

        if (($written -join "`n") -cne (@($body | ForEach-Object { $_.Text }) -join "`n") -and -not $appliesTo -and -not $review) {
            $Context.Change.Add("line $($unit.Index + 1): the fields of '$($unit.Title)' in the template's order")
        }

        $output.AddRange([string[]] $written)
    }

    Update-NavigationLine -Name 'docs/decisions.md' -Line @($output) -Default $script:NavigationDefault['docs/decisions.md'] -Change $Context.Change
}

# A record of requests in its template's form, as far as its lines can be rewritten without a reader: each heading's
# number, its old anchor kept as an explicit id, each field's name and order, and the record's navigation line. A
# number two headings would share stays for the session.
function ConvertTo-RequestForm {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line, [Parameter(Mandatory)] [object] $Context)

    $units = @(Split-RecordLine -Line $Line)
    $paired = @(Get-PairedLine -Line $Line)
    $headingPattern = '^(?:R0*|0+)(?<number>\d+)\s*(?:\.|·)\s+(?<outcome>\S.*)$|^(?<number>\d+)\s*·\s+(?<outcome>\S.*)$'
    $numberOf = { param($title) if ($title -cmatch $headingPattern -or $title -cmatch '^(?<number>\d+)\. ') { [int] $Matches['number'] } }
    $counts = @{}

    foreach ($unit in $units | Where-Object Title) {
        $number = & $numberOf $unit.Title
        if ($null -ne $number) { $counts[$number] = 1 + $(if ($counts.ContainsKey($number)) { $counts[$number] } else { 0 }) }
    }

    $output = [System.Collections.Generic.List[string]]::new()

    foreach ($unit in $units) {
        $lines = @($paired | Select-Object -Skip $unit.Index -First $unit.Lines.Count)

        if (-not $unit.Title) {
            $output.AddRange([string[]] @($lines | ForEach-Object { $_.Text }))
            continue
        }

        $heading = $lines[0].Text

        if ($unit.Title -cmatch $headingPattern) {
            $number = [int] $Matches['number']
            $outcome = $Matches['outcome']

            if ($counts[$number] -eq 1) {
                $old = ConvertTo-HeadingSlug -Title $unit.Title
                $Context.Change.Add("line $($unit.Index + 1): the heading of request $number, its old anchor #$old kept as an explicit id")
                $output.AddRange([string[]] @("<a id=`"$old`"></a>", ''))
                $heading = "## $number. $outcome"
            }
        }

        $output.Add($heading)
        $body = [System.Collections.Generic.List[object]]::new()

        foreach ($current in $lines | Select-Object -Skip 1) {
            if ($null -ne $current.Prose -and $current.Prose -notmatch '^\s' -and $current.Text -cmatch $script:FieldItemPattern) {
                $label = $Matches['label'].Trim()
                $renamed = ConvertTo-FieldLine -Line $current.Text -Rename $script:RequestFieldRename -Form dash -Unknown

                if ($renamed -cne $current.Text) {
                    $Context.Change.Add("line $($current.Index + 1): the field $($label -replace '[:,].*$', '') of '$($unit.Title)' in the template's form")
                    $current = [pscustomobject]@{ Index = $current.Index; Text = $renamed; Prose = $renamed }
                }
            }

            $body.Add($current)
        }

        # The status line stays first, and the fields after it take the template's order.
        $entry = Split-EntryLine -Paired (@($lines[0]) + @($body))
        $output.AddRange([string[]] @($entry.Heading | Select-Object -Skip 1 | ForEach-Object { $_.Text }))
        $output.AddRange([string[]] @(@($lines[0]) + @($body) | Select-Object -Skip $entry.StatusAt -First ($body.Count + 1 - $entry.Body.Count - $entry.StatusAt) | ForEach-Object { $_.Text }))
        $written = @(Write-EntryItem -Body (Read-EntryItem -Line $entry.Body) -Order $script:RequestField)

        if (($written -join "`n") -cne (@($entry.Body | ForEach-Object { $_.Text }) -join "`n")) {
            $Context.Change.Add("line $($unit.Index + 1): the fields of '$($unit.Title)' in the template's order")
        }

        $output.AddRange([string[]] $written)
    }

    Update-NavigationLine -Name 'docs/requests.md' -Line @($output) -Default $script:NavigationDefault['docs/requests.md'] -Change $Context.Change
}

# The opening clause of a change's text, in bold: up to the first colon or full stop before a space or the line's end,
# within its first twelve words, outside inline code and links, or nothing where it has none there or holds emphasis
# already. A comma can part a list's items as well as end a clause, so it ends none, and nor does an abbreviation's
# full stop.
function Add-BoldLead {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    if ($Text.StartsWith('*') -or $Text.StartsWith('_')) { return }

    $protected = [System.Collections.Generic.List[object]]::new()
    foreach ($match in [regex]::Matches($Text, "$script:CodeSpanPattern|!?\[[^\]]*\]\([^)]*\)|<[^>]+>")) { $protected.Add($match) }
    $isProtected = { param($at) @($protected | Where-Object { $at -ge $_.Index -and $at -lt $_.Index + $_.Length }).Count -gt 0 }
    $words = 0
    $inWord = $false

    for ($at = 0; $at -lt $Text.Length; $at++) {
        $character = $Text[$at]

        if ([char]::IsWhiteSpace($character)) { $inWord = $false; continue }
        if (-not $inWord) { $inWord = $true; $words++ }
        if ($words -gt 12) { return }
        if ($character -notin ':', '.' -or (& $isProtected $at)) { continue }
        # A separator ends the clause only before a space or the line's end, so 1.5, https: and 10:30 stay whole.
        if ($at + 1 -lt $Text.Length -and -not [char]::IsWhiteSpace($Text[$at + 1])) { continue }

        $clause = $Text.Substring(0, $at + 1)
        # An abbreviation's full stop, as in e.g. or etc., ends no sentence.
        if ($clause -match '(?i)(?:^|[\s(])(?:e\.g|i\.e|etc|vs|cf)\.$') { continue }
        if ($clause -match '[*_]' -and ($clause -replace "$script:CodeSpanPattern|!?\[[^\]]*\]\([^)]*\)", '') -match '[*_]') { return }

        return "**$clause**$($Text.Substring($at + 1))"
    }
}

# A changelog in its template's form, as far as its lines can be rewritten without a reader: each entry's date line,
# what a date line carries after its date moved to a paragraph of its own, each change's bold lead, each inline
# migration made its change's sub-item, each release's Work table from the roadmap's progress table before
# 1.0.0-rc.7, as Get-ReleasedWork gives it, after the entry's categories, and the record's navigation line.
function ConvertTo-ChangelogForm {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line, [Parameter(Mandatory)] [object] $Context)

    $units = @(Split-RecordLine -Line $Line)
    $paired = @(Get-PairedLine -Line $Line)
    $output = [System.Collections.Generic.List[string]]::new()
    $months = [cultureinfo]::InvariantCulture.DateTimeFormat
    $released = @{}
    if ($Context.Record.Contains('docs/roadmap.md')) {
        foreach ($release in Get-ReleasedWork -Roadmap ([string[]] $Context.Record['docs/roadmap.md']) -Changelog $Line | Where-Object { -not $_.Reason }) { $released[$release.Version] = $release }
    }

    foreach ($unit in $units) {
        $lines = @($paired | Select-Object -Skip $unit.Index -First $unit.Lines.Count)

        if (-not $unit.Title -or $unit.Title -cnotmatch '^`(?<version>[^`]+)`$') {
            $output.AddRange([string[]] @($lines | ForEach-Object { $_.Text }))
            continue
        }

        $version = $Matches['version']
        $unitStart = $output.Count
        $dateAt = 1
        while ($dateAt -lt $lines.Count -and $null -ne $lines[$dateAt].Prose -and -not $lines[$dateAt].Prose.Trim()) { $dateAt++ }

        for ($index = 0; $index -lt $lines.Count; $index++) {
            $current = $lines[$index]
            $text = $current.Text

            if ($index -eq $dateAt -and $null -ne $current.Prose) {
                if ($text.Trim() -cmatch "^\*(?<date>Unreleased|$script:RecordDatePattern) · (?<rest>[^*]*[^*\s])\*$") {
                    $Context.Change.Add("line $($current.Index + 1): the date line of $version, what it carried after its date in a paragraph after it")
                    $rest = $Matches['rest']
                    $dateLine = Add-RecordNote -Context $Context -Line "*$($Matches['date'])*" -Note "CHANGELOG.md:{line}'s entry for $version gives what its date line carried, $rest, in the paragraph after it, where a test that parses the old line reads it now"
                    $output.AddRange([string[]] @($dateLine, '', $rest))
                    continue
                }

                if ($text.Trim() -cmatch '^\*(?<year>\d{4})-(?<month>\d{2})-(?<day>\d{2})\*$') {
                    $Context.Change.Add("line $($current.Index + 1): the date line of $version as *Month D, YYYY*")
                    $output.Add("*$($months.GetMonthName([int] $Matches['month'])) $([int] $Matches['day']), $($Matches['year'])*")
                    continue
                }
            }

            if ($null -eq $current.Prose -or $current.Prose -cnotmatch '^(?<indent>\s*)(?<marker>[-*+]|\d+[.)])(?<space>\s+)(?<rest>.*)$') {
                $output.Add($text)
                continue
            }

            $indent = $Matches['indent']
            $marker = $Matches['marker']
            $space = $Matches['space']
            $rest = $Matches['rest']

            # A migration given as a sub-item takes the template's dash.
            if ($indent -and $rest -cmatch '^\*\*Migration(?::\*\*|\*\*:)\s*(?<steps>.*)$') {
                $Context.Change.Add("line $($current.Index + 1): a migration of $version written - **Migration** — the steps")
                $output.Add("$indent$marker$space**Migration** — $($Matches['steps'])")
                continue
            }

            if ($indent) {
                $output.Add($text)
                continue
            }

            $bold = Add-BoldLead -Text $rest

            if ($bold) {
                $Context.Change.Add("line $($current.Index + 1): the bold lead of a change of $version")
                $rest = $bold
            }

            # The change's own lines, up to its first nested item, and an inline migration among them made its sub-item.
            $own = [System.Collections.Generic.List[string]]::new()
            $own.Add("$marker$space$rest")
            $next = $index + 1

            while ($next -lt $lines.Count -and $null -ne $lines[$next].Prose -and $lines[$next].Prose -match '^\s+\S' -and $lines[$next].Prose -notmatch '^\s+(?:[-*+]|\d+[.)])\s') {
                $own.Add($lines[$next].Text)
                $next++
            }

            $joined = $own -join "`n"
            $migration = [regex]::Match($joined, '\s*\*\*Migration(?::\*\*|\*\*:)\s*')

            # A change that is its migration alone stays as it is, since it has no change to be the sub-item of.
            if ($migration.Success -and ($joined.Substring(0, $migration.Index) -replace '^\s*(?:[-*+]|\d+[.)])', '').Trim()) {
                $pad = ' ' * ($marker.Length + $space.Length)
                $before = $joined.Substring(0, $migration.Index).TrimEnd()
                $steps = @($joined.Substring($migration.Index + $migration.Length) -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                $Context.Change.Add("line $($current.Index + 1): the inline migration of a change of $version made its sub-item")
                $output.AddRange([string[]] @($before -split "`n"))
                $output.Add("$pad- **Migration** — $($steps[0])")
                foreach ($step in $steps | Select-Object -Skip 1) { $output.Add("$pad  $step") }
                $index = $next - 1
                continue
            }

            $output.Add($own[0])
        }

        # The release's Work table closes its entry, before the blank lines after it.
        if ($released.ContainsKey($version)) {
            $release = $released[$version]
            $end = $output.Count
            while ($end -gt $unitStart + 1 -and -not $output[$end - 1].Trim()) { $end-- }
            $table = [System.Collections.Generic.List[string]]::new([string[]] @(@('') + @($release.Lines)))
            if (-not $release.HasTotal) {
                $table[1] = Add-RecordNote -Context $Context -Line $table[1] -Note "CHANGELOG.md:{line}'s Work table of $version gives no total row, $($release.NoTotal): the session gives the release's total"
            }
            if ($end -eq $output.Count -and $unit -ne $units[-1]) { $table.Add('') }
            $output.InsertRange($end, $table)
            $Context.WorkTables++
            $Context.Change.Add("line $($unit.Index + 1): the Work table of $version, its $($release.Rows.Count) rows from the roadmap")
        }
    }

    Update-NavigationLine -Name 'CHANGELOG.md' -Line @($output) -Default $script:NavigationDefault['CHANGELOG.md'] -Change $Context.Change
}

# The roadmap's headings before 1.0.0-rc.7 and from it, its section titles and Progress's subsections, which are labels.
$script:RoadmapHeading = @('Progress', 'Needs a decision', 'The work', 'Work details', 'On dev', 'Outstanding work', 'Proposed', 'Deferred', 'Rejected proposals')
# The navigation links of the roadmap before 1.0.0-rc.7 that lead to the records Progress's first line leaves out.
$script:RoadmapRetiredLink = @('Changelog', 'Decisions', 'Requests')
# A block that says a section holds nothing.
$script:NonePattern = '^\s*\*?None\.?\*?\s*$'
# A model time measured, as 4.2 h.
$script:MeasuredTimePattern = '^(?<hours>\d+(?:\.(?<fraction>\d+))?) h$'
# A model time On dev keeps: one measured, or a dash where none is.
$script:KeptTimePattern = '^(?:\d+(?:\.\d+)? h|—|-)$'

# A table's header and delimiter rows, from its columns, a number's and a model time's aligned right.
function Get-TableHeader {
    param([Parameter(Mandatory)] [string[]] $Column)

    $delimiter = @($Column | ForEach-Object { if ($_ -cin '#', 'Model time') { '---:' } else { '---' } })
    Join-TableRow -Cell $Column
    Join-TableRow -Cell $delimiter
}

# A table row from its cells, each padded by a space, an empty cell a single space.
function Join-TableRow {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Cell)

    '|' + (@($Cell | ForEach-Object { if ($_) { " $_ " } else { ' ' } }) -join '|') + '|'
}

# The sum of model times, each measured, as 4.2 h, in the precision of the most precise: its hours and its text, or
# nothing where one isn't measured or none is given.
function Get-ModelTimeSum {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Time)

    if ($Time.Count -eq 0) { return }
    $sum = [decimal] 0
    $places = 0

    foreach ($each in $Time) {
        if ((ConvertTo-PlainText -Text $each) -cnotmatch $script:MeasuredTimePattern) { return }
        $sum += [decimal]::Parse($Matches['hours'], [cultureinfo]::InvariantCulture)
        if ($Matches['fraction']) { $places = [Math]::Max($places, $Matches['fraction'].Length) }
    }

    [pscustomobject]@{ Hours = $sum; Text = "$($sum.ToString("F$places", [cultureinfo]::InvariantCulture)) h" }
}

# Whether a total's measured time equals the sum of the times given, so it says nothing they don't.
function Test-ModelTimeSum {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Total, [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Time)

    $sum = Get-ModelTimeSum -Time $Time
    $sum -and (ConvertTo-PlainText -Text $Total) -cmatch $script:MeasuredTimePattern -and [decimal]::Parse($Matches['hours'], [cultureinfo]::InvariantCulture) -eq $sum.Hours
}

# The state a progress table's status gave before 1.0.0-rc.7, as the roadmap's sections give it from then: Released,
# On dev, a stage, Next or Later, each with whether it's blocked, or Unknown, or nothing for a status of no such form.
function Read-ProgressStatus {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Status)

    $text = $Status.Trim()
    if ($text -cmatch '^\*?Unknown\.?\*?$') { return [pscustomobject]@{ State = 'Unknown'; IsBlocked = $false } }
    if ($text -cnotmatch '^(?<mark>[☑◐☐])\s+(?<state>Released|On dev|Designing|Awaiting approval|Implementing|Verifying|Next|Later)(?<blocked>\s+·\s+Blocked)?$') { return }

    $state = $Matches['state']
    $isBlocked = [bool] $Matches['blocked']
    $mark = if ($state -cin 'Released', 'On dev') { '☑' } elseif ($state -cin $script:WorkStage) { '◐' } else { '☐' }
    if ($Matches['mark'] -cne $mark -or ($isBlocked -and $mark -ceq '☑')) { return }

    [pscustomobject]@{ State = $state; IsBlocked = $isBlocked }
}

# The progress tables of a roadmap before 1.0.0-rc.7, from its Progress section's lines, each table whose header opens
# with # and gives a Status, in their order: the index of its header and the index after its last row, its header's
# cells, and each row: its index, text and cells, and its kind, an item, which opens with its number, a total, which
# opens in bold, or another. Each item gives its number, work, proposal, release, model time and status, read by the
# header's columns, and its state. A row's comments within its line stay with it: those in its Work and its Proposal
# where they are, and each other one at its Work's end.
function Read-ProgressTable {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $masked = Get-MaskedProseLine -Line $Line

    for ($at = 0; $at + 1 -lt $Line.Count; $at++) {
        if ($null -eq $masked[$at] -or -not $masked[$at].Trim().StartsWith('|') -or $null -eq $masked[$at + 1] -or $masked[$at + 1] -notmatch $script:TableSeparatorPattern) { continue }

        $header = Split-TableRow -Row $masked[$at]
        if ($header[0] -cne '#' -or $header -cnotcontains 'Status') { continue }

        $column = @{}
        for ($index = 0; $index -lt $header.Count; $index++) { $column[$header[$index]] = $index }
        $rows = [System.Collections.Generic.List[object]]::new()
        $end = $at + 2

        for (; $end -lt $Line.Count -and $null -ne $masked[$end] -and $masked[$end].Trim().StartsWith('|'); $end++) {
            $cells = Split-TableRow -Row $masked[$end]
            $cellOf = { param($name) if ($column.ContainsKey($name) -and $column[$name] -lt $cells.Count) { $cells[$column[$name]] } else { '' } }
            $kind = if ($cells[0] -cmatch '^\d+$') { 'item' } elseif ($cells[0] -cmatch '^\*\*.+\*\*$') { 'total' } else { 'other' }
            $status = & $cellOf 'Status'
            $work = & $cellOf 'Work'
            $proposal = & $cellOf 'Proposal'

            # The cells of a row whose line holds a comment, read from the line itself, a bar in a comment aside.
            if ($Line[$end] -match '<!--.*?-->') {
                $protected = [regex]::Replace($Line[$end], '<!--.*?-->', { param($comment) $comment.Value.Replace('|', [string] [char] 0) })
                $given = @(Split-TableRow -Row $protected | ForEach-Object { $_.Replace([string] [char] 0, '|') })
                $givenOf = { param($name) if ($column.ContainsKey($name) -and $column[$name] -lt $given.Count) { $given[$column[$name]] } else { '' } }
                $work = & $givenOf 'Work'
                $proposal = & $givenOf 'Proposal'
                $carried = @('Work', 'Proposal' | Where-Object { $column.ContainsKey($_) } | ForEach-Object { $column[$_] })
                $others = @(for ($index = 0; $index -lt $given.Count; $index++) {
                        if ($index -notin $carried) { [regex]::Matches($given[$index], '<!--.*?-->') | ForEach-Object { $_.Value } }
                    })
                if ($others.Count -gt 0) { $work = (@($work) + $others | Where-Object { $_ }) -join ' ' }
            }

            $rows.Add([pscustomobject]@{
                    At = $end; Text = $Line[$end]; Cells = $cells; Kind = $kind; Number = $cells[0]; Work = $work; Proposal = $proposal
                    Release = & $cellOf 'Release'; ModelTime = & $cellOf 'Model time'; Status = $status
                    State = $(if ($kind -ceq 'item') { Read-ProgressStatus -Status $status } else { $null })
                })
        }

        [pscustomobject]@{ Start = $at; End = $end; Header = $header; Column = $column; Rows = @($rows) }
        $at = $end - 1
    }
}

# A link's target in docs/roadmap.md as the repository's root reads it: a relative path resolved from docs, an anchor
# of the roadmap's own given its path, and any other target, an address or a path from the root, as it is.
function Resolve-RoadmapTarget {
    param([Parameter(Mandatory)] [string] $Target)

    if ($Target -match '^(?:[a-zA-Z][a-zA-Z0-9+.-]*:|/)') { return $Target }
    $hash = $Target.IndexOf('#')
    $path = if ($hash -ge 0) { $Target.Substring(0, $hash) } else { $Target }
    $fragment = if ($hash -ge 0) { $Target.Substring($hash) } else { '' }
    if (-not $path) { return "docs/roadmap.md$fragment" }
    $resolved = Resolve-RepositoryPath -Folder 'docs' -Path $path
    if ($resolved) { "$resolved$fragment" } else { $Target }
}

# The pattern of a link or an image outside a code span, as the link check reads each form, and of a code span: an
# inline link, its target in angle brackets or bare and an optional title, and a full, a collapsed or a shortcut
# reference link, which a definition of its label makes a link. A label may hold code spans and brackets nested once,
# but a nested bracket a link's target or label follows, which is a link of its own. A bracket a backslash escapes
# opens no link.
$script:UnescapedPattern = '(?<!(?<!\\)\\(?:\\\\)*)'
$script:LinkLabelPattern = '(?:`[^`\n]*`|\[(?:`[^`\n]*`|[^\[\]])*\](?![(\[])|[^\[\]])*'
$script:RoadmapLinkPattern = "(?<code>$script:CodeSpanPattern)|" + "(?<image>!?)$script:UnescapedPattern\[(?<label>$script:LinkLabelPattern)\]" +
    '(?:\((?:<(?<angle>[^<>\n]*)>|' +
    '(?<target>[^)\s<][^)\s]*))(?:\s+(?<title>"[^"]*"|''[^'']*''|\([^)]*\)))?\s*\)|\[(?<reference>[^\[\]]*)\]|(?<shortcut>(?![(\[:])))'

# The reference definitions of a document's lines outside code and comments, by label as CommonMark matches it, its
# case and its runs of white space aside: each one's target and title, the first of a label winning.
function Read-LinkDefinition {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $definitions = @{}
    $pattern = '^ {0,3}\[(?<label>[^\]\^\n][^\]\n]*)\]:[ \t]*(?:<(?<target>[^<>\n]+)>|(?<target>[^\s<>]+))' +
    '(?:[ \t]+(?<title>"[^"]*"|''[^'']*''|\([^)]*\)))?[ \t]*$'

    $masked = Get-MaskedProseLine -Line $Line

    foreach ($text in $masked) {
        if ($null -eq $text -or $text -notmatch $pattern) { continue }
        $key = ($Matches['label'] -replace '\s+', ' ').Trim().ToUpperInvariant()
        if (-not $definitions.ContainsKey($key)) {
            $definitions[$key] = [pscustomobject]@{ Target = $Matches['target']; Title = "$($Matches['title'])" }
        }
    }

    $definitions
}

# The link a match of the roadmap's link pattern gives: whether it's an image, its label, its target, its title and
# whether its target was in angle brackets, a reference link's from its definition. Nothing for a code span, or for a
# reference no definition given names, which is text.
function Resolve-LinkMatch {
    param([Parameter(Mandatory)] [System.Text.RegularExpressions.Match] $Match, [hashtable] $Definition = @{})

    if ($Match.Groups['code'].Success) { return }
    $label = $Match.Groups['label'].Value
    $isAngle = $Match.Groups['angle'].Success

    if ($isAngle -or $Match.Groups['target'].Success) {
        $target = if ($isAngle) { $Match.Groups['angle'].Value } else { $Match.Groups['target'].Value }
        return [pscustomobject]@{
            Image = $Match.Groups['image'].Value; Label = $label; Target = $target; Title = $Match.Groups['title'].Value; IsAngle = $isAngle
        }
    }

    $given = $Match.Groups['reference']
    $reference = if ($given.Success -and $given.Value.Trim()) { $given.Value } else { $label }
    $key = ($reference -replace '\s+', ' ').Trim().ToUpperInvariant()
    if (-not $key -or -not $Definition.ContainsKey($key)) { return }

    $found = $Definition[$key]
    [pscustomobject]@{
        Image = $Match.Groups['image'].Value; Label = $label; Target = $found.Target
        Title = $found.Title; IsAngle = $false
    }
}

# A link written inline, its target in angle brackets where it was or where it holds a space, and its title kept.
function Format-InlineLink {
    param([Parameter(Mandatory)] [object] $Link, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Target)

    $written = if ($Link.IsAngle -or $Target -match '\s') { "<$Target>" } else { $Target }
    "$($Link.Image)[$($Link.Label)]($written$(if ($Link.Title) { " $($Link.Title)" }))"
}

# A roadmap cell's text as the changelog at the root gives it, and the links it can't point from there: each link,
# a reference link's from the roadmap's definitions, written inline and pointed from the root, and each link to the
# changelog alone or to one of the anchors given, its entry's, its text alone. A relative link whose path leaves the
# repository can't be pointed, and stays as it is, and so does the cell where a link's "](" is one the pattern can't
# read, as a label nested deeper gives. A link inside a comment renders nothing, and stays as it is.
function ConvertTo-RootLink {
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [AllowEmptyCollection()] [string[]] $EntryAnchor = @(),
        [hashtable] $Definition = @{}
    )

    $unpointed = [System.Collections.Generic.List[string]]::new()
    $read = [System.Collections.Generic.List[object]]::new()
    $comments = @([regex]::Matches($Text, '<!--.*?-->'))
    $converted = $Text -replace $script:RoadmapLinkPattern, {
        $read.Add($_)
        $at = $_.Index
        if (@($comments | Where-Object { $at -ge $_.Index -and $at -lt $_.Index + $_.Length }).Count -gt 0) { return $_.Value }
        $link = Resolve-LinkMatch -Match $_ -Definition $Definition
        if (-not $link -or -not $link.Target) { return $_.Value }

        $path = Resolve-RoadmapTarget -Target $link.Target
        if ($path -ceq $link.Target -and $link.Target -notmatch '^(?:[a-zA-Z][a-zA-Z0-9+.-]*:|/|#)') {
            $unpointed.Add($_.Value)
            return $_.Value
        }

        $file, $fragment = $path -split '#', 2
        if (-not $link.Image -and $file -ieq 'CHANGELOG.md' -and (-not $fragment -or $fragment -cin $EntryAnchor)) { return $link.Label }
        Format-InlineLink -Link $link -Target $path
    }

    foreach ($opening in [regex]::Matches($Text, "$script:UnescapedPattern\]\(")) {
        if (@($read | Where-Object { $opening.Index -ge $_.Index -and $opening.Index -lt $_.Index + $_.Length }).Count -eq 0) {
            $unpointed.Add($Text)
            break
        }
    }

    [pscustomobject]@{ Text = $converted; Unpointed = @($unpointed) }
}

# The words of the comments a table row's line holds within it, which a row read from its masked line leaves out.
function Get-RowCommentWord {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    foreach ($comment in [regex]::Matches($Text, '<!--.*?-->')) { Get-RecordWord -Text $comment.Value }
}

# The entries of a changelog by version, each with its anchors, its line's index, the indexes of its Work section's
# heading and of the line after the section, where it has one, and the numbers its Work table gives and the words of
# its whole Work section, labels aside: its table's header, its total row's label, and the total where it's the sum of
# the rows' model times. A row's comments within its line count among its words.
function Read-ChangelogWorkSection {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $masked = Get-MaskedProseLine -Line $Line
    $definitions = Read-LinkDefinition -Line $Line
    $units = @(Split-RecordLine -Line $Line)
    Get-SectionAnchor -Unit $units
    $entries = [ordered]@{}

    foreach ($unit in $units) {
        if (-not $unit.Title -or $unit.Title -cnotmatch '^`(?<version>[^`]+)`$' -or $entries.Contains($Matches['version'])) { continue }

        $entry = [pscustomobject]@{ Version = $Matches['version']; Anchors = @($unit.Anchors); Index = $unit.Index; WorkAt = -1; WorkEnd = -1; Numbers = @(); Words = @() }
        $entries[$entry.Version] = $entry
        $last = $unit.Index + $unit.Lines.Count

        for ($at = $unit.Index + 1; $at -lt $last; $at++) {
            if ($null -ne $masked[$at] -and $masked[$at] -match '^###\s+Work\s*$') { $entry.WorkAt = $at; break }
        }

        if ($entry.WorkAt -lt 0) { continue }

        $end = $entry.WorkAt + 1
        while ($end -lt $last -and -not ($null -ne $masked[$end] -and $masked[$end] -match '^#{1,3}\s')) { $end++ }
        $entry.WorkEnd = $end

        $words = [System.Collections.Generic.List[string]]::new()
        $rowAt = [System.Collections.Generic.List[int]]::new()

        # The section's text outside its table counts whole, and its table's header and delimiter row as labels.
        for ($at = $entry.WorkAt + 1; $at -lt $end; $at++) {
            $isRow = $null -ne $masked[$at] -and $masked[$at].Trim().StartsWith('|')
            if ($isRow -and $masked[$at] -match $script:TableSeparatorPattern) { continue }
            $isHeader = $isRow -and $at + 1 -lt $end -and $null -ne $masked[$at + 1] -and
            $masked[$at + 1] -match $script:TableSeparatorPattern
            if ($isHeader) { continue }
            if ($isRow) { $rowAt.Add($at); continue }
            $words.AddRange([string[]] @(Get-RoadmapTextWord -Text $Line[$at] -FromRoot -Definition $definitions))
        }

        $rows = @(foreach ($at in $rowAt) { , (Split-TableRow -Row $masked[$at]) })
        $items = @($rows | Where-Object { $_[0] -cmatch '^\d+$' })
        $times = [string[]] @($items | ForEach-Object { if ($_.Count -gt 3) { $_[3] } else { '' } })

        for ($index = 0; $index -lt $rows.Count; $index++) {
            $row = $rows[$index]
            $isTotal = -not $row[0] -and $row.Count -gt 1 -and (ConvertTo-PlainText -Text $row[1]) -ceq 'Total'

            if ($isTotal) {
                $total = if ($row.Count -gt 3) { $row[3] } else { '' }
                if (-not (Test-ModelTimeSum -Total $total -Time $times)) { $words.AddRange([string[]] @(Get-RoadmapTextWord -Text $total -FromRoot)) }
            }
            else {
                $words.AddRange([string[]] @(Get-RoadmapTextWord -Text ($row -join ' | ') -FromRoot -Definition $definitions))
            }

            $words.AddRange([string[]] @(Get-RowCommentWord -Text $Line[$rowAt[$index]]))
        }

        $entry.Numbers = @($items | ForEach-Object { $_[0] })
        $entry.Words = @($words)
    }

    $entries
}

# The released items of a roadmap's progress tables before 1.0.0-rc.7, by release, in the order the tables first give
# each: its rows and its total row, and the lines of its changelog entry's Work table where its rows move there, or why
# they stay in the roadmap for the session. A release's rows move together, so its total stays whole: they stay where
# the changelog has no entry for the release, where its entry has a Work table already, where it has two total rows,
# where a row's number is in a Work table already, or where a row's link can't be pointed from the root. A row that
# stands for the whole release moves as one row, its link to the entry its text alone, and where it sits beside other
# rows of its release, whose time it may count, the table takes the total its total row gives, or none.
function Get-ReleasedWork {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Roadmap,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Changelog
    )

    $progress = @(Split-RecordLine -Line $Roadmap | Where-Object Title -CEQ 'Progress' | Select-Object -First 1)
    if ($progress.Count -eq 0) { return }
    $tables = @(Read-ProgressTable -Line ([string[]] $progress[0].Lines))
    if ($tables.Count -eq 0) { return }
    $tableRows = @($tables | ForEach-Object { $_.Rows })

    $entries = Read-ChangelogWorkSection -Line $Changelog
    $definitions = Read-LinkDefinition -Line $Roadmap
    $used = [System.Collections.Generic.HashSet[string]]::new([string[]] @($entries.Values | ForEach-Object { $_.Numbers }))
    $releases = [ordered]@{}

    foreach ($row in $tableRows | Where-Object { $_.Kind -ceq 'item' -and $_.State -and $_.State.State -ceq 'Released' }) {
        $version = ConvertTo-PlainText -Text $row.Release
        if (-not $releases.Contains($version)) { $releases[$version] = [pscustomobject]@{ Version = $version; Rows = [System.Collections.Generic.List[object]]::new(); Totals = [System.Collections.Generic.List[object]]::new(); Reason = ''; Lines = @(); HasTotal = $false; NoTotal = ''; Offset = $progress[0].Index } }
        $releases[$version].Rows.Add($row)
    }

    foreach ($table in $tables) {
        foreach ($row in $table.Rows | Where-Object Kind -CEQ 'total') {
            $version = ConvertTo-PlainText -Text $row.Cells[0]
            $timeAt = if ($table.Column.ContainsKey('Model time')) { $table.Column['Model time'] } else { -1 }
            $time = if ($timeAt -ge 0 -and $timeAt -lt $row.Cells.Count) { $row.Cells[$timeAt] -creplace '^\*\*(.+)\*\*$', '$1' } else { '' }
            if ($releases.Contains($version)) { $releases[$version].Totals.Add([pscustomobject]@{ At = $row.At; Time = $time }) }
        }
    }

    foreach ($release in $releases.Values) {
        $version = $release.Version
        $taken = @($release.Rows | Where-Object { $used.Contains($_.Number) } | Select-Object -First 1)

        $release.Reason = if (-not $version) { 'it gives no release' }
        elseif (-not $entries.Contains($version)) { "the changelog has no entry for $version" }
        elseif ($entries[$version].WorkAt -ge 0) { "the changelog's entry for $version has its Work table already" }
        elseif ($release.Totals.Count -gt 1) { "$version has $($release.Totals.Count) total rows" }
        elseif ($taken.Count -gt 0) { "row $($taken[0].Number)'s number is in a Work table already" }
        else { '' }

        if ($release.Reason) { continue }

        $anchors = @($entries[$version].Anchors)
        $lines = [System.Collections.Generic.List[string]]::new()
        $lines.AddRange([string[]] (@('### Work', '') + (Get-TableHeader -Column $script:WorkColumn)))

        $unpointed = $null

        foreach ($row in $release.Rows | Sort-Object { [int] $_.Number }) {
            $work = ConvertTo-RootLink -Text $row.Work -EntryAnchor $anchors -Definition $definitions
            $proposal = ConvertTo-RootLink -Text $row.Proposal -Definition $definitions
            $links = @(@($work.Unpointed) + @($proposal.Unpointed))
            if ($links.Count -gt 0 -and -not $unpointed) {
                $unpointed = "row $($row.Number)'s link $($links[0]) can't be pointed from the root, where the changelog sits"
            }
            $lines.Add((Join-TableRow -Cell @($row.Number, $work.Text, $proposal.Text, $row.ModelTime)))
        }

        if ($unpointed) {
            $release.Reason = $unpointed
            continue
        }

        # The total is the one the release's total row gives, as it's written, or the sum of its rows' measured times.
        # A row that stands for the whole release beside its other rows may count their time too, so nothing is summed.
        $given = if ($release.Totals.Count -eq 1) { $release.Totals[0].Time } else { '' }
        $whole = @($release.Rows | Where-Object { (ConvertTo-PlainText -Text $_.Work) -cmatch "(?<![\w.-])$([regex]::Escape($version))(?![\w-]|\.\w)" } | Select-Object -First 1)
        $sum = if ($whole.Count -gt 0 -and $release.Rows.Count -gt 1) { $null } else { Get-ModelTimeSum -Time ([string[]] @($release.Rows | ForEach-Object { $_.ModelTime })) }
        $total = if ($given) { $given } elseif ($sum) { $sum.Text } else { '' }

        if ($total) {
            $lines.Add((Join-TableRow -Cell @('', '**Total**', '', "**$total**")))
            $release.HasTotal = $true
        }
        elseif ($whole.Count -gt 0 -and $release.Rows.Count -gt 1) {
            $release.NoTotal = "since row $($whole[0].Number) stands for the whole release beside its other rows, whose time it may count too"
        }
        else {
            $release.NoTotal = 'since a row of it gives no measured time to sum'
        }

        $release.Lines = @($lines)
    }

    @($releases.Values)
}

# A section's lines with the rows given added to its table, the first in it: after its last row, in place of a None
# that holds its place where it has no table, or at its end after a blank line. A section, a second-level heading or a
# subsection of Progress, that the lines don't hold is added at their end where it's to be made, its table *None.*
# where no row is given, and so is a section to be made that holds nothing yet. Gives the lines, changed or not.
function Add-RoadmapRow {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [System.Collections.Generic.List[string]] $Lines,
        [Parameter(Mandatory)] [string] $Title,
        [Parameter(Mandatory)] [int] $Level,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Row,
        [switch] $Make
    )

    $header = Get-TableHeader -Column $script:RoadmapTable[$Title]
    $masked = Get-MaskedProseLine -Line ([string[]] $Lines)
    $start = -1

    for ($at = 0; $at -lt $Lines.Count; $at++) {
        if ($null -ne $masked[$at] -and $masked[$at] -cmatch "^#{$Level}\s+$([regex]::Escape($Title))\s*$") { $start = $at; break }
    }

    if ($start -lt 0) {
        if (-not $Make) { return }
        while ($Lines.Count -gt 0 -and -not $Lines[$Lines.Count - 1].Trim()) { $Lines.RemoveAt($Lines.Count - 1) }
        if ($Lines.Count -gt 0) { $Lines.Add('') }
        $Lines.AddRange([string[]] @("$('#' * $Level) $Title", ''))
        $Lines.AddRange([string[]] $(if ($Row.Count -gt 0) { @($header) + $Row } else { @('*None.*') }))
        return
    }

    $end = $start + 1
    while ($end -lt $Lines.Count -and -not ($null -ne $masked[$end] -and $masked[$end] -match "^#{1,$Level}\s")) { $end++ }

    if ($Row.Count -eq 0) {
        $isEmpty = @(for ($at = $start + 1; $at -lt $end; $at++) { if ($Lines[$at].Trim()) { $at } }).Count -eq 0
        if ($Make -and $isEmpty) {
            while ($end -gt $start + 1 -and -not $Lines[$end - 1].Trim()) { $end-- }
            $Lines.InsertRange($end, [string[]] @('', '*None.*'))
        }
        return
    }

    for ($at = $start + 1; $at + 1 -lt $end; $at++) {
        if ($null -ne $masked[$at] -and $masked[$at].Trim().StartsWith('|') -and $null -ne $masked[$at + 1] -and $masked[$at + 1] -match $script:TableSeparatorPattern) {
            $last = $at + 1
            while ($last + 1 -lt $end -and $null -ne $masked[$last + 1] -and $masked[$last + 1].Trim().StartsWith('|')) { $last++ }
            $Lines.InsertRange($last + 1, [string[]] $Row)
            return
        }
    }

    for ($at = $start + 1; $at -lt $end; $at++) {
        if ($null -ne $masked[$at] -and $masked[$at] -match $script:NonePattern) {
            $Lines.RemoveAt($at)
            $Lines.InsertRange($at, [string[]] (@($header) + $Row))
            return
        }
    }

    $at = $end
    while ($at -gt $start + 1 -and -not $Lines[$at - 1].Trim()) { $at-- }
    $Lines.InsertRange($at, [string[]] (@('') + @($header) + $Row))
}

# The words of a text in the roadmap, as its conversion keeps them: each link written inline, a reference link's from
# the definitions given, its target as the root reads it, a link to the Work details block of the row's own number,
# which the conversion may add, its text alone, and, in a released row, a link to the changelog alone or to an anchor
# of its entry's given its text alone, since its entry gives it. Text already at the root reads its targets as they are.
function Get-RoadmapTextWord {
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [switch] $IsReleased,
        [switch] $FromRoot,
        [hashtable] $Definition = @{},
        [AllowEmptyCollection()] [string[]] $EntryAnchor = @(),
        [AllowEmptyString()] [string] $OwnNumber = ''
    )

    $own = ConvertTo-ItemNumber -Text $OwnNumber
    $normalized = if (-not $Text.Contains('[')) { $Text } else {
        $Text -replace $script:RoadmapLinkPattern, {
            $link = Resolve-LinkMatch -Match $_ -Definition $Definition
            if (-not $link -or -not $link.Target) { return $_.Value }
            $isOwnBlock = $own -and $link.Target -cmatch '^#work-(?<number>[0-9]+)$' -and
            (ConvertTo-ItemNumber -Text $Matches['number']) -ceq $own
            if ($isOwnBlock) { return $link.Label }
            $path = if ($FromRoot) { $link.Target } else { Resolve-RoadmapTarget -Target $link.Target }
            $file, $fragment = $path -split '#', 2
            $isToEntry = -not $link.Image -and $file -ieq 'CHANGELOG.md' -and (-not $fragment -or $fragment -cin $EntryAnchor)
            if ($IsReleased -and $isToEntry) { return $link.Label }
            Format-InlineLink -Link $link -Target $path
        }
    }

    Get-RecordWord -Text $normalized
}

# The words of a roadmap's first line, before 1.0.0-rc.7 its navigation line and from then Progress's, as a conversion
# keeps them: the latest release as it's given, the version on dev without its link, and every other segment but the
# links to the changelog, the decisions and the requests, which the line from 1.0.0-rc.7 leaves out.
function Get-ProgressLineWord {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    foreach ($segment in $Text -split ' · ') {
        $value = $segment.Trim()

        if ($value -cmatch '^\*\*Latest release\*\*\s+(?<value>.*)$') { Get-RoadmapTextWord -Text $Matches['value'] }
        elseif ($value -cmatch '^\*\*(?:\[On dev\]\(#on-dev\)|On dev)\*\*\s+(?<value>.*)$') { Get-RecordWord -Text (ConvertTo-PlainText -Text $Matches['value']) }
        elseif ($value -cmatch '^\[(?<label>[^\]]+)\]\([^)\s]+\)$' -and $Matches['label'] -cin $script:RoadmapRetiredLink) { }
        else { Get-RoadmapTextWord -Text $value }
    }
}

# The words of a roadmap, before 1.0.0-rc.7 or from it, as its conversion keeps them, labels aside: its headings' titles
# but a Work details block's, each table's header, a progress table's status but the stage or the paused at the
# conversion gives for it, its release and its estimate where the row isn't done, a dependency of None, a total its
# release's rows sum to, each None, Current focus and References, and each rejected proposal that links a decision, at
# one of the decision record's anchors where they're given, which the decision record keeps. A row's comments within its
# line count. Gives the words, those of each release's released rows apart too, the numbers the items give, those of its
# Work details headings, its explicit ids, and each row's title and its stage or paused at by its number. A number not
# among those given is one the conversion added, and is left out; a block's heading not among those given is one it
# made, given apart by its number. A released row's link to its changelog entry reads as its text where the entry's
# anchors are given.
function Get-RoadmapWord {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line,
        [System.Collections.Generic.HashSet[string]] $KnownNumber = $null,
        [System.Collections.Generic.HashSet[string]] $KnownHeading = $null,
        [hashtable] $EntryAnchor = @{},
        [AllowNull()] [string[]] $DecisionAnchor = $null
    )

    $masked = Get-MaskedProseLine -Line $Line
    $definitions = Read-LinkDefinition -Line $Line
    $made = [ordered]@{}
    $stages = @{}
    $rowTitles = @{}
    $words = [System.Collections.Generic.List[string]]::new()
    $released = @{}
    $numbers = [System.Collections.Generic.HashSet[string]]::new()
    $headings = [System.Collections.Generic.HashSet[string]]::new()
    $ids = [System.Collections.Generic.List[string]]::new()
    $skip = [System.Collections.Generic.HashSet[int]]::new()

    # The navigation line before 1.0.0-rc.7, the first block after the title, is read as Progress's first line is.
    $part = Get-RecordPart -Masked $masked
    $navigation = @()
    if ($part.Title) {
        $blocks = @(Get-RecordBlock -Item $part.Preamble)
        if ($blocks.Count -gt 0 -and (Test-NavigationLine -Text (@($blocks[0].Lines | ForEach-Object { $_.Text.Trim() }) -join ' '))) { $navigation = @($blocks[0].Lines | ForEach-Object { $_.Index }) }
    }

    # A release's total row is read against its rows' times, and each rejected proposal that links a decision is left
    # out with its lines.
    $times = @{}
    foreach ($unit in Split-RecordLine -Line $Line) {
        if ($unit.Title -ceq 'Progress') {
            $table = Read-ProgressTable -Line ([string[]] $unit.Lines)
            foreach ($row in @(if ($table) { $table.Rows }) | Where-Object { $_.Kind -ceq 'item' -and $_.State -and $_.State.State -ceq 'Released' }) {
                $version = ConvertTo-PlainText -Text $row.Release
                if (-not $times.ContainsKey($version)) { $times[$version] = [System.Collections.Generic.List[string]]::new() }
                $times[$version].Add($row.ModelTime)
            }
        }

        if ($unit.Title -ceq 'Rejected proposals') {
            foreach ($item in Get-RoadmapItem -Line ([string[]] $unit.Lines) -Offset $unit.Index -DecisionAnchor $DecisionAnchor) {
                if ($item.LinksDecision) { foreach ($at in $item.Indexes) { $null = $skip.Add($at) } }
            }
        }
    }

    $section = ''
    $header = $null

    for ($at = 0; $at -lt $Line.Count; $at++) {
        $text = $Line[$at]
        $prose = $masked[$at]

        if ($text -match $script:IdsAlonePattern) {
            foreach ($match in [regex]::Matches($text, '<a\s+(?:id|name)="([^"]+)"')) { $ids.Add($match.Groups[1].Value) }
            continue
        }

        if ($skip.Contains($at)) { continue }

        if ($navigation.Count -gt 0 -and $at -eq $navigation[0]) {
            $words.AddRange([string[]] @(Get-ProgressLineWord -Text (@($navigation | ForEach-Object { $Line[$_].Trim() }) -join ' ')))
        }

        if ($at -in $navigation) { continue }

        if ($null -ne $prose -and $prose -match '^(?<level>#{2,3})\s+(?<title>.+?)\s*#*\s*$') {
            $header = $null
            $title = $Matches['title']

            if ($Matches['level'].Length -eq 2) {
                $section = $title
                if ($title -cin $script:RoadmapHeading) { continue }
            }
            elseif ($section -ceq 'Progress' -and $title -cin $script:ProgressTable) {
                continue
            }
            elseif ($section -cin 'The work', 'Work details' -and $title -cmatch '^(?<number>\d+)\.\s+(?<rest>.*)$') {
                $null = $headings.Add($Matches['number'])
                if ($KnownHeading -and -not $KnownHeading.Contains($Matches['number'])) {
                    $made[$Matches['number']] = $Matches['rest']
                    continue
                }
            }
        }

        if ($null -ne $prose -and $prose -match $script:NonePattern) { continue }

        if ($section -ceq 'Progress' -and $null -ne $prose -and $prose.Trim() -cmatch '^(?:\*\*(?:Latest release|\[On dev\]\(#on-dev\))\*\*|No release yet)') {
            $words.AddRange([string[]] @(Get-ProgressLineWord -Text $prose.Trim()))
            continue
        }

        if ($null -ne $prose -and $prose.Trim().StartsWith('|')) {
            if ($at + 1 -lt $Line.Count -and $null -ne $masked[$at + 1] -and $masked[$at + 1] -match $script:TableSeparatorPattern) { $header = Split-TableRow -Row $prose; continue }
            if ($prose -match $script:TableSeparatorPattern) { continue }

            $cells = Split-TableRow -Row $prose
            $kept = [System.Collections.Generic.List[string]]::new()
            $isReleased = $false
            $version = ''

            for ($index = 0; $index -lt $cells.Count; $index++) {
                $name = if ($header -and $index -lt $header.Count) { $header[$index] } else { '' }
                $cell = $cells[$index]

                if ($header -and $header[0] -ceq '#' -and $header -ccontains 'Status') {
                    $cellOf = { param($column) $found = [array]::IndexOf($header, $column); if ($found -ge 0 -and $found -lt $cells.Count) { $cells[$found] } else { '' } }
                    $state = if ($cells[0] -cmatch '^\d+$') { Read-ProgressStatus -Status (& $cellOf 'Status') } else { $null }
                    $isReleased = $state -and $state.State -ceq 'Released'
                    $isDone = $state -and $state.State -cin 'Released', 'On dev'
                    if ($isReleased) { $version = ConvertTo-PlainText -Text (& $cellOf 'Release') }
                    if ($name -ceq 'Status' -and $state) {
                        # The stage or the paused at the conversion gives the row for its status.
                        $stage = if ($state.State -cin 'Released', 'On dev') { '' }
                        elseif ($state.State -ceq 'Unknown') { '*Unknown.*' }
                        elseif ($state.IsBlocked) { if ($state.State -ceq 'Later') { 'Outstanding' } else { $state.State } }
                        elseif ($state.State -cin $script:WorkStage) { $state.State }
                        else { '' }
                        if ($stage) { $kept.Add($stage); $stages[(ConvertTo-ItemNumber -Text $cells[0])] = $stage }
                        continue
                    }
                    if ($name -ceq 'Release' -and $isReleased) { continue }
                    # Outstanding work has no target, so a later row's release that names none goes.
                    $isUntargeted = $state -and $state.State -ceq 'Later' -and -not $state.IsBlocked -and (ConvertTo-PlainText -Text $cell) -cmatch '^(?:|—|-|Unscheduled)$'
                    if ($name -ceq 'Release' -and $isUntargeted) { continue }
                    # An estimate goes, since the form keeps the measured time alone.
                    $isEstimate = $state -and $state.State -ceq 'On dev' -and $cell.Trim() -cnotmatch $script:KeptTimePattern
                    if ($name -ceq 'Model time' -and $state -and (-not $isDone -or $isEstimate)) { continue }

                    # A release's total row says no more than its hours, and nothing where its rows sum to them.
                    if ($cells[0] -cmatch '^\*\*.+\*\*$' -and $times.ContainsKey((ConvertTo-PlainText -Text $cells[0]))) {
                        $version = ConvertTo-PlainText -Text $cells[0]
                        $isReleased = $true
                        if ($index -eq 0 -or $name -cne 'Model time' -or (Test-ModelTimeSum -Total $cell -Time ([string[]] $times[$version]))) { continue }
                    }
                }

                if ($name -ceq 'Dependency' -and $cell -match $script:NonePattern) { continue }
                $key = ConvertTo-ItemNumber -Text $cells[0]
                if ($index -gt 0 -and $name -cin 'Stage', 'Paused at' -and $key) { $stages[$key] = $cell }
                # A gap with a dependency is blocked by it, paused at Outstanding.
                if ($name -ceq 'Dependency' -and $header -ccontains 'Gap' -and $cell -cnotmatch '^(?:—|-)?$') { $kept.Add('Outstanding') }
                if ($index -gt 0 -and $name -cin 'Work', 'Change' -and $header[0] -ceq '#') { $rowTitles[$cells[0]] = $cell }

                if ($index -eq 0 -and $header -and $header[0] -ceq '#' -and $cell -cmatch '^\d+$') {
                    $null = $numbers.Add($cell)
                    if ($KnownNumber -and -not $KnownNumber.Contains($cell)) { continue }
                }

                $kept.Add($cell)
            }

            $anchors = @(if ($isReleased -and $version -and $EntryAnchor.ContainsKey($version)) { $EntryAnchor[$version] })
            $own = if ($header -and $header[0] -ceq '#' -and $cells.Count -gt 0) { $cells[0] } else { '' }
            $read = @{ IsReleased = $isReleased; Definition = $definitions; EntryAnchor = $anchors; OwnNumber = $own }
            $rowWords = @(Get-RoadmapTextWord -Text ($kept -join ' | ') @read) + @(Get-RowCommentWord -Text $text)
            $words.AddRange([string[]] $rowWords)

            if ($isReleased -and $version) {
                if (-not $released.ContainsKey($version)) { $released[$version] = [System.Collections.Generic.List[string]]::new() }
                $released[$version].AddRange([string[]] $rowWords)
            }

            continue
        }

        if ($null -ne $prose -and $prose.Trim()) { $header = $null }
        $paragraph = $text -creplace '^\s*\*\*(?:Current focus|References)\*\*\s*', ''
        $words.AddRange([string[]] @(Get-RoadmapTextWord -Text $paragraph -Definition $definitions))
    }

    [pscustomobject]@{
        Words = @($words); Released = $released; Numbers = $numbers; Headings = $headings; Ids = @($ids)
        Made = $made; RowTitles = $rowTitles; Stages = $stages
    }
}

# The words one list has that another lacks, and those it lacks that the other has, each as many times as it differs.
function Compare-WordList {
    param([AllowEmptyCollection()] [string[]] $Old = @(), [AllowEmptyCollection()] [string[]] $New = @())

    $counts = [System.Collections.Generic.Dictionary[string, int]]::new([System.StringComparer]::Ordinal)
    foreach ($word in $Old) { $counts[$word] = 1 + $(if ($counts.ContainsKey($word)) { $counts[$word] } else { 0 }) }
    foreach ($word in $New) { $counts[$word] = $(if ($counts.ContainsKey($word)) { $counts[$word] } else { 0 }) - 1 }

    $lost = [System.Collections.Generic.List[string]]::new()
    $gained = [System.Collections.Generic.List[string]]::new()
    foreach ($pair in $counts.GetEnumerator()) {
        for ($count = 0; $count -lt [Math]::Abs($pair.Value); $count++) { if ($pair.Value -gt 0) { $lost.Add($pair.Key) } else { $gained.Add($pair.Key) } }
    }

    [pscustomobject]@{ Lost = @($lost); Gained = @($gained) }
}

# The parts of a roadmap's conversion that would change its words, and those of its changelog's Work tables, each with
# its title and the words it would lose and gain, from the roadmap and the changelog before it and after it. Every word
# of the roadmap stays in it, or reaches a Work table the changelog gains, but those of a rejected proposal that links a
# decision, at one of the decision record's anchors where they're given; each word a Work table gains is one its
# release's rows give; each row keeps its stage or its paused at; each block heading the conversion makes gives its
# row's title; and every explicit id of the roadmap stays. With WorkOnly, gives the Work tables' parts alone, each as
# the changelog's own.
function Compare-RoadmapWord {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Before,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $After,
        [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $ChangelogBefore = @(),
        [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $ChangelogAfter = @(),
        [AllowNull()] [string[]] $DecisionAnchor = $null,
        [switch] $WorkOnly
    )

    $tablesBefore = Read-ChangelogWorkSection -Line $ChangelogBefore
    $tablesAfter = Read-ChangelogWorkSection -Line $ChangelogAfter
    $anchors = @{}
    foreach ($entry in $tablesBefore.Values) { $anchors[$entry.Version] = @($entry.Anchors) }
    $old = Get-RoadmapWord -Line $Before -EntryAnchor $anchors -DecisionAnchor $DecisionAnchor
    $known = @{ KnownNumber = $old.Numbers; KnownHeading = $old.Headings }
    $new = Get-RoadmapWord -Line $After @known -EntryAnchor $anchors -DecisionAnchor $DecisionAnchor
    $reached = [System.Collections.Generic.List[string]]::new()

    foreach ($version in @(@($tablesBefore.Keys) + @($tablesAfter.Keys) | Select-Object -Unique)) {
        $was = if ($tablesBefore.Contains($version)) { $tablesBefore[$version].Words } else { @() }
        $is = if ($tablesAfter.Contains($version)) { $tablesAfter[$version].Words } else { @() }
        $table = Compare-WordList -Old $was -New $is

        if ($table.Lost.Count -gt 0) {
            [pscustomobject]@{ Title = "the changelog's Work table of $version"; Lost = $table.Lost; Gained = @() }
        }

        $given = if ($old.Released.ContainsKey($version)) { [string[]] $old.Released[$version] } else { @() }
        $beyond = (Compare-WordList -Old $given -New $table.Gained).Gained

        if ($beyond.Count -gt 0) {
            $title = if ($WorkOnly) { "the changelog's Work table of $version" } else { "its rows released in $version" }
            [pscustomobject]@{ Title = $title; Lost = @(); Gained = $beyond }
        }

        $reached.AddRange([string[]] $table.Gained)
    }

    if ($WorkOnly) { return }

    $text = Compare-WordList -Old $old.Words -New (@($new.Words) + @($reached))
    if ($text.Lost.Count -gt 0 -or $text.Gained.Count -gt 0) {
        [pscustomobject]@{ Title = 'its text'; Lost = $text.Lost; Gained = $text.Gained }
    }

    # Each row keeps the stage or the paused at its own status gave it.
    foreach ($number in @($old.Stages.Keys | Sort-Object { [System.Numerics.BigInteger]::Parse($_) })) {
        if (-not $new.Stages.ContainsKey($number)) { continue }
        $stage = Compare-WordList -Old @(Get-RecordWord -Text $old.Stages[$number]) -New @(Get-RecordWord -Text $new.Stages[$number])
        if ($stage.Lost.Count -gt 0 -or $stage.Gained.Count -gt 0) {
            [pscustomobject]@{ Title = "its row $number's stage"; Lost = $stage.Lost; Gained = $stage.Gained }
        }
    }

    foreach ($number in $new.Made.Keys) {
        $title = if ($new.RowTitles.ContainsKey($number)) { ConvertTo-PlainText -Text $new.RowTitles[$number] } else { '' }
        $made = ConvertTo-PlainText -Text $new.Made[$number]
        $heading = Compare-WordList -Old @(Get-RecordWord -Text $title) -New @(Get-RecordWord -Text $made)
        if ($heading.Lost.Count -gt 0 -or $heading.Gained.Count -gt 0) {
            [pscustomobject]@{ Title = "its block heading $number"; Lost = $heading.Lost; Gained = $heading.Gained }
        }
    }

    $kept = [System.Collections.Generic.HashSet[string]]::new([string[]] $new.Ids)
    foreach ($id in $old.Ids | Where-Object { -not $kept.Contains($_) }) {
        [pscustomobject]@{ Title = "its id #$id"; Lost = @($id); Gained = @() }
    }
}

# The anchors of the entries of a repository's decision record, from its records by name: docs/decisions.md's, or
# DECISIONS.md's before the record moves, and none where it holds no decision record.
function Get-DecisionAnchor {
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Record)

    $name = @('docs/decisions.md', 'DECISIONS.md' | Where-Object { $Record.Contains($_) }) | Select-Object -First 1
    if (-not $name) { return [string[]] @() }

    $units = @(Split-RecordLine -Line ([string[]] $Record[$name]))
    $null = Get-SectionAnchor -Unit $units
    [string[]] @($units | Where-Object Title | ForEach-Object { $_.Anchors })
}

# The items of a section of the roadmap, from its lines: each list item, with the lines it continues on, and each
# table row after a table's header, each with the indexes of its lines from the offset given, its text, and whether
# it links a decision of this repository's decision record: a relative link that resolves from docs to
# docs/decisions.md, or DECISIONS.md before the record moves, at an anchor, one of those given where they're given.
function Get-RoadmapItem {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line,
        [int] $Offset = 0,
        [AllowNull()] [string[]] $DecisionAnchor = $null
    )

    $masked = Get-MaskedProseLine -Line $Line
    $linksDecision = {
        param([string[]] $lines)
        @(Get-MarkdownLink -Line $lines | Where-Object {
                $path, $fragment = $_.Target -split '#', 2
                $isRelative = $path -and $path -notmatch '^(?:[a-zA-Z][a-zA-Z0-9+.-]*:|/)'
                $resolved = if ($isRelative) { Resolve-RepositoryPath -Folder 'docs' -Path $path } else { '' }
                $resolved -cin 'docs/decisions.md', 'DECISIONS.md' -and $fragment -and ($null -eq $DecisionAnchor -or $DecisionAnchor -ccontains $fragment)
            }).Count -gt 0
    }

    for ($at = 1; $at -lt $Line.Count; $at++) {
        if ($null -eq $masked[$at]) { continue }

        if ($masked[$at] -match '^[-*+]\s+\S') {
            $end = $at + 1
            while ($end -lt $Line.Count -and $null -ne $masked[$end] -and $masked[$end] -match '^\s+\S') { $end++ }
            $lines = [string[]] @($Line[$at..($end - 1)])
            [pscustomobject]@{ Kind = 'item'; Indexes = @($at..($end - 1) | ForEach-Object { $_ + $Offset }); At = $at; End = $end; Text = $lines; LinksDecision = & $linksDecision $lines }
            $at = $end - 1
            continue
        }

        if ($masked[$at].Trim().StartsWith('|') -and $masked[$at] -notmatch $script:TableSeparatorPattern -and -not ($at + 1 -lt $Line.Count -and $null -ne $masked[$at + 1] -and $masked[$at + 1] -match $script:TableSeparatorPattern)) {
            [pscustomobject]@{ Kind = 'row'; Indexes = @($at + $Offset); At = $at; End = $at + 1; Text = @($Line[$at]); LinksDecision = & $linksDecision @($Line[$at]) }
        }
    }
}

# A roadmap in its template's form from 1.0.0-rc.7, as far as its lines can be rewritten without a reader. Its
# navigation line and its opening become Progress's first line, the latest release as given and the version on dev,
# its links to the changelog, the decisions and the requests left out, and Current focus with the opening's sentences.
# Each progress table row moves to the section its status gives: a released one to its changelog entry's Work table, as
# Get-ReleasedWork gives it, one on dev to On dev, one in progress, next or blocked to Progress's table of that name,
# its stage or its paused at its status's, and one later to Outstanding work, its estimate left out. A row's proposal
# becomes its Work details block's References. The work becomes Work details, each block under its anchor; outstanding
# work takes the next numbers, a gap with a dependency under Blocked; Proposed's ideas become its table's rows; Needs a
# decision's What it affects becomes Affects and Deferred's Reconsider when Revisit when; each rejected proposal that
# links an entry of the repository's decision record goes, and the sections take the template's order. A row with no
# place in the form stays in the progress table for the session, on the worklist, as does any other rejected proposal.
function ConvertTo-RoadmapForm {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line, [Parameter(Mandatory)] [object] $Context)

    $changes = $Context.Change.Count
    $notes = [System.Collections.Generic.List[object]]::new()
    $note = { param($text, $message) $notes.Add([pscustomobject]@{ Text = $text; Note = $message }) }

    # A row the conversion writes. Each cell it leaves empty, and each item paused at Unknown, the documents check names,
    # and the worklist gives it.
    $rowOf = { param([string] $Title, [string[]] $Cell) Join-TableRow -Cell $Cell }

    $units = @(Split-RecordLine -Line $Line)
    $masked = Get-MaskedProseLine -Line $Line
    $part = Get-RecordPart -Masked $masked
    $changelog = [string[]] @(if ($Context.Record.Contains('CHANGELOG.md')) { $Context.Record['CHANGELOG.md'] })
    $released = @(Get-ReleasedWork -Roadmap $Line -Changelog $changelog)

    # The roadmap's links in every form the link check reads, a reference link's from its definitions: a text that
    # holds one is linked as it is, and a heading takes their labels.
    $definitions = Read-LinkDefinition -Line $Line
    $hasLink = { param([string] $text) @([regex]::Matches($text, $script:RoadmapLinkPattern) | Where-Object { Resolve-LinkMatch -Match $_ -Definition $definitions }).Count -gt 0 }
    $labelsOf = {
        param([string] $text)
        $text -replace $script:RoadmapLinkPattern, { $link = Resolve-LinkMatch -Match $_ -Definition $definitions; if ($link) { $link.Label } else { $_.Value } }
    }

    # Each section with its lines, an explicit id on the lines before a heading moved to the section it marks.
    $sections = [System.Collections.Generic.List[object]]::new()
    $preamble = [System.Collections.Generic.List[string]]::new([string[]] @($units[0].Lines))
    $previous = $preamble

    foreach ($unit in $units | Select-Object -Skip 1) {
        $lines = [System.Collections.Generic.List[string]]::new([string[]] @($unit.Lines))
        $moved = 0
        for ($at = $previous.Count - 1; $at -ge 0 -and ($previous[$at] -match $script:IdsAlonePattern -or -not $previous[$at].Trim()); $at--) {
            if ($previous[$at] -match $script:IdsAlonePattern) { $moved = $previous.Count - $at }
        }
        if ($moved -gt 0) {
            $lines.InsertRange(0, [string[]] (@($previous.GetRange($previous.Count - $moved, $moved)) + @('')))
            $previous.RemoveRange($previous.Count - $moved, $moved)
        }
        $sections.Add([pscustomobject]@{ Title = $unit.Title; Index = $unit.Index; Lines = $lines })
        $previous = $lines
    }

    $find = { param($title) $sections | Where-Object Title -CEQ $title | Select-Object -First 1 }
    $make = {
        param($title)
        $found = & $find $title
        if ($found) { return $found }
        $section = [pscustomobject]@{ Title = $title; Index = $Line.Count; Lines = [System.Collections.Generic.List[string]]::new([string[]] @("## $title", '')) }
        $sections.Add($section)
        $section
    }

    $progress = & $find 'Progress'
    $tables = @(if ($progress) { Read-ProgressTable -Line ([string[]] $progress.Lines) })
    $table = $tables.Count -gt 0
    $rows = @{ 'In progress' = [System.Collections.Generic.List[string]]::new(); 'Next' = [System.Collections.Generic.List[string]]::new(); 'Blocked' = [System.Collections.Generic.List[string]]::new(); 'On dev' = [System.Collections.Generic.List[string]]::new(); 'Outstanding work' = [System.Collections.Generic.List[string]]::new() }
    $references = [System.Collections.Generic.List[object]]::new()

    # The numbers the roadmap's table rows and the blocks of The work and Work details give, outside code and comments,
    # and the changelog's Work tables, so the next is past the highest.
    $highest = [bigint] 0
    $section = ''
    $given = foreach ($text in $masked) {
        if ($null -eq $text) { continue }
        if ($text -match '^##\s+(?<title>.+?)\s*#*\s*$') { $section = $Matches['title'] }
        if ($text -match '^\|\s*(?<number>\d+)\s*\|') { $Matches['number'] }
        elseif ($section -cin 'The work', 'Work details' -and $text -match '^###\s+(?<number>\d+)\.\s') { $Matches['number'] }
    }
    foreach ($number in @($given) + @((Read-ChangelogWorkSection -Line $changelog).Values | ForEach-Object { $_.Numbers })) {
        if ([bigint] $number -gt $highest) { $highest = [bigint] $number }
    }

    # Each row of the progress table moves to its section, or stays in the table for the session.
    $details = @{}
    foreach ($section in $sections | Where-Object { $_.Title -cin 'The work', 'Work details' }) {
        foreach ($match in [regex]::Matches(($section.Lines -join "`n"), '(?m)^###\s+(\d+)\.\s')) { $details[$match.Groups[1].Value] = $true }
    }

    if ($table) {
        $kept = [System.Collections.Generic.HashSet[int]]::new()
        $moving = @{}
        foreach ($release in $released) {
            if ($release.Reason) { continue }
            foreach ($row in @($release.Rows) + @($release.Totals)) { $moving[$row.At] = $true }
            $Context.Change.Add("line $($release.Offset + $release.Rows[0].At + 1): the rows released in $($release.Version), moved to its changelog entry's Work table")
        }

        foreach ($row in $tables | ForEach-Object { $_.Rows }) {
            if ($moving.ContainsKey($row.At)) { continue }

            $state = $row.State
            $why = ''

            if ($row.Kind -ceq 'total') {
                $version = ConvertTo-PlainText -Text $row.Cells[0]
                $release = @($released | Where-Object Version -CEQ $version | Select-Object -First 1)
                $onDev = @($tables | ForEach-Object { $_.Rows } | Where-Object { $_.Kind -ceq 'item' -and $_.State -and $_.State.State -ceq 'On dev' -and (ConvertTo-PlainText -Text $_.Release) -ceq $version })
                $why = if ($release.Count -gt 0) { "the total of $version, whose rows stay since $($release[0].Reason)" }
                elseif ($onDev.Count -gt 0) { "the total of $version's rows on dev, which On dev gives no row for" }
                else { "a total of no one release, which has no place in the roadmap's form" }
            }
            elseif ($row.Kind -cne 'item' -or -not $state) {
                $why = "a row whose status, $(if ($row.Status) { $row.Status } else { 'none' }), gives no section of the roadmap's form"
            }
            elseif ($state.State -ceq 'Released') {
                $release = @($released | Where-Object Version -CEQ (ConvertTo-PlainText -Text $row.Release) | Select-Object -First 1)
                $why = "released in $($release[0].Version), whose rows stay since $($release[0].Reason)"
            }
            elseif ($state.State -ceq 'Later' -and -not $state.IsBlocked -and (ConvertTo-PlainText -Text $row.Release) -cnotmatch '^(?:|—|-|Unscheduled)$') {
                $why = "later, whose release, $($row.Release), has no place in Outstanding work"
            }

            if ($why) {
                $null = $kept.Add($row.At)
                & $note $row.Text "docs/roadmap.md:{line} keeps row $(if ($row.Kind -ceq 'item') { $row.Number } else { "'$(Get-LineQuote -Text $row.Cells[0])'" }) in the progress table, $why, for the session to place"
                continue
            }

            # A row whose Work details block is there, or made for its proposal, links its title to it.
            $hasBlock = $details.ContainsKey($row.Number) -or $row.Proposal
            $work = if ($hasBlock -and -not (& $hasLink $row.Work)) { "[$($row.Work)](#work-$($row.Number))" } else { $row.Work }
            if ($row.Proposal) { $references.Add([pscustomobject]@{ Number = $row.Number; Work = $row.Work; Text = ''; Proposal = $row.Proposal }) }

            $measured = if ("$($row.ModelTime)".Trim() -cmatch $script:KeptTimePattern) { $row.ModelTime.Trim() } else { '' }
            $placed = if ($state.State -ceq 'On dev') { [pscustomobject]@{ Title = 'On dev'; Cell = @($row.Number, $work, $row.Release, $measured) } }
            elseif ($state.State -ceq 'Unknown') { [pscustomobject]@{ Title = 'Blocked'; Cell = @($row.Number, $work, $row.Release, '*Unknown.*', '') } }
            elseif ($state.IsBlocked) { [pscustomobject]@{ Title = 'Blocked'; Cell = @($row.Number, $work, $row.Release, $(if ($state.State -ceq 'Later') { 'Outstanding' } else { $state.State }), '') } }
            elseif ($state.State -cin $script:WorkStage) { [pscustomobject]@{ Title = 'In progress'; Cell = @($row.Number, $work, $row.Release, $state.State, '') } }
            elseif ($state.State -ceq 'Next') { [pscustomobject]@{ Title = 'Next'; Cell = @($row.Number, $work, $row.Release, '') } }
            else { [pscustomobject]@{ Title = 'Outstanding work'; Cell = @($row.Number, $work, '', '') } }
            $rows[$placed.Title].Add((& $rowOf $placed.Title ([string[]] $placed.Cell)))
        }

        # Each table keeps the rows that stay, under its header, or goes, the last first so each keeps its place.
        foreach ($each in @($tables) | Sort-Object Start -Descending) {
            $staying = @($each.Rows | Where-Object { $kept.Contains($_.At) } | ForEach-Object { $_.Text })
            $replacement = if ($staying.Count -gt 0) { [string[]] (@($progress.Lines[$each.Start], $progress.Lines[$each.Start + 1]) + $staying) } else { [string[]] @() }
            $progress.Lines.RemoveRange($each.Start, $each.End - $each.Start)
            $progress.Lines.InsertRange($each.Start, [string[]] @($replacement))
            if ($staying.Count -eq 0) {
                while ($each.Start -lt $progress.Lines.Count -and $each.Start -gt 0 -and -not $progress.Lines[$each.Start].Trim() -and -not $progress.Lines[$each.Start - 1].Trim()) { $progress.Lines.RemoveAt($each.Start) }
            }
            $Context.Change.Add("line $($progress.Index + $each.Start + 1): the progress table's rows, each in the section its status gives")
        }
    }

    # Outstanding work's gaps take the next numbers: one with a dependency is blocked by it.
    $outstanding = & $find 'Outstanding work'
    $gapTable = $null
    if ($outstanding) {
        $sectionMasked = Get-MaskedProseLine -Line ([string[]] $outstanding.Lines)
        for ($at = 0; $at + 1 -lt $outstanding.Lines.Count; $at++) {
            if ($null -ne $sectionMasked[$at] -and $sectionMasked[$at].Trim().StartsWith('|') -and $null -ne $sectionMasked[$at + 1] -and $sectionMasked[$at + 1] -match $script:TableSeparatorPattern -and (Split-TableRow -Row $sectionMasked[$at]) -ccontains 'Gap') {
                $end = $at + 2
                while ($end -lt $outstanding.Lines.Count -and $null -ne $sectionMasked[$end] -and $sectionMasked[$end].Trim().StartsWith('|')) { $end++ }
                $gapTable = [pscustomobject]@{ Start = $at; End = $end; Header = Split-TableRow -Row $sectionMasked[$at] }
                break
            }
        }
    }

    if ($gapTable) {
        $cellOf = { param($cells, $name) $index = [array]::IndexOf($gapTable.Header, $name); if ($index -ge 0 -and $index -lt $cells.Count) { $cells[$index] } else { '' } }
        $gaps = [System.Collections.Generic.List[string]]::new()

        for ($at = $gapTable.Start + 2; $at -lt $gapTable.End; $at++) {
            $cells = Split-TableRow -Row $outstanding.Lines[$at]
            $highest += 1
            $dependency = & $cellOf $cells 'Dependency'

            if ($dependency -match $script:NonePattern -or $dependency -cmatch '^(?:—|-)?$') {
                $gaps.Add((& $rowOf 'Outstanding work' @("$highest", (& $cellOf $cells 'Gap'), '', (& $cellOf $cells 'What closes it'))))
            }
            else {
                # What closes a blocked gap has no column in Blocked, so its Work details block keeps it for the session.
                $gap = & $cellOf $cells 'Gap'
                $closes = & $cellOf $cells 'What closes it'
                $title = if ($closes -and -not (& $hasLink $gap)) { "[$gap](#work-$highest)" } else { $gap }
                $rows['Blocked'].Add((& $rowOf 'Blocked' @("$highest", $title, '—', 'Outstanding', $dependency)))
                if ($closes) { $references.Add([pscustomobject]@{ Number = "$highest"; Work = $gap; Text = $closes; Proposal = '' }) }
            }
        }

        $all = [string[]] (@($rows['Outstanding work']) + @($gaps))
        $outstanding.Lines.RemoveRange($gapTable.Start, $gapTable.End - $gapTable.Start)
        $outstanding.Lines.InsertRange($gapTable.Start, [string[]] $(if ($all.Count -gt 0) { @(Get-TableHeader -Column $script:RoadmapTable['Outstanding work']) + $all } else { @('*None.*') }))
        $rows['Outstanding work'].Clear()
        $Context.Change.Add("line $($outstanding.Index + $gapTable.Start + 1): Outstanding work's gaps, each numbered, those with a dependency under Blocked")
    }

    # Progress's first line and Current focus, from the navigation line and the opening, where Progress gives neither.
    $progressMasked = if ($progress) { Get-MaskedProseLine -Line ([string[]] $progress.Lines) } else { @() }
    $firstText = @($progressMasked | Select-Object -Skip 1 | Where-Object { $null -ne $_ -and $_.Trim() } | Select-Object -First 1)
    $hasFirstLine = $firstText.Count -gt 0 -and $firstText[0].Trim() -cmatch '^(?:\*\*(?:Latest release|\[On dev\]\(#on-dev\)|Current focus)\*\*|No release yet)'
    $blocks = @(if ($part.Title) { Get-RecordBlock -Item $part.Preamble })

    if ($part.Title -and -not $hasFirstLine -and $blocks.Count -gt 0) {
        $isNavigation = Test-NavigationLine -Text (@($blocks[0].Lines | ForEach-Object { $_.Text.Trim() }) -join ' ')
        $segments = @(if ($isNavigation) { Read-NavigationLine -Text (@($blocks[0].Lines | ForEach-Object { $Line[$_.Index].Trim() }) -join ' ') })
        $openingAt = if ($isNavigation) { $blocks[0].Lines[-1].Index + 1 } else { $part.Title.Index + 1 }
        $openingEnd = if ($units.Count -gt 1) { $units[1].Index } else { $Line.Count }
        $opening = [System.Collections.Generic.List[string]]::new([string[]] @(for ($at = $openingAt; $at -lt [Math]::Min($openingEnd, $part.Title.Index + $preamble.Count); $at++) { $Line[$at] }))
        while ($opening.Count -gt 0 -and -not $opening[0].Trim()) { $opening.RemoveAt(0) }
        while ($opening.Count -gt 0 -and -not $opening[$opening.Count - 1].Trim()) { $opening.RemoveAt($opening.Count - 1) }

        $latest = @($segments | Where-Object { $_.Kind -ceq 'bold' -and $_.Label -ceq 'Latest release' } | Select-Object -First 1)
        $onDev = @($segments | Where-Object { $_.Kind -ceq 'bold' -and $_.Label -ceq 'On dev' } | Select-Object -First 1)
        $own = @($segments | Where-Object { $_.Kind -ceq 'link' -and $_.Label -cnotin $script:RoadmapRetiredLink })
        $text = @($segments | Where-Object Kind -CEQ 'text' | ForEach-Object { $_.Text }) -join ' · '
        $first = [System.Collections.Generic.List[string]]::new()
        $keptValue = ''
        if ($latest.Count -gt 0) { $first.Add($latest[0].Text) }

        if ($onDev.Count -gt 0) {
            $value = $onDev[0].Text -creplace '^\*\*On dev\*\*\s+', ''
            $plain = ConvertTo-PlainText -Text $value
            $isVersion = $plain -cmatch '^v?\d+(?:\.\d+)+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$'
            $version = if ($isVersion) { '`' + $plain + '`' } else { $value }
            $first.Add("**[On dev](#on-dev)** $version")
            if (-not $isVersion) { $keptValue = $value }
        }

        foreach ($segment in $own) { $first.Add($segment.Text) }
        $head = [System.Collections.Generic.List[string]]::new()
        if ($first.Count -gt 0) { $head.AddRange([string[]] @(($first -join ' · '), '')) }
        if ($keptValue) { & $note ($first -join ' · ') "docs/roadmap.md:{line}'s On dev keeps its value as the navigation line gave it, $keptValue, which says more than its version, for the session to give the version alone" }

        if ($opening.Count -gt 0) {
            $proseAt = 0
            $openingMasked = Get-MaskedProseLine -Line ([string[]] $opening)
            while ($proseAt -lt $opening.Count -and ($null -eq $openingMasked[$proseAt] -or -not $openingMasked[$proseAt].Trim())) { $proseAt++ }
            if ($proseAt -lt $opening.Count -and $openingMasked[$proseAt] -notmatch '^\s*(?:[-*+]\s|\d+[.)]\s|\||#|>|<)') { $opening[$proseAt] = "**Current focus** $($opening[$proseAt].TrimStart())" }
            $head.AddRange([string[]] @(@($opening) + @('')))
        }

        if ($text) { $head.AddRange([string[]] @($text, '')) }

        if ($head.Count -gt 0) {
            $progress = & $make 'Progress'
            $at = 1
            while ($at -lt $progress.Lines.Count -and -not $progress.Lines[$at].Trim()) { $at++ }
            $progress.Lines.RemoveRange(1, $at - 1)
            $progress.Lines.InsertRange(1, [string[]] (@('') + @($head)))
            $preamble.RemoveRange($part.Title.Index + 1, $preamble.Count - $part.Title.Index - 1)
            $preamble.Add('')
            $Context.Change.Add("line $($blocks[0].Index + 1): $(if ($isNavigation) { 'the navigation line and ' })the opening as Progress's first line and Current focus")
        }
    }

    # Progress's tables, and the sections the rows go to, made where the progress table was there to give them.
    if ($table -or $rows['Blocked'].Count -gt 0) { $progress = & $make 'Progress' }
    foreach ($title in $script:ProgressTable) {
        if ($progress) { Add-RoadmapRow -Lines $progress.Lines -Title $title -Level 3 -Row ([string[]] $rows[$title]) -Make:([bool] $table) }
    }

    foreach ($title in 'On dev', 'Outstanding work') {
        if ($table -or $rows[$title].Count -gt 0) { Add-RoadmapRow -Lines (& $make $title).Lines -Title $title -Level 2 -Row ([string[]] $rows[$title]) -Make }
    }

    # The work becomes Work details, each block under its anchor, and a row's proposal its block's References.
    $work = & $find 'The work'
    if ($work) {
        $existing = & $find 'Work details'
        if ($existing) {
            $existing.Lines.AddRange([string[]] (@('') + @($work.Lines | Select-Object -Skip 1)))
            $null = $sections.Remove($work)
        }
        else {
            $work.Title = 'Work details'
            $work.Lines[0] = '## Work details'
        }
        $Context.Change.Add("line $($work.Index + 1): The work as Work details")
    }

    $workDetails = & $find 'Work details'
    if (-not $workDetails -and $references.Count -gt 0) { $workDetails = & $make 'Work details' }

    if ($workDetails) {
        foreach ($reference in $references) {
            $headingAt = [array]::FindIndex([string[]] $workDetails.Lines, [Predicate[string]] { param($text) $text -cmatch "^###\s+$($reference.Number)\.\s" })
            $body = @(@(if ($reference.Text) { $reference.Text }) + @(if ($reference.Proposal) { "**References** $($reference.Proposal)" }))
            if ($reference.Proposal.Trim() -cmatch $script:UnknownCellPattern) {
                & $note "**References** $($reference.Proposal)" "docs/roadmap.md:{line}'s Work details block of item $($reference.Number) gives its proposal as Unknown, for the session to settle"
            }

            if ($headingAt -ge 0) {
                $end = $headingAt + 1
                while ($end -lt $workDetails.Lines.Count -and $workDetails.Lines[$end] -notmatch '^#{1,3}\s' -and $workDetails.Lines[$end] -notmatch $script:IdsAlonePattern) { $end++ }
                while ($end -gt $headingAt + 1 -and -not $workDetails.Lines[$end - 1].Trim()) { $end-- }
                $workDetails.Lines.InsertRange($end, [string[]] (@(foreach ($paragraph in $body) { '', $paragraph })))
            }
            else {
                # A None that is the section's whole content goes, since the section now holds a block.
                $content = @(for ($at = 1; $at -lt $workDetails.Lines.Count; $at++) { if ($workDetails.Lines[$at].Trim()) { $at } })
                if ($content.Count -eq 1 -and $workDetails.Lines[$content[0]] -match $script:NonePattern) { $workDetails.Lines.RemoveAt($content[0]) }
                while ($workDetails.Lines.Count -gt 1 -and -not $workDetails.Lines[$workDetails.Lines.Count - 1].Trim()) { $workDetails.Lines.RemoveAt($workDetails.Lines.Count - 1) }
                $title = & $labelsOf $reference.Work
                $workDetails.Lines.AddRange([string[]] (@('', "### $($reference.Number). $title") + @(foreach ($paragraph in $body) { '', $paragraph })))
            }

            $Context.Change.Add("line $($workDetails.Index + 1): $(if ($reference.Proposal) { "the proposal of row $($reference.Number) as its Work details' References" } else { "what closes gap $($reference.Number) in its Work details" })")
        }

        # Each block opens with its anchor.
        for ($at = 1; $at -lt $workDetails.Lines.Count; $at++) {
            if ($workDetails.Lines[$at] -cnotmatch '^###\s+(?<number>\d+)\.\s') { continue }
            $number = $Matches['number']
            $before = $at - 1
            while ($before -gt 0 -and -not $workDetails.Lines[$before].Trim()) { $before-- }
            if ($workDetails.Lines[$before] -cmatch "<a\s+id=`"work-$number`"") { continue }
            $workDetails.Lines.InsertRange($at, [string[]] @("<a id=`"work-$number`"></a>", ''))
            if ($at -gt 0 -and $workDetails.Lines[$at - 1].Trim()) { $workDetails.Lines.Insert($at, ''); $at++ }
            $at += 2
            $Context.Change.Add("line $($workDetails.Index + 1): the anchor of block $number in Work details")
        }

    }

    # Needs a decision's and Deferred's columns take the template's names.
    foreach ($rename in @(@('Needs a decision', 'What it affects', 'Affects'), @('Deferred', 'Reconsider when', 'Revisit when'))) {
        $section = & $find $rename[0]
        if (-not $section) { continue }

        for ($at = 0; $at + 1 -lt $section.Lines.Count; $at++) {
            if ($section.Lines[$at].Trim().StartsWith('|') -and $section.Lines[$at + 1] -match $script:TableSeparatorPattern -and (Split-TableRow -Row $section.Lines[$at]) -ccontains $rename[1]) {
                $section.Lines[$at] = $section.Lines[$at] -creplace "(?<=\|)\s*$([regex]::Escape($rename[1]))\s*(?=\|)", " $($rename[2]) "
                $Context.Change.Add("line $($section.Index + $at + 1): $($rename[0])'s column $($rename[1]) as $($rename[2])")
            }
        }
    }

    # Proposed's ideas become its table's rows, where each is written - **<idea>** — <text>.
    $proposed = & $find 'Proposed'
    if ($proposed) {
        $items = @(Get-RoadmapItem -Line ([string[]] $proposed.Lines) | Where-Object Kind -CEQ 'item')
        $parsed = @(foreach ($item in $items) {
                $joined = (@($item.Text | ForEach-Object { $_.Trim() }) -join ' ') -creplace '^[-*+]\s+', ''
                if ($joined -cmatch '^\*\*(?<idea>(?:(?!\*\*).)+)\*\*\s+—\s+(?<text>\S.*)$') { Join-TableRow -Cell @(($Matches['idea'] -replace '(?<!\\)\|', '\|'), ($Matches['text'] -replace '(?<!\\)\|', '\|')) }
            })
        $isRun = $items.Count -gt 0 -and @(for ($at = $items[0].At; $at -lt $items[-1].End; $at++) { if ($proposed.Lines[$at].Trim() -and -not @($items | Where-Object { $at -ge $_.At -and $at -lt $_.End })) { $at } }).Count -eq 0

        if ($items.Count -gt 0 -and $parsed.Count -eq $items.Count -and $isRun) {
            $proposed.Lines.RemoveRange($items[0].At, $items[-1].End - $items[0].At)
            $proposed.Lines.InsertRange($items[0].At, [string[]] (@(Get-TableHeader -Column $script:RoadmapTable['Proposed']) + $parsed))
            $Context.Change.Add("line $($proposed.Index + $items[0].At + 1): Proposed's ideas as its table's rows")
        }
        elseif ($items.Count -gt 0) {
            & $note $proposed.Lines[0] "docs/roadmap.md:{line}'s Proposed keeps its list, since an idea isn't written - **<idea>** — <text> or the list is broken by other text, for the session to write as the table's rows"
        }
    }

    # A rejected proposal that links a decision goes, since the decision record keeps it; one that links none stays.
    $rejected = & $find 'Rejected proposals'
    if ($rejected) {
        $items = @(Get-RoadmapItem -Line ([string[]] $rejected.Lines) -DecisionAnchor (Get-DecisionAnchor -Record $Context.Record))
        foreach ($item in @($items | Where-Object LinksDecision) | Sort-Object At -Descending) { $rejected.Lines.RemoveRange($item.At, $item.End - $item.At) }
        $rest = @(Get-RoadmapItem -Line ([string[]] $rejected.Lines))
        $rejectedMasked = Get-MaskedProseLine -Line ([string[]] $rejected.Lines)
        $text = @($rejectedMasked | Select-Object -Skip 1 | Where-Object { $null -ne $_ -and $_.Trim() -and $_ -notmatch $script:NonePattern -and $_ -notmatch $script:TableSeparatorPattern })

        if ($rest.Count -eq 0 -and @($text | Where-Object { -not $_.Trim().StartsWith('|') }).Count -eq 0) {
            $null = $sections.Remove($rejected)
            $Context.Change.Add("line $($rejected.Index + 1): Rejected proposals removed, since the decision record keeps each")
        }
        else {
            foreach ($item in $rest) { & $note $item.Text[0] "docs/roadmap.md:{line} keeps a rejected proposal that links no decision, for the session to record in the decision record" }
            if ($rest.Count -eq 0) { & $note $rejected.Lines[0] "docs/roadmap.md:{line} keeps Rejected proposals, whose text lists no proposal, for the session to settle" }
            if ($items.Count -ne $rest.Count) { $Context.Change.Add("line $($rejected.Index + 1): each rejected proposal that links a decision removed") }
        }
    }

    # Each empty section and table reads *None.*.
    foreach ($section in $sections | Where-Object { $_.Title -cin $script:RoadmapSection }) {
        $sectionMasked = Get-MaskedProseLine -Line ([string[]] $section.Lines)
        for ($at = 1; $at -lt $section.Lines.Count; $at++) {
            if ($null -ne $sectionMasked[$at] -and $sectionMasked[$at] -match $script:NonePattern -and $section.Lines[$at].Trim() -cne '*None.*') {
                $section.Lines[$at] = '*None.*'
                $Context.Change.Add("line $($section.Index + $at + 1): *None.* in the template's form")
            }
        }
    }

    # The sections in the template's order, then the project's own in theirs.
    $ordered = @(@($script:RoadmapSection | ForEach-Object { & $find $_ } | Where-Object { $_ }) + @($sections | Where-Object { $_.Title -cnotin $script:RoadmapSection }))
    if ((@($ordered | ForEach-Object { $_.Title }) -join "`n") -cne (@($sections | ForEach-Object { $_.Title }) -join "`n")) {
        $Context.Change.Add("line $($ordered[0].Index + 1): the sections in the template's order")
    }

    $output = [System.Collections.Generic.List[string]]::new()

    if ($Context.Change.Count -eq $changes) {
        $output.AddRange($Line)
    }
    else {
        $parts = @(, $preamble) + @($ordered | ForEach-Object { , $_.Lines })
        for ($index = 0; $index -lt $parts.Count; $index++) {
            $lines = [System.Collections.Generic.List[string]]::new([string[]] @($parts[$index]))
            while ($lines.Count -gt 0 -and -not $lines[$lines.Count - 1].Trim()) { $lines.RemoveAt($lines.Count - 1) }
            if ($lines.Count -eq 0) { continue }
            if ($output.Count -gt 0) { $output.Add('') }
            $output.AddRange($lines)
        }
        if ($Line.Count -gt 0 -and $Line[-1] -ceq '') { $output.Add('') }
    }

    # Each note marks the first line it names that no other note marks.
    foreach ($entry in $notes) {
        for ($at = 0; $at -lt $output.Count; $at++) {
            if ($output[$at] -ceq $entry.Text) { $output[$at] = Add-RecordNote -Context $Context -Line $output[$at] -Note $entry.Note; break }
        }
    }

    , [string[]] $output
}

# A README in its template's form, as far as its lines can be rewritten without a reader: its Project section's
# navigation line. Its sections are its session's.
function ConvertTo-ReadmeForm {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line, [Parameter(Mandatory)] [object] $Context)

    Update-NavigationLine -Name 'README.md' -Line $Line -Default $script:NavigationDefault['README.md'] -Change $Context.Change
}

# The conversion of each of the five records, by its name.
$script:RecordRewrite = [ordered]@{
    'README.md'         = { param($Line, $Context) ConvertTo-ReadmeForm -Line $Line -Context $Context }
    'CHANGELOG.md'      = { param($Line, $Context) ConvertTo-ChangelogForm -Line $Line -Context $Context }
    'docs/decisions.md' = { param($Line, $Context) ConvertTo-DecisionForm -Line $Line -Context $Context }
    'docs/requests.md'  = { param($Line, $Context) ConvertTo-RequestForm -Line $Line -Context $Context }
    'docs/roadmap.md'   = { param($Line, $Context) ConvertTo-RoadmapForm -Line $Line -Context $Context }
}

# The words of each part of one of the five records a conversion keeps, layout and labels aside: its preamble past its
# navigation line, and each second-level section, with its title. A field's name, a decision's status labels, a
# request's number prefix, a Kind's area the index gives, a changelog's date form, a changelog entry's Work section,
# which Compare-RoadmapWord compares with the roadmap's released rows, and the lines of ids alone are left out, so a
# conversion that keeps every word gives the same. The roadmap's words are Get-RoadmapWord's, since its conversion
# moves them between its sections.
function Get-RecordUnitWord {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $units = @(Split-RecordLine -Line $Line)
    Get-SectionAnchor -Unit $units
    $areas = if ($Name -ceq 'docs/decisions.md') { Get-IndexArea -Unit $units } else { @{} }
    $rename = if ($Name -ceq 'docs/requests.md') { $script:RequestFieldRename } else { [ordered]@{} + $script:DecisionFieldRename + @{ 'Kind' = 'Kind' } }
    $months = [cultureinfo]::InvariantCulture.DateTimeFormat

    foreach ($unit in $units) {
        $lines = [System.Collections.Generic.List[string]]::new()
        $lines.AddRange([string[]] @($unit.Lines | Where-Object { $_ -notmatch $script:IdsAlonePattern }))
        $title = $unit.Title

        # The navigation line, the first block after the title or a README's Project heading, is the template's.
        if ((-not $unit.Title -and $Name -cne 'README.md') -or ($Name -ceq 'README.md' -and $unit.Title -ceq 'Project')) {
            $at = if ($unit.Title) { 1 } else { [Math]::Max(0, [array]::FindIndex([string[]] $lines, [Predicate[string]] { param($text) $text -match '^#\s' }) + 1) }
            while ($at -lt $lines.Count -and -not $lines[$at].Trim()) { $at++ }
            $end = $at
            while ($end -lt $lines.Count -and $lines[$end].Trim()) { $end++ }

            $block = (@($lines | Select-Object -Skip $at -First ($end - $at)) | ForEach-Object { $_.Trim() }) -join ' '

            # The line's links and labels are the template's, and any text it gives among them stays the record's.
            if ($end -gt $at -and (Test-NavigationLine -Text $block)) {
                $lines.RemoveRange($at, $end - $at)
                $lines.Insert($at, (@(Read-NavigationLine -Text $block | Where-Object Kind -CEQ 'text' | ForEach-Object { $_.Text }) -join ' '))
            }
        }

        if ($Name -ceq 'docs/requests.md') {
            $title = $title -replace '^(?:R0*|0+)?(?<number>\d+)\s*(?:\.|·)\s+', '${number} '
            if ($lines.Count -gt 0) { $lines[0] = $lines[0] -replace '^##\s+(?:R0*|0+)?(?<number>\d+)\s*(?:\.|·)\s+', '## ${number} ' }
        }

        if ($Name -cin 'docs/decisions.md' -and $unit.Title -and $unit.Title -cnotin 'Index', 'Decisions by area') {
            # The status block: its labels aside.
            $at = 1
            while ($at -lt $lines.Count -and -not $lines[$at].Trim()) { $at++ }

            # The block is read as one line, since a date can wrap across two.
            if ($at -lt $lines.Count -and $lines[$at].TrimStart().StartsWith('*')) {
                $end = $at
                while ($end -lt $lines.Count -and $lines[$end].Trim()) { $end++ }
                $block = (@($lines | Select-Object -Skip $at -First ($end - $at)) | ForEach-Object { $_.Trim() }) -join ' '
                $lines.RemoveRange($at, $end - $at)
                $block = $block -creplace 'Original decision-maker unrecorded', $script:UnrecordedDecisionMaker
                $lines.Insert($at, ($block -creplace '\b(?:Decided|Accepted|approving)\b', ''))
            }

            $entryAreas = @(foreach ($anchor in $unit.Anchors) { if ($areas.ContainsKey($anchor)) { $areas[$anchor] } })
        }

        if ($Name -cin 'docs/decisions.md', 'docs/requests.md') {
            for ($index = 0; $index -lt $lines.Count; $index++) {
                if ($lines[$index] -cnotmatch $script:FieldItemPattern) { continue }

                $label = Read-FieldLabel -Label $Matches['label'].Trim() -Rename $rename
                if (-not $label) { continue }

                $after = $Matches['after']

                # A Kind's area the index gives is left out, the word alone, so every other word and link target counts.
                if ($label.Name -ceq 'Kind' -and $Name -ceq 'docs/decisions.md') {
                    foreach ($area in $entryAreas | Where-Object { $_ } | Sort-Object Length -Descending) {
                        $pattern = "^(?i)\s*[*_``]*$([regex]::Escape($area))[*_``]*(?=\s*(?:[.,;:]|$))"
                        if ($after -match $pattern) { $after = $after -replace $pattern, ''; break }
                    }
                }

                $lines[$index] = "$($label.Qualifier) $after"
            }
        }

        if ($Name -ceq 'CHANGELOG.md') {
            # A Work section's heading is read first, since reading the entry's Work table costs more than its words.
            if (@($lines | Where-Object { $_ -match '^###\s+Work\s*$' }).Count -gt 0) {
                $work = Read-ChangelogWorkSection -Line ([string[]] $lines)
                foreach ($entry in @($work.Values | Where-Object { $_.WorkAt -ge 0 })) { $lines.RemoveRange($entry.WorkAt, $entry.WorkEnd - $entry.WorkAt) }
            }

            for ($index = 0; $index -lt $lines.Count; $index++) {
                if ($lines[$index].Trim() -cmatch '^\*(?<year>\d{4})-(?<month>\d{2})-(?<day>\d{2})\*$') {
                    $lines[$index] = "*$($months.GetMonthName([int] $Matches['month'])) $([int] $Matches['day']), $($Matches['year'])*"
                }
            }
        }

        [pscustomobject]@{ Title = $title; Words = @(Get-RecordWord -Text ($lines -join "`n")) }
    }
}

# The parts of one of the five records whose words a conversion would change, each with its title and the words it would lose
# and gain, from the record's lines before and after it. Each word the conversion capitalized, as it opened a sentence,
# counts once as it was, in the part whose title it names.
function Compare-RecordWord {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Before,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $After,
        [AllowEmptyCollection()] [object[]] $Capitalized = @()
    )

    $old = @(Get-RecordUnitWord -Name $Name -Line $Before)
    $new = @(Get-RecordUnitWord -Name $Name -Line $After)

    if ($old.Count -ne $new.Count) {
        [pscustomobject]@{ Title = "its $($old.Count - 1) sections, which would become $($new.Count - 1)"; Lost = @(); Gained = @() }
        return
    }

    for ($index = 0; $index -lt $old.Count; $index++) {
        $lost = [System.Collections.Generic.List[string]]::new()
        $gained = [System.Collections.Generic.List[string]]::new()
        $counts = [System.Collections.Generic.Dictionary[string, int]]::new([System.StringComparer]::Ordinal)

        $newWords = [System.Collections.Generic.List[string]]::new()
        foreach ($word in $new[$index].Words) { $newWords.Add($word) }

        foreach ($capital in $Capitalized | Where-Object { $_.Title -ceq $new[$index].Title }) {
            $at = $newWords.IndexOf($capital.To)
            if ($at -ge 0) { $newWords[$at] = $capital.From }
        }

        # A word is named as the record first writes it.
        $spelling = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
        foreach ($key in $old[$index].Words) { if (-not $spelling.ContainsKey($key)) { $spelling[$key] = $key }; $counts[$key] = 1 + $(if ($counts.ContainsKey($key)) { $counts[$key] } else { 0 }) }
        foreach ($key in $newWords) { if (-not $spelling.ContainsKey($key)) { $spelling[$key] = $key }; $counts[$key] = $(if ($counts.ContainsKey($key)) { $counts[$key] } else { 0 }) - 1 }

        foreach ($pair in $counts.GetEnumerator()) {
            if ($pair.Value -gt 0) { $lost.Add($spelling[$pair.Key]) }
            elseif ($pair.Value -lt 0) { $gained.Add($spelling[$pair.Key]) }
        }

        if ($lost.Count -gt 0 -or $gained.Count -gt 0 -or $old[$index].Title -cne $new[$index].Title) {
            [pscustomobject]@{ Title = $(if ($old[$index].Title) { $old[$index].Title } else { 'its opening' }); Lost = @($lost); Gained = @($gained) }
        }
    }

    # Every explicit id stays, so each link to one still resolves.
    $ids = { param($lines) @(foreach ($text in $lines) { foreach ($match in [regex]::Matches($text, '<a\s+(?:id|name)="([^"]+)"')) { $match.Groups[1].Value } }) }
    $kept = [System.Collections.Generic.HashSet[string]]::new([string[]] @(& $ids $After))

    foreach ($id in & $ids $Before | Where-Object { -not $kept.Contains($_) }) {
        [pscustomobject]@{ Title = "its id #$id"; Lost = @($id); Gained = @() }
    }
}

# A path within a repository, from the folder it's relative to: its segments resolved, '.' and '..' taken away, or
# nothing where it reaches past the root.
function Resolve-RepositoryPath {
    param([AllowEmptyString()] [string] $Folder, [Parameter(Mandatory)] [string] $Path)

    $segments = [System.Collections.Generic.List[string]]::new()
    foreach ($segment in @(($Folder -split '/') | Where-Object { $_ })) { $segments.Add($segment) }

    foreach ($segment in $Path -split '/') {
        if ($segment -ceq '..') {
            if ($segments.Count -eq 0) { return }
            $segments.RemoveAt($segments.Count - 1)
        }
        elseif ($segment -and $segment -cne '.') {
            $segments.Add($segment)
        }
    }

    $segments -join '/'
}

# The relative path from a folder within a repository to a path within it.
function Get-RepositoryRelativePath {
    param([AllowEmptyString()] [string] $Folder, [Parameter(Mandatory)] [string] $Path)

    $from = @(($Folder -split '/') | Where-Object { $_ })
    $to = @(($Path -split '/') | Where-Object { $_ })
    $common = 0
    while ($common -lt $from.Count -and $common -lt $to.Count - 1 -and $from[$common] -ceq $to[$common]) { $common++ }

    ((@('..') * ($from.Count - $common)) + @($to | Select-Object -Skip $common)) -join '/'
}

# A document's lines with each link to a record that moves, or to a folder that moves whole or a path within it,
# pointed at its new path, its anchor and query kept, and each relative link of a document that moves itself pointed
# from its new folder where it no longer reaches its path. A link is rewritten where it's relative, from the document's
# folder or from the root as /<path>, or where it addresses the repository on GitHub at a branch. A link at a release's
# tag, v<version>, keeps the path the tag holds, but at the release being made, which -Release or the root's VERSION
# names, and so does one at a commit. A link in code is text. Gives the lines, each rewrite as line <number>: <target> to
# <target>, each line that names a moved record's old path or a retired folder outside a link's target, or links the
# folder, with the path it names, once to a line and a path, and each line whose link into the repository keeps a
# moved record's old path at a tag or a commit, with the path and the ref.
function Update-MovedRecordLink {
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line,
        [Parameter(Mandatory)] [string] $From,
        [Parameter(Mandatory)] [string] $To,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Move,
        [AllowEmptyCollection()] [string[]] $Folder = @(),
        [System.Collections.IDictionary] $MovedFolder = @{},
        [AllowEmptyString()] [string] $Repository = '',
        [AllowEmptyString()] [string] $Release = ''
    )

    $fromFolder = if ($From.Contains('/')) { $From.Substring(0, $From.LastIndexOf('/')) } else { '' }
    $toFolder = if ($To.Contains('/')) { $To.Substring(0, $To.LastIndexOf('/')) } else { '' }
    $lines = [string[]] @($Line)
    $rewrites = [System.Collections.Generic.List[string]]::new()
    $mentions = [System.Collections.Generic.List[object]]::new()
    $named = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $kept = [System.Collections.Generic.List[object]]::new()
    $prose = [System.Collections.Generic.HashSet[int]]::new([int[]] @(Get-ProseLineIndex -Line $lines))
    $mentionPattern = "(?<![\w.-])(?<path>$(@(@($Move.Keys) + @($Folder) | Sort-Object Length -Descending | ForEach-Object { [regex]::Escape($_) }) -join '|'))(?![\w-])"

    # The path a moved folder's path, or a path within it, now has, or nothing.
    $folderMove = {
        param([string] $path)

        foreach ($old in $MovedFolder.Keys) {
            if ($path -ceq $old) { return $MovedFolder[$old] }
            if ($path.StartsWith("$old/", [System.StringComparison]::Ordinal)) { return $MovedFolder[$old] + $path.Substring($old.Length) }
        }
    }

    # The folder of those given a relative link, or one into the repository at a branch, points at, or nothing.
    $folderOf = {
        param([string] $target)

        if ($Folder.Count -eq 0) { return }
        $own = [regex]::Match($target, $script:RepositoryLinkPattern, 'IgnoreCase')

        if ($own.Success) {
            if (-not $Repository -or $own.Groups['repository'].Value -ine $Repository -or (& $isFixed $own.Groups['ref'].Value)) { return }
            $ownPath = [uri]::UnescapeDataString($own.Groups['path'].Value).TrimEnd('/')
            return $Folder | Where-Object { $ownPath -ceq $_ } | Select-Object -First 1
        }

        if ($target -match '^[a-z][a-z0-9+.-]*:' -or $target.StartsWith('#') -or $target.StartsWith('//')) { return }
        $path = ($target -split '[?#]', 2)[0]
        if (-not $path) { return }

        $resolved = Resolve-RepositoryPath -Folder $(if ($path.StartsWith('/')) { '' } else { $fromFolder }) -Path $path
        if (-not $resolved) { return }

        $decoded = [uri]::UnescapeDataString($resolved).TrimEnd('/')
        $Folder | Where-Object { $decoded -ceq $_ } | Select-Object -First 1
    }

    # A ref that holds the path it was given: a release's tag other than the one being made, or a commit.
    $isFixed = { param([string] $ref) ($ref -cmatch '^v\d' -and $ref -cne $Release) -or $ref -cmatch '^[0-9a-f]{7,40}$' }

    # The moved record's old path and the ref a link into the repository keeps it at, or nothing.
    $keptAt = {
        param([string] $target)

        $own = [regex]::Match($target, $script:RepositoryLinkPattern, 'IgnoreCase')
        if (-not $own.Success -or -not $Repository -or $own.Groups['repository'].Value -ine $Repository) { return }

        $path = [uri]::UnescapeDataString($own.Groups['path'].Value)
        if ((& $isFixed $own.Groups['ref'].Value) -and $Move.Contains($path)) { [pscustomobject]@{ Path = $path; Ref = $own.Groups['ref'].Value } }
    }

    # The target a link gives, rewritten, or the same where nothing moves for it.
    $rewrite = {
        param([string] $target)

        $own = [regex]::Match($target, $script:RepositoryLinkPattern, 'IgnoreCase')

        if ($own.Success) {
            $path = $own.Groups['path']

            $ownPath = [uri]::UnescapeDataString($path.Value)
            $ownTo = if ($Move.Contains($ownPath)) { $Move[$ownPath] } else { & $folderMove $ownPath.TrimEnd('/') }

            if (-not $Repository -or $own.Groups['repository'].Value -ine $Repository -or (& $isFixed $own.Groups['ref'].Value) -or -not $ownTo) {
                return $target
            }

            if ($ownPath.EndsWith('/') -and -not $ownTo.EndsWith('/')) { $ownTo += '/' }
            return $target.Substring(0, $path.Index) + $ownTo + $target.Substring($path.Index + $path.Length)
        }

        if ($target -match '^[a-z][a-z0-9+.-]*:' -or $target.StartsWith('#') -or $target.StartsWith('//')) {
            return $target
        }

        $parts = [regex]::Match($target, '^(?<path>[^?#]*)(?<rest>.*)$')
        $path = $parts.Groups['path'].Value
        if (-not $path) { return $target }

        $isRooted = $path.StartsWith('/')
        $resolved = Resolve-RepositoryPath -Folder $(if ($isRooted) { '' } else { $fromFolder }) -Path $path
        if ($null -eq $resolved -or -not $resolved) { return $target }

        $decoded = [uri]::UnescapeDataString($resolved)
        $isMoved = $Move.Contains($decoded)
        $folderTo = if (-not $isMoved) { & $folderMove $decoded.TrimEnd('/') }
        if (-not $isMoved -and -not $folderTo -and ($isRooted -or $From -ceq $To)) { return $target }

        $final = if ($isMoved) { $Move[$decoded] } elseif ($folderTo) { $folderTo } else { $resolved }

        # A relative link that reaches the same path from where its document now is stays as it's written.
        if (-not $isRooted -and $From -cne $To) {
            $reached = Resolve-RepositoryPath -Folder $toFolder -Path $path
            if ($reached -and [uri]::UnescapeDataString($reached).TrimEnd('/') -ceq [uri]::UnescapeDataString($final).TrimEnd('/')) { return $target }
        }

        $written = if ($isRooted) { "/$final" } else { Get-RepositoryRelativePath -Folder $toFolder -Path $final }
        if ($path.EndsWith('/') -and -not $written.EndsWith('/')) { $written += '/' }
        $written + $parts.Groups['rest'].Value
    }

    # A target in angle brackets is read, and rewritten, within them.
    $targetPattern = '(?<=\]\(<)(?<target>[^<>\n]+)(?=>)|(?<=\]\()(?<target>[^)\s<][^)\s]*)|' +
    '(?<=^ {0,3}\[[^\]\n]+\]:[ \t]*<)(?<target>[^\s<>]+)(?=>)|(?<=^ {0,3}\[[^\]\n]+\]:[ \t]*)(?<target>[^\s<>][^\s>]*)|' + $script:HtmlLinkPattern

    for ($index = 0; $index -lt $lines.Count; $index++) {
        $text = $lines[$index]
        $spans = @()

        if ($prose.Contains($index)) {
            # A link in inline code is text, so it's read from the line with each code span blanked.
            $masked = [regex]::Replace($text, $script:CodeSpanPattern, { param($match) ' ' * $match.Length })
            $spans = @([regex]::Matches($masked, $targetPattern, 'IgnoreCase') | ForEach-Object { $_.Groups['target'] } | Where-Object Success | Sort-Object Index -Descending)
        }

        $outside = $text
        $lineRewrites = [System.Collections.Generic.List[string]]::new()

        foreach ($span in $spans) {
            $old = $text.Substring($span.Index, $span.Length)
            $decodedOld = if ($old.Contains('&')) { [System.Net.WebUtility]::HtmlDecode($old) } else { $old }
            $new = & $rewrite $decodedOld
            $at = & $keptAt $decodedOld
            if ($at) { $kept.Add([pscustomobject]@{ Line = $index + 1; Path = $at.Path; Ref = $at.Ref }) }
            $linkedFolder = & $folderOf $decodedOld
            if ($linkedFolder -and $named.Add("$($index + 1) $linkedFolder")) { $mentions.Add([pscustomobject]@{ Line = $index + 1; Path = $linkedFolder }) }

            if (-not [string]::Equals($new, $decodedOld, [System.StringComparison]::Ordinal)) {
                $text = $text.Substring(0, $span.Index) + $new + $text.Substring($span.Index + $span.Length)
                $lineRewrites.Insert(0, "line $($index + 1): $old to $new")
            }

            $outside = $outside.Substring(0, $span.Index) + (' ' * $span.Length) + $outside.Substring($span.Index + $span.Length)
        }

        $lines[$index] = $text
        $rewrites.AddRange($lineRewrites)

        foreach ($match in [regex]::Matches($outside, $mentionPattern)) {
            if ($named.Add("$($index + 1) $($match.Groups['path'].Value)")) { $mentions.Add([pscustomobject]@{ Line = $index + 1; Path = $match.Groups['path'].Value }) }
        }
    }

    [pscustomobject]@{ Lines = $lines; Rewrites = @($rewrites); Mentions = @($mentions); Kept = @($kept) }
}

# A document's text, read strictly as UTF-8: its lines, its line ending and whether it opens with a byte order mark, or
# the number of its first line that isn't UTF-8.
function Read-StrictUtf8Document {
    param([Parameter(Mandatory)] [string] $Path)

    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $hasMark = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $start = if ($hasMark) { 3 } else { 0 }

    # Bytes that aren't UTF-8 decode to different text under two replacements, and valid text decodes the same.
    $decoding = [System.Text.Encoding]::GetEncoding('utf-8', [System.Text.EncoderFallback]::ReplacementFallback, [System.Text.DecoderReplacementFallback]::new([string] [char] 1))
    $otherDecoding = [System.Text.Encoding]::GetEncoding('utf-8', [System.Text.EncoderFallback]::ReplacementFallback, [System.Text.DecoderReplacementFallback]::new([string] [char] 2))
    $text = $decoding.GetString($bytes, $start, $bytes.Length - $start)
    $other = $otherDecoding.GetString($bytes, $start, $bytes.Length - $start)

    if (-not [string]::Equals($text, $other, [System.StringComparison]::Ordinal)) {
        $at = 0
        while ([int] $text[$at] -eq [int] $other[$at]) { $at++ }
        return [pscustomobject]@{ Path = $Path; BadLine = 1 + @([regex]::Matches($text.Substring(0, $at), "`n")).Count }
    }

    [pscustomobject]@{ Path = $Path; BadLine = 0; HasMark = $hasMark; Newline = $(if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }); Lines = [string[]] ($text -split '\r?\n') }
}

# Writes a document's lines as UTF-8, with the line ending and the byte order mark it was read with.
function Write-Utf8Document {
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line, [Parameter(Mandatory)] [string] $Newline, [bool] $HasMark)

    $content = [System.Text.UTF8Encoding]::new($false).GetBytes(($Line -join $Newline))
    $bytes = if ($HasMark) { [byte[]] (@(0xEF, 0xBB, 0xBF) + $content) } else { $content }
    $folder = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { $null = New-Item -ItemType Directory -Path $folder -Confirm:$false }
    [System.IO.File]::WriteAllBytes($Path, $bytes)
}

function Convert-RecordForm {
    <#
    .SYNOPSIS
    Converts a repository's five records to the form their templates give them, and moves its proposals to
    docs/proposals, as far as a script can without losing a word, and returns the editorial worklist: what's left for
    the project's session.

    .DESCRIPTION
    Reads README.md, CHANGELOG.md, docs/decisions.md, docs/requests.md and docs/roadmap.md under the root, those it
    holds, and rewrites the mechanical part of each, layout and labels alone, as the record form design sets out:

    - the decision record and the record of requests, kept as DECISIONS.md and REQUESTS.md at the root, move to
      docs/decisions.md and docs/requests.md. Every link to either in the repository's documents points there, its
      anchor kept: a relative link, from any folder or from the root as /<path>, and one into the repository's
      address on GitHub at a branch or at the release being made, which -Release or the root's VERSION names. A link
      at another release's tag or at a commit stays, since the ref holds the old path, and is on the worklist. A link
      in code stays too, and the moved records' own links point from docs. Each mention of an old path outside a link's
      target, a link's text among them, is on the worklist, in a document and in every other text file git doesn't
      ignore, which stays as it is; a file holding a NUL is binary and left out. A record the root holds at both paths
      is refused, naming both, and neither is written. Each move and each rewrite of the links to it is confirmed
      before anything is written, and one declined, as at -Confirm, leaves every file as it is.
    - each proposal in docs/accepted moves to docs/proposals, and each in docs/rejected to docs/proposals/rejected,
      whole: a file, or its own folder with every file in it, since the documentation structure keeps every proposal
      in docs/proposals. The links to each, to a path within its folder and its own, are rewritten as a record's are,
      and its mentions named the same way. A proposal stays where it is, with every file, on the worklist, where its
      new path holds a file or a folder already, where another moves to or into its path, or where one of its
      documents isn't UTF-8. Each link to a retired folder itself, and each mention of one, is on the worklist, even
      where nothing moves. A folder the moves empty is removed.
    - each record's navigation line, the template's segments in order, then the record's own links, the decision
      record's link to the roadmap's rejected proposals left out. A record whose first block under its title is text
      gets the template's line before it.
    - a decision's status line, <date>, by <who>, with an approval it links, written <date> · Decided by <who> ·
      Accepted · <force>, the approval's link as Applies to; <date>, by <who> or <date>. Decided by <who> written
      <date> · Decided by <who> · <force>, its outcome and its state where it gives them; a line that says Original
      decision-maker unrecorded written <date> · Decision-maker not recorded · <force>, the same way, what it says of
      the release that introduced the entry and of a confirmation opening its Review. A line whose decision-maker or
      confirmation runs past a sentence's end into another sentence, outside a link's text, an outcome the line doesn't
      give and a supersession's date it doesn't give stay for the session, on the worklist. Decided becomes
      Decision, Turned down and Declined Alternatives, each field written - **<Field>:**, and in the template's order
      where the entry holds fields alone, each field the root's dev-workflows.json declares after them, kept as it
      is; a Kind the index gives is removed, and its qualifier kept as the entry writes it.
    - a request's heading R11. or R011 · numbered 11., its old anchor kept as an explicit id; Needed becomes Need,
      Done when Acceptance, Answer Answered in and Producer's record Related record, each written - **<Field>** —,
      in the template's order. Asked by, which names who asked, stays a field of its own for the session, and each
      field the template has no place for is written - **<Label>** — with its label kept.
    - in both records, a list of fields as tight or loose as it was: where no field moves, each keeps the blank lines
      after it, a field taken from the status line follows a blank line in a loose list, and a Kind removed leaves its
      neighbors as far apart as they were; where a field moves, a loose list's fields are one blank line apart. A Kind
      the index gives that holds more than its line, a line that continues it or a block after a blank line, stays for
      the session, on the worklist.
    - a changelog's date line written *Month D, YYYY*, and what a date line carries after its date moved to a
      paragraph after it; each change without a bold lead takes its opening clause, up to the first colon or full
      stop before a space or the line's end within twelve words, an abbreviation's aside, in bold, and one with
      neither stays for the session;
      an inline **Migration:** becomes its change's sub-item, - **Migration** — the steps.
    - the roadmap in the form it takes from 1.0.0-rc.7. Its navigation line becomes Progress's first line, the latest
      release as given, the version on dev and the project's own links, and its opening Current focus and the sentences
      after it, for the session to make one; the worklist names a release the line doesn't give. Each row of every
      progress table in Progress moves to the section its status gives: on dev to On dev; Designing, Awaiting
      approval, Implementing or Verifying to In progress, at that stage; Next to Next; Later to Outstanding work; one
      blocked to Blocked, paused at its stage, Next or Outstanding; and one of Unknown status to Blocked, paused at
      Unknown. A row's estimate goes, an on dev row's too, since the form keeps the measured time alone. Each cell the
      template adds stays empty for the session, and a row's comments within its line move with it, a comment outside
      its Work and its Proposal to its Work's end. A section the form gives that no row reaches holds *None.* alone.
      A row's proposal becomes the References of its Work details block, made where it has none, and its title, where
      it holds no link, links the block, which a link's label titles; the worklist names a proposal given as Unknown.
      The work becomes Work details, each block under its anchor, and a None that is the section's whole content goes
      once it holds a block. Each outstanding gap takes the next number past every number the roadmap's table rows
      and its blocks' headings give, outside code and comments, and the changelog's Work tables, one with a dependency
      under Blocked. Proposed's ideas become its table's rows; What it affects becomes Affects and Reconsider when
      Revisit when; each rejected proposal that links an entry of the repository's own decision record goes, and any
      other stays; and the sections take the template's order.
    - each released row moves to its release's changelog entry, as a Work section after the entry's categories:
      its number, its work without its link to the entry, its proposal and its model time, its links pointed from the
      root, in the order of their numbers, and the release's total row, as the roadmap gives it or the sum of its
      rows' measured times. A release's rows move together, or stay in the progress table for the session, on the
      worklist: where the changelog has no entry for it, where the entry has its Work table already, where the
      release has two total rows, or where a row's number is in a Work table already. A row that stands for the whole
      release moves as one of its Work table's rows; where other rows of the release sit beside it, whose time it may
      count, the table takes the total row the roadmap gives, or none, on the worklist. A row with no place in the
      form stays too, such as a total of
      several releases or a later row whose release the form has no place for. The roadmap and the changelog its rows
      move to are confirmed together, as at -Confirm, and where that is declined neither is written.

    It converts every record and compares its words before and after, layout and labels aside, part by part: its
    opening and each second-level section, before it writes any. The roadmap's words are compared whole, since its
    sections change: each word stays in the roadmap or reaches a Work table the changelog gains, but a removed
    rejected proposal's, and each word a Work table gains is one its release's rows give. Where a part's words would
    change, or an explicit id would go, it writes nothing of that record, and a roadmap it leaves keeps its released
    rows, so the changelog takes no Work table from it. A record that isn't UTF-8 is left as it is too. Once the others are
    written and the worklist returned, one error names each record it left. A converted record converts to itself,
    keeping its byte order mark and its line endings. A root that isn't a folder is refused, and one that holds none
    of the records is said to.

    It returns the worklist: each departure from the record form the converted records still hold, by record and
    line, in the documents check's own words, and each note on what the conversion did that the session reviews.
    Once the roadmap or the changelog is written, the documents check's problems and findings in each join it, those
    that name no line at the row or the Work details block of the item they name. Under -WhatIf they're left out,
    since the check reads the records as written, and the worklist says so for each record, to be listed by a run
    without -WhatIf or on a copy.
    Under -ErrorAction Stop, or an error preference of Stop, that error ends the command before an assignment takes
    the worklist, which comes through -OutVariable or the pipeline instead.

    .PARAMETER Path
    The repository's root.

    .PARAMETER Repository
    The repository the root's dev-workflows.json is read for, and whose address on GitHub the links that move with
    the records give, as owner/name, where the root's origin doesn't name it, as in a copy. The decision fields it
    declares are read from that file. Where a record moves and neither names the repository, a link into it on GitHub
    is neither rewritten nor named, and the command warns so.

    .PARAMETER Release
    The release being made, as its tag, such as v1.0.0-rc.7: the release the project's documents check is given. A
    link into the repository at that tag takes a moved document's new path, as one at a branch does. Empty, it's the
    one the root's VERSION names, and with neither, a link at every tag keeps the path the tag holds.

    .EXAMPLE
    Convert-RecordForm -Path . -WhatIf

    Lists each change, writes nothing, and returns the worklist as it would be, but for the documents check's
    problems in the roadmap and the changelog.

    .EXAMPLE
    $worklist = Convert-RecordForm -Path .
    $worklist | Group-Object Record

    Converts the records and groups what's left by record.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)] [string] $Path, [string] $Repository = '', [string] $Release = '')

    $rootPath = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path))

    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) {
        throw "Convert-RecordForm converts the records of a repository's root, and $rootPath isn't a folder"
    }

    $declared = Get-DeclaredDecisionField -RootPath $rootPath -Repository $Repository
    $files = [ordered]@{}
    $refusals = [System.Collections.Generic.List[string]]::new()
    $refusedRecord = [System.Collections.Generic.HashSet[string]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    $refuseUnreadable = { param($name, $read) $refusals.Add("Convert-RecordForm leaves $name as it is, since its line $($read.BadLine) isn't UTF-8"); $notes.Add("$name`:$($read.BadLine) is left as it is: the line isn't UTF-8") }

    # Each record kept at the root moves to docs, unless the root holds it at both paths.
    $move = [ordered]@{}
    $sources = @{}

    foreach ($old in $script:MovedRecord.Keys) {
        $moved = $script:MovedRecord[$old]

        if (-not (Test-Path -LiteralPath (Join-Path $rootPath $old) -PathType Leaf)) {
            continue
        }

        if (Test-Path -LiteralPath (Join-Path $rootPath $moved.Path)) {
            $refusals.Add("Convert-RecordForm leaves $old and $($moved.Path) as they are, since the root holds $($moved.Record) at both paths")
            $notes.Add("$old`:1 is left as it is: the root holds $($moved.Record) at $($moved.Path) too")
            $sources[$moved.Path] = $null
            continue
        }

        $read = Read-StrictUtf8Document -Path (Join-Path $rootPath $old)

        if ($read.BadLine) {
            & $refuseUnreadable $old $read
            $sources[$moved.Path] = $null
            continue
        }

        $move[$old] = $moved.Path
        $sources[$moved.Path] = $read
    }

    # Each proposal in docs/accepted moves to docs/proposals, and each in docs/rejected to docs/proposals/rejected, as
    # the structure from 1.0.0-rc.7 keeps every proposal.
    $describe = @{}
    foreach ($old in $move.Keys) { $describe[$old] = $script:MovedRecord[$old].Record }

    # A proposal moves whole: a file directly in the folder, or a folder of its own with every file in it. One whose new
    # path holds a file or a folder already, or that another proposal moves to or into, stays, with every file of it.
    $retiredFound = @($script:RetiredFolder.Keys | Where-Object { Test-Path -LiteralPath (Join-Path $rootPath $_) -PathType Container })
    $units = [System.Collections.Generic.List[object]]::new()
    $movedFolder = [ordered]@{}

    foreach ($folder in $retiredFound) {
        $from = Join-Path $rootPath $folder

        foreach ($file in @(Get-ChildItem -LiteralPath $from -File -Recurse -Force | Sort-Object FullName)) {
            $relative = [System.IO.Path]::GetRelativePath($from, $file.FullName).Replace('\', '/')
            $unitName = ($relative -split '/', 2)[0]
            $old = "$folder/$unitName"
            $unit = $units | Where-Object { $_.Old -ceq $old } | Select-Object -First 1

            if (-not $unit) {
                $unit = [pscustomobject]@{ Folder = $folder; Old = $old; New = "$($script:RetiredFolder[$folder])/$unitName"; Files = [System.Collections.Generic.List[object]]::new() }
                $units.Add($unit)
            }

            $unit.Files.Add([pscustomobject]@{ File = $file; Old = "$folder/$relative"; New = "$($script:RetiredFolder[$folder])/$relative" })
        }
    }

    $isWithin = { param([string] $path, [string] $other) $path -ieq $other -or $path.StartsWith("$other/", [System.StringComparison]::OrdinalIgnoreCase) }

    foreach ($unit in $units) {
        $line = if ($unit.Files.Count -eq 1 -and $unit.Files[0].Old -ceq $unit.Old) { "$($unit.Old)`:1" } else { "$($unit.Old)/" }
        $sharing = @($units | Where-Object { $_ -ne $unit -and ((& $isWithin $_.New $unit.New) -or (& $isWithin $unit.New $_.New)) })

        if ($sharing.Count -gt 0) {
            $notes.Add("$line stays where it is, since $($sharing[0].Old) moves to $($sharing[0].New) too: the session names one of the two apart, so neither is lost, and runs Convert-RecordForm again")
            continue
        }

        if (Test-Path -LiteralPath (Join-Path $rootPath $unit.New)) {
            $notes.Add($(if ($unit.Folder -ceq 'docs/accepted') {
                        "$line stays where it is, since $($unit.New) exists already, as a change proposed to it under its name does: the session names that one <subject>-<change>-proposal.md, so the approved document keeps its name, and runs Convert-RecordForm again, which moves this one"
                    }
                    else {
                        "$line stays where it is, since $($unit.New) exists already: the session names one of the two apart, so neither is lost, and runs Convert-RecordForm again, which moves this one"
                    }))
            continue
        }

        $unreadable = $null
        foreach ($entry in $unit.Files | Where-Object { $_.File.Extension -ieq '.md' }) {
            $read = Read-StrictUtf8Document -Path $entry.File.FullName
            if ($read.BadLine) { $unreadable = "$($entry.Old)`:$($read.BadLine)"; break }
            $sources[$entry.New] = $read
        }

        if ($unreadable) {
            $notes.Add("$unreadable stays where it is, with every file of $($unit.Old): the line isn't UTF-8")
            foreach ($entry in $unit.Files) { $null = $sources.Remove($entry.New) }
            continue
        }

        foreach ($entry in $unit.Files) {
            $move[$entry.Old] = $entry.New
            $describe[$entry.Old] = 'the document'
        }

        if ($line.EndsWith('/')) { $movedFolder[$unit.Old] = $unit.New }
    }

    # Every link to a record or a document that moves is rewritten across the repository's documents, and the links of
    # each one that moves.
    $relinked = [ordered]@{}

    if ($move.Count -gt 0 -or $retiredFound.Count -gt 0) {
        $repositoryName = $Repository

        if (-not $repositoryName) {
            # A folder within a working tree would read that tree's origin, so the root's is read where it's a top.
            $top = Invoke-GitCommand -Path $rootPath -Arguments 'rev-parse', '--show-toplevel'

            if ($top.Code -eq 0 -and [System.IO.Path]::GetFullPath(($top.Output -join '').Trim()).TrimEnd('\', '/') -ieq $rootPath.TrimEnd('\', '/')) {
                $origin = Invoke-GitCommand -Path $rootPath -Arguments 'remote', 'get-url', 'origin'
                if ($origin.Code -eq 0) { $repositoryName = (Read-GitHubRemote -Url (($origin.Output -join '').Trim())).Repository }
            }
        }

        if (-not $repositoryName) {
            Write-Warning "Convert-RecordForm rewrites and names no link into the repository on GitHub, since neither -Repository nor the root's origin names it: give -Repository as owner/name"
        }

        $versionFile = Join-Path $rootPath 'VERSION'
        $release = if ($Release) { $Release } elseif (Test-Path -LiteralPath $versionFile -PathType Leaf) { "v$([System.IO.File]::ReadAllText($versionFile).Trim())" } else { '' }

        foreach ($document in Get-RepositoryDocument -RootPath $rootPath -Exclude @('.git', '.sandbox', 'node_modules')) {
            $name = [System.IO.Path]::GetRelativePath($rootPath, $document.FullName).Replace('\', '/')
            $to = if ($move.Contains($name)) { $move[$name] } else { $name }
            $read = if ($move.Contains($name)) { $sources[$to] } else { Read-StrictUtf8Document -Path $document.FullName }

            if ($read.BadLine) {
                $notes.Add("$name`:$($read.BadLine) is left as it is, its links to the records that move among it: the line isn't UTF-8")
                continue
            }

            $update = Update-MovedRecordLink -Line $read.Lines -From $name -To $to -Move $move -Folder $retiredFound -MovedFolder $movedFolder -Repository $repositoryName -Release $release
            $relinked[$to] = [pscustomobject]@{ From = $name; Read = $read; Update = $update }
        }
    }

    foreach ($name in $script:RecordRewrite.Keys) {
        $file = Join-Path $rootPath $name

        if ($sources.Contains($name)) {
            $read = $sources[$name]
            if (-not $read) { continue }
        }
        elseif (Test-Path -LiteralPath $file -PathType Leaf) {
            $read = Read-StrictUtf8Document -Path $file

            if ($read.BadLine) {
                & $refuseUnreadable $name $read
                continue
            }
        }
        else {
            continue
        }

        $lines = if ($relinked.Contains($name)) { $relinked[$name].Update.Lines } else { $read.Lines }
        $files[$name] = [pscustomobject]@{ Path = $file; HasMark = $read.HasMark; Newline = $read.Newline; Lines = [string[]] $lines }
    }

    if ($files.Count -eq 0 -and $refusals.Count -eq 0) {
        Write-Warning "Convert-RecordForm finds none of the five records at $rootPath, README.md, CHANGELOG.md, docs/decisions.md, docs/requests.md or docs/roadmap.md, or DECISIONS.md or REQUESTS.md at the root, so it converts nothing"
    }

    $record = [ordered]@{}
    foreach ($name in $files.Keys) { $record[$name] = $files[$name].Lines }
    $converted = [ordered]@{}
    $writes = [System.Collections.Generic.List[object]]::new()

    # Every record is converted and its words compared before any is written. Each note names the line it's on in the
    # converted record, whose mark is taken away.
    $convertRecord = {
        param([string] $name, [System.Collections.IDictionary] $source)
        $context = [pscustomobject]@{ Record = $source; DecisionField = $declared; Change = [System.Collections.Generic.List[string]]::new(); Note = [System.Collections.Generic.List[string]]::new(); Capitalized = [System.Collections.Generic.List[object]]::new(); WorkTables = 0 }
        $marked = [string[]] (& $script:RecordRewrite[$name] $files[$name].Lines $context)
        $noteAt = @{}
        $after = [string[]] @(for ($index = 0; $index -lt $marked.Count; $index++) {
            $mark = [regex]::Match($marked[$index], '\x00(?<note>\d+)\x00$')
            if ($mark.Success) { $noteAt[[int] $mark.Groups['note'].Value] = $index + 1; $marked[$index].Substring(0, $mark.Index) } else { $marked[$index] }
        })
        [pscustomobject]@{ Name = $name; Before = $files[$name].Lines; After = $after; Context = $context; NoteAt = $noteAt; Differences = @() }
    }

    # The roadmap's words are compared with the changelog's Work sections, as converted where its words stay, since a
    # released row leaves the one for the other. A word a Work section loses is the changelog's own difference, and so
    # is one it gains that no released row of its release brings, of the roadmap the changelog is converted beside.
    $compareRecord = {
        param([object] $result)
        if ($result.Name -ceq 'CHANGELOG.md') {
            $beside = [string[]] @(if ($result.Context.Record.Contains('docs/roadmap.md')) { $result.Context.Record['docs/roadmap.md'] })
            $logs = @{ ChangelogBefore = $result.Before; ChangelogAfter = $result.After }
            $work = @(Compare-RoadmapWord -Before $beside -After @() @logs -DecisionAnchor (Get-DecisionAnchor -Record $record) -WorkOnly)
            $capitalized = @($result.Context.Capitalized)
            $own = @(Compare-RecordWord -Name $result.Name -Before $result.Before -After $result.After -Capitalized $capitalized)
            return @($own + $work)
        }
        if ($result.Name -cne 'docs/roadmap.md') { return @(Compare-RecordWord -Name $result.Name -Before $result.Before -After $result.After -Capitalized @($result.Context.Capitalized)) }
        $log = $results['CHANGELOG.md']
        $logBefore = [string[]] @(if ($log) { $log.Before })
        $logAfter = [string[]] @(if ($log -and $log.Differences.Count -eq 0) { $log.After } else { $logBefore })
        $changelog = @{ ChangelogBefore = $logBefore; ChangelogAfter = $logAfter }
        @(Compare-RoadmapWord -Before $result.Before -After $result.After @changelog -DecisionAnchor (Get-DecisionAnchor -Record $record))
    }

    $results = [ordered]@{}
    foreach ($name in $files.Keys) { $results[$name] = & $convertRecord $name $record }
    foreach ($result in $results.Values) { $result.Differences = @(& $compareRecord $result) }

    # A roadmap left as it is keeps its released rows, so the changelog is converted again without its Work tables.
    if ($results.Contains('docs/roadmap.md') -and $results.Contains('CHANGELOG.md') -and $results['docs/roadmap.md'].Differences.Count -gt 0 -and $results['CHANGELOG.md'].Context.WorkTables -gt 0) {
        $withheld = [ordered]@{}
        foreach ($key in $record.Keys | Where-Object { $_ -cne 'docs/roadmap.md' }) { $withheld[$key] = $record[$key] }
        $results['CHANGELOG.md'] = & $convertRecord 'CHANGELOG.md' $withheld
        $results['CHANGELOG.md'].Differences = @(& $compareRecord $results['CHANGELOG.md'])
    }

    foreach ($result in $results.Values) {
        $name = $result.Name
        $before = $result.Before
        $after = $result.After
        $context = $result.Context
        $noteAt = $result.NoteAt
        $differences = @($result.Differences)

        if ($differences.Count -gt 0) {
            $first = $differences[0]
            $detail = @(@(if ($first.Lost.Count -gt 0) { "losing $(@($first.Lost | Select-Object -First 8) -join ', ')" }) + @(if ($first.Gained.Count -gt 0) { "gaining $(@($first.Gained | Select-Object -First 8) -join ', ')" })) -join ' and '
            $null = $refusedRecord.Add($name)
            $refusals.Add("Convert-RecordForm leaves $name as it is, since converting it would change the words of $(if ($first.Title -like 'its *') { $first.Title } else { "'$($first.Title)'" })$(if ($detail) { ", $detail" })$(if ($differences.Count -gt 1) { ", and of $($differences.Count - 1) other parts" })")
            $notes.Add("$name`:1 is left as it is: converting it would change the words of $(if ($first.Title -like 'its *') { $first.Title } else { "'$($first.Title)'" })")
            $converted[$name] = $before
            continue
        }

        $converted[$name] = $after
        for ($index = 0; $index -lt $context.Note.Count; $index++) {
            $notes.Add($context.Note[$index].Replace('{line}', "$($noteAt[$index])"))
        }

        Write-Verbose "$name`: $($context.Change.Count) changes"

        if ($context.Change.Count -gt 0 -and ($after -join "`n") -cne ($before -join "`n")) {
            $writes.Add([pscustomobject]@{ Name = $name; File = $files[$name]; After = $after; Change = $context.Change; WorkTables = $context.WorkTables })
        }
    }

    # Each move and each rewrite of the links to the records that move is confirmed before anything is written, since a
    # move and every link to it hold together, so one declined at its confirmation leaves the repository as it is. Then
    # the links, each record's move and its form, so each record converts where it now is.
    $listOf = { param($items) @($items | ForEach-Object { "  $_" }) -join "`n" }
    $moving = @(foreach ($old in $move.Keys) {
            $to = $move[$old]
            $rewrites = @(if ($relinked.Contains($to)) { $relinked[$to].Update.Rewrites })
            $isConfirmed = $PSCmdlet.ShouldProcess((Join-Path $rootPath $old), "Move to $to$(if ($rewrites.Count -gt 0) { ", rewriting its $($rewrites.Count) links from there, each at its line:`n$(& $listOf $rewrites)" })")
            [pscustomobject]@{ From = $old; To = $to; IsConfirmed = $isConfirmed; Declined = "the move of $old" }
        })
    $linking = @(foreach ($to in $relinked.Keys | Where-Object { -not $move.Contains($relinked[$_].From) -and $relinked[$_].Update.Rewrites.Count -gt 0 }) {
            $entry = $relinked[$to]
            $isConfirmed = $PSCmdlet.ShouldProcess((Join-Path $rootPath $to), "Rewrite its $($entry.Update.Rewrites.Count) links to the records that move, each at its line:`n$(& $listOf $entry.Update.Rewrites)")
            [pscustomobject]@{ To = $to; Entry = $entry; IsConfirmed = $isConfirmed; Declined = "the rewrite of $to's links" }
        })
    $declined = @(@($moving) + @($linking) | Where-Object { -not $_.IsConfirmed } | ForEach-Object { $_.Declined })

    if ($declined.Count -gt 0 -and -not $WhatIfPreference) {
        Write-Warning "Convert-RecordForm writes nothing, since $($declined -join ' and ') $(if ($declined.Count -gt 1) { 'were' } else { 'was' }) declined, and a move and every link to it hold together"
        return
    }

    foreach ($link in $linking | Where-Object IsConfirmed) {
        Write-Utf8Document -Path (Join-Path $rootPath $link.To) -Line $link.Entry.Update.Lines -Newline $link.Entry.Read.Newline -HasMark $link.Entry.Read.HasMark
    }

    # A document moves with its links rewritten, and any other file as it is.
    foreach ($moved in $moving | Where-Object IsConfirmed) {
        $target = Join-Path $rootPath $moved.To

        if ($relinked.Contains($moved.To)) {
            Write-Utf8Document -Path $target -Line $relinked[$moved.To].Update.Lines -Newline $relinked[$moved.To].Read.Newline -HasMark $relinked[$moved.To].Read.HasMark
            Remove-Item -LiteralPath (Join-Path $rootPath $moved.From) -Confirm:$false
        }
        else {
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force -Confirm:$false
            Move-Item -LiteralPath (Join-Path $rootPath $moved.From) -Destination $target -Confirm:$false
        }
    }

    # A folder of the structure before 1.0.0-rc.7 that the moves emptied goes too.
    foreach ($folder in $script:RetiredFolder.Keys) {
        $path = Join-Path $rootPath $folder
        if ((Test-Path -LiteralPath $path -PathType Container) -and @(Get-ChildItem -LiteralPath $path -File -Recurse -Force).Count -eq 0) { Remove-Item -LiteralPath $path -Recurse -Force -Confirm:$false }
    }

    # The roadmap and the changelog its released rows move to are confirmed together, so neither is written alone and
    # no row is lost or given twice.
    $describeWrite = { param($write) "$($write.File.Path): convert to its template's form, $($write.Change.Count) changes, each at its line in the record as it is:`n$(& $listOf $write.Change)" }
    $changelogWrite = @($writes | Where-Object { $_.Name -ceq 'CHANGELOG.md' -and $_.WorkTables -gt 0 })
    $roadmapWrite = @($writes | Where-Object Name -CEQ 'docs/roadmap.md')
    $together = @(if ($changelogWrite.Count -gt 0 -and $roadmapWrite.Count -gt 0) { $changelogWrite[0]; $roadmapWrite[0] })
    $declinedWrite = [System.Collections.Generic.HashSet[string]]::new()

    if ($together.Count -gt 0) {
        $both = @($together | ForEach-Object { & $describeWrite $_ }) -join "`n"
        if (-not $PSCmdlet.ShouldProcess("$($together[0].File.Path) and $($together[1].File.Path)", "Convert together, since the roadmap's released rows move to the changelog's Work tables:`n$both")) {
            foreach ($write in $together) { $null = $declinedWrite.Add($write.Name) }
        }
    }

    foreach ($write in $writes) {
        $isConfirmed = if ($together -contains $write) { -not $declinedWrite.Contains($write.Name) -and -not $WhatIfPreference } else { $PSCmdlet.ShouldProcess($write.File.Path, "Convert to its template's form, $($write.Change.Count) changes, each at its line in the record as it is:`n$(& $listOf $write.Change)") }
        if ($isConfirmed) {
            Write-Utf8Document -Path $write.File.Path -Line $write.After -Newline $write.File.Newline -HasMark $write.File.HasMark
        }
        else {
            $null = $declinedWrite.Add($write.Name)
        }
    }

    # Each mention of a moved record's old path outside a link's target, in the records as converted and in every
    # other document.
    if ($move.Count -gt 0 -or $retiredFound.Count -gt 0) {
        foreach ($to in $relinked.Keys) {
            $update = if ($converted.Contains($to)) { Update-MovedRecordLink -Line $converted[$to] -From $to -To $to -Move $move -Folder $retiredFound -MovedFolder $movedFolder -Repository $repositoryName -Release $release } else { $relinked[$to].Update }

            foreach ($mention in $update.Mentions) {
                if ($script:RetiredFolder.Contains($mention.Path)) {
                    $notes.Add("$to`:$($mention.Line) names $($mention.Path), a folder the structure no longer has, where its documents are now in $($script:RetiredFolder[$mention.Path]), for its session to point there")
                    continue
                }

                $notes.Add("$to`:$($mention.Line) names $($mention.Path) outside a link's target, where $($describe[$mention.Path]) is now $($move[$mention.Path])")
            }

            foreach ($link in $update.Kept) {
                $notes.Add("$to`:$($link.Line) links to $($link.Path) at $($link.Ref), which stays, since $($link.Ref) holds it there, where $($describe[$link.Path]) is now $($move[$link.Path]), for its session to point there or keep")
            }
        }

        # Each other text file that names an old path, a file holding a NUL read as binary and left out. Only a session
        # can tell what such a mention means, so it's named and never rewritten.
        $mentionPattern = "(?<![\w.-])(?<path>$(@(@($move.Keys) + $retiredFound | Sort-Object Length -Descending | ForEach-Object { [regex]::Escape($_) }) -join '|'))(?![\w-])"

        foreach ($file in Get-RepositoryDocument -RootPath $rootPath -Exclude @('.git', '.sandbox', 'node_modules') -AnyFile | Where-Object Extension -NE '.md') {
            $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
            if ([array]::IndexOf($bytes, [byte] 0) -ge 0) { continue }

            $name = [System.IO.Path]::GetRelativePath($rootPath, $file.FullName).Replace('\', '/')
            $fileLines = [System.Text.Encoding]::UTF8.GetString($bytes) -split '\r?\n'

            for ($index = 0; $index -lt $fileLines.Count; $index++) {
                foreach ($match in [regex]::Matches($fileLines[$index], $mentionPattern)) {
                    $path = $match.Groups['path'].Value
                    $notes.Add($(if ($move.Contains($path)) {
                                "$name`:$($index + 1) names $path, where $($describe[$path]) is now $($move[$path]), for its session to point there or keep"
                            }
                            else {
                                "$name`:$($index + 1) names $path, a folder the structure no longer has, where its documents are now in $($script:RetiredFolder[$path]), for its session to point there"
                            }))
                }
            }
        }
    }

    $toItem = {
        param($text, $kind)
        $at = [regex]::Match($text, '^(?<record>\S+?):(?<line>\d+)')
        [pscustomobject]@{ Record = $at.Groups['record'].Value; Line = [int] $at.Groups['line'].Value; Kind = $kind; Departure = $text }
    }

    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($problem in Get-RecordFormProblem -Record $converted -DecisionField $declared) { $items.Add((& $toItem $problem.Text $(if ($problem.IsAdvisory) { 'finding' } else { 'problem' }))) }

    # The documents check's problems and findings in the roadmap and the changelog as written, where each is converted,
    # since the session settles each. One that names no line is named at its item's row, or its Work details block.
    # Under -WhatIf the records aren't written, so the worklist says the check's problems aren't listed.
    $checked = @('CHANGELOG.md', 'docs/roadmap.md' | Where-Object { $files.Contains($_) -and -not $refusedRecord.Contains($_) -and ($WhatIfPreference -or -not $declinedWrite.Contains($_)) })
    if ($checked.Count -gt 0 -and $WhatIfPreference) {
        foreach ($name in $checked) {
            $items.Add([pscustomobject]@{ Record = $name; Line = 1; Kind = 'note'; Departure = "$name`:1's documents-check problems aren't listed under -WhatIf, since the check reads the records as written: run Convert-RecordForm without -WhatIf, or on a copy, to list them" })
        }
    }
    elseif ($checked.Count -gt 0) {
        $standard = Test-DocumentStandard -Root $rootPath -Repository $Repository
        $given = [System.Collections.Generic.HashSet[string]]::new([string[]] @($items | ForEach-Object { $_.Departure }))
        $lineOf = {
            param([string] $name, [string] $text)
            $pattern = if ($name -ceq 'docs/roadmap.md' -and $text -cmatch 'Work details (?:block of item|give item) (?<number>\d+)') { "^###\s+$($Matches['number'])\.\s" }
            elseif ($text -cmatch '\b(?:item|row) (?<number>\d+)\b') { "^\|\s*$($Matches['number'])\s*\|" }
            else { return 0 }
            $lines = [System.IO.File]::ReadAllLines((Join-Path $rootPath $name))
            for ($index = 0; $index -lt $lines.Count; $index++) { if ($lines[$index] -match $pattern) { return $index + 1 } }
            0
        }

        foreach ($entry in @(@($standard.Problems | ForEach-Object { @{ Text = $_; Kind = 'problem' } }) + @($standard.Findings | ForEach-Object { @{ Text = $_; Kind = 'finding' } }))) {
            $name = @($checked | Where-Object { $entry.Text.StartsWith("$_`:", [System.StringComparison]::Ordinal) -or $entry.Text.StartsWith("$_'s ", [System.StringComparison]::Ordinal) } | Select-Object -First 1)
            if ($name.Count -eq 0 -or -not $given.Add($entry.Text)) { continue }
            $item = & $toItem $entry.Text $entry.Kind
            if (-not $item.Record) {
                $item.Record = $name[0]
                $item.Line = & $lineOf $name[0] $entry.Text
                if ($item.Line -gt 0) { $item.Departure = "$($name[0]):$($item.Line)$($entry.Text.Substring($name[0].Length))" }
            }
            $items.Add($item)
        }
    }

    foreach ($text in $notes) { $items.Add((& $toItem $text 'note')) }
    $order = @($script:RecordRewrite.Keys)
    @($items | Sort-Object -Stable { $at = [array]::IndexOf($order, $_.Record); if ($at -lt 0) { $order.Count } else { $at } }, Record, Line)

    # The refusals come once every other record is written and the worklist given, together, so a terminating error
    # names each and leaves the worklist with its caller.
    if ($refusals.Count -gt 0) {
        Write-Error ($refusals -join "`n")
    }
}

function Measure-WorkTime {
    <#
    .SYNOPSIS
    Measures the active time a piece of work took, from its commits' times: the commits counted, the active time, and
    its hours to one decimal.

    .DESCRIPTION
    Reads the author time of each commit of a revision range, or of each commit given, which a rebase, a cherry-pick
    and an amend keep, and each one's first parent. The commits fall into the branches they were worked on: a commit
    continues its parent's branch where its parent is one of the commits, authored no later than it, and not already
    continued by another. A commit authored before its parent was rebased onto work done beside it, or reordered after
    a later one, so it starts a branch of its own. Each branch counts apart, and the result is their sum, so two agents'
    work counts each agent's time.

    Within a branch, the intervals between consecutive commits are summed, and an interval of more than an hour is a
    fresh start, which counts as 15 minutes. A branch's first commit counts from the commit it was made from, where
    that commit came within the hour before it, by its committer time, the time it took its place, and as a fresh start
    otherwise. A single commit made from an older commit measures 15 minutes.

    The history holds only the commits' times, so time spent before a piece of work's first commit, beyond the commit it
    was made from, makes the result a lower bound. It's the measure every item's model time uses, on the roadmap's On
    dev and in the changelog's Work tables, so items compare with each other.

    .PARAMETER Range
    The revision range, as git log reads one, such as v1.0.0-rc.3..v1.0.0-rc.4.

    .PARAMETER Commit
    The commits the work made, each as git reads a revision. A commit given twice counts once.

    .PARAMETER Path
    The repository, or any worktree of it.

    .EXAMPLE
    Measure-WorkTime -Range v1.0.0-rc.3..v1.0.0-rc.4

    .EXAMPLE
    (Measure-WorkTime -Commit 4d36708e, 9b1f0c2a).Hours
    #>
    [CmdletBinding(DefaultParameterSetName = 'Range')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Range', Position = 0)] [string] $Range,
        [Parameter(Mandatory, ParameterSetName = 'Commit')] [string[]] $Commit,
        [string] $Path = (Get-Location).Path
    )

    $revisions = if ($PSCmdlet.ParameterSetName -ceq 'Range') { @($Range) } else { @($Commit) }

    # A revision that starts with a dash would be read as an option.
    foreach ($revision in $revisions | Where-Object { $_.StartsWith('-') }) {
        throw "$revision isn't a revision, and git would read it as an option"
    }

    $walk = if ($PSCmdlet.ParameterSetName -ceq 'Range') { @() } else { @('--no-walk=unsorted') }
    $read = Invoke-GitCommand -Path $Path -Arguments (@('log', '--format=%H %at %ct %P') + $walk + $revisions + @('--'))

    if ($read.Code -ne 0) {
        throw "git couldn't read the commits of $($revisions -join ', ') in ${Path}, exiting with $($read.Code): $($read.Text -replace '\s+', ' ')"
    }

    # Each commit's author time, committer time and first parent.
    $commits = @{}

    foreach ($line in @($read.Output | Where-Object { $_ })) {
        $id, $authored, $committed, $parents = $line -split ' ', 4
        $commits[$id] = [pscustomobject]@{ Id = $id; Authored = [long] $authored; Committed = [long] $committed; Parent = @("$parents" -split ' ' | Where-Object { $_ })[0] }
    }

    # The committer time of each first parent outside the commits, which a fresh start may count from.
    $outside = @($commits.Values | Where-Object { $_.Parent -and -not $commits.ContainsKey($_.Parent) } | ForEach-Object { $_.Parent } | Sort-Object -Unique)
    $parentTimes = @{}

    if ($outside.Count -gt 0) {
        $parentRead = Invoke-GitCommand -Path $Path -Arguments (@('log', '--no-walk=unsorted', '--format=%H %ct') + $outside + @('--'))

        if ($parentRead.Code -ne 0) {
            throw "git couldn't read the parents of $($revisions -join ', ') in ${Path}, exiting with $($parentRead.Code): $($parentRead.Text -replace '\s+', ' ')"
        }

        foreach ($line in @($parentRead.Output | Where-Object { $_ })) {
            $id, $seconds = $line -split ' ', 2
            $parentTimes[$id] = [long] $seconds
        }
    }

    # Each commit's depth among the commits, so a parent is placed before its children.
    $depths = @{}
    $depthOf = {
        param($id)
        $chain = [System.Collections.Generic.List[string]]::new()
        $walked = $id

        while ($walked -and $commits.ContainsKey($walked) -and -not $depths.ContainsKey($walked)) {
            $chain.Add($walked)
            $walked = $commits[$walked].Parent
        }

        $depth = if ($walked -and $depths.ContainsKey($walked)) { $depths[$walked] + 1 } else { 0 }

        for ($index = $chain.Count - 1; $index -ge 0; $index--) {
            $depths[$chain[$index]] = $depth
            $depth++
        }
    }

    foreach ($id in $commits.Keys) { & $depthOf $id }

    # The branches, each a list of commits in the order they were made.
    $branchOf = @{}
    $continued = [System.Collections.Generic.HashSet[string]]::new()
    $branches = [System.Collections.Generic.List[object]]::new()

    foreach ($made in $commits.Values | Sort-Object -Property { $depths[$_.Id] }, Authored, Id) {
        $parent = if ($made.Parent -and $commits.ContainsKey($made.Parent)) { $commits[$made.Parent] }

        if ($parent -and $parent.Authored -le $made.Authored -and $continued.Add($parent.Id)) {
            $branch = $branchOf[$parent.Id]
        }
        else {
            $branch = [System.Collections.Generic.List[object]]::new()
            $branches.Add($branch)
        }

        $branch.Add($made)
        $branchOf[$made.Id] = $branch
    }

    $freshStart = [TimeSpan]::FromMinutes(15)
    $hour = [TimeSpan]::FromHours(1)
    $active = [TimeSpan]::Zero

    foreach ($branch in $branches) {
        $first = $branch[0]
        $madeFrom = if (-not $first.Parent) { $null } elseif ($commits.ContainsKey($first.Parent)) { $commits[$first.Parent].Committed } elseif ($parentTimes.ContainsKey($first.Parent)) { $parentTimes[$first.Parent] }
        $sinceMadeFrom = if ($null -ne $madeFrom) { [TimeSpan]::FromSeconds($first.Authored - $madeFrom) }
        $active += if ($null -ne $sinceMadeFrom -and $sinceMadeFrom -gt [TimeSpan]::Zero -and $sinceMadeFrom -le $hour) { $sinceMadeFrom } else { $freshStart }

        for ($index = 1; $index -lt $branch.Count; $index++) {
            $interval = [TimeSpan]::FromSeconds($branch[$index].Authored - $branch[$index - 1].Authored)
            $active += if ($interval -gt $hour) { $freshStart } else { $interval }
        }
    }

    $ordered = @($commits.Keys)
    [pscustomobject]@{ Commits = $ordered.Count; ActiveTime = $active; Hours = [Math]::Round($active.TotalHours, 1, [MidpointRounding]::AwayFromZero) }
}

# A Markdown document's text with each link into the repository at the release's tag given at the ref [release]
# instead, which no tag can be, and every other character as it is. A link counts where the documents check reads it,
# in prose outside code blocks: an inline link or image, a reference definition, or an HTML link or image whose target
# holds no character reference. Its target is a link into the repository at a ref, of the form RepositoryLinkPattern
# reads, whose repository is the repository given and whose ref is v and the version exactly. Each such target is
# replaced where it stands as a link's destination, outside inline code, and nowhere else. A byte order mark before the
# first line is kept, and the lines are read after it.
function ConvertTo-VersionNeutralDocument {
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [Parameter(Mandatory)] [ValidatePattern('^[\w.-]+/[\w.-]+$')] [string] $Repository,
        [Parameter(Mandatory)] [ValidatePattern('^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$')] [string] $Version
    )

    $tag = "v$Version"

    # A document that names the tag nowhere holds no link at it.
    if (-not $Text.Contains("/$tag")) {
        return $Text
    }

    $mark = if ($Text.StartsWith([char] 0xFEFF)) { [string] [char] 0xFEFF } else { '' }
    $lines = $Text.Substring($mark.Length) -split "`n"
    $content = @($lines | ForEach-Object { if ($_.EndsWith("`r")) { $_.Substring(0, $_.Length - 1) } else { $_ } })
    $proseIndex = @(Get-ProseLineIndex -Line $content)
    $prose = @($proseIndex | ForEach-Object { $content[$_] })
    $targets = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)

    foreach ($link in Get-MarkdownLink -Line $prose) {
        $linked = [regex]::Match($link.Target, $script:RepositoryLinkPattern, 'IgnoreCase')

        if ($linked.Success -and $linked.Groups['repository'].Value -ieq $Repository -and $linked.Groups['ref'].Value -ceq $tag) {
            $at = $linked.Groups['ref'].Index
            $targets[$link.Target] = $link.Target.Substring(0, $at) + '[release]' + $link.Target.Substring($at + $tag.Length)
        }
    }

    if ($targets.Count -eq 0) {
        return $Text
    }

    # A destination follows a link's ](, a reference definition's label and colon, where the label isn't a footnote's,
    # each with the angle bracket that may open it, or an a element's href or an img element's src, as Get-MarkdownLink
    # reads each.
    $before = '(?:\]\(<?|^ {0,3}\[[^\]\^\n][^\]\n]*\]:[ \t]*<?|<(?i:a\s(?:[^>]*?\s)?href|img\s(?:[^>]*?\s)?src)\s*=\s*["'']?)'
    $after = '(?=[\s)"''>]|$)'
    $linked = ($targets.Keys | Sort-Object Length -Descending | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $destination = [regex]::new("(?<=$before)(?:$linked)$after")

    foreach ($index in $proseIndex) {
        $line = $content[$index]

        if (-not $line.Contains("/$tag")) {
            continue
        }

        $code = @([regex]::Matches($line, $script:CodeSpanPattern) | ForEach-Object { [pscustomobject]@{ Start = $_.Index; End = $_.Index + $_.Length } })
        $neutral = $destination.Replace($line, {
                param($match)
                $inCode = @($code | Where-Object { $match.Index -ge $_.Start -and $match.Index -lt $_.End }).Count -gt 0
                if ($inCode) { $match.Value } else { $targets[$match.Value] }
            })

        if ($neutral -cne $line) {
            $lines[$index] = if ($lines[$index].EndsWith("`r")) { "$neutral`r" } else { $neutral }
        }
    }

    $mark + ($lines -join "`n")
}

Export-ModuleMember -Function Test-DocumentLink, Test-DocumentDiagram, Test-DocumentStandard, Convert-RecordForm, Measure-WorkTime, ConvertTo-VersionNeutralDocument
