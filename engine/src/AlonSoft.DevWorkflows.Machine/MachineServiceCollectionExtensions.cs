using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Machine.Processes;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace AlonSoft.DevWorkflows.Machine;

/// <summary>Registers the machine's services.</summary>
public static class MachineServiceCollectionExtensions
{
    /// <summary>Registers the machine as a runner, with its clock, in the services given.</summary>
    /// <param name="services">The services the program composes.</param>
    /// <returns>The services given.</returns>
    public static IServiceCollection AddDevWorkflowsMachine(this IServiceCollection services)
    {
        ArgumentNullException.ThrowIfNull(services);
        services.TryAddSingleton(TimeProvider.System);
        services.AddSingleton<IProcessRunner, ProcessRunner>();
        return services;
    }
}
