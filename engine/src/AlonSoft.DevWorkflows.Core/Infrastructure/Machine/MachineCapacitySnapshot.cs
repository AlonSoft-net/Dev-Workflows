namespace AlonSoft.DevWorkflows.Core.Infrastructure.Machine;

/// <summary>What the machine holds in all, whatever its load.</summary>
/// <param name="ProcessorCount">The processors the engine can run on.</param>
/// <param name="MemoryTotal">The physical memory the engine's process can use, in bytes.</param>
public readonly record struct MachineCapacitySnapshot(int ProcessorCount, long MemoryTotal);
