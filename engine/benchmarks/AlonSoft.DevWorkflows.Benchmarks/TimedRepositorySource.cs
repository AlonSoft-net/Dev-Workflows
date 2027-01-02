using System.Collections.Concurrent;
using System.Diagnostics;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

namespace AlonSoft.DevWorkflows.Benchmarks;

/// <summary>
/// Opens repositories through another source, and records when each of git's reads runs and which documents the check
/// reads: the open, the listing, the origin's address and each read of the history are git's, and the rest is the
/// check's own.
/// </summary>
internal sealed class TimedRepositorySource(IRepositorySource source) : IRepositorySource
{
    private readonly ConcurrentBag<(long Started, long Ended)> gitReads = [];
    private readonly ConcurrentDictionary<string, int> documents = new(StringComparer.Ordinal);
    private IReadOnlySet<string> listed = new HashSet<string>();

    /// <summary>The documents the check listed and read, each path with its size in bytes.</summary>
    public IReadOnlyDictionary<string, int> Documents => documents;

    /// <inheritdoc />
    public async ValueTask<IRepositoryReader> OpenAsync(string root, CancellationToken cancellationToken)
    {
        IRepositoryReader reader = await TimeAsync(() => source.OpenAsync(root, cancellationToken)).ConfigureAwait(false);
        return new TimedRepositoryReader(this, reader);
    }

    /// <summary>Forgets what the runs before recorded.</summary>
    public void Clear()
    {
        gitReads.Clear();
        documents.Clear();
    }

    /// <summary>The time in which at least one of git's reads ran, between two timestamps.</summary>
    public TimeSpan ReadGitTime(long started, long ended)
    {
        long covered = 0;
        long reached = started;

        foreach ((long readStarted, long readEnded) in gitReads.Where(read => read.Ended > started && read.Started < ended).OrderBy(read => read.Started))
        {
            long from = Math.Max(readStarted, reached);
            long to = Math.Min(readEnded, ended);

            if (to > from)
            {
                covered += to - from;
                reached = to;
            }
        }

        return TimeSpan.FromSeconds((double)covered / Stopwatch.Frequency);
    }

    private async ValueTask<T> TimeAsync<T>(Func<ValueTask<T>> read)
    {
        long started = Stopwatch.GetTimestamp();

        try
        {
            return await read().ConfigureAwait(false);
        }
        finally
        {
            gitReads.Add((started, Stopwatch.GetTimestamp()));
        }
    }

    private sealed class TimedRepositoryReader(TimedRepositorySource owner, IRepositoryReader reader) : IRepositoryReader
    {
        public string RootPath => reader.RootPath;

        public bool HoldsHistory => reader.HoldsHistory;

        public async ValueTask<IReadOnlyList<string>> ListFilesAsync(string extension, IReadOnlySet<string> skippedFolders, CancellationToken cancellationToken)
        {
            IReadOnlyList<string> files = await owner.TimeAsync(() => reader.ListFilesAsync(extension, skippedFolders, cancellationToken)).ConfigureAwait(false);
            owner.listed = new HashSet<string>(files, StringComparer.Ordinal);
            return files;
        }

        public RepositoryEntryKind ReadEntryKind(string path) => reader.ReadEntryKind(path);

        public async ValueTask<RepositoryContent> ReadFileAsync(string path, CancellationToken cancellationToken)
        {
            RepositoryContent content = await reader.ReadFileAsync(path, cancellationToken).ConfigureAwait(false);

            if (owner.listed.Contains(path))
            {
                owner.documents[path] = content.Length;
            }

            return content;
        }

        public void PrepareHistoryReads() => reader.PrepareHistoryReads();

        public ValueTask<string?> ReadCommitAsync(string reference, CancellationToken cancellationToken) =>
            owner.TimeAsync(() => reader.ReadCommitAsync(reference, cancellationToken));

        public ValueTask<string?> ReadOriginUrlAsync(CancellationToken cancellationToken) =>
            owner.TimeAsync(() => reader.ReadOriginUrlAsync(cancellationToken));

        public ValueTask<RepositoryObject> ReadObjectAsync(string commit, string path, bool readContent, CancellationToken cancellationToken) =>
            owner.TimeAsync(() => reader.ReadObjectAsync(commit, path, readContent, cancellationToken));

        public async ValueTask DisposeAsync() =>
            _ = await owner.TimeAsync(async () =>
            {
                await reader.DisposeAsync().ConfigureAwait(false);
                return true;
            }).ConfigureAwait(false);
    }
}
