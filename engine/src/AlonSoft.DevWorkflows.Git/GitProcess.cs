using System.Diagnostics;
using System.Text;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>
/// Runs git in a folder's repository, whatever repository the caller's environment names for git, with its messages in
/// English and each path written as it is.
/// </summary>
internal static class GitProcess
{
    // The variables that point git at a repository other than the folder's.
    private static readonly string[] RepositoryVariables = ["GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE"];

    /// <summary>Creates what starts git in a folder with the arguments given, its streams redirected.</summary>
    /// <param name="folder">The folder git runs in.</param>
    /// <param name="arguments">The arguments after the folder and the settings.</param>
    /// <param name="redirectInput">Whether the caller writes git's input.</param>
    /// <returns>What starts it.</returns>
    public static ProcessStartInfo CreateStart(string folder, IEnumerable<string> arguments, bool redirectInput = false)
    {
        ProcessStartInfo start = new("git")
        {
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

    /// <summary>Runs git to its end, and gives its exit code, its output's bytes and its error output.</summary>
    /// <param name="folder">The folder git runs in.</param>
    /// <param name="cancellationToken">Cancels the run, and stops git.</param>
    /// <param name="arguments">The arguments after the folder and the settings.</param>
    /// <returns>What git gave.</returns>
    public static async Task<GitRun> RunAsync(string folder, CancellationToken cancellationToken, params string[] arguments)
    {
        using Process process = Process.Start(CreateStart(folder, arguments))
            ?? throw new InvalidOperationException($"git didn't start in {folder}.");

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
    /// <summary>The error output with its whitespace made single spaces, as a message quotes it.</summary>
    public string ErrorText => string.Join(' ', Error.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));

    /// <summary>The output as text, without the line break that ends it.</summary>
    public string OutputText => Encoding.UTF8.GetString(Output).TrimEnd('\n', '\r');
}
