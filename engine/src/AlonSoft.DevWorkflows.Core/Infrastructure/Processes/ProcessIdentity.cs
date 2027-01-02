namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>A process, named by its ID and its start time, so a process that takes a reused ID is another process.</summary>
/// <param name="ProcessId">The process's ID.</param>
/// <param name="StartTime">The process's start time, in the platform's own units, compared only with another's.</param>
public readonly record struct ProcessIdentity(int ProcessId, long StartTime);
