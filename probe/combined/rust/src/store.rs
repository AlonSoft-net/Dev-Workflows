use rusqlite::{Connection, named_params};
use std::time::Instant;

/// Runs the C# store probe's transaction, statement for statement, on one connection to a file database: WAL,
/// busy_timeout, the two tables, then under BEGIN IMMEDIATE 100 rows into each, the aggregate, the deletes and COMMIT,
/// and last the count. The result line goes to standard output and the time the work took to standard error.
pub fn run(database: &str) -> Result<(), String> {
    let database_path = std::path::absolute(database).map_err(|error| format!("{database}: {error}"))?;
    let started = Instant::now();
    let connection = Connection::open(&database_path).map_err(|error| format!("opening {}: {error}", database_path.display()))?;

    let scalar = |query: &str| -> Result<String, String> {
        // A value of any type reads as its text, as the C# probe's Convert.ToString does.
        connection
            .query_row(query, [], |row| {
                Ok(match row.get_ref(0)? {
                    rusqlite::types::ValueRef::Integer(value) => value.to_string(),
                    rusqlite::types::ValueRef::Text(text) => String::from_utf8_lossy(text).into_owned(),
                    other => format!("{other:?}"),
                })
            })
            .map_err(failed(query))
    };
    // execute_batch runs every statement of its text, as the C# probe's ExecuteNonQuery does.
    let execute = |statement: &str| connection.execute_batch(statement).map_err(failed(statement));

    let journal_mode = scalar("PRAGMA journal_mode=WAL;")?;
    execute("PRAGMA busy_timeout=5000;")?;
    execute("CREATE TABLE IF NOT EXISTS runs (id INTEGER PRIMARY KEY, name TEXT NOT NULL, started INTEGER NOT NULL);")?;
    execute("CREATE TABLE IF NOT EXISTS reservations (id INTEGER PRIMARY KEY, run INTEGER NOT NULL REFERENCES runs(id), slots INTEGER NOT NULL);")?;
    execute("BEGIN IMMEDIATE;")?;
    {
        // A prepared statement holds one SQL statement, so the C# probe's one two-statement command is two here, each
        // prepared once and run for every row.
        const INSERT_RUN: &str = "INSERT INTO runs (id, name, started) VALUES ($id, $name, $started);";
        const INSERT_RESERVATION: &str = "INSERT INTO reservations (run, slots) VALUES ($id, $slots);";
        let mut insert_run = connection.prepare(INSERT_RUN).map_err(failed(INSERT_RUN))?;
        let mut insert_reservation = connection.prepare(INSERT_RESERVATION).map_err(failed(INSERT_RESERVATION))?;
        for index in 1..=100_i64 {
            insert_run
                .execute(named_params! { "$id": index, "$name": format!("run-{index}"), "$started": 1_000_000 + index })
                .map_err(failed(INSERT_RUN))?;
            insert_reservation
                .execute(named_params! { "$id": index, "$slots": index % 4 + 1 })
                .map_err(failed(INSERT_RESERVATION))?;
        }
    }
    let aggregate = scalar("SELECT COUNT(*) || ' ' || SUM(slots) FROM reservations JOIN runs ON runs.id = reservations.run;")?;
    execute("DELETE FROM reservations; DELETE FROM runs;")?;
    execute("COMMIT;")?;
    let remaining = scalar("SELECT COUNT(*) FROM runs;")?;
    connection.close().map_err(|(_, error)| format!("closing the database: {error}"))?;
    let elapsed = started.elapsed();
    println!("store: journal {journal_mode}, aggregate {aggregate}, remaining {remaining}");
    eprintln!("work {:.1} ms", elapsed.as_secs_f64() * 1000.0);
    Ok(())
}

/// Names the statement that failed beside the error SQLite gave.
fn failed(statement: &str) -> impl Fn(rusqlite::Error) -> String + '_ {
    move |error| format!("{statement}: {error}")
}
