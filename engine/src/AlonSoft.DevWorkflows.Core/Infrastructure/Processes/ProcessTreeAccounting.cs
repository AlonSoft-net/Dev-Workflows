namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>How a run's process tree was accounted for.</summary>
public enum ProcessTreeAccounting
{
    /// <summary>A Windows job object that held every process of the tree.</summary>
    JobObject,

    /// <summary>A Linux control group that held every process of the tree.</summary>
    ControlGroup,

    /// <summary>
    /// The resource usage of the children the engine waited for, with theirs: every process of the tree its parent waited
    /// for, and the peak memory of its largest process rather than of the tree.
    /// </summary>
    ChildrenUsage,
}
