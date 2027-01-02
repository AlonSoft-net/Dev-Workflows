using System.Collections.Immutable;
using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;

namespace AlonSoft.DevWorkflows.Architecture.Tests;

public sealed class LayerTests
{
    // Each assembly's layer, by the name the design's architecture gives it.
    private static readonly Dictionary<string, Layer> Layers = new(StringComparer.Ordinal)
    {
        ["AlonSoft.DevWorkflows.Contracts"] = Layer.Contracts,
        ["AlonSoft.DevWorkflows.Core"] = Layer.Engine,
        ["AlonSoft.DevWorkflows.Git"] = Layer.Adapter,
        ["AlonSoft.DevWorkflows.Machine"] = Layer.Adapter,
        ["AlonSoft.DevWorkflows.GitHub"] = Layer.Adapter,
        ["AlonSoft.DevWorkflows.Storage"] = Layer.Adapter,
        ["AlonSoft.DevWorkflows.Packages"] = Layer.Adapter,
        ["AlonSoft.DevWorkflows.CommandLine"] = Layer.FrontEnd,
        ["AlonSoft.DevWorkflows.Mcp"] = Layer.FrontEnd,
        ["AlonSoft.DevWorkflows"] = Layer.Program,
    };

    // The packages each assembly may take, so a front end's library stays in its front end.
    private static readonly Dictionary<string, string[]> Packages = new(StringComparer.Ordinal)
    {
        ["AlonSoft.DevWorkflows.Contracts"] = [],
        ["AlonSoft.DevWorkflows.Core"] = [],
        ["AlonSoft.DevWorkflows.Storage"] = ["Microsoft.Data.Sqlite"],
        ["AlonSoft.DevWorkflows.CommandLine"] = ["System.CommandLine"],
        ["AlonSoft.DevWorkflows"] = ["Microsoft.Extensions.DependencyInjection"],
    };

    // The shared framework every assembly runs on, and the only one any takes.
    private const string RuntimeFramework = "Microsoft.NETCore.App";

    // The namespaces whose types the contracts and the engine may use, each with the namespaces under it.
    private static readonly string[] AllowedNamespaceFamilies =
    [
        "System.Buffers", "System.CodeDom.Compiler", "System.Collections", "System.Diagnostics.CodeAnalysis", "System.Globalization",
        "System.Runtime.CompilerServices", "System.Runtime.Versioning", "System.Text", "System.Threading.Channels",
        "System.Threading.Tasks", "Microsoft.Extensions.DependencyInjection", "AlonSoft.DevWorkflows",
    ];

    // The namespaces the contracts and the engine may use without those under them, as LINQ without its expression trees,
    // which construct and invoke by reflection.
    private static readonly string[] AllowedNamespaces = ["System.Linq"];

    // The types the contracts and the engine may use of the namespaces that hold the machine's types beside their own,
    // the reflection types among them those the source-generated JSON code reflects over its own types with.
    private static readonly string[] AllowedTypes =
    [
        "System.Diagnostics.ConditionalAttribute", "System.Diagnostics.DebuggableAttribute",
        "System.Diagnostics.DebuggerBrowsableAttribute", "System.Diagnostics.DebuggerBrowsableState",
        "System.Diagnostics.DebuggerDisplayAttribute", "System.Diagnostics.DebuggerHiddenAttribute",
        "System.Diagnostics.DebuggerNonUserCodeAttribute", "System.Diagnostics.DebuggerStepThroughAttribute",
        "System.Diagnostics.StackTraceHiddenAttribute", "System.Diagnostics.UnreachableException",
        "System.IO.BinaryReader", "System.IO.BinaryWriter", "System.IO.BufferedStream", "System.IO.EndOfStreamException",
        "System.IO.InvalidDataException", "System.IO.IOException", "System.IO.MemoryStream", "System.IO.Path", "System.IO.SeekOrigin",
        "System.IO.Stream", "System.IO.StreamReader", "System.IO.StreamWriter", "System.IO.StringReader", "System.IO.StringWriter",
        "System.IO.TextReader", "System.IO.TextWriter", "System.Net.WebUtility",
        "System.Reflection.Assembly", "System.Reflection.AssemblyCompanyAttribute", "System.Reflection.AssemblyConfigurationAttribute",
        "System.Reflection.AssemblyFileVersionAttribute", "System.Reflection.AssemblyInformationalVersionAttribute",
        "System.Reflection.AssemblyMetadataAttribute", "System.Reflection.AssemblyName", "System.Reflection.AssemblyProductAttribute",
        "System.Reflection.AssemblyTitleAttribute", "System.Reflection.AssemblyVersionAttribute", "System.Reflection.Binder",
        "System.Reflection.BindingFlags", "System.Reflection.ConstructorInfo", "System.Reflection.CustomAttributeExtensions",
        "System.Reflection.DefaultMemberAttribute", "System.Reflection.ICustomAttributeProvider", "System.Reflection.ParameterModifier",
        "System.Reflection.PropertyInfo",
        "System.Threading.CancellationToken", "System.Threading.CancellationTokenRegistration",
        "System.Threading.CancellationTokenSource", "System.Threading.Interlocked", "System.Threading.LazyInitializer",
        "System.Threading.LazyThreadSafetyMode", "System.Threading.Lock", "System.Threading.Monitor", "System.Threading.SemaphoreSlim",
        "System.Threading.Volatile",

        // The types the compiler emits for the language's own constructs: a collection expression's list, an await in a
        // finally block, and an in or ref readonly signature.
        "System.Runtime.InteropServices.CollectionsMarshal", "System.Runtime.ExceptionServices.ExceptionDispatchInfo",
        "System.Runtime.InteropServices.InAttribute",
    ];

