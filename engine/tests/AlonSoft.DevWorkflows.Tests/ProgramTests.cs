using System.Diagnostics;
using System.Text.Json;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Tests;

public sealed class ProgramTests
{
    [Fact]
    public async Task VersionGivesTheRepositoryVersion()
    {
        (int exitCode, string output, string error) = await RunProgramAsync("--version");

        Assert.Equal((0, TestRepository.Version + "\n", ""), (exitCode, output, error));
    }

    [Fact]
    public async Task VersionWithJsonGivesItsContract()
    {
        (int exitCode, string output, string error) = await RunProgramAsync("--version", "--json");

        Assert.Equal((0, ""), (exitCode, error));
        using JsonDocument contract = JsonDocument.Parse(output);
        Assert.Equal(1, contract.RootElement.GetProperty("schemaVersion").GetInt32());
        Assert.Equal(TestRepository.Version, contract.RootElement.GetProperty("version").GetString());
    }

    // Runs the built program, as a session runs it, and waits for it to end.
    private static async Task<(int ExitCode, string Output, string Error)> RunProgramAsync(params string[] arguments)
    {
        string program = Path.Combine(AppContext.BaseDirectory, OperatingSystem.IsWindows() ? "dev-workflows.exe" : "dev-workflows");
        Assert.True(File.Exists(program), $"The built program isn't at {program}.");

        ProcessStartInfo start = new(program, arguments) { RedirectStandardOutput = true, RedirectStandardError = true };
        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{program} didn't start.");
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        Task<string> output = process.StandardOutput.ReadToEndAsync(cancellation);
        Task<string> error = process.StandardError.ReadToEndAsync(cancellation);
        await process.WaitForExitAsync(cancellation);

        return (process.ExitCode, (await output).ReplaceLineEndings("\n"), (await error).ReplaceLineEndings("\n"));
    }
}
