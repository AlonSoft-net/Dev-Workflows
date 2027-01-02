using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Admission;

public sealed class AdmitterTests
{
    private const long Gigabyte = TestMachine.Gigabyte;

    private static readonly OperationKey Key = new("example", "example.check", "default");

    // The cases of the room a 1.x run asks for, which a run never measured asks for: its processors under
    // three-quarters busy, and a quarter of its memory available, or 4 GB where a quarter is more.
    [Theory]
    [InlineData(0.5, 0.5, 8, true)]
    [InlineData(0.74, 0.25, 8, true)]
    [InlineData(0.75, 0.5, 8, false)]
    [InlineData(0.5, 0.24, 8, false)]
    [InlineData(0.5, 0.125, 32, true)]
    [InlineData(0.5, 0.12, 32, false)]
    public async Task ARunNeverMeasuredAsksForTheRoomA1xRunAsksFor(double busy, double available, int gigabytes, bool admitted)
    {
        TestMachine machine = new(memoryTotal: gigabytes * Gigabyte);
        machine.Load.Busy = () => busy;
        machine.Load.Available = () => available;

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.Equal(admitted, decision.Admitted);
        Assert.Equal(
            admitted ? [new ResourceDemand(2, Math.Min(4 * Gigabyte, gigabytes * Gigabyte / 4))] : [],
            machine.Reservations.Held.Select(reservation => reservation.Demand));
    }

    [Fact]
    public async Task AReservationNamesItsHolderAndItsOperation()
    {
        TestMachine machine = new();

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        ReservationSnapshot reservation = Assert.Single(machine.Reservations.Held);
        Assert.Equal((decision.ReservationId, TestMachine.Engine, Key), (reservation.Id, reservation.Holder, reservation.Key));
    }

    [Fact]
    public async Task ASmallMeasuredRunStartsWhereARunNeverMeasuredWaits()
    {
        TestMachine machine = new();
        machine.Load.Busy = () => 0.8;
        machine.Measure(Key, processors: 0.5, memory: Gigabyte / 4);
        OperationKey unmeasured = Key with { Operation = "example.unmeasured" };

        AdmissionDecision small = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);
        AdmissionDecision large = await machine.CreateAdmitter().TryAdmitAsync(unmeasured, TestContext.Current.CancellationToken);

