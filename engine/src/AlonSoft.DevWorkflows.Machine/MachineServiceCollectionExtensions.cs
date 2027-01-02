using AlonSoft.DevWorkflows.Core.Infrastructure.Machine;
using AlonSoft.DevWorkflows.Core.Infrastructure.Processes;
using AlonSoft.DevWorkflows.Core.Infrastructure.Projects;
using AlonSoft.DevWorkflows.Machine.Load;
using AlonSoft.DevWorkflows.Machine.Projects;
using AlonSoft.DevWorkflows.Machine.Processes;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace AlonSoft.DevWorkflows.Machine;

/// <summary>Registers the machine's services.</summary>
public static class MachineServiceCollectionExtensions
{
    /// <summary>
    /// Registers the machine as a runner, with its clock, its processes, the routes of the signals the engine receives to its
    /// runs, and its load, in the services given.
    /// </summary>
    /// <param name="services">The services the program composes.</param>
    /// <returns>The services given.</returns>
    public static IServiceCollection AddDevWorkflowsMachine(this IServiceCollection services)
    {
        ArgumentNullException.ThrowIfNull(services);
        services.TryAddSingleton(TimeProvider.System);
        services.AddSingleton<ForegroundRunSignals>();
        services.AddSingleton<IProcessRunner, ProcessRunner>();
        services.AddSingleton<IProcessReader, ProcessReader>();
        services.AddSingleton<IProcessEnvironmentReader, ProcessEnvironmentReader>();
        services.AddSingleton<IProjectReader, ProjectReader>();
        services.AddSingleton<IMachineLoadReader, MachineLoadReader>();
        return services;
    }
}
