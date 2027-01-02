using System.Runtime.Versioning;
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

    // A file that can't be read, as one another process holds alone, is a failure the engine names.
    [Fact]
    public void AGitFileThatCantBeReadIsAFailureNamingTheFolder()
    {
        string worktree = Directory.CreateDirectory(folder.Combine("held")).FullName;
        File.WriteAllText(Path.Combine(worktree, ".git"), "gitdir: ../example\n");
        using FileStream held = new(Path.Combine(worktree, ".git"), FileMode.Open, FileAccess.ReadWrite, FileShare.None);

        InvalidOperationException failure = Assert.Throws<InvalidOperationException>(() => new ProjectReader().ReadProject(worktree));

        Assert.StartsWith($"The project the folder {worktree} is in can't be read: ", failure.Message, StringComparison.Ordinal);
    }

    [Fact]
    [UnsupportedOSPlatform("windows")]
    public void AGitFileNoOneMayReadIsAFailureNamingTheFolder()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), "Windows has no mode bits.");
        string worktree = Directory.CreateDirectory(folder.Combine("unreadable")).FullName;
        string git = Path.Combine(worktree, ".git");
        File.WriteAllText(git, "gitdir: ../example\n");
        File.SetUnixFileMode(git, UnixFileMode.None);
        try
        {
            InvalidOperationException failure = Assert.Throws<InvalidOperationException>(() => new ProjectReader().ReadProject(worktree));

            Assert.IsType<UnauthorizedAccessException>(failure.InnerException);
        }
        finally
        {
            File.SetUnixFileMode(git, UnixFileMode.UserRead | UnixFileMode.UserWrite);
        }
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
