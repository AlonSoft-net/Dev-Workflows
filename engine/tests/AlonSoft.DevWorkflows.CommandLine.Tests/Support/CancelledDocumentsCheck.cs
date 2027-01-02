using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;

namespace AlonSoft.DevWorkflows.CommandLine.Tests.Support;

/// <summary>
/// A documents check that, once it runs, cancels the run through the source it was given, as the process being asked to
/// end does, and waits on its token.
/// </summary>
internal sealed class CancelledDocumentsCheck(CancellationTokenSource run) : IOperation<DocumentsCheckInput, DocumentsCheckResult>
{
    public OperationDefinition Definition { get; } = new("documents.check", OperationEffect.Verification, []);

    public async Task<DocumentsCheckResult> RunAsync(DocumentsCheckInput input, CancellationToken cancellationToken)
    {
        await run.CancelAsync();
        await Task.Delay(Timeout.Infinite, cancellationToken);
        throw new InvalidOperationException("The run went on past its cancel.");
    }
}
