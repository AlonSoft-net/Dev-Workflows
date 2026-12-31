using System.Reflection;

namespace AlonSoft.DevWorkflows.Tests.Support;

/// <summary>The repository the tests were built from, and the files of it they read.</summary>
public static class TestRepository
{
    /// <summary>The repository's root folder.</summary>
    public static string Root { get; } = typeof(TestRepository).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>()
        .Single(attribute => attribute.Key == "RepositoryRoot").Value
        ?? throw new InvalidOperationException("The test support assembly carries no repository root.");

    /// <summary>The engine's folder, <c>engine/</c>.</summary>
    public static string Engine => Path.Combine(Root, "engine");

    /// <summary>The release's version, as the repository's <c>VERSION</c> gives it.</summary>
    public static string Version => File.ReadAllText(Path.Combine(Root, "VERSION")).Trim();
}
