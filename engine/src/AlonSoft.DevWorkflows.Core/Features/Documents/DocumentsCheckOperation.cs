using System.Buffers;
using System.Collections.Concurrent;
using System.Globalization;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>
/// <c>documents.check</c>: checks that every Markdown document's links and anchors resolve, and names each that doesn't.
/// </summary>
/// <remarks>
/// <para>
/// It reads each Markdown document under the root, past the folders excluded, outside its code blocks and its inline
/// code, and checks each link it gives:
/// </para>
/// <list type="bullet">
/// <item>
/// A relative link names a file or a folder that exists, and an anchor in it names a heading or an id its document
/// holds, as GitHub gives them. Its path is read without a query. A line link into a file GitHub shows as its source
/// names lines its file holds.
/// </item>
/// <item>
/// A link into the repository, at the release or at a branch the input names, is checked as a relative link is, since
/// the documents reach that branch with the commit checked. One at any other ref is checked as the repository's history
/// holds it: the history holds the ref, the ref the path, and the path's document the anchor or the lines.
/// </item>
/// <item>
/// A pinned document links into the repository at the release alone. A relative link in it fails, but one to an anchor
/// of its own, or one within the pinned folder that holds it. A pinned path names a document, or a folder that holds
/// one, and never the root.
/// </item>
/// <item>Any other address is left alone.</item>
/// </list>
/// </remarks>
internal sealed class DocumentsCheckOperation(IRepositorySource source) : IOperation<DocumentsCheckInput, DocumentsCheckResult>
{
    /// <summary>The operation's definition.</summary>
    public static OperationDefinition Operation { get; } = new(
        "documents.check",
        OperationEffect.Verification,
        [
            new DeclaredInput(DeclaredInputKind.Files, "**/*.md"),
            new DeclaredInput(DeclaredInputKind.ReferencedFiles, "the files and folders under the root the documents link to, ignored ones among them"),
            new DeclaredInput(DeclaredInputKind.History, "the tags and commits the documents link into the repository at"),
            new DeclaredInput(DeclaredInputKind.RepositoryState, "refs/remotes/origin/*, which a branch a link names is read through, and the origin remote's URL, which names the repository where none is given"),
            new DeclaredInput(DeclaredInputKind.Parameters, "root, repository, release, branches, pinnedPaths, excludedFolders"),
            new DeclaredInput(DeclaredInputKind.Environment, "git's system and global settings, such as core.excludesFile, which decide the documents listed"),
            new DeclaredInput(DeclaredInputKind.ImplementationVersion, "the engine's version"),
        ]);

    private const string HistoryName = "the repository";

    /// <inheritdoc />
    public OperationDefinition Definition => Operation;

    /// <inheritdoc />
    public async Task<DocumentsCheckResult> RunAsync(DocumentsCheckInput input, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(input);

        try
        {
            IRepositoryReader reader = await source.OpenAsync(input.Root, cancellationToken).ConfigureAwait(false);

            await using (reader.ConfigureAwait(false))
            {
                string repository = input.Repository.Length > 0
                    ? input.Repository
                    : GitHubRemote.ReadRepository(await reader.ReadOriginUrlAsync(cancellationToken).ConfigureAwait(false)) ?? string.Empty;
                Check check = new(reader, input, repository);
                return await check.RunAsync(cancellationToken).ConfigureAwait(false);
            }
        }
        catch (RepositoryReadException exception)
        {
            DocumentsCheckErrorKind kind = exception.Reason switch
            {
                RepositoryReadFailure.RootNotFound => DocumentsCheckErrorKind.RootNotFound,
                RepositoryReadFailure.ReaderUnavailable => DocumentsCheckErrorKind.GitUnavailable,
                _ => DocumentsCheckErrorKind.RepositoryUnreadable,
            };
            return new DocumentsCheckResult(0, 0, [], new DocumentsCheckError(kind, exception.Message));
        }
    }

    // One run of the check over one repository: its documents, what's been read of the files they link to and of the
    // history, and the problems found.
    private sealed class Check(IRepositoryReader reader, DocumentsCheckInput input, string repository)
    {
        private readonly string[] pinned = [.. input.PinnedPaths.Select(NormalizePinnedPath)];
        private readonly HashSet<string> pinnedNamed = new(StringComparer.Ordinal);
        private readonly HashSet<string> excluded = new(input.ExcludedFolders, StringComparer.OrdinalIgnoreCase);
        private readonly ConcurrentDictionary<string, Task<HashSet<string>?>> anchors = new(StringComparer.Ordinal);
        private readonly Dictionary<string, string?> commits = new(StringComparer.Ordinal);
        private readonly Dictionary<string, HashSet<string>> historyAnchors = new(StringComparer.Ordinal);
        private readonly List<DocumentProblem> problems = [];

