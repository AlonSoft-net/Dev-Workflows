using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>Runs an operation's process and records what its whole process tree took as the operation's demand.</summary>
internal sealed class OperationRunRecorder(IProcessRunner runner, IDemandStore store, TimeProvider timeProvider)
{
    /// <summary>
    /// Runs the command line given as the operation's run, and records its demand once it ends, whatever its exit code.
    /// A run that's cancelled records nothing, since it ended before its work did. A demand that can't be recorded is
    /// said, and the run's own result stands.
    /// </summary>
    /// <param name="key">The operation the run is of.</param>
    /// <param name="launch">The command line.</param>
    /// <param name="watch">Takes what the run's process tree uses while it runs, or null where nothing watches it.</param>
    /// <param name="say">Writes a line for the session waiting on the run.</param>
    /// <param name="cancellation">Ends the run.</param>
    /// <returns>The run.</returns>
    public async Task<ProcessRunSnapshot> RunAsync(
        OperationKey key, ProcessLaunch launch, ProcessUsageWatch? watch, Action<string> say, CancellationToken cancellation)
    {
        ArgumentNullException.ThrowIfNull(key);
        ArgumentNullException.ThrowIfNull(launch);
        ArgumentNullException.ThrowIfNull(say);

        DateTimeOffset startedAt = timeProvider.GetUtcNow();
        ProcessRunSnapshot run = await runner.RunAsync(launch, watch, cancellation).ConfigureAwait(false);
        try
        {
            store.RecordDemand(new DemandMeasurement(key, startedAt, run.WallTime, run.ProcessorTime, run.PeakMemory, run.Accounting));
        }
        catch (EngineFailureException failure)
        {
            say($"The run ended with exit code {run.ExitCode}, and its demand couldn't be recorded: {failure.Message}");
        }

        return run;
    }
}
