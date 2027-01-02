using System.Collections;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.ExceptionServices;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Native;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Runs a process on Linux or macOS in a process group of its own, started through <c>posix_spawn</c> by the full path
/// the <c>PATH</c> gives, and ends the group once the process ends, or once the run is cancelled, so no process of the
/// tree outlives the run. Its tree is accounted for through its process group: the processor time <c>wait4</c> gives for
/// every process of the tree its parent waited for, with that of the group's other processes as the run's process ends,
/// or the most a reading of the group gave while the run ran, where that's more; and the most memory the group's
/// processes held together at a reading, or the largest resident set of any one of them, where that's more.
/// </summary>
/// <remarks>
/// <para>
/// Where the engine leads the job in its controlling terminal's foreground, as a shell with job control starts it,
/// whichever of its descriptors the terminal is, or none of them, the group takes the foreground for the run, one run
/// of the engine at a time, and the engine takes it back after, as a shell does. An engine that shares its job with
/// other processes, as one a script, make or PowerShell starts does, leaves the foreground to its job, so no two take
/// it from each other, and its run is a background job of the terminal. The signals the engine routes to the run, from
/// before its process starts until it ends, reach the group once it's started: the first interrupt or termination as it
/// came, and a later one as a kill.
/// </para>
/// <para>
/// A run's process that stops, on a stop signal or on the terminal of a group it isn't in, fails the run, and its group
/// is ended. Only a process's parent sees it stop, so a stop of a process the run's process started goes unseen. A
/// process that leaves the group, as a daemon does, outlives the run, and so does the group where the engine is killed
/// before it ends it.
/// </para>
/// </remarks>
[UnsupportedOSPlatform("windows")]
internal static class ProcessGroupRunner
{
    // Held while a run takes the terminal's foreground or gives it back, so only one of the engine's runs holds it.
    private static readonly Lock terminalGate = new();

    public static async Task<ProcessRunSnapshot> RunAsync(
        ProcessLaunch launch, ProcessUsageWatch? watch, ForegroundRunSignals foreground, CancellationToken cancellation)
    {
        string program = ProgramResolver.Resolve(launch);
        int terminal = -1;
        bool holdsTerminal = false;
        RoutedSignals signals = new();
        ProcessGroup group;
        long started;
        Ending ending;
        try
        {
            using (foreground.Route(signals.Forward, signals.End))
            {
                group = new(Spawn(program, launch), launch);
                signals.Start(group);
                started = Stopwatch.GetTimestamp();
                terminal = TakeForegroundTerminal(group);
                holdsTerminal = terminal >= 0;

                try
                {
                    using CancellationTokenSource watching = new();
                    Task watched = ProcessTreeUsageWatcher.WatchAsync(watch, group.ReadUsage, started, watching.Token);
                    try
                    {
                        ending = await WaitForAsync(group, holdsTerminal, cancellation).ConfigureAwait(false);
                    }
                    finally
                    {
                        await watching.CancelAsync().ConfigureAwait(false);
                        await watched.ConfigureAwait(false);
                    }
                }
                catch (Exception failure) when (holdsTerminal)
                {
                    string? unreturned = ReturnTerminal(terminal);
                    if (unreturned is not null)
                    {
                        throw new EngineFailureException($"{failure.Message} The engine couldn't take the terminal back either: {unreturned}", failure);
                    }

                    throw;
                }
            }

            if (holdsTerminal && ReturnTerminal(terminal) is { } error)
            {
                throw new EngineFailureException($"The engine couldn't take the terminal back from the run of {launch.FileName}: {error}");
            }
        }
        finally
        {
            if (holdsTerminal)
            {
                _ = LibC.Close(terminal);
            }
        }

        if (ending.StopSignal is { } signal)
        {
            throw new EngineFailureException(
                $"The run's process, {group.ProcessId}, stopped on signal {signal}{StopCause(signal, holdsTerminal)}, so the engine ended its process group rather "
                + $"than wait, running {launch.FileName}.");
        }

        TimeSpan wallTime = Stopwatch.GetElapsedTime(started);
        long largestProcess = OperatingSystem.IsMacOS() ? ending.Usage.MaximumResidentSet : ending.Usage.MaximumResidentSet * 1024;
        TimeSpan processorTime = ProcessorTime(ending.Usage) + ending.Others.ProcessorTime;
        (TimeSpan ProcessorTime, long Memory) largest = group.ReadLargestUsage();
        return new ProcessRunSnapshot(
            ExitCode(ending.Status),
            wallTime,
            processorTime > largest.ProcessorTime ? processorTime : largest.ProcessorTime,
            Math.Max(largestProcess, largest.Memory),
            ProcessTreeAccounting.ProcessGroup);
    }

