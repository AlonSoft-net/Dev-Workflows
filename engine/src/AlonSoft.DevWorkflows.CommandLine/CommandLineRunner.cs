using System.CommandLine;
using AlonSoft.DevWorkflows.Contracts.Documents;
using AlonSoft.DevWorkflows.Core.Features.Admission;
using AlonSoft.DevWorkflows.Core.Features.Operations;
using AlonSoft.DevWorkflows.Core.Features.Versions;

namespace AlonSoft.DevWorkflows.CommandLine;

/// <summary>
/// Runs the command a command line gives, on the program's root command, and exits as <see cref="ExitCodes"/> sets out:
/// a command line it can't read is refused, its errors and usage written to the error output, an exception the command
/// didn't expect is the engine's failure, and a cancel of the run's own token is an interruption. The caller's token is
/// the run's only one: the process's signals reach the run through it, not through a handler of the command line's own.
/// </summary>
internal sealed class CommandLineRunner(
    IEngineVersionReader versionReader,
    IOperation<DocumentsCheckInput, DocumentsCheckResult> documentsCheck,
    IAdmissionRunner admissionRunner) : ICommandLineRunner
{
    /// <summary>The exit code of a command the engine couldn't carry out, apart from any code a run it starts exits with.</summary>
    public const int EngineFailure = 125;

    /// <inheritdoc />
    public async Task<int> RunAsync(IReadOnlyList<string> arguments, TextWriter output, TextWriter error, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(arguments);
        ArgumentNullException.ThrowIfNull(output);
        ArgumentNullException.ThrowIfNull(error);

        RootCommand root = ProgramCommand.Create(versionReader, documentsCheck, admissionRunner);
        ParseResult parsed = root.Parse(arguments);

        if (parsed.Errors.Count > 0)
        {
            // The errors and the usage both go to the error output, so the output holds a contract or nothing.
            _ = await parsed.InvokeAsync(new InvocationConfiguration { Output = error, Error = error, ProcessTerminationTimeout = null }, cancellationToken).ConfigureAwait(false);
            return AdmissionCommand.ReadUnreadableExitCode(parsed) ?? ExitCodes.Refused;
        }

        try
        {
            return await parsed.InvokeAsync(
                new InvocationConfiguration { Output = output, Error = error, EnableDefaultExceptionHandler = false, ProcessTerminationTimeout = null },
                cancellationToken).ConfigureAwait(false);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            await error.WriteLineAsync("The run was cancelled.").ConfigureAwait(false);
            return ExitCodes.Cancelled;
        }
        catch (Exception failure) when (failure is InvalidOperationException or PlatformNotSupportedException)
        {
            // A failure the engine reports names what failed, so it's said as it is, with no stack trace.
            await error.WriteLineAsync(failure.Message).ConfigureAwait(false);
            return EngineFailure;
        }
#pragma warning disable CA1031 // The program's last handler reports every exception a command didn't expect as the engine's failure.
        catch (Exception exception)
#pragma warning restore CA1031
        {
            await error.WriteLineAsync($"The engine failed: {exception}").ConfigureAwait(false);
            return ExitCodes.Failed;
        }
    }
}
