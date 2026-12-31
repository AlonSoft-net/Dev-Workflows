using System.Text.Json;
using AlonSoft.DevWorkflows.Contracts.Versions;

namespace AlonSoft.DevWorkflows.Contracts.Tests.Versions;

public sealed class EngineVersionResultTests
{
    [Fact]
    public void SerializesItsSchemaVersionFirstWithCamelCaseFields()
    {
        string json = JsonSerializer.Serialize(new EngineVersionResult("1.2.3"), ContractsJsonContext.Default.EngineVersionResult);

        Assert.Equal("{\n  \"schemaVersion\": 1,\n  \"version\": \"1.2.3\"\n}", json.ReplaceLineEndings("\n"));
    }
}
