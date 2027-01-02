using System.Diagnostics;
using System.Globalization;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Tests;

// Each run is marked as nested in a heavy run, as a run in a gate is, so none waits on the machine's own load, which the
// tests don't pin. A holder beside it stands for the heavy run it's nested in.
public sealed class AdmissionRunTests : IDisposable
{
    private const string NestingMark = "DEV_WORKFLOWS_HEAVY_RUN";

    private readonly TestFolder folder = new();

    private string DatabasePath => folder.Combine("machine.db");

    public void Dispose() => folder.Dispose();

    [Fact]
    public async Task AdmissionRunRunsTheCommandLineAndExitsWithItsCodeTwiceOverOneMachineStore()
    {
        string report = folder.Combine("work.txt");

        for (int run = 0; run < 2; run++)
        {
            File.Delete(report);
            (int exitCode, string error) = await RunProgramAsync(
                "1", "admission", "run", "--project", "example", "--operation", "example.work", "--", TestProbe.Program, "work", report, "50", "8");

            Assert.Equal((7, ""), (exitCode, error));
            Assert.True(File.Exists(report), $"Run {run + 1} didn't run the probe: {error}");
        }

        Assert.True(File.Exists(DatabasePath), "The runs kept no machine store.");
    }

    [Fact]
    public async Task ARunNestedInARunHoldingTheWholeMachineStartsAtOnce()
    {
        string report = folder.Combine("work.txt");
        using Process holder = Process.Start(new ProcessStartInfo(
            TestProbe.Program,
            ["hold", DatabasePath, "example", "example.outer", (2 * Environment.ProcessorCount).ToString(CultureInfo.InvariantCulture)])
        {
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
        })!;

        try
        {
            Assert.Equal("held", await holder.StandardOutput.ReadLineAsync(TestContext.Current.CancellationToken));

            (int exitCode, string error) = await RunProgramAsync(
                "1", "admission", "run", "--project", "example", "--operation", "example.inner", "--", TestProbe.Program, "work", report, "50", "8");

            Assert.Equal((7, ""), (exitCode, error));
        }
        finally
        {
            holder.StandardInput.Close();
            await holder.WaitForExitAsync(TestContext.Current.CancellationToken);
        }
    }

    [Fact]
    public async Task ARunsProcessesAreMarkedAsNestedInIt()
    {
        string report = folder.Combine("env.txt");

        (int exitCode, string error) = await RunProgramAsync(
            "example", "admission", "run", "--project", "example", "--operation", "example.env", "--", TestProbe.Program, "env", report, NestingMark);

        Assert.Equal((0, ""), (exitCode, error));
        Assert.Equal("1", File.ReadAllText(report));
    }

    [Fact]
    public async Task ARelativeMachineStoreFailsOnlyTheCommandsThatUseItSayingWhy()
    {
        (int versionExitCode, string versionError) = await RunProgramAsync(null, ["--version"], "machine.db");
        (int exitCode, string error) = await RunProgramAsync(
            null, ["admission", "run", "--operation", "example.work", "--", TestProbe.Program, "exit", folder.Combine("exit.txt"), "0"], "machine.db");

        Assert.Equal((0, ""), (versionExitCode, versionError));
        Assert.Equal(125, exitCode);
        Assert.StartsWith("The machine store's path, 'machine.db', isn't a full path", error, StringComparison.Ordinal);
        Assert.DoesNotContain("   at ", error, StringComparison.Ordinal);
    }

    // As env does, admission run exits with 127 where its program isn't found, and 126 where it's found and can't run.
    [Fact]
    public async Task ARunWhoseProgramIsntFoundOrCantRunExitsAsEnvDoes()
    {
        string unrunnable = folder.Combine(OperatingSystem.IsWindows() ? "example.exe" : "example");
        File.WriteAllText(unrunnable, "no program the system runs");

        (int missingExitCode, string missingError) = await RunProgramAsync(
            "1", "admission", "run", "--project", "example", "--operation", "example.missing", "--", folder.Combine("missing"));
        (int unrunnableExitCode, string unrunnableError) = await RunProgramAsync(
            "1", "admission", "run", "--project", "example", "--operation", "example.unrunnable", "--", unrunnable);

        Assert.Equal(127, missingExitCode);
        Assert.StartsWith("The run's program, ", missingError, StringComparison.Ordinal);
        Assert.Equal(126, unrunnableExitCode);
        Assert.Contains(unrunnable, unrunnableError, StringComparison.Ordinal);
    }

