using SharpYaml;
using SharpYaml.Events;

namespace Probe.Yaml;

/// <summary>Reads the configuration through SharpYaml's parser events, its lowest layer with every construct's position.</summary>
internal static class SharpYamlLoader
{
    /// <summary>Reads each file given and prints its line; returns 1 where any file failed.</summary>
    public static int Run(string[] files) => ProbeMain.Run(files, Load);

    private static NodeStream Load(string text, string name)
    {
        var builder = new TreeBuilder();
        var parser = Parser.CreateParser(new StringReader(text));
        while (parser.MoveNext())
        {
            var current = parser.Current!;
            var line = current.Start.Line + 1;
            var column = current.Start.Column + 1;
            switch (current)
            {
                case DocumentStart document:
                    if (document.Version is not null || document.Tags?.Any(tag => !(tag.Handle == "!" && tag.Prefix == "!") && !(tag.Handle == "!!" && tag.Prefix == "tag:yaml.org,2002:")) == true) builder.Stream.Directives++;
                    builder.Add(EventKind.DocumentStart, line, column);
                    break;
                case DocumentEnd: builder.Add(EventKind.DocumentEnd, line, column); break;
                case Scalar scalar: builder.Add(EventKind.Scalar, line, column, scalar.Value, scalar.Style == ScalarStyle.Plain, scalar.Anchor, Tag(scalar.Tag)); break;
                case AnchorAlias alias: builder.Add(EventKind.Alias, line, column, alias.Value); break;
                case MappingStart mapping: builder.Add(EventKind.MappingStart, line, column, anchor: mapping.Anchor, tag: Tag(mapping.Tag), flow: mapping.Style == YamlStyle.Flow); break;
                case MappingEnd: builder.Add(EventKind.MappingEnd, line, column); break;
                case SequenceStart sequence: builder.Add(EventKind.SequenceStart, line, column, anchor: sequence.Anchor, tag: Tag(sequence.Tag), flow: sequence.Style == YamlStyle.Flow); break;
                case SequenceEnd: builder.Add(EventKind.SequenceEnd, line, column); break;
            }
        }
        return builder.Stream;

        static string? Tag(string? tag) => string.IsNullOrEmpty(tag) || tag == "!" ? null : tag;
    }
}
