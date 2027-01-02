using System.ComponentModel;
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
        ProcessIdentity identity = new(probe.Id, probe.StartTime.ToFileTimeUtc());
        await probe.WaitForExitAsync(TestContext.Current.CancellationToken);

        Assert.Equal(259, probe.ExitCode);
        Assert.False(reader.IsRunning(identity));
    }

    // Windows' creation time, and macOS's start time in microseconds since 1970, as .NET reads them from the process.
    [Fact]
    public void TheStartTimeIsTheOneThePlatformGivesTheProcess()
    {
        Assert.SkipWhen(OperatingSystem.IsLinux(), ".NET reads Linux's start time only to the clock tick, through the boot time.");
        using Process current = Process.GetCurrentProcess();
        long expected = OperatingSystem.IsWindows()
            ? current.StartTime.ToFileTimeUtc()
            : (current.StartTime.ToUniversalTime() - DateTime.UnixEpoch).Ticks / TimeSpan.TicksPerMicrosecond;

        Assert.Equal(expected, new ProcessReader().ReadCurrent().StartTime);
    }

    // A protected process, which the engine may not open, as a crashed holder's reused ID may name.
    [Fact]
    public void AProcessTheEngineMayNotOpenRunsOnlyAsTheProcessWithItsStartTime()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "Protected processes are Windows'.");
        using Process protectedProcess = Process.GetProcessesByName("lsass").Single();
        Assert.SkipWhen(CanReadStartTime(protectedProcess), "This run may open the protected process.");
        long startTime = ProcessReader.ReadStartTime(protectedProcess.Id) ?? throw new InvalidOperationException("lsass runs and reads no start time.");
        ProcessReader reader = new();

        Assert.True(reader.IsRunning(new ProcessIdentity(protectedProcess.Id, startTime)));
        Assert.False(reader.IsRunning(new ProcessIdentity(protectedProcess.Id, startTime + 1)));
    }

    private static bool CanReadStartTime(Process process)
    {
        try
        {
            _ = process.StartTime;
            return true;
        }
        catch (Exception exception) when (exception is InvalidOperationException or Win32Exception)
        {
            return false;
        }
    }
}
