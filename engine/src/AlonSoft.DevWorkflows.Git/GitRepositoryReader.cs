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
/// <param name="realRootPath">The root's real place, as <see cref="ReadRealRootPath"/> reads it.</param>
/// <param name="listing">Where a working tree holds the root, and its repository doesn't ignore it, git's listing of its files.</param>
/// <param name="inRepository">Whether a repository holds the root.</param>
/// <param name="fileBuffers">
/// The pool of the buffers of the files the reader reads, from the working tree and the history, which
/// <see cref="RepositoryContent.CreateFileBufferPool"/> made for the reader's run alone.
/// </param>
internal sealed class GitRepositoryReader(string rootPath, string realRootPath, Task<GitRun>? listing, bool inRepository, ArrayPool<byte> fileBuffers) : IRepositoryReader
{
    // Paths compare as the system's file systems do by default: ignoring case on Windows and macOS.
    private static readonly StringComparison PathComparison =
        OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;

    // What each full path the reader looked at names, and whether its real place is within the root's. It holds for the
    // reader's run, which reads the working tree as the run starts, and goes with the reader.
    private readonly ConcurrentDictionary<string, Entry> entries = new(OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal);

    // The reader of the history, started on a thread of its own, as its process takes a while to start.
    private readonly Lazy<Task<GitObjectReader>>? objects = inRepository
        ? new(() => Task.Run(() => new GitObjectReader(rootPath, fileBuffers), CancellationToken.None), LazyThreadSafetyMode.ExecutionAndPublication)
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

        Entry entry = full is null ? new Entry(RepositoryEntryKind.None, Within: false, null) : ReadEntry(full);

        if (!entry.Within)
        {
            throw new RepositoryReadException($"{path} resolves outside the root {rootPath}, where no file of the repository is.");
        }

        // The file read is the very place whose containment was checked, with no link left along it to follow.
        full = entry.RealPath ?? full!;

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

    private async Task<RepositoryContent> ReadAllAsync(string full, CancellationToken cancellationToken)
    {
        using SafeFileHandle handle = File.OpenHandle(full, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, FileOptions.Asynchronous);
        long length = RandomAccess.GetLength(handle);

        if (length > Array.MaxLength)
        {
            throw new IOException($"{full} holds {length} bytes, more than a file the engine reads can.");
        }

        byte[] rented = fileBuffers.Rent(Math.Max((int)length, 1));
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
            fileBuffers.Return(rented);
            throw;
        }

        return new RepositoryContent(rented, read, fileBuffers);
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

    /// <summary>
    /// Reads a root's real place: each symbolic link or junction along it followed, and each <c>..</c> taken from the real
    /// place before it, as <c>realpath(3)</c> reads it.
    /// </summary>
    /// <param name="rootPath">The root's full path, of a folder that exists.</param>
    /// <returns>The real place.</returns>
    /// <exception cref="RepositoryReadException">The root's place can't be read, or leads around a loop.</exception>
    public static string ReadRealRootPath(string rootPath)
    {
        string volume = Path.GetPathRoot(rootPath) ?? string.Empty;
        int links = 0;

        try
        {
            return ReadRealPath(volume, rootPath[volume.Length..], ref links, out _)
                ?? throw new RepositoryReadException(RepositoryReadFailure.RootNotFound, $"The root {rootPath} isn't a folder that exists.");
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            throw new RepositoryReadException($"The root {rootPath}'s real place couldn't be read: {exception.Message}", exception);
        }
    }

    // What a full path within the root's folder names, whether its real place is within the root's, and that real place:
    // each folder on the way is looked at once, and a link is followed to its real place.
    private Entry ReadEntry(string full) => entries.TryGetValue(full, out Entry entry) ? entry : entries.GetOrAdd(full, ReadUncachedEntry(full));

