namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>
/// The lines of a UTF-8 document: where each starts and ends in its bytes. A line ends at a line feed, a carriage return
/// or both, a byte order mark that opens the document is none of its first line, and a last line break ends the last
/// line rather than starting another, as .NET reads a file's lines.
/// </summary>
internal sealed class DocumentLines
{
    private readonly int[] starts;
    private readonly int[] ends;

    private DocumentLines(int[] starts, int[] ends)
    {
        this.starts = starts;
        this.ends = ends;
    }

    /// <summary>The number of lines.</summary>
    public int Count => starts.Length;

    /// <summary>Reads a document's lines.</summary>
    /// <param name="text">The document's bytes.</param>
    /// <returns>Its lines.</returns>
    public static DocumentLines Read(ReadOnlySpan<byte> text)
    {
        int count = CountLines(text);
        int[] starts = new int[count];
        int[] ends = new int[count];
        int at = StartOf(text);

        for (int line = 0; line < count; line++)
        {
            int length = text[at..].IndexOfAny((byte)'\n', (byte)'\r');
            int end = length < 0 ? text.Length : at + length;
            starts[line] = at;
            ends[line] = end;
            at = end < text.Length && text[end] == '\r' && end + 1 < text.Length && text[end + 1] == '\n' ? end + 2 : end + 1;
        }

        return new DocumentLines(starts, ends);
    }

    /// <summary>Counts a document's lines as <see cref="Read"/> reads them, without keeping them.</summary>
    /// <param name="text">The document's bytes.</param>
    /// <returns>The number of lines.</returns>
    public static int CountLines(ReadOnlySpan<byte> text)
    {
        text = text[StartOf(text)..];
        int count = 0;
        int at = 0;

        while (at < text.Length)
        {
            int length = text[at..].IndexOfAny((byte)'\n', (byte)'\r');
            count++;

            if (length < 0)
            {
                break;
            }

            int end = at + length;
            at = text[end] == '\r' && end + 1 < text.Length && text[end + 1] == '\n' ? end + 2 : end + 1;
        }

        return count;
    }

    /// <summary>Where a line starts in the document's bytes.</summary>
    public int StartOf(int line) => starts[line];

    /// <summary>Where a line ends in the document's bytes, before its line break.</summary>
    public int EndOf(int line) => ends[line];

    /// <summary>A line's bytes, without its line break.</summary>
    public ReadOnlySpan<byte> Slice(ReadOnlySpan<byte> text, int line) => text[starts[line]..ends[line]];

    // Where the text starts past a UTF-8 byte order mark.
    private static int StartOf(ReadOnlySpan<byte> text) => text.StartsWith("\uFEFF"u8) ? 3 : 0;
}
