using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Routes a signal that asks the engine's process to end to the runs in its foreground, as a shell gives one to its
/// job: the first signal a run receives reaches it, and a later one ends it.
/// </summary>
public sealed class ForegroundRunSignals
{
    private readonly Lock gate = new();
    private readonly List<RunRoute> routes = [];

    /// <summary>Routes the signals the engine receives to a run until the value returned is disposed.</summary>
    /// <param name="forward">Gives the run the first signal it receives.</param>
    /// <param name="end">Ends the run, at a later signal.</param>
    /// <returns>The route, which no signal takes once it's disposed.</returns>
    public IDisposable Route(Action<PosixSignal> forward, Action end)
    {
        ArgumentNullException.ThrowIfNull(forward);
        ArgumentNullException.ThrowIfNull(end);

        RunRoute route = new(this, forward, end);
        lock (gate)
        {
            routes.Add(route);
        }

        return route;
    }

    /// <summary>Gives a signal to every run in the foreground: the first a run receives reaches it, and a later one ends it.</summary>
    /// <param name="signal">The signal the engine received.</param>
    /// <returns>Whether a run in the foreground took the signal, so the engine goes on waiting for it.</returns>
    /// <remarks>
    /// Each run takes the signal under the lock its route's disposal takes, so no signal reaches a run whose route is
    /// disposed, and whose processes may be gone.
    /// </remarks>
    public bool TryDeliver(PosixSignal signal)
    {
        lock (gate)
        {
            foreach (RunRoute route in routes)
            {
                route.Receive(signal);
            }

            return routes.Count > 0;
        }
    }

    private void Remove(RunRoute route)
    {
        lock (gate)
        {
            _ = routes.Remove(route);
        }
    }

    private sealed class RunRoute(ForegroundRunSignals owner, Action<PosixSignal> forward, Action end) : IDisposable
    {
        private bool received;

        public void Receive(PosixSignal signal)
        {
            if (received)
            {
                end();
            }
            else
            {
                received = true;
                forward(signal);
            }
        }

        public void Dispose() => owner.Remove(this);
    }
}
