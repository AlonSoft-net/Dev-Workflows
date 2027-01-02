using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Machine.Native;

/// <summary>
/// The C library's calls that start a run's process in a process group of its own, wait for it and
/// end the group. The constants that differ take macOS's value there and Linux's elsewhere.
/// </summary>
internal static unsafe partial class LibC
{
    /// <summary><c>POSIX_SPAWN_SETPGROUP</c>, the same on Linux and macOS.</summary>
    public const short SpawnSetProcessGroup = 0x02;

    public const int SignalInterrupt = 2;
    public const int SignalKill = 9;
    public const int SignalTerminate = 15;
    public const int Interrupted = 4;

    /// <summary>The <c>si_code</c> of a child's stop, <c>CLD_STOPPED</c>.</summary>
    public const int ChildStopped = 5;

    public static int WaitExited => OperatingSystem.IsMacOS() ? 0x04 : 4;
    public static int WaitStopped => OperatingSystem.IsMacOS() ? 0x08 : 2;
    public static int WaitNoWait => OperatingSystem.IsMacOS() ? 0x20 : 0x01000000;

    /// <summary><c>P_PID</c>: <c>waitid</c> waits for the one process whose ID it's given.</summary>
    public const int WaitForProcess = 1;

    /// <summary><c>WNOHANG</c>: <c>waitid</c> returns at once where no process has changed.</summary>
    public const int WaitNoHang = 1;

    /// <summary>Room for a <c>siginfo_t</c>: 128 bytes on Linux, 104 on macOS.</summary>
    public const int SignalInformationSize = 128;

    /// <summary><c>siginfo_t</c>'s <c>si_code</c>, the same on both.</summary>
    public const int SignalCodeOffset = 8;

    /// <summary><c>siginfo_t</c>'s <c>si_status</c>: the exit code, or the signal that ended or stopped the child.</summary>
    public static int SignalStatusOffset => OperatingSystem.IsMacOS() ? 20 : 24;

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

    /// <summary>Signals one process: the probe interrupts itself through it, as the engine's interrupt arrives.</summary>
    [LibraryImport("libc", EntryPoint = "kill", SetLastError = true)]
    public static partial int Kill(int processId, int signal);

    [LibraryImport("libc", EntryPoint = "killpg", SetLastError = true)]
    public static partial int KillProcessGroup(int processGroup, int signal);

    [LibraryImport("libc", EntryPoint = "waitid", SetLastError = true)]
    public static partial int WaitId(int idType, int id, byte* information, int options);
}
