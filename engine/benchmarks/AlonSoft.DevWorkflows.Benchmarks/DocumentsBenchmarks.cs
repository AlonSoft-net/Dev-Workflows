using System.Diagnostics;
using System.Globalization;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Documents;
using AlonSoft.DevWorkflows.Git;

namespace AlonSoft.DevWorkflows.Benchmarks;

/// <summary>
/// The documents check's benchmarks: its scanner over documents held in memory, and the whole check of a repository,
/// each run again in one process, each against the design's budget of 2 MB of Markdown read in under 300 ms, allocating
/// no more than four times its input. The documents are the ones the check reads. The process's first check, as the
/// command line runs it, is reported beside the warm runs the budget judges.
/// </summary>
internal static class DocumentsBenchmarks
{
    private const double BudgetBytes = 2 * 1024 * 1024;
    private const double BudgetMilliseconds = 300;
    private const double BudgetAllocationRatio = 4;
    private const int WarmUpRuns = 3;

    /// <summary>
    /// Measures the process's first check, the one run the command line makes in its process: it loads and compiles the
    /// code the check runs, and its first reads start git's processes.
    /// </summary>
    /// <param name="input">The check's input.</param>
    /// <returns>The run.</returns>
    public static async Task<FirstRun> MeasureFirstCheckAsync(DocumentsCheckInput input)
    {
        long allocatedBefore = GC.GetTotalAllocatedBytes(precise: true);
        long started = Stopwatch.GetTimestamp();
        DocumentsCheckResult result = await new DocumentsCheckOperation(new GitRepositorySource()).RunAsync(input, CancellationToken.None).ConfigureAwait(false);
        double milliseconds = Stopwatch.GetElapsedTime(started).TotalMilliseconds;
        long allocated = GC.GetTotalAllocatedBytes(precise: true) - allocatedBefore;
        Refuse(input, result);
        return new FirstRun(milliseconds, allocated);
    }

    /// <summary>Reads the documents the check reads, with the input given, each path relative to the root.</summary>
    /// <param name="input">The check's input.</param>
    /// <returns>Each document's path.</returns>
    public static async Task<IReadOnlyList<string>> ReadDocumentPathsAsync(DocumentsCheckInput input)
    {
        TimedRepositorySource source = new(new GitRepositorySource());
        DocumentsCheckResult result = await new DocumentsCheckOperation(source).RunAsync(input, CancellationToken.None).ConfigureAwait(false);

        if (result.Error is { } error)
        {
            throw new InvalidOperationException($"The check of {input.Root} refused: {error.Message}");
        }

        return [.. source.Documents.Keys.Order(StringComparer.Ordinal)];
    }

