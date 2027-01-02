using System.Collections;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Native;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Runs a process on Linux or macOS in a process group of its own, started through <c>posix_spawn</c> by the full path
/// the <c>PATH</c> gives, and ends the group once the process ends, or once the run is cancelled, so no process of the
/// tree outlives the run. Its tree is accounted for through the resource usage <c>wait4</c> gives for it: the processor
/// time of every process of the tree its parent waited for, and the largest resident set of any one of them.
/// </summary>
/// <remarks>
/// The engine forwards an interrupt or a termination it receives to the group, which the terminal no longer reaches. A
/// process of the group that reads the terminal is stopped, since its group isn't the terminal's. A process that leaves
/// the group, as a daemon does, outlives the run, and so does the group where the engine is killed before it ends it.
/// </remarks>
[UnsupportedOSPlatform("windows")]
internal static class ProcessGroupRunner
{
    public static async Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation)
    {
        string program = ProgramResolver.Resolve(launch.FileName);
        int processId = Spawn(program, launch);
        long started = Stopwatch.GetTimestamp();

        using PosixSignalRegistration interrupt = PosixSignalRegistration.Create(PosixSignal.SIGINT, context => Forward(context, processId, LibC.SignalInterrupt));
        using PosixSignalRegistration terminate = PosixSignalRegistration.Create(PosixSignal.SIGTERM, context => Forward(context, processId, LibC.SignalTerminate));
        Task<(int Status, LibC.ResourceUsage Usage)> waiting = Task.Factory.StartNew(
            () => WaitFor(processId, launch), CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);

        (int status, LibC.ResourceUsage usage) result;
        try
        {
            result = await waiting.WaitAsync(cancellation).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            EndGroup(processId);
            _ = await waiting.ConfigureAwait(false);
            throw;
        }
        finally
        {
            EndGroup(processId);
        }

        TimeSpan wallTime = Stopwatch.GetElapsedTime(started);
        long peakMemory = OperatingSystem.IsMacOS() ? result.usage.MaximumResidentSet : result.usage.MaximumResidentSet * 1024;
        return new ProcessRunSnapshot(ExitCode(result.status), wallTime, ProcessorTime(result.usage), peakMemory, ProcessTreeAccounting.ChildrenUsage);
    }

    // Starts the program in a new process group whose ID is its own, with the engine's environment and the launch's
    // variables set in it, and the engine's standard handles.
    private static unsafe int Spawn(string program, ProcessLaunch launch)
    {
        List<nint> allocated = [];
        nint attributes = Marshal.AllocHGlobal(LibC.SpawnAttributesSize);
        try
        {
            ThrowIfFailed(LibC.SpawnAttributesInitialize(attributes), "The run's spawn attributes couldn't be made", launch);
            try
            {
                ThrowIfFailed(LibC.SpawnAttributesSetFlags(attributes, LibC.SpawnSetProcessGroup), "The run's process group couldn't be asked for", launch);
                ThrowIfFailed(LibC.SpawnAttributesSetProcessGroup(attributes, 0), "The run's process group couldn't be asked for", launch);

                nint[] arguments = [.. new[] { program }.Concat(launch.Arguments).Select(Allocate), 0];
                nint[] environment = [.. ReadEnvironment(launch.Environment).Select(Allocate), 0];

                fixed (nint* argumentList = arguments)
                fixed (nint* environmentList = environment)
                {
                    ThrowIfFailed(
                        LibC.Spawn(out int processId, program, 0, attributes, argumentList, environmentList),
                        $"The run's process couldn't start from {program}",
                        launch);
                    return processId;
                }
            }
            finally
            {
                _ = LibC.SpawnAttributesDestroy(attributes);
            }
        }
        finally
        {
            Marshal.FreeHGlobal(attributes);
            foreach (nint text in allocated)
            {
                Marshal.FreeCoTaskMem(text);
            }
        }

        nint Allocate(string text)
        {
            nint pointer = Marshal.StringToCoTaskMemUTF8(text);
            allocated.Add(pointer);
            return pointer;
        }
    }

    private static IEnumerable<string> ReadEnvironment(IReadOnlyDictionary<string, string> set)
    {
        Dictionary<string, string> variables = new(StringComparer.Ordinal);
        foreach (DictionaryEntry entry in Environment.GetEnvironmentVariables())
        {
            variables[(string)entry.Key] = (string?)entry.Value ?? "";
        }

        foreach ((string name, string value) in set)
        {
            variables[name] = value;
        }

        return variables.Select(variable => $"{variable.Key}={variable.Value}");
    }

    private static (int Status, LibC.ResourceUsage Usage) WaitFor(int processId, ProcessLaunch launch)
    {
        while (true)
        {
            if (LibC.Wait4(processId, out int status, 0, out LibC.ResourceUsage usage) == processId)
            {
                return (status, usage);
            }

            int error = Marshal.GetLastPInvokeError();
            if (error != LibC.Interrupted)
            {
                throw new InvalidOperationException($"The run's process, {processId}, couldn't be waited for, running {launch.FileName}: {new Win32Exception(error).Message}");
            }
        }
    }

    private static void Forward(PosixSignalContext context, int processGroup, int signal)
    {
        context.Cancel = true;
        _ = LibC.KillProcessGroup(processGroup, signal);
    }

    // Ends every process still in the group. A group with none left is already ended.
    private static void EndGroup(int processGroup) => _ = LibC.KillProcessGroup(processGroup, LibC.SignalKill);

    // The exit code, or 128 and the signal for a process a signal ended, as a shell gives it.
    private static int ExitCode(int status) => (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f);

    private static void ThrowIfFailed(int result, string what, ProcessLaunch launch)
    {
        if (result != 0)
        {
            throw new InvalidOperationException($"{what}, running {launch.FileName}: {new Win32Exception(result).Message}");
        }
    }

    // The user and system time, whose microseconds are the low half of their word on macOS.
    private static TimeSpan ProcessorTime(LibC.ResourceUsage usage) =>
        TimeSpan.FromSeconds(usage.UserSeconds + usage.SystemSeconds)
        + TimeSpan.FromMicroseconds((int)usage.UserMicroseconds + (int)usage.SystemMicroseconds);
}
