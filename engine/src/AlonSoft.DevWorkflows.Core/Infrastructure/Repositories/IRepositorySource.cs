namespace AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

/// <summary>Opens the repository a root is in, to read its files and its history.</summary>
public interface IRepositorySource
{
    /// <summary>Opens the repository at the root given.</summary>
    /// <param name="root">The root, as the caller gives it, relative to the current folder or absolute.</param>
    /// <param name="cancellationToken">Cancels the opening.</param>
    /// <returns>The repository's reader, which the caller disposes.</returns>
    /// <exception cref="RepositoryReadException">The root doesn't exist, or git can't read the repository it's in.</exception>
    ValueTask<IRepositoryReader> OpenAsync(string root, CancellationToken cancellationToken);
}
