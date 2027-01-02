using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.Machine.Processes;

namespace AlonSoft.DevWorkflows.Machine.Tests.Processes;

public sealed class ForegroundRunSignalsTests
{
    private readonly ForegroundRunSignals signals = new();

    [Fact]
    public void ASignalWithNoRunInTheForegroundIsLeftToTheEngine() => Assert.False(signals.TryDeliver(PosixSignal.SIGINT));

    [Fact]
    public void ARunGetsTheFirstSignalAsItCameAndIsEndedByTheNext()
    {
        RecordingRun run = new();
        using IDisposable route = signals.Route(run.Forward, run.End);

        Assert.True(signals.TryDeliver(PosixSignal.SIGTERM));
        Assert.Equal([PosixSignal.SIGTERM], run.Forwarded);
        Assert.Equal(0, run.Ends);

        Assert.True(signals.TryDeliver(PosixSignal.SIGINT));
        Assert.Equal([PosixSignal.SIGTERM], run.Forwarded);
        Assert.Equal(1, run.Ends);
    }

    [Fact]
    public void ADisposedRouteTakesNoSignal()
    {
        RecordingRun run = new();
        signals.Route(run.Forward, run.End).Dispose();

        Assert.False(signals.TryDeliver(PosixSignal.SIGINT));
        Assert.Empty(run.Forwarded);
        Assert.Equal(0, run.Ends);
    }

    [Fact]
    public void EachRunInTheForegroundGetsTheSignal()
    {
        RecordingRun first = new();
        RecordingRun second = new();
        using IDisposable firstRoute = signals.Route(first.Forward, first.End);
        using IDisposable secondRoute = signals.Route(second.Forward, second.End);

        Assert.True(signals.TryDeliver(PosixSignal.SIGINT));

        Assert.Equal([PosixSignal.SIGINT], first.Forwarded);
        Assert.Equal([PosixSignal.SIGINT], second.Forwarded);
    }

    private sealed class RecordingRun
    {
        public List<PosixSignal> Forwarded { get; } = [];

        public int Ends { get; private set; }

        public void Forward(PosixSignal signal) => Forwarded.Add(signal);

        public void End() => Ends++;
    }
}
