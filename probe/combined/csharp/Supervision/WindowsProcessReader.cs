using System.ComponentModel;
using System.Runtime.Versioning;
using AlonSoft.DevWorkflows.Machine.Native;

namespace Probe.Supervision;

/// <summary>The private memory of a set of processes, from the engine's ProcessReader on engine/admission.</summary>
[SupportedOSPlatform("windows")]
internal static class WindowsProcessReader
{
    public static unsafe long ReadPrivateMemory(IReadOnlySet<nint> processIds)
    {
        byte[] list = ReadProcessList();
        long memory = 0;
        fixed (byte* information = list)
        {
            for (int offset = 0; ;)
            {
                Ntdll.SystemProcessInformation* entry = (Ntdll.SystemProcessInformation*)(information + offset);
                if (processIds.Contains(entry->UniqueProcessId))
                {
                    memory += entry->WorkingSetPrivateSize;
                }

                if (entry->NextEntryOffset == 0)
                {
                    return memory;
                }

                offset += entry->NextEntryOffset;
            }
        }
    }

    // The machine's list of running processes, as a chain of entries.
    private static unsafe byte[] ReadProcessList()
    {
        int length = 512 * 1024;
        while (true)
        {
            byte[] buffer = new byte[length];
            fixed (byte* information = buffer)
            {
                int status = Ntdll.QuerySystemInformation(Ntdll.SystemProcessInformationClass, information, length, out int needed);
                if (status == Ntdll.StatusInfoLengthMismatch)
                {
                    length = Math.Max(length * 2, needed + (64 * 1024));
                    continue;
                }

                if (status < 0)
                {
                    throw new InvalidOperationException($"The machine's processes can't be read: {new Win32Exception(Ntdll.StatusToError(status)).Message}");
                }

                return buffer;
            }
        }
    }
}
