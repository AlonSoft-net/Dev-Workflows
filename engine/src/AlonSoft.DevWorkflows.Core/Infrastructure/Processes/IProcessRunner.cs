namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>Runs a process and accounts for its whole process tree.</summary>
public interface IProcessRunner
{
    /// <summary>
    /// Runs the command line given until its process ends, and ends every process of its tree still running then, as an
    /// execution's resources end with it.
    /// </summary>
    /// <remarks>
    /// On Windows a job object ends the tree however the engine ends. On Linux and macOS the tree is the process group
    /// the run starts in: a process that leaves the group, as a daemon does, outlives the run, and so does the group
    /// where the engine is killed before it ends it.
    /// </remarks>
    /// <param name="launch">The command line.</param>
    /// <param name="cancellation">Ends the process tree and the wait.</param>
    /// <returns>The run, with what its tree took.</returns>
    /// <exception cref="InvalidOperationException">
    /// The process couldn't start, stopped, or couldn't be waited for, or its tree couldn't be accounted for, as the exception names.
    /// </exception>
    Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, CancellationToken cancellation);
}
