using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>
/// Admits a run once the machine has room for its operation's measured demand, or for the room a <c>1.x</c> run asks
/// for where the operation was never measured. It decides and reserves in one write transaction of the machine store,
/// so two runs never both take the last room, and first releases every reservation whose holder isn't running. A
/// reservation made since the decision's reading of the load began counts on top of the load, since the reading can't
/// show its run.
/// </summary>
/// <remarks>
/// A run nested in an admitted run, or in a <c>1.x</c> heavy run, starts at once and reserves nothing, since the room it
/// would wait on is its ancestor's: both mark the processes they start through <see cref="NestingMark"/>. A run whose
/// demand the machine can seldom fit beside its normal load starts where a <c>1.x</c> run would once no reservation is
/// held, so a demand near or above what the machine can give never keeps it waiting. A smaller demand waits for its
/// room, even where a <c>1.x</c> run would start.
/// </remarks>
internal sealed class Admitter(
    IMachineLoadReader loadReader,
    IProcessReader processReader,
    IProcessEnvironmentReader environment,
    IReservationStore reservations,
    OperationDemandReader demandReader,
    TimeProvider timeProvider)
{
    /// <summary>The environment variable an admitted run and a <c>1.x</c> heavy run set for the processes they start.</summary>
    public const string NestingMark = "DEV_WORKFLOWS_HEAVY_RUN";

    /// <summary>The pause between the two readings of the machine's load a decision takes.</summary>
    public static readonly TimeSpan LoadReadingPause = TimeSpan.FromSeconds(1);

    /// <summary>How often a run that waits for room says again that it waits.</summary>
    public static readonly TimeSpan WaitReminder = TimeSpan.FromMinutes(5);

    /// <summary>
    /// Admits a run of the operation given, waiting while the machine is short. It says why it waits as the wait starts,
    /// again every five minutes while it lasts, and once it starts, and says once where the load can't be read.
    /// </summary>
    /// <param name="key">The operation.</param>
    /// <param name="say">Writes a line for the session waiting on the run.</param>
    /// <param name="cancellation">Ends the wait.</param>
    public async Task<AdmissionDecision> AdmitAsync(OperationKey key, Action<string> say, CancellationToken cancellation)
    {
        ArgumentNullException.ThrowIfNull(say);
        DateTimeOffset startedWaiting = timeProvider.GetUtcNow();
        DateTimeOffset? lastSaid = null;
        bool saidUnread = false;

        while (true)
        {
            AdmissionDecision decision = await TryAdmitAsync(key, cancellation).ConfigureAwait(false);
            DateTimeOffset now = timeProvider.GetUtcNow();

            if (decision.Unread is not null && !saidUnread)
            {
                say(decision.Admitted && decision.ReservationId is null
                    ? $"The machine's load and capacity can't be read, so the run starts without waiting for room: {decision.Unread}"
                    : $"The machine's load can't be read, so the run is admitted by its reservations and the machine's capacity alone: {decision.Unread}");
                saidUnread = true;
            }

            if (decision.Admitted)
            {
                if (lastSaid is not null)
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

        if (!string.IsNullOrEmpty(environment.Read(NestingMark)))
        {
            return new AdmissionDecision(true, null, null, null);
        }

        DateTimeOffset readingStarted = timeProvider.GetUtcNow();
        MachineLoadSnapshot? earlier = null;
        MachineLoadSnapshot? later = null;
        MachineCapacitySnapshot capacity;
        string? unread = null;
        try
        {
            MachineLoadSnapshot first = loadReader.Read();
            await Task.Delay(LoadReadingPause, timeProvider, cancellation).ConfigureAwait(false);
            MachineLoadSnapshot second = loadReader.Read();
            _ = MachineRoom.Between(first, second, default, default);
            (earlier, later) = (first, second);
            capacity = new MachineCapacitySnapshot(second.ProcessorCount, second.MemoryTotal);
        }
        catch (Exception exception) when (exception is InvalidOperationException or PlatformNotSupportedException)
        {
            unread = exception.Message;
            try
            {
                capacity = loadReader.ReadCapacity();
            }
            catch (InvalidOperationException capacityFailure)
            {
                return new AdmissionDecision(true, null, null, $"{unread} {capacityFailure.Message}");
            }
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

        ResourceDemand reserved = Sum(held);
        MachineRoom room = earlier is { } from && later is { } to
            ? MachineRoom.Between(from, to, reserved, Sum([.. held.Where(reservation => reservation.ReservedAt >= readingStarted)]))
            : new MachineRoom(capacity.ProcessorCount, 0, capacity.MemoryTotal, capacity.MemoryTotal, reserved, default);
        ResourceDemand demand = measured ?? room.UnmeasuredDemand;

        // A run with a demand the machine seldom fits asks, alone, for no more than a 1.x run would, so it never waits on
        // room the machine can't give.
        if (!room.Fits(demand) && !(room.SeldomFits(demand) && held.Count == 0 && room.Fits(room.UnmeasuredDemand)))
        {
            transaction.Commit();
            return new AdmissionDecision(false, null, room.Describe(demand), unread);
        }

        long reservationId = transaction.AddReservation(holder, key, demand, timeProvider.GetUtcNow());
        transaction.Commit();
        return new AdmissionDecision(true, reservationId, null, unread);
    }

    private static ResourceDemand Sum(IReadOnlyList<ReservationSnapshot> reservations) => new(
        reservations.Sum(reservation => reservation.Demand.Processors), reservations.Sum(reservation => reservation.Demand.Memory));
}

/// <summary>Whether a run was admitted, and the reservation that holds its room.</summary>
/// <param name="Admitted">Whether the run may start.</param>
/// <param name="ReservationId">The reservation that holds its room, or null where it holds none, as a nested run.</param>
/// <param name="Room">Where it wasn't admitted, the room it found and asked for.</param>
/// <param name="Unread">Where the machine's load couldn't be read, why.</param>
internal sealed record AdmissionDecision(bool Admitted, long? ReservationId, string? Room, string? Unread);
