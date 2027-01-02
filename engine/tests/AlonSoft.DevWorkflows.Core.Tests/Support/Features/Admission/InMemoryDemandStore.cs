using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>The operations' demand in memory, every run kept in the order it was recorded.</summary>
internal sealed class InMemoryDemandStore : IDemandStore
{
    private readonly Lock recording = new();

    public List<DemandMeasurement> Recorded { get; } = [];

    public void RecordDemand(DemandMeasurement measurement)
    {
        lock (recording)
        {
            Recorded.Add(measurement);
        }
    }

    public IReadOnlyList<DemandMeasurement> ReadLatestDemand(OperationKey key, int count)
    {
        lock (recording)
        {
            return [.. Recorded.Where(run => run.Key == key).Reverse().Take(count)];
        }
    }
}
