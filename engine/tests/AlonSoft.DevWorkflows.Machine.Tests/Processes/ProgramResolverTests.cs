using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Processes;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Machine.Tests.Processes;

public sealed class ProgramResolverTests : IDisposable
{
    private static readonly bool Windows = OperatingSystem.IsWindows();
    private static readonly char PathSeparator = Windows ? ';' : ':';

    // Windows' file names ignore case, and a name found with an extension PATHEXT gives takes that extension's case.
    private static readonly StringComparer FileNames = Windows ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal;

    private readonly TestFolder folder = new();

    public void Dispose() => folder.Dispose();

    [Fact]
    public void ABareNameIsFoundOnThePathAloneNeverInTheCurrentFolder()
    {
        string name = $"example-{Guid.NewGuid():N}";
        string planted = Path.Combine(Environment.CurrentDirectory, name + (Windows ? ".exe" : ""));
        string onPath = Directory.CreateDirectory(folder.Combine("bin")).FullName;
        string path = string.Join(PathSeparator, ".", onPath);

        try
        {
            WriteProgram(planted);

            ProgramNotFoundException refusal = Assert.Throws<ProgramNotFoundException>(() => ProgramResolver.Resolve(name, path, null, Windows));
            Assert.StartsWith($"The run's program, {name}, is on none of the PATH's full folders", refusal.Message, StringComparison.Ordinal);

            string expected = Path.Combine(onPath, name + (Windows ? ".exe" : ""));
            WriteProgram(expected);
            Assert.Equal(expected, ProgramResolver.Resolve(name, path, null, Windows), FileNames);
        }
        finally
        {
            File.Delete(planted);
        }
    }

    [Fact]
    public void AQuotedPathFolderIsTheFolderInTheQuotes()
    {
        Assert.SkipUnless(Windows, "Only Windows reads a PATH folder in quotes.");
        string onPath = Directory.CreateDirectory(folder.Combine("with space")).FullName;
        string program = Path.Combine(onPath, "example.exe");
        WriteProgram(program);

        Assert.Equal(program, ProgramResolver.Resolve("example", $"\"{onPath}\"", null, Windows), FileNames);
    }

    // The process gets the launch's PATH, so its program is found on that PATH, whatever the engine's.
    [Fact]
    public void ALaunchThatSetsThePathFindsItsProgramOnIt()
    {
        string onPath = Directory.CreateDirectory(folder.Combine("bin")).FullName;
        string name = $"example-{Guid.NewGuid():N}";
        string program = Path.Combine(onPath, name + (Windows ? ".exe" : ""));
        WriteProgram(program);
        Dictionary<string, string> environment = new() { [Windows ? "Path" : "PATH"] = onPath };

        Assert.Equal(program, ProgramResolver.Resolve(new ProcessLaunch(name, []) { Environment = environment }), FileNames);
        Assert.Throws<ProgramNotFoundException>(() => ProgramResolver.Resolve(new ProcessLaunch(name, [])));
    }

    [Fact]
    public void ALaunchThatSetsPathExtensionsFindsItsProgramWithThem()
    {
        Assert.SkipUnless(Windows, "PATHEXT is Windows' alone.");
        string onPath = Directory.CreateDirectory(folder.Combine("bin")).FullName;
        string program = Path.Combine(onPath, "example.example");
        WriteProgram(program);
        Dictionary<string, string> environment = new() { ["PATH"] = onPath, ["PathExt"] = ".EXAMPLE" };

        Assert.Equal(program, ProgramResolver.Resolve(new ProcessLaunch("example", []) { Environment = environment }), FileNames);
    }

    [Fact]
    public void ANameWithAFolderIsTakenAsItsPath()
    {
        string program = folder.Combine(Windows ? "example.exe" : "example");
        WriteProgram(program);

        Assert.Equal(program, ProgramResolver.Resolve(program, "", null, Windows));
        Assert.Throws<ProgramNotFoundException>(() => ProgramResolver.Resolve(folder.Combine("missing"), "", null, Windows));
    }

    [Fact]
    public void EachPathExtensionIsTriedInItsOrderWhereTheNameHasNone()
    {
        Assert.SkipUnless(Windows, "PATHEXT is Windows' alone.");
        WriteProgram(folder.Combine("example.cmd"));
        WriteProgram(folder.Combine("example.exe"));

        Assert.Equal(folder.Combine("example.exe"), ProgramResolver.Resolve("example", folder.Path, ".EXE;.CMD", Windows), FileNames);
        Assert.Equal(folder.Combine("example.cmd"), ProgramResolver.Resolve("example", folder.Path, ".CMD;.EXE", Windows), FileNames);
        Assert.Equal(folder.Combine("example.cmd"), ProgramResolver.Resolve("example.cmd", folder.Path, ".EXE;.CMD", Windows), FileNames);
        Assert.Equal(folder.Combine("example.cmd"), ProgramResolver.Resolve("example", folder.Path, ".CMD", Windows), FileNames);
    }

    [Fact]
    public void AFileNoOneMayRunIsNoProgram()
    {
        Assert.SkipWhen(Windows, "Windows has no execute bit.");
        string first = Directory.CreateDirectory(folder.Combine("first")).FullName;
        string second = Directory.CreateDirectory(folder.Combine("second")).FullName;
        File.WriteAllText(Path.Combine(first, "example"), "");
        Assert.SkipUnless(
            TestFileMode.TrySet(Path.Combine(first, "example"), UnixFileMode.UserRead | UnixFileMode.UserWrite), "The file system keeps no mode bits.");
        WriteProgram(Path.Combine(second, "example"));

        Assert.Equal(Path.Combine(second, "example"), ProgramResolver.Resolve("example", string.Join(PathSeparator, first, second), null, Windows));
        _ = Assert.Throws<ProgramNotRunnableException>(() => ProgramResolver.Resolve("example", first, null, Windows));
    }

    private static void WriteProgram(string path)
    {
        File.WriteAllText(path, "");
        if (!OperatingSystem.IsWindows())
        {
            File.SetUnixFileMode(path, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        }
    }
}
