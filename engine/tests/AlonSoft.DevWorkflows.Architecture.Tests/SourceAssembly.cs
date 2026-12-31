using System.Text.Json;
using System.Xml.Linq;
using AlonSoft.DevWorkflows.Tests.Support;

namespace AlonSoft.DevWorkflows.Architecture.Tests;

/// <summary>
/// An assembly of the engine's sources: its project's name, the projects, packages and shared frameworks the project
/// references directly, and the assembly its build wrote.
/// </summary>
/// <remarks>
/// The references are read from the restore's record of the evaluated project, its <c>project.assets.json</c>, so a
/// reference a shared props or targets file adds is among them, and a package the SDK adds by itself is left out. The
/// assembly is the one built in the configuration the tests were built in: this test's project builds every project of
/// the sources before itself.
/// </remarks>
internal sealed record SourceAssembly(
    string Name,
    string Location,
    IReadOnlyList<string> ProjectReferences,
    IReadOnlyList<string> PackageReferences,
    IReadOnlyList<string> FrameworkReferences)
{
    /// <summary>Reads every project under the engine's <c>src/</c>, in the order of their names.</summary>
    public static IReadOnlyList<SourceAssembly> ReadAll()
    {
        string sources = Path.Combine(TestRepository.Engine, "src");
        string configuration = Path.GetFileName(Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory));

        return [.. Directory.GetFiles(sources, "*.csproj", SearchOption.AllDirectories)
            .Order(StringComparer.Ordinal)
            .Select(projectFile => Read(projectFile, configuration))];
    }

    private static SourceAssembly Read(string projectFile, string configuration)
    {
        string name = Path.GetFileNameWithoutExtension(projectFile);
        string assemblyName = XDocument.Load(projectFile).Descendants("AssemblyName")
            .Select(element => element.Value)
            .SingleOrDefault() ?? name;
        string artifacts = Path.Combine(TestRepository.Engine, "artifacts");

        using JsonDocument assets = JsonDocument.Parse(File.ReadAllText(Path.Combine(artifacts, "obj", name, "project.assets.json")));
        JsonElement project = assets.RootElement.GetProperty("project");
        JsonElement framework = project.GetProperty("frameworks").EnumerateObject().Single().Value;
        JsonElement restored = project.GetProperty("restore").GetProperty("frameworks").EnumerateObject().Single().Value;

        return new SourceAssembly(
            name,
            Path.Combine(artifacts, "bin", name, configuration, assemblyName + ".dll"),
            [.. Properties(restored, "projectReferences").Select(reference => Path.GetFileNameWithoutExtension(reference.Name))],
            [.. Properties(framework, "dependencies")
                .Where(dependency => dependency.Value.GetProperty("target").GetString() == "Package"
                    && !(dependency.Value.TryGetProperty("autoReferenced", out JsonElement automatic) && automatic.GetBoolean()))
                .Select(dependency => dependency.Name)],
            [.. Properties(framework, "frameworkReferences").Select(reference => reference.Name)]);
    }

    private static IEnumerable<JsonProperty> Properties(JsonElement element, string name) =>
        element.TryGetProperty(name, out JsonElement value) ? value.EnumerateObject() : [];
}