        // The buffers of the documents' prose, which the run's threads share, and which go with the run: up to 64 MB, and 32
        // of each size.
        private readonly ArrayPool<byte> proseBuffers = ArrayPool<byte>.Create(64 * 1024 * 1024, 32);

        private int historyPrepared;

        public async Task<DocumentsCheckResult> RunAsync(CancellationToken cancellationToken)
        {
            IReadOnlyList<string> files = await reader.ListFilesAsync(".md", excluded, cancellationToken).ConfigureAwait(false);
            string[] documents = [.. files.Where(IsDocument).Order(StringComparer.Ordinal)];

            if (documents.Length == 0)
            {
                problems.Add(new DocumentProblem(
                    DocumentProblemKind.NoDocuments, null, null, null, $"{reader.RootPath} holds no Markdown document to check"));
            }

            ParsedDocument[] parsed = new ParsedDocument[documents.Length];
            await Parallel.ForAsync(0, documents.Length, cancellationToken, async (index, token) =>
            {
                parsed[index] = await ParseAsync(documents[index], token).ConfigureAwait(false);
            }).ConfigureAwait(false);

            int links = 0;

            foreach (ParsedDocument document in parsed)
            {
                links += document.Links.Count;
                await CheckDocumentAsync(document, cancellationToken).ConfigureAwait(false);
            }

            foreach (string pin in pinned.Where(pin => !pinnedNamed.Contains(pin)))
            {
                string message = pin is "." or ""
                    ? "A pinned path names the root, which would pin every document, where it names each document that ships, or its folder"
                    : $"The pinned path {pin} names no document the check reads, where a pinned path names a document, or a folder that holds one";
                problems.Add(new DocumentProblem(DocumentProblemKind.PinnedPath, null, null, null, message));
            }

            return new DocumentsCheckResult(documents.Length, links, problems, null);
        }

        // A Markdown document outside the folders excluded.
        private bool IsDocument(string path)
        {
            if (!Path.GetExtension(path).Equals(".md", StringComparison.OrdinalIgnoreCase))
            {
                return false;
            }

            string[] segments = path.Split('/');
            return !segments.Take(segments.Length - 1).Any(excluded.Contains);
        }

        private async Task<ParsedDocument> ParseAsync(string path, CancellationToken cancellationToken)
        {
            using RepositoryContent content = await reader.ReadFileAsync(path, cancellationToken).ConfigureAwait(false);
            ReadOnlySpan<byte> text = content.Span;
            DocumentLines lines = DocumentLines.Read(text);
            bool[] code = MarkdownCodeBlockParser.Parse(text, lines).MarkCodeLines(lines.Count);
            IReadOnlyList<MarkdownLink> links = MarkdownLinkParser.Parse(text, lines, code, proseBuffers, out _);
            anchors.TryAdd(path, Task.FromResult<HashSet<string>?>(MarkdownAnchorParser.Parse(text, lines, code)));

            // The history's reader takes a while to start, so it starts as the first link that reads the history is found.
            if (Volatile.Read(ref historyPrepared) == 0 && !IsPinned(path) && links.Any(link => ReadsHistory(RepositoryLink.Read(link.Target))))
            {
                if (Interlocked.Exchange(ref historyPrepared, 1) == 0)
                {
                    reader.PrepareHistoryReads();
                }
            }

            return new ParsedDocument(path, links);
        }

        private bool IsPinned(string path) => pinned.Any(pin => path == pin || path.StartsWith(pin + "/", StringComparison.Ordinal));

        // Whether a link from a document no pin holds reads the repository's history: a link into the repository at a ref
        // the working tree doesn't stand for.
        private bool ReadsHistory(RepositoryLink? linked) =>
            linked is not null
            && repository.Length > 0
            && linked.Repository.Equals(repository, StringComparison.OrdinalIgnoreCase)
            && !(input.Release.Length > 0 && linked.Reference == input.Release)
            && !input.Branches.Contains(linked.Reference, StringComparer.Ordinal);

