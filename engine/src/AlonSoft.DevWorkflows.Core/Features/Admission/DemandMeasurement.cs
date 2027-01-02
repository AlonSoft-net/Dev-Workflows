using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>What one run of an operation took, for its whole process tree.</summary>
/// <param name="Key">The operation the run was of.</param>
/// <param name="StartedAt">When the run started.</param>
/// <param name="WallTime">The time from its start to its end.</param>
/// <param name="ProcessorTime">The processor time its tree took.</param>
/// <param name="PeakMemory">The most memory its tree held at once, in bytes.</param>
/// <param name="Accounting">How its tree was accounted for.</param>
public sealed record DemandMeasurement(
    OperationKey Key, DateTimeOffset StartedAt, TimeSpan WallTime, TimeSpan ProcessorTime, long PeakMemory, ProcessTreeAccounting Accounting);
