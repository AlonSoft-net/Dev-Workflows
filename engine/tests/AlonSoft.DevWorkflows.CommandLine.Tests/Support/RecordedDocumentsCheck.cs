using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;

namespace AlonSoft.DevWorkflows.CommandLine.Tests.Support;

/// <summary>A documents check that records the input it's given and answers with the result it was given.</summary>
internal sealed class RecordedDocumentsCheck(DocumentsCheckResult? result = null) : IOperation<DocumentsCheckInput, DocumentsCheckResult>
{
    public OperationDefinition Definition { get; } = new("documents.check", OperationEffect.Verification, []);

    public DocumentsCheckInput? Input { get; private set; }

    public Task<DocumentsCheckResult> RunAsync(DocumentsCheckInput input, CancellationToken cancellationToken)
    {
        Input = input;
        return Task.FromResult(result ?? new DocumentsCheckResult(0, 0, [], null));
    }
}
