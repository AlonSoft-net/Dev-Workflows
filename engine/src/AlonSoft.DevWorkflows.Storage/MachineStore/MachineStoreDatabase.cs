using System.Globalization;
using AlonSoft.DevWorkflows.Core.Features.MachineStore;
using AlonSoft.DevWorkflows.Core.Features.Versions;
using Microsoft.Data.Sqlite;

namespace AlonSoft.DevWorkflows.Storage.MachineStore;

/// <summary>
/// The machine store's SQLite database, in WAL mode, which every process that needs it opens for itself. The first
/// connection a process opens recovers a database that can't be opened or fails its integrity check, by moving it aside
/// and starting afresh, and takes the migrations the database lacks, each in one transaction with its schema version.
/// </summary>
internal sealed class MachineStoreDatabase
{
    // SQLite's result codes for a file that isn't a database, and for one whose content is damaged.
    private const int NotADatabase = 26;
    private const int Corrupt = 11;

    // How long a write waits for another process's write lock, and for another process's recovery of the database.
    private static readonly TimeSpan LockTimeout = TimeSpan.FromSeconds(30);

    private readonly string path;
    private readonly IReadOnlyList<MachineStoreMigration> migrations;
    private readonly IEngineVersionReader versionReader;
    private readonly TimeProvider timeProvider;
    private readonly string connectionString;
    private readonly Lock preparing = new();
    private MachineStoreOpening? opening;

    public MachineStoreDatabase(
        string path, IReadOnlyList<MachineStoreMigration> migrations, IEngineVersionReader versionReader, TimeProvider timeProvider)
    {
        this.path = path;
        this.migrations = migrations;
        this.versionReader = versionReader;
        this.timeProvider = timeProvider;

        // No pooling, so a process holds the file open only while it uses it, and another can move it aside.
        connectionString = new SqliteConnectionStringBuilder
        {
            DataSource = path,
            Mode = SqliteOpenMode.ReadWriteCreate,
            Pooling = false,
            DefaultTimeout = (int)LockTimeout.TotalSeconds,
        }.ToString();
    }

    /// <summary>The database's path.</summary>
    public string Path => path;

    /// <summary>
    /// Recovers and migrates the database, once in the process, and says what it found: whether it moved a database
    /// aside, and why.
    /// </summary>
    /// <exception cref="InvalidOperationException">The engine can't use the database, as the exception names.</exception>
    public MachineStoreOpening Prepare()
    {
        lock (preparing)
        {
            return opening ??= PrepareOnce();
        }
    }

    /// <summary>Opens a connection to the prepared database, which the caller disposes.</summary>
    public SqliteConnection Open()
    {
        _ = Prepare();
        return Connect();
    }

    private MachineStoreOpening PrepareOnce()
    {
        string? folder = System.IO.Path.GetDirectoryName(path);
        if (!string.IsNullOrEmpty(folder))
        {
            Directory.CreateDirectory(folder);
        }

        string? movedAside = null;
        string? problem = ReadProblem();

        if (problem is not null)
        {
            (movedAside, problem) = Recover();
        }

        using (SqliteConnection connection = Connect())
        {
            Execute(connection, "PRAGMA journal_mode = WAL;");
            Migrate(connection);
        }

        return new MachineStoreOpening(path, movedAside, movedAside is null ? null : problem);
    }

    private SqliteConnection Connect()
    {
        SqliteConnection connection = new(connectionString);
        try
        {
            connection.Open();
            Execute(connection, $"PRAGMA busy_timeout = {(int)LockTimeout.TotalMilliseconds};");
            return connection;
        }
        catch
        {
            connection.Dispose();
            throw;
        }
    }

    // Why the database can't be used as it is, or null where it opens and passes its integrity check.
    private string? ReadProblem()
    {
        try
        {
            using SqliteConnection connection = Connect();
            using SqliteCommand command = connection.CreateCommand();
            command.CommandText = "PRAGMA integrity_check;";
            List<string> found = [];
            using (SqliteDataReader reader = command.ExecuteReader())
            {
                while (reader.Read())
                {
                    found.Add(reader.GetString(0));
                }
            }

            return found is ["ok"] ? null : $"it failed its integrity check: {string.Join("; ", found.Take(3))}";
        }
        catch (SqliteException exception) when (exception.SqliteErrorCode is NotADatabase or Corrupt)
        {
            return $"it can't be opened: {exception.Message}";
        }
    }

