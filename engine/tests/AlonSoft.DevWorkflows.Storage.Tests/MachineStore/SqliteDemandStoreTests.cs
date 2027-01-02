using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Storage.MachineStore;
using AlonSoft.DevWorkflows.Storage.Tests.Support;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Storage.Tests.MachineStore;

public sealed class SqliteDemandStoreTests : IDisposable
{
    private static readonly OperationKey Key = new("example", "documents.check", "default");

    private readonly TestFolder folder = new();

    public void Dispose() => folder.Dispose();

    [Fact]
    public void AnOperationsLatestRunsAreReadLatestFirstAndOnlyTheLastFiveAreKept()
    {
        SqliteDemandStore store = new(TestMachineStore.Create(folder.Combine("machine.db")));
        DemandMeasurement[] runs = [.. Enumerable.Range(1, 7).Select(Run)];
        DemandMeasurement other = Run(8) with { Key = Key with { Configuration = "changed" } };

        foreach (DemandMeasurement run in runs.Append(other))
        {
            store.RecordDemand(run);
        }

        Assert.Equal(runs.Reverse().Take(5), store.ReadLatestDemand(Key, 10));
        Assert.Equal([runs[6], runs[5]], store.ReadLatestDemand(Key, 2));
        Assert.Equal([other], store.ReadLatestDemand(other.Key, 10));
        Assert.Equal(6L, TestMachineStore.ReadScalar(folder.Combine("machine.db"), "SELECT count(*) FROM operation_demand;"));
    }

    [Fact]
    public void AnOperationNeverMeasuredHasNoRuns()
    {
        Assert.Empty(new SqliteDemandStore(TestMachineStore.Create(folder.Combine("machine.db"))).ReadLatestDemand(Key, 5));
    }

    private static DemandMeasurement Run(int index) => new(
        Key,
        new DateTimeOffset(2027, 1, 2, 8, index, 0, TimeSpan.Zero),
        TimeSpan.FromMilliseconds(1000 + index),
        TimeSpan.FromMilliseconds(500 * index),
        index * 1024L * 1024,
        index % 2 == 0 ? ProcessTreeAccounting.JobObject : ProcessTreeAccounting.ChildrenUsage);
}
