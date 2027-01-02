using System.Buffers;

namespace AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

/// <summary>A file's bytes, in a buffer rented from <see cref="Pool"/> and returned once it's disposed.</summary>
public sealed class RepositoryContent : IDisposable
{
    private byte[]? buffer;

    /// <summary>Takes a buffer rented from <see cref="Pool"/>, of which the first bytes given are the content.</summary>
    /// <param name="rented">The rented buffer, which the content returns to the pool.</param>
    /// <param name="length">The number of bytes of the buffer the content holds.</param>
    public RepositoryContent(byte[] rented, int length)
    {
        ArgumentNullException.ThrowIfNull(rented);
        ArgumentOutOfRangeException.ThrowIfNegative(length);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(length, rented.Length);
        buffer = rented;
        Length = length;
    }

    /// <summary>
    /// The pool the buffers of files and of the documents read from them come from, which holds each buffer returned for
    /// any thread's next rent, where the shared pool keeps one for the thread that returned it. A file is read on one
    /// thread and its buffer returned on another, so the shared pool allocated a large document's buffer again, now and
    /// then. It keeps its buffers for the process's life, up to 64 MB each and 32 of each size.
    /// </summary>
    public static ArrayPool<byte> Pool { get; } = ArrayPool<byte>.Create(64 * 1024 * 1024, 32);

    /// <summary>The number of bytes.</summary>
    public int Length { get; }

    /// <summary>The bytes, until the content is disposed.</summary>
    public ReadOnlySpan<byte> Span => (buffer ?? throw new ObjectDisposedException(nameof(RepositoryContent))).AsSpan(0, Length);

    /// <summary>Copies bytes into a buffer rented from <see cref="Pool"/>.</summary>
    /// <param name="bytes">The bytes.</param>
    /// <returns>The content.</returns>
    public static RepositoryContent Copy(ReadOnlySpan<byte> bytes)
    {
        byte[] rented = Pool.Rent(Math.Max(bytes.Length, 1));
        bytes.CopyTo(rented);
        return new RepositoryContent(rented, bytes.Length);
    }

    /// <inheritdoc />
    public void Dispose()
    {
        byte[]? returned = Interlocked.Exchange(ref buffer, null);
        if (returned is not null)
        {
            Pool.Return(returned);
        }
    }
}
