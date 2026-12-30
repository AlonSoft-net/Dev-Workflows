# Local integration implementation plan

[Proposed design](local-integration-design.md) · [Roadmap](../roadmap.md)

The steps build [the local integration design](local-integration-design.md) in Dev-Workflows, release it, and take it
into each project that follows Dev-Workflows. Each step lands on its own, through the cycle it builds wherever that
cycle exists by then, and each changes the records its change makes false in the same commit.

Each step lands in increments that take minutes, as [Increments](local-integration-design.md#increments) sets out,
and its increments add no steps here. The MVP is steps 1 to 3 with step 6's rules for integration: from their landing,
Dev-Workflows integrates its own changes on the machine, since it follows its working tree's rules. The other steps
follow as increments of their own.

## Steps

### 1. The records the review found out of date

*Planned*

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
- **Verification** — The documents check passes on a snapshot.

### 2. The check map tells the checks the machine can't run from expensive ones

*Planned*

- **Change** — In `modules/AffectedSet.psm1`:
  - A check runs `always`, where `reached`, or in `ci`. A `ci` check is never run on the machine, and
    `Get-AffectedSet` names each one the change reaches.
  - The wide change goes: the `limit` field, the result's `Wide` and `WideBy`, and the rule that leaves a check to the
    integration run.
  - A map that names `integration` or `limit` is refused, naming the field and its migration.
- **Verification** — The module's cases:
  - a `ci` check reached is named and never run;
  - an expensive `reached` check runs at integration;
  - a map naming `integration` or `limit` is refused.
  Each new case is first seen to fail by planting the defect it catches.

### 3. The landing command reads the record of passes

*Planned*

- **Change** — `Complete-Landing` replaces `Complete-IntegrationBranch`, in `modules/Integration.psm1`:
  - It computes the tip's affected set from `dev` in a snapshot detached at the tip, so files the working tree holds
    beyond the commit never widen it.
  - It lands only where a recorded pass covers each check the machine runs. It names each uncovered check and each
    `ci` check the change reaches.
  - It refuses where `dev` moved, naming the commits that moved it.
  - It builds each commit a rebase rewrote where the incoming change reaches a check that `builds`.
  - It fast-forwards `dev` and removes the integration branch it landed. It lands a session's own commit the same way.
  - The landings' notes go, and `Start-IntegrationBranch` keeps the branch on the machine.
- **Verification** — The landing cases, rewritten:
  - a covered tip lands;
  - an uncovered check refuses and names it;
  - a moved `dev` refuses;
  - a rebase that brings in a change a build reads builds the rewritten commits, and one that brings in a document
    builds none;
  - no note is written.

### 4. CI runs every job on every run that checks a commit

*Planned*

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

### 5. The candidate command checks the commit it makes

*Planned*

- **Change** — `commands/New-Candidate.ps1` runs the released tooling's documents check on the project's changelog
  after dating its entry and before the push, and stops with nothing pushed where it fails.
- **Verification** — The candidate command's cases:
  - a dated entry the documents check refuses pushes nothing;
  - a sound one pushes `dev` and `candidate` in one push.

### 6. The rules, the skills and the documents state the cycle

*Planned*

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

### 7. Agents take the parts that repay them

*Planned*

- **Change** — [Agents](../agents.md) and the `dev-workflows-orchestrating` skill take
  [the design's agents' work](local-integration-design.md#agents-work):
  - one session builds a feature by default;
  - an agent takes a part independent of the session's next step, large enough to repay its brief, its reading and
    its hand-back;
  - the session never waits idle on an agent while approved work remains;
  - a feature's parts are reviewed as one batch.
- **Verification** — The documents check passes.

### 8. Dev-Workflows' own gate is measured and sped up where it's slowest

*Planned*

- **Change** —
  - The gate's Build part, 456 to 555 seconds in the study's two runs and the part whose end is the gate's, is
    measured case by case, and its slowest cases are sped up or divided, in the order
    [Verification performance](local-integration-design.md#verification-performance) sets.
  - `Invoke-HeavyRun`'s wait for the machine's room is measured against what held the machine. From December 24 to
    29, 2026, 162 heavy runs across the projects waited 27.8 hours in all for room, a median of 190 seconds each.
    The rule for room changes only where it delays runs that wouldn't have slowed one another.
- **Verification** — Paired runs before and after each change, under the machine's usual load, keep only what helps.
  For the rule for room, the pairs are the same set of concurrent runs, timed from the first start to the last end.

### 9. The release

*Planned*

- **Change** — On the maintainer's word naming the version, the release carries steps 1 to 8. Its candidate is the
  first to run every job under the new rule.
- **Verification** — The candidate's run passes every job, and the release command's checks hold.

### 10. Each project takes the release

*Planned*

- **Change** — The release's notes name the migration, and each project's session takes the release in its own
  commit, as [Taking a release](../requesting.md#taking-a-release) sets out:
  - it writes its first check map, at least one check that runs everything its machine can run;
  - its workflows take the design's triggers and the plan step, and run every job;
  - its own rules align, so no project runs its whole gate on each change where its affected set is narrower;
  - its measured performance items reach it as a request, in the design's order.
- **Verification** — Each project's first landing through `Complete-Landing` passes, and its first nightly run under
  the new workflow runs every job.

### 11. The cycle is measured again

*Planned*

- **Change** — Two weeks after the projects take the release, the study's measurements are run again: by change
  category, the median and the 90th percentile of the time to reproduce a defect, to feedback after an edit, to verify
  a fix locally, and from a change's start to `dev`, and the time of a feature's increment. Also active against
  blocked time, checks repeated, the time from candidate to release, and the defects that escaped each stage, counted
  once each.
- **Verification** — The report compares each figure with this study's, by the same method, and names any that didn't
  improve.

## Open issues

- **A private repository's CI minutes** fall where its integration runs go and rise where its nightly run covers
  every job. Step 10 compares each private project's first month under the new workflow with December 2026's, by
  trigger.
