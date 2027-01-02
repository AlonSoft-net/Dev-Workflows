using System.CommandLine;
using System.CommandLine.Help;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;
using AlonSoft.DevWorkflows.Core.Features.Versions;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>The program's root command, <c>dev-workflows</c>, with its options.</summary>
/// <remarks>Given no command, it shows the help and fails, since it did nothing it was asked.</remarks>
internal static class ProgramCommand
{
    /// <summary>Creates the root command, its <c>--version</c> answered by the reader given, and its commands.</summary>
    /// <param name="versionReader">Reads the engine's version.</param>
    /// <param name="documentsCheck">The operation <c>documents check</c> runs.</param>
    /// <returns>The root command.</returns>
    public static RootCommand Create(IEngineVersionReader versionReader, IOperation<DocumentsCheckInput, DocumentsCheckResult> documentsCheck)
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
        root.SetAction(parseResult =>
        {
            new HelpAction().Invoke(parseResult);
            return 1;
        });
        return root;
    }
}
