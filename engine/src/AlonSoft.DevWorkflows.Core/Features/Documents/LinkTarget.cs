namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>A link into a GitHub repository: the repository, as owner/name, the ref, the path, its query and its fragment.</summary>
/// <param name="Repository">The repository, as the link spells it.</param>
/// <param name="Reference">The ref.</param>
/// <param name="Path">The path within the ref, as the link spells it, escapes and all.</param>
/// <param name="Query">The query, or null where there's none.</param>
/// <param name="Fragment">The fragment, or null where there's none.</param>
internal sealed record RepositoryLink(string Repository, string Reference, string Path, string? Query, string? Fragment)
{
    private const string Host = "https://github.com/";

    /// <summary>
    /// Reads a link into a GitHub repository, as <c>https://github.com/&lt;owner&gt;/&lt;name&gt;/blob/&lt;ref&gt;/&lt;path&gt;</c>,
    /// <c>/tree/</c> or <c>/raw/</c>, the host and the kind in any case.
    /// </summary>
    /// <param name="target">The link's target.</param>
    /// <returns>The link, or null where the target is no link into a GitHub repository.</returns>
    public static RepositoryLink? Read(string target)
    {
        ArgumentNullException.ThrowIfNull(target);

        if (!target.StartsWith(Host, StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }

        ReadOnlySpan<char> rest = target.AsSpan(Host.Length);
        int owner = Segment(rest);

        if (owner <= 0 || owner >= rest.Length || rest[owner] != '/')
        {
            return null;
        }

        int name = Segment(rest[(owner + 1)..]);

        if (name <= 0)
        {
            return null;
        }

        int repositoryEnd = owner + 1 + name;

        if (repositoryEnd >= rest.Length || rest[repositoryEnd] != '/')
        {
            return null;
        }

        ReadOnlySpan<char> afterRepository = rest[(repositoryEnd + 1)..];
        int kind = afterRepository.IndexOf('/');

        if (kind < 0 || !IsKind(afterRepository[..kind]))
        {
            return null;
        }

        ReadOnlySpan<char> afterKind = afterRepository[(kind + 1)..];
        int reference = Segment(afterKind);

        if (reference <= 0)
        {
            return null;
        }

        ReadOnlySpan<char> remainder = afterKind[reference..];

        if (!remainder.IsEmpty && remainder[0] == '/')
        {
            remainder = remainder[1..];
        }

        int pathEnd = remainder.IndexOfAny('?', '#');
        pathEnd = pathEnd < 0 ? remainder.Length : pathEnd;
        string path = remainder[..pathEnd].ToString();
        remainder = remainder[pathEnd..];
        string? query = null;

        if (!remainder.IsEmpty && remainder[0] == '?')
        {
            int queryEnd = remainder.IndexOf('#');
            queryEnd = queryEnd < 0 ? remainder.Length : queryEnd;
            query = remainder[1..queryEnd].ToString();
            remainder = remainder[queryEnd..];
        }

        string? fragment = remainder.IsEmpty ? null : remainder[1..].ToString();
        return new RepositoryLink(rest[..repositoryEnd].ToString(), afterKind[..reference].ToString(), path, query, fragment);
    }

    // The length of the segment a text opens with, up to a slash, a question mark or a hash.
    private static int Segment(ReadOnlySpan<char> text)
    {
        int end = text.IndexOfAny('/', '?', '#');
        return end < 0 ? text.Length : end;
    }

    private static bool IsKind(ReadOnlySpan<char> kind) =>
        kind.Equals("blob", StringComparison.OrdinalIgnoreCase)
        || kind.Equals("tree", StringComparison.OrdinalIgnoreCase)
        || kind.Equals("raw", StringComparison.OrdinalIgnoreCase);
}

/// <summary>What a link's target says of the lines it names and the addresses it leaves alone.</summary>
internal static class LinkTarget
{
    // The extensions of the markup GitHub renders rather than shows as its source, as github/markup lists them.
    private static readonly HashSet<string> RenderedExtensions = new(
        [
            ".md", ".markdown", ".mdown", ".mkdn", ".mkd", ".textile", ".rdoc", ".org", ".creole", ".mediawiki", ".wiki", ".rst",
            ".asciidoc", ".adoc", ".asc", ".pod",
        ],
        StringComparer.OrdinalIgnoreCase);

