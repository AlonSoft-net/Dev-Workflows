using AlonSoft.DevWorkflows.CommandLine.Tests.Support;

namespace AlonSoft.DevWorkflows.CommandLine.Tests;

public sealed class VersionOptionTests
{
    [Fact]
    public void VersionWritesTheEngineVersionOnItsOwnLine()
    {
        CommandLineRun run = CommandLineRun.Run("9.8.7-alpha.6", "--version");

        Assert.Equal((0, "9.8.7-alpha.6\n", ""), (run.ExitCode, run.Output, run.Error));
    }

    [Fact]
    public void VersionWithJsonWritesItsContract()
    {
        CommandLineRun run = CommandLineRun.Run("9.8.7-alpha.6", "--version", "--json");

        Assert.Equal((0, "{\n  \"schemaVersion\": 1,\n  \"version\": \"9.8.7-alpha.6\"\n}\n", ""), (run.ExitCode, run.Output, run.Error));
    }

    [Fact]
    public void NoCommandShowsTheHelpAsAnErrorAndRefuses()
    {
        CommandLineRun run = CommandLineRun.Run("9.8.7-alpha.6");

        Assert.Equal((2, ""), (run.ExitCode, run.Output));
        Assert.Contains("Usage:", run.Error, StringComparison.Ordinal);
        Assert.Contains("--version", run.Error, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData("'--jsn'", "--version", "--jsn")]
    [InlineData("'extra'", "--version", "extra")]
    [InlineData("'--jsn'", "--jsn")]
    public void ATokenTheCommandLineDoesNotTakeIsRefused(string named, params string[] arguments)
    {
        CommandLineRun run = CommandLineRun.Run("9.8.7-alpha.6", arguments);

        Assert.Equal(2, run.ExitCode);
        Assert.Contains($"Unrecognized command or argument {named}.", run.Error, StringComparison.Ordinal);
        Assert.DoesNotContain("9.8.7-alpha.6", run.Output, StringComparison.Ordinal);
    }
}
