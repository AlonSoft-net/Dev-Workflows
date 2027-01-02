using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>Reads the engine process's environment.</summary>
internal sealed class ProcessEnvironmentReader : IProcessEnvironmentReader
{
    /// <inheritdoc />
    public string? Read(string name) => Environment.GetEnvironmentVariable(name);

    /// <inheritdoc />
    public string ReadCurrentFolder() => Environment.CurrentDirectory;
}
