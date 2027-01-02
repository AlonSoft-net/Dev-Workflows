using AlonSoft.DevWorkflows.Core.Features.Admission;

namespace AlonSoft.DevWorkflows.CommandLine.Tests.Support;

/// <summary>
/// Keeps each run it's asked for, says the line it's given, and answers with the exit code it's given, or fails with
/// the failure it's given.
/// </summary>
internal sealed class RecordingAdmissionRunner(int exitCode = 0, string? line = null, Exception? failure = null) : IAdmissionRunner
{
    public List<AdmissionRunRequest> Runs { get; } = [];

    public Task<int> RunAsync(AdmissionRunRequest request, Action<string> say, CancellationToken cancellation)
    {
        Runs.Add(request);
        if (line is not null)
        {
            say(line);
        }

        return failure is null ? Task.FromResult(exitCode) : Task.FromException<int>(failure);
    }
}
