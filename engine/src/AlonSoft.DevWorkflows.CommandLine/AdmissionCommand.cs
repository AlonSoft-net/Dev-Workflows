using System.CommandLine;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>
/// <c>admission run</c>: runs the command line after <c>--</c> once the machine has room for it, and exits with its exit
/// code. Its operation names the demand it's measured by, the command line itself by default.
/// </summary>
internal static class AdmissionCommand
{
    public static Command Create(IAdmissionRunner runner)
    {
        Option<string> project = new("--project")
        {
            Description = "The project the run is of. The current folder by default.",
        };
        Option<string> operation = new("--operation")
        {
            Description = "The operation the run is of, whose demand it's measured by. The command line by default.",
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

        Command run = new("run", "Run a command line once the machine has room for what it was measured to need.")
        {
            project, operation, configuration, commandLine,
        };
        run.SetAction(async (parseResult, cancellation) =>
        {
            string[] line = parseResult.GetRequiredValue(commandLine);
            OperationKey key = new(
                parseResult.GetValue(project) ?? Environment.CurrentDirectory,
                parseResult.GetValue(operation) ?? string.Join(' ', line),
                parseResult.GetRequiredValue(configuration));
            TextWriter error = parseResult.InvocationConfiguration.Error;

            return await runner.RunAsync(key, new ProcessLaunch(line[0], line[1..]), error.WriteLine, cancellation).ConfigureAwait(false);
        });

        return new Command("admission", "Admit runs to the machine by what they were measured to need.") { run };
    }
}
