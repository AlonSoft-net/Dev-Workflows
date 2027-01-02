namespace AlonSoft.DevWorkflows.Core.Infrastructure;

/// <summary>A failure the engine names: what it couldn't do and why, said to its caller as the message alone.</summary>
public class EngineFailureException : Exception
{
    /// <summary>Creates the exception.</summary>
    public EngineFailureException()
    {
    }

    /// <summary>Creates the exception with its message.</summary>
    /// <param name="message">What failed and why, naming where.</param>
    public EngineFailureException(string message)
        : base(message)
    {
    }

    /// <summary>Creates the exception with its message and the exception that caused it.</summary>
    /// <param name="message">What failed and why, naming where.</param>
    /// <param name="innerException">The exception that caused it.</param>
    public EngineFailureException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
