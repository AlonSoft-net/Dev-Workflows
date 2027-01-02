using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Features.Documents;
using AlonSoft.DevWorkflows.Core.Features.Operations;
using AlonSoft.DevWorkflows.Core.Features.Versions;
using Microsoft.Extensions.DependencyInjection;

namespace AlonSoft.DevWorkflows.Core;

/// <summary>Registers the engine's services.</summary>
public static class CoreServiceCollectionExtensions
{
    /// <summary>Registers the engine's operations in the services given.</summary>
    /// <param name="services">The services the program composes.</param>
    /// <returns>The services given.</returns>
    /// <remarks>The operations read the repository through an <c>IRepositorySource</c> an adapter registers.</remarks>
    public static IServiceCollection AddDevWorkflowsCore(this IServiceCollection services)
    {
        ArgumentNullException.ThrowIfNull(services);
        services.AddSingleton<IEngineVersionReader, EngineVersionReader>();
        services.AddSingleton<IOperation<DocumentsCheckInput, DocumentsCheckResult>, DocumentsCheckOperation>();
        services.AddAdmission();
        return services;
    }
}