    private static async Task<Ending> WaitForAsync(ProcessGroup group, bool terminalTaken, CancellationToken cancellation)
    {
        Task<Ending> waiting = Task.Factory.StartNew(
            () => WaitFor(group, terminalTaken), CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);
        try
        {
            return await waiting.WaitAsync(cancellation).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            group.Signal(LibC.SignalKill);
            _ = await waiting.ConfigureAwait(false);
            throw;
        }
    }

    // Gives the run's group the foreground of the engine's controlling terminal, whichever of the engine's descriptors
    // the terminal is, or none of them, where the engine leads its group and the group is the terminal's foreground, as
    // a job a shell with job control starts is: the terminal, opened, or -1 where the run doesn't take it.
    private static int TakeForegroundTerminal(ProcessGroup group)
    {
        int engineGroup = LibC.ReadProcessGroup();
        if (engineGroup != Environment.ProcessId)
        {
            return -1;
        }

        lock (terminalGate)
        {
            int terminal = LibC.Open(LibC.ControllingTerminal, LibC.OpenToReadAlone);
            if (terminal < 0)
            {
                return -1;
            }

            try
            {
                if (LibC.ReadTerminalProcessGroup(terminal) != engineGroup)
                {
                    _ = LibC.Close(terminal);
                    return -1;
                }

                group.TakeTerminal(terminal);
                return terminal;
            }
            catch
            {
                _ = LibC.Close(terminal);
                throw;
            }
        }
    }

    // Gives the terminal's foreground back to the engine's group, which is in the background while the run's holds it, so
    // the terminal's stop signal for a background group's change is blocked for the call. The error where it fails.
    private static unsafe string? ReturnTerminal(int terminal)
    {
        byte* blocked = stackalloc byte[LibC.SignalSetSize];
        byte* previous = stackalloc byte[LibC.SignalSetSize];
        _ = LibC.SignalSetEmpty(blocked);
        _ = LibC.SignalSetAdd(blocked, LibC.SignalTerminalOutput);
        int masked = LibC.SetThreadSignalMask(LibC.SignalBlock, blocked, previous);
        if (masked != 0)
        {
            return new Win32Exception(masked).Message;
        }

        try
        {
            lock (terminalGate)
            {
                return LibC.SetTerminalProcessGroup(terminal, LibC.ReadProcessGroup()) == 0
                    ? null
                    : new Win32Exception(Marshal.GetLastPInvokeError()).Message;
            }
        }
        finally
        {
            _ = LibC.SetThreadSignalMask(LibC.SignalSetMask, previous, null);
        }
    }

