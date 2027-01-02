use rmcp::model::{
    CallToolRequestParams, CallToolResponse, CallToolResult, ContentBlock, Implementation, JsonObject, ListToolsResult,
    PaginatedRequestParams, ServerCapabilities, ServerConfig, Tool,
};
use rmcp::service::RequestContext;
use rmcp::{ErrorData, RoleServer, ServerHandler, ServiceExt};
use std::sync::Arc;

/// count-words' input schema, as ProbeTool.cs declares it.
const COUNT_WORDS_SCHEMA: &str = r#"{"type":"object","properties":{"text":{"type":"string"}},"required":["text"]}"#;

/// Serves the probe's MCP server, example-probe 1.0.0 with its one tool, on standard input and output, until the
/// client closes its input. The tool goes through the handler's list_tools and call_tool, as the C# probe's goes
/// through its request handlers, so no schema is derived from a type and no macro runs.
pub fn run() -> Result<(), String> {
    let schema: JsonObject = serde_json::from_str(COUNT_WORDS_SCHEMA).map_err(|error| format!("the tool's schema: {error}"))?;
    let server = ProbeServer { count_words: Tool::new("count-words", "Counts the words of a text.", Arc::new(schema)) };
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_io()
        .enable_time()
        .build()
        .map_err(|error| format!("starting the runtime: {error}"))?;
    runtime.block_on(async {
        let running = server.serve(rmcp::transport::stdio()).await.map_err(|error| format!("initializing: {error}"))?;
        running.waiting().await.map_err(|error| format!("serving: {error}"))?;
        Ok(())
    })
}

struct ProbeServer {
    count_words: Tool,
}

impl ServerHandler for ProbeServer {
    fn get_info(&self) -> ServerConfig {
        ServerConfig::new(ServerCapabilities::builder().enable_tools().build())
            .with_server_info(Implementation::new("example-probe", "1.0.0"))
    }

    async fn list_tools(
        &self,
        _request: Option<PaginatedRequestParams>,
        _context: RequestContext<RoleServer>,
    ) -> Result<ListToolsResult, ErrorData> {
        Ok(ListToolsResult::with_all_items(vec![self.count_words.clone()]))
    }

    async fn call_tool(
        &self,
        request: CallToolRequestParams,
        _context: RequestContext<RoleServer>,
    ) -> Result<CallToolResponse, ErrorData> {
        let text = (request.name == "count-words")
            .then(|| request.arguments.as_ref()?.get("text")?.as_str())
            .flatten();
        let Some(text) = text else {
            return Ok(CallToolResult::error(vec![ContentBlock::text("unknown tool or missing text")]).into());
        };
        // Words split on spaces alone, as the C# tool's Split(' ', RemoveEmptyEntries) does.
        let words = text.split(' ').filter(|word| !word.is_empty()).count();
        Ok(CallToolResult::success(vec![ContentBlock::text(format!("words: {words}"))]).into())
    }
}
