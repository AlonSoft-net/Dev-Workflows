using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Machine.Native;

// The structures' fields are written by the system, never by the engine.
#pragma warning disable CS0649

/// <summary>The macOS calls the machine adapter makes to read the machine's load, through source-generated marshalling.</summary>
internal static partial class Mach
{
    /// <summary><c>KERN_SUCCESS</c>.</summary>
    public const int KernelSuccess = 0;

    /// <summary><c>RUSAGE_INFO_V1</c>: a process's usage, with its waited-for children's.</summary>
    public const int ResourceUsageVersion1 = 1;

    /// <summary><c>ESRCH</c>: no such process.</summary>
    public const int NoSuchProcess = 3;

    /// <summary>The IDs of a process group's processes, in the buffer given, zeroed first, where the count it gives reaches no further.</summary>
    [LibraryImport("libc", EntryPoint = "proc_listpgrppids", SetLastError = true)]
    public static unsafe partial int ListProcessGroup(int processGroup, int* buffer, int bufferSize);

    [LibraryImport("libc", EntryPoint = "proc_pid_rusage", SetLastError = true)]
    public static partial int ReadProcessUsage(int processId, int flavor, out ProcessUsageInformation information);

    [LibraryImport("libc", EntryPoint = "mach_timebase_info")]
    public static partial int ReadTimebase(out Timebase timebase);

    /// <summary><c>mach_timebase_info_data_t</c>: the nanoseconds of a tick of the machine's absolute time, as a ratio.</summary>
    [StructLayout(LayoutKind.Sequential)]
    public struct Timebase
    {
        public uint Numerator;
        public uint Denominator;
    }

    /// <summary>
    /// <c>struct rusage_info_v1</c>: a process's processor time and its children's, in ticks of the machine's absolute
    /// time, and the memory it holds of its own, its physical footprint.
    /// </summary>
    [StructLayout(LayoutKind.Sequential)]
    public unsafe struct ProcessUsageInformation
    {
        public fixed byte Uuid[16];
        public ulong UserTime;
        public ulong SystemTime;
        public ulong PackageIdleWakeups;
        public ulong InterruptWakeups;
        public ulong PageIns;
        public ulong WiredSize;
        public ulong ResidentSize;
        public ulong PhysicalFootprint;
        public ulong StartTime;
        public ulong ExitTime;
        public ulong ChildUserTime;
        public ulong ChildSystemTime;
        public ulong ChildPackageIdleWakeups;
        public ulong ChildInterruptWakeups;
        public ulong ChildPageIns;
        public ulong ChildElapsedTime;
    }
}
