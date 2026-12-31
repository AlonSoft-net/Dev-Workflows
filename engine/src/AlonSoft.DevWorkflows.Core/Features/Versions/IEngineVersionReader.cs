using AlonSoft.DevWorkflows.Contracts.Versions;

namespace AlonSoft.DevWorkflows.Core.Features.Versions;

/// <summary>Reads the engine's own version.</summary>
public interface IEngineVersionReader
{
    /// <summary>Reads the version of the release the engine was built from.</summary>
    /// <returns>The engine's version.</returns>
    EngineVersionResult Read();
}
