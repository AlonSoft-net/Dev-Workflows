namespace AlonSoft.DevWorkflows.Core.Infrastructure.Machine;

/// <summary>A reading of the machine's load.</summary>
/// <param name="ProcessorIdle">The processors' idle time since the machine started, in the platform's units.</param>
/// <param name="ProcessorTotal">The processors' whole time since the machine started, in the same units.</param>
/// <param name="MemoryAvailable">The physical memory available, in bytes.</param>
/// <param name="MemoryTotal">The physical memory in all, in bytes.</param>
/// <param name="ProcessorCount">The processors the engine can run on.</param>
public readonly record struct MachineLoadSnapshot(
    long ProcessorIdle, long ProcessorTotal, long MemoryAvailable, long MemoryTotal, int ProcessorCount);
