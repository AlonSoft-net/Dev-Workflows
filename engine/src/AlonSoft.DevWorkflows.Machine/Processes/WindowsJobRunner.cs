using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Native;
using Microsoft.Win32.SafeHandles;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Runs a process on Windows in a job object of its own. The process starts suspended and joins the job before it runs,
/// so every process it starts is in the job, and the job ends them all once it's closed, however the engine ends.
/// </summary>
[SupportedOSPlatform("windows")]
internal static class WindowsJobRunner
{
    public static async Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation)
    {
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

            process = Start(launch);
            if (!Kernel32.AssignProcessToJobObject(job, process.Process))
            {
                _ = Kernel32.TerminateJobObject(job, 1);
                throw Failure("The run's process couldn't join its job object", launch);
            }

            long started = Stopwatch.GetTimestamp();
            if (Kernel32.ResumeThread(process.Thread) == uint.MaxValue)
            {
                throw Failure("The run's process couldn't be resumed", launch);
            }

            await WaitForExitAsync(process.Process, cancellation).ConfigureAwait(false);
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

    // Starts the command line's process suspended, with the engine's standard handles and environment, as .NET's own
    // Process.Start does where it redirects nothing.
    private static unsafe Kernel32.ProcessInformation Start(ProcessLaunch launch)
    {
        string commandLine = WindowsCommandLine.Join(launch.FileName, launch.Arguments);
        char[] buffer = new char[commandLine.Length + 1];
        commandLine.CopyTo(buffer);
        Kernel32.StartupInfo startup = new() { Size = Marshal.SizeOf<Kernel32.StartupInfo>() };

        fixed (char* writable = buffer)
        {
            if (!Kernel32.CreateProcess(
                null, writable, 0, 0, inheritHandles: true, Kernel32.CreateSuspended, 0, null, ref startup, out Kernel32.ProcessInformation process))
            {
                throw Failure($"The run's process couldn't start from the command line {commandLine}", launch);
            }

            return process;
        }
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

    private static InvalidOperationException Failure(string what, ProcessLaunch launch) =>
        new($"{what}, running {launch.FileName}: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");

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
