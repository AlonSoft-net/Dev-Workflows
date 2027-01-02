using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>A machine in memory for admission: its clock, its load, its processes, its environment and its store, each pinned by the test.</summary>
internal sealed class TestMachine
{
    public const long Gigabyte = 1024L * 1024 * 1024;

    public static readonly DateTimeOffset Start = new(2027, 1, 2, 8, 0, 0, TimeSpan.Zero);

    public static readonly ProcessIdentity Engine = new(1000, 1);

    public TestMachine(int processorCount = 8, long memoryTotal = 8 * Gigabyte)
    {
        Load = new SteadyMachineLoadReader(processorCount, memoryTotal);
    }

    public ManualTimeProvider Clock { get; } = new(Start);

    public SteadyMachineLoadReader Load { get; }

    public FakeProcessReader Processes { get; } = new(Engine);

    public InMemoryReservationStore Reservations { get; } = new();

    public InMemoryDemandStore Demand { get; } = new();

    public FakeProcessEnvironmentReader Environment { get; } = new();

    public Admitter CreateAdmitter() => new(Load, Processes, Environment, Reservations, new OperationDemandReader(Demand), Clock);

    // Records a run that kept the processors given busy, holding the memory given at its peak.
    public void Measure(OperationKey key, double processors, long memory) => Demand.RecordDemand(new DemandMeasurement(
        key, Start, TimeSpan.FromSeconds(10), TimeSpan.FromSeconds(10 * processors), memory, ProcessTreeAccounting.JobObject));

    // Holds room for a run of the process given, reserved a minute before the clock's start, so before any reading of
    // the load an admission takes, with what its run used at its holder's latest reading, where that's given.
    public ReservationSnapshot Hold(long id, ProcessIdentity holder, double processors, long memory, ResourceDemand? usage = null)
    {
        ReservationSnapshot reservation = new(
            id, holder, new OperationKey("example", "example.other", ""), new ResourceDemand(processors, memory), Start - TimeSpan.FromMinutes(1), usage);
        Reservations.Hold(reservation);
        return reservation;
    }
}
