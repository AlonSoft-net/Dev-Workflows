using System.Text.Json.Serialization;

namespace AlonSoft.DevWorkflows.Contracts.Versions;

/// <summary>The engine's version, as the program gives it for <c>--version</c>.</summary>
/// <param name="Version">The release's version, as its <c>VERSION</c> file gives it.</param>
public sealed record EngineVersionResult(string Version)
{
    /// <summary>The version of this contract's shape.</summary>
    [JsonPropertyOrder(-1)]
    public int SchemaVersion => 1;
}
