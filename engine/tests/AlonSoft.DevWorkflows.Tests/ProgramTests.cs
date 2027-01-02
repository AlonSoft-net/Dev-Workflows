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

    [Fact]
    public async Task DocumentsCheckNamesEachBrokenLinkOfARepositoryAndFails()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n[guide](docs/guide.md#using-it) [missing](docs/missing.md)\n")
            .Write("docs/guide.md", "# Guide\n\n## Using it\n\n[back](../README.md#no-such)\n")
            .Write("node_modules/package/notes.md", "[elsewhere](nothing.md)\n");
        repository.Commit("documents");

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder, "--json");

        Assert.Equal((1, ""), (exitCode, error));
        using JsonDocument contract = JsonDocument.Parse(output);
        JsonElement result = contract.RootElement;
        Assert.Equal((1, false, 2, 3), (result.GetProperty("schemaVersion").GetInt32(), result.GetProperty("passed").GetBoolean(), result.GetProperty("documents").GetInt32(), result.GetProperty("links").GetInt32()));
        Assert.Equal(
            ["README.md:3 links to docs/missing.md, and docs/missing.md doesn't exist", "docs/guide.md:5 links to ../README.md#no-such, and its document doesn't have a heading or id #no-such"],
            result.GetProperty("problems").EnumerateArray().Select(problem => problem.GetProperty("message").GetString()));
    }

    [Fact]
    public async Task DocumentsCheckRefusesARootThatDoesntExist()
    {
        string root = Path.Combine(AppContext.BaseDirectory, "repositories", "missing-" + Guid.NewGuid().ToString("N"));

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", root);

        Assert.Equal((1, "", $"The root {root} isn't a folder that exists.\n"), (exitCode, output, error));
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
