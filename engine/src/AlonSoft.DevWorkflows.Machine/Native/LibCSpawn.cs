using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Machine.Native;

/// <summary>
/// The C library's calls that start a run's process in a process group of its own, give the group the terminal, wait
/// for it and end the group. The constants that differ take macOS's value there and Linux's elsewhere.
/// </summary>
internal static unsafe partial class LibC
{
    /// <summary><c>POSIX_SPAWN_SETPGROUP</c>, the same on Linux and macOS.</summary>
    public const short SpawnSetProcessGroup = 0x02;

    public const int SignalInterrupt = 2;
    public const int SignalKill = 9;
    public const int SignalTerminate = 15;
    public const int NoSuchProcess = 3;
    public const int Interrupted = 4;
    public const int NoChild = 10;
    public const int NoSuchFile = 2;
    public const int NotExecutable = 8;
    public const int PermissionDenied = 13;
    public const int SignalTerminalInput = 21;
    public const int SignalTerminalOutput = 22;

    /// <summary>The controlling terminal of the process that opens it, whichever of its descriptors is it, or none.</summary>
    public const string ControllingTerminal = "/dev/tty";

    /// <summary><c>P_PID</c>: <c>waitid</c> waits for the one process whose ID it's given.</summary>
    public const int WaitForProcess = 1;

    /// <summary><c>WNOHANG</c>: <c>waitid</c> returns at once where no process has changed.</summary>
    public const int WaitNoHang = 1;

    /// <summary>The <c>si_code</c>s of a child's change: <c>CLD_EXITED</c>, <c>CLD_KILLED</c>, <c>CLD_DUMPED</c> and <c>CLD_STOPPED</c>.</summary>
    public const int ChildExited = 1;
    public const int ChildKilled = 2;
    public const int ChildDumped = 3;
    public const int ChildStopped = 5;

    /// <summary>Room for a <c>siginfo_t</c>: 128 bytes on Linux, 104 on macOS.</summary>
    public const int SignalInformationSize = 128;

    /// <summary>Room for a <c>sigset_t</c>: 128 bytes on Linux, 4 on macOS.</summary>
    public const int SignalSetSize = 128;

    /// <summary><c>siginfo_t</c>'s <c>si_code</c>, the same on both.</summary>
    public const int SignalCodeOffset = 8;

    public static int WaitExited => OperatingSystem.IsMacOS() ? 0x04 : 4;
    public static int WaitStopped => OperatingSystem.IsMacOS() ? 0x08 : 2;
    public static int WaitNoWait => OperatingSystem.IsMacOS() ? 0x20 : 0x01000000;
    public static int SignalBlock => OperatingSystem.IsMacOS() ? 1 : 0;
    public static int SignalSetMask => OperatingSystem.IsMacOS() ? 3 : 2;
    public static int SignalContinue => OperatingSystem.IsMacOS() ? 19 : 18;

    /// <summary><c>O_RDONLY | O_CLOEXEC</c>: <c>open</c> opens a file to read, and the processes the engine starts don't get it.</summary>
    public static int OpenToReadAlone => OperatingSystem.IsMacOS() ? 0x01000000 : 0x80000;

    /// <summary><c>siginfo_t</c>'s <c>si_pid</c>.</summary>
    public static int SignalProcessIdOffset => OperatingSystem.IsMacOS() ? 12 : 16;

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

    [LibraryImport("libc", EntryPoint = "killpg", SetLastError = true)]
    public static partial int KillProcessGroup(int processGroup, int signal);

    [LibraryImport("libc", EntryPoint = "waitid", SetLastError = true)]
    public static partial int WaitId(int idType, int id, byte* information, int options);

    [LibraryImport("libc", EntryPoint = "open", StringMarshalling = StringMarshalling.Utf8, SetLastError = true)]
    public static partial int Open(string path, int flags);

    [LibraryImport("libc", EntryPoint = "close")]
    public static partial int Close(int descriptor);

    [LibraryImport("libc", EntryPoint = "tcgetpgrp", SetLastError = true)]
    public static partial int ReadTerminalProcessGroup(int descriptor);

    [LibraryImport("libc", EntryPoint = "tcsetpgrp", SetLastError = true)]
    public static partial int SetTerminalProcessGroup(int descriptor, int processGroup);

    [LibraryImport("libc", EntryPoint = "getpgrp")]
    public static partial int ReadProcessGroup();

    [LibraryImport("libc", EntryPoint = "sigemptyset")]
    public static partial int SignalSetEmpty(byte* set);

    [LibraryImport("libc", EntryPoint = "sigaddset")]
    public static partial int SignalSetAdd(byte* set, int signal);

    [LibraryImport("libc", EntryPoint = "pthread_sigmask")]
    public static partial int SetThreadSignalMask(int how, byte* set, byte* previous);
}
