using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Processes;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Machine.Tests.Processes;

public sealed class ProcessRunnerTests : IDisposable
{
    private const long Megabyte = 1024 * 1024;

    private readonly TestFolder folder = new();

    private readonly ForegroundRunSignals signals = new();

    public void Dispose() => folder.Dispose();

    [Fact]
    public async Task ARunAccountsForTheWholeTreeItStarted()
    {
        string report = folder.Combine("work.txt");

        ProcessRunSnapshot run = await new ProcessRunner(signals).RunAsync(
            new ProcessLaunch(TestProbe.Program, ["tree", report, "600", "200"]), TestContext.Current.CancellationToken);

        long[] work = [.. File.ReadAllText(report).Split(' ').Select(value => long.Parse(value, CultureInfo.InvariantCulture))];
        TimeSpan workProcessorTime = TimeSpan.FromTicks(work[0]);
        long workPeakMemory = OperatingSystem.IsWindows() ? work[1] : work[2];

        Assert.Equal(7, run.ExitCode);
        Assert.Equal(OperatingSystem.IsWindows() ? ProcessTreeAccounting.JobObject : ProcessTreeAccounting.ProcessGroup, run.Accounting);
        Assert.True(run.ProcessorTime >= workProcessorTime, $"The run took {run.ProcessorTime} of processor time, where its grandchild alone took {workProcessorTime}.");
        Assert.True(run.PeakMemory >= workPeakMemory && run.PeakMemory >= 200 * Megabyte, $"The run's peak memory read {run.PeakMemory}, where its grandchild's was {workPeakMemory}.");
        Assert.True(run.WallTime >= workProcessorTime, $"The run's wall time read {run.WallTime}, under its grandchild's processor time, {workProcessorTime}.");
    }

    // A process the run's process leaves running, as a build leaves its servers, counts in the run's usage: it keeps a
    // processor busy for a second of processor time and holds 200 MB, and runs on, unwaited for, until the run's tree
    // is ended.
    [Fact]
    public async Task ARunAccountsForAProcessItLeftRunningUnwaitedFor()
    {
        string report = folder.Combine("work.txt");

        ProcessRunSnapshot run = await new ProcessRunner(signals).RunAsync(
            new ProcessLaunch(TestProbe.Program, ["leave", report, "1000", "200"]), TestContext.Current.CancellationToken);

        TimeSpan workProcessorTime = TimeSpan.FromTicks(long.Parse(File.ReadAllText(report).Split(' ')[0], CultureInfo.InvariantCulture));
        Assert.Equal(0, run.ExitCode);
        Assert.True(run.ProcessorTime >= workProcessorTime, $"The run took {run.ProcessorTime} of processor time, where the process it left alone took {workProcessorTime}.");
        Assert.True(run.PeakMemory >= 200 * Megabyte, $"The run's peak memory read {run.PeakMemory}, where the process it left held 200 MB.");
    }

    // The run's grandchild holds 200 MB of its own and keeps a processor busy for 3 seconds of processor time.
    [Fact]
    public async Task ARunsWatchReadsWhatItsWholeTreeUsesWhileItRunsAndStopsOnceItEnds()
    {
        string report = folder.Combine("work.txt");
        List<(ProcessTreeUsageSnapshot Usage, TimeSpan At)> readings = [];
        List<string> failures = [];
        Stopwatch clock = Stopwatch.StartNew();
        ProcessUsageWatch watch = new(
            TimeSpan.FromMilliseconds(250),
            usage =>
            {
                lock (readings)
                {
                    readings.Add((usage, clock.Elapsed));
                }
            },
            failures.Add);

        ProcessRunSnapshot run = await new ProcessRunner(signals).RunAsync(
            new ProcessLaunch(TestProbe.Program, ["tree", report, "3000", "200"]), watch, TestContext.Current.CancellationToken);
        int readWhileRunning = readings.Count;
        await Task.Delay(TimeSpan.FromMilliseconds(600), TestContext.Current.CancellationToken);

        Assert.Equal(7, run.ExitCode);
        Assert.Empty(failures);
        Assert.Equal(readWhileRunning, readings.Count);
        TimeSpan previous = TimeSpan.Zero;
        double processorSeconds = 0;
        foreach ((ProcessTreeUsageSnapshot usage, TimeSpan at) in readings)
        {
            processorSeconds += usage.Processors * (at - previous).TotalSeconds;
            previous = at;
        }

        Assert.True(processorSeconds >= 2, $"The watch read {processorSeconds:0.00} processor-seconds of the tree's 3 or more, in {readings.Count} readings.");
        Assert.True(readings.Max(reading => reading.Usage.Memory) >= 150 * Megabyte, $"The watch read the tree's memory as {readings.Max(reading => reading.Usage.Memory)} at most, where it held 200 MB.");
    }

