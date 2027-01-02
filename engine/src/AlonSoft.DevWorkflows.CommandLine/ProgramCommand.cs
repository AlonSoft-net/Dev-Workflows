using System.CommandLine;
using System.CommandLine.Help;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Features.Operations;
using AlonSoft.DevWorkflows.Core.Features.Versions;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>The program's root command, <c>dev-workflows</c>, with its options.</summary>
/// <remarks>Given no command, it shows the help on the error output and refuses, since it did nothing it was asked.</remarks>
internal static class ProgramCommand
{
    /// <summary>Creates the root command, its <c>--version</c> answered by the reader given, and its commands.</summary>
    /// <param name="versionReader">Reads the engine's version.</param>
    /// <param name="documentsCheck">The operation <c>documents check</c> runs.</param>
    /// <param name="admissionRunner">Runs a command line under admission.</param>
    /// <returns>The root command.</returns>
    public static RootCommand Create(
        IEngineVersionReader versionReader,
        IOperation<DocumentsCheckInput, DocumentsCheckResult> documentsCheck,
        IAdmissionRunner admissionRunner)
    {
        Option<bool> json = new("--json")
        {
            Description = "Answer with the command's contract, as JSON.",
            Recursive = true,
        };
        Option<bool> version = new("--version")
        {
            Description = "Show the engine's version.",
        };
        version.Action = new VersionOptionAction(versionReader, json);

        RootCommand root = new("Dev-Workflows' workflow engine.");
        root.Options.Remove(root.Options.OfType<VersionOption>().Single());
        root.Options.Add(version);
        root.Options.Add(json);
        root.Subcommands.Add(DocumentsCheckCommand.Create(documentsCheck, json));
        root.Subcommands.Add(AdmissionCommand.Create(admissionRunner));
        root.SetAction(parseResult =>
        {
            // Usage shown for a command line that names no command goes to the error output, as a refusal's does.
            TextWriter output = parseResult.InvocationConfiguration.Output;
            parseResult.InvocationConfiguration.Output = parseResult.InvocationConfiguration.Error;

            try
            {
                new HelpAction().Invoke(parseResult);
            }
            finally
            {
                parseResult.InvocationConfiguration.Output = output;
            }

            return ExitCodes.Refused;
        });
        return root;
    }
}
