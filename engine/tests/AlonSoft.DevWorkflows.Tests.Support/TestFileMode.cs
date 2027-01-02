namespace AlonSoft.DevWorkflows.Tests.Support;

/// <summary>Sets a file's mode bits for a test, where the file system keeps them.</summary>
public static class TestFileMode
{
    /// <summary>
    /// Sets the mode given on the file or folder given, and says whether it reads back as set: never on Windows, which
    /// has no mode bits, nor on a file system that ignores them, as a Windows drive mounted in WSL.
    /// </summary>
    public static bool TrySet(string path, UnixFileMode mode)
    {
        if (OperatingSystem.IsWindows())
        {
            return false;
        }

        File.SetUnixFileMode(path, mode);
        return File.GetUnixFileMode(path) == mode;
    }
}
