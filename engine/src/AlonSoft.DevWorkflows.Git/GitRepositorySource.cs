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

        GitRun inside = await GitProcess.RunAsync(rootPath, cancellationToken, "rev-parse", "--is-inside-work-tree").ConfigureAwait(false);
        bool inRepository = inside.ExitCode == 0;

        if (!inRepository && !inside.Error.Contains("not a git repository", StringComparison.Ordinal))
        {
            throw new RepositoryReadException(
                $"git couldn't tell whether {rootPath} is in a working tree, exiting with {inside.ExitCode}: {inside.ErrorText}");
        }

        bool inWorkTree = inRepository && inside.OutputText == "true";

        // A root its repository ignores, such as a copy under an ignored folder, is read as a folder of its own.
        if (inWorkTree)
        {
            GitRun ignored = await GitProcess.RunAsync(rootPath, cancellationToken, "check-ignore", "-q", "--", ".").ConfigureAwait(false);

            inWorkTree = ignored.ExitCode switch
            {
                0 => false,
                1 => true,
                _ => throw new RepositoryReadException(
                    $"git couldn't tell whether its repository ignores {rootPath}, exiting with {ignored.ExitCode}: {ignored.ErrorText}"),
            };
        }

        return new GitRepositoryReader(rootPath, inWorkTree, inRepository);
    }
}
