namespace AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

/// <summary>What a path names at a commit, with a file's content where it was read.</summary>
/// <param name="Kind">What the path names.</param>
/// <param name="Content">The file's content where it was asked for and the path names a file, or null.</param>
public sealed record RepositoryObject(RepositoryEntryKind Kind, RepositoryContent? Content) : IDisposable
{
    /// <inheritdoc />
    public void Dispose() => Content?.Dispose();
}
