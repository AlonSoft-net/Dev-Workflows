namespace AlonSoft.DevWorkflows.Git;

/// <summary>Reads what the file system holds at a place, from the file system itself.</summary>
internal sealed class FileSystemPlaceReader : IPlaceReader
{
    /// <summary>The reader, which holds no state.</summary>
    public static FileSystemPlaceReader Instance { get; } = new();

    /// <inheritdoc />
    public IReadOnlyList<(string Name, FolderEntryKind Kind)> ReadFolder(string folder) => FolderListing.Read(folder);

    /// <inheritdoc />
    public string? ReadLinkTarget(string place) => new FileInfo(place).LinkTarget;

    /// <inheritdoc />
    public FileAttributes ReadAttributes(string place) => new FileInfo(place).Attributes;
}
