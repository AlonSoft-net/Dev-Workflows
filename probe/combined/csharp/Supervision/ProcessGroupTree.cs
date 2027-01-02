using System.Collections;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using AlonSoft.DevWorkflows.Machine.Native;

namespace Probe.Supervision;

/// <summary>
/// A process tree on Linux or macOS in a process group of its own, from the engine's ProcessGroupRunner on
/// engine/admission: started through <c>posix_spawn</c>, its root waited for through <c>waitid</c> without reaping it,
/// then its group ended and its root reaped through <c>wait4</c>, for the usage of every process its parent waited for.
/// The engine forwards an interrupt or a termination it receives to the group. The runner's handling of the
/// controlling terminal is left out: the probe runs without taking one.
/// </summary>
[UnsupportedOSPlatform("windows")]
internal sealed class ProcessGroupTree : IProcessTree
{
    private readonly ProcessGroup group;
    private readonly Task<Ending> waiting;

    private ProcessGroupTree(ProcessGroup group)
    {
        this.group = group;
        waiting = Task.Factory.StartNew(() => WaitFor(group), CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);
    }

    public string Accounting => "process group, wait4";

    public static ProcessGroupTree Start(string program, IReadOnlyList<string> arguments) =>
        new(new ProcessGroup(Spawn(program, arguments)));

    public (TimeSpan ProcessorTime, long Memory) ReadUsage() =>
        group.ReadUsage() ?? throw new InvalidOperationException("The tree's root has been reaped, so its group can't be read.");

