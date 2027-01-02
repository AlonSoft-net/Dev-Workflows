namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>
/// Reads a run's process tree at each interval while it runs, and gives each reading to <see cref="Record"/>. Where a
/// reading or its record fails, the watch gives why to <see cref="Fail"/> once, and reads no more.
/// </summary>
/// <param name="Interval">The time between readings.</param>
/// <param name="Record">Takes each reading; an <see cref="InvalidOperationException"/> it throws ends the watch.</param>
/// <param name="Fail">Takes why the watch ended before the run did.</param>
public sealed record ProcessUsageWatch(TimeSpan Interval, Action<ProcessTreeUsageSnapshot> Record, Action<string> Fail);
