# Workflow engine design

[Implementation plan](workflow-engine-implementation-plan.md) · [Roadmap](../roadmap.md)

It's written for whoever builds the engine and for every session that works by it. The maintainer approved it with
amendments, as [the decision](../decisions.md#the-workflow-engine-design-is-approved-with-amendments) records, and
[its implementation plan](workflow-engine-implementation-plan.md) lists the steps.

It describes one .NET program, `dev-workflows`, that does what the PowerShell modules, commands and actions do today,
moved over in stages. Its records are data, and the documents a person reads are rendered from them. It requires no
host: the machine verifies, lands, releases and installs on its own, and reaches GitHub, or any other host, through
interfaces of the engine's own.

The tooling is about 29,700 lines of PowerShell: 22,700 in 18 modules, 2,000 in 5 commands and 4,900 in 14 actions and
the automation's scripts, with about 23,100 lines of tests. Each command a session runs starts PowerShell and imports
every module. The records are Markdown that people read and the tooling parses back as data. A release reads its
gate's result from a GitHub Actions run, and the nightly run, the CI watcher and the SDK taker run on GitHub's
schedules. The measurements below show where the tooling costs time.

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

- **The same behavior, much faster.** Every project keeps what it relies on, and the cycle stays the one
  [the local integration design](local-integration-design.md) sets out: the program carries out its stages, its
  record of passes and its landing, and changes none of its rules.
- **Budgets that representative measurements validate.** They're targets, never a reason to give up behavior,
  correctness or coverage:
  - a command that only reads answers in under 100 ms, its start included, beyond the git processes it runs;
  - the documents check reads 2 MB of Markdown in under 300 ms, allocating no more than four times its input;
  - landing a records-only change takes under 10 s, beyond git's own fetch and push.
- **The engine's own gain is measured apart from the whole cycle's.** The time to feedback, the time to integration,
  the waits for resources and whole development cycles go on being measured, so a faster engine is never mistaken
  for faster development.
- **The engine stands on its own.** It works without a particular agent or host, and without a running service.
- **No host is required.** The machine verifies, lands, releases and installs on its own. It needs a host only for
  what only a host gives: a platform the machine lacks, protection for its branches, and its pull requests. A host's
  CI is one more runner of the same contract, on whichever host a project uses.
- **Decisions hold as the product grows.** More projects, machines, sessions and hosts change no rule. Where a rule
  can be measured or derived, it is, rather than kept by hand in each project.
- **Records are data, and documents are rendered from them.** A person reads Markdown, and nothing parses it back.
- **Each fact is written once:** a link's target, the release name and a rule's text.
- **Stable contracts that grow by adding.** A new field, record kind, ecosystem, host or front end is an addition, and
  a change that breaks a contract goes through the breaking-change rules.
- **Every project keeps working on its pinned release** while the program takes over, and no project's upgrade forces
  another's.

## Concepts

- **The workflow engine** is the library that holds every rule the tooling decides: the records and their states,
  the check map and the affected set, admission, versions, landings, candidates and releases. It's the one
  implementation of each rule.
- **The program, `dev-workflows`,** runs the engine's front ends: a command line, and an MCP server for agent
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
- **A fragment** is a rule's text kept once, in `rules/`, and included by name in each rendered document that states
  it: the project rules, the machine rules and the skills.
- **A link name** is how a record or a fragment links to a document's section, such as
  `docs/verification.md#the-affected-set`, checked when it's rendered.
- **The machine store** is one SQLite database for the machine, `~/.dev-workflows/machine.db`, holding its
  operational state: admission's measurements and reservations, live progress, release pins, the work registry, peer
  waits and the record of passes.
- **The launcher** is the `dev-workflows` a session runs. It reads the release a project pins and runs that release's
  program from the machine's Dev-Workflows home.
- **A contract** is the versioned JSON shape of an engine operation's input and output, the same for the command
  line and the MCP server.

## Architecture

The engine is C# on .NET 11, in the folder `engine/` at the repository's root. Its assemblies form layers that
reference each other in one direction, and an architecture test holds every reference. An assembly is added where a
dependency, a deployment boundary or a test calls for one, once something uses it.

### The layers

Each name in the diagram is its assembly's, after `AlonSoft.DevWorkflows.`, and each arrow is a reference.

```mermaid
flowchart BT
    subgraph frontEnds [Front ends]
        CommandLine
        Mcp
    end
    subgraph adapters [Adapters]
        Git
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
| The contracts | `AlonSoft.DevWorkflows.Contracts` | Each engine operation's input and output, the gate attestation's predicate, and their versions, with no logic | — |
| The engine | `AlonSoft.DevWorkflows.Core` | The engine as a library: the records' model and rules, Markdown scanning and rendering, the check map and the affected set, admission, versions, landings and releases, the host interfaces, and the interfaces it reads and runs through | Contracts |
| An adapter | `AlonSoft.DevWorkflows.Git` | Git, run as a process, its machine-readable output parsed as bytes | Core |
| An adapter | `AlonSoft.DevWorkflows.Machine` | The machine as a runner: running checks, measuring each run's processor time and memory, and the machine's signing providers | Core |
| An adapter | `AlonSoft.DevWorkflows.GitHub` | GitHub's adapter for the host interfaces: its API, Actions, artifacts and rulesets | Core |
| An adapter | `AlonSoft.DevWorkflows.Storage` | The record store's files and the machine store's database | Core |
| An adapter | `AlonSoft.DevWorkflows.Packages` | Each package ecosystem: NuGet and npm, and one more as an addition | Core |
| A front end | `AlonSoft.DevWorkflows.CommandLine` | The commands, on System.CommandLine | Core |
| A front end | `AlonSoft.DevWorkflows.Mcp` | The MCP server's tools, on the MCP SDK | Core |
| The program | `AlonSoft.DevWorkflows` | `dev-workflows`: its entry point, which composes the other assemblies and runs the command it's given | All of them |

- **`Contracts` references nothing and holds no logic,** so a tool that reads the engine's answers can take it alone.
- **`Core` references `Contracts` alone,** and no process, file system, network, SQLite, host or agent type. It reads
  and runs through interfaces the adapters implement, so every rule is tested in memory. Its operations take and
  return their contracts, so the engine's model becomes a contract once, in `Core`.
- **An adapter or a front end references `Core` alone.** Each further host is an adapter of its own, such as
  `AlonSoft.DevWorkflows.GitLab`, so a project composes only the hosts it uses.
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
| An engine operation | `<Concept>.<Verb>`, in PascalCase | `Items.Start`, `Documents.Check` |
| A command | `<noun> <verb>`, in lowercase, the noun naming the record or concept it acts on, or one word for a command over the whole project | `item start`, `documents check`, `render` |
| An MCP tool | `<verb>_<noun>`, in snake_case | `start_item`, `check_documents` |
| A JSON field | camelCase | `schemaVersion`, `nextStep` |
| A JSON value from a fixed set | kebab-case | `in-progress`, `missing-anchor` |
| A file or a folder the engine reads or writes | kebab-case | `records/items/workflow-engine.json` |

- **An operation has one name in each vocabulary,** each derived from the others: `Items.Start`, `item start` and
  `start_item`. A command may take operations that differ only in their input's shape under one verb, and the MCP
  server keeps each a tool of its own.
- **Every name in these vocabularies is part of a contract,** so renaming one is a breaking change.

### Tests and the build

- **Each assembly has a test assembly, `<Assembly>.Tests`,** whose folders mirror its assembly's, with `Support/`
  mirroring them for its fakes. Fakes that several test assemblies share are in
  `AlonSoft.DevWorkflows.Tests.Support`, and `AlonSoft.DevWorkflows.Architecture.Tests` holds the references the layers
  allow. The tests run with xUnit on Microsoft.Testing.Platform.
- **`benchmarks/` holds the benchmarks,** whose results are recorded.
- **`engine/` holds what every assembly shares:** the .NET SDK the release pins, each package's version, once, and the
  build's rules. Those are nullable references, warnings as errors, the .NET analyzers at their latest level with code
  style enforced in the build, and the trimming and AOT analyzers.

```text
engine/
├── AlonSoft.DevWorkflows.slnx
├── global.json, Directory.Build.props, Directory.Packages.props
├── src/            an assembly to a folder, named as the assembly
├── tests/          a test assembly to a folder, named as the test assembly
└── benchmarks/
```

## Hosts

The engine adopts each host's own services and builds none of its own: no CI service, no scheduler and no code host.
What it owns is the contract those services run: what a gate run is, and what its result states.

| Need | Adopted | Dev-Workflows builds |
| --- | --- | --- |
| Keeping the repository | Git, on any host or none | Nothing |
| Running every job on a commit | A host's CI, such as GitHub Actions, GitLab CI, Azure Pipelines or Forgejo Actions, and the machine | A thin workflow for each host, each step a call to `dev-workflows` |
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

A schedule needs no interface. The host's schedule or the operating system's scheduler runs a `dev-workflows`
command, which decides whether there's work, as `actions/schedule-plan` does today.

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
  thin workflows are nearly GitHub's, and they're the cheapest proof that the contract holds.
- **A workflow stays thin:** each step calls the program, so moving a project to another host rewrites only its
  workflow files.

## The gate's attestation

The direction is approved, and the replacement for today's release verification waits for
[the trust model](#the-trust-model).

- **A gate run states its result as an in-toto statement.** Its subject is the commit, by its git commit digest, and
  each artifact the run built, by its SHA-256 digest. Its predicate, a type Dev-Workflows defines and versions, gives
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

The trust model is designed, and approved by the maintainer, before the replacement for today's release verification
is built. It covers:

- how trust is established independently of what it trusts;
- signing keys: who owns each, how it's isolated, and how it's rotated and revoked;
- local verification kept apart from release authorization;
- the runners, platforms and checks a project requires for a release;
- the identities an attestation binds: the repository, the commit, the workflow, the configuration, the run's purpose
  and the artifacts;
- several attestations for one commit;
- preserving git notes and synchronizing them between clones and hosts;
- recovery where an attestation is unavailable;
- verification against expectations established independently of the candidate.

Two rules hold whatever it decides:

- **A candidate never establishes its own trust,** and never reduces what its release is required to verify. The
  expectations a release is verified against never come from the candidate's own files.
- **A project may require independent CI verification,** a host's runner beside the machine, though the engine itself
  runs without a host.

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
- **A container a check starts is outside its process tree,** so the check map names the containers it starts, by
  the name patterns `Test-Machine` takes, and their usage is read from the container engine while the check runs.
- **Shared infrastructure,** such as a database server or an emulator several runs use, is measured and reserved as
  its own entry while it runs, once however many runs use it, and released when it stops.
- **Contention distorts a run's duration more than its demand,** so demand is processor time and peak memory, and the
  expected duration comes from runs that started with room for their demand.
- **A demand that changes substantially shows at once:** a run's usage is read while it runs, and where it passes its
  reservation, the reservation grows to it. A rise counts from the next run, a fall once five runs show it, and a
  change to the check's configuration starts its measurements afresh.
- **A check never measured asks for the room a run asks for today:** processors under three-quarters busy, and a
  quarter of the memory or 4 GB available. Its first run records its demand.

### Measuring admission

- **Each run records when it asked, when it started and when it ended,** with its class, so
  `dev-workflows admission report` gives the feedback latency of interactive runs and the throughput of batch runs.
- **A change to admission is measured in paired runs** against the commit before it, for both latency and throughput,
  and kept only where it helps.
- **The same rule holds on every machine and runner,** each against its own processors and memory, and no project
  marks a check by hand.

Every run of checks then goes through admission, which starts at once what fits, so the machine rule on heavy runs
becomes a rule on every run of checks.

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

- **Every record gives `schemaVersion`.** The engine reads every earlier version and writes the current one, and
  `dev-workflows records migrate` rewrites the files.
- **A record's prose is a Markdown fragment** in a string field: a decision's reasoning, a change's line.
- **The files are written one way:** two-space indentation, properties in their schema's order, LF line endings and
  a final newline, so a change shows only what changed.
- **A decision's name is its anchor today,** so links to it keep working.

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
- **After a merge or a rebase, `dev-workflows render` regenerates every rendered document** from the combined
  records, so a conflict in a rendered document always resolves without a merge driver. A merge driver the install
  configures in each clone only saves that step.

### Each fact once

- **Written documents link relatively,** and name no release. The install command renders the copies it installs,
  the machine rules, the project rules, the skills and the agents' definitions, with absolute links at the release it
  installs. Opening a version then changes `VERSION` and adds the version's first change, and nothing else.
- **A rule's text is a fragment,** included by name where it's stated, so a rule changes in one file. A written
  document links to the rule rather than restating it.
- **A link name that names no file or section fails the render,** naming the record or fragment that gives it.

## Progress and milestones

Live progress shows what's happening now, and milestones show what the project has established. The work stays
visible all the time, and reporting it never becomes repository maintenance.

| | Live progress | Milestones |
| --- | --- | --- |
| What | Investigating, implementing, testing, reviewing, waiting for resources, waiting for another session, fixing a failed verification | Work starting and ending, a decision, an approval needed, a block, a deferral, a release |
| Kept in | The machine store | The record store, in the repository |
| A change takes | One write to the machine store, with no commit, push or verification run | A record changed in the commit of the work that establishes it, wherever there's one |
| Read through | `dev-workflows status`, and the stalls `Watch-Work` reports | The roadmap and the changelog rendered on `dev` |

- **A milestone goes in the commit of the work that establishes it:** a start in the work's first change, an approval
  needed in the change that proposes, an end in its last change, and a release in the release's own commit.
- **A milestone with no work to carry it,** such as a decision taken in conversation or a block from outside, is a
  change of its own, and lands as any change does.

```text
dev-workflows item start workflow-engine
dev-workflows progress set Testing --item workflow-engine
dev-workflows change add --kind Fixed --item project-sessions --text "..."
dev-workflows decision add --by maintainer --file decision.json
```

The record commands write the record and render the documents in the working tree, for the work's commit to carry.
`progress set` writes only the machine store.

## The machine store

- **The machine's operational state is one SQLite database in WAL mode,** read and written in transactions by each
  process that needs it. No process runs to hold it.
- **It replaces the files moved into place today,** whose replacement has to retry while another process holds them
  open.
- **It holds no permanent fact.** Its reservations and live progress last as long as their processes, the record of
  passes and the measurements are evidence a run can establish again, and its pins and registry index what the
  projects' own files hold.

### Engine versions running together

Projects on one machine pin different releases, so several engines open the same database at once. Each release's
compatibility is defined before the shared database is built, by these rules:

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

### Beside the PowerShell tooling

- **A release that predates the program keeps its own files,** and the program reads and writes none of them.
- **Each sees the other's runs through the machine's load.** Admission reads the load as well as its reservations,
  and the PowerShell `Invoke-HeavyRun` reads the load, so neither overloads a machine the other is using.
- **The program moves a PowerShell release's state into the database** only once no pin on the machine names such a
  release.

## Installing the program

- **The install builds the program from the release's tag** with the .NET SDK the release pins, framework-dependent
  and ReadyToRun, into the release's folder in the machine's Dev-Workflows home. The launcher runs it from there.
- **The .NET SDK becomes a prerequisite** on a machine, and on a runner that runs the program.
- **A valid build is reused rather than built again.** Its output is keyed by the tag's commit, the SDK's version and
  the platform. A job takes it from the machine's home or from the host's cache where the key matches, and builds it
  only where none does. It's released with its release's checkout, or when the host's cache expires it.
- **The first step measures the install, a cold start, a repeated run and the cost added to a CI runner,** against
  today's import of the modules.
- **A Native AOT distribution is a later decision.** The code stays trimming-safe and AOT-safe, so it would need no
  change to the code.

## Processing and performance

- **Text stays UTF-8 bytes from the file to the result.** Parsers work on spans, search with `SearchValues`, and
  make a string only for what outlives the parse, such as an anchor or a name.
- **No regular expression runs in a parser's hot path.** One that's needed elsewhere is source-generated.
- **Buffers are pooled,** and a parse allocates in proportion to what it keeps, never to what it reads.
- **JSON goes through `System.Text.Json` with source generation,** `Utf8JsonReader` for large input, and no reflection.
- **Git runs as a process,** with machine-readable output, `-z` and porcelain v2, parsed as bytes. A command that
  reads many objects keeps one `git cat-file --batch` process for them.
- **Independent work runs in parallel,** such as reading the documents, bounded by the processors, with cancellation
  throughout, and every wait on a signal, never on the clock.
- **A cache states what it holds and when that's valid:** in the MCP server, a parsed document is kept while its git
  object ID matches, and released with the process. It stays only where a measurement shows what it saves.
- **The benchmarks measure time and allocations** of the parsers, the renderer, the affected set, admission and the
  start, and each candidate records them against the goals' budgets.

## Extending and evolving

- **Each extension point is an interface, registered explicitly:** a record kind, a rendered document, a check map's
  selection, a package ecosystem, a publishing destination, a host, a signing provider and an agent's session
  records. GitHub and Claude Code are the first implementations of theirs, beside the machine for the host interfaces,
  and another is an addition.
- **Contracts grow by adding.** A new optional field keeps its version. A removed or renamed field is a new version,
  and the program answers each version a caller asks for until a breaking release drops it.
- **An expected refusal is a result with an error code,** naming where it is and what was wrong. Anything unexpected
  reaches the front end, which reports it and exits with a failure.
- **A release reads the records and contracts of every earlier release,** and refuses a later schema, naming the
  release that reads it.

## The front ends

Every front end calls the same engine operations, through their contracts, and enforces the same rules. No front end
holds a business or workflow rule of its own: each maps its input to an operation and the operation's result back.

- **The command line** uses `System.CommandLine`. Every command gives `--json`, its contract, beside text for a
  person.
- **The MCP server, `dev-workflows mcp`,** comes once the record commands exist. It runs over standard input and
  output, started by Claude Code with each session from the project's `.mcp.json`, which the install command writes.
  It stays running for the session, so its calls pay no start. Claude Code's permissions govern each tool. A step the
  rules reserve for the maintainer's word, a release or a ruleset's change, is a command, never a tool.
- **The PowerShell commands become thin wrappers** while their area moves: each keeps its name and parameters, calls
  the program with `--json` and returns its result, so projects' rules and workflows keep working.
- **The actions call the program,** and each host's workflows are thin calls to it.

## Moving there

### The release line

- **`1.0.0` is prepared from the current release candidate's capabilities,** under the ordinary release requirements
  and on the maintainer's authorization. It adds nothing a release candidate didn't carry, as
  [Stages](../versions.md#stages) requires.
- **The engine is developed under `2.0.0`,** from `2.0.0-alpha.1`, while only Dev-Workflows runs the program, and in
  previews from the first release a project takes. At least one preview and one release candidate come before
  `2.0.0`, as Stages requires.
- **Every project keeps working on its pinned release** throughout, and takes the release that carries a stage when
  it needs it.

### The stages

The program grows beside the PowerShell tooling in stages. Each stage is a feature, built as
[the increments decision](../decisions.md#work-is-built-in-increments-that-take-minutes) sets out: its MVP first, the
smallest version a session can use in place of the PowerShell it replaces, then increments that take minutes, each
verified and landed.

- **Each stage brings a usable capability and shows its benefit** in paired runs before the PowerShell it replaces
  gives way to a wrapper.
- **A stage's results equal the PowerShell results** first, compared on the gate's cases and on every project's
  documents and records, read through git.
- **The implementation plan lists each stage's increments.** A stage keeps its plan step however many increments
  build it.

| Stage | Its MVP |
| --- | --- |
| 1. The foundation and the launcher | `dev-workflows --version`, built and tested in the gate on Windows, Linux and macOS, built by the install from the release's tag, and run through the launcher |
| 2. The documents check | The link and anchor check, which `Test-DocumentLink` calls, with the same results on every project's documents |
| 3. Measured admission | `Invoke-HeavyRun` admitting each run by its measured demand, with reservations and their recovery, on the machine store's first tables |
| 4. The records and their rendering | Work items: their schema and identity, the roadmap's import and rendering, the render check, numbering at landing, and the `item` and `progress` commands |
| 5. The rule fragments | One fragment, the rule on when the roadmap's status changes, included in each document that states it |
| 6. The MCP server | The record commands and the documents check as tools |
| 7. Git, the affected set and landings | `Get-AffectedSet`'s result from the program, the same as the PowerShell result on the gate's cases |
| 8. The hosts | The host interfaces, with GitHub's adapter and the machine's passing the contract tests |
| 9. Releases, attestations, packages, publishing destinations, upgrades and pre-tests | The gate's attestation verified beside today's release verification, under the approved trust model, until it shows equal guarantees |
| 10. The automation | The watcher, the taker and the sync on the host interfaces, with the nightly run on the operating system's scheduler as well as the host's |
| 11. The actions on the program | Each action a thin call to the program, and the PowerShell module retired in a breaking release |

The design of the trust model goes on beside stages 1 to 8, which don't depend on it. The import converts a project's
Markdown records to data in the commit that takes the release that moves the records, and renders them back to show
nothing was lost.

## Failure cases

| Case | What happens |
| --- | --- |
| A record that doesn't parse, or breaks its schema | The command names the file, the field and what was wrong, and renders nothing |
| A rendered document edited by hand | The documents check names the document, its first differing line and the record to edit |
| Two branches change the same record | Git reports a conflict in that one file, and `dev-workflows render` regenerates the rendered documents from the combined records |
| Two landings number records at once | The second finds `dev` moved, refuses, and prepares again from the new tip, taking the next numbers |
| A branch gives a slug `dev` already holds | The landing refuses, naming both records |
| A pin names a release the machine doesn't have | The launcher names the pin and the command that installs it |
| The .NET SDK the release pins is missing | The install refuses, naming the SDK's version and how to install it |
| The machine store is busy | A write waits for SQLite's lock up to its timeout, then fails, naming the database |
| The machine store can't be opened, or fails its integrity check | It's moved aside, named and started afresh, and every check runs and is measured again |
| A run crashes holding a reservation | The next admission finds its holder gone and releases its room |
| A check never measured | It asks for the room a run asks for today, and its first run records its demand |
| A record, a contract or a schema from a later release | The program refuses it, naming the release that reads it |
| A release on the machine predates the program | It keeps its own files, and the program leaves them until no pin names such a release |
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
  "nextStep": "Stage 1, the foundation and the launcher",
  "design": "docs/proposals/workflow-engine-design.md"
}
```

A command's contract, as `dev-workflows documents check --json` might answer:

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

- **The trust model,** designed for the maintainer's approval before stage 9 replaces today's release verification,
  as [The trust model](#the-trust-model) sets out.
- **A Native AOT distribution,** a later decision, which would be a new publishing destination.

## Alternatives turned down

- **Rewriting everything at once,** which would hold every project's fixes until it ends, and verify nothing until
  then.
- **Speeding up the PowerShell,** which keeps each command's start and leaves the records parsed back from Markdown.
- **A binary PowerShell module of the engine,** which would bind the engine to the .NET version PowerShell runs on,
  and keep each command's start.
- **A daemon for the whole machine,** which brings starting, stopping, recovery and securing an endpoint, for what
  the machine store's transactions already give.
- **A CI service, scheduler or code host of Dev-Workflows' own,** which adds services to run and secure, where each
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
- **SQLite for the repository's records,** which git can't diff or merge.

## Related decisions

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
