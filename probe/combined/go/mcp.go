package main

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

// countWordsSchema is count-words' input schema, as ProbeTool.cs declares it.
var countWordsSchema = json.RawMessage(`{"type":"object","properties":{"text":{"type":"string"}},"required":["text"]}`)

// runMCP serves the probe's MCP server, example-probe 1.0.0 with its one tool, on standard input and output, until the
// client closes its input. The tool goes through the SDK's raw Server.AddTool, as the C# probe's goes through its
// request handlers, so no schema is inferred by reflection.
func runMCP() error {
	server := mcp.NewServer(&mcp.Implementation{Name: "example-probe", Version: "1.0.0"}, nil)
	server.AddTool(&mcp.Tool{Name: "count-words", Description: "Counts the words of a text.", InputSchema: countWordsSchema}, countWords)
	return server.Run(context.Background(), &mcp.StdioTransport{})
}

func countWords(_ context.Context, request *mcp.CallToolRequest) (*mcp.CallToolResult, error) {
	var arguments struct {
		Text *string `json:"text"`
	}
	if err := json.Unmarshal(request.Params.Arguments, &arguments); err != nil || arguments.Text == nil {
		return &mcp.CallToolResult{IsError: true, Content: []mcp.Content{&mcp.TextContent{Text: "unknown tool or missing text"}}}, nil
	}
	// Words split on spaces alone, as the C# tool's Split(' ', RemoveEmptyEntries) does.
	words := 0
	for _, word := range strings.Split(*arguments.Text, " ") {
		if word != "" {
			words++
		}
	}
	return &mcp.CallToolResult{Content: []mcp.Content{&mcp.TextContent{Text: fmt.Sprintf("words: %d", words)}}}, nil
}
