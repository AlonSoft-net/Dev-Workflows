using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Processes;

namespace AlonSoft.DevWorkflows.Tests.Probe;

/// <summary>Runs a program through the engine's process runner, in a process of its own, as the engine would.</summary>
internal static partial class Runner
{
    private const int SignalChild = 17;
    private const int SignalChildOnMac = 20;
    private const nint Ignore = 1;

    public static async Task<int> RunAsync(string report, bool ignoringChildren, string program, string[] arguments)
    {
        if (ignoringChildren && SetSignalHandler(OperatingSystem.IsMacOS() ? SignalChildOnMac : SignalChild, Ignore) == -1)
        {
            throw new InvalidOperationException($"SIGCHLD couldn't be ignored: {Marshal.GetLastPInvokeError()}");
        }

        try
        {
            ProcessRunSnapshot run = await new ProcessRunner().RunAsync(new ProcessLaunch(program, arguments), CancellationToken.None);
            File.WriteAllText(report, $"exit {run.ExitCode}");
        }
        catch (EngineFailureException failure)
        {
            File.WriteAllText(report, $"failed {failure.Message}");
        }

        return 0;
    }

    [LibraryImport("libc", EntryPoint = "signal", SetLastError = true)]
    private static partial nint SetSignalHandler(int signal, nint handler);
}
