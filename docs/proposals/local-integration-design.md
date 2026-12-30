# Local integration design

How a change is verified from its first edit to its release: on the developer's machine while it's made and as it
lands, and in CI on the nightly run and on each release's candidate. It carries out
[the decision](../decisions.md#changes-are-verified-locally-through-integration-and-ci-verifies-the-nightly-run-and-each-release)
that approved this direction, as
[approved with its amendments](../decisions.md#the-local-integration-design-and-its-plan-are-approved-with-amendments),
and it's written for whoever builds it and for every session that works by it.
[Its implementation plan](local-integration-implementation-plan.md) lists the steps.

It amends four approved documents, each of which takes its part as the plan builds it, as
[Where each document lives](../records.md#where-each-document-lives) sets out for an amendment:

- [The affected set design](affected-set-design.md): the wide change, a check's `limit` and the `integration` run go;
  a check the machine can't run is a `ci` check; a check that `builds` has its pass recorded as evidence; every
  project has a map.
- [The candidate reach design](candidate-reach-design.md): retired, since every candidate runs every job.
- [The fast and full gates design](fast-and-full-gates-design.md): its table of when each gate runs.
- [The development cycle design](development-cycle-design.md): what the SDK taker's integration run stands for.

## The cycle

A change passes four stages. Only the last two run in CI, and neither blocks development.

| Stage | Where | What runs | What it gates |
| --- | --- | --- | --- |
| Development | The session's working tree | The inner loop: the tests of what changed, on the build on disk, against hosts kept running, and the probe that proves a fix | Nothing |
| Integration | A snapshot of the combined result, on the machine | The combined result's affected set, once, beside the batch's review | `dev` moves to the combined result |
| The nightly run | CI, where `dev` moved | Every job | Nothing: a failure is reported and fixed through the cycle |
| Release | CI, on each candidate revision | Every job, on the candidate's exact commit | `main` moves, with the approvals and the checks a release holds now |

```mermaid
flowchart LR
    edit["Edit"] --> inner["Inner loop:<br/>targeted build and tests"]
    inner --> edit
    inner --> combined["Integration:<br/>the combined result's affected set,<br/>beside the batch's review"]
    combined -->|"passes, and the review is done"| dev(["dev"])
    dev --> nightly["CI: the nightly run,<br/>every job, where dev moved"]
    nightly -.->|"a failure, fixed<br/>through the cycle"| edit
    dev --> candidate["CI: the candidate,<br/>every job, on its exact commit"]
    candidate -.->|"a failure, reproduced<br/>and fixed locally"| edit
    candidate -->|"passes, and the release<br/>approvals hold"| main(["main + tag"])
```

The number of agents that made a change never changes what it verifies. One session's change and five agents' batch
take the same stages, and integration verifies each coherent change or batch once.

## Increments

Work is built in increments that take minutes, each verified and integrated before the next, as
[the decision](../decisions.md#work-is-built-in-increments-that-take-minutes) sets out. An implementation expected
to take hours has its scope reconsidered, and is divided into smaller increments, each verifiable on its own, before
implementation begins.

### A feature

1. Its overall design and intended capabilities are established.
2. Its MVP introduces the essential functionality: the smallest coherent version that delivers functionality a user
   can use. The MVP is functional, maintainable and consistent with the intended design's architecture.
3. The MVP is implemented, verified and integrated first.
4. More functionality follows in increments, each verified and integrated.

Later increments are delivered in the same release, the next or across several, by priority and complexity.

### A fix

A fix addresses the smallest coherent scope that resolves the underlying defect correctly. Where the defect needs
substantial architectural change, the immediate correction is separated from later improvements wherever that's
technically appropriate.

### Time

| Work | Takes |
| --- | --- |
| Feedback after an edit | Seconds |
| An ordinary fix | Minutes |
| A feature's increment | Minutes |
| Substantial functionality | Several small increments, each producing a verifiable result |

- **Work that runs past its expected time** has its cause identified and its decomposition reconsidered, and goes on
  with the smallest meaningful next step.
- **No time target compromises correctness, security, maintainability or test coverage.**
- **In December 2026, feedback after an edit took a median 2 minutes** and a 90th percentile of 7, so
  [Verification performance](#verification-performance) works toward seconds.

### Decomposition without overhead

Decomposition simplifies development. Defining an increment doesn't by itself require a release, a design approval,
an independent review, a planning document or a complete verification cycle: each is needed where the rules ask for
it, as for any change. Dividing a feature into increments adds no agents, reviews, approval requests, records,
commits or verification runs on that account alone:

- **An increment is verifiable on its own and can be integrated:** it builds, its checks pass, and it leaves the
  product working.
- **Several coherent increments may share one integration run.** An increment doesn't by itself bring an affected-set
  run, a landing, a review, a commit or an approval of its own.
- **Development goes on while integration runs,** wherever the next work doesn't depend on its outcome.
- **An increment lands as any change does,** through integration, and joins the next batch's review where it's risky,
  as [Reviews](#reviews) sets out.
- **Increments add no roadmap rows and no plan steps:** a feature keeps its roadmap row, and a plan its steps,
  however many increments build them.

## Development

- **A change is checked while it's made by what can show it wrong soonest:** a targeted build, the tests of what
  changed, the running application and a manual check where the change is one a person sees. These are
  [the inner loop](../verification.md#the-inner-loop)'s rules, unchanged.
- **Neither CI nor a local copy of the whole CI pipeline runs while a change is made.** No gate runs on a commit
  while the change goes on.
- **A fix is proven by the probe** that fails before it and passes after it, as
  [A failure](../verification.md#a-failure) sets out.

### Every commit builds

Each commit holds a whole change and builds on its own. The verification a change already runs establishes it, so no
separate build of each commit runs where that verification covers it:

- **A commit the session makes builds:** it commits once its inner loop has built and tested what the commit holds.
- **The combined result builds,** since its affected set holds the project's build.
- **A commit a rebase rewrote is built again** where the rebase changed its inputs to a check that `builds`. The
  landing command makes every rebase onto `dev`, and onto a batch's integration branch, itself, so it knows each commit
  it rewrote. It builds each such commit in the snapshot, incrementally, and nothing else. A rebase that brings in only
  what no build reads, such as the roadmap's commits, rebuilds nothing.

## Integration

Integration verifies a coherent change or batch once, on the machine, before `dev` moves to it. A coherent change is
one session's change; a batch is the changes several agents, or one session, developed at the same time. Each is
integrated on its own branch, `integration/<name>` for a batch, kept on the machine and never pushed.

1. **The combined result is checked out in a snapshot,** a worktree slot detached at its tip, with its own build
   output.
2. **Its affected set runs once,** computed from the merge base with `dev` to the combined tip, through
   `Invoke-AffectedSet`. It holds every check the machine can run that the combined change reaches, however
   expensive.
3. **The batch's independent review runs beside it,** where the batch holds a risky change, as
   [Reviews](#reviews) sets out.
4. **The manual checks the change reaches run beside it:** the browser walk of the pages it touched.
5. **The landing command moves `dev` to the tip** once recorded passes cover every check of the tip's affected set,
   and the review and the manual checks the change needs are recorded for what the tip holds. It refuses otherwise,
   naming what's uncovered.

The session goes on with the next change while integration runs, since the snapshot holds its own build.

### The affected set at integration

- **It's computed against the combined result, never per change.** A check runs where any change in the batch reaches
  it, on the tip, where every change's effect on it shows.
- **A pass counts where its complete inputs are unchanged:** every path that reaches the check, with the content the
  tip holds, and its configuration, as [the record of passes](affected-set-design.md#the-record-of-passes) sets out.
  An agent's pass on its own branch counts at integration only where no other change in the batch touched anything
  that check reads.
- **A rebase or a further fix recomputes it** against the new combined result. A pass whose inputs the rebase or the
  fix changed runs again; one whose inputs are unchanged still counts. Nothing reruns because a rebase happened, and
  nothing skips because it ran before the rebase.
- **Incomplete dependency information widens it on its own,** as the check map's rules already do:
  - a path no check places reaches every check whole, unless `noCheck` names it;
  - a `select` command reports `whole` for a path it can't place;
  - a version-only change widens to every check where a project file has no lock file.
- **Every project has a check map,** since the landing command reads it. No default stands in for a missing map,
  since a project's gate script can leave out a check the machine runs, and a guessed default would drop it in
  silence.
- **A project's map keeps the selection the project has.** Its own affected-set selection, dependency analysis,
  module-level filtering and incremental builds reach the map through its checks' `select` commands, projects and
  narrowing, and are never replaced by a coarser rule. One check that runs everything the machine can run, reached by
  every path, is a starting point only for a project without reliable selection.
- **A migration is verified:** for the same changes, the map selects at least what the project's own selection did,
  and its runs are timed against the existing ones.

### Build evidence and build output

A check that `builds` gives two things, and the tooling keeps them apart:

- **Evidence:** its pass on its inputs is recorded, as every check's is. The landing reads that pass, so a build that
  passed on the tip's inputs never runs again only to prove it did.
- **Output:** what it built, on disk in the worktree, which the checks after it read. A run runs a check that builds
  wherever a later check has to run, even where its pass is recorded or the change doesn't reach it, since only the
  build establishes that its output is there and current. The build is incremental, so output that's current costs it
  little. Where no later check runs, the recorded pass skips it, and so does a change that doesn't reach it.

| Case | What happens |
| --- | --- |
| The build and the rest of the integration passed on the tip | The landing lands, and runs nothing |
| The build's pass is recorded, its output is missing or out of date, and a later check has to run | The build runs first, then the check |
| The change alters the build's inputs | The build runs, since no pass covers them |
| A rebase alters the build's inputs | The rebased tip's build runs, and so does each rewritten commit's whose build inputs changed |
| A rebase alters none of them | Nothing builds again, since the recorded passes cover the rebased tip |

### Reviews and manual checks at landing

- **The review and the manual checks a change needs are recorded** once they're done: what was reviewed or walked,
  each path at the content it had.
- **The landing reads them.** The session names the kinds a change needs, as the rules set them: an independent
  review for a risky change, and a walk for a change a person sees. The landing lands only where a record of each kind
  covers every path the change holds, at the content the tip holds.
- **A later change to a covered path takes that path out of its record,** so a fix made after a review is reviewed
  again, as the review loop asks, and a page changed after its walk is walked again.

### Checks the machine can't run, and expensive ones

The check map tells the two apart, and only the first is left to CI:

| A check that | Runs | Its map entry |
| --- | --- | --- |
| The machine can run, however long it takes | At integration, wherever the change reaches it | `always` or `reached`, ordered so the cheapest runs first |
| The machine can't run: a platform, an emulator or a service it lacks | In the nightly run and on the candidate | `ci`, with the paths that reach it |

- **The wide change goes,** and with it a check's `limit` and the `integration` run. An expensive check is never left
  out of local integration for its cost.
- **A `ci` check is never run on the machine,** and the affected set names each one the change reaches, so the landing
  says what the nightly run is left to verify.
- **A check the machine can run stays in local integration** wherever the change reaches it, whatever it costs. No
  project decision makes it a `ci` check: any exception to this rule is a change to the approved policy.
- **A failure that shows only in CI keeps verification's rules:** it's explained, its diagnostics are added, and it's
  reproduced locally and deterministically wherever it can be, as [A failure](../verification.md#a-failure) sets
  out.
- **A project whose machine can host a platform runs it locally,** as [Platforms](../verification.md#platforms) asks:
  a Linux container or WSL for a project developed on Windows and deployed on Linux.

### Several agents

- **An agent runs the inner loop and the targeted checks of its items,** on its own branch, in its own worktree slot.
  It runs no affected set of its own, and nothing again after a rebase. Integration runs the combined set once.
- **An agent proves each fix by its probe,** once, as it does today.
- **A failure at integration goes back to the agent whose change reaches the failing check,** as the affected set names
  the changed paths that reached it, reproduced in a probe.
- **The orchestrator integrates:** it lands each agent's finished branch onto the integration branch through the
  landing command, which rebases it and builds what the rebase changed, resolves what the agent didn't, and runs
  integration once every agent's work is on it.

### The landing command

`Complete-Landing` replaces `Complete-IntegrationBranch`. It lands the current branch or a named one on `dev`, or an
agent's branch on its batch's integration branch:

- **It makes the rebase itself,** in a snapshot, where its target moved, so it knows each commit the rebase rewrote. A
  conflict refuses the landing, naming its files.
- **It builds each rewritten commit whose build inputs the rebase changed,** as
  [Every commit builds](#every-commit-builds) sets out, and no other.
- **On `dev`, it runs the tip's affected set** in the snapshot: a check a recorded pass covers skips, and every other
  check runs. It lands only once every check the machine runs is covered, and names each `ci` check the change
  reaches.
- **On `dev`, it reads the records of the review and the manual checks** the change needs, as
  [Reviews and manual checks at landing](#reviews-and-manual-checks-at-landing) sets out.
- **It fast-forwards its target to the tip,** pushing `dev` or moving the local integration branch, and removes an
  agent's or a batch's branch it landed. Where `dev` moved again meanwhile, it refuses, and the landing runs again.
  The local branch follows where nothing local is lost.
- **It reads no CI run and writes no note on `dev`.**

A session's change and a batch both land through it, so the rule that a change's affected set passes before `dev`
moves is held by the tooling rather than by a session's care.

## CI

CI runs on the triggers below alone. A push to `dev`, or to any branch a session uses, runs nothing.

| Trigger | What runs |
| --- | --- |
| The schedule, nightly by default, where `dev` moved to a commit no run settled | Every job: [the nightly run](#the-nightly-run) |
| A push to `candidate` | Every job, on the candidate's exact commit, with the packing and the gate record a release reads |
| A push to a long-term line's branch, `release/X.Y` | Every job, on the exact commit its patch releases |
| A push of the [SDK taker](../../README.md#the-sdk-taker)'s branch, `integration/sdk-<version>` | Every job, since no machine verifies the automation's patch |
| A dispatch, with its reason | Every job |
| An outside contributor's pull request into a public repository | The fast gate, since nobody ran its checks before it |
| A push of a release tag | [The release check](../releases.md#the-release-check) |
| The schedule of a check whose input changes outside the repository | That check alone |

- **No run filters its jobs by reach.** Every run that checks a commit runs every job, so what CI verifies never
  depends on a pattern that may miss a path. `actions/reach` gives way to `actions/schedule-plan`, which decides only
  whether a scheduled run has a commit to check. The new name says what the action now does, and costs a project
  nothing beyond its migration, since the project's workflow changes its triggers and its jobs in the same take.
- **Independent jobs go on after one fails,** so one run shows every defect it can reach, as
  [The full gate in CI](../verification.md#the-full-gate-in-ci) asks now.
- **The SDK taker's branch is the one integration branch CI verifies,** since the automation has no machine. A session
  never pushes an integration branch.

### The nightly run

The nightly run verifies `dev` completely, where it moved, including every check the machine can't run.

- **It runs every job where `dev` moved to a commit no run settled.** A commit a run passed or failed on is settled. A
  run without a verdict, cancelled or lost in the infrastructure, gives its commit one retry, as
  [a schedule](../verification.md#a-schedule-runs-where-its-branch-moved) does now.
- **An unchanged `dev` gets no run.** The plan step ends the run in its first job.
- **It checks `dev`'s tip with the checks `dev` holds.** A schedule runs the default branch's workflow file, so its jobs
  call the checks from `dev`, and a change to a check reaches the nightly run before its release.
- **A failure is reported, investigated and resolved:** the CI watcher reports it, a session reproduces it in a probe
  and fixes it through the cycle, and an issue it files closes with its cause, its fix and the evidence. Unrelated
  work goes on landing meanwhile.
- **Where it passes, it publishes the project's tip build,** where the project makes one.
- **It costs at most one run of every job a day,** and only on a day `dev` moved. In a private repository, where CI
  minutes are billed, that's less than the integration runs it replaces: in December 2026, the runs of a private
  product's integration branches took 2,263 of the 3,231 minutes its CI workflow ran, and its nightly run of every job
  takes about 64 minutes.

Today [a schedule's rules](../verification.md#a-schedule-runs-where-its-branch-moved) filter a scheduled run's jobs
by reach, counted from the newest commit the workflow passed on. Dev-Workflows' own workflow departs from them and runs
every job on a schedule where `dev` moved, and each product's workflow decides in its own way. This design makes it one
rule for every project: every job. A filter would leave a job out on a path its patterns don't name, where the
machine's check map would have widened.

## Release

A release keeps its approvals, its consumers' pre-tests, its integrity checks and its promotion, as
[Releases](../releases.md) and [Requests](../requesting.md#pre-testing-a-candidate) set them out. Only what runs on
the candidate changes.

1. **The maintainer starts the release,** and the candidate command makes `dev`'s selected commit the candidate.
2. **Every job runs on the candidate's exact commit,** and the run collects every independent failure.
3. **Each failure is reproduced in a local probe and fixed through the cycle,** integrated into `dev` as any change.
   CI is never how a fix is developed, debugged or confirmed.
4. **Before the candidate is updated, the risky changes landed since the last review are reviewed,** and their review
   loop closed, as [Reviews](#reviews) sets out.
5. **The candidate command updates the candidate** to `dev`'s selected tip, and every job runs again on it.
6. **The release command releases the candidate** once its run passed, its consumers' pre-tests are answered, and the
   release approvals hold, as it does now.

- **The candidate command checks the commit it makes.** It dates the changelog's entry in a commit of its own on `dev`,
  and runs the released tooling's documents check on the project's changelog before the push, so no commit reaches
  `dev` unchecked. The check reads the project's files as text, so the command still runs none of the project's code.
  A failure stops the command with nothing pushed.
- **A release still needs the gate's run on a push to `candidate`.** `Find-GateRun` reads push runs alone on purpose:
  the release check, the fill check and the release command read the gate's record and the packages that run built
  from the candidate's own commit, which a dispatched run doesn't keep for a release. A dispatched run on `candidate`
  verifies, and the release still waits for the push run.

## Reviews

- **A coherent batch is reviewed once,** rather than after each component, once its work is integrated, beside its
  affected set.
- **An earlier review runs** where later work depends on a design decision the review settles, where the maintainer
  asked for one, or where going on would cause substantial rework a review would avoid.
- **A review's depth follows the change's risk and complexity:** a session's own diff review for every commit, the
  independent reviewer for a batch that holds a risky change, and its own review for a change that deletes data or
  touches security, as [Reviewing a change](../verification.md#reviewing-a-change) sets out.
- **Before a candidate is cut or updated,** the risky changes that landed on `dev` since the last review are reviewed
  together, and their loop closed.

## Agents' work

A feature is built by one session by default, and an agent takes a part of it only where the part repays what an
agent costs. In the largest feature measured, a product's 71 hours from recording its request to its last commit, the
four agents that built parts of it cost at most about 38 minutes in briefs, reading and taking up their results,
against 307 minutes of their work. Its session also waited idle 99 minutes on the feature's agents.

- **An agent takes a part that's independent of the session's next step,** and large enough to repay its brief, its
  reading and its hand-back. A part the next step depends on stays with the session.
- **The session never waits idle on an agent while approved work remains.** It goes on with the feature's next part,
  or with other approved work, and takes up each hand-back when it comes.
- **A feature's parts are reviewed once, as a batch,** as [Reviews](#reviews) sets out. That feature had a review for
  each of its 8 steps, 223 minutes of reviewers' work, and folding them into one or two batch reviews saves an
  estimated 2 to 3 hours of it.
- **A project takes a dependency's release when its work needs it,** as [Decisions and waiting](#decisions-and-waiting)
  sets out. In the same 71 hours, its session spent 7.7 hours of its own work and 328 checks taking two of
  Dev-Workflows' releases and pre-testing one of its candidates, a pre-test Dev-Workflows' own gate has replaced since,
  against 8.6 hours and 268 checks on the feature.

## Decisions and waiting

- **A project's session takes a dependency's release on its own** where it needs that release and the rules allow
  it, as [Taking a release](../requesting.md#taking-a-release) sets out. It never takes a release only because one
  exists.
- **A session goes on with other approved work while a decision waits,** wherever there is some.
- **A session gathers related questions into one ask,** and marks each as blocking implementation or able to wait,
  with its recommendation.
- **Release authorization and design approval stay with the maintainer,** and standing permissions for actions outside
  the machine are a separate decision.

## Verification performance

Each project investigates its own checks in this order, and measures each improvement in comparable runs before and
after it, under the machine's usual load from other projects:

1. Unneeded rebuilds and restores.
2. Tests run on valid build output already on disk.
3. Database and test environment start-up.
4. Infrastructure shared between tests, with each test kept isolated.
5. Independent steps run concurrently, within the room `Invoke-HeavyRun` admits them to.
6. Fewer whole-solution operations, such as a format check of what didn't change.
7. The slowest checks that remain.

An improvement is kept only where the paired runs show it helps, and no check gives up correctness, determinism,
isolation or coverage. Each project's measured items go to it as a request.

## The guarantees

| Rule today | What it guarantees | How it's kept |
| --- | --- | --- |
| Every commit passes the fast gate before it's pushed | Every commit on `dev` passed the quick checks | Every change's affected set passes before `dev` moves, and the landing command holds it; each commit builds |
| A wide change and an agents' batch land on CI's integration run | The combined result passed the full workflow on a clean runner, with the checks the machine can't run | The combined result's affected set runs on the machine, every check the machine can run included; the `ci` checks run in the nightly run and on the candidate |
| Each agent passes its own affected set, and again after a rebase | A failure shows on the agent's branch | The combined set names the change that reached a failing check, and it goes back to that agent |
| A move of `dev`, or a fix, repeats the whole integration run | `dev` moves only to a verified tip | A check either passed on the tip's inputs or its inputs didn't change |
| A batch of fixes takes one broad run in CI | The fixes are checked together before release | Integration checks them together; the candidate runs every job |
| A batch's review runs beside its integration run | A review before landing | The review runs beside the combined set, and the landing waits for it |
| A candidate runs only what its change reaches | Fast candidates | Every job runs on the exact commit released; the longer run is accepted |
| A product runs its whole gate on each change | A full check before each change lands | The affected set of the project's check map, which widens on its own where it can't place a path |

**Given up:** a defect only a `ci` check can show reaches `dev`, and is found by the nightly run within a day rather
than before it lands. The decision accepts this.

## What it changes, measured

The figures come from the 945 changes the projects pushed to `dev` from December 1 to 29, 2026, and the 856 CI runs
from December 1. Each hour of a change's time is counted once, under the one thing the change waited on.

| What | December 2026 | Under this design |
| --- | --- | --- |
| The wait on remote CI of changes landed through an integration branch | 19.1 hours, over 104 changes | None: integration runs on the machine, and the session goes on beside it |
| The wait on the machine's gates | 31.3 hours, over 945 changes | The combined result's affected set, on a snapshot, beside the next change |
| The causes of failure CI's integration runs met first | 67 of 103: 9 a local check could have caught, 30 none could, 28 unknown | The 30 that need CI's platforms or GitHub are found by the nightly run, and 9 of them, faults of CI's own infrastructure, no longer stop a change |
| The product defects among those 30 | 6, about one a week across four projects | Each reaches `dev` and is found by the nightly run within a day |

The 28 causes whose local detectability is unknown are kept apart: none is counted as caught or missed. The other 36
causes were met first in CI's other runs.

Verification is a small share of a change's time. Of the 1,790 hours the 945 changes took from their start to `dev`,
sessions worked 311.0, 67.4 of them with a question to the maintainer open, and waited 62.0 on checks and CI. They
waited 593.6 hours on decisions and 282.3 on other projects, and 453.0 hours went idle, with no question or other
project pending. Those five make 1,701.9 hours. The other 88.1 are 37.5 waiting on agents, 32.1 in compaction, 14.0
of blocked shell time of other kinds, and 4.5 hours in 67 changes the method attributes to nothing.

A whole feature reaches `dev` soon after its request, and its release waits longer. Of 18 features measured from
their request, 14 reached `dev` within 1.5 hours. The other four waited on decisions and other projects, or shared
their session with unrelated work. From `dev` to a release, a change took a median of 24.1 hours and a 90th
percentile of 135.4 hours, since a release waits for the maintainer to start it.

So [Decisions and waiting](#decisions-and-waiting) and [Agents' work](#agents-work) hold most of what the cycle can
gain in time, and this design's verification keeps what the time buys correct.

## Failure cases

- **A pass recorded for the wrong inputs:** the record hashes every input path's git blob id and the configuration, so
  a pass covers only the exact inputs it ran on. A check whose map entry misses an input is a defect in the map, and
  the nightly run's every-job verification is the backstop that finds it.
- **A check map that places a path wrongly:** the same backstop applies, and the map's own tests, where a project's
  `select` command has them, hold its selection and its digests in step.
- **A nightly failure on a commit several landings share:** the failing job names its check, the record of passes names
  the commits that reached it, and the session bisects locally, never through CI.
- **A candidate that fails on a check the machine can run:** it's reproduced locally first, since the machine runs it,
  and the gap between the machine's run and CI's is explained, as [A failure](../verification.md#a-failure) asks.
- **The record of passes lost or cleared:** every check runs again; nothing lands uncovered.

## Turned down

- **CI's integration run kept for changes the machine can't verify:** it keeps remote CI in ordinary integration for
  the changes that need it least to wait.
- **A reach filter kept on the nightly run:** its patterns can miss a path, where the check map widens, and the
  nightly run is now CI's only check of `dev` between releases.
- **A separate build of every intermediate commit on every landing:** the inner loop and the combined set already
  build them, and a rebase that brings in nothing a build reads changes nothing to build.
- **An `expensive` marking that leaves a check to CI:** the machine runs it, so local integration keeps it.