    // A program the engine refuses before it starts any process, a batch file with an argument cmd.exe reads as its own
    // syntax on Windows and a file no one may run elsewhere, exits with 126 beside a machine held full, rather than wait
    // for room: the run isn't nested, so it would wait.
    [Fact]
    public async Task AProgramRefusedBeforeAnyProcessStartsExitsWith126BesideAFullMachine()
    {
        string program = folder.Combine(OperatingSystem.IsWindows() ? "example.cmd" : "example");
        File.WriteAllText(program, OperatingSystem.IsWindows() ? "@exit /b 0\r\n" : "#!/bin/sh\nexit 0\n");
        Assert.SkipUnless(
            OperatingSystem.IsWindows() || TestFileMode.TrySet(program, UnixFileMode.UserRead | UnixFileMode.UserWrite), "The file system keeps no mode bits.");
        using Process holder = Process.Start(new ProcessStartInfo(
            TestProbe.Program,
            ["hold", DatabasePath, "example", "example.outer", (2 * Environment.ProcessorCount).ToString(CultureInfo.InvariantCulture)])
        {
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
        })!;

        try
        {
            Assert.Equal("held", await holder.StandardOutput.ReadLineAsync(TestContext.Current.CancellationToken));

            (int exitCode, string error) = await RunProgramAsync(
                null, ["admission", "run", "--project", "example", "--operation", "example.refused", "--", program, "a&b"], DatabasePath);

            Assert.Equal(126, exitCode);
            Assert.Contains(program, error, StringComparison.Ordinal);
        }
        finally
        {
            holder.StandardInput.Close();
            await holder.WaitForExitAsync(TestContext.Current.CancellationToken);
        }
    }

    private Task<(int ExitCode, string Error)> RunProgramAsync(string nestingMark, params string[] arguments) =>
        RunProgramAsync(nestingMark, arguments, DatabasePath);

    // Runs the built program with the nesting mark given, or none, and fails where it runs on for a minute, which a run
    // waiting on its ancestor's room would.
    private static async Task<(int ExitCode, string Error)> RunProgramAsync(string? nestingMark, string[] arguments, string machineStore)
    {
        string program = Path.Combine(AppContext.BaseDirectory, OperatingSystem.IsWindows() ? "dev-workflows.exe" : "dev-workflows");
        ProcessStartInfo start = new(program, arguments) { RedirectStandardOutput = true, RedirectStandardError = true };
        start.Environment["DEV_WORKFLOWS_MACHINE_STORE"] = machineStore;
        if (nestingMark is null)
        {
            _ = start.Environment.Remove(NestingMark);
        }
        else
        {
            start.Environment[NestingMark] = nestingMark;
        }

        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{program} didn't start.");
        Task<string> output = process.StandardOutput.ReadToEndAsync(TestContext.Current.CancellationToken);
        Task<string> error = process.StandardError.ReadToEndAsync(TestContext.Current.CancellationToken);

        using CancellationTokenSource ended = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        ended.CancelAfter(TimeSpan.FromMinutes(1));
        try
        {
            await process.WaitForExitAsync(ended.Token);
        }
        catch (OperationCanceledException) when (!TestContext.Current.CancellationToken.IsCancellationRequested)
        {
            process.Kill(entireProcessTree: true);
            Assert.Fail($"The run still ran after a minute: {await error}");
        }

        _ = await output;
        return (process.ExitCode, (await error).ReplaceLineEndings("\n"));
    }
}
