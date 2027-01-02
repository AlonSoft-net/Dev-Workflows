using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>Room a run holds on the machine, until its holder's process ends.</summary>
/// <param name="Id">The reservation's ID in the machine store.</param>
/// <param name="Holder">The process that holds it.</param>
/// <param name="Key">The operation it's for.</param>
/// <param name="Demand">The room it holds.</param>
/// <param name="ReservedAt">When it was made.</param>
public sealed record ReservationSnapshot(long Id, ProcessIdentity Holder, OperationKey Key, ResourceDemand Demand, DateTimeOffset ReservedAt);
