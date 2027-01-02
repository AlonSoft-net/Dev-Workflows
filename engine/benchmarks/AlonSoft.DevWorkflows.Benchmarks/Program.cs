using System.Diagnostics;
using System.Globalization;
using AlonSoft.DevWorkflows.Benchmarks;

// Measures the documents check on a repository's Markdown documents against the design's budget, and exits with 1
// where a budget doesn't hold:
//   dotnet run -c Release --project engine/benchmarks/AlonSoft.DevWorkflows.Benchmarks -- <root> [runs]
if (args.Length is < 1 or > 2)
{
    await Console.Error.WriteLineAsync("Give the repository's root, and the number of runs, 30 where none is given.");
    return 2;
}

string root = Path.GetFullPath(args[0]);
int runs = args.Length > 1 ? int.Parse(args[1], CultureInfo.InvariantCulture) : 30;
Console.WriteLine($"The documents under {root}, {runs} runs after 3 to warm up, on .NET {Environment.Version}, {(Debugger.IsAttached ? "under a debugger" : "without a debugger")}.");

bool held = true;
held &= DocumentsBenchmarks.MeasureScanner(root, runs);
held &= await DocumentsBenchmarks.MeasureCheckAsync(root, runs);
return held ? 0 : 1;
