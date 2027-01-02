namespace AlonSoft.DevWorkflows.Tests.Support;

/// <summary>A folder of a test's own, under the test assembly's output, removed with what it holds once the test ends.</summary>
public sealed class TestFolder : IDisposable
{
    /// <summary>Makes a folder no other test uses.</summary>
    public TestFolder()
    {
        Path = System.IO.Path.Combine(AppContext.BaseDirectory, "test-folders", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(Path);
    }

    /// <summary>The folder's full path.</summary>
    public string Path { get; }

    /// <summary>The full path of a file or a folder in it.</summary>
    public string Combine(string name) => System.IO.Path.Combine(Path, name);

    /// <inheritdoc />
    public void Dispose() => Directory.Delete(Path, recursive: true);
}
