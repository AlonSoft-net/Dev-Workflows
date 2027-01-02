// Package yamlshared is the Go port of probe/yaml/shared: the neutral node tree a library's lowest layer fills, the
// engine's subset checks, its typed model and binding, and the probe's entry point. Every error names the file, the
// line, the column and the property's path, as the C# probes' do.
package yamlshared

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"time"
)

// Kind is the kind of a node the library's parser reported.
type Kind int

const (
	Scalar Kind = iota
	Mapping
	Sequence
	Alias
)

// Node is one node of a configuration file as a library's lowest layer reports it.
type Node struct {
	Kind    Kind
	Value   string
	Plain   bool
	Line    int
	Column  int
	Anchor  string
	Tag     string
	Flow    bool
	Items   []*Node
	Entries []Entry
}

// Entry is one key and its value in a mapping.
type Entry struct{ Key, Value *Node }

// Stream is a file's stream: its documents, and the directives written before them.
type Stream struct {
	Documents  []*Node
	Directives int
}

// ConfigurationError is a configuration error: where it is and what was wrong.
type ConfigurationError struct{ Message string }

func (e *ConfigurationError) Error() string { return e.Message }

const (
	MaxDepth        = 32
	MaxScalarLength = 64 * 1024
)

type Configuration struct {
	SchemaVersion int
	ProjectName   string
	EngineVersion string
	Hosts         map[string]*HostSettings
	Groups        map[string]*Steps
	Workflows     *ordered[*Workflow]
	Policies      PolicySettings
}

type HostSettings struct{ Provider, Repository string }

type Workflow struct {
	Extends, Description string
	Hooks                Hooks
	Steps                *Steps
}

type Hooks struct{ Before, OnFailure, Finally []string }

func (h Hooks) Count() int { return len(h.Before) + len(h.OnFailure) + len(h.Finally) }

type Steps = ordered[*Step]

type Step struct {
	Uses, Before string
	HasUses      bool
	Needs        []string
	Enabled      *bool
	With         map[string]any
	When         *Condition
	Hooks        Hooks
}

type Condition struct {
	Operator string
	Fact     string
	Operands []*Condition
}

type PolicySettings struct {
	ProtectedBranch string
	Destinations    map[string]*Policy
}

type Approval struct {
	Role  string
	Count int
}

type Policy struct {
	Approvals         []Approval
	DistinctApprovers bool
	Requires          []string
}

// ordered is a map that keeps its keys' insertion order, as .NET's Dictionary does while nothing is removed.
type ordered[T any] struct {
	keys   []string
	values map[string]T
}

func newOrdered[T any]() *ordered[T] { return &ordered[T]{values: map[string]T{}} }

func (o *ordered[T]) Set(key string, value T) {
	if _, found := o.values[key]; !found {
		o.keys = append(o.keys, key)
	}
	o.values[key] = value
}

func (o *ordered[T]) Has(key string) bool { _, found := o.values[key]; return found }
func (o *ordered[T]) Len() int            { return len(o.keys) }
func (o *ordered[T]) Each(visit func(string, T)) {
	for _, key := range o.keys {
		visit(key, o.values[key])
	}
}

// Reader rejects what the subset excludes, then binds and validates.
type Reader struct{ File string }

type failure struct{ err *ConfigurationError }

func (r Reader) fail(line, column int, path, message string) failure {
	prefix := ""
	if path != "" {
		prefix = path + ": "
	}
	return failure{&ConfigurationError{fmt.Sprintf("%s:%d:%d: %s%s", r.File, line, column, prefix, message)}}
}

func (r Reader) failAt(node *Node, path, message string) failure {
	return r.fail(node.Line, node.Column, path, message)
}

func (r Reader) unknown(node *Node, path string) failure {
	return r.failAt(node, path, "the property is unknown")
}

