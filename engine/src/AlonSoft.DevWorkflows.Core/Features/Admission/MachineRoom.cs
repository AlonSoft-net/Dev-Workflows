using System.Globalization;
using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>
/// The machine's room for a run: its processors and memory, less the larger of what its load shows in use and what its
/// reservations hold, for each on its own. The load shows the runs no reservation holds, as a <c>1.x</c> release's, and
/// a reservation holds a run's room before its load shows. A reservation made since the load's reading began counts on
/// top of the load, since the reading can't show its run.
/// </summary>
/// <param name="ProcessorCount">The processors.</param>
/// <param name="ProcessorBusy">The share of the processors' time the load kept busy across its reading.</param>
/// <param name="MemoryTotal">The physical memory, in bytes.</param>
/// <param name="MemoryAvailable">The physical memory the load leaves available, in bytes.</param>
/// <param name="Reserved">The room the reservations hold.</param>
/// <param name="Unseen">The room the reservations made since the load's reading began hold, of <paramref name="Reserved"/>.</param>
public sealed record MachineRoom(
    int ProcessorCount, double ProcessorBusy, long MemoryTotal, long MemoryAvailable, ResourceDemand Reserved, ResourceDemand Unseen)
{
    // The room a run never measured asks for, as a 1.x run does: its processors under three-quarters busy, and a quarter
    // of its memory available, or 4 GB where a quarter is more.
    private const double UnmeasuredProcessorShare = 0.25;
    private const double UnmeasuredMemoryShare = 0.25;
    private const long UnmeasuredMemoryEnough = 4L * 1024 * 1024 * 1024;
    private const double Gigabyte = 1024 * 1024 * 1024;

    /// <summary>The processors neither the load nor the reservations keep busy.</summary>
    public double ProcessorsFree => ProcessorCount - Math.Max((ProcessorBusy * ProcessorCount) + Unseen.Processors, Reserved.Processors);

    /// <summary>The memory neither the load nor the reservations hold, in bytes.</summary>
    public long MemoryFree => MemoryTotal - Math.Max(MemoryTotal - MemoryAvailable + Unseen.Memory, Reserved.Memory);

    /// <summary>
    /// The machine's room between two readings of its load, with the room its reservations hold, and of that the room
    /// those made since the first reading hold.
    /// </summary>
    /// <exception cref="InvalidOperationException">The readings give no load, as the exception names.</exception>
    public static MachineRoom Between(MachineLoadSnapshot earlier, MachineLoadSnapshot later, ResourceDemand reserved, ResourceDemand unseen)
    {
        long total = later.ProcessorTotal - earlier.ProcessorTotal;
        long idle = later.ProcessorIdle - earlier.ProcessorIdle;

        if (total <= 0 || idle < 0 || idle > total)
        {
            throw new InvalidOperationException($"The processors' time read as {idle} idle of {total} between two readings, which gives no load.");
        }

        if (later.MemoryTotal <= 0 || later.MemoryAvailable < 0 || later.ProcessorCount <= 0)
        {
            throw new InvalidOperationException(
                $"The memory read as {later.MemoryAvailable} available of {later.MemoryTotal}, on {later.ProcessorCount} processors, which gives no room.");
        }

        return new MachineRoom(later.ProcessorCount, 1 - ((double)idle / total), later.MemoryTotal, later.MemoryAvailable, reserved, unseen);
    }

    /// <summary>The room a run never measured asks for on this machine.</summary>
    public ResourceDemand UnmeasuredDemand => new(
        ProcessorCount * UnmeasuredProcessorShare, Math.Min(UnmeasuredMemoryEnough, (long)(MemoryTotal * UnmeasuredMemoryShare)));

    /// <summary>
    /// Whether a run of the demand given fits: fewer processors than are free, so a run never measured starts where the
    /// processors are under three-quarters busy, and no more memory than is free.
    /// </summary>
    public bool Fits(ResourceDemand demand) => demand.Processors < ProcessorsFree && demand.Memory <= MemoryFree;

    /// <summary>
    /// Whether the demand given is one the machine can seldom fit beside its normal load: three-quarters of its processors
    /// or more, or more memory than a run never measured asks for.
    /// </summary>
    public bool SeldomFits(ResourceDemand demand) =>
        demand.Processors >= ProcessorCount * (1 - UnmeasuredProcessorShare) || demand.Memory > UnmeasuredDemand.Memory;

    /// <summary>The room, and what a run of the demand given asks for, as a wait's line says them.</summary>
    public string Describe(ResourceDemand demand) => string.Create(
        CultureInfo.InvariantCulture,
        $"its processors were {ProcessorBusy:0%} busy and {Reserved.Processors:0.#} of its {ProcessorCount} are reserved, where the run " +
        $"asks for {demand.Processors:0.#}, and {MemoryAvailable / Gigabyte:0.0} GB of its memory is available and " +
        $"{Reserved.Memory / Gigabyte:0.0} GB reserved of {MemoryTotal / Gigabyte:0.0} GB, where the run asks for {demand.Memory / Gigabyte:0.0} GB");
}
