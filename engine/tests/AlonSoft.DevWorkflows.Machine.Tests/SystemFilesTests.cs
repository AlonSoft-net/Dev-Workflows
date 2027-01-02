using AlonSoft.DevWorkflows.Core.Infrastructure;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Machine.Tests;

public sealed class SystemFilesTests : IDisposable
{
    private readonly TestFolder folder = new();

    public void Dispose() => folder.Dispose();

    [Fact]
    public void AFileThatCantBeReadIsANamedFailure()
    {
        string path = folder.Combine("example");

        EngineFailureException failure = Assert.Throws<EngineFailureException>(() => SystemFiles.ReadLines(path));

        Assert.StartsWith($"{path} can't be read: ", failure.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void AFolderThatCantBeListedIsANamedFailure()
    {
        string path = folder.Combine("example");

        EngineFailureException failure = Assert.Throws<EngineFailureException>(() => SystemFiles.ListFolders(path));

        Assert.StartsWith($"{path} can't be listed: ", failure.Message, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData("")]
    [InlineData("-1")]
    [InlineData("12kB")]
    [InlineData("99999999999999999999")]
    public void AFieldThatIsntACountIsANamedFailure(string value)
    {
        EngineFailureException failure = Assert.Throws<EngineFailureException>(
            () => SystemFiles.ParseCount(value, "/proc/example", $"example {value}"));

        Assert.Equal($"/proc/example gives '{value}' where a count belongs, in 'example {value}'.", failure.Message);
    }

    [Fact]
    public void AFieldThatIsACountReadsAsIt() =>
        Assert.Equal(1234, SystemFiles.ParseCount("1234", "/proc/example", "example 1234"));
}
