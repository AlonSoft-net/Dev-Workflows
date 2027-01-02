using AlonSoft.DevWorkflows.Core.Features.MachineStore;
using AlonSoft.DevWorkflows.Storage.MachineStore;
using AlonSoft.DevWorkflows.Storage.Tests.Support;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Storage.Tests.MachineStore;

public sealed class MachineStoreDatabaseTests : IDisposable
{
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
    public void EveryMigrationTheEngineCarriesExpandsTheSchema()
    {
        Assert.All(MachineStoreMigrations.All, migration => Assert.Equal(1, migration.Step.ReadableFrom));
    }

    [Fact]
    public void AnInterruptedMigrationLeavesTheDatabaseAsItWas()
    {
        _ = TestMachineStore.Create(DatabasePath).Prepare();
        int version = MachineStoreMigrations.All[^1].Step.Version;
        MachineStoreMigration failing = new(
            new MachineStoreMigrationStep(version + 1, 1), "CREATE TABLE first_change (value INTEGER); INSERT INTO missing_table VALUES (1);");

        InvalidOperationException refusal = Assert.Throws<InvalidOperationException>(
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
    public void ADatabaseThatFailsItsIntegrityCheckIsMovedAsideAndStartedAfresh()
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

        AssertMovedAside(opening, "it ");
        Assert.Equal(0L, TestMachineStore.ReadScalar(DatabasePath, "SELECT count(*) FROM sqlite_master WHERE name = 'example';"));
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

        InvalidOperationException refusal = Assert.Throws<InvalidOperationException>(() => TestMachineStore.Create(DatabasePath).Prepare());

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
