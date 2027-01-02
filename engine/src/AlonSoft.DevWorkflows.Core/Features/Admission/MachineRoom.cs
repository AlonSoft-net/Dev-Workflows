using System.Globalization;
using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>
/// The machine's room for a run: its processors and memory, less the load no reservation covers and the room the
/// reservations hold, for each on its own. The load no reservation covers is the machine's load less what the reserved
/// runs used at their holders' latest readings, never below none, as a <c>1.x</c> release's runs. A reservation holds
/// the larger of its demand and its run's recorded usage, and its demand alone until its run's first reading, so a run
/// holds its room before its load shows, and a run that uses more than it reserved counts at what it uses.
/// </summary>
/// <param name="ProcessorCount">The processors.</param>
/// <param name="ProcessorBusy">The share of the processors' time the load kept busy across its reading.</param>
/// <param name="MemoryTotal">The physical memory, in bytes.</param>
/// <param name="MemoryAvailable">The physical memory the load leaves available, in bytes.</param>
/// <param name="Reserved">The room the reservations hold.</param>
/// <param name="Recorded">The usage the reserved runs recorded at their holders' latest readings.</param>
public sealed record MachineRoom(
    int ProcessorCount, double ProcessorBusy, long MemoryTotal, long MemoryAvailable, ResourceDemand Reserved, ResourceDemand Recorded)
{
    // The room a run never measured asks for, as a 1.x run does: its processors under three-quarters busy, and a quarter
    // of its memory available, or 4 GB where a quarter is more.
    private const double UnmeasuredProcessorShare = 0.25;
    private const double UnmeasuredMemoryShare = 0.25;
    private const long UnmeasuredMemoryEnough = 4L * 1024 * 1024 * 1024;
    private const double Gigabyte = 1024 * 1024 * 1024;

    /// <summary>The processors neither the load no reservation covers nor the reservations keep busy.</summary>
    public double ProcessorsFree => ProcessorCount - Math.Max(0, (ProcessorBusy * ProcessorCount) - Recorded.Processors) - Reserved.Processors;

    /// <summary>The memory neither the load no reservation covers nor the reservations hold, in bytes.</summary>
    public long MemoryFree => MemoryTotal - Math.Max(0, MemoryTotal - MemoryAvailable - Recorded.Memory) - Reserved.Memory;

    /// <summary>
    /// The room each reservation given holds, at the larger of its demand and its run's recorded usage, and the usage
    /// their runs recorded.
    /// </summary>
    public static (ResourceDemand Reserved, ResourceDemand Recorded) Sum(IReadOnlyList<ReservationSnapshot> reservations)
    {
        ArgumentNullException.ThrowIfNull(reservations);
        ResourceDemand reserved = default;
        ResourceDemand recorded = default;
        foreach (ReservationSnapshot reservation in reservations)
        {
            ResourceDemand usage = reservation.Usage ?? default;
            reserved = new ResourceDemand(
                reserved.Processors + Math.Max(reservation.Demand.Processors, usage.Processors),
                reserved.Memory + Math.Max(reservation.Demand.Memory, usage.Memory));
            recorded = new ResourceDemand(recorded.Processors + usage.Processors, recorded.Memory + usage.Memory);
        }

        return (reserved, recorded);
    }

    /// <summary>
    /// The machine's room between two readings of its load, with the room its reservations hold and the usage their runs
    /// recorded.
    /// </summary>
    /// <exception cref="EngineFailureException">The readings give no load, as the exception names.</exception>
    public static MachineRoom Between(MachineLoadSnapshot earlier, MachineLoadSnapshot later, ResourceDemand reserved, ResourceDemand recorded)
    {
        long total = later.ProcessorTotal - earlier.ProcessorTotal;
        long idle = later.ProcessorIdle - earlier.ProcessorIdle;

        if (total <= 0 || idle < 0 || idle > total)
        {
            throw new EngineFailureException($"The processors' time read as {idle} idle of {total} between two readings, which gives no load.");
        }

        if (later.MemoryTotal <= 0 || later.MemoryAvailable < 0 || later.ProcessorCount <= 0)
        {
            throw new EngineFailureException(
                $"The memory read as {later.MemoryAvailable} available of {later.MemoryTotal}, on {later.ProcessorCount} processors, which gives no room.");
        }

        return new MachineRoom(later.ProcessorCount, 1 - ((double)idle / total), later.MemoryTotal, later.MemoryAvailable, reserved, recorded);
    }

    /// <summary>The room a run never measured asks for on this machine.</summary>
    public ResourceDemand UnmeasuredDemand => new(
        ProcessorCount * UnmeasuredProcessorShare, Math.Min(UnmeasuredMemoryEnough, (long)(MemoryTotal * UnmeasuredMemoryShare)));

    /// <summary>
    /// Whether a run of the demand given fits: fewer processors than are free, so a run never measured starts where the
    /// processors are under three-quarters busy, and no more memory than is free.
    /// </summary>
    public bool Fits(ResourceDemand demand) => demand.Processors < ProcessorsFree && demand.Memory <= MemoryFree;

    /// <summary>The room, and what a run of the demand given asks for, as a wait's line says them.</summary>
    public string Describe(ResourceDemand demand) => string.Create(
        CultureInfo.InvariantCulture,
        $"its processors were {ProcessorBusy:0%} busy, reserved runs using {Recorded.Processors:0.#} of them, and {Reserved.Processors:0.#} of its " +
        $"{ProcessorCount} are reserved, where the run " +
        $"asks for {demand.Processors:0.#}, and {MemoryAvailable / Gigabyte:0.0} GB of its memory is available and " +
        $"{Reserved.Memory / Gigabyte:0.0} GB reserved of {MemoryTotal / Gigabyte:0.0} GB, where the run asks for {demand.Memory / Gigabyte:0.0} GB");
}