    [Fact]
    public async Task AProcessTheRunLeavesBehindEndsWithIt()
    {
        string report = folder.Combine("linger.txt");

        ProcessRunSnapshot run = await new ProcessRunner(signals).RunAsync(
            new ProcessLaunch(TestProbe.Program, ["linger", report]), TestContext.Current.CancellationToken);

        Assert.Equal(0, run.ExitCode);
        long[] child = ReadNumbers(report);
        await AssertEndedAsync(new ProcessIdentity((int)child[0], child[1]));
    }

    [Fact]
    public async Task ACancelledRunEndsItsWholeTree()
    {
        string report = folder.Combine("hang.txt");
        using CancellationTokenSource cancellation = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);

        Task<ProcessRunSnapshot> running = new ProcessRunner(signals).RunAsync(new ProcessLaunch(TestProbe.Program, ["hang", report]), cancellation.Token);
        while (!File.Exists(report))
        {
            Assert.False(running.IsCompleted, "The run ended before its tree started.");
            await Task.Delay(TimeSpan.FromMilliseconds(20), TestContext.Current.CancellationToken);
        }

        await cancellation.CancelAsync();
        _ = await Assert.ThrowsAnyAsync<OperationCanceledException>(() => running);

        long[] tree = ReadNumbers(report);
        await AssertEndedAsync(new ProcessIdentity((int)tree[0], tree[1]));
        await AssertEndedAsync(new ProcessIdentity((int)tree[2], tree[3]));
    }

    // The run's shell answers a termination as a trap does, after the command it runs ends.
    [Fact]
    public async Task ARunGetsTheFirstRequestToEndAndEndsAsItAnswersIt()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), "The console gives a run's processes its interrupt itself on Windows.");
        string answered = folder.Combine("answered.txt");
        string ready = folder.Combine("ready.txt");
        using CancellationTokenSource bounded = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        bounded.CancelAfter(TimeSpan.FromSeconds(30));

        Task<ProcessRunSnapshot> running = new ProcessRunner(signals).RunAsync(
            new ProcessLaunch("sh", ["-c", "trap 'echo answered > \"$1\"; exit 7' TERM; : > \"$2\"; while :; do sleep 0.1; done", "sh", answered, ready]),
            bounded.Token);
        await DeliverOnceReadyAsync(PosixSignal.SIGTERM, ready, running);
        ProcessRunSnapshot run = await running;

        Assert.Equal(7, run.ExitCode);
        Assert.Equal("answered", File.ReadAllText(answered).TrimEnd());
    }

    // The run outlives the first request: on Linux and macOS its shell and the commands it runs ignore an interrupt, and
    // on Windows the test's requests come from no console, so no process of the run receives them.
    [Fact]
    public async Task ASecondRequestToEndEndsARunThatOutlivesTheFirst()
    {
        string ready = folder.Combine("ready.txt");
        using CancellationTokenSource bounded = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        bounded.CancelAfter(TimeSpan.FromSeconds(30));
        ProcessLaunch launch = OperatingSystem.IsWindows()
            ? new(TestProbe.Program, ["hang", ready])
            : new("sh", ["-c", "trap '' INT; : > \"$1\"; while :; do sleep 0.1; done", "sh", ready]);

        Task<ProcessRunSnapshot> running = new ProcessRunner(signals).RunAsync(launch, bounded.Token);
        await DeliverOnceReadyAsync(PosixSignal.SIGINT, ready, running);
        Assert.True(signals.TryDeliver(PosixSignal.SIGINT), "No run took the second request.");
        ProcessRunSnapshot run = await running;

        Assert.Equal(OperatingSystem.IsWindows() ? unchecked((int)0xC000013A) : 128 + 9, run.ExitCode);
        if (OperatingSystem.IsWindows())
        {
            long[] tree = ReadNumbers(ready);
            await AssertEndedAsync(new ProcessIdentity((int)tree[0], tree[1]));
            await AssertEndedAsync(new ProcessIdentity((int)tree[2], tree[3]));
        }
    }

    [Fact]
    public async Task TheLaunchsVariablesReachTheProcessBesideTheEnginesOwn()
    {
        string report = folder.Combine("env.txt");
        string path = folder.Combine("path.txt");
        Dictionary<string, string> variables = new() { ["DEV_WORKFLOWS_EXAMPLE"] = "example value" };

        ProcessRunSnapshot run = await new ProcessRunner(signals).RunAsync(
            new ProcessLaunch(TestProbe.Program, ["env", report, "DEV_WORKFLOWS_EXAMPLE"]) { Environment = variables },
            TestContext.Current.CancellationToken);
        _ = await new ProcessRunner(signals).RunAsync(new ProcessLaunch(TestProbe.Program, ["env", path, "PATH"]), TestContext.Current.CancellationToken);

        Assert.Equal(0, run.ExitCode);
        Assert.Equal("example value", File.ReadAllText(report));
        Assert.Equal(Environment.GetEnvironmentVariable("PATH"), File.ReadAllText(path));
    }

    // A process stops on a stop signal, or on a terminal its group doesn't hold, and no one would continue it.
    [Fact]
    public async Task AProcessThatStopsFailsTheRunRatherThanHangIt()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), "Windows' processes don't stop.");
        using CancellationTokenSource bounded = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        bounded.CancelAfter(TimeSpan.FromSeconds(30));

        EngineFailureException failure = await Assert.ThrowsAsync<EngineFailureException>(
            () => new ProcessRunner(signals).RunAsync(new ProcessLaunch("sh", ["-c", "kill -STOP $$"]), bounded.Token));

        Assert.Contains("stopped on signal", failure.Message, StringComparison.Ordinal);
    }

    // A parent that ignores SIGCHLD leaves the engine ignoring it, so the system reaps the run's process itself.
    [Fact]
    public async Task ARunWhoseStatusAnotherReaperTookIsAFailureThatSaysSo()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), "Windows has no SIGCHLD.");
        string report = folder.Combine("run.txt");
        using Process probe = Process.Start(TestProbe.Program, ["run", report, "ignoring-children", "sh", "-c", "exit 3"]);
        await probe.WaitForExitAsync(TestContext.Current.CancellationToken);

        Assert.StartsWith("failed The run's process", File.ReadAllText(report), StringComparison.Ordinal);
        Assert.Contains("was reaped by another, which took its exit status", File.ReadAllText(report), StringComparison.Ordinal);
    }

    // A run in a terminal's foreground job reads the terminal as the job does, whether it reads it on its standard input
    // or, with its standard input elsewhere, as /dev/tty. script gives the run a terminal whose foreground job the
    // engine leads, through the exec of the shell it starts, and passes it the line a shell pipes to it once the run says
    // it's reading: util-linux's on Linux, and BSD's on macOS. The pipe stays open until the run ends, since BSD script
    // ends the terminal's session once its input ends, which can come before the run reads.
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task ARunInTheTerminalsForegroundReadsTheTerminal(bool inputElsewhere)
    {
        Assert.SkipUnless(OperatingSystem.IsLinux() || OperatingSystem.IsMacOS(), "script gives the run a terminal of its own on Linux and macOS.");
        Assert.SkipUnless(File.Exists("/usr/bin/script"), "script isn't installed.");
        string report = folder.Combine("run.txt");
        string read = folder.Combine("read.txt");
        string ready = folder.Combine("ready.txt");
        string reading = inputElsewhere ? "read line < /dev/tty" : "read line";
        string command = $"exec '{TestProbe.Program}' run '{report}' reaping sh -c ': > \"$2\"; {reading}; echo \"$line\" > \"$1\"' sh '{read}' '{ready}'"
            + (inputElsewhere ? " < /dev/null" : "");
        string scripted = OperatingSystem.IsMacOS() ? "/usr/bin/script -q /dev/null /bin/sh -c \"$1\"" : "/usr/bin/script -qec \"$1\" /dev/null";
        ProcessStartInfo start = new(
            "/bin/sh",
            [
                "-c",
                $"{{ while [ ! -f \"$2\" ]; do sleep 0.05; done; echo 'example line'; while [ ! -f \"$3\" ]; do sleep 0.05; done; }} | {scripted}",
                "sh",
                command,
                ready,
                report,
            ])
        {
            RedirectStandardOutput = true,
        };
        using Process terminal = Process.Start(start)!;
        Task<string> output = terminal.StandardOutput.ReadToEndAsync(TestContext.Current.CancellationToken);

        using CancellationTokenSource bounded = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        bounded.CancelAfter(TimeSpan.FromSeconds(30));
        try
        {
            await terminal.WaitForExitAsync(bounded.Token);
        }
        catch (OperationCanceledException)
        {
            terminal.Kill(entireProcessTree: true);
            Assert.Fail($"The run in the terminal still ran after 30 s: {(File.Exists(report) ? File.ReadAllText(report) : "no report")}");
        }

        Assert.Equal("exit 0", File.ReadAllText(report));
        Assert.Equal("example line", File.ReadAllText(read).TrimEnd());
        _ = await output;
    }

    // A run takes the terminal's foreground only where the engine leads the job that holds it, so engines that share
    // one job, as a script or make starts them, leave it to the job rather than take it from each other. script gives
    // the engine a terminal whose foreground job is the shell it starts: the shell's exec makes the engine lead it, and
    // a command after the engine keeps the shell leading it. The run writes its group and the terminal's foreground
    // group, and the pipe into script stays open until the run ends, as BSD script needs.
    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task ARunTakesTheTerminalOnlyWhereTheEngineLeadsTheForegroundJob(bool engineLeads)
    {
        Assert.SkipUnless(OperatingSystem.IsLinux() || OperatingSystem.IsMacOS(), "script gives the run a terminal of its own on Linux and macOS.");
        Assert.SkipUnless(File.Exists("/usr/bin/script"), "script isn't installed.");
        string report = folder.Combine("run.txt");
        string groups = folder.Combine("groups.txt");
        string engine = $"'{TestProbe.Program}' run '{report}' reaping sh -c 'ps -o pgid= -o tpgid= -p $$ > \"$1\"' sh '{groups}'";
        string command = engineLeads ? $"exec {engine}" : $"{engine}; :";
        string scripted = OperatingSystem.IsMacOS() ? "/usr/bin/script -q /dev/null /bin/sh -c \"$1\"" : "/usr/bin/script -qec \"$1\" /dev/null";
        ProcessStartInfo start = new(
            "/bin/sh",
            ["-c", $"{{ while [ ! -f \"$2\" ]; do sleep 0.05; done; }} | {scripted}", "sh", command, report])
        {
            RedirectStandardOutput = true,
        };
        using Process terminal = Process.Start(start)!;
        Task<string> output = terminal.StandardOutput.ReadToEndAsync(TestContext.Current.CancellationToken);

        using CancellationTokenSource bounded = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        bounded.CancelAfter(TimeSpan.FromSeconds(30));
        try
        {
            await terminal.WaitForExitAsync(bounded.Token);
        }
        catch (OperationCanceledException)
        {
            terminal.Kill(entireProcessTree: true);
            Assert.Fail($"The run in the terminal still ran after 30 s: {(File.Exists(report) ? File.ReadAllText(report) : "no report")}");
        }

        Assert.Equal("exit 0", File.ReadAllText(report));
        string[] written = File.ReadAllText(groups).Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        Assert.Equal(2, written.Length);
        if (engineLeads)
        {
            Assert.Equal(written[0], written[1]);
        }
        else
        {
            Assert.NotEqual(written[0], written[1]);
        }

        _ = await output;
    }

    // A file that holds no program the system runs, though it's named or marked as one.
    [Fact]
    public async Task AProgramTheSystemCantRunIsFoundAndNotRunnable()
    {
        string program = folder.Combine(OperatingSystem.IsWindows() ? "example.exe" : "example");
        File.WriteAllText(program, "no program the system runs");
        if (!OperatingSystem.IsWindows())
        {
            File.SetUnixFileMode(program, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        }

        _ = await Assert.ThrowsAsync<ProgramNotRunnableException>(
            () => new ProcessRunner(signals).RunAsync(new ProcessLaunch(program, []), TestContext.Current.CancellationToken));
    }

    // A process a console starts has Windows' default error mode, under which a file Windows can't run raises a dialog
    // that holds its start until someone answers it. The run fails at once instead, and 30 s ends a start held so.
    [Fact]
    public async Task AProgramTheSystemCantRunFailsAtOnceWhereWindowsWouldAskAboutIt()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "Windows alone asks about a program it can't run.");
        string program = folder.Combine("example.exe");
        File.WriteAllText(program, "no program the system runs");
        string report = folder.Combine("run.txt");
        using CancellationTokenSource bounded = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        bounded.CancelAfter(TimeSpan.FromSeconds(30));

        using Process probe = Process.Start(TestProbe.Program, ["run", report, "default-error-mode", program]);
        try
        {
            await probe.WaitForExitAsync(bounded.Token);
        }
        catch (OperationCanceledException) when (!TestContext.Current.CancellationToken.IsCancellationRequested)
        {
            probe.Kill();
            Assert.Fail("The run's start was still held after 30 s, as Windows' dialog for a program it can't run holds it.");
        }

        Assert.StartsWith("failed The run's process couldn't start", File.ReadAllText(report), StringComparison.Ordinal);
    }

    [Fact]
    public async Task AProgramNoOneMayRunIsFoundAndNotRunnable()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), "Windows has no execute bit.");
        string program = folder.Combine("example");
        File.WriteAllText(program, "#!/bin/sh\nexit 0\n");
        Assert.SkipUnless(TestFileMode.TrySet(program, UnixFileMode.UserRead | UnixFileMode.UserWrite), "The file system keeps no mode bits.");

        _ = await Assert.ThrowsAsync<ProgramNotRunnableException>(
            () => new ProcessRunner(signals).RunAsync(new ProcessLaunch(program, []), TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task ABatchFileRunsWithEachArgumentAsItWas()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "Batch files run on Windows alone.");
        string batch = folder.Combine("example.cmd");
        string report = folder.Combine("batch.txt");
        File.WriteAllText(batch, "@echo off\r\n(echo %~1)>\"%~2\"\r\nexit /b 4\r\n");

        ProcessRunSnapshot run = await new ProcessRunner(signals).RunAsync(
            new ProcessLaunch(batch, ["with space", report]), TestContext.Current.CancellationToken);

        Assert.Equal(4, run.ExitCode);
        Assert.Equal("with space", File.ReadAllText(report).TrimEnd());
    }

    [Theory]
    [InlineData("example&echo injected>injected.txt")]
    [InlineData("%PATH%")]
    [InlineData("example\"&\"echo")]
    public async Task ABatchFileArgumentThatCmdWouldReadAsItsOwnSyntaxIsRefusedAndNothingRuns(string argument)
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "Batch files run on Windows alone.");
        string batch = folder.Combine("example.cmd");
        string report = folder.Combine("batch.txt");
        File.WriteAllText(batch, "@echo off\r\n(echo ran)>\"" + report + "\"\r\n");

        ProgramNotRunnableException refusal = await Assert.ThrowsAsync<ProgramNotRunnableException>(
            () => new ProcessRunner(signals).RunAsync(new ProcessLaunch(batch, [argument]), TestContext.Current.CancellationToken));

        Assert.Contains("a character cmd.exe reads as its own syntax", refusal.Message, StringComparison.Ordinal);
        Assert.False(File.Exists(report), "The batch file ran.");
    }

    // Finding a program refuses what a run of it would refuse before any process starts: a batch file's argument cmd.exe
    // reads as its own syntax, and a file PATHEXT reaches that is neither a program nor a batch file.
    [Theory]
    [InlineData("example.cmd", "a&b")]
    [InlineData("example.vbs", "a")]
    public void FindingAProgramRefusesWhatItsRunWouldBeforeAnyProcessStarts(string name, string argument)
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "Batch files and PATHEXT are Windows'.");
        string report = folder.Combine("ran.txt");
        File.WriteAllText(folder.Combine(name), "@echo off\r\n(echo ran)>\"" + report + "\"\r\n");
        ProcessLaunch launch = new("example", [argument]) { Environment = new Dictionary<string, string> { ["PATH"] = folder.Path, ["PATHEXT"] = Path.GetExtension(name) } };

        _ = Assert.Throws<ProgramNotRunnableException>(() => new ProcessRunner(signals).FindProgram(launch));

        Assert.False(File.Exists(report), "The program ran.");
    }

    [Fact]
    public async Task EachArgumentReachesTheProcessAsItWas()
    {
        string report = folder.Combine("echo.txt");
        string[] arguments = ["plain", "with space", "with \"quotes\"", @"trailing\", @"trailing space\ ", @"\\server\share", "", "tab\there"];

        ProcessRunSnapshot run = await new ProcessRunner(signals).RunAsync(
            new ProcessLaunch(TestProbe.Program, ["echo", report, .. arguments]), TestContext.Current.CancellationToken);

        Assert.Equal(0, run.ExitCode);
        Assert.Equal(arguments, File.ReadAllLines(report));
    }

    // Ends the process where it still runs after a while, so the test leaves nothing behind, and fails then. A process
    // whose ID now names another, started since, ended.
    private static async Task AssertEndedAsync(ProcessIdentity expected)
    {
        Process found;
        try
        {
            found = Process.GetProcessById(expected.ProcessId);
        }
        catch (ArgumentException)
        {
            return;
        }

        using (found)
        {
            bool same;
            try
            {
                same = found.StartTime.ToUniversalTime().Ticks == expected.StartTime;
            }
            catch (Exception exception) when (exception is InvalidOperationException or Win32Exception)
            {
                // The process ended after it was found: on Linux and macOS its start time can't be read then.
                return;
            }

            if (!same)
            {
                return;
            }

            using CancellationTokenSource ended = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
            ended.CancelAfter(TimeSpan.FromSeconds(10));
            try
            {
                await found.WaitForExitAsync(ended.Token);
            }
            catch (OperationCanceledException)
            {
                found.Kill();
                Assert.Fail($"The run's process {expected} still ran 10 s after the run ended.");
            }
        }
    }

    // Gives the run the signal once it says it's ready and its route takes the signal.
    private async Task DeliverOnceReadyAsync(PosixSignal signal, string ready, Task<ProcessRunSnapshot> running)
    {
        while (!File.Exists(ready) || !signals.TryDeliver(signal))
        {
            if (running.IsCompleted)
            {
                ProcessRunSnapshot early = await running;
                Assert.Fail($"The run ended with {early.ExitCode} before it took the request to end.");
            }

            await Task.Delay(TimeSpan.FromMilliseconds(20), TestContext.Current.CancellationToken);
        }
    }

    private static long[] ReadNumbers(string report) =>
        [.. File.ReadAllText(report).Split(' ').Select(value => long.Parse(value, CultureInfo.InvariantCulture))];

    [Fact]
    public async Task AProgramThatCannotStartIsNamed()
    {
        string missing = folder.Combine("missing-program");

        ProgramNotFoundException refusal = await Assert.ThrowsAsync<ProgramNotFoundException>(
            () => new ProcessRunner(signals).RunAsync(new ProcessLaunch(missing, []), TestContext.Current.CancellationToken));

        Assert.Contains(missing, refusal.Message, StringComparison.Ordinal);
        _ = await Assert.ThrowsAsync<ProgramNotFoundException>(
            () => new ProcessRunner(signals).RunAsync(new ProcessLaunch($"example-{Guid.NewGuid():N}", []), TestContext.Current.CancellationToken));
    }
}
