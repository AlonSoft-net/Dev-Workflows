using System.Text;
using AlonSoft.DevWorkflows.Core.Features.Documents;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Documents;

public sealed class MarkdownLinkParserTests
{
    [Theory]
    [InlineData("an inline link and image", "A [link](a.md) and ![an image](b.png).", "0:a.md|0:b.png")]
    [InlineData("a title in double quotes", "[titled](a.md \"Its title\") [single](b.md 'no')", "0:a.md")]
    [InlineData("a target in angle brackets, spaces and all", "[angle](<my guide.md#my-guide>) [open](<no close.md)", "0:my guide.md#my-guide")]
    [InlineData("a label wrapped across lines", "A [wrapped\nlabel](wrapped.md).", "0:wrapped.md")]
    [InlineData("a label never runs past a blank line", "An [unclosed\n\nparagraph](not-a-link.md).", "")]
    [InlineData("a label holds no bracket", "[a [b](c.md)]", "0:c.md")]
    [InlineData("a full, a collapsed and a shortcut reference", "[one][ref], [Two][], [THREE].\n\n[ref]: r.md\n[two]: t.md\n[three]: <s.md> \"Its title\"", "0:r.md|0:t.md|0:s.md")]
    [InlineData("a definition's label ignores case and whitespace, and the first definition wins", "[A  b][]\n\n[a b]: first.md\n[A B]: second.md", "0:first.md")]
    [InlineData("a footnote defines nothing, and a label no definition names is text", "A note[^1] and [undefined].\n\n[^1]: A footnote.", "")]
    [InlineData("a bracket after a label no definition names opens a link", "An [aside][none](guide.md).", "0:guide.md")]
    [InlineData("a reference is read past the label it follows", "[text][ref]\n\n[ref]: r.md\n[text]: never.md", "0:r.md")]
    [InlineData("an image right after a reference is read, its reference skipped", "[a][r]![b](b.md)\n\n[r]: r.md", "0:r.md|0:b.md")]
    [InlineData("a definition opens no link of its own", "[ref]: r.md\n", "")]
    [InlineData("inline code is text", "An example, `[x](nothing.md)`, and ``[y](`double`.md)``, then [after](a.md).", "0:a.md")]
    [InlineData("a run a backslash escapes opens no code", "An escaped \\` before [escaped](e.md) and a `\ntick", "0:e.md")]
    [InlineData("inline code runs to a run of its own length on its line", "`` a ` [in](x.md) `` [out](y.md)", "0:y.md")]
    [InlineData("a link's line is the line it starts on", "one\ntwo [a](a.md)\nthree", "1:a.md")]
    [InlineData("an HTML link, quoted or bare, in any case", "<a href=\"g.md#guide\">kept</a> <a class=\"x\" href='single.md'>s</a> <A HREF=bare.md>b</A>", "0:g.md#guide|0:single.md|0:bare.md")]
    [InlineData("an image element's source, and its character references decoded", "<img alt=\"x\" src=\"logo.png\"> <a href=\"g.md?a=1&amp;b=2\">q</a>", "0:logo.png|0:g.md?a=1&b=2")]
    [InlineData("an id is no link, nor an attribute whose name ends in href", "<a id=\"anchor-only\"></a> <a data-href=\"no.md\">x</a>", "")]
    [InlineData("an HTML link in inline code is text", "`<a href=\"missing-code.md\">code</a>`", "")]
    public void FindsTheLinksOfTheProse(string rule, string markdown, string expected)
    {
        Assert.True(Links(markdown) == expected, $"{rule}: {Links(markdown)}, where {expected} is expected");
    }

    [Fact]
    public void LeavesOutTheLinksOfCodeBlocksAndCountsLinesPastThem()
    {
        Assert.Equal("4:after.md", Links("```\n[in](code.md)\n```\n\n[after](after.md)\n\n    [indented](indented.md)"));
    }

    [Theory]
    [InlineData("w <a x ")]
    [InlineData("w <img x ")]
    public void ReadsTagsNoneOfWhichClosesInWorkLinearInTheProse(string repeated)
    {
        // A search from each tag to the prose's end examines each place once for each tag before it: 280 KB took 15 s.
        foreach (int kilobytes in (int[])[28, 280])
        {
            string markdown = string.Concat(Enumerable.Repeat(repeated, kilobytes * 1024 / repeated.Length));
            byte[] text = Encoding.UTF8.GetBytes(markdown);
            DocumentLines lines = DocumentLines.Read(text);
            bool[] code = MarkdownCodeBlockParser.Parse(text, lines).MarkCodeLines(lines.Count);

            IReadOnlyList<MarkdownLink> links = MarkdownLinkParser.Parse(text, lines, code, System.Buffers.ArrayPool<byte>.Shared, out long steps);

            Assert.Empty(links);

            // Each tag's search ends where the last one found nothing, so each place is examined a few times at most.
            Assert.True(steps <= 3L * text.Length, $"Reading {kilobytes} KB of unclosed tags examined {steps} places of {text.Length}.");
        }
    }

    private static string Links(string markdown)
    {
        byte[] text = Encoding.UTF8.GetBytes(markdown);
        DocumentLines lines = DocumentLines.Read(text);
        bool[] code = MarkdownCodeBlockParser.Parse(text, lines).MarkCodeLines(lines.Count);
        return string.Join('|', MarkdownLinkParser.Parse(text, lines, code).Select(link => $"{link.Line}:{link.Target}"));
    }
}
