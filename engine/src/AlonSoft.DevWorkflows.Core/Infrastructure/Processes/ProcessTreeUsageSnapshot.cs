namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>What a run's process tree uses at a moment of its run.</summary>
/// <param name="Processors">The processors its tree kept busy since the reading before, as processor time over the time between.</param>
/// <param name="Memory">The memory its tree's processes hold of their own now, in bytes.</param>
public readonly record struct ProcessTreeUsageSnapshot(double Processors, long Memory);
