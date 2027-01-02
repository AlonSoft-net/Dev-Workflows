using System.ComponentModel;
using System.Globalization;
using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Native;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Reads the machine's processes by their ID and start time: the creation time on Windows, the start time in clock
/// ticks since the machine started on Linux, and the start time in microseconds since 1970 on macOS.
/// </summary>
internal sealed class ProcessReader : IProcessReader
{
    /// <inheritdoc />
    public ProcessIdentity ReadCurrent()
    {
        int processId = Environment.ProcessId;
        return new ProcessIdentity(
            processId,
            ReadStartTime(processId) ?? throw new EngineFailureException($"The engine's own process, {processId}, has no start time to read."));
    }

    /// <inheritdoc />
    public bool IsRunning(ProcessIdentity process) => ReadStartTime(process.ProcessId) == process.StartTime;

    // The start time of the running process with the ID given, or null where none runs. Each platform's read needs
    // no access to the process itself, so a process of another user, or a protected one, reads as any other. A start
    // time the machine gives no way to read fails, naming the process, since whether it's the holder can't be told.
    internal static long? ReadStartTime(int processId) =>
        OperatingSystem.IsWindows() ? ReadWindowsStartTime(processId)
        : OperatingSystem.IsLinux() ? ReadLinuxStartTime(processId)
        : ReadMacStartTime(processId);

    private static EngineFailureException Unreadable(int processId, string why) => new(
        $"Process {processId}'s start time can't be read, so whether it's the run that holds its room can't be told: {why}");

    // The creation time in the machine's list of running processes, which Windows reads without opening a process. A
    // process that ended leaves the list, even while a handle keeps its ID.
    private static unsafe long? ReadWindowsStartTime(int processId)
    {
        byte[] list = ReadWindowsProcessList(why => Unreadable(processId, why));
        fixed (byte* information = list)
        {
            for (int offset = 0; ;)
            {
                Ntdll.SystemProcessInformation* entry = (Ntdll.SystemProcessInformation*)(information + offset);
                if (entry->UniqueProcessId == processId)
                {
                    return entry->CreateTime;
                }

                if (entry->NextEntryOffset == 0)
                {
                    return null;
                }

                offset += entry->NextEntryOffset;
            }
        }
    }

    // The memory the running processes with the IDs given hold of their own, their private working sets, from the
    // machine's list of running processes. An ID no process runs under counts none.
    internal static unsafe long ReadWindowsPrivateMemory(IReadOnlySet<nint> processIds)
    {
        byte[] list = ReadWindowsProcessList(why => new EngineFailureException($"The machine's processes can't be read: {why}"));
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
    private static unsafe byte[] ReadWindowsProcessList(Func<string, Exception> unreadable)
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
                    throw unreadable(new Win32Exception(Ntdll.StatusToError(status)).Message);
                }

                return buffer;
            }
        }
    }

    // The start time in microseconds since 1970 from the kernel's process table, which macOS gives any user, as ps
    // reads it. An unused ID gives no entry, and a zombie has ended.
    private static unsafe long? ReadMacStartTime(int processId)
    {
        int* name = stackalloc int[] { Mach.KernelControl, Mach.KernelProcess, Mach.KernelProcessById, processId };
        byte* information = stackalloc byte[Mach.ProcessInformationSize];
        nuint size = Mach.ProcessInformationSize;
        if (Mach.SystemControl(name, 4, information, ref size, 0, 0) != 0)
        {
            throw Unreadable(processId, new Win32Exception(Marshal.GetLastPInvokeError()).Message);
        }

        if (size == 0)
        {
            return null;
        }

        if (size != Mach.ProcessInformationSize || *(int*)(information + Mach.ProcessIdOffset) != processId)
        {
            throw Unreadable(processId, $"the kernel's process entry has {size} bytes, in a layout the engine doesn't know");
        }

        return information[Mach.StateOffset] == Mach.ZombieState
            ? null
            : (*(long*)(information + Mach.StartSecondsOffset) * 1_000_000) + *(int*)(information + Mach.StartMicrosecondsOffset);
    }

    // The 22nd field of /proc/<id>/stat, counted after the command's name, which ends at the line's last parenthesis and
    // may hold spaces of its own. A zombie has ended.
    private static long? ReadLinuxStartTime(int processId)
    {
        string status;
        try
        {
            status = File.ReadAllText($"/proc/{processId.ToString(CultureInfo.InvariantCulture)}/stat");
        }
        catch (Exception exception) when (exception is FileNotFoundException or DirectoryNotFoundException)
        {
            return null;
        }
        catch (UnauthorizedAccessException exception)
        {
            throw Unreadable(processId, exception.Message);
        }
        catch (IOException)
        {
            // The process ended while its file was read.
            return null;
        }

        string[] fields = status[(status.LastIndexOf(')') + 2)..].Split(' ');
        if (fields.Length < 20 || !long.TryParse(fields[19], NumberStyles.None, CultureInfo.InvariantCulture, out long startTime))
        {
            throw new EngineFailureException($"/proc/{processId}/stat gives no start time: {status}");
        }

        return fields[0] is "Z" or "X" ? null : startTime;
    }
}
