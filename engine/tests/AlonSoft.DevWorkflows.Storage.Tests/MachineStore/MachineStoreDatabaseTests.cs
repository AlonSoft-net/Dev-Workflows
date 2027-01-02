using System.Text.RegularExpressions;
using AlonSoft.DevWorkflows.Core.Features.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Storage.MachineStore;
using AlonSoft.DevWorkflows.Storage.Tests.Support;
using AlonSoft.DevWorkflows.Tests.Support;
using Microsoft.Data.Sqlite;

namespace AlonSoft.DevWorkflows.Storage.Tests.MachineStore;

public sealed partial class MachineStoreDatabaseTests : IDisposable
{
    // Long enough for a recovery in another thread, short enough that a refusal's wait costs the test little.
    private static readonly TimeSpan ShortLockTimeout = TimeSpan.FromMilliseconds(500);

    private readonly TestFolder folder = new();

    private string DatabasePath => folder.Combine("machine.db");

    public void Dispose() => folder.Dispose();

    [Fact]
    public void AFreshDatabaseIsInWalModeAtTheEnginesSchema()
    {
        MachineStoreOpening opening = TestMachineStore.Create(DatabasePath).Prepare();

        Assert.Equal(new MachineStoreOpening(DatabasePath, null, null), opening);
        Assert.Equal("wal", TestMachineStore.ReadScalar(DatabasePath, "PRAGMA journal_mode;"));
        Assert.Equal(
            $"{MachineStoreMigrations.All[^1].Step.Version} {MachineStoreMigrations.All[^1].Step.ReadableFrom} {TestMachineStore.EngineVersion}",
            TestMachineStore.ReadScalar(DatabasePath, "SELECT schema_version || ' ' || readable_from || ' ' || written_by FROM machine_store;"));
    }

    [Fact]
    public void ARelativePathIsRefusedWhereTheStoreIsUsedAndNothingIsCreated()
    {
        MachineStoreDatabase database = TestMachineStore.Create(System.IO.Path.Combine("example", "machine.db"));

        EngineFailureException refusal = Assert.Throws<EngineFailureException>(database.Prepare);

        Assert.StartsWith(
            $"The machine store's path, '{System.IO.Path.Combine("example", "machine.db")}', isn't a full path",
            refusal.Message,
            StringComparison.Ordinal);
        Assert.Contains(StorageOptions.MachineStoreVariable, refusal.Message, StringComparison.Ordinal);
        Assert.False(Directory.Exists(System.IO.Path.Combine(Environment.CurrentDirectory, "example")));
    }

