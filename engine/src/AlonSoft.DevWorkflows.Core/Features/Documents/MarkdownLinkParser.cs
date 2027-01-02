using System.Buffers;
using System.Net;

namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>
/// Finds the links a Markdown document's prose gives, outside its code blocks and its inline code: each inline link and
/// image, each reference link or image whose definition the prose holds, and each HTML link, an <c>a</c> element's
/// <c>href</c> or an <c>img</c> element's <c>src</c>.
/// </summary>
/// <remarks>
/// <para>
/// A label holds no bracket, and runs across the lines it wraps over, never past a blank line. A target in angle
/// brackets is read within them, spaces and all, and a title in double quotes may follow an inline target. A
/// definition names its label once, the first winning, its label compared with its whitespace made single spaces and
/// in upper case; a footnote's label opens with <c>^</c> and defines nothing. A reference is read past the label it
/// follows, so a bracket after a label no definition names can open a link itself.
/// </para>
/// <para>
/// Inline code is a run of backticks no backslash escapes, and the text on its line up to the next run of the same
/// length. An HTML link's value is in double quotes, in single quotes or bare, its character references decoded, and
/// its tag may wrap across lines.
/// </para>
/// </remarks>
internal static class MarkdownLinkParser
{
    private static readonly SearchValues<byte> LabelEnds = SearchValues.Create("[]\n"u8);
    private static readonly SearchValues<byte> AngleTargetEnds = SearchValues.Create("<>\n"u8);
    private static readonly SearchValues<byte> ReferenceEnds = SearchValues.Create("]\n"u8);
    private static readonly SearchValues<byte> LinkOpenings = SearchValues.Create("[<"u8);

    /// <summary>Finds the links of a document's prose.</summary>
    /// <param name="text">The document's bytes.</param>
    /// <param name="lines">The document's lines.</param>
    /// <param name="code">Whether each line is in a code block.</param>
    /// <returns>Each link, in the order its kind and position give: the Markdown links, then the HTML links.</returns>
    public static IReadOnlyList<MarkdownLink> Parse(ReadOnlySpan<byte> text, DocumentLines lines, bool[] code) => Parse(text, lines, code, ArrayPool<byte>.Shared, out _);

    /// <summary>Finds the links of a document's prose, and counts the work the search for HTML links does.</summary>
    /// <param name="text">The document's bytes.</param>
    /// <param name="lines">The document's lines.</param>
    /// <param name="code">Whether each line is in a code block.</param>
    /// <param name="proseBuffers">The pool the prose's buffer is rented from.</param>
    /// <param name="htmlSteps">How many times the search for HTML links examined a place of the prose.</param>
    /// <returns>Each link, in the order its kind and position give: the Markdown links, then the HTML links.</returns>
    internal static IReadOnlyList<MarkdownLink> Parse(ReadOnlySpan<byte> text, DocumentLines lines, bool[] code, ArrayPool<byte> proseBuffers, out long htmlSteps)
    {
        ArgumentNullException.ThrowIfNull(lines);
        ArgumentNullException.ThrowIfNull(code);

        byte[] rented = proseBuffers.Rent(Math.Max(text.Length + lines.Count, 1));
        int[] proseStarts = ArrayPool<int>.Shared.Rent(Math.Max(lines.Count, 1));
        int[] proseLines = ArrayPool<int>.Shared.Rent(Math.Max(lines.Count, 1));

        try
        {
            int length = 0;
            int proseCount = 0;

            for (int line = 0; line < lines.Count; line++)
            {
                if (code[line])
                {
                    continue;
                }

                if (proseCount > 0)
                {
                    rented[length++] = (byte)'\n';
                }

                proseStarts[proseCount] = length;
                proseLines[proseCount] = line;
                proseCount++;
                length += CopyWithoutCodeSpans(lines.Slice(text, line), rented.AsSpan(length));
            }

            ReadOnlySpan<byte> prose = rented.AsSpan(0, length);
            ProseLines map = new(proseStarts.AsSpan(0, proseCount), proseLines.AsSpan(0, proseCount));
            Dictionary<string, string> definitions = ReadDefinitions(prose, map);
            List<MarkdownLink> links = [];
            ReadMarkdownLinks(prose, map, definitions, links);
            htmlSteps = ReadHtmlLinks(prose, map, links);
            return links;
        }
        finally
        {
            proseBuffers.Return(rented);
            ArrayPool<int>.Shared.Return(proseStarts);
            ArrayPool<int>.Shared.Return(proseLines);
        }
    }

