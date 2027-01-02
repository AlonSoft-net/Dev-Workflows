using Microsoft.Extensions.DependencyInjection;

namespace AlonSoft.DevWorkflows.Core.Features.Admission;

/// <summary>Registers admission's services.</summary>
internal static class AdmissionServiceCollectionExtensions
{
    public static IServiceCollection AddAdmission(this IServiceCollection services)
    {
        services.AddSingleton<OperationDemandReader>();
        services.AddSingleton<OperationRunRecorder>();
        services.AddSingleton<Admitter>();
        services.AddSingleton<IAdmissionRunner, AdmissionRunner>();
        return services;
    }
}
