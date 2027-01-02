namespace AlonSoft.DevWorkflows.Machine.Load;

/// <summary>A 32-bit counter the system wraps, carried into 64 bits across one reader's readings.</summary>
/// <remarks>
/// A reading below the one before it is taken as one wrap, which holds while fewer than 2^32 units pass between two
/// readings.
/// </remarks>
internal sealed class WrappingCounter
{
    private uint last;
    private long wraps;
    private bool hasRead;

    /// <summary>The counter's value in 64 bits, from its 32-bit reading now.</summary>
    public long Extend(uint reading)
    {
        if (hasRead && reading < last)
        {
            wraps++;
        }

        last = reading;
        hasRead = true;
        return (wraps << 32) + reading;
    }
}
