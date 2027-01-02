using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Machine.Load;

namespace AlonSoft.DevWorkflows.Machine.Tests.Load;

public sealed class MachineLoadReaderTests
{
    [Fact]
    public void TheLoadReadsAsTheMachinesProcessorsAndMemoryAndMovesOn()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows() || OperatingSystem.IsLinux(), "The engine reads the load on Windows and Linux.");
        MachineLoadReader reader = new();

        MachineLoadSnapshot earlier = reader.Read();
        Thread.Sleep(TimeSpan.FromMilliseconds(200));
        MachineLoadSnapshot later = reader.Read();

        Assert.Equal(Environment.ProcessorCount, later.ProcessorCount);
        Assert.InRange(later.MemoryAvailable, 1, later.MemoryTotal);
        Assert.True(later.ProcessorTotal > earlier.ProcessorTotal, $"The processors' time read {earlier.ProcessorTotal}, then {later.ProcessorTotal}.");
        Assert.InRange(later.ProcessorIdle - earlier.ProcessorIdle, 0, later.ProcessorTotal - earlier.ProcessorTotal);
    }
}
