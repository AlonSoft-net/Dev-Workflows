using AlonSoft.DevWorkflows.CommandLine;
using AlonSoft.DevWorkflows.Core;
using AlonSoft.DevWorkflows.Git;
using Microsoft.Extensions.DependencyInjection;

ServiceCollection services = new();
services.AddDevWorkflowsCore().AddDevWorkflowsGit().AddDevWorkflowsCommandLine();

using ServiceProvider provider = services.BuildServiceProvider(
    new ServiceProviderOptions { ValidateOnBuild = true, ValidateScopes = true });
using CancellationTokenSource cancellation = new();
Console.CancelKeyPress += (_, pressed) =>
{
    pressed.Cancel = true;
    cancellation.Cancel();
};
return await provider.GetRequiredService<ICommandLineRunner>().RunAsync(args, Console.Out, Console.Error, cancellation.Token);
