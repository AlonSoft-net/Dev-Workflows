# Workflow engine implementation plan

[Approved design](workflow-engine-design.md) · [Roadmap](../roadmap.md)

The steps build [the workflow engine design](workflow-engine-design.md) in Dev-Workflows, stage by stage, as
[the decision](../decisions.md#the-workflow-engine-design-is-approved-with-amendments) approved it. Each step lands on
its own, through the cycle the tooling has by then, and each changes the records its change makes false in the same
commit.

- **Each step lands in increments that take minutes,** as
  [the increments decision](../decisions.md#work-is-built-in-increments-that-take-minutes) sets out, and its
  increments add no steps here. A step's MVP is its first increment a session can use.
- **The engine lands on `dev` once `1.0.0`'s candidate is cut,** so `1.0.0` carries the current release candidate's
  capabilities alone, as [Stages](../versions.md#stages) requires. A step can be built on its own branch before then.
  The engine's work is built under `2.0.0-alpha.1`, which
  [opened on the maintainer's word](../decisions.md#200-alpha1-opens-before-the-engines-first-change-a-consumer-notices).
- **Steps 1 to 5 come first, in order.** Steps 6 to 8 follow, and step 9 goes on beside steps 1 to 8, since none of
  them depends on it. Step 13 goes on beside every step.
- **Each step shows its benefit in paired runs** before the PowerShell it replaces gives way to a wrapper, and its
  results equal the PowerShell results first.

## Steps

### 1. The foundation and the launcher

*In progress*

- **Change** — The design's stage 1, in these increments:
  1. The solution in `engine/`, with `Contracts`, `Core`, `CommandLine` and the program, the settings every assembly
     shares, `--version` and its `--json` contract, the architecture test that holds the layers, and the check map's
     Engine check, which every file the engine's build reads reaches.
  2. The Engine check on Windows, Linux and macOS in CI.
  3. The install building the program from the release's tag into the release's folder, and reusing a valid build by
     its key. The build trims the whole program and fails on a trimming or AOT warning, since each assembly's analyzers
     see only its own code.
  4. The launcher resolving a project's pin and running that release's program.
- **Verification** — The solution's tests and its architecture test pass in the gate on each platform. A test builds
  the program from a tag and runs it through the launcher. The install, a cold start, a repeated run and the cost added
  to a CI runner are measured against today's import of the modules, and the figures go into this step.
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

- **Change** — The design's stage 2. Its MVP is the link and anchor check, which `Test-DocumentLink` wraps. The
  diagram checks follow, then the documents standard's rules one at a time, each wrapped by `Test-DocumentStandard`
  as it moves.
- **Verification** — The program gives the PowerShell results on the gate's cases and on every project's documents,
  read through git at each project's `dev`. Paired runs measure its time and allocations against the PowerShell's,
  and the benchmarks record them against the budget.

### 3. Measured admission

*Planned*

- **Change** — The design's stage 3, in these increments:
  1. The machine store's schema versions and its rules for engines running together, before its first table, as
     [Engine versions running together](workflow-engine-design.md#engine-versions-running-together) sets out.
  2. Each run of a check recording its demand: its wall time, its processor time and its peak memory, for its
     process tree.
  3. Admission by demand, with reservations and their recovery, which `Invoke-HeavyRun` calls. A check never
     measured asks for the room a run asks for today. This is the MVP.
  4. Interactive and batch runs, with batch runs at below-normal processor priority.
  5. The order of waiting runs, the claim of the run first in line, and backfilling.
  6. The containers a check starts, and shared infrastructure.
  7. Usage read while a run runs, reservations that grow, and the admission report.
- **Verification** — Each rule is tested in memory, with an injected clock, load and process table: two admissions
  racing for the last room, a holder that crashed, a reused process ID, an expensive run first in line while small
  ones arrive, a backfill that would delay it, and a demand that rises. On the machine, paired runs under other
  projects' load measure a documents check's wait and a batch's throughput against today's `Invoke-HeavyRun`. A test
  shows admission sees an earlier release's runs through the load.

### 4. The records and their rendering

*Planned*

- **Change** — The design's stage 4. Its MVP is work items: their schema and identity, the roadmap's import and
  rendering, the render check, numbering at landing, which `Complete-Landing` calls, and the `item` and `progress`
  commands. Decisions, changes, releases and requests follow, one record kind each.
- **Verification** — Importing the roadmap and rendering it gives back its text. The render check names a hand edit.
  Tests number records for two landings at once, a slug `dev` already holds, and a batch, and render after a merge
  with no merge driver. Paired runs time a records-only landing against today's.

### 5. The rule fragments

*Planned*

- **Change** — The design's stage 5. Its MVP is one fragment, the rule on when the roadmap's status changes, included
  in each document that states it. Relative links follow, with the install rendering absolute ones, then each rule
  stated in more than one document.
- **Verification** — The installed copies give today's text but for their links. A test opens a version and finds
  only `VERSION` and the version's first change changed.

### 6. The MCP server

*Planned*

- **Change** — The design's stage 6, once step 4's record commands exist: the record commands and the documents check
  as tools, from the same contracts, and the `.mcp.json` the install writes.
- **Verification** — Each tool's answer equals the command's `--json` answer for the same input. The architecture test
  shows the server references the engine's operations and contracts, and holds no rule.

### 7. Git, the affected set and landings

*Planned*

- **Change** — The design's stage 7: git through the program, then the affected set, then the landing, each wrapped by
  its PowerShell command as it moves.
- **Verification** — The program gives the PowerShell results on the gate's cases, and paired runs time the affected
  set and a landing against today's.

### 8. The hosts

*Planned*

- **Change** — The design's stage 8: the host interfaces and their capability declarations, with GitHub's adapter and
  the machine's.
- **Verification** — Both adapters pass the contract tests, and a step that needs a capability its host lacks
  refuses, naming it.

### 9. The trust model

*Planned*

This step goes on beside steps 1 to 8.

- **Change** — The trust model's design, covering what [The trust model](workflow-engine-design.md#the-trust-model)
  lists, proposed to the maintainer and written into the design once approved.
- **Verification** — The maintainer's approval, in the decision record.

### 10. Releases and attestations

*Planned*

- **Change** — The design's stage 9, once step 9 is approved: the gate's attestation made on the machine and by a host's
  runner with a protected signing key, kept as a note, and verified beside today's release verification on each
  candidate. Packages, publishing destinations, upgrades and pre-tests move to the program.
- **Verification** — On each candidate, both verifications agree. A test of each case today's verification refuses
  shows the replacement refuses it too. The replacement takes over only once that's shown, in a change with its own
  review, since it touches security.

### 11. The automation

*Planned*

- **Change** — The design's stage 10: the watcher, the taker and the sync on the host interfaces, with the nightly
  run on the operating system's scheduler as well as the host's.
- **Verification** — The automation's tests pass, and a nightly run on the machine's scheduler runs every check the
  machine can run on `dev`'s tip.

### 12. The actions on the program

*Planned*

- **Change** — The design's stage 11: each action a thin call to the program, and the PowerShell module retired in a
  breaking release.
- **Verification** — Every project's workflows pass on the release before it, and the breaking release's notes give
  each project's migration.

### 13. The cycle is measured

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

- **The .NET SDK becomes a prerequisite** on every machine and runner that runs the program. Step 1 measures what it
  costs a runner, and the Native AOT distribution, which would remove it, stays a later decision.
- **A project on a release before measured admission** runs the PowerShell `Invoke-HeavyRun`, which sees the
  program's runs only through the machine's load, and holds no reservation. Admission's guarantees hold in full only
  once every project on the machine takes a release that carries it.
