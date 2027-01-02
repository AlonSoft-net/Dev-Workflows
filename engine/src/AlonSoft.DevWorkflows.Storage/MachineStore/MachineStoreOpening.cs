namespace AlonSoft.DevWorkflows.Storage.MachineStore;

/// <summary>What a process found as it first opened the machine store.</summary>
/// <param name="Path">The database's path.</param>
/// <param name="MovedAside">Where the database it found was moved, or null where it was used as it was.</param>
/// <param name="Problem">Why the database was moved aside, or null where it wasn't.</param>
internal sealed record MachineStoreOpening(string Path, string? MovedAside, string? Problem);
