# Local integration implementation plan

[Approved design](local-integration-design.md) · [Roadmap](../roadmap.md)

The steps build [the local integration design](local-integration-design.md) in Dev-Workflows, release it, and take it
into each project that follows Dev-Workflows. Each step lands on its own, through the cycle it builds wherever that
cycle exists by then, and each changes the records its change makes false in the same commit.

Each step lands in increments that take minutes, as [Increments](local-integration-design.md#increments) sets out,
and its increments add no steps here. The MVP is steps 1 to 3 with step 6's rules for integration: from their landing,
Dev-Workflows integrates its own changes on the machine, since it follows its working tree's rules. The other steps
follow as increments of their own. Step 8's performance work and step 12's study of model effort go on beside the
others, and the release waits for neither.

## Steps

### 1. The records the review found out of date

*Done*

- **Change** — The records say what holds:
  - [A release asks its known consumers what they need before its candidate](../decisions.md#a-release-asks-its-known-consumers-what-they-need-before-its-candidate-and-decides-each-request-before-its-released)
    is marked superseded in part, for Dev-Workflows' own candidates, by
    [Dev-Workflows verifies its own changes](../decisions.md#dev-workflows-verifies-its-own-changes-and-a-candidate-is-released-on-its-own-gate).
  - [An agent runs its checks again where a rebase changed what they read](../decisions.md#an-agent-runs-its-checks-again-where-a-rebase-changed-what-they-read-and-passes-its-computed-affected-set)
    is marked superseded by
    [the local integration decision](../decisions.md#changes-are-verified-locally-through-integration-and-ci-verifies-the-nightly-run-and-each-release),
    since the gate it cites has no `-Since`, and an agent no longer runs its checks again after a rebase.
  - The development cycle states that a producer whose rules verify its own changes, as Dev-Workflows' do, has its
    candidate released without consumers' pre-tests.
  - [Versions](../versions.md#advancing-a-version) opens a version in a commit of its own where the maintainer asks
    for one, beside its advance with the first change that needs it, and adds no approval or commit to ordinary
    development.
- **Verification** — The documents check passes on a snapshot.
- **Landed** — The two entries read superseded by an entry that links them to the maintainer's decisions that
  replaced them, whose own entries were on `dev` before they could link back. The development cycle's
  pre-tests name the producer that releases on its own gate, and Versions opens a version in a commit of its own on
  the maintainer's request. The documents check passed on the change's snapshot.

### 2. The check map tells the checks the machine can't run from expensive ones

*Done*

- **Change** — In `modules/AffectedSet.psm1`:
  - A check runs `always`, where `reached`, or in `ci`. A `ci` check is never run on the machine, and
    `Get-AffectedSet` names each one the change reaches.
  - The wide change goes: the `limit` field, the result's `Wide` and `WideBy`, and the rule that leaves a check to the
    integration run.
  - A map that names `integration` or `limit` is refused, naming the field and its migration.
  - A check that `builds` has its pass recorded as evidence, and runs where a later check in the run has to run, as
    [Build evidence and build output](local-integration-design.md#build-evidence-and-build-output) sets out.
- **Verification** — The module's cases:
  - a `ci` check reached is named and never run;
  - an expensive `reached` check runs at integration;
  - a map naming `integration` or `limit` is refused;
  - a build and its checks that passed are all skipped on the next run;
  - a recorded build runs again where a later check has to run, as where its output went missing;
  - a change to a build's inputs runs the build.

  Each new case is first seen to fail by planting the defect it catches.
- **Landed** — A map names `always`, `reached` or `ci`, and refuses `integration` and `limit`, naming the migration.
  The affected set names each `ci` check the change reaches, and the run leaves it to CI. A build's pass is recorded,
  and the build runs where a check after it runs. The documents this made false moved with it, ahead of step 6:
  [Verification](../verification.md#checks-the-machine-cant-run)'s wide change, the README's two commands, and
  [the affected set's design](affected-set-design.md). Each new case failed on its planted defect, and the module's
  affected-set cases passed.

### 3. The landing command reads the record of passes

*Done*

- **Change** — `Complete-Landing` replaces `Complete-IntegrationBranch`, as
  [the landing command](local-integration-design.md#the-landing-command) sets out:
  - It works in a snapshot detached at the tip, so files a working tree holds beyond the commit never widen the set.
  - It rebases onto its target where the target moved, and builds each rewritten commit whose build inputs changed.
  - On `dev`, it runs the tip's affected set, skipping what recorded passes cover, and reads the records of the
    review and the manual checks the change needs.
  - It fast-forwards its target, removes a branch it landed, and brings the local branch level where nothing local is
    lost.
  - The records of reviews and manual checks are made through a command of their own.
  - The landings' notes go, and `Start-IntegrationBranch` keeps the branch on the machine.
- **Verification** — The landing cases:
  - a tip whose build and checks passed lands and runs nothing;
  - a tip whose build output is missing lands on the build's recorded pass;
  - a change to the build's inputs builds before it lands;
  - a rebase that changes build inputs builds the rebased tip and each rewritten commit whose build inputs changed;
  - a rebase that changes none builds nothing;
  - a missing review or walk refuses, naming the paths, and a change to a reviewed path after its review refuses;
  - an agent's branch lands on its batch's integration branch;
  - no note is written.
- **Landed** — `Complete-Landing` replaces `Complete-IntegrationBranch`, and `Add-ReviewRecord` records a review or a
  walk in the record of passes, each path at its content. A rewritten commit builds where the rebase changed its build
  inputs and no recorded pass covers them, so a rebase onto a tip whose build passed builds nothing. It departs from
  the design in one point the cases found, which both designs now state: a check that builds also runs where the
  change doesn't reach it and a check after it runs, since that check reads its output. Step 6's rules for
  integration moved with it, which completes the MVP: [Agents](../agents.md#landing-several-agents-work)' landing,
  [Verification](../verification.md#integration)'s integration and its tables, Branches, the development cycle,
  Permissions, the project rules, both skills that land work, the README and this project's `CLAUDE.md`. Each new case
  failed on its planted defect, and the module's affected-set and landing cases passed.

### 4. CI runs every job on every run that checks a commit

*Done*

- **Change** —
  - `actions/reach` gives way to `actions/schedule-plan`. The new action decides only whether a scheduled run has a
    commit no run settled, with the retry a run without a verdict gives, and records the commit it checks. The job
    filter, the base and the landings' notes go.
  - Dev-Workflows' own workflows take the triggers [the design's CI](local-integration-design.md#ci) lists:
    - every job on a push to `candidate`, on a schedule where `dev` moved, and on a dispatch;
    - a push to `integration/sdk-**` alone among the integration branches.
- **Verification** — The plan step's cases:
  - an unchanged `dev` runs nothing;
  - a moved `dev` runs every job;
  - a settled commit is skipped;
  - a run without a verdict gets one retry.

  Then one dispatched run of Dev-Workflows' workflow on `dev`, which every job passes.
- **Landed** — `actions/schedule-plan` replaces `actions/reach`, and Dev-Workflows' workflows run every job on every
  run that checks a commit. A run of the workflow on any event but a pull request settles the commit it checked, so a
  nightly run skips a commit its candidate's run passed on. The landings' notes and the functions that read a
  change's reach are gone, and the superseded decisions say so. Each of the plan's cases failed on its planted defect.
  The commit landed on `dev` before the release's candidate was cut, so the nightly run of December 30, 2026, whose
  workflow the released `main` gave, failed in its plan job, finding no `./actions/reach` in its checkout of `dev`,
  until `main` took the release. The dispatched run on `dev` at the candidate's commit passed every job.

### 5. The candidate command checks the commit it makes

*Done*

- **Change** — `commands/New-Candidate.ps1` runs the released tooling's documents check on the project's changelog
  after dating its entry and before the push, and stops with nothing pushed where it fails.
- **Verification** — The candidate command's cases:
  - a dated entry the documents check refuses pushes nothing;
  - a sound one pushes `dev` and `candidate` in one push.
- **Landed** — The command dates the entry, runs the documents check on the clone with none of its hooks, and commits
  only where the check names no problem of the changelog. Where it names one, the command restores the file, so
  nothing is committed or pushed. It also restores the file where the signed commit fails, which the plan didn't
  name: a rerun would otherwise meet an entry already dated. The case signs for real with a key of its own, and
  joins the full tier's release-command group. Each restore and the hooks' exclusion failed the case where planted.

### 6. The rules, the skills and the documents state the cycle

*Done*

- **Change** —
  - [Verification](../verification.md):
    - the gates and the scenario table;
    - the tiers, with integration in place of the integration run;
    - the affected set;
    - reviewing a change;
    - A fix runs in minutes;
    - what CI runs, and when;
    - schedules;
    - the nightly run.
  - [Agents](../agents.md): an agent's part, a feature built in stages, and landing several agents' work.
  - The project rules' Working section and [the development cycle](../development-cycle.md): work built in
    increments that take minutes, a feature's MVP first, a fix's smallest coherent scope, the time each takes, and
    decomposition that adds no overhead.
  - [The development cycle](../development-cycle.md), [Branches](../branches.md), [Commits](../commits.md),
    [Requests](../requesting.md#taking-a-release) and [Reporting](../reporting.md):
    - taking a release when it's needed;
    - going on with other approved work while a decision waits;
    - one ask for related questions, each marked blocking or able to wait.
  - The project rules (`instructions/project.md`), this project's `CLAUDE.md` landing line, and the README's tooling
    and actions.
  - The skills: `dev-workflows-verifying`, `dev-workflows-orchestrating` and `dev-workflows-requesting`.
  - The four approved designs the design amends take their parts. The candidate reach design is marked superseded.
  - The changelog's entry names each breaking change and its migration:
    - `runs: "integration"` becomes `runs: "ci"`;
    - `limit` goes;
    - `Complete-IntegrationBranch` becomes `Complete-Landing`;
    - `actions/reach` becomes `actions/schedule-plan`;
    - a project's workflow runs every job on its triggers.
- **Verification** — The documents check passes, and the skills' and the rules' links name the release being made.
- **Landed** — The rules, the skills and the documents state the cycle in three tiers, where integration verifies each
  coherent change or batch. Every commit builds and a change's tip passes its affected set before `dev` moves, which
  supersedes the fast gate on each commit, and two entries that integrated an agents' batch in CI with it. A batch is
  reviewed once beside its integration, and earlier only where later work depends on it. Work is built in increments,
  a feature's MVP first and a fix's smallest coherent scope, and related questions go in one ask, each marked blocking
  or able to wait. Every project has a check map that keeps its own selection, and the four designs took their parts.
  The changelog's `1.0.0-rc.11` entry holds its lines, each in the commit that made its change.

### 7. Agents take the parts that repay them

*Done*

- **Change** — [Agents](../agents.md) and the `dev-workflows-orchestrating` skill take
  [the design's agents' work](local-integration-design.md#agents-work):
  - one session builds a feature by default;
  - an agent takes a part independent of the session's next step, large enough to repay its brief, its reading and
    its hand-back;
  - the session never waits idle on an agent while approved work remains;
  - a feature's parts are reviewed as one batch.
- **Verification** — The documents check passes.
- **Landed** — One session builds a feature by default, and an agent takes a part independent of the session's next
  step and large enough to repay its brief, its reading and its hand-back. The session goes on with its own part or
  other approved work while agents work, and a feature's parts take one batch review. The decision record holds it.

### 8. Dev-Workflows' own gate is measured and sped up where it's slowest

*Done*

This step goes on beside the others, and the release waits for it only where a change of it is ready.

- **Change** —
  - The gate's Build part, 456 to 555 seconds in the study's two runs and the part whose end is the gate's, is
    measured case by case, and its slowest cases are sped up or divided, in the order
    [Verification performance](local-integration-design.md#verification-performance) sets.
  - `Invoke-HeavyRun`'s wait for the machine's room is measured against what held the machine. From December 24 to
    29, 2026, 162 heavy runs across the projects waited 27.8 hours in all for room, a median of 190 seconds each.
    The rule for room changes only where it delays runs that wouldn't have slowed one another.
- **Verification** — Paired runs before and after each change, under the machine's usual load, keep only what helps.
  For the rule for room, the pairs are the same set of concurrent runs, timed from the first start to the last end.
- **Measured** — The fast gate's cases sum to about 1,474 seconds, about 246 at six shares at once, and paired fast
  gates took 247 to 269 seconds. The gate ends where its total work at the bound does, so no division of a part
  shortens it: Build in three shares and Modules in five took 257 and 435 seconds in the same pairs, beside other
  projects' runs, and weren't kept. In a fast gate, 124 child PowerShells import the module, a median of 1.8 seconds
  each under the gate's load and about 237 seconds of the total, where an import again in the same process takes
  about 0.3, and one in a runspace of its own in that process about 0.15. A third of them are the Build part's runs
  of the gate itself, and the Build part runs as one PowerShell, whose end was the gate's.
- **Landed** —
  - On the maintainer's word, the Build part's cases run the gate, `Invoke-AffectedSet` and each part's list of cases
    in a runspace of their own in the case's process, as [the decision](../decisions.md#the-gates-own-cases-run-the-gate-in-runspaces-and-the-other-parts-cases-keep-their-powershells)
    sets out. Paired fast gates took 206.9 and 202.4 seconds before and 186.9 and 185.7 after, and the Build part
    206.7 and 202.1 before and 160.2 and 158.9 after, so the Modules part's end is now the gate's.
  - A bound of eight shares at once took 186.3 and 187.3 seconds in the same pairs, against 186.9 and 185.7 at six,
    and slowed the documents' check from about 26 seconds to 34 and 38, so the bound stays at six, as
    [the decision](../decisions.md#the-gate-starts-its-shares-in-rounds-across-its-parts-six-at-once) keeps it.
  - The rule for room stays. Two fast gates, the second arriving 30 seconds into the first, were timed from the first
    start to the last end. Where the second started at once, the pairs took 339, 353 and 376 seconds, the 353 a pair
    whose reading found room 30 seconds in. Where `Invoke-HeavyRun` held the second 121 seconds for room, the pair
    took 359, and the first gate ended at 251 seconds rather than at 313 to 349. Each gate that shared the machine
    took 307 to 349 seconds, against about 186 alone, so the runs the rule holds slow one another.

### 9. The release

*Done*

- **Change** — Once steps 1 to 7 and their verification are done, the release proceeds on the maintainer's word
  naming the version, with whatever step 8 has landed by then. Its candidate is the first to run every job under the
  new rule.
- **Verification** — The candidate's run passes every job, and the release command's checks hold.
- **Landed** — `1.0.0-rc.11` was released on December 30, 2026, with steps 1 to 8. Its candidate's run passed every
  job, and each of the release command's checks held.

### 10. Each project takes the release

*Planned*

- **Change** — The release's notes name the migration, and each project's session takes the release in its own
  commit, as [Taking a release](../requesting.md#taking-a-release) sets out:
  - it writes its check map from the selection it has: its own affected-set selection, dependency analysis,
    module-level filtering and incremental builds reach the map through `select` commands, projects and narrowing,
    and one check that runs everything its machine can run stands only where it has no reliable selection;
  - it verifies the migration: for the same changes, the map selects at least what its own selection did, and paired
    runs time the map's against the existing ones;
  - its workflows take the design's triggers and the plan step, and run every job;
  - its own rules align, so no project runs its whole gate on each change where its affected set is narrower;
  - its measured performance items reach it as a request, in the design's order.
- **Verification** — Each project's first landing through `Complete-Landing` passes, and its first nightly run under
  the new workflow runs every job.

### 11. The cycle is measured again

*Planned*

- **Change** — Two weeks after the projects take the release, the study's measurements are run again, with the
  corrections the study found. By change category, the median and the 90th percentile of:
  - the time to reproduce a defect, to feedback after an edit, and to verify a fix locally;
  - the time from a request to its first working implementation, to its first usable MVP, to local verification and
    to `dev`, and the time of each increment, apart from the time to release;
  - active against blocked time, checks repeated, the time from candidate to release, and the defects that escaped
    each stage, counted once each, with the failures whose local detectability is unknown kept apart.
- **Verification** — The report compares each figure with this study's, by the same method, and names any that didn't
  improve.

### 12. Model effort is measured before any default changes

*Planned*

This step goes on beside the others.

- **Change** — Comparable tasks are run in pairs at two effort levels: the same kind of change, on the same project,
  from the same starting commit. Each pair measures the total time to completion, correctness, the review's findings,
  the rework and the verification failures. A default changes only where a lower effort makes the whole development
  cycle faster with none of those worse.
- **Verification** — The report gives each pair's figures, and the spread between runs at the same effort.

## Open issues

- **A private repository's CI minutes** fall where its integration runs go and rise where its nightly run covers
  every job. Step 10 compares each private project's first month under the new workflow with December 2026's, by
  trigger.
