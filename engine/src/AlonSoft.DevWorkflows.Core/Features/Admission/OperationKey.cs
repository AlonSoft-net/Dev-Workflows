namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>What an operation's demand is measured by: its project, the operation and its configuration.</summary>
/// <param name="Project">The project the operation runs in.</param>
/// <param name="Operation">The operation's identifier.</param>
/// <param name="Configuration">The operation's configuration, so a change to it starts its measurements afresh.</param>
public sealed record OperationKey(string Project, string Operation, string Configuration);
