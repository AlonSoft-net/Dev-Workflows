# Workflow engine implementation plan

[Approved design](workflow-engine-design.md) · [Roadmap](../roadmap.md)

The steps build [the workflow engine design](workflow-engine-design.md) in Dev-Workflows, stage by stage, as
[the decision](../decisions.md#the-workflow-engine-design-is-approved-with-amendments) approved it and
[its revision for `2.0.0`](../decisions.md#the-workflow-engine-designs-revision-for-200-is-approved-with-amendments)
revised it. Each step lands on its own, through the cycle the tooling has by then, and each changes the records its
change makes false in the same commit.

- **Each step lands in increments that take minutes,** as
  [the increments decision](../decisions.md#work-is-built-in-increments-that-take-minutes) sets out, and its
  increments add no steps here. A step's MVP is its first increment a session can use.
- **The engine's work is built under `2.0.0-alpha.1`,** which
  [opened on the maintainer's word](../decisions.md#200-alpha1-opens-before-the-engines-first-change-a-consumer-notices).
- **Steps 1, 2 and 3 go on beside each other** where they technically can, step 3 with a high priority. Steps 4 to 7,
  9, 10 and 11 follow in order. Step 8 goes on beside the independent steps, and its part the install needs comes
  before step 1 distributes a binary for consumption. Step 12 goes on beside every step.
- **Each step replaces its area outright:** the `1.x` PowerShell it replaces is deleted in the step, with its tests
  and its instructions' text, once the replacement gives the coverage required. The step's tests keep the relevant
  scenarios of the `1.x` tests, and paired runs show its benefit.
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
     start, repeated runs, peak memory and the distribution's size, with SQLite's and the MCP SDK's compatibility with
     Native AOT. The figures go into the design.
  4. Dependency management designed again, for the maintainer's approval, as
     [Dependencies](workflow-engine-design.md#dependencies) sets out, and built once approved.
  5. The release's Native AOT binaries and their digests, built on each platform's runner from a locked restore.
  6. The project's configuration's first schema, with the engine's pin, and the take that writes the pin.
  7. The install and the launcher: a binary verified against the pin, installs running concurrently and surviving an
     interruption, a cached binary, a mirror or a local distribution, the platform identified, upgrades, downgrades
     and removal, and the launcher running the pinned release. `--version` through a project's pin is the MVP.
- **Verification** — The solution's tests and its architecture test pass in the gate on each platform. Tests install a
  release's binary through a pin and run it through the launcher, with a digest that differs, two installs at once, an
  interrupted install and a platform the release lacks. The install, a cold start, repeated runs, peak memory and size
  are measured on each platform, and the figures go into the design.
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

### 2. The documents check

*Planned*

- **Change** — The design's stage 2. Its MVP, the first operational one, is the link and anchor check, which
  Dev-Workflows' gate runs through the engine in place of `Test-DocumentLink`, deleted with its tests. The diagram
  checks follow, then the documents standard's rules one at a time, each replacing its part of
  `Test-DocumentStandard`.
- **Verification** — The engine's tests keep the scenarios of the `1.x` cases it replaces. On every project's
  documents, read through git at each project's `dev`, each difference from the `1.x` results is a defect or a change
  the design states. Paired runs measure its time and allocations against the PowerShell's, and the benchmarks record
  them against the budget.

### 3. Measured admission and the machine store

*Planned*

- **Change** — The design's stage 3, in these increments:
  1. The machine store's own schema versions and its rules for engines running together, before its first table, as
     [Engine versions running together](workflow-engine-design.md#engine-versions-running-together) sets out.
  2. Each run of a check recording its demand: its wall time, its processor time and its peak memory, for its
     process tree.
  3. Admission by demand, with reservations held by their processes and recovered when they end, in place of
     `Invoke-HeavyRun`, whose callers call the engine's command. A check never measured asks for the room a `1.x` run
     asks for. This is the MVP.
  4. Interactive and batch runs, with batch runs at below-normal processor priority.
  5. The order of waiting runs, the claim of the run first in line, and backfilling.
  6. The containers a check starts, and shared infrastructure.
  7. Usage read while a run runs, reservations that grow, and the admission report.
- **Verification** — Each rule is tested in memory, with an injected clock, load and process table: two admissions
  racing for the last room, a holder that crashed, a reused process ID, an expensive run first in line while small
  ones arrive, a backfill that would delay it, and a demand that rises. On the machine, paired runs under other
  projects' load measure a documents check's wait and a batch's throughput against `1.x`'s `Invoke-HeavyRun`. A test
  shows admission sees a `1.x` release's runs through the load.

### 4. The records, their rendering and the fragments

*Planned*

- **Change** — The design's stage 4. Its MVP is work items: their schema and identity, the roadmap rendered from them,
  the render check, numbering at landing, and the `item` and `progress` commands. It takes in item 84: the pending
  work on its branch, `roadmap/start-84`, is accounted for, and the branch retires. Decisions, with their status
  derived from supersession, then changes, releases and requests follow, one record kind each. Then the fragments:
  one first, the rule on when the roadmap's status changes, then relative links with the engine rendering absolute
  ones, then each rule stated in more than one document.
- **Verification** — Importing the roadmap and rendering it gives back its text. The render check names a hand edit,
  and a record of another schema is refused. Tests number records for two landings at once, a slug `dev` already
  holds, and a batch, and render after a merge with no merge driver. A test opens a version and finds only `VERSION`
  and the version's first change changed. Paired runs time a records-only landing against `1.x`'s.

### 5. Git, the affected set and landings

*Planned*

- **Change** — The design's stage 5: git through the program, then the affected set, then the landing, each replacing
  its PowerShell command. Then the git hooks, and a worktree for each session.
- **Verification** — The engine's tests keep the scenarios of the `1.x` cases they replace, and paired runs time the
  affected set and a landing against `1.x`'s. A test shows a reserved branch's push refused outside the release
  command, and the release's own verification refusing it without the hooks.

### 6. The MCP server and the agent hooks

*Planned*

- **Change** — The design's stage 6, once step 4's record commands exist: the record commands and the documents check
  as tools, from the same contracts, and the `.mcp.json` the engine renders. Then the session-start hook, and heavy
  commands routed through admission.
- **Verification** — Each tool's answer equals the command's `--json` answer for the same input. The architecture test
  shows the server references the engine's operations and contracts, and holds no rule. An interrupted session's
  worktree and work survive the next session's start.

### 7. The hosts

*Planned*

- **Change** — The design's stage 7: the host interfaces and their capability declarations, with GitHub's adapter and
  the machine's, and each host's workflows generated from the engine's definitions.
- **Verification** — Both adapters pass the contract tests, and a step that needs a capability its host lacks
  refuses, naming it. The documents check holds each generated workflow to its rendering.

### 8. The trust model

*Planned*

This step goes on beside the independent steps.

- **Change** — The trust model's design, covering what [The trust model](workflow-engine-design.md#the-trust-model)
  lists, proposed to the maintainer and written into the design once approved. Its part the install's integrity needs,
  the provenance of a release's binaries, comes before step 1 distributes a binary for consumption.
- **Verification** — The maintainer's approval, in the decision record.

### 9. Releases, attestations, packages and publishing

*Planned*

- **Change** — The design's stage 8, once step 8 is approved: the gate's attestation made on the machine and by a
  host's runner with a protected signing key, kept as a note, and verified beside `1.x`'s release verification on each
  candidate. Packages, publishing destinations and upgrades move to the program.
- **Verification** — On each candidate, both verifications agree. A test of each case `1.x`'s verification refuses
  shows the replacement refuses it too. The replacement takes over only once that's shown, in a change with its own
  review, since it touches security.

### 10. The automation

*Planned*

- **Change** — The design's stage 9: the watcher, the taker and the sync on the host interfaces, with the nightly
  run on the operating system's scheduler as well as the host's.
- **Verification** — The automation's tests keep the scenarios of the `1.x` cases they replace, and a nightly run on
  the machine's scheduler runs every check the machine can run on `dev`'s tip.

### 11. Each project's migration

*Planned*

- **Change** — The design's stage 10: `dev-workflows migrate` converts a project's configuration and records and
  takes its pin, in one commit, and each managed project migrates. The `1.x` installation leaves the machine once no
  project pins it, as [The `1.x` tooling](workflow-engine-design.md#the-1x-tooling) sets out. The migration command is
  removed once every project has migrated.
- **Verification** — Each project's migrated records render back to the documents it had, and its gate passes on the
  migration's commit.

### 12. The cycle is measured

*Planned*

This step goes on beside the others.

- **Change** — At each step's landing and after each release, the time to feedback, the time to integration, the
  waits for resources and whole development cycles are measured, by the method of
  [the local integration plan's step 11](local-integration-implementation-plan.md#11-the-cycle-is-measured-again).
  The engine's own times are kept apart from the cycle's.
- **Verification** — Each report compares its figures with
  [the design's measurements](workflow-engine-design.md#where-the-time-goes), by the same method, and names any that
  didn't improve.

## Open issues

- **A Native AOT publish restores for one platform,** which the engine's lock files don't record, so a locked restore
  refuses it. The release's binaries wait for increment 4's dependency design.
- **A project on a `1.x` release** runs `1.x`'s `Invoke-HeavyRun`, which sees the engine's runs only through the
  machine's load, and holds no reservation. Admission's guarantees hold in full once every project on the machine has
  migrated.
