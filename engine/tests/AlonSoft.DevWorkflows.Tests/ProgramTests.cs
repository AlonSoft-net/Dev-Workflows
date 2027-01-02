using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Tests;

public sealed partial class ProgramTests
{
    // The longest a test waits on one step of a run of the program, past which the program is held to have stalled.
    private static readonly TimeSpan StepLimit = TimeSpan.FromMinutes(1);

    [Fact]
    public async Task VersionGivesTheRepositoryVersion()
    {
        (int exitCode, string output, string error) = await RunProgramAsync("--version");

        Assert.Equal((0, TestRepository.Version + "\n", ""), (exitCode, output, error));
    }

    [Fact]
    public async Task VersionWithJsonGivesItsContract()
    {
        (int exitCode, string output, string error) = await RunProgramAsync("--version", "--json");

        Assert.Equal((0, ""), (exitCode, error));
        using JsonDocument contract = JsonDocument.Parse(output);
        Assert.Equal(1, contract.RootElement.GetProperty("schemaVersion").GetInt32());
        Assert.Equal(TestRepository.Version, contract.RootElement.GetProperty("version").GetString());
    }

    [Fact]
    public async Task DocumentsCheckNamesEachBrokenLinkOfARepositoryAndFails()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n[guide](docs/guide.md#using-it) [missing](docs/missing.md)\n")
            .Write("docs/guide.md", "# Guide\n\n## Using it\n\n[back](../README.md#no-such)\n")
            .Write("node_modules/package/notes.md", "[elsewhere](nothing.md)\n");
        repository.Commit("documents");

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder, "--json");

