namespace AlonSoft.DevWorkflows.Contracts.Documents;

/// <summary>What <c>documents.check</c> checks: the repository's documents and how its links into itself resolve.</summary>
/// <param name="Root">The repository's root, as the caller gives it.</param>
/// <param name="Repository">
/// The repository, as owner/name on GitHub, whose links are checked as links into it. Empty names the one the root's
/// origin remote names on GitHub, and where it names none, every link to GitHub is another address, left alone.
/// </param>
/// <param name="Release">
/// The tag a link into the repository is checked at as a relative link is, and the one a pinned document links at.
/// Empty names none.
/// </param>
/// <param name="Branches">The branches a link into the repository is checked at as a relative link is.</param>
/// <param name="PinnedPaths">
/// The folders and documents, relative to the root, read where they're installed rather than in the repository, so
/// they link into the repository at the release alone.
/// </param>
/// <param name="ExcludedFolders">The names of the folders, at any depth, whose documents aren't checked.</param>
public sealed record DocumentsCheckInput(
    string Root,
    string Repository,
    string Release,
    IReadOnlyList<string> Branches,
    IReadOnlyList<string> PinnedPaths,
    IReadOnlyList<string> ExcludedFolders)
{
    /// <summary>The branches a link into the repository is checked at where the caller names none.</summary>
    public static IReadOnlyList<string> DefaultBranches { get; } = ["main"];

    /// <summary>The folders left out where the caller names none.</summary>
    public static IReadOnlyList<string> DefaultExcludedFolders { get; } = [".git", ".sandbox", "node_modules"];
}
