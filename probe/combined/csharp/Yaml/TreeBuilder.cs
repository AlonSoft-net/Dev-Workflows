namespace Probe.Yaml;

/// <summary>The neutral events a library's parser gives, in its order.</summary>
public enum EventKind { DocumentStart, DocumentEnd, Scalar, Alias, MappingStart, MappingEnd, SequenceStart, SequenceEnd }

/// <summary>Builds the node tree from a library's events, translated into the neutral ones.</summary>
public sealed class TreeBuilder
{
    private readonly Stack<Node> open = new();
    private readonly Stack<Node?> pendingKeys = new();

    public NodeStream Stream { get; } = new();

    public void Add(EventKind kind, int line, int column, string? value = null, bool plain = false, string? anchor = null, string? tag = null, bool flow = false)
    {
        switch (kind)
        {
            case EventKind.DocumentStart:
            case EventKind.DocumentEnd:
                return;
            case EventKind.MappingEnd:
            case EventKind.SequenceEnd:
                open.Pop();
                pendingKeys.Pop();
                return;
        }

        var node = new Node
        {
            Kind = kind switch { EventKind.Scalar => NodeKind.Scalar, EventKind.Alias => NodeKind.Alias, EventKind.MappingStart => NodeKind.Mapping, _ => NodeKind.Sequence },
            Value = value,
            Plain = plain,
            Line = line,
            Column = column,
            Anchor = string.IsNullOrEmpty(anchor) ? null : anchor,
            Tag = string.IsNullOrEmpty(tag) ? null : tag,
            Flow = flow,
        };
        Attach(node);
        if (kind is EventKind.MappingStart or EventKind.SequenceStart)
        {
            open.Push(node);
            pendingKeys.Push(null);
        }
    }

    private void Attach(Node node)
    {
        if (open.Count == 0) { Stream.Documents.Add(node); return; }
        var parent = open.Peek();
        if (parent.Kind == NodeKind.Sequence) { parent.Items.Add(node); return; }
        var key = pendingKeys.Pop();
        if (key is null) { pendingKeys.Push(node); return; }
        parent.Entries.Add(new(key, node));
        pendingKeys.Push(null);
    }
}
