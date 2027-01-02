using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>A demand store whose every record fails, as a store on a full disk would.</summary>
internal sealed class FailingDemandStore : IDemandStore
{
    public void RecordDemand(DemandMeasurement measurement) =>
        throw new EngineFailureException("the stand-in store couldn't record the run");

    public IReadOnlyList<DemandMeasurement> ReadLatestDemand(OperationKey key, int count) => [];
}

/// <summary>The reservations in memory, whose every release fails.</summary>
internal sealed class FailingReleaseStore(InMemoryReservationStore inner) : IReservationStore
{
    public IReservationTransaction BeginWrite() => inner.BeginWrite();

    public void Release(long reservationId) => throw new EngineFailureException("the stand-in store couldn't release the room");

    public void RecordUsage(long reservationId, ResourceDemand? usage) => inner.RecordUsage(reservationId, usage);
}

/// <summary>The reservations in memory, whose every record of a run's usage fails.</summary>
internal sealed class FailingUsageStore(InMemoryReservationStore inner) : IReservationStore
{
    public IReservationTransaction BeginWrite() => inner.BeginWrite();

    public void Release(long reservationId) => inner.Release(reservationId);

    public void RecordUsage(long reservationId, ResourceDemand? usage) =>
        throw new EngineFailureException("the stand-in store couldn't record the run's usage");
}
