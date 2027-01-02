using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

namespace AlonSoft.DevWorkflows.Tests.Support.Repositories;

/// <summary>
/// A repository held in memory: its files by path, the folders their paths give, and its history's commits, each with
/// its files, and the refs that name them.
/// </summary>
public sealed class InMemoryRepository : IRepositorySource, IRepositoryReader
{
    private readonly Dictionary<string, byte[]> files = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> refs = new(StringComparer.Ordinal);
    private readonly Dictionary<string, Dictionary<string, byte[]>> commits = new(StringComparer.Ordinal);

    /// <inheritdoc />
    public string RootPath { get; init; } = "/example";

    /// <inheritdoc />
    public bool HoldsHistory { get; init; } = true;

    /// <summary>The URL of the repository's origin remote, or null where it has none.</summary>
    public string? OriginUrl { get; init; }

    /// <summary>The refs the history was asked for, in order.</summary>
    public List<string> RefsRead { get; } = [];

    /// <summary>The exception opening the repository throws, or null where it opens.</summary>
    public RepositoryReadException? Refusal { get; init; }

    /// <summary>Adds a file to the working tree.</summary>
    public InMemoryRepository With(string path, string text)
    {
        files[path] = Encoding.UTF8.GetBytes(text);
        return this;
    }

    /// <summary>Adds a commit, with its files, named by the refs given.</summary>
    public InMemoryRepository WithCommit(string commit, IReadOnlyDictionary<string, string> committed, params string[] names)
    {
        commits[commit] = committed.ToDictionary(pair => pair.Key, pair => Encoding.UTF8.GetBytes(pair.Value), StringComparer.Ordinal);
        refs[commit] = commit;

        foreach (string name in names)
        {
            refs[name] = commit;
        }

        return this;
    }

    /// <inheritdoc />
    public ValueTask<IRepositoryReader> OpenAsync(string root, CancellationToken cancellationToken) =>
        Refusal is null ? ValueTask.FromResult<IRepositoryReader>(this) : ValueTask.FromException<IRepositoryReader>(Refusal);

    /// <inheritdoc />
    public ValueTask<IReadOnlyList<string>> ListFilesAsync(string extension, IReadOnlySet<string> skippedFolders, CancellationToken cancellationToken) =>
        ValueTask.FromResult<IReadOnlyList<string>>([.. files.Keys.Where(path => path.EndsWith(extension, StringComparison.OrdinalIgnoreCase))]);

    /// <inheritdoc />
    public RepositoryEntryKind ReadEntryKind(string path) =>
        files.ContainsKey(path) ? RepositoryEntryKind.File
        : path.Length == 0 || files.Keys.Any(file => file.StartsWith(path + "/", StringComparison.Ordinal)) ? RepositoryEntryKind.Folder
        : RepositoryEntryKind.None;

    /// <inheritdoc />
    public ValueTask<RepositoryContent> ReadFileAsync(string path, CancellationToken cancellationToken) =>
        files.TryGetValue(path, out byte[]? bytes)
            ? ValueTask.FromResult(RepositoryContent.Copy(bytes))
            : throw new FileNotFoundException($"The repository in memory holds no file {path}.");

    /// <inheritdoc />
    public void PrepareHistoryReads() => HistoryPrepared = true;

    /// <summary>Whether the check said a read of the history is to come.</summary>
    public bool HistoryPrepared { get; private set; }

    /// <inheritdoc />
    public ValueTask<string?> ReadCommitAsync(string reference, CancellationToken cancellationToken)
    {
        RefsRead.Add(reference);
        return ValueTask.FromResult(refs.GetValueOrDefault(reference));
    }

    /// <inheritdoc />
    public ValueTask<string?> ReadOriginUrlAsync(CancellationToken cancellationToken) => ValueTask.FromResult(OriginUrl);

    /// <inheritdoc />
    public ValueTask<RepositoryObject> ReadObjectAsync(string commit, string path, bool readContent, CancellationToken cancellationToken)
    {
        Dictionary<string, byte[]> committed = commits[commit];

        if (committed.TryGetValue(path, out byte[]? bytes))
        {
            return ValueTask.FromResult(new RepositoryObject(RepositoryEntryKind.File, readContent ? RepositoryContent.Copy(bytes) : null));
        }

        bool folder = path.Length == 0 || committed.Keys.Any(file => file.StartsWith(path + "/", StringComparison.Ordinal));
        return ValueTask.FromResult(new RepositoryObject(folder ? RepositoryEntryKind.Folder : RepositoryEntryKind.None, null));
    }

    /// <inheritdoc />
    public ValueTask DisposeAsync() => ValueTask.CompletedTask;
}
