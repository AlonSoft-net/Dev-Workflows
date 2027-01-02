using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;

/// <summary>The reservations of the machine's room, in the machine store, which every engine on the machine shares.</summary>
public interface IReservationStore
{
    /// <summary>
    /// Begins a write transaction, waiting while another process holds the store's write lock, so what the transaction
    /// reads stays as it read it until it commits.
    /// </summary>
    IReservationTransaction BeginWrite();

    /// <summary>Releases a reservation, where it's still held.</summary>
    /// <param name="reservationId">The reservation's ID.</param>
    void Release(long reservationId);

    /// <summary>Records what a reservation's run uses now, or clears it where null, where the reservation's still held.</summary>
    /// <param name="reservationId">The reservation's ID.</param>
    /// <param name="usage">What its run's process tree uses.</param>
    void RecordUsage(long reservationId, ResourceDemand? usage);
}

/// <summary>A write transaction over the reservations, rolled back where it's disposed before it commits.</summary>
public interface IReservationTransaction : IDisposable
{
    /// <summary>Reads every reservation held.</summary>
    IReadOnlyList<ReservationSnapshot> ReadReservations();

    /// <summary>Removes a reservation.</summary>
    /// <param name="reservationId">The reservation's ID.</param>
    void RemoveReservation(long reservationId);

    /// <summary>Adds a reservation, and gives its ID.</summary>
    long AddReservation(ProcessIdentity holder, OperationKey key, ResourceDemand demand, DateTimeOffset reservedAt);

    /// <summary>Commits what the transaction changed.</summary>
    void Commit();
}
