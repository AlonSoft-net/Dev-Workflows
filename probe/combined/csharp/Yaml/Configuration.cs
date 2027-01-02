using System.Globalization;

namespace Probe.Yaml;

// The typed model the engine owns, bound from the node tree by the engine's own rules, whatever library parsed it.

public sealed class Configuration
{
    public int SchemaVersion { get; set; }
    public string ProjectName { get; set; } = "";
    public string EngineVersion { get; set; } = "";
    public Dictionary<string, HostSettings> Hosts { get; } = new(StringComparer.Ordinal);
    public Dictionary<string, Dictionary<string, Step>> Groups { get; } = new(StringComparer.Ordinal);
    public Dictionary<string, Workflow> Workflows { get; } = new(StringComparer.Ordinal);
    public PolicySettings Policies { get; } = new();
}

public sealed class HostSettings
{
    public string Provider { get; set; } = "";
    public string? Repository { get; set; }
}

public sealed class Workflow
{
    public string? Extends { get; set; }
    public string? Description { get; set; }
    public Hooks Hooks { get; set; } = new();
    public Dictionary<string, Step> Steps { get; } = new(StringComparer.Ordinal);
}

public sealed class Hooks
{
    public List<string> Before { get; } = [];
    public List<string> OnFailure { get; } = [];
    public List<string> Finally { get; } = [];
    public int Count => Before.Count + OnFailure.Count + Finally.Count;
}

public sealed class Step
{
    public string? Uses { get; set; }
    public List<string> Needs { get; } = [];
    public string? Before { get; set; }
    public bool? Enabled { get; set; }
    public Dictionary<string, object?> With { get; } = new(StringComparer.Ordinal);
    public Condition? When { get; set; }
    public Hooks Hooks { get; set; } = new();
}

public sealed record Condition(string Operator, string? Fact, IReadOnlyList<Condition> Operands);

public sealed class PolicySettings
{
    public string? ProtectedBranch { get; set; }
    public Dictionary<string, Policy> Destinations { get; } = new(StringComparer.Ordinal);
}

public sealed class Policy
{
    public List<(string Role, int Count)> Approvals { get; } = [];
    public bool DistinctApprovers { get; set; }
    public List<string> Requires { get; } = [];
}

/// <summary>
/// Rejects what the subset excludes, then binds and validates. Every error names the file, the line, the column and
/// the property's path.
/// </summary>
public sealed class ConfigurationReader(string file)
{
    public const int MaxDepth = 32;
    public const int MaxScalarLength = 64 * 1024;

    public Configuration Read(NodeStream stream)
    {
        if (stream.Directives > 0) throw Fail(1, 1, "", "a directive is outside the subset");
        if (stream.Documents.Count != 1) throw Fail(1, 1, "", $"the file holds {stream.Documents.Count} documents, and the subset takes exactly one");
        var root = stream.Documents[0];
        CheckSubset(root, "", 1);
        var configuration = new Configuration();
        foreach (var (key, value, path) in Entries(root, ""))
        {
            switch (key)
            {
                case "schemaVersion": configuration.SchemaVersion = Integer(value, path); break;
                case "project": foreach (var (k, v, p) in Entries(value, path)) { if (k == "name") configuration.ProjectName = Text(v, p); else throw Unknown(v, p); } break;
                case "engine": foreach (var (k, v, p) in Entries(value, path)) { if (k == "version") configuration.EngineVersion = Text(v, p); else throw Unknown(v, p); } break;
                case "hosts":
                    foreach (var (name, hostNode, hostPath) in Entries(value, path))
                    {
                        var host = new HostSettings();
                        foreach (var (k, v, p) in Entries(hostNode, hostPath))
                        {
                            if (k == "provider") host.Provider = Text(v, p);
                            else if (k == "repository") host.Repository = Text(v, p);
                            else throw Unknown(v, p);
                        }
                        configuration.Hosts[name] = host;
                    }
                    break;
                case "groups":
                    foreach (var (name, groupNode, groupPath) in Entries(value, path))
                    {
                        var steps = new Dictionary<string, Step>(StringComparer.Ordinal);
                        foreach (var (k, v, p) in Entries(groupNode, groupPath)) { if (k == "steps") BindSteps(v, p, steps); else throw Unknown(v, p); }
                        configuration.Groups[name] = steps;
                    }
                    break;
                case "workflows":
                    foreach (var (name, workflowNode, workflowPath) in Entries(value, path)) configuration.Workflows[name] = BindWorkflow(workflowNode, workflowPath);
                    break;
                case "policies":
                    foreach (var (k, v, p) in Entries(value, path))
                    {
                        if (k == "source") { foreach (var (sk, sv, sp) in Entries(v, p)) { if (sk == "protectedBranch") configuration.Policies.ProtectedBranch = Text(sv, sp); else throw Unknown(sv, sp); } }
                        else configuration.Policies.Destinations[k] = BindPolicy(v, p);
                    }
                    break;
                default: throw Unknown(value, path);
            }
        }

        Validate(configuration, root);
        return configuration;
    }

