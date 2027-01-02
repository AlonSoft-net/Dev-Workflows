namespace AlonSoft.DevWorkflows.Storage;

/// <summary>Checks the storage's settings, where the storage uses them, so a command that uses none runs whatever they are.</summary>
internal static class StorageOptionsValidator
{
    /// <summary>Gives the problems of the machine store's path, none where it's valid.</summary>
    public static IReadOnlyList<string> ValidateMachineStorePath(string path) =>
        Path.IsPathFullyQualified(path)
            ? []
            : [$"The machine store's path, '{path}', isn't a full path, so it would depend on the folder the engine runs in. " +
               $"{StorageOptions.MachineStoreVariable} names a full path where it's set."];
}
