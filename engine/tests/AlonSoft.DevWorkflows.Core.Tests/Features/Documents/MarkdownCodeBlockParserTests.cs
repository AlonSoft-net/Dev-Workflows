using System.Text;
using AlonSoft.DevWorkflows.Core.Features.Documents;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Documents;

// Each case's code blocks are those CommonMark 0.31.2's reference parser, commonmark.js, finds, each as its first and last
// lines, counted from 0. A block's last line is where the 1.x tooling's Markdig ends it: an indented block at the blank
// lines it takes, and a fence left open at its last line of content. A byte order mark is no text, as GitHub reads it.
public sealed class MarkdownCodeBlockParserTests
{
    private const string Fence = "```";

    [Theory]
    [InlineData("fenced", "a\n" + Fence + "\n[x](y)\n" + Fence + "\nb", "1-3")]
    [InlineData("a fence closes only at its own character, at its length or longer", Fence + "\na\n~~~\n" + Fence + "`\nb\n~~~~\n~~~\n~~~~\n\n" + Fence + "\nopen\n~~~\n", "0-3,5-7,9-11")]
    [InlineData("a backtick fence's info string holds no backtick", Fence + " info `x`\nnot a fence\n" + Fence + "\nstill open", "2-3")]
    [InlineData("a fence indented four spaces is indented code", "    " + Fence + "\n    a\n    " + Fence, "0-2")]
    [InlineData("a fence's content drops the fence's indentation", "  " + Fence + "\n  indented\n   more\n " + Fence, "0-3")]
    [InlineData("indented", "para\n\n    code\n\nafter", "2-2")]
    [InlineData("indented code never interrupts a paragraph", "para\n    not code\n\n    code", "3-3")]
    [InlineData("a paragraph continues lazily past the quote it's in", "> a paragraph\nlazy line\n    not code\n\n> quote\n\n    code after", "6-6")]
    [InlineData("a setext underline and a thematic break close a paragraph", "Title\n---\n    code\n\nPara\n===\n    code two\n\n* * *\n    code three", "2-2,6-6,9-9")]
    [InlineData("a list item's content is read past its indentation", "1. one\n\n   " + Fence + "\n   code\n   " + Fence + "\n2. two\n\n       indented in item\n\n10) ten\n    para\n\n         code in ten", "2-4,7-7,12-12")]
    [InlineData("an ordered list interrupts a paragraph only from 1, and an empty item never", "para\n    not code\n1. one\n    still item\n\npara\n2. two\n\n- \n  x\n\n-\n\n    code?", "13-13")]
    [InlineData("a fence in a quote and in an item", "> - a\n>   " + Fence + "\n>   x\n> - b\n>\n>       code\n\n- > " + Fence + "\n  > y\n- z", "1-2,5-5,7-8")]
    [InlineData("a fence left open ends with its quote", "> " + Fence + "\n> a\n\nb", "0-1")]
    [InlineData("a fence left open ends with its item", "- " + Fence + "\n  a\n\n  b\nc", "0-3")]
    [InlineData("an HTML block's lines are never code, and the sixth kind ends at a blank line", "<div>\n\n    code in html?\n</div>\n\n<div>\n    not code\n</div>\n\n<!-- a\n    still comment\n-->\n    code after comment", "2-2,12-12")]
    [InlineData("the seventh kind of HTML block never interrupts a paragraph", "<custom-tag attr=\"1\">\n    not code\n\n</custom-tag>\n\n    code\n\n<a href=\"x\">\n    not code", "5-5")]
    [InlineData("an HTML block of the first kind ends at its closing tag", "<script>\n\n    inside\n</script>\n    after", "4-4")]
    [InlineData("a tab's columns", "\tcode\n\n-\tfoo\n\n\t\tbar\n\n>\t\tquoted\n\n- a\n\t- b\n\n\t\t\tdeep", "0-0,4-4,6-6,11-11")]
    [InlineData("an indented block ends at its last blank line, or the line before where it holds nothing", "    a\n\n\n    b\n\n\n\npara\n\n" + Fence + "\nopen\n\n\n", "0-5,9-11")]
    [InlineData("a blank line of spaces is the indented block's", "    a\n  \npara", "0-1")]
    [InlineData("a blank line within a quote is the indented block's", ">     a\n>\n> para", "0-1")]
    [InlineData("a paragraph of definitions alone takes no setext underline", "[a]: b \"t\"\n[c]: <d e>\n===\n    code?\n\n[x]: y\nmore\n===\n    code3", "8-8")]
    [InlineData("a definition's parts are read across lines, so definitions alone take no setext underline", "[a]:\n/url\n===\n    code?\n\n[b]: /url\n'title\nmore'\n===\n    code?\n\n[\nc\n]: /u\n===\n    code?", "")]
    [InlineData("a definition that ends no line is text, which a setext underline makes a heading of", "[a]: /url 'title\n===\n    code\n\n[b]: <c\nd>\n===\n    code two", "2-2,7-7")]
    [InlineData("a line of whitespace alone ends an HTML block of the sixth kind", "<div>\n    \n    [l](m.md)", "2-2")]
    [InlineData("an empty list item's line leaves the next line to a paragraph", "* \n     [a](x.md)", "")]
    [InlineData("a closing tag of the first kind's names opens the seventh kind, as commonmark.js reads it", "</pre>\n===\n    code?", "")]
    [InlineData("lines end at a carriage return too", "para\r\n\r\n    code\r\n\r\n" + Fence + "\r\nx\r\n" + Fence + "\r\n", "2-2,4-6")]
    [InlineData("a byte order mark is no indentation", "\uFEFF    code\n", "0-0")]
    public void FindsTheCodeBlocksCommonMarkFinds(string rule, string markdown, string expected)
    {
        Assert.True(Blocks(markdown) == expected, $"{rule}: {Blocks(markdown)}, where CommonMark finds {expected}");
    }

    [Fact]
    public void GivesEachLineOfContentPastItsContainersAndATabLeftOfItsColumns()
    {
        byte[] text = Encoding.UTF8.GetBytes("> - " + Fence + "\n>   one\n>    two\n>   " + Fence + "\n\n>\t\tquoted");
        DocumentLines lines = DocumentLines.Read(text);
        MarkdownCodeBlocks blocks = MarkdownCodeBlockParser.Parse(text, lines);

        string[] contents = [.. blocks.ContentLines.Select(line => $"{line.Line}:{new string(' ', line.Spaces)}{Encoding.UTF8.GetString(text, line.Start, lines.EndOf(line.Line) - line.Start)}")];

        Assert.Equal(["1:one", "2: two", "5:  quoted"], contents);
    }

    private static string Blocks(string markdown)
    {
        byte[] text = Encoding.UTF8.GetBytes(markdown);
        DocumentLines lines = DocumentLines.Read(text);
        return string.Join(',', MarkdownCodeBlockParser.Parse(text, lines).Blocks.Select(block => $"{block.Opening}-{block.Closing}"));
    }
}
