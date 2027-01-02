using AlonSoft.DevWorkflows.CommandLine.Tests.Support;
using AlonSoft.DevWorkflows.Contracts.Documents;

namespace AlonSoft.DevWorkflows.CommandLine.Tests;

public sealed class DocumentsCheckCommandTests
{
    private static readonly DocumentsCheckResult Broken = new(
        2,
        5,
        [new DocumentProblem(DocumentProblemKind.MissingPath, "README.md", 3, "missing.md", "README.md:3 links to missing.md, and missing.md doesn't exist")],
        null);

    [Fact]
    public async Task GivesTheCheckItsDefaultsWhereTheCommandLineNamesNone()
    {
        RecordedDocumentsCheck check = new();

        CommandLineRun run = await CommandLineRun.RunAsync("1.0.0", check, "documents", "check");

        Assert.Equal((0, "0 documents, 0 links, 0 problems\n", ""), (run.ExitCode, run.Output, run.Error));
        Assert.Equal((".", "", ""), (check.Input!.Root, check.Input.Repository, check.Input.Release));
        Assert.Equal(["main"], check.Input.Branches);
        Assert.Empty(check.Input.PinnedPaths);
        Assert.Equal([".git", ".sandbox", "node_modules"], check.Input.ExcludedFolders);
    }

    [Fact]
    public async Task GivesTheCheckEachOptionAndEachRepeatedOne()
    {
        RecordedDocumentsCheck check = new();

        await CommandLineRun.RunAsync(
            "1.0.0", check, "documents", "check", "--root", "some/root", "--repository", "example/sample", "--release", "v1.0.0",
            "--branch", "main", "--branch", "dev", "--pinned-path", "instructions", "--pinned-path", ".claude/skills",
            "--exclude", ".git", "--exclude", "templates");

        Assert.Equal(("some/root", "example/sample", "v1.0.0"), (check.Input!.Root, check.Input.Repository, check.Input.Release));
        Assert.Equal(["main", "dev"], check.Input.Branches);
        Assert.Equal(["instructions", ".claude/skills"], check.Input.PinnedPaths);
        Assert.Equal([".git", "templates"], check.Input.ExcludedFolders);
    }

    [Fact]
    public async Task WritesEachProblemAndTheCountsAndFailsWhereTheCheckFindsAProblem()
    {
        CommandLineRun run = await CommandLineRun.RunAsync("1.0.0", new RecordedDocumentsCheck(Broken), "documents", "check");

        Assert.Equal((1, "README.md:3 links to missing.md, and missing.md doesn't exist\n2 documents, 5 links, 1 problems\n", ""), (run.ExitCode, run.Output, run.Error));
    }

    [Fact]
    public async Task WithJsonWritesItsContract()
    {
        CommandLineRun run = await CommandLineRun.RunAsync("1.0.0", new RecordedDocumentsCheck(Broken), "documents", "check", "--json");

        Assert.Equal(1, run.ExitCode);
        Assert.Equal(
            """
            {
              "schemaVersion": 1,
              "passed": false,
              "documents": 2,
              "links": 5,
              "problems": [
                {
                  "kind": "missing-path",
                  "document": "README.md",
                  "line": 3,
                  "target": "missing.md",
                  "message": "README.md:3 links to missing.md, and missing.md doesn\u0027t exist"
                }
              ],
              "error": null
            }

            """.ReplaceLineEndings("\n"),
            run.Output);
    }

    [Fact]
    public async Task ARefusalIsWrittenAsAnErrorAndExitsWithTwo()
    {
        DocumentsCheckResult refused = new(0, 0, [], new DocumentsCheckError(DocumentsCheckErrorKind.RootNotFound, "The root /example isn't a folder that exists."));

        CommandLineRun run = await CommandLineRun.RunAsync("1.0.0", new RecordedDocumentsCheck(refused), "documents", "check");

        Assert.Equal((2, "", "The root /example isn't a folder that exists.\n"), (run.ExitCode, run.Output, run.Error));
    }

    [Fact]
    public async Task ARefusalWithJsonWritesItsContractAndExitsWithTwo()
    {
        DocumentsCheckResult refused = new(0, 0, [], new DocumentsCheckError(DocumentsCheckErrorKind.GitUnavailable, "git didn't start in /example."));

        CommandLineRun run = await CommandLineRun.RunAsync("1.0.0", new RecordedDocumentsCheck(refused), "documents", "check", "--json");

        Assert.Equal((2, ""), (run.ExitCode, run.Error));
        Assert.Equal(
            """
            {
              "schemaVersion": 1,
              "passed": false,
              "documents": 0,
              "links": 0,
              "problems": [],
              "error": {
                "kind": "git-unavailable",
                "message": "git didn\u0027t start in /example."
              }
            }

            """.ReplaceLineEndings("\n"),
            run.Output);
    }
}