// Read checks the stream against the subset and binds it. A failure is raised as a panic of type failure and
// recovered here, the Go counterpart of the C# reader's exception.
func (r Reader) Read(stream *Stream) (configuration *Configuration, err error) {
	defer func() {
		if recovered := recover(); recovered != nil {
			if f, ok := recovered.(failure); ok {
				configuration, err = nil, f.err
				return
			}
			panic(recovered)
		}
	}()
	if stream.Directives > 0 {
		panic(r.fail(1, 1, "", "a directive is outside the subset"))
	}
	if len(stream.Documents) != 1 {
		panic(r.fail(1, 1, "", fmt.Sprintf("the file holds %d documents, and the subset takes exactly one", len(stream.Documents))))
	}
	root := stream.Documents[0]
	r.checkSubset(root, "", 1)
	c := &Configuration{Hosts: map[string]*HostSettings{}, Groups: map[string]*Steps{}, Workflows: newOrdered[*Workflow](), Policies: PolicySettings{Destinations: map[string]*Policy{}}}
	r.entries(root, "", func(key string, value *Node, path string) {
		switch key {
		case "schemaVersion":
			c.SchemaVersion = r.integer(value, path)
		case "project":
			r.entries(value, path, func(k string, v *Node, p string) {
				if k == "name" {
					c.ProjectName = r.text(v, p)
				} else {
					panic(r.unknown(v, p))
				}
			})
		case "engine":
			r.entries(value, path, func(k string, v *Node, p string) {
				if k == "version" {
					c.EngineVersion = r.text(v, p)
				} else {
					panic(r.unknown(v, p))
				}
			})
		case "hosts":
			r.entries(value, path, func(name string, hostNode *Node, hostPath string) {
				host := &HostSettings{}
				r.entries(hostNode, hostPath, func(k string, v *Node, p string) {
					switch k {
					case "provider":
						host.Provider = r.text(v, p)
					case "repository":
						host.Repository = r.text(v, p)
					default:
						panic(r.unknown(v, p))
					}
				})
				c.Hosts[name] = host
			})
		case "groups":
			r.entries(value, path, func(name string, groupNode *Node, groupPath string) {
				steps := newOrdered[*Step]()
				r.entries(groupNode, groupPath, func(k string, v *Node, p string) {
					if k == "steps" {
						r.bindSteps(v, p, steps)
					} else {
						panic(r.unknown(v, p))
					}
				})
				c.Groups[name] = steps
			})
		case "workflows":
			r.entries(value, path, func(name string, workflowNode *Node, workflowPath string) {
				c.Workflows.Set(name, r.bindWorkflow(workflowNode, workflowPath))
			})
		case "policies":
			r.entries(value, path, func(k string, v *Node, p string) {
				if k == "source" {
					r.entries(v, p, func(sk string, sv *Node, sp string) {
						if sk == "protectedBranch" {
							c.Policies.ProtectedBranch = r.text(sv, sp)
						} else {
							panic(r.unknown(sv, sp))
						}
					})
				} else {
					c.Policies.Destinations[k] = r.bindPolicy(v, p)
				}
			})
		default:
			panic(r.unknown(value, path))
		}
	})
	r.validate(c, root)
	return c, nil
}

func (r Reader) checkSubset(node *Node, path string, depth int) {
	if depth > MaxDepth {
		panic(r.failAt(node, path, fmt.Sprintf("the nesting is deeper than %d", MaxDepth)))
	}
	if node.Kind == Alias {
		panic(r.failAt(node, path, "an alias is outside the subset"))
	}
	if node.Anchor != "" {
		panic(r.failAt(node, path, "an anchor is outside the subset"))
	}
	if node.Tag != "" {
		panic(r.failAt(node, path, "a tag is outside the subset"))
	}
	switch node.Kind {
	case Scalar:
		if len([]rune(node.Value)) > MaxScalarLength {
			panic(r.failAt(node, path, fmt.Sprintf("a scalar is longer than %d characters", MaxScalarLength)))
		}
	case Mapping:
		if node.Flow {
			panic(r.failAt(node, path, "a flow mapping is outside the subset"))
		}
		seen := make(map[string]struct{}, len(node.Entries))
		for _, entry := range node.Entries {
			key := entry.Key
			if key.Kind != Scalar || key.Anchor != "" || key.Tag != "" {
				panic(r.failAt(key, path, "a key must be a scalar"))
			}
			if key.Plain && key.Value == "<<" {
				panic(r.failAt(key, path, "a merge key is outside the subset"))
			}
			childPath := join(path, key.Value)
			if _, found := seen[key.Value]; found {
				panic(r.failAt(key, childPath, "the key is repeated"))
			}
			seen[key.Value] = struct{}{}
			r.checkSubset(entry.Value, childPath, depth+1)
		}
	case Sequence:
		for index, item := range node.Items {
			itemPath := fmt.Sprintf("%s[%d]", path, index)
			if node.Flow && item.Kind != Scalar {
				panic(r.failAt(item, itemPath, "a flow sequence holds scalars alone"))
			}
			r.checkSubset(item, itemPath, depth+1)
		}
	}
}

