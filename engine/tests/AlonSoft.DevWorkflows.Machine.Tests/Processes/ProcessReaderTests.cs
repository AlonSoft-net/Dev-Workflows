using System.Diagnostics;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Processes;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Machine.Tests.Processes;

public sealed class ProcessReaderTests : IDisposable
{
    private readonly TestFolder folder = new();

    public void Dispose() => folder.Dispose();

    [Fact]
    public void TheEnginesOwnProcessRunsAndReadsTheSameEachTime()
    {
        ProcessReader reader = new();
        ProcessIdentity current = reader.ReadCurrent();

        Assert.Equal((Environment.ProcessId, current), (current.ProcessId, reader.ReadCurrent()));
        Assert.True(reader.IsRunning(current));
    }

    [Fact]
    public void AProcessWithTheSameIdAndAnotherStartTimeIsAnotherProcess()
    {
        ProcessReader reader = new();
        ProcessIdentity current = reader.ReadCurrent();

        Assert.False(reader.IsRunning(current with { StartTime = current.StartTime + 1 }));
    }

    [Fact]
    public async Task AProcessThatEndedRunsNoMore()
    {
        ProcessReader reader = new();
        using Process probe = Process.Start(TestProbe.Program, ["echo", folder.Combine("echo.txt")]);
        await probe.WaitForExitAsync(TestContext.Current.CancellationToken);

        // Its ID no longer names a running process, whatever start time it's given.
        Assert.False(reader.IsRunning(new ProcessIdentity(probe.Id, 0)));
        Assert.False(reader.IsRunning(new ProcessIdentity(probe.Id, reader.ReadCurrent().StartTime)));
    }

    // 259 is the code Windows reads for a process still running, where its exit code alone is asked for.
    [Fact]
    public async Task AProcessThatExitedWithTheCodeOfAProcessStillRunningRunsNoMore()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "Only Windows reads an exit code, 259, as a process still running.");
        ProcessReader reader = new();
        using Process probe = Process.Start(TestProbe.Program, ["exit", folder.Combine("exit.txt"), "259"]);
        ProcessIdentity identity = new(probe.Id, probe.StartTime.ToUniversalTime().Ticks);
        await probe.WaitForExitAsync(TestContext.Current.CancellationToken);

        Assert.Equal(259, probe.ExitCode);
        Assert.False(reader.IsRunning(identity));
    }
}
