namespace Probe.Yaml;

/// <summary>The kind of a node the library's parser reported.</summary>
public enum NodeKind { Scalar, Mapping, Sequence, Alias }

/// <summary>
/// One node of a configuration file as a library's lowest layer reports it: its kind, its scalar text and whether it
/// was written plain, where it starts, and the constructs the subset excludes (an anchor, a tag, a flow style).
/// </summary>
public sealed class Node
{
    public required NodeKind Kind { get; init; }

    /// <summary>The scalar's text as the library decoded it, or the alias's name.</summary>
    public string? Value { get; init; }

    /// <summary>Whether a scalar is plain, so the engine's own YAML 1.2 rules resolve its type.</summary>
    public bool Plain { get; init; }

    private (int Line, int Column)? location;

    /// <summary>Reads the position when it's first needed, for a library whose position costs more than the parse.</summary>
    public Func<(int Line, int Column)>? Locate { get; init; }

    /// <summary>The line, counted from 1.</summary>
    public int Line { get => Location.Line; init => location = (value, location?.Column ?? 0); }

    /// <summary>The column, counted from 1.</summary>
    public int Column { get => Location.Column; init => location = (location?.Line ?? 0, value); }

    private (int Line, int Column) Location => location ??= Locate!();

    public string? Anchor { get; init; }

    public string? Tag { get; init; }

    public bool Flow { get; init; }

    public List<Node> Items { get; } = [];

    public List<KeyValuePair<Node, Node>> Entries { get; } = [];
}

/// <summary>A file's stream: its documents, and the directives written before them.</summary>
public sealed class NodeStream
{
    public List<Node> Documents { get; } = [];

    public int Directives { get; set; }
}

/// <summary>A configuration error: where it is and what was wrong.</summary>
public sealed class ConfigurationException(string message) : Exception(message);
