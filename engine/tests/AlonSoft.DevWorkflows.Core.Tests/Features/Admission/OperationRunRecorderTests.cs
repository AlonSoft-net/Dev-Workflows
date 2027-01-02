using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Core.Tests.Support;
using AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Admission;

public sealed class OperationRunRecorderTests
{
    private static readonly DateTimeOffset Start = new(2027, 1, 2, 8, 0, 0, TimeSpan.Zero);
    private static readonly OperationKey Key = new("example", "example.check", "default");
    private static readonly ProcessLaunch Launch = new("example", ["--check"]);

    [Theory]
    [InlineData(0)]
    [InlineData(3)]
    public async Task ARunRecordsWhatItsTreeTookWhateverItsExitCode(int exitCode)
    {
        ManualTimeProvider clock = new(Start);
        ProcessRunSnapshot run = new(exitCode, TimeSpan.FromSeconds(4), TimeSpan.FromSeconds(6), 512 * 1024 * 1024, ProcessTreeAccounting.JobObject);
        FixedProcessRunner runner = new(run, clock);
        InMemoryDemandStore store = new();

        ProcessRunSnapshot ran = await new OperationRunRecorder(runner, store, clock).RunAsync(Key, Launch, null, _ => { }, TestContext.Current.CancellationToken);

        Assert.Equal(run, ran);
        Assert.Equal([Launch], runner.Launched);
        Assert.Equal(
            [new DemandMeasurement(Key, Start, run.WallTime, run.ProcessorTime, run.PeakMemory, ProcessTreeAccounting.JobObject)],
            store.Recorded);
    }

    [Fact]
    public async Task ARunWhoseDemandCannotBeRecordedGivesItsResultAndSaysWhy()
    {
        ManualTimeProvider clock = new(Start);
        ProcessRunSnapshot run = new(3, TimeSpan.FromSeconds(4), TimeSpan.FromSeconds(6), 512 * 1024 * 1024, ProcessTreeAccounting.JobObject);
        List<string> said = [];

        ProcessRunSnapshot ran = await new OperationRunRecorder(new FixedProcessRunner(run, clock), new FailingDemandStore(), clock)
            .RunAsync(Key, Launch, null, said.Add, TestContext.Current.CancellationToken);

        Assert.Equal(run, ran);
        Assert.Equal(["The run ended with exit code 3, and its demand couldn't be recorded: the stand-in store couldn't record the run"], said);
    }

    [Fact]
    public async Task ACancelledRunRecordsNothing()
    {
        ManualTimeProvider clock = new(Start);
        FixedProcessRunner runner = new(new(0, TimeSpan.FromSeconds(1), TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), clock);
        InMemoryDemandStore store = new();
        using CancellationTokenSource cancellation = new();
        await cancellation.CancelAsync();

        _ = await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => new OperationRunRecorder(runner, store, clock).RunAsync(Key, Launch, null, _ => { }, cancellation.Token));

        Assert.Empty(store.Recorded);
    }
}
