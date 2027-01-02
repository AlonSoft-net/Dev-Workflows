using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Core.Infrastructure.Projects;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>
/// Runs a command line under admission, its reservation held by the engine's process while the run runs, and its
/// processes marked as nested in it, so a run they start under admission, or a <c>1.x</c> heavy run, starts at once.
/// Its program is found, and refused where the runner can tell before any process starts that it won't run, before the
/// run asks for room, so such a run never waits for it. Only a file whose format the system alone finds it can't run
/// waits, and fails once it's admitted.
/// </summary>
internal sealed class AdmissionRunner(
    Admitter admitter,
    OperationRunRecorder recorder,
    IProcessRunner runner,
    IReservationStore reservations,
    IProjectReader projectReader,
    IProcessEnvironmentReader environment)
    : IAdmissionRunner
{
    /// <inheritdoc />
    public async Task<int> RunAsync(AdmissionRunRequest request, Action<string> say, CancellationToken cancellation)
    {
        ArgumentNullException.ThrowIfNull(request);
        ArgumentNullException.ThrowIfNull(say);

        OperationKey key = new(
            request.Project ?? projectReader.ReadProject(environment.ReadCurrentFolder()), request.Operation, request.Configuration);
        ProcessLaunch launch = request.Launch;
        _ = runner.FindProgram(launch);

        AdmissionDecision decision = await admitter.AdmitAsync(key, say, cancellation).ConfigureAwait(false);
        Dictionary<string, string> marked = new(launch.Environment) { [Admitter.NestingMark] = "1" };
        try
        {
            return (await recorder.RunAsync(key, launch with { Environment = marked }, say, cancellation).ConfigureAwait(false)).ExitCode;
        }
        finally
        {
            // A run that ends however the engine's process doesn't, as a crash, is released by the next admission, and so
            // is one whose release fails, once this process ends: the run's own result stands.
            if (decision.ReservationId is long reservationId)
            {
                try
                {
                    reservations.Release(reservationId);
                }
                catch (InvalidOperationException failure)
                {
                    say($"The run's room couldn't be released, so the next admission releases it once this process ends: {failure.Message}");
                }
            }
        }
    }
}
