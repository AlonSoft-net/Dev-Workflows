namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>
/// The codes every command exits with: one rule for the program, which a command with outcomes of its own extends with
/// codes of its own outside these.
/// </summary>
internal static class ExitCodes
{
    /// <summary>The command did what it was asked.</summary>
    public const int Succeeded = 0;

    /// <summary>A check ran and found problems.</summary>
    public const int FoundProblems = 1;

    /// <summary>The command refused: a command line it can't read, or an expected refusal its operation answered with.</summary>
    public const int Refused = 2;

    /// <summary>The engine failed: a failure it names, or an exception no operation expected.</summary>
    public const int Failed = 125;

    /// <summary>The run was interrupted or cancelled.</summary>
    public const int Cancelled = 130;
}
