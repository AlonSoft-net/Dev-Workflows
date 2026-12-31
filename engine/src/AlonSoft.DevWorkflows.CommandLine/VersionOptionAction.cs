using System.CommandLine;
using System.CommandLine.Invocation;
using System.Text.Json;
using AlonSoft.DevWorkflows.Contracts;
using AlonSoft.DevWorkflows.Contracts.Versions;
using AlonSoft.DevWorkflows.Core.Features.Versions;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>Answers <c>--version</c> with the engine's version, as text or, with <c>--json</c>, as its contract.</summary>
/// <remarks>
/// The action runs whatever errors the parse found, so it answers a command line holding a token it doesn't take with
/// the parse's errors, and fails, as the root command does.
/// </remarks>
internal sealed class VersionOptionAction(IEngineVersionReader versionReader, Option<bool> json) : SynchronousCommandLineAction
{
    /// <inheritdoc />
    public override int Invoke(ParseResult parseResult)
    {
        ArgumentNullException.ThrowIfNull(parseResult);

        if (parseResult.Errors.Count > 0)
        {
            return new ParseErrorAction().Invoke(parseResult);
        }

        EngineVersionResult result = versionReader.Read();
        TextWriter output = parseResult.InvocationConfiguration.Output;

        if (parseResult.GetValue(json))
        {
            output.WriteLine(JsonSerializer.Serialize(result, ContractsJsonContext.Default.EngineVersionResult));
        }
        else
        {
            output.WriteLine(result.Version);
        }

        return 0;
    }
}
