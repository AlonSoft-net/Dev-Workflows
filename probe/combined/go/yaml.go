package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"

	"go.yaml.in/yaml/v4"
	"montaflow-probe/yamlshared"
)

// runYAML reads each configuration file through go.yaml.in/yaml/v4 and the B4 probe's configuration model, printing
// one line each. The B4 probe's loader is copied from probe/yaml/go-yamlv4; its editor isn't a workload here.
func runYAML(files []string) int {
	return yamlshared.Run(files, loadYAML, func([]byte) ([]byte, error) {
		return nil, errors.New("the combined probe carries no edit workload")
	})
}

// loadYAML reads the configuration through go.yaml.in/yaml/v4's node tree, its lowest public layer with every
// construct's position, with its stream nodes for the directives.
func loadYAML(text []byte, _ string) (*yamlshared.Stream, error) {
	loader, err := yaml.NewLoader(bytes.NewReader(text), yaml.WithStreamNodes())
	if err != nil {
		return nil, err
	}
	stream := &yamlshared.Stream{}
	for {
		var node yaml.Node
		if err := loader.Load(&node); err != nil {
			if errors.Is(err, io.EOF) {
				return stream, nil
			}
			return nil, err
		}
		switch node.Kind {
		case yaml.StreamNode:
			if node.Stream != nil && (node.Stream.Version != nil || len(node.Stream.TagDirectives) > 0) {
				stream.Directives++
			}
		case yaml.DocumentNode:
			stream.Documents = append(stream.Documents, convertYAML(node.Content[0]))
		default:
			return nil, fmt.Errorf("unexpected top-level node kind %v", node.Kind)
		}
	}
}

func convertYAML(node *yaml.Node) *yamlshared.Node {
	converted := &yamlshared.Node{Line: node.Line, Column: node.Column, Anchor: node.Anchor, Flow: node.Style&yaml.FlowStyle != 0}
	if node.Style&yaml.TaggedStyle != 0 && node.Tag != "!" {
		converted.Tag = node.Tag
	}
	switch node.Kind {
	case yaml.ScalarNode:
		converted.Kind = yamlshared.Scalar
		converted.Value = node.Value
		converted.Plain = node.Style&(yaml.DoubleQuotedStyle|yaml.SingleQuotedStyle|yaml.LiteralStyle|yaml.FoldedStyle) == 0
	case yaml.AliasNode:
		converted.Kind = yamlshared.Alias
		converted.Value = node.Value
	case yaml.SequenceNode:
		converted.Kind = yamlshared.Sequence
		converted.Items = make([]*yamlshared.Node, 0, len(node.Content))
		for _, item := range node.Content {
			converted.Items = append(converted.Items, convertYAML(item))
		}
	case yaml.MappingNode:
		converted.Kind = yamlshared.Mapping
		converted.Entries = make([]yamlshared.Entry, 0, len(node.Content)/2)
		for index := 0; index+1 < len(node.Content); index += 2 {
			entry := yamlshared.Entry{Key: convertYAML(node.Content[index]), Value: convertYAML(node.Content[index+1])}
			converted.Entries = append(converted.Entries, entry)
		}
	}
	return converted
}
