using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using Microsoft.Data.Sqlite;

namespace AlonSoft.DevWorkflows.Storage.MachineStore;

/// <summary>The operations' measured demand, in the machine store's table <c>operation_demand</c>.</summary>
internal sealed class SqliteDemandStore(MachineStoreDatabase database) : IDemandStore
{
    /// <summary>How many of an operation's latest runs the store keeps: the five admission reads its demand from.</summary>
    public const int RunsKept = 5;

    /// <inheritdoc />
    public void RecordDemand(DemandMeasurement measurement)
    {
        ArgumentNullException.ThrowIfNull(measurement);
        try
        {
            using SqliteConnection connection = database.Open();
            using SqliteTransaction transaction = connection.BeginTransaction(deferred: false);
            using SqliteCommand command = connection.CreateCommand();
            command.Transaction = transaction;
            command.CommandText = """
                INSERT INTO operation_demand (project, operation, configuration, started_at, wall_time_ticks, processor_time_ticks, peak_memory_bytes, accounting)
                VALUES ($project, $operation, $configuration, $startedAt, $wallTime, $processorTime, $peakMemory, $accounting);
                DELETE FROM operation_demand
                WHERE project = $project AND operation = $operation AND configuration = $configuration
                  AND id NOT IN (
                    SELECT id FROM operation_demand
                    WHERE project = $project AND operation = $operation AND configuration = $configuration
                    ORDER BY id DESC LIMIT $kept);
                """;
            AddKey(command, measurement.Key);
            command.Parameters.AddWithValue("$startedAt", measurement.StartedAt.UtcTicks);
            command.Parameters.AddWithValue("$wallTime", measurement.WallTime.Ticks);
            command.Parameters.AddWithValue("$processorTime", measurement.ProcessorTime.Ticks);
            command.Parameters.AddWithValue("$peakMemory", measurement.PeakMemory);
            command.Parameters.AddWithValue("$accounting", AccountingName(measurement.Accounting));
            command.Parameters.AddWithValue("$kept", RunsKept);
            command.ExecuteNonQuery();
            transaction.Commit();
        }
        catch (SqliteException exception)
        {
            throw new EngineFailureException(
                $"The machine store {database.Path} couldn't record the demand of {measurement.Key.Operation}: {exception.Message}", exception);
        }
    }

    /// <inheritdoc />
    public IReadOnlyList<DemandMeasurement> ReadLatestDemand(OperationKey key, int count)
    {
        ArgumentNullException.ThrowIfNull(key);
        try
        {
            using SqliteConnection connection = database.Open();
            using SqliteCommand command = connection.CreateCommand();
            command.CommandText = """
                SELECT started_at, wall_time_ticks, processor_time_ticks, peak_memory_bytes, accounting FROM operation_demand
                WHERE project = $project AND operation = $operation AND configuration = $configuration
                ORDER BY id DESC LIMIT $count;
                """;
            AddKey(command, key);
            command.Parameters.AddWithValue("$count", count);
            using SqliteDataReader reader = command.ExecuteReader();
            List<DemandMeasurement> runs = [];
            while (reader.Read())
            {
                runs.Add(new DemandMeasurement(
                    key,
                    new DateTimeOffset(reader.GetInt64(0), TimeSpan.Zero),
                    TimeSpan.FromTicks(reader.GetInt64(1)),
                    TimeSpan.FromTicks(reader.GetInt64(2)),
                    reader.GetInt64(3),
                    ParseAccounting(reader.GetString(4), database.Path)));
            }

            return runs;
        }
        catch (SqliteException exception)
        {
            throw new EngineFailureException(
                $"The machine store {database.Path} couldn't read the demand of {key.Operation}: {exception.Message}", exception);
        }
    }

    private static void AddKey(SqliteCommand command, OperationKey key)
    {
        command.Parameters.AddWithValue("$project", key.Project);
        command.Parameters.AddWithValue("$operation", key.Operation);
        command.Parameters.AddWithValue("$configuration", key.Configuration);
    }

    // The accounting's name in the store, kebab-case as a value from a fixed set is.
    private static string AccountingName(ProcessTreeAccounting accounting) => accounting switch
    {
        ProcessTreeAccounting.JobObject => "job-object",
        ProcessTreeAccounting.ControlGroup => "control-group",
        ProcessTreeAccounting.ChildrenUsage => "children-usage",
        _ => throw new ArgumentOutOfRangeException(nameof(accounting), accounting, "The accounting has no name in the machine store."),
    };

    private static ProcessTreeAccounting ParseAccounting(string name, string path) => name switch
    {
        "job-object" => ProcessTreeAccounting.JobObject,
        "control-group" => ProcessTreeAccounting.ControlGroup,
        "children-usage" => ProcessTreeAccounting.ChildrenUsage,
        _ => throw new EngineFailureException($"The machine store {path} holds a run accounted for as '{name}', which this engine doesn't read."),
    };
}