    /// <summary>Measures the scanner: each document's lines, code blocks, links and anchors, one thread.</summary>
    /// <param name="root">The repository's root.</param>
    /// <param name="paths">The documents it reads, relative to the root.</param>
    /// <param name="runs">The runs measured.</param>
    /// <returns>Whether the budget holds.</returns>
    public static bool MeasureScanner(string root, IReadOnlyList<string> paths, int runs)
    {
        byte[][] documents = [.. paths.Select(path => File.ReadAllBytes(Path.Combine(root, path)))];
        long input = documents.Sum(document => (long)document.Length);
        List<Run> measured = [];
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
                measured.Add(new Run(milliseconds, allocated, null));
            }
        }

        return Report($"The scanner, {documents.Length} documents held in memory, {found} links and anchors", input, measured);
    }

    /// <summary>
    /// Measures the whole check of a repository, as the gate calls it, git's reads and the file system included. Runs
    /// alternate: one measures the time and the allocation, and the next the time git's reads take within it, whose
    /// recording allocates.
    /// </summary>
    /// <param name="input">The check's input.</param>
    /// <param name="paths">The documents it reads, relative to the root.</param>
    /// <param name="runs">The runs measured, of each kind.</param>
    /// <param name="first">The process's first check, reported beside them.</param>
    /// <returns>Whether the budget holds.</returns>
    public static async Task<bool> MeasureCheckAsync(DocumentsCheckInput input, IReadOnlyList<string> paths, int runs, FirstRun first)
    {
        DocumentsCheckOperation check = new(new GitRepositorySource());
        TimedRepositorySource timedSource = new(new GitRepositorySource());
        DocumentsCheckOperation timed = new(timedSource);
        long inputBytes = paths.Sum(path => new FileInfo(Path.Combine(input.Root, path)).Length);
        List<Run> measured = [];
        List<(double Milliseconds, double GitMilliseconds)> split = [];

        for (int run = 0; run < WarmUpRuns + runs; run++)
        {
            long allocatedBefore = GC.GetTotalAllocatedBytes(precise: true);
            long started = Stopwatch.GetTimestamp();
            DocumentsCheckResult result = await check.RunAsync(input, CancellationToken.None).ConfigureAwait(false);
            double milliseconds = Stopwatch.GetElapsedTime(started).TotalMilliseconds;
            long allocated = GC.GetTotalAllocatedBytes(precise: true) - allocatedBefore;
            Refuse(input, result);

            timedSource.Clear();
            long timedStarted = Stopwatch.GetTimestamp();
            Refuse(input, await timed.RunAsync(input, CancellationToken.None).ConfigureAwait(false));
            long timedEnded = Stopwatch.GetTimestamp();

            if (run >= WarmUpRuns)
            {
                measured.Add(new Run(milliseconds, allocated, result));
                split.Add((Stopwatch.GetElapsedTime(timedStarted, timedEnded).TotalMilliseconds, timedSource.ReadGitTime(timedStarted, timedEnded).TotalMilliseconds));
            }
        }

        DocumentsCheckResult last = measured[^1].Result!;
        bool held = Report($"The whole check, git's reads included, {last.Documents} documents, {last.Links} links, {last.Problems.Count} problems", inputBytes, measured);
        double[] git = [.. split.Select(run => run.GitMilliseconds).Order()];
        double[] own = [.. split.Select(run => run.Milliseconds - run.GitMilliseconds).Order()];
        double budget = BudgetMilliseconds * inputBytes / BudgetBytes;
        double ownMedian = Percentile(own, 0.5);
        CultureInfo invariant = CultureInfo.InvariantCulture;
        Console.WriteLine(string.Create(invariant, $"  the process's first run, which the budget doesn't judge: {first.Milliseconds:0.0} ms, allocated {(double)first.Allocated / inputBytes:0.00}x its input"));
        Console.WriteLine(string.Create(invariant, $"  in git's reads: median {Percentile(git, 0.5):0.0} ms (p10 {Percentile(git, 0.1):0.0}, p90 {Percentile(git, 0.9):0.0}), in {split.Count} runs of their own"));
        Console.WriteLine(string.Create(invariant, $"  the check's own: median {ownMedian:0.0} ms (p10 {Percentile(own, 0.1):0.0}, p90 {Percentile(own, 0.9):0.0}), {(ownMedian < budget ? "within" : "over")} the budget of {budget:0.0} ms"));
        return held;
    }

    private static void Refuse(DocumentsCheckInput input, DocumentsCheckResult result)
    {
        if (result.Error is { } error)
        {
            throw new InvalidOperationException($"The check of {input.Root} refused: {error.Message}");
        }
    }

    // The time budget holds at the median, and the allocation budget, "no more than", at the largest run.
    private static bool Report(string name, long input, List<Run> measured)
    {
        double[] milliseconds = [.. measured.Select(run => run.Milliseconds).Order()];
        double[] ratios = [.. measured.Select(run => (double)run.Allocated / input).Order()];
        double budget = BudgetMilliseconds * input / BudgetBytes;
        double median = Percentile(milliseconds, 0.5);
        double largest = ratios[^1];
        bool held = median < budget && largest <= BudgetAllocationRatio;
        CultureInfo invariant = CultureInfo.InvariantCulture;

        Console.WriteLine(string.Create(invariant, $"{name}: {input / 1048576.0:0.00} MB, {measured.Count} runs"));
        Console.WriteLine(string.Create(invariant, $"  time: median {median:0.0} ms (p10 {Percentile(milliseconds, 0.1):0.0}, p90 {Percentile(milliseconds, 0.9):0.0}), budget {budget:0.0} ms for its size"));
        Console.WriteLine(string.Create(invariant, $"  allocated: largest {largest:0.00}x its input (median {Percentile(ratios, 0.5):0.00}, p10 {Percentile(ratios, 0.1):0.00}, p90 {Percentile(ratios, 0.9):0.00}), budget {BudgetAllocationRatio:0}x"));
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

    /// <summary>The process's first check: its time, and the bytes it allocated.</summary>
    /// <param name="Milliseconds">Its time.</param>
    /// <param name="Allocated">The bytes it allocated.</param>
    internal sealed record FirstRun(double Milliseconds, long Allocated);

    private sealed record Run(double Milliseconds, long Allocated, DocumentsCheckResult? Result);
}
