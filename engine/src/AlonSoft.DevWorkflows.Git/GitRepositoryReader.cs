using System.Buffers;
using System.Collections.Concurrent;
using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;
using Microsoft.Win32.SafeHandles;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>
/// Reads a repository's files from its working tree, or from its root's folder where no working tree holds it, and its
/// history through one <c>git cat-file --batch-command</c> process, started where a read of the history is to come. The
/// source that opens it starts the listing of the working tree's files as it opens the repository, side by side with its
/// own reads. A path names nothing where its real place, following each symbolic link or junction along it, is outside
/// the root's real place, and such a file is neither listed nor read.
/// </summary>
/// <param name="rootPath">The root's full path.</param>
/// <param name="listing">Where a working tree holds the root, and its repository doesn't ignore it, git's listing of its files.</param>
/// <param name="inRepository">Whether a repository holds the root.</param>
internal sealed class GitRepositoryReader(string rootPath, Task<GitRun>? listing, bool inRepository) : IRepositoryReader
{
    // Paths compare as the system's file systems do by default: ignoring case on Windows and macOS.
    private static readonly StringComparison PathComparison =
        OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;

    // What each full path the reader looked at names, and whether its real place is within the root's. It holds for the
    // reader's run, which reads the working tree as the run starts, and goes with the reader.
    private readonly ConcurrentDictionary<string, Entry> entries = new(OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal);

    private readonly Lazy<string> realRootPath = new(() => ReadRealPath(rootPath, 0), LazyThreadSafetyMode.ExecutionAndPublication);

    // The reader of the history, started on a thread of its own, as its process takes a while to start.
    private readonly Lazy<Task<GitObjectReader>>? objects = inRepository
        ? new(() => Task.Run(() => new GitObjectReader(rootPath), CancellationToken.None), LazyThreadSafetyMode.ExecutionAndPublication)
        : null;

    /// <inheritdoc />
    public string RootPath => rootPath;

    /// <inheritdoc />
    public bool HoldsHistory => objects is not null;

    /// <inheritdoc />
    public async ValueTask<IReadOnlyList<string>> ListFilesAsync(string extension, IReadOnlySet<string> skippedFolders, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(extension);
        ArgumentNullException.ThrowIfNull(skippedFolders);

        if (listing is not null)
        {
            return await ListTrackedAsync(listing, extension, cancellationToken).ConfigureAwait(false);
        }

        try
        {
            return Walk(extension, skippedFolders);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            throw new RepositoryReadException($"The files under {rootPath} couldn't be listed: {exception.Message}", exception);
        }
    }

    /// <inheritdoc />
    public RepositoryEntryKind ReadEntryKind(string path)
    {
        ArgumentNullException.ThrowIfNull(path);

        // A null character is in no path.
        if (path.Contains('\0', StringComparison.Ordinal))
        {
            return RepositoryEntryKind.None;
        }

        string? full = FullPathWithinRoot(path);
        return full is null ? RepositoryEntryKind.None : ReadEntry(full).Kind;
    }

    /// <inheritdoc />
    public async ValueTask<RepositoryContent> ReadFileAsync(string path, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(path);
        string? full = FullPathWithinRoot(path);

        if (full is null || !ReadEntry(full).Within)
        {
            throw new RepositoryReadException($"{path} resolves outside the root {rootPath}, where no file of the repository is.");
        }

        try
        {
            return await ReadAllAsync(full, cancellationToken).ConfigureAwait(false);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            throw new RepositoryReadException($"{full} couldn't be read: {exception.Message}", exception);
        }
    }

    /// <inheritdoc />
    public async ValueTask<string?> ReadOriginUrlAsync(CancellationToken cancellationToken)
    {
        if (objects is null)
        {
            return null;
        }

        GitRun origin = await GitProcess.RunAsync(rootPath, cancellationToken, "remote", "get-url", "origin").ConfigureAwait(false);

        // Git exits with 2 where the repository has no such remote.
        return origin.ExitCode switch
        {
            0 => origin.OutputText,
            2 => null,
            _ => throw new RepositoryReadException($"git couldn't read the origin remote of {rootPath}, exiting with {origin.ExitCode}: {origin.ErrorText}"),
        };
    }