    // The store's folder can't be created where a file is in its way, or, on Linux and macOS, where its parent's mode
    // lets no one add to it.
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void AStoreFolderTheEngineCantCreateIsAFailureNamingIt(bool byMode)
    {
        string parent = folder.Combine("parent");
        string storeFolder = System.IO.Path.Combine(parent, "store");
        if (byMode)
        {
            _ = Directory.CreateDirectory(parent);
            Assert.SkipUnless(TestFileMode.TrySet(parent, UnixFileMode.UserRead | UnixFileMode.UserExecute), "The file system keeps no mode bits.");
        }
        else
        {
            File.WriteAllText(parent, "");
        }

        try
        {
            Assert.SkipWhen(byMode && CanCreate(storeFolder), "The engine's user may create a folder whatever its parent's mode.");
            EngineFailureException failure = Assert.Throws<EngineFailureException>(
                TestMachineStore.Create(System.IO.Path.Combine(storeFolder, "machine.db")).Prepare);

            Assert.StartsWith(
                $"The machine store {System.IO.Path.Combine(storeFolder, "machine.db")} can't be prepared, since its folder {storeFolder} can't be created: ",
                failure.Message,
                StringComparison.Ordinal);
        }
        finally
        {
            _ = byMode && TestFileMode.TrySet(parent, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        }
    }

    // The lock file can't be opened where a folder is in its place, or, on Linux and macOS, where its mode lets no one
    // read it.
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void ALockFileTheEngineMayNotOpenIsAFailureNamingIt(bool byMode)
    {
        string lockFile = DatabasePath + ".lock";
        if (byMode)
        {
            File.WriteAllText(lockFile, "");
            Assert.SkipUnless(TestFileMode.TrySet(lockFile, UnixFileMode.None), "The file system keeps no mode bits.");
        }
        else
        {
            _ = Directory.CreateDirectory(lockFile);
        }

        try
        {
            Assert.SkipWhen(byMode && CanRead(lockFile), "The engine's user may read a file whatever its mode.");
            EngineFailureException failure = Assert.Throws<EngineFailureException>(TestMachineStore.Create(DatabasePath).Prepare);

            Assert.StartsWith(
                $"The machine store {DatabasePath} can't be opened, since its lock file {lockFile} can't be opened: ", failure.Message, StringComparison.Ordinal);
        }
        finally
        {
            _ = byMode && TestFileMode.TrySet(lockFile, UnixFileMode.UserRead | UnixFileMode.UserWrite);
        }
    }

    [Fact]
    public void ADatabaseFileTheEngineCantOpenIsAFailureNamingIt()
    {
        _ = Directory.CreateDirectory(DatabasePath);

        EngineFailureException failure = Assert.Throws<EngineFailureException>(TestMachineStore.Create(DatabasePath).Prepare);

        Assert.StartsWith($"The machine store {DatabasePath} can't be opened: ", failure.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void EveryMigrationTheEngineCarriesExpandsTheSchema()
    {
        Assert.All(MachineStoreMigrations.All, migration => Assert.Equal(1, migration.Step.ReadableFrom));
        Assert.Equal(Enumerable.Range(1, MachineStoreMigrations.All.Count), MachineStoreMigrations.All.Select(migration => migration.Step.Version));
    }

    [Fact]
    public void EveryMigrationTheEngineCarriesOnlyAdds()
    {
        Assert.All(MachineStoreMigrations.All, migration =>
        {
            string[] statements =
            [
                .. migration.Sql.Split(';')
                    .Select(statement => Whitespace().Replace(statement, " ").Trim())
                    .Where(statement => statement.Length > 0),
            ];

            Assert.NotEmpty(statements);
            Assert.All(statements, statement => Assert.True(
                OnlyAdds(statement)
                    || (migration.Step.Version == 1 && statement.StartsWith("INSERT INTO machine_store ", StringComparison.Ordinal)),
                $"Migration {migration.Step.Version} holds a statement that doesn't only add: {statement}"));
        });
    }

    // What an older engine's writes could break, or what it would miss, beside what it reads: a new table's key into a
    // table an older engine writes, or an index whose expression or condition its writes would have to meet.
    [Theory]
    [InlineData("CREATE UNIQUE INDEX example_value ON example (value)")]
    [InlineData("ALTER TABLE example ADD COLUMN value TEXT UNIQUE")]
    [InlineData("ALTER TABLE example ADD COLUMN value INTEGER CHECK (value > 0)")]
    [InlineData("ALTER TABLE example ADD COLUMN other INTEGER REFERENCES example (id)")]
    [InlineData("ALTER TABLE example ADD COLUMN other INTEGER primary key")]
    [InlineData("CREATE TRIGGER example_check BEFORE INSERT ON example BEGIN SELECT 1; END")]
    [InlineData("DROP TABLE example")]
    [InlineData("ALTER TABLE example RENAME COLUMN value TO other")]
    [InlineData("CREATE TABLE example_child (id INTEGER PRIMARY KEY, parent INTEGER REFERENCES example (id))")]
    [InlineData("CREATE TABLE example_child (id INTEGER PRIMARY KEY, parent INTEGER, FOREIGN KEY (parent) references example (id))")]
    [InlineData("CREATE INDEX example_lower ON example (lower(value))")]
    [InlineData("CREATE INDEX example_positive ON example (value) WHERE value > 0")]
    public void AStatementThatConstrainsOrChangesWhatIsThereIsNoAddition(string statement) => Assert.False(OnlyAdds(statement));

    [Theory]
    [InlineData("CREATE TABLE example (id INTEGER PRIMARY KEY, value TEXT UNIQUE)")]
    [InlineData("CREATE INDEX example_value ON example (value)")]
    [InlineData("CREATE INDEX example_value ON example (value, id DESC)")]
    [InlineData("ALTER TABLE example ADD COLUMN value TEXT")]
    [InlineData("ALTER TABLE example ADD COLUMN value INTEGER NOT NULL DEFAULT 0")]
    public void ANewTableAnIndexOrAnUnconstrainedColumnIsAnAddition(string statement) => Assert.True(OnlyAdds(statement));

    // A new table, whatever its constraints but a key into another table, since no older engine writes to it; an index
    // of plain columns that constrains nothing; or a column no constraint binds an older engine's rows to.
    private static bool OnlyAdds(string statement) => Adding().IsMatch(statement) && !Constraining().IsMatch(statement);

    [Fact]
    public void AnInterruptedMigrationLeavesTheDatabaseAsItWas()
    {
        _ = TestMachineStore.Create(DatabasePath).Prepare();
        int version = MachineStoreMigrations.All[^1].Step.Version;
        MachineStoreMigration failing = new(
            new MachineStoreMigrationStep(version + 1, 1), "CREATE TABLE first_change (value INTEGER); INSERT INTO missing_table VALUES (1);");

        EngineFailureException refusal = Assert.Throws<EngineFailureException>(
            () => TestMachineStore.Create(DatabasePath, [.. MachineStoreMigrations.All, failing]).Prepare());

        Assert.StartsWith(
            $"The machine store {DatabasePath} couldn't take its migration to schema version {version + 1}, so it stays as it was: ",
            refusal.Message,
            StringComparison.Ordinal);
        Assert.Equal((long)version, TestMachineStore.ReadScalar(DatabasePath, "SELECT schema_version FROM machine_store;"));
        Assert.Equal(0L, TestMachineStore.ReadScalar(DatabasePath, "SELECT count(*) FROM sqlite_master WHERE name = 'first_change';"));
    }

    [Fact]
    public void AFileThatIsNoDatabaseIsMovedAsideAndStartedAfresh()
    {
        File.WriteAllText(DatabasePath, "not a database, though long enough to hold a header of one hundred bytes, as SQLite reads one first.");

        MachineStoreOpening opening = TestMachineStore.Create(DatabasePath).Prepare();

        AssertMovedAside(opening, "it can't be opened: ");
        Assert.StartsWith("not a database", File.ReadAllText(opening.MovedAside!), StringComparison.Ordinal);
    }

    [Fact]
    public void ADatabaseWhosePagesAreDamagedIsMovedAsideAndStartedAfresh()
    {
        TestMachineStore.Execute(DatabasePath, """
            PRAGMA page_size = 4096;
            CREATE TABLE example (id INTEGER PRIMARY KEY, value TEXT);
            WITH RECURSIVE counted(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM counted WHERE n < 2000)
            INSERT INTO example SELECT n, printf('%0100d', n) FROM counted;
            CREATE INDEX example_value ON example (value);
            """);
        using (FileStream file = new(DatabasePath, FileMode.Open, FileAccess.Write))
        {
            file.Position = 4096 * 20;
            file.Write(new byte[4096 * 4]);
        }

        MachineStoreOpening opening = TestMachineStore.Create(DatabasePath).Prepare();

        AssertMovedAside(opening, "it can't be opened: ");
        Assert.Equal(0L, TestMachineStore.ReadScalar(DatabasePath, "SELECT count(*) FROM sqlite_master WHERE name = 'example';"));
    }

    [Fact]
    public void ADatabaseThatOpensButFailsItsIntegrityCheckIsMovedAsideAndStartedAfresh()
    {
        WriteDatabaseThatFailsItsIntegrityCheck();

        MachineStoreOpening opening = TestMachineStore.Create(DatabasePath).Prepare();

        AssertMovedAside(opening, "it failed its integrity check: ");
        Assert.Equal(0L, TestMachineStore.ReadScalar(DatabasePath, "SELECT count(*) FROM sqlite_master WHERE name = 'example';"));
    }

    // A process that connects once recovery lets go of the lock finds the fresh database with its schema. The engine's
    // version is read as a migration records it.
    [Fact]
    public void ARecoveredDatabaseIsMigratedBeforeAnyOtherProcessConnects()
    {
        WriteDatabaseThatFailsItsIntegrityCheck();
        LockCheckingVersionReader versionReader = new(DatabasePath + ".lock");

        MachineStoreOpening opening = new MachineStoreDatabase(DatabasePath, MachineStoreMigrations.All, versionReader, TimeProvider.System).Prepare();

        AssertMovedAside(opening, "it failed its integrity check: ");
        Assert.True(versionReader.FirstReadHeldAlone, "The fresh database was migrated once recovery let go of its lock.");
    }

    // SQLite removes a WAL it can't read once its last connection ends, so what matters is that none joins the fresh
    // database.
    [Fact]
    public void ADamagedDatabasesWalNeverJoinsTheFreshDatabase()
    {
        File.WriteAllText(DatabasePath, "not a database, though long enough to hold a header of one hundred bytes, as SQLite reads one first.");
        File.WriteAllText(DatabasePath + "-wal", "the damaged database's write-ahead log");

        MachineStoreOpening opening = TestMachineStore.Create(DatabasePath).Prepare();

        AssertMovedAside(opening, "it can't be opened: ");
        Assert.False(
            File.Exists(DatabasePath + "-wal") && File.ReadAllText(DatabasePath + "-wal") == "the damaged database's write-ahead log",
            "The damaged database's WAL stayed beside the fresh database.");
    }

    [Fact]
    public void ADamagedDatabaseAnotherEngineHasOpenIsNeverMovedAside()
    {
        MachineStoreDatabase other = TestMachineStore.Create(DatabasePath);
        _ = other.Prepare();

        using (SqliteConnection open = other.Open())
        {
            DamageIntegrity();

            EngineFailureException refusal = Assert.Throws<EngineFailureException>(
                () => TestMachineStore.Create(DatabasePath, lockTimeout: ShortLockTimeout).Prepare());

            Assert.StartsWith(
                $"The machine store {DatabasePath} can't be used, since it failed its integrity check: ",
                refusal.Message,
                StringComparison.Ordinal);
            Assert.Contains("it isn't moved aside, since another engine process still has it open", refusal.Message, StringComparison.Ordinal);
            Assert.Empty(Directory.GetFiles(folder.Path, "*.broken"));
        }

        // Once the other engine's connection ends, the next engine recovers the database.
        AssertMovedAside(TestMachineStore.Create(DatabasePath, lockTimeout: ShortLockTimeout).Prepare(), "it failed its integrity check: ");
    }

    [Fact]
    public async Task EnginesRecoveringADamagedDatabaseTogetherMoveItAsideOnce()
    {
        WriteDatabaseThatFailsItsIntegrityCheck();
        using Barrier start = new(4);

        MachineStoreOpening[] openings = await Task.WhenAll(Enumerable.Range(0, 4).Select(engine => Task.Run(
            () =>
            {
                start.SignalAndWait(TestContext.Current.CancellationToken);
                return TestMachineStore.Create(DatabasePath).Prepare();
            },
            TestContext.Current.CancellationToken)));

        Assert.Single(openings, opening => opening.MovedAside is not null);
        Assert.Single(Directory.GetFiles(folder.Path, "*.broken"));
        Assert.Equal(
            (long)MachineStoreMigrations.All[^1].Step.Version,
            TestMachineStore.ReadScalar(DatabasePath, "SELECT schema_version FROM machine_store;"));
    }

    [Fact]
    public void ANewerSchemaThatStillReadsFromTheEnginesIsUsedAndNeverMigratedBack()
    {
        _ = TestMachineStore.Create(DatabasePath).Prepare();
        TestMachineStore.Execute(DatabasePath, "UPDATE machine_store SET schema_version = 90, readable_from = 1, written_by = '2.9.0';");

        _ = TestMachineStore.Create(DatabasePath).Prepare();

        Assert.Equal("90 1 2.9.0", TestMachineStore.ReadScalar(DatabasePath, "SELECT schema_version || ' ' || readable_from || ' ' || written_by FROM machine_store;"));
    }

    [Fact]
    public void ANewerSchemaContractedPastTheEnginesIsRefusedAndLeftAsItIs()
    {
        _ = TestMachineStore.Create(DatabasePath).Prepare();
        TestMachineStore.Execute(DatabasePath, "UPDATE machine_store SET schema_version = 90, readable_from = 80, written_by = '2.9.0';");

        EngineFailureException refusal = Assert.Throws<EngineFailureException>(() => TestMachineStore.Create(DatabasePath).Prepare());

        Assert.EndsWith("Dev-Workflows 2.9.0 wrote it, and reads it.", refusal.Message, StringComparison.Ordinal);
        Assert.Equal("90 80", TestMachineStore.ReadScalar(DatabasePath, "SELECT schema_version || ' ' || readable_from FROM machine_store;"));
    }

    [Fact]
    public async Task EnginesOpeningAFreshDatabaseTogetherEachFindItMigratedOnce()
    {
        using Barrier start = new(4);
        Task[] opening =
        [
            .. Enumerable.Range(0, 4).Select(engine => Task.Run(
                () =>
                {
                    start.SignalAndWait(TestContext.Current.CancellationToken);
                    _ = TestMachineStore.Create(DatabasePath).Prepare();
                },
                TestContext.Current.CancellationToken)),
        ];

        await Task.WhenAll(opening);

        Assert.Equal(1L, TestMachineStore.ReadScalar(DatabasePath, "SELECT count(*) FROM machine_store;"));
    }

    // A database that opens, but whose index no longer holds what its definition says, which its integrity check finds.
    private void WriteDatabaseThatFailsItsIntegrityCheck()
    {
        _ = TestMachineStore.Create(DatabasePath).Prepare();
        DamageIntegrity();
    }

    private void DamageIntegrity()
    {
        TestMachineStore.Execute(DatabasePath, """
            CREATE TABLE example (id INTEGER PRIMARY KEY, value TEXT);
            WITH RECURSIVE counted(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM counted WHERE n < 200)
            INSERT INTO example SELECT n, printf('%0100d', n) FROM counted;
            CREATE INDEX example_value ON example (value);
            PRAGMA writable_schema = ON;
            UPDATE sqlite_master SET sql = 'CREATE INDEX example_value ON example (id)' WHERE name = 'example_value';
            PRAGMA writable_schema = OFF;
            """);
        Assert.NotEqual("ok", TestMachineStore.ReadScalar(DatabasePath, "PRAGMA integrity_check;"));
    }

    [GeneratedRegex(@"\s+")]
    private static partial Regex Whitespace();

    [GeneratedRegex(@"^(CREATE TABLE \w+ \(|CREATE INDEX \w+ ON \w+ \(\w+( ASC| DESC)?(, \w+( ASC| DESC)?)*\)$|ALTER TABLE \w+ ADD COLUMN )")]
    private static partial Regex Adding();

    [GeneratedRegex(@"^(ALTER TABLE .*\b(UNIQUE|CHECK|REFERENCES|PRIMARY)\b|CREATE TABLE .*\bREFERENCES\b)", RegexOptions.IgnoreCase)]
    private static partial Regex Constraining();

    private static bool CanCreate(string path)
    {
        try
        {
            Directory.Delete(Directory.CreateDirectory(path).FullName);
            return true;
        }
        catch (UnauthorizedAccessException)
        {
            return false;
        }
    }

    private static bool CanRead(string path)
    {
        try
        {
            _ = File.ReadAllBytes(path);
            return true;
        }
        catch (UnauthorizedAccessException)
        {
            return false;
        }
    }

    private void AssertMovedAside(MachineStoreOpening opening, string problemStart)
    {
        Assert.Equal(DatabasePath, opening.Path);
        Assert.NotNull(opening.MovedAside);
        Assert.Matches(@"machine\.db\.\d{8}T\d{9}Z\.broken$", opening.MovedAside);
        Assert.True(File.Exists(opening.MovedAside), $"Nothing is at {opening.MovedAside}.");
        Assert.StartsWith(problemStart, opening.Problem, StringComparison.Ordinal);
        Assert.Equal(
            (long)MachineStoreMigrations.All[^1].Step.Version,
            TestMachineStore.ReadScalar(DatabasePath, "SELECT schema_version FROM machine_store;"));
    }
}
