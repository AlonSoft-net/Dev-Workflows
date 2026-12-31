# Workflow engine design

It's written for the maintainer, who decides it, and for whoever builds it. It proposes one .NET program,
`dev-workflows`, that does what the PowerShell modules, commands and actions do today, moved over area by area. Its
records are data, and the documents a person reads are rendered from them. It requires no host: the machine verifies,
lands, releases and installs on its own, and reaches GitHub, or any other host, through interfaces of the engine's
own. Its library, the workflow engine, is built so that [a wider product](#a-wider-product), one that
monitors and manages many projects, can take it as its own workflow engine later.

The tooling is about 29,700 lines of PowerShell: 22,700 in 18 modules, 2,000 in 5 commands and 4,900 in 14 actions and
the automation's scripts, with about 23,100 lines of tests. Each command a session runs starts PowerShell and imports
every module. The records are Markdown that people read and the tooling parses back as data. A release reads its
gate's result from a GitHub Actions run, and the nightly run, the CI watcher and the SDK taker run on GitHub's
schedules. The measurements below show where the tooling costs time.

## Where the time goes

Measured on December 31, 2026, on the maintainer's machine: 16 logical processors, 32 GB of memory, Windows 11,
PowerShell 7.6.11 and the .NET SDK 11.0.101. Each figure is the median of its runs, or the first and a repeated call
in one process. The measuring scripts and the probe are kept on the machine until the design is decided.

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
   gate would.
4. **The records cost more of a model's time than of the machine's:** their exact Markdown forms, the same rule
   written in several documents, and the release name written into every link.
5. **A project's own builds and tests dominate its CI,** so the program shortens landings, document checks and record
   keeping, and a project's builds only where Dev-Workflows' own steps sit in them.

## Goals

- **The same behavior, much faster.** Every project keeps what it relies on, and the cycle stays the one
  [the local integration design](local-integration-design.md) sets out: the program carries out its stages, its
  record of passes and its landing, and changes none of its rules. The budgets the program is held to:
  - a command that only reads answers in under 100 ms, its start included, beyond the git processes it runs;
  - the documents check reads 2 MB of Markdown in under 300 ms, allocating no more than four times its input;
  - landing a records-only change takes under 10 s, beyond git's own fetch and push.
- **No host is required.** The machine verifies, lands, releases and installs on its own. It needs a host only for
  what only a host gives: a platform the machine lacks, protection for its branches, and its pull requests. A host's
  CI is one more runner of the same contract, on whichever host a project uses.
- **Decisions hold as the product grows.** More projects, machines, sessions and hosts change no rule. Where a rule
  can be measured or derived, it is, rather than kept by hand in each project.
- **Records are data, and documents are rendered from them.** A person reads Markdown, and nothing parses it back.
- **Each fact is written once:** a link's target, the release name and a rule's text.
- **Stable contracts that grow by adding.** A new field, record kind, ecosystem, host or front end is an addition, and
  a change that breaks a contract goes through the breaking-change rules.
- **Every project keeps working while the program takes over,** each on the release it pins.
- **The engine grows into the wider product's workflow engine** without a rewrite.

## Concepts

- **The workflow engine** is the library that holds every rule the tooling decides: the records and their states,
  the check map and the affected set, admission, versions, landings, candidates and releases. It's the one
  implementation of each rule.
- **The program, `dev-workflows`,** is the engine's front end: a command line, and an MCP server for agent sessions.
- **A host** is a service a project's repository and CI live on, such as GitHub, GitLab, Azure DevOps or Forgejo. The
  engine reaches it only through [the host interfaces](#hosts).
- **A runner** runs every job of a project's gate on one commit: the machine, or a host's CI.
- **The gate's attestation** is the signed statement of one gate run's result on one commit, kept in git. A release
  reads it, and no host's runs.
- **Admission** starts a run once the machine has room for what that run's checks were measured to need.
- **A record** is one fact the project keeps, as data: a work item, a decision, a change, a release or a request.
- **The record store** is the folder `records/` at the repository's root, one JSON file for each record.
- **A rendered document** is Markdown the program writes from records and templates, such as the changelog and the
  roadmap. It's committed, so a person reads it on `dev`, and it's never edited by hand.
- **A written document** is Markdown a person or a session writes, such as a design or a guide. It uses relative links
  and no template syntax, so it reads the same in an editor and on any host.
- **A fragment** is a rule's text kept once, in `rules/`, and included by name in each rendered document that states
  it: the project rules, the machine rules and the skills.
- **A link name** is how a record or a fragment links to a document's section, such as
  `docs/verification.md#the-affected-set`, checked when it's rendered.
- **The machine store** is one SQLite database for the machine, `~/.dev-workflows/machine.db`: admission's
  measurements and reservations, release pins, the work registry, peer waits and the record of passes.
- **The launcher** is the `dev-workflows` a session runs. It reads the release a project pins and runs that release's
  program from the machine's Dev-Workflows home.
- **A contract** is the versioned JSON shape of a command's input and output, the same for the command line, the MCP
  server and, later, the wider product.

## Architecture

The engine makes the choices the [wider product](#a-wider-product) makes: C# on .NET 11, an assembly where a
dependency, a deployment boundary or a test calls for one, and an architecture test that holds the boundaries.

| Assembly | What it holds | References |
| --- | --- | --- |
| `AlonSoft.DevWorkflows.Core` | The engine: the records' model and rules, Markdown scanning and rendering, the check map and the affected set, admission, versions, landings and releases, and the host interfaces, through interfaces for what it reads and runs | — |
| `AlonSoft.DevWorkflows.Contracts` | The contracts: each command's input and output, each record kind's schema, and the gate attestation's predicate | — |
| `AlonSoft.DevWorkflows.Git` | Git, run as a process, its machine-readable output parsed as bytes | Core |
| `AlonSoft.DevWorkflows.Machine` | The machine as a runner: running checks, measuring each run's processor time and memory, and signing with the machine's key | Core |
| `AlonSoft.DevWorkflows.GitHub` | GitHub's adapter for the host interfaces: its API, Actions, artifacts and rulesets | Core |
| `AlonSoft.DevWorkflows.Storage` | The record store's files and the machine store's database | Core |
| `AlonSoft.DevWorkflows.Packages` | Each package ecosystem: NuGet and npm, and one more as an addition | Core |
| `AlonSoft.DevWorkflows` | The program: the launcher, the command line, the MCP server and the composition of the rest | All of them |

- **`Core` references nothing of the others,** and no process, file system, network, SQLite, host or agent type. It
  reads and runs through interfaces the other assemblies implement, so every rule is tested in memory.
- **`Contracts` references nothing,** so the wider product's host and dashboard can take it alone.
- **Each further host is an assembly of its own,** such as `AlonSoft.DevWorkflows.GitLab`, so a project composes only
  the hosts it uses.
- **Types are internal by default,** public only where another assembly needs them.
- **Services are registered explicitly,** one registrar for each assembly, never by scanning.
- **Tests mirror the assemblies,** with xUnit on Microsoft.Testing.Platform, an architecture test, and a
  `benchmarks/` project whose results are recorded.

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

A schedule needs no interface. The host's schedule or the operating system's scheduler runs a `dev-workflows` command,
which decides whether there's work, as `actions/schedule-plan` does today.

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

- **A gate run states its result as an in-toto statement.** Its subject is the commit, by its git commit digest, and
  each artifact the run built, by its SHA-256 digest. Its predicate, a type Dev-Workflows defines and versions, gives
  each check, its verdict and its configuration, the runner, and when the run started and ended.
- **It's signed where it's made,** in a DSSE envelope, the format in-toto signs with:
  - on the machine, by the key git signs the machine's commits with;
  - on a host's runner, by a key the host keeps as a secret, as the
    [open decisions](#open-decisions) recommend.
- **The repository lists the keys it trusts** in an allowed signers file. A change to that file touches security, and
  gets its own review.
- **It's kept in git,** as a note on the commit it states, so it moves with the repository to any host. A host's
  runner hands it over through the host's artifact store, and the command that verifies it writes the note, so CI
  needs no right to push.
- **A release reads it.** The release check verifies the candidate's attestation: its signature, its subject, every
  job's pass and each package's digest. It reads no host's runs, and it replaces `Find-GateRun`.

## Admission

A run starts once the machine has room for what its checks need, measured, rather than once the whole machine is
under a fixed load.

- **Each run of a check records its demand** in the machine store: its wall time, its processor time and its peak
  memory, for its whole process tree, by project, check and configuration. Windows accounts for the tree through a job
  object, and Linux and macOS through the children's resource usage.
- **A run's demand is what its checks took,** the highest of each check's last five runs: its processors, as
  processor time over wall time, and its peak memory.
- **A run starts where its demand fits what's free:** the processors a reading of the load shows idle, and the
  memory available, less what runs admitted moments before reserved and the load doesn't show yet.
- **A reservation holds until its process ends,** however it ends.
- **A check with no measurement asks for the room a run asks for today:** processors under three-quarters busy, and a
  quarter of the memory or 4 GB available.
- **The same rule holds on every machine and runner,** each against its own processors and memory. No project marks a
  check by hand.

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

Two branches, sessions or machines can make records at once, so a record's identity is unique without any one place
handing it out.

- **A work item and a request are named by a slug,** a short name made from the title, which is the file's name. Two
  records given the same slug on two branches meet as a conflict git names.
- **The numbers today's records carry stay,** as a field of the record, so every reference to them keeps working.
- **Whether a new record also takes a number** is an [open decision](#open-decisions).

### Rendering

- **The program renders each document from its records and its template,** the record forms in `docs/templates/`.
- **A rendered document opens with a comment** that names the command that renders it and the records to edit.
- **The documents check renders each document in memory** and compares it with the committed file. A difference
  names the document, its first differing line and the record to edit. It replaces most of the 6,862-line documents
  module.
- **A merge driver re-renders a rendered document** where two branches changed it, so its conflicts resolve
  themselves. The install command configures it in each clone.

### Each fact once

- **Written documents link relatively,** and name no release. The install command renders the copies it installs,
  the machine rules, the project rules, the skills and the agents' definitions, with absolute links at the release it
  installs. Opening a version then changes `VERSION` and adds the version's first change, and nothing else.
- **A rule's text is a fragment,** included by name where it's stated, so a rule changes in one file. A written
  document links to the rule rather than restating it.
- **A link name that names no file or section fails the render,** naming the record or fragment that gives it.

### Changing the records

A session changes the records through the program, which writes the record, renders the documents, checks them and,
for a change of state, commits it and lands it on `dev` at once:

```text
dev-workflows item start workflow-engine --stage Designing --next "Write the design"
dev-workflows item stage workflow-engine Verifying --next "Review the batch"
dev-workflows change add --kind Fixed --item project-sessions --text "..."
dev-workflows decision add --by maintainer --file decision.json
```

## The machine store

- **The machine's shared state is one SQLite database in WAL mode,** read and written in transactions by each process
  that needs it. No process runs to hold it.
- **It replaces the files moved into place today,** whose replacement has to retry while another process holds them
  open.
- **It has a schema version and migrations,** run by the first process of a newer release to open it.
- **The releases on the machine that predate the program keep their own files.** The program migrates their state
  into the database once no pin on the machine names such a release, as the pin records show.

## Installing the program

- **The install builds the program from the release's tag** with the .NET SDK the release pins, framework-dependent
  and ReadyToRun, into the release's folder in the machine's Dev-Workflows home. The launcher runs it from there.
- **The .NET SDK becomes a prerequisite** on a machine, and on a runner that runs the program. A runner builds the
  program once a job, from the host's cache where the host has one. The first stage measures that build against
  today's import of the modules.
- **A binary distribution is an addition for later:** Native AOT binaries in a package feed, which drop the
  prerequisite. It's a new publishing destination, for the maintainer to approve.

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
- **The code is trimming-safe and Native AOT-safe,** so a binary distribution needs no change to it. The first stage
  measures the ReadyToRun build's start against the read budget, and where it misses, the binary distribution is how
  the budget is met.
- **A cache states what it holds and when that's valid:** in the MCP server, a parsed document is kept while its git
  object ID matches, and released with the process. It stays only where a measurement shows what it saves.
- **The benchmarks measure time and allocations** of the parsers, the renderer, the affected set and the start, and
  each candidate records them against the goals' budgets.

## Extending and evolving

- **Each extension point is an interface, registered explicitly:** a record kind, a rendered document, a check map's
  selection, a package ecosystem, a publishing destination, a host and an agent's session records. GitHub and Claude
  Code are the first implementations of theirs, beside the machine for the host interfaces, and another is an
  addition.
- **Contracts grow by adding.** A new optional field keeps its version. A removed or renamed field is a new version,
  and the program answers each version a caller asks for until a breaking release drops it.
- **The MCP server's tools come from the same contracts,** so the command line and the tools never drift apart.
- **An expected refusal is a result with an error code,** naming where it is and what was wrong. Anything unexpected
  reaches the front end, which reports it and exits with a failure.
- **A release reads the records and contracts of every earlier release,** and refuses a later schema, naming the
  release that reads it.

## The front ends

- **The command line** uses `System.CommandLine`. Every command gives `--json`, its contract, beside text for a
  person.
- **The MCP server, `dev-workflows mcp`,** runs over standard input and output, started by Claude Code with each
  session from the project's `.mcp.json`, which the install command writes. It stays running for the session, so its
  calls pay no start. Claude Code's permissions govern each tool. A step the rules reserve for the maintainer's word,
  a release or a ruleset's change, is a command, never a tool.
- **The PowerShell commands become thin wrappers** while their area moves: each keeps its name and parameters, calls
  the program with `--json` and returns its result, so projects' rules and workflows keep working.
- **The actions call the program,** and each host's workflows are thin calls to it.
- **The wider product's host composes the engine** later, beside its own.

## Moving there

The program grows beside the PowerShell tooling in stages. Each stage is a feature, built as
[the increments decision](../decisions.md#work-is-built-in-increments-that-take-minutes) sets out: its MVP first, the
smallest version a session can use in place of the PowerShell it replaces, then increments that take minutes, each
verified and landed.

- **A stage's results equal the PowerShell results** before its PowerShell commands wrap the program, compared on the
  gate's cases and on every project's documents and records, read through git.
- **After the foundation, the slowest work measured comes first:** the documents check, admission and the records.
- **The implementation plan lists each stage's increments** once the design is approved. A stage keeps its plan step
  however many increments build it.

| Stage | Its MVP |
| --- | --- |
| 1. The foundation | `dev-workflows --version`, built and tested in the gate on Windows, Linux and macOS, built by the install from the release's tag, and run through the launcher |
| 2. The documents check | The link and anchor check, which `Test-DocumentLink` calls, with the same results on every project's documents |
| 3. Admission | `Invoke-HeavyRun` admitting each run by its measured demand, on the machine store's first tables |
| 4. The records as data | Work items: their schema, the roadmap's import and rendering, the render check, and the `item` commands |
| 5. The rendered rules | One fragment, the rule on when the roadmap's status changes, included in each document that states it |
| 6. The MCP server | The record commands and the documents check as tools |
| 7. Git, the affected set and landings | `Get-AffectedSet`'s result from the program, the same as the PowerShell result on the gate's cases |
| 8. The hosts and the gate's attestation | The gate on the machine signing an attestation of its run, kept as a note, which `dev-workflows gate verify` verifies |
| 9. Releases, packages, publishing destinations, upgrades and pre-tests | The release check verifying the candidate's attestation in place of reading a host's run |
| 10. The automation | The watcher, the taker and the sync on the host interfaces, with the nightly run on the operating system's scheduler as well as the host's |
| 11. The actions on the program | Each action a thin call to the program, and the PowerShell module retired in a breaking release |

The first stage's increments show the size each takes:

1. The solution, `Core` and `Contracts`, with the architecture test.
2. The command line, with `--version` and its `--json` contract.
3. The gate building and testing the solution on each platform.
4. The install building the program from the tag into the release's folder.
5. The launcher resolving a project's pin and running that release's program.

Each project takes the release that carries a stage when it needs it, as today. The import converts a project's
Markdown records to data in the commit that takes the release that moves the records, and renders them back to show
nothing was lost.

## A wider product

A product is planned beside Dev-Workflows that monitors and manages many projects from one place: their sessions,
checks, CI runs, releases and the decisions waiting on the maintainer. Its design names a workflow engine that plans
checks, coordinates work and judges evidence, which is this engine's job. It chooses C# on .NET 11,
`System.Text.Json` with source generation, `System.CommandLine`, SQLite in WAL mode through `Microsoft.Data.Sqlite`,
xUnit on Microsoft.Testing.Platform, one registrar for each assembly, results that name an error code, and an
architecture test. The engine makes the same choices, so the product takes its assemblies as packages:

- its command line resolves a project's pin as the launcher does, and calls the engine;
- its host reads the machine store and serves the contracts;
- its dashboard renders the same records, and reads each gate's attestation from git, whatever host the project uses.

The engine references none of the product's types. The product's monitoring, collector, host and dashboard stay out
of this design.

## Failure cases

| Case | What happens |
| --- | --- |
| A record that doesn't parse, or breaks its schema | The command names the file, the field and what was wrong, and renders nothing |
| A rendered document edited by hand | The documents check names the document, its first differing line and the record to edit |
| Two branches change the same record, or give two records one slug | Git reports a conflict in that one file. A rendered document re-renders through the merge driver |
| A pin names a release the machine doesn't have | The launcher names the pin and the command that installs it |
| The .NET SDK the release pins is missing | The install refuses, naming the SDK's version and how to install it |
| The machine store is busy | A write waits for SQLite's lock up to its timeout, then fails, naming the database |
| A record or contract from a later release | The program refuses it, naming the release that reads it |
| A release on the machine predates the program | It keeps its own files, and the program leaves them until no pin names such a release |
| The host can't be reached | What the machine does on its own goes on. A step that needs the host, a push, a check only its runners can run or its branches' protection, refuses, naming the host and the step |
| A host lacks a capability a step needs | The step refuses, naming the capability and the host |
| An attestation whose signature, key or subject doesn't verify | The release check refuses, naming the commit and what didn't verify |
| A check with no measured demand | It asks for the room a run asks for today, and its first run records its demand |

## Examples

A work item's record:

```json
{
  "schemaVersion": 1,
  "slug": "workflow-engine",
  "number": 85,
  "title": "A program that does what the scripts do, with the records kept as data and the documents rendered from them",
  "state": "InProgress",
  "stage": "AwaitingApproval",
  "target": null,
  "nextStep": "The maintainer decides the workflow engine design",
  "proposal": "docs/proposals/workflow-engine-design.md"
}
```

A command's contract, as `dev-workflows check documents --json` might answer:

```json
{
  "schemaVersion": 1,
  "documents": 67,
  "links": 2438,
  "problems": [
    {
      "code": "MissingAnchor",
      "file": "docs/guide.md",
      "line": 12,
      "target": "verification.md#the-affected-sets",
      "message": "docs/guide.md:12 links to verification.md#the-affected-sets, and verification.md has no such section"
    }
  ]
}
```

## Open decisions

| Question | Recommendation |
| --- | --- |
| Which release line carries the program? | Release `1.0.0` from what `1.0.0-rc.12` holds, and build the program as `2.0.0`, since a release candidate takes no new design of this size |
| What are its names? | `AlonSoft.DevWorkflows` for the assemblies and `dev-workflows` for the command, with the wider product taking the engine as packages, so no name changes when it does |
| How is it installed? | The install builds it from the release's tag with the pinned .NET SDK, ReadyToRun, so installing needs no host and no new publishing destination. Native AOT binaries in a package feed come later, once the maintainer approves that destination |
| How are the records stored? | One JSON file for each record under `records/`. SQLite in the repository is turned down, since git can neither show nor merge a change to it |
| Does a new work item or request still take a number? | No: its slug names it, and a document names it by its title. That changes the writing rule that a roadmap item keeps a number for good. A number chosen on the branch, as today, collides when two branches choose at once, and one handed out at landing makes the landing write a commit of its own |
| How does a host's runner sign the gate's attestation? | With a key the host keeps as a secret, its public half in the allowed signers file, since that works the same on every host. Keyless signing through the public Sigstore service is turned down as the default, since it writes the repository's name to a public log |
| When does the MCP server come? | Once the record commands exist, after the records move |
| What happens to item 84, the roadmap's status reaching `dev` as it changes? | Land the rule now, as it was approved. The record commands then carry it out themselves |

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
- **A gate's result read from one host's runs,** as `Find-GateRun` reads it today, which ties every release to that
  host.
- **Checks marked light or heavy by hand,** which every project would keep up, and which drift from what a check
  costs.
- **Native AOT binaries attached to a host's releases as the only install,** which ties installing to that host.
- **LibGit2Sharp in place of the git command,** a native dependency that lags git's worktrees and partial clones.
- **SQLite for the repository's records,** which git can't diff or merge.

## Related decisions

- [Changes are verified locally through integration, and CI verifies the nightly run and each
  release](../decisions.md#changes-are-verified-locally-through-integration-and-ci-verifies-the-nightly-run-and-each-release)
- [Work is built in increments that take minutes](../decisions.md#work-is-built-in-increments-that-take-minutes)
- [The roadmap shows the open work by its state, and released work leaves it for the changelog, from
  `1.0.0-rc.7`](../decisions.md#the-roadmap-shows-the-open-work-by-its-state-and-released-work-leaves-it-for-the-changelog-from-100-rc7)
- [The work goes faster: speed first, one review for each batch, and lighter
  records](../decisions.md#the-work-goes-faster-speed-first-one-review-for-each-batch-and-lighter-records)
