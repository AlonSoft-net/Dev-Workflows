using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Admission;

public sealed class AdmissionRunnerTests
{
    private static readonly OperationKey Key = new("example", "example.check", "default");
    private static readonly ProcessLaunch Launch = new("example", []);

    [Fact]
    public async Task ARunHoldsItsRoomWhileItRunsRecordsItsDemandAndReleasesItsRoomOnceItEnds()
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(3, TimeSpan.FromSeconds(2), TimeSpan.FromSeconds(1), TestMachine.Gigabyte, ProcessTreeAccounting.JobObject), machine.Clock);
        int heldWhileRunning = 0;
        runner.WhileRunning = () =>
        {
            heldWhileRunning = machine.Reservations.Held.Count;
            return Task.CompletedTask;
        };

        int exitCode = await Create(machine, runner).RunAsync(Key, Launch, _ => { }, TestContext.Current.CancellationToken);

        Assert.Equal((3, 1), (exitCode, heldWhileRunning));
        Assert.Empty(machine.Reservations.Held);
        Assert.Equal([Key], machine.Demand.Recorded.Select(run => run.Key));
    }

    [Fact]
    public async Task ARunThatFailsReleasesItsRoom()
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(0, TimeSpan.Zero, TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock)
        {
            WhileRunning = () => throw new InvalidOperationException("the stand-in run failed"),
        };

        _ = await Assert.ThrowsAsync<InvalidOperationException>(
            () => Create(machine, runner).RunAsync(Key, Launch, _ => { }, TestContext.Current.CancellationToken));

        Assert.Empty(machine.Reservations.Held);
    }

    private static AdmissionRunner Create(TestMachine machine, FixedProcessRunner runner) =>
        new(machine.CreateAdmitter(), new OperationRunRecorder(runner, machine.Demand, machine.Clock), machine.Reservations);
}
