using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Machine.Native;

// The structures' fields are written by the system, never by the engine.
#pragma warning disable CS0649

/// <summary>The macOS calls the machine adapter makes to read the machine's load, through source-generated marshalling.</summary>
internal static partial class Mach
{
    /// <summary><c>KERN_SUCCESS</c>.</summary>
    public const int KernelSuccess = 0;

    /// <summary><c>HOST_CPU_LOAD_INFO</c>: the processors' ticks in each state.</summary>
    public const int HostProcessorLoadFlavor = 3;

    /// <summary><c>HOST_VM_INFO64</c>: the virtual memory's pages in each state.</summary>
    public const int HostVirtualMemoryFlavor = 4;

    [LibraryImport("libc", EntryPoint = "mach_host_self")]
    public static partial uint HostSelf();

    [LibraryImport("libc", EntryPoint = "host_statistics")]
    public static partial int HostStatistics(uint host, int flavor, ref HostProcessorLoad information, ref uint count);

    [LibraryImport("libc", EntryPoint = "host_statistics64")]
    public static partial int HostStatistics64(uint host, int flavor, ref VirtualMemoryStatistics information, ref uint count);

    [LibraryImport("libc", EntryPoint = "sysctlbyname", StringMarshalling = StringMarshalling.Utf8, SetLastError = true)]
    public static partial int SystemControlByName(string name, out ulong value, ref nuint size, nint newValue, nuint newSize);

    /// <summary>The <c>sysctl</c> name of one process's <c>kinfo_proc</c>: <c>CTL_KERN</c>, <c>KERN_PROC</c>, <c>KERN_PROC_PID</c>.</summary>
    public const int KernelControl = 1;
    public const int KernelProcess = 14;
    public const int KernelProcessById = 1;

    /// <summary><c>sizeof(struct kinfo_proc)</c> on a 64-bit system.</summary>
    public const int ProcessInformationSize = 648;

    /// <summary><c>kinfo_proc</c>'s offsets: <c>p_starttime</c>'s seconds and microseconds, <c>p_stat</c> and <c>p_pid</c>.</summary>
    public const int StartSecondsOffset = 0;
    public const int StartMicrosecondsOffset = 8;
    public const int StateOffset = 36;
    public const int ProcessIdOffset = 40;

    /// <summary><c>SZOMB</c>: a process that ended and wasn't reaped.</summary>
    public const byte ZombieState = 5;

    [LibraryImport("libc", EntryPoint = "sysctl", SetLastError = true)]
    public static unsafe partial int SystemControl(int* name, uint nameLength, byte* value, ref nuint size, nint newValue, nuint newSize);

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

    /// <summary>A structure's size in the <c>integer_t</c> units a host's statistics count it in.</summary>
    public static uint CountOf<T>() where T : struct => (uint)(Marshal.SizeOf<T>() / sizeof(int));

    /// <summary><c>host_cpu_load_info</c>: every processor's ticks in each state since the machine started, each wrapping at 32 bits.</summary>
    [StructLayout(LayoutKind.Sequential)]
    public struct HostProcessorLoad
    {
        public uint User;
        public uint System;
        public uint Idle;
        public uint Nice;
    }

    /// <summary><c>vm_statistics64</c>, in pages of the host's page size.</summary>
    [StructLayout(LayoutKind.Sequential)]
    public struct VirtualMemoryStatistics
    {
        public uint FreePages;
        public uint ActivePages;
        public uint InactivePages;
        public uint WiredPages;
        public ulong ZeroFilledPages;
        public ulong Reactivations;
        public ulong PageIns;
        public ulong PageOuts;
        public ulong Faults;
        public ulong CopyOnWriteFaults;
        public ulong Lookups;
        public ulong Hits;
        public ulong Purges;
        public uint PurgeablePages;
        public uint SpeculativePages;
        public ulong Decompressions;
        public ulong Compressions;
        public ulong SwapIns;
        public ulong SwapOuts;
        public uint CompressorPages;
        public uint ThrottledPages;
        public uint ExternalPages;
        public uint InternalPages;
        public ulong UncompressedPagesInCompressor;
    }
}
