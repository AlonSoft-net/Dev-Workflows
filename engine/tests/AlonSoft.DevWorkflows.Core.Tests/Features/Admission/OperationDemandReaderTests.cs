using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Admission;

public sealed class OperationDemandReaderTests
{
    private const long Gigabyte = 1024L * 1024 * 1024;

    private static readonly OperationKey Key = new("example", "documents.check", "default");

    [Fact]
    public void AnOperationNeverMeasuredHasNoDemand()
    {
        Assert.Null(new OperationDemandReader(new InMemoryDemandStore()).Read(Key));
    }

    [Fact]
    public void TheDemandIsTheHighestOfTheLastFiveRunsForProcessorsAndForMemoryEachOnItsOwn()
    {
        InMemoryDemandStore store = new();
        // The oldest run is the highest, and falls outside the last five.
        Record(store, Key, wallSeconds: 10, processorSeconds: 80, memory: 9 * Gigabyte);
        Record(store, Key, wallSeconds: 10, processorSeconds: 20, memory: 3 * Gigabyte);
        Record(store, Key, wallSeconds: 4, processorSeconds: 12, memory: 1 * Gigabyte);
        Record(store, Key, wallSeconds: 10, processorSeconds: 10, memory: 2 * Gigabyte);
        Record(store, Key, wallSeconds: 10, processorSeconds: 5, memory: 1 * Gigabyte);
        Record(store, Key, wallSeconds: 0, processorSeconds: 0, memory: 1 * Gigabyte);
        // Another configuration's run is another operation's.
        Record(store, Key with { Configuration = "changed" }, wallSeconds: 1, processorSeconds: 16, memory: 30 * Gigabyte);

        Assert.Equal(new ResourceDemand(3, 3 * Gigabyte), new OperationDemandReader(store).Read(Key));
    }

    private static void Record(InMemoryDemandStore store, OperationKey key, int wallSeconds, int processorSeconds, long memory) =>
        store.RecordDemand(new DemandMeasurement(
            key, DateTimeOffset.UnixEpoch, TimeSpan.FromSeconds(wallSeconds), TimeSpan.FromSeconds(processorSeconds), memory, ProcessTreeAccounting.JobObject));
}