    private void CheckSubset(Node node, string path, int depth)
    {
        if (depth > MaxDepth) throw Fail(node, path, $"the nesting is deeper than {MaxDepth}");
        if (node.Kind == NodeKind.Alias) throw Fail(node, path, "an alias is outside the subset");
        if (node.Anchor is not null) throw Fail(node, path, "an anchor is outside the subset");
        if (node.Tag is not null) throw Fail(node, path, "a tag is outside the subset");
        switch (node.Kind)
        {
            case NodeKind.Scalar:
                if (node.Value!.Length > MaxScalarLength) throw Fail(node, path, $"a scalar is longer than {MaxScalarLength} characters");
                break;
            case NodeKind.Mapping:
                if (node.Flow) throw Fail(node, path, "a flow mapping is outside the subset");
                var seen = new HashSet<string>(StringComparer.Ordinal);
                foreach (var (key, value) in node.Entries)
                {
                    if (key.Kind != NodeKind.Scalar || key.Anchor is not null || key.Tag is not null) throw Fail(key, path, "a key must be a scalar");
                    if (key.Plain && key.Value == "<<") throw Fail(key, path, "a merge key is outside the subset");
                    var childPath = Join(path, key.Value!);
                    if (!seen.Add(key.Value!)) throw Fail(key, childPath, "the key is repeated");
                    CheckSubset(value, childPath, depth + 1);
                }
                break;
            case NodeKind.Sequence:
                for (var index = 0; index < node.Items.Count; index++)
                {
                    var item = node.Items[index];
                    if (node.Flow && item.Kind != NodeKind.Scalar) throw Fail(item, $"{path}[{index}]", "a flow sequence holds scalars alone");
                    CheckSubset(item, $"{path}[{index}]", depth + 1);
                }
                break;
        }
    }

    private Workflow BindWorkflow(Node node, string path)
    {
        var workflow = new Workflow();
        foreach (var (k, v, p) in Entries(node, path))
        {
            switch (k)
            {
                case "extends": workflow.Extends = Text(v, p); break;
                case "description": workflow.Description = Text(v, p); break;
                case "hooks": workflow.Hooks = BindHooks(v, p); break;
                case "steps": BindSteps(v, p, workflow.Steps); break;
                default: throw Unknown(v, p);
            }
        }
        return workflow;
    }

    private void BindSteps(Node node, string path, Dictionary<string, Step> steps)
    {
        foreach (var (name, stepNode, stepPath) in Entries(node, path))
        {
            var step = new Step();
            foreach (var (k, v, p) in Entries(stepNode, stepPath))
            {
                switch (k)
                {
                    case "uses": step.Uses = Text(v, p); break;
                    case "needs": step.Needs.AddRange(Names(v, p)); break;
                    case "before": step.Before = Text(v, p); break;
                    case "enabled": step.Enabled = Boolean(v, p); break;
                    case "with": foreach (var (wk, wv, wp) in Entries(v, p)) step.With[wk] = Resolve(wv, wp); break;
                    case "when": step.When = BindCondition(v, p); break;
                    case "hooks": step.Hooks = BindHooks(v, p); break;
                    default: throw Unknown(v, p);
                }
            }
            steps[name] = step;
        }
    }

