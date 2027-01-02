# Configuration and workflows design

[Workflow engine design](workflow-engine-design.md) · [Implementation plan](workflow-engine-implementation-plan.md) ·
[Roadmap](../roadmap.md)

How a project states its requirements, and how the engine turns them into verified work: the configuration a project
writes, the workflows built from operations, their composition and hooks, the policies they're held to, the plan the
engine makes, and the execution and results that follow. It's written for whoever builds the engine's configuration
and workflows, and for every session that writes a project's configuration. It carries out
[the decision](../decisions.md#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs)
that set the model's principles. The maintainer approved it with amendments, as
[the approval](../decisions.md#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments)
records, and [the workflow engine design](workflow-engine-design.md) places it in the engine's architecture.

## The pipeline

Every execution passes through the same ten responsibilities, in this order. Each is a component of its own in
`Core`, with its own contract, and none is repeated in a front end.

```mermaid
flowchart TD
    builtIn["Built-in definitions"] --> model["1–3. Load, validate, compose"]
    project["Project YAML"] --> model
    extensions["Registered extensions"] --> model
    model --> resolve["4. Resolve the workflow"]
    resolve --> policy["5. Validate against the policies"]
    policy --> plan["6. Plan the execution"]
    plan --> admit["7. Admit each step"]
    admit --> execute["8. Execute"]
    execute --> results["9. Collect the results"]
    plan --> diagram["10. Visualize and report"]
    results --> diagram
```

1. **Loading and parsing** reads `dev-workflows.yaml` and the files it references into syntax trees that keep each
   value's file, line and column.
2. **Schema validation** binds the trees to the typed configuration model, and refuses what the schema doesn't allow.
3. **Inheritance and composition** merges a project's definitions with the built-in ones they extend.
4. **Resolution** turns one workflow into one graph of steps, each with its operation, parameters and dependencies.
5. **Policy validation** checks the graph against the policies that apply, read from the project's trusted source.
6. **Planning** decides which steps run, which are omitted, which reuse an earlier result, and why.
7. **Admission** starts each step once the machine has room for what it was measured to need.
8. **Execution** runs the admitted steps, as many at once as their dependencies and the machine allow.
9. **Result collection** records each step's outcome, timing, resources and diagnostics.
10. **Visualization and reporting** renders the definition, the plan or the execution, as text, JSON or Mermaid.

A step is also run on its own. `dev-workflows documents check` runs the `documents.check` operation as a plan of one
step, through the same policies, admission, diagnostics and results as a workflow's step. No workflow has to be
written to run one operation while developing.

## The configuration

### The entry point and its files

- **A project's configuration starts at `dev-workflows.yaml`,** at its repository's root. The engine finds a project by
  that file, from the working directory upward to the repository's root, and registers the project on the machine.
- **A section may live in a file of its own,** named by `file:` in place of the section's content. The path resolves
  relative to the file that names it, and stays inside the repository.
- **Each fact has one source.** A section given both inline and through `file:` is refused, and so is a file that two
  sections name, or a chain of references that comes back to a file it started from.
- **The resolved configuration can be inspected whole,** and each value names the file, line and column it came from,
  or the built-in definition it inherits.

```yaml
schemaVersion: 1

project:
  name: example

engine:
  version: 2.0.0
  digests:
    linux-x64: sha256:3f1c…
    osx-arm64: sha256:9a07…
    win-x64: sha256:c52e…

workflows:
  integration:
    file: workflows/integration.yaml

policies:
  file: policies.yaml
```

### The schema

| Section | Holds | Required |
| --- | --- | --- |
| `schemaVersion` | The configuration schema's version, which the engine's release defines | Yes |
| `project` | The project's name and its capabilities, such as `publishesPackages` | `name` |
| `engine` | The engine's version, and the digest of each platform's binary the project accepts | `version` and the digests |
| `development` | Settings for local work: worktrees, feedback and the machine's defaults | No |
| `workflows` | The project's workflows and its customizations of the built-in ones | No |
| `groups` | Reusable groups of steps | No |
| `verification` | The inputs the project adds to its operations' declarations | No |
| `resources` | Exclusive resources, such as a device, a database or an environment, and how each is restored | No |
| `policies` | The trusted source of the project's policies | No |
| `dependencies` | The project's dependency policies | No |
| `versioning` and `releases` | The versioning strategy and the release's settings | No |
| `publishing` and `deployments` | The publishing destinations and the deployment environments | No |
| `hosts` and `runners` | The code host, and the runners that may run a step the machine can't | No |
| `extensions` | The project's extension operations and conditions | No |
| `secrets` | References to secrets, never their values | No |

Every other setting has a default. A project that takes the defaults writes this and nothing else. The command that
takes a release writes the `engine` section:

```yaml
schemaVersion: 1

project:
  name: example

engine:
  version: 2.0.0
  digests:
    linux-x64: sha256:3f1c…
    osx-arm64: sha256:9a07…
    win-x64: sha256:c52e…
```

### The YAML it accepts

The configuration is a constrained subset of YAML 1.2, read in one way on every platform.

| Accepted | Refused |
| --- | --- |
| Block mappings and block sequences | Anchors, aliases and merge keys (`&`, `*`, `<<`) |
| Plain, single-quoted and double-quoted scalars | Tags, custom or standard (`!`, `!!`) |
| Literal and folded block scalars (`\|`, `>`) | Directives, and more than one document in a file |
| Flow sequences of scalars, such as `[build, tests]` | Flow mappings, and flow sequences of collections |
| Comments | Complex keys (`?`), and a key that isn't a plain scalar |
| UTF-8 | Duplicate keys in a mapping, at any depth |

- **A scalar's type comes from the schema, never from its text.** A string property takes `on`, `no` and `1e3` as
  written. A boolean property takes `true` or `false` alone, an integer property decimal digits alone, and a `~` or an
  empty value is refused where the schema asks for a value.
- **A construct outside the subset is refused before anything is interpreted,** naming its file, line and column.
  Which layer refuses it, the YAML library's or the engine's own, follows
  [the YAML investigation](#the-yaml-implementation).
- **An unknown property is refused,** naming the properties the schema allows there and the nearest one to what was
  written.
- **Composition is the engine's,** through `extends`, `file` and `uses`. YAML's own merging, anchors and aliases are
  refused rather than used for it.
- **Every configuration example in the documents is accepted** by the schema and the reader, and is one of the
  configuration's automated tests.
- **Nothing in the configuration runs code.** There are no expressions: a condition names registered predicates,
  and a command runs only as an operation the configuration declares.

### The model, and the operations on it

YAML is one representation of the configuration. The engine works on a strongly typed model, immutable once built,
that the command line, the MCP server, validation and a future designer all read and edit. Parsing, validation,
resolution and execution stay separate responsibilities.

| Operation | What it does |
| --- | --- |
| `configuration.validate` | Validates the configuration and everything it references, and gives each problem |
| `configuration.inspect` | Gives the effective configuration, resolved, with each value's origin |
| `configuration.explain` | Gives one setting's value and the chain it came from: the built-in default, the inherited definition and the project's override |
| `configuration.compare` | Gives the differences between the project's configuration and the built-in defaults |
| `configuration.format` | Rewrites the files in the canonical form, keeping comments and the author's organization |
| `configuration.migrate` | Converts a configuration from the schema before to the release's |
| `configuration.schema` | Writes the JSON Schema an editor reads, generated from the model |
| `policy.inspect` | Gives the policies that apply, their trusted source and the revision read |

- **A diagnostic names the file, the line, the column and the property's path,** such as
  `workflows.integration.steps.build.with.configuration`, with the requirement it breaks and a code from a fixed set.
- **An edit keeps what it didn't change:** comments, the order of properties, blank lines and unrelated settings.
  Reading the configuration for execution and editing it while keeping its representation are separate
  responsibilities, and may use separate layers.
- **The engine generates the JSON Schema** from the model, and the editor's association with it is one of the files
  the engine renders into a project, so no file a person writes names a release's schema.

### Secrets

- **A property that takes a secret takes only a reference:** a secret provider's name and the secret's name in it,
  such as an environment variable or a host's secret store. A literal value is refused.
- **A reference resolves only when the step that needs it runs,** and the resolved value never reaches a diagnostic,
  a plan, a result, a rendered document or a log. The engine redacts it from everything it records.

### The schema's versions

The engine reads its release's configuration schema alone, so one schema is active in normal operation.
`configuration.migrate` converts a project's files from any earlier schema, applying each successive migration the
engine carries, so a project that skipped engine releases migrates without installing any release between. It runs
as a step of its own in the commit that takes the release, and keeps comments and organization as an edit does.
There's no legacy mode and no translation layer in normal operation.

## Operations

An operation is the unit everything runs: a step of a workflow, a hook, or a command run on its own.

- **Its identifier is stable, lowercase and dotted:** `<area>.<verb>` for a built-in one, such as `documents.check`,
  and `<namespace>.<name>` for an extension, such as `example.localization`. It's the same in the configuration, the
  command line, the MCP server and every document.
- **Its definition gives:**
  - its parameters' schema, the `with` a step passes;
  - its input and output contracts;
  - its declared inputs, as [The dependency model](#the-dependency-model) sets out;
  - the capabilities it needs, such as a platform or a tool;
  - its resources: measured demand by default, and any exclusive resource it holds;
  - the permissions it needs;
  - its effects: a verification that changes nothing, an operation that produces outputs, one that changes the
    repository, or one with an effect outside it, such as publishing;
  - how it fails and how it's cancelled;
  - its implementation's version, which a result's validity depends on.
- **Each engine area contributes its operations** to one registry, and an extension adds its own the same way.

| Vocabulary | Form | Example |
| --- | --- | --- |
| Operation | `<area>.<verb>`, lowercase, dotted | `documents.check` |
| Command | The identifier's parts as words | `dev-workflows documents check` |
| MCP tool | The identifier's parts joined by underscores | `documents_check` |
| Condition | camelCase | `publishesPackages` |
| Step, workflow and group | kebab-case | `integration-tests` |

## Workflows

A workflow is a declarative definition of steps, each using an operation, with the dependencies between them.

```yaml
name: integration

steps:
  restore:
    uses: dotnet.restore

  build:
    uses: dotnet.build
    needs: restore
    with:
      configuration: Release

  unit-tests:
    uses: dotnet.test
    needs: build
    with:
      category: Unit

  documentation:
    uses: documents.check

  review:
    uses: review.independent
    when: independentReviewRequired

  landing:
    uses: git.land
    needs: [unit-tests, documentation, review]
```

### Its parts

| Part | What it is |
| --- | --- |
| The identifier | The workflow's key, stable and kebab-case, such as `integration` |
| `name` and `description` | What a person reads |
| `inputs` and `outputs` | Typed parameters the workflow takes, and values it gives |
| `steps` | A mapping from each step's stable identifier to its definition |
| `hooks` | The workflow's execution and outcome hooks |
| `resources` | Exclusive resources the whole workflow holds |
| `timeout`, `cancel` | The execution settings |

| A step's property | What it does |
| --- | --- |
| `uses` | The operation, or `group.<id>` for a group |
| `with` | The operation's parameters |
| `needs` | The steps it runs after, one or a list |
| `before` | The steps that run after it, one or a list, so a step can place itself without changing them |
| `when` | The condition under which it applies |
| `enabled` | `false` disables a step the workflow allows to be disabled |
| `required` | `false` makes a step optional: its failure fails no workflow, and the policies decide where that's allowed |
| `requires` | Capabilities beyond its operation's own |
| `resources` | Exclusive resources it holds |
| `timeout` | How long its execution may take, its execution hooks included |
| `hooks` | Its execution and outcome hooks |

- **The order comes from `needs` and `before` alone.** A step's place in the file establishes nothing.
- **A step's identifier is independent of its name and of where a designer draws it.**
- **Independent steps run at once** where admission finds room for them.

### What a step depends on

A step can depend on another in four ways, kept distinct:

- **Its order:** `needs` and `before` make it run after the other.
- **The other's satisfaction:** `needs` also makes it wait until the other has satisfied it, as the states below set
  out.
- **The other's outputs:** what its operation reads from the steps it needs, as its declared inputs name.
- **The guarantees the other establishes:** the verification its operation's contract or a policy requires before it
  runs, such as the checks a landing requires.

Planning validates these wherever it can. A step that reads an output or requires a guarantee of a step that's
disabled or doesn't apply is refused in the plan, naming both steps, before anything runs, unless an earlier result
that's still valid provides it.

### A step's states

| State | Satisfies an ordering dependency | Provides its outputs | Establishes its guarantees |
| --- | --- | --- | --- |
| Succeeded | Yes | Yes | Yes |
| Reused: an earlier result is still valid | Yes | Once they're confirmed, or regenerated | Yes |
| Not applicable: its condition is false, or the affected set doesn't reach it | Yes | No | No |
| Disabled: the configuration turned an optional step off | Where the workflow allows it | No | No |
| Failed, or timed out | No | No | No |
| Cancelled | No | No | No |
| Blocked: a step it needs didn't satisfy it | No | No | No |
| Refused: a capability, a policy or an authorization is missing | No | No | No |

- **A step that didn't run establishes nothing it didn't produce.** A guarantee a later step requires comes from a step
  that succeeded or from a result reused, never from a step that was disabled or didn't apply.
- **A failed, cancelled, blocked or refused required step fails its workflow,** and never counts as a successful
  verification. Steps that don't depend on it run to their end, so one execution reports every failure it can.

### Conditions

- **A condition decides whether a step applies,** and nothing else. A capability decides whether the environment can
  run it, admission when it runs, authorization whether it may, and verification whether its requirements were met.
- **A condition is a registered, typed predicate,** such as `publishesPackages` or `releaseIsStable`, deterministic
  against its declared inputs. `all`, `any` and `not` compose them:

  ```yaml
  when:
    all:
      - publishesPackages
      - releaseIsStable
  ```

- **The machine's load is never a condition,** so it never decides which mandatory verification runs.
- **Whether the affected set reaches a step is no named condition.** The engine derives it from the step's declared
  inputs, as [The dependency model](#the-dependency-model) sets out.
- **A condition on an earlier step's result** stays unresolved in the plan until that step ends, and the plan names
  it.
- **A missing capability never makes a mandatory step optional.** The step is refused, or runs where the policy names
  a runner that has the capability.

### Built-in workflows

- **The built-in workflows are named `default.<id>`,** and each works with no configuration.
- **The first is `default.integration`:** the checks a change's affected set reaches, then the landing. Each other
  built-in workflow, such as release, publishing or scheduled verification, arrives with its area.
- **Its first version, with `documents.check` as its one check, is an architectural and operational MVP.** It stands
  for complete integration verification only once every applicable requirement is built.
- **A project that takes a built-in workflow unchanged writes nothing for it.**

## Inheritance and composition

A project writes its customizations as differences from what it inherits, and never copies a workflow to change one
step.

```yaml
workflows:
  integration:
    extends: default.integration
    steps:
      build:
        with:
          configuration: Release
      browser:
        enabled: false
      localization:
        uses: example.localization
        needs: build
        before: landing
```

- **`extends` names one workflow,** built in or the project's own, and a chain of them is resolved from its root.
  A chain that comes back to itself is refused, naming its links.
- **A workflow's steps merge by their identifiers.** What a project writes decides each case:

| To | Write | What happens |
| --- | --- | --- |
| Inherit | Nothing | The inherited value holds |
| Override | The property, such as `with.configuration` | The value replaces the inherited one; `with` merges by parameter |
| Extend a list | The list's key, with `add:` or `remove:` beneath it | The inherited list gains or loses those entries |
| Replace a list | The list itself, such as `needs: [build]` | The list replaces the inherited one |
| Replace a step | `replace: true`, with the whole step | The inherited definition is dropped for the one given |
| Remove a step | `remove: true` | The step leaves the workflow, and a step that needs it must change too |
| Disable a step | `enabled: false` | The step stays, not run, and satisfies a dependent that needs only its order |
| Add a step | A new identifier | The step joins the graph through its `needs` and `before` |

A list's edit is a block mapping under the list's key:

```yaml
workflows:
  integration:
    extends: default.integration
    steps:
      landing:
        needs:
          add: [localization]
```

- **`before` places a step without touching the step it names:** `before: landing` makes `landing` need it. A step
  is inserted between two others by its own `needs` and `before`, with no hook.
- **`needs` and `before` resolve into one graph.** A cycle, a step that both needs and precedes another, or a
  reference to a step that doesn't exist is refused, naming the steps.
- **A group is a reusable set of steps,** used as `uses: group.<id>`. Its steps take the group step's identifier as
  their prefix, such as `quality.formatting`. Its first steps need what the group step needs, and whatever needs the
  group step needs its last steps. Groups take part in resolution, validation and the policies as any step does, and
  a group that uses itself, directly or not, is refused.
- **An engine upgrade reports every customization it no longer accepts.** The built-in definitions record the steps
  and operations each release renamed or removed, and validation names the new name or the removal. It's an
  explanation only, never an alias.
- **`workflow.compare` gives a project's effective workflow against the one it inherits.**

## Hooks

A hook runs an operation at a fixed point in a step's or a workflow's life. Git hooks and agent hooks are separate:
they connect the engine to git and to an agent, and
[the workflow engine design](workflow-engine-design.md#what-the-engine-enforces) sets them out. Every kind of hook
runs engine operations.

### Execution hooks

`before` and `after` are part of their step's execution contract.

- **`before` runs once the step is admitted,** before its operation. Its failure fails the step, and the operation
  doesn't run.
- **`after` runs only after the operation succeeds,** and before any step that needs this one starts. Its failure
  fails the step. After a failed or cancelled operation, `after` doesn't run.
- **They run inside the step's reservation and its timeout.** Their operations, parameters and declared inputs are
  part of the step's inputs, so a change to them invalidates its result.

### Outcome hooks

`onSuccess`, `onFailure`, `onCancel` and `finally` respond to the outcome, and never change it.

- **One of `onSuccess`, `onFailure` and `onCancel` runs** once the outcome is final, after `after`.
- **`finally` is attempted last, whatever happened,** after a `before` that failed and after a cancellation too.
- **An outcome hook's failure is recorded beside the outcome,** which stands. A notification that fails leaves a
  successful verification successful.
- **An outcome hook runs under its own reservation and its own timeout,** short by default, and a cancellation gives
  `onCancel` and `finally` a grace period of their own.
- **What verification or a release requires is a step, never an outcome hook,** so the policies can require it.

### Safety

- **The engine releases what it owns itself:** reservations, worktrees and temporary files, whatever a hook does.
- **An exclusive resource declares the operation that restores it.** Where a step or a hook leaves it unrestored, or
  an execution is interrupted while holding it, the engine marks it in need of restoration. The next step that needs
  it first runs its restore, and refuses where that fails, rather than running on an unsafe resource.
- **A cleanup's failure never hides the original one:** both are reported.

### Order

- **Inherited hooks nest around the project's:** inherited `before` hooks run first, and inherited `after`, outcome and
  `finally` hooks run last. Within one list, hooks run in the list's order.
- **A workflow's hooks wrap its steps the same way:** its `before` hooks run before any step, its `after` hooks once
  every required step has satisfied the workflow, and its outcome hooks after those.
- **An inherited hook can be dropped** only by its `id`, under `remove:`, never by rewriting the list.

### Hooks and the rest of the execution

| Case | What happens |
| --- | --- |
| Cancellation | The operation is told to stop. `after` doesn't run, and `onCancel` and `finally` run within their grace period |
| A timeout | The step fails as timed out, and `onFailure` and `finally` run |
| A retry | A verification operation is never retried. An operation that declares an idempotent effect outside the repository may retry: each attempt runs its execution hooks, and the outcome hooks run once, on the final outcome |
| A reused result | Nothing of the step runs, its hooks included, so no side effect repeats. The workflow's own hooks still run |
| A `before` that fails part way | `finally` runs, and finds which phases ran in its context |
| An interrupted process | No hook runs. Recovery releases what the engine owns, and marks each exclusive resource the execution held in need of restoration |
| Permissions | A hook's operation is authorized as a step's is, and can't do what the step's policies forbid |
| Concurrency | One step's hooks run one after another. Different steps' hooks run as their steps do |

```yaml
workflows:
  integration:
    extends: default.integration
    hooks:
      onFailure:
        - uses: example.diagnostics
    steps:
      integration-tests:
        resources: [test-database]
        hooks:
          before:
            - id: seed
              uses: example.seed
```

## Policies

Policies state what an operation must satisfy. Workflows state how it's satisfied. Keeping them apart means
customizing a workflow can't weaken a requirement.

### Invariants, defaults and a project's policies

| Kind | Who sets it | A project can change it |
| --- | --- | --- |
| An engine invariant | The engine | No |
| A built-in default | The engine's definitions | Yes, by configuration |
| A project's policy | The project, at its trusted source | Yes, under its previous policy's authorization |
| A project's workflow or extension | The project | Yes |

The engine invariants hold for every project:

- a candidate never establishes or weakens the authority it's evaluated under;
- a failed, cancelled, blocked, refused or missing required step never counts as a successful verification;
- a resolved secret is never disclosed;
- cleanup never discards uncommitted changes, outstanding work or valuable state;
- a workflow can't grant itself a permission or weaken the policy it's evaluated against.

### The trusted source

- **Each project names one source for its policies,** explicitly: a protected branch, a previously trusted release,
  or an independently trusted, authenticated provider.

  ```yaml
  policies:
    source:
      protectedBranch: main
  ```

- **The engine never falls back to another source.** Where the named one is unavailable, a protected operation
  refuses, naming the source.
- **Each execution records the policy revision it read,** such as the commit of the protected branch.
- **The policy is read from the source, never from the candidate's working tree.** A candidate's change to its own
  policies takes effect only once it reaches the source, under the previous policy's authorization.
- **The source also names the engine that enforces it.** A protected operation runs under the engine release the
  trusted source pins, never one the candidate's own configuration pins, so a candidate can't choose its enforcement,
  its credentials or its authorization context.

### What a policy states

A policy file at the trusted source states each policy under its identifier:

```yaml
production:
  applies: [release.create, package.publish, deployment.run]
  requires:
    - verifiedCandidate
    - verifiedArtifacts
    - completedReview
  approvals:
    - role: owner
      count: 1
    - role: administrator
      count: 1
  distinctApprovers: true
```

- **`applies` names the protected operations it governs,** such as a release, a publish, a deployment to one
  environment or a landing.
- **`requires` names registered requirements,** each of which the engine checks against the plan and the results: a
  step that must run and succeed, an artifact that must verify, a review that must be complete.
- **`approvals` name logical roles,** which the policy maps to identities through its providers. A host adapter or a
  signing provider supplies the evidence, and the engine evaluates it.

### Validation and enforcement

- **Policy validation runs before planning:** a workflow that omits, disables or makes optional a step a policy
  requires is refused, naming the policy and the requirement.
- **An approval names its exact subject:** the commit, the artifacts' digests, the policy's revision and the
  destination. An approval of another subject doesn't count.
- **Immediately before a protected operation,** the engine reads the policy again, checks each approval's identity and
  authority through its provider, and checks each artifact's integrity.
- **A change to a policy needs authorization under the previous one:** the engine verifies that the revision that
  changed the policy carries the approvals its previous revision required for a policy change.
- **The trust model sets out the rest:** establishing trust at first, changing trusted identities, authorities and
  sources, replacing and revoking trust material, recovering when an authority is unavailable, and projects with no
  code host, as [the workflow engine design's trust model](workflow-engine-design.md#the-trust-model) lists.

## The dependency model

One model of what each operation reads serves the affected set, planning, result reuse, incremental execution,
invalidation, and the explanation of each.

### Declared inputs

An operation declares what it reads, and a project adds to that where its steps read more:

- files, as patterns relative to the repository, and the files those reference, such as a document's link targets;
- the configuration's sections it reads, resolved, inherited defaults included;
- the outputs of the steps it needs, and files it generates;
- its implementation's version, and the hooks and extensions its step runs;
- its toolchain and dependencies, such as the SDK's version and the packages' resolution;
- the platform, and each environment variable it reads;
- its external inputs, such as the network or the clock, declared as controlled or uncontrolled.

A project's addition widens a declaration. A declaration narrowed below what the operation reads is refused where
the engine can tell, and never qualifies a result for reuse.

### Two questions

- **Is the step affected?** A change reaches a step where a path it added, removed or renamed, a configuration value,
  a definition or a toolchain the step declares changed since the base the plan compares against. Where a step's
  declarations are incomplete, the whole repository reaches it.
- **Is its earlier result still valid?** A result is valid only where every input it declares has the same content,
  version and value as when the result was recorded, and the operation declares no uncontrolled external input.
  Widening to the whole repository covers the files, and never establishes that every external input is known.
- **A result establishes that its operation completed successfully against its recorded inputs,** and nothing about
  its outputs now. Before another step uses a reused result's outputs, the engine establishes their existence,
  identity, integrity and applicability, and regenerates each one that's missing, changed or invalid.
- **Reuse never repeats an external side effect, and never bypasses authorization.** Regenerating an output repeats
  no publication, deployment or other external effect, and a reused result never stands in for an authorization a
  protected operation needs.
- **A lost record of results runs the verification again.**

Where the engine can't establish that a result is valid, it runs the operation again. The plan and the result say
why each step was scheduled, omitted, invalidated or reused: the path, value or version that changed, or the input
that couldn't be known.

The dependency model is validated against representative changes, the failures the `1.x` check map caught, and
complete runs, before a result it reuses replaces a run.

## Planning

The engine makes a plan before it executes anything, and the plan can be made without executing.

- **Identical resolved inputs produce an identical plan.** The configuration alone doesn't fix them: the plan's inputs
  are the configuration, the repository's state, the policies in force, the capabilities, the dependency information,
  the earlier results and every other declared planning input, and the plan records each one.
- **Planning never reads the machine's passing load.** Admission applies it when the plan executes.
- **Planning and inspection have no execution side effects.** They read the configuration, git's state and the machine
  store, and write nothing.

The plan gives:

- each operation that will run, its dependencies, its order, and which run at once;
- each step omitted, and why;
- each condition unresolved until a result exists;
- each earlier result reused;
- the resources, approvals, policies, hooks and capabilities each step needs;
- each step's expected duration, where measurements exist;
- how it was derived: the inherited defaults, the project's overrides, the affected set and the policies.

```shell
dev-workflows workflow list
dev-workflows workflow inspect integration
dev-workflows workflow validate integration
dev-workflows workflow plan integration
dev-workflows workflow explain integration
dev-workflows workflow compare integration
dev-workflows workflow run integration
dev-workflows workflow diagram integration --format mermaid
```

## Execution and results

- **The executor runs a plan:** it admits each ready step, runs what's admitted, resolves the deferred conditions as
  results arrive, and records each change of state in the machine store as live progress.
- **Each execution's result gives:**
  - the resolved workflow, the configuration and inputs used, and the policy revision;
  - each step's outcome, with its diagnostics;
  - its start and end, its active time, and its time waiting for dependencies, for resources and for approvals;
  - the results it reused;
  - the resources it consumed.
- **Elapsed time and the time accumulated across concurrent steps are reported apart.**
- **The results are a contract,** read through the command line and the MCP server, and kept as execution history
  in the machine store, where they show the bottlenecks, the unnecessary dependencies and the repeated verification.

## Extensions

A project extends its workflows with built-in operations, registered extension operations and conditions, reusable
workflows and groups, and external commands it declares. An ordinary project-specific operation never needs a change
to the engine.

- **An extension declares** its identity, its version, the extension contract it implements, its input and output
  contracts, its configuration schema, its capabilities, its resources, its permissions, its declared inputs, and how
  it fails and is cancelled.
- **An extension runs as a process.** The engine starts it, writes its request as JSON to its standard input, reads
  its progress, diagnostics and result as JSON lines from its standard output, and reads its exit code. Cancellation
  closes its input, then ends the process after a grace period. Native AOT loads no assemblies, and a process keeps an
  extension's dependencies out of the engine and out of every other project. The process boundary isolates
  dependencies, and gives no permission isolation of its own.
- **An extension whose contract the engine doesn't implement is refused before execution,** naming the contract it
  needs.
- **An external command runs only as an operation the configuration declares,** with its command, its arguments and
  its inputs, never from text in a parameter.
- **A protected operation runs only the extensions its trusted policy allows,** each identified by its digest.

### Permissions

An extension's permissions are declared, granted and enforced apart:

- **Declared:** the extension states the permissions it needs. A declaration asks, and grants nothing.
- **Granted:** the project's trusted policy grants each one. An untrusted configuration or extension never gains
  authority by declaring it.
- **Enforced:** the engine enforces each granted permission that the environment it runs in can enforce.

| Permission | How the engine enforces it |
| --- | --- |
| External commands | The engine starts each one itself, and only a command the configuration declares and the policy grants |
| Credentials | A process receives only the credentials granted to it, and no secret of the engine's own |
| Protected operations | They run through the engine alone, under its authorization, never from within an extension |
| The file system | Through the platform's sandbox, where one can confine a process |
| The network | Through the platform's sandbox, where one can confine a process |

- **A permission the environment can't enforce is reported as unenforced** in the plan and the result, and a policy
  that requires its enforcement refuses the extension there.
- **Each platform's sandbox is investigated** for what it can enforce of the file system and the network, before an
  extension relies on it.

## Visualization

- **The engine renders a Mermaid diagram** of a definition, a resolved workflow, a plan or an execution, ordered by
  the steps' identifiers so the same input always gives the same diagram.
- **A diagram distinguishes** required and optional steps, conditional and concurrent ones, hooks, approval points,
  reused, omitted, failed and waiting steps, and, for an execution, each step's time.
- **The YAML and the model stay authoritative.** A diagram is a view of them.

## The future designer

The model is built so a graphical designer can edit it with no change to the engine:

- **every workflow, step, group and hook has a stable identifier,** independent of its name and position;
- **editing is a set of operations on the model,** the same ones `configuration.format` and `configuration.migrate`
  use, which write differences from the inherited definitions and keep comments and organization;
- **layout lives apart from meaning,** in a file of its own, so moving a step on screen changes no dependency;
- **the designer uses the engine's validation, planning, results and live progress,** and adds no workflow engine,
  schema or policy of its own.

## The YAML implementation

An existing library may provide the syntax, and the engine owns the schema, the semantics, validation, inheritance and
composition. YamlDotNet, VYaml, SharpYaml and OneYaml are measured and compared for Native AOT and trimming, their
dependencies, size, start, speed and memory, their source locations, comment and formatting preservation, structural
editing, duplicate keys, scalar interpretation, refusing constructs outside the subset, malformed input, and their
maintenance and license. A library that accepts more than the subset serves where the engine reliably refuses the rest
before interpreting anything. A parser of the engine's own is chosen only for a concrete advantage that repays its
implementation, tests and maintenance.

### What the comparison shows

Each library read the same fixtures in a probe of its own, built as Native AOT on the platforms' CI runners, with the
engine's subset checks and binding on top. The versions are YamlDotNet 18.1.2, VYaml 1.6.2, SharpYaml 3.19.1 and
OneYaml 1.2.3.

| Criterion | YamlDotNet | VYaml | SharpYaml | OneYaml |
| --- | --- | --- | --- | --- |
| A process reading three fixtures, median ms on Windows, Linux and macOS | 37.6, 36.8, 37.8 | 24.5, 24.1, 25.4 | 24.8, 25.5, 23.8 | 47.3, 55.3, 39.6 |
| Reading, checking and binding a 240 KB file in process, median ms on Windows, Linux and macOS | 22.4, 20.3, 23.9 | 11.2, 11.6, 13.5 | 11.4, 10.2, 13.1 | 35.9, 29.4, 33.1 |
| Allocated for that file | 13.7 MiB | 8.5 MiB | 9.9 MiB | 39.1 MiB |
| The probe's binary on Linux, and compressed | 2.7 MiB, 1.3 MiB | 1.5 MiB, 0.75 MiB | 2.6 MiB, 1.2 MiB | 2.4 MiB, 1.2 MiB |
| Dependencies | None | An annotations package and a source generator | None on .NET 10 | A source generator |
| Source positions | On every event | Unreliable at a collection's start | On every event | On every node, at a cost that grows with the file |
| The constructs the subset excludes, seen before interpreting | On its events, directives included | Style, flow and directives only through a second pass of its tokenizer | On its events, directives included | On its nodes, with directives found by a lexical check |
| Duplicate keys | Refused only through an option, and otherwise the last one wins | Refused, with no location | Refused with a location, and kept by its syntax tree | Refused, with the line, column and path |
| Malformed input | Refused, with a location | Tab indentation accepted | Refused, with a location | Refused, with a location |
| Nesting | 200 levels accepted | Refused past 64 levels | Refused past 64 levels | 200 levels accepted |
| Editing a value, adding a step and removing one, with comments and order kept | Unsupported: a round trip drops the comments and indents again | Unsupported | A minimal diff, refusing any flow collection that isn't empty. Its syntax tree round-trips byte for byte | A minimal diff, through JSON pointers, flow sequences included |
| Maintenance | Since 2012, more than 100 contributors, 157 open issues | Since 2022, 17 contributors, 20 open issues | Since 2013, version 3 rewritten, 38 contributors, 4 open issues | Since October 2026, 2 contributors, 1 open issue |
| License | MIT | MIT | MIT, as its package declares | MIT or Apache 2.0 |

- **Each library compiles for Native AOT and trimming with no warning,** and reads every fixture correctly under every
  build on every platform.
- **With the engine's checks on top, each library's probe refuses every construct outside the subset,** naming the file,
  the line, the column and the property's path.
- **The engine owns four things whichever library it uses:** the subset's checks, a scalar's typing from the schema,
  the limits on depth and a scalar's size, and the diagnostics with their paths.
- **Writing YAML wasn't measured,** since the probe reads configuration alone.

## Failure cases

| Case | What happens |
| --- | --- |
| A construct outside the subset, a duplicate key or an unknown property | Refused before interpretation, naming the file, line, column and property |
| A reference that leaves the repository, or comes back to itself | Refused, naming each file in the chain |
| A cycle in `extends`, in a group's use, or in `needs` and `before` | Refused, naming each link |
| A step that needs a removed step | Refused, naming both steps |
| A customization of a step a release renamed or removed | Refused, naming the new name or the removal |
| A workflow that disables or makes optional a step a policy requires | Refused, naming the policy and the requirement |
| The trusted policy source is unavailable | The protected operation refuses, naming the source, with no fallback |
| An approval of another commit, artifact, policy revision or destination | It doesn't count, and the operation refuses, naming what's missing |
| A mandatory step whose capability the environment lacks | Refused, or run on the runner the policy names |
| An extension whose contract the engine doesn't implement | Refused before execution, naming the contract |
| An exclusive resource left unrestored | Its next user runs its restore first, and refuses where that fails |
| An outcome hook fails | Recorded beside the outcome, which stands |
| A cleanup fails after a failure | Both failures are reported |
| A literal secret in the configuration | Refused, naming the property |

## Alternatives turned down

- **One fixed cycle for every project,** which serves a small library, a language, a website and a commercial
  application alike badly.
- **Affected-set conditions named in each workflow,** which restate what the operations' inputs already say.
- **Expressions in the configuration,** which make the configuration a program, and its meaning depend on an
  interpreter.
- **YAML anchors, aliases and merge keys for composition,** which merge without the engine's rules, explanations or
  diagnostics.
- **The document's order as the execution order,** which ties a step's place in a file, or on a designer's canvas, to
  its meaning.
- **Hooks for inserting a step,** which hide the graph's shape in lifecycle points.
- **Extensions loaded into the engine's process,** which Native AOT can't do, and which bring their dependencies into
  every project.
- **A release policy read from the candidate,** which lets a candidate weaken the authority it's evaluated under.