    // The namespace of the language's own types, which the contracts and the engine take but for the machine's types and
    // members, refused by name. Its other types are the engine's, the runtime's own GC among them.
    private const string SystemNamespace = "System";

    // The types of the namespaces allowed that reach the application's settings, the process's environment, the console
    // or the platform, or construct a type they're given by reflection.
    private static readonly string[] MachineTypes =
    [
        "System.Activator", "System.AppContext", "System.AppDomain", "System.Console", "System.Environment", "System.OperatingSystem",
        "Microsoft.Extensions.DependencyInjection.ActivatorUtilities",
    ];

    // The members of the types allowed that read the machine: a path resolved against the current or the temporary
    // folder, whether a path exists, an assembly loaded from a path or by its name, a type found by its name, a member
    // invoked by reflection, the machine's time zones and its clock, which the engine reads through an interface of its
    // infrastructure.
    private static readonly (string Type, string Member)[] MachineMembers =
    [
        ("System.IO.Path", "GetFullPath"), ("System.IO.Path", "GetTempPath"), ("System.IO.Path", "GetTempFileName"),
        ("System.IO.Path", "Exists"), ("System.Reflection.Assembly", "Load"), ("System.Reflection.Assembly", "LoadFile"),
        ("System.Reflection.Assembly", "LoadFrom"), ("System.Reflection.Assembly", "UnsafeLoadFrom"),
        ("System.Reflection.Assembly", "GetType"), ("System.Reflection.AssemblyName", "GetAssemblyName"), ("System.Type", "GetType"),
        ("System.Type", "GetTypeFromCLSID"), ("System.Type", "GetTypeFromProgID"), ("System.Type", "InvokeMember"),
        ("System.Delegate", "CreateDelegate"),
        ("System.TimeZoneInfo", "get_Local"), ("System.TimeZoneInfo", "FindSystemTimeZoneById"),
        ("System.TimeZoneInfo", "TryFindSystemTimeZoneById"), ("System.TimeZoneInfo", "GetSystemTimeZones"),
        ("System.Reflection.ConstructorInfo", "Invoke"), ("System.Reflection.PropertyInfo", "GetValue"),
        ("System.Reflection.PropertyInfo", "SetValue"), ("System.DateTime", "get_Now"), ("System.DateTime", "get_Today"),
        ("System.DateTime", "get_UtcNow"), ("System.DateTimeOffset", "get_Now"), ("System.DateTimeOffset", "get_UtcNow"),
        ("System.TimeProvider", "get_System"),
    ];

    // The members of the types allowed that open a file by the path they're given first.
    private static readonly (string Type, string Member)[] NameTakingMembers =
    [
        ("System.IO.StreamReader", ".ctor"), ("System.IO.StreamWriter", ".ctor"),
    ];

    [Fact]
    public void EveryAssemblyHasALayer()
    {
        string[] unplaced = [.. SourceAssembly.ReadAll().Select(assembly => assembly.Name).Where(name => !Layers.ContainsKey(name))];

        Assert.True(unplaced.Length == 0, $"These assemblies have no layer in the architecture: {string.Join(", ", unplaced)}.");
    }

    [Fact]
    public void EveryAssemblyReferencesOnlyWhatItsLayerAllows()
    {
        string[] problems =
        [
            .. Placed().SelectMany(assembly => assembly.ProjectReferences
                .Where(reference => !Allows(Layers[assembly.Name], reference))
                .Select(reference => $"{assembly.Name}, {Layers[assembly.Name]}, references {reference}")),
        ];

        Assert.True(problems.Length == 0, $"References the layers don't allow: {string.Join("; ", problems)}.");
    }

