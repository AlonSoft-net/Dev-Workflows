using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;
using AlonSoft.DevWorkflows.Tests.Support.Repositories;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Documents;

// The scenarios of the 1.x tooling's Test-DocumentLink cases this check covers, each named as its case is.
public sealed class DocumentsCheckOperationTests
{
    private const string Fence = "```";
    private const string Address = "https://github.com/sample-org/sample";

    [Fact]
    public void IsDefinedAsTheDocumentsCheck()
    {
        DocumentsCheckOperation operation = new(new InMemoryRepository());

        Assert.Equal("documents.check", operation.Definition.Identifier);
        Assert.Contains(operation.Definition.Inputs, input => input.Pattern == "**/*.md");
        Assert.Equal(
            [DeclaredInputKind.Files, DeclaredInputKind.ReferencedFiles, DeclaredInputKind.History, DeclaredInputKind.RepositoryState,
                DeclaredInputKind.Parameters, DeclaredInputKind.Environment, DeclaredInputKind.ImplementationVersion],
            operation.Definition.Inputs.Select(input => input.Kind));
    }

    [Fact]
    public async Task EveryLinkAndAnchorResolvesABrokenOneIsNamedAndAPinnedDocumentLinksAtItsReleaseAlone()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .With("guide.md", "# Guide\n\n## Using it\n\n## Using it\n\n<a id=\"kept\"></a>\n\n## The `Get<T>` method\n\n## `<area>-design.md` names a design\n\n## <a id=\"tagged\"></a>A tagged heading\n\n## `[x](y)` code link\n\n## [`linked`](README.md) code\n")
            .With("README.md", string.Join('\n',
                "[a](guide.md#using-it) [b](guide.md#using-it-1) [c](guide.md#kept) [d](docs) [e](https://example.com/x)",
                "[code](guide.md#the-gett-method) [area](guide.md#area-designmd-names-a-design) [tag](guide.md#a-tagged-heading) [span](guide.md#xy-code-link) [text](guide.md#linked-code)",
                "[f](https://github.com/sample-org/sample/blob/v1.0.0/guide.md#using-it) [g](https://github.com/sample-org/sample/blob/main/guide.md#kept)",
                "An example, `[x](nothing.md)`, is text.",
                Fence, "[y](nothing.md)", Fence,
                "[broken](missing.md) [anchor](guide.md#no-such) [release](https://github.com/sample-org/sample/blob/v1.0.0/missing.md)"))
            .With("docs/notes.txt", "notes")
            .With("instructions/rules.md", "[older](https://github.com/sample-org/sample/blob/v0.9.0/guide.md) [held](https://github.com/sample-org/sample/blob/v1.0.0/guide.md#kept) [sibling](other.md#other) [outside](../guide.md)")
            .With("instructions/other.md", "# Other")
            .With("node_modules/package/notes.md", "[elsewhere](nothing.md)")
            .With("shipped.md", "# Shipped\n\n[main](https://github.com/sample-org/sample/blob/main/guide.md) [relative](guide.md) [own](#shipped) ![image](https://github.com/sample-org/sample/blob/v1.0.0/guide.md?raw=true)");

        DocumentsCheckResult result = await CheckAsync(repository, "sample-org/sample", "v1.0.0", pinned: ["instructions/", "./shipped.md", "docs", "./"]);

