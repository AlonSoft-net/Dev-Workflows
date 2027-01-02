namespace AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

/// <summary>A repository that couldn't be read: the reason, and a message that names where and what was wrong.</summary>
public sealed class RepositoryReadException : Exception
{
    /// <summary>Creates the exception.</summary>
    public RepositoryReadException()
    {
    }

    /// <summary>Creates the exception with its message.</summary>
    /// <param name="message">What was wrong, naming where.</param>
    public RepositoryReadException(string message)
        : base(message)
    {
    }

    /// <summary>Creates the exception with its message and the exception that caused it.</summary>
    /// <param name="message">What was wrong, naming where.</param>
    /// <param name="innerException">The exception that caused it.</param>
    public RepositoryReadException(string message, Exception innerException)
        : base(message, innerException)
    {
    }

    /// <summary>Creates the exception with its reason and its message.</summary>
    /// <param name="reason">Why the repository couldn't be read.</param>
    /// <param name="message">What was wrong, naming where.</param>
    public RepositoryReadException(RepositoryReadFailure reason, string message)
        : base(message)
    {
        Reason = reason;
    }

    /// <summary>Why the repository couldn't be read.</summary>
    public RepositoryReadFailure Reason { get; } = RepositoryReadFailure.Unreadable;
}

/// <summary>Why a repository couldn't be read.</summary>
public enum RepositoryReadFailure
{
    /// <summary>Git couldn't read it.</summary>
    Unreadable,

    /// <summary>Its root isn't a folder that exists.</summary>
    RootNotFound,
}
