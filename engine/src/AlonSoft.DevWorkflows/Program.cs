using AlonSoft.DevWorkflows.CommandLine;
using AlonSoft.DevWorkflows.Core;
using AlonSoft.DevWorkflows.Git;
using Microsoft.Extensions.DependencyInjection;

ServiceCollection services = new();
services.AddDevWorkflowsCore().AddDevWorkflowsGit().AddDevWorkflowsCommandLine();

using ServiceProvider provider = services.BuildServiceProvider(
    new ServiceProviderOptions { ValidateOnBuild = true, ValidateScopes = true });

// The command line cancels an action's token as the process is asked to end.
return await provider.GetRequiredService<ICommandLineRunner>().RunAsync(args, Console.Out, Console.Error, CancellationToken.None);