func (r Reader) bindWorkflow(node *Node, path string) *Workflow {
	workflow := &Workflow{Steps: newOrdered[*Step]()}
	r.entries(node, path, func(k string, v *Node, p string) {
		switch k {
		case "extends":
			workflow.Extends = r.text(v, p)
		case "description":
			workflow.Description = r.text(v, p)
		case "hooks":
			workflow.Hooks = r.bindHooks(v, p)
		case "steps":
			r.bindSteps(v, p, workflow.Steps)
		default:
			panic(r.unknown(v, p))
		}
	})
	return workflow
}

func (r Reader) bindSteps(node *Node, path string, steps *Steps) {
	r.entries(node, path, func(name string, stepNode *Node, stepPath string) {
		step := &Step{With: map[string]any{}}
		r.entries(stepNode, stepPath, func(k string, v *Node, p string) {
			switch k {
			case "uses":
				step.Uses, step.HasUses = r.text(v, p), true
			case "needs":
				step.Needs = append(step.Needs, r.names(v, p)...)
			case "before":
				step.Before = r.text(v, p)
			case "enabled":
				enabled := r.boolean(v, p)
				step.Enabled = &enabled
			case "with":
				r.entries(v, p, func(wk string, wv *Node, wp string) { step.With[wk] = r.resolve(wv, wp) })
			case "when":
				step.When = r.bindCondition(v, p)
			case "hooks":
				step.Hooks = r.bindHooks(v, p)
			default:
				panic(r.unknown(v, p))
			}
		})
		steps.Set(name, step)
	})
}

func (r Reader) bindHooks(node *Node, path string) Hooks {
	hooks := Hooks{}
	r.entries(node, path, func(k string, v *Node, p string) {
		var list *[]string
		switch k {
		case "before":
			list = &hooks.Before
		case "onFailure":
			list = &hooks.OnFailure
		case "finally":
			list = &hooks.Finally
		default:
			panic(r.unknown(v, p))
		}
		for index, item := range r.sequence(v, p) {
			r.entries(item, fmt.Sprintf("%s[%d]", p, index), func(hk string, hv *Node, hp string) {
				if hk == "uses" {
					*list = append(*list, r.text(hv, hp))
				} else {
					panic(r.unknown(hv, hp))
				}
			})
		}
	})
	return hooks
}

func (r Reader) bindCondition(node *Node, path string) *Condition {
	if node.Kind == Scalar {
		return &Condition{Operator: "fact", Fact: r.text(node, path)}
	}
	type operator struct {
		key  string
		node *Node
		path string
	}
	var operators []operator
	r.entries(node, path, func(k string, v *Node, p string) { operators = append(operators, operator{k, v, p}) })
	if len(operators) != 1 {
		panic(r.failAt(node, path, "a condition has exactly one operator"))
	}
	op := operators[0]
	switch op.key {
	case "all", "any":
		condition := &Condition{Operator: op.key}
		for index, item := range r.sequence(op.node, op.path) {
			condition.Operands = append(condition.Operands, r.bindCondition(item, fmt.Sprintf("%s[%d]", op.path, index)))
		}
		return condition
	case "not":
		return &Condition{Operator: op.key, Operands: []*Condition{r.bindCondition(op.node, op.path)}}
	default:
		panic(r.unknown(op.node, op.path))
	}
}

func (r Reader) bindPolicy(node *Node, path string) *Policy {
	policy := &Policy{}
	r.entries(node, path, func(k string, v *Node, p string) {
		switch k {
		case "approvals":
			for index, item := range r.sequence(v, p) {
				itemPath := fmt.Sprintf("%s[%d]", p, index)
				role, hasRole, count := "", false, 1
				r.entries(item, itemPath, func(ak string, av *Node, ap string) {
					switch ak {
					case "role":
						role, hasRole = r.text(av, ap), true
					case "count":
						count = r.integer(av, ap)
					default:
						panic(r.unknown(av, ap))
					}
				})
				if !hasRole {
					panic(r.failAt(item, itemPath, "an approval names its role"))
				}
				policy.Approvals = append(policy.Approvals, Approval{role, count})
			}
		case "distinctApprovers":
			policy.DistinctApprovers = r.boolean(v, p)
		case "requires":
			policy.Requires = append(policy.Requires, r.names(v, p)...)
		default:
			panic(r.unknown(v, p))
		}
	})
	return policy
}

