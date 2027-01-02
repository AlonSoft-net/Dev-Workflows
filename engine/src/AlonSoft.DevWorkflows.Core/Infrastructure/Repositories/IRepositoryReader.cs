namespace AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

/// <summary>
/// Reads a repository's files and its history, at the root it was opened at. Every path is relative to the root, with
/// forward slashes, and may climb above it with <c>..</c>.
/// </summary>
/// <remarks>Its members may be called from several threads at once.</remarks>
public interface IRepositoryReader : IAsyncDisposable
{
    /// <summary>The root's full path, as a message names it.</summary>
    string RootPath { get; }

    /// <summary>Whether the root is in a git repository, whose history can be read.</summary>
    bool HoldsHistory { get; }

    /// <summary>
    /// Lists the files under the root with an extension: in a git working tree, each git tracks or doesn't ignore, and that
    /// exists; elsewhere, each file, past the folders named and links to folders, in folders whose names start with a dot
    /// too. A root its repository ignores is read as a folder of its own.
    /// </summary>
    /// <param name="extension">The extension the files have, such as <c>.md</c>, compared ignoring case.</param>
    /// <param name="skippedFolders">The names of the folders a walk never enters, compared ignoring case.</param>
    /// <param name="cancellationToken">Cancels the listing.</param>
    /// <returns>Each file's path.</returns>
    ValueTask<IReadOnlyList<string>> ListFilesAsync(string extension, IReadOnlySet<string> skippedFolders, CancellationToken cancellationToken);

    /// <summary>Whether a path names a file, a folder or nothing. A path that resolves outside the root's folder names nothing.</summary>
    /// <param name="path">The path, relative to the root.</param>
    /// <returns>What the path names.</returns>
    RepositoryEntryKind ReadEntryKind(string path);

    /// <summary>Reads a file's bytes, refusing a path outside the root's folder.</summary>
    /// <param name="path">The file's path, relative to the root.</param>
    /// <param name="cancellationToken">Cancels the read.</param>
    /// <returns>The file's content, which the caller disposes.</returns>
    ValueTask<RepositoryContent> ReadFileAsync(string path, CancellationToken cancellationToken);

    /// <summary>
    /// Reads the commit a ref names in the repository's history: the origin's branch of that name, as GitHub serves the
    /// branch, and otherwise a tag, a commit or a local branch.
    /// </summary>
    /// <param name="reference">The ref, as a link names it.</param>
    /// <param name="cancellationToken">Cancels the read.</param>
    /// <returns>The commit's ID, or null where the history holds no such ref.</returns>
    ValueTask<string?> ReadCommitAsync(string reference, CancellationToken cancellationToken);

    /// <summary>
    /// Starts what reads the history, where a repository holds it and it hasn't started, since a read of the history is
    /// to come. A read of the history starts it too.
    /// </summary>
    void PrepareHistoryReads();

    /// <summary>Reads the URL of the repository's origin remote.</summary>
    /// <param name="cancellationToken">Cancels the read.</param>
    /// <returns>The URL, or null where the root is in no repository, or its repository has no origin.</returns>
    ValueTask<string?> ReadOriginUrlAsync(CancellationToken cancellationToken);

    /// <summary>Reads what a path names at a commit, and the content of a file where it's asked for.</summary>
    /// <param name="commit">The commit's ID.</param>
    /// <param name="path">The path within the commit, relative to its root, with no leading or trailing slash.</param>
    /// <param name="readContent">Whether to read a file's content.</param>
    /// <param name="cancellationToken">Cancels the read.</param>
    /// <returns>What the path names, with the file's content where it was asked for, which the caller disposes.</returns>
    ValueTask<RepositoryObject> ReadObjectAsync(string commit, string path, bool readContent, CancellationToken cancellationToken);
}
