using AlonSoft.DevWorkflows.Contracts.Versions;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Features.Versions;
using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Machine.Processes;
using AlonSoft.DevWorkflows.Storage.MachineStore;

namespace AlonSoft.DevWorkflows.Tests.Probe;

/// <summary>
/// An engine's admission against the machine store given, with its real processes and an idle machine of 8 processors
/// and 64 GB pinned as its load: it decides once on the word "go" from its input, writes whether it was admitted, and
/// holds what it reserved until its input ends, releasing nothing, as a run that crashed.
/// </summary>
internal static class Admission
{
    public static async Task<int> RunAsync(string database, OperationKey key)
    {
        MachineStoreDatabase store = new(database, MachineStoreMigrations.All, new ProbeVersionReader(), TimeProvider.System);
        Admitter admitter = new(
            new IdleMachineLoadReader(), new ProcessReader(), new SqliteReservationStore(store),
            new OperationDemandReader(new SqliteDemandStore(store)), TimeProvider.System);

        if (await Console.In.ReadLineAsync() != "go")
        {
            return 2;
        }

        AdmissionDecision decision = await admitter.TryAdmitAsync(key, CancellationToken.None);
        await Console.Out.WriteLineAsync(decision.Admitted ? "admitted" : "refused");
        await Console.Out.FlushAsync();
        _ = await Console.In.ReadToEndAsync();
        return 0;
    }

    private sealed class ProbeVersionReader : IEngineVersionReader
    {
        public EngineVersionResult Read() => new("0.0.0-probe");
    }

    private sealed class IdleMachineLoadReader : IMachineLoadReader
    {
        private long total;

        public MachineLoadSnapshot Read()
        {
            total += 100;
            return new MachineLoadSnapshot(total, total, 64L << 30, 64L << 30, 8);
        }
    }
}
