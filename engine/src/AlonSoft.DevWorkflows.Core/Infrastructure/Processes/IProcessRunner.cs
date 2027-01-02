namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>Runs a process and accounts for its whole process tree.</summary>
public interface IProcessRunner
{
    /// <summary>
    /// Finds the program the command line given starts, and refuses it where a run of it would before any process starts,
    /// as a run of it does. A file whose format only starting it shows the system can't run isn't refused here.
    /// </summary>
    /// <param name="launch">The command line.</param>
    /// <returns>The program's path.</returns>
    /// <exception cref="ProgramNotFoundException">No program is found, as the exception names.</exception>
    /// <exception cref="ProgramNotRunnableException">The program found may not be run, or is refused, as the exception names.</exception>
    string FindProgram(ProcessLaunch launch);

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

    /// <summary>
    /// Runs the command line given as <see cref="RunAsync(ProcessLaunch, CancellationToken)"/> does, and reads what its
    /// tree uses while it runs for the watch given.
    /// </summary>
    /// <param name="launch">The command line.</param>
    /// <param name="watch">Takes what the run's tree uses at each of its intervals, or null where nothing watches it.</param>
    /// <param name="cancellation">Ends the process tree and the wait.</param>
    /// <returns>The run, with what its tree took.</returns>
    /// <exception cref="InvalidOperationException">
    /// The process couldn't start, stopped, or couldn't be waited for, or its tree couldn't be accounted for, as the exception names.
    /// </exception>
    Task<ProcessRunSnapshot> RunAsync(ProcessLaunch launch, ProcessUsageWatch? watch, CancellationToken cancellation);
}
