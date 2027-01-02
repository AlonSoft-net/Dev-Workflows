namespace AlonSoft.DevWorkflows.Storage;

/// <summary>Checks the storage's settings.</summary>
internal static class StorageOptionsValidator
{
    /// <summary>Gives the problems of the settings given, none where they're valid.</summary>
    public static IReadOnlyList<string> Validate(StorageOptions options)
    {
        ArgumentNullException.ThrowIfNull(options);
        return Path.IsPathFullyQualified(options.MachineStorePath)
            ? []
            : [$"The machine store's path, '{options.MachineStorePath}', isn't a full path, so it would depend on the folder the engine runs in."];
    }
}
