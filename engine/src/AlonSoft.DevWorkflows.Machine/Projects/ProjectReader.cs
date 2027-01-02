using AlonSoft.DevWorkflows.Core.Infrastructure.Projects;

namespace AlonSoft.DevWorkflows.Machine.Projects;

/// <summary>
/// Reads the project a folder is in from git's own files: the nearest <c>.git</c> above it, a folder in a repository's
/// main worktree, and a file in a linked worktree, whose <c>gitdir</c> names the repository's <c>commondir</c>.
/// </summary>
internal sealed class ProjectReader : IProjectReader
{
    /// <inheritdoc />
    public string ReadProject(string folder)
    {
        try
        {
            string start = Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder));
            for (string? current = start; current is not null; current = Path.GetDirectoryName(current))
            {
                string git = Path.Combine(current, ".git");
                if (Directory.Exists(git))
                {
                    return Normalize(current);
                }

                if (File.Exists(git))
                {
                    return Normalize(ReadLinkedRepository(current, git));
                }
            }

            return Normalize(start);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            throw new InvalidOperationException($"The project the folder {folder} is in can't be read: {exception.Message}", exception);
        }
    }

    // The repository a linked worktree belongs to: its gitdir's commondir's parent, or the worktree itself where the
    // gitdir has no commondir, as a submodule's doesn't.
    private static string ReadLinkedRepository(string worktree, string gitFile)
    {
        string line = File.ReadLines(gitFile).FirstOrDefault() ?? "";
        const string Prefix = "gitdir:";
        if (!line.StartsWith(Prefix, StringComparison.Ordinal))
        {
            throw new InvalidOperationException($"{gitFile} names no gitdir, so the project it's in can't be read.");
        }

        string gitDirectory = Path.GetFullPath(line[Prefix.Length..].Trim(), worktree);
        string commonFile = Path.Combine(gitDirectory, "commondir");
        if (!File.Exists(commonFile))
        {
            return worktree;
        }

        string common = Path.TrimEndingDirectorySeparator(Path.GetFullPath(File.ReadAllText(commonFile).Trim(), gitDirectory));
        return Path.GetFileName(common) == ".git" ? Path.GetDirectoryName(common)! : common;
    }

    // A path as the platform compares it: Windows' and macOS's file systems ignore case.
    private static string Normalize(string path)
    {
        string full = Path.TrimEndingDirectorySeparator(Path.GetFullPath(path));
        return OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? full.ToUpperInvariant() : full;
    }
}
