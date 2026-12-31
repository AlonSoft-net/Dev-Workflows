using AlonSoft.DevWorkflows.Contracts.Versions;
using AlonSoft.DevWorkflows.Core.Features.Versions;

namespace AlonSoft.DevWorkflows.CommandLine.Tests.Support;

/// <summary>Reads the version it was given.</summary>
internal sealed class FixedEngineVersionReader(string version) : IEngineVersionReader
{
    public EngineVersionResult Read() => new(version);
}
