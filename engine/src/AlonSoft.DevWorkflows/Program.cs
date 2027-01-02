using System.Runtime.InteropServices;
using AlonSoft.DevWorkflows.CommandLine;
using AlonSoft.DevWorkflows.Core;
using AlonSoft.DevWorkflows.Git;
using AlonSoft.DevWorkflows.Machine;
using AlonSoft.DevWorkflows.Storage;
using Microsoft.Extensions.DependencyInjection;

ServiceCollection services = new();
services.AddDevWorkflowsCore().AddDevWorkflowsGit().AddDevWorkflowsMachine().AddDevWorkflowsStorage().AddDevWorkflowsCommandLine();

using ServiceProvider provider = services.BuildServiceProvider(
    new ServiceProviderOptions { ValidateOnBuild = true, ValidateScopes = true });

// The process being asked to end, by an interrupt or a termination, cancels the run, which exits with 130 once its
// action has stopped what it started. A second request ends the process at once.
using CancellationTokenSource run = new();
using PosixSignalRegistration interrupt = PosixSignalRegistration.Create(PosixSignal.SIGINT, Cancel);
using PosixSignalRegistration termination = PosixSignalRegistration.Create(PosixSignal.SIGTERM, Cancel);
return await provider.GetRequiredService<ICommandLineRunner>().RunAsync(args, Console.Out, Console.Error, run.Token);

void Cancel(PosixSignalContext context)
{
    context.Cancel = !run.IsCancellationRequested;
    run.Cancel();
}
