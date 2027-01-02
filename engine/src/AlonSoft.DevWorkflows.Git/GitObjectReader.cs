using System.Buffers;
using System.Buffers.Text;
using System.Diagnostics;
using System.Text;
using AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

namespace AlonSoft.DevWorkflows.Git;

/// <summary>
/// Reads objects from a repository's history through one <c>git cat-file --batch-command</c> process: what a name
/// resolves to, and an object's content. One read runs at a time.
/// </summary>
internal sealed class GitObjectReader : IAsyncDisposable
{
    private readonly string rootPath;
    private readonly Process process;
    private readonly Stream input;
    private readonly Stream output;
    private readonly Task<string> error;
    private readonly SemaphoreSlim turn = new(1, 1);
    private readonly byte[] buffer = new byte[64 * 1024];
    private int buffered;
    private int consumed;

    public GitObjectReader(string rootPath)
    {
        this.rootPath = rootPath;
        process = Process.Start(GitProcess.CreateStart(rootPath, ["cat-file", "--batch-command"], redirectInput: true))
            ?? throw new InvalidOperationException($"git cat-file didn't start in {rootPath}.");
        input = process.StandardInput.BaseStream;
        output = process.StandardOutput.BaseStream;
        error = process.StandardError.ReadToEndAsync();
    }

    /// <summary>Whether a name can be given on one line of the process's input.</summary>
    public static bool CanName(string name) => name.AsSpan().IndexOfAny('\n', '\r', '\0') < 0;

    /// <summary>Reads what a name resolves to: an object's ID, its type and its size, or that it's missing.</summary>
    public async Task<GitObjectInfo> ReadInfoAsync(string name, CancellationToken cancellationToken)
    {
        await turn.WaitAsync(cancellationToken).ConfigureAwait(false);

        try
        {
            await WriteCommandAsync($"info {name}\n", cancellationToken).ConfigureAwait(false);
            string header = await ReadHeaderAsync(cancellationToken).ConfigureAwait(false);
            return ParseHeader(name, header);
        }
        finally
        {
            turn.Release();
        }
    }

    /// <summary>Reads a blob's content.</summary>
    public async Task<RepositoryContent> ReadContentAsync(string objectId, CancellationToken cancellationToken)
    {
        await turn.WaitAsync(cancellationToken).ConfigureAwait(false);

        try
        {
            await WriteCommandAsync($"contents {objectId}\n", cancellationToken).ConfigureAwait(false);
            GitObjectInfo info = ParseHeader(objectId, await ReadHeaderAsync(cancellationToken).ConfigureAwait(false));

            if (!info.Found || info.Size > Array.MaxLength)
            {
                throw new InvalidOperationException($"git cat-file in {rootPath} gave no content of {info.Size} bytes for {objectId}, which it listed.");
            }

            byte[] rented = ArrayPool<byte>.Shared.Rent(Math.Max((int)info.Size, 1));

            try
            {
                await ReadExactlyAsync(rented.AsMemory(0, (int)info.Size), cancellationToken).ConfigureAwait(false);
                await ReadExactlyAsync(new byte[1], cancellationToken).ConfigureAwait(false);
            }
            catch
            {
                ArrayPool<byte>.Shared.Return(rented);
                throw;
            }

            return new RepositoryContent(rented, (int)info.Size);
        }
        finally
        {
            turn.Release();
        }
    }

    /// <inheritdoc />
    public async ValueTask DisposeAsync()
    {
        try
        {
            await input.DisposeAsync().ConfigureAwait(false);
            await process.WaitForExitAsync().ConfigureAwait(false);
            _ = await error.ConfigureAwait(false);
        }
        finally
        {
            if (!process.HasExited)
            {
                process.Kill(entireProcessTree: true);
            }

            process.Dispose();
            turn.Dispose();
        }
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
            throw new InvalidOperationException($"git cat-file in {rootPath} answered with a line longer than {buffer.Length} bytes.");
        }

        int read = await output.ReadAsync(buffer.AsMemory(buffered), cancellationToken).ConfigureAwait(false);

        if (read == 0)
        {
            string message = process.HasExited ? await error.ConfigureAwait(false) : string.Empty;
            throw new InvalidOperationException($"git cat-file in {rootPath} ended its output before its answer: {message.Trim()}");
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
            throw new InvalidOperationException($"git cat-file in {rootPath} answered {name} with \"{header}\", which isn't an object's ID, type and size.");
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