    // Waits for the run's process to end, leaving it unreaped until its group is ended, so the group's ID, its own, is
    // still no other's, and the group's other processes are read before it's ended. A stop of the process is consumed,
    // and ends the group, except the one stop on the terminal that its group can meet before it takes the foreground,
    // after which it's continued.
    private static unsafe Ending WaitFor(ProcessGroup group, bool terminalTaken)
    {
        byte* information = stackalloc byte[LibC.SignalInformationSize];
        bool continued = false;
        int? stopSignal = null;
        while (true)
        {
            new Span<byte>(information, LibC.SignalInformationSize).Clear();
            group.WaitFor(information, LibC.WaitExited | LibC.WaitStopped | LibC.WaitNoWait);
            if (*(int*)(information + LibC.SignalCodeOffset) != LibC.ChildStopped)
            {
                ExceptionDispatchInfo? unread = null;
                (TimeSpan ProcessorTime, long Memory) others = default;
                try
                {
                    others = group.ReadOthers();
                }
                catch (EngineFailureException failure)
                {
                    unread = ExceptionDispatchInfo.Capture(failure);
                }

                (int status, LibC.ResourceUsage usage) = group.EndAndReap();
                unread?.Throw();
                return new Ending(status, usage, others, stopSignal);
            }

            int signal = *(int*)(information + LibC.SignalStatusOffset);
            group.WaitFor(information, LibC.WaitStopped | LibC.WaitNoHang);
            if (terminalTaken && !continued && signal is LibC.SignalTerminalInput or LibC.SignalTerminalOutput)
            {
                continued = true;
                group.Signal(LibC.SignalContinue);
                continue;
            }

            stopSignal ??= signal;
            group.Signal(LibC.SignalKill);
        }
    }

    private static string StopCause(int signal, bool terminalTaken) => signal switch
    {
        LibC.SignalTerminalInput => $" (it read the terminal, whose foreground {ForegroundCause(terminalTaken)})",
        LibC.SignalTerminalOutput => $" (it changed or wrote to the terminal, whose foreground {ForegroundCause(terminalTaken)})",
        _ => "",
    };

    private static string ForegroundCause(bool terminalTaken) => terminalTaken
        ? "isn't its group's"
        : "a run takes only where the engine leads the job in the terminal's foreground, as a shell with job control starts it";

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
                    int result = LibC.Spawn(out int processId, program, 0, attributes, argumentList, environmentList);
                    if (result != 0)
                    {
                        string message = $"The run's process couldn't start from {program}, running {launch.FileName}: {new Win32Exception(result).Message}";
                        throw result switch
                        {
                            LibC.NoSuchFile => new ProgramNotFoundException(message),
                            LibC.PermissionDenied or LibC.NotExecutable => new ProgramNotRunnableException(message),
                            _ => new EngineFailureException(message),
                        };
                    }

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

    // The exit code, or 128 and the signal for a process a signal ended, as a shell gives it.
    private static int ExitCode(int status) => (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f);

    private static void ThrowIfFailed(int result, string what, ProcessLaunch launch)
    {
        if (result != 0)
        {
            throw new EngineFailureException($"{what}, running {launch.FileName}: {new Win32Exception(result).Message}");
        }
    }

    // The user and system time, whose microseconds are the low half of their word on macOS.
    private static TimeSpan ProcessorTime(LibC.ResourceUsage usage) =>
        TimeSpan.FromSeconds(usage.UserSeconds + usage.SystemSeconds)
        + TimeSpan.FromMicroseconds((int)usage.UserMicroseconds + (int)usage.SystemMicroseconds);

    private readonly record struct Ending(int Status, LibC.ResourceUsage Usage, (TimeSpan ProcessorTime, long Memory) Others, int? StopSignal);

    // The signals routed to the run, which reach its group once it's started; one routed before holds until then.
    private sealed class RoutedSignals
    {
        private readonly Lock gate = new();
        private ProcessGroup? group;
        private int? held;

        public void Forward(PosixSignal signal) => Send(signal == PosixSignal.SIGINT ? LibC.SignalInterrupt : LibC.SignalTerminate);

        public void End() => Send(LibC.SignalKill);

        public void Start(ProcessGroup started)
        {
            lock (gate)
            {
                group = started;
                if (held is { } signal)
                {
                    group.Signal(signal);
                }
            }
        }

        private void Send(int signal)
        {
            lock (gate)
            {
                if (group is null)
                {
                    held = signal;
                }
                else
                {
                    group.Signal(signal);
                }
            }
        }
    }

