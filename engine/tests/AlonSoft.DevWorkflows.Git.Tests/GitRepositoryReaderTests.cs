using System.Buffers;
using System.Diagnostics;
using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Git.Tests;

public sealed class GitRepositoryReaderTests
{
    private static readonly HashSet<string> Skipped = new(["node_modules"], StringComparer.OrdinalIgnoreCase);

    [Fact]
    public async Task ListsTheDocumentsGitHoldsPastAnIgnoredFolderAndADeletedDocument()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write(".gitignore", "build/\n").Write("README.md", "# Sample").Write("gone.md", "# Gone").Write("notes.txt", "notes");
        repository.Commit("documents");
        File.Delete(Path.Combine(repository.Folder, "gone.md"));
        repository.Write("docs/guide.md", "# Guide").Write("build/notes.md", "# Built").Write("docs/UPPER.MD", "# Upper");

        await using IRepositoryReader reader = await OpenAsync(repository.Folder);
        IReadOnlyList<string> files = await reader.ListFilesAsync(".md", Skipped, TestContext.Current.CancellationToken);

        Assert.Equal(["README.md", "docs/UPPER.MD", "docs/guide.md"], files.Order(StringComparer.Ordinal));
    }

    [Fact]
    public async Task WalksARootItsRepositoryIgnoresAsAFolderOfItsOwnPastTheFoldersSkipped()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write(".gitignore", "copies/\n").Write("README.md", "# Sample");
        repository.Commit("documents");
        repository.Write("copies/plain/README.md", "# Copy").Write("copies/plain/.claude/skills/SKILL.md", "# Skill")
            .Write("copies/plain/Node_Modules/package/notes.md", "# Package").Write("copies/plain/notes.txt", "notes");

        await using IRepositoryReader reader = await OpenAsync(Path.Combine(repository.Folder, "copies", "plain"));
        IReadOnlyList<string> files = await reader.ListFilesAsync(".md", Skipped, TestContext.Current.CancellationToken);

        Assert.Equal([".claude/skills/SKILL.md", "README.md"], files.Order(StringComparer.Ordinal));
    }

    [Fact]
    public async Task ReadsFilesFoldersAndTheirBytes()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("docs/guide.md", "# Guide\n");

        await using IRepositoryReader reader = await OpenAsync(repository.Folder);
        using RepositoryContent content = await reader.ReadFileAsync("docs/guide.md", TestContext.Current.CancellationToken);

        Assert.Equal(
            (RepositoryEntryKind.File, RepositoryEntryKind.Folder, RepositoryEntryKind.Folder, RepositoryEntryKind.None, "# Guide\n"),
            (reader.ReadEntryKind("docs/guide.md"), reader.ReadEntryKind("docs"), reader.ReadEntryKind(""), reader.ReadEntryKind("docs/missing.md"),
                Encoding.UTF8.GetString(content.Span)));
    }

    [Fact]
    public async Task ReadsARefAsTheOriginsBranchOfThatNameAndOtherwiseATagACommitOrALocalBranch()
    {
        using GitTestRepository origin = GitTestRepository.Create();
        origin.Write("README.md", "# First\n");
        string first = origin.Commit("first");
        origin.Git("tag", "v1.0.0");
        origin.Write("README.md", "# Second\n\n## Kept\n").Write("docs/guide.md", "# Guide");
        string second = origin.Commit("second");
        origin.Git("branch", "topic");

        using GitTestRepository clone = GitTestRepository.Create();
        clone.Git("remote", "add", "origin", origin.Folder);
        clone.Git("fetch", "--quiet", "origin");
        clone.Git("branch", "topic", first);

        await using IRepositoryReader reader = await OpenAsync(clone.Folder);
        CancellationToken cancellation = TestContext.Current.CancellationToken;

        Assert.Equal(
            (second, first, first, (string?)null, (string?)null),
            (await reader.ReadCommitAsync("topic", cancellation), await reader.ReadCommitAsync("v1.0.0", cancellation),
                await reader.ReadCommitAsync(first, cancellation), await reader.ReadCommitAsync("v9.9.9", cancellation),
                await reader.ReadCommitAsync("two words", cancellation)));
    }

    [Fact]
    public async Task ReadsWhatAPathNamesAtACommitAndAFilesContent()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n## Kept\n").Write("docs/guide.md", "# Guide");
        string commit = repository.Commit("documents");
        CancellationToken cancellation = TestContext.Current.CancellationToken;

        await using IRepositoryReader reader = await OpenAsync(repository.Folder);
        using RepositoryObject file = await reader.ReadObjectAsync(commit, "README.md", readContent: true, cancellation);
        using RepositoryObject unread = await reader.ReadObjectAsync(commit, "docs/guide.md", readContent: false, cancellation);
        using RepositoryObject folder = await reader.ReadObjectAsync(commit, "docs", readContent: true, cancellation);
        using RepositoryObject root = await reader.ReadObjectAsync(commit, "", readContent: false, cancellation);
        using RepositoryObject missing = await reader.ReadObjectAsync(commit, "docs/missing.md", readContent: true, cancellation);

        Assert.Equal("# Sample\n\n## Kept\n", Encoding.UTF8.GetString(file.Content!.Span));
        Assert.Equal(
            (RepositoryEntryKind.File, RepositoryEntryKind.File, true, RepositoryEntryKind.Folder, RepositoryEntryKind.Folder, RepositoryEntryKind.None),
            (file.Kind, unread.Kind, unread.Content is null, folder.Kind, root.Kind, missing.Kind));
    }

    [Fact]
    public async Task ARootThatDoesntExistIsRefusedNamingIt()
    {
        string root = Path.Combine(AppContext.BaseDirectory, "repositories", "missing-" + Guid.NewGuid().ToString("N"));

        RepositoryReadException refusal = await Assert.ThrowsAsync<RepositoryReadException>(async () => await OpenAsync(root));

        Assert.Equal((RepositoryReadFailure.RootNotFound, $"The root {root} isn't a folder that exists."), (refusal.Reason, refusal.Message));
    }

    [Fact]
    public async Task ARepositoryGitCantReadIsRefusedWithGitsExitCodeAndMessage()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        File.WriteAllText(Path.Combine(repository.Folder, ".git", "config"), "[core\nbroken");

        RepositoryReadException refusal = await Assert.ThrowsAsync<RepositoryReadException>(async () => await OpenAsync(repository.Folder));

        Assert.Equal(RepositoryReadFailure.Unreadable, refusal.Reason);
        Assert.StartsWith($"git couldn't tell whether {repository.Folder} is in a working tree, exiting with 128: ", refusal.Message, StringComparison.Ordinal);
        Assert.Contains("bad config", refusal.Message, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData("HEAD@{99999}", null)]
    [InlineData("dev@{upstream}", null)]
    [InlineData(null, "../README.md")]
    public async Task AReadThatEndsGitIsARefusalAndEveryLaterReadRefusesNamingWhy(string? reference, string? path)
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n");
        string commit = repository.Commit("documents");
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        await using IRepositoryReader reader = await OpenAsync(repository.Folder);

        RepositoryReadException ended = await Assert.ThrowsAsync<RepositoryReadException>(async () =>
        {
            if (reference is not null)
            {
                await reader.ReadCommitAsync(reference, cancellation);
            }
            else
            {
                using RepositoryObject _ = await reader.ReadObjectAsync(commit, path!, readContent: false, cancellation);
            }
        });
        RepositoryReadException later = await Assert.ThrowsAsync<RepositoryReadException>(async () => await reader.ReadCommitAsync("dev", cancellation));

        Assert.StartsWith($"git cat-file in {repository.Folder} ended, exiting with 128, before its answer: fatal: ", ended.Message, StringComparison.Ordinal);
        Assert.StartsWith($"git cat-file in {repository.Folder} can't read ", later.Message, StringComparison.Ordinal);
        Assert.Contains("since it stopped when the read of ", later.Message, StringComparison.Ordinal);
    }

    [Fact]
    public async Task AReadCancelledPartwayStopsGitAndEveryLaterReadRefuses()
    {
        using GitTestRepository repository = GitTestRepository.Create();

        // Far more than the reader's buffer holds, so the read has its answer to read still as it's cancelled.
        repository.Write("large.txt", new string('x', 32 * 1024 * 1024));
        string commit = repository.Commit("a large file");
        string blob = repository.Git("rev-parse", $"{commit}:large.txt");
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        using CancellationTokenSource cancelling = CancellationTokenSource.CreateLinkedTokenSource(cancellation);

        // The read is cancelled as it rents its content's buffer, after git's header, and its next part finds it cancelled.
        GitObjectReader objects = new(repository.Folder, new PoolActingAtRent(cancelling.Cancel));
        using Process git = Process.GetProcessById(objects.ProcessId);
        Task<RepositoryContent> read = objects.ReadContentAsync(blob, cancelling.Token);

        await Assert.ThrowsAnyAsync<OperationCanceledException>(async () => (await read).Dispose());
        RepositoryReadException later = await Assert.ThrowsAsync<RepositoryReadException>(async () => await objects.ReadInfoAsync("dev", cancellation));
        await objects.DisposeAsync();

        Assert.True(git.HasExited, "git cat-file still runs after its reader was disposed.");
        Assert.Equal($"git cat-file in {repository.Folder} can't read dev, since it stopped when the read of {blob} was cancelled.", later.Message);
    }

    [Fact]
    public async Task AReadRunningAsItsReaderIsDisposedIsARefusalNamingTheStop()
    {
        using GitTestRepository repository = GitTestRepository.Create();

        // Far more than the reader's buffer holds, so the read has its answer to read still as its reader is disposed.
        repository.Write("large.txt", new string('x', 32 * 1024 * 1024));
        string commit = repository.Commit("a large file");
        string blob = repository.Git("rev-parse", $"{commit}:large.txt");
        // The reader is disposed as the read rents its content's buffer, after git's header, while the read holds its turn.
        GitObjectReader objects = null!;
        Task disposing = Task.CompletedTask;
        objects = new(repository.Folder, new PoolActingAtRent(() => disposing = objects.DisposeAsync().AsTask()));
        using Process git = Process.GetProcessById(objects.ProcessId);
        Task<RepositoryContent> read = objects.ReadContentAsync(blob, TestContext.Current.CancellationToken);

        RepositoryReadException refusal = await Assert.ThrowsAsync<RepositoryReadException>(async () => (await read).Dispose());
        await disposing;
        Assert.True(git.HasExited, "git cat-file still runs after its reader was disposed.");
        Assert.Equal($"git cat-file in {repository.Folder} can't read {blob}, since it stopped when its reader was disposed.", refusal.Message);
    }

    [Fact]
    public void GitsErrorOutputIsQuotedInPartAndSaysWhereItsCut()
    {
        string written = string.Concat(Enumerable.Repeat("error: a loop\n", 800_000));

        string quoted = new GitRun(128, [], written).ErrorText;

        Assert.True(quoted.Length < 2100, $"The quote holds {quoted.Length} characters.");
        Assert.EndsWith($"… (cut here, of {written.Length} characters git wrote)", quoted, StringComparison.Ordinal);
        Assert.StartsWith("error: a loop error: a loop", quoted, StringComparison.Ordinal);
        Assert.Equal("fatal: short and whole", new GitRun(128, [], "fatal: short\n  and whole\n").ErrorText);
    }

    [Theory]
    [InlineData(2000)]
    [InlineData(8000)]
    public void GitsErrorOutputIsCutBetweenCharacters(int cut)
    {
        // A character outside the basic plane, two UTF-16 units, across the cut of the quote at 2000 units or of the text
        // it's made from at 8000. Before the cut at 8000, runs of spaces keep the quote itself under 2000 units.
        string before = cut == 2000
            ? new string('a', cut - 1)
            : string.Concat(Enumerable.Repeat("a         ", 799)) + new string('a', cut - 1 - 7990);
        string written = before + "\U0001F600" + new string('b', 9000);

        string quoted = new GitRun(128, [], written).ErrorText;
        string kept = quoted[..quoted.IndexOf('…', StringComparison.Ordinal)];

        Assert.False(char.IsHighSurrogate(kept[^1]), $"The quote ends with half of a character, after {kept.Length} units.");
        Assert.EndsWith("aaaaaaaaa", kept, StringComparison.Ordinal);
    }

    [Fact]
    public async Task APathWithANullCharacterNamesNothing()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample");
        await using IRepositoryReader reader = await OpenAsync(repository.Folder);

        Assert.Equal(RepositoryEntryKind.None, reader.ReadEntryKind("a\0b.md"));
    }

    [Fact]
    public async Task APathOutsideTheRootsFolderNamesNothingAndIsNotRead()
    {
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("README.md", "# Outside");
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample");
        await using IRepositoryReader reader = await OpenAsync(repository.Folder);
        string[] paths = [$"../{Path.GetFileName(outside.Folder)}/README.md", Path.Combine(outside.Folder, "README.md")];

        foreach (string path in paths)
        {
            Assert.Equal(RepositoryEntryKind.None, reader.ReadEntryKind(path));
            RepositoryReadException refusal = await Assert.ThrowsAsync<RepositoryReadException>(async () => await reader.ReadFileAsync(path, TestContext.Current.CancellationToken));
            Assert.Equal($"{path} resolves outside the root {repository.Folder}, where no file of the repository is.", refusal.Message);
        }
    }

    [Fact]
    public async Task ReadsTheOriginsUrlAndNoneWhereTheRepositoryHasNoOrigin()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample");
        repository.Commit("documents");
        CancellationToken cancellation = TestContext.Current.CancellationToken;

        await using IRepositoryReader without = await OpenAsync(repository.Folder);
        string? none = await without.ReadOriginUrlAsync(cancellation);
        repository.Git("remote", "add", "origin", "git@github.com:sample-org/sample.git");
        await using IRepositoryReader with = await OpenAsync(repository.Folder);

        Assert.Equal(((string?)null, "git@github.com:sample-org/sample.git"), (none, await with.ReadOriginUrlAsync(cancellation)));
    }

    [Fact]
    public async Task AReadLooksAtNoPlaceOutsideTheRoot()
    {
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("doc.md", "# Doc\n");
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("in/file.md", "# File\n").Write("in/deep/x.md", "# X\n");
        string root = repository.Folder;
        MakeLinkOrSkip(Path.Combine(root, "abs"), Path.Combine(root, "in"), folder: true);
        MakeLinkOrSkip(Path.Combine(root, "absroot"), root, folder: true);
        MakeLinkOrSkip(Path.Combine(root, "x"), Path.Combine("..", Path.GetFileName(root), "in", "file.md"), folder: false);
        MakeLinkOrSkip(Path.Combine(root, "in", "back"), "..", folder: true);
        MakeLinkOrSkip(Path.Combine(root, "d"), Path.Combine("in", "deep"), folder: true);
        MakeLinkOrSkip(Path.Combine(root, "out"), Path.Combine(outside.Folder, "doc.md"), folder: false);
        MakeLinkOrSkip(Path.Combine(root, "outdir"), outside.Folder, folder: true);
        MakeLinkOrSkip(Path.Combine(root, "up"), Path.Combine("..", Path.GetFileName(outside.Folder), "doc.md"), folder: false);
        string realRoot = GitRepositoryReader.ReadRealRootPath(root);
        RecordingPlaceReader places = new();
        await using GitRepositoryReader reader = new(root, realRoot, listing: null, inRepository: false, ArrayPool<byte>.Shared, places);

        (string Path, RepositoryEntryKind Kind)[] read =
            [.. new[] { "abs", "abs/file.md", "absroot", "absroot/in/file.md", "x", "in/back", "in/back/in/file.md", "d", "d/x.md", "out", "outdir", "outdir/doc.md", "up" }
                .Select(path => (path, reader.ReadEntryKind(path)))];

        RepositoryEntryKind folder = RepositoryEntryKind.Folder, file = RepositoryEntryKind.File, none = RepositoryEntryKind.None;
        Assert.Equal(
            [("abs", folder), ("abs/file.md", file), ("absroot", folder), ("absroot/in/file.md", file), ("x", file), ("in/back", folder), ("in/back/in/file.md", file), ("d", folder), ("d/x.md", file), ("out", none), ("outdir", none), ("outdir/doc.md", none), ("up", none)],
            read);
        string[] lookedOutside = [.. places.Looked.Where(place => !Contains(realRoot, place) && !Contains(place, realRoot) && !Contains(place, root))];
        Assert.True(lookedOutside.Length == 0, $"The reader looked outside the root, at {string.Join(", ", lookedOutside)}.");
        string[] linksUnread = [.. new[] { "abs", "absroot", "x", "in/back", "d", "out", "outdir", "up" }
            .Where(link => !places.LinksRead.Contains(Path.Combine(realRoot, link.Replace('/', Path.DirectorySeparatorChar))))];
        Assert.True(linksUnread.Length == 0, $"The reader told these links apart otherwise than from the links themselves: {string.Join(", ", linksUnread)}.");
        Assert.True(places.AttributesOfLinks.IsEmpty, $"The reader read the attributes of a link, which follows it: {string.Join(", ", places.AttributesOfLinks)}.");
    }

    [Fact]
    public void AListingTellsALinkFromItsOwnEntryWhereverItLeads()
    {
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("doc.md", "# Doc\n");
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("doc.md", "# Doc\n").Write("in/file.md", "# File\n");
        string root = repository.Folder;
        MakeLinkOrSkip(Path.Combine(root, "todir"), outside.Folder, folder: true);
        MakeLinkOrSkip(Path.Combine(root, "tofile.md"), Path.Combine(outside.Folder, "doc.md"), folder: false);
        MakeLinkOrSkip(Path.Combine(root, "tomissing.md"), Path.Combine(outside.Folder, "missing", "x.md"), folder: false);

        (string Name, FolderEntryKind Kind)[] listed = [.. FolderListing.Read(root).Where(entry => entry.Name != ".git").OrderBy(entry => entry.Name, StringComparer.Ordinal)];

        // A listing that told these links apart by kind would have looked at where each leads.
        Assert.Equal(
            [("doc.md", FolderEntryKind.File), ("in", FolderEntryKind.Folder), ("todir", FolderEntryKind.Link), ("tofile.md", FolderEntryKind.Link), ("tomissing.md", FolderEntryKind.Link)],
            listed);
    }

    [Fact]
    public async Task AWalkLooksAtNoPlaceOutsideTheRoot()
    {
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("doc.md", "# Doc\n").Write("deep/x.md", "# X\n");
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("doc.md", "# Doc\n").Write("in/file.md", "# File\n").Write("node_modules/skipped.md", "# Skipped\n");
        string root = repository.Folder;
        MakeLinkOrSkip(Path.Combine(root, "outdir"), outside.Folder, folder: true);
        MakeLinkOrSkip(Path.Combine(root, "outdir.md"), outside.Folder, folder: true);
        MakeLinkOrSkip(Path.Combine(root, "out.md"), Path.Combine(outside.Folder, "doc.md"), folder: false);
        MakeLinkOrSkip(Path.Combine(root, "inlink"), Path.Combine(root, "in"), folder: true);
        MakeLinkOrSkip(Path.Combine(root, "x.md"), Path.Combine("in", "file.md"), folder: false);
        string realRoot = GitRepositoryReader.ReadRealRootPath(root);
        RecordingPlaceReader places = new();
        await using GitRepositoryReader reader = new(root, realRoot, listing: null, inRepository: false, ArrayPool<byte>.Shared, places);

        IReadOnlyList<string> files = await reader.ListFilesAsync(".md", Skipped, TestContext.Current.CancellationToken);

        Assert.Equal(["doc.md", "in/file.md", "x.md"], files.Order(StringComparer.Ordinal));
        string[] lookedOutside = [.. places.Looked.Where(place => !Contains(realRoot, place) && !Contains(place, realRoot) && !Contains(place, root))];
        Assert.True(lookedOutside.Length == 0, $"The walk looked outside the root, at {string.Join(", ", lookedOutside)}.");

        // The walk lists the root and the one folder in it beside the repository's own, and classifies each entry from the
        // listing, which follows no link.
        Assert.Equal([root, Path.Combine(root, "in")], places.FoldersRead.Where(folder => !Contains(Path.Combine(root, ".git"), folder)).Order(StringComparer.Ordinal));
        Assert.True(places.AttributesOfLinks.IsEmpty, $"The walk read the attributes of a link, which follows it: {string.Join(", ", places.AttributesOfLinks)}.");
    }

    // Whether a place is a folder's, or within it.
    private static bool Contains(string folder, string place)
    {
        StringComparison comparison = OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
        string within = Path.EndsInDirectorySeparator(folder) ? folder : folder + Path.DirectorySeparatorChar;
        return string.Equals(place, Path.TrimEndingDirectorySeparator(folder), comparison) || place.StartsWith(within, comparison);
    }

    // Makes a symbolic link, or skips the test where the process may not make one, as Windows allows only with a privilege
    // or in developer mode.
    private static void MakeLinkOrSkip(string path, string target, bool folder)
    {
        try
        {
            _ = folder ? Directory.CreateSymbolicLink(path, target) : File.CreateSymbolicLink(path, target);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            Assert.Skip($"The process can't make a symbolic link: {exception.Message}");
        }
    }

    private static async Task<IRepositoryReader> OpenAsync(string root) =>
        await new GitRepositorySource().OpenAsync(root, TestContext.Current.CancellationToken);

    // Reads places from the file system, and records each place it's asked of. On Linux and macOS it records, beside, each
    // place whose attributes it's asked of that's a link, since reading a link's attributes follows it.
    private sealed class RecordingPlaceReader : IPlaceReader
    {
        public System.Collections.Concurrent.ConcurrentQueue<string> FoldersRead { get; } = new();

        public System.Collections.Concurrent.ConcurrentBag<string> LinksRead { get; } = [];

        public System.Collections.Concurrent.ConcurrentQueue<string> AttributesRead { get; } = new();

        public System.Collections.Concurrent.ConcurrentQueue<string> AttributesOfLinks { get; } = new();

        public IEnumerable<string> Looked => FoldersRead.Concat(LinksRead).Concat(AttributesRead);

        public IReadOnlyList<(string Name, FolderEntryKind Kind)> ReadFolder(string folder)
        {
            FoldersRead.Enqueue(folder);
            return FileSystemPlaceReader.Instance.ReadFolder(folder);
        }

        public string? ReadLinkTarget(string place)
        {
            LinksRead.Add(place);
            return FileSystemPlaceReader.Instance.ReadLinkTarget(place);
        }

        public FileAttributes ReadAttributes(string place)
        {
            AttributesRead.Enqueue(place);

            if (!OperatingSystem.IsWindows() && new FileInfo(place).LinkTarget is not null)
            {
                AttributesOfLinks.Enqueue(place);
            }

            return FileSystemPlaceReader.Instance.ReadAttributes(place);
        }
    }

    // A pool that runs an action each time a buffer is rented from it, then rents from the shared pool.
    private sealed class PoolActingAtRent(Action atRent) : ArrayPool<byte>
    {
        public override byte[] Rent(int minimumLength)
        {
            atRent();
            return Shared.Rent(minimumLength);
        }

        public override void Return(byte[] array, bool clearArray = false) => Shared.Return(array, clearArray);
    }
}