    private static async Task<RepositoryContent> ReadAllAsync(string full, CancellationToken cancellationToken)
    {
        using SafeFileHandle handle = File.OpenHandle(full, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, FileOptions.Asynchronous);
        long length = RandomAccess.GetLength(handle);

        if (length > Array.MaxLength)
        {
            throw new IOException($"{full} holds {length} bytes, more than a file the engine reads can.");
        }

        byte[] rented = ArrayPool<byte>.Shared.Rent(Math.Max((int)length, 1));
        int read = 0;

        try
        {
            while (read < length)
            {
                int count = await RandomAccess.ReadAsync(handle, rented.AsMemory(read, (int)length - read), read, cancellationToken).ConfigureAwait(false);

                if (count == 0)
                {
                    break;
                }

                read += count;
            }
        }
        catch
        {
            ArrayPool<byte>.Shared.Return(rented);
            throw;
        }

        return new RepositoryContent(rented, read);
    }

    /// <inheritdoc />
    public void PrepareHistoryReads() => _ = objects?.Value;

    /// <inheritdoc />
    public async ValueTask<string?> ReadCommitAsync(string reference, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(reference);

        if (objects is null || !GitObjectReader.CanName(reference))
        {
            return null;
        }

        GitObjectReader history = await objects.Value.ConfigureAwait(false);

        foreach (string revision in (string[])[$"refs/remotes/origin/{reference}^{{commit}}", $"{reference}^{{commit}}"])
        {
            GitObjectInfo info = await history.ReadInfoAsync(revision, cancellationToken).ConfigureAwait(false);

            if (info.Found)
            {
                return info.ObjectId;
            }
        }

        return null;
    }

    /// <inheritdoc />
    public async ValueTask<RepositoryObject> ReadObjectAsync(string commit, string path, bool readContent, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(commit);
        ArgumentNullException.ThrowIfNull(path);
        string name = $"{commit}:{path}";

        if (objects is null || !GitObjectReader.CanName(name))
        {
            return new RepositoryObject(RepositoryEntryKind.None, null);
        }

        GitObjectReader history = await objects.Value.ConfigureAwait(false);
        GitObjectInfo info = await history.ReadInfoAsync(name, cancellationToken).ConfigureAwait(false);
        RepositoryEntryKind kind = !info.Found ? RepositoryEntryKind.None : info.Type switch
        {
            "blob" => RepositoryEntryKind.File,
            "tree" => RepositoryEntryKind.Folder,
            _ => RepositoryEntryKind.Other,
        };

        RepositoryContent? content = readContent && kind == RepositoryEntryKind.File
            ? await history.ReadContentAsync(info.ObjectId, cancellationToken).ConfigureAwait(false)
            : null;
        return new RepositoryObject(kind, content);
    }

    /// <inheritdoc />
    public async ValueTask DisposeAsync()
    {
        await GitRepositorySource.EndAsync(listing, objects is { IsValueCreated: true } ? objects.Value : null).ConfigureAwait(false);
    }

    // The full path of a path relative to the root, or null where it resolves outside the root's folder, as a drive or a
    // rooted segment does on Windows, where combining the two takes the path alone.
    private string? FullPathWithinRoot(string path)
    {
        string full = Path.GetFullPath(Path.Combine(rootPath, path));
        bool within = full.StartsWith(rootPath, PathComparison)
            && (full.Length == rootPath.Length || Path.EndsInDirectorySeparator(rootPath) || full[rootPath.Length] == Path.DirectorySeparatorChar);
        return within ? full : null;
    }

    // What a full path within the root's folder names, and whether its real place is within the root's: each folder on the
    // way is looked at once, and a link's target is followed to its real place.
    private Entry ReadEntry(string full) => entries.TryGetValue(full, out Entry entry) ? entry : entries.GetOrAdd(full, ReadUncachedEntry(full));

    private Entry ReadUncachedEntry(string full)
    {
        if (full.Length <= rootPath.Length)
        {
            return new Entry(RepositoryEntryKind.Folder, Within: true);
        }

        Entry folder = ReadEntry(Path.GetDirectoryName(full)!);

        if (!folder.Within || folder.Kind != RepositoryEntryKind.Folder)
        {
            return new Entry(RepositoryEntryKind.None, folder.Within);
        }

        try
        {
            FileInfo info = new(full);
            FileAttributes attributes = info.Attributes;

            if ((int)attributes == -1)
            {
                return new Entry(RepositoryEntryKind.None, Within: true);
            }

            if (!attributes.HasFlag(FileAttributes.ReparsePoint) || info.LinkTarget is null)
            {
                return new Entry(attributes.HasFlag(FileAttributes.Directory) ? RepositoryEntryKind.Folder : RepositoryEntryKind.File, Within: true);
            }

            // A symbolic link or a junction: it names what its real place holds, where that's within the root's.
            string real = ReadRealPath(full, 0);
            string realRoot = realRootPath.Value;
            bool within = real.StartsWith(realRoot, PathComparison)
                && (real.Length == realRoot.Length || Path.EndsInDirectorySeparator(realRoot) || real[realRoot.Length] == Path.DirectorySeparatorChar);

            return !within ? new Entry(RepositoryEntryKind.None, Within: false)
                : Directory.Exists(real) ? new Entry(RepositoryEntryKind.Folder, Within: true)
                : File.Exists(real) ? new Entry(RepositoryEntryKind.File, Within: true)
                : new Entry(RepositoryEntryKind.None, Within: true);
        }
        catch (IOException)
        {
            // A link that leads around a loop names nothing.
            return new Entry(RepositoryEntryKind.None, Within: false);
        }
    }

