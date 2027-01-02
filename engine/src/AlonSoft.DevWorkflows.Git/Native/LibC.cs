using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Git.Native;

/// <summary>The C library's calls git's adapter makes on Linux and macOS, through source-generated marshalling.</summary>
internal static partial class LibC
{
    /// <summary>The path with every link resolved, in memory the caller frees, or zero where it can't be.</summary>
    [LibraryImport("libc", EntryPoint = "realpath", SetLastError = true, StringMarshalling = StringMarshalling.Utf8)]
    public static partial nint ResolvePath(string path, nint resolved);

    [LibraryImport("libc", EntryPoint = "free")]
    public static partial void Free(nint memory);
}
