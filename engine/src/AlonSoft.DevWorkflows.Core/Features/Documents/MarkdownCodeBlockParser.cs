namespace AlonSoft.DevWorkflows.Core.Features.Documents;

/// <summary>
/// Finds a Markdown document's code blocks, fenced and indented, at any depth of block quotes and list items, as
/// CommonMark's block structure gives them: the containers each line continues, lazy continuation of a paragraph, the
/// blocks that interrupt a paragraph and those that can't, and HTML blocks, whose lines are never code.
/// </summary>
/// <remarks>
/// <para>
/// It reads the block structure alone, line by line, in one pass over the document's bytes, and keeps only the code
/// blocks it finds. A document's last line, where it's empty, is none of its blocks.
/// </para>
/// <para>
/// A fenced block its container or the document closes ends at its last line of content, or at its opening fence
/// where it holds none. An indented block's lines of content end at its last line that isn't blank, and the block at the
/// last blank line it takes, or at the line before where that line holds nothing past its containers' markers. A
/// paragraph of link reference definitions alone takes no setext underline.
/// </para>
/// </remarks>
internal static class MarkdownCodeBlockParser
{
    /// <summary>Finds the code blocks of a document.</summary>
    /// <param name="text">The document's bytes.</param>
    /// <param name="lines">The document's lines.</param>
    /// <returns>Its code blocks, in the order they open.</returns>
    public static MarkdownCodeBlocks Parse(ReadOnlySpan<byte> text, DocumentLines lines)
    {
        ArgumentNullException.ThrowIfNull(lines);
        BlockScanner scanner = new(text, lines);
        return scanner.Scan();
    }
}

/// <summary>A document's code blocks, and the lines each holds.</summary>
/// <param name="Blocks">Each code block, in the order they open.</param>
/// <param name="ContentLines">Each block's lines of content, in order, each block's after the one before it.</param>
internal sealed record MarkdownCodeBlocks(IReadOnlyList<MarkdownCodeBlock> Blocks, IReadOnlyList<MarkdownCodeLine> ContentLines)
{
    /// <summary>Whether each of the document's lines is in a code block, its fences included.</summary>
    /// <param name="lineCount">The number of the document's lines.</param>
    /// <returns>A flag for each line.</returns>
    public bool[] MarkCodeLines(int lineCount)
    {
        bool[] code = new bool[lineCount];

        foreach (MarkdownCodeBlock block in Blocks)
        {
            for (int line = block.Opening; line <= block.Closing && line < lineCount; line++)
            {
                code[line] = true;
            }
        }

        return code;
    }
}

/// <summary>A code block: its first and last lines, counted from 0, and where its lines of content are.</summary>
/// <param name="Opening">Its first line: the opening fence, or an indented block's first line.</param>
/// <param name="Closing">Its last line: the closing fence, or its last line of content.</param>
/// <param name="Fenced">Whether it's fenced, rather than indented.</param>
/// <param name="FirstContentLine">The index of its first line of content in <see cref="MarkdownCodeBlocks.ContentLines"/>.</param>
/// <param name="ContentLineCount">The number of its lines of content.</param>
internal readonly record struct MarkdownCodeBlock(int Opening, int Closing, bool Fenced, int FirstContentLine, int ContentLineCount);

/// <summary>A line of a code block's content: the line, counted from 0, and where its content starts.</summary>
/// <param name="Line">The line.</param>
/// <param name="Start">Where its content starts in the document's bytes, past its containers' markers and indentation.</param>
/// <param name="Spaces">The spaces its content opens with that a tab the indentation consumed only partly stands for.</param>
internal readonly record struct MarkdownCodeLine(int Line, int Start, int Spaces);

// The kinds of block the scanner keeps open. A heading and a thematic break stay open until the next line, so that
// line reads them as the blocks they are.
internal enum BlockKind
{
    Document,
    BlockQuote,
    List,
    Item,
    Paragraph,
    FencedCode,
    IndentedCode,
    Html,
    Heading,
    ThematicBreak,
}

// An open block and what its kind keeps: a list's and an item's marker, a fence's, an indented block's lines, an HTML
// block's kind.
internal struct OpenBlock
{
    public BlockKind Kind;
    public bool HasChild;

