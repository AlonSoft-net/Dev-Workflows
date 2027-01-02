using AlonSoft.DevWorkflows.CommandLine.Tests.Support;

namespace AlonSoft.DevWorkflows.CommandLine.Tests;

public sealed class ExitCodeTests
{
    [Theory]
    [InlineData("--rot")]
    [InlineData("--rot", "--json")]
    public async Task AnUnknownOptionIsRefusedWithItsUsageAsAnError(params string[] options)
    {
        RecordedDocumentsCheck check = new();

        CommandLineRun run = await CommandLineRun.RunAsync("9.8.7-alpha.6", check, ["documents", "check", .. options]);

        Assert.Equal((2, "", null), (run.ExitCode, run.Output, check.Input));
        Assert.Contains("Unrecognized command or argument '--rot'.", run.Error, StringComparison.Ordinal);
        Assert.Contains("Usage:", run.Error, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData("--root")]
    [InlineData("--json", "--root")]
    public async Task AnOptionMissingItsValueIsRefusedWithItsUsageAsAnError(params string[] options)
    {
        RecordedDocumentsCheck check = new();

        CommandLineRun run = await CommandLineRun.RunAsync("9.8.7-alpha.6", check, ["documents", "check", .. options]);

        Assert.Equal((2, "", null), (run.ExitCode, run.Output, check.Input));
        Assert.Contains("Required argument missing for option: '--root'.", run.Error, StringComparison.Ordinal);
        Assert.Contains("Usage:", run.Error, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData]
    [InlineData("--json")]
    public async Task ACancelledRunExitsWith130(params string[] options)
    {
        using CancellationTokenSource cancel = new();

        CommandLineRun run = await CommandLineRun.RunAsync("9.8.7-alpha.6", new CancelledDocumentsCheck(cancel), cancel.Token, ["documents", "check", .. options]);

        Assert.Equal((130, "", "The run was cancelled.\n"), (run.ExitCode, run.Output, run.Error));
    }

    [Fact]
    public async Task ACancelOfAnotherTokenThanTheRunsIsTheEngineFailingWith125()
    {
        FailingDocumentsCheck check = new(new OperationCanceledException("An example token of the operation's own was cancelled."));

        CommandLineRun run = await CommandLineRun.RunAsync("9.8.7-alpha.6", check, ["documents", "check"]);

        Assert.Equal((125, ""), (run.ExitCode, run.Output));
        Assert.StartsWith("The engine failed: System.OperationCanceledException: An example token of the operation's own was cancelled.", run.Error, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData]
    [InlineData("--json")]
    public async Task AnExceptionTheCommandDidNotExpectIsTheEngineFailingWith125(params string[] options)
    {
        FailingDocumentsCheck check = new(new InvalidOperationException("The example defect."));

        CommandLineRun run = await CommandLineRun.RunAsync("9.8.7-alpha.6", check, ["documents", "check", .. options]);

        Assert.Equal((125, ""), (run.ExitCode, run.Output));
        Assert.StartsWith("The engine failed: System.InvalidOperationException: The example defect.", run.Error, StringComparison.Ordinal);
    }
}
