using System.ComponentModel;
using System.Diagnostics;
using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>
/// Runs git in a folder's repository, whatever repository, objects, namespace or settings the caller's environment
/// names for git, with its messages in English and each path written as it is.
/// </summary>
internal static class GitProcess
{
    // The variables that point git at a repository, objects or a namespace other than the folder's, or give it settings
    // the repository's configuration doesn't hold.
    private static readonly string[] RepositoryVariables =
    [
        "GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT",
    ];

    /// <summary>Creates what starts git in a folder with the arguments given, its streams redirected.</summary>
    /// <param name="folder">The folder git runs in.</param>
    /// <param name="arguments">The arguments after the folder and the settings.</param>
    /// <param name="redirectInput">Whether the caller writes git's input.</param>
    /// <returns>What starts it.</returns>
    public static ProcessStartInfo CreateStart(string folder, IEnumerable<string> arguments, bool redirectInput = false)
    {
        ProcessStartInfo start = new("git")
        {
            WorkingDirectory = folder,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            RedirectStandardInput = redirectInput,
            UseShellExecute = false,
            StandardErrorEncoding = Encoding.UTF8,
        };
        start.ArgumentList.Add("-C");
        start.ArgumentList.Add(folder);
        start.ArgumentList.Add("-c");
        start.ArgumentList.Add("core.quotePath=false");

        foreach (string argument in arguments)
        {
            start.ArgumentList.Add(argument);
        }

        foreach (string variable in RepositoryVariables)
        {
            start.Environment.Remove(variable);
        }

        start.Environment["LC_ALL"] = "C";
        start.Environment["GIT_TERMINAL_PROMPT"] = "0";
        return start;
    }

    /// <summary>Starts git in a folder with the arguments given, its streams redirected.</summary>
    /// <param name="folder">The folder git runs in.</param>
    /// <param name="arguments">The arguments after the folder and the settings.</param>
    /// <param name="redirectInput">Whether the caller writes git's input.</param>
    /// <returns>The process.</returns>
    /// <exception cref="RepositoryReadException">Git didn't start.</exception>
    public static Process Start(string folder, IEnumerable<string> arguments, bool redirectInput = false)
    {
        try
        {
            return Process.Start(CreateStart(folder, arguments, redirectInput))
                ?? throw new RepositoryReadException(RepositoryReadFailure.ReaderUnavailable, $"git didn't start in {folder}.");
        }
        catch (Win32Exception exception)
        {
            throw new RepositoryReadException(
                RepositoryReadFailure.ReaderUnavailable, $"git didn't start in {folder}, where it reads the repository: {exception.Message}", exception);
        }
    }

    /// <summary>The most characters of git's error output a message quotes.</summary>
    public const int QuotedLength = 2000;

    /// <summary>
    /// Quotes git's error output in a message: its whitespace made single spaces, and cut after
    /// <see cref="QuotedLength"/> characters, saying so, since git can write megabytes of it.
    /// </summary>
    /// <param name="errorOutput">The error output.</param>
    /// <returns>The quote.</returns>
    public static string Quote(string errorOutput)
    {
        ArgumentNullException.ThrowIfNull(errorOutput);

        // Whitespace made single spaces shortens text by less than four times, in any but a run of blank output.
        string head = errorOutput[..CutAt(errorOutput, QuotedLength * 4)];
        string spaced = string.Join(' ', head.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));

        return spaced.Length <= QuotedLength && head.Length == errorOutput.Length
            ? spaced
            : $"{spaced[..CutAt(spaced, QuotedLength)]}… (cut here, of {errorOutput.Length} characters git wrote)";
    }

    // Where text is cut to at most the length given: a character before it where the cut would split a surrogate pair.
    private static int CutAt(string text, int length) =>
        text.Length <= length ? text.Length
        : char.IsHighSurrogate(text[length - 1]) && char.IsLowSurrogate(text[length]) ? length - 1
        : length;

    /// <summary>Runs git to its end, and gives its exit code, its output's bytes and its error output.</summary>
    /// <param name="folder">The folder git runs in.</param>
    /// <param name="cancellationToken">Cancels the run, and stops git.</param>
    /// <param name="arguments">The arguments after the folder and the settings.</param>
    /// <returns>What git gave.</returns>
    public static async Task<GitRun> RunAsync(string folder, CancellationToken cancellationToken, params string[] arguments)
    {
        using Process process = Start(folder, arguments);

        try
        {
            using MemoryStream output = new();
            Task copied = process.StandardOutput.BaseStream.CopyToAsync(output, cancellationToken);
            Task<string> error = process.StandardError.ReadToEndAsync(cancellationToken);
            await Task.WhenAll(copied, error).ConfigureAwait(false);
            await process.WaitForExitAsync(cancellationToken).ConfigureAwait(false);
            return new GitRun(process.ExitCode, output.ToArray(), await error.ConfigureAwait(false));
        }
        catch (OperationCanceledException)
        {
            process.Kill(entireProcessTree: true);
            throw;
        }
    }
}

/// <summary>What a run of git gave.</summary>
/// <param name="ExitCode">Its exit code.</param>
/// <param name="Output">Its output's bytes.</param>
/// <param name="Error">Its error output.</param>
internal sealed record GitRun(int ExitCode, byte[] Output, string Error)
{
    /// <summary>The error output as a message quotes it, as <see cref="GitProcess.Quote"/> gives it.</summary>
    public string ErrorText => GitProcess.Quote(Error);

    /// <summary>The output as text, without the line break that ends it.</summary>
    public string OutputText => Encoding.UTF8.GetString(Output).TrimEnd('\n', '\r');
}
