namespace AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

/// <summary>What a path names in a repository's files or at a commit of its history.</summary>
public enum RepositoryEntryKind
{
    /// <summary>Nothing.</summary>
    None,

    /// <summary>A file.</summary>
    File,

    /// <summary>A folder.</summary>
    Folder,

    /// <summary>Something else, such as a submodule's commit.</summary>
    Other,
}
