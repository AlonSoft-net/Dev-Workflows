using System.Globalization;
using System.Text;

namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>
/// Finds the anchors GitHub gives a Markdown document, from its lines outside its code blocks: each heading's slug,
/// numbered from the second time it repeats, and each explicit id, an <c>a</c> element's <c>id</c> or <c>name</c>.
/// </summary>
/// <remarks>
/// A heading is a line that opens with one to six hashes and whitespace, its title past them, without the whitespace
/// and the hashes that close it.
/// </remarks>
internal static class MarkdownAnchorParser
{
    /// <summary>Finds the anchors of a document.</summary>
    /// <param name="text">The document's bytes.</param>
    /// <param name="lines">The document's lines.</param>
    /// <param name="code">Whether each line is in a code block.</param>
    /// <returns>The anchors.</returns>
    public static HashSet<string> Parse(ReadOnlySpan<byte> text, DocumentLines lines, bool[] code)
    {
        ArgumentNullException.ThrowIfNull(lines);
        ArgumentNullException.ThrowIfNull(code);

        HashSet<string> anchors = new(StringComparer.Ordinal);
        Dictionary<string, int> repeats = new(StringComparer.Ordinal);

        for (int line = 0; line < lines.Count; line++)
        {
            if (code[line])
            {
                continue;
            }

            ReadOnlySpan<byte> prose = lines.Slice(text, line);

            if (!prose.IsEmpty && prose[0] == '#' && ReadHeadingTitle(MarkdownText.Decode(prose)) is string title)
            {
                string slug = HeadingSlug.Create(title);
                int count = repeats.GetValueOrDefault(slug);
                repeats[slug] = count + 1;
                anchors.Add(count == 0 ? slug : $"{slug}-{count.ToString(CultureInfo.InvariantCulture)}");
            }

            AddIds(prose, anchors);
        }

        return anchors;
    }

    // A heading's title, as the hashes that open the line, whitespace, the shortest title, and the whitespace and hashes
    // that close the line give it, or null where the line is no heading.
    internal static string? ReadHeadingTitle(string line)
    {
        int hashes = 0;

        while (hashes < line.Length && line[hashes] == '#')
        {
            hashes++;
        }

        if (hashes is < 1 or > 6 || hashes >= line.Length || !char.IsWhiteSpace(line[hashes]))
        {
            return null;
        }

        int titleStart = hashes;

        while (titleStart < line.Length && char.IsWhiteSpace(line[titleStart]))
        {
            titleStart++;
        }

        // A title holds a character at least, so whitespace alone gives its last character to the title.
        if (titleStart == line.Length)
        {
            return titleStart - hashes >= 2 ? line[^1..] : null;
        }

        int titleEnd = line.Length;

        while (titleEnd > titleStart && char.IsWhiteSpace(line[titleEnd - 1]))
        {
            titleEnd--;
        }

        while (titleEnd > titleStart && line[titleEnd - 1] == '#')
        {
            titleEnd--;
        }

        while (titleEnd > titleStart && char.IsWhiteSpace(line[titleEnd - 1]))
        {
            titleEnd--;
        }

        return line[titleStart..Math.Max(titleEnd, titleStart + 1)];
    }

    // Adds each <a id="..."> and <a name="..."> a line gives.
    private static void AddIds(ReadOnlySpan<byte> line, HashSet<string> anchors)
    {
        int at = 0;

        while (at < line.Length)
        {
            int opening = line[at..].IndexOf("<a"u8);

            if (opening < 0)
            {
                return;
            }

            opening += at;
            int end = MatchId(line, opening + 2, out int valueStart, out int valueEnd);

            if (end < 0)
            {
                at = opening + 1;
                continue;
            }

            anchors.Add(MarkdownText.Decode(line[valueStart..valueEnd]));
            at = end;
        }
    }

    // Matches whitespace, id or name, and a value in double quotes of a character at least, and returns where the match
    // ends, or -1.
    private static int MatchId(ReadOnlySpan<byte> line, int at, out int valueStart, out int valueEnd)
    {
        valueStart = valueEnd = 0;
        int start = at;

        while (at < line.Length && MarkdownText.WhitespaceLength(line, at) is > 0 and int length)
        {
            at += length;
        }

        if (at == start)
        {
            return -1;
        }

        ReadOnlySpan<byte> rest = line[at..];
        int nameLength = rest.StartsWith("id=\""u8) ? 2 : rest.StartsWith("name=\""u8) ? 4 : -1;

        if (nameLength < 0)
        {
            return -1;
        }

        valueStart = at + nameLength + 2;
        int closing = line[valueStart..].IndexOf((byte)'"');

        if (closing <= 0)
        {
            return -1;
        }

        valueEnd = valueStart + closing;
        return valueEnd + 1;
    }
}

