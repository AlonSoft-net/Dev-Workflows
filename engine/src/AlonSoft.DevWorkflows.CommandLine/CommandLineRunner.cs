using System.CommandLine;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;
using AlonSoft.DevWorkflows.Core.Features.Versions;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>Runs the command a command line gives, on the program's root command.</summary>
internal sealed class CommandLineRunner(
    IEngineVersionReader versionReader,
    IOperation<DocumentsCheckInput, DocumentsCheckResult> documentsCheck) : ICommandLineRunner
{
    /// <inheritdoc />
    public Task<int> RunAsync(IReadOnlyList<string> arguments, TextWriter output, TextWriter error, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(arguments);
        ArgumentNullException.ThrowIfNull(output);
        ArgumentNullException.ThrowIfNull(error);

        RootCommand root = ProgramCommand.Create(versionReader, documentsCheck);
        return root.Parse(arguments).InvokeAsync(new InvocationConfiguration { Output = output, Error = error }, cancellationToken);
    }
}