    // The probe sends itself SIGINT, and the engine's handlers, as its runner registers them for a run's wait, forward
    // the signal to the tree's group.
    public (bool BySignal, bool Asked) StopByOwnSignal()
    {
        TaskCompletionSource<bool> forwarded = new(TaskCreationOptions.RunContinuationsAsynchronously);
        using PosixSignalRegistration interrupt = PosixSignalRegistration.Create(
            PosixSignal.SIGINT, context => forwarded.TrySetResult(Forward(context, group, LibC.SignalInterrupt)));
        using PosixSignalRegistration terminate = PosixSignalRegistration.Create(
            PosixSignal.SIGTERM, context => forwarded.TrySetResult(Forward(context, group, LibC.SignalTerminate)));
        if (LibC.Kill(Environment.ProcessId, LibC.SignalInterrupt) != 0)
        {
            throw new InvalidOperationException($"The probe couldn't interrupt itself: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        return forwarded.Task.Wait(TimeSpan.FromSeconds(2))
            ? (true, forwarded.Task.Result)
            : throw new InvalidOperationException("The probe's own interrupt didn't arrive within 2 s.");
    }

    // Ends the group as the runner does on a cancelled run, and takes the root's status and usage from the wait.
    public FinalUsage End()
    {
        group.Signal(LibC.SignalKill);
        if (!((IAsyncResult)waiting).AsyncWaitHandle.WaitOne(TimeSpan.FromSeconds(5)))
        {
            throw new InvalidOperationException("The tree's root wasn't reaped within 5 s of its group's kill.");
        }

        Ending ending = waiting.GetAwaiter().GetResult();
        long maximumResident = OperatingSystem.IsMacOS() ? ending.Usage.MaximumResidentSet : ending.Usage.MaximumResidentSet * 1024;
        return new FinalUsage(ExitCode(ending.Status), ProcessorTime(ending.Usage).TotalSeconds, 0, maximumResident / (double)(1 << 20));
    }

    // The group's members, read after its root is reaped, as B3's probes count them.
    public int CountRemaining() => ProcessGroupUsageReader.Read(group.ProcessId).Members;

    // Waits for the run's process to end, leaving it unreaped until its group is ended, so the group's ID, its own, is
    // still no other's. A stop of the process is consumed, and ends the group.
    private static unsafe Ending WaitFor(ProcessGroup group)
    {
        byte* information = stackalloc byte[LibC.SignalInformationSize];
        int? stopSignal = null;
        while (true)
        {
            new Span<byte>(information, LibC.SignalInformationSize).Clear();
            group.WaitFor(information, LibC.WaitExited | LibC.WaitStopped | LibC.WaitNoWait);
            if (*(int*)(information + LibC.SignalCodeOffset) != LibC.ChildStopped)
            {
                (int status, LibC.ResourceUsage usage) = group.EndAndReap();
                return new Ending(status, usage, stopSignal);
            }

            int signal = *(int*)(information + LibC.SignalStatusOffset);
            group.WaitFor(information, LibC.WaitStopped | LibC.WaitNoHang);
            stopSignal ??= signal;
            group.Signal(LibC.SignalKill);
        }
    }

    // Starts the program in a new process group whose ID is its own, with the engine's environment and standard handles.
    private static unsafe int Spawn(string program, IReadOnlyList<string> launchArguments)
    {
        List<nint> allocated = [];
        nint attributes = Marshal.AllocHGlobal(LibC.SpawnAttributesSize);
        try
        {
            ThrowIfFailed(LibC.SpawnAttributesInitialize(attributes), "The run's spawn attributes couldn't be made");
            try
            {
                ThrowIfFailed(LibC.SpawnAttributesSetFlags(attributes, LibC.SpawnSetProcessGroup), "The run's process group couldn't be asked for");
                ThrowIfFailed(LibC.SpawnAttributesSetProcessGroup(attributes, 0), "The run's process group couldn't be asked for");

                nint[] arguments = [.. new[] { program }.Concat(launchArguments).Select(Allocate), 0];
                nint[] environment = [.. ReadEnvironment().Select(Allocate), 0];

                fixed (nint* argumentList = arguments)
                fixed (nint* environmentList = environment)
                {
                    int result = LibC.Spawn(out int processId, program, 0, attributes, argumentList, environmentList);
                    ThrowIfFailed(result, $"The run's process couldn't start from {program}");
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

    private static IEnumerable<string> ReadEnvironment()
    {
        foreach (DictionaryEntry entry in Environment.GetEnvironmentVariables())
        {
            yield return $"{entry.Key}={entry.Value}";
        }
    }

    private static bool Forward(PosixSignalContext context, ProcessGroup group, int signal)
    {
        context.Cancel = true;
        return group.Signal(signal);
    }

    // The exit code, or 128 and the signal for a process a signal ended, as a shell gives it.
    private static int ExitCode(int status) => (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f);

    private static void ThrowIfFailed(int result, string what)
    {
        if (result != 0)
        {
            throw new InvalidOperationException($"{what}: {new Win32Exception(result).Message}");
        }
    }

    // The user and system time, whose microseconds are the low half of their word on macOS.
    private static TimeSpan ProcessorTime(LibC.ResourceUsage usage) =>
        TimeSpan.FromSeconds(usage.UserSeconds + usage.SystemSeconds)
        + TimeSpan.FromMicroseconds((int)usage.UserMicroseconds + (int)usage.SystemMicroseconds);

    private readonly record struct Ending(int Status, LibC.ResourceUsage Usage, int? StopSignal);

    // The run's process group, named by its leader's ID, which is signalled only while the leader is unreaped, since
    // once it's reaped the ID may be another group's.
    private sealed class ProcessGroup(int processId)
    {
        private readonly Lock gate = new();
        private bool reaped;

        public int ProcessId => processId;

        // What the group's processes took and hold, read while its leader is unreaped, so the group's ID is still its
        // own, or null once it's reaped.
        public (TimeSpan ProcessorTime, long Memory)? ReadUsage()
        {
            lock (gate)
            {
                if (reaped)
                {
                    return null;
                }

                (TimeSpan processorTime, long memory, _) = ProcessGroupUsageReader.Read(processId);
                return (processorTime, memory);
            }
        }

        // Signals the group while its leader is unreaped; whether it was signalled.
        public bool Signal(int signal)
        {
            lock (gate)
            {
                return !reaped && LibC.KillProcessGroup(processId, signal) == 0;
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

        private InvalidOperationException Unwaitable(int error)
        {
            lock (gate)
            {
                reaped = true;
            }

            return new InvalidOperationException($"The run's process, {processId}, couldn't be waited for: {new Win32Exception(error).Message}");
        }
    }
}
