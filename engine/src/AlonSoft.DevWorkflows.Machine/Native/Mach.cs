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