    [Fact]
    public void EveryAssemblyTakesOnlyItsPackagesAndTheRuntime()
    {
        string[] problems =
        [
            .. SourceAssembly.ReadAll().SelectMany(assembly => assembly.PackageReferences
                .Where(package => !Packages.TryGetValue(assembly.Name, out string[]? allowed)
                    || !allowed.Contains(package, StringComparer.Ordinal))
                .Select(package => $"{assembly.Name} takes {package}")
                .Concat(assembly.FrameworkReferences
                    .Where(framework => framework != RuntimeFramework)
                    .Select(framework => $"{assembly.Name} takes the shared framework {framework}"))),
        ];

        Assert.True(
            problems.Length == 0,
            $"Packages and frameworks the architecture doesn't give these assemblies: {string.Join("; ", problems)}.");
    }

    [Fact]
    public void EveryAssemblyUsesOnlyTheRuntimeAndWhatItsLayerAndPackagesAllow()
    {
        HashSet<string> runtime =
        [
            .. Directory.GetFiles(Path.GetDirectoryName(typeof(object).Assembly.Location)!, "*.dll")
                .Select(Path.GetFileNameWithoutExtension)
                .OfType<string>(),
        ];
        IReadOnlyList<SourceAssembly> assemblies = SourceAssembly.ReadAll();
        Dictionary<string, string> projects = assemblies.ToDictionary(
            assembly => Path.GetFileNameWithoutExtension(assembly.Location),
            assembly => assembly.Name);

        string[] problems =
        [
            .. Placed().SelectMany(assembly => ReadAssemblyReferences(assembly.Location)
                .Where(reference => !runtime.Contains(reference)
                    && !(projects.TryGetValue(reference, out string? project) && MayUse(Layers[assembly.Name], project))
                    && !(Packages.TryGetValue(assembly.Name, out string[]? allowed) && allowed.Contains(reference, StringComparer.Ordinal)))
                .Select(reference => $"{assembly.Name} uses {reference}")),
        ];

        Assert.True(problems.Length == 0, $"Assemblies the architecture doesn't give these assemblies: {string.Join("; ", problems)}.");
    }

    [Fact]
    public void TheContractsAndTheEngineUseNothingOfTheMachine()
    {
        string[] problems =
        [
            .. Placed()
                .Where(assembly => Layers[assembly.Name] is Layer.Contracts or Layer.Engine)
                .SelectMany(assembly => ReadMachineUses(assembly.Location).Select(use => $"{assembly.Name} {use}")),
        ];

        Assert.True(problems.Length == 0, $"Uses of the machine, which only an adapter makes: {string.Join("; ", problems)}.");
    }

    private static IEnumerable<SourceAssembly> Placed() => SourceAssembly.ReadAll().Where(assembly => Layers.ContainsKey(assembly.Name));

    // Whether an assembly of the layer given may reference the assembly named.
    private static bool Allows(Layer layer, string reference) => layer switch
    {
        Layer.Contracts => false,
        Layer.Engine => reference == "AlonSoft.DevWorkflows.Contracts",
        Layer.Adapter or Layer.FrontEnd => reference == "AlonSoft.DevWorkflows.Core",
        Layer.Program => Layers.TryGetValue(reference, out Layer referenced) && referenced != Layer.Program,
        _ => false,
    };

    // Whether an assembly of the layer given may use the assembly named: one it may reference, or one that those may use,
    // as a front end uses the contracts the engine's operations take and return.
    private static bool MayUse(Layer layer, string reference) =>
        Allows(layer, reference) || Layers.Keys.Any(direct => Allows(layer, direct) && MayUse(Layers[direct], reference));

    // The names of the assemblies an assembly's metadata references.
    private static string[] ReadAssemblyReferences(string location)
    {
        using FileStream stream = File.OpenRead(location);
        using PEReader portableExecutable = new(stream);
        MetadataReader metadata = portableExecutable.GetMetadataReader();

        return [.. metadata.AssemblyReferences.Select(handle => metadata.GetString(metadata.GetAssemblyReference(handle).Name))];
    }

