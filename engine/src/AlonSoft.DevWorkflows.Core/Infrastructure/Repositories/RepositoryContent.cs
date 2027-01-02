using System.Buffers;

namespace AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

/// <summary>A file's bytes, in a buffer rented from a pool and returned to it once it's disposed.</summary>
public sealed class RepositoryContent : IDisposable
{
    private readonly ArrayPool<byte> pool;
    private byte[]? buffer;

    /// <summary>Takes a buffer rented from <see cref="ArrayPool{T}.Shared"/>, of which the first bytes given are the content.</summary>
    /// <param name="rented">The rented buffer, which the content returns to the pool.</param>
    /// <param name="length">The number of bytes of the buffer the content holds.</param>
    public RepositoryContent(byte[] rented, int length)
        : this(rented, length, ArrayPool<byte>.Shared)
    {
    }

    /// <summary>Takes a buffer rented from the pool given, of which the first bytes given are the content.</summary>
    /// <param name="rented">The rented buffer, which the content returns to the pool.</param>
    /// <param name="length">The number of bytes of the buffer the content holds.</param>
    /// <param name="pool">The pool the buffer was rented from.</param>
    public RepositoryContent(byte[] rented, int length, ArrayPool<byte> pool)
    {
        ArgumentNullException.ThrowIfNull(rented);
        ArgumentNullException.ThrowIfNull(pool);
        ArgumentOutOfRangeException.ThrowIfNegative(length);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(length, rented.Length);
        buffer = rented;
        Length = length;
        this.pool = pool;
    }

    /// <summary>
    /// Creates a pool of file buffers for one run, which gives each buffer returned to any of the run's threads, where the
    /// shared pool keeps one for the thread that returned it: a run reads a file on one thread, and disposes of its
    /// content on another. The pool goes with the run that holds it. It keeps buffers up to 64 MB, and 32 of each size.
    /// </summary>
    /// <returns>The pool.</returns>
    public static ArrayPool<byte> CreateFileBufferPool() => ArrayPool<byte>.Create(64 * 1024 * 1024, 32);

    /// <summary>The number of bytes.</summary>
    public int Length { get; }

    /// <summary>The bytes, until the content is disposed.</summary>
    public ReadOnlySpan<byte> Span => (buffer ?? throw new ObjectDisposedException(nameof(RepositoryContent))).AsSpan(0, Length);

    /// <summary>Copies bytes into a buffer rented from <see cref="ArrayPool{T}.Shared"/>.</summary>
    /// <param name="bytes">The bytes.</param>
    /// <returns>The content.</returns>
    public static RepositoryContent Copy(ReadOnlySpan<byte> bytes)
    {
        byte[] rented = ArrayPool<byte>.Shared.Rent(Math.Max(bytes.Length, 1));
        bytes.CopyTo(rented);
        return new RepositoryContent(rented, bytes.Length);
    }

    /// <inheritdoc />
    public void Dispose()
    {
        byte[]? returned = Interlocked.Exchange(ref buffer, null);
        if (returned is not null)
        {
            pool.Return(returned);
        }
    }
}
