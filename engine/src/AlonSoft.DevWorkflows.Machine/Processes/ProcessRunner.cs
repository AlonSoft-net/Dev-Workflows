using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Runs a process and accounts for its whole tree: through a job object on Windows, and through the children's
/// resource usage of a process group of its own on Linux and macOS.
/// </summary>
internal sealed class ProcessRunner : IProcessRunner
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
            return WindowsJobRunner.RunAsync(launch, watch, cancellation);
        }

        if (OperatingSystem.IsLinux() || OperatingSystem.IsMacOS())
        {
            return ProcessGroupRunner.RunAsync(launch, watch, cancellation);
        }

        throw new EngineFailureException(
            $"The engine accounts for a run's processes on Windows, Linux and macOS, and this system is {System.Runtime.InteropServices.RuntimeInformation.OSDescription}.");
    }
}