    // Moves the database aside and starts afresh, unless another process recovered it first, under a lock file only
    // one process holds at a time. Gives the path it was moved to, and why, or nulls where another process recovered it.
    private (string? MovedAside, string? Problem) Recover()
    {
        using FileStream recoveryLock = AcquireRecoveryLock();

        string? problem = ReadProblem();
        if (problem is null)
        {
            return (null, null);
        }

        string stamp = timeProvider.GetUtcNow().ToString("yyyyMMdd'T'HHmmssfff'Z'", CultureInfo.InvariantCulture);
        string movedAside = $"{path}.{stamp}.broken";

        try
        {
            File.Move(path, movedAside);
            foreach (string suffix in (string[])["-wal", "-shm"])
            {
                if (File.Exists(path + suffix))
                {
                    File.Move(path + suffix, movedAside + suffix);
                }
            }
        }
        catch (IOException exception)
        {
            throw new InvalidOperationException(
                $"The machine store {path} can't be used, since {problem}, and it couldn't be moved aside to {movedAside}: {exception.Message}",
                exception);
        }

        return (movedAside, problem);
    }

    private FileStream AcquireRecoveryLock()
    {
        string lockPath = path + ".recovery";
        long deadline = timeProvider.GetTimestamp() + (long)(LockTimeout.TotalSeconds * timeProvider.TimestampFrequency);

        while (true)
        {
            try
            {
                return new FileStream(lockPath, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
            }
            catch (IOException) when (timeProvider.GetTimestamp() < deadline)
            {
                // Another process holds the lock while it recovers the database, which takes a moment.
                Thread.Sleep(TimeSpan.FromMilliseconds(50));
            }
        }
    }

    // Takes each migration the database lacks, in a transaction of its own that reads the schema again, since another
    // process may have taken it meanwhile.
    private void Migrate(SqliteConnection connection)
    {
        MachineStoreMigrationStep[] steps = [.. migrations.Select(migration => migration.Step)];
        MachineStoreSchemaDecision decision = MachineStoreCompatibility.Decide(path, ReadSchema(connection, null), steps);

        if (decision.Refusal is not null)
        {
            throw new InvalidOperationException(decision.Refusal);
        }

        string engineVersion = versionReader.Read().Version;

        foreach (MachineStoreMigrationStep step in decision.Migrations)
        {
            using SqliteTransaction transaction = connection.BeginTransaction(deferred: false);
            MachineStoreSchemaSnapshot? found = ReadSchema(connection, transaction);

            if (found is not null && found.Version >= step.Version)
            {
                continue;
            }

            MachineStoreMigration migration = migrations[step.Version - 1];
            try
            {
                Execute(connection, migration.Sql, transaction);
                using SqliteCommand record = connection.CreateCommand();
                record.Transaction = transaction;
                record.CommandText = "UPDATE machine_store SET schema_version = $version, readable_from = $readableFrom, written_by = $writtenBy WHERE id = 1;";
                record.Parameters.AddWithValue("$version", step.Version);
                record.Parameters.AddWithValue("$readableFrom", step.ReadableFrom);
                record.Parameters.AddWithValue("$writtenBy", engineVersion);
                if (record.ExecuteNonQuery() != 1)
                {
                    throw new InvalidOperationException($"The machine store {path} holds no record of its schema.");
                }

                transaction.Commit();
            }
            catch (SqliteException exception)
            {
                throw new InvalidOperationException(
                    $"The machine store {path} couldn't take its migration to schema version {step.Version}, so it stays as it was: {exception.Message}",
                    exception);
            }
        }
    }

    // The schema the database records, or null where it holds no record of one.
    private MachineStoreSchemaSnapshot? ReadSchema(SqliteConnection connection, SqliteTransaction? transaction)
    {
        using SqliteCommand exists = connection.CreateCommand();
        exists.Transaction = transaction;
        exists.CommandText = "SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name = 'machine_store';";
        if ((long)exists.ExecuteScalar()! == 0)
        {
            return null;
        }

        using SqliteCommand command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = "SELECT schema_version, readable_from, written_by FROM machine_store WHERE id = 1;";
        using SqliteDataReader reader = command.ExecuteReader();

        return reader.Read()
            ? new MachineStoreSchemaSnapshot(reader.GetInt32(0), reader.GetInt32(1), reader.GetString(2))
            : throw new InvalidOperationException($"The machine store {path} has its schema's table, machine_store, with no row in it.");
    }

    private static void Execute(SqliteConnection connection, string sql, SqliteTransaction? transaction = null)
    {
        using SqliteCommand command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = sql;
        command.ExecuteNonQuery();
    }
}
