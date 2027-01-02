using System.Buffers;

namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>
/// CommonMark's seven kinds of HTML block: the line that opens each, and, for the first five, the text that ends it. The
/// sixth and seventh end at a blank line, and the seventh never interrupts a paragraph.
/// </summary>
internal static class HtmlBlocks
{
    // The first kind's tags, whose block ends at its closing tag.
    private static readonly string[] RawTags = ["script", "pre", "textarea", "style"];

    // The sixth kind's tags, as CommonMark lists them.
    private static readonly HashSet<string>.AlternateLookup<ReadOnlySpan<char>> BlockTags = new HashSet<string>(
        [
            "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center", "col", "colgroup", "dd",
            "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form", "frame", "frameset",
            "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "iframe", "legend", "li", "link", "main", "menu",
            "menuitem", "nav", "noframes", "ol", "optgroup", "option", "p", "param", "search", "section", "summary", "table",
            "tbody", "td", "tfoot", "th", "thead", "title", "tr", "track", "ul",
        ],
        StringComparer.OrdinalIgnoreCase).GetAlternateLookup<ReadOnlySpan<char>>();

    /// <summary>The kind of HTML block a line opens, from its first character past its indentation, a <c>&lt;</c>.</summary>
    /// <param name="rest">The line from its <c>&lt;</c>.</param>
    /// <returns>The kind, 1 to 7, or 0 where the line opens none.</returns>
    public static int Opens(ReadOnlySpan<byte> rest)
    {
        if (rest.Length < 2 || rest[0] != '<')
        {
            return 0;
        }

        ReadOnlySpan<byte> after = rest[1..];

        foreach (string tag in RawTags)
        {
            if (StartsWithIgnoringCase(after, tag) && (after.Length == tag.Length || IsTagEnd(after[tag.Length])))
            {
                return 1;
            }
        }

        if (after.StartsWith("!--"u8))
        {
            return 2;
        }

        if (after[0] == '?')
        {
            return 3;
        }

        if (after.Length >= 2 && after[0] == '!' && char.IsAsciiLetter((char)after[1]))
        {
            return 4;
        }

        if (after.StartsWith("![CDATA["u8))
        {
            return 5;
        }

        ReadOnlySpan<byte> name = after[0] == '/' ? after[1..] : after;
        int nameLength = name.IndexOfAnyExcept(TagNameCharacters);
        nameLength = nameLength < 0 ? name.Length : nameLength;

        if (nameLength > 0 && nameLength <= 10 && IsBlockTag(name[..nameLength]))
        {
            ReadOnlySpan<byte> end = name[nameLength..];

            if (end.IsEmpty || end[0] is (byte)' ' or (byte)'\t' or (byte)'>' || end.StartsWith("/>"u8))
            {
                return 6;
            }
        }

        return OpensTagAlone(rest) ? 7 : 0;
    }

    /// <summary>Whether a line holds the text that ends an HTML block of the first five kinds.</summary>
    /// <param name="kind">The block's kind, 1 to 5.</param>
    /// <param name="text">The line's text within the block.</param>
    /// <returns>Whether the line ends the block.</returns>
    public static bool Ends(int kind, ReadOnlySpan<byte> text) => kind switch
    {
        1 => ContainsClosingRawTag(text),
        2 => text.IndexOf("-->"u8) >= 0,
        3 => text.IndexOf("?>"u8) >= 0,
        4 => text.Contains((byte)'>'),
        5 => text.IndexOf("]]>"u8) >= 0,
        _ => false,
    };

    private static readonly SearchValues<byte> TagNameCharacters =
        SearchValues.Create("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"u8);

    private static readonly SearchValues<byte> AttributeNameCharacters =
        SearchValues.Create("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.:-"u8);

    // What an unquoted attribute value never holds.
    private static readonly SearchValues<byte> UnquotedValueEnds =
        SearchValues.Create("\"'=<>` \t\n\v\f\r\0\u0001\u0002\u0003\u0004\u0005\u0006\u0007\u0008\u000e\u000f\u0010\u0011\u0012\u0013\u0014\u0015\u0016\u0017\u0018\u0019\u001a\u001b\u001c\u001d\u001e\u001f"u8);

