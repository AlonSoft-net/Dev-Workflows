namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>Reads the machine's processes.</summary>
public interface IProcessReader
{
    /// <summary>Reads the engine's own process.</summary>
    ProcessIdentity ReadCurrent();

    /// <summary>Reads whether the process given runs: a process with its ID that started when it did, and hasn't ended.</summary>
    /// <param name="process">The process.</param>
    /// <exception cref="InvalidOperationException">A process with its ID runs, and its start time can't be read.</exception>
    bool IsRunning(ProcessIdentity process);
}
