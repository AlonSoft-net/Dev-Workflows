using AlonSoft.DevWorkflows.Contracts.Versions;
using AlonSoft.DevWorkflows.Core.Features.Versions;

namespace AlonSoft.DevWorkflows.Storage.Tests.Support;

/// <summary>Reads the test's engine version, and records whether a process held the lock file given alone at the first read.</summary>
internal sealed class LockCheckingVersionReader(string lockPath) : IEngineVersionReader
{
    private bool? firstReadHeldAlone;

    public bool FirstReadHeldAlone => firstReadHeldAlone ?? throw new InvalidOperationException("The version was never read.");

    public EngineVersionResult Read()
    {
        firstReadHeldAlone ??= IsHeldAlone();
        return new EngineVersionResult(TestMachineStore.EngineVersion);
    }

    private bool IsHeldAlone()
    {
        try
        {
            using FileStream shared = new(lockPath, FileMode.Open, FileAccess.Read, FileShare.Read);
            return false;
        }
        catch (IOException exception) when (exception is not FileNotFoundException)
        {
            return true;
        }
    }
}
