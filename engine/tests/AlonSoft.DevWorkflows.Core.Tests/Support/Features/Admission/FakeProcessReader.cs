using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Tests.Support.Features.Admission;

/// <summary>A process table the test sets: the engine's own process, and the processes running beside it.</summary>
internal sealed class FakeProcessReader(ProcessIdentity current) : IProcessReader
{
    private readonly Lock changing = new();

    public HashSet<ProcessIdentity> Running { get; } = [current];

    public ProcessIdentity Current { get; set; } = current;

    public ProcessIdentity ReadCurrent() => Current;

    public bool IsRunning(ProcessIdentity process)
    {
        lock (changing)
        {
            return Running.Contains(process);
        }
    }
}
