using AlonSoft.DevWorkflows.Core.Infrastructure.Projects;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;
using Microsoft.Extensions.DependencyInjection;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>Registers git's adapter.</summary>
public static class GitServiceCollectionExtensions
{
    /// <summary>Registers the repository source that reads a repository through git, and the reader of the project a folder is in.</summary>
    /// <param name="services">The services the program composes.</param>
    /// <returns>The services given.</returns>
    public static IServiceCollection AddDevWorkflowsGit(this IServiceCollection services)
    {
        ArgumentNullException.ThrowIfNull(services);
        services.AddSingleton<IRepositorySource, GitRepositorySource>();
        services.AddSingleton<IProjectReader, ProjectReader>();
        return services;
    }
}
