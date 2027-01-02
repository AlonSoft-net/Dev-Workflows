using System.Buffers;
using System.Buffers.Text;
using System.Diagnostics;
using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>
/// Reads objects from a repository's history through one <c>git cat-file --batch-command</c> process: what a name
/// resolves to, and an object's content. One read runs at a time. A read that doesn't complete, cancelled or failed,
/// leaves git's answer unread, so it stops git, and every later read refuses. Disposing the reader while a read runs
/// stops git too, and that read refuses.
/// </summary>
internal sealed class GitObjectReader : IAsyncDisposable
{
    // The first version of git whose cat-file takes --batch-command.
    private const string BatchCommandVersion = "2.36";

    private readonly string rootPath;
    private readonly Process process;
    private readonly Stream input;
    private readonly Stream output;
    private readonly Task<string> error;
    private readonly SemaphoreSlim turn = new(1, 1);
    private readonly byte[] buffer = new byte[64 * 1024];
    private readonly ArrayPool<byte> contentBuffers;
    private int buffered;
    private int consumed;
    private string? stopped;

    /// <summary>Starts git in the root's folder.</summary>
    /// <param name="rootPath">The root's full path.</param>
    /// <param name="contentBuffers">The pool each content's buffer is rented from, and returned to as it's disposed.</param>
    public GitObjectReader(string rootPath, ArrayPool<byte> contentBuffers)
    {
        this.rootPath = rootPath;
        this.contentBuffers = contentBuffers;
        process = GitProcess.Start(rootPath, ["cat-file", "--batch-command"], redirectInput: true);
        input = process.StandardInput.BaseStream;
        output = process.StandardOutput.BaseStream;
        error = process.StandardError.ReadToEndAsync();
    }

    /// <summary>The process's ID, while it runs.</summary>
    public int ProcessId => process.Id;

    /// <summary>Whether a name can be given on one line of the process's input.</summary>
    public static bool CanName(string name) => name.AsSpan().IndexOfAny('\n', '\r', '\0') < 0;

    /// <summary>Reads what a name resolves to: an object's ID, its type and its size, or that it's missing.</summary>
    public Task<GitObjectInfo> ReadInfoAsync(string name, CancellationToken cancellationToken) =>
        ReadAsync(name, async token =>
        {
            await WriteCommandAsync($"info {name}\n", token).ConfigureAwait(false);
            return ParseHeader(name, await ReadHeaderAsync(token).ConfigureAwait(false));
        }, cancellationToken);

    /// <summary>Reads a blob's content.</summary>
    public Task<RepositoryContent> ReadContentAsync(string objectId, CancellationToken cancellationToken) =>
        ReadAsync(objectId, async token =>
        {
            await WriteCommandAsync($"contents {objectId}\n", token).ConfigureAwait(false);
            GitObjectInfo info = ParseHeader(objectId, await ReadHeaderAsync(token).ConfigureAwait(false));

            if (!info.Found || info.Size > Array.MaxLength)
            {
                throw new RepositoryReadException($"git cat-file in {rootPath} gave no content of {info.Size} bytes for {objectId}, which it listed.");
            }

            byte[] rented = contentBuffers.Rent(Math.Max((int)info.Size, 1));

            try
            {
                await ReadExactlyAsync(rented.AsMemory(0, (int)info.Size), token).ConfigureAwait(false);
                byte[] end = new byte[1];
                await ReadExactlyAsync(end, token).ConfigureAwait(false);

                if (end[0] != (byte)'\n')
                {
                    throw new RepositoryReadException($"git cat-file in {rootPath} ended {objectId}'s {info.Size} bytes with byte {end[0]}, not a line feed.");
                }
            }
            catch
            {
                contentBuffers.Return(rented);
                throw;
            }

            return new RepositoryContent(rented, (int)info.Size, contentBuffers);
        }, cancellationToken);

    /// <inheritdoc />
    public async ValueTask DisposeAsync()
    {
        // A read that runs still is stopped, and its reader waits for it to refuse.
        if (!await turn.WaitAsync(0).ConfigureAwait(false))
        {
            _ = Interlocked.CompareExchange(ref stopped, "its reader was disposed", null);
            await StopAsync().ConfigureAwait(false);
            await turn.WaitAsync().ConfigureAwait(false);
        }

        try
        {
            if (Volatile.Read(ref stopped) is null)
            {
                // Every answer was read, so git waits on its input alone, and ends once it closes.
                await input.DisposeAsync().ConfigureAwait(false);
                await process.WaitForExitAsync().ConfigureAwait(false);
                _ = await error.ConfigureAwait(false);
            }
        }
        finally
        {
            await StopAsync().ConfigureAwait(false);
            process.Dispose();
            turn.Dispose();
        }
    }

