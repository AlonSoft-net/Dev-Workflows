using System.Diagnostics;
using System.Globalization;
using System.Text;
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

    // The engine gives the run in its foreground a termination it receives, as a shell gives it to its job, and exits
    // with the code the run ends with once the run's shell has answered it. The shell's own errors go nowhere, since it
    // says that its command ended on the signal.
    [Fact]
    public async Task ARequestToEndTheEngineWhileItsRunRunsGoesToTheRunWhoseCodeItExitsWith()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), "kill asks the engine to end on Linux and macOS.");
        string answered = folder.Combine("answered.txt");
        string ready = folder.Combine("ready.txt");

        (int exitCode, string error) = await TerminateProgramAsync(
            "1",
            [
                "admission", "run", "--project", "example", "--operation", "example.answering", "--",
                "sh", "-c", "exec 2> /dev/null; trap 'echo answered > \"$1\"; exit 7' TERM; : > \"$2\"; while :; do sleep 0.1; done", "sh", answered, ready,
            ],
            async (program, limit) =>
            {
                while (!File.Exists(ready))
                {
                    if (program.HasExited)
                    {
                        Assert.Fail($"The engine exited with {program.ExitCode} before its run started: {await program.StandardError.ReadToEndAsync(limit)}");
                    }

                    await Task.Delay(20, limit);
                }

                return "";
            });

        Assert.Equal((7, ""), (exitCode, error));
        Assert.Equal("answered", File.ReadAllText(answered).TrimEnd());
    }

    // An interrupt the engine receives while its run runs goes to the run, whose code the engine exits with, and a later
    // one ends the run: with the kill's 137 on Linux and macOS, and with the code of a process an interrupt ended on
    // Windows. The engine has a console of its own, which gives its run the interrupt on Windows, and a probe gives the
    // engine each interrupt after the first once the run has taken the one before it. On Windows, a probe starts the
    // engine in that console with its interrupts enabled, since a process inherits them disabled from a parent that
    // disabled them.
    [Theory]
    [InlineData(1)]
    [InlineData(2)]
    public async Task AnInterruptWhileTheEnginesRunRunsGoesToTheRunAndALaterOneEndsIt(int interrupts)
    {
        string taken = folder.Combine("taken.txt");
        string ready = folder.Combine("ready.txt");
        string sent = folder.Combine("sent.txt");
        ProcessStartInfo start = CreateStart(
            "1",
            [
                "admission", "run", "--project", "example", "--operation", "example.interrupted", "--",
                TestProbe.Program, "interruptible", taken, ready, interrupts == 1 ? "answer" : "take",
            ],
            DatabasePath);
        if (OperatingSystem.IsWindows())
        {
            start.ArgumentList.Insert(0, start.FileName);
            start.ArgumentList.Insert(0, folder.Combine("console.txt"));
            start.ArgumentList.Insert(0, "console");
            start.FileName = TestProbe.Program;
        }

        start.CreateNoWindow = true;
        using Process program = Process.Start(start) ?? throw new InvalidOperationException($"{start.FileName} didn't start.");
        Task<string> output = program.StandardOutput.ReadToEndAsync(TestContext.Current.CancellationToken);
        Task<string> error = program.StandardError.ReadToEndAsync(TestContext.Current.CancellationToken);

        using CancellationTokenSource limit = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        limit.CancelAfter(TimeSpan.FromMinutes(1));
        Process? sender = null;
        try
        {
            while (!File.Exists(ready))
            {
                if (program.HasExited)
                {
                    Assert.Fail($"The engine exited with {program.ExitCode} before its run started: {await error}");
                }

                await Task.Delay(20, limit.Token);
            }

            sender = Process.Start(
                TestProbe.Program,
                ["interrupt", sent, program.Id.ToString(CultureInfo.InvariantCulture), interrupts.ToString(CultureInfo.InvariantCulture), taken]);
            await sender.WaitForExitAsync(limit.Token);
            await program.WaitForExitAsync(limit.Token);
        }
        catch (OperationCanceledException) when (!TestContext.Current.CancellationToken.IsCancellationRequested)
        {
            Assert.Fail($"The run still ran after a minute: {(File.Exists(sent) ? File.ReadAllText(sent) : "nothing sent")}");
        }
        finally
        {
            if (sender is { HasExited: false })
            {
                sender.Kill();
            }

            sender?.Dispose();
            if (!program.HasExited)
            {
                program.Kill(entireProcessTree: true);
            }
        }

        _ = await output;
        Assert.Equal($"sent {interrupts}", File.ReadAllText(sent));
        Assert.Equal("", (await error).ReplaceLineEndings("\n"));
        if (interrupts == 1)
        {
            Assert.Equal(7, program.ExitCode);
            Assert.Equal("interrupt\nanswered\n", File.ReadAllText(taken));
        }
        else
        {
            Assert.Equal(OperatingSystem.IsWindows() ? unchecked((int)0xC000013A) : 137, program.ExitCode);
            Assert.StartsWith("interrupt\n", File.ReadAllText(taken), StringComparison.Ordinal);
        }
    }

    // No run is in the foreground while the engine waits for room, so a termination cancels the command.
    [Fact]
    public async Task ARequestToEndTheEngineWhileItsRunWaitsForRoomCancelsIt()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), "kill asks the engine to end on Linux and macOS.");
        string ran = folder.Combine("ran.txt");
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

            (int exitCode, string error) = await TerminateProgramAsync(
                null,
                ["admission", "run", "--project", "example", "--operation", "example.waiting", "--", "sh", "-c", ": > \"$1\"", "sh", ran],
                async (program, limit) =>
                {
                    StringBuilder said = new();
                    while (await program.StandardError.ReadLineAsync(limit) is { } line)
                    {
                        _ = said.Append(line).Append('\n');
                        if (line.StartsWith("The machine is short, so this run waits for room", StringComparison.Ordinal))
                        {
                            return said.ToString();
                        }
                    }

                    Assert.Fail($"The engine exited with {program.ExitCode} before its run waited for room: {said}");
                    return "";
                });

            Assert.Equal(130, exitCode);
            Assert.EndsWith("\nThe run was cancelled.\n", error, StringComparison.Ordinal);
            Assert.False(File.Exists(ran), "The run's program ran.");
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
        ProcessStartInfo start = CreateStart(nestingMark, arguments, machineStore);
        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{start.FileName} didn't start.");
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

    // Runs the built program as RunProgramAsync does until the wait given says it's ready, with what it wrote to its
    // standard error meanwhile, then asks it to end with a termination, and fails where it runs on for a minute.
    private async Task<(int ExitCode, string Error)> TerminateProgramAsync(
        string? nestingMark, string[] arguments, Func<Process, CancellationToken, Task<string>> ready)
    {
        ProcessStartInfo start = CreateStart(nestingMark, arguments, DatabasePath);
        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{start.FileName} didn't start.");
        Task<string> output = process.StandardOutput.ReadToEndAsync(TestContext.Current.CancellationToken);

        using CancellationTokenSource limit = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        limit.CancelAfter(TimeSpan.FromMinutes(1));
        try
        {
            string before = await ready(process, limit.Token);
            using Process terminate = Process.Start("kill", ["-TERM", process.Id.ToString(CultureInfo.InvariantCulture)]);
            await terminate.WaitForExitAsync(limit.Token);
            string after = await process.StandardError.ReadToEndAsync(limit.Token);
            await process.WaitForExitAsync(limit.Token);
            _ = await output;
            return (process.ExitCode, (before + after).ReplaceLineEndings("\n"));
        }
        catch (OperationCanceledException) when (!TestContext.Current.CancellationToken.IsCancellationRequested)
        {
            Assert.Fail("The run still ran after a minute.");
            throw;
        }
        finally
        {
            if (!process.HasExited)
            {
                process.Kill(entireProcessTree: true);
            }
        }
    }

    // The built program's start, with the machine store given and the nesting mark given, or none.
    private static ProcessStartInfo CreateStart(string? nestingMark, string[] arguments, string machineStore)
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

        return start;
    }
}
