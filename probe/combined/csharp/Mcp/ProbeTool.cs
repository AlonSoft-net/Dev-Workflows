using System.Text.Json;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

/// <summary>The probe server's one tool, count-words, through the SDK's request handlers, without reflection.</summary>
internal static class ProbeTool
{
    private static readonly JsonElement InputSchema = JsonDocument.Parse(
        """{"type":"object","properties":{"text":{"type":"string"}},"required":["text"]}""").RootElement.Clone();

    public static ValueTask<ListToolsResult> ListAsync(RequestContext<ListToolsRequestParams> request, CancellationToken cancellationToken) =>
        ValueTask.FromResult(new ListToolsResult
        {
            Tools = [new Tool { Name = "count-words", Description = "Counts the words of a text.", InputSchema = InputSchema }],
        });

    public static ValueTask<CallToolResult> CallAsync(RequestContext<CallToolRequestParams> request, CancellationToken cancellationToken)
    {
        if (request.Params?.Name != "count-words" || request.Params.Arguments is null || !request.Params.Arguments.TryGetValue("text", out var text))
        {
            return ValueTask.FromResult(new CallToolResult { IsError = true, Content = [new TextContentBlock { Text = "unknown tool or missing text" }] });
        }

        var words = text.GetString()!.Split(' ', StringSplitOptions.RemoveEmptyEntries).Length;
        return ValueTask.FromResult(new CallToolResult { Content = [new TextContentBlock { Text = $"words: {words}" }] });
    }

    public static McpServerOptions CreateOptions() => new()
    {
        ServerInfo = new Implementation { Name = "example-probe", Version = "1.0.0" },
        Capabilities = new ServerCapabilities { Tools = new ToolsCapability() },
        Handlers = new McpServerHandlers { ListToolsHandler = ListAsync, CallToolHandler = CallAsync },
    };
}
