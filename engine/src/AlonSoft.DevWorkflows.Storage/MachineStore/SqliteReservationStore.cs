using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using Microsoft.Data.Sqlite;

namespace AlonSoft.DevWorkflows.Storage.MachineStore;

/// <summary>
/// The reservations of the machine's room, in the machine store's table <c>reservations</c>. A write transaction takes
/// SQLite's write lock as it begins, so the engines on the machine decide one at a time.
/// </summary>
internal sealed class SqliteReservationStore(MachineStoreDatabase database) : IReservationStore
{
    /// <inheritdoc />
    public IReservationTransaction BeginWrite()
    {
        SqliteConnection connection = database.Open();
        try
        {
            return new Transaction(connection, connection.BeginTransaction(deferred: false), database.Path);
        }
        catch (SqliteException exception)
        {
            connection.Dispose();
            throw new InvalidOperationException($"The machine store {database.Path} couldn't begin a write to its reservations: {exception.Message}", exception);
        }
        catch
        {
            connection.Dispose();
            throw;
        }
    }

    /// <inheritdoc />
    public void Release(long reservationId)
    {
        try
        {
            using SqliteConnection connection = database.Open();
            using SqliteCommand command = connection.CreateCommand();
            command.CommandText = "DELETE FROM reservations WHERE id = $id;";
            command.Parameters.AddWithValue("$id", reservationId);
            command.ExecuteNonQuery();
        }
        catch (SqliteException exception)
        {
            throw new InvalidOperationException($"The machine store {database.Path} couldn't release reservation {reservationId}: {exception.Message}", exception);
        }
    }

    private sealed class Transaction(SqliteConnection connection, SqliteTransaction transaction, string path) : IReservationTransaction
    {
        public IReadOnlyList<ReservationSnapshot> ReadReservations() => Run("read its reservations", () =>
        {
            using SqliteCommand command = Command("""
                SELECT id, holder_process_id, holder_start_time, project, operation, configuration, processors, memory_bytes, reserved_at
                FROM reservations ORDER BY id;
                """);
            using SqliteDataReader reader = command.ExecuteReader();
            List<ReservationSnapshot> reservations = [];
            while (reader.Read())
            {
                reservations.Add(new ReservationSnapshot(
                    reader.GetInt64(0),
                    new ProcessIdentity(reader.GetInt32(1), reader.GetInt64(2)),
                    new OperationKey(reader.GetString(3), reader.GetString(4), reader.GetString(5)),
                    new ResourceDemand(reader.GetDouble(6), reader.GetInt64(7)),
                    new DateTimeOffset(reader.GetInt64(8), TimeSpan.Zero)));
            }

            return (IReadOnlyList<ReservationSnapshot>)reservations;
        });

        public void RemoveReservation(long reservationId) => Run($"remove reservation {reservationId}", () =>
        {
            using SqliteCommand command = Command("DELETE FROM reservations WHERE id = $id;");
            command.Parameters.AddWithValue("$id", reservationId);
            return command.ExecuteNonQuery();
        });

        public long AddReservation(ProcessIdentity holder, OperationKey key, ResourceDemand demand, DateTimeOffset reservedAt) =>
            Run($"reserve room for {key.Operation}", () =>
            {
                using SqliteCommand command = Command("""
                    INSERT INTO reservations (holder_process_id, holder_start_time, project, operation, configuration, processors, memory_bytes, reserved_at)
                    VALUES ($processId, $startTime, $project, $operation, $configuration, $processors, $memory, $reservedAt)
                    RETURNING id;
                    """);
                command.Parameters.AddWithValue("$processId", holder.ProcessId);
                command.Parameters.AddWithValue("$startTime", holder.StartTime);
                command.Parameters.AddWithValue("$project", key.Project);
                command.Parameters.AddWithValue("$operation", key.Operation);
                command.Parameters.AddWithValue("$configuration", key.Configuration);
                command.Parameters.AddWithValue("$processors", demand.Processors);
                command.Parameters.AddWithValue("$memory", demand.Memory);
                command.Parameters.AddWithValue("$reservedAt", reservedAt.UtcTicks);
                return (long)command.ExecuteScalar()!;
            });

        public void Commit() => Run("commit its reservations", () =>
        {
            transaction.Commit();
            return 0;
        });

        public void Dispose()
        {
            transaction.Dispose();
            connection.Dispose();
        }

        private SqliteCommand Command(string sql)
        {
            SqliteCommand command = connection.CreateCommand();
            command.Transaction = transaction;
            command.CommandText = sql;
            return command;
        }

        private T Run<T>(string what, Func<T> action)
        {
            try
            {
                return action();
            }
            catch (SqliteException exception)
            {
                throw new InvalidOperationException($"The machine store {path} couldn't {what}: {exception.Message}", exception);
            }
        }
    }
}