    // Copies a line without its inline code, and returns the number of bytes copied.
    private static int CopyWithoutCodeSpans(ReadOnlySpan<byte> line, Span<byte> destination)
    {
        int written = 0;
        int copiedTo = 0;
        int at = 0;

        while (at < line.Length)
        {
            int tick = line[at..].IndexOf((byte)'`');

            if (tick < 0)
            {
                break;
            }

            at += tick;
            int run = line[at..].IndexOfAnyExcept((byte)'`');
            run = run < 0 ? line.Length - at : run;

            // A run a backslash escapes, or one that follows another tick, opens no code.
            if (at > 0 && line[at - 1] == '\\')
            {
                at += run;
                continue;
            }

            int closing = FindClosingRun(line, at + run, run);

            if (closing < 0)
            {
                at += run;
                continue;
            }

            line[copiedTo..at].CopyTo(destination[written..]);
            written += at - copiedTo;
            at = closing + run;
            copiedTo = at;
        }

        line[copiedTo..].CopyTo(destination[written..]);
        return written + (line.Length - copiedTo);
    }

    // The position of the first run of exactly the length given after the content starts, where the content holds a
    // character at least.
    private static int FindClosingRun(ReadOnlySpan<byte> line, int contentStart, int length)
    {
        int at = contentStart + 1;

        while (at < line.Length)
        {
            int tick = line[at..].IndexOf((byte)'`');

            if (tick < 0)
            {
                return -1;
            }

            at += tick;
            int run = line[at..].IndexOfAnyExcept((byte)'`');
            run = run < 0 ? line.Length - at : run;

            if (line[at - 1] != '`' && run == length)
            {
                return at;
            }

            at += run;
        }

        return -1;
    }

    private static Dictionary<string, string> ReadDefinitions(ReadOnlySpan<byte> prose, ProseLines map)
    {
        Dictionary<string, string> definitions = new(StringComparer.Ordinal);

        for (int index = 0; index < map.Count; index++)
        {
            int start = map.StartOf(index);
            int end = index + 1 < map.Count ? map.StartOf(index + 1) - 1 : prose.Length;
            ReadOnlySpan<byte> line = prose[start..end];
            int spaces = line.IndexOfAnyExcept((byte)' ');

            if (spaces < 0 || spaces > 3 || line[spaces] != '[')
            {
                continue;
            }

            int labelStart = spaces + 1;

            if (labelStart >= line.Length || line[labelStart] is (byte)']' or (byte)'^')
            {
                continue;
            }

            int labelLength = line[labelStart..].IndexOf((byte)']');

            if (labelLength < 0 || labelStart + labelLength + 1 >= line.Length || line[labelStart + labelLength + 1] != ':')
            {
                continue;
            }

            int at = labelStart + labelLength + 2;

            while (at < line.Length && line[at] is (byte)' ' or (byte)'\t')
            {
                at++;
            }

            string? target = ReadDefinitionTarget(line, at);

            if (target is not null)
            {
                definitions.TryAdd(KeyOf(line.Slice(labelStart, labelLength)), target);
            }
        }

        return definitions;
    }

    private static string? ReadDefinitionTarget(ReadOnlySpan<byte> line, int at)
    {
        if (at >= line.Length)
        {
            return null;
        }

        if (line[at] == '<')
        {
            int length = line[(at + 1)..].IndexOfAny(AngleTargetEnds);
            return length > 0 && line[at + 1 + length] == '>' ? MarkdownText.Decode(line.Slice(at + 1, length)) : null;
        }

        int end = at;

        while (end < line.Length && line[end] is not ((byte)'<' or (byte)'>') && !MarkdownText.IsWhitespace(line, end))
        {
            end += MarkdownText.CharacterLength(line, end);
        }

        return end > at ? MarkdownText.Decode(line[at..end]) : null;
    }