        Assert.Equal((5, 24), (result.Documents, result.Links));
        AssertProblems(
            result,
            "README.md:8 links to missing.md, and missing.md doesn't exist",
            "README.md:8 links to guide.md#no-such, and its document doesn't have a heading or id #no-such",
            "README.md:8 links to https://github.com/sample-org/sample/blob/v1.0.0/missing.md, and missing.md doesn't exist",
            "instructions/rules.md:1 links to https://github.com/sample-org/sample/blob/v0.9.0/guide.md, and a pinned document links into sample-org/sample at its release, v1.0.0, alone",
            "instructions/rules.md:1 links to ../guide.md relatively, where a pinned document links into sample-org/sample absolutely, at its release, v1.0.0, except within the pinned folder that holds it",
            "shipped.md:3 links to https://github.com/sample-org/sample/blob/main/guide.md, and a pinned document links into sample-org/sample at its release, v1.0.0, alone",
            "shipped.md:3 links to guide.md relatively, where a pinned document links into sample-org/sample absolutely, at its release, v1.0.0, except to an anchor of its own",
            "The pinned path docs names no document the check reads, where a pinned path names a document, or a folder that holds one",
            "A pinned path names the root, which would pin every document, where it names each document that ships, or its folder");
        Assert.Contains(result.Problems, problem => problem is { Kind: DocumentProblemKind.MissingAnchor, Document: "README.md", Line: 8, Target: "guide.md#no-such" });
        Assert.Contains(result.Problems, problem => problem is { Kind: DocumentProblemKind.PinnedPath, Document: null, Line: null });
    }

    [Fact]
    public async Task ALinksTargetInAngleBracketsIsReadWithinThemSpacesAndAllInlineAndInADefinition()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .With("guide.md", "# Guide")
            .With("my guide.md", "# My guide")
            .With("README.md", "An [angle](<guide.md#guide>), a [spaced](<my guide.md#my-guide>), a [missing](<missing angle.md>) and a [reference][].\n\n[reference]: <missing reference.md> \"Its title\"");

        DocumentsCheckResult result = await CheckAsync(repository);

        Assert.Equal(4, result.Links);
        AssertProblems(
            result,
            "README.md:1 links to missing angle.md, and missing angle.md doesn't exist",
            "README.md:1 links to missing reference.md, and missing reference.md doesn't exist");
    }

    [Fact]
    public async Task AWrappedLabelAndAReferenceAreCheckedAndAFootnoteOrAnUndefinedBracketIsNone()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .With("guide.md", "# Guide")
            .With("README.md", string.Join('\n',
                "A [wrapped",
                "label](missing-wrapped.md), a [reference][ref], a [collapsed][], a [Shortcut], an ![image][picture],",
                "an [undefined] bracket, an [aside][none](guide.md), ``[code](missing-code.md)``, an escaped \\` before [escaped](missing-escaped.md) and a `",
                "tick, a footnote[^1], and an [unclosed",
                "",
                "paragraph](not-a-link.md).",
                "",
                "[ref]: missing-reference.md",
                "[collapsed]: guide.md",
                "[shortcut]: <missing-shortcut.md> \"Its title\"",
                "[picture]: missing.png",
                "[unused]: missing-unused.md",
                "[^1]: A footnote, never a link."));

        DocumentsCheckResult result = await CheckAsync(repository);

        Assert.Equal(7, result.Links);
        AssertProblems(
            result,
            "README.md:1 links to missing-wrapped.md, and missing-wrapped.md doesn't exist",
            "README.md:2 links to missing-reference.md, and missing-reference.md doesn't exist",
            "README.md:2 links to missing-shortcut.md, and missing-shortcut.md doesn't exist",
            "README.md:2 links to missing.png, and missing.png doesn't exist",
            "README.md:3 links to missing-escaped.md, and missing-escaped.md doesn't exist");
    }

    [Fact]
    public async Task AnHtmlLinkAndALineLinkAreCheckedAQueryIsReadApartAndAnIdOrInlineCodeIsNone()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .With("guide.md", "# Guide\nLine 1\nLine 2\nLine 3\nLine 4\nLine 5")
            .With("logo.png", "image")
            .With("tool.ps1", "one\ntwo\nthree")
            .With("notes.markdown", "# Notes\n\none\ntwo")
            .With("docs/notes.txt", "notes")
            .With("README.md", string.Join('\n',
                "<a href=\"guide.md#guide\">kept</a> <a class=\"x\" href='missing-single.md'>single</a> <A HREF=missing-bare.md>bare</A>",
                "<img src=\"logo.png\" alt=\"logo\"> <img alt=\"gone\" src=\"missing.png\"> <a id=\"anchor-only\"></a> <a href=\"guide.md?a=1&amp;b=2\">query</a>",
                "`<a href=\"missing-code.md\">code</a>` [lines](guide.md?plain=1#L2-L6) [past](guide.md?plain=1#L9) [rendered](guide.md#L2)",
                "[raw](logo.png?raw=true) [query](guide.md?plain=1) [own](https://github.com/sample-org/sample/blob/main/guide.md?plain=1#L3)",
                "[own past](https://github.com/sample-org/sample/blob/main/guide.md?plain=1#L7)",
                "[code](tool.ps1#L2-L3) [code past](tool.ps1#L5) [own code past](https://github.com/sample-org/sample/blob/main/tool.ps1#L9)",
                "[self](#L5) [rendered markup](notes.markdown#L9)"));

        DocumentsCheckResult result = await CheckAsync(repository, "sample-org/sample");

        Assert.Equal(18, result.Links);
        AssertProblems(
            result,
            "README.md:3 links to guide.md?plain=1#L9, and its document has 6 lines, fewer than line 9",
            "README.md:3 links to guide.md#L2, and its document doesn't have a heading or id #L2",
            "README.md:5 links to https://github.com/sample-org/sample/blob/main/guide.md?plain=1#L7, and its document has 6 lines, fewer than line 7",
            "README.md:6 links to tool.ps1#L5, and its document has 3 lines, fewer than line 5",
            "README.md:6 links to https://github.com/sample-org/sample/blob/main/tool.ps1#L9, and its document has 3 lines, fewer than line 9",
            "README.md:7 links to #L5, and its document doesn't have a heading or id #L5",
            "README.md:1 links to missing-single.md, and missing-single.md doesn't exist",
            "README.md:1 links to missing-bare.md, and missing-bare.md doesn't exist",
            "README.md:2 links to missing.png, and missing.png doesn't exist");
    }

    [Fact]
    public async Task ALinkIntoTheRepositoryAtABranchIsCheckedAsThisCommitHoldsItAndAtATagOrACommitAsItsHistoryHoldsIt()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .WithCommit("1111111111111111111111111111111111111111", new Dictionary<string, string> { ["old.md"] = "# Old\n\n## Kept\n", ["tool.ps1"] = "one\ntwo" }, "v0.9.0")
            .With("docs/guide.md", "# Guide\n\n## Using it\n")
            .With("README.md", string.Join('\n',
                $"[a]({Address}/blob/main/docs/guide.md#using-it) [b]({Address}/tree/main/docs) [c]({Address}/blob/v0.9.0/old.md#kept) [d]({Address}/blob/1111111111111111111111111111111111111111/old.md)",
                $"[e]({Address}/blob/main/old.md) [f]({Address}/blob/main/docs/guide.md#no-such) [g]({Address}/tree/main/missing)",
                $"[h]({Address}/blob/v0.9.0/docs/guide.md) [i]({Address}/blob/v0.9.0/old.md#gone) [j]({Address}/blob/v0.8.0/old.md)",
                $"[k]({Address}/blob/v0.9.0/tool.ps1#L2) [l]({Address}/blob/v0.9.0/tool.ps1#L3) [m]({Address}/tree/v0.9.0/) [n]({Address}/blob/v0.9.0~1/old.md)"));

        DocumentsCheckResult result = await CheckAsync(repository, "sample-org/sample");

        AssertProblems(
            result,
            $"README.md:2 links to {Address}/blob/main/old.md, and old.md doesn't exist",
            $"README.md:2 links to {Address}/blob/main/docs/guide.md#no-such, and its document doesn't have a heading or id #no-such",
            $"README.md:2 links to {Address}/tree/main/missing, and missing doesn't exist",
            $"README.md:3 links to {Address}/blob/v0.9.0/docs/guide.md, and docs/guide.md doesn't exist at v0.9.0",
            $"README.md:3 links to {Address}/blob/v0.9.0/old.md#gone, and its document at v0.9.0 doesn't have a heading or id #gone",
            $"README.md:3 links to {Address}/blob/v0.8.0/old.md, and the repository's history doesn't hold v0.8.0",
            $"README.md:4 links to {Address}/blob/v0.9.0/tool.ps1#L3, and its document at v0.9.0 has 2 lines, fewer than line 3",
            $"README.md:4 links to {Address}/blob/v0.9.0~1/old.md, and the repository's history doesn't hold v0.9.0~1");

        // Each ref is read once, and one GitHub serves no branch, tag or commit at never.
        Assert.Equal(["v0.9.0", "1111111111111111111111111111111111111111", "v0.8.0"], repository.RefsRead);
    }

    [Fact]
    public async Task ALinkInACodeBlockIsNeverCheckedAndAFenceLeftOpenRunsToItsContainersEnd()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .With("README.md", "[inside](code.md#inside-the-open-fence)")
            .With("code.md", string.Join('\n',
                "# Code blocks", "",
                "- A step:", "", $"  {Fence}", "  [in a list](missing-item.md)", $"  {Fence}", "",
                $"> {Fence}", "> [in a quote](missing-quote.md)", $"> {Fence}", "",
                "    [indented](missing-indented.md)", "",
                "1. An open fence:", $"   {Fence}", "   [open in a list](missing-open-item.md)", "",
                "[After the list](#code-blocks)", "",
                $"> {Fence}", "> [open in a quote](missing-open-quote.md)", "",
                "[After the quote](#code-blocks)", "",
                Fence, "[open at the end](missing-open.md)", "## Inside the open fence"));

        DocumentsCheckResult result = await CheckAsync(repository);

        Assert.Equal(3, result.Links);
        AssertProblems(result, "README.md:1 links to code.md#inside-the-open-fence, and its document doesn't have a heading or id #inside-the-open-fence");
    }

    [Fact]
    public async Task ALinkAfterFencesOfOtherCharactersAndLengthsResolves()
    {
        InMemoryRepository repository = new InMemoryRepository().With("fences.md", string.Join('\n',
            "````mermaid", "flowchart LR", "  a --> [broken", "````", "",
            "```text", "An example, not a diagram:", "~~~", "```mermaid", "notADiagram", "```", "",
            "```mermaid title", "notADiagram", "```", "",
            "## After [the blocks](#after-the-blocks)"));

        DocumentsCheckResult result = await CheckAsync(repository);

        Assert.Equal((1, 0), (result.Links, result.Problems.Count));
    }

    [Fact]
    public async Task TheExcludedFoldersAreLeftOutAtAnyDepthInAnyCase()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .With("README.md", "# Sample")
            .With(".claude/skills/sample/SKILL.md", "[broken](missing.md)")
            .With(".github/docs/notes.md", "[readme](../../README.md)")
            .With(".git/notes.md", "[elsewhere](nothing.md)")
            .With("deep/Node_Modules/package/notes.md", "[elsewhere](nothing.md)")
            .With("notes.txt", "[not a document](nothing.md)");

        DocumentsCheckResult result = await CheckAsync(repository);

        Assert.Equal(3, result.Documents);
        AssertProblems(result, ".claude/skills/sample/SKILL.md:1 links to missing.md, and missing.md doesn't exist");
    }

    [Fact]
    public async Task ARootHoldingNoDocumentFailsTheCheck()
    {
        DocumentsCheckResult result = await CheckAsync(new InMemoryRepository { RootPath = "/example/empty" }.With("notes.txt", "notes"));

        Assert.False(result.Passed);
        AssertProblems(result, "/example/empty holds no Markdown document to check");
        Assert.Equal(DocumentProblemKind.NoDocuments, Assert.Single(result.Problems).Kind);
    }

    [Theory]
    [InlineData(RepositoryReadFailure.RootNotFound, DocumentsCheckErrorKind.RootNotFound)]
    [InlineData(RepositoryReadFailure.Unreadable, DocumentsCheckErrorKind.RepositoryUnreadable)]
    public async Task ARepositoryThatCantBeReadIsARefusalNamingWhatWasWrong(RepositoryReadFailure failure, DocumentsCheckErrorKind expected)
    {
        InMemoryRepository repository = new() { Refusal = new RepositoryReadException(failure, "The root /example isn't readable.") };

        DocumentsCheckResult result = await CheckAsync(repository);

        Assert.Equal(new DocumentsCheckError(expected, "The root /example isn't readable."), result.Error);
        Assert.False(result.Passed);
    }

    [Theory]
    [InlineData("HEAD@{99999}")]
    [InlineData("main@{upstream}")]
    [InlineData("HEAD@{1.year.ago}")]
    [InlineData("v0.9.0^")]
    [InlineData("v0.9.0~1")]
    [InlineData("v0.9.0:old.md")]
    [InlineData("v0..9")]
    [InlineData(".hidden")]
    [InlineData("v0.9.0.lock")]
    [InlineData("v0.9.")]
    [InlineData("@")]
    public async Task ARefGitHubServesNoneAtIsMissingAndNeverReadFromTheHistory(string reference)
    {
        InMemoryRepository repository = new InMemoryRepository()
            .WithCommit("1111111111111111111111111111111111111111", new Dictionary<string, string> { ["old.md"] = "# Old" }, "v0.9.0", reference)
            .With("README.md", $"[a]({Address}/blob/{reference}/old.md)");

        DocumentsCheckResult result = await CheckAsync(repository, "sample-org/sample");

        AssertProblems(result, $"README.md:1 links to {Address}/blob/{reference}/old.md, and the repository's history doesn't hold {reference}");
        Assert.Empty(repository.RefsRead);
    }

    [Fact]
    public async Task ALinkIntoTheRepositoryThatClimbsOutOfItIsMissingAndOneWithADotIsReadFromTheRoot()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .WithCommit("1111111111111111111111111111111111111111", new Dictionary<string, string> { ["old.md"] = "# Old", ["../README.md"] = "# Outside" }, "v0.9.0")
            .With("README.md", "# Sample")
            .With("../outside.md", "# Outside, where no link into the repository reaches")
            .With("docs/guide.md", string.Join('\n',
                $"[a]({Address}/blob/v0.9.0/../README.md) [b]({Address}/blob/main/../outside.md) [c]({Address}/blob/v0.9.0/./old.md)",
                $"[d]({Address}/blob/main/./README.md) [e]({Address}/blob/v0.9.0/docs/../old.md)"));

        DocumentsCheckResult result = await CheckAsync(repository, "sample-org/sample");

        AssertProblems(
            result,
            $"docs/guide.md:1 links to {Address}/blob/v0.9.0/../README.md, and ../README.md doesn't exist at v0.9.0",
            $"docs/guide.md:1 links to {Address}/blob/main/../outside.md, and ../outside.md doesn't exist");
    }

    [Fact]
    public async Task ALinkToAPathWithANullCharacterIsMissing()
    {
        InMemoryRepository repository = new InMemoryRepository()
            .With("README.md", $"[a](a%00b.md) [b]({Address}/blob/main/a%00b.md)");

        DocumentsCheckResult result = await CheckAsync(repository, "sample-org/sample");

        AssertProblems(
            result,
            "README.md:1 links to a%00b.md, and a%00b.md doesn't exist",
            $"README.md:1 links to {Address}/blob/main/a%00b.md, and a%00b.md doesn't exist");
    }

    [Fact]
    public async Task AHistoryLinkWhereTheRootIsInNoRepositoryIsARefusalNamingTheRepository()
    {
        InMemoryRepository repository = new InMemoryRepository { HoldsHistory = false }
            .With("README.md", $"[a]({Address}/blob/v0.9.0/old.md)");

        DocumentsCheckResult result = await CheckAsync(repository, "sample-org/sample");

        Assert.Equal(
            new DocumentsCheckError(
                DocumentsCheckErrorKind.RepositoryUnreadable,
                "/example is in no git repository, so sample-org/sample's history can't be read at v0.9.0, where a link names it"),
            result.Error);
        Assert.Empty(repository.RefsRead);
    }

    [Theory]
    [InlineData("https://github.com/sample-org/sample.git")]
    [InlineData("https://user:token@github.com/sample-org/sample")]
    [InlineData("git@github.com:sample-org/sample.git")]
    [InlineData("ssh://git@github.com/sample-org/sample/")]
    public async Task ARootGivenNoRepositoryIsItsOriginsOnGitHub(string originUrl)
    {
        InMemoryRepository repository = new InMemoryRepository { OriginUrl = originUrl }
            .With("README.md", $"[a]({Address}/blob/main/missing.md)");

        DocumentsCheckResult result = await CheckAsync(repository);

        AssertProblems(result, $"README.md:1 links to {Address}/blob/main/missing.md, and missing.md doesn't exist");
    }

    [Theory]
    [InlineData(null)]
    [InlineData("https://example.com/sample-org/sample.git")]
    [InlineData("https://github.com/sample-org")]
    public async Task ARootGivenNoRepositoryWhoseOriginNamesNoneOnGitHubLeavesEveryGitHubLinkAlone(string? originUrl)
    {
        InMemoryRepository repository = new InMemoryRepository { OriginUrl = originUrl }
            .With("README.md", $"[a]({Address}/blob/main/missing.md)");

        DocumentsCheckResult result = await CheckAsync(repository);

        Assert.Equal((1, 0), (result.Links, result.Problems.Count));
    }

    [Theory]
    [InlineData("[a](https://github.com/sample-org/sample/blob/v0.9.0/old.md)", "", true)]
    [InlineData("[a](https://github.com/sample-org/sample/blob/main/README.md) [b](README.md) [c](https://example.com/)", "", false)]
    [InlineData("[a](https://github.com/sample-org/sample/blob/v1.0.0/README.md)", "v1.0.0", false)]
    [InlineData("[a](https://github.com/other-org/other/blob/v0.9.0/old.md)", "", false)]
    public async Task TheHistorysReaderIsPreparedWhereALinkReadsTheHistory(string links, string release, bool prepared)
    {
        InMemoryRepository repository = new InMemoryRepository()
            .WithCommit("1111111111111111111111111111111111111111", new Dictionary<string, string> { ["old.md"] = "# Old" }, "v0.9.0")
            .With("README.md", $"# Sample\n\n{links}\n");

        _ = await CheckAsync(repository, "sample-org/sample", release);

        Assert.Equal(prepared, repository.HistoryPrepared);
    }

    private static Task<DocumentsCheckResult> CheckAsync(
        InMemoryRepository repository,
        string name = "",
        string release = "",
        IReadOnlyList<string>? pinned = null) =>
        new DocumentsCheckOperation(repository).RunAsync(
            new DocumentsCheckInput(".", name, release, DocumentsCheckInput.DefaultBranches, pinned ?? [], DocumentsCheckInput.DefaultExcludedFolders),
            TestContext.Current.CancellationToken);

    private static void AssertProblems(DocumentsCheckResult result, params string[] expected) =>
        Assert.Equal(expected.Order(StringComparer.Ordinal), result.Problems.Select(problem => problem.Message).Order(StringComparer.Ordinal));
}