    private Entry ReadUncachedEntry(string full)
    {
        if (full.Length <= rootPath.Length)
        {
            return new Entry(RepositoryEntryKind.Folder, Within: true, realRootPath);
        }

        Entry folder = ReadEntry(Path.GetDirectoryName(full)!);

        if (!folder.Within || folder.Kind != RepositoryEntryKind.Folder)
        {
            return new Entry(RepositoryEntryKind.None, folder.Within, null);
        }

        try
        {
            int links = 0;
            string? real = ReadRealPath(folder.RealPath!, Path.GetFileName(full), ref links, out FileAttributes attributes);

            if (real is null)
            {
                return new Entry(RepositoryEntryKind.None, Within: true, null);
            }

            bool within = real.StartsWith(realRootPath, PathComparison)
                && (real.Length == realRootPath.Length || Path.EndsInDirectorySeparator(realRootPath) || real[realRootPath.Length] == Path.DirectorySeparatorChar);

            if (!within)
            {
                return new Entry(RepositoryEntryKind.None, Within: false, null);
            }

            // A path that ends at a link or a .. is looked at where it leads.
            if ((int)attributes == -1)
            {
                attributes = new FileInfo(real).Attributes;
            }

            RepositoryEntryKind kind = (int)attributes == -1 ? RepositoryEntryKind.None
                : attributes.HasFlag(FileAttributes.Directory) ? RepositoryEntryKind.Folder
                : RepositoryEntryKind.File;
            return new Entry(kind, Within: true, real);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            // A path the check may not look at, or whose links lead around a loop, names nothing.
            return new Entry(RepositoryEntryKind.None, Within: false, null);
        }
    }

    // The real place of a path relative to a real folder: each part that's a symbolic link or a junction is replaced by its
    // target, read from the link's own real folder, and each .. climbs from the real place before it. Null where a part
    // doesn't exist. The attributes are the last part's, where it was neither a link nor a .., and -1 otherwise.
    private static string? ReadRealPath(string realFolder, string path, ref int links, out FileAttributes lastAttributes)
    {
        Stack<string> parts = new();
        PushParts(parts, path);
        string current = realFolder;
        lastAttributes = (FileAttributes)(-1);

        while (parts.Count > 0)
        {
            string part = parts.Pop();

            if (part == ".")
            {
                continue;
            }

            if (part == "..")
            {
                current = Path.GetDirectoryName(current) ?? current;
                lastAttributes = (FileAttributes)(-1);
                continue;
            }

            string next = Path.Join(current, part);
            FileInfo info = new(next);
            FileAttributes attributes = info.Attributes;

            if ((int)attributes == -1)
            {
                return null;
            }

            if (attributes.HasFlag(FileAttributes.ReparsePoint) && info.LinkTarget is { } target)
            {
                if (++links > 40)
                {
                    throw new IOException($"{next} leads through more than 40 links.");
                }

                if (Path.IsPathRooted(target))
                {
                    // A target rooted without its volume, as \folder is on Windows, starts at the root of the link's own
                    // volume, where Windows follows it, whatever the process's current drive.
                    string root = Path.GetPathRoot(target)!;
                    current = Path.IsPathFullyQualified(target) ? root : Path.GetPathRoot(current)!;
                    PushParts(parts, target[root.Length..]);
                }
                else
                {
                    PushParts(parts, target);
                }

                lastAttributes = (FileAttributes)(-1);
                continue;
            }

            current = next;
            lastAttributes = attributes;
        }

        return current;
    }

    // Puts a path's parts on a stack, its first part on top.
    private static void PushParts(Stack<string> parts, string path)
    {
        string[] split = path.Split([Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar], StringSplitOptions.RemoveEmptyEntries);

        for (int index = split.Length - 1; index >= 0; index--)
        {
            parts.Push(split[index]);
        }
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

    // What a path names, whether its real place is within the root's, and that real place, where the path names something.
    private readonly record struct Entry(RepositoryEntryKind Kind, bool Within, string? RealPath);
}
