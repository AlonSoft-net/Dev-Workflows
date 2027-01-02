using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Machine.Native;

// The structure's fields are written by Windows, never by the engine.
#pragma warning disable CS0649

/// <summary>The Windows native calls the machine adapter makes, through source-generated marshalling.</summary>
internal static unsafe partial class Ntdll
{
    /// <summary><c>SystemProcessInformation</c>: every running process, as a chain of entries, with no handle opened.</summary>
    public const int SystemProcessInformationClass = 5;

    /// <summary><c>STATUS_INFO_LENGTH_MISMATCH</c>: the buffer given is too small for the information.</summary>
    public const int StatusInfoLengthMismatch = unchecked((int)0xC0000004);

    [LibraryImport("ntdll.dll", EntryPoint = "NtQuerySystemInformation")]
    public static partial int QuerySystemInformation(int informationClass, void* information, int length, out int returnLength);

    [LibraryImport("ntdll.dll", EntryPoint = "RtlNtStatusToDosError")]
    public static partial int StatusToError(int status);

    /// <summary>The head of <c>SYSTEM_PROCESS_INFORMATION</c>, through the process's ID, in its natural layout.</summary>
    [StructLayout(LayoutKind.Sequential)]
    public struct SystemProcessInformation
    {
        public int NextEntryOffset;
        public int NumberOfThreads;
        public long WorkingSetPrivateSize;
        public int HardFaultCount;
        public int NumberOfThreadsHighWatermark;
        public long CycleTime;
        public long CreateTime;
        public long UserTime;
        public long KernelTime;
        public ushort ImageNameLength;
        public ushort ImageNameMaximumLength;
        public nint ImageNameBuffer;
        public int BasePriority;
        public nint UniqueProcessId;
    }
}
