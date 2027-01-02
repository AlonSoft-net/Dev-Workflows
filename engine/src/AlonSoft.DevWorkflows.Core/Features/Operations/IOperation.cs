namespace AlonSoft.DevWorkflows.Core.Features.Operations;

/// <summary>An operation: the one implementation a command, a workflow's step or a hook runs.</summary>
/// <typeparam name="TInput">Its input contract.</typeparam>
/// <typeparam name="TResult">Its output contract.</typeparam>
public interface IOperation<in TInput, TResult>
{
    /// <summary>The operation's definition.</summary>
    OperationDefinition Definition { get; }

    /// <summary>Runs the operation.</summary>
    /// <param name="input">Its input.</param>
    /// <param name="cancellationToken">Cancels the run.</param>
    /// <returns>Its result, an expected refusal among them.</returns>
    Task<TResult> RunAsync(TInput input, CancellationToken cancellationToken);
}
