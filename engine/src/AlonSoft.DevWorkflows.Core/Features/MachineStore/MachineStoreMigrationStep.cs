namespace AlonSoft.DevWorkflows.Core.Features.MachineStore;

/// <summary>A migration of the machine store's schema, as a release declares it.</summary>
/// <param name="Version">The schema version the migration takes the database to.</param>
/// <param name="ReadableFrom">
/// The lowest schema version an engine reads the database with once it's taken. A migration that expands the schema
/// keeps the value before it, and one that contracts it raises it.
/// </param>
public sealed record MachineStoreMigrationStep(int Version, int ReadableFrom);
