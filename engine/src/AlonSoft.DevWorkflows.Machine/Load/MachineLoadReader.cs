using System.ComponentModel;
using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Machine.Native;

namespace AlonSoft.DevWorkflows.Machine.Load;

/// <summary>
/// Reads the machine's load on Windows, Linux and macOS: the processors' idle and whole time since it started, and its
/// physical memory available and in all.
/// </summary>
internal sealed class MachineLoadReader : IMachineLoadReader
{
    // Each mach_host_self adds a reference to the host's port, so the process takes it once.
    private static readonly Lazy<uint> MacOSHost = new(Mach.HostSelf);

    private readonly Lock macOSTicks = new();
    private readonly WrappingCounter[] macOSCounters = [new(), new(), new(), new()];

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

        if (OperatingSystem.IsMacOS())
        {
            return ReadMacOS();
        }

        throw new EngineFailureException(
            $"The engine reads the machine's load on Windows, Linux and macOS alone, and this system is {RuntimeInformation.OSDescription}.");
    }

    /// <inheritdoc />
    public MachineCapacitySnapshot ReadCapacity()
    {
        long memory = GC.GetGCMemoryInfo().TotalAvailableMemoryBytes;
        return memory > 0
            ? new MachineCapacitySnapshot(Environment.ProcessorCount, memory)
            : throw new EngineFailureException($"The runtime reads the memory the engine can use as {memory} bytes.");
    }

    // The kernel's time holds the idle time.
    private static MachineLoadSnapshot ReadWindows()
    {
        if (!Kernel32.GetSystemTimes(out long idle, out long kernel, out long user))
        {
            throw new EngineFailureException($"GetSystemTimes failed: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        Kernel32.MemoryStatusEx status = new() { Length = (uint)Marshal.SizeOf<Kernel32.MemoryStatusEx>() };
        if (!Kernel32.GlobalMemoryStatusEx(ref status))
        {
            throw new EngineFailureException($"GlobalMemoryStatusEx failed: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        return new MachineLoadSnapshot(idle, kernel + user, (long)status.AvailablePhysical, (long)status.TotalPhysical, Environment.ProcessorCount);
    }

    // /proc/stat's first line sums every processor: user, nice, system, idle, iowait, irq, softirq and steal, where the
    // guests' time is already in user and nice. A processor waiting on input or output is idle.
    private static MachineLoadSnapshot ReadLinux()
    {
        string first = SystemFiles.ReadLines("/proc/stat").FirstOrDefault() ?? "";
        string[] processor = first.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (processor.Length < 9 || processor[0] != "cpu")
        {
            throw new EngineFailureException($"/proc/stat's first line, '{first}', gives no processors' time.");
        }

        long[] times = [.. processor[1..9].Select(value => SystemFiles.ParseCount(value, "/proc/stat", first))];
        long? total = null;
        long? available = null;
        foreach (string line in SystemFiles.ReadLines("/proc/meminfo"))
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
            throw new EngineFailureException("/proc/meminfo gives no MemTotal or no MemAvailable.");
        }

        return new MachineLoadSnapshot(times[3] + times[4], times.Sum(), available.Value, total.Value, Environment.ProcessorCount);
    }

    // The processors' ticks are 32-bit and wrap, so each is carried into 64 bits across this reader's readings, read and
    // carried under one lock so no two readings cross. The memory available is the free and inactive pages, which the
    // system reclaims without writing them out.
    private MachineLoadSnapshot ReadMacOS()
    {
        uint host = MacOSHost.Value;
        long idle;
        long whole;
        lock (macOSTicks)
        {
            Mach.HostProcessorLoad load = default;
            uint loadCount = Mach.CountOf<Mach.HostProcessorLoad>();
            int loadResult = Mach.HostStatistics(host, Mach.HostProcessorLoadFlavor, ref load, ref loadCount);
            if (loadResult != Mach.KernelSuccess)
            {
                throw new EngineFailureException($"host_statistics for the processors' load failed with {loadResult}.");
            }

            long user = macOSCounters[0].Extend(load.User);
            long system = macOSCounters[1].Extend(load.System);
            idle = macOSCounters[2].Extend(load.Idle);
            long nice = macOSCounters[3].Extend(load.Nice);
            whole = user + system + idle + nice;
        }

        Mach.VirtualMemoryStatistics memory = default;
        uint memoryCount = Mach.CountOf<Mach.VirtualMemoryStatistics>();
        int memoryResult = Mach.HostStatistics64(host, Mach.HostVirtualMemoryFlavor, ref memory, ref memoryCount);
        if (memoryResult != Mach.KernelSuccess)
        {
            throw new EngineFailureException($"host_statistics64 for the virtual memory failed with {memoryResult}.");
        }

        nuint size = sizeof(ulong);
        if (Mach.SystemControlByName("hw.memsize", out ulong total, ref size, 0, 0) != 0)
        {
            throw new EngineFailureException($"sysctl hw.memsize failed: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        long available = ((long)memory.FreePages + memory.InactivePages) * Environment.SystemPageSize;
        return new MachineLoadSnapshot(idle, whole, available, (long)total, Environment.ProcessorCount);
    }

    private static long ReadKilobytes(string line) =>
        line.Split(' ', StringSplitOptions.RemoveEmptyEntries) is [_, string kilobytes, ..]
            ? SystemFiles.ParseCount(kilobytes, "/proc/meminfo", line) * 1024
            : throw new EngineFailureException($"/proc/meminfo gives no kilobytes in '{line}'.");
}