    // A full path's real place: each symbolic link or junction along it replaced by its target's real place.
    private static string ReadRealPath(string full, int depth)
    {
        string volume = Path.GetPathRoot(full) ?? string.Empty;
        string[] segments = full[volume.Length..].Split([Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar], StringSplitOptions.RemoveEmptyEntries);
        string current = volume;

        for (int index = 0; index < segments.Length; index++)
        {
            string next = Path.Join(current, segments[index]);
            FileInfo info = new(next);
            FileAttributes attributes = info.Attributes;

            // Past a part that doesn't exist, no part is a link.
            if ((int)attributes == -1)
            {
                return Path.Join([current, .. segments[index..]]);
            }

            if (attributes.HasFlag(FileAttributes.ReparsePoint) && info.ResolveLinkTarget(returnFinalTarget: true) is { } target)
            {
                if (depth >= 40)
                {
                    throw new IOException($"{next} leads through more than 40 links.");
                }

                next = ReadRealPath(Path.GetFullPath(target.FullName), depth + 1);
            }

            current = next;
        }

        return current;
    }

    // The files git holds under the root, tracked or untracked and not ignored, that exist.
    private async Task<IReadOnlyList<string>> ListTrackedAsync(Task<GitRun> listing, string extension, CancellationToken cancellationToken)
    {
        GitRun listed = await listing.WaitAsync(cancellationToken).ConfigureAwait(false);

        if (listed.ExitCode != 0)
        {
            throw new RepositoryReadException($"git couldn't list the files under {rootPath}, exiting with {listed.ExitCode}: {listed.ErrorText}");
        }

        List<string> files = [];
        HashSet<string> seen = new(StringComparer.Ordinal);
        ReadOnlySpan<byte> output = listed.Output;

        foreach (Range range in output.Split((byte)0))
        {
            ReadOnlySpan<byte> entry = output[range];

            if (entry.IsEmpty)
            {
                continue;
            }

            string path = Encoding.UTF8.GetString(entry);

            // A tracked file deleted from the working tree is listed too, and left out, and a conflicted one once.
            if (Path.GetExtension(path).Equals(extension, StringComparison.OrdinalIgnoreCase) && seen.Add(path) && FullPathWithinRoot(path) is { } full && ReadEntry(full).Kind == RepositoryEntryKind.File)
            {
                files.Add(path);
            }
        }

        return files;
    }

    // Every file under the root, past the folders skipped and links to folders.
    private List<string> Walk(string extension, IReadOnlySet<string> skippedFolders)
    {
        List<string> files = [];
        Stack<string> folders = new([rootPath]);
        EnumerationOptions options = new() { AttributesToSkip = 0, IgnoreInaccessible = false, RecurseSubdirectories = false };

        while (folders.Count > 0)
        {
            DirectoryInfo folder = new(folders.Pop());

            foreach (FileSystemInfo entry in folder.EnumerateFileSystemInfos("*", options))
            {
                if (entry is DirectoryInfo)
                {
                    if (!skippedFolders.Contains(entry.Name) && entry.LinkTarget is null)
                    {
                        folders.Push(entry.FullName);
                    }
                }
                else if (entry.Extension.Equals(extension, StringComparison.OrdinalIgnoreCase) && ReadEntry(entry.FullName).Kind == RepositoryEntryKind.File)
                {
                    files.Add(Path.GetRelativePath(rootPath, entry.FullName).Replace('\\', '/'));
                }
            }
        }

        return files;
    }

    // What a path names, and whether its real place is within the root's.
    private readonly record struct Entry(RepositoryEntryKind Kind, bool Within);
}
