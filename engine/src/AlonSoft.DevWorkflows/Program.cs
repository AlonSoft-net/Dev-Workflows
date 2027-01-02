using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.CommandLine;
using AlonSoft.DevWorkflows.Core;
using AlonSoft.DevWorkflows.Git;
using AlonSoft.DevWorkflows.Machine;
using AlonSoft.DevWorkflows.Machine.Processes;
using AlonSoft.DevWorkflows.Storage;
using Microsoft.Extensions.DependencyInjection;

ServiceCollection services = new();
services.AddDevWorkflowsCore().AddDevWorkflowsGit().AddDevWorkflowsMachine().AddDevWorkflowsStorage().AddDevWorkflowsCommandLine();

using ServiceProvider provider = services.BuildServiceProvider(
    new ServiceProviderOptions { ValidateOnBuild = true, ValidateScopes = true });

// The process being asked to end, by an interrupt or a termination, gives the request to the run in its foreground, as
// a shell gives it to its job: the engine waits for the run, and a second request ends it. With no run in the foreground,
// the request cancels the command, which exits with 130 once its action has stopped what it started, and a second
// request ends the process at once.
ForegroundRunSignals foreground = provider.GetRequiredService<ForegroundRunSignals>();
using CancellationTokenSource run = new();
using PosixSignalRegistration interrupt = PosixSignalRegistration.Create(PosixSignal.SIGINT, Cancel);
using PosixSignalRegistration termination = PosixSignalRegistration.Create(PosixSignal.SIGTERM, Cancel);
return await provider.GetRequiredService<ICommandLineRunner>().RunAsync(args, Console.Out, Console.Error, run.Token);

void Cancel(PosixSignalContext context)
{
    if (foreground.TryDeliver(context.Signal))
    {
        context.Cancel = true;
        return;
    }

    context.Cancel = !run.IsCancellationRequested;
    run.Cancel();
}
