using System.Diagnostics;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Reads a run's process tree at each interval of its watch until the run's wait ends, and gives the watch the
/// processors the tree kept busy over the interval and the memory its processes hold at its end.
/// </summary>
internal static class ProcessTreeUsageWatcher
{
    /// <summary>Starts watching the tree that <paramref name="read"/> reads, or does nothing where no watch is given.</summary>
    /// <param name="watch">The watch.</param>
    /// <param name="read">
    /// Reads the processor time the tree took since it started and the memory its processes hold now, or null where the
    /// tree has ended. It throws an <see cref="EngineFailureException"/> where the tree can't be read.
    /// </param>
    /// <param name="started">When the tree started, as a <see cref="Stopwatch"/> timestamp.</param>
    /// <param name="stop">Ends the watch, once the run's wait has ended.</param>
    /// <returns>The watch, which ends without a fault once it's stopped.</returns>
    public static Task WatchAsync(ProcessUsageWatch? watch, Func<(TimeSpan ProcessorTime, long Memory)?> read, long started, CancellationToken stop) =>
        watch is null ? Task.CompletedTask : Task.Run(() => RunAsync(watch, read, started, stop), CancellationToken.None);

    private static async Task RunAsync(ProcessUsageWatch watch, Func<(TimeSpan ProcessorTime, long Memory)?> read, long started, CancellationToken stop)
    {
        using PeriodicTimer timer = new(watch.Interval);
        (TimeSpan ProcessorTime, long At) previous = (TimeSpan.Zero, started);
        try
        {
            while (await timer.WaitForNextTickAsync(stop).ConfigureAwait(false))
            {
                if (read() is not { } reading)
                {
                    return;
                }

                long now = Stopwatch.GetTimestamp();
                double elapsed = Stopwatch.GetElapsedTime(previous.At, now).TotalSeconds;

                // A process that leaves the tree takes its time with it, so the tree's time can fall: that interval counts none.
                double processors = elapsed > 0 ? Math.Max(0, (reading.ProcessorTime - previous.ProcessorTime).TotalSeconds) / elapsed : 0;
                previous = (reading.ProcessorTime, now);
                watch.Record(new ProcessTreeUsageSnapshot(processors, reading.Memory));
            }
        }
        catch (OperationCanceledException) when (stop.IsCancellationRequested)
        {
            // The run's wait ended, and the watch with it.
        }
        catch (EngineFailureException failure)
        {
            watch.Fail(failure.Message);
        }
    }
}
