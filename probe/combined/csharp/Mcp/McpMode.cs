using ModelContextProtocol.Server;

/// <summary>An MCP stdio server with one tool, without the Generic Host: the server runs until its input closes.</summary>
internal static class McpMode
{
    public static async Task<int> RunAsync()
    {
        var options = ProbeTool.CreateOptions();
        await using var transport = new StdioServerTransport(options);
        await using var server = McpServer.Create(transport, options);
        await server.RunAsync();
        return 0;
    }
}
