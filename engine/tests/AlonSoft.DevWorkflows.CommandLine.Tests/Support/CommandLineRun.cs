using AlonSoft.DevWorkflows.Core.Features.Versions;
using Microsoft.Extensions.DependencyInjection;

namespace AlonSoft.DevWorkflows.CommandLine.Tests.Support;

/// <summary>A command line's run on the composed command line, with the engine's version fixed, and what it wrote.</summary>
internal sealed record CommandLineRun(int ExitCode, string Output, string Error)
{
    public static CommandLineRun Run(string version, params string[] arguments)
    {
        ServiceCollection services = new();
        services.AddSingleton<IEngineVersionReader>(new FixedEngineVersionReader(version));
        services.AddDevWorkflowsCommandLine();

        using ServiceProvider provider = services.BuildServiceProvider(new ServiceProviderOptions { ValidateOnBuild = true });
        using StringWriter output = new();
        using StringWriter error = new();
        int exitCode = provider.GetRequiredService<ICommandLineRunner>().Run(arguments, output, error);

        return new CommandLineRun(exitCode, output.ToString().ReplaceLineEndings("\n"), error.ToString().ReplaceLineEndings("\n"));
    }
}
