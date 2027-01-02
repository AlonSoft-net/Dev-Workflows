namespace AlonSoft.DevWorkflows.Core.Infrastructure.Machine;

/// <summary>Reads the machine's load.</summary>
public interface IMachineLoadReader
{
    /// <summary>Reads the machine's load now.</summary>
    /// <exception cref="EngineFailureException">
    /// The load can't be read, or the engine reads no load on this system, as the exception names.
    /// </exception>
    MachineLoadSnapshot Read();

    /// <summary>Reads what the machine holds in all, which a run is admitted against where its load can't be read.</summary>
    /// <exception cref="EngineFailureException">The capacity can't be read, as the exception names.</exception>
    MachineCapacitySnapshot ReadCapacity();
}
