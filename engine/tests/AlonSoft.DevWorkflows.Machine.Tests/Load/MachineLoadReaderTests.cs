using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Machine.Load;

namespace AlonSoft.DevWorkflows.Machine.Tests.Load;

public sealed class MachineLoadReaderTests
{
    [Fact]
    public void TheLoadReadsAsTheMachinesProcessorsAndMemoryAndMovesOn()
    {
        Assert.SkipUnless(
            OperatingSystem.IsWindows() || OperatingSystem.IsLinux() || OperatingSystem.IsMacOS(), "The engine reads the load on Windows, Linux and macOS.");
        MachineLoadReader reader = new();

        MachineLoadSnapshot earlier = reader.Read();
        Thread.Sleep(TimeSpan.FromMilliseconds(200));
        MachineLoadSnapshot later = reader.Read();

        Assert.Equal(Environment.ProcessorCount, later.ProcessorCount);
        Assert.InRange(later.MemoryAvailable, 1, later.MemoryTotal);
        Assert.True(later.ProcessorTotal > earlier.ProcessorTotal, $"The processors' time read {earlier.ProcessorTotal}, then {later.ProcessorTotal}.");
        Assert.InRange(later.ProcessorIdle - earlier.ProcessorIdle, 0, later.ProcessorTotal - earlier.ProcessorTotal);
    }

    [Fact]
    public void TheCapacityReadsAsTheMachinesProcessorsAndTheMemoryTheEngineMayUse()
    {
        MachineCapacitySnapshot capacity = new MachineLoadReader().ReadCapacity();

        Assert.Equal(Environment.ProcessorCount, capacity.ProcessorCount);
        Assert.Equal(GC.GetGCMemoryInfo().TotalAvailableMemoryBytes, capacity.MemoryTotal);
    }

    [Fact]
    public void ACounterCarriesItsWrapsInto64Bits()
    {
        WrappingCounter counter = new();

        Assert.Equal(uint.MaxValue - 1, counter.Extend(uint.MaxValue - 1));
        Assert.Equal((long)uint.MaxValue + 4, counter.Extend(3));
        Assert.Equal((long)uint.MaxValue + 6, counter.Extend(5));
        Assert.Equal((2L << 32) + 1, counter.Extend(1));
    }
}
