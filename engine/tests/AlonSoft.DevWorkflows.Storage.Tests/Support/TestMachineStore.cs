using AlonSoft.DevWorkflows.Storage.MachineStore;
using Microsoft.Data.Sqlite;

namespace AlonSoft.DevWorkflows.Storage.Tests.Support;

/// <summary>A machine store's database in a test's own folder, and what the tests read of it.</summary>
internal static class TestMachineStore
{
    public const string EngineVersion = "2.0.0-alpha.1";

    public static MachineStoreDatabase Create(
        string path, IReadOnlyList<MachineStoreMigration>? migrations = null, TimeSpan? lockTimeout = null) =>
        new(path, migrations ?? MachineStoreMigrations.All, new FixedEngineVersionReader(EngineVersion), TimeProvider.System, lockTimeout);

    // The database's first value of the query given, through a connection of its own.
    public static object? ReadScalar(string path, string sql)
    {
        using SqliteConnection connection = new(new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString());
        connection.Open();
        using SqliteCommand command = connection.CreateCommand();
        command.CommandText = sql;
        return command.ExecuteScalar();
    }

    public static void Execute(string path, string sql) => _ = ReadScalar(path, sql);
}
