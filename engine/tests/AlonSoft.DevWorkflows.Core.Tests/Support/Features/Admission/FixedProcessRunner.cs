using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>Answers each run with the run it was given, moving the clock on by its wall time, and keeps what it ran.</summary>
internal sealed class FixedProcessRunner(ProcessRunSnapshot run, ManualTimeProvider clock) : IProcessRunner
{
    public List<ProcessLaunch> Launched { get; } = [];

    public Func<Task>? WhileRunning { get; set; }

    public async Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation)
    {
        Launched.Add(launch);
        if (WhileRunning is not null)
        {
            await WhileRunning();
        }

        cancellation.ThrowIfCancellationRequested();
        clock.Advance(run.WallTime);
        return run;
    }
}
