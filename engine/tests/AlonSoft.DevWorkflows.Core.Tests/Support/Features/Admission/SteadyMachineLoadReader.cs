using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>
/// A machine's load, pinned: each reading moves the processors' time on by 100 ticks, busy the share <see cref="Busy"/>
/// gives then, with the share <see cref="Available"/> gives of its memory available.
/// </summary>
internal sealed class SteadyMachineLoadReader(int processorCount, long memoryTotal) : IMachineLoadReader
{
    private readonly Lock reading = new();
    private long idle;
    private long total;

    public Func<double> Busy { get; set; } = () => 0;

    public Func<double> Available { get; set; } = () => 1;

    public Exception? Failure { get; set; }

    public Exception? CapacityFailure { get; set; }

    public bool Still { get; set; }

    public int Reads { get; private set; }

    public MachineLoadSnapshot Read()
    {
        lock (reading)
        {
            Reads++;
            if (Failure is not null)
            {
                throw Failure;
            }

            if (!Still)
            {
                total += 100;
                idle += (long)Math.Round(100 * (1 - Busy()));
            }

            return new MachineLoadSnapshot(idle, total, (long)(memoryTotal * Available()), memoryTotal, processorCount);
        }
    }

    public MachineCapacitySnapshot ReadCapacity() =>
        CapacityFailure is null ? new MachineCapacitySnapshot(processorCount, memoryTotal) : throw CapacityFailure;
}
