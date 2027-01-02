using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Machine.Native;

/// <summary>The C library's calls that start a run's process in a process group of its own, wait for it and end the group.</summary>
internal static unsafe partial class LibC
{
    /// <summary><c>POSIX_SPAWN_SETPGROUP</c>, the same on Linux and macOS.</summary>
    public const short SpawnSetProcessGroup = 0x02;

    public const int SignalInterrupt = 2;
    public const int SignalKill = 9;
    public const int SignalTerminate = 15;
    public const int NoSuchProcess = 3;
    public const int Interrupted = 4;

    /// <summary>Room for a <c>posix_spawnattr_t</c>: 336 bytes on Linux, a pointer on macOS.</summary>
    public const int SpawnAttributesSize = 1024;

    [LibraryImport("libc", EntryPoint = "posix_spawnattr_init")]
    public static partial int SpawnAttributesInitialize(nint attributes);

    [LibraryImport("libc", EntryPoint = "posix_spawnattr_destroy")]
    public static partial int SpawnAttributesDestroy(nint attributes);

    [LibraryImport("libc", EntryPoint = "posix_spawnattr_setflags")]
    public static partial int SpawnAttributesSetFlags(nint attributes, short flags);

    [LibraryImport("libc", EntryPoint = "posix_spawnattr_setpgroup")]
    public static partial int SpawnAttributesSetProcessGroup(nint attributes, int processGroup);

    [LibraryImport("libc", EntryPoint = "posix_spawn", StringMarshalling = StringMarshalling.Utf8)]
    public static partial int Spawn(out int processId, string path, nint fileActions, nint attributes, nint* arguments, nint* environment);

    [LibraryImport("libc", EntryPoint = "wait4", SetLastError = true)]
    public static partial int Wait4(int processId, out int status, int options, out ResourceUsage usage);

    [LibraryImport("libc", EntryPoint = "killpg", SetLastError = true)]
    public static partial int KillProcessGroup(int processGroup, int signal);
}
