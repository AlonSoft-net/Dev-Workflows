using AlonSoft.DevWorkflows.Core.Infrastructure.MachineStore;
using AlonSoft.DevWorkflows.Storage.MachineStore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace AlonSoft.DevWorkflows.Storage;

/// <summary>Registers the storage's services.</summary>
public static class StorageServiceCollectionExtensions
{
    /// <summary>Registers the machine store, its demand and its reservations, in the services given.</summary>
    /// <param name="services">The services the program composes.</param>
    /// <param name="configure">Changes the storage's settings, or null to keep their defaults.</param>
    /// <returns>The services given.</returns>
    /// <exception cref="ArgumentException">The settings aren't valid, as the exception names.</exception>
    public static IServiceCollection AddDevWorkflowsStorage(this IServiceCollection services, Action<StorageOptions>? configure = null)
    {
        ArgumentNullException.ThrowIfNull(services);
        StorageOptions options = new();
        configure?.Invoke(options);

        IReadOnlyList<string> problems = StorageOptionsValidator.Validate(options);
        if (problems.Count > 0)
        {
            throw new ArgumentException(string.Join(" ", problems), nameof(configure));
        }

        services.AddSingleton(options);
        services.TryAddSingleton(TimeProvider.System);
        services.AddSingleton<IDemandStore, SqliteDemandStore>();
        services.AddSingleton<IReservationStore, SqliteReservationStore>();
        services.AddSingleton(provider => new MachineStoreDatabase(
            options.MachineStorePath, MachineStoreMigrations.All, provider.GetRequiredService<Core.Features.Versions.IEngineVersionReader>(),
            provider.GetRequiredService<TimeProvider>()));
        return services;
    }
}
