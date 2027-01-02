using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>Opens the repository a root is in through git, or the root's folder alone where no working tree holds it.</summary>
internal sealed class GitRepositorySource : IRepositorySource
{
    /// <inheritdoc />
    public async ValueTask<IRepositoryReader> OpenAsync(string root, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(root);
        string rootPath = Path.TrimEndingDirectorySeparator(Path.GetFullPath(root));

        if (!Directory.Exists(rootPath))
        {
            throw new RepositoryReadException(RepositoryReadFailure.RootNotFound, $"The root {rootPath} isn't a folder that exists.");
        }

        // Each of git's reads takes a process of its own to start, so the open starts them side by side: whether a
        // working tree holds the root, whether its repository ignores it, the files the working tree holds, and the
        // reader of the history. The reader takes those the root's place needs, and the rest end unread.
        Task<GitRun> inside = GitProcess.RunAsync(rootPath, cancellationToken, "rev-parse", "--is-inside-work-tree");
        Task<GitRun> ignored = GitProcess.RunAsync(rootPath, cancellationToken, "check-ignore", "-q", "--", ".");
        Task<GitRun>? listing = GitProcess.RunAsync(rootPath, cancellationToken, "ls-files", "-z", "--cached", "--others", "--exclude-standard");
        Task<GitObjectReader>? objects = Task.Run(() => new GitObjectReader(rootPath), CancellationToken.None);

        try
        {
            GitRun insideRun = await inside.ConfigureAwait(false);
            bool inRepository = insideRun.ExitCode == 0;

            if (!inRepository && !insideRun.Error.Contains("not a git repository", StringComparison.Ordinal))
            {
                throw new RepositoryReadException(
                    $"git couldn't tell whether {rootPath} is in a working tree, exiting with {insideRun.ExitCode}: {insideRun.ErrorText}");
            }

            bool inWorkTree = inRepository && insideRun.OutputText == "true";

            // A root its repository ignores, such as a copy under an ignored folder, is read as a folder of its own.
            if (inWorkTree)
            {
                GitRun ignoredRun = await ignored.ConfigureAwait(false);

                inWorkTree = ignoredRun.ExitCode switch
                {
                    0 => false,
                    1 => true,
                    _ => throw new RepositoryReadException(
                        $"git couldn't tell whether its repository ignores {rootPath}, exiting with {ignoredRun.ExitCode}: {ignoredRun.ErrorText}"),
                };
            }

            GitRepositoryReader reader = new(rootPath, inWorkTree ? listing : null, inRepository ? objects : null);
            listing = inWorkTree ? null : listing;
            objects = inRepository ? null : objects;
            return reader;
        }
        finally
        {
            await EndAsync(ignored, null).ConfigureAwait(false);
            await EndAsync(listing, objects).ConfigureAwait(false);
        }
    }

    /// <summary>
    /// Waits for git's reads to end, and stops the history's reader: those a reader didn't need, or those it's done with.
    /// A failure of one is left to the read that needs it, so where none does, it tells nothing.
    /// </summary>
    /// <param name="run">A run of git, or null.</param>
    /// <param name="objects">A reader of the history, as it starts, or null.</param>
    internal static async Task EndAsync(Task<GitRun>? run, Task<GitObjectReader>? objects)
    {
        if (run is not null)
        {
            try
            {
                _ = await run.ConfigureAwait(false);
            }
            catch (Exception exception) when (exception is RepositoryReadException or OperationCanceledException)
            {
                // The read's own caller, where one awaited it, was given this failure.
            }
        }

        if (objects is not null)
        {
            GitObjectReader history;

            try
            {
                history = await objects.ConfigureAwait(false);
            }
            catch (RepositoryReadException)
            {
                // The history's reader didn't start, which the first read of the history, where one ran, was given.
                return;
            }

            await history.DisposeAsync().ConfigureAwait(false);
        }
    }
}
