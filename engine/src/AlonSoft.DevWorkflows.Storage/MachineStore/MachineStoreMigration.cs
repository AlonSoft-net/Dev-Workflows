using AlonSoft.DevWorkflows.Core.Features.MachineStore;

namespace AlonSoft.DevWorkflows.Storage.MachineStore;

/// <summary>A migration of the machine store's schema: its declaration and the SQL that takes it.</summary>
/// <param name="Step">The schema version it takes the database to, and the lowest one an engine reads it with after.</param>
/// <param name="Sql">The statements that change the schema, run in the migration's transaction.</param>
internal sealed record MachineStoreMigration(MachineStoreMigrationStep Step, string Sql);
