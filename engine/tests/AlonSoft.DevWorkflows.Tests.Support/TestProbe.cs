namespace AlonSoft.DevWorkflows.Tests.Support;

/// <summary>The probe the tests start as a process, built in the tests' configuration.</summary>
public static class TestProbe
{
    /// <summary>The probe's program.</summary>
    public static string Program { get; } = System.IO.Path.Combine(
        TestRepository.Engine,
        "artifacts",
        "bin",
        "AlonSoft.DevWorkflows.Tests.Probe",
        System.IO.Path.GetFileName(System.IO.Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory)),
        OperatingSystem.IsWindows() ? "AlonSoft.DevWorkflows.Tests.Probe.exe" : "AlonSoft.DevWorkflows.Tests.Probe");
}
