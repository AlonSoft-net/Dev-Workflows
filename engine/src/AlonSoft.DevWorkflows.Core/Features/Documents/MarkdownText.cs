using System.Buffers;
using System.Text;

namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>What the Markdown parsers read of UTF-8 text: whitespace, as .NET reads it, and UTF-8 decoding.</summary>
internal static class MarkdownText
{
    private static readonly SearchValues<byte> AsciiWhitespace = SearchValues.Create(" \t\n\v\f\r"u8);

    /// <summary>
    /// The number of bytes of the whitespace character at a position, as .NET's <c>char.IsWhiteSpace</c> takes one, or 0
    /// where the character there is none.
    /// </summary>
    /// <param name="text">The text.</param>
    /// <param name="at">The position, within the text.</param>
    /// <returns>The character's length in bytes, or 0.</returns>
    public static int WhitespaceLength(ReadOnlySpan<byte> text, int at)
    {
        byte first = text[at];

        if (first < 0x80)
        {
            return AsciiWhitespace.Contains(first) ? 1 : 0;
        }

        return Rune.DecodeFromUtf8(text[at..], out Rune rune, out int length) == OperationStatus.Done && Rune.IsWhiteSpace(rune) ? length : 0;
    }

    /// <summary>Whether the character at a position is whitespace.</summary>
    public static bool IsWhitespace(ReadOnlySpan<byte> text, int at) => WhitespaceLength(text, at) > 0;

    /// <summary>The number of bytes of the character at a position: 1 for ASCII or a byte UTF-8 can't decode.</summary>
    public static int CharacterLength(ReadOnlySpan<byte> text, int at)
    {
        if (text[at] < 0x80)
        {
            return 1;
        }

        _ = Rune.DecodeFromUtf8(text[at..], out _, out int length);
        return Math.Max(length, 1);
    }

    /// <summary>Decodes UTF-8 bytes as .NET reads a file, a byte it can't decode as the replacement character.</summary>
    public static string Decode(ReadOnlySpan<byte> bytes) => Encoding.UTF8.GetString(bytes);
}
