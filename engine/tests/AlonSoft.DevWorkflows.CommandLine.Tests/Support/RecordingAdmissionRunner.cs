using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.CommandLine.Tests.Support;

/// <summary>Keeps each run it's asked for, says the line it's given, and answers with the exit code it's given.</summary>
internal sealed class RecordingAdmissionRunner(int exitCode = 0, string? line = null) : IAdmissionRunner
{
    public List<(OperationKey Key, ProcessLaunch Launch)> Runs { get; } = [];

    public Task<int> RunAsync(OperationKey key, ProcessLaunch launch, Action<string> say, CancellationToken cancellation)
    {
        Runs.Add((key, launch));
        if (line is not null)
        {
            say(line);
        }

        return Task.FromResult(exitCode);
    }
}
