using AlonSoft.DevWorkflows.Contracts.Versions;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Features.Versions;
using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Processes;
using AlonSoft.DevWorkflows.Storage.MachineStore;

namespace AlonSoft.DevWorkflows.Tests.Probe;

/// <summary>
/// An engine's admission against the machine store given, with its real processes and an idle machine of 8 processors
/// and 64 GB pinned as its load, outside any heavy run: it decides once on the word "go" from its input, writes whether
/// it was admitted, and holds what it reserved until its input ends, releasing nothing, as a run that crashed.
/// </summary>
internal static class Admission
{
    /// <summary>Admits a run of the operation given.</summary>
    /// <param name="database">The machine store.</param>
    /// <param name="key">The operation.</param>
    /// <param name="stepped">
    /// Whether the probe writes <c>begin</c> before each write transaction it begins and <c>read</c> and the count
    /// after each read of the reservations, and waits for a line from its input after each, so its caller orders the
    /// steps of two admissions.
    /// </param>
    public static async Task<int> RunAsync(string database, OperationKey key, bool stepped)
    {
        MachineStoreDatabase store = new(database, MachineStoreMigrations.All, new ProbeVersionReader(), TimeProvider.System);
        IReservationStore reservations = new SqliteReservationStore(store);
        Admitter admitter = new(
            new IdleMachineLoadReader(), new ProcessReader(), new OutsideHeavyRun(),
            stepped ? new SteppedReservationStore(reservations) : reservations,
            new OperationDemandReader(new SqliteDemandStore(store)), TimeProvider.System);

        if (await Console.In.ReadLineAsync() != "go")
        {
            return 2;
        }

        AdmissionDecision decision = await admitter.TryAdmitAsync(key, CancellationToken.None);
        Say(decision.Admitted ? "admitted" : "refused");
        _ = await Console.In.ReadToEndAsync();
        return 0;
    }

    /// <summary>
    /// Records a run of the operation given that took the processors given, admits it, and writes <c>held</c> once it
    /// holds that room, until its input ends.
    /// </summary>
    public static async Task<int> HoldAsync(string database, OperationKey key, double processors)
    {
        MachineStoreDatabase store = new(database, MachineStoreMigrations.All, new ProbeVersionReader(), TimeProvider.System);
        SqliteDemandStore demand = new(store);
        demand.RecordDemand(new DemandMeasurement(
            key, TimeProvider.System.GetUtcNow(), TimeSpan.FromSeconds(1), TimeSpan.FromSeconds(processors), 1L << 30, ProcessTreeAccounting.JobObject));
        Admitter admitter = new(
            new IdleMachineLoadReader(), new ProcessReader(), new OutsideHeavyRun(), new SqliteReservationStore(store),
            new OperationDemandReader(demand), TimeProvider.System);

        AdmissionDecision decision = await admitter.TryAdmitAsync(key, CancellationToken.None);
        Say(decision.ReservationId is null ? "refused" : "held");
        _ = await Console.In.ReadToEndAsync();
        return 0;
    }

    private static void Say(string line)
    {
        Console.Out.WriteLine(line);
        Console.Out.Flush();
    }

    private static void WaitForCaller()
    {
        if (Console.In.ReadLine() is null)
        {
            throw new InvalidOperationException("The probe's caller ended its input before the admission's next step.");
        }
    }

    private sealed class ProbeVersionReader : IEngineVersionReader
    {
        public EngineVersionResult Read() => new("0.0.0-probe");
    }

    private sealed class IdleMachineLoadReader : IMachineLoadReader
    {
        private long total;

        public MachineLoadSnapshot Read()
        {
            total += 100;
            return new MachineLoadSnapshot(total, total, 64L << 30, 64L << 30, 8);
        }

        public MachineCapacitySnapshot ReadCapacity() => new(8, 64L << 30);
    }

    // The probe's admissions are never nested, whatever heavy run started the tests.
    private sealed class OutsideHeavyRun : IProcessEnvironmentReader
    {
        public string? Read(string name) => null;

        public string ReadCurrentFolder() => Environment.CurrentDirectory;
    }

    private sealed class SteppedReservationStore(IReservationStore inner) : IReservationStore
    {
        public IReservationTransaction BeginWrite()
        {
            Say("begin");
            WaitForCaller();
            return new SteppedTransaction(inner.BeginWrite());
        }

        public void Release(long reservationId) => inner.Release(reservationId);

        public void RecordUsage(long reservationId, ResourceDemand? usage) => inner.RecordUsage(reservationId, usage);
    }

    private sealed class SteppedTransaction(IReservationTransaction inner) : IReservationTransaction
    {
        public IReadOnlyList<ReservationSnapshot> ReadReservations()
        {
            IReadOnlyList<ReservationSnapshot> read = inner.ReadReservations();
            Say($"read {read.Count}");
            WaitForCaller();
            return read;
        }

        public void RemoveReservation(long reservationId) => inner.RemoveReservation(reservationId);

        public long AddReservation(ProcessIdentity holder, OperationKey key, ResourceDemand demand, DateTimeOffset reservedAt) =>
            inner.AddReservation(holder, key, demand, reservedAt);

        public void Commit() => inner.Commit();

        public void Dispose() => inner.Dispose();
    }
}
