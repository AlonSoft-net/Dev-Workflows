using System.CommandLine;
using AlonSoft.DevWorkflows.Core.Features.Versions;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>Runs the command a command line gives, on the program's root command.</summary>
internal sealed class CommandLineRunner(IEngineVersionReader versionReader) : ICommandLineRunner
{
    /// <inheritdoc />
    public int Run(IReadOnlyList<string> arguments, TextWriter output, TextWriter error)
    {
        ArgumentNullException.ThrowIfNull(arguments);
        ArgumentNullException.ThrowIfNull(output);
        ArgumentNullException.ThrowIfNull(error);

        RootCommand root = ProgramCommand.Create(versionReader);
        return root.Parse(arguments).Invoke(new InvocationConfiguration { Output = output, Error = error });
    }
}
