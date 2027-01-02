using AlonSoft.DevWorkflows.CommandLine.Tests.Support;
using AlonSoft.DevWorkflows.Core.Features.Admission;

namespace AlonSoft.DevWorkflows.CommandLine.Tests;

public sealed class AdmissionCommandTests
{
    [Fact]
    public void RunRunsTheCommandLineAfterTheSeparatorAsTheOperationNamedAndExitsWithItsCode()
    {
        RecordingAdmissionRunner runner = new(exitCode: 3, line: "The machine is short, so this run waits for room.");

        CommandLineRun run = CommandLineRun.Run(
            "1.0.0", runner, "admission", "run", "--project", "example", "--operation", "example.check", "--configuration", "ci",
            "--", "tool", "--flag", "with space");

        Assert.Equal((3, "", "The machine is short, so this run waits for room.\n"), (run.ExitCode, run.Output, run.Error));
        AdmissionRunRequest request = Assert.Single(runner.Runs);
        Assert.Equal(("example", "example.check", "ci"), (request.Project, request.Operation, request.Configuration));
        Assert.Equal("tool", request.Launch.FileName);
        Assert.Equal(["--flag", "with space"], request.Launch.Arguments);
    }

    // Tokens after the separator that look like options of the engine's own, or that bundle a value after a colon or an
    // equals sign, are the command line's, as they were.
    [Fact]
    public void RunPassesEveryTokenAfterTheSeparatorAsItWas()
    {
        RecordingAdmissionRunner runner = new();
        string[] line = ["tool", "-nodeReuse:false", "-v:q", "-p:Example=1", "--operation", "--", "-x=y", "/p:Example=2"];

        _ = CommandLineRun.Run("1.0.0", runner, ["admission", "run", "--operation", "example.check", "--", .. line]);

        AdmissionRunRequest request = Assert.Single(runner.Runs);
        Assert.Equal<string[]>(line, [request.Launch.FileName, .. request.Launch.Arguments]);
    }

    [Fact]
    public void RunWithNoProjectLeavesItToTheRepositoryAndHasNoConfiguration()
    {
        RecordingAdmissionRunner runner = new();

        _ = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--operation", "example.check", "--", "tool", "--flag");

        AdmissionRunRequest request = Assert.Single(runner.Runs);
        Assert.Equal(((string?)null, "example.check", ""), (request.Project, request.Operation, request.Configuration));
    }

    [Fact]
    public void RunWithoutAnOperationFailsAndRunsNothing()
    {
        RecordingAdmissionRunner runner = new();

        CommandLineRun run = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--", "tool", "--flag");

        Assert.Equal(1, run.ExitCode);
        Assert.Contains("Option '--operation' is required.", run.Error, StringComparison.Ordinal);
        Assert.Empty(runner.Runs);
    }

    [Fact]
    public void RunWithoutACommandLineFailsAndRunsNothing()
    {
        RecordingAdmissionRunner runner = new();

        CommandLineRun run = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--operation", "example.check");

        Assert.Equal(1, run.ExitCode);
        Assert.Contains("Required argument missing for command: 'run'.", run.Error, StringComparison.Ordinal);
        Assert.Empty(runner.Runs);
    }

    [Fact]
    public void AFailureTheEngineReportsIsSaidAsItIsWithTheEnginesOwnExitCode()
    {
        RecordingAdmissionRunner runner = new(failure: new InvalidOperationException("The machine store example can't be used."));

        CommandLineRun run = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--operation", "example.check", "--", "tool");

        Assert.Equal((125, "", "The machine store example can't be used.\n"), (run.ExitCode, run.Output, run.Error));
    }
}