    // Runs one read in its turn. A read that doesn't complete stops git, since its answer is left unread.
    private async Task<T> ReadAsync<T>(string name, Func<CancellationToken, Task<T>> read, CancellationToken cancellationToken)
    {
        await turn.WaitAsync(cancellationToken).ConfigureAwait(false);

        try
        {
            if (Volatile.Read(ref stopped) is { } earlier)
            {
                throw Stopped(name, earlier, null);
            }

            try
            {
                return await read(cancellationToken).ConfigureAwait(false);
            }
            catch (Exception exception)
            {
                string own = exception is OperationCanceledException ? $"the read of {name} was cancelled" : $"the read of {name} failed: {exception.Message}";

                // Git was stopped while this read ran, as its reader was disposed, so the read fails for that.
                if (Interlocked.CompareExchange(ref stopped, own, null) is { } reason)
                {
                    throw Stopped(name, reason, exception);
                }

                await StopAsync().ConfigureAwait(false);

                // Git before 2.36 doesn't take --batch-command, and ends at once with its usage, which names the option.
                string message = await error.ConfigureAwait(false);

                if (message.Contains("unknown option", StringComparison.Ordinal) && message.Contains("batch-command", StringComparison.Ordinal))
                {
                    string unsupported = $"git doesn't take cat-file --batch-command, which the check needs git {BatchCommandVersion} or later for";
                    Volatile.Write(ref stopped, $"the read of {name} failed: {unsupported}");
                    throw new RepositoryReadException($"git cat-file in {rootPath} can't read {name}: {unsupported}.", exception);
                }

                if (exception is IOException)
                {
                    throw new RepositoryReadException($"git cat-file in {rootPath} couldn't read {name}: {exception.Message}", exception);
                }

                throw;
            }
        }
        finally
        {
            turn.Release();
        }
    }

    private RepositoryReadException Stopped(string name, string reason, Exception? cause)
    {
        string message = $"git cat-file in {rootPath} can't read {name}, since it stopped when {reason}.";
        return cause is null ? new RepositoryReadException(message) : new RepositoryReadException(message, cause);
    }

    // Stops git where it still runs, and waits for it to end. Stopping a process's tree lists every process the system
    // runs, on Windows, so a git that has ended is only waited for.
    private async Task StopAsync()
    {
        try
        {
            if (!process.HasExited)
            {
                process.Kill(entireProcessTree: true);
            }
        }
        catch (InvalidOperationException)
        {
            // Git has already ended, which is what stopping it is for.
        }

        await process.WaitForExitAsync().ConfigureAwait(false);
    }

    private async Task WriteCommandAsync(string command, CancellationToken cancellationToken)
    {
        await input.WriteAsync(Encoding.UTF8.GetBytes(command), cancellationToken).ConfigureAwait(false);
        await input.FlushAsync(cancellationToken).ConfigureAwait(false);
    }

    // Reads the line git answers a command with, up to its line feed.
    private async Task<string> ReadHeaderAsync(CancellationToken cancellationToken)
    {
        while (true)
        {
            int newline = buffer.AsSpan(consumed, buffered - consumed).IndexOf((byte)'\n');

            if (newline >= 0)
            {
                string header = Encoding.UTF8.GetString(buffer, consumed, newline);
                consumed += newline + 1;
                return header;
            }

            await FillAsync(cancellationToken).ConfigureAwait(false);
        }
    }

    private async Task ReadExactlyAsync(Memory<byte> destination, CancellationToken cancellationToken)
    {
        while (!destination.IsEmpty)
        {
            if (consumed == buffered)
            {
                await FillAsync(cancellationToken).ConfigureAwait(false);
            }

            int count = Math.Min(destination.Length, buffered - consumed);
            buffer.AsMemory(consumed, count).CopyTo(destination);
            consumed += count;
            destination = destination[count..];
        }
    }

    // Reads more of git's output, keeping what's still to be consumed at the buffer's start.
    private async Task FillAsync(CancellationToken cancellationToken)
    {
        if (consumed > 0)
        {
            buffer.AsSpan(consumed, buffered - consumed).CopyTo(buffer);
            buffered -= consumed;
            consumed = 0;
        }

        if (buffered == buffer.Length)
        {
            throw new RepositoryReadException($"git cat-file in {rootPath} answered with a line longer than {buffer.Length} bytes.");
        }

        // A stream may finish a read it started though the read is cancelled, so each part checks for itself.
        cancellationToken.ThrowIfCancellationRequested();
        int read = await output.ReadAsync(buffer.AsMemory(buffered), cancellationToken).ConfigureAwait(false);

        if (read == 0)
        {
            // Git closes its output as it ends, and its error output with it.
            await process.WaitForExitAsync(cancellationToken).ConfigureAwait(false);
            string message = await error.ConfigureAwait(false);
            throw new RepositoryReadException($"git cat-file in {rootPath} ended, exiting with {process.ExitCode}, before its answer: {GitProcess.Quote(message)}");
        }

        buffered += read;
    }

    // Reads "<id> <type> <size>", or "<name> missing" and "<name> ambiguous".
    private GitObjectInfo ParseHeader(string name, string header)
    {
        if (header.EndsWith(" missing", StringComparison.Ordinal) || header.EndsWith(" ambiguous", StringComparison.Ordinal))
        {
            return new GitObjectInfo(false, string.Empty, string.Empty, 0);
        }

        string[] parts = header.Split(' ');

        if (parts.Length != 3 || !Utf8Parser.TryParse(Encoding.ASCII.GetBytes(parts[2]), out long size, out _))
        {
            throw new RepositoryReadException($"git cat-file in {rootPath} answered {name} with \"{header}\", which isn't an object's ID, type and size.");
        }

        return new GitObjectInfo(true, parts[0], parts[1], size);
    }
}

/// <summary>What a name resolves to in a repository's history.</summary>
/// <param name="Found">Whether it resolves to an object.</param>
/// <param name="ObjectId">The object's ID.</param>
/// <param name="Type">The object's type: blob, tree, commit or tag.</param>
/// <param name="Size">The object's size in bytes.</param>
internal readonly record struct GitObjectInfo(bool Found, string ObjectId, string Type, long Size);