    private static void ReadMarkdownLinks(ReadOnlySpan<byte> prose, ProseLines map, Dictionary<string, string> definitions, List<MarkdownLink> links)
    {
        int searchFrom = 0;
        int readTo = 0;

        while (searchFrom < prose.Length)
        {
            int bracket = prose[searchFrom..].IndexOf((byte)'[');

            if (bracket < 0)
            {
                return;
            }

            bracket += searchFrom;

            if (!TryMatchLink(prose, bracket, out LinkMatch match))
            {
                searchFrom = bracket + 1;
                continue;
            }

            // An image's exclamation mark sits on its bracket's line, and never within a reference read ahead, so a
            // link is placed and skipped by its bracket alone.
            searchFrom = match.End;

            if (bracket < readTo)
            {
                continue;
            }

            string? target = match.Target;

            if (target is null)
            {
                ReadOnlySpan<byte> key = match.HasReference && !IsWhitespaceAlone(prose[match.ReferenceStart..match.ReferenceEnd])
                    ? prose[match.ReferenceStart..match.ReferenceEnd]
                    : prose[match.LabelStart..match.LabelEnd];
                target = definitions.GetValueOrDefault(KeyOf(key));

                if (target is not null && match.HasReference)
                {
                    readTo = match.End + (match.ReferenceEnd - match.ReferenceStart) + 2;
                }
            }

            if (target is not null)
            {
                links.Add(new MarkdownLink(target, map.LineOf(bracket)));
            }
        }
    }

    // Matches a link at its opening bracket: the label, then an inline target, a reference that follows it, or nothing
    // that opens a target or a definition.
    private static bool TryMatchLink(ReadOnlySpan<byte> prose, int bracket, out LinkMatch match)
    {
        match = default;
        int at = bracket + 1;

        while (true)
        {
            int next = prose[at..].IndexOfAny(LabelEnds);

            if (next < 0)
            {
                return false;
            }

            at += next;

            if (prose[at] != '\n')
            {
                break;
            }

            // A label runs across a line break, never across a blank line.
            if (FollowsBlankLine(prose, at + 1))
            {
                return false;
            }

            at++;
        }

        if (prose[at] != ']')
        {
            return false;
        }

        int labelEnd = at;
        int after = at + 1;

        if (after < prose.Length && prose[after] == '(')
        {
            if (!TryMatchInlineTarget(prose, after + 1, out int targetStart, out int targetEnd, out int end))
            {
                return false;
            }

            match = new LinkMatch(bracket + 1, labelEnd, MarkdownText.Decode(prose[targetStart..targetEnd]), false, 0, 0, end);
            return true;
        }

        if (after < prose.Length && prose[after] == '[')
        {
            int length = prose[(after + 1)..].IndexOfAny(ReferenceEnds);

            if (length >= 0 && prose[after + 1 + length] == ']')
            {
                match = new LinkMatch(bracket + 1, labelEnd, null, true, after + 1, after + 1 + length, after);
                return true;
            }
        }

        if (after < prose.Length && prose[after] == ':')
        {
            return false;
        }

        match = new LinkMatch(bracket + 1, labelEnd, null, false, 0, 0, after);
        return true;
    }

    // Whether the text from a position opens with whitespace that holds a line break, so the line it ends is blank.
    private static bool FollowsBlankLine(ReadOnlySpan<byte> prose, int at)
    {
        while (at < prose.Length)
        {
            if (prose[at] == '\n')
            {
                return true;
            }

            int length = MarkdownText.WhitespaceLength(prose, at);

            if (length == 0)
            {
                return false;
            }

            at += length;
        }

        return false;
    }

