using System.CommandLine;
using System.CommandLine.Parsing;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>
/// <c>admission run</c>: runs the command line after <c>--</c> once the machine has room for the operation it names, and
/// exits with its exit code.
/// </summary>
/// <remarks>
/// As a command that runs another, as <c>env</c> is, its own failures take <c>env</c>'s codes in place of the runner's:
/// 125 where its command line can't be read or the engine fails, 126 where its program is found and can't be run, and
/// 127 where it isn't found.
/// </remarks>
internal static class AdmissionCommand
{
    public const int ProgramNotRunnable = 126;
    public const int ProgramNotFound = 127;

    /// <summary>
    /// The exit code of a command line the parser couldn't read, where it's <c>admission run</c>'s, and null for any
    /// other command's, which takes the runner's.
    /// </summary>
    public static int? ReadUnreadableExitCode(ParseResult parsed) =>
        parsed.CommandResult.Command is { Name: "run" } command && command.Parents.Any(parent => parent is Command { Name: "admission" })
            ? ExitCodes.Failed
            : null;

    public static Command Create(IAdmissionRunner runner)
    {
        Option<string> project = new("--project")
        {
            Description = "The project the run is of. The repository the current folder is in by default.",
        };
        Option<string> operation = new("--operation")
        {
            Description = "The operation the run is of, whose demand it's measured by.",
            Required = true,
        };
        Option<string> configuration = new("--configuration")
        {
            Description = "The operation's configuration, so a change to it starts its measurements afresh.",
            DefaultValueFactory = _ => "",
        };
        Argument<string[]> commandLine = new("command")
        {
            Description = "The command line to run, after --.",
            Arity = ArgumentArity.OneOrMore,
        };

        Command run = new("run", "Run a command line once the machine has room for what its operation was measured to need.")
        {
            project, operation, configuration, commandLine,
        };
        run.SetAction(async (parseResult, cancellation) =>
        {
            string[] line = parseResult.GetRequiredValue(commandLine);
            TextWriter error = parseResult.InvocationConfiguration.Error;
            if (ReadMisplacedToken(parseResult, line) is string misplaced)
            {
                error.WriteLine($"Unrecognized command or argument '{misplaced}'. The command line to run comes after --.");
                return ExitCodes.Failed;
            }

            AdmissionRunRequest request = new(
                parseResult.GetValue(project),
                parseResult.GetRequiredValue(operation),
                parseResult.GetRequiredValue(configuration),
                new ProcessLaunch(line[0], line[1..]));

            try
            {
                return await runner.RunAsync(request, error.WriteLine, cancellation).ConfigureAwait(false);
            }
            catch (EngineFailureException failure) when (failure is ProgramNotFoundException or ProgramNotRunnableException)
            {
                error.WriteLine(failure.Message);
                return failure is ProgramNotFoundException ? ProgramNotFound : ProgramNotRunnable;
            }
        });

        return new Command("admission", "Admit runs to the machine by what they were measured to need.") { run };
    }

    // The first token of the command line that came before the separator, or null where none did. The parser gives the
    // command line every token no option takes, and every token after the first separator is the command line's.
    private static string? ReadMisplacedToken(ParseResult parsed, string[] line)
    {
        int separator = -1;
        for (int index = 0; index < parsed.Tokens.Count && separator < 0; index++)
        {
            if (parsed.Tokens[index].Type == TokenType.DoubleDash)
            {
                separator = index;
            }
        }

        int afterSeparator = separator < 0 ? 0 : parsed.Tokens.Count - separator - 1;
        return line.Length > afterSeparator ? line[0] : null;
    }
}
