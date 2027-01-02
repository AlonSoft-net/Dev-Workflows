using System.Diagnostics;
using System.Globalization;
using AlonSoft.DevWorkflows.Benchmarks;
using AlonSoft.DevWorkflows.Contracts.Documents;

// Measures the documents check against the design's budget, and exits with 1 where a budget doesn't hold:
//   dotnet run -c Release --project engine/benchmarks/AlonSoft.DevWorkflows.Benchmarks -- [--runs <count>]
//     [--root <folder>] [--repository <owner/name>] [--release <tag>] [--branch <name>]... [--pin <path>]...
//     [--exclude <folder>]...
// Without --root it checks this repository with the inputs its gate gives. With --root, each input the command line
// doesn't give is the check's own default.
int runs = 30;
string? root = null;
string? repository = null;
string? release = null;
List<string> branches = [];
List<string> pins = [];
List<string> excludes = [];

for (int index = 0; index < args.Length; index += 2)
{
    string name = args[index];

    if (index + 1 >= args.Length)
    {
        await Console.Error.WriteLineAsync($"{name} needs a value.");
        return 2;
    }

    string value = args[index + 1];

    switch (name)
    {
        case "--runs":
            if (!int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out runs) || runs < 1)
            {
                await Console.Error.WriteLineAsync($"--runs takes a whole number of runs from 1, where {value} was given.");
                return 2;
            }

            break;
        case "--root": root = Path.GetFullPath(value); break;
        case "--repository": repository = value; break;
        case "--release": release = value; break;
        case "--branch": branches.Add(value); break;
        case "--pin": pins.Add(value); break;
        case "--exclude": excludes.Add(value); break;
        default:
            await Console.Error.WriteLineAsync($"{name} isn't an option the benchmarks take.");
            return 2;
    }
}

DocumentsCheckInput input;

if (root is null)
{
    string? own = FindOwnRepository();

    if (own is null)
    {
        await Console.Error.WriteLineAsync($"No folder above {AppContext.BaseDirectory} holds a VERSION file and the engine, so give --root.");
        return 2;
    }

    string version = (await File.ReadAllTextAsync(Path.Combine(own, "VERSION"))).Trim();
    input = new DocumentsCheckInput(
        own,
        repository ?? "AlonSoft-net/Dev-Workflows",
        release ?? $"v{version}",
        branches.Count > 0 ? branches : DocumentsCheckInput.DefaultBranches,
        pins.Count > 0 ? pins : ["instructions/project.md", "instructions/machine.md", ".claude/skills", ".claude/agents"],
        excludes.Count > 0 ? excludes : [.. DocumentsCheckInput.DefaultExcludedFolders, "templates"]);
}
else
{
    input = new DocumentsCheckInput(
        root,
        repository ?? string.Empty,
        release ?? string.Empty,
        branches.Count > 0 ? branches : DocumentsCheckInput.DefaultBranches,
        pins,
        excludes.Count > 0 ? excludes : DocumentsCheckInput.DefaultExcludedFolders);
}

Console.WriteLine($"The documents under {input.Root}, {runs} runs after 3 to warm up, on .NET {Environment.Version}, {Environment.ProcessorCount} processors, {(Debugger.IsAttached ? "under a debugger" : "without a debugger")}.");
DocumentsBenchmarks.FirstRun first = await DocumentsBenchmarks.MeasureFirstCheckAsync(input);
IReadOnlyList<string> paths = await DocumentsBenchmarks.ReadDocumentPathsAsync(input);
bool held = DocumentsBenchmarks.MeasureScanner(input.Root, paths, runs);
held &= await DocumentsBenchmarks.MeasureCheckAsync(input, paths, runs, first);
return held ? 0 : 1;

// The repository that holds the benchmarks: the first folder above them with a VERSION file and the engine, or null where
// none is.
static string? FindOwnRepository()
{
    for (DirectoryInfo? folder = new(AppContext.BaseDirectory); folder is not null; folder = folder.Parent)
    {
        if (File.Exists(Path.Combine(folder.FullName, "VERSION")) && Directory.Exists(Path.Combine(folder.FullName, "engine")))
        {
            return folder.FullName;
        }
    }

    return null;
}
