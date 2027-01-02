using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;

namespace AlonSoft.DevWorkflows.CommandLine.Tests.Support;

/// <summary>A documents check whose run throws the exception it was given, as an operation with a defect would.</summary>
internal sealed class FailingDocumentsCheck(Exception exception) : IOperation<DocumentsCheckInput, DocumentsCheckResult>
{
    public OperationDefinition Definition { get; } = new("documents.check", OperationEffect.Verification, []);

    public Task<DocumentsCheckResult> RunAsync(DocumentsCheckInput input, CancellationToken cancellationToken) =>
        Task.FromException<DocumentsCheckResult>(exception);
}
