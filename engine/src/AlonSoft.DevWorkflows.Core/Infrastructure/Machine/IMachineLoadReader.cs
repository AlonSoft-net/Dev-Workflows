namespace AlonSoft.DevWorkflows.Core.Infrastructure.Machine;

/// <summary>Reads the machine's load.</summary>
public interface IMachineLoadReader
{
    /// <summary>Reads the machine's load now.</summary>
    /// <exception cref="InvalidOperationException">The load can't be read, as the exception names.</exception>
    /// <exception cref="PlatformNotSupportedException">The engine reads no load on this system.</exception>
    MachineLoadSnapshot Read();
}
