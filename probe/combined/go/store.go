package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"time"

	_ "modernc.org/sqlite"
)

// runStore runs the C# store probe's transaction, statement for statement, on one connection to a file database: WAL,
// busy_timeout, the two tables, then under BEGIN IMMEDIATE 100 rows into each, the aggregate, the deletes and COMMIT,
// and last the count. The result line goes to standard output and the time the work took to standard error.
func runStore(database string) error {
	databasePath, err := filepath.Abs(database)
	if err != nil {
		return err
	}
	started := time.Now()
	db, err := sql.Open("sqlite", databasePath)
	if err != nil {
		return err
	}
	defer db.Close()
	background := context.Background()
	// database/sql holds a pool; the transaction's statements need the one connection BEGIN IMMEDIATE ran on.
	connection, err := db.Conn(background)
	if err != nil {
		return err
	}
	defer connection.Close()

	scalar := func(query string) (string, error) {
		var value string
		err := connection.QueryRowContext(background, query).Scan(&value)
		return value, err
	}
	execute := func(statement string, arguments ...any) error {
		_, err := connection.ExecContext(background, statement, arguments...)
		return err
	}

	journalMode, err := scalar("PRAGMA journal_mode=WAL;")
	if err != nil {
		return err
	}
	for _, statement := range []string{
		"PRAGMA busy_timeout=5000;",
		"CREATE TABLE IF NOT EXISTS runs (id INTEGER PRIMARY KEY, name TEXT NOT NULL, started INTEGER NOT NULL);",
		"CREATE TABLE IF NOT EXISTS reservations (id INTEGER PRIMARY KEY, run INTEGER NOT NULL REFERENCES runs(id), slots INTEGER NOT NULL);",
		"BEGIN IMMEDIATE;",
	} {
		if err := execute(statement); err != nil {
			return err
		}
	}
	insert, err := connection.PrepareContext(background,
		"INSERT INTO runs (id, name, started) VALUES ($id, $name, $started); INSERT INTO reservations (run, slots) VALUES ($id, $slots);")
	if err != nil {
		return err
	}
	for index := 1; index <= 100; index++ {
		if _, err := insert.ExecContext(background, sql.Named("id", index), sql.Named("name", fmt.Sprintf("run-%d", index)),
			sql.Named("started", 1_000_000+index), sql.Named("slots", index%4+1)); err != nil {
			return errors.Join(err, insert.Close())
		}
	}
	if err := insert.Close(); err != nil {
		return err
	}
	aggregate, err := scalar("SELECT COUNT(*) || ' ' || SUM(slots) FROM reservations JOIN runs ON runs.id = reservations.run;")
	if err != nil {
		return err
	}
	if err := execute("DELETE FROM reservations; DELETE FROM runs;"); err != nil {
		return err
	}
	if err := execute("COMMIT;"); err != nil {
		return err
	}
	remaining, err := scalar("SELECT COUNT(*) FROM runs;")
	if err != nil {
		return err
	}
	// The deferred closes cover a failure; the connection and the database close here too, where a failure counts.
	if err := errors.Join(connection.Close(), db.Close()); err != nil {
		return err
	}
	elapsed := time.Since(started)
	fmt.Printf("store: journal %s, aggregate %s, remaining %s\n", journalMode, aggregate, remaining)
	fmt.Fprintf(os.Stderr, "work %.1f ms\n", float64(elapsed.Microseconds())/1000)
	return nil
}
