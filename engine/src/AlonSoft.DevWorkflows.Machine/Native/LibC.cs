using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Machine.Native;

// The structure's fields are written by the system, never by the engine.
#pragma warning disable CS0649

/// <summary>The C library's calls the machine adapter makes on Linux and macOS, through source-generated marshalling.</summary>
internal static partial class LibC
{
    /// <summary>The resource usage of the children the process waited for, with that of the children they waited for.</summary>
    public const int ResourceUsageChildren = -1;

    [LibraryImport("libc", EntryPoint = "getrusage", SetLastError = true)]
    public static partial int GetResourceUsage(int who, out ResourceUsage usage);

    /// <summary>The path with every link resolved, in memory the caller frees, or zero where it can't be.</summary>
    [LibraryImport("libc", EntryPoint = "realpath", SetLastError = true, StringMarshalling = StringMarshalling.Utf8)]
    public static partial nint ResolvePath(string path, nint resolved);

    [LibraryImport("libc", EntryPoint = "free")]
    public static partial void Free(nint memory);

    /// <summary><c>_SC_CLK_TCK</c> on Linux: the clock ticks a second that <c>/proc</c> counts processor time in.</summary>
    public const int ClockTicksName = 2;

    [LibraryImport("libc", EntryPoint = "sysconf", SetLastError = true)]
    public static partial long ReadSystemConfiguration(int name);

    /// <summary>
    /// <c>struct rusage</c> on a 64-bit system: two <c>timeval</c>s of 16 bytes, whose microseconds are the low half of
    /// their second word on macOS, then fourteen longs, the first the largest resident set.
    /// </summary>
    [StructLayout(LayoutKind.Sequential)]
    public struct ResourceUsage
    {
        public long UserSeconds;
        public long UserMicroseconds;
        public long SystemSeconds;
        public long SystemMicroseconds;
        public long MaximumResidentSet;
        public long IntegralSharedMemory;
        public long IntegralUnsharedData;
        public long IntegralUnsharedStack;
        public long MinorFaults;
        public long MajorFaults;
        public long Swaps;
        public long BlockInputs;
        public long BlockOutputs;
        public long MessagesSent;
        public long MessagesReceived;
        public long SignalsReceived;
        public long VoluntaryContextSwitches;
        public long InvoluntaryContextSwitches;
    }
}