    private Hooks BindHooks(Node node, string path)
    {
        var hooks = new Hooks();
        foreach (var (k, v, p) in Entries(node, path))
        {
            var list = k switch { "before" => hooks.Before, "onFailure" => hooks.OnFailure, "finally" => hooks.Finally, _ => throw Unknown(v, p) };
            var items = Sequence(v, p);
            for (var index = 0; index < items.Count; index++)
            {
                var itemPath = $"{p}[{index}]";
                foreach (var (hk, hv, hp) in Entries(items[index], itemPath)) { if (hk == "uses") list.Add(Text(hv, hp)); else throw Unknown(hv, hp); }
            }
        }
        return hooks;
    }

    private Condition BindCondition(Node node, string path)
    {
        if (node.Kind == NodeKind.Scalar) return new Condition("fact", Text(node, path), []);
        var entries = Entries(node, path).ToList();
        if (entries.Count != 1) throw Fail(node, path, "a condition has exactly one operator");
        var (op, operand, operandPath) = entries[0];
        return op switch
        {
            "all" or "any" => new Condition(op, null, Sequence(operand, operandPath).Select((item, index) => BindCondition(item, $"{operandPath}[{index}]")).ToList()),
            "not" => new Condition(op, null, [BindCondition(operand, operandPath)]),
            _ => throw Unknown(operand, operandPath),
        };
    }

    private Policy BindPolicy(Node node, string path)
    {
        var policy = new Policy();
        foreach (var (k, v, p) in Entries(node, path))
        {
            switch (k)
            {
                case "approvals":
                    var items = Sequence(v, p);
                    for (var index = 0; index < items.Count; index++)
                    {
                        string? role = null; int count = 1;
                        foreach (var (ak, av, ap) in Entries(items[index], $"{p}[{index}]"))
                        {
                            if (ak == "role") role = Text(av, ap);
                            else if (ak == "count") count = Integer(av, ap);
                            else throw Unknown(av, ap);
                        }
                        policy.Approvals.Add((role ?? throw Fail(items[index], $"{p}[{index}]", "an approval names its role"), count));
                    }
                    break;
                case "distinctApprovers": policy.DistinctApprovers = Boolean(v, p); break;
                case "requires": policy.Requires.AddRange(Names(v, p)); break;
                default: throw Unknown(v, p);
            }
        }
        return policy;
    }

    private void Validate(Configuration configuration, Node root)
    {
        if (configuration.SchemaVersion != 1) throw Fail(root, "schemaVersion", $"the schema version is {configuration.SchemaVersion}, and this engine reads version 1");
        if (configuration.ProjectName.Length == 0) throw Fail(root, "project.name", "the project names itself");
        if (configuration.EngineVersion.Length == 0) throw Fail(root, "engine.version", "the engine's version is required");
        foreach (var (name, workflow) in configuration.Workflows)
        {
            foreach (var (stepName, step) in workflow.Steps)
            {
                if (workflow.Extends is null && step.Uses is null) throw Fail(root, $"workflows.{name}.steps.{stepName}", "a step of a workflow that extends none names what it uses");
                foreach (var need in step.Needs)
                {
                    if (workflow.Extends is null && !workflow.Steps.ContainsKey(need)) throw Fail(root, $"workflows.{name}.steps.{stepName}.needs", $"the step needs '{need}', which the workflow doesn't hold");
                }
            }
        }
    }

    // The engine's own scalar rules: the YAML 1.2 core schema's null, booleans and decimal integers, for plain scalars
    // alone. A quoted scalar is always text.
    private object? Resolve(Node node, string path)
    {
        if (node.Kind != NodeKind.Scalar) throw Fail(node, path, "a value here is a scalar");
        var text = node.Value!;
        if (!node.Plain) return text;
        if (text is "" or "~" or "null") return null;
        if (text is "true") return true;
        if (text is "false") return false;
        if (IsDecimal(text)) return long.Parse(text, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture);
        return text;
    }

