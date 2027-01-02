using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>
/// Reads an operation's measured demand: the highest of its last five runs, its processors as processor time over wall
/// time and its peak memory, each on its own.
/// </summary>
internal sealed class OperationDemandReader(IDemandStore store)
{
    /// <summary>How many of an operation's latest runs its demand is read from.</summary>
    public const int RunsRead = 5;

    /// <summary>Reads the operation's demand, or null where it was never measured.</summary>
    /// <param name="key">The operation.</param>
    public ResourceDemand? Read(OperationKey key)
    {
        IReadOnlyList<DemandMeasurement> runs = store.ReadLatestDemand(key, RunsRead);
        if (runs.Count == 0)
        {
            return null;
        }

        return new ResourceDemand(
            runs.Max(run => run.WallTime > TimeSpan.Zero ? run.ProcessorTime / run.WallTime : 0),
            runs.Max(run => run.PeakMemory));
    }
}
