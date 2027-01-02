using System.Collections;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text;
using AlonSoft.DevWorkflows.Machine.Native;

namespace Probe.Supervision;

/// <summary>
/// A process tree on Windows in a job object of its own, from the engine's WindowsJobRunner on engine/admission: the
/// process is created in the job, so every process it starts is in the job from its first instruction, and the job
/// ends them all once it's closed. The probe ends the job through TerminateJobObject rather than by closing it, so the
/// job can still be read to count what remains.
/// </summary>
[SupportedOSPlatform("windows")]
internal sealed class WindowsJobTree : IProcessTree
{
    private readonly nint job;
    private readonly nint process;

    private WindowsJobTree(nint job, nint process)
    {
        this.job = job;
        this.process = process;
    }

    public string Accounting => "job object";

    public static WindowsJobTree Start(string program, IReadOnlyList<string> arguments)
    {
        nint job = Kernel32.CreateJobObject(0, 0);
        if (job == 0)
        {
            throw Failure("A job object for the run couldn't be made");
        }

        Kernel32.JobObjectExtendedLimitInformation limits = default;
        limits.BasicLimitInformation.LimitFlags = Kernel32.JobObjectLimitKillOnJobClose;
        if (!Kernel32.SetInformationJobObject(
            job, Kernel32.JobObjectExtendedLimitInformationClass, ref limits, Marshal.SizeOf<Kernel32.JobObjectExtendedLimitInformation>()))
        {
            throw Failure("The run's job object couldn't be set to end its processes once it's closed");
        }

        Kernel32.ProcessInformation started = StartInJob(job, program, WindowsCommandLine.Join(program, arguments));
        _ = Kernel32.CloseHandle(started.Thread);
        return new WindowsJobTree(job, started.Process);
    }

    // The processor time the job's processes took, those that ended with them, and the memory its running processes
    // hold of their own.
    public unsafe (TimeSpan ProcessorTime, long Memory) ReadUsage()
    {
        Kernel32.JobObjectBasicAccountingInformation accounting = ReadAccounting();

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

                    throw new InvalidOperationException($"The run's job object's processes couldn't be read: {new Win32Exception(error).Message}");
                }

                uint listed = ((uint*)information)[1];
                nint* ids = (nint*)(information + (2 * sizeof(uint)));
                HashSet<nint> processIds = [];
                for (int index = 0; index < listed; index++)
                {
                    _ = processIds.Add(ids[index]);
                }

                return (TimeSpan.FromTicks(accounting.TotalUserTime + accounting.TotalKernelTime), WindowsProcessReader.ReadPrivateMemory(processIds));
            }
        }
    }

    // Windows has no group to forward a stop to: the job is ended, as the engine's runner ends it.
    public (bool BySignal, bool Asked) StopByOwnSignal() => (false, false);

    public FinalUsage End()
    {
        if (!Kernel32.TerminateJobObject(job, 1))
        {
            throw Failure("The run's job object couldn't be ended");
        }

        using (ProcessWaitHandle handle = new(process))
        {
            if (!handle.WaitOne(TimeSpan.FromSeconds(5)))
            {
                throw new InvalidOperationException("The tree's root didn't end within 5 s of its job's end.");
            }
        }

        if (!Kernel32.GetExitCodeProcess(process, out uint exitCode))
        {
            throw Failure("The run's exit code couldn't be read");
        }

        Kernel32.JobObjectBasicAccountingInformation accounting = ReadAccounting();
        if (!Kernel32.QueryInformationJobObject(
                job, Kernel32.JobObjectExtendedLimitInformationClass, out Kernel32.JobObjectExtendedLimitInformation extended,
                Marshal.SizeOf<Kernel32.JobObjectExtendedLimitInformation>(), 0))
        {
            throw Failure("The run's job object couldn't be read");
        }

        return new FinalUsage(
            (int)exitCode,
            TimeSpan.FromTicks(accounting.TotalUserTime + accounting.TotalKernelTime).TotalSeconds,
            extended.PeakJobMemoryUsed / (double)(1 << 20));
    }

    public int CountRemaining() => (int)ReadAccounting().ActiveProcesses;

    private Kernel32.JobObjectBasicAccountingInformation ReadAccounting() =>
        Kernel32.QueryInformationJobObject(
            job, Kernel32.JobObjectBasicAccountingInformationClass, out Kernel32.JobObjectBasicAccountingInformation accounting,
            Marshal.SizeOf<Kernel32.JobObjectBasicAccountingInformation>(), 0)
            ? accounting
            : throw Failure("The run's job object couldn't be read");

    // Creates the process in the job, through the process's attribute list, with the engine's standard handles and its
    // environment, as .NET's own Process.Start does where it redirects nothing.
    private static unsafe Kernel32.ProcessInformation StartInJob(nint job, string application, string commandLine)
    {
        nint size = 0;
        _ = Kernel32.InitializeProcThreadAttributeList(0, 1, 0, ref size);
        nint attributes = Marshal.AllocHGlobal(size);
        try
        {
            if (!Kernel32.InitializeProcThreadAttributeList(attributes, 1, 0, ref size))
            {
                throw Failure("The run's process attributes couldn't be made");
            }

            try
            {
                nint jobs = job;
                if (!Kernel32.UpdateProcThreadAttribute(attributes, 0, Kernel32.ProcThreadAttributeJobList, &jobs, sizeof(nint), 0, 0))
                {
                    throw Failure("The run's process couldn't be given its job object");
                }

                char[] line = new char[commandLine.Length + 1];
                commandLine.CopyTo(line);
                char[] environment = ReadEnvironmentBlock();
                Kernel32.StartupInfoEx startup = new() { AttributeList = attributes };
                startup.StartupInfo.Size = Marshal.SizeOf<Kernel32.StartupInfoEx>();

                fixed (char* writable = line)
                fixed (char* block = environment)
                {
                    if (!Kernel32.CreateProcess(
                        application, writable, 0, 0, inheritHandles: true,
                        Kernel32.ExtendedStartupInfoPresent | Kernel32.CreateUnicodeEnvironment, block, null, ref startup,
                        out Kernel32.ProcessInformation process))
                    {
                        throw Failure($"The run's process couldn't start from the command line {commandLine}");
                    }

                    return process;
                }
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

    // The engine's environment, as Windows' sorted block of name=value strings.
    private static char[] ReadEnvironmentBlock()
    {
        SortedDictionary<string, string> variables = new(StringComparer.OrdinalIgnoreCase);
        foreach (DictionaryEntry entry in Environment.GetEnvironmentVariables())
        {
            variables[(string)entry.Key] = (string?)entry.Value ?? "";
        }

        StringBuilder block = new();
        foreach ((string name, string value) in variables)
        {
            block.Append(name).Append('=').Append(value).Append('\0');
        }

        return [.. block.Append('\0').ToString()];
    }

    // The failure, with the error the call that failed left, read before any other call can replace it.
    private static InvalidOperationException Failure(string what)
    {
        int error = Marshal.GetLastPInvokeError();
        return new InvalidOperationException($"{what}: {new Win32Exception(error).Message}");
    }

    // The process's handle as a wait handle, which the process's own handle still owns.
    private sealed class ProcessWaitHandle : WaitHandle
    {
        public ProcessWaitHandle(nint process) => SafeWaitHandle = new Microsoft.Win32.SafeHandles.SafeWaitHandle(process, ownsHandle: false);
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
