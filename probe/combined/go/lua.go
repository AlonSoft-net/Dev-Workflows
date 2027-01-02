package main

import (
	"fmt"
	"io"
	"os"
	"time"

	"github.com/arnodel/golua/lib"
	"github.com/arnodel/golua/lib/base"
	"github.com/arnodel/golua/lib/mathlib"
	"github.com/arnodel/golua/lib/packagelib"
	"github.com/arnodel/golua/lib/stringlib"
	"github.com/arnodel/golua/lib/tablelib"
	"github.com/arnodel/golua/lib/utf8lib"
	rt "github.com/arnodel/golua/runtime"
)

// summarizeSource is the rules file's script, one line, as the comparison gives it.
const summarizeSource = `function summarize(input) local total = 0 for _, value in ipairs(input.values) do total = total + value end ` +
	`return { total = total, label = input.name .. ":" .. #input.values } end`

// runLua starts a Lua state with B2's restricted libraries, loads summarize, calls it with a table the host builds and
// reads the result table back.
func runLua() error {
	started := time.Now()
	runtime := rt.New(io.Discard)
	// The package library goes first, since each other loader records itself in it. Scripts lose it below, as in B2.
	lib.LoadLibs(runtime, packagelib.LibLoader, base.LibLoader, stringlib.LibLoader, tablelib.LibLoader, mathlib.LibLoader, utf8lib.LibLoader)
	globals := runtime.GlobalEnv()
	for _, name := range []string{"dofile", "loadfile", "package", "require"} {
		runtime.SetEnv(globals, name, rt.NilValue)
	}

	chunk, err := runtime.CompileAndLoadLuaChunk("summarize", []byte(summarizeSource), rt.TableValue(globals))
	if err != nil {
		return fmt.Errorf("loading summarize: %w", err)
	}
	if _, err := rt.Call1(runtime.MainThread(), rt.FunctionValue(chunk)); err != nil {
		return fmt.Errorf("running the chunk: %w", err)
	}
	summarize := globals.Get(rt.StringValue("summarize"))
	if summarize.IsNil() {
		return fmt.Errorf("the chunk defined no summarize")
	}

	values := rt.NewTable()
	for index := int64(1); index <= 3; index++ {
		values.Set(rt.IntValue(index), rt.IntValue(index))
	}
	input := rt.NewTable()
	input.Set(rt.StringValue("name"), rt.StringValue("example"))
	input.Set(rt.StringValue("values"), rt.TableValue(values))

	returned, err := rt.Call1(runtime.MainThread(), summarize, rt.TableValue(input))
	if err != nil {
		return fmt.Errorf("calling summarize: %w", err)
	}
	result, ok := returned.TryTable()
	if !ok {
		return fmt.Errorf("summarize returned %s, not a table", returned.TypeName())
	}
	total, ok := result.Get(rt.StringValue("total")).TryInt()
	if !ok {
		return fmt.Errorf("the result's total isn't an integer")
	}
	label, ok := result.Get(rt.StringValue("label")).TryString()
	if !ok {
		return fmt.Errorf("the result's label isn't a string")
	}
	elapsed := time.Since(started)
	fmt.Printf("lua: total %d, label %s\n", total, label)
	fmt.Fprintf(os.Stderr, "work %.1f ms\n", float64(elapsed.Microseconds())/1000)
	return nil
}
