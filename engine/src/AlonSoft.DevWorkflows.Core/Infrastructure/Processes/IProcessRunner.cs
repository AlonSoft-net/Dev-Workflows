namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>Runs a process and accounts for its whole process tree.</summary>
public interface IProcessRunner
{
    /// <summary>
    /// Runs the command line given until its process ends, and ends every process of its tree still running then, as an
    /// execution's resources end with it.
    /// </summary>
    /// <param name="launch">The command line.</param>
    /// <param name="cancellation">Ends the process tree and the wait.</param>
    /// <returns>The run, with what its tree took.</returns>
    /// <exception cref="InvalidOperationException">The process couldn't start, or its tree couldn't be accounted for, as the exception names.</exception>
    Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation);
}
