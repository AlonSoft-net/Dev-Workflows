using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>
/// Answers each run with the run it was given, moving the clock on by its wall time, and keeps what it ran. Its program
/// is the launch's own, or fails to be found with <see cref="Unfound"/> where that's set, as a run of it does then.
/// </summary>
internal sealed class FixedProcessRunner(ProcessRunSnapshot run, ManualTimeProvider clock) : IProcessRunner
{
    public List<ProcessLaunch> Launched { get; } = [];

    public Func<Task>? WhileRunning { get; set; }

    public EngineFailureException? Unfound { get; set; }

    public List<ProcessUsageWatch?> Watches { get; } = [];

    // The readings the run's watch takes, in order, or a failure's message where one is a string.
    public List<object> Readings { get; } = [];

    public string FindProgram(ProcessLaunch launch) => Unfound is null ? launch.FileName : throw Unfound;

    public Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation) => RunAsync(launch, null, cancellation);

    public async Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, ProcessUsageWatch? watch, CancellationToken cancellation)
    {
        _ = FindProgram(launch);
        Launched.Add(launch);
        Watches.Add(watch);
        if (watch is not null)
        {
            Watch(watch);
        }

        if (WhileRunning is not null)
        {
            await WhileRunning();
        }

        cancellation.ThrowIfCancellationRequested();
        clock.Advance(run.WallTime);
        return run;
    }

    private void Watch(ProcessUsageWatch watch)
    {
        foreach (object reading in Readings)
        {
            if (reading is string failure)
            {
                watch.Fail(failure);
                return;
            }

            try
            {
                watch.Record((ProcessTreeUsageSnapshot)reading);
            }
            catch (EngineFailureException recordFailure)
            {
                watch.Fail(recordFailure.Message);
                return;
            }
        }
    }
}
