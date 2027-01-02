using System.Diagnostics;
using System.Runtime.Versioning;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Git.Tests;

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

    // A submodule's repository is its git directory in the superproject's, which its checkout names, and each linked
    // worktree of it through its commondir.
    [Fact]
    public void ASubmoduleIsAProjectOfItsOwnThatEachOfItsWorktreesIsOf()
    {
        string repository = MakeRepository("example");
        string gitDirectory = Directory.CreateDirectory(Path.Combine(repository, ".git", "modules", "library")).FullName;
        string submodule = Directory.CreateDirectory(Path.Combine(repository, "library")).FullName;
        File.WriteAllText(Path.Combine(submodule, ".git"), "gitdir: ../.git/modules/library\n");
        string linkedGitDirectory = Directory.CreateDirectory(Path.Combine(gitDirectory, "worktrees", "slot")).FullName;
        File.WriteAllText(Path.Combine(linkedGitDirectory, "commondir"), "../..\n");
        string worktree = Directory.CreateDirectory(folder.Combine("slot")).FullName;
        File.WriteAllText(Path.Combine(worktree, ".git"), $"gitdir: {linkedGitDirectory}\n");

        Assert.Equal(Normalize(gitDirectory), new ProjectReader().ReadProject(submodule));
        Assert.Equal(Normalize(gitDirectory), new ProjectReader().ReadProject(worktree));
        Assert.NotEqual(new ProjectReader().ReadProject(repository), new ProjectReader().ReadProject(submodule));
    }

    [Fact]
    public void AGitFileThatNamesNoGitdirIsRefused()
    {
        string worktree = Directory.CreateDirectory(folder.Combine("broken")).FullName;
        File.WriteAllText(Path.Combine(worktree, ".git"), "example\n");

        RepositoryReadException refusal = Assert.Throws<RepositoryReadException>(() => new ProjectReader().ReadProject(worktree));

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

    // A junction on Windows, which any user may make, and a symbolic link elsewhere.
    [Fact]
    public void AFolderReachedThroughALinkIsOfTheProjectItLinksTo()
    {
        string repository = MakeRepository("example");
        string inside = Directory.CreateDirectory(Path.Combine(repository, "engine")).FullName;
        string link = folder.Combine("link");
        if (OperatingSystem.IsWindows())
        {
            using Process junction = Process.Start(new ProcessStartInfo("cmd.exe", ["/d", "/c", "mklink", "/J", link, repository]) { RedirectStandardOutput = true })!;
            junction.WaitForExit();
            Assert.Equal(0, junction.ExitCode);
        }
        else
        {
            _ = Directory.CreateSymbolicLink(link, repository);
        }

        Assert.Equal(Normalize(repository), new ProjectReader().ReadProject(Path.Combine(link, "engine")));
        Assert.Equal(new ProjectReader().ReadProject(inside), new ProjectReader().ReadProject(link));
    }

    [Fact]
    public void AFolderNamedWithTheLongPathPrefixIsTheSameProject()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "The \\\\?\\ prefix is Windows'.");
        string repository = MakeRepository("example");

        Assert.Equal(Normalize(repository), new ProjectReader().ReadProject(@"\\?\" + repository));
    }

    [Fact]
    public void AFolderNamedByItsShortNameIsTheSameProject()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "Short names are Windows'.");
        string repository = MakeRepository("example long name");
        string shortName = ReadShortName(repository);
        Assert.SkipWhen(shortName == repository, "The volume makes no short names.");

        Assert.Equal(Normalize(repository), new ProjectReader().ReadProject(shortName));
    }

    // A file that can't be read, as one another process holds alone, is a failure the engine names.
    [Fact]
    public void AGitFileThatCantBeReadIsAFailureNamingTheFolder()
    {
        string worktree = Directory.CreateDirectory(folder.Combine("held")).FullName;
        File.WriteAllText(Path.Combine(worktree, ".git"), "gitdir: ../example\n");
        using FileStream held = new(Path.Combine(worktree, ".git"), FileMode.Open, FileAccess.ReadWrite, FileShare.None);

        RepositoryReadException failure = Assert.Throws<RepositoryReadException>(() => new ProjectReader().ReadProject(worktree));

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
        try
        {
            Assert.SkipUnless(TestFileMode.TrySet(git, UnixFileMode.None), "The file system keeps no mode bits.");
            RepositoryReadException failure = Assert.Throws<RepositoryReadException>(() => new ProjectReader().ReadProject(worktree));

            Assert.IsType<UnauthorizedAccessException>(failure.InnerException);
        }
        finally
        {
            File.SetUnixFileMode(git, UnixFileMode.UserRead | UnixFileMode.UserWrite);
        }
    }

    // The short name cmd.exe gives the path, or the path itself where the volume makes none.
    private static string ReadShortName(string path)
    {
        using Process shortName = Process.Start(new ProcessStartInfo("cmd.exe", $"/d /c for %I in (\"{path}\") do @echo %~sI") { RedirectStandardOutput = true })!;
        string read = shortName.StandardOutput.ReadToEnd().Trim();
        shortName.WaitForExit();
        Assert.Equal(0, shortName.ExitCode);
        return read;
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
