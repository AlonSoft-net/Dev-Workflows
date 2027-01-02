using System.ComponentModel;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Machine.Native;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Reads what a process group's processes took and hold: their processor time, with that of the children they waited
/// for, and the memory they hold of their own. A process that ended and was waited for by one in the group counts in
/// its parent's time, and one that left the group counts no more.
/// </summary>
[UnsupportedOSPlatform("windows")]
internal static class ProcessGroupUsageReader
{
    private static readonly Lazy<long> LinuxClockTicks = new(ReadLinuxClockTicks);
    private static readonly Lazy<Mach.Timebase> MacTimebase = new(ReadMacTimebase);

    /// <summary>The group's processor time and memory, less the usage of the process left out, where one is.</summary>
    /// <param name="processGroup">The group's ID.</param>
    /// <param name="leftOut">A process of the group whose usage isn't read, or null.</param>
    /// <exception cref="EngineFailureException">The group's processes can't be read, as the exception names.</exception>
    public static (TimeSpan ProcessorTime, long Memory) Read(int processGroup, int? leftOut = null) =>
        OperatingSystem.IsMacOS() ? ReadMac(processGroup, leftOut) : ReadLinux(processGroup, leftOut);

    // Each process's /proc/<id>/stat, whose fields after the command's name, which ends at the line's last parenthesis,
    // give its group third and its times, its children's after its own, in clock ticks twelfth to fifteenth. Its
    // /proc/<id>/statm gives its resident pages second and those shared with files third.
    private static (TimeSpan ProcessorTime, long Memory) ReadLinux(int processGroup, int? leftOut)
    {
        long ticks = 0;
        long pages = 0;
        string? leftOutName = leftOut?.ToString(CultureInfo.InvariantCulture);
        foreach (string folder in SystemFiles.ListFolders("/proc"))
        {
            string name = Path.GetFileName(folder);
            if (name.Length == 0 || !char.IsAsciiDigit(name[0]) || name == leftOutName || ReadProcFile($"{folder}/stat") is not { } status)
            {
                continue;
            }

            string[] fields = status[(status.LastIndexOf(')') + 2)..].Split(' ');
            if (fields.Length < 15 || !int.TryParse(fields[2], NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out int group))
            {
                throw new EngineFailureException($"{folder}/stat gives no process group: {status}");
            }

            if (group != processGroup)
            {
                continue;
            }

            for (int field = 11; field <= 14; field++)
            {
                ticks += SystemFiles.ParseCount(fields[field], $"{folder}/stat", status);
            }

            if (ReadProcFile($"{folder}/statm") is { } memory)
            {
                string[] counts = memory.Split(' ');
                if (counts.Length < 3)
                {
                    throw new EngineFailureException($"{folder}/statm gives no resident and shared pages: {memory}");
                }

                pages += Math.Max(0, SystemFiles.ParseCount(counts[1], $"{folder}/statm", memory) - SystemFiles.ParseCount(counts[2], $"{folder}/statm", memory));
            }
        }

        return (TimeSpan.FromSeconds((double)ticks / LinuxClockTicks.Value), pages * Environment.SystemPageSize);
    }

    // A process's file, or null where the process ended before it was read.
    private static string? ReadProcFile(string path)
    {
        try
        {
            return File.ReadAllText(path);
        }
        catch (Exception exception) when (exception is FileNotFoundException or DirectoryNotFoundException or UnauthorizedAccessException)
        {
            // Another user's process may keep its files to itself, and it's in no group of the engine's.
            return null;
        }
        catch (IOException)
        {
            return null;
        }
    }

    private static long ReadLinuxClockTicks()
    {
        long ticks = LibC.ReadSystemConfiguration(LibC.ClockTicksName);
        return ticks > 0
            ? ticks
            : throw new EngineFailureException($"The clock ticks a second can't be read: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
    }

    // The group's processes from the kernel, each one's usage with its waited-for children's, in ticks of the machine's
    // absolute time, and its physical footprint. A process that ends before its usage is read counts none.
    private static unsafe (TimeSpan ProcessorTime, long Memory) ReadMac(int processGroup, int? leftOut)
    {
        for (int capacity = 256; ; capacity *= 2)
        {
            int[] buffer = new int[capacity];
            int listed;
            fixed (int* processIds = buffer)
            {
                listed = Mach.ListProcessGroup(processGroup, processIds, capacity * sizeof(int));
            }

            if (listed < 0)
            {
                throw new EngineFailureException(
                    $"The processes of group {processGroup} can't be listed: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
            }

            // The count may be of IDs or of their bytes, so the IDs are those the zeroed buffer holds as far as it reaches.
            if (listed >= capacity)
            {
                continue;
            }

            ulong ticks = 0;
            long memory = 0;
            foreach (int processId in buffer.AsSpan(0, listed))
            {
                if (processId == 0 || processId == leftOut)
                {
                    continue;
                }

                if (Mach.ReadProcessUsage(processId, Mach.ResourceUsageVersion1, out Mach.ProcessUsageInformation usage) != 0)
                {
                    int error = Marshal.GetLastPInvokeError();
                    if (error == Mach.NoSuchProcess)
                    {
                        continue;
                    }

                    throw new EngineFailureException($"Process {processId}'s usage can't be read: {new Win32Exception(error).Message}");
                }

                ticks += usage.UserTime + usage.SystemTime + usage.ChildUserTime + usage.ChildSystemTime;
                memory += (long)usage.PhysicalFootprint;
            }

            Mach.Timebase timebase = MacTimebase.Value;
            return (TimeSpan.FromMicroseconds(ticks * (double)timebase.Numerator / timebase.Denominator / 1000), memory);
        }
    }

    private static Mach.Timebase ReadMacTimebase() =>
        Mach.ReadTimebase(out Mach.Timebase timebase) == Mach.KernelSuccess && timebase.Denominator != 0
            ? timebase
            : throw new EngineFailureException("The machine's absolute time can't be converted to nanoseconds.");
}
