using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Probe.Supervision;

/// <summary>A run's process tree, as each platform holds it, through the engine's admission code.</summary>
internal interface IProcessTree
{
    string Accounting { get; }

    /// <summary>Reads the tree's processor time and the memory its processes hold now.</summary>
    (TimeSpan ProcessorTime, long Memory) ReadUsage();

    /// <summary>The probe interrupts itself, as a user's interrupt reaches the engine, and the engine forwards it.</summary>
    (bool BySignal, bool Asked) StopByOwnSignal();

    /// <summary>Ends every process of the tree and waits for its root.</summary>
    FinalUsage End();

    /// <summary>Counts the tree's processes still alive.</summary>
    int CountRemaining();
}

internal sealed record FinalUsage(
    [property: JsonPropertyName("exit_code")] int ExitCode,
    [property: JsonPropertyName("processor_s")] double ProcessorSeconds,
    [property: JsonPropertyName("peak_memory_mib")] double PeakMemoryMebibytes,
    [property: JsonPropertyName("reaped_max_rss_mib")]
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)] double ReapedMaxResidentMebibytes = 0);

internal sealed class SupervisionReport
{
    [JsonPropertyName("language")] public string Language { get; set; } = "";
    [JsonPropertyName("os")] public string OperatingSystem { get; set; } = "";
    [JsonPropertyName("arch")] public string Architecture { get; set; } = "";
    [JsonPropertyName("accounting")] public string Accounting { get; set; } = "";
    [JsonPropertyName("readings")] public int Readings { get; set; }
    [JsonPropertyName("peak_processor_s")] public double PeakProcessorSeconds { get; set; }
    [JsonPropertyName("peak_memory_mib")] public double PeakMemoryMebibytes { get; set; }
    [JsonPropertyName("read_micros")] public List<double> ReadMicroseconds { get; } = [];
    [JsonPropertyName("read_mean_micros")] public double ReadMeanMicroseconds { get; set; }
    [JsonPropertyName("stop_asked")] public bool StopAsked { get; set; }
    [JsonPropertyName("stop_by_own_signal")] public bool StopByOwnSignal { get; set; }
    [JsonPropertyName("final")] public FinalUsage Final { get; set; } = new(0, 0, 0);
    [JsonPropertyName("remaining")] public int Remaining { get; set; }
    [JsonPropertyName("failures")] public List<string> Failures { get; } = [];
    [JsonPropertyName("elapsed_s")] public double ElapsedSeconds { get; set; }
    [JsonPropertyName("start_micros")] public double StartMicroseconds { get; set; }
    [JsonPropertyName("executable_bytes")] public long ExecutableBytes { get; set; }
}

[JsonSerializable(typeof(SupervisionReport))]
internal sealed partial class SupervisionJson : JsonSerializerContext;

/// <summary>
/// B3's supervision probe: runs a process tree the way the engine's admission does, reads its processor time and memory
/// while it runs, stops it, and checks that no process of it outlives the run.
/// </summary>
internal static class SupervisionProbe
{
    private const double MebiByte = 1 << 20;

