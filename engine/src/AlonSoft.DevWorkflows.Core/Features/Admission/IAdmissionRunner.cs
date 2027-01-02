using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>Runs a command line as an operation's run, under admission: the <c>admission.run</c> operation.</summary>
public interface IAdmissionRunner
{
    /// <summary>
    /// Runs the command line once the machine has room for the operation's demand, records what its process tree took,
    /// and releases its room once it ends.
    /// </summary>
    /// <param name="request">The operation and the command line.</param>
    /// <param name="say">Writes a line for the session waiting on the run, as why it waits.</param>
    /// <param name="cancellation">Ends the wait and the run.</param>
    /// <returns>The run's exit code.</returns>
    /// <exception cref="EngineFailureException">The run couldn't be admitted or started, as the exception names.</exception>
    Task<int> RunAsync(AdmissionRunRequest request, Action<string> say, CancellationToken cancellation);
}

/// <summary>A run to admit: its operation and its command line.</summary>
/// <param name="Project">The project the run is of, or null for the repository the current folder is in.</param>
/// <param name="Operation">The operation's identifier, whose demand the run is measured by.</param>
/// <param name="Configuration">The operation's configuration.</param>
/// <param name="Launch">The command line.</param>
public sealed record AdmissionRunRequest(string? Project, string Operation, string Configuration, ProcessLaunch Launch);
