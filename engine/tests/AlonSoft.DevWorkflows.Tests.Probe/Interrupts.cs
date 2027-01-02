using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;

namespace AlonSoft.DevWorkflows.Tests.Probe;

// A run that takes the interrupts it's given, and a process that gives a process interrupts: through the console they
// share on Windows, and as SIGINT on Linux and macOS.
internal static partial class Interrupts
{
    private const uint ControlCEvent = 0;
    private const int SignalInterrupt = 2;

    // Writes "interrupt" on a line of the file given for each interrupt it takes, and where it answers them, "answered"
    // after the first, exiting with 7. It writes the ready file once it takes them.
    public static int Take(string taken, string ready, bool answer)
    {
        using PosixSignalRegistration registration = PosixSignalRegistration.Create(PosixSignal.SIGINT, context =>
        {
            context.Cancel = true;
            File.AppendAllText(taken, "interrupt\n");
            if (answer)
            {
                File.AppendAllText(taken, "answered\n");
                Environment.Exit(7);
            }
        });

        File.WriteAllText(ready, "ready");
        Thread.Sleep(Timeout.Infinite);
        return 0;
    }

    // Starts the program given with the console's interrupts enabled, which a process inherits, whatever this one's
    // parent left them, and exits with its exit code, writing it. It takes the console's interrupts itself.
    public static int Launch(string report, string program, string[] arguments)
    {
        if (!SetConsoleCtrlHandler(0, false))
        {
            File.WriteAllText(report, $"enable failed {Marshal.GetLastPInvokeError()}");
            return 1;
        }

        using PosixSignalRegistration registration = PosixSignalRegistration.Create(PosixSignal.SIGINT, context => context.Cancel = true);
        using Process launched = Process.Start(program, arguments);
        launched.WaitForExit();
        File.WriteAllText(report, string.Create(CultureInfo.InvariantCulture, $"exit {launched.ExitCode}"));
        return launched.ExitCode;
    }

    // Gives the process given the interrupts given, each after the first once the file given shows the one before it
    // taken, then writes "sent" and their count, or what failed.
    public static int Send(string report, int processId, int count, string taken)
    {
        if (OperatingSystem.IsWindows())
        {
            _ = FreeConsole();
            if (!AttachConsole((uint)processId))
            {
                File.WriteAllText(report, $"attach failed {Marshal.GetLastPInvokeError()}");
                return 1;
            }

            // The sender shares the console it gives the interrupts to, and ignores them.
            if (!SetConsoleCtrlHandler(0, true))
            {
                File.WriteAllText(report, $"ignore failed {Marshal.GetLastPInvokeError()}");
                return 1;
            }
        }

        for (int sending = 1; sending <= count; sending++)
        {
            while (CountTaken(taken) < sending - 1)
            {
                Thread.Sleep(20);
            }

            bool given = OperatingSystem.IsWindows() ? GenerateConsoleCtrlEvent(ControlCEvent, 0) : Kill(processId, SignalInterrupt) == 0;
            if (!given)
            {
                File.WriteAllText(report, $"interrupt {sending} failed {Marshal.GetLastPInvokeError()}");
                return 1;
            }
        }

        File.WriteAllText(report, string.Create(CultureInfo.InvariantCulture, $"sent {count}"));
        return 0;
    }

    // The interrupts the file shows taken, or none where it's missing or being written.
    private static int CountTaken(string taken)
    {
        try
        {
            return File.ReadAllLines(taken).Count(line => line == "interrupt");
        }
        catch (IOException)
        {
            return 0;
        }
    }

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FreeConsole();

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool AttachConsole(uint processId);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool SetConsoleCtrlHandler(nint handler, [MarshalAs(UnmanagedType.Bool)] bool add);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool GenerateConsoleCtrlEvent(uint controlEvent, uint processGroup);

    [LibraryImport("libc", EntryPoint = "kill", SetLastError = true)]
    private static partial int Kill(int processId, int signal);
}
