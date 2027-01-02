using System.Diagnostics;
using System.Globalization;
using Microsoft.Data.Sqlite;

/// <summary>
/// The C# store probe's transaction, statement for statement, on a file database in WAL mode: create the tables if
/// they're missing, then, under BEGIN IMMEDIATE, insert rows, read an aggregate, delete them and commit.
/// </summary>
internal static class StoreMode
{
    public static int Run(string database)
    {
        var databasePath = Path.GetFullPath(database);
        var watch = Stopwatch.StartNew();
        using var connection = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = databasePath, Pooling = false }.ToString());
        connection.Open();

        string Scalar(string sql)
        {
            using var command = connection.CreateCommand();
            command.CommandText = sql;
            return Convert.ToString(command.ExecuteScalar(), CultureInfo.InvariantCulture) ?? "";
        }

        void Execute(string sql)
        {
            using var command = connection.CreateCommand();
            command.CommandText = sql;
            command.ExecuteNonQuery();
        }

        var journalMode = Scalar("PRAGMA journal_mode=WAL;");
        Execute("PRAGMA busy_timeout=5000;");
        Execute("CREATE TABLE IF NOT EXISTS runs (id INTEGER PRIMARY KEY, name TEXT NOT NULL, started INTEGER NOT NULL);");
        Execute("CREATE TABLE IF NOT EXISTS reservations (id INTEGER PRIMARY KEY, run INTEGER NOT NULL REFERENCES runs(id), slots INTEGER NOT NULL);");

        Execute("BEGIN IMMEDIATE;");
        using (var insert = connection.CreateCommand())
        {
            insert.CommandText = "INSERT INTO runs (id, name, started) VALUES ($id, $name, $started); INSERT INTO reservations (run, slots) VALUES ($id, $slots);";
            var id = insert.Parameters.Add("$id", SqliteType.Integer);
            var name = insert.Parameters.Add("$name", SqliteType.Text);
            var started = insert.Parameters.Add("$started", SqliteType.Integer);
            var slots = insert.Parameters.Add("$slots", SqliteType.Integer);
            for (var index = 1; index <= 100; index++)
            {
                id.Value = index;
                name.Value = $"run-{index}";
                started.Value = 1_000_000 + index;
                slots.Value = index % 4 + 1;
                insert.ExecuteNonQuery();
            }
        }
        var aggregate = Scalar("SELECT COUNT(*) || ' ' || SUM(slots) FROM reservations JOIN runs ON runs.id = reservations.run;");
        Execute("DELETE FROM reservations; DELETE FROM runs;");
        Execute("COMMIT;");
        var remaining = Scalar("SELECT COUNT(*) FROM runs;");
        watch.Stop();
        Console.WriteLine($"store: journal {journalMode}, aggregate {aggregate}, remaining {remaining}");
        Console.Error.WriteLine(FormattableString.Invariant($"work {watch.Elapsed.TotalMilliseconds:F1} ms"));
        return 0;
    }
}
