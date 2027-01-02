using System.Diagnostics;

namespace AlonSoft.DevWorkflows.Tests.Support;

/// <summary>
/// A git repository made for a test, in a folder of its own under the test's output, removed once the test disposes it.
/// </summary>
public sealed class GitTestRepository : IDisposable
{
    private GitTestRepository(string folder) => Folder = folder;

    /// <summary>The repository's folder.</summary>
    public string Folder { get; }

    /// <summary>Makes an empty repository whose branch is <c>dev</c>, with an author of its own.</summary>
    public static GitTestRepository Create()
    {
        string folder = Path.Combine(AppContext.BaseDirectory, "repositories", Guid.NewGuid().ToString("N"));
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

        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"git didn't start in {Folder}.");
        Task<string> error = process.StandardError.ReadToEndAsync();
        string output = process.StandardOutput.ReadToEnd();
        process.WaitForExit();

        return process.ExitCode == 0
            ? output.Trim()
            : throw new InvalidOperationException($"git {string.Join(' ', arguments)} failed in {Folder} with {process.ExitCode}: {error.Result}");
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
        foreach (string file in Directory.EnumerateFiles(Folder, "*", SearchOption.AllDirectories))
        {
            File.SetAttributes(file, FileAttributes.Normal);
        }

        Directory.Delete(Folder, recursive: true);
    }
}
