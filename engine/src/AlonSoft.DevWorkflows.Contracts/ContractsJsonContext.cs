using System.Text.Json.Serialization;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Contracts.Versions;

namespace AlonSoft.DevWorkflows.Contracts;

/// <summary>The source-generated serializer of every contract, in the form a caller reads.</summary>
[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase, WriteIndented = true, IndentSize = 2)]
[JsonSerializable(typeof(EngineVersionResult))]
[JsonSerializable(typeof(DocumentsCheckInput))]
[JsonSerializable(typeof(DocumentsCheckResult))]
public sealed partial class ContractsJsonContext : JsonSerializerContext;
