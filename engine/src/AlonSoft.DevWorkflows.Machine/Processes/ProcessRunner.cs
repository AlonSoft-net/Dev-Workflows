using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Runs a process and accounts for its whole tree: through a job object on Windows, and through the children's
/// resource usage of a process group of its own on Linux and macOS. The signals the engine routes to a run while it runs
/// reach its processes.
/// </summary>
/// <param name="foreground">The routes of the signals the engine receives to its runs.</param>
internal sealed class ProcessRunner(ForegroundRunSignals foreground) : IProcessRunner
{
    /// <inheritdoc />
    public string FindProgram(ProcessLaunch launch)
    {
        ArgumentNullException.ThrowIfNull(launch);
        return OperatingSystem.IsWindows() ? WindowsJobRunner.FindProgram(launch) : ProgramResolver.Resolve(launch);
    }

    /// <inheritdoc />
    public Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation) => RunAsync(launch, null, cancellation);

    /// <inheritdoc />
    public Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, ProcessUsageWatch? watch, CancellationToken cancellation)
    {
        ArgumentNullException.ThrowIfNull(launch);

        if (OperatingSystem.IsWindows())
        {
            return WindowsJobRunner.RunAsync(launch, watch, foreground, cancellation);
        }

        if (OperatingSystem.IsLinux() || OperatingSystem.IsMacOS())
        {
            return ProcessGroupRunner.RunAsync(launch, watch, foreground, cancellation);
        }

        throw new EngineFailureException(
            $"The engine accounts for a run's processes on Windows, Linux and macOS, and this system is {System.Runtime.InteropServices.RuntimeInformation.OSDescription}.");
    }
}
