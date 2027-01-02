using System.CommandLine;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>
/// <c>admission run</c>: runs the command line after <c>--</c> once the machine has room for the operation it names, and
/// exits with its exit code.
/// </summary>
internal static class AdmissionCommand
{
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
            AdmissionRunRequest request = new(
                parseResult.GetValue(project),
                parseResult.GetRequiredValue(operation),
                parseResult.GetRequiredValue(configuration),
                new ProcessLaunch(line[0], line[1..]));
            TextWriter error = parseResult.InvocationConfiguration.Error;

            return await runner.RunAsync(request, error.WriteLine, cancellation).ConfigureAwait(false);
        });

        return new Command("admission", "Admit runs to the machine by what they were measured to need.") { run };
    }
}