    private static bool TryMatchInlineTarget(ReadOnlySpan<byte> prose, int at, out int targetStart, out int targetEnd, out int end)
    {
        targetStart = at;
        targetEnd = at;
        end = at;

        if (at >= prose.Length)
        {
            return false;
        }

        if (prose[at] == '<')
        {
            int length = prose[(at + 1)..].IndexOfAny(AngleTargetEnds);

            if (length <= 0 || prose[at + 1 + length] != '>')
            {
                return false;
            }

            targetStart = at + 1;
            targetEnd = at + 1 + length;
            at = targetEnd + 1;
        }
        else
        {
            if (prose[at] is (byte)')' or (byte)'<' || MarkdownText.IsWhitespace(prose, at))
            {
                return false;
            }

            targetStart = at;

            while (at < prose.Length && prose[at] != ')' && !MarkdownText.IsWhitespace(prose, at))
            {
                at += MarkdownText.CharacterLength(prose, at);
            }

            targetEnd = at;
        }

        // A title in double quotes, after whitespace, where a closing parenthesis follows it.
        int titleAt = at;

        while (titleAt < prose.Length && MarkdownText.WhitespaceLength(prose, titleAt) is > 0 and int length)
        {
            titleAt += length;
        }

        if (titleAt > at && titleAt < prose.Length && prose[titleAt] == '"')
        {
            int closing = prose[(titleAt + 1)..].IndexOf((byte)'"');

            if (closing >= 0 && titleAt + closing + 2 < prose.Length && prose[titleAt + closing + 2] == ')')
            {
                end = titleAt + closing + 3;
                return true;
            }
        }

        if (at < prose.Length && prose[at] == ')')
        {
            end = at + 1;
            return true;
        }

        return false;
    }

    // Reads the HTML links, and gives how many times it examined a place of the prose.
    private static long ReadHtmlLinks(ReadOnlySpan<byte> prose, ProseLines map, List<MarkdownLink> links)
    {
        int at = 0;
        long steps = 0;

        // Where a search for each attribute found none, up to the end of the tag it searched. A later element of the
        // same kind that opens before there searches a part of the same tag, and finds none either, so each part of the
        // prose is searched once for each attribute.
        HtmlSearch searched = new(-1, -1);

        while (at < prose.Length)
        {
            int opening = prose[at..].IndexOf((byte)'<');

            if (opening < 0)
            {
                return steps;
            }

            opening += at;
            steps++;

            if (TryMatchHtmlLink(prose, opening, ref searched, ref steps, out int valueStart, out int valueEnd, out int end))
            {
                links.Add(new MarkdownLink(WebUtility.HtmlDecode(MarkdownText.Decode(prose[valueStart..valueEnd])), map.LineOf(opening)));
                at = end;
            }
            else
            {
                at = opening + 1;
            }
        }

        return steps;
    }

    // Matches an a element's href or an img element's src at the element's opening bracket.
    private static bool TryMatchHtmlLink(ReadOnlySpan<byte> prose, int opening, ref HtmlSearch searched, ref long steps, out int valueStart, out int valueEnd, out int end)
    {
        valueStart = valueEnd = end = 0;
        int at = opening + 1;
        ReadOnlySpan<byte> attribute;
        bool isAnchor;

        if (at < prose.Length && (prose[at] | 0x20) == 'a')
        {
            attribute = "href"u8;
            isAnchor = true;
            at++;
        }
        else if (at + 2 < prose.Length && (prose[at] | 0x20) == 'i' && (prose[at + 1] | 0x20) == 'm' && (prose[at + 2] | 0x20) == 'g')
        {
            attribute = "src"u8;
            isAnchor = false;
            at += 3;
        }
        else
        {
            return false;
        }

        if (opening < (isAnchor ? searched.HrefTo : searched.SrcTo))
        {
            return false;
        }

        int space = at < prose.Length ? MarkdownText.WhitespaceLength(prose, at) : 0;

        if (space == 0)
        {
            return false;
        }

        // The attribute starts after whitespace, at the first place within the tag its value can be read.
        int candidate = at + space;

        while (true)
        {
            steps++;

            if (TryMatchAttribute(prose, candidate, attribute, out valueStart, out valueEnd, out end))
            {
                return true;
            }

            // The next candidate follows whitespace, within the tag.
            while (candidate < prose.Length && prose[candidate] != '>' && !MarkdownText.IsWhitespace(prose, candidate))
            {
                candidate += MarkdownText.CharacterLength(prose, candidate);
                steps++;
            }

            if (candidate >= prose.Length || prose[candidate] == '>')
            {
                searched = isAnchor ? searched with { HrefTo = candidate } : searched with { SrcTo = candidate };
                return false;
            }

            candidate += MarkdownText.CharacterLength(prose, candidate);
        }
    }

