// montaflow-probe is the C# part of the language comparison's combined executable: one program carrying every
// infrastructure workload, so the comparison measures what the selected libraries cost together.
//
//   --version           the repository's VERSION, built in as the assembly's informational version
//   store <database>    the machine store's transaction, through Microsoft.Data.Sqlite
//   mcp                 an MCP server on standard input and output, through ModelContextProtocol.Core
//   yaml <file>...      each configuration file, through SharpYaml
//   lua                 one host call into a Lua function, through C Lua 5.5.1 behind the C shim
//   supervise           the supervision probe, which starts itself again in its tree and burn modes
using System.Reflection;
using Probe.Supervision;
using Probe.Yaml;

if (args.Length < 1)
{
    return Fail("usage: montaflow-probe --version | store <database> | mcp | yaml <file>... | lua | supervise");
}

var arguments = args[1..];
try
{
    switch (args[0])
    {
        case "--version":
            Console.WriteLine(typeof(Program).Assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()!.InformationalVersion);
            return 0;
        case "store":
            return arguments.Length == 1 ? StoreMode.Run(arguments[0]) : Fail("store takes one database path");
        case "mcp":
            return await McpMode.RunAsync();
        case "yaml":
            return SharpYamlLoader.Run(arguments);
        case "lua":
            return LuaMode.Run();
        case "supervise":
            return SupervisionProbe.Supervise();
        case "tree":
            return SupervisionProbe.Tree();
        case "burn":
            return SupervisionProbe.Burn(arguments);
        default:
            return Fail($"unknown mode \"{args[0]}\"");
    }
}
catch (Exception failure) when (failure is InvalidOperationException or IOException or DllNotFoundException or Microsoft.Data.Sqlite.SqliteException)
{
    Console.Error.WriteLine($"{args[0]}: {failure.Message}");
    return 1;
}

static int Fail(string message)
{
    Console.Error.WriteLine(message);
    return 2;
}
