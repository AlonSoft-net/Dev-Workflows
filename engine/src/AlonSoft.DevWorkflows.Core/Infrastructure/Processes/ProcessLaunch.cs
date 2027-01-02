namespace AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

/// <summary>A command line to run as a process, which takes the engine's standard input, output and error.</summary>
/// <param name="FileName">The program, found on the path where it names no folder.</param>
/// <param name="Arguments">The program's arguments, each passed as it is.</param>
public sealed record ProcessLaunch(string FileName, IReadOnlyList<string> Arguments);
