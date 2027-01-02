using System.Diagnostics;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Tests;

public sealed class AdmissionRunTests : IDisposable
{
    private readonly TestFolder folder = new();

    public void Dispose() => folder.Dispose();

    // The run waits for the machine's own room, as any run does, so it waits while the machine is short.
    [Fact]
    public async Task AdmissionRunRunsTheCommandLineAndExitsWithItsCodeTwiceOverOneMachineStore()
    {
        string report = folder.Combine("work.txt");

        for (int run = 0; run < 2; run++)
        {
            File.Delete(report);
            (int exitCode, string error) = await RunProgramAsync(
                "admission", "run", "--project", "example", "--operation", "example.work", "--", TestProbe.Program, "work", report, "50", "8");

            Assert.Equal(7, exitCode);
            Assert.DoesNotContain("can't", error, StringComparison.Ordinal);
            Assert.True(File.Exists(report), $"Run {run + 1} didn't run the probe: {error}");
        }

        Assert.True(File.Exists(folder.Combine("machine.db")), "The runs kept no machine store.");
    }

    private async Task<(int ExitCode, string Error)> RunProgramAsync(params string[] arguments)
    {
        string program = Path.Combine(AppContext.BaseDirectory, OperatingSystem.IsWindows() ? "dev-workflows.exe" : "dev-workflows");
        ProcessStartInfo start = new(program, arguments) { RedirectStandardError = true };
        start.Environment["DEV_WORKFLOWS_MACHINE_STORE"] = folder.Combine("machine.db");
        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{program} didn't start.");
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        Task<string> error = process.StandardError.ReadToEndAsync(cancellation);
        await process.WaitForExitAsync(cancellation);

        return (process.ExitCode, await error);
    }
}
