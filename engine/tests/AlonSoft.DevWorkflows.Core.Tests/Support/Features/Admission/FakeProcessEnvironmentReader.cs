using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>The engine's environment and current folder, as the test sets them: no variable set, unless the test sets it.</summary>
internal sealed class FakeProcessEnvironmentReader : IProcessEnvironmentReader
{
    public Dictionary<string, string> Variables { get; } = new(StringComparer.Ordinal);

    public string CurrentFolder { get; set; } = "/example/work";

    public string? Read(string name) => Variables.GetValueOrDefault(name);

    public string ReadCurrentFolder() => CurrentFolder;
}
