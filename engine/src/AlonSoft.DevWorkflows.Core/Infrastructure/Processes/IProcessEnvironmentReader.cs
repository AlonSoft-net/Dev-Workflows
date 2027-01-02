namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>Reads the engine process's environment.</summary>
public interface IProcessEnvironmentReader
{
    /// <summary>Reads the environment variable named, or null where it isn't set.</summary>
    /// <param name="name">The variable's name.</param>
    string? Read(string name);

    /// <summary>Reads the folder the engine runs in.</summary>
    string ReadCurrentFolder();
}
