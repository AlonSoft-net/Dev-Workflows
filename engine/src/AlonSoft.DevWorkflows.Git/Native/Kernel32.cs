using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Git.Native;

/// <summary>The Windows calls git's adapter makes, through source-generated marshalling.</summary>
internal static partial class Kernel32
{
    /// <summary><c>FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE</c>: a handle that keeps no one else out.</summary>
    public const uint ShareEverything = 0x7;
    public const uint OpenExisting = 3;

    /// <summary><c>FILE_FLAG_BACKUP_SEMANTICS</c>, with which a folder opens.</summary>
    public const uint BackupSemantics = 0x02000000;
    public const nint InvalidHandle = -1;

    [LibraryImport("kernel32.dll", EntryPoint = "CreateFileW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    public static partial nint CreateFile(
        string name, uint desiredAccess, uint shareMode, nint securityAttributes, uint creationDisposition, uint flags, nint template);

    [LibraryImport("kernel32.dll", EntryPoint = "GetFinalPathNameByHandleW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    public static partial int GetFinalPathNameByHandle(nint file, [Out] char[] path, int length, uint flags);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool CloseHandle(nint handle);
}
