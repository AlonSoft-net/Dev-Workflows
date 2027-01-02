namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>
/// A command line to run as a process, which takes the engine's standard input, output and error, and its environment
/// with <see cref="Environment"/> set in it.
/// </summary>
/// <param name="FileName">
/// The program: a path, or a name with no folder, which is found on the <c>PATH</c> alone, never in the current folder,
/// and on Windows with the extensions <c>PATHEXT</c> gives.
/// </param>
/// <param name="Arguments">
/// The program's arguments, each reaching it as it is. A batch file on Windows runs through <c>cmd.exe</c>, so an
/// argument that holds what <c>cmd.exe</c> reads as its own syntax is refused rather than passed.
/// </param>
public sealed record ProcessLaunch(string FileName, IReadOnlyList<string> Arguments)
{
    /// <summary>The environment variables set for the process, beside those it takes from the engine.</summary>
    public IReadOnlyDictionary<string, string> Environment { get; init; } = new Dictionary<string, string>();
}
