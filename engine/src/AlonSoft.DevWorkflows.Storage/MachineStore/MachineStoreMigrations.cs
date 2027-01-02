using AlonSoft.DevWorkflows.Core.Features.MachineStore;

namespace AlonSoft.DevWorkflows.Storage.MachineStore;

/// <summary>
/// The machine store's migrations, in order. A migration is never changed once a release carries it, and one is added on
/// <c>dev</c> alone, so two branches never give one number to different migrations. Each only adds: a table, an index or
/// a column. One that expands the schema keeps the version it's readable from, and one that contracts it waits until no
/// release pinned on the machine reads what it removes.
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

        // Each operation's latest runs and what their process trees took, by project, operation and configuration.
        new(new MachineStoreMigrationStep(2, 1), """
            CREATE TABLE operation_demand (
                id INTEGER PRIMARY KEY,
                project TEXT NOT NULL,
                operation TEXT NOT NULL,
                configuration TEXT NOT NULL,
                started_at INTEGER NOT NULL,
                wall_time_ticks INTEGER NOT NULL,
                processor_time_ticks INTEGER NOT NULL,
                peak_memory_bytes INTEGER NOT NULL,
                accounting TEXT NOT NULL);
            CREATE INDEX operation_demand_by_operation ON operation_demand (project, operation, configuration, id);
            """),

        // The room each running run holds, named by its holder's process ID and start time, with what its run's process
        // tree used at its holder's latest reading, null until the first.
        new(new MachineStoreMigrationStep(3, 1), """
            CREATE TABLE reservations (
                id INTEGER PRIMARY KEY,
                holder_process_id INTEGER NOT NULL,
                holder_start_time INTEGER NOT NULL,
                project TEXT NOT NULL,
                operation TEXT NOT NULL,
                configuration TEXT NOT NULL,
                processors REAL NOT NULL,
                memory_bytes INTEGER NOT NULL,
                reserved_at INTEGER NOT NULL,
                usage_processors REAL,
                usage_memory_bytes INTEGER);
            """),
    ];
}
