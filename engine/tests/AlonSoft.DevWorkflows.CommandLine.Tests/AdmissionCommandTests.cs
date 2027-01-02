using AlonSoft.DevWorkflows.CommandLine.Tests.Support;
using AlonSoft.DevWorkflows.Core.Features.Admission;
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
        (OperationKey key, ProcessLaunch launch) = Assert.Single(runner.Runs);
        Assert.Equal(new OperationKey("example", "example.check", "ci"), key);
        Assert.Equal("tool", launch.FileName);
        Assert.Equal(["--flag", "with space"], launch.Arguments);
    }

    [Fact]
    public void RunMeasuresTheCommandLineItselfInTheCurrentFolderWhereItNamesNoOperation()
    {
        RecordingAdmissionRunner runner = new();

        _ = CommandLineRun.Run("1.0.0", runner, "admission", "run", "--", "tool", "--flag");

        Assert.Equal(new OperationKey(Environment.CurrentDirectory, "tool --flag", ""), Assert.Single(runner.Runs).Key);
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
}