        Assert.Equal((true, false), (small.Admitted, large.Admitted));
        Assert.Equal([new ResourceDemand(0.5, Gigabyte / 4)], machine.Reservations.Held.Select(reservation => reservation.Demand));
    }

    // Another run holds a processor and 1 GB, under what the load shows, so the measured demand decides.
    [Theory]
    [InlineData(3.9, 1, true)]
    [InlineData(4, 1, false)]
    [InlineData(1, 5, false)]
    public async Task AMeasuredRunAsksForItsDemand(double processors, int gigabytes, bool admitted)
    {
        TestMachine machine = new();
        machine.Load.Busy = () => 0.5;
        machine.Load.Available = () => 0.5;
        ProcessIdentity other = new(2000, 5);
        machine.Processes.Running.Add(other);
        _ = machine.Hold(1, other, processors: 1, memory: Gigabyte, new ResourceDemand(1, Gigabyte));
        machine.Measure(Key, processors, gigabytes * Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.Equal(admitted, decision.Admitted);
    }

    // Alone on the machine, with no reservation standing, a run starts wherever a 1.x run would, whatever its demand, so
    // no demand waits longer than under 1.x: a large one, a mid-size one, one of more memory than is free, and on 4
    // processors half busy, as beside a 1.x run, one of 3.
    [Theory]
    [InlineData(8, 8, 1)]
    [InlineData(8, 5.9, 1)]
    [InlineData(8, 4, 1)]
    [InlineData(8, 1, 16)]
    [InlineData(4, 3, 1)]
    public async Task ARunAloneOnTheMachineStartsWhereA1xRunWouldWhateverItsDemand(int processorCount, double processors, int gigabytes)
    {
        TestMachine machine = new(processorCount);
        machine.Load.Busy = () => 0.5;
        machine.Load.Available = () => 0.5;
        machine.Measure(Key, processors, gigabytes * Gigabyte);

        AdmissionDecision alone = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);
        AdmissionDecision beside = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.Equal((true, false), (alone.Admitted, beside.Admitted));
        Assert.Equal([new ResourceDemand(processors, gigabytes * Gigabyte)], machine.Reservations.Held.Select(reservation => reservation.Demand));
    }

    [Fact]
    public async Task ARunAloneWhoseDemandFitsStartsAtOnce()
    {
        TestMachine machine = new();
        machine.Load.Busy = () => 0.5;
        machine.Measure(Key, processors: 3, memory: Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.True(decision.Admitted);
    }

    [Fact]
    public async Task ARunAloneOnAMachineTooBusyForA1xRunWaits()
    {
        TestMachine machine = new();
        machine.Load.Busy = () => 0.8;
        machine.Measure(Key, processors: 8, memory: Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.False(decision.Admitted);
        Assert.Empty(machine.Reservations.Held);
    }

    // The mark an admitted run, or a 1.x heavy run, sets for what it starts: its ancestor holds every processor and all
    // the memory, and the machine is busy, yet the run starts at once.
    [Fact]
    public async Task ARunNestedInAHeavyRunStartsAtOnceAndHoldsNoRoom()
    {
        TestMachine machine = new();
        machine.Load.Busy = () => 0.9;
        ProcessIdentity ancestor = new(2000, 5);
        machine.Processes.Running.Add(ancestor);
        ReservationSnapshot ancestors = machine.Hold(1, ancestor, processors: 8, memory: 8 * Gigabyte);
        machine.Measure(Key, processors: 4, memory: Gigabyte);
        machine.Environment.Variables[Admitter.NestingMark] = "1";

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.Equal((true, (long?)null), (decision.Admitted, decision.ReservationId));
        Assert.Equal([ancestors], machine.Reservations.Held);
        Assert.Equal(0, machine.Load.Reads);
    }

    [Theory]
    [InlineData(6, 1, false)]
    [InlineData(1, 6, false)]
    [InlineData(4.9, 1, true)]
    public async Task AReservationHoldsItsRoomBeforeTheLoadShowsIt(double processors, int gigabytes, bool admitted)
    {
        TestMachine machine = new();
        ProcessIdentity holder = new(2000, 5);
        machine.Processes.Running.Add(holder);
        _ = machine.Hold(1, holder, processors, gigabytes * Gigabyte);
        machine.Measure(Key, processors: 3, memory: 3 * Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.Equal(admitted, decision.Admitted);
        Assert.Equal(admitted ? 2 : 1, machine.Reservations.Held.Count);
    }

    // A run retries a reading after another run reserved, beside load no reservation covers: the reserved run shows
    // less than its demand, as one that hasn't ramped up yet, so the load shows no more than the unreserved load.
    [Theory]
    [InlineData(1.4, 9, true)]
    [InlineData(1.5, 1, false)]
    [InlineData(0.5, 10, false)]
    public async Task AReservationWhoseRunShowsLessThanItsDemandCountsInFullBesideTheLoadNoReservationCovers(
        double processors, int gigabytes, bool admitted)
    {
        // 3.5 of 8 processors and 4 GB of 16 are busy with load no reservation covers, and 3 processors and 3 GB are
        // reserved for a run that uses half a processor and 1 GB of them.
        TestMachine machine = new(memoryTotal: 16 * Gigabyte);
        machine.Load.Busy = () => 0.5;
        machine.Load.Available = () => (16 - 4 - 1) / 16.0;
        ProcessIdentity holder = new(2000, 5);
        machine.Processes.Running.Add(holder);
        _ = machine.Hold(1, holder, 3, 3 * Gigabyte, new ResourceDemand(0.5, Gigabyte));
        machine.Measure(Key, processors, memory: gigabytes * Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.Equal(admitted, decision.Admitted);
    }

    // A 1.x run keeps half the processors busy, beside an engine run just reserved at 40% whose load doesn't show yet.
    [Theory]
    [InlineData(0.9, true)]
    [InlineData(1, false)]
    public async Task AReservationWithNoUsageRecordedCountsOnTopOfTheLoad(double processors, bool admitted)
    {
        TestMachine machine = new(processorCount: 10);
        machine.Load.Busy = () => 0.5;
        ProcessIdentity holder = new(2000, 5);
        machine.Processes.Running.Add(holder);
        _ = machine.Hold(1, holder, 4, Gigabyte);
        machine.Measure(Key, processors, memory: Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.Equal(admitted, decision.Admitted);
    }

    // A reserved run uses 5 processors and 5 GB, beyond its demand of 2 and 2 GB, beside 1 processor and 1 GB no
    // reservation covers, of 8 and 16 GB.
    [Theory]
    [InlineData(1.9, 1, true)]
    [InlineData(2, 1, false)]
    [InlineData(1, 11, false)]
    public async Task AReservationWhoseRunUsesMoreThanItsDemandCountsAtItsUsage(double processors, int gigabytes, bool admitted)
    {
        TestMachine machine = new(memoryTotal: 16 * Gigabyte);
        machine.Load.Busy = () => 6 / 8.0;
        machine.Load.Available = () => 10 / 16.0;
        ProcessIdentity holder = new(2000, 5);
        machine.Processes.Running.Add(holder);
        _ = machine.Hold(1, holder, 2, 2 * Gigabyte, new ResourceDemand(5, 5 * Gigabyte));
        machine.Measure(Key, processors, memory: gigabytes * Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.Equal(admitted, decision.Admitted);
    }

    [Fact]
    public async Task AHolderThatCrashedLosesItsRoomAtTheNextAdmission()
    {
        TestMachine machine = new();
        _ = machine.Hold(1, new ProcessIdentity(2000, 5), processors: 7, memory: 7 * Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.True(decision.Admitted);
        Assert.Equal([decision.ReservationId!.Value], machine.Reservations.Held.Select(reservation => reservation.Id));
    }

    [Fact]
    public async Task AReusedProcessIdHoldsNoOtherRunsRoom()
    {
        TestMachine machine = new();
        machine.Processes.Running.Add(new ProcessIdentity(2000, 6));
        _ = machine.Hold(1, new ProcessIdentity(2000, 5), processors: 7, memory: 7 * Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.True(decision.Admitted);
        Assert.Equal([decision.ReservationId!.Value], machine.Reservations.Held.Select(reservation => reservation.Id));
    }

    [Fact]
    public async Task ARunThatDoesNotFitStillReleasesTheRoomOfHoldersThatEnded()
    {
        TestMachine machine = new();
        ProcessIdentity running = new(3000, 1);
        machine.Processes.Running.Add(running);
        _ = machine.Hold(1, new ProcessIdentity(2000, 5), processors: 1, memory: Gigabyte);
        ReservationSnapshot kept = machine.Hold(2, running, processors: 7, memory: Gigabyte);

        AdmissionDecision decision = await machine.CreateAdmitter().TryAdmitAsync(Key, TestContext.Current.CancellationToken);

        Assert.False(decision.Admitted);
        Assert.Equal([kept], machine.Reservations.Held);
    }

    [Fact]
    public async Task TwoAdmissionsRacingForTheLastRoomNeverBothTakeIt()
    {
        TestMachine machine = new();
        machine.Measure(Key, processors: 5, memory: Gigabyte);
        Admitter admitter = machine.CreateAdmitter();
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        using ManualResetEventSlim secondWaits = new();
        AsyncLocal<bool> inFirst = new();
        Task<AdmissionDecision>? second = null;
        int reads = 0;

        // As the first admission reads the reservations, the second starts and reaches the store's write lock before the
        // first goes on. Should the first write in a transaction of its own, the second decides before it. Each
        // admission is told apart by the context it runs in, which the second holds from its start: the first learns of
        // the second's task only once the second has reached the store.
        machine.Reservations.Reading = () =>
        {
            if (Interlocked.Increment(ref reads) == 1)
            {
                Task<AdmissionDecision> started;
                using (ExecutionContext.SuppressFlow())
                {
                    started = Task.Run(() => admitter.TryAdmitAsync(Key, cancellation), cancellation);
                }

                Assert.True(secondWaits.Wait(TimeSpan.FromSeconds(30), cancellation), "The second admission never reached the store.");
                Volatile.Write(ref second, started);
            }
        };
        machine.Reservations.WaitingToWrite = () =>
        {
            if (!inFirst.Value)
            {
                secondWaits.Set();
            }
            else if (Volatile.Read(ref second) is { } started)
            {
                Assert.True(started.Wait(TimeSpan.FromSeconds(30), cancellation), "The second admission never decided.");
            }
        };

        inFirst.Value = true;
        AdmissionDecision first = await admitter.TryAdmitAsync(Key, cancellation);
        AdmissionDecision other = await second!;

        Assert.Equal([true, false], new[] { first.Admitted, other.Admitted });
        _ = Assert.Single(machine.Reservations.Held);
    }

    // Four admissions read the load before any of them reserves, as runs started together do: the load has room for one,
    // and none of their readings can show the runs the others admit.
    [Fact]
    public async Task AdmissionsSharingOneReadingOfTheLoadAdmitOnlyTheRunsItHasRoomFor()
    {
        const int admissions = 4;
        TestMachine machine = new();
        machine.Load.Busy = () => 0.5;
        machine.Measure(Key, processors: 2.5, memory: Gigabyte);
        Admitter admitter = machine.CreateAdmitter();
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        using CountdownEvent allRead = new(admissions);
        machine.Reservations.WaitingToWrite = () =>
        {
            _ = allRead.Signal();
            Assert.True(allRead.Wait(TimeSpan.FromSeconds(30), cancellation), "The admissions never all read the load.");
        };

        AdmissionDecision[] decisions = await Task.WhenAll(
            Enumerable.Range(0, admissions).Select(_ => Task.Run(() => admitter.TryAdmitAsync(Key, cancellation), cancellation)));

        Assert.Equal(1, decisions.Count(decision => decision.Admitted));
        _ = Assert.Single(machine.Reservations.Held);
    }

    [Theory]
    [InlineData(false, "the stand-in reading failed")]
    [InlineData(true, "gives no load")]
    public async Task ARunWhoseLoadCannotBeReadIsAdmittedByItsReservationsAndTheCapacitySayingWhy(bool still, string why)
    {
        TestMachine machine = new();
        machine.Load.Still = still;
        machine.Load.Failure = still ? null : new EngineFailureException("the stand-in reading failed");
        ProcessIdentity other = new(2000, 5);
        machine.Processes.Running.Add(other);
        _ = machine.Hold(1, other, processors: 4, memory: 4 * Gigabyte);
        machine.Measure(Key, processors: 3, memory: 3 * Gigabyte);
        OperationKey larger = Key with { Operation = "example.larger" };
        machine.Measure(larger, processors: 5, memory: Gigabyte);
        List<string> said = [];

        AdmissionDecision decision = await machine.CreateAdmitter().AdmitAsync(Key, said.Add, TestContext.Current.CancellationToken);
        AdmissionDecision refused = await machine.CreateAdmitter().TryAdmitAsync(larger, TestContext.Current.CancellationToken);

        Assert.True(decision.Admitted);
        Assert.NotNull(decision.ReservationId);
        string line = Assert.Single(said);
        Assert.StartsWith(
            "The machine's load can't be read, so the run is admitted by its reservations and the machine's capacity alone: ",
            line,
            StringComparison.Ordinal);
        Assert.Contains(why, line, StringComparison.Ordinal);
        Assert.False(refused.Admitted);
        Assert.Contains(why, refused.Unread, StringComparison.Ordinal);
        Assert.Equal([1, decision.ReservationId.Value], machine.Reservations.Held.Select(reservation => reservation.Id));
    }

    [Fact]
    public async Task ARunWhoseLoadAndCapacityCannotBeReadStartsAtOnceSayingWhyAndHoldsNoRoom()
    {
        TestMachine machine = new();
        machine.Load.Failure = new EngineFailureException("the stand-in reading failed");
        machine.Load.CapacityFailure = new EngineFailureException("the stand-in capacity failed");
        List<string> said = [];

        AdmissionDecision decision = await machine.CreateAdmitter().AdmitAsync(Key, said.Add, TestContext.Current.CancellationToken);

        Assert.Equal((true, (long?)null), (decision.Admitted, decision.ReservationId));
        Assert.Equal(
            ["The machine's load and capacity can't be read, so the run starts without waiting for room: the stand-in reading failed the stand-in capacity failed"],
            said);
        Assert.Empty(machine.Reservations.Held);
    }

    // A defect in reading the load isn't a machine whose load can't be read, so it fails the admission.
    [Fact]
    public async Task ADefectInReadingTheLoadFailsTheAdmission()
    {
        TestMachine machine = new();
        machine.Load.Failure = new InvalidOperationException("the stand-in defect");

        InvalidOperationException failure = await Assert.ThrowsAsync<InvalidOperationException>(
            () => machine.CreateAdmitter().AdmitAsync(Key, _ => { }, TestContext.Current.CancellationToken));

        Assert.Equal("the stand-in defect", failure.Message);
        Assert.Empty(machine.Reservations.Held);
    }

    [Fact]
    public async Task ARunWithRoomSaysNothing()
    {
        TestMachine machine = new();
        List<string> said = [];

        _ = await machine.CreateAdmitter().AdmitAsync(Key, said.Add, TestContext.Current.CancellationToken);

        Assert.Empty(said);
    }

    [Fact]
    public async Task ARunThatWaitsSaysWhyOnceAgainEveryFiveMinutesAndWhenItStarts()
    {
        TestMachine machine = new();
        machine.Load.Busy = () => machine.Clock.GetUtcNow() - TestMachine.Start < TimeSpan.FromMinutes(11) ? 0.9 : 0.1;
        List<string> said = [];

        AdmissionDecision decision = await machine.CreateAdmitter().AdmitAsync(Key, said.Add, TestContext.Current.CancellationToken);

        string room = "its processors were 90% busy, reserved runs using 0 of them, and 0 of its 8 are reserved, where the run asks for 2, and 8.0 GB of its memory " +
            "is available and 0.0 GB reserved of 8.0 GB, where the run asks for 2.0 GB.";
        Assert.True(decision.Admitted);
        Assert.Equal(
            [
                $"The machine is short, so this run waits for room: {room}",
                $"The run still waits for room after 5 minutes: {room}",
                $"The run still waits for room after 10 minutes: {room}",
                "The machine has room after 660 seconds, so the run starts.",
            ],
            said);
    }
}
