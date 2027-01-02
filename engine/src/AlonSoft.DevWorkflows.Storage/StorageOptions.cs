namespace AlonSoft.DevWorkflows.Storage;

/// <summary>The storage's settings.</summary>
public sealed class StorageOptions
{
    /// <summary>The environment variable that names the machine store's database in place of its default path.</summary>
    public const string MachineStoreVariable = "DEV_WORKFLOWS_MACHINE_STORE";

    /// <summary>
    /// The machine store's database: the path <see cref="MachineStoreVariable"/> gives, or <c>machine.db</c> in the
    /// folder <c>.dev-workflows</c> of the user's home.
    /// </summary>
    public string MachineStorePath { get; set; } = ReadDefaultMachineStorePath();

    private static string ReadDefaultMachineStorePath()
    {
        string? named = Environment.GetEnvironmentVariable(MachineStoreVariable);
        return string.IsNullOrEmpty(named)
            ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".dev-workflows", "machine.db")
            : named;
    }
}
