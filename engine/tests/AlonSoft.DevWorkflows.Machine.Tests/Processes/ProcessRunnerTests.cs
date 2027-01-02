using System.Diagnostics;
using System.Globalization;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Processes;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Machine.Tests.Processes;

// The children's usage a run reads on Linux and macOS is the test process's, so no other test here runs a process beside
// these, which run one at a time.
[Collection(nameof(ProcessRunnerTests))]
public sealed class ProcessRunnerTests : IDisposable
{
    private const long Megabyte = 1024 * 1024;

    private readonly TestFolder folder = new();

    public void Dispose() => folder.Dispose();

    [Fact]
    public async Task ARunAccountsForTheWholeTreeItStarted()
    {
        string report = folder.Combine("work.txt");

        ProcessRunSnapshot run = await new ProcessRunner().RunAsync(
            new ProcessLaunch(TestProbe.Program, ["tree", report, "600", "200"]), TestContext.Current.CancellationToken);

        long[] work = [.. File.ReadAllText(report).Split(' ').Select(value => long.Parse(value, CultureInfo.InvariantCulture))];
        TimeSpan workProcessorTime = TimeSpan.FromTicks(work[0]);
        long workPeakMemory = OperatingSystem.IsWindows() ? work[1] : work[2];

        Assert.Equal(7, run.ExitCode);
        Assert.Equal(OperatingSystem.IsWindows() ? ProcessTreeAccounting.JobObject : ProcessTreeAccounting.ChildrenUsage, run.Accounting);
        Assert.True(run.ProcessorTime >= workProcessorTime, $"The run took {run.ProcessorTime} of processor time, where its grandchild alone took {workProcessorTime}.");
        Assert.True(run.PeakMemory >= workPeakMemory && run.PeakMemory >= 200 * Megabyte, $"The run's peak memory read {run.PeakMemory}, where its grandchild's was {workPeakMemory}.");
        Assert.True(run.WallTime >= workProcessorTime, $"The run's wall time read {run.WallTime}, under its grandchild's processor time, {workProcessorTime}.");
    }

    [Fact]
    public async Task AProcessTheRunLeavesBehindEndsWithIt()
    {
        // Only a job object holds the processes a run leaves behind: on Linux and macOS they outlive it.
        Assert.SkipUnless(OperatingSystem.IsWindows(), "A run ends the processes it leaves behind through a job object, on Windows alone.");
        string report = folder.Combine("linger.txt");

        ProcessRunSnapshot run = await new ProcessRunner().RunAsync(
            new ProcessLaunch(TestProbe.Program, ["linger", report]), TestContext.Current.CancellationToken);

        Assert.Equal(0, run.ExitCode);
        Process left;
        try
        {
            left = Process.GetProcessById(int.Parse(File.ReadAllText(report), CultureInfo.InvariantCulture));
        }
        catch (ArgumentException)
        {
            // It ended with the run.
            return;
        }

        using (left)
        {
            try
            {
                using CancellationTokenSource ended = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
                ended.CancelAfter(TimeSpan.FromSeconds(10));
                await left.WaitForExitAsync(ended.Token);
            }
            finally
            {
                if (!left.HasExited)
                {
                    left.Kill();
                }
            }
        }
    }

    [Fact]
    public async Task EachArgumentReachesTheProcessAsItWas()
    {
        string report = folder.Combine("echo.txt");
        string[] arguments = ["plain", "with space", "with \"quotes\"", @"trailing\", @"trailing space\ ", @"\\server\share", "", "tab\there"];

        ProcessRunSnapshot run = await new ProcessRunner().RunAsync(
            new ProcessLaunch(TestProbe.Program, ["echo", report, .. arguments]), TestContext.Current.CancellationToken);

        Assert.Equal(0, run.ExitCode);
        Assert.Equal(arguments, File.ReadAllLines(report));
    }

    [Fact]
    public async Task AProgramThatCannotStartIsNamed()
    {
        string missing = folder.Combine("missing-program");

        InvalidOperationException refusal = await Assert.ThrowsAsync<InvalidOperationException>(
            () => new ProcessRunner().RunAsync(new ProcessLaunch(missing, []), TestContext.Current.CancellationToken));

        Assert.Contains(missing, refusal.Message, StringComparison.Ordinal);
    }
}
