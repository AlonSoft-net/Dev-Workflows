using System.Buffers;

namespace AlonSoft.DevWorkflows.Core.Infrastructure.Repositories;

/// <summary>A file's bytes, in a buffer rented from the shared pool and returned once it's disposed.</summary>
public sealed class RepositoryContent : IDisposable
{
    private byte[]? buffer;

    /// <summary>Takes a buffer rented from <see cref="ArrayPool{T}.Shared"/>, of which the first bytes given are the content.</summary>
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

    /// <summary>The number of bytes.</summary>
    public int Length { get; }

    /// <summary>The bytes, until the content is disposed.</summary>
    public ReadOnlySpan<byte> Span => (buffer ?? throw new ObjectDisposedException(nameof(RepositoryContent))).AsSpan(0, Length);

    /// <summary>Copies bytes into a buffer rented from the shared pool.</summary>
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
            ArrayPool<byte>.Shared.Return(returned);
        }
    }
}
