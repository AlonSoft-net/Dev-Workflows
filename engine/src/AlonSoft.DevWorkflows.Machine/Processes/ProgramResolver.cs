using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Machine.Processes;

/// <summary>
/// Finds the program a run starts: a name with no folder on the <c>PATH</c> alone, never in the current folder or the
/// engine's, each of the <c>PATH</c>'s folders that isn't a full path left out, and on Windows with each extension
/// <c>PATHEXT</c> gives where the name has none of them. On Windows a <c>PATH</c> folder may be in double quotes.
/// </summary>
internal static class ProgramResolver
{
    /// <summary>
    /// Finds the program the launch names, from the <c>PATH</c> and <c>PATHEXT</c> its process gets: the launch's own
    /// where it sets them, and the engine's otherwise.
    /// </summary>
    /// <exception cref="ProgramNotFoundException">No program is found, as the exception names.</exception>
    /// <exception cref="ProgramNotRunnableException">The program found may not be run, as the exception names.</exception>
    public static string Resolve(ProcessLaunch launch)
    {
        bool windows = OperatingSystem.IsWindows();
        return Resolve(launch.FileName, ReadVariable(launch, "PATH", windows), ReadVariable(launch, "PATHEXT", windows), windows);
    }

    /// <summary>Finds the program the name given names, from the <c>PATH</c> and <c>PATHEXT</c> given.</summary>
    /// <exception cref="ProgramNotFoundException">No program is found, as the exception names.</exception>
    /// <exception cref="ProgramNotRunnableException">The program found may not be run, as the exception names.</exception>
    public static string Resolve(string fileName, string? path, string? pathExtensions, bool windows)
    {
        ArgumentException.ThrowIfNullOrEmpty(fileName);
        string[] extensions = windows
            ? [.. (string.IsNullOrEmpty(pathExtensions) ? ".COM;.EXE;.BAT;.CMD" : pathExtensions)
                .Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)]
            : [];

        if (fileName.Contains('/', StringComparison.Ordinal) || (windows && (fileName.Contains('\\', StringComparison.Ordinal) || fileName.Contains(':', StringComparison.Ordinal))))
        {
            string given = Path.GetFullPath(fileName);
            return FindIn(given, extensions, windows)
                ?? (!windows && File.Exists(given)
                    ? throw new ProgramNotRunnableException($"The run's program, {given}, may be run by no one, since no execute bit is set on it.")
                    : throw new ProgramNotFoundException($"The run's program, {fileName}, isn't at {given}."));
        }

        char separator = windows ? ';' : ':';
        string? unrunnable = null;
        foreach (string folder in (path ?? "").Split(separator, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            string unquoted = windows ? folder.Trim('"') : folder;
            if (!Path.IsPathFullyQualified(unquoted))
            {
                continue;
            }

            string candidate = Path.Combine(unquoted, fileName);
            string? found = FindIn(candidate, extensions, windows);
            if (found is not null)
            {
                return found;
            }

            unrunnable ??= !windows && File.Exists(candidate) ? candidate : null;
        }

        // As execvp does, a file on the PATH that may not be run is reported where no other is found.
        if (unrunnable is not null)
        {
            throw new ProgramNotRunnableException($"The run's program, {fileName}, is on the PATH at {unrunnable}, which may be run by no one, since no execute bit is set on it.");
        }

        throw new ProgramNotFoundException(
            $"The run's program, {fileName}, is on none of the PATH's full folders{(windows ? $", with the extensions {string.Join(", ", extensions)}" : "")}.");
    }

    // The variable the launch's process gets, whose name Windows reads in any case.
    private static string? ReadVariable(ProcessLaunch launch, string name, bool windows)
    {
        foreach ((string each, string value) in launch.Environment)
        {
            if (string.Equals(each, name, windows ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal))
            {
                return value;
            }
        }

        return Environment.GetEnvironmentVariable(name);
    }

    // The program at the path given, or at it with one of the extensions where it has none of them.
    private static string? FindIn(string candidate, string[] extensions, bool windows)
    {
        if (!windows)
        {
            return File.Exists(candidate) && IsExecutable(candidate) ? candidate : null;
        }

        string extension = Path.GetExtension(candidate);
        if (extension.Length > 0 && extensions.Contains(extension, StringComparer.OrdinalIgnoreCase) && File.Exists(candidate))
        {
            return candidate;
        }

        return extensions.Select(each => candidate + each).FirstOrDefault(File.Exists);
    }

    private static bool IsExecutable(string file) =>
        OperatingSystem.IsWindows()
        || (File.GetUnixFileMode(file) & (UnixFileMode.UserExecute | UnixFileMode.GroupExecute | UnixFileMode.OtherExecute)) != 0;
}
