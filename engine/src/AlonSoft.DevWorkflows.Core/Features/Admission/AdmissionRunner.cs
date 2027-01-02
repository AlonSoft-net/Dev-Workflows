using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>Runs a command line under admission, its reservation held by the engine's process while the run runs.</summary>
internal sealed class AdmissionRunner(Admitter admitter, OperationRunRecorder recorder, IReservationStore reservations) : IAdmissionRunner
{
    /// <inheritdoc />
    public async Task<int> RunAsync(OperationKey key, ProcessLaunch launch, Action<string> say, CancellationToken cancellation)
    {
        AdmissionDecision decision = await admitter.AdmitAsync(key, say, cancellation).ConfigureAwait(false);
        try
        {
            return (await recorder.RunAsync(key, launch, cancellation).ConfigureAwait(false)).ExitCode;
        }
        finally
        {
            // A run that ends however the engine's process doesn't, as a crash, is released by the next admission.
            if (decision.ReservationId is long reservationId)
            {
                reservations.Release(reservationId);
            }
        }
    }
}
