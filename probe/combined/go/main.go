// montaflow-probe is the Go part of the language comparison's combined executable: one program carrying every
// infrastructure workload, so the comparison measures what the selected libraries cost together.
//
//	--version           the repository's VERSION, built in through -ldflags -X
//	store <database>    the machine store's transaction, through modernc.org/sqlite
//	mcp                 an MCP server on standard input and output, through the official Go SDK
//	yaml <file>...      each configuration file, through go.yaml.in/yaml/v4
//	lua                 one host call into a Lua function, through golua
//	supervise           the supervision probe, which starts itself again in its tree and burn modes
package main

import (
	"fmt"
	"os"

	"montaflow-probe/supervision"
)

// version is the repository's VERSION, which the build sets through -ldflags -X main.version=...
var version = "unset"

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: montaflow-probe --version | store <database> | mcp | yaml <file>... | lua | supervise")
		os.Exit(2)
	}
	switch mode, arguments := os.Args[1], os.Args[2:]; mode {
	case "--version":
		fmt.Println(version)
	case "store":
		if len(arguments) != 1 {
			fail("store takes one database path")
		}
		exitOnError("store", runStore(arguments[0]))
	case "mcp":
		exitOnError("mcp", runMCP())
	case "yaml":
		os.Exit(runYAML(arguments))
	case "lua":
		exitOnError("lua", runLua())
	case "supervise", "tree", "burn":
		supervision.Main()
	default:
		fail(fmt.Sprintf("unknown mode %q", mode))
	}
}

func exitOnError(mode string, err error) {
	if err != nil {
		fmt.Fprintf(os.Stderr, "%s: %v\n", mode, err)
		os.Exit(1)
	}
}

func fail(message string) {
	fmt.Fprintln(os.Stderr, message)
	os.Exit(2)
}
