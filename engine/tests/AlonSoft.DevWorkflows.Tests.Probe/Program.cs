using System.Diagnostics;
using System.Globalization;

// Each mode writes what it did to the file it's given first, since its standard output is its caller's.
string report = args[1];

switch (args[0])
{
    // Keeps a processor busy for the processor time given, holding the megabytes given, then writes the processor time
    // it took, its peak committed memory and its peak working set, and exits with 7, or, where "stay" follows, says
    // "done" on its standard output and runs on, holding its memory.
    case "work":
    {
        TimeSpan processorTime = TimeSpan.FromMilliseconds(int.Parse(args[2], CultureInfo.InvariantCulture));
        byte[][] held = new byte[int.Parse(args[3], CultureInfo.InvariantCulture)][];
        for (int index = 0; index < held.Length; index++)
        {
            held[index] = new byte[1024 * 1024];
            for (int page = 0; page < held[index].Length; page += 4096)
            {
                held[index][page] = 1;
            }
        }

        using Process self = Process.GetCurrentProcess();
        while (self.TotalProcessorTime < processorTime)
        {
            self.Refresh();
        }

        self.Refresh();
        File.WriteAllText(report, string.Create(
            CultureInfo.InvariantCulture, $"{self.TotalProcessorTime.Ticks} {self.PeakPagedMemorySize64} {self.PeakWorkingSet64} {held.Length}"));
        if (args is [.., "stay"])
        {
            Console.WriteLine("done");
            Thread.Sleep(Timeout.Infinite);
            GC.KeepAlive(held);
        }

        return 7;
    }

    // Starts the work given as a child of its own that runs on once it's done, and exits once it's done, leaving it
    // running unwaited for, as a build leaves its servers.
    case "leave":
    {
        using Process child = Process.Start(new ProcessStartInfo(Environment.ProcessPath!, ["work", .. args[1..], "stay"]) { RedirectStandardOutput = true })!;
        _ = child.StandardOutput.ReadLine();
        return 0;
    }

    // Starts the work given as a child of its own, waits for it, and exits with its exit code, so the work is a
    // grandchild of the process that started the tree.
    case "tree":
    {
        using Process child = Process.Start(Environment.ProcessPath!, ["work", .. args[1..]])!;
        child.WaitForExit();
        return child.ExitCode;
    }

    // Starts a child that runs on, writes its process ID and its start time's ticks, in UTC, and exits, leaving the
    // child behind.
    case "linger":
    {
        Process child = Process.Start(Environment.ProcessPath!, ["sleep", report + ".child"])!;
        File.WriteAllText(report, string.Create(
            CultureInfo.InvariantCulture, $"{child.Id} {child.StartTime.ToUniversalTime().Ticks}"));
        return 0;
    }

    // Writes the value of the environment variable given, or nothing where it isn't set.
    case "env":
        File.WriteAllText(report, Environment.GetEnvironmentVariable(args[2]) ?? "");
        return 0;

    // Starts a child that runs on, writes its own process ID and start time and the child's, and runs on itself.
    case "hang":
    {
        Process child = Process.Start(Environment.ProcessPath!, ["sleep", report + ".child"])!;
        using Process self = Process.GetCurrentProcess();
        File.WriteAllText(report + ".part", string.Create(
            CultureInfo.InvariantCulture,
            $"{self.Id} {self.StartTime.ToUniversalTime().Ticks} {child.Id} {child.StartTime.ToUniversalTime().Ticks}"));
        File.Move(report + ".part", report);
        Thread.Sleep(Timeout.Infinite);
        return 0;
    }

    // Writes that it started, then runs until a file named as its report with ".go" after it is made.
    case "gate":
        File.WriteAllText(report, "started");
        while (!File.Exists(report + ".go"))
        {
            Thread.Sleep(50);
        }

        return 0;

    // Sleeps the milliseconds given fifth, where they are, then keeps the processors given busy for the wall time given,
    // a whole one to each thread and the rest of one busy for that share of the time, writing "<report>.started" as its
    // work starts, then when its work started and ended, in Unix milliseconds, and the processor time it took, in ticks.
    case "duty":
    {
        TimeSpan wall = TimeSpan.FromMilliseconds(int.Parse(args[2], CultureInfo.InvariantCulture));
        double processors = double.Parse(args[3], CultureInfo.InvariantCulture);
        if (args.Length > 4)
        {
            Thread.Sleep(int.Parse(args[4], CultureInfo.InvariantCulture));
        }

        using Process self = Process.GetCurrentProcess();
        TimeSpan processorAtStart = self.TotalProcessorTime;
        long startedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        File.WriteAllText(report + ".started", startedAt.ToString(CultureInfo.InvariantCulture));
        Stopwatch clock = Stopwatch.StartNew();
        int whole = (int)Math.Floor(processors);
        double part = processors - whole;
        List<Thread> threads = [];
        for (int index = 0; index < whole; index++)
        {
            threads.Add(new Thread(() =>
            {
                while (clock.Elapsed < wall)
                {
                }
            }));
        }

        if (part > 0.001)
        {
            // Busy while its busy time is under its share of the time so far, so the share holds whatever the sleep's
            // granularity.
            threads.Add(new Thread(() =>
            {
                TimeSpan busy = TimeSpan.Zero;
                while (clock.Elapsed < wall)
                {
                    TimeSpan now = clock.Elapsed;
                    if (busy < now * part)
                    {
                        while (clock.Elapsed - now < TimeSpan.FromMilliseconds(1))
                        {
                        }

                        busy += clock.Elapsed - now;
                    }
                    else
                    {
                        Thread.Sleep(1);
                    }
                }
            }));
        }

        threads.ForEach(thread => thread.Start());
        threads.ForEach(thread => thread.Join());
        self.Refresh();

        // The end is the start and the time the work ran by its own clock, which the system's clock moving can't change.
        long endedAt = startedAt + (long)clock.Elapsed.TotalMilliseconds;
        File.WriteAllText(report, string.Create(
            CultureInfo.InvariantCulture, $"{startedAt} {endedAt} {(self.TotalProcessorTime - processorAtStart).Ticks}"));
        return 0;
    }

    case "sleep":
        Thread.Sleep(Timeout.Infinite);
        return 0;

    // Admits a run against the machine store given, for the project and operation given, in steps its caller orders
    // where "stepped" follows.
    case "admit":
        return await AlonSoft.DevWorkflows.Tests.Probe.Admission.RunAsync(
            args[1], new AlonSoft.DevWorkflows.Core.Features.Admission.OperationKey(args[2], args[3], ""), args is [.., "stepped"]);

    // Holds the processors given in the machine store given, for the project and operation given.
    case "hold":
        return await AlonSoft.DevWorkflows.Tests.Probe.Admission.HoldAsync(
            args[1], new AlonSoft.DevWorkflows.Core.Features.Admission.OperationKey(args[2], args[3], ""), double.Parse(args[4], CultureInfo.InvariantCulture));

    // Runs the program given with the arguments after it, its standard output written to the report's path with ".out"
    // after it, writes when it started and ended, and 0 for the processor time it doesn't read, as duty writes its own,
    // and exits with the program's code.
    case "stamp":
    {
        long startedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        using Process stamped = Process.Start(new ProcessStartInfo(args[2], args[3..]) { RedirectStandardOutput = true })!;
        string output = stamped.StandardOutput.ReadToEnd();
        stamped.WaitForExit();
        long endedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        File.WriteAllText(report + ".out", output);
        File.WriteAllText(report, string.Create(CultureInfo.InvariantCulture, $"{startedAt} {endedAt} 0"));
        return stamped.ExitCode;
    }

    // Exits with the exit code given.
    case "exit":
        return int.Parse(args[2], CultureInfo.InvariantCulture);

    // Writes each argument after the report's path on a line of its own.
    case "echo":
        File.WriteAllLines(report, args[2..]);
        return 0;

    // Takes the interrupts it's given, writing each to the report, and answers the first, exiting with 7, where "answer"
    // follows the ready file's path, or takes them on.
    case "interruptible":
        return AlonSoft.DevWorkflows.Tests.Probe.Interrupts.Take(report, args[2], args[3] == "answer");

    // Starts the program given with the console's interrupts enabled, whatever this probe's parent left them, and exits
    // with its exit code.
    case "console":
        return AlonSoft.DevWorkflows.Tests.Probe.Interrupts.Launch(report, args[2], args[3..]);

    // Gives the process given the interrupts given, each after the first once the file given shows the one before it
    // taken.
    case "interrupt":
        return AlonSoft.DevWorkflows.Tests.Probe.Interrupts.Send(
            report, int.Parse(args[2], CultureInfo.InvariantCulture), int.Parse(args[3], CultureInfo.InvariantCulture), args[4]);

    // Runs the program given through the engine's process runner, ignoring SIGCHLD first where "ignoring-children"
    // comes before it, or with Windows' default error mode where "default-error-mode" does, and writes "exit" and its
    // exit code, or "failed" and the runner's failure.
    case "run":
        return await AlonSoft.DevWorkflows.Tests.Probe.Runner.RunAsync(report, args[2], args[3], args[4..]);

    default:
        Console.Error.WriteLine($"The probe has no mode {args[0]}.");
        return 2;
}
