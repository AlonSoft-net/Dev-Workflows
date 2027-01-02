namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>A process's run, with what its whole process tree took.</summary>
/// <param name="ExitCode">The process's exit code.</param>
/// <param name="WallTime">The time from its start to its end.</param>
/// <param name="ProcessorTime">The processor time its tree took, in user and kernel mode.</param>
/// <param name="PeakMemory">The most memory its tree held at once, in bytes, as <paramref name="Accounting"/> reads it.</param>
/// <param name="Accounting">How the tree was accounted for.</param>
public sealed record ProcessRunSnapshot(
    int ExitCode, TimeSpan WallTime, TimeSpan ProcessorTime, long PeakMemory, ProcessTreeAccounting Accounting);
