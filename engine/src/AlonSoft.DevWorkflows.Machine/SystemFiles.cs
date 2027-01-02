using System.Globalization;
using AlonSoft.DevWorkflows.Core.Infrastructure;

namespace AlonSoft.DevWorkflows.Machine;

/// <summary>Reads the files and folders the kernel gives, as <c>/proc</c>'s, and the counts they hold.</summary>
internal static class SystemFiles
{
    /// <summary>The file's lines.</summary>
    /// <param name="path">The file.</param>
    /// <exception cref="EngineFailureException">The file can't be read, as the exception names.</exception>
    public static string[] ReadLines(string path)
    {
        try
        {
            return File.ReadAllLines(path);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            throw new EngineFailureException($"{path} can't be read: {exception.Message}", exception);
        }
    }

    /// <summary>The folders in the folder given.</summary>
    /// <param name="path">The folder.</param>
    /// <exception cref="EngineFailureException">The folder can't be listed, as the exception names.</exception>
    public static string[] ListFolders(string path)
    {
        try
        {
            return Directory.GetDirectories(path);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            throw new EngineFailureException($"{path} can't be listed: {exception.Message}", exception);
        }
    }

    /// <summary>The count a field of a file gives.</summary>
    /// <param name="value">The field.</param>
    /// <param name="path">The file the field is in.</param>
    /// <param name="content">The line or the file the field is in, which a failure names.</param>
    /// <exception cref="EngineFailureException">The field isn't a count.</exception>
    public static long ParseCount(string value, string path, string content) =>
        long.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out long count)
            ? count
            : throw new EngineFailureException($"{path} gives '{value}' where a count belongs, in '{content}'.");
}
