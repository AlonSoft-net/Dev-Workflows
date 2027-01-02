using AlonSoft.DevWorkflows.Core.Features.MachineStore;

namespace AlonSoft.DevWorkflows.Storage.MachineStore;

/// <summary>
/// The machine store's migrations, in order. A migration is never changed once a release carries it. One that expands
/// the schema keeps the version it's readable from, and one that contracts it waits until no release pinned on the
/// machine reads what it removes.
/// </summary>
internal static class MachineStoreMigrations
{
    /// <summary>Every migration this engine takes, the last giving the schema version it writes.</summary>
    public static IReadOnlyList<MachineStoreMigration> All { get; } =
    [
        // The store's record of its own schema, whose shape every release reads, so it never changes.
        new(new MachineStoreMigrationStep(1, 1), """
            CREATE TABLE machine_store (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                schema_version INTEGER NOT NULL,
                readable_from INTEGER NOT NULL,
                written_by TEXT NOT NULL);
            INSERT INTO machine_store (id, schema_version, readable_from, written_by) VALUES (1, 0, 1, '');
            """),
    ];
}
