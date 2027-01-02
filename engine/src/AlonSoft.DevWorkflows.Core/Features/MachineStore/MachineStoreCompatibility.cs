namespace AlonSoft.DevWorkflows.Core.Features.MachineStore;

/// <summary>
/// The rules by which engines of several releases share one machine store: each release declares its migrations, the
/// schema expands before it contracts, and a release refuses a schema it can't read, naming the release that reads it.
/// </summary>
public static class MachineStoreCompatibility
{
    /// <summary>Decides what an engine does with the database it opened.</summary>
    /// <param name="path">The database's path, which a refusal names.</param>
    /// <param name="found">The schema the database is at, or null where it holds none yet.</param>
    /// <param name="migrations">The engine's migrations, whose last gives the schema version it writes.</param>
    /// <returns>The migrations to take, or why the engine refuses the database.</returns>
    public static MachineStoreSchemaDecision Decide(
        string path, MachineStoreSchemaSnapshot? found, IReadOnlyList<MachineStoreMigrationStep> migrations)
    {
        ArgumentNullException.ThrowIfNull(path);
        ArgumentNullException.ThrowIfNull(migrations);
        ThrowIfNotDeclaredInOrder(migrations);

        int engineVersion = migrations[^1].Version;

        if (found is null)
        {
            return new MachineStoreSchemaDecision(migrations, null);
        }

        if (found.ReadableFrom > engineVersion)
        {
            return new MachineStoreSchemaDecision(
                [],
                $"The machine store {path} is at schema version {found.Version}, which an engine of schema version " +
                $"{found.ReadableFrom} or later reads, and this engine's schema version is {engineVersion}. " +
                $"Dev-Workflows {found.WrittenBy} wrote it, and reads it.");
        }

        if (found.Version >= engineVersion)
        {
            return new MachineStoreSchemaDecision([], null);
        }

        return new MachineStoreSchemaDecision([.. migrations.Where(migration => migration.Version > found.Version)], null);
    }

    // A release's migrations run from schema version 1, one version at a time, and none makes the schema readable from a
    // version it hasn't reached, nor from one lower than the migration before it.
    private static void ThrowIfNotDeclaredInOrder(IReadOnlyList<MachineStoreMigrationStep> migrations)
    {
        if (migrations.Count == 0)
        {
            throw new ArgumentException("An engine declares at least one migration of the machine store.", nameof(migrations));
        }

        for (int index = 0; index < migrations.Count; index++)
        {
            MachineStoreMigrationStep migration = migrations[index];
            int readableFromBefore = index == 0 ? 1 : migrations[index - 1].ReadableFrom;

            if (migration.Version != index + 1
                || migration.ReadableFrom < readableFromBefore
                || migration.ReadableFrom > migration.Version)
            {
                throw new ArgumentException(
                    $"The machine store's migration {index + 1} is declared as version {migration.Version}, readable " +
                    $"from version {migration.ReadableFrom}, where migrations run from version 1 one at a time and " +
                    "each is readable from a version no lower than the one before it and no higher than its own.",
                    nameof(migrations));
            }
        }
    }
}
