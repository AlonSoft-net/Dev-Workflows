using System.Diagnostics;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Storage.MachineStore;
using AlonSoft.DevWorkflows.Storage.Tests.Support;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Storage.Tests.MachineStore;

public sealed class SqliteReservationStoreTests : IDisposable
{
    private static readonly OperationKey Key = new("example", "example.check", "");

    private readonly TestFolder folder = new();

    private string DatabasePath => folder.Combine("machine.db");

    public void Dispose() => folder.Dispose();

    private static ResourceDemand? ReadUsage(SqliteReservationStore store)
    {
        using IReservationTransaction transaction = store.BeginWrite();
        return Assert.Single(transaction.ReadReservations()).Usage;
    }

    [Fact]
    public void AReservationIsHeldOnceItsTransactionCommitsAndUntilItsReleased()
    {
        SqliteReservationStore store = new(TestMachineStore.Create(DatabasePath));
        ReservationSnapshot expected = new(0, new ProcessIdentity(1234, 638_000_000_000_000_000), Key, new ResourceDemand(2.5, 3L << 30), new DateTimeOffset(2027, 1, 2, 8, 0, 0, TimeSpan.Zero));

        using (IReservationTransaction abandoned = store.BeginWrite())
        {
            _ = abandoned.AddReservation(expected.Holder, expected.Key, expected.Demand, expected.ReservedAt);
        }

        long id;
        using (IReservationTransaction transaction = store.BeginWrite())
        {
            Assert.Empty(transaction.ReadReservations());
            id = transaction.AddReservation(expected.Holder, expected.Key, expected.Demand, expected.ReservedAt);
            Assert.Equal([expected with { Id = id }], transaction.ReadReservations());
            transaction.Commit();
        }

        using (IReservationTransaction transaction = store.BeginWrite())
        {
            Assert.Equal([expected with { Id = id }], transaction.ReadReservations());
        }

        store.Release(id);
        using IReservationTransaction released = store.BeginWrite();
        Assert.Empty(released.ReadReservations());
    }

    [Fact]
    public void AReservationsUsageIsRecordedUntilItsCleared()
    {
        SqliteReservationStore store = new(TestMachineStore.Create(DatabasePath));
        long id;
        using (IReservationTransaction transaction = store.BeginWrite())
        {
            id = transaction.AddReservation(new ProcessIdentity(1234, 5), Key, new ResourceDemand(2.5, 3L << 30), DateTimeOffset.UnixEpoch);
            transaction.Commit();
        }

        Assert.Null(ReadUsage(store));
        store.RecordUsage(id, new ResourceDemand(0.25, 1L << 20));
        Assert.Equal(new ResourceDemand(0.25, 1L << 20), ReadUsage(store));
        store.RecordUsage(id, null);
        Assert.Null(ReadUsage(store));
        store.Release(id);
        store.RecordUsage(id, new ResourceDemand(1, 1));

        using IReservationTransaction released = store.BeginWrite();
        Assert.Empty(released.ReadReservations());
    }

    [Fact]
    public async Task TwoProcessesAdmittingAtOnceNeverBothTakeTheLastRoomAndACrashedHoldersRoomComesBack()
    {
        // Each run asks for 5 of the machine's 8 processors, so one fits.
        MachineStoreDatabase database = TestMachineStore.Create(DatabasePath);
        new SqliteDemandStore(database).RecordDemand(new DemandMeasurement(
            Key, DateTimeOffset.UnixEpoch, TimeSpan.FromSeconds(10), TimeSpan.FromSeconds(50), 1L << 30, ProcessTreeAccounting.JobObject));
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        List<Process> probes = [];

        try
        {
            Process first = StartAdmission(probes, "stepped");
            Process second = StartAdmission(probes, "stepped");
            await SendAsync(first, "go");
            await SendAsync(second, "go");

            // The first holds the write lock, having read no reservation, when the second begins its transaction.
            Assert.Equal("begin", await ReadAsync(first));
            await SendAsync(first, "continue");
            Assert.Equal("read 0", await ReadAsync(first));
            Assert.Equal("begin", await ReadAsync(second));
            await SendAsync(second, "continue");
            await SendAsync(first, "continue");

            // The first decides. Wherever it begins another transaction, as a decision split from its reservation would,
            // the second reads the reservations between the two.
            string? firstDecision = await ReadAsync(first);
            while (firstDecision is not ("admitted" or "refused"))
            {
                Assert.NotNull(firstDecision);
                if (firstDecision == "begin")
                {
                    Assert.StartsWith("read ", await ReadAsync(second), StringComparison.Ordinal);
                    await SendAsync(second, "continue");
                }

                await SendAsync(first, "continue");
                firstDecision = await ReadAsync(first);
            }

            string? secondDecision = await ReadAsync(second);
            while (secondDecision is not ("admitted" or "refused"))
            {
                Assert.NotNull(secondDecision);
                await SendAsync(second, "continue");
                secondDecision = await ReadAsync(second);
            }

            Assert.Equal(("admitted", "refused"), (firstDecision, secondDecision));

            // The holder ends without releasing its room, and the next admission finds it gone.
            foreach (Process probe in probes)
            {
                probe.StandardInput.Close();
                await probe.WaitForExitAsync(cancellation);
            }

            using (IReservationTransaction transaction = new SqliteReservationStore(database).BeginWrite())
            {
                Assert.Equal([first.Id], transaction.ReadReservations().Select(reservation => reservation.Holder.ProcessId));
            }

            Process third = StartAdmission(probes);
            await SendAsync(third, "go");
            Assert.Equal("admitted", await ReadAsync(third));
            using (IReservationTransaction transaction = new SqliteReservationStore(database).BeginWrite())
            {
                Assert.Equal([third.Id], transaction.ReadReservations().Select(reservation => reservation.Holder.ProcessId));
            }

            third.StandardInput.Close();
            await third.WaitForExitAsync(cancellation);
        }
        finally
        {
            foreach (Process probe in probes)
            {
                if (!probe.HasExited)
                {
                    probe.Kill();
                }

                probe.Dispose();
            }
        }
    }

    private Process StartAdmission(List<Process> probes, params string[] mode)
    {
        Process probe = Process.Start(new ProcessStartInfo(TestProbe.Program, ["admit", DatabasePath, Key.Project, Key.Operation, .. mode])
        {
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
        })!;
        probes.Add(probe);
        return probe;
    }

    private static async Task SendAsync(Process probe, string line)
    {
        await probe.StandardInput.WriteLineAsync(line.AsMemory(), TestContext.Current.CancellationToken);
        await probe.StandardInput.FlushAsync(TestContext.Current.CancellationToken);
    }

    private static async Task<string?> ReadAsync(Process probe) =>
        await probe.StandardOutput.ReadLineAsync(TestContext.Current.CancellationToken);
}
