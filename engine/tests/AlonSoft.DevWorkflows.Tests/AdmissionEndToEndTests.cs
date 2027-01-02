using AlonSoft.DevWorkflows.CommandLine;
using AlonSoft.DevWorkflows.Core;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Git;
using AlonSoft.DevWorkflows.Machine;
using AlonSoft.DevWorkflows.Storage;
using AlonSoft.DevWorkflows.Tests.Support;
using Microsoft.Extensions.DependencyInjection;

namespace AlonSoft.DevWorkflows.Tests;

// The program's own services, its store and its process runner, with the machine's load pinned idle and the heavy run
// the tests may run in hidden, so a run is admitted whatever the machine's load.
public sealed class AdmissionEndToEndTests : IDisposable
{
    private readonly TestFolder folder = new();

    public void Dispose() => folder.Dispose();

    [Fact]
    public async Task AdmissionRunAdmitsReservesRecordsAndReleasesTheRun()
    {
        string report = folder.Combine("gate.txt");
        ServiceCollection services = new();
        _ = services
            .AddDevWorkflowsCore()
            .AddDevWorkflowsGit()
            .AddDevWorkflowsMachine()
            .AddDevWorkflowsStorage(options => options.MachineStorePath = folder.Combine("machine.db"))
            .AddDevWorkflowsCommandLine()
            .AddSingleton<IMachineLoadReader, IdleMachineLoadReader>()
            .AddSingleton<IProcessEnvironmentReader, OutsideHeavyRun>();
        using ServiceProvider provider = services.BuildServiceProvider(new ServiceProviderOptions { ValidateOnBuild = true, ValidateScopes = true });
        IReservationStore reservations = provider.GetRequiredService<IReservationStore>();
        OperationKey key = new("example", "example.gate", "");
        using StringWriter output = new();
        using StringWriter error = new();

        Task<int> running = Task.Run(
            () => provider.GetRequiredService<ICommandLineRunner>().RunAsync(
                ["admission", "run", "--project", key.Project, "--operation", key.Operation, "--", TestProbe.Program, "gate", report],
                output,
                error,
                TestContext.Current.CancellationToken),
            TestContext.Current.CancellationToken);
        ReservationSnapshot held = await WaitForReservationAsync(reservations, running);
        await File.WriteAllTextAsync(report + ".go", "", TestContext.Current.CancellationToken);
        int exitCode = await running.WaitAsync(TimeSpan.FromMinutes(1), TestContext.Current.CancellationToken);

        Assert.Equal((0, "", ""), (exitCode, output.ToString(), error.ToString()));
        Assert.Equal((key, Environment.ProcessId), (held.Key, held.Holder.ProcessId));
        Assert.Equal("started", await File.ReadAllTextAsync(report, TestContext.Current.CancellationToken));
        Assert.Empty(ReadReservations(reservations));
        Assert.Single(provider.GetRequiredService<IDemandStore>().ReadLatestDemand(key, 5));
    }

    // The run's reservation, once the run holds one, which it does while the probe waits to be let go.
    private static async Task<ReservationSnapshot> WaitForReservationAsync(IReservationStore reservations, Task<int> running)
    {
        using CancellationTokenSource bounded = CancellationTokenSource.CreateLinkedTokenSource(TestContext.Current.CancellationToken);
        bounded.CancelAfter(TimeSpan.FromMinutes(1));
        while (true)
        {
            if (running.IsCompleted)
            {
                Assert.Fail($"The run ended with {await running} before it held a reservation.");
            }

            if (ReadReservations(reservations) is [ReservationSnapshot held])
            {
                return held;
            }

            await Task.Delay(TimeSpan.FromMilliseconds(50), bounded.Token);
        }
    }

    private static IReadOnlyList<ReservationSnapshot> ReadReservations(IReservationStore reservations)
    {
        using IReservationTransaction transaction = reservations.BeginWrite();
        return transaction.ReadReservations();
    }

    // A machine with eight processors and 64 GB, every one of them idle.
    private sealed class IdleMachineLoadReader : IMachineLoadReader
    {
        private long total;

        public MachineLoadSnapshot Read()
        {
            total += 100;
            return new MachineLoadSnapshot(total, total, 64L << 30, 64L << 30, 8);
        }

        public MachineCapacitySnapshot ReadCapacity() => new(8, 64L << 30);
    }

    private sealed class OutsideHeavyRun : IProcessEnvironmentReader
    {
        public string? Read(string name) => name == "DEV_WORKFLOWS_HEAVY_RUN" ? null : Environment.GetEnvironmentVariable(name);

        public string ReadCurrentFolder() => Environment.CurrentDirectory;
    }
}
