using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Features.Operations;
using AlonSoft.DevWorkflows.Core.Features.Versions;
using Microsoft.Extensions.DependencyInjection;

namespace AlonSoft.DevWorkflows.CommandLine.Tests.Support;

/// <summary>
/// A command line's run on the composed command line, with the engine's version fixed, the documents check's result
/// given and admission recorded, and what it wrote.
/// </summary>
internal sealed record CommandLineRun(int ExitCode, string Output, string Error)
{
    public static CommandLineRun Run(string version, params string[] arguments) => Run(version, new RecordingAdmissionRunner(), arguments);

    public static CommandLineRun Run(string version, IAdmissionRunner admissionRunner, params string[] arguments) =>
        RunAsync(version, new RecordedDocumentsCheck(), admissionRunner, CancellationToken.None, arguments).GetAwaiter().GetResult();

    public static Task<CommandLineRun> RunAsync(string version, IOperation<DocumentsCheckInput, DocumentsCheckResult> documentsCheck, params string[] arguments) =>
        RunAsync(version, documentsCheck, CancellationToken.None, arguments);

    public static Task<CommandLineRun> RunAsync(
        string version,
        IOperation<DocumentsCheckInput, DocumentsCheckResult> documentsCheck,
        CancellationToken cancellationToken,
        params string[] arguments) =>
        RunAsync(version, documentsCheck, new RecordingAdmissionRunner(), cancellationToken, arguments);

    public static async Task<CommandLineRun> RunAsync(
        string version,
        IOperation<DocumentsCheckInput, DocumentsCheckResult> documentsCheck,
        IAdmissionRunner admissionRunner,
        CancellationToken cancellationToken,
        params string[] arguments)
    {
        ServiceCollection services = new();
        services.AddSingleton<IEngineVersionReader>(new FixedEngineVersionReader(version));
        services.AddSingleton<IOperation<DocumentsCheckInput, DocumentsCheckResult>>(documentsCheck);
        services.AddSingleton(admissionRunner);
        services.AddDevWorkflowsCommandLine();

        await using ServiceProvider provider = services.BuildServiceProvider(new ServiceProviderOptions { ValidateOnBuild = true });
        using StringWriter output = new();
        using StringWriter error = new();
        int exitCode = await provider.GetRequiredService<ICommandLineRunner>().RunAsync(arguments, output, error, cancellationToken);

        return new CommandLineRun(exitCode, output.ToString().ReplaceLineEndings("\n"), error.ToString().ReplaceLineEndings("\n"));
    }
}
