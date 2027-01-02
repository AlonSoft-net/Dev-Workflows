namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>
/// A run's program is found, and can't be run: the engine may not run it, the system can't run its format, or the
/// engine refuses it, as a batch file with an argument <c>cmd.exe</c> would read as its own syntax.
/// </summary>
public sealed class ProgramNotRunnableException : InvalidOperationException
{
    /// <summary>Makes the failure, with its message.</summary>
    /// <param name="message">What failed, naming the program.</param>
    public ProgramNotRunnableException(string message)
        : base(message)
    {
    }
}
