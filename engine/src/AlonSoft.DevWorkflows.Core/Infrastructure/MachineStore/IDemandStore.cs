using AlonSoft.DevWorkflows.Core.Features.Admission;

namespace AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;

/// <summary>The operations' measured demand, in the machine store.</summary>
public interface IDemandStore
{
    /// <summary>Records a run's demand, keeping the latest runs of its operation that admission reads.</summary>
    /// <param name="measurement">The run's demand.</param>
    void RecordDemand(DemandMeasurement measurement);

    /// <summary>Reads the latest runs' demand of an operation, the latest first.</summary>
    /// <param name="key">The operation.</param>
    /// <param name="count">How many runs to read at most.</param>
    /// <returns>The runs' demand, none where the operation was never measured.</returns>
    IReadOnlyList<DemandMeasurement> ReadLatestDemand(OperationKey key, int count);
}
