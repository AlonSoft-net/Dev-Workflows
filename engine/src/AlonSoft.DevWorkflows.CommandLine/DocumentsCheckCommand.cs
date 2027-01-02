using System.CommandLine;
using System.Globalization;
using System.Text.Json;
using AlonSoft.DevWorkflows.Contracts;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>
/// <c>dev-workflows documents check</c>: runs <c>documents.check</c>, and answers with each problem and the count of
/// documents and links, or with <c>--json</c> its contract. It exits with 0 where every link resolves, 1 where the check
/// finds a problem, and 2 where it refuses, as where the repository can't be read.
/// </summary>
internal static class DocumentsCheckCommand
{
    private const int FoundProblemsExitCode = 1;
    private const int RefusedExitCode = 2;

    /// <summary>Creates the command, which runs the operation given.</summary>
    /// <param name="operation">The operation the command runs.</param>
    /// <param name="json">The program's <c>--json</c> option.</param>
    /// <returns>The command.</returns>
    public static Command Create(IOperation<DocumentsCheckInput, DocumentsCheckResult> operation, Option<bool> json)
    {
        Option<string> root = new("--root")
        {
            Description = "The repository's root.",
            DefaultValueFactory = _ => ".",
        };
        Option<string> repository = new("--repository")
        {
            Description = "The repository, as owner/name, whose links are checked as links into it: the one the root's origin names on GitHub where none is given.",
            DefaultValueFactory = _ => string.Empty,
        };
        Option<string> release = new("--release")
        {
            Description = "The tag a link into the repository is checked at as a relative link is, and a pinned document links at.",
            DefaultValueFactory = _ => string.Empty,
        };
        Option<string[]> branches = new("--branch")
        {
            Description = "A branch a link into the repository is checked at as a relative link is: main where none is given.",
            DefaultValueFactory = _ => [.. DocumentsCheckInput.DefaultBranches],
        };
        Option<string[]> pinnedPaths = new("--pinned-path")
        {
            Description = "A folder or a document, relative to the root, that links into the repository at the release alone.",
            DefaultValueFactory = _ => [],
        };
        Option<string[]> excluded = new("--exclude")
        {
            Description = "The name of a folder, at any depth, whose documents aren't checked: .git, .sandbox and node_modules where none is given.",
            DefaultValueFactory = _ => [.. DocumentsCheckInput.DefaultExcludedFolders],
        };

        Command check = new("check", "Check that every Markdown document's links and anchors resolve.")
        {
            root, repository, release, branches, pinnedPaths, excluded,
        };
        check.SetAction(async (parseResult, cancellationToken) =>
        {
            DocumentsCheckInput input = new(
                parseResult.GetRequiredValue(root),
                parseResult.GetRequiredValue(repository),
                parseResult.GetRequiredValue(release),
                parseResult.GetRequiredValue(branches),
                parseResult.GetRequiredValue(pinnedPaths),
                parseResult.GetRequiredValue(excluded));
            DocumentsCheckResult result = await operation.RunAsync(input, cancellationToken).ConfigureAwait(false);
            TextWriter output = parseResult.InvocationConfiguration.Output;

            if (parseResult.GetValue(json))
            {
                await output.WriteLineAsync(JsonSerializer.Serialize(result, ContractsJsonContext.Default.DocumentsCheckResult)).ConfigureAwait(false);
            }
            else if (result.Error is { } error)
            {
                await parseResult.InvocationConfiguration.Error.WriteLineAsync(error.Message).ConfigureAwait(false);
            }
            else
            {
                foreach (DocumentProblem problem in result.Problems)
                {
                    await output.WriteLineAsync(problem.Message).ConfigureAwait(false);
                }

                await output.WriteLineAsync(string.Create(
                    CultureInfo.InvariantCulture,
                    $"{result.Documents} documents, {result.Links} links, {result.Problems.Count} problems")).ConfigureAwait(false);
            }

            return result.Error is not null ? RefusedExitCode : result.Passed ? 0 : FoundProblemsExitCode;
        });

        return new Command("documents", "The repository's Markdown documents.") { check };
    }
}
