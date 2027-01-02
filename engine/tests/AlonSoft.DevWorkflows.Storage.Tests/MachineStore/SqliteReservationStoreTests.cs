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
            for (int index = 0; index < 2; index++)
            {
                ProcessStartInfo start = new(TestProbe.Program, ["admit", DatabasePath, Key.Project, Key.Operation])
                {
                    RedirectStandardInput = true,
                    RedirectStandardOutput = true,
                };
                probes.Add(Process.Start(start)!);
            }

            foreach (Process probe in probes)
            {
                await probe.StandardInput.WriteLineAsync("go".AsMemory(), cancellation);
                await probe.StandardInput.FlushAsync(cancellation);
            }

            string?[] decisions = await Task.WhenAll(probes.Select(probe => probe.StandardOutput.ReadLineAsync(cancellation).AsTask()));
            Assert.Equal(["admitted", "refused"], decisions.Order(StringComparer.Ordinal));

            // The holder ends without releasing its room, and the next admission finds it gone.
            foreach (Process probe in probes)
            {
                probe.StandardInput.Close();
                await probe.WaitForExitAsync(cancellation);
            }

            ReservationSnapshot left;
            using (IReservationTransaction transaction = new SqliteReservationStore(database).BeginWrite())
            {
                left = Assert.Single(transaction.ReadReservations());
            }

            Assert.True(probes.Any(probe => probe.Id == left.Holder.ProcessId), $"The reservation's holder, {left.Holder}, is neither probe.");

            Process third = Process.Start(new ProcessStartInfo(TestProbe.Program, ["admit", DatabasePath, Key.Project, Key.Operation])
            {
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
            })!;
            probes.Add(third);
            await third.StandardInput.WriteLineAsync("go".AsMemory(), cancellation);
            await third.StandardInput.FlushAsync(cancellation);
            Assert.Equal("admitted", await third.StandardOutput.ReadLineAsync(cancellation));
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
}
