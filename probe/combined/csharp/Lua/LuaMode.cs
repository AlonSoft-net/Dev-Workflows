using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

/// <summary>
/// Starts a Lua state with B2's restricted libraries, loads summarize, calls it with a table the host builds and reads
/// the result table back, through C Lua 5.5.1 behind the C shim.
/// </summary>
internal static unsafe partial class LuaMode
{
    // The rules file's script, one line, as the comparison gives it.
    private const string SummarizeSource =
        "function summarize(input) local total = 0 for _, value in ipairs(input.values) do total = total + value end "
        + "return { total = total, label = input.name .. \":\" .. #input.values } end";

    public static int Run()
    {
        var watch = Stopwatch.StartNew();
        var state = shim_new(0);
        if (state == 0)
        {
            throw new InvalidOperationException("the shim couldn't make a Lua state");
        }

        try
        {
            var output = new byte[4096];
            var source = Encoding.UTF8.GetBytes(SummarizeSource);
            int status;
            fixed (byte* sourceBytes = source)
            fixed (byte* outputBytes = output)
            {
                status = shim_run(state, "summarize", sourceBytes, (nuint)source.Length, outputBytes, output.Length);
            }

            if (status != 0)
            {
                throw new InvalidOperationException($"loading summarize failed with status {status}: {Text(output)}");
            }

            long[] values = [1, 2, 3];
            var label = new byte[256];
            RecordCall call;
            fixed (byte* function = "summarize\0"u8)
            fixed (byte* name = "example\0"u8)
            fixed (long* valueList = values)
            fixed (byte* labelBytes = label)
            {
                call = new RecordCall
                {
                    Function = function, Name = name, Values = valueList, ValueCount = values.Length,
                    Label = labelBytes, LabelSize = label.Length,
                };
                status = shim_call_record(state, &call);
            }

            if (status != 0)
            {
                throw new InvalidOperationException($"calling summarize failed with status {status}: {Text(label)}");
            }

            watch.Stop();
            Console.WriteLine($"lua: total {call.Total}, label {Text(label)}");
            Console.Error.WriteLine(FormattableString.Invariant($"work {watch.Elapsed.TotalMilliseconds:F1} ms"));
            return 0;
        }
        finally
        {
            shim_close(state);
        }
    }

    private static string Text(byte[] buffer) => Encoding.UTF8.GetString(buffer, 0, Math.Max(0, Array.IndexOf(buffer, (byte)0)));

    [StructLayout(LayoutKind.Sequential)]
    private struct RecordCall
    {
        public byte* Function;
        public byte* Name;
        public long* Values;
        public int ValueCount;
        public long Total;
        public byte* Label;
        public int LabelSize;
    }

    private const string Library = "luashim";

    [LibraryImport(Library)] private static partial nint shim_new(nuint memoryLimit);
    [LibraryImport(Library)] private static partial void shim_close(nint state);
    [LibraryImport(Library, StringMarshalling = StringMarshalling.Utf8)] private static partial int shim_run(nint state, string name, byte* source, nuint length, byte* output, int outputSize);
    [LibraryImport(Library)] private static partial int shim_call_record(nint state, RecordCall* call);
}