    // Where a search for each attribute of an HTML link found none: the end of the tag it searched.
    private readonly record struct HtmlSearch(int HrefTo, int SrcTo);

    private static bool TryMatchAttribute(ReadOnlySpan<byte> prose, int at, ReadOnlySpan<byte> attribute, out int valueStart, out int valueEnd, out int end)
    {
        valueStart = valueEnd = end = 0;

        if (at + attribute.Length > prose.Length)
        {
            return false;
        }

        for (int index = 0; index < attribute.Length; index++)
        {
            if ((prose[at + index] | 0x20) != attribute[index])
            {
                return false;
            }
        }

        at = SkipWhitespace(prose, at + attribute.Length);

        if (at >= prose.Length || prose[at] != '=')
        {
            return false;
        }

        at = SkipWhitespace(prose, at + 1);

        if (at >= prose.Length)
        {
            return false;
        }

        if (prose[at] is (byte)'"' or (byte)'\'')
        {
            int closing = prose[(at + 1)..].IndexOf(prose[at]);

            if (closing < 0)
            {
                return false;
            }

            valueStart = at + 1;
            valueEnd = at + 1 + closing;
            end = valueEnd + 1;
            return true;
        }

        int bare = at;

        while (bare < prose.Length && prose[bare] is not ((byte)'"' or (byte)'\'' or (byte)'>') && !MarkdownText.IsWhitespace(prose, bare))
        {
            bare += MarkdownText.CharacterLength(prose, bare);
        }

        valueStart = at;
        valueEnd = bare;
        end = bare;
        return bare > at;
    }

    private static int SkipWhitespace(ReadOnlySpan<byte> text, int at)
    {
        while (at < text.Length && MarkdownText.WhitespaceLength(text, at) is > 0 and int length)
        {
            at += length;
        }

        return at;
    }

    private static bool IsWhitespaceAlone(ReadOnlySpan<byte> text)
    {
        for (int at = 0; at < text.Length;)
        {
            int length = MarkdownText.WhitespaceLength(text, at);

            if (length == 0)
            {
                return false;
            }

            at += length;
        }

        return true;
    }

    // A label's key: its whitespace made single spaces, trimmed, in upper case.
    private static string KeyOf(ReadOnlySpan<byte> label)
    {
        string decoded = MarkdownText.Decode(label);
        System.Text.StringBuilder key = new(decoded.Length);
        bool space = false;

        foreach (char character in decoded)
        {
            if (char.IsWhiteSpace(character))
            {
                space = true;
                continue;
            }

            if (space && key.Length > 0)
            {
                key.Append(' ');
            }

            space = false;
            key.Append(character);
        }

        return key.ToString().ToUpperInvariant();
    }

    // Where each prose line starts in the prose's text, and the document's line it is.
    private readonly ref struct ProseLines(ReadOnlySpan<int> starts, ReadOnlySpan<int> documentLines)
    {
        private readonly ReadOnlySpan<int> starts = starts;
        private readonly ReadOnlySpan<int> documentLines = documentLines;

        public int Count => starts.Length;

        public int StartOf(int index) => starts[index];

        public int LineOf(int position)
        {
            int found = starts.BinarySearch(position);
            return documentLines[found < 0 ? ~found - 1 : found];
        }
    }

    private readonly record struct LinkMatch(
        int LabelStart,
        int LabelEnd,
        string? Target,
        bool HasReference,
        int ReferenceStart,
        int ReferenceEnd,
        int End);
}

/// <summary>A link a document gives: its target, as the document gives it, and the line it starts on, counted from 0.</summary>
/// <param name="Target">The target.</param>
/// <param name="Line">The line.</param>
internal readonly record struct MarkdownLink(string Target, int Line);