    // What an assembly's metadata shows it uses of the machine: a type the contracts and the engine don't take, the
    // machine's types and members among those they do, the members that open a file by a path or find a type by a name
    // they're given, the types and members that construct or invoke by reflection, and native code it calls. It guards
    // against using the machine by accident: code that walks an assembly's types by reflection to reach one is beyond what
    // metadata shows.
    private static string[] ReadMachineUses(string location)
    {
        using FileStream stream = File.OpenRead(location);
        using PEReader portableExecutable = new(stream);
        MetadataReader metadata = portableExecutable.GetMetadataReader();
        List<string> uses = [];

        foreach (TypeReferenceHandle handle in metadata.TypeReferences)
        {
            string type = FullName(metadata, handle);
            string outermost = OutermostName(metadata, handle);
            string space = Namespace(metadata, handle);
            if (MachineTypes.Contains(outermost, StringComparer.Ordinal))
            {
                uses.Add($"uses {type}, of the machine");
            }
            else if (space != SystemNamespace
                && !AllowedNamespaces.Contains(space, StringComparer.Ordinal)
                && !AllowedNamespaceFamilies.Any(family => space == family || space.StartsWith(family + ".", StringComparison.Ordinal))
                && !AllowedTypes.Contains(outermost, StringComparer.Ordinal))
            {
                uses.Add($"uses {type}, which isn't among the types the contracts and the engine take");
            }
        }

        foreach (MemberReferenceHandle handle in metadata.MemberReferences)
        {
            MemberReference member = metadata.GetMemberReference(handle);
            if (member.Parent.Kind != HandleKind.TypeReference)
            {
                continue;
            }

            string type = FullName(metadata, (TypeReferenceHandle)member.Parent);
            string name = metadata.GetString(member.Name);
            if (MachineMembers.Contains((type, name)))
            {
                uses.Add($"calls {type}.{name}");
            }
            else if (NameTakingMembers.Contains((type, name)) && TakesStringFirst(member))
            {
                uses.Add($"calls {type}.{name} with a path or a name");
            }
        }

        if (metadata.GetTableRowCount(TableIndex.ImplMap) > 0)
        {
            uses.Add("calls native code");
        }

        return [.. uses];
    }

    // Whether a method's first parameter is a string, as a member that takes a path or a name has it.
    private static bool TakesStringFirst(MemberReference member)
    {
        if (member.GetKind() != MemberReferenceKind.Method)
        {
            return false;
        }

        MethodSignature<bool> signature = member.DecodeMethodSignature(new StringTypeProvider(), null);
        return signature.ParameterTypes.Length > 0 && signature.ParameterTypes[0];
    }

    // A type's full name, a nested type's after the type it's declared in.
    private static string FullName(MetadataReader metadata, TypeReferenceHandle handle)
    {
        TypeReference reference = metadata.GetTypeReference(handle);
        return reference.ResolutionScope.Kind == HandleKind.TypeReference
            ? $"{FullName(metadata, (TypeReferenceHandle)reference.ResolutionScope)}+{metadata.GetString(reference.Name)}"
            : $"{metadata.GetString(reference.Namespace)}.{metadata.GetString(reference.Name)}";
    }

    // The full name of a type, or of the outermost type a nested type is declared in.
    private static string OutermostName(MetadataReader metadata, TypeReferenceHandle handle)
    {
        TypeReference reference = metadata.GetTypeReference(handle);
        return reference.ResolutionScope.Kind == HandleKind.TypeReference
            ? OutermostName(metadata, (TypeReferenceHandle)reference.ResolutionScope)
            : $"{metadata.GetString(reference.Namespace)}.{metadata.GetString(reference.Name)}";
    }

    // A type's namespace, a nested type's that of the type it's declared in.
    private static string Namespace(MetadataReader metadata, TypeReferenceHandle handle)
    {
        TypeReference reference = metadata.GetTypeReference(handle);
        return reference.ResolutionScope.Kind == HandleKind.TypeReference
            ? Namespace(metadata, (TypeReferenceHandle)reference.ResolutionScope)
            : metadata.GetString(reference.Namespace);
    }

    // Decodes a signature's types as whether each is a string.
    private sealed class StringTypeProvider : ISignatureTypeProvider<bool, object?>
    {
        public bool GetPrimitiveType(PrimitiveTypeCode typeCode) => typeCode == PrimitiveTypeCode.String;

        public bool GetArrayType(bool elementType, ArrayShape shape) => false;

        public bool GetByReferenceType(bool elementType) => false;

        public bool GetFunctionPointerType(MethodSignature<bool> signature) => false;

        public bool GetGenericInstantiation(bool genericType, ImmutableArray<bool> typeArguments) => false;

        public bool GetGenericMethodParameter(object? genericContext, int index) => false;

        public bool GetGenericTypeParameter(object? genericContext, int index) => false;

        public bool GetModifiedType(bool modifier, bool unmodifiedType, bool isRequired) => unmodifiedType;

        public bool GetPinnedType(bool elementType) => false;

        public bool GetPointerType(bool elementType) => false;

        public bool GetSZArrayType(bool elementType) => false;

        public bool GetTypeFromDefinition(MetadataReader reader, TypeDefinitionHandle handle, byte rawTypeKind) => false;

        public bool GetTypeFromReference(MetadataReader reader, TypeReferenceHandle handle, byte rawTypeKind) => false;

        public bool GetTypeFromSpecification(
            MetadataReader reader, object? genericContext, TypeSpecificationHandle handle, byte rawTypeKind) => false;
    }
}
