namespace AlonSoft.DevWorkflows.Git;

/// <summary>Reads what the file system holds at a place, each read looking at the place itself and never where a link leads.</summary>
internal interface IPlaceReader
{
    /// <summary>Lists a folder's entries, each classified from its own entry.</summary>
    /// <param name="folder">The folder's full path.</param>
    /// <returns>Each entry's name and kind.</returns>
    IReadOnlyList<(string Name, FolderEntryKind Kind)> ReadFolder(string folder);

    /// <summary>Reads the target a link names, from the link itself.</summary>
    /// <param name="place">The place's full path.</param>
    /// <returns>The target, or null where the place isn't a link.</returns>
    string? ReadLinkTarget(string place);

    /// <summary>Reads a place's attributes.</summary>
    /// <param name="place">The place's full path: on Linux and macOS, of a place that isn't a link.</param>
    /// <returns>The attributes, or -1 where nothing is there.</returns>
    FileAttributes ReadAttributes(string place);
}
