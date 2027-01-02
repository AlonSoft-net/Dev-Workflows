namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>How a run's process tree was accounted for.</summary>
public enum ProcessTreeAccounting
{
    /// <summary>A Windows job object that held every process of the tree.</summary>
    JobObject,

    /// <summary>A Linux control group that held every process of the tree.</summary>
    ControlGroup,

    /// <summary>
    /// The run's process group: the processor time of every process of the tree its parent waited for, with that of the
    /// group's processes no one waited for as the run's process ends, and the most memory the group's processes held
    /// together at a reading of them, or its largest process's. A process that left the group, or ended with no one in
    /// it waiting for it, counts only as far as a reading of the group saw it.
    /// </summary>
    ProcessGroup,
}