    // The run's process group, named by its leader's ID, which is signalled and read only while the leader is unreaped,
    // since once it's reaped the ID may be another group's. It keeps the most processor time and memory its readings gave.
    private sealed class ProcessGroup(int processId, ProcessLaunch launch)
    {
        private readonly Lock gate = new();
        private bool reaped;
        private TimeSpan largestProcessorTime;
        private long largestMemory;

        public int ProcessId => processId;

        // What the group's processes took and hold, or null once its leader is reaped.
        public (TimeSpan ProcessorTime, long Memory)? ReadUsage()
        {
            lock (gate)
            {
                if (reaped)
                {
                    return null;
                }

                (TimeSpan ProcessorTime, long Memory) reading = ProcessGroupUsageReader.Read(processId);
                largestProcessorTime = reading.ProcessorTime > largestProcessorTime ? reading.ProcessorTime : largestProcessorTime;
                largestMemory = Math.Max(largestMemory, reading.Memory);
                return reading;
            }
        }

        // What the group's processes other than its leader took and hold, read once the leader has ended and before the
        // group is, so a process no one waits for, as a build server, counts.
        public (TimeSpan ProcessorTime, long Memory) ReadOthers()
        {
            lock (gate)
            {
                (TimeSpan ProcessorTime, long Memory) others;
                try
                {
                    others = ProcessGroupUsageReader.Read(processId, leftOut: processId);
                }
                catch (EngineFailureException failure)
                {
                    throw new EngineFailureException(
                        $"The run's process group couldn't be read as its process ended, running {launch.FileName}: {failure.Message}", failure);
                }

                largestMemory = Math.Max(largestMemory, others.Memory);
                return others;
            }
        }

        // The most processor time and memory a reading of the group gave.
        public (TimeSpan ProcessorTime, long Memory) ReadLargestUsage()
        {
            lock (gate)
            {
                return (largestProcessorTime, largestMemory);
            }
        }

        public void Signal(int signal)
        {
            lock (gate)
            {
                if (!reaped)
                {
                    _ = LibC.KillProcessGroup(processId, signal);
                }
            }
        }

        // Gives the group the terminal's foreground, or ends it where the terminal refuses.
        public void TakeTerminal(int terminal)
        {
            if (LibC.SetTerminalProcessGroup(terminal, processId) != 0)
            {
                string error = new Win32Exception(Marshal.GetLastPInvokeError()).Message;
                _ = EndAndReap();
                throw new EngineFailureException($"The run's process group couldn't take the terminal, running {launch.FileName}: {error}");
            }
        }

        public unsafe void WaitFor(byte* information, int options)
        {
            while (LibC.WaitId(LibC.WaitForProcess, processId, information, options) != 0)
            {
                int error = Marshal.GetLastPInvokeError();
                if (error != LibC.Interrupted)
                {
                    throw Unwaitable(error);
                }
            }
        }

        // Ends every process still in the group, then reaps its leader, for its exit status and its tree's usage.
        public (int Status, LibC.ResourceUsage Usage) EndAndReap()
        {
            lock (gate)
            {
                _ = LibC.KillProcessGroup(processId, LibC.SignalKill);
                while (true)
                {
                    if (LibC.Wait4(processId, out int status, 0, out LibC.ResourceUsage usage) == processId)
                    {
                        reaped = true;
                        return (status, usage);
                    }

                    int error = Marshal.GetLastPInvokeError();
                    if (error != LibC.Interrupted)
                    {
                        throw Unwaitable(error);
                    }
                }
            }
        }

        // A process that can't be waited for may be reaped already, and its ID another's, so its group is signalled no
        // more.
        private EngineFailureException Unwaitable(int error)
        {
            lock (gate)
            {
                reaped = true;
            }

            return error == LibC.NoChild
                ? new EngineFailureException(
                    $"The run's process, {processId}, was reaped by another, which took its exit status, running {launch.FileName}: "
                    + "the engine ignores SIGCHLD, as a parent that ignores it leaves it, or shares its children with another reaper.")
                : new EngineFailureException(
                    $"The run's process, {processId}, couldn't be waited for, running {launch.FileName}: {new Win32Exception(error).Message}");
        }
    }
}
