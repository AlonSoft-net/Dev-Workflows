using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Native;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Reads the machine's processes by their ID and start time: the creation time on Windows, the start time in clock
/// ticks since the machine started on Linux, and the start time .NET reads on macOS.
/// </summary>
internal sealed class ProcessReader : IProcessReader
{
    /// <inheritdoc />
    public ProcessIdentity ReadCurrent()
    {
        int processId = Environment.ProcessId;
        return new ProcessIdentity(
            processId,
            ReadStartTime(processId) ?? throw new InvalidOperationException($"The engine's own process, {processId}, has no start time to read."));
    }

    /// <inheritdoc />
    public bool IsRunning(ProcessIdentity process) => ReadStartTime(process.ProcessId) == process.StartTime;

    // The start time of the running process with the ID given, or null where none runs, or one runs that the engine
    // can't read, which is then no process of the engine's.
    private static long? ReadStartTime(int processId)
    {
        if (OperatingSystem.IsWindows())
        {
            return ReadWindowsStartTime(processId);
        }

        if (OperatingSystem.IsLinux())
        {
            return ReadLinuxStartTime(processId);
        }

        try
        {
            using Process process = Process.GetProcessById(processId);
            return process.HasExited ? null : process.StartTime.ToUniversalTime().Ticks;
        }
        catch (Exception exception) when (exception is ArgumentException or InvalidOperationException or Win32Exception)
        {
            return null;
        }
    }

    private static long? ReadWindowsStartTime(int processId)
    {
        nint handle = Kernel32.OpenProcess(Kernel32.ProcessQueryLimitedInformation, false, (uint)processId);
        if (handle == 0)
        {
            return null;
        }

        try
        {
            return Kernel32.GetExitCodeProcess(handle, out uint exitCode) && exitCode == Kernel32.StillActive
                && Kernel32.GetProcessTimes(handle, out long creationTime, out _, out _, out _)
                    ? creationTime
                    : null;
        }
        finally
        {
            _ = Kernel32.CloseHandle(handle);
        }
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
        catch (Exception exception) when (exception is FileNotFoundException or DirectoryNotFoundException or UnauthorizedAccessException)
        {
            return null;
        }
        catch (IOException)
        {
            // The process ended while its file was read.
            return null;
        }

        string[] fields = status[(status.LastIndexOf(')') + 2)..].Split(' ');
        if (fields.Length < 20 || !long.TryParse(fields[19], NumberStyles.None, CultureInfo.InvariantCulture, out long startTime))
        {
            throw new InvalidOperationException($"/proc/{processId}/stat gives no start time: {status}");
        }

        return fields[0] is "Z" or "X" ? null : startTime;
    }
}
