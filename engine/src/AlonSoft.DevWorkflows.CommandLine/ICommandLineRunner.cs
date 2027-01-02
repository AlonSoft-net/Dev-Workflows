namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>Runs the command a command line gives.</summary>
public interface ICommandLineRunner
{
    /// <summary>Runs the command the arguments give, writing what it answers to the writers given.</summary>
    /// <param name="arguments">The command line's arguments, after the program's name.</param>
    /// <param name="output">Where the command's answer is written.</param>
    /// <param name="error">Where the command's problems are written.</param>
    /// <param name="cancellationToken">Cancels the command.</param>
    /// <returns>The exit code: 0 where the command succeeded.</returns>
    Task<int> RunAsync(IReadOnlyList<string> arguments, TextWriter output, TextWriter error, CancellationToken cancellationToken);
}
