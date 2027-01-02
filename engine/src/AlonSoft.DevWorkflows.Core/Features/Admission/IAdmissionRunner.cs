using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>Runs a command line as an operation's run, under admission: the <c>admission.run</c> operation.</summary>
public interface IAdmissionRunner
{
    /// <summary>
    /// Runs the command line once the machine has room for the operation's demand, records what its process tree took,
    /// and releases its room once it ends.
    /// </summary>
    /// <param name="key">The operation the run is of.</param>
    /// <param name="launch">The command line.</param>
    /// <param name="say">Writes a line for the session waiting on the run, as why it waits.</param>
    /// <param name="cancellation">Ends the wait and the run.</param>
    /// <returns>The run's exit code.</returns>
    Task<int> RunAsync(OperationKey key, ProcessLaunch launch, Action<string> say, CancellationToken cancellation);
}