        Assert.Equal((1, ""), (exitCode, error));
        using JsonDocument contract = JsonDocument.Parse(output);
        JsonElement result = contract.RootElement;
        Assert.Equal((1, false, 2, 3), (result.GetProperty("schemaVersion").GetInt32(), result.GetProperty("passed").GetBoolean(), result.GetProperty("documents").GetInt32(), result.GetProperty("links").GetInt32()));
        Assert.Equal(
            ["README.md:3 links to docs/missing.md, and docs/missing.md doesn't exist", "docs/guide.md:5 links to ../README.md#no-such, and its document doesn't have a heading or id #no-such"],
            result.GetProperty("problems").EnumerateArray().Select(problem => problem.GetProperty("message").GetString()));
    }

    [Fact]
    public async Task DocumentsCheckRefusesARootThatDoesntExist()
    {
        string root = Path.Combine(AppContext.BaseDirectory, "repositories", "missing-" + Guid.NewGuid().ToString("N"));

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", root);

        Assert.Equal((2, "", $"The root {root} isn't a folder that exists.\n"), (exitCode, output, error));
    }

    [Fact]
    public async Task ACommandLineItCantReadIsRefusedWithNothingOnItsOutput()
    {
        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--rot", "--json");

        Assert.Equal((2, ""), (exitCode, output));
        Assert.Contains("Unrecognized command or argument '--rot'.", error, StringComparison.Ordinal);
    }

    [Fact]
    public async Task DocumentsCheckFindsALinkClimbingOutOfTheRootMissing()
    {
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("README.md", "# Outside\n");
        using GitTestRepository repository = GitTestRepository.Create();
        string target = $"../../{Path.GetFileName(outside.Folder)}/README.md";
        repository.Write("docs/guide.md", $"# Guide\n\n[outside]({target}#L1)\n");
        repository.Commit("documents");

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder);

        Assert.Equal((1, $"docs/guide.md:3 links to {target}#L1, and {target} doesn't exist\n1 documents, 1 links, 1 problems\n", ""), (exitCode, output, error));
    }

    [Fact]
    public async Task DocumentsCheckFindsALinkThroughASymbolicLinkOutOfTheRootMissing()
    {
        if (OperatingSystem.IsWindows())
        {
            Assert.Skip("A symbolic link git commits is one on the systems other than Windows.");
            return;
        }

        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("README.md", "# Outside\n");
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n[folder](outside/README.md#L1) [file](secret.md#L1)\n");
        Directory.CreateSymbolicLink(Path.Combine(repository.Folder, "outside"), outside.Folder);

        // A document git lists too, whose real place is outside the root.
        File.CreateSymbolicLink(Path.Combine(repository.Folder, "secret.md"), Path.Combine(outside.Folder, "README.md"));
        repository.Commit("documents");

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder);

        Assert.Equal(
            (1, "README.md:3 links to outside/README.md#L1, and outside/README.md doesn't exist\nREADME.md:3 links to secret.md#L1, and secret.md doesn't exist\n1 documents, 2 links, 2 problems\n", ""),
            (exitCode, output, error));
    }

    [Fact]
    public async Task DocumentsCheckFindsALinkClimbingThroughALinkToTheRootMissing()
    {
        if (OperatingSystem.IsWindows())
        {
            Assert.Skip("A symbolic link git commits is one on the systems other than Windows.");
            return;
        }

        // Files in the folder above the root, which s/.. names where s is the root itself.
        string name = "outside-" + Guid.NewGuid().ToString("N");
        string outside = Path.Combine(GitTestRepository.RepositoriesFolder, name);
        Directory.CreateDirectory(GitTestRepository.RepositoriesFolder);
        File.WriteAllText(outside + ".txt", "one\ntwo\n");
        File.WriteAllText(outside + ".md", "# Outside\n");

        try
        {
            using GitTestRepository repository = GitTestRepository.Create();
            repository.Write("README.md", $"# Sample\n\n[line](t/{name}.txt#L99) [anchor](t/{name}.md#outside)\n");
            File.CreateSymbolicLink(Path.Combine(repository.Folder, "s"), ".");
            File.CreateSymbolicLink(Path.Combine(repository.Folder, "t"), "s/..");
            repository.Commit("documents");

            (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder);

            Assert.Equal(
                (1, $"README.md:3 links to t/{name}.txt#L99, and t/{name}.txt doesn't exist\nREADME.md:3 links to t/{name}.md#outside, and t/{name}.md doesn't exist\n1 documents, 2 links, 2 problems\n", ""),
                (exitCode, output, error));
        }
        finally
        {
            File.Delete(outside + ".txt");
            File.Delete(outside + ".md");
        }
    }

    [Fact]
    public async Task DocumentsCheckFindsALinkIntoAFolderItMayNotLookInMissing()
    {
        if (OperatingSystem.IsWindows())
        {
            Assert.Skip("A folder's mode denies looking in it on the systems other than Windows.");
            return;
        }

        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n[inner](locked/inner.md)\n").Write("locked/inner.md", "# Inner\n");
        repository.Commit("documents");
        string locked = Path.Combine(repository.Folder, "locked");
        File.SetUnixFileMode(locked, UnixFileMode.None);

        try
        {
            if (File.Exists(Path.Combine(locked, "inner.md")))
            {
                Assert.Skip("The user looks in a folder whatever its mode, as root does.");
            }

            (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder);

            Assert.Equal((1, "README.md:3 links to locked/inner.md, and locked/inner.md doesn't exist\n1 documents, 1 links, 1 problems\n", ""), (exitCode, output, error));
        }
        finally
        {
            File.SetUnixFileMode(locked, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        }
    }

    [Fact]
    public async Task DocumentsCheckFindsALinkThroughAJunctionOutOfTheRootMissing()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "A junction is Windows' own.");
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("README.md", "# Outside\n").Write("notes.md", "# Notes\n\n[missing](missing.md)\n");
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n[folder](linked/README.md#L1)\n");
        repository.Commit("documents");
        string junction = Path.Combine(repository.Folder, "linked");
        using (Process link = Process.Start(new ProcessStartInfo("cmd.exe", ["/d", "/c", "mklink", "/J", junction, outside.Folder]) { RedirectStandardOutput = true }) ?? throw new InvalidOperationException("cmd.exe didn't start."))
        {
            await link.WaitForExitAsync(TestContext.Current.CancellationToken);
            Assert.Equal(0, link.ExitCode);
        }

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder);

        Assert.Equal((1, "README.md:3 links to linked/README.md#L1, and linked/README.md doesn't exist\n1 documents, 1 links, 1 problems\n", ""), (exitCode, output, error));
    }

    [Fact]
    public async Task DocumentsCheckFindsAWindowsSymbolicLinkOutOfTheRootMissing()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "Junctions and drives aside, the tests with links cover the other systems.");
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("README.md", "# Outside\n").Write("inner.md", "# Inner\n");
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n[file](file.md) [folder](folder/inner.md)\n");
        repository.Commit("documents");

        // Untracked, as git lists them: each link itself, never what it leads to.
        MakeSymbolicLinkOrSkip(Path.Combine(repository.Folder, "file.md"), Path.Combine(outside.Folder, "README.md"), folder: false);
        MakeSymbolicLinkOrSkip(Path.Combine(repository.Folder, "folder"), outside.Folder, folder: true);

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder);

        Assert.Equal(
            (1, "README.md:3 links to file.md, and file.md doesn't exist\nREADME.md:3 links to folder/inner.md, and folder/inner.md doesn't exist\n1 documents, 2 links, 2 problems\n", ""),
            (exitCode, output, error));
    }

    [Fact]
    public async Task DocumentsCheckReadsAWindowsSymbolicLinkRootedWithoutADriveOnItsOwnVolume()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "A path rooted without a drive is Windows' own.");
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("README.md", "# Outside\n");
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n[inside](inside.md#real) [outside](outside.md)\n").Write("docs/real.md", "# Real\n");
        repository.Commit("documents");
        string inside = Path.Combine(repository.Folder, "inside.md");
        string real = Path.Combine(repository.Folder, "docs", "real.md");

        // Each target is rooted without its drive, as \folder\file is.
        static string WithoutDrive(string full) => "\\" + full[Path.GetPathRoot(full)!.Length..];
        MakeSymbolicLinkOrSkip(inside, WithoutDrive(real), folder: false);
        MakeSymbolicLinkOrSkip(Path.Combine(repository.Folder, "outside.md"), WithoutDrive(Path.Combine(outside.Folder, "README.md")), folder: false);

        // Windows and the check each read the links from a process whose current drive isn't the links' own, so a target
        // read against the current drive would name nothing.
        string volume = Path.GetPathRoot(repository.Folder)!;
        string? elsewhere = DriveInfo.GetDrives()
            .Where(drive => drive.IsReady && !string.Equals(drive.RootDirectory.FullName, volume, StringComparison.OrdinalIgnoreCase))
            .Select(drive => drive.RootDirectory.FullName)
            .FirstOrDefault();
        Assert.SkipWhen(elsewhere is null, $"The machine has no drive but {volume}, the repository's, to run from.");

        (int typed, string read, string readError) = await RunFromAsync(elsewhere, "cmd.exe", "/d", "/c", "type", inside);
        Assert.True(
            (typed, read.Trim()) == (0, "# Real"),
            $"From {elsewhere}, Windows read {read.Trim()} through {inside}, to {new FileInfo(inside).LinkTarget}, exiting with {typed}: {readError.Trim()}");

        (int exitCode, string output, string error) = await RunProgramAsync(["documents", "check", "--root", repository.Folder], [], elsewhere);

        const string Expected = "README.md:3 links to outside.md, and outside.md doesn't exist\n3 documents, 2 links, 1 problems\n";
        Assert.True(
            (exitCode, output, error) == (1, Expected, ""),
            $"From {elsewhere}, the check exited with {exitCode}, writing {output} and {error}, where {inside} links to {new FileInfo(inside).LinkTarget}.");
    }

    [Fact]
    public async Task DocumentsCheckFindsALinkClimbingThroughALinkToTheRootMissingOnWindows()
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "The climb through a link on the other systems is another test's.");

        // A file in the folder above the root, which t names through s\.. where s is the root itself, and one of the
        // same name in the root, which t names where s\.. is collapsed as text, as Windows collapses it.
        string name = "outside-" + Guid.NewGuid().ToString("N") + ".txt";
        string parent = Path.Combine(GitTestRepository.RepositoriesFolder, name);
        Directory.CreateDirectory(GitTestRepository.RepositoriesFolder);
        File.WriteAllText(parent, "the parent's\n");

        try
        {
            using GitTestRepository repository = GitTestRepository.Create();
            repository.Write("README.md", $"# Sample\n\n[climb](t/{name})\n").Write(name, "the root's\n");
            repository.Commit("documents");
            MakeSymbolicLinkOrSkip(Path.Combine(repository.Folder, "s"), ".", folder: true);
            MakeSymbolicLinkOrSkip(Path.Combine(repository.Folder, "t"), "s\\..", folder: true);

            (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder);

            Assert.Equal(
                (1, $"README.md:3 links to t/{name}, and t/{name} doesn't exist\n1 documents, 1 links, 1 problems\n", ""),
                (exitCode, output, error));
        }
        finally
        {
            File.Delete(parent);
        }
    }

    // Runs a program in the folder given, to its end, and gives its exit code and its output.
    private static async Task<(int ExitCode, string Output, string Error)> RunFromAsync(string folder, string program, params string[] arguments)
    {
        ProcessStartInfo start = new(program, arguments) { RedirectStandardOutput = true, RedirectStandardError = true, WorkingDirectory = folder };
        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{program} didn't start.");
        Task<string> output = process.StandardOutput.ReadToEndAsync(TestContext.Current.CancellationToken);
        Task<string> error = process.StandardError.ReadToEndAsync(TestContext.Current.CancellationToken);
        await process.WaitForExitAsync(TestContext.Current.CancellationToken);
        return (process.ExitCode, await output, await error);
    }

    [Theory]
    [InlineData("README.md", "/")]
    [InlineData("README.md", "./")]
    [InlineData("docs/guide.md", "/")]
    [InlineData("docs/guide.md", "./")]
    [InlineData("docs/guide.md", "../")]
    public async Task DocumentsCheckFindsALinkThroughADriveMissing(string document, string prefix)
    {
        Assert.SkipUnless(OperatingSystem.IsWindows(), "A drive names a path on Windows alone.");
        using GitTestRepository outside = GitTestRepository.Create();
        outside.Write("README.md", "# Outside\n");
        using GitTestRepository repository = GitTestRepository.Create();
        string target = prefix + Path.Combine(outside.Folder, "README.md").Replace('\\', '/').Replace(" ", "%20", StringComparison.Ordinal);
        repository.Write(document, $"# Document\n\n[outside]({target}#L1)\n");
        repository.Commit("documents");

        (int exitCode, string output, string error) = await RunProgramAsync("documents", "check", "--root", repository.Folder);

        Assert.Equal((1, $"{document}:3 links to {target}#L1, and {target} doesn't exist\n1 documents, 1 links, 1 problems\n", ""), (exitCode, output, error));
    }

    [Fact]
    public async Task DocumentsCheckReadsEachHistoryLinkPastOnesGitCantAnswer()
    {
        const string Address = "https://github.com/sample-org/sample";
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n## Kept\n");
        repository.Commit("documents");
        repository.Git("tag", "v1.0.0");
        repository.Write("docs/guide.md", string.Join('\n',
            $"[a]({Address}/blob/HEAD@{{99999}}/README.md) [after a]({Address}/blob/v1.0.0/README.md#kept)",
            $"[b]({Address}/blob/dev@{{upstream}}/README.md) [after b]({Address}/blob/v1.0.0/README.md#kept)",
            $"[c]({Address}/blob/v1.0.0/../README.md) [after c]({Address}/blob/v1.0.0/README.md#kept)",
            $"[d](a%00b.md) [after d]({Address}/blob/v1.0.0/README.md#gone)"));

        (int exitCode, string output, string error) = await RunProgramAsync(["documents", "check", "--root", repository.Folder, "--repository", "sample-org/sample", "--json"]);

        Assert.Equal((1, ""), (exitCode, error));
        using JsonDocument contract = JsonDocument.Parse(output);
        Assert.Equal(
            [
                $"docs/guide.md:1 links to {Address}/blob/HEAD@{{99999}}/README.md, and the repository's history doesn't hold HEAD@{{99999}}",
                $"docs/guide.md:2 links to {Address}/blob/dev@{{upstream}}/README.md, and the repository's history doesn't hold dev@{{upstream}}",
                $"docs/guide.md:3 links to {Address}/blob/v1.0.0/../README.md, and ../README.md doesn't exist at v1.0.0",
                "docs/guide.md:4 links to a%00b.md, and a%00b.md doesn't exist",
                $"docs/guide.md:4 links to {Address}/blob/v1.0.0/README.md#gone, and its document at v1.0.0 doesn't have a heading or id #gone",
            ],
            contract.RootElement.GetProperty("problems").EnumerateArray().Select(problem => problem.GetProperty("message").GetString()));
    }

    [Fact]
    public async Task DocumentsCheckWithoutGitIsARefusalInItsContract()
    {
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n");
        string noTools = Directory.CreateDirectory(Path.Combine(repository.Folder, "no-tools")).FullName;

        (int exitCode, string output, string error) = await RunProgramAsync(["documents", "check", "--root", repository.Folder, "--json"], new() { ["PATH"] = noTools });

        Assert.Equal((2, ""), (exitCode, error));
        using JsonDocument contract = JsonDocument.Parse(output);
        JsonElement refusal = contract.RootElement.GetProperty("error");
        Assert.Equal("git-unavailable", refusal.GetProperty("kind").GetString());
        string? message = refusal.GetProperty("message").GetString();
        Assert.StartsWith($"git didn't start in {repository.Folder}, where it reads the repository: ", message, StringComparison.Ordinal);

        // The system's reason names the folder git was to run in too, rather than the engine's own.
        Assert.Contains($"working directory '{repository.Folder}'", message, StringComparison.Ordinal);
    }

    [Fact]
    public async Task DocumentsCheckWithAGitTooOldForItsHistoryReadsRefusesNamingTheVersionItNeeds()
    {
        if (OperatingSystem.IsWindows())
        {
            Assert.Skip("A script stands in for git where a program started by name can be a script.");
            return;
        }

        string path = Environment.GetEnvironmentVariable("PATH") ?? string.Empty;
        string git = path.Split(Path.PathSeparator).Select(folder => Path.Combine(folder, "git")).First(File.Exists);
        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n\n[old](https://github.com/sample-org/sample/blob/v1.0.0/README.md)\n");
        repository.Commit("documents");
        repository.Git("tag", "v1.0.0");

        // Git before 2.36 ends with its usage where cat-file is given --batch-command, and runs every other command.
        string tools = Directory.CreateDirectory(Path.Combine(repository.Folder, "old-git")).FullName;
        string script = Path.Combine(tools, "git");
        File.WriteAllText(script, string.Join('\n',
            "#!/bin/sh",
            "for argument in \"$@\"; do",
            "  if [ \"$argument\" = --batch-command ]; then",
            "    echo \"error: unknown option \\`batch-command'\" >&2",
            "    exit 129",
            "  fi",
            "done",
            $"exec '{git}' \"$@\"",
            string.Empty));
        File.SetUnixFileMode(script, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);

        (int exitCode, string output, string error) = await RunProgramAsync(
            ["documents", "check", "--root", repository.Folder, "--repository", "sample-org/sample", "--json"],
            new() { ["PATH"] = tools + Path.PathSeparator + path });

        Assert.Equal((2, ""), (exitCode, error));
        using JsonDocument contract = JsonDocument.Parse(output);
        JsonElement refusal = contract.RootElement.GetProperty("error");
        Assert.Equal(
            ("repository-unreadable", $"git cat-file in {repository.Folder} can't read refs/remotes/origin/v1.0.0^{{commit}}: git doesn't take cat-file --batch-command, which the check needs git 2.36 or later for."),
            (refusal.GetProperty("kind").GetString(), refusal.GetProperty("message").GetString()));
    }

    [Fact]
    public async Task DocumentsCheckAskedToEndStopsGitAndExitsWith130()
    {
        if (OperatingSystem.IsWindows())
        {
            Assert.Skip("A script stands in for git where a program started by name can be a script, and a signal asks it to end.");
            return;
        }

        using GitTestRepository repository = GitTestRepository.Create();
        repository.Write("README.md", "# Sample\n");

        // Git that never answers, and says it started by writing its process ID.
        string tools = Directory.CreateDirectory(Path.Combine(repository.Folder, "waiting-git")).FullName;
        string started = Path.Combine(tools, "started");
        string script = Path.Combine(tools, "git");
        File.WriteAllText(script, $"#!/bin/sh\necho $$ >> '{started}'\nexec sleep 600\n");
        File.SetUnixFileMode(script, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        string program = Path.Combine(AppContext.BaseDirectory, "dev-workflows");
        ProcessStartInfo start = new(program, ["documents", "check", "--root", repository.Folder]) { RedirectStandardOutput = true, RedirectStandardError = true };
        start.Environment["PATH"] = tools + Path.PathSeparator + Environment.GetEnvironmentVariable("PATH");
        CancellationToken cancellation = TestContext.Current.CancellationToken;

        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{program} didn't start.");
        Task<string> output = process.StandardOutput.ReadToEndAsync(cancellation);
        Task<string> error = process.StandardError.ReadToEndAsync(cancellation);

        try
        {
            await WaitForStepAsync("the check to run git", process, output, error, async limit =>
            {
                while (!File.Exists(started))
                {
                    if (process.HasExited)
                    {
                        Assert.Fail($"The check exited with {process.ExitCode} before it ran git: {await output}{await error}");
                    }

                    await Task.Delay(20, limit);
                }
            });

            using Process terminate = Process.Start("kill", ["-TERM", process.Id.ToString(CultureInfo.InvariantCulture)]);
            await WaitForStepAsync("kill to signal the check", process, output, error, terminate.WaitForExitAsync);
            await WaitForStepAsync("the check to end on SIGTERM", process, output, error, process.WaitForExitAsync);
        }
        finally
        {
            if (!process.HasExited)
            {
                process.Kill(entireProcessTree: true);
            }
        }

        Assert.Equal((130, "", "The run was cancelled.\n"), (process.ExitCode, await output, (await error).ReplaceLineEndings("\n")));
    }

    [Fact]
    public async Task DocumentsCheckOfAFolderInNoRepositoryRefusesAHistoryLinkNamingTheRepository()
    {
        string folder = GitTestRepository.CreatePlainFolder();

        try
        {
            File.WriteAllText(Path.Combine(folder, "README.md"), "[a](https://github.com/sample-org/sample/blob/v1.0.0/README.md)\n");

            (int exitCode, string output, string error) = await RunProgramAsync(
                ["documents", "check", "--root", folder, "--repository", "sample-org/sample"],
                new() { ["GIT_CEILING_DIRECTORIES"] = GitTestRepository.RepositoriesFolder });

            Assert.Equal(
                (2, "", $"{folder} is in no git repository, so sample-org/sample's history can't be read at v1.0.0, where a link names it\n"),
                (exitCode, output, error));
        }
        finally
        {
            Directory.Delete(folder, recursive: true);
        }
    }

    [Fact]
    public async Task DocumentsCheckOfAFolderInNoRepositoryNeverLooksWhereALinkOutOfItLeads()
    {
        Assert.SkipUnless(OperatingSystem.IsLinux(), "strace, which shows each place the check looks at, is Linux's.");
        string? strace = (Environment.GetEnvironmentVariable("PATH") ?? string.Empty).Split(Path.PathSeparator)
            .Select(folder => Path.Combine(folder, "strace"))
            .FirstOrDefault(File.Exists);

        // CI installs strace, so there a missing one fails the test rather than skipping it.
        Assert.SkipWhen(strace is null && Environment.GetEnvironmentVariable("CI") is null, "strace isn't installed.");
        if (strace is null)
        {
            Assert.Fail("CI runs the test, and strace isn't on the PATH.");
        }

        string outside = GitTestRepository.CreatePlainFolder();
        string root = GitTestRepository.CreatePlainFolder();

        try
        {
            File.WriteAllText(Path.Combine(outside, "README.md"), "# Outside\n");
            File.WriteAllText(Path.Combine(Directory.CreateDirectory(Path.Combine(outside, "folder")).FullName, "inner.md"), "# Inner\n");
            File.WriteAllText(Path.Combine(root, "README.md"), "# Sample\n\n[file](file.md) [folder](folder/inner.md) [guide](docs/guide.md)\n");
            File.WriteAllText(Path.Combine(Directory.CreateDirectory(Path.Combine(root, "docs")).FullName, "guide.md"), "# Guide\n");
            (string Link, string Target)[] links = [(Path.Combine(root, "file.md"), Path.Combine(outside, "README.md")), (Path.Combine(root, "folder"), Path.Combine(outside, "folder"))];
            File.CreateSymbolicLink(links[0].Link, links[0].Target);
            Directory.CreateSymbolicLink(links[1].Link, links[1].Target);
            string trace = Path.Combine(outside, "trace");

            (int exitCode, string output, string error) = await RunProgramAsync(
                ["documents", "check", "--root", root],
                new() { ["GIT_CEILING_DIRECTORIES"] = GitTestRepository.RepositoriesFolder },
                root,
                [strace, "--follow-forks", "-qq", "--string-limit=4096", "--trace=%file", "--output", trace]);

            Assert.Equal(
                (1, "README.md:3 links to file.md, and file.md doesn't exist\nREADME.md:3 links to folder/inner.md, and folder/inner.md doesn't exist\n2 documents, 3 links, 2 problems\n", ""),
                (exitCode, output, error));
            List<(string Line, string Call, string Place)> calls = ReadPlacesNamed(File.ReadAllLines(trace), root);

            // The check lists the root and docs, and reads both documents, so a record the test can't read fails it.
            string[] read = [root, Path.Combine(root, "docs"), Path.Combine(root, "README.md"), Path.Combine(root, "docs", "guide.md")];

            foreach (string place in read)
            {
                Assert.True(calls.Any(call => call.Place == place), $"strace's record holds no call of the check's that names {place}.");
            }

            List<string> looks = [.. calls.Where(call => links.Any(link => LooksWhereItLeads(call.Call, call.Place, link))).Select(call => call.Line)];
            Assert.True(looks.Count == 0, $"The check looked where a link leads:\n{string.Join('\n', looks)}");
        }
        finally
        {
            Directory.Delete(root, recursive: true);
            Directory.Delete(outside, recursive: true);
        }
    }

    // Each call in strace's record of a run of the program that names a place, made by the program itself rather than by a
    // program it started: its line, its call, and its place, read against the folder given, the program's working
    // directory, where it's relative. A call strace splits around another's is read whole, its flags included. A line
    // that isn't a call led by the process or thread that made it fails the test, and so does a resumed call that
    // didn't begin.
    private static List<(string Line, string Call, string Place)> ReadPlacesNamed(string[] trace, string workingDirectory)
    {
        List<(string Line, string Process, string Call)> lines = [];
        Dictionary<string, int> unfinished = [];

        foreach (string line in trace)
        {
            Match led = CallLed().Match(line);
            Assert.True(led.Success, $"strace's record holds a line that isn't a call led by its process: {line}");
            string process = led.Groups[1].Value;
            string call = led.Groups[2].Value;
            Match resumed = CallResumed().Match(call);

            if (resumed.Success)
            {
                Assert.True(unfinished.Remove(process, out int begun), $"strace's record resumes a call its process didn't begin: {line}");
                lines[begun] = (lines[begun].Line + "\n" + line, process, lines[begun].Call + resumed.Groups[1].Value);
            }
            else if (call.EndsWith(" <unfinished ...>", StringComparison.Ordinal))
            {
                unfinished[process] = lines.Count;
                lines.Add((line, process, call[..^" <unfinished ...>".Length]));
            }
            else
            {
                lines.Add((line, process, call));
            }
        }

        // The program's is the first process, and each other one that runs a program is a process the program started.
        Assert.True(lines.Count > 0, "strace's record is empty.");
        string program = lines[0].Process;
        HashSet<string> started = [.. lines.Where(line => line.Process != program && line.Call.StartsWith("execve(", StringComparison.Ordinal)).Select(line => line.Process)];
        List<(string Line, string Call, string Place)> calls = [];

        foreach ((string line, string process, string call) in lines)
        {
            // A call's place is its first string: getcwd gives its back, and an empty one names what a handle holds.
            Match named = PlaceNamed().Match(call);

            if (started.Contains(process) || call.StartsWith("getcwd(", StringComparison.Ordinal) || !named.Success || named.Groups[1].Length == 0)
            {
                continue;
            }

            string place = named.Groups[1].Value;
            calls.Add((line, call, Path.IsPathRooted(place) ? place : Path.Join(workingDirectory, place)));
        }

        return calls;
    }

    // Whether a call at a place looks where a link leads: it follows the link, names a place beneath it, or names the
    // link's target or a place beneath that.
    private static bool LooksWhereItLeads(string call, string place, (string Link, string Target) link)
    {
        bool follows = !call.StartsWith("readlink", StringComparison.Ordinal) && !call.StartsWith("lstat(", StringComparison.Ordinal) && !call.Contains("NOFOLLOW", StringComparison.Ordinal);

        return (place == link.Link && follows)
            || place.StartsWith(link.Link + "/", StringComparison.Ordinal)
            || place == link.Target
            || place.StartsWith(link.Target + "/", StringComparison.Ordinal);
    }

    // A line of strace's record: the process or thread that made the call, which strace pads, and the call.
    [GeneratedRegex("^([0-9]+) +(.*)$")]
    private static partial Regex CallLed();

    // The rest of a call strace split around another's, after the call's name.
    [GeneratedRegex("^<\\.\\.\\. [a-z0-9_]+ resumed>(.*)$")]
    private static partial Regex CallResumed();

    [GeneratedRegex("^[a-z0-9_]+\\([^\"]*\"((?:[^\"\\\\]|\\\\.)*)\"")]
    private static partial Regex PlaceNamed();

    // Runs the built program, as a session runs it, and waits for it to end, stopping it where the test is cancelled or the
    // program stalls.
    private static Task<(int ExitCode, string Output, string Error)> RunProgramAsync(params string[] arguments) => RunProgramAsync(arguments, []);

    // Makes a symbolic link, or skips the test where the process may not make one, as Windows allows only with a privilege
    // or in developer mode.
    private static void MakeSymbolicLinkOrSkip(string path, string target, bool folder)
    {
        try
        {
            _ = folder ? Directory.CreateSymbolicLink(path, target) : File.CreateSymbolicLink(path, target);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            Assert.Skip($"The process can't make a symbolic link: {exception.Message}");
        }
    }

    // Runs the built program as RunProgramAsync does, in the folder given, and under the program given with its arguments
    // where one is, as a tracer runs a program.
    private static async Task<(int ExitCode, string Output, string Error)> RunProgramAsync(string[] arguments, Dictionary<string, string> environment, string? workingDirectory = null, string[]? runner = null)
    {
        string program = Path.Combine(AppContext.BaseDirectory, OperatingSystem.IsWindows() ? "dev-workflows.exe" : "dev-workflows");
        Assert.True(File.Exists(program), $"The built program isn't at {program}.");

        ProcessStartInfo start = runner is null ? new(program, arguments) : new(runner[0], [.. runner[1..], program, .. arguments]);
        start.RedirectStandardOutput = true;
        start.RedirectStandardError = true;
        start.WorkingDirectory = workingDirectory ?? string.Empty;

        foreach ((string name, string value) in environment)
        {
            start.Environment[name] = value;
        }

        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{program} didn't start.");
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        Task<string> output = process.StandardOutput.ReadToEndAsync(cancellation);
        Task<string> error = process.StandardError.ReadToEndAsync(cancellation);

        try
        {
            await WaitForStepAsync($"dev-workflows {string.Join(' ', arguments)} to end", process, output, error, process.WaitForExitAsync);
        }
        catch (OperationCanceledException)
        {
            process.Kill(entireProcessTree: true);
            throw;
        }

        return (process.ExitCode, (await output).ReplaceLineEndings("\n"), (await error).ReplaceLineEndings("\n"));
    }

    // Waits on one step of a run of the program. Where the step outlasts the limit a step has, it ends the program and
    // fails the test, naming the step and giving what the program wrote.
    private static async Task WaitForStepAsync(string step, Process program, Task<string> output, Task<string> error, Func<CancellationToken, Task> wait)
    {
        CancellationToken cancellation = TestContext.Current.CancellationToken;
        using CancellationTokenSource limit = CancellationTokenSource.CreateLinkedTokenSource(cancellation);
        limit.CancelAfter(StepLimit);

        try
        {
            await wait(limit.Token);
        }
        catch (OperationCanceledException) when (limit.IsCancellationRequested && !cancellation.IsCancellationRequested)
        {
            if (!program.HasExited)
            {
                program.Kill(entireProcessTree: true);
            }

            Assert.Fail($"The test waited {StepLimit.TotalSeconds:0} s for {step}, and ended the program, which wrote: {await output}{await error}");
        }
    }
}
