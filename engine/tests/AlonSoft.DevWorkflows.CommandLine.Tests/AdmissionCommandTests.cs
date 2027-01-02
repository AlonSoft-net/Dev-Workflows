using AlonSoft.DevWorkflows.CommandLine.Tests.Support;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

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

    // admission run's own failures take env's exit codes, 125 for a command line it can't read among them.
    [Fact]
    public void RunWithoutAnOperationFailsAndRunsNothing()
    {
        RecordingAdmissionRunner runner = new();

        CommandLineRun run = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--", "tool", "--flag");

        Assert.Equal(125, run.ExitCode);
        Assert.Contains("Option '--operation' is required.", run.Error, StringComparison.Ordinal);
        Assert.Empty(runner.Runs);
    }

    // The command line comes after the separator alone, so a token before it is an option admission run doesn't have,
    // or a command line without the separator.
    [Theory]
    [InlineData("--unknown", "--unknown", "--operation", "example.check", "--", "tool")]
    [InlineData("--unknown", "--operation", "example.check", "--unknown", "--", "tool")]
    [InlineData("tool", "--operation", "example.check", "tool", "--flag")]
    public void RunWithATokenBeforeTheSeparatorFailsAndRunsNothing(string misplaced, params string[] options)
    {
        RecordingAdmissionRunner runner = new();

        CommandLineRun run = CommandLineRun.Run("1.0.0", runner, ["admission", "run", .. options]);

        Assert.Equal(
            (125, "", $"Unrecognized command or argument '{misplaced}'. The command line to run comes after --.\n"),
            (run.ExitCode, run.Output, run.Error));
        Assert.Empty(runner.Runs);
    }

    [Fact]
    public void RunWithoutACommandLineFailsAndRunsNothing()
    {
        RecordingAdmissionRunner runner = new();

        CommandLineRun run = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--operation", "example.check");

        Assert.Equal(125, run.ExitCode);
        Assert.Contains("Required argument missing for command: 'run'.", run.Error, StringComparison.Ordinal);
        Assert.Empty(runner.Runs);
    }

    [Fact]
    public void AFailureTheEngineNamesIsSaidAsItIsWithTheEnginesOwnExitCode()
    {
        RecordingAdmissionRunner runner = new(failure: new EngineFailureException("The machine store example can't be used."));

        CommandLineRun run = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--operation", "example.check", "--", "tool");

        Assert.Equal((125, "", "The machine store example can't be used.\n"), (run.ExitCode, run.Output, run.Error));
    }

    // A failure the engine doesn't name is a bug, which exits with the engine's code and says where it was.
    [Fact]
    public void AnUnexpectedFailureExitsWithTheEnginesOwnCodeAndItsStackTrace()
    {
        RecordingAdmissionRunner runner = new(failure: new InvalidOperationException("example bug"));

        CommandLineRun run = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--operation", "example.check", "--", "tool");

        Assert.Equal((125, ""), (run.ExitCode, run.Output));
        Assert.StartsWith("The engine failed: System.InvalidOperationException: example bug", run.Error, StringComparison.Ordinal);
        Assert.Contains("   at ", run.Error, StringComparison.Ordinal);
    }

    [Fact]
    public void AProgramThatIsntFoundExitsWith127AndOneFoundThatCantRunWith126()
    {
        CommandLineRun missing = CommandLineRun.Run(
            "1.0.0", new RecordingAdmissionRunner(failure: new ProgramNotFoundException("The run's program, tool, is on none of the PATH's full folders.")),
            "admission", "run", "--operation", "example.check", "--", "tool");
        CommandLineRun unrunnable = CommandLineRun.Run(
            "1.0.0", new RecordingAdmissionRunner(failure: new ProgramNotRunnableException("The run's program, tool, may be run by no one.")),
            "admission", "run", "--operation", "example.check", "--", "tool");

        Assert.Equal((127, "", "The run's program, tool, is on none of the PATH's full folders.\n"), (missing.ExitCode, missing.Output, missing.Error));
        Assert.Equal((126, "", "The run's program, tool, may be run by no one.\n"), (unrunnable.ExitCode, unrunnable.Output, unrunnable.Error));
    }

    // Another command's command line it can't read takes the runner's own code.
    [Fact]
    public void AnotherCommandsUnreadableCommandLineKeepsTheRunnersCode()
    {
        CommandLineRun run = CommandLineRun.Run("1.0.0", new RecordingAdmissionRunner(), "--example");

        Assert.Equal(2, run.ExitCode);
    }
}
