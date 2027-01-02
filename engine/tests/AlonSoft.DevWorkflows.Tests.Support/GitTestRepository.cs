using System.Diagnostics;

namespace AlonSoft.DevWorkflows.Tests.Support;

/// <summary>
/// A git repository made for a test, in a folder of its own under the test's output, removed once the test disposes it.
/// Git runs in it whatever repository or settings the test's environment names, with no system or global settings.
/// </summary>
public sealed class GitTestRepository : IDisposable
{
    // The variables the adapter's git clears, which point git at another repository, its objects or its settings.
    private static readonly string[] RepositoryVariables =
    [
        "GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT",
    ];

    private static readonly Lazy<string> EmptyGlobalSettings = new(() =>
    {
        string path = Path.Combine(AppContext.BaseDirectory, "repositories", "empty.gitconfig");
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, string.Empty);
        return path;
    });

    private GitTestRepository(string folder) => Folder = folder;

    /// <summary>The folder every test repository is made in.</summary>
    public static string RepositoriesFolder => Path.Combine(AppContext.BaseDirectory, "repositories");

    /// <summary>The repository's folder.</summary>
    public string Folder { get; }

    /// <summary>Makes an empty repository whose branch is <c>dev</c>, with an author of its own.</summary>
    public static GitTestRepository Create()
    {
        string folder = Path.Combine(RepositoriesFolder, Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(folder);
        GitTestRepository repository = new(folder);
        repository.Git("init", "--quiet", "--initial-branch=dev");
        repository.Git("config", "user.name", "Example");
        repository.Git("config", "user.email", "example@example.com");
        repository.Git("config", "commit.gpgsign", "false");
        return repository;
    }

    /// <summary>Writes a file, its folders made as it needs them.</summary>
    public GitTestRepository Write(string path, string text)
    {
        string full = Path.Combine(Folder, path);
        Directory.CreateDirectory(Path.GetDirectoryName(full)!);
        File.WriteAllText(full, text);
        return this;
    }

    /// <summary>Runs git in the repository, and gives its output, failing where git fails.</summary>
    public string Git(params string[] arguments)
    {
        ProcessStartInfo start = new("git") { RedirectStandardOutput = true, RedirectStandardError = true, UseShellExecute = false };
        start.ArgumentList.Add("-C");
        start.ArgumentList.Add(Folder);

        foreach (string argument in arguments)
        {
            start.ArgumentList.Add(argument);
        }

        foreach (string variable in RepositoryVariables)
        {
            start.Environment.Remove(variable);
        }

        start.Environment["GIT_CONFIG_NOSYSTEM"] = "1";
        start.Environment["GIT_CONFIG_GLOBAL"] = EmptyGlobalSettings.Value;

        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"git didn't start in {Folder}.");
        Task<string> error = process.StandardError.ReadToEndAsync();
        string output = process.StandardOutput.ReadToEnd();
        process.WaitForExit();

        return process.ExitCode == 0
            ? output.Trim()
            : throw new InvalidOperationException($"git {string.Join(' ', arguments)} failed in {Folder} with {process.ExitCode}: {error.Result}");
    }

    /// <summary>Makes a folder for a test, under the test's output, that holds no repository.</summary>
    /// <returns>The folder's path.</returns>
    public static string CreatePlainFolder()
    {
        string folder = Path.Combine(RepositoriesFolder, "plain-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(folder);
        return folder;
    }

    /// <summary>Commits everything, and gives the commit's ID.</summary>
    public string Commit(string message)
    {
        Git("add", "--all");
        Git("commit", "--quiet", "-m", message);
        return Git("rev-parse", "HEAD");
    }

    /// <inheritdoc />
    public void Dispose()
    {
        // A link is removed as itself, and never followed, since links can lead around a loop.
        EnumerationOptions withinFolders = new() { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint, IgnoreInaccessible = false };

        foreach (string file in Directory.EnumerateFiles(Folder, "*", withinFolders))
        {
            File.SetAttributes(file, FileAttributes.Normal);
        }

        Directory.Delete(Folder, recursive: true);
    }
}
