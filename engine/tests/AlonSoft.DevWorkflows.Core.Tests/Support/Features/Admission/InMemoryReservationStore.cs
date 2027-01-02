using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>
/// The reservations in memory, behind one write lock as SQLite's: a transaction holds it from its start to its end,
/// and sees what it changed, which the store takes only once it commits.
/// </summary>
internal sealed class InMemoryReservationStore : IReservationStore
{
    private readonly SemaphoreSlim writeLock = new(1, 1);
    private readonly Lock changing = new();
    private readonly List<ReservationSnapshot> held = [];
    private long lastId;

    /// <summary>Runs as a transaction waits for the write lock, before it takes it.</summary>
    public Action? WaitingToWrite { get; set; }

    /// <summary>Runs as a reservation's usage is recorded, before it's recorded.</summary>
    public Action<long, ResourceDemand?>? RecordingUsage { get; set; }

    /// <summary>Runs as a transaction reads the reservations.</summary>
    public Action? Reading { get; set; }

    public IReadOnlyList<ReservationSnapshot> Held
    {
        get
        {
            lock (changing)
            {
                return [.. held];
            }
        }
    }

    public void Hold(ReservationSnapshot reservation)
    {
        lock (changing)
        {
            held.Add(reservation);
            lastId = Math.Max(lastId, reservation.Id);
        }
    }

    public IReservationTransaction BeginWrite()
    {
        WaitingToWrite?.Invoke();
        writeLock.Wait();
        return new Transaction(this);
    }

    public void Release(long reservationId)
    {
        lock (changing)
        {
            _ = held.RemoveAll(reservation => reservation.Id == reservationId);
        }
    }

    public void RecordUsage(long reservationId, ResourceDemand? usage)
    {
        RecordingUsage?.Invoke(reservationId, usage);
        lock (changing)
        {
            int index = held.FindIndex(reservation => reservation.Id == reservationId);
            if (index >= 0)
            {
                held[index] = held[index] with { Usage = usage };
            }
        }
    }

    private sealed class Transaction : IReservationTransaction
    {
        private readonly InMemoryReservationStore store;
        private readonly List<ReservationSnapshot> staged;
        private bool ended;

        public Transaction(InMemoryReservationStore store)
        {
            this.store = store;
            staged = [.. store.Held];
        }

        public IReadOnlyList<ReservationSnapshot> ReadReservations()
        {
            store.Reading?.Invoke();
            return [.. staged];
        }

        public void RemoveReservation(long reservationId) => staged.RemoveAll(reservation => reservation.Id == reservationId);

        public long AddReservation(ProcessIdentity holder, OperationKey key, ResourceDemand demand, DateTimeOffset reservedAt)
        {
            long id = Interlocked.Increment(ref store.lastId);
            staged.Add(new ReservationSnapshot(id, holder, key, demand, reservedAt));
            return id;
        }

        public void Commit()
        {
            lock (store.changing)
            {
                store.held.Clear();
                store.held.AddRange(staged);
            }

            End();
        }

        public void Dispose() => End();

        private void End()
        {
            if (!ended)
            {
                ended = true;
                _ = store.writeLock.Release();
            }
        }
    }
}
