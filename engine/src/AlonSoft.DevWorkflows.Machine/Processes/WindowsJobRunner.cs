using System.Collections;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Native;
using Microsoft.Win32.SafeHandles;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Runs a process on Windows in a job object of its own. The process is created in the job, so every process it starts
/// is in the job from its first instruction, and the job ends them all once it's closed, however the engine ends.
/// </summary>
/// <remarks>
/// A program is found on the <c>PATH</c> alone, and started by its full path. A batch file runs through <c>cmd.exe</c>,
/// which reads <c>&amp;</c>, <c>|</c>, <c>%</c> and their kind in an argument as its own syntax, so an argument that holds
/// one is refused rather than passed.
/// </remarks>
[SupportedOSPlatform("windows")]
internal static class WindowsJobRunner
{
    // The characters cmd.exe reads as its own syntax in a batch file's command line, even within quotes.
    private static readonly char[] BatchSyntax = ['&', '|', '<', '>', '^', '%', '!', '"', '(', ')', '\r', '\n'];

    public static async Task<ProcessRunSnapshot> RunAsync(
        ProcessLaunch launch, ProcessUsageWatch? watch, ForegroundRunSignals foreground, CancellationToken cancellation)
    {
        (_, string application, string commandLine) = ReadCommandLine(launch);

        nint job = Kernel32.CreateJobObject(0, 0);
        if (job == 0)
        {
            throw Failure("A job object for the run couldn't be made", launch);
        }

        Kernel32.ProcessInformation process = default;
        try
        {
            Kernel32.JobObjectExtendedLimitInformation limits = default;
            limits.BasicLimitInformation.LimitFlags = Kernel32.JobObjectLimitKillOnJobClose;
            if (!Kernel32.SetInformationJobObject(
                job, Kernel32.JobObjectExtendedLimitInformationClass, ref limits, Marshal.SizeOf<Kernel32.JobObjectExtendedLimitInformation>()))
            {
                throw Failure("The run's job object couldn't be set to end its processes once it's closed", launch);
            }

            long started = Stopwatch.GetTimestamp();
            process = StartInJob(job, application, commandLine, launch);
            using (CancellationTokenSource watching = new())
            {
                Task watched = ProcessTreeUsageWatcher.WatchAsync(watch, () => ReadUsage(job), started, watching.Token);
                try
                {
                    // The run's processes share the engine's console, which gives them its interrupt itself, so the engine
                    // waits for them on the first request it receives, and ends the job on a later one.
                    using (foreground.Route(_ => { }, () => _ = Kernel32.TerminateJobObject(job, Kernel32.ControlCExit)))
                    {
                        await WaitForExitAsync(process.Process, cancellation).ConfigureAwait(false);
                    }
                }
                finally
                {
                    // The watch reads the job, so it ends before the job's handle closes.
                    await watching.CancelAsync().ConfigureAwait(false);
                    await watched.ConfigureAwait(false);
                }
            }

            TimeSpan wallTime = Stopwatch.GetElapsedTime(started);

            if (!Kernel32.GetExitCodeProcess(process.Process, out uint exitCode))
            {
                throw Failure("The run's exit code couldn't be read", launch);
            }

            if (!Kernel32.QueryInformationJobObject(
                    job, Kernel32.JobObjectBasicAccountingInformationClass, out Kernel32.JobObjectBasicAccountingInformation accounting,
                    Marshal.SizeOf<Kernel32.JobObjectBasicAccountingInformation>(), 0)
                || !Kernel32.QueryInformationJobObject(
                    job, Kernel32.JobObjectExtendedLimitInformationClass, out Kernel32.JobObjectExtendedLimitInformation extended,
                    Marshal.SizeOf<Kernel32.JobObjectExtendedLimitInformation>(), 0))
            {
                throw Failure("The run's job object couldn't be read", launch);
            }

            return new ProcessRunSnapshot(
                (int)exitCode,
                wallTime,
                TimeSpan.FromTicks(accounting.TotalUserTime + accounting.TotalKernelTime),
                (long)extended.PeakJobMemoryUsed,
                ProcessTreeAccounting.JobObject);
        }
        finally
        {
            if (process.Thread != 0)
            {
                _ = Kernel32.CloseHandle(process.Thread);
            }

            if (process.Process != 0)
            {
                _ = Kernel32.CloseHandle(process.Process);
            }

            // Closing the job ends each process of the tree still running.
            _ = Kernel32.CloseHandle(job);
        }
    }

