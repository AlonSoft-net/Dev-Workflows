namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>A run's program isn't found: no file is at its path, or on the <c>PATH</c> its process gets.</summary>
public sealed class ProgramNotFoundException : InvalidOperationException
{
    /// <summary>Makes the failure, with its message.</summary>
    /// <param name="message">What failed, naming the program.</param>
    public ProgramNotFoundException(string message)
        : base(message)
    {
    }
}
