using System.Text;
using AlonSoft.DevWorkflows.Core.Features.Documents;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Documents;

public sealed class MarkdownAnchorParserTests
{
    [Theory]
    [InlineData("Using it", "using-it")]
    [InlineData("The `Get<T>` method", "the-gett-method")]
    [InlineData("`<area>-design.md` names a design", "area-designmd-names-a-design")]
    [InlineData("<a id=\"tagged\"></a>A tagged heading", "a-tagged-heading")]
    [InlineData("`[x](y)` code link", "xy-code-link")]
    [InlineData("[`linked`](README.md) code", "linked-code")]
    [InlineData("Ünïcode, digits 42 and_connectors — dashes", "ünïcode-digits-42-and_connectors--dashes")]
    [InlineData("`unclosed <b>kept</b>", "unclosed-bkeptb")]
    public void GivesAHeadingTheSlugGitHubGivesIt(string title, string expected)
    {
        Assert.Equal(expected, HeadingSlug.Create(title));
    }

    [Theory]
    [InlineData("# Title", "Title")]
    [InlineData("## Closed ##", "Closed")]
    [InlineData("## C#", "C")]
    [InlineData("###### Six", "Six")]
    [InlineData("####### Seven", null)]
    [InlineData("#NoSpace", null)]
    [InlineData("# ##", "#")]
    public void ReadsAHeadingsTitleWithoutTheHashesThatCloseIt(string line, string? expected)
    {
        Assert.Equal(expected, MarkdownAnchorParser.ReadHeadingTitle(line));
    }

    [Fact]
    public void NumbersARepeatAndReadsIdsOutsideCodeBlocks()
    {
        string[] anchors = Anchors("# Guide\n\n## Using it\n\n## Using it\n\n<a id=\"kept\"></a> <a name=\"named\"></a>\n\n```\n## In code\n<a id=\"coded\"></a>\n```\n\n## Using it");

        Assert.Equal(["guide", "kept", "named", "using-it", "using-it-1", "using-it-2"], anchors);
    }

    private static string[] Anchors(string markdown)
    {
        byte[] text = Encoding.UTF8.GetBytes(markdown);
        DocumentLines lines = DocumentLines.Read(text);
        bool[] code = MarkdownCodeBlockParser.Parse(text, lines).MarkCodeLines(lines.Count);
        return [.. MarkdownAnchorParser.Parse(text, lines, code).Order(StringComparer.Ordinal)];
    }
}
