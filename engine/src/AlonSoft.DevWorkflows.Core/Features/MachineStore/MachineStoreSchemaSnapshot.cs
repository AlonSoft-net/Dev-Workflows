namespace AlonSoft.DevWorkflows.Core.Features.MachineStore;

/// <summary>The schema a machine store's database is at, as its own record of it gives.</summary>
/// <param name="Version">The schema version of the last migration the database took.</param>
/// <param name="ReadableFrom">The lowest schema version an engine reads the database with.</param>
/// <param name="WrittenBy">The version of the engine that took the last migration.</param>
public sealed record MachineStoreSchemaSnapshot(int Version, int ReadableFrom, string WrittenBy);
