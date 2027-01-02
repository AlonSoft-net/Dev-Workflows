using System.ComponentModel;
using System.Globalization;
using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Machine.Native;

namespace AlonSoft.DevWorkflows.Machine.Load;

/// <summary>
/// Reads the machine's load on Windows and Linux: the processors' idle and whole time since it started, and its physical
/// memory available and in all.
/// </summary>
internal sealed class MachineLoadReader : IMachineLoadReader
{
    /// <inheritdoc />
    public MachineLoadSnapshot Read()
    {
        if (OperatingSystem.IsWindows())
        {
            return ReadWindows();
        }

        if (OperatingSystem.IsLinux())
        {
            return ReadLinux();
        }

        throw new PlatformNotSupportedException(
            $"The engine reads the machine's load on Windows and Linux alone, and this system is {RuntimeInformation.OSDescription}.");
    }

    // The kernel's time holds the idle time.
    private static MachineLoadSnapshot ReadWindows()
    {
        if (!Kernel32.GetSystemTimes(out long idle, out long kernel, out long user))
        {
            throw new InvalidOperationException($"GetSystemTimes failed: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        Kernel32.MemoryStatusEx status = new() { Length = (uint)Marshal.SizeOf<Kernel32.MemoryStatusEx>() };
        if (!Kernel32.GlobalMemoryStatusEx(ref status))
        {
            throw new InvalidOperationException($"GlobalMemoryStatusEx failed: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        return new MachineLoadSnapshot(idle, kernel + user, (long)status.AvailablePhysical, (long)status.TotalPhysical, Environment.ProcessorCount);
    }

    // /proc/stat's first line sums every processor: user, nice, system, idle, iowait, irq, softirq and steal, where the
    // guests' time is already in user and nice. A processor waiting on input or output is idle.
    private static MachineLoadSnapshot ReadLinux()
    {
        string first = File.ReadLines("/proc/stat").First();
        string[] processor = first.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (processor.Length < 9 || processor[0] != "cpu")
        {
            throw new InvalidOperationException($"/proc/stat's first line, '{first}', gives no processors' time.");
        }

        long[] times = [.. processor[1..9].Select(value => long.Parse(value, NumberStyles.None, CultureInfo.InvariantCulture))];
        long? total = null;
        long? available = null;
        foreach (string line in File.ReadLines("/proc/meminfo"))
        {
            if (line.StartsWith("MemTotal:", StringComparison.Ordinal))
            {
                total = ReadKilobytes(line);
            }
            else if (line.StartsWith("MemAvailable:", StringComparison.Ordinal))
            {
                available = ReadKilobytes(line);
            }
        }

        if (total is null || available is null)
        {
            throw new InvalidOperationException("/proc/meminfo gives no MemTotal or no MemAvailable.");
        }

        return new MachineLoadSnapshot(times[3] + times[4], times.Sum(), available.Value, total.Value, Environment.ProcessorCount);
    }

    private static long ReadKilobytes(string line) =>
        long.Parse(line.Split(' ', StringSplitOptions.RemoveEmptyEntries)[1], NumberStyles.None, CultureInfo.InvariantCulture) * 1024;
}