        private async Task CheckDocumentAsync(ParsedDocument document, CancellationToken cancellationToken)
        {
            string name = document.Path;
            string[] pins = [.. pinned.Where(pin => name == pin || name.StartsWith(pin + "/", StringComparison.Ordinal))];
            bool isPinned = pins.Length > 0;
            pinnedNamed.UnionWith(pins);

            foreach (MarkdownLink link in document.Links)
            {
                Problem? problem = await CheckLinkAsync(document, link.Target, pins, isPinned, cancellationToken).ConfigureAwait(false);

                if (problem is { } found)
                {
                    int line = link.Line + 1;
                    string at = $"{name}:{line.ToString(CultureInfo.InvariantCulture)}";
                    problems.Add(new DocumentProblem(found.Kind, name, line, link.Target, $"{at} links to {link.Target}{found.Message}"));
                }
            }
        }

        private async Task<Problem?> CheckLinkAsync(ParsedDocument document, string target, string[] pins, bool isPinned, CancellationToken cancellationToken)
        {
            RepositoryLink? linked = RepositoryLink.Read(target);
            string resolved;
            string path;
            string? fragment;
            long lastLine;

            if (linked is not null && repository.Length > 0 && linked.Repository.Equals(repository, StringComparison.OrdinalIgnoreCase))
            {
                if (isPinned && (input.Release.Length == 0 || linked.Reference != input.Release))
                {
                    return new Problem(
                        DocumentProblemKind.PinnedRef,
                        $", and a pinned document links into {repository} at its release, {input.Release}, alone");
                }

                path = linked.Path;
                fragment = linked.Fragment;
                lastLine = LinkTarget.ReadLinkedLine(path, linked.Query, fragment);

                if (!(input.Release.Length > 0 && linked.Reference == input.Release) && !input.Branches.Contains(linked.Reference, StringComparer.Ordinal))
                {
                    return await CheckHistoryLinkAsync(linked, lastLine, cancellationToken).ConfigureAwait(false);
                }

                resolved = RepositoryPath.Resolve(string.Empty, Uri.UnescapeDataString(path));
            }
            else if (LinkTarget.HasScheme(target))
            {
                return null;
            }
            else
            {
                int hash = target.IndexOf('#', StringComparison.Ordinal);
                path = hash < 0 ? target : target[..hash];
                fragment = hash < 0 ? null : target[(hash + 1)..];
                int question = path.IndexOf('?', StringComparison.Ordinal);
                string? query = question < 0 ? null : path[(question + 1)..];
                path = question < 0 ? path : path[..question];
                lastLine = LinkTarget.ReadLinkedLine(path, query, fragment);
                resolved = path.Length > 0
                    ? RepositoryPath.Resolve(RepositoryPath.FolderOf(document.Path), Uri.UnescapeDataString(path))
                    : document.Path;

                if (isPinned && path.Length > 0 && !pins.Any(pin => pin != document.Path && resolved.StartsWith(pin + "/", StringComparison.Ordinal)))
                {
                    string exception = pins.Any(pin => pin != document.Path) ? "within the pinned folder that holds it" : "to an anchor of its own";
                    return new Problem(
                        DocumentProblemKind.PinnedRelative,
                        $" relatively, where a pinned document links into {repository} absolutely, at its release, {input.Release}, except {exception}");
                }
            }

            // A link resolves within the root's folder alone, and a null character is in no path, on any system or in git.
            RepositoryEntryKind kind = !RepositoryPath.IsWithinRoot(resolved) || resolved.Contains('\0', StringComparison.Ordinal)
                ? RepositoryEntryKind.None
                : reader.ReadEntryKind(resolved);

            if (kind == RepositoryEntryKind.None)
            {
                return new Problem(DocumentProblemKind.MissingPath, $", and {path} doesn't exist");
            }

            if (lastLine > 0)
            {
                long lineCount = 0;

                if (kind == RepositoryEntryKind.File)
                {
                    using RepositoryContent content = await reader.ReadFileAsync(resolved, cancellationToken).ConfigureAwait(false);
                    lineCount = DocumentLines.CountLines(content.Span);
                }

                return lineCount < lastLine
                    ? new Problem(DocumentProblemKind.MissingLine, $", and its document has {lineCount.ToString(CultureInfo.InvariantCulture)} lines, fewer than line {lastLine.ToString(CultureInfo.InvariantCulture)}")
                    : null;
            }

            if (!string.IsNullOrEmpty(fragment) && resolved.EndsWith(".md", StringComparison.Ordinal))
            {
                HashSet<string>? held = await ReadAnchorsAsync(resolved, kind, cancellationToken).ConfigureAwait(false);

                if (held is null || !held.Contains(fragment))
                {
                    return new Problem(DocumentProblemKind.MissingAnchor, $", and its document doesn't have a heading or id #{fragment}");
                }
            }

            return null;
        }