    // The processor time the job's processes took, those that ended with them, and the memory its running processes
    // hold of their own.
    private static unsafe (TimeSpan ProcessorTime, long Memory)? ReadUsage(nint job)
    {
        if (!Kernel32.QueryInformationJobObject(
                job, Kernel32.JobObjectBasicAccountingInformationClass, out Kernel32.JobObjectBasicAccountingInformation accounting,
                Marshal.SizeOf<Kernel32.JobObjectBasicAccountingInformation>(), 0))
        {
            throw new EngineFailureException($"The run's job object couldn't be read: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        }

        // The list is two counts, the processes assigned and those listed, then an ID for each listed.
        for (int capacity = 64; ; capacity *= 2)
        {
            int length = (2 * sizeof(uint)) + (capacity * sizeof(nint));
            byte[] buffer = new byte[length];
            fixed (byte* information = buffer)
            {
                if (!Kernel32.QueryInformationJobObject(job, Kernel32.JobObjectBasicProcessIdListClass, information, length, 0))
                {
                    int error = Marshal.GetLastPInvokeError();
                    if (error == Kernel32.ErrorMoreData)
                    {
                        continue;
                    }

                    throw new EngineFailureException($"The run's job object's processes couldn't be read: {new Win32Exception(error).Message}");
                }

                uint listed = ((uint*)information)[1];
                nint* ids = (nint*)(information + (2 * sizeof(uint)));
                HashSet<nint> processIds = [];
                for (int index = 0; index < listed; index++)
                {
                    _ = processIds.Add(ids[index]);
                }

                return (TimeSpan.FromTicks(accounting.TotalUserTime + accounting.TotalKernelTime), ProcessReader.ReadWindowsPrivateMemory(processIds));
            }
        }
    }

    /// <summary>
    /// Finds the program the launch starts, and refuses it as its run would before any process starts: a batch file
    /// with an argument cmd.exe reads as its own syntax, or a file that's neither a program nor a batch file.
    /// </summary>
    public static string FindProgram(ProcessLaunch launch) => ReadCommandLine(launch).Program;

    // The program found, the program to start and its command line: the program itself, or cmd.exe for a batch file.
    private static (string Program, string Application, string CommandLine) ReadCommandLine(ProcessLaunch launch)
    {
        string program = ProgramResolver.Resolve(launch);
        string extension = Path.GetExtension(program);

        if (extension.Equals(".exe", StringComparison.OrdinalIgnoreCase) || extension.Equals(".com", StringComparison.OrdinalIgnoreCase))
        {
            return (program, program, WindowsCommandLine.Join(program, launch.Arguments));
        }

        if (extension.Equals(".cmd", StringComparison.OrdinalIgnoreCase) || extension.Equals(".bat", StringComparison.OrdinalIgnoreCase))
        {
            if (program.IndexOfAny(['%', '"']) >= 0)
            {
                throw new ProgramNotRunnableException(
                    $"The run's program, {program}, is a batch file, which cmd.exe runs, and its path holds a character cmd.exe reads as its own syntax, so it isn't run.");
            }

            string? unsafeArgument = launch.Arguments.FirstOrDefault(argument => argument.IndexOfAny(BatchSyntax) >= 0);
            if (unsafeArgument is not null)
            {
                throw new ProgramNotRunnableException(
                    $"The run's program, {program}, is a batch file, which cmd.exe runs, and its argument '{unsafeArgument}' holds " +
                    "a character cmd.exe reads as its own syntax, so it isn't run.");
            }

            string shell = Path.Combine(Environment.SystemDirectory, "cmd.exe");
            StringBuilder line = new($"\"{shell}\" /d /v:off /s /c \"\"{program}\"");
            foreach (string argument in launch.Arguments)
            {
                line.Append(' ');
                line.Append(argument.Length == 0 || argument.AsSpan().IndexOfAny(" \t,;=") >= 0 ? $"\"{argument}\"" : argument);
            }

            return (program, shell, line.Append('"').ToString());
        }

        throw new ProgramNotRunnableException(
            $"The run's program, {program}, is neither a program nor a batch file, so Windows can't start it as a process.");
    }

    // Creates the process in the job, through the process's attribute list, with the engine's standard handles and its
    // environment with the launch's variables set, as .NET's own Process.Start does where it redirects nothing.
    private static unsafe Kernel32.ProcessInformation StartInJob(nint job, string application, string commandLine, ProcessLaunch launch)
    {
        nint size = 0;
        _ = Kernel32.InitializeProcThreadAttributeList(0, 1, 0, ref size);
        nint attributes = Marshal.AllocHGlobal(size);
        try
        {
            if (!Kernel32.InitializeProcThreadAttributeList(attributes, 1, 0, ref size))
            {
                throw Failure("The run's process attributes couldn't be made", launch);
            }

            try
            {
                nint jobs = job;
                if (!Kernel32.UpdateProcThreadAttribute(attributes, 0, Kernel32.ProcThreadAttributeJobList, &jobs, sizeof(nint), 0, 0))
                {
                    throw Failure("The run's process couldn't be given its job object", launch);
                }

                char[] line = new char[commandLine.Length + 1];
                commandLine.CopyTo(line);
                char[] environment = ReadEnvironmentBlock(launch.Environment);
                Kernel32.StartupInfoEx startup = new() { AttributeList = attributes };
                startup.StartupInfo.Size = Marshal.SizeOf<Kernel32.StartupInfoEx>();

                // A file Windows can't run raises a dialog that holds the start until someone answers it, so the start
                // fails at once instead. The thread's mode alone changes, so the run's process keeps the engine's own mode.
                uint errorMode = Kernel32.GetThreadErrorMode();
                if (!Kernel32.SetThreadErrorMode(errorMode | Kernel32.FailCriticalErrors, out _))
                {
                    throw Failure("The engine's thread couldn't refuse Windows' dialogs while it starts the run's process", launch);
                }

                bool started;
                int error;
                Kernel32.ProcessInformation process;
                try
                {
                    fixed (char* writable = line)
                    fixed (char* block = environment)
                    {
                        started = Kernel32.CreateProcess(
                            application, writable, 0, 0, inheritHandles: true,
                            Kernel32.ExtendedStartupInfoPresent | Kernel32.CreateUnicodeEnvironment, block, null, ref startup,
                            out process);
                        error = Marshal.GetLastPInvokeError();
                    }
                }
                finally
                {
                    _ = Kernel32.SetThreadErrorMode(errorMode, out _);
                }

                return started
                    ? process
                    : throw StartFailure($"The run's process couldn't start from the command line {commandLine}", error, launch);
            }
            finally
            {
                Kernel32.DeleteProcThreadAttributeList(attributes);
            }
        }
        finally
        {
            Marshal.FreeHGlobal(attributes);
        }
    }

    // The engine's environment with the variables given set, as Windows' sorted block of name=value strings.
    private static char[] ReadEnvironmentBlock(IReadOnlyDictionary<string, string> set)
    {
        SortedDictionary<string, string> variables = new(StringComparer.OrdinalIgnoreCase);
        foreach (DictionaryEntry entry in Environment.GetEnvironmentVariables())
        {
            variables[(string)entry.Key] = (string?)entry.Value ?? "";
        }

        foreach ((string name, string value) in set)
        {
            variables[name] = value;
        }

        StringBuilder block = new();
        foreach ((string name, string value) in variables)
        {
            block.Append(name).Append('=').Append(value).Append('\0');
        }

        return [.. block.Append('\0').ToString()];
    }

    private static async Task WaitForExitAsync(nint process, CancellationToken cancellation)
    {
        using ProcessWaitHandle handle = new(process);
        TaskCompletionSource exited = new(TaskCreationOptions.RunContinuationsAsynchronously);
        RegisteredWaitHandle registration = ThreadPool.RegisterWaitForSingleObject(
            handle, (_, _) => exited.TrySetResult(), null, Timeout.Infinite, executeOnlyOnce: true);
        try
        {
            await exited.Task.WaitAsync(cancellation).ConfigureAwait(false);
        }
        finally
        {
            _ = registration.Unregister(null);
        }
    }

    // The failure to start the run's process, as the error names it: a program that's gone, or one Windows can't run.
    private static EngineFailureException StartFailure(string what, int error, ProcessLaunch launch)
    {
        string message = $"{what}, running {launch.FileName}: {new Win32Exception(error).Message}";
        return error switch
        {
            Kernel32.ErrorFileNotFound or Kernel32.ErrorPathNotFound => new ProgramNotFoundException(message),
            Kernel32.ErrorAccessDenied or Kernel32.ErrorBadFormat or Kernel32.ErrorInvalidFormat or Kernel32.ErrorMachineTypeMismatch
                => new ProgramNotRunnableException(message),
            _ => new EngineFailureException(message),
        };
    }

    // The failure, with the error the call that failed left, read before any other call can replace it.
    private static EngineFailureException Failure(string what, ProcessLaunch launch)
    {
        int error = Marshal.GetLastPInvokeError();
        return new EngineFailureException($"{what}, running {launch.FileName}: {new Win32Exception(error).Message}");
    }

    // The process's handle as a wait handle, which the process's own handle still owns.
    private sealed class ProcessWaitHandle : WaitHandle
    {
        public ProcessWaitHandle(nint process) => SafeWaitHandle = new SafeWaitHandle(process, ownsHandle: false);
    }
}

/// <summary>A command line on Windows, quoted as the C runtime's parsing reads each argument back as it was.</summary>
internal static class WindowsCommandLine
{
    public static string Join(string fileName, IReadOnlyList<string> arguments)
    {
        StringBuilder line = new();
        Append(line, fileName);
        foreach (string argument in arguments)
        {
            line.Append(' ');
            Append(line, argument);
        }

        return line.ToString();
    }

    private static void Append(StringBuilder line, string argument)
    {
        if (argument.Length > 0 && argument.AsSpan().IndexOfAny(" \t\n\v\"") < 0)
        {
            line.Append(argument);
            return;
        }

        line.Append('"');
        for (int index = 0; index < argument.Length; index++)
        {
            int backslashes = 0;
            while (index < argument.Length && argument[index] == '\\')
            {
                backslashes++;
                index++;
            }

            if (index == argument.Length)
            {
                line.Append('\\', backslashes * 2);
            }
            else if (argument[index] == '"')
            {
                line.Append('\\', (backslashes * 2) + 1).Append('"');
            }
            else
            {
                line.Append('\\', backslashes).Append(argument[index]);
            }
        }

        line.Append('"');
    }
}