    /// <summary>Whether a target opens with a scheme, as <c>https:</c> or <c>mailto:</c> do, in any case.</summary>
    public static bool HasScheme(string target)
    {
        ArgumentNullException.ThrowIfNull(target);

        if (target.Length == 0 || !char.IsAsciiLetter(target[0]))
        {
            return false;
        }

        foreach (char character in target.AsSpan(1))
        {
            if (character == ':')
            {
                return true;
            }

            if (!char.IsAsciiLetterOrDigit(character) && character is not ('+' or '.' or '-'))
            {
                return false;
            }
        }

        return false;
    }

    /// <summary>
    /// The last line a GitHub line link names, <c>#L&lt;n&gt;</c> or <c>#L&lt;n&gt;-L&lt;m&gt;</c>, into a file GitHub shows as
    /// its source with its lines: any file but one in a markup GitHub renders, and a rendered file after a query that holds
    /// <c>plain=1</c>. An empty path is the linking document itself, a Markdown document.
    /// </summary>
    /// <param name="path">The link's path, without its query.</param>
    /// <param name="query">The link's query, or null.</param>
    /// <param name="fragment">The link's fragment, or null.</param>
    /// <returns>The last line, or 0 where the fragment names a heading or an id.</returns>
    public static long ReadLinkedLine(string path, string? query, string? fragment)
    {
        ArgumentNullException.ThrowIfNull(path);
        bool rendered = path.Length == 0 || RenderedExtensions.Contains(System.IO.Path.GetExtension(path));
        bool showsSource = !rendered || (!string.IsNullOrEmpty(query) && query.Split('&').Contains("plain=1", StringComparer.Ordinal));

        if (!showsSource || fragment is null || !TryReadLineNumber(fragment, 0, out long first, out int end))
        {
            return 0;
        }

        if (end == fragment.Length)
        {
            return first;
        }

        if (fragment[end] == '-' && TryReadLineNumber(fragment, end + 1, out long last, out int lastEnd) && lastEnd == fragment.Length)
        {
            return Math.Max(first, last);
        }

        return 0;
    }

    // Reads L and a number that doesn't open with 0.
    private static bool TryReadLineNumber(string fragment, int at, out long number, out int end)
    {
        number = 0;
        end = at + 1;

        if (at + 1 >= fragment.Length || fragment[at] != 'L' || fragment[at + 1] is < '1' or > '9')
        {
            return false;
        }

        while (end < fragment.Length && char.IsAsciiDigit(fragment[end]))
        {
            number = Math.Min((number * 10) + (fragment[end] - '0'), int.MaxValue);
            end++;
        }

        return true;
    }
}

/// <summary>Paths relative to a repository's root, with forward slashes, as a link resolves them.</summary>
internal static class RepositoryPath
{
    /// <summary>
    /// Resolves a path against a folder: each slash or backslash separates a segment, an empty segment and <c>.</c> are
    /// dropped, and <c>..</c> climbs a folder, above the root too.
    /// </summary>
    /// <param name="folder">The folder, relative to the root, empty for the root.</param>
    /// <param name="path">The path, relative to the folder.</param>
    /// <returns>The path relative to the root, empty for the root itself.</returns>
    public static string Resolve(string folder, string path)
    {
        ArgumentNullException.ThrowIfNull(folder);
        ArgumentNullException.ThrowIfNull(path);
        List<string> segments = [];
        int climbs = 0;

        foreach (string segment in $"{folder}/{path}".Split('/', '\\'))
        {
            if (segment.Length == 0 || segment == ".")
            {
                continue;
            }

            if (segment == "..")
            {
                if (segments.Count > 0)
                {
                    segments.RemoveAt(segments.Count - 1);
                }
                else
                {
                    climbs++;
                }

                continue;
            }

            segments.Add(segment);
        }

        return string.Join('/', Enumerable.Repeat("..", climbs).Concat(segments));
    }

    /// <summary>The folder that holds a path, empty for the root.</summary>
    public static string FolderOf(string path)
    {
        ArgumentNullException.ThrowIfNull(path);
        int slash = path.LastIndexOf('/');
        return slash < 0 ? string.Empty : path[..slash];
    }
}
