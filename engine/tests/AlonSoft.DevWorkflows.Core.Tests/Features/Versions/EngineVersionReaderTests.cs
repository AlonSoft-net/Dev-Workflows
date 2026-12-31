using AlonSoft.DevWorkflows.Core.Features.Versions;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Versions;

public sealed class EngineVersionReaderTests
{
    [Fact]
    public void ReadsTheVersionTheRepositoryGives()
    {
        Assert.Equal(TestRepository.Version, new EngineVersionReader().Read().Version);
    }
}
