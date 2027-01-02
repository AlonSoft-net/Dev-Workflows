using System.ComponentModel;
using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.Core.Infrastructure.Projects;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;
using AlonSoft.DevWorkflows.Git.Native;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>
/// Reads the project a folder is in from git's own files: the nearest <c>.git</c> above it, a folder in a repository's
/// main worktree, and a file in a linked worktree or a submodule, whose <c>gitdir</c> names the repository's git
/// directory or its <c>commondir</c>. A project is named by its repository's common git directory, or by the folder that
/// holds it where that's a <c>.git</c> folder, as a main worktree's is, as its final path, with every link, junction and
/// short name resolved.
/// </summary>
internal sealed class ProjectReader : IProjectReader
{
    /// <inheritdoc />
    public string ReadProject(string folder)
    {
        try
        {
            string start = ReadFinalPath(folder);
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
            throw new RepositoryReadException($"The project the folder {folder} is in can't be read: {exception.Message}", exception);
        }
    }

    // The repository a worktree whose .git is a file belongs to: its gitdir's commondir, or the gitdir itself where it has
    // none, as a submodule's checkout's doesn't, and the folder that holds it where it's a .git folder.
    private static string ReadLinkedRepository(string worktree, string gitFile)
    {
        string line = File.ReadLines(gitFile).FirstOrDefault() ?? "";
        const string Prefix = "gitdir:";
        if (!line.StartsWith(Prefix, StringComparison.Ordinal))
        {
            throw new RepositoryReadException($"{gitFile} names no gitdir, so the project it's in can't be read.");
        }

        string gitDirectory = Path.TrimEndingDirectorySeparator(Path.GetFullPath(line[Prefix.Length..].Trim(), worktree));
        string commonFile = Path.Combine(gitDirectory, "commondir");
        string common = File.Exists(commonFile)
            ? Path.TrimEndingDirectorySeparator(Path.GetFullPath(File.ReadAllText(commonFile).Trim(), gitDirectory))
            : gitDirectory;
        return Path.GetFileName(common) == ".git" ? Path.GetDirectoryName(common)! : common;
    }

    // A folder's final path as the platform compares it: Windows' and macOS's file systems ignore case.
    private static string Normalize(string path)
    {
        string final = ReadFinalPath(path);
        return OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? final.ToUpperInvariant() : final;
    }

    // The folder's full path with every link, junction and short name resolved, without a trailing separator.
    private static string ReadFinalPath(string folder)
    {
        string full = Path.GetFullPath(folder);
        string final = OperatingSystem.IsWindows() ? ReadWindowsFinalPath(full) : ReadUnixFinalPath(full);
        return Path.TrimEndingDirectorySeparator(final);
    }

    // The final path Windows gives the folder's handle, without the \\?\ prefix it gives every path.
    private static string ReadWindowsFinalPath(string folder)
    {
        nint handle = Kernel32.CreateFile(folder, 0, Kernel32.ShareEverything, 0, Kernel32.OpenExisting, Kernel32.BackupSemantics, 0);
        if (handle == Kernel32.InvalidHandle)
        {
            throw new IOException($"{folder} can't be opened: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        try
        {
            char[] buffer = new char[512];
            while (true)
            {
                int length = Kernel32.GetFinalPathNameByHandle(handle, buffer, buffer.Length, 0);
                if (length == 0)
                {
                    throw new IOException($"{folder}'s final path can't be read: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
                }

                if (length < buffer.Length)
                {
                    string final = new(buffer, 0, length);
                    return final.StartsWith(@"\\?\UNC\", StringComparison.Ordinal) ? @"\\" + final[8..]
                        : final.StartsWith(@"\\?\", StringComparison.Ordinal) ? final[4..]
                        : final;
                }

                buffer = new char[length];
            }
        }
        finally
        {
            _ = Kernel32.CloseHandle(handle);
        }
    }

    private static string ReadUnixFinalPath(string folder)
    {
        nint resolved = LibC.ResolvePath(folder, 0);
        if (resolved == 0)
        {
            throw new IOException($"{folder}'s final path can't be read: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        try
        {
            return Marshal.PtrToStringUTF8(resolved)!;
        }
        finally
        {
            LibC.Free(resolved);
        }
    }
}
