using System.Reflection;
using AlonSoft.DevWorkflows.Contracts.Versions;

namespace AlonSoft.DevWorkflows.Core.Features.Versions;

/// <summary>Reads the engine's own version.</summary>
/// <remarks>The version is the informational version the build gives the assembly, from the repository's VERSION.</remarks>
internal sealed class EngineVersionReader : IEngineVersionReader
{
    /// <inheritdoc />
    public EngineVersionResult Read()
    {
        Assembly assembly = typeof(EngineVersionReader).Assembly;
        string? version = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;

        if (string.IsNullOrWhiteSpace(version))
        {
            throw new InvalidOperationException(
                $"{assembly.GetName().Name} carries no informational version, so the engine's version is unknown.");
        }

        return new EngineVersionResult(version);
    }
}