    public static int Supervise()
    {
        var self = Environment.ProcessPath ?? throw new InvalidOperationException("the probe's own path can't be read");
        var report = new SupervisionReport
        {
            Language = $"csharp {RuntimeInformation.FrameworkDescription}",
            OperatingSystem = OperatingSystem.IsWindows() ? "windows" : OperatingSystem.IsMacOS() ? "darwin" : "linux",
            Architecture = RuntimeInformation.OSArchitecture == Architecture.Arm64 ? "arm64" : "amd64",
            ExecutableBytes = new FileInfo(self).Length,
        };
        void Fail(string failure) => report.Failures.Add(failure);

        var began = Stopwatch.GetTimestamp();
        IProcessTree tree = OperatingSystem.IsWindows() ? WindowsJobTree.Start(self, ["tree"]) : ProcessGroupTree.Start(self, ["tree"]);
        report.StartMicroseconds = Stopwatch.GetElapsedTime(began).TotalMicroseconds;
        report.Accounting = tree.Accounting;

        var deadline = Stopwatch.GetTimestamp() + (10 * Stopwatch.Frequency);
        while (Stopwatch.GetTimestamp() < deadline)
        {
            Thread.Sleep(200);
            var readBegan = Stopwatch.GetTimestamp();
            (TimeSpan ProcessorTime, long Memory) usage;
            try
            {
                usage = tree.ReadUsage();
            }
            catch (InvalidOperationException failure)
            {
                Fail($"usage: {failure.Message}");
                break;
            }
            finally
            {
                report.ReadMicroseconds.Add(Math.Round(Stopwatch.GetElapsedTime(readBegan).TotalMicroseconds));
            }

            report.Readings++;
            report.PeakProcessorSeconds = Math.Max(report.PeakProcessorSeconds, usage.ProcessorTime.TotalSeconds);
            report.PeakMemoryMebibytes = Math.Max(report.PeakMemoryMebibytes, usage.Memory / MebiByte);
            if (usage.ProcessorTime >= TimeSpan.FromMilliseconds(2200) && usage.Memory >= 90L << 20)
            {
                break;
            }
        }

        // A reading's cost, over many readings, since one reading can take less than the clock's step.
        const int Batch = 1000;
        var batchBegan = Stopwatch.GetTimestamp();
        try
        {
            for (var index = 0; index < Batch; index++)
            {
                _ = tree.ReadUsage();
            }
        }
        catch (InvalidOperationException failure)
        {
            Fail($"usage: {failure.Message}");
        }
        report.ReadMeanMicroseconds = Stopwatch.GetElapsedTime(batchBegan).TotalMicroseconds / Batch;

        try
        {
            (report.StopByOwnSignal, report.StopAsked) = tree.StopByOwnSignal();
        }
        catch (InvalidOperationException failure)
        {
            Fail($"stop: {failure.Message}");
        }

        if (report.StopAsked)
        {
            Thread.Sleep(1000);
        }

        try
        {
            report.Final = tree.End();
        }
        catch (InvalidOperationException failure)
        {
            Fail($"end: {failure.Message}");
        }

        try
        {
            for (var wait = 0; wait < 50; wait++)
            {
                if ((report.Remaining = tree.CountRemaining()) == 0)
                {
                    break;
                }
                Thread.Sleep(20);
            }
        }
        catch (InvalidOperationException failure)
        {
            Fail($"remaining: {failure.Message}");
        }
        report.ElapsedSeconds = Stopwatch.GetElapsedTime(began).TotalSeconds;

        if (report.PeakProcessorSeconds < 2.0)
        {
            Fail(FormattableString.Invariant($"the tree's processor time read {report.PeakProcessorSeconds:F2} s, below the 2.5 s it burns"));
        }
        if (report.PeakMemoryMebibytes < 90)
        {
            Fail(FormattableString.Invariant($"the tree's memory read {report.PeakMemoryMebibytes:F1} MiB, below the 96 MiB it holds"));
        }
        if (report.Remaining != 0)
        {
            Fail($"{report.Remaining} processes of the tree outlived it");
        }

        Console.WriteLine(JsonSerializer.Serialize(report, SupervisionJson.Default.SupervisionReport));
        return report.Failures.Count > 0 ? 1 : 0;
    }

    /// <summary>The tree's root: starts two burners and waits for them.</summary>
    public static int Tree()
    {
        var self = Environment.ProcessPath ?? throw new InvalidOperationException("the probe's own path can't be read");
        List<Process> burners = [];
        foreach (string[] arguments in new[] { new[] { "burn", "1.5", "64", "1" }, ["burn", "1.0", "32", "0"] })
        {
            var start = new ProcessStartInfo(self) { UseShellExecute = false };
            foreach (var argument in arguments)
            {
                start.ArgumentList.Add(argument);
            }
            burners.Add(Process.Start(start) ?? throw new InvalidOperationException("a burner didn't start"));
        }

        foreach (var burner in burners)
        {
            burner.WaitForExit();
        }
        return 0;
    }

    /// <summary>Takes the memory and burns the processor time given, then waits to be ended; 1 last ignores a stop.</summary>
    public static int Burn(string[] arguments)
    {
        var seconds = double.Parse(arguments[0], System.Globalization.CultureInfo.InvariantCulture);
        var mebibytes = int.Parse(arguments[1], System.Globalization.CultureInfo.InvariantCulture);
        List<PosixSignalRegistration> ignored = [];
        if (arguments[2] == "1" && !OperatingSystem.IsWindows())
        {
            foreach (var signal in new[] { PosixSignal.SIGINT, PosixSignal.SIGTERM })
            {
                ignored.Add(PosixSignalRegistration.Create(signal, context => context.Cancel = true));
            }
        }

        var memory = new byte[mebibytes << 20];
        for (var index = 0; index < memory.Length; index += 4096)
        {
            memory[index] = 1;
        }

        var target = TimeSpan.FromSeconds(seconds);
        using var self = Process.GetCurrentProcess();
        var spin = 0L;
        while (true)
        {
            self.Refresh();
            if (self.TotalProcessorTime >= target)
            {
                break;
            }
            for (var index = 0; index < 100_000; index++)
            {
                spin++;
            }
        }

        Thread.Sleep(Timeout.Infinite);
        GC.KeepAlive(memory);
        GC.KeepAlive(ignored);
        Console.WriteLine(spin);
        return 0;
    }
}