/// <summary>The anchor GitHub gives a heading's title, before it numbers a repeat.</summary>
/// <remarks>
/// A link gives its text, and an HTML tag is dropped, outside inline code alone, so inline code keeps its brackets'
/// text and its tags, and a link's text keeps its inline code. The title is then in lower case, keeps its letters,
/// its non-spacing marks, its digits, its connectors, its spaces and its hyphens, and each space becomes a hyphen.
/// </remarks>
internal static class HeadingSlug
{
    /// <summary>Creates a title's slug.</summary>
    /// <param name="title">The heading's title.</param>
    /// <returns>Its slug.</returns>
    public static string Create(string title)
    {
        ArgumentNullException.ThrowIfNull(title);
        string linked = ReplaceLinks(title);
        StringBuilder heading = new(linked.Length);
        int at = 0;

        // Inline code keeps its tags, and the text between the spans drops them.
        while (at < linked.Length)
        {
            int span = FindCodeSpan(linked, at, out int spanEnd);
            int textEnd = span < 0 ? linked.Length : span;
            AppendWithoutTags(heading, linked.AsSpan(at, textEnd - at));

            if (span < 0)
            {
                break;
            }

            heading.Append(linked, span, spanEnd - span);
            at = spanEnd;
        }

        StringBuilder slug = new(heading.Length);

        foreach (char character in heading.ToString().ToLowerInvariant())
        {
            if (character == ' ')
            {
                slug.Append('-');
            }
            else if (character == '-' || IsKept(CharUnicodeInfo.GetUnicodeCategory(character)))
            {
                slug.Append(character);
            }
        }

        return slug.ToString();
    }

    private static bool IsKept(UnicodeCategory category) => category is UnicodeCategory.UppercaseLetter
        or UnicodeCategory.LowercaseLetter or UnicodeCategory.TitlecaseLetter or UnicodeCategory.ModifierLetter
        or UnicodeCategory.OtherLetter or UnicodeCategory.NonSpacingMark or UnicodeCategory.DecimalDigitNumber
        or UnicodeCategory.ConnectorPunctuation;

    // The title with each link replaced by its text, inline code left as it is.
    private static string ReplaceLinks(string title)
    {
        StringBuilder replaced = new(title.Length);
        int at = 0;

        while (at < title.Length)
        {
            char character = title[at];

            if (character == '`')
            {
                int closing = title.IndexOf('`', at + 1);

                if (closing >= 0)
                {
                    replaced.Append(title, at, closing + 1 - at);
                    at = closing + 1;
                    continue;
                }
            }
            else if (character == '[')
            {
                int closing = title.IndexOf(']', at + 1);

                if (closing >= 0 && closing + 1 < title.Length && title[closing + 1] == '(')
                {
                    int end = title.IndexOf(')', closing + 2);

                    if (end >= 0)
                    {
                        replaced.Append(title, at + 1, closing - at - 1);
                        at = end + 1;
                        continue;
                    }
                }
            }

            replaced.Append(character);
            at++;
        }

        return replaced.ToString();
    }

    // The first code span at or after a position, a backtick, the text up to the next and that backtick, or -1. A
    // backtick nothing closes opens no span, and text that starts with it is kept whole, tags and all.
    private static int FindCodeSpan(string text, int at, out int end)
    {
        end = -1;
        int opening = text.IndexOf('`', at);

        if (opening < 0)
        {
            return -1;
        }

        int closing = text.IndexOf('`', opening + 1);

        if (closing < 0)
        {
            end = text.Length;
            return opening == at ? at : -1;
        }

        end = closing + 1;
        return opening;
    }

    // Appends text with each HTML tag, a bracket, a character at least and a closing bracket, dropped.
    private static void AppendWithoutTags(StringBuilder builder, ReadOnlySpan<char> text)
    {
        int at = 0;

        while (at < text.Length)
        {
            int opening = text[at..].IndexOf('<');

            if (opening < 0)
            {
                builder.Append(text[at..]);
                return;
            }

            opening += at;
            int closing = text[(opening + 1)..].IndexOf('>');

            if (closing <= 0)
            {
                builder.Append(text[at..(opening + 1)]);
                at = opening + 1;
                continue;
            }

            builder.Append(text[at..opening]);
            at = opening + 1 + closing + 1;
        }
    }
}
