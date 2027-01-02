using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>
/// Admits a run once the machine has room for its operation's measured demand, or for the room a <c>1.x</c> run asks
/// for where the operation was never measured. It decides and reserves in one write transaction of the machine store,
/// so two runs never both take the last room, and first releases every reservation whose holder isn't running.
/// </summary>
internal sealed class Admitter(
    IMachineLoadReader loadReader,
    IProcessReader processReader,
    IReservationStore reservations,
    OperationDemandReader demandReader,
    TimeProvider timeProvider)
{
    /// <summary>The pause between the two readings of the machine's load a decision takes.</summary>
    public static readonly TimeSpan LoadReadingPause = TimeSpan.FromSeconds(1);

    /// <summary>How often a run that waits for room says again that it waits.</summary>
    public static readonly TimeSpan WaitReminder = TimeSpan.FromMinutes(5);

    /// <summary>
    /// Admits a run of the operation given, waiting while the machine is short. It says why it waits as the wait starts,
    /// again every five minutes while it lasts, and once it starts.
    /// </summary>
    /// <param name="key">The operation.</param>
    /// <param name="say">Writes a line for the session waiting on the run.</param>
    /// <param name="cancellation">Ends the wait.</param>
    public async Task<AdmissionDecision> AdmitAsync(OperationKey key, Action<string> say, CancellationToken cancellation)
    {
        ArgumentNullException.ThrowIfNull(say);
        DateTimeOffset startedWaiting = timeProvider.GetUtcNow();
        DateTimeOffset? lastSaid = null;

        while (true)
        {
            AdmissionDecision decision = await TryAdmitAsync(key, cancellation).ConfigureAwait(false);
            DateTimeOffset now = timeProvider.GetUtcNow();

            if (decision.Admitted)
            {
                if (decision.Unread is not null)
                {
                    say($"The machine's load can't be read, so the run starts without waiting for room: {decision.Unread}");
                }
                else if (lastSaid is not null)
                {
                    say($"The machine has room after {(int)(now - startedWaiting).TotalSeconds} seconds, so the run starts.");
                }

                return decision;
            }

            if (lastSaid is null)
            {
                say($"The machine is short, so this run waits for room: {decision.Room}.");
                lastSaid = now;
            }
            else if (now - lastSaid >= WaitReminder)
            {
                say($"The run still waits for room after {(int)Math.Floor((now - startedWaiting).TotalMinutes)} minutes: {decision.Room}.");
                lastSaid = now;
            }
        }
    }

    /// <summary>Decides once whether a run of the operation given fits, and reserves its room where it does.</summary>
    /// <param name="key">The operation.</param>
    /// <param name="cancellation">Ends the load's reading.</param>
    public async Task<AdmissionDecision> TryAdmitAsync(OperationKey key, CancellationToken cancellation)
    {
        ArgumentNullException.ThrowIfNull(key);

        MachineLoadSnapshot earlier;
        MachineLoadSnapshot later;
        try
        {
            earlier = loadReader.Read();
            await Task.Delay(LoadReadingPause, timeProvider, cancellation).ConfigureAwait(false);
            later = loadReader.Read();
            _ = MachineRoom.Between(earlier, later, default);
        }
        catch (Exception exception) when (exception is InvalidOperationException or PlatformNotSupportedException)
        {
            return new AdmissionDecision(true, null, null, exception.Message);
        }

        ResourceDemand? measured = demandReader.Read(key);
        ProcessIdentity holder = processReader.ReadCurrent();

        using IReservationTransaction transaction = reservations.BeginWrite();
        List<ReservationSnapshot> held = [];
        foreach (ReservationSnapshot reservation in transaction.ReadReservations())
        {
            if (processReader.IsRunning(reservation.Holder))
            {
                held.Add(reservation);
            }
            else
            {
                transaction.RemoveReservation(reservation.Id);
            }
        }

        MachineRoom room = MachineRoom.Between(
            earlier, later, new ResourceDemand(held.Sum(reservation => reservation.Demand.Processors), held.Sum(reservation => reservation.Demand.Memory)));
        ResourceDemand demand = measured ?? room.UnmeasuredDemand;

        if (!room.Fits(demand))
        {
            transaction.Commit();
            return new AdmissionDecision(false, null, room.Describe(demand), null);
        }

        long reservationId = transaction.AddReservation(holder, key, demand, timeProvider.GetUtcNow());
        transaction.Commit();
        return new AdmissionDecision(true, reservationId, null, null);
    }
}

/// <summary>Whether a run was admitted, and the reservation that holds its room.</summary>
/// <param name="Admitted">Whether the run may start.</param>
/// <param name="ReservationId">The reservation that holds its room, or null where it holds none.</param>
/// <param name="Room">Where it wasn't admitted, the room it found and asked for.</param>
/// <param name="Unread">Where the machine's load couldn't be read, why, so the run starts without a reservation.</param>
internal sealed record AdmissionDecision(bool Admitted, long? ReservationId, string? Room, string? Unread);
