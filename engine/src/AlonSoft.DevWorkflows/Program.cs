using AlonSoft.DevWorkflows.CommandLine;
using AlonSoft.DevWorkflows.Core;
using Microsoft.Extensions.DependencyInjection;

ServiceCollection services = new();
services.AddDevWorkflowsCore().AddDevWorkflowsCommandLine();

using ServiceProvider provider = services.BuildServiceProvider(
    new ServiceProviderOptions { ValidateOnBuild = true, ValidateScopes = true });
return provider.GetRequiredService<ICommandLineRunner>().Run(args, Console.Out, Console.Error);
