namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>The room a run asks for: processors, as processor time over wall time, and memory, in bytes.</summary>
/// <param name="Processors">The processors it keeps busy.</param>
/// <param name="Memory">The memory it holds at its peak.</param>
public readonly record struct ResourceDemand(double Processors, long Memory);
