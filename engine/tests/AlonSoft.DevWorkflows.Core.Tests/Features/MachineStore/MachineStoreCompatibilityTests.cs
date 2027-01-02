using AlonSoft.DevWorkflows.Core.Features.MachineStore;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.MachineStore;

public sealed class MachineStoreCompatibilityTests
{
    private const string Path = "/home/example/.dev-workflows/machine.db";

    // An engine whose schema has three versions, the third readable from the second, as a contracting migration makes it.
    private static readonly MachineStoreMigrationStep[] Engine = [new(1, 1), new(2, 1), new(3, 2)];

    [Fact]
    public void ADatabaseWithNoSchemaTakesEveryMigration()
    {
        MachineStoreSchemaDecision decision = MachineStoreCompatibility.Decide(Path, null, Engine);

        Assert.Equal(Engine, decision.Migrations);
        Assert.Null(decision.Refusal);
    }

    [Fact]
    public void AnOlderSchemaTakesOnlyTheMigrationsItLacks()
    {
        MachineStoreSchemaDecision decision = MachineStoreCompatibility.Decide(Path, new(1, 1, "2.0.0"), Engine);

        Assert.Equal([Engine[1], Engine[2]], decision.Migrations);
        Assert.Null(decision.Refusal);
    }

    [Fact]
    public void TheEnginesOwnSchemaIsUsedAsItIs()
    {
        MachineStoreSchemaDecision decision = MachineStoreCompatibility.Decide(Path, new(3, 2, "2.1.0"), Engine);

        Assert.Equal((0, (string?)null), (decision.Migrations.Count, decision.Refusal));
    }

    [Fact]
    public void ANewerSchemaThatStillReadsFromTheEnginesIsUsedAsItIsAndNeverMigratedBack()
    {
        MachineStoreSchemaDecision decision = MachineStoreCompatibility.Decide(Path, new(7, 3, "2.4.0"), Engine);

        Assert.Equal((0, (string?)null), (decision.Migrations.Count, decision.Refusal));
    }

    [Fact]
    public void ANewerSchemaThatContractedPastTheEnginesIsRefusedNamingTheReleaseThatReadsIt()
    {
        MachineStoreSchemaDecision decision = MachineStoreCompatibility.Decide(Path, new(7, 4, "2.4.0"), Engine);

        Assert.Empty(decision.Migrations);
        Assert.Equal(
            $"The machine store {Path} is at schema version 7, which an engine of schema version 4 or later reads, and this " +
            "engine's schema version is 3. Dev-Workflows 2.4.0 wrote it, and reads it.",
            decision.Refusal);
    }

    [Theory]
    [InlineData(2, 1)]
    [InlineData(1, 2)]
    public void MigrationsDeclaredOutOfOrderAreRefused(int version, int readableFrom)
    {
        ArgumentException refusal = Assert.Throws<ArgumentException>(
            () => MachineStoreCompatibility.Decide(Path, null, [new(version, readableFrom)]));

        Assert.StartsWith($"The machine store's migration 1 is declared as version {version}, readable from version {readableFrom}", refusal.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void AMigrationThatMakesTheSchemaReadableFromALowerVersionIsRefused()
    {
        Assert.Throws<ArgumentException>(() => MachineStoreCompatibility.Decide(Path, null, [new(1, 1), new(2, 2), new(3, 1)]));
    }
}