    // A list's and an item's marker: the bullet, or the delimiter after an ordered item's number, and whether it's ordered.
    public byte Marker;
    public bool Ordered;
    public int MarkerOffset;
    public int Padding;

    // A fence's character, length and indentation, and a code block's opening line and lines.
    public byte FenceCharacter;
    public int FenceLength;
    public int FenceOffset;
    public int Opening;
    public int FirstContentLine;
    public int LastContentLine;
    public int LastTextLine;

    public int HtmlKind;

    // Where an indented block's last line ends as a span: the line it takes last, or the one before.
    public int SpanEndLine;
}

// The scanner's state over one line, and the blocks open, as CommonMark's reference parser keeps them.
internal ref struct BlockScanner
{
    private const int CodeIndent = 4;

    private readonly ReadOnlySpan<byte> text;
    private readonly DocumentLines lines;
    private readonly List<OpenBlock> open = [new OpenBlock { Kind = BlockKind.Document }];
    private readonly List<MarkdownCodeBlock> blocks = [];
    private readonly List<MarkdownCodeLine> contentLines = [];

    // The open paragraph's lines, each as its start and end in the text, past its containers and its indentation. Only
    // the tip can be a paragraph, so one paragraph is open at most.
    private readonly List<(int Start, int End)> paragraphLines = [];

    private ReadOnlySpan<byte> line;
    private int lineStart;
    private int lineNumber;
    private int offset;
    private int column;
    private bool partiallyConsumedTab;
    private int nextNonspace;
    private int nextNonspaceColumn;
    private int indent;
    private bool indented;
    private bool blank;
    private bool allClosed;
    private int lastMatched;

    public BlockScanner(ReadOnlySpan<byte> text, DocumentLines lines)
    {
        this.text = text;
        this.lines = lines;
    }

    private readonly int Tip => open.Count - 1;

    private readonly BlockKind TipKind => open[^1].Kind;

    public MarkdownCodeBlocks Scan()
    {
        // A last line that's empty is no line of the text, as a parser reads the lines joined.
        int scanned = lines.Count > 0 && lines.StartOf(lines.Count - 1) == lines.EndOf(lines.Count - 1) ? lines.Count - 1 : lines.Count;

        for (lineNumber = 0; lineNumber < scanned; lineNumber++)
        {
            lineStart = lines.StartOf(lineNumber);
            line = lines.Slice(text, lineNumber);
            ScanLine();
        }

        while (open.Count > 1)
        {
            Close(scanned - 1);
        }

        return new MarkdownCodeBlocks(blocks, contentLines);
    }

    private void ScanLine()
    {
        offset = 0;
        column = 0;
        partiallyConsumedTab = false;
        int container = 0;

        // Each open block the line continues, from the document down.
        while (container < Tip)
        {
            int child = container + 1;
            FindNextNonspace();
            Continuation continuation = Continue(child);

            if (continuation == Continuation.Consumed)
            {
                return;
            }

            if (continuation == Continuation.Unmatched)
            {
                break;
            }

            container = child;
        }

        allClosed = container == Tip;
        lastMatched = container;
        BlockKind matchedKind = open[container].Kind;
        bool matchedLeaf = matchedKind is BlockKind.FencedCode or BlockKind.IndentedCode or BlockKind.Html;

        // Each block the line starts, a container's marker and then the rest of the line.
        while (!matchedLeaf)
        {
            FindNextNonspace();
            Start start = TryStart(ref container);

            if (start == Start.Leaf)
            {
                matchedLeaf = true;
                break;
            }

            if (start == Start.None)
            {
                AdvanceNextNonspace();
                break;
            }
        }

        // A paragraph's text continues it lazily past the containers the line didn't continue.
        if (!allClosed && !blank && TipKind == BlockKind.Paragraph)
        {
            NoteParagraphLine();
            return;
        }

        CloseUnmatched();
        container = Tip;
        BlockKind kind = open[container].Kind;

        if (kind is BlockKind.FencedCode or BlockKind.IndentedCode)
        {
            AddCodeLine(container);
        }
        else if (kind == BlockKind.Html)
        {
            int htmlKind = open[container].HtmlKind;

            if (htmlKind <= 5 && HtmlBlocks.Ends(htmlKind, line[Math.Min(offset, line.Length)..]))
            {
                Close(lineNumber);
            }
        }
        else if (kind == BlockKind.Paragraph)
        {
            NoteParagraphLine();
        }
        else if (offset < line.Length && !blank)
        {
            AddChild(BlockKind.Paragraph);
            paragraphLines.Clear();
            AdvanceNextNonspace();
            NoteParagraphLine();
        }
    }

    private Continuation Continue(int index)
    {
        OpenBlock block = open[index];

        switch (block.Kind)
        {
            case BlockKind.BlockQuote:
                if (!indented && Peek(nextNonspace) == '>')
                {
                    AdvanceNextNonspace();
                    AdvanceOffset(1, columns: false);

                    if (IsSpaceOrTab(Peek(offset)))
                    {
                        AdvanceOffset(1, columns: true);
                    }

                    return Continuation.Matched;
                }

                return Continuation.Unmatched;

            case BlockKind.List:
                return Continuation.Matched;

            case BlockKind.Item:
                if (blank)
                {
                    if (!block.HasChild)
                    {
                        return Continuation.Unmatched;
                    }

                    AdvanceNextNonspace();
                }
                else if (indent >= block.MarkerOffset + block.Padding)
                {
                    AdvanceOffset(block.MarkerOffset + block.Padding, columns: true);
                }
                else
                {
                    return Continuation.Unmatched;
                }

                return Continuation.Matched;

            case BlockKind.FencedCode:
                if (indent <= 3 && Peek(nextNonspace) == block.FenceCharacter && ClosesFence(block))
                {
                    block.LastTextLine = lineNumber;
                    open[index] = block;
                    Close(lineNumber, closedByFence: true);
                    return Continuation.Consumed;
                }

                for (int spaces = block.FenceOffset; spaces > 0 && IsSpaceOrTab(Peek(offset)); spaces--)
                {
                    AdvanceOffset(1, columns: true);
                }

                return Continuation.Matched;

            case BlockKind.IndentedCode:
                if (indent >= CodeIndent)
                {
                    AdvanceOffset(CodeIndent, columns: true);
                }
                else if (blank)
                {
                    AdvanceNextNonspace();
                }
                else
                {
                    return Continuation.Unmatched;
                }

                return Continuation.Matched;

            case BlockKind.Html:
                return blank && block.HtmlKind >= 6 ? Continuation.Unmatched : Continuation.Matched;

            case BlockKind.Paragraph:
                return blank ? Continuation.Unmatched : Continuation.Matched;

            default:
                return Continuation.Unmatched;
        }
    }

    private Start TryStart(ref int container)
    {
        BlockKind containerKind = open[container].Kind;
        ReadOnlySpan<byte> rest = line[nextNonspace..];

        if (!indented)
        {
            byte first = rest.IsEmpty ? (byte)0 : rest[0];

            if (first == '>')
            {
                AdvanceNextNonspace();
                AdvanceOffset(1, columns: false);

                if (IsSpaceOrTab(Peek(offset)))
                {
                    AdvanceOffset(1, columns: true);
                }

                CloseUnmatched();
                AddChild(BlockKind.BlockQuote);
                container = Tip;
                return Start.Container;
            }

            if (first == '#' && IsAtxHeading(rest))
            {
                AdvanceNextNonspace();
                CloseUnmatched();
                AddChild(BlockKind.Heading);
                ConsumeLine();
                container = Tip;
                return Start.Leaf;
            }

            if ((first == '`' || first == '~') && OpensFence(rest, out int fenceLength))
            {
                int fenceOffset = indent;
                CloseUnmatched();
                AddChild(BlockKind.FencedCode);
                OpenBlock fence = open[Tip];
                fence.FenceCharacter = first;
                fence.FenceLength = fenceLength;
                fence.FenceOffset = fenceOffset;
                open[Tip] = fence;
                AdvanceNextNonspace();
                ConsumeLine();
                container = Tip;
                return Start.Leaf;
            }

            if (first == '<')
            {
                int htmlKind = HtmlBlocks.Opens(rest);
                bool interruptsParagraph = containerKind == BlockKind.Paragraph || (!allClosed && !blank && TipKind == BlockKind.Paragraph);

                if (htmlKind > 0 && (htmlKind < 7 || !interruptsParagraph))
                {
                    CloseUnmatched();
                    AddChild(BlockKind.Html);
                    OpenBlock html = open[Tip];
                    html.HtmlKind = htmlKind;
                    open[Tip] = html;
                    container = Tip;
                    return Start.Leaf;
                }
            }

            if (containerKind == BlockKind.Paragraph && (first == '=' || first == '-') && IsSetextUnderline(rest) && !ParagraphIsDefinitionsAlone())
            {
                CloseUnmatched();
                OpenBlock heading = open[container];
                heading.Kind = BlockKind.Heading;
                open[container] = heading;
                ConsumeLine();
                return Start.Leaf;
            }

            if ((first == '*' || first == '_' || first == '-') && IsThematicBreak(rest))
            {
                CloseUnmatched();
                AddChild(BlockKind.ThematicBreak);
                ConsumeLine();
                container = Tip;
                return Start.Leaf;
            }
        }

        if ((!indented || containerKind == BlockKind.List) && TryParseListMarker(containerKind, out OpenBlock item))
        {
            CloseUnmatched();

            if (TipKind != BlockKind.List || !ListsMatch(open[Tip], item))
            {
                OpenBlock list = item;
                list.Kind = BlockKind.List;
                AddChild(list);
            }

            AddChild(item);
            container = Tip;
            return Start.Container;
        }

        if (indented && TipKind != BlockKind.Paragraph && !blank)
        {
            AdvanceOffset(CodeIndent, columns: true);
            CloseUnmatched();
            AddChild(BlockKind.IndentedCode);
            container = Tip;
            return Start.Leaf;
        }

        return Start.None;
    }

    private bool TryParseListMarker(BlockKind containerKind, out OpenBlock item)
    {
        item = default;

        if (indent >= CodeIndent)
        {
            return false;
        }

        ReadOnlySpan<byte> rest = line[nextNonspace..];
        int markerLength;
        byte marker;
        bool ordered = false;

        if (!rest.IsEmpty && (rest[0] == '*' || rest[0] == '+' || rest[0] == '-'))
        {
            marker = rest[0];
            markerLength = 1;
        }
        else
        {
            int digits = 0;
            long number = 0;

            while (digits < rest.Length && digits < 10 && char.IsAsciiDigit((char)rest[digits]))
            {
                number = (number * 10) + (rest[digits] - '0');
                digits++;
            }

            if (digits == 0 || digits > 9 || digits >= rest.Length || (rest[digits] != '.' && rest[digits] != ')'))
            {
                return false;
            }

            // An ordered list interrupts a paragraph only where it starts at 1.
            if (containerKind == BlockKind.Paragraph && number != 1)
            {
                return false;
            }

            marker = rest[digits];
            markerLength = digits + 1;
            ordered = true;
        }

        if (markerLength < rest.Length && !IsSpaceOrTab(rest[markerLength]))
        {
            return false;
        }

        // An empty item never interrupts a paragraph.
        if (containerKind == BlockKind.Paragraph && rest[markerLength..].IndexOfAnyExcept((byte)' ', (byte)'\t') < 0)
        {
            return false;
        }

        int markerOffset = indent;
        AdvanceNextNonspace();
        AdvanceOffset(markerLength, columns: true);
        int spacesStartColumn = column;
        int spacesStartOffset = offset;

        do
        {
            AdvanceOffset(1, columns: true);
        }
        while (column - spacesStartColumn < 5 && IsSpaceOrTab(Peek(offset)));

        bool blankItem = offset >= line.Length;
        int spacesAfterMarker = column - spacesStartColumn;
        int padding;

        if (spacesAfterMarker >= 5 || spacesAfterMarker < 1 || blankItem)
        {
            padding = markerLength + 1;
            column = spacesStartColumn;
            offset = spacesStartOffset;

            if (IsSpaceOrTab(Peek(offset)))
            {
                AdvanceOffset(1, columns: true);
            }
        }
        else
        {
            padding = markerLength + spacesAfterMarker;
        }

        item = new OpenBlock
        {
            Kind = BlockKind.Item,
            Marker = marker,
            Ordered = ordered,
            MarkerOffset = markerOffset,
            Padding = padding,
        };
        return true;
    }

    private static bool ListsMatch(OpenBlock list, OpenBlock item) => list.Ordered == item.Ordered && list.Marker == item.Marker;

    private readonly bool ClosesFence(OpenBlock fence)
    {
        ReadOnlySpan<byte> rest = line[nextNonspace..];
        int length = rest.IndexOfAnyExcept(fence.FenceCharacter);
        length = length < 0 ? rest.Length : length;
        return length >= 3 && length >= fence.FenceLength && rest[length..].IndexOfAnyExcept((byte)' ', (byte)'\t') < 0;
    }

    private static bool OpensFence(ReadOnlySpan<byte> rest, out int length)
    {
        length = rest.IndexOfAnyExcept(rest[0]);
        length = length < 0 ? rest.Length : length;

        // A backtick fence's info string holds no backtick.
        return length >= 3 && (rest[0] != '`' || !rest[length..].Contains((byte)'`'));
    }

    private static bool IsAtxHeading(ReadOnlySpan<byte> rest)
    {
        int hashes = rest.IndexOfAnyExcept((byte)'#');
        hashes = hashes < 0 ? rest.Length : hashes;
        return hashes is >= 1 and <= 6 && (hashes == rest.Length || IsSpaceOrTab(rest[hashes]));
    }

    private static bool IsSetextUnderline(ReadOnlySpan<byte> rest)
    {
        int length = rest.IndexOfAnyExcept(rest[0]);
        return length < 0 || rest[length..].IndexOfAnyExcept((byte)' ', (byte)'\t') < 0;
    }

    private static bool IsThematicBreak(ReadOnlySpan<byte> rest)
    {
        byte character = rest[0];
        int count = 0;

        foreach (byte current in rest)
        {
            if (current == character)
            {
                count++;
            }
            else if (!IsSpaceOrTab(current))
            {
                return false;
            }
        }

        return count >= 3;
    }

    private void AddChild(BlockKind kind) => AddChild(new OpenBlock { Kind = kind });

    private void AddChild(OpenBlock block)
    {
        while (!CanContain(TipKind, block.Kind))
        {
            Close(lineNumber - 1);
        }

        OpenBlock parent = open[Tip];
        parent.HasChild = true;
        open[Tip] = parent;
        block.HasChild = false;
        block.Opening = lineNumber;
        block.FirstContentLine = contentLines.Count;
        block.LastContentLine = -1;
        block.LastTextLine = -1;
        open.Add(block);
    }

    private static bool CanContain(BlockKind parent, BlockKind child) => parent switch
    {
        BlockKind.Document or BlockKind.BlockQuote or BlockKind.Item => child != BlockKind.Item,
        BlockKind.List => child == BlockKind.Item,
        _ => false,
    };

    private void AddCodeLine(int index)
    {
        OpenBlock block = open[index];

        // A fence's opening line holds its info string, never its content.
        if (block.Kind == BlockKind.FencedCode && lineNumber == block.Opening)
        {
            return;
        }

        // A tab the indentation consumed in part gives the spaces left of it, and the tab itself is skipped.
        int spaces = partiallyConsumedTab ? 4 - (column % 4) : 0;
        int start = Math.Min(partiallyConsumedTab ? offset + 1 : offset, line.Length);
        contentLines.Add(new MarkdownCodeLine(lineNumber, lineStart + start, spaces));
        block.LastContentLine = lineNumber;
        block.SpanEndLine = start == line.Length && start == 0 && spaces == 0 ? lineNumber - 1 : lineNumber;

        if (line[start..].IndexOfAnyExcept((byte)' ', (byte)'\t') >= 0)
        {
            block.LastTextLine = lineNumber;
        }

        open[index] = block;
    }

    // Notes a paragraph's line, from where the line's containers and its indentation end.
    private void NoteParagraphLine()
    {
        paragraphLines.Add((lineStart + Math.Min(nextNonspace, line.Length), lineStart + line.Length));
    }

    // Whether the open paragraph is link reference definitions alone, which a setext underline makes no heading of.
    private readonly bool ParagraphIsDefinitionsAlone()
    {
        if (paragraphLines.Count == 0 || paragraphLines[0].Start >= paragraphLines[0].End || text[paragraphLines[0].Start] != '[')
        {
            return false;
        }

        int length = 0;

        foreach ((int start, int end) in paragraphLines)
        {
            length += end - start + 1;
        }

        byte[] rented = Infrastructure.Repositories.RepositoryContent.Pool.Rent(length);

        try
        {
            int at = 0;

            foreach ((int start, int end) in paragraphLines)
            {
                text[start..end].CopyTo(rented.AsSpan(at));
                at += end - start;
                rented[at++] = (byte)'\n';
            }

            return LinkDefinitions.AreAlone(rented.AsSpan(0, length));
        }
        finally
        {
            Infrastructure.Repositories.RepositoryContent.Pool.Return(rented);
        }
    }

    private void CloseUnmatched()
    {
        if (!allClosed)
        {
            while (Tip > lastMatched)
            {
                Close(lineNumber - 1);
            }

            allClosed = true;
        }
    }

    private void Close(int closingLine, bool closedByFence = false)
    {
        OpenBlock block = open[Tip];
        open.RemoveAt(Tip);

        if (block.Kind == BlockKind.FencedCode)
        {
            int closing = closedByFence ? closingLine : Math.Max(block.Opening, block.LastContentLine);
            blocks.Add(new MarkdownCodeBlock(block.Opening, closing, Fenced: true, block.FirstContentLine, contentLines.Count - block.FirstContentLine));
        }
        else if (block.Kind == BlockKind.IndentedCode)
        {
            // An indented block's blank lines at its end are none of it.
            int kept = block.FirstContentLine;

            while (kept < contentLines.Count && contentLines[kept].Line <= block.LastTextLine)
            {
                kept++;
            }

            int closing = Math.Max(block.LastTextLine, block.SpanEndLine);
            blocks.Add(new MarkdownCodeBlock(block.Opening, closing, Fenced: false, block.FirstContentLine, kept - block.FirstContentLine));
            contentLines.RemoveRange(kept, contentLines.Count - kept);
        }
    }

    private void FindNextNonspace()
    {
        int at = offset;
        int columns = column;

        while (at < line.Length)
        {
            byte current = line[at];

            if (current == ' ')
            {
                at++;
                columns++;
            }
            else if (current == '\t')
            {
                at++;
                columns += 4 - (columns % 4);
            }
            else
            {
                break;
            }
        }

        blank = at >= line.Length;
        nextNonspace = at;
        nextNonspaceColumn = columns;
        indent = columns - column;
        indented = indent >= CodeIndent;
    }

    private void AdvanceNextNonspace()
    {
        offset = nextNonspace;
        column = nextNonspaceColumn;
        partiallyConsumedTab = false;
    }

    private void AdvanceOffset(int count, bool columns)
    {
        while (count > 0 && offset < line.Length)
        {
            if (line[offset] == '\t')
            {
                int charactersToTab = 4 - (column % 4);

                if (columns)
                {
                    partiallyConsumedTab = charactersToTab > count;
                    int advanced = charactersToTab > count ? count : charactersToTab;
                    column += advanced;
                    offset += partiallyConsumedTab ? 0 : 1;
                    count -= advanced;
                }
                else
                {
                    partiallyConsumedTab = false;
                    column += charactersToTab;
                    offset++;
                    count--;
                }
            }
            else
            {
                partiallyConsumedTab = false;
                offset++;
                column++;
                count--;
            }
        }
    }

    private void ConsumeLine()
    {
        offset = line.Length;
        partiallyConsumedTab = false;
    }

    private readonly byte Peek(int at) => at < line.Length ? line[at] : (byte)0;

    private static bool IsSpaceOrTab(byte character) => character is (byte)' ' or (byte)'\t';

    private enum Continuation
    {
        Matched,
        Unmatched,
        Consumed,
    }

    private enum Start
    {
        None,
        Container,
        Leaf,
    }
}
