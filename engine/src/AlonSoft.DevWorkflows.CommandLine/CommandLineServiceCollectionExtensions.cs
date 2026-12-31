using Microsoft.Extensions.DependencyInjection;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>Registers the command line's services.</summary>
public static class CommandLineServiceCollectionExtensions
{
    /// <summary>Registers the command line in the services given.</summary>
    /// <param name="services">The services the program composes.</param>
    /// <returns>The services given.</returns>
    public static IServiceCollection AddDevWorkflowsCommandLine(this IServiceCollection services)
    {
        ArgumentNullException.ThrowIfNull(services);
        services.AddSingleton<ICommandLineRunner, CommandLineRunner>();
        return services;
    }
}