func (r Reader) validate(c *Configuration, root *Node) {
	if c.SchemaVersion != 1 {
		panic(r.failAt(root, "schemaVersion", fmt.Sprintf("the schema version is %d, and this engine reads version 1", c.SchemaVersion)))
	}
	if c.ProjectName == "" {
		panic(r.failAt(root, "project.name", "the project names itself"))
	}
	if c.EngineVersion == "" {
		panic(r.failAt(root, "engine.version", "the engine's version is required"))
	}
	c.Workflows.Each(func(name string, workflow *Workflow) {
		workflow.Steps.Each(func(stepName string, step *Step) {
			if workflow.Extends == "" && !step.HasUses {
				panic(r.failAt(root, fmt.Sprintf("workflows.%s.steps.%s", name, stepName), "a step of a workflow that extends none names what it uses"))
			}
			for _, need := range step.Needs {
				if workflow.Extends == "" && !workflow.Steps.Has(need) {
					panic(r.failAt(root, fmt.Sprintf("workflows.%s.steps.%s.needs", name, stepName), fmt.Sprintf("the step needs '%s', which the workflow doesn't hold", need)))
				}
			}
		})
	})
}

// resolve applies the engine's own scalar rules: the YAML 1.2 core schema's null, booleans and decimal integers, for
// plain scalars alone. A quoted scalar is always text.
func (r Reader) resolve(node *Node, path string) any {
	if node.Kind != Scalar {
		panic(r.failAt(node, path, "a value here is a scalar"))
	}
	text := node.Value
	if !node.Plain {
		return text
	}
	switch text {
	case "", "~", "null":
		return nil
	case "true":
		return true
	case "false":
		return false
	}
	if isDecimal(text) {
		value, _ := strconv.ParseInt(text, 10, 64)
		return value
	}
	return text
}

func isDecimal(text string) bool {
	start := 0
	if len(text) > 0 && (text[0] == '-' || text[0] == '+') {
		start = 1
	}
	if start == len(text) || len(text)-start > 18 {
		return false
	}
	for index := start; index < len(text); index++ {
		if text[index] < '0' || text[index] > '9' {
			return false
		}
	}
	return true
}

func (r Reader) text(node *Node, path string) string {
	switch value := r.resolve(node, path).(type) {
	case string:
		return value
	case nil:
		panic(r.failAt(node, path, "a text is required, and the value is null"))
	default:
		panic(r.failAt(node, path, fmt.Sprintf("a text is required, and the value is %v; quote it to make it text", value)))
	}
}

func (r Reader) integer(node *Node, path string) int {
	if value, ok := r.resolve(node, path).(int64); ok && value >= -2147483648 && value <= 2147483647 {
		return int(value)
	}
	panic(r.failAt(node, path, fmt.Sprintf("an integer is required, and the value is '%s'", node.Value)))
}

func (r Reader) boolean(node *Node, path string) bool {
	if value, ok := r.resolve(node, path).(bool); ok {
		return value
	}
	panic(r.failAt(node, path, fmt.Sprintf("true or false is required, and the value is '%s'", node.Value)))
}

func (r Reader) names(node *Node, path string) []string {
	if node.Kind != Sequence {
		return []string{r.text(node, path)}
	}
	names := make([]string, 0, len(node.Items))
	for index, item := range node.Items {
		names = append(names, r.text(item, fmt.Sprintf("%s[%d]", path, index)))
	}
	return names
}

func (r Reader) sequence(node *Node, path string) []*Node {
	if node.Kind != Sequence {
		panic(r.failAt(node, path, "a sequence is required"))
	}
	return node.Items
}

func (r Reader) entries(node *Node, path string, visit func(string, *Node, string)) {
	if node.Kind != Mapping {
		panic(r.failAt(node, path, "a mapping is required"))
	}
	for _, entry := range node.Entries {
		visit(entry.Key.Value, entry.Value, join(path, entry.Key.Value))
	}
}

func join(path, key string) string {
	if path == "" {
		return key
	}
	return path + "." + key
}

// Loader reads a file's text into the neutral stream through one library.
type Loader func(text []byte, name string) (*Stream, error)