        // The anchors of a document in the working tree, read once. A folder holds none.
        private Task<HashSet<string>?> ReadAnchorsAsync(string path, RepositoryEntryKind kind, CancellationToken cancellationToken)
        {
            if (kind != RepositoryEntryKind.File)
            {
                return Task.FromResult<HashSet<string>?>(null);
            }

            return anchors.GetOrAdd(path, async key =>
            {
                using RepositoryContent content = await reader.ReadFileAsync(key, cancellationToken).ConfigureAwait(false);
                return ParseAnchors(content.Span);
            });
        }

        private static HashSet<string> ParseAnchors(ReadOnlySpan<byte> text)
        {
            DocumentLines lines = DocumentLines.Read(text);
            bool[] code = MarkdownCodeBlockParser.Parse(text, lines).MarkCodeLines(lines.Count);
            return MarkdownAnchorParser.Parse(text, lines, code);
        }

        // What's wrong with a link into the repository at a ref its history is read at, or null.
        private async Task<Problem?> CheckHistoryLinkAsync(RepositoryLink linked, long lastLine, CancellationToken cancellationToken)
        {
            string reference = linked.Reference;

            if (!ReferenceName.IsServed(reference))
            {
                return new Problem(DocumentProblemKind.MissingRef, $", and {HistoryName}'s history doesn't hold {reference}");
            }

            if (!reader.HoldsHistory)
            {
                throw new RepositoryReadException(
                    $"{reader.RootPath} is in no git repository, so {repository}'s history can't be read at {reference}, where a link names it");
            }

            if (!commits.TryGetValue(reference, out string? commit))
            {
                commit = await reader.ReadCommitAsync(reference, cancellationToken).ConfigureAwait(false);
                commits[reference] = commit;
            }

            if (commit is null)
            {
                return new Problem(DocumentProblemKind.MissingRef, $", and {HistoryName}'s history doesn't hold {reference}");
            }

            string objectPath = RepositoryPath.Resolve(string.Empty, Uri.UnescapeDataString(linked.Path));

            if (!RepositoryPath.IsWithinRoot(objectPath))
            {
                return new Problem(DocumentProblemKind.MissingPath, $", and {linked.Path} doesn't exist at {reference}");
            }

            string key = $"{commit}:{objectPath}";
            bool wantsAnchors = !string.IsNullOrEmpty(linked.Fragment) && linked.Path.EndsWith(".md", StringComparison.Ordinal);
            bool readContent = lastLine > 0 || (wantsAnchors && !historyAnchors.ContainsKey(key));
            using RepositoryObject found = await reader.ReadObjectAsync(commit, objectPath, readContent, cancellationToken).ConfigureAwait(false);

            if (found.Kind == RepositoryEntryKind.None)
            {
                return new Problem(DocumentProblemKind.MissingPath, $", and {linked.Path} doesn't exist at {reference}");
            }

            if (lastLine > 0)
            {
                long lineCount = found.Kind == RepositoryEntryKind.File && found.Content is not null ? DocumentLines.CountLines(found.Content.Span) : 0;

                return lineCount < lastLine
                    ? new Problem(DocumentProblemKind.MissingLine, $", and its document at {reference} has {lineCount.ToString(CultureInfo.InvariantCulture)} lines, fewer than line {lastLine.ToString(CultureInfo.InvariantCulture)}")
                    : null;
            }

            if (wantsAnchors && found.Kind == RepositoryEntryKind.File)
            {
                if (!historyAnchors.TryGetValue(key, out HashSet<string>? held))
                {
                    RepositoryContent content = found.Content
                        ?? throw new InvalidOperationException($"git gave no content for {objectPath} at {reference} under {reader.RootPath}.");
                    held = ParseAnchors(content.Span);
                    historyAnchors[key] = held;
                }

                if (!held.Contains(linked.Fragment!))
                {
                    return new Problem(DocumentProblemKind.MissingAnchor, $", and its document at {reference} doesn't have a heading or id #{linked.Fragment}");
                }
            }

            return null;
        }

        // A pinned path as the check compares it: forward slashes, no trailing slash, and no leading ./.
        private static string NormalizePinnedPath(string path)
        {
            string normalized = path.Replace('\\', '/').TrimEnd('/');

            while (normalized.StartsWith("./", StringComparison.Ordinal))
            {
                normalized = normalized[2..];
            }

            return normalized;
        }
    }

    private sealed record ParsedDocument(string Path, IReadOnlyList<MarkdownLink> Links);

    // A link's problem: its kind, and what follows the link in its message.
    private readonly record struct Problem(DocumentProblemKind Kind, string Message);
}
