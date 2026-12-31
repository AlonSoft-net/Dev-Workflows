using AlonSoft.DevWorkflows.Core.Features.Versions;
using Microsoft.Extensions.DependencyInjection;

namespace AlonSoft.DevWorkflows.Core;

/// <summary>Registers the engine's services.</summary>
public static class CoreServiceCollectionExtensions
{
    /// <summary>Registers the engine's operations in the services given.</summary>
    /// <param name="services">The services the program composes.</param>
    /// <returns>The services given.</returns>
    public static IServiceCollection AddDevWorkflowsCore(this IServiceCollection services)
    {
        ArgumentNullException.ThrowIfNull(services);
        services.AddSingleton<IEngineVersionReader, EngineVersionReader>();
        return services;
    }
}
