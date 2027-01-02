# Workflow engine design

[Implementation plan](workflow-engine-implementation-plan.md) · [Roadmap](../roadmap.md)

It's written for whoever builds the engine and for every session that works by it. The maintainer approved it with
amendments, as [the decision](../decisions.md#the-workflow-engine-design-is-approved-with-amendments) records, and
approved its revision for `2.0.0`, as
[the revision's decision](../decisions.md#the-workflow-engine-designs-revision-for-200-is-approved-with-amendments)
records, its restructuring around configurable workflows, as
[that decision](../decisions.md#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs)
records, and its dependency management, trust model direction and identity, as
[the latest decision](../decisions.md#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments)
records. [Its implementation plan](workflow-engine-implementation-plan.md) lists the steps.

It describes MontaFlow, a development orchestration engine: one .NET program, `montaflow`, that replaces the `1.x`
PowerShell tooling area by area, as one infrastructure designed whole under [the `2.0.0`
direction](../decisions.md#200-keeps-no-compatibility-with-1x-and-is-designed-as-one-whole-from-what-dev-workflows-has-learned).
Its center is a workflow engine: a project states its requirements in its configuration, and the engine resolves, plans,
admits and executes the workflows that meet them, as [the configuration and workflows
design](configuration-and-workflows-design.md) sets out. Its records are data, and the documents a person reads are
rendered from them. It requires no host: the machine verifies, lands, releases and installs on its own, and reaches
GitHub, or any other host, through interfaces of the engine's own.

The `1.x` tooling is about 29,700 lines of PowerShell: 22,700 in 18 modules, 2,000 in 5 commands and 4,900 in 14
actions and the automation's scripts, with about 23,100 lines of tests. Each command a session runs starts PowerShell
and imports every module. The records are Markdown that people read and the tooling parses back as data. A release
reads its gate's result from a GitHub Actions run, and the nightly run, the CI watcher and the SDK taker run on
GitHub's schedules. The measurements below show where the tooling costs time.

## Where the time goes

Measured on December 31, 2026, on the maintainer's machine: 16 logical processors, 32 GB of memory, Windows 11,
PowerShell 7.6.11 and the .NET SDK 11.0.101. Each figure is the median of its runs, or the first and a repeated call
in one process. The measuring scripts and the probe are kept on the machine until the plan's first step measures
again.

### What a command costs before it starts

| Step | Time |
| --- | ---: |
| Starting PowerShell, with no profile | 302 ms |
| Starting PowerShell and importing the tooling | 1,157 ms |
| `git rev-parse HEAD` | 89 ms |
| `git status --porcelain` | 106 ms |
| `dotnet --version` | 265 ms |

### What the commands cost

The documents and records are 67 Markdown files, 1.7 MB of text. The process's memory peaked at 269 MB, during the
documents checks.

| Command | First call | Repeated | Allocated by the first call |
| --- | ---: | ---: | ---: |
| `Test-DocumentStandard` | 19.5 s | 11.7 s | 1,144 MB |
| `Test-DocumentLink` | 9.2 s | 7.7 s | 673 MB |
| `Get-AffectedSet`, rc.11 to `dev` | 2.5 s | 1.9 s | 224 MB |
| `Get-ProjectSession` | 0.5 s | 0.3 s | 9 MB |
| `Measure-WorkTime`, rc.11 to rc.12 | 0.2 s | 0.1 s | 4 MB |

A probe written in C# reads the same 67 files, finds their 2,438 links and resolves each relative file and anchor. It
takes about 100 ms and allocates 9.4 MiB. A whole run, the runtime's start included, takes about 0.45 s, against 10 to
15 s for PowerShell running `Test-DocumentLink`. Its heading rules are simpler than the check's, so it bounds the cost
of the work rather than standing in for the check.

### The gate and landings

The landing at 14de014 ran 303 timed cases, 2,920 s of case time, in 567 s on the machine's processors in parallel.
Its 24 cases of 30 s or more took 1,744 s of it, 60%. They pack, restore or build real projects through `dotnet`,
`npm` and `git`, so most of their time is those tools'. A faster engine shortens the work around them.

Two landings of documents-only changes took 57 s and 99 s, of which the documents check took 23 to 24 s. A third, this
design's first version, took 1,604 s, and 1,556 s of it was a wait for room: other projects' runs kept the processors
94 to 100% busy, and a run waits while they're over three-quarters busy, whatever it needs. Its documents check then
took 30 s.

### CI

The rc.12 candidate's run took 7 min 22 s, 6 min 52 s of it in the job that runs the modules, actions, commands and
build. In Forma's latest candidate run, Dev-Workflows' own steps took about 300 s of about 16,400 s of job time, under
2%. The largest is the comparison pass, 151 s and 111 s, and most of that is `dotnet pack`. The documents check took
17 s and the run's plan 6 s. Forma's own test shards take the rest.

### The records

Since rc.1, `dev` has 779 commits. The time between consecutive commits estimates the time each took, a gap over an
hour counting 15 minutes, as `Measure-WorkTime` counts it.

| Commits that change | Commits | Time |
| --- | ---: | ---: |
| Only records: the changelog, the roadmap, the decisions, the requests and the plans | 83, 11% | 16.6 h, 12% |
| Only other documents | 256, 33% | 37.6 h, 28% |
| Code and other files | 440, 56% | 81.6 h, 60% |

Opening a version changed 20 files, most of them to rename the release in their links. The rule on when the roadmap's
status changes is stated in 6 documents.

### What the measurements show

1. **Text processing in PowerShell costs about 75 times what the same work costs in compiled code,** in time and in
   memory allocated, and a whole run about 25 times.
2. **Every command pays about 1.2 s to start,** before it does anything.
3. **A run waits on the machine's whole load rather than on what it needs,** so a documents check waits as long as a
   gate would, and that wait can take more of a change's time than its work.
4. **The records cost more of a model's time than of the machine's:** their exact Markdown forms, the same rule
   written in several documents, and the release name written into every link.
5. **A project's own builds and tests dominate its CI,** so the program shortens landings, document checks and record
   keeping, and a project's builds only where Dev-Workflows' own steps sit in them.

## Goals

- **Managing any number of projects feels as close as possible to managing one.** The engine's sophistication shows in
  what developers accomplish with minimal effort.
- **Design for the vision, build for the need, deliver value continuously.** The architecture accommodates the
  complete long-term vision, and the implementation goes on through meaningful capabilities, each usable on its own:
  - boundaries and contracts are established early, and an abstraction comes only where the architecture justifies
    it;
  - no future capability is built speculatively, and no temporary solution adds architectural debt;
  - simple scenarios stay simple, and complexity grows with a project's needs;
  - extensibility never costs performance, correctness or maintainability;
  - the architecture evolves with experience, and an earlier decision is reconsidered where implementation,
    measurements or new requirements show a better approach.
- **The vision informs the architecture without becoming a prerequisite:** advanced workflow composition, reusable
  operations and workflow libraries, more hosts and execution environments, project policies and extensions,
  coordination across projects, visual workflow composition with drag-and-drop editing, execution visualization,
  historical analysis and performance optimization, and more automation and agent integrations.
- **Each substantial capability has its own MVP,** chosen by its frequency of use, its effect on development time, the
  operational problems it solves, its value to several projects, its architectural dependencies, and the work and
  waiting it removes.
  - An MVP names the problem it solves, its smallest useful scenario, the foundations it needs, the guarantees it
    keeps, how its effect is measured, and what later increments bring.
  - An MVP is production quality within its supported scope. Incomplete functionality is acceptable where it's
    identified, and compromised correctness, integrity or architecture isn't.
  - A technically functional foundation is an implementation milestone. An operational MVP also gives its users
    meaningful value.
  - Defining or delivering an increment adds no administrative requirement.
- **The operational priorities, in order:** fast local runs of single operations, the documents' verification,
  resource admission across concurrent projects, the affected set and incremental verification, reusing valid
  verification results, local integration and landing, configurable workflows with a project's customization, and
  preparing and verifying a candidate. Configuration's and workflow composition's foundations come early, since the
  others depend on their contracts.
- **The guarantees hold, and the behavior is designed afresh.** Correctness, security, determinism, reproducibility,
  test isolation, release integrity and maintainability hold. A `1.x` behavior stays only where it's still right, and
  this design states each one that changes. Each stage reviews its area's rules, the cycle
  [the local integration design](local-integration-design.md) sets out among them, rather than carrying them over.
- **Budgets that representative measurements validate.** They're targets, never a reason to give up a guarantee,
  correctness or coverage:
  - a command that only reads answers in under 100 ms, its start included, beyond the git processes it runs;
  - the documents check reads 2 MB of Markdown in under 300 ms, allocating no more than four times its input;
  - landing a records-only change takes under 10 s, beyond git's own fetch and push.
- **The engine's own gain is measured apart from the whole cycle's.** The time to feedback, the time to integration,
  the waits for resources and whole development cycles go on being measured, so a faster engine is never mistaken
  for faster development. Complete scenarios are measured beside each operation's benchmarks: correcting a small
  defect, building a small feature, changing documentation, integrating several related changes, working across
  several projects at once, and preparing and releasing a candidate, each with its execution, waiting, repeated work,
  approvals and administrative overhead.
- **The engine stands on its own.** It works without a particular agent or host, and without a running service.
- **Sensible defaults, and each project's own workflows.** The built-in workflows work with no configuration. A
  project simplifies, extends or replaces them as its requirements, size and complexity call for, without justifying
  each difference, while the engine's invariants and the project's policies hold whatever it customizes.
- **Development stays fast.** An operation runs on its own, feedback comes in seconds where the work allows, a small
  defect is reproduced, fixed and verified without the integration or release workflow, and an ordinary iteration
  takes minutes. The workflow infrastructure adds no work an ordinary change doesn't need.
- **No host is required.** The machine verifies, lands, releases and installs on its own. It needs a host only for
  what only a host gives: a platform the machine lacks, protection for its branches, and its pull requests. A host's
  CI is one more runner of the same contract, on whichever host a project uses.
- **Decisions hold as the product grows.** More projects, machines, sessions and hosts change no rule. Where a rule
  can be measured or derived, it is, rather than kept by hand in each project.
- **Records are data, and documents are rendered from them.** A person reads Markdown, and nothing parses it back.
- **Each fact is written once:** a link's target, the release name and a rule's text.
- **One authoritative implementation for each responsibility.** The command line, the MCP server, the automation, the
  host adapters and any later front end call the same engine operations. A rule the engine can decide
  deterministically, the engine enforces, so no session carries out by hand a procedure the infrastructure can
  perform.
- **Each engine version implements its own contract.** A caller resolves the engine the project pins and uses it. A
  new field, record kind, ecosystem, host or front end is an addition, and a change that breaks a contract goes
  through the breaking-change rules.
- **Each project migrates, and then uses `2.0.0` alone.** The `1.x` tooling goes on working on its own until what a
  project uses has its replacement. A migration keeps the project's history and its releases' integrity, and no
  project's upgrade forces another's.

## Concepts

- **The workflow engine** is the library that holds every rule the tooling decides and the one pipeline that
  executes every operation: configuration, resolution, policies, planning, admission, execution and results. It's the
  one implementation of each rule.
- **An operation** is the unit the engine runs, with a stable, lowercase, dotted identifier such as
  `documents.check`, and a definition of its parameters, contracts, declared inputs, capabilities, resources,
  permissions and effects.
- **A workflow** is a declarative definition of steps, each using an operation, with their dependencies, conditions,
  hooks, policies and resources. The built-in ones are named `default.<id>`.
- **A policy** states what a protected operation must satisfy: the steps it requires, the artifacts that must verify
  and the approvals it needs. It's read from the project's trusted source, never from the candidate.
- **An execution plan** is what the engine will run for a workflow, and why: each step scheduled, omitted or reused,
  their order, and the resources, approvals and capabilities they need. It's made with no side effect.
- **The program, `montaflow`,** runs the engine's front ends: a command line, and an MCP server for agent
  sessions.
- **A host** is a service a project's repository and CI live on, such as GitHub, GitLab, Azure DevOps or Forgejo. The
  engine reaches it only through [the host interfaces](#the-host-interfaces).
- **A runner** runs every job of a project's gate on one commit: the machine, or a host's CI.
- **The gate's attestation** is the signed statement of one gate run's result on one commit, kept in git.
- **Admission** starts a run once the machine has room for what that run's checks were measured to need.
- **A record** is one permanent fact the project keeps, as data: a work item, a decision, a change, a release or a
  request.
- **A milestone** is a change in a record's state that the project keeps: work starting or ending, a decision, an
  approval needed, a block, a deferral or a release.
- **Live progress** is what a session is doing now: investigating, implementing, testing, reviewing, waiting, or
  fixing a failed verification. It's operational state, never a record.
- **The record store** is the folder `records/` at the repository's root, one JSON file for each record.
- **A rendered document** is Markdown the program writes from records and templates, such as the changelog and the
  roadmap. It's committed, so a person reads it on `dev`, and it's never edited by hand.
- **A written document** is Markdown a person or a session writes, such as a design or a guide. It uses relative links
  and no template syntax, so it reads the same in an editor and on any host.
- **A fragment** is a rule's text kept once, in `rules/`, built into the program, and included by name in each
  rendered document that states it: the project rules, the machine rules and the skills.
- **A link name** is how a record or a fragment links to a document's section, such as
  `docs/verification.md#the-affected-set`, checked when it's rendered.
- **The machine store** is one SQLite database for the machine, `~/.montaflow/machine.db`, holding its
  operational state: admission's measurements and reservations, live progress, the projects' pins, the work registry,
  peer waits and the record of passes.
- **The project's configuration** is `montaflow.yaml` at the repository's root, and the files it references,
  under one versioned schema: the project's identity, the engine release it pins, its workflows, its verification,
  its resources, its policies' source, its releases, its destinations and its hosts.
- **A distribution** is a release's program for each supported platform, a Native AOT binary, with the SHA-256 digest
  of each.
- **The launcher** is the `montaflow` a session runs. It reads the release a project pins, installs it where the
  machine lacks it, and runs that release's program from the machine's MontaFlow home.
- **A resource's lifetime** is what it lasts as long as: an execution, a session, a piece of work, or the project, as
  [Resources and their lifetimes](#resources-and-their-lifetimes) sets out.
- **A contract** is the versioned JSON shape of an engine operation's input and output, the same for the command
  line and the MCP server.

## The execution architecture

Every piece of work the engine does goes through one pipeline, and
[the configuration and workflows design](configuration-and-workflows-design.md) sets out each of its parts.

```mermaid
flowchart LR
    configuration["Configuration"] --> resolution["Resolution"]
    resolution --> policies["Policies"]
    policies --> plan["Plan"]
    plan --> admission["Admission"]
    admission --> execution["Execution"]
    execution --> results["Results"]
```

- **The areas are operations and workflows on that pipeline,** with no execution mechanism of their own: the
  documents check, the affected set, integration, landing, release, publishing and deployment.
- **An operation runs on its own through the same pipeline,** as a plan of one step, with the same contracts,
  policies, admission, diagnostics and results. `montaflow documents check` needs no workflow.
- **Five questions are answered apart:**

  | Question | Answered by |
  | --- | --- |
  | Does the operation apply? | Its condition, and whether the affected set reaches it |
  | Can this environment run it? | The capabilities it requires |
  | When can it run? | Admission |
  | May it run? | Authorization, under the policies |
  | Were its requirements met? | Verification |

- **One dependency model serves the affected set, the plan and result reuse.** Each operation declares what it reads,
  and whether a step is affected and whether its earlier result is still valid are separate questions. Where the
  information is incomplete, the affected set widens, and no result is reused.
- **The engine carries out every deterministic responsibility:** discovering the project, validating its
  configuration, resolving workflows, the affected set, planning verification, admitting resources, coordinating
  execution, reusing valid results, managing worktrees, validating commits, the landing's requirements, the records,
  preparing and verifying releases, cleanup and recovery, and operational diagnostics. Each area takes its
  responsibilities as it moves into the engine, and the instructions that described them go.

## Architecture

The engine is C# on .NET 11, in the folder `engine/` at the repository's root. Its assemblies form layers that
reference each other in one direction, and an architecture test holds every reference. An assembly is added where a
dependency, a deployment boundary or a test calls for one, once something uses it.

### The layers

Each name in the diagram is its assembly's, after `AlonSoft.MontaFlow.`, and each arrow is a reference.

```mermaid
flowchart BT
    subgraph frontEnds [Front ends]
        CommandLine
        Mcp
    end
    subgraph adapters [Adapters]
        Git
        Yaml
        Machine
        GitHub
        Storage
        Packages
    end
    Program[The program] --> frontEnds
    Program --> adapters
    frontEnds --> Core
    adapters --> Core
    Core --> Contracts
```

| Layer | Assembly | What it holds | References |
| --- | --- | --- | --- |
| The contracts | `AlonSoft.MontaFlow.Contracts` | Each engine operation's input and output, the gate attestation's predicate, and their versions, with no logic | — |
| The engine | `AlonSoft.MontaFlow.Core` | The engine as a library: the configuration, workflow and policy models, composition, resolution, planning and execution, the operations' definitions, the records' model and rules, Markdown scanning and rendering, the dependency model and the affected set, admission, versions, landings and releases, the host interfaces, and the interfaces it reads and runs through | Contracts |
| An adapter | `AlonSoft.MontaFlow.Yaml` | YAML's syntax: reading the configuration into syntax trees with each value's position, and editing it while keeping its representation | Core |
| An adapter | `AlonSoft.MontaFlow.Git` | Git, run as a process, its machine-readable output parsed as bytes | Core |
| An adapter | `AlonSoft.MontaFlow.Machine` | The machine as a runner: running operations and extensions as processes, measuring each run's processor time and memory, and the machine's signing providers | Core |
| An adapter | `AlonSoft.MontaFlow.GitHub` | GitHub's adapter for the host interfaces: its API, Actions, artifacts and rulesets | Core |
| An adapter | `AlonSoft.MontaFlow.Storage` | The record store's files and the machine store's database | Core |
| An adapter | `AlonSoft.MontaFlow.Packages` | Each package ecosystem: NuGet and npm, and one more as an addition | Core |
| A front end | `AlonSoft.MontaFlow.CommandLine` | The commands, on System.CommandLine | Core |
| A front end | `AlonSoft.MontaFlow.Mcp` | The MCP server's tools, on the MCP SDK | Core |
| The program | `AlonSoft.MontaFlow` | `montaflow`: its entry point, which composes the other assemblies and runs the command it's given | All of them |

- **`Contracts` references nothing and holds no logic,** so a tool that reads the engine's answers can take it alone.
- **`Core` references `Contracts` alone,** and no process, file system, network, SQLite, host or agent type. It reads
  and runs through interfaces the adapters implement, so every rule is tested in memory. Its operations take and
  return their contracts, so the engine's model becomes a contract once, in `Core`.
- **An adapter or a front end references `Core` alone.** Each further host is an adapter of its own, such as
  `AlonSoft.MontaFlow.GitLab`, so a project composes only the hosts it uses. YAML's syntax is an adapter too, so
  the library that reads it stays out of `Core`, and the engine's model is independent of its format.
- **A front end holds no rule.** It maps its input to an operation and the operation's result back, and it's the one
  assembly that takes its library, System.CommandLine or the MCP SDK.
- **The program composes the other assemblies,** and holds no rule and no front end of its own.

### Three representations

A record has three shapes, and each can change without the others:

- **its file,** the shape the record store holds, with its `schemaVersion`, in its concept's `Format/` folder in
  `Core`;
- **its model,** the immutable value the engine's rules work on, in its concept's `Snapshot/` folder;
- **its contract,** the shape an operation answers with, in `Contracts`.

A record's file migrates, as [the record store](#the-record-store) sets out, without changing what a caller reads,
and a contract takes a new version without rewriting a project's records.

### Inside an assembly

- **Each assembly has one public entry,** `AddDevWorkflows<Name>`, which registers its services explicitly, never by
  scanning, with `<Name>Options` and its validator where the assembly takes settings. Types are internal by default,
  public only where another assembly needs them.
- **Composition uses Microsoft.Extensions.DependencyInjection.** The .NET Generic Host is taken only where a
  measurement shows that a command that only reads still answers within [its budget](#goals) with it.
- **`Core` keeps a folder for each concept, `Features/<Concept>/`,** named as this design names the concept, such as
  `Records`, `Documents`, `Admission` and `Landings`. It holds the concept's operations and rules, with `Format/` and
  `Snapshot/` where the concept has them. `Infrastructure/<Concern>/` holds the interfaces `Core` reads and runs
  through, such as processes, files and the clock.
- **A type's name says its role,** and each role's word means one thing in every assembly. A type with none of these
  roles is named for what it is.

| Name | Role |
| --- | --- |
| `*Reader` | Reads, and changes nothing |
| `*Writer` | Writes |
| `*Parser` | Turns bytes into a model |
| `*Renderer` | Turns a model into text |
| `*Validator` | Checks a value and gives its problems |
| `*Options` | An assembly's settings |
| `*Snapshot` | An immutable model |
| `*Result` | An operation's outcome, with its refusals' kinds in an `*ErrorKind` |
| `*Command` | A command of the command line |
| `*Tool` | A tool of the MCP server |
| `Json*` and `*JsonContext` | A file's shape, and its source-generated serializer |

### Names

Each vocabulary has one form, so a name's shape says what kind of name it is.

| Vocabulary | Form | Examples |
| --- | --- | --- |
| An operation | `<area>.<verb>`, lowercase and dotted, the area naming the record or concept it acts on | `item.start`, `documents.check` |
| A command | The operation's parts as words, or one word for a command over the whole project | `item start`, `documents check`, `render` |
| An MCP tool | The operation's parts joined by underscores | `item_start`, `documents_check` |
| A condition | camelCase | `publishesPackages` |
| A workflow, a step or a group | kebab-case | `integration`, `integration-tests` |
| A JSON field | camelCase | `schemaVersion`, `nextStep` |
| A JSON value from a fixed set | kebab-case | `in-progress`, `missing-anchor` |
| A file or a folder the engine reads or writes | kebab-case | `records/items/workflow-engine.json` |

- **An operation has one name, its identifier,** and each other vocabulary derives from it: `documents.check`,
  `documents check` and `documents_check`. The configuration's `uses`, the documents and any later front end name it
  the same way.
- **Every name in these vocabularies is part of a contract,** so renaming one is a breaking change.

### Tests and the build

- **Each assembly has a test assembly, `<Assembly>.Tests`,** whose folders mirror its assembly's, with `Support/`
  mirroring them for its fakes. Fakes that several test assemblies share are in
  `AlonSoft.MontaFlow.Tests.Support`, and `AlonSoft.MontaFlow.Architecture.Tests` holds the references the layers
  allow. The tests run with xUnit on Microsoft.Testing.Platform.
- **`benchmarks/` holds the benchmarks,** whose results are recorded.
- **`engine/` holds what every assembly shares:** the .NET SDK the release pins, each package's version, once, and the
  build's rules. Those are nullable references, warnings as errors, the .NET analyzers at their latest level with code
  style enforced in the build, and the trimming and AOT analyzers.

```text
engine/
├── AlonSoft.MontaFlow.slnx
├── global.json, Directory.Build.props, Directory.Packages.props
├── src/            an assembly to a folder, named as the assembly
├── tests/          a test assembly to a folder, named as the test assembly
└── benchmarks/
```

## Hosts

The engine adopts each host's own services and builds none of its own: no CI service, no scheduler and no code host.
What it owns is the contract those services run: what a gate run is, and what its result states.

| Need | Adopted | MontaFlow builds |
| --- | --- | --- |
| Keeping the repository | Git, on any host or none | Nothing |
| Running every job on a commit | A host's CI, such as GitHub Actions, GitLab CI, Azure Pipelines or Forgejo Actions, and the machine | A minimal workflow for each host, generated from the engine's definition of the jobs, each step a call to `montaflow` |
| Scheduling the nightly run, the watcher and the taker | A host's schedule, or the operating system's scheduler on the machine | Nothing |
| Stating a gate run's result | An in-toto attestation, the format SLSA, GitHub and GitLab use | The schema of what a gate run states |
| Branches, their protection, tags and pull requests | Each host's API | An adapter for each host |
| Publishing | Git tags, and each package feed's own protocol | Nothing beyond the publishing destinations it has |

### The host interfaces

- **The code host:** branches and their protection, tags, pull requests, the automation's identity, and the host's
  artifact store.
- **The runner:** runs every job of the gate on a commit and hands back the gate's attestation. The machine is one
  runner, and each host's CI another.
- **The publishing destinations,** as they are today.

A schedule needs no interface. The host's schedule or the operating system's scheduler runs a `montaflow`
command, which decides whether there's work.

### Capabilities

Hosts differ most in their protection rules, required reviews and automation identities, so the portable core is
smaller than any one host's features.

- **Each adapter declares what its host can do:** protection rules, required reviews, the automation's identity,
  keyless signing and an artifact store.
- **A step that needs a capability the host lacks refuses,** naming the capability and the host. It never skips the
  step in silence.

### Adapters and their tests

- **Every adapter passes the same contract tests,** against the host's API or a recording of it, so a new host is
  proven by passing them.
- **GitHub's adapter comes first, and the machine's beside it.** The machine's is a second implementation from the
  start, so the interfaces never take GitHub's shape.
- **A further host comes when a project needs it.** Forgejo and Gitea run GitHub Actions' workflow syntax, so their
  generated workflows are nearly GitHub's, and they're the cheapest proof that the contract holds.
- **A workflow is generated, and stays minimal:** the engine renders each host's workflow files from its own
  definition of the jobs, each step a call to the program. Moving a project to another host renders that host's files
  from the same definition.

## The gate's attestation

The direction is approved, and the replacement for today's release verification waits for
[the trust model](#the-trust-model).

- **A gate run states its result as an in-toto statement.** Its subject is the commit, by its git commit digest, and
  each artifact the run built, by its SHA-256 digest. Its predicate, a type MontaFlow defines and versions, gives
  each check, its verdict and its configuration, the runner, and when the run started and ended.
- **It's signed where it's made, in a DSSE envelope,** the format in-toto signs with. Signing mechanisms are
  interchangeable providers, such as the key git signs the machine's commits with, a protected signing key a host
  keeps, or a host's keyless signing. A protected signing key is the first provider for a host's runner, once the
  trust model is approved.
- **It's kept in git,** as a note on the commit it states, so it moves with the repository to any host. A host's
  runner hands it over through the host's artifact store, and the command that verifies it writes the note, so CI
  needs no right to push.
- **A release reads it in place of a host's runs,** once the replacement has shown guarantees equal to today's
  release verification. Until then, `Find-GateRun` and the release check verify each release as they do now, and the
  attestation is verified beside them.

### The trust model

The trust model's architectural direction is approved, as
[the decision](../decisions.md#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments)
records. Its final approval waits for a revised proposal, which develops beside the other stages. The install's
integrity is built and demonstrated before any executable artifact is distributed for consumption, and ordinary
development takes no approval ceremony the model doesn't need.

- **Root authority:** root keys are kept offline, independent of development and release-signing keys, and a root
  operation is exceptional.
  - A two-of-three threshold for a root change is investigated, with the keys stored independently and recovery from
    a key's loss or compromise. Several keys needn't mean several people.
  - A root's rotation is verified under both the previous root and its replacement.
  - Established TUF infrastructure is weighed before the engine builds an equivalent mechanism.
- **Release signing:** a separately authorized release key signs ordinary releases, kept apart from Git commit and tag
  signing. A host-independent release signature is the preferred authority, and a host's provenance and attestations
  are additional evidence wherever they exist.
- **What a signature establishes:** a valid signature counts only where its signer is authorized for the operation and
  the signed statement meets the operation's requirements. The evidence is verified against expectations established
  independently of the candidate:
  - the repository's identity and the exact source commit;
  - the authorized build workflow and its revision;
  - the build's inputs and configuration, its platform and its toolchain;
  - the verification the release requires;
  - the artifacts' digests;
  - the release's identity and purpose.
- **Initial trust:** a clean machine and a project's first adoption take a bootstrap established independently of the
  release they trust. A fingerprint in a release's own README doesn't establish that release's authority. A project
  pin trusted earlier may establish trust where it applies. The model documents the authority behind each initial
  trust and the assumptions it needs.
- **Trust over time:** the model accounts for trust's first establishment, a key's replacement, its loss and
  compromise, revocation, expiration, rollback, stale trust information, recovery after a long period offline, and a
  machine that skipped several root revisions.
- **Offline operation:** these operations are distinct, each with its own freshness, expiration and revocation
  requirements:
  - running an installation already trusted, which contacts no remote service;
  - installing an artifact against an established pin;
  - adopting a new release;
  - updating the trusted authorities;
  - a protected release or publishing operation.
- **What else it covers:**
  - the policies' trusted source and its change, as
    [the configuration and workflows design](configuration-and-workflows-design.md#the-trusted-source) sets out;
  - identities and their authority: the logical roles a project maps to identities through its providers, and a
    change of either;
  - the install's five trusts, as [The pin and trust](#the-pin-and-trust) sets out;
  - local verification kept apart from release authorization;
  - the runners, platforms and checks a project requires for a release;
  - several attestations for one commit;
  - preserving git notes and synchronizing them between clones and hosts;
  - a project with no host, and recovery where an attestation is unavailable.

These rules hold whatever it decides:

- **A candidate never establishes its own trust,** and never reduces what its release is required to verify. The
  expectations a release is verified against never come from the candidate's own files.
- **The candidate never controls the enforcement,** its credentials or its authorization context, and a release's
  authorization stays independent of the candidate and the environment it runs in.
- **Approval evidence names its exact subject:** the commit, the artifacts, the policy's revision and the destination.
  The engine verifies the approval and the artifacts' integrity again before the protected operation runs.
- **The trust architecture depends on no host.** A project may require independent CI verification, a host's runner
  beside the machine, though the engine itself runs without a host.
- **Release integrity's cost stays out of ordinary development.** Ordinary development, integration, protected
  verification and release each keep their own requirements.

## Admission

A run starts once the machine has room for what its checks need, measured, rather than once the whole machine is
under a fixed load. A small operation never routinely waits behind an unrelated large one where both can run safely.

### Interactive and batch runs

- **A run is interactive where a session is waiting on it now,** such as an inner-loop check or a command's own work,
  and a batch run otherwise, such as a landing's affected set, a gate or a nightly run.
- **An interactive run goes ahead of every waiting batch run.**
- **A batch run runs at below-normal processor priority,** so interactive work stays responsive while both run.

### Reservations

- **Admission decides and reserves in one write transaction of the machine store,** so two runs can never both take
  the last room. SQLite's write lock orders them, on every project's runs alike.
- **A reservation names its holder** by its process ID and the process's start time, so a reused process ID never
  holds another run's room.
- **A reservation holds until its process ends,** however it ends. Each admission first releases every reservation
  whose holder isn't running, so a crashed run's room comes back at the next admission, with no timeout to wait out.

### Order and starvation

- **Waiting runs are served in the order they asked,** interactive runs first.
- **The run first in line keeps its claim on the room as it frees,** so later, smaller runs never keep an expensive
  check from starting.
- **A run behind it starts at once where it fits beside that claim,** or where its measured duration ends before the
  first run's room is expected to come, from the running runs' measured durations, as a batch scheduler's backfilling
  does. A small operation then waits behind an unrelated large one only where starting it would delay the large one.

### Measuring demand

- **Each run of a check records its demand** in the machine store: its wall time, its processor time and its peak
  memory, for its whole process tree, by project, check and configuration. Windows accounts for the tree through a job
  object, Linux through a cgroup where the machine gives one, and Linux and macOS otherwise through the children's
  resource usage.
- **A run's demand is what its checks took,** the highest of each check's last five runs: its processors, as
  processor time over wall time, and its peak memory.
- **A container a check starts is outside its process tree,** so the operation's definition names the containers it
  starts, by name patterns, and their usage is read from the container engine while the check runs.
- **Shared infrastructure,** such as a database server or an emulator several runs use, is measured and reserved as
  its own entry while it runs, once however many runs use it, and released when it stops.
- **Contention distorts a run's duration more than its demand,** so demand is processor time and peak memory, and the
  expected duration comes from runs that started with room for their demand.
- **A demand that changes substantially shows at once:** a run's usage is read while it runs, and where it passes its
  reservation, the reservation grows to it. A rise counts from the next run, a fall once five runs show it, and a
  change to the check's configuration starts its measurements afresh.
- **A check never measured asks for the room a `1.x` run asks for:** processors under three-quarters busy, and a
  quarter of the memory or 4 GB available. Its first run records its demand.

### Measuring admission

- **Each run records when it asked, when it started and when it ended,** with its class, so
  `montaflow admission report` gives the feedback latency of interactive runs and the throughput of batch runs.
- **A change to admission is measured in paired runs** against the commit before it, for both latency and throughput,
  and kept only where it helps.
- **The same rule holds on every machine and runner,** each against its own processors and memory, and no project
  marks a check by hand.

- **Admission applies to every operation alike:** a workflow's steps, its hooks, its extensions and an operation run
  on its own. The engine's commands take admission themselves, and the agent hooks route a heavy command a session
  starts through it, so no rule asks a session to.
- **A requirement measurement can't give is declared:** exclusive access to a device, a database or a deployment
  environment, in the project's configuration. No operation is classified by hand by what it costs, where its demand
  can be measured.

## Records and documents

### The record store

Each record is one file, so two branches rarely change the same file, and a conflict names the one record both
changed.

| Record | File | Rendered into |
| --- | --- | --- |
| A work item | `records/items/<slug>.json` | The roadmap, and its changelog entry's Work table once released |
| A decision | `records/decisions/<date>-<name>.json` | The decision record and its index |
| A change | `records/changes/<version>/<name>.json` | Its version's changelog entry |
| A release | `records/releases/<version>.json` | Its changelog entry's date and requests |
| A request | `records/requests/<slug>.json` | The record of requests |

- **Every record gives `schemaVersion`, and a release reads and writes one schema, its own.** A record of any other
  schema is refused, naming the command that converts it.
- **`montaflow records migrate` converts a project's records** to the release's schema, as a step of its own in
  the commit that takes the release, never inside another command.
- **A record's prose is a Markdown fragment** in a string field: a decision's reasoning, a change's line.
- **The files are written one way:** two-space indentation, properties in their schema's order, LF line endings and
  a final newline, so a change shows only what changed.
- **Meaningful references stay valid.** A decision imported from Markdown keeps the anchor its links use, and a new
  record's anchor comes from its slug.
- **What the records determine reliably is derived,** never written twice: a decision's status from the decisions
  that supersede it, a release's contents from its changes, the roadmap's rows from the work items' states, a
  request's outcome from its recorded resolution, and each index from the records it lists. The roadmap keeps its
  Stage and Next step columns where they're useful, changed through the work items' records.

### A record's identity

- **Every record keeps an immutable machine identity,** `id`, a UUID. A new record takes a time-ordered one, version
  7, when it's made. A record imported from today's Markdown takes a name-based one, version 5, from the project's
  name, the record's kind and its number or name, so importing again gives the same identity.
- **A work item and a request also keep:**
  - a permanent number in the project, which never changes once given;
  - a readable slug, made from the title when the record is made, which is the file's name and is fixed once the
    record lands;
  - a title, which can change without changing the record's identity, its number or its slug.
- **Existing numbers and references stay valid.** An imported record keeps the number it has.
- **A reference names a record by its identity,** and a rendered document shows its number, once it has one, and its
  title.

### Numbering at landing

A record made on a branch has no number until its first landing on `dev`, so two branches never pick a number
without seeing each other's.

1. **The landing command prepares the landing:** it rebases the branch onto `dev`'s tip, as it does now.
2. **It numbers each record on the branch that has none,** from the next number above the highest that `dev`'s tip
   holds for its kind, in the order of the records' identities, so the result depends only on `dev`'s tip and the
   branch.
3. **It writes each number into the commit that adds its record,** and renders the documents that commit reaches,
   rewriting the branch's commits from there as a rebase does. No commit of its own is added.
4. **It refuses a slug `dev`'s tip already holds** for another identity, naming both records.
5. **The final verification runs on the result,** the tip's affected set, before `dev` moves.
6. **`dev` moves only by fast-forward from the tip the numbers were read from.** Where another landing moved it
   meanwhile, this one refuses, as it does now, and the landing prepares again from the new tip and takes the next
   numbers.

So a number is unique because `dev` moves only from the tip it was allocated against, never because git happened to
report a conflict. Only a landing on `dev` gives numbers: an agent's landing on a batch's integration branch gives
none, and the batch's landing gives them all. The numbering never invalidates a review or a manual check: their
records cover a record's file apart from its number, and a rendered document through the records it renders.

### Rendering

- **The program renders each document from its records and its template,** the record forms in `docs/templates/`.
- **A render reads only the records at one commit,** never git's history, the clock or the machine, so the same
  records always render the same documents.
- **A rendered document opens with a comment** that names the command that renders it and the records to edit.
- **The documents check renders each document in memory** and compares it with the committed file. A difference
  names the document, its first differing line and the record to edit. It replaces most of the 6,862-line documents
  module.
- **After a merge or a rebase, `montaflow render` regenerates every rendered document** from the combined
  records, so a conflict in a rendered document always resolves without a merge driver. A merge driver the install
  configures in each clone only saves that step.

### Each fact once

- **Written documents link relatively,** and name no release.
- **The program holds the rules, the fragments and the templates,** built in from the repository, and renders every
  copy a project or the machine uses: the machine rules, the project rules, the skills, the agents' definitions, the
  hooks and each host's workflows, with absolute links at its own release. A project's install needs no checkout of
  MontaFlow, and no copy of a rule is kept by hand.
- **The documents check holds each rendered copy a project commits** to its rendering, as it holds a rendered document.
- **Opening a version changes `VERSION` and adds the version's first change,** and nothing else.
- **A rule's text is a fragment,** included by name where it's stated, so a rule changes in one file. A written
  document links to the rule rather than restating it.
- **A link name that names no file or section fails the render,** naming the record or fragment that gives it.

### The documents check

`documents.check` checks that every Markdown document's links and anchors resolve, as GitHub shows them.

- **A document is read as GitHub renders it:** its block structure as commonmark.js 0.31.2, CommonMark's reference
  implementation, and cmark-gfm, GitHub's renderer, read it, and where the specification's text differs from both, as
  they read it. A link in a code block or in inline code is text.
- **A relative link names a file or a folder that exists,** and an anchor in it a heading or an id its document holds,
  as GitHub gives them. A line link into a file GitHub shows as its source names lines the file holds.
- **A link into the repository at the release or at a branch the input names** is checked as a relative link is, since
  the documents reach that branch with the commit checked. One at any other ref is checked in the repository's history:
  the history holds the ref, the ref the path, and the path's document the anchor or the lines.
- **A pinned document, one a project installs rather than reads in the repository,** links into the repository at the
  release alone, and relatively only to an anchor of its own or within the pinned folder that holds it.
- **Any other address is left alone.**
- **The check reads nothing outside its repository.** A path that climbs out of the root, or whose real place is outside
  the root's, each link along it followed as Linux and macOS follow it, on every platform, is a missing path. In a tree
  that holds still while it's read, a missing path is never read, and listing a folder or following a link, the check
  looks at no place but those within the root and the root's own ancestors. A ref is checked by git's rules for a ref's
  name, or as an object ID, before git reads it.
- **A repository the check can't read is a refusal,** naming what couldn't be read, and git that doesn't start is a
  refusal of its own.

## Progress and milestones

Live progress shows what's happening now, and milestones show what the project has established. The work stays
visible all the time, and reporting it never becomes repository maintenance.

| | Live progress | Milestones |
| --- | --- | --- |
| What | Investigating, implementing, testing, reviewing, waiting for resources, waiting for another session, fixing a failed verification | Work starting and ending, a decision, an approval needed, a block, a deferral, a release |
| Kept in | The machine store | The record store, in the repository |
| A change takes | One write to the machine store, with no commit, push or verification run | A record changed in the commit of the work that establishes it, wherever there's one |
| Read through | `montaflow status`, and the stalls `Watch-Work` reports | The roadmap and the changelog rendered on `dev` |

- **A milestone goes in the commit of the work that establishes it:** a start in the work's first change, an approval
  needed in the change that proposes, an end in its last change, and a release in the release's own commit.
- **A milestone with no work to carry it,** such as a decision taken in conversation or a block from outside, is a
  change of its own, and lands as any change does.

```text
montaflow item start workflow-engine
montaflow progress set Testing --item workflow-engine
montaflow change add --kind Fixed --item project-sessions --text "..."
montaflow decision add --by maintainer --file decision.json
```

The record commands write the record and render the documents in the working tree, for the work's commit to carry.
`progress set` writes only the machine store.

## Resources and their lifetimes

Each resource the engine makes or tracks has one lifetime, and it ends only with that lifetime.

| Lifetime | Its resources | It ends |
| --- | --- | --- |
| An execution's | An admission's reservation, a run's temporary files, and the processes and containers a check starts | When the process that holds it ends, however it ends |
| A session's | The session's worktree, its live progress and its peer waits | When the session ends, unless the resource holds work |
| A work's | A piece of work's branch, its worktree, its `.sandbox` items, and a container or volume it keeps | When the work lands or the maintainer abandons it |
| The project's | The records, the history and the releases | Never |

- **A process ending releases only the resources whose lifetime is its own,** and a crashed process keeps no
  reservation. Recovery tells an abandoned resource from one in use by its holder: its process's ID and start time.
- **An interrupted session leaves its recoverable work intact:** a worktree with uncommitted changes, or commits no
  other branch holds, stays with its work, and the next session lists it.
- **Cleanup never discards uncommitted changes, outstanding work or valuable development state.** It removes what no
  lifetime holds any longer and what holds nothing of value, and names each thing it keeps and why.

## What the engine enforces

- **A rule the engine can decide deterministically is the engine's:** its commands enforce it, and the instructions
  keep what needs judgment, context or an explicit decision. Each stage moves its area's rules into the engine and
  deletes their text from the instructions.
- **Git hooks give immediate local feedback,** and no guarantee rests on them alone. The engine installs a hook that
  holds a commit's message to Conventional Commits and refuses an attribution trailer, and one that refuses a push to
  a branch reserved for releases outside the release command.
- **Release integrity, authorization and protected branches are enforced independently of the hooks:** by the release
  command's own verification, by the gate's attestation, and by the host's protection rules.
- **Four kinds of hooks run engine operations:** git hooks and agent hooks connect the engine to git and to an agent,
  and workflow and step hooks extend a workflow, as
  [the configuration and workflows design](configuration-and-workflows-design.md#hooks) sets out.
- **The agent hooks start and guard a session:** a session-start hook runs the cleanup, reads the CI state and starts
  the watch over the work, and a heavy command a session starts goes through admission.
- **Each session that needs a working state of its own works in a worktree of its own.** No session touches
  another's working files, index, uncommitted changes, build output, temporary resources or verification snapshots.
  The engine allocates each worktree, records its owner, recovers it after an interruption and cleans it up.
- **The record commands carry a change's milestones,** its changelog line and its work item's state, so no session
  writes them by hand.
- **A watch over remote state paces itself** within the limits the machine's sessions share.

## The machine store

- **The machine's operational state is one SQLite database in WAL mode,** read and written in transactions by each
  process that needs it. No process runs to hold it.
- **It replaces the files moved into place today,** whose replacement has to retry while another process holds them
  open.
- **It holds the machine's operational state:** resource measurements and reservations, project registrations, the
  installations and their verification, the projects' pins, worktree registrations, sessions, live progress,
  verification results, execution history, peer waits and recoverable caches.
- **It holds no permanent fact.** Its reservations and live progress last as long as their processes, its results and
  measurements are evidence a run can establish again, and its pins and registry index what the projects' own files
  hold. It's never the only place that holds what a project's history needs.

### Verification results

- **A result is reused only while its complete relevant inputs stay valid:** the source files, the dependencies, the
  configuration, the operation's and the workflow's definitions, the toolchains, the platform, the verification
  requirements and the policies that apply, as
  [the dependency model](configuration-and-workflows-design.md#the-dependency-model) sets out.
- **A result is evidence that an operation succeeded,** never that its outputs still exist.
- **A lost record runs the verification again.**

### Engine versions running together

Projects on one machine pin different releases, so several engines open the same database at once. The machine store
is infrastructure versioned on its own, apart from the releases, and each release's compatibility with it is defined
before the shared database is built, by these rules:

- **Each release declares the schema versions it reads and writes.**
- **The schema expands before it contracts.** A release adds tables and columns, which older releases ignore. It
  removes or redefines one only once no release that reads it is pinned on the machine, as the pin records show.
- **So a newer engine never migrates the database past what an installed, supported pin reads,** and a project's
  upgrade never forces another project to upgrade.
- **A downgrade works,** since a project that pins an older release again finds nothing contracted that it reads.
- **A release that meets a schema it can't read refuses,** naming the release that reads it.

### Recovery

- **Each migration runs in one transaction** with its change to the schema version, so an interrupted migration
  leaves the database as it was.
- **A database that can't be opened, or fails its integrity check, is moved aside,** named, and started afresh. Every
  check then runs again and is measured again, and nothing a guarantee depends on is lost, since nothing permanent
  lives there.

### The `1.x` tooling

- **A `1.x` release keeps its own files,** and the program reads and writes none of them. No temporary `1.x`
  operational state is migrated.
- **Each sees the other's runs through the machine's load.** Admission reads the load as well as its reservations,
  and `1.x`'s `Invoke-HeavyRun` reads the load, so neither overloads a machine the other is using.
- **The `1.x` installation is removed** once no project on the machine pins `1.x`, no `1.x` process runs, and it
  holds no recoverable work and nothing that can't be reconstructed. The removal names what it keeps.

## The distribution and the install

The program is distributed as a Native AOT binary. `montaflow --version` runs four to eighteen times faster in it
than in the other builds, in a fraction of their memory, and SQLite, the MCP SDK and each YAML library considered
compile for it with no trimming or AOT warning. A Native AOT binary needs no .NET SDK or runtime where it runs, and a
binary is its digest, so a valid install is reused with nothing to invalidate: a pushed tag never moves.

### What the measurements show

Each build of each workload was measured on the platforms' CI runners: Windows Server 2025 on an AMD EPYC 9V74,
Ubuntu 24.04 on an AMD EPYC 7763, and macOS 15 on a virtual Apple M1. Each figure is the median wall time of a
process's whole run, over 30 runs after 3 warm-ups, in milliseconds, for Windows, Linux and macOS.

| Workload | Native AOT | ReadyToRun | JIT | Self-contained single file |
| --- | --- | --- | --- | --- |
| `montaflow --version` | 11.2, 4.2, 8.8 | 64.0, 52.0, 57.5 | 78.5, 77.0, 77.9 | 63.2, 44.4, 41.5 |
| The repository's Markdown documents, their anchors and relative links read and checked | 30.6, 22.9, 22.9 | 76.9, 57.3, 61.0 | 117.5, 103.0, 112.3 | 79.7, 56.7, 58.4 |
| SQLite in WAL mode: two tables, 100 inserts in one transaction and a query | 14.9, 8.2, 13.3 | 71.7, 56.0, 73.7 | 79.4, 75.4, 91.9 | 72.3, 51.6, 56.5 |
| An MCP session over standard input and output: start, initialize, list the tools and call one | 14.5, 10.5, 11.8 | 133.2, 137.9, 128.6 | 179.1, 208.0, 187.5 | 92.7, 76.4, 74.2 |
| The same MCP session with the .NET Generic Host | 22.7, 23.8, 23.6 | 178.8, 192.1, 175.5 | 253.3, 310.0, 261.6 | 117.9, 106.9, 112.1 |

- **Size:** the `--version` program's Native AOT binary is 3.5 to 3.6 MiB, and 1.5 to 1.7 MiB compressed. The
  self-contained single file is about 20 MiB. The ReadyToRun and JIT builds are 0.5 to 1 MiB, and need the .NET
  runtime on the machine.
- **Memory:** the Native AOT binary's peak is 6 to 9 MiB on Windows and macOS, against 24 to 43 MiB for the JIT
  build.
- **A first run** of a Native AOT binary, after the file cache is dropped, takes 0.3 to 0.5 s on macOS, against 0.7 to
  1.1 s for the JIT build, and 12 to 52 ms on Linux. On Windows, where the runner's cache wasn't dropped, it takes 16
  to 36 ms.
- **Publishing** a workload as Native AOT takes 3 to 20 seconds on each platform's runner, with no trimming or AOT
  warning for any workload.
- **Native dependencies:**
  - On Linux, the C library, its math library and its loader, with glibc 2.34 or later for a binary built on Ubuntu
    24.04.
  - On macOS, the system's frameworks and libraries, under `/System` and `/usr/lib`.
  - On Windows, the system's libraries and the Universal C Runtime.
  - SQLite's native library, `e_sqlite3`, ships beside the binary as a second file on every platform.
- **macOS signing:** the linker signs the binary ad hoc. Gatekeeper's assessment rejects it, since it carries no
  Developer ID signature and no notarization, though a downloaded copy started from a terminal runs.

### The release's binaries

- **A release builds the program as a Native AOT binary for each supported platform,** on that platform's CI runner,
  from the release's tag. Windows on x64, Linux on x64 and macOS on Arm64 come first, and another platform comes when
  a project needs it. The build fails on any trimming or AOT warning.
- **A platform's distribution is every file the program runs:** its binary, and SQLite's native library beside it
  until a static link, [investigated](#open-questions), makes the binary self-contained. One self-contained executable
  is preferred where it's technically and operationally justified.
- **Each file is attached to the release with its SHA-256 digest,** and the pin, the signed manifest, the install,
  the cache's verification and recovery cover every one. An alpha attaches its distribution too, and no release
  publishes it to a package registry.
- **The release states each platform's runtime requirements:** the lowest Windows and macOS versions, and for Linux
  its C library and that library's lowest version.

### The pin and trust

Five trusts are established apart, each on its own evidence:

| Trust | Established by |
| --- | --- |
| The bootstrap | A clean machine's first binary, verified against a digest established independently of its download |
| The existing pin | The project's configuration, read from its trusted source |
| An artifact against the pin | The install, comparing the artifact's SHA-256 digest with the pin's before anything runs it |
| A new release's authenticity | The take, verifying the release's signature by an authorized release key, and the host's attestations where they exist, against expectations established independently |
| A change of pin | The project's policy for a change to its configuration, authorized under the policy in force before it |

- **A project's pin identifies the exact release and the artifacts it accepts:** the release's version and the digest
  of each file of each platform's distribution, in the project's configuration. The command that takes a release
  writes them.
- **The take establishes the digests independently of the release's own files.** It verifies the release's
  signature and the evidence beside it, as [the trust model](#the-trust-model) sets out.
- **No executable artifact is distributed for a project to install** before the install's integrity is built and
  demonstrated.

### Installing

- **The install verifies the whole distribution before any part of it runs.** It downloads its platform's files from
  the release, from a mirror the project authorizes, or from a local distribution, and checks each file's digest
  against the pin. It keeps the files read-only in the machine's MontaFlow home, filed by version and platform. A
  mirror or a local distribution is verified by the same digests.
- **A cached distribution is verified against the pin,** every file of it, before the launcher first runs it for a
  project, and again whenever one of its files changes.
- **Installing or replacing a distribution is atomic.** Each install writes into a temporary folder of the home and
  renames it into place in one step, so two installs of one version end with one copy, and a run never sees a
  distribution half written. An interrupted install leaves only its temporary folder, which the next install removes
  once no running install holds it.
- **The launcher identifies the platform** by its operating system and architecture, and on Linux by its C library
  and that library's version. Where the release has no binary for the platform, or the platform is below the
  release's runtime requirements, the launcher refuses, naming the platform and the platforms the release supports.
- **A clean machine needs nothing first.** Its first binary comes from a release's distribution and is verified
  against a digest established independently of the download: the project's pin, or the release's digests verified as
  the take verifies them. `montaflow install` then sets up the machine's home.
- **An upgrade or a downgrade is a change of the pin,** taken in a commit of its own. The launcher installs the version
  the pin names, and the earlier version stays while another project pins it or a process runs it.
- **An install that fails leaves the home as it was.** The launcher refuses, naming the release, the platform and what
  failed, and never runs another version in the pin's place.
- **Recovery:** a distribution with a file that fails its verification is moved aside and installed again, and a
  missing one is installed from the pin.
- **A version leaves the home** once no registered project pins it and no process runs it. `montaflow uninstall`
  removes the home itself, naming what it keeps.

### MontaFlow itself

- **Its development builds and tests the program from the working tree** with the SDK `global.json` pins, on the JIT
  runtime where the machine lacks a native toolchain.
- **Its gate builds the Native AOT binaries** on each platform's runner and runs their tests against them.
- **Its own sessions run the release it pins,** as any project's do, so what's being changed can't change what the
  landing, the release or the install does.
- **Each release is built and released by tooling trusted before it:** the `1.0.0` release tooling releases the first
  `2.x` releases, and a pinned `2.x` engine each later one once its release workflow exists, as
  [MontaFlow's own transition](#montaflows-own-transition) sets out. No release has to be understood by the
  release before it.
- **A release's program can always be built again from its tag,** with the SDK its `global.json` pins and the packages
  its lock files record, so recovery needs no unbroken chain of binaries.

## Dependencies

The engine's dependencies restore reproducibly and locked on every supported platform, and their integrity is
established before anything a restore brought is used. The design is
[the maintainer's approval](../decisions.md#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments)
of [the earlier decision](../decisions.md#dependency-management-keeps-its-locked-restores-until-a-replacement-shows-equal-or-stronger-guarantees)'s
replacement.

### What records them

- **NuGet's lock files record each graph:** the portable graph, and each supported platform's. A lock file holds every
  package its project resolves, directly or not, with its content hash.
  - A build for a platform reads the lock file named for its runtime identifier, so its restore records and checks
    that platform's packages, and downloads no other platform's packs.
  - Native AOT is enabled only for a platform's build, so the portable restore takes no compiler. The portable build
    keeps the trimming and AOT analysis of the engine's own projects, and a warning fails it. A platform's Native AOT
    publish analyzes its dependencies too, so the gate publishes each platform.
  - A locked restore for a platform that has no lock file fails, rather than writing one.
  - The program and every library it references take a platform's lock file. Tests restore the portable graph alone.
  - Each platform's lock file repeats its portable graph, a duplication of generated files that's accepted.
- **The engine's dependency manifest holds only what nothing else establishes reliably.** It's JSON, generated by the
  engine, and holds:
  - the SDK archive's SHA-512 for each platform, taken when the `global.json` pin changes, so the install verifies the
    SDK against the repository rather than against the server it downloads from;
  - each runtime, host and Native AOT pack's name, version and content hash for each platform, which no lock file
    records;
  - the native toolchain's versions for each platform: the C compiler, the linker and the platform SDK.
- **The build restores locked with exactly the SDK `global.json` pins,** which fixes every pack's version. A
  platform's build publishes with `dotnet publish -r <rid>`, which restores against that platform's lock file. The
  build never runs `dotnet restore -r`, which replaces the declared runtime identifiers and fails against the lock
  files.
- **Engine operations generate, update, validate and inspect the dependency information:** the lock files and the
  manifest together.
  - An update is a change of its own. It shows every direct, transitive, platform, SDK, compiler and native
    toolchain change for review, a transitive change the update didn't name included.
  - Validation fails a lock file or a manifest that a fresh evaluation would change, as a locked restore fails a
    declared version that moved.

### Restoring and integrity

- **A protected build restores into an isolated package folder that starts empty.** A gate's protected verification
  and a release's build are protected builds. An empty folder is the state in which NuGet checks each archive against
  the lock file's content hash and verifies its signature.
- **Integrity is established before any build or publish uses what was restored:**
  - the resolved graph, against the lock files;
  - each archive, against its content hash;
  - each pack, against the manifest;
  - the SDK, against its SHA-512, before it's installed;
  - the native toolchain, against its recorded versions, failing where the runner's differ.
- **Restoring, verifying and compiling are separate steps** where a guarantee needs it. The build and the publish that
  follow a verified restore run without restoring, so no implicit restore changes what was verified.
- **Ordinary development uses a populated package cache.** Its trust boundary is the developer's own environment: an
  archive or an extracted file changed in a populated cache, a build's `.props` or `.targets` among them, goes
  undetected by NuGet. A verification obtained in a development environment never satisfies a requirement for a
  protected build environment.
- **Validating a populated cache is investigated** for its cost and necessity before it adds any work to ordinary
  development.

### Signatures

- **NuGet verifies signatures in accept mode:** a signed package must verify, and an unsigned one is accepted.
  Requiring signatures can't behave consistently today:
  - macOS verifies no signature by default, and Microsoft doesn't support its verification there and recommends
    leaving it disabled;
  - with verification enabled, macOS refuses packages whose timestamps come from a certificate it distrusts;
  - a list of trusted signers has to follow nuget.org's certificate rotations.
- **The integrity guarantees come from the dependency information and content verification,** so no platform depends
  on a signature requirement it doesn't support. Stronger signature requirements are investigated where a platform
  supports them reliably.
- **What each platform verifies,** for a protected build's restore into an empty folder:

  | Platform | A package's content hash | A package's signature |
  | --- | --- | --- |
  | Windows | Against the lock file | Verified in accept mode |
  | Linux | Against the lock file | Verified in accept mode |
  | macOS | Against the lock file | Not verified |

### What the investigations show

The toolchain probe ran on the runners of the three release platforms and of the three developer machines outside
them, in CI runs 53243504731 and 53244558442.

- **A platform's Native AOT publish needs three packs:** `Microsoft.DotNet.ILCompiler`, a locked package reference;
  `runtime.<host>.Microsoft.DotNet.ILCompiler`, the compiler; and `Microsoft.NETCore.App.Runtime.NativeAOT.<rid>`, the
  framework the compiler reads.
  - The framework's plain runtime pack, about 42 MB of archive, is restored and never read: on every platform the
    compiler's response file names only the Native AOT pack. `PublishAotUsingRuntimePack=true` leaves it out, and the
    binary is byte-identical without it on Linux and macOS.
  - `DisableTransitiveFrameworkReferenceDownloads=true` leaves out the ASP.NET Core and Windows Desktop runtime packs:
    50 MB on Windows, 13 MB on Linux and macOS.
  - A clean locked publish restores 17 packages of 111 to 120 MB, and 16 of 74 to 78 MB without the plain runtime pack.
- **A locked publish for a platform needs** its runtime identifier, the lock file named for it, and Native AOT enabled
  only with a runtime identifier. The portable lock file and `dotnet restore -r` each fail NU1004 for a platform.
- **A locked restore for a platform with no lock file writes one and passes,** so it's unlocked in effect. A build
  target that fails the restore where the project's lock file is missing closes the gap, and fires for every project in
  the graph.
- **Each platform's native toolchain:**

  | Platform | How the build finds it | On the runner's image |
  | --- | --- | --- |
  | Windows | Visual Studio's C++ tools through `vswhere`, then `vcvarsall`. The link needs the Windows SDK's libraries | MSVC 14.52.37025 by default, with 14.29 and 14.44 installed, and the Windows SDK 10.0.26100.0 |
  | Linux | `clang` on the path, or `gcc`; GNU `ld`; `objcopy` strips the symbols | clang 18.1.3, GNU ld 2.42 and glibc 2.39 |
  | macOS | Xcode's `clang` and `ld`, through `xcode-select` or `DEVELOPER_DIR` | Xcode 16.4 with SDK 15.5 and Apple clang 17.0.0 |

- **Each platform's toolchain can be chosen apart from the image's default:**
  - on Windows, an installed MSVC toolset named through `vcvarsall -vcvars_ver` with the environment's tools, or
    Visual Studio Build Tools installed into a folder of its own, 1.75 GB in 78 s, whose `release` channel gives its
    latest 17.14 version rather than a fixed one;
  - on macOS, another installed Xcode through `DEVELOPER_DIR`, its `clang` and `ld` verified by their Apple code
    signatures;
  - on Linux, a container image pinned by digest with packages from a dated Ubuntu snapshot, which pins the compiler,
    the linker and the C runtime, at 150 s to install its packages, or an LLVM release verified by its build
    attestation, which pins the compiler and the linker and leaves the C runtime to the image.
- **Developer machines outside the release platforms,** Linux and Windows on Arm64 and macOS on x64, restore the
  portable graph from one lock file for each platform with no property. A single lock file for every platform fails
  NU1004 there, since the host's runtime identifier joins the declared ones.
- **A probe's expected refusal is told apart from a failure of the probe:** each probe states its expectation, a pass, a
  refusal with the error codes it expects, or an observation. A refusal for another reason, or a pass where a refusal
  was expected, is unmet, and an exception in the probe's own setup is the probe's error. The refusals held on every
  platform:
  - an altered unsigned package, NU1403;
  - an altered signed package, NU3008 on Windows and Linux, and NU1403 on macOS;
  - signatures required with verification enabled on macOS, NU3037;
  - a link without the Windows SDK, LNK1181.
- **The portable build's analysis covers the engine's own projects:** a call unsafe for Native AOT there fails it with
  IL3050. It can't see into a dependency that isn't annotated, and a platform's Native AOT publish finds the same call
  there, since its warnings are errors.
- **SQLite links statically on every platform,** through the provider `Microsoft.Data.Sqlite` uses, built from
  sqlite.org's amalgamation with e_sqlite3's compile options:
  - its `PRAGMA compile_options` match e_sqlite3 3.53.4's exactly;
  - the binary runs alone, at 4.2 to 4.6 MB: 4 to 8% smaller than a binary beside its library on Windows and macOS, and
    6% larger on Linux;
  - it runs the machine store's workload 0.2 to 1.3 ms faster;
  - it takes a compile of 22 to 31 s for each platform, whose result is cached by its hash, and a list of the
    provider's 140 entry points bound directly, kept in step with the provider;
  - the amalgamation isn't a NuGet package, so it's pinned by its URL and its SHA3-256 and SHA-256 digests.

  The packages that carry a static SQLite each have one version from one individual, and their compile options
  differ: one leaves foreign keys off by default.

### What's still investigated

- a fixed version of Visual Studio Build Tools, and a Windows SDK installed apart from the image's;
- Xcode from a source other than the runner's image;
- why two identical Windows builds give binaries that differ.

No other project takes this dependency policy without a design of its own and its approval.

## Processing and performance

- **Text stays UTF-8 bytes from the file to the result.** Parsers work on spans, search with `SearchValues`, and
  make a string only for what outlives the parse, such as an anchor or a name.
- **No regular expression runs in a parser's hot path.** One that's needed elsewhere is source-generated.
- **Buffers are pooled for the run that uses them,** and released with it. The buffers the size of its documents,
  which its reads and its parse of their prose rent, come from pools of the run's own, and a parse allocates in
  proportion to what it keeps, never to what it reads.
- **JSON goes through `System.Text.Json` with source generation,** `Utf8JsonReader` for large input, and no reflection.
- **Git runs as a process,** with machine-readable output, `-z` and porcelain v2, parsed as bytes. A command that
  reads many objects keeps one `git cat-file --batch` process for them. Independent reads start side by side, and a
  process a run may not need starts once it's first needed.
- **Independent work runs in parallel,** such as reading the documents, bounded by the processors, with cancellation
  throughout, and every wait on a signal, never on the clock.
- **A cache states what it holds and when that's valid:** in the MCP server, a parsed document is kept while its git
  object ID matches, and released with the process. It stays only where a measurement shows what it saves.
- **The benchmarks measure time and allocations** of the parsers, the renderer, the affected set, admission and the
  start, and each candidate records them against the goals' budgets.
- **The distribution is measured on each platform:** its cold start, repeated runs, peak memory and size, for a
  representative command and for document processing.

## Extending and evolving

- **A project extends the engine through its configuration:** operations, conditions, workflows and hooks of its own,
  and extensions that run as processes under the contract they declare, as
  [the configuration and workflows design](configuration-and-workflows-design.md#extensions) sets out.
- **A new need goes to the narrowest place that meets it:** a configurable operation, a reusable operation, a
  project's customization, a project's extension, or a general capability of the engine. The engine holds no behavior
  particular to one repository.
- **Each of the engine's own extension points is an interface, registered explicitly:** a record kind, a rendered
  document, a kind of declared input, a package ecosystem, a publishing destination, a host, a signing provider and
  an agent's session records. GitHub and Claude Code are the first implementations of theirs, beside the machine for
  the host interfaces, and another is an addition.
- **Each engine version implements its own contract.** A caller runs the engine the project pins, so the program
  answers its own contract's version alone, and each answer states it. A request for another version is refused,
  naming the version asked for, the version the engine implements and the pin that chooses it.
- **Within a major version, a contract grows by adding:** a new optional field keeps its version.
- **An expected refusal is a result with an error code,** naming where it is and what was wrong. Anything unexpected
  reaches the front end, which reports it and exits with a failure.

## The front ends

Every front end calls the same engine operations, through their contracts, and enforces the same rules. No front end
holds a business or workflow rule of its own: each maps its input to an operation and the operation's result back.

- **The command line** uses `System.CommandLine`. Every command gives `--json`, its contract, beside text for a
  person.
- **Every command exits by one rule:** 0 where it did what it was asked, 1 where a check found problems, 2 where it
  refused, a command line it can't read among them, 125 where the engine failed, and 130 where the run was
  interrupted or cancelled. A command with outcomes of its own gives them codes outside these. With `--json`,
  standard output holds the contract or nothing. A failure the engine names gives its message, and an exception no
  operation expected gives its stack trace.
- **The MCP server, `montaflow mcp`,** comes once the record commands exist. It runs over standard input and
  output, started by Claude Code with each session from the project's `.mcp.json`, which the engine renders. It stays
  running for the session, so its calls pay no start. It runs without the .NET Generic Host, which adds 8 to 13 ms to
  each start and 2 to 2.6 MiB to the binary, as [the measurements](#what-the-measurements-show) show. Claude Code's
  permissions govern each tool. A step the rules reserve for the maintainer's word, a release or a ruleset's change,
  is a command, never a tool.
- **Each host's workflows are generated** from the engine's definitions, minimal, each step a call to the program.
- **The workflow commands** validate, plan, explain and run a workflow, and render its diagrams, as
  [Planning](configuration-and-workflows-design.md#planning) sets out.
- **A visual designer may come later,** editing the same model through the same operations, as
  [the future designer](configuration-and-workflows-design.md#the-future-designer) sets out.

## Moving there

### The release line

- **`1.0.0` carries `1.0.0-rc.12`'s capabilities,** and the `1.x` line goes on working on its own. A `1.x` defect is
  fixed on a `release/1.0` line, opened when the first fix is needed.
- **The engine is developed under `2.0.0`,** from `2.0.0-alpha.1`, while only MontaFlow runs the program, and in
  previews from the first release a project takes. At least one preview and one release candidate come before
  `2.0.0`, as [Stages](../versions.md#stages) requires.
- **Each project keeps working on its `1.x` pin** until what it uses has its replacement. It then migrates through
  `montaflow migrate`, and uses `2.0.0`'s infrastructure alone.

### The stages

The program replaces the `1.x` tooling area by area, in stages. Each stage is a feature, built as
[the increments decision](../decisions.md#work-is-built-in-increments-that-take-minutes) sets out: its MVP first, the
smallest version a session can use, then increments that take minutes, each verified and landed. Each increment is
part of the intended architecture, and none is a temporary implementation already known to need replacing.

- **Each stage replaces its area outright.** Its commands land, and in the same stage the `1.x` PowerShell they
  replace is deleted, with its tests and its instructions' text, once the replacement gives the coverage required. No
  wrapper, alias or legacy mode keeps a `1.x` name. What MontaFlow's own landing and release need goes only once a
  pinned release carries its replacement, as [MontaFlow's own transition](#montaflows-own-transition) sets out.
- **Each stage moves its area's configuration** to `montaflow.yaml`, and removes the old configuration and the code
  that reads it in the same stage, so no fact has two sources. A migration command may read the old form, and the
  engine never does.
- **The `1.x` implementation is a source of experience and regression cases.** A stage's tests keep its relevant
  scenarios and guarantees, and a difference from its results is a defect or a change this design states.
- **`1.x` code a stage hasn't reached calls the engine's command directly** where a step of it has moved, and keeps
  no function for the moved step.
- **Each stage reviews the recorded decisions of its area** as it reaches them, and supersedes each that no longer
  holds, rather than reviewing them all beforehand.
- **Each stage shows its benefit** in paired runs against what it replaces.
- **The implementation plan lists each stage's increments.** A stage keeps its plan step however many increments
  build it.

| Stage | Its MVP |
| --- | --- |
| 1. The foundation and the distribution | `montaflow --version` run through a project's pin on Windows, Linux and macOS, from the release's verified binary |
| 2. The documents check | `documents.check`, the first operation, run directly and by MontaFlow's gate in place of `Test-DocumentLink`, measured against it, which is the first operational MVP |
| 3. The configuration and the first workflow | `montaflow.yaml` validated, inspected and explained, and `default.integration` resolved, planned and run on the machine with `documents.check` as its step |
| 4. Measured admission and the machine store | Each operation admitted by its measured demand, with reservations held by their processes and recovered when they end, on the machine store's first tables |
| 5. Integration and landing | The integration workflow's affected set from the operations' declared inputs, the landing from the program, the git hooks, and a worktree for each session |
| 6. The records, their rendering and the fragments | Work items: their schema and identity, the roadmap rendered from them, the render check, numbering at landing, and the `item` and `progress` commands, taking in item 84 |
| 7. The MCP server, the agent hooks and extensions | The operations as tools, the session-start hook, and a project's extension run as a process under its declared contract |
| 8. The hosts | The host interfaces, with GitHub's adapter and the machine's passing the contract tests, and each host's workflows generated |
| 9. Releases, attestations, packages and publishing | The release workflow under the approved trust model, with the gate's attestation verified beside today's release verification until it shows equal guarantees |
| 10. The automation | The watcher, the taker and the sync on the host interfaces, with the nightly run on the operating system's scheduler as well as the host's |
| 11. Each project's migration | `montaflow migrate` converting a project's configuration and records and taking its pin in one commit, removed once every project has migrated |

- **The stages follow the priorities:** the foundation and the distribution; then the documents check, the
  configuration, the first workflow, its planning, admission and the machine store; then the records and the
  deterministic automation; then the interfaces and extensibility; then the hosts, releases and automation; and each
  project's migration last.
- **Stages 1 to 4 go on beside each other** where they technically can. The documents check needs no workflow, and
  goes on beside the configuration's design. Admission keeps a high priority, since the wait for the machine's
  capacity can dominate the whole cycle.
- **Running `--version` through a pinned install establishes the distribution,** and the first operational MVP also
  does useful work: the documents check.
- **The trust model is designed beside the stages.** Its part the install's integrity needs comes before stage 1
  distributes a binary for a project to install, and the rest before stage 9.
- **The development cycle is measured beside the stages:** the time from a change to its first feedback, to its
  landing and to its release, with the waits for admission, review and CI apart.
- **A migration converts a project's Markdown records to data** in the commit that takes the release, and renders them
  back to show nothing was lost.

### MontaFlow's own transition

MontaFlow builds, verifies and releases its `2.x` line with tooling trusted before it, and removes nothing that
tooling needs until a pinned release carries its replacement.

- **The `1.0.0` release tooling releases the `2.x` line** until stage 9's release workflow does: `New-Candidate` and
  `New-Release`, run from the `1.0.0` checkout in the machine's Dev-Workflows home.
- **A candidate keeps what that tooling reads, in the form it reads it,** until stage 9:
  - `dev-workflows.json`'s `release` and `rulesets` sections;
  - `VERSION`, and the changelog's newest entry, naming the version and dated;
  - the release workflow, `.github/workflows/release.yml`, equal to the candidate's `templates/release.yml` rendered
    from `dev-workflows.json`;
  - the gate workflow's run on the candidate, and its gate record.
- **Attaching the binaries changes the release workflow and its template together,** since the release command holds
  the one to the other.
- **`montaflow.yaml` starts with the facts the engine reads first,** in stage 3. Each later fact moves from
  `dev-workflows.json` in the stage that replaces its last reader, the `watcher` section with the automation in stage
  10, so no fact is in both files. `dev-workflows.json` goes with its last section.
- **The landing moves once a pinned release carries it.** Stage 5's landing is released in an alpha, MontaFlow
  pins that alpha and lands with it, and `Complete-Landing` is deleted in a change the pinned alpha lands. What's
  being changed never lands itself.
- **The release moves the same way.** The `1.0.0` tooling releases the alpha that carries stage 9's release workflow,
  MontaFlow pins it, and the next release is the first the engine makes. The `1.0.0` checkout stays in the home
  until the engine has made a release.
- **A pinned release that can't land its own fix is recovered** through the release before it, or, where no release
  works, through the engine built from a trusted tag's source, as the trust model sets out for a change of pin.

## Failure cases

The cases of the configuration, workflows, hooks and policies are in
[the configuration and workflows design](configuration-and-workflows-design.md#failure-cases).

| Case | What happens |
| --- | --- |
| A record that doesn't parse, or breaks its schema | The command names the file, the field and what was wrong, and renders nothing |
| A rendered document edited by hand | The documents check names the document, its first differing line and the record to edit |
| Two branches change the same record | Git reports a conflict in that one file, and `montaflow render` regenerates the rendered documents from the combined records |
| Two landings number records at once | The second finds `dev` moved, refuses, and prepares again from the new tip, taking the next numbers |
| A branch gives a slug `dev` already holds | The landing refuses, naming both records |
| A pin names a release the machine doesn't have | The launcher installs it from the pin, verified, before it runs it |
| A downloaded or cached binary's digest differs from the pin | The install refuses, naming the release, the platform and both digests, and keeps nothing it downloaded |
| An install is interrupted | Only its temporary folder stays, and the next install removes it |
| An install fails, as on an upgrade | The home stays as it was, and the launcher refuses, naming the release, the platform and what failed |
| A pinned release can't land its own fix | The fix lands through the release before it, or through the engine built from a trusted tag's source |
| The release has no binary for the platform, or the platform is below its runtime requirements | The launcher refuses, naming the platform and the platforms the release supports |
| A caller asks for a contract version the engine doesn't implement | The program refuses, naming the version asked for, the version it implements and the pin that chooses it |
| Cleanup meets uncommitted changes, commits no other branch holds, or open work | It keeps them, and names each with the work it belongs to |
| The machine store is busy | A write waits for SQLite's lock up to its timeout, then fails, naming the database |
| The machine store can't be opened, or fails its integrity check | It's moved aside, named and started afresh, and every check runs and is measured again |
| A run crashes holding a reservation | The next admission finds its holder gone and releases its room |
| A check never measured | It asks for the room a `1.x` run asks for, and its first run records its demand |
| A record of a schema other than the release's | The program refuses it, naming `montaflow records migrate` for an earlier schema and the release that reads it for a later one |
| A project on the machine pins `1.x` | Its tooling keeps its own files, which the program never reads, and its runs count through the machine's load |
| The host can't be reached | What the machine does on its own goes on. A step that needs the host, a push, a check only its runners can run or its branches' protection, refuses, naming the host and the step |
| A host lacks a capability a step needs | The step refuses, naming the capability and the host |
| An attestation whose signature, key or subject doesn't verify | The verification refuses, naming the commit and what didn't verify |

## Examples

A work item's record:

```json
{
  "schemaVersion": 1,
  "id": "0193a0c4-5d2e-7b31-9f40-2c8e1a7d6b54",
  "number": 85,
  "slug": "workflow-engine",
  "title": "A program that does what the scripts do, with the records kept as data and the documents rendered from them",
  "state": "in-progress",
  "target": null,
  "nextStep": "Stage 1, the foundation and the distribution",
  "design": "docs/proposals/workflow-engine-design.md"
}
```

A command's contract, as `montaflow documents check --json` might answer:

```json
{
  "schemaVersion": 1,
  "documents": 67,
  "links": 2438,
  "problems": [
    {
      "code": "missing-anchor",
      "file": "docs/guide.md",
      "line": 12,
      "target": "verification.md#the-affected-sets",
      "message": "docs/guide.md:12 links to verification.md#the-affected-sets, and verification.md has no such section"
    }
  ]
}
```

## Open questions

- **The trust model's revised proposal,** for the maintainer's final approval of [its direction](#the-trust-model),
  before stage 9 replaces today's release verification. Its part the install's integrity needs comes first.
- **The YAML library,** chosen from the measurements and comparison
  [the configuration and workflows design](configuration-and-workflows-design.md#the-yaml-implementation) sets out.
- **Whether a Native AOT build is reproducible bit for bit** on the same platform. Where it isn't, a build from source
  is verified by its provenance, the tag and the toolchain it was built from, rather than by the release's digest.
- **Linking SQLite statically into the Native AOT binary,** investigated for each platform's support, the
  distribution's size, start and execution, the build's complexity, dependency integrity, licensing and maintenance,
  and the SQLite provider's compatibility.
- **The Linux baseline:** a binary built on Ubuntu 24.04 needs glibc 2.34, and an older baseline needs an older build
  image.
- **Signing the binaries for their operating systems:** macOS's Developer ID signature and notarization, and
  Windows' Authenticode signature, each with its cost.
- **Dependency management's remaining investigations,** as [What's still investigated](#whats-still-investigated)
  lists.

## Alternatives turned down

- **Rewriting everything at once,** which would hold every project's fixes until it ends, and verify nothing until
  then.
- **Wrappers that keep the `1.x` commands' names and parameters** while their areas move, with each stage's results
  held equal to the PowerShell's before it replaces them, which would carry `1.x`'s design into `2.0.0`.
- **An install built from the release's tag, framework-dependent and ReadyToRun,** which makes the .NET SDK a
  prerequisite on every machine and runner, and starts six to twelve times slower than Native AOT.
- **A self-contained single file,** which starts five to eleven times slower than Native AOT, at five times its size.
- **Exact versions, a mapped package source and required signatures in place of the lock files,** which don't on
  their own give every guarantee a locked restore gives.
- **One lock file holding every platform's runtime identifiers,** which makes every restore download each platform's
  packs: 301 MB for a clean restore, against 43.5 MB with a lock file for each platform.
- **NuGet's signature verification required on every platform,** which macOS doesn't support and which refuses
  packages with a distrusted timestamp there.
- **Speeding up the PowerShell,** which keeps each command's start and leaves the records parsed back from Markdown.
- **A binary PowerShell module of the engine,** which would bind the engine to the .NET version PowerShell runs on,
  and keep each command's start.
- **A daemon for the whole machine,** which brings starting, stopping, recovery and securing an endpoint, for what
  the machine store's transactions already give.
- **A CI service, scheduler or code host of MontaFlow's own,** which adds services to run and secure, where each
  host's own already do the work.
- **A gate's result read from one host's runs** as the only release verification, which ties every release to that
  host.
- **Checks marked light or heavy by hand,** which every project would keep up, and which drift from what a check
  costs.
- **Native AOT binaries attached to a host's releases as the only install,** which ties installing to that host.
- **A record named by its number alone,** which two branches can choose at once, or by its slug alone, which loses
  the permanent number people and records use.
- **Live progress committed to the repository,** which turns each step of the work into a commit, a push and a check.
- **LibGit2Sharp in place of the git command,** a native dependency that lags git's worktrees and partial clones.
- **Each release required to be understood by the release before it,** which chains every release to every earlier
  one, and leaves no recovery where one link breaks.
- **The working tree's engine landing or releasing its own change,** which lets what's being changed decide how it's
  verified.
- **SQLite for the repository's records,** which git can't diff or merge.

## Related decisions

- [The dependency design, the configuration design and the MontaFlow identity are approved, with
  amendments](../decisions.md#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments)
- [The engine is built around configurable workflows, and each project configures what it
  needs](../decisions.md#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs)
- [The workflow engine design's revision for `2.0.0` is approved, with
  amendments](../decisions.md#the-workflow-engine-designs-revision-for-200-is-approved-with-amendments)
- [Dependency management keeps its locked restores until a replacement shows equal or stronger
  guarantees](../decisions.md#dependency-management-keeps-its-locked-restores-until-a-replacement-shows-equal-or-stronger-guarantees)
- [`2.0.0` keeps no compatibility with `1.x`, and is designed as one whole from what Dev-Workflows has
  learned](../decisions.md#200-keeps-no-compatibility-with-1x-and-is-designed-as-one-whole-from-what-dev-workflows-has-learned)
- [The engine builds with exactly the SDK it pins, and takes from `VERSION` only the version it
  reports](../decisions.md#the-engine-builds-with-exactly-the-sdk-it-pins-and-takes-from-version-only-the-version-it-reports)
- [The engine's assemblies form layers in one direction, and each kind of name has one
  form](../decisions.md#the-engines-assemblies-form-layers-in-one-direction-and-each-kind-of-name-has-one-form)
- [The engine's code is in `engine/`](../decisions.md#the-engines-code-is-in-engine)
- [The workflow engine stands on its own, with no wider product in its
  design](../decisions.md#the-workflow-engine-stands-on-its-own-with-no-wider-product-in-its-design)
- [The workflow engine design is approved, with
  amendments](../decisions.md#the-workflow-engine-design-is-approved-with-amendments)
- [Changes are verified locally through integration, and CI verifies the nightly run and each
  release](../decisions.md#changes-are-verified-locally-through-integration-and-ci-verifies-the-nightly-run-and-each-release)
- [Work is built in increments that take minutes](../decisions.md#work-is-built-in-increments-that-take-minutes)
- [The tooling is written in PowerShell 7](../decisions.md#the-tooling-is-written-in-powershell-7), superseded in
  part
- [The roadmap shows the open work by its state, and released work leaves it for the changelog, from
  `1.0.0-rc.7`](../decisions.md#the-roadmap-shows-the-open-work-by-its-state-and-released-work-leaves-it-for-the-changelog-from-100-rc7)
- [The work goes faster: speed first, one review for each batch, and lighter
  records](../decisions.md#the-work-goes-faster-speed-first-one-review-for-each-batch-and-lighter-records)
