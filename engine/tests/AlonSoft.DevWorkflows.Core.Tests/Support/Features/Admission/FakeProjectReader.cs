using AlonSoft.DevWorkflows.Core.Infrastructure.Projects;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>Reads every folder as part of the one project the test names, and keeps the folders it was asked about.</summary>
internal sealed class FakeProjectReader(string project) : IProjectReader
{
    public List<string> Read { get; } = [];

    public string ReadProject(string folder)
    {
        Read.Add(folder);
        return project;
    }
}
