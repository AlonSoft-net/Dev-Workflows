using System.Runtime.InteropServices;
using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>What a folder's entry is, read from the entry itself and never from where a link leads.</summary>
internal enum FolderEntryKind
{
    /// <summary>A folder, never a link to one.</summary>
    Folder,

    /// <summary>A regular file.</summary>
    File,

    /// <summary>A symbolic link or a junction, wherever it leads.</summary>
    Link,

    /// <summary>Anything else a folder holds, such as a pipe or a device.</summary>
    Other,
}

/// <summary>
/// Lists a folder's entries, each classified from its own entry, so the listing looks at no place a link leads. On Linux
/// and macOS it reads the folder through the C library's <c>readdir</c>, and on Windows through .NET's enumeration.
/// </summary>
internal static class FolderListing
{
    // The entry types readdir reports, as <dirent.h> defines them on Linux and macOS.
    private const byte UnknownType = 0;
    private const byte FolderType = 4;
    private const byte FileType = 8;
    private const byte LinkType = 10;

    /// <summary>Reads the entries of a folder, past its <c>.</c> and <c>..</c>.</summary>
    /// <param name="folder">The folder's full path.</param>
    /// <returns>Each entry's name and kind, in the order the file system lists them.</returns>
    /// <exception cref="UnauthorizedAccessException">The process may not read the folder.</exception>
    /// <exception cref="IOException">The folder couldn't be read.</exception>
    public static List<(string Name, FolderEntryKind Kind)> Read(string folder)
    {
        ArgumentNullException.ThrowIfNull(folder);

        return OperatingSystem.IsWindows() ? ReadThroughEnumeration(folder) : ReadThroughLibrary(folder);
    }

    private static List<(string Name, FolderEntryKind Kind)> ReadThroughEnumeration(string folder)
    {
        EnumerationOptions options = new() { AttributesToSkip = 0, IgnoreInaccessible = false, RecurseSubdirectories = false };
        List<(string Name, FolderEntryKind Kind)> entries = [];

        foreach (FileSystemInfo entry in new DirectoryInfo(folder).EnumerateFileSystemInfos("*", options))
        {
            FolderEntryKind kind = entry.LinkTarget is not null ? FolderEntryKind.Link
                : entry is DirectoryInfo ? FolderEntryKind.Folder
                : FolderEntryKind.File;
            entries.Add((entry.Name, kind));
        }

        return entries;
    }

    private static List<(string Name, FolderEntryKind Kind)> ReadThroughLibrary(string folder)
    {
        // Where struct dirent holds d_type and d_name: after d_ino, d_off and d_reclen on 64-bit Linux, and after
        // d_ino, d_seekoff, d_reclen and d_namlen on macOS.
        (int typeOffset, int nameOffset) = OperatingSystem.IsMacOS() ? (20, 21)
            : OperatingSystem.IsLinux() && nint.Size == 8 ? (18, 19)
            : throw new EngineFailureException($"The engine lists a folder on Linux only in a 64-bit process, and otherwise on macOS and Windows alone, not on {RuntimeInformation.OSDescription}.");
        byte[] path = Encoding.UTF8.GetBytes(folder + '\0');

        // macOS on x64 names the calls that read struct dirent with its 64-bit inode apart from the older ones.
        bool inode64Names = OperatingSystem.IsMacOS() && RuntimeInformation.ProcessArchitecture == Architecture.X64;
        nint directory = inode64Names ? OpenFolderWithInode64(path) : OpenFolder(path);

        if (directory == 0)
        {
            throw ReadFailure(folder, Marshal.GetLastPInvokeError());
        }

        try
        {
            List<(string Name, FolderEntryKind Kind)> entries = [];

            while (true)
            {
                Marshal.SetLastPInvokeError(0);
                nint entry = inode64Names ? ReadNextEntryWithInode64(directory) : ReadNextEntry(directory);

                if (entry == 0)
                {
                    int error = Marshal.GetLastPInvokeError();
                    return error == 0 ? entries : throw ReadFailure(folder, error);
                }

                string name = Marshal.PtrToStringUTF8(entry + nameOffset)!;

                if (name is "." or "..")
                {
                    continue;
                }

                FolderEntryKind kind = Marshal.ReadByte(entry, typeOffset) switch
                {
                    FolderType => FolderEntryKind.Folder,
                    FileType => FolderEntryKind.File,
                    LinkType => FolderEntryKind.Link,
                    UnknownType => ReadUnknownKind(Path.Join(folder, name)),
                    _ => FolderEntryKind.Other,
                };
                entries.Add((name, kind));
            }
        }
        finally
        {
            _ = CloseFolder(directory);
        }
    }

    // A file system that doesn't report an entry's type leaves it to be read from the entry: a link by its own contents,
    // and anything else from itself, since it leads nowhere.
    private static FolderEntryKind ReadUnknownKind(string path)
    {
        FileInfo entry = new(path);

        if (entry.LinkTarget is not null)
        {
            return FolderEntryKind.Link;
        }

        FileAttributes attributes = entry.Attributes;
        return (int)attributes == -1 ? FolderEntryKind.Other
            : attributes.HasFlag(FileAttributes.Directory) ? FolderEntryKind.Folder
            : FolderEntryKind.File;
    }

    private static Exception ReadFailure(string folder, int error)
    {
        string message = $"{folder} couldn't be listed: {Marshal.GetPInvokeErrorMessage(error)}";

        // EPERM and EACCES, which Linux and macOS number alike.
        return error is 1 or 13 ? new UnauthorizedAccessException(message) : new IOException(message);
    }

    [DllImport("libc", EntryPoint = "opendir", SetLastError = true)]
    private static extern nint OpenFolder(byte[] path);

    [DllImport("libc", EntryPoint = "readdir", SetLastError = true)]
    private static extern nint ReadNextEntry(nint directory);

    [DllImport("libc", EntryPoint = "opendir$INODE64", SetLastError = true)]
    private static extern nint OpenFolderWithInode64(byte[] path);

    [DllImport("libc", EntryPoint = "readdir$INODE64", SetLastError = true)]
    private static extern nint ReadNextEntryWithInode64(nint directory);

    [DllImport("libc", EntryPoint = "closedir")]
    private static extern int CloseFolder(nint directory);
}
