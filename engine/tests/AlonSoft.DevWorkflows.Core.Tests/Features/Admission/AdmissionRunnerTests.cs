using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Admission;

public sealed class AdmissionRunnerTests
{
    private static readonly OperationKey Key = new("example", "example.check", "default");
    private static readonly ProcessLaunch Launch = new("example", []) { Environment = new Dictionary<string, string> { ["EXAMPLE"] = "kept" } };

    private static AdmissionRunRequest Request => new(Key.Project, Key.Operation, Key.Configuration, Launch);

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

        int exitCode = await Create(machine, runner).RunAsync(Request, _ => { }, TestContext.Current.CancellationToken);

        Assert.Equal((3, 1), (exitCode, heldWhileRunning));
        Assert.Empty(machine.Reservations.Held);
        Assert.Equal([Key], machine.Demand.Recorded.Select(run => run.Key));
    }

    [Fact]
    public async Task ARunRecordsWhatItsTreeUsesOnItsReservationAtEachReadingWhileItRuns()
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(0, TimeSpan.FromSeconds(1), TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock);
        runner.Readings.Add(new ProcessTreeUsageSnapshot(2, 3 * TestMachine.Gigabyte));
        runner.Readings.Add(new ProcessTreeUsageSnapshot(0.5, TestMachine.Gigabyte));
        ResourceDemand? usage = null;
        runner.WhileRunning = () =>
        {
            usage = Assert.Single(machine.Reservations.Held).Usage;
            return Task.CompletedTask;
        };

        _ = await Create(machine, runner).RunAsync(Request, _ => { }, TestContext.Current.CancellationToken);

        Assert.Equal(new ResourceDemand(0.5, TestMachine.Gigabyte), usage);
        Assert.Equal(Admitter.LoadReadingPause, Assert.Single(runner.Watches)?.Interval);
    }

    [Theory]
    [InlineData(false, "The run's usage can't be recorded, so its room counts at its demand: the stand-in reading failed")]
    [InlineData(true, "The run's usage can't be recorded, and its last record can't be cleared, so its room counts at the larger of its demand and that record: the stand-in store couldn't record the run's usage the stand-in store couldn't record the run's usage")]
    public async Task ARunWhoseUsageCannotBeRecordedSaysWhyAndHoldsItsRoomAtItsDemand(bool storeFails, string why)
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(0, TimeSpan.FromSeconds(1), TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock);
        runner.Readings.Add(new ProcessTreeUsageSnapshot(2, 3 * TestMachine.Gigabyte));
        runner.Readings.Add("the stand-in reading failed");
        ResourceDemand? usage = new(-1, -1);
        runner.WhileRunning = () =>
        {
            usage = Assert.Single(machine.Reservations.Held).Usage;
            return Task.CompletedTask;
        };
        List<string> said = [];

        _ = await Create(machine, runner, storeFails ? new FailingUsageStore(machine.Reservations) : null)
            .RunAsync(Request, said.Add, TestContext.Current.CancellationToken);

        Assert.Equal([why], said);
        Assert.Null(usage);
    }

    [Fact]
    public async Task ARunNestedInAnAdmittedRunRecordsNoUsage()
    {
        TestMachine machine = new();
        machine.Environment.Variables[Admitter.NestingMark] = "1";
        FixedProcessRunner runner = new(new(0, TimeSpan.FromSeconds(1), TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock);

        _ = await Create(machine, runner).RunAsync(Request, _ => { }, TestContext.Current.CancellationToken);

        Assert.Equal([null], runner.Watches);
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
            () => Create(machine, runner).RunAsync(Request, _ => { }, TestContext.Current.CancellationToken));

        Assert.Empty(machine.Reservations.Held);
    }

    [Fact]
    public async Task ARunsProcessesAreMarkedAsNestedInItWithTheLaunchsOwnVariables()
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(0, TimeSpan.FromSeconds(1), TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock);

        _ = await Create(machine, runner).RunAsync(Request, _ => { }, TestContext.Current.CancellationToken);

        ProcessLaunch launched = Assert.Single(runner.Launched);
        Assert.Equal(
            new Dictionary<string, string> { ["EXAMPLE"] = "kept", [Admitter.NestingMark] = "1" },
            launched.Environment);
        Assert.Equal((Launch.FileName, Launch.Arguments), (launched.FileName, launched.Arguments));
    }

    [Fact]
    public async Task ARunWithNoProjectNamedIsOfTheProjectItsFolderIsIn()
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(0, TimeSpan.FromSeconds(1), TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock);
        FakeProjectReader projects = new("/example/repository");
        machine.Environment.CurrentFolder = "/example/repository/engine";

        _ = await Create(machine, runner, projects: projects).RunAsync(Request with { Project = null }, _ => { }, TestContext.Current.CancellationToken);

        Assert.Equal(["/example/repository/engine"], projects.Read);
        Assert.Equal([Key with { Project = "/example/repository" }], machine.Demand.Recorded.Select(run => run.Key));
    }

    [Fact]
    public async Task ARunWhoseRoomCannotBeReleasedKeepsItsExitCodeAndSaysWhy()
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(3, TimeSpan.FromSeconds(1), TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock);
        List<string> said = [];

        int exitCode = await Create(machine, runner, new FailingReleaseStore(machine.Reservations))
            .RunAsync(Request, said.Add, TestContext.Current.CancellationToken);

        Assert.Equal(3, exitCode);
        Assert.Equal(
            ["The run's room couldn't be released, so the next admission releases it once this process ends: the stand-in store couldn't release the room"],
            said);
    }

    [Fact]
    public async Task ARunThatFailsAndWhoseRoomCannotBeReleasedFailsWithItsOwnFailure()
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(0, TimeSpan.Zero, TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock)
        {
            WhileRunning = () => throw new InvalidOperationException("the stand-in run failed"),
        };
        List<string> said = [];

        InvalidOperationException failure = await Assert.ThrowsAsync<InvalidOperationException>(
            () => Create(machine, runner, new FailingReleaseStore(machine.Reservations)).RunAsync(Request, said.Add, TestContext.Current.CancellationToken));

        Assert.Equal("the stand-in run failed", failure.Message);
        Assert.Single(said);
    }

    // A program that isn't found, or that the runner refuses before it starts any process, fails the run before it
    // reads the load or holds room, so it never waits.
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task ARunWhoseProgramIsNotFoundOrRefusedBeforeAnyProcessStartsFailsBeforeItAsksForRoom(bool found)
    {
        TestMachine machine = new();
        FixedProcessRunner runner = new(new(0, TimeSpan.Zero, TimeSpan.Zero, 0, ProcessTreeAccounting.JobObject), machine.Clock)
        {
            Unfound = found
                ? new ProgramNotRunnableException("the stand-in program is refused")
                : new ProgramNotFoundException("the stand-in program isn't found"),
        };

        _ = await Assert.ThrowsAnyAsync<EngineFailureException>(
            () => Create(machine, runner).RunAsync(Request, _ => { }, TestContext.Current.CancellationToken));

        Assert.Equal((0, 0), (machine.Load.Reads, machine.Reservations.Held.Count));
        Assert.Empty(runner.Launched);
    }

    private static AdmissionRunner Create(
        TestMachine machine, FixedProcessRunner runner, IReservationStore? reservations = null, FakeProjectReader? projects = null) =>
        new(
            machine.CreateAdmitter(),
            new OperationRunRecorder(runner, machine.Demand, machine.Clock),
            runner,
            reservations ?? machine.Reservations,
            projects ?? new FakeProjectReader("/example/unused"),
            machine.Environment);
}
