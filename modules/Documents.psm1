# The links and anchors a repository's documents give, and whether each resolves.

Set-StrictMode -Version Latest

# The lines of a Markdown document outside its fenced code blocks, which hold neither headings nor links.
function Get-ProseLine {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Line)

    $fenced = $false

    foreach ($text in $Line) {
        if ($text -match '^\s*(```|~~~)') {
            $fenced = -not $fenced
        }
        elseif (-not $fenced) {
            $text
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

function Test-DocumentLink {
    <#
    .SYNOPSIS
    Checks that every Markdown document's links and anchors resolve: the documents found, the links they give, and
    each problem.

    .DESCRIPTION
    Reads each Markdown document under the root, past the folders excluded, in folders whose names start with a dot
    too, outside its fenced code blocks and its inline code, and checks each link it gives:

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

    # git names a folder outside any working tree in its own words, which it writes in English where LC_ALL is C.
    $language = $env:LC_ALL
    $env:LC_ALL = 'C'

    try {
        $answer = @(& git -C $rootPath rev-parse --is-inside-work-tree 2>&1 | ForEach-Object { "$_" })
        $answerCode = $LASTEXITCODE
    }
    finally {
        $env:LC_ALL = $language
    }

    if ($answerCode -ne 0 -and ($answer -join ' ') -notmatch 'not a git repository') {
        throw "git couldn't tell whether $rootPath is in a working tree: $($answer -join ' ')"
    }

    $inWorkTree = $answerCode -eq 0 -and ($answer -join '') -ceq 'true'

    # A root its repository ignores, such as a copy under an ignored folder, is read as a folder of its own.
    if ($inWorkTree) {
        $ignoredAnswer = @(& git -C $rootPath check-ignore -q -- . 2>&1 | ForEach-Object { "$_" })

        switch ($LASTEXITCODE) {
            0 { $inWorkTree = $false }
            1 { }
            default { throw "git couldn't tell whether its repository ignores ${rootPath}: $($ignoredAnswer -join ' ')" }
        }
    }

    $found = if ($inWorkTree) {
        # git writes the paths as UTF-8, which the console's own code page would misread.
        $encoding = [Console]::OutputEncoding
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

        try {
            $output = @(& git -C $rootPath ls-files -z --cached --others --exclude-standard 2>&1)
            $code = $LASTEXITCODE
        }
        finally {
            [Console]::OutputEncoding = $encoding
        }

        $written = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
        $listed = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })

        if ($code -ne 0) {
            throw "git couldn't list the files under ${rootPath}: $($written -join ' ')"
        }

        # A tracked document deleted from the working tree is listed too, and left out.
        foreach ($relative in ($listed -join "`n").Split([char] 0, [System.StringSplitOptions]::RemoveEmptyEntries)) {
            $folderNames = @($relative.Split('/') | Select-Object -SkipLast 1)
            $path = Join-Path $rootPath $relative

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
        $folders.Push($rootPath)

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

    $documents = @($found | Sort-Object -Property FullName)

    if ($documents.Count -eq 0) {
        $problems.Add("$rootPath holds no Markdown document to check")
    }

    foreach ($document in $documents) {
        $name = [System.IO.Path]::GetRelativePath($rootPath, $document.FullName).Replace('\', '/')
        $isPinned = @($pinned | Where-Object { $name.StartsWith($_) }).Count -gt 0

        foreach ($line in Get-ProseLine -Line ([System.IO.File]::ReadAllLines($document.FullName))) {
            # A link written inside inline code is text, as an example address is.
            $prose = $line -replace '`[^`]*`', ''

            foreach ($match in [regex]::Matches($prose, '\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)')) {
                $target = $match.Groups[1].Value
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

Export-ModuleMember -Function Test-DocumentLink
