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

    public InvalidOperationException? Unfound { get; set; }

    public string FindProgram(ProcessLaunch launch) => Unfound is null ? launch.FileName : throw Unfound;

    public async Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation)
    {
        _ = FindProgram(launch);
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
