namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>
/// Whether a line is a link reference definition on its own, as CommonMark reads one: a label, a colon, a destination and
/// an optional title, then whitespace alone.
/// </summary>
/// <remarks>A definition whose destination or title starts on the line after its label is read as text.</remarks>
internal static class LinkDefinitions
{
    /// <summary>Whether a line, from its first character past its indentation, is a link reference definition.</summary>
    /// <param name="line">The line.</param>
    /// <returns>Whether it's a definition.</returns>
    public static bool IsDefinition(ReadOnlySpan<byte> line)
    {
        if (line.IsEmpty || line[0] != '[')
        {
            return false;
        }

        int at = 1;
        bool hasText = false;

        while (at < line.Length && line[at] != ']')
        {
            if (line[at] == '[')
            {
                return false;
            }

            if (line[at] == '\\' && at + 1 < line.Length)
            {
                at++;
            }

            hasText |= !IsSpaceOrTab(line[at]);
            at++;
        }

        if (!hasText || at + 1 >= line.Length || line[at + 1] != ':')
        {
            return false;
        }

        at = Skip(line, at + 2);

        if (at >= line.Length)
        {
            return false;
        }

        if (line[at] == '<')
        {
            int closing = line[(at + 1)..].IndexOfAny((byte)'>', (byte)'<');

            if (closing < 0 || line[at + 1 + closing] != '>')
            {
                return false;
            }

            at += closing + 2;
        }
        else
        {
            int depth = 0;
            int start = at;

            while (at < line.Length && line[at] > ' ')
            {
                depth += line[at] == '(' ? 1 : line[at] == ')' ? -1 : 0;

                if (depth < 0)
                {
                    return false;
                }

                at += line[at] == '\\' && at + 1 < line.Length ? 2 : 1;
            }

            if (at == start || depth != 0)
            {
                return false;
            }
        }

        int beforeTitle = at;
        at = Skip(line, at);

        if (at >= line.Length)
        {
            return true;
        }

        if (at == beforeTitle)
        {
            return false;
        }

        byte opening = line[at];
        byte closingQuote = opening switch
        {
            (byte)'"' => (byte)'"',
            (byte)'\'' => (byte)'\'',
            (byte)'(' => (byte)')',
            _ => 0,
        };

        if (closingQuote == 0)
        {
            return false;
        }

        for (at++; at < line.Length; at++)
        {
            if (line[at] == '\\')
            {
                at++;
            }
            else if (line[at] == closingQuote)
            {
                return Skip(line, at + 1) >= line.Length;
            }
        }

        return false;
    }

    private static int Skip(ReadOnlySpan<byte> line, int at)
    {
        while (at < line.Length && IsSpaceOrTab(line[at]))
        {
            at++;
        }

        return at;
    }

    private static bool IsSpaceOrTab(byte character) => character is (byte)' ' or (byte)'\t';
}
