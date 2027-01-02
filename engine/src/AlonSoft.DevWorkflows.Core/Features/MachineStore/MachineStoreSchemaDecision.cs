namespace AlonSoft.DevWorkflows.Core.Features.MachineStore;

/// <summary>What an engine does with a machine store's database at the schema it found.</summary>
/// <param name="Migrations">The migrations to take, in order, each in a transaction of its own. Empty where the database is used as it is.</param>
/// <param name="Refusal">Why the engine can't use the database, naming the release that reads it, or null where it can.</param>
public sealed record MachineStoreSchemaDecision(IReadOnlyList<MachineStoreMigrationStep> Migrations, string? Refusal);
