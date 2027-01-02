using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Native;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Runs a process on Linux or macOS, accounting for its tree through the resource usage of the children the engine
/// waited for: the processor time of every process of the tree its parent waited for, and the largest resident set of
/// any one of them.
/// </summary>
/// <remarks>
/// The usage is the engine process's, so a run counts every child the process waited for while it ran, which is the
/// run's alone where the process runs one run at a time, as a command does.
/// </remarks>
internal static class ChildrenUsageRunner
{
    public static async Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation)
    {
        LibC.ResourceUsage before = ReadChildrenUsage(launch);
        ProcessStartInfo start = new(launch.FileName) { UseShellExecute = false };
        foreach (string argument in launch.Arguments)
        {
            start.ArgumentList.Add(argument);
        }

        using Process process = StartProcess(start, launch);
        long started = Stopwatch.GetTimestamp();
        try
        {
            await process.WaitForExitAsync(cancellation).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            process.Kill(entireProcessTree: true);
            throw;
        }

        TimeSpan wallTime = Stopwatch.GetElapsedTime(started);
        LibC.ResourceUsage after = ReadChildrenUsage(launch);

        // Linux gives the largest resident set in kilobytes, and macOS in bytes.
        long peakMemory = OperatingSystem.IsMacOS() ? after.MaximumResidentSet : after.MaximumResidentSet * 1024;
        return new ProcessRunSnapshot(
            process.ExitCode, wallTime, ProcessorTime(after) - ProcessorTime(before), peakMemory, ProcessTreeAccounting.ChildrenUsage);
    }

    private static Process StartProcess(ProcessStartInfo start, ProcessLaunch launch)
    {
        try
        {
            return Process.Start(start) ?? throw new InvalidOperationException($"The run's process, {launch.FileName}, didn't start.");
        }
        catch (Win32Exception exception)
        {
            throw new InvalidOperationException($"The run's process couldn't start, running {launch.FileName}: {exception.Message}", exception);
        }
    }

    private static LibC.ResourceUsage ReadChildrenUsage(ProcessLaunch launch) =>
        LibC.GetResourceUsage(LibC.ResourceUsageChildren, out LibC.ResourceUsage usage) == 0
            ? usage
            : throw new InvalidOperationException(
                $"The resource usage of the engine's children couldn't be read, running {launch.FileName}: " +
                new Win32Exception(Marshal.GetLastPInvokeError()).Message);

    // The user and system time, whose microseconds are the low half of their word on macOS.
    private static TimeSpan ProcessorTime(LibC.ResourceUsage usage) =>
        TimeSpan.FromSeconds(usage.UserSeconds + usage.SystemSeconds)
        + TimeSpan.FromMicroseconds((int)usage.UserMicroseconds + (int)usage.SystemMicroseconds);
}
