# Workflow engine design

It's written for the maintainer, who decides it, and for whoever builds it. It proposes one .NET program,
`dev-workflows`, that does what the PowerShell modules, commands and actions do today, moved over area by area. Its
records are data, and the documents a person reads are rendered from them. Its library, the workflow engine, is built
so that [a wider product](#a-wider-product), one that monitors and manages many projects, can take it as its own
workflow engine later.

The tooling is about 29,700 lines of PowerShell: 22,700 in 18 modules, 2,000 in 5 commands and 4,900 in 14 actions and
the automation's scripts, with about 23,100 lines of tests. Each command a session runs starts PowerShell and imports
every module. The records are Markdown that people read and the tooling parses back as data. The measurements below
show where that costs time.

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

### The gate

The landing at 14de014 ran 303 timed cases, 2,920 s of case time, in 567 s on the machine's processors in parallel.
Its 24 cases of 30 s or more took 1,744 s of it, 60%. They pack, restore or build real projects through `dotnet`,
`npm` and `git`, so most of their time is those tools'. A faster engine shortens the work around them.

Two landings of documents-only changes took 57 s and 99 s, of which the documents check took 23 to 24 s.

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
3. **The records cost more of a model's time than of the machine's:** their exact Markdown forms, the same rule
   written in several documents, and the release name written into every link.
4. **A project's own builds and tests dominate its CI,** so the program shortens landings, document checks and record
   keeping, and a project's builds only where Dev-Workflows' own steps sit in them.

## Goals

- **The same behavior, much faster.** Every project keeps what it relies on. The budgets the program is held to:
  - a command that only reads answers in under 100 ms, its start included, beyond the git processes it runs;
  - the documents check reads 2 MB of Markdown in under 300 ms, allocating no more than four times its input;
  - landing a records-only change takes under 10 s, beyond git's own fetch and push.
- **Records are data, and documents are rendered from them.** A person reads Markdown, and nothing parses it back.
- **Each fact is written once:** a link's target, the release name and a rule's text.
- **Stable contracts that grow by adding.** A new field, record kind, ecosystem or front end is an addition, and a
  change that breaks a contract goes through the breaking-change rules.
- **Every project keeps working while the program takes over,** each on the release it pins.
- **The engine grows into the wider product's workflow engine** without a rewrite.

## Concepts

- **The workflow engine** is the library that holds every rule the tooling decides: the records and their states,
  the check map and the affected set, versions, landings, candidates and releases. It's the one implementation of each
  rule.
- **The program, `dev-workflows`,** is the engine's front end: a command line, and an MCP server for agent sessions.
- **A record** is one fact the project keeps, as data: a work item, a decision, a change, a release or a request.
- **The record store** is the folder `records/` at the repository's root, one JSON file for each record.
- **A rendered document** is Markdown the program writes from records and templates, such as the changelog and the
  roadmap. It's committed, so a person reads it on `dev`, and it's never edited by hand.
- **A written document** is Markdown a person or a session writes, such as a design or a guide. It uses relative links
  and no template syntax, so it reads the same in an editor and on GitHub.
- **A fragment** is a rule's text kept once, in `rules/`, and included by name in each rendered document that states
  it: the project rules, the machine rules and the skills.
- **A link name** is how a record or a fragment links to a document's section, such as
  `docs/verification.md#the-affected-set`, checked when it's rendered.
- **The machine store** is one SQLite database for the machine, `~/.dev-workflows/machine.db`: run slots, release pins,
  the work registry, peer waits and the record of passes.
- **The launcher** is the `dev-workflows` a session runs. It reads the release a project pins and runs that release's
  program from the machine's Dev-Workflows home.
- **A contract** is the versioned JSON shape of a command's input and output, the same for the command line, the MCP
  server and, later, the wider product.

## Architecture

The engine makes the choices the [wider product](#a-wider-product) makes: C# on .NET 11, an assembly where a
dependency, a deployment boundary or a test calls for one, and an architecture test that holds the boundaries.

| Assembly | What it holds | References |
| --- | --- | --- |
| `AlonSoft.DevWorkflows.Core` | The engine: the records' model and rules, Markdown scanning and rendering, the check map and the affected set, versions, landings and releases, through interfaces for what it reads and runs | — |
| `AlonSoft.DevWorkflows.Contracts` | The contracts: each command's input and output, and each record kind's schema | — |
| `AlonSoft.DevWorkflows.Git` | Git, run as a process, its machine-readable output parsed as bytes | Core |
| `AlonSoft.DevWorkflows.GitHub` | GitHub's API: runs, artifacts, rulesets and releases | Core |
| `AlonSoft.DevWorkflows.Storage` | The record store's files and the machine store's database | Core |
| `AlonSoft.DevWorkflows.Packages` | Each package ecosystem: NuGet and npm, and one more as an addition | Core |
| `AlonSoft.DevWorkflows` | The program: the launcher, the command line, the MCP server and the composition of the rest | All of them |

- **`Core` references nothing of the others,** and no process, file system, network, SQLite or agent type. It reads
  and runs through interfaces the other assemblies implement, so every rule is tested in memory.
- **`Contracts` references nothing,** so the wider product's host and dashboard can take it alone.
- **Types are internal by default,** public only where another assembly needs them.
- **Services are registered explicitly,** one registrar for each assembly, never by scanning.
- **Tests mirror the assemblies,** with xUnit on Microsoft.Testing.Platform, an architecture test, and a
  `benchmarks/` project whose results are recorded.

## Records and documents

### The record store

Each record is one file, so two branches rarely change the same file, and a conflict names the one record both
changed.

| Record | File | Rendered into |
| --- | --- | --- |
| A work item | `records/items/<number>.json` | The roadmap, and its changelog entry's Work table once released |
| A decision | `records/decisions/<date>-<name>.json` | The decision record and its index |
| A change | `records/changes/<version>/<name>.json` | Its version's changelog entry |
| A release | `records/releases/<version>.json` | Its changelog entry's date and requests |
| A request | `records/requests/<number>.json` | The record of requests |

- **Every record gives `schemaVersion`.** The engine reads every earlier version and writes the current one, and
  `dev-workflows records migrate` rewrites the files.
- **A record's prose is a Markdown fragment** in a string field: a decision's reasoning, a change's line.
- **The files are written one way:** two-space indentation, properties in their schema's order, LF line endings and
  a final newline, so a change shows only what changed.
- **A decision's name is its anchor today,** so links to it keep working.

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
dev-workflows item start 85 --stage Designing --next "Write the design"
dev-workflows item stage 85 Verifying --next "Review the batch"
dev-workflows change add --kind Fixed --item 82 --text "..."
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
- **The code is trimming-safe and Native AOT-safe.** Whether the program ships as Native AOT, ReadyToRun or JIT is
  decided by measuring its start and its steady work.
- **A cache states what it holds and when that's valid:** in the MCP server, a parsed document is kept while its git
  object ID matches, and released with the process. It stays only where a measurement shows what it saves.
- **The benchmarks measure time and allocations** of the parsers, the renderer, the affected set and the start, and
  each candidate records them against the goals' budgets.

## Extending and evolving

- **Each extension point is an interface, registered explicitly:** a record kind, a rendered document, a check map's
  selection, a package ecosystem, a publishing destination, a CI provider and an agent's session records. GitHub and
  Claude Code are the first implementations of theirs, and another is an addition.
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
- **The actions call the program.**
- **The wider product's host composes the engine** later, beside its own.

## Moving there

The program grows beside the PowerShell tooling, one area at a time. Each area lands on `dev` once the program's
results equal the PowerShell results, compared on the gate's cases and on every project's documents and records, read
through git. Its PowerShell commands then wrap the program.

1. **The foundation:** the solution, its build and tests in the gate and in CI on Windows, Linux and macOS, the
   architecture test, the benchmarks, the launcher, and its published form.
2. **The documents check:** links, anchors and diagrams, against every project's documents.
3. **The records as data:** the schemas, the import of today's Markdown, the rendering, the render check, the record
   commands, and Dev-Workflows' own records moved.
4. **The rendered rules:** fragments, relative links, and the install rendering what it installs.
5. **The MCP server,** once the record commands exist.
6. **The machine store:** slots, pins, the work registry, waits and the record of passes.
7. **Git, the affected set and landings.**
8. **Releases, packages, publishing destinations, upgrades and pre-tests.**
9. **The automation's watcher and taker, and its sync.**
10. **The actions on the program,** and the PowerShell module retired in a breaking release.

Each project takes the release that carries an area when it needs it, as today. The import converts a project's
Markdown records to data in the commit that takes the release that moves the records, and renders them back to
show nothing was lost.

## A wider product

A product is planned beside Dev-Workflows that monitors and manages many projects from one place: their sessions,
checks, CI runs, releases and the decisions waiting on the maintainer. Its design names a workflow engine that plans
checks, coordinates work and judges evidence, which is this engine's job. It chooses C# on .NET 11,
`System.Text.Json` with source generation, `System.CommandLine`, SQLite in WAL mode through `Microsoft.Data.Sqlite`,
xUnit on Microsoft.Testing.Platform, one registrar for each assembly, results that name an error code, and an
architecture test. The engine makes the same choices, so the product takes its assemblies as packages:

- its command line resolves a project's pin as the launcher does, and calls the engine;
- its host reads the machine store and serves the contracts;
- its dashboard renders the same records.

The engine references none of the product's types. The product's monitoring, collector, host and dashboard stay out
of this design.

## Failure cases

| Case | What happens |
| --- | --- |
| A record that doesn't parse, or breaks its schema | The command names the file, the field and what was wrong, and renders nothing |
| A rendered document edited by hand | The documents check names the document, its first differing line and the record to edit |
| Two branches change the same record | Git reports a conflict in that one file. A rendered document re-renders through the merge driver |
| A pin names a release the machine doesn't have | The launcher names the pin and the command that installs it |
| The machine store is busy | A write waits for SQLite's lock up to its timeout, then fails, naming the database |
| A record or contract from a later release | The program refuses it, naming the release that reads it |
| A release on the machine predates the program | It keeps its own files, and the program leaves them until no pin names such a release |

## Examples

A work item's record:

```json
{
  "schemaVersion": 1,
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
| How is it distributed? | Native AOT binaries for each platform, attached to each release, so CI and projects without .NET need no runtime. The install command places the machine's copy. Attaching them is a new publishing destination, for the maintainer to approve |
| How are the records stored? | One JSON file for each record under `records/`. SQLite in the repository is turned down, since git can neither show nor merge a change to it |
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
- **LibGit2Sharp in place of the git command,** a native dependency that lags git's worktrees and partial clones.
- **SQLite for the repository's records,** which git can't diff or merge.

## Related decisions

- [The roadmap shows the open work by its state, and released work leaves it for the changelog, from
  `1.0.0-rc.7`](../decisions.md#the-roadmap-shows-the-open-work-by-its-state-and-released-work-leaves-it-for-the-changelog-from-100-rc7)
- [The work goes faster: speed first, one review for each batch, and lighter
  records](../decisions.md#the-work-goes-faster-speed-first-one-review-for-each-batch-and-lighter-records)