    private static bool IsDecimal(string text)
    {
        var start = text.Length > 0 && (text[0] == '-' || text[0] == '+') ? 1 : 0;
        if (start == text.Length || text.Length - start > 18) return false;
        for (var index = start; index < text.Length; index++) if (!char.IsAsciiDigit(text[index])) return false;
        return true;
    }

    private string Text(Node node, string path) => Resolve(node, path) switch
    {
        string text => text,
        null => throw Fail(node, path, "a text is required, and the value is null"),
        var other => throw Fail(node, path, $"a text is required, and the value is {Describe(other)}; quote it to make it text"),
    };

    private int Integer(Node node, string path) => Resolve(node, path) is long value && value is >= int.MinValue and <= int.MaxValue
        ? (int)value
        : throw Fail(node, path, $"an integer is required, and the value is '{node.Value}'");

    private bool Boolean(Node node, string path) => Resolve(node, path) is bool value
        ? value
        : throw Fail(node, path, $"true or false is required, and the value is '{node.Value}'");

    private List<string> Names(Node node, string path) => node.Kind == NodeKind.Sequence
        ? node.Items.Select((item, index) => Text(item, $"{path}[{index}]")).ToList()
        : [Text(node, path)];

    private List<Node> Sequence(Node node, string path) => node.Kind == NodeKind.Sequence ? node.Items : throw Fail(node, path, "a sequence is required");

    private IEnumerable<(string Key, Node Value, string Path)> Entries(Node node, string path)
    {
        if (node.Kind != NodeKind.Mapping) throw Fail(node, path, "a mapping is required");
        foreach (var (key, value) in node.Entries) yield return (key.Value!, value, Join(path, key.Value!));
    }

    private static string Describe(object value) => value switch { bool b => b ? "true" : "false", long l => l.ToString(CultureInfo.InvariantCulture), _ => value.ToString() ?? "" };

    private static string Join(string path, string key) => path.Length == 0 ? key : $"{path}.{key}";

    private ConfigurationException Unknown(Node node, string path) => Fail(node, path, "the property is unknown");

    private ConfigurationException Fail(Node node, string path, string message) => Fail(node.Line, node.Column, path, message);

    private ConfigurationException Fail(int line, int column, string path, string message) =>
        new($"{file}:{line}:{column}: {(path.Length == 0 ? "" : path + ": ")}{message}");
}

/// <summary>The probe's entry point, which each library's program calls with its loader.</summary>
public static class ProbeMain
{
    public static int Run(string[] args, Func<string, string, NodeStream> load)
    {
        var failed = false;
        foreach (var file in args)
        {
            var name = Path.GetFileName(file);
            try
            {
                var text = File.ReadAllText(file);
                var configuration = new ConfigurationReader(name).Read(load(text, name));
                var steps = configuration.Workflows.Values.Sum(workflow => workflow.Steps.Count);
                var hooks = configuration.Workflows.Values.Sum(workflow => workflow.Hooks.Count + workflow.Steps.Values.Sum(step => step.Hooks.Count));
                var conditions = configuration.Workflows.Values.Sum(workflow => workflow.Steps.Values.Count(step => step.When is not null));
                var settings = configuration.Workflows.Values.Sum(workflow => workflow.Steps.Values.Sum(step => step.With.Count));
                Console.WriteLine($"yaml: {name}: project {configuration.ProjectName}, workflows {configuration.Workflows.Count}, steps {steps}, hooks {hooks}, conditions {conditions}, settings {settings}, groups {configuration.Groups.Count}, policies {configuration.Policies.Destinations.Count}");
            }
            catch (ConfigurationException exception)
            {
                failed = true;
                Console.WriteLine($"error: {exception.Message}");
            }
            catch (Exception exception)
            {
                failed = true;
                Console.WriteLine($"error: {name}: the library refused it: {exception.GetType().Name}: {exception.Message.ReplaceLineEndings(" ")}");
            }
        }
        return failed ? 1 : 0;
    }
}