// Editor applies the probe's three edits to representative.yaml: change build's configuration to Debug, add a lint
// step after the others, and remove browser. It returns the edited text.
type Editor func(text []byte) ([]byte, error)

// Run is the probe's entry point, which each library's program calls with its loader and its editor.
func Run(args []string, load Loader, edit Editor) int {
	if len(args) >= 3 && args[0] == "bench" {
		iterations, _ := strconv.Atoi(args[2])
		return bench(args[1], iterations, load)
	}
	if len(args) == 3 && args[0] == "edit" {
		text, err := os.ReadFile(args[1])
		if err == nil {
			var edited []byte
			if edited, err = edit(text); err == nil {
				err = os.WriteFile(args[2], edited, 0o644)
			}
		}
		if err != nil {
			fmt.Printf("edit: refused: %T: %s\n", err, oneLine(err.Error()))
			return 1
		}
		fmt.Println("edit: written")
		return 0
	}
	failed := false
	for _, file := range args {
		name := filepath.Base(file)
		text, err := os.ReadFile(file)
		var c *Configuration
		if err == nil {
			var stream *Stream
			stream, err = load(text, name)
			if err == nil {
				c, err = Reader{name}.Read(stream)
			}
		}
		if err != nil {
			failed = true
			var configurationError *ConfigurationError
			if errors.As(err, &configurationError) {
				fmt.Printf("error: %s\n", configurationError.Message)
			} else {
				fmt.Printf("error: %s: the library refused it: %T: %s\n", name, err, oneLine(err.Error()))
			}
			continue
		}
		steps, hooks, conditions, settings := 0, 0, 0, 0
		c.Workflows.Each(func(_ string, workflow *Workflow) {
			steps += workflow.Steps.Len()
			hooks += workflow.Hooks.Count()
			workflow.Steps.Each(func(_ string, step *Step) {
				hooks += step.Hooks.Count()
				if step.When != nil {
					conditions++
				}
				settings += len(step.With)
			})
		})
		fmt.Printf("yaml: %s: project %s, workflows %d, steps %d, hooks %d, conditions %d, settings %d, groups %d, policies %d\n",
			name, c.ProjectName, c.Workflows.Len(), steps, hooks, conditions, settings, len(c.Groups), len(c.Policies.Destinations))
	}
	if failed {
		return 1
	}
	return 0
}

func oneLine(text string) string {
	return strings.Join(strings.Fields(strings.ReplaceAll(text, "\r\n", "\n")), " ")
}

// bench reads one file repeatedly in one process, for the iterations asked or 20 seconds, whichever ends first, and
// reports the median parse-and-bind time and the bytes allocated, read from runtime.MemStats.TotalAlloc.
func bench(file string, iterations int, load Loader) int {
	text, err := os.ReadFile(file)
	if err != nil {
		fmt.Println(err)
		return 1
	}
	name := filepath.Base(file)
	readOnce := func() {
		stream, err := load(text, name)
		if err == nil {
			_, err = Reader{name}.Read(stream)
		}
		if err != nil {
			fmt.Println("bench: failed:", err)
			os.Exit(1)
		}
	}
	var stats runtime.MemStats
	times := make([]float64, 0, iterations)
	var firstAllocated uint64
	started := time.Now()
	for index := 0; index < iterations && (index < 5 || time.Since(started).Seconds() < 20); index++ {
		runtime.ReadMemStats(&stats)
		before := stats.TotalAlloc
		watch := time.Now()
		readOnce()
		elapsed := time.Since(watch)
		times = append(times, float64(elapsed.Nanoseconds())/1e6)
		if index == 0 {
			runtime.ReadMemStats(&stats)
			firstAllocated = stats.TotalAlloc - before
		}
	}
	runtime.ReadMemStats(&stats)
	before := stats.TotalAlloc
	readOnce()
	runtime.ReadMemStats(&stats)
	allocated := stats.TotalAlloc - before
	first := times[0]
	count := len(times)
	sort.Float64s(times)
	fmt.Printf("bench: %s: bytes %d, first %.3f ms, median %.3f ms, p10 %.3f ms, p90 %.3f ms, allocated %d bytes, first allocated %d bytes, iterations %d\n",
		name, len(text), first, times[count/2], times[count/10], times[count*9/10], allocated, firstAllocated, count)
	return 0
}