    private static bool IsBlockTag(ReadOnlySpan<byte> name)
    {
        Span<char> characters = stackalloc char[name.Length];

        for (int at = 0; at < name.Length; at++)
        {
            characters[at] = (char)name[at];
        }

        return BlockTags.Contains((ReadOnlySpan<char>)characters);
    }

    private static bool IsTagEnd(byte character) => character is (byte)' ' or (byte)'\t' or (byte)'>';

    private static bool StartsWithIgnoringCase(ReadOnlySpan<byte> text, string prefix)
    {
        if (text.Length < prefix.Length)
        {
            return false;
        }

        for (int at = 0; at < prefix.Length; at++)
        {
            if (char.ToLowerInvariant((char)text[at]) != prefix[at])
            {
                return false;
            }
        }

        return true;
    }

    private static bool ContainsClosingRawTag(ReadOnlySpan<byte> text)
    {
        for (int at = text.IndexOf("</"u8); at >= 0; at = NextClosing(text, at))
        {
            ReadOnlySpan<byte> after = text[(at + 2)..];

            foreach (string tag in RawTags)
            {
                if (StartsWithIgnoringCase(after, tag) && after.Length > tag.Length && after[tag.Length] == '>')
                {
                    return true;
                }
            }
        }

        return false;
    }

    private static int NextClosing(ReadOnlySpan<byte> text, int at)
    {
        int next = text[(at + 1)..].IndexOf("</"u8);
        return next < 0 ? -1 : at + 1 + next;
    }

    // Whether a line is a complete open tag or closing tag and whitespace alone, as the seventh kind opens.
    private static bool OpensTagAlone(ReadOnlySpan<byte> rest)
    {
        int at = 1;
        bool closing = rest.Length > 1 && rest[1] == '/';

        if (closing)
        {
            at++;
        }

        if (at >= rest.Length || !char.IsAsciiLetter((char)rest[at]))
        {
            return false;
        }

        int nameLength = rest[at..].IndexOfAnyExcept(TagNameCharacters);
        at = nameLength < 0 ? rest.Length : at + nameLength;

        if (closing)
        {
            at = SkipWhitespace(rest, at);
            return at < rest.Length && rest[at] == '>' && IsWhitespaceAlone(rest[(at + 1)..]);
        }

        while (true)
        {
            int attributeStart = SkipWhitespace(rest, at);

            if (attributeStart > at && attributeStart < rest.Length && IsAttributeNameStart(rest[attributeStart]))
            {
                int nameEnd = rest[(attributeStart + 1)..].IndexOfAnyExcept(AttributeNameCharacters);
                at = nameEnd < 0 ? rest.Length : attributeStart + 1 + nameEnd;
                int valueStart = SkipWhitespace(rest, at);

                if (valueStart < rest.Length && rest[valueStart] == '=')
                {
                    valueStart = SkipWhitespace(rest, valueStart + 1);

                    if (!TrySkipAttributeValue(rest, valueStart, out at))
                    {
                        return false;
                    }
                }

                continue;
            }

            at = SkipWhitespace(rest, at);

            if (at < rest.Length && rest[at] == '/')
            {
                at++;
            }

            return at < rest.Length && rest[at] == '>' && IsWhitespaceAlone(rest[(at + 1)..]);
        }
    }

    private static bool TrySkipAttributeValue(ReadOnlySpan<byte> rest, int at, out int end)
    {
        end = at;

        if (at >= rest.Length)
        {
            return false;
        }

        if (rest[at] is (byte)'"' or (byte)'\'')
        {
            int closing = rest[(at + 1)..].IndexOf(rest[at]);

            if (closing < 0)
            {
                return false;
            }

            end = at + 1 + closing + 1;
            return true;
        }

        int length = rest[at..].IndexOfAny(UnquotedValueEnds);
        length = length < 0 ? rest.Length - at : length;
        end = at + length;
        return length > 0;
    }

    private static bool IsAttributeNameStart(byte character) => char.IsAsciiLetter((char)character) || character is (byte)'_' or (byte)':';

    private static int SkipWhitespace(ReadOnlySpan<byte> text, int at)
    {
        while (at < text.Length && text[at] is (byte)' ' or (byte)'\t')
        {
            at++;
        }

        return at;
    }

    private static bool IsWhitespaceAlone(ReadOnlySpan<byte> text) => text.IndexOfAnyExcept((byte)' ', (byte)'\t') < 0;
}
