using System.Diagnostics;
using System.Globalization;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Documents;
using AlonSoft.DevWorkflows.Git;

namespace AlonSoft.DevWorkflows.Benchmarks;

/// <summary>
/// The documents check's benchmarks: its scanner over documents held in memory, and the whole check of a repository,
/// each run again in one process, each against the design's budget of 2 MB of Markdown read in under 300 ms, allocating
/// no more than four times its input.
/// </summary>
internal static class DocumentsBenchmarks
{
    private const double BudgetBytes = 2 * 1024 * 1024;
    private const double BudgetMilliseconds = 300;
    private const double BudgetAllocationRatio = 4;
    private const int WarmUpRuns = 3;

    /// <summary>Measures the scanner: each document's lines, code blocks, links and anchors, one thread.</summary>
    /// <param name="root">The folder whose Markdown documents it reads, past the folders the gate leaves out.</param>
    /// <param name="runs">The runs measured.</param>
    /// <returns>Whether the budget holds.</returns>
    public static bool MeasureScanner(string root, int runs)
    {
        byte[][] documents = [.. ReadDocuments(root)];
        long input = documents.Sum(document => (long)document.Length);
        List<(double Milliseconds, long Allocated)> measured = [];
        int found = 0;

        for (int run = 0; run < WarmUpRuns + runs; run++)
        {
            long allocatedBefore = GC.GetAllocatedBytesForCurrentThread();
            long started = Stopwatch.GetTimestamp();
            found = 0;

            foreach (byte[] document in documents)
            {
                DocumentLines lines = DocumentLines.Read(document);
                bool[] code = MarkdownCodeBlockParser.Parse(document, lines).MarkCodeLines(lines.Count);
                found += MarkdownLinkParser.Parse(document, lines, code).Count;
                found += MarkdownAnchorParser.Parse(document, lines, code).Count;
            }

            double milliseconds = Stopwatch.GetElapsedTime(started).TotalMilliseconds;
            long allocated = GC.GetAllocatedBytesForCurrentThread() - allocatedBefore;

            if (run >= WarmUpRuns)
            {
                measured.Add((milliseconds, allocated));
            }
        }

        return Report($"The scanner, {documents.Length} documents held in memory, {found} links and anchors", input, measured);
    }

    /// <summary>Measures the whole check of a repository, as the gate calls it, git's reads and the file system included.</summary>
    /// <param name="root">The repository's root.</param>
    /// <param name="runs">The runs measured.</param>
    /// <returns>Whether the budget holds.</returns>
    public static async Task<bool> MeasureCheckAsync(string root, int runs)
    {
        DocumentsCheckOperation check = new(new GitRepositorySource());
        string version = (await File.ReadAllTextAsync(Path.Combine(root, "VERSION")).ConfigureAwait(false)).Trim();
        DocumentsCheckInput input = new(
            root, "AlonSoft-net/Dev-Workflows", $"v{version}", DocumentsCheckInput.DefaultBranches,
            ["instructions/project.md", "instructions/machine.md", ".claude/skills", ".claude/agents"],
            [.. DocumentsCheckInput.DefaultExcludedFolders, "templates"]);
        long inputBytes = ReadDocuments(root).Sum(document => (long)document.Length);
        List<(double Milliseconds, long Allocated)> measured = [];

        for (int run = 0; run < WarmUpRuns + runs; run++)
        {
            long allocatedBefore = GC.GetTotalAllocatedBytes(precise: true);
            long started = Stopwatch.GetTimestamp();
            DocumentsCheckResult result = await check.RunAsync(input, CancellationToken.None).ConfigureAwait(false);
            double milliseconds = Stopwatch.GetElapsedTime(started).TotalMilliseconds;
            long allocated = GC.GetTotalAllocatedBytes(precise: true) - allocatedBefore;

            if (result.Error is { } error)
            {
                throw new InvalidOperationException($"The check of {root} refused: {error.Message}");
            }

            if (run >= WarmUpRuns)
            {
                measured.Add((milliseconds, allocated));
            }
        }

        return Report("The whole check, git's reads included", inputBytes, measured);
    }

    // The documents the gate's check reads, past the folders it leaves out, as a walk finds them.
    private static IEnumerable<byte[]> ReadDocuments(string root)
    {
        string[] excluded = [.. DocumentsCheckInput.DefaultExcludedFolders, "templates", "artifacts"];
        EnumerationOptions options = new() { RecurseSubdirectories = true, AttributesToSkip = 0 };

        return Directory.EnumerateFiles(root, "*.md", options)
            .Where(path => !Path.GetRelativePath(root, path).Split(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                .SkipLast(1).Any(segment => excluded.Contains(segment, StringComparer.OrdinalIgnoreCase)))
            .Order(StringComparer.Ordinal)
            .Select(File.ReadAllBytes);
    }

    private static bool Report(string name, long input, List<(double Milliseconds, long Allocated)> measured)
    {
        double[] milliseconds = [.. measured.Select(run => run.Milliseconds).Order()];
        double[] ratios = [.. measured.Select(run => (double)run.Allocated / input).Order()];
        double budget = BudgetMilliseconds * input / BudgetBytes;
        double median = Percentile(milliseconds, 0.5);
        double ratio = Percentile(ratios, 0.5);
        bool held = median < budget && ratio <= BudgetAllocationRatio;
        CultureInfo invariant = CultureInfo.InvariantCulture;

        Console.WriteLine(string.Create(invariant, $"{name}: {input / 1048576.0:0.00} MB, {measured.Count} runs"));
        Console.WriteLine(string.Create(invariant, $"  time: median {median:0.0} ms (p10 {Percentile(milliseconds, 0.1):0.0}, p90 {Percentile(milliseconds, 0.9):0.0}), budget {budget:0.0} ms for its size"));
        Console.WriteLine(string.Create(invariant, $"  allocated: median {ratio:0.00}x its input (p10 {Percentile(ratios, 0.1):0.00}, p90 {Percentile(ratios, 0.9):0.00}), budget {BudgetAllocationRatio:0}x"));
        Console.WriteLine(held ? "  The budget holds." : "  The budget doesn't hold.");
        return held;
    }

    private static double Percentile(double[] sorted, double fraction)
    {
        double position = fraction * (sorted.Length - 1);
        int low = (int)Math.Floor(position);
        int high = (int)Math.Ceiling(position);
        return sorted[low] + ((sorted[high] - sorted[low]) * (position - low));
    }
}
