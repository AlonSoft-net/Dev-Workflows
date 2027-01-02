namespace AlonSoft.DevWorkflows.Core.Features.Operations;

/// <summary>An operation's definition: its identifier, its effect and what it reads.</summary>
/// <param name="Identifier">The operation's stable identifier, <c>&lt;area&gt;.&lt;verb&gt;</c>, such as <c>documents.check</c>.</param>
/// <param name="Effect">What the operation changes.</param>
/// <param name="Inputs">What the operation reads, as the dependency model takes it.</param>
public sealed record OperationDefinition(string Identifier, OperationEffect Effect, IReadOnlyList<DeclaredInput> Inputs);

/// <summary>What an operation changes.</summary>
public enum OperationEffect
{
    /// <summary>Nothing: it verifies what it reads.</summary>
    Verification,
}

/// <summary>Something an operation reads.</summary>
/// <param name="Kind">What kind of input it is.</param>
/// <param name="Pattern">What it names: a pattern of paths relative to the repository, or the input's description.</param>
public sealed record DeclaredInput(DeclaredInputKind Kind, string Pattern);

/// <summary>The kinds of input an operation declares.</summary>
public enum DeclaredInputKind
{
    /// <summary>Files, as a pattern relative to the repository.</summary>
    Files,

    /// <summary>
    /// The files the files read reference, such as a document's link targets, wherever they are: ignored ones, and ones
    /// above the repository's root.
    /// </summary>
    ReferencedFiles,

    /// <summary>The repository's history at the tags and commits the files read name, which no commit of it changes.</summary>
    History,

    /// <summary>The repository's state outside its commits, such as its remote branches, which move as they're fetched.</summary>
    RepositoryState,

    /// <summary>The parameters the operation is given.</summary>
    Parameters,

    /// <summary>The settings of the machine and of the tools the operation runs, such as git's global settings.</summary>
    Environment,

    /// <summary>The version of the operation's implementation.</summary>
    ImplementationVersion,
}
