# Workflow engine implementation plan

[Approved design](workflow-engine-design.md) ·
[Configuration and workflows design](configuration-and-workflows-design.md) · [Roadmap](../roadmap.md)

The steps build [the workflow engine design](workflow-engine-design.md) and [the configuration and workflows
design](configuration-and-workflows-design.md) in MontaFlow's repository, stage by stage, as [the
decision](../decisions.md#the-workflow-engine-design-is-approved-with-amendments) approved the first, [its revision for
`2.0.0`](../decisions.md#the-workflow-engine-designs-revision-for-200-is-approved-with-amendments) revised it, and [the
configurable workflows
decision](../decisions.md#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs)
restructured it, and [the latest
approval](../decisions.md#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments)
approved its dependency management, amended its configuration and set its identity. Each step lands on its own, through
the cycle the tooling has by then, and each changes the records its change makes false in the same commit.

- **Each step lands in increments that take minutes,** as
  [the increments decision](../decisions.md#work-is-built-in-increments-that-take-minutes) sets out, and its
  increments add no steps here.
- **Each substantial capability has an MVP,** as [the design's goals](workflow-engine-design.md#goals) set out. A
  step names its MVP's problem, its smallest useful scenario and how its effect is measured. An increment that lays a
  foundation no user can use yet is an implementation milestone, never the step's MVP.
- **The order follows the operational priorities** [the design's goals](workflow-engine-design.md#goals) list, and
  changes where a technical dependency or a measurement justifies it.
- **The engine's work is built under `2.0.0-alpha.1`,** which
  [opened on the maintainer's word](../decisions.md#200-alpha1-opens-before-the-engines-first-change-a-consumer-notices).
- **Steps 1 to 4 go on beside each other** where they technically can, step 4 with a high priority. Steps 5 to 8, 10,
  11 and 12 follow in order. Step 9 goes on beside the independent steps, and its part the install needs comes before
  step 1 distributes a binary for a project to install. Step 13 goes on beside every step.
- **No step waits on another's investigation** where it doesn't need its result, and neither the trust model nor the
  product's identity holds back independent work.
- **The product's identity, MontaFlow,** moves into the engine in one change of its own, once the language is decided
  and the documents check's and admission's first increments have landed: the assemblies under `AlonSoft.MontaFlow`, the
  command `montaflow`, the configuration `montaflow.yaml`, and the machine's home and environment variables. The
  repository takes the name MontaFlow once the release no longer depends on the `1.0.0` release tooling, which names it,
  on the maintainer's word for the repository's setting. The naming's formal clearance comes before any public
  distribution.
- **Each step replaces its area outright:** the `1.x` PowerShell it replaces is deleted in the step, with its tests
  and its instructions' text, once the replacement gives the coverage required. What MontaFlow's own landing and
  release need goes once a pinned release carries its replacement, as
  [MontaFlow's own transition](workflow-engine-design.md#montaflows-own-transition) sets out. The step's tests
  keep the relevant scenarios of the `1.x` tests, and paired runs show its benefit.
- **Each step moves its area's configuration** to `montaflow.yaml`, and removes the old configuration and the
  code that reads it in the same step.
- **Each step reviews the recorded decisions of its area** as it reaches them, and supersedes each that no longer
  holds.

## Steps

### 1. The foundation and the distribution

*In progress*

- **Change** — The design's stage 1, in these increments:
  1. The solution in `engine/`, with `Contracts`, `Core`, `CommandLine` and the program, the settings every assembly
     shares, `--version` and its `--json` contract, the architecture test that holds the layers, and the check map's
     Engine check, which every file the engine's build reads reaches.
  2. The Engine check on Windows, Linux and macOS in CI.
  3. The measurements the distribution depends on, on Windows, Linux and macOS: the program as a Native AOT binary
     beside its JIT and ReadyToRun builds, for a representative command and for document processing, giving the cold
     start, repeated runs, peak memory and the distribution's size, with SQLite's, the MCP SDK's and the YAML
     libraries' compatibility with Native AOT. The YAML libraries are compared as
     [the YAML implementation](configuration-and-workflows-design.md#the-yaml-implementation) sets out, for the
     maintainer's choice. The figures go into the design.
  4. Dependency management, as [Dependencies](workflow-engine-design.md#dependencies) sets out: a lock file for each
     platform, the engine's dependency manifest, the operations that generate, update, validate and inspect them,
     and protected builds restored into an empty package folder and verified before they compile. A locked restore
     fails for a platform with no lock file. What it takes from
     [the investigations](workflow-engine-design.md#what-the-investigations-show) waits for the maintainer's decisions
     on SQLite linked statically, the plain runtime pack and each platform's toolchain.
  5. The release's Native AOT distribution for each platform, every file with its digest, built on each platform's
     runner as a protected build, and attached to the release with the release workflow and its template changed
     together.
  6. The YAML subset reader, on the library the maintainer chooses, with each value's source location and every
     construct outside the subset refused. The configuration's first schema: `montaflow.yaml` with the project's
     identity and the engine's pin, `configuration.validate`, and the take that writes the pin.
  7. The install and the launcher: the whole distribution verified against the pin before any part of it runs,
     installs and replacements that are atomic, run concurrently and survive an interruption, a cached
     distribution, a mirror or a local distribution, the platform identified, upgrades, downgrades and removal, and
     the launcher running the pinned release. `--version` through a project's pin is the MVP.
- **Verification** — The solution's tests and its architecture test pass in the gate on each platform. Tests install a
  release's binary through a pin and run it through the launcher, with a digest that differs, two installs at once, an
  interrupted install, an install that fails on an upgrade and a platform the release lacks. The reader's tests refuse
  each construct outside the subset, a duplicate key and malformed input, each naming its line and column. The
  install, a cold start, repeated runs, peak memory and size are measured on each platform, and the figures go into
  the design.
- **Landed** — Increment 1: `dev-workflows --version` gives the engine's version, and with `--json` its contract,
  through the command line from `Core`, and a token it doesn't take fails the run. Each assembly's tests run in
  memory, and the program's run it as built. The architecture test reads each project's references from its restore
  and each assembly's from its build. It fails a reference, a package, a shared framework or an assembly the layers
  don't allow, and in the contracts and the engine a namespace or a type it doesn't allow or a use of the machine,
  each shown by a planted one. The build takes exactly the SDK `global.json` pins, and a version change moves no lock
  file. The Engine check builds the solution and runs its tests in about five seconds on the machine from empty build
  output.
- **Landed** — Increment 2: CI runs the Engine check on Linux, Windows and macOS with the SDK `global.json` pins, and
  fails where a restore that evaluates every package afresh moves a lock file.
- **Landed** — Increment 3: the program's Native AOT, ReadyToRun, JIT and self-contained single-file builds were
  measured on each platform's runner, for `--version`, the documents, SQLite, and an MCP session with and without the
  Generic Host, in CI run 53237040052, and the figures are in
  [the design](workflow-engine-design.md#what-the-measurements-show). Native AOT is the distribution, and SQLite, the
  MCP SDK and the YAML libraries compile for it with no warning. The YAML libraries were compared in the same run, with
  their Windows timings from run 53238411217, and
  [the comparison](configuration-and-workflows-design.md#what-the-comparison-shows) waits for the maintainer's choice.

### 2. The documents check

*In progress*

- **MVP** — The problem: the documents check starts PowerShell and takes seconds on every landing. The smallest useful
  scenario: a session runs the link and anchor check on its change and has the answer in under a second. Its effect is
  measured against `Test-DocumentLink` in paired runs.
- **Change** — The design's stage 2, in these increments:
  1. The MVP, the first operational one: `documents.check`, the link and anchor check, defined as an operation with
     its identifier, its contracts and its declared inputs, and run directly as `montaflow documents check`, with
     `--json` its contract, as [The documents check](workflow-engine-design.md#the-documents-check) sets out.
  2. The rest of `Test-DocumentLink`'s cases: links into other repositories through their checkouts, and the rules for
     a project that follows a release.
  3. What the check still reads otherwise than GitHub: a link rooted at `/`, which GitHub reads from the repository's
     root, a percent-encoded ref, and CommonMark's inline links, headings and case.
  4. MontaFlow's gate runs the check in place of `Test-DocumentLink`, which is deleted with its tests.
  5. The check's allocation, by call site, within [the goals'](workflow-engine-design.md#goals) budget.
  6. The diagram checks, then the documents standard's rules one at a time, each replacing its part of
     `Test-DocumentStandard`.
- **Verification** — The engine's tests keep the scenarios of the `1.x` cases it replaces. On every project's
  documents, read through git at each project's `dev`, each difference from the `1.x` results is a defect or a change
  the design states. Paired runs measure it against the PowerShell's: cold, repeated and incremental runs, peak
  memory, processor time, the wait for resources and the elapsed time. The benchmarks record them against the budget.
- **Landed** — Increment 1: `dev-workflows documents check` checks every Markdown document's links and anchors, with
  `--json` its contract, and exits by [the engine's one rule](workflow-engine-design.md#the-front-ends). On MontaFlow's
  own documents, 59 documents and 2,586 links, it gives the same documents, links and problems as `Test-DocumentLink` on
  Linux, macOS on Arm and on x64, and Windows. As a Native AOT binary on each platform's runner, with 3 processors on
  macOS on Arm and 4 on the others, in CI run 53291404188, a warm check took 35.4 ms on Linux, 48.6 ms on macOS on Arm,
  97.3 ms on macOS on x64 and 78.4 ms on Windows, against 3.2 s, 6.6 s, 10.8 s and 5.5 s for `Test-DocumentLink`, at a
  peak of 13 to 20 MiB against 170 to 305 MiB. The benchmark's whole check, git's reads included, took 25.8 to 79.3 ms
  of its 279 ms budget. It allocated 4.4 to 4.7 times its input, and 4.7 to 5.0 times in a process's first run, on those
  runners, and 5.2 times, and 5.45 times in a process's first run, on a machine with 16 processors, where
  [the goals](workflow-engine-design.md#goals) allow four. So the allocation budget doesn't hold yet, and increment 5
  takes it.

### 3. The configuration and the first workflow

*Planned*

- **MVP** — The problem: every project runs one fixed cycle, whatever its needs. The smallest useful scenario: a
  project runs `default.integration` with no configuration, and the plan says what runs and why. Its effect is
  measured as the integration's elapsed time against the `1.x` cycle's.
- **Change** — The design's stage 3, in these increments:
  1. The workflow model and `default.integration`, resolved and planned with no customization, and run on the machine
     with `documents.check` as its step, with each step's state and what each step depends on. This is the MVP, and it
     stands for complete integration verification only once every applicable requirement is built.
  2. The dependency model: declared inputs, and the affected set they give.
  3. Result reuse with its evidence, each reused output confirmed before it's used, once step 4's verification
     results exist.
  4. `configuration.inspect`, `configuration.explain` and `configuration.schema`, with the JSON Schema an editor reads.
  5. A project's customization: `extends`, overrides, list edits, `enabled`, `replace`, `remove`, added steps and
     groups, with `workflow.compare`.
  6. Conditions, and the plan's explanation of each step scheduled, omitted, unresolved or reused, with
     `workflow.explain`.
  7. Execution hooks and outcome hooks, in their order, and resources with the restore they declare.
  8. Policies: the trusted source, the policy's revision recorded with each execution, and the steps a policy requires
     enforced.
  9. Mermaid diagrams of a definition, a plan and an execution.
- **Verification** — Each rule of resolution, inheritance, conditions, hooks and policies is tested in memory,
  including each case of
  [the design's failure cases](configuration-and-workflows-design.md#failure-cases). The same resolved inputs always
  give the same plan and the same diagram. Every configuration example in the documents is one of the tests, and the
  reader accepts it. The dependency model is validated against representative changes, the
  failures the `1.x` check map caught and complete runs, and explains each decision. A direct run of
  `documents.check` and its run as a step give the same result.

### 4. Measured admission and the machine store

*In progress*

- **MVP** — The problem: a heavy run waits for a fixed share of the machine whatever it needs, so a small check waits
  behind a busy machine. The smallest useful scenario: a session's run starts at once where the machine has room for
  its measured demand. Its effect is measured as the wait before a run starts, against `Invoke-HeavyRun`, under other
  projects' load.

- **Change** — The design's stage 4, in these increments:
  1. The machine store's own schema versions and its rules for engines running together, before its first table, as
     [Engine versions running together](workflow-engine-design.md#engine-versions-running-together) sets out.
  2. Each operation's run recording its demand: its wall time, its processor time and its peak memory, for its
     process tree.
  3. Admission by demand, with reservations held by their processes and recovered when they end, in place of
     `Invoke-HeavyRun`, whose callers call the engine's command. An operation never measured asks for the room a `1.x`
     run asks for. This is the MVP.
  4. Interactive and batch runs, with batch runs at below-normal processor priority.
  5. The order of waiting runs, the claim of the run first in line, and backfilling.
  6. The containers an operation starts, shared infrastructure, and the exclusive requirements a project declares.
  7. Usage read while a run runs, reservations that grow, and the admission report.
  8. Verification results and their evidence, which result reuse reads, and each execution's times and waits, which
     the cycle's measurement reads.
- **Verification** — Each rule is tested in memory, with an injected clock, load and process table: two admissions
  racing for the last room, a holder that crashed, a reused process ID, an expensive run first in line while small
  ones arrive, a backfill that would delay it, and a demand that rises. On the machine, paired runs under other
  projects' load measure a documents check's wait and a batch's throughput against `1.x`'s `Invoke-HeavyRun`. A test
  shows admission sees a `1.x` release's runs through the load. A lost result runs its verification again.

### 5. Integration and landing

*Planned*

- **Change** — The design's stage 5: git through the program, then the integration workflow's affected set from the
  operations' declared inputs, replacing the check map, then the landing, replacing `Complete-Landing` once a pinned
  alpha carries it. Then the git hooks, and a worktree for each session.
- **Verification** — The engine's tests keep the scenarios of the `1.x` cases they replace, and paired runs time the
  affected set and a landing against `1.x`'s. A test shows a reserved branch's push refused outside the release
  command, and the release's own verification refusing it without the hooks.

### 6. The records, their rendering and the fragments

*Planned*

- **Change** — The design's stage 6. Its MVP is work items: their schema and identity, the roadmap rendered from them
  with its Stage and Next step columns, the render check, numbering at landing, and the `item` and `progress`
  commands. It takes in item 84: the pending work on its branch, `roadmap/start-84`, is accounted for, and the branch
  retires. Decisions, with their status derived from supersession, then changes, releases and requests follow, one
  record kind each. Then the fragments: one first, the rule on when the roadmap's status changes, then relative links
  with the engine rendering absolute ones, then each rule stated in more than one document.
- **Verification** — Importing the roadmap and rendering it gives back its text. The render check names a hand edit,
  and a record of another schema is refused. Tests number records for two landings at once, a slug `dev` already
  holds, and a batch, and render after a merge with no merge driver. A test opens a version and finds only `VERSION`
  and the version's first change changed. Paired runs time a records-only landing against `1.x`'s.

### 7. The MCP server, the agent hooks and extensions

*Planned*

- **Change** — The design's stage 7, once step 6's record commands exist: the operations as tools, from the same
  contracts, and the `.mcp.json` the engine renders. Then the session-start hook, and heavy commands routed through
  admission. Then extensions: a project's extension run as a process under its declared contract, and the external
  commands a project declares.
- **Verification** — Each tool's answer equals the command's `--json` answer for the same input. The architecture test
  shows the server references the engine's operations and contracts, and holds no rule. An interrupted session's
  worktree and work survive the next session's start. An extension whose contract the engine doesn't implement is
  refused before it runs, and a cancelled one ends.

### 8. The hosts

*Planned*

- **Change** — The design's stage 8: the host interfaces and their capability declarations, with GitHub's adapter and
  the machine's, and each host's workflows generated from the engine's definitions.
- **Verification** — Both adapters pass the contract tests, and a step that needs a capability its host lacks
  refuses, naming it. The documents check holds each generated workflow to its rendering.

### 9. The trust model

*Planned*

This step goes on beside the independent steps.

- **Change** — The trust model's revised proposal, for the final approval of the direction the maintainer approved,
  covering what [The trust model](workflow-engine-design.md#the-trust-model) lists, with a recommendation for each
  choice. It's written into the design once the maintainer approves it. Its part the install's integrity needs is
  built and demonstrated before step 1 distributes any executable artifact for consumption.
- **Verification** — The maintainer's approval, in the decision record.

### 10. Releases, attestations, packages and publishing

*Planned*

- **Change** — The design's stage 9, once step 9 is approved: the release workflow, and the gate's attestation made on
  the machine and by a host's runner with a protected signing key, kept as a note, and verified beside `1.x`'s release
  verification on each candidate. Packages, publishing destinations and upgrades move to the program. The `1.0.0`
  tooling releases the alpha that carries the release workflow, and the next release is the first the engine makes.
- **Verification** — On each candidate, both verifications agree. A test of each case `1.x`'s verification refuses
  shows the replacement refuses it too. The replacement takes over only once that's shown, in a change with its own
  review, since it touches security.

### 11. The automation

*Planned*

- **Change** — The design's stage 10: the watcher, the taker and the sync on the host interfaces, with the nightly
  run on the operating system's scheduler as well as the host's. `dev-workflows.json` goes with its `watcher` section.
- **Verification** — The automation's tests keep the scenarios of the `1.x` cases they replace, and a nightly run on
  the machine's scheduler runs every check the machine can run on `dev`'s tip.

### 12. Each project's migration

*Planned*

- **Change** — The design's stage 11: `montaflow migrate` converts a project's configuration and records and
  takes its pin, in one commit, and each managed project migrates. The `1.x` installation leaves the machine once no
  project pins it, as [The `1.x` tooling](workflow-engine-design.md#the-1x-tooling) sets out. The migration command is
  removed once every project has migrated.
- **Verification** — Each project's migrated records render back to the documents it had, and its gate passes on the
  migration's commit.

### 13. The cycle is measured

*Planned*

This step goes on beside the others.

- **Change** — At each step's landing and after each release, the time to feedback, the time to integration, the
  waits for resources and whole development cycles are measured, by the method of
  [the local integration plan's step 11](local-integration-implementation-plan.md#11-the-cycle-is-measured-again).
  The engine's own times are kept apart from the cycle's. Each operational MVP measures its scenario as it lands. The
  complete scenarios measured are correcting a small defect, building a small feature, changing documentation,
  integrating several related changes, working across several projects at once, and preparing and releasing a
  candidate, each with its execution, waiting, repeated work, approvals and administrative overhead.
- **Verification** — Each report compares its figures with
  [the design's measurements](workflow-engine-design.md#where-the-time-goes), by the same method, and names any that
  didn't improve.

## Open issues

- **The implementation language is compared** with Go and Rust, with Lua, as
  [the decision](../decisions.md#montaflows-implementation-language-is-compared-with-go-and-rust-with-lua-embedded-before-any-migration) sets out.
  [What waits for it](../decisions.md#the-engines-language-specific-work-waits-for-the-language-decision-and-its-first-mvps-go-on):
  step 1's increments 4 to 7, step 3, MontaFlow's name in the engine's code, step 2's increments after the gate runs
  the check, and step 4's after its MVP.
- **A Native AOT publish restores for one platform,** which the engine's lock files don't record, so a locked restore
  refuses it. The release's binaries wait for increment 4, which gives each platform its lock file.
- **The release's package step attaches nothing to an alpha,** and the `1.0.0` release command holds an alpha to no
  release manifest. Increment 5 changes that step, and shows the `1.0.0` command releasing an alpha with its binaries
  attached.
- **The YAML library** waits for the maintainer's choice from increment 3's comparison, and increment 6 for it.
- **SQLite's native library** ships beside the binary until the investigation of a static link decides, and increment
  5's distribution covers whichever files it holds.
- **The trust model's revised proposal** is step 9's, and the install's integrity is built and demonstrated before
  increment 7 distributes any executable artifact for consumption.
- **No release or public distribution is authorized** by the approvals so far.
- **How the documents check's allocation budget is read** waits for the maintainer: whether it judges a process's first
  run, whether git's reads count, and whether the history's documents count as input. The benchmark gives each.
- **A project on a `1.x` release** runs `1.x`'s `Invoke-HeavyRun`, which sees the engine's runs only through the
  machine's load, and holds no reservation. Admission's guarantees hold in full once every project on the machine has
  migrated.
