namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>
/// Reads a paragraph's link reference definitions, as CommonMark reads them: a label, a colon, a destination and an
/// optional title, then whitespace alone to the line's end, each part on the line of the one before it or the next.
/// </summary>
internal static class LinkDefinitions
{
    // A label holds at most this many characters and escapes.
    private const int LabelLimit = 1000;

    // A destination's parentheses nest this deep at most.
    private const int ParenthesesLimit = 32;

    /// <summary>Whether a paragraph's text is link reference definitions alone, one after another from its start.</summary>
    /// <param name="content">The paragraph's lines, each from its first character past its indentation, and each ended by a line feed.</param>
    /// <returns>Whether every line belongs to a definition.</returns>
    public static bool AreAlone(ReadOnlySpan<byte> content)
    {
        int at = 0;

        while (at < content.Length && content[at] == '[')
        {
            int length = ReadDefinition(content[at..]);

            if (length == 0)
            {
                return false;
            }

            at += length;
        }

        return at >= content.Length;
    }

    // The length of the definition a text opens with, its line feed included, or 0 where it opens none.
    private static int ReadDefinition(ReadOnlySpan<byte> text)
    {
        int at = ReadLabel(text);

        if (at == 0 || at >= text.Length || text[at] != ':')
        {
            return 0;
        }

        at = SkipSpacesAndOneLineFeed(text, at + 1);
        int afterDestination = ReadDestination(text, at);

        if (afterDestination < 0)
        {
            return 0;
        }

        int beforeTitle = afterDestination;
        at = SkipSpacesAndOneLineFeed(text, beforeTitle);
        int afterTitle = at > beforeTitle ? ReadTitle(text, at) : -1;

        if (afterTitle >= 0 && ReadLineEnd(text, afterTitle) is > 0 and int titledEnd)
        {
            return titledEnd;
        }

        // A title that isn't one, or text after it, leaves the definition without a title, where its destination ends
        // its line.
        return ReadLineEnd(text, beforeTitle);
    }

    // Where a label ends, past its closing bracket, or 0 where the text opens with none, or with one of whitespace alone.
    private static int ReadLabel(ReadOnlySpan<byte> text)
    {
        int at = 1;
        int units = 0;
        bool hasText = false;

        while (at < text.Length && units <= LabelLimit)
        {
            byte character = text[at];

            if (character == ']')
            {
                return hasText ? at + 1 : 0;
            }

            if (character == '[')
            {
                return 0;
            }

            if (character == '\\' && at + 1 < text.Length)
            {
                at++;
            }

            hasText |= !IsWhitespace(text[at]);
            at++;
            units++;
        }

        return 0;
    }

    // Where a destination ends, or -1 where none starts here.
    private static int ReadDestination(ReadOnlySpan<byte> text, int at)
    {
        if (at < text.Length && text[at] == '<')
        {
            for (int index = at + 1; index < text.Length; index++)
            {
                byte character = text[index];

                if (character == '>')
                {
                    return index + 1;
                }

                if (character is (byte)'<' or (byte)'\n' or 0)
                {
                    return -1;
                }

                if (character == '\\' && index + 1 < text.Length)
                {
                    index++;
                }
            }

            return -1;
        }

        int start = at;
        int depth = 0;

        while (at < text.Length && text[at] > ' ' && text[at] != 0x7f)
        {
            byte character = text[at];

            if (character == '\\' && at + 1 < text.Length && IsAsciiPunctuation(text[at + 1]))
            {
                at += 2;
                continue;
            }

            if (character == '(')
            {
                if (++depth > ParenthesesLimit)
                {
                    return -1;
                }
            }
            else if (character == ')')
            {
                if (depth == 0)
                {
                    break;
                }

                depth--;
            }

            at++;
        }

        return at == start || depth != 0 ? -1 : at;
    }

    // Where a title ends, past its closing quote or parenthesis, or -1 where none starts here.
    private static int ReadTitle(ReadOnlySpan<byte> text, int at)
    {
        if (at >= text.Length)
        {
            return -1;
        }

        byte closing = text[at] switch
        {
            (byte)'"' => (byte)'"',
            (byte)'\'' => (byte)'\'',
            (byte)'(' => (byte)')',
            _ => 0,
        };

        if (closing == 0)
        {
            return -1;
        }

        for (int index = at + 1; index < text.Length; index++)
        {
            byte character = text[index];

            if (character == '\\' && index + 1 < text.Length)
            {
                index++;
            }
            else if (character == closing)
            {
                return index + 1;
            }
            else if (character == 0 || (closing == ')' && character == '('))
            {
                return -1;
            }
        }

        return -1;
    }

    // Where the line ends past spaces and tabs, its line feed included, or 0 where other text follows.
    private static int ReadLineEnd(ReadOnlySpan<byte> text, int at)
    {
        while (at < text.Length && text[at] is (byte)' ' or (byte)'\t')
        {
            at++;
        }

        return at >= text.Length ? at : text[at] == '\n' ? at + 1 : 0;
    }

    private static int SkipSpacesAndOneLineFeed(ReadOnlySpan<byte> text, int at)
    {
        while (at < text.Length && text[at] is (byte)' ' or (byte)'\t')
        {
            at++;
        }

        if (at < text.Length && text[at] == '\n')
        {
            at++;

            while (at < text.Length && text[at] is (byte)' ' or (byte)'\t')
            {
                at++;
            }
        }

        return at;
    }

    private static bool IsWhitespace(byte character) => character is (byte)' ' or (byte)'\t' or (byte)'\n' or (byte)'\r' or 0x0b or 0x0c;

    private static bool IsAsciiPunctuation(byte character) =>
        character is (>= 0x21 and <= 0x2f) or (>= 0x3a and <= 0x40) or (>= 0x5b and <= 0x60) or (>= 0x7b and <= 0x7e);
}
