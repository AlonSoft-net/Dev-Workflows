using AlonSoft.DevWorkflows.Machine.Projects;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Machine.Tests.Projects;

// Each case lays out git's own files as git writes them, in the test's folder.
public sealed class ProjectReaderTests : IDisposable
{
    private readonly TestFolder folder = new();

    public void Dispose() => folder.Dispose();

    [Fact]
    public void EveryFolderOfARepositoryIsOfTheRepository()
    {
        string repository = MakeRepository("example");
        string deep = Directory.CreateDirectory(Path.Combine(repository, "engine", "src")).FullName;

        Assert.Equal(Normalize(repository), new ProjectReader().ReadProject(deep));
        Assert.Equal(Normalize(repository), new ProjectReader().ReadProject(repository + Path.DirectorySeparatorChar));
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void ALinkedWorktreeIsOfTheRepositoryItWasAddedTo(bool relative)
    {
        string repository = MakeRepository("example");
        string gitDirectory = Directory.CreateDirectory(Path.Combine(repository, ".git", "worktrees", "slot")).FullName;
        File.WriteAllText(Path.Combine(gitDirectory, "commondir"), "../..\n");
        string worktree = Directory.CreateDirectory(folder.Combine("slot")).FullName;
        File.WriteAllText(
            Path.Combine(worktree, ".git"),
            $"gitdir: {(relative ? Path.GetRelativePath(worktree, gitDirectory) : gitDirectory)}\n");
        string inside = Directory.CreateDirectory(Path.Combine(worktree, "engine")).FullName;

        Assert.Equal(Normalize(repository), new ProjectReader().ReadProject(inside));
    }

    [Fact]
    public void ASubmoduleIsAProjectOfItsOwn()
    {
        string repository = MakeRepository("example");
        string gitDirectory = Directory.CreateDirectory(Path.Combine(repository, ".git", "modules", "library")).FullName;
        string submodule = Directory.CreateDirectory(Path.Combine(repository, "library")).FullName;
        File.WriteAllText(Path.Combine(submodule, ".git"), "gitdir: ../.git/modules/library\n");

        Assert.Equal(Normalize(submodule), new ProjectReader().ReadProject(submodule));
    }

    [Fact]
    public void AGitFileThatNamesNoGitdirIsRefused()
    {
        string worktree = Directory.CreateDirectory(folder.Combine("broken")).FullName;
        File.WriteAllText(Path.Combine(worktree, ".git"), "example\n");

        InvalidOperationException refusal = Assert.Throws<InvalidOperationException>(() => new ProjectReader().ReadProject(worktree));

        Assert.Contains("names no gitdir", refusal.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void OneFolderInAnotherCaseIsOneProjectWhereTheFileSystemIgnoresCase()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows() || OperatingSystem.IsMacOS(), "Linux's file systems compare case.");
        string repository = MakeRepository("Example");

        Assert.Equal(
            new ProjectReader().ReadProject(repository),
            new ProjectReader().ReadProject(Path.Combine(folder.Path, "EXAMPLE")));
    }

    private string MakeRepository(string name)
    {
        string repository = Directory.CreateDirectory(folder.Combine(name)).FullName;
        _ = Directory.CreateDirectory(Path.Combine(repository, ".git"));
        return repository;
    }

    private static string Normalize(string path) =>
        OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? path.ToUpperInvariant() : path;
}
