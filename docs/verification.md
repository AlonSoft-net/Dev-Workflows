# Verification

A change is checked as it's made, by the narrowest check that can show it wrong. Before it lands, it's checked whole
and reviewed. A check fails only for a bug or a change. It costs what it must and no more: no check repeats work
another has done, and none is weakened to save time.

- [Determinism](#determinism): what makes a failure mean a bug, and how a failure is reproduced and fixed
- [The gates](#the-gates) and [the tiers](#the-tiers): what runs, when, and within what budget
- [Reviewing a change](#reviewing-a-change): who reads a change before it lands, by its risk
- [A check made by hand becomes a tool](#a-check-made-by-hand-becomes-a-tool): where a deterministic check a session
  repeats goes
- [A fix runs in minutes](#a-fix-runs-in-minutes): the loop a fix takes, from its probe to the batch's broad run
- [What CI runs, and when](#what-ci-runs-and-when): when CI runs each gate, each workflow's jobs, its schedule, its
  concurrency and its minutes
- [Platforms](#platforms), [resources](#resources) and [the machine](#the-machine-before-a-gate): what a run depends
  on beyond the code
- [The browser walk](#the-browser-walk): what a change to a page adds to its checks
- [Watching CI](#watching-ci) and [the nightly run](#the-nightly-run): how a failure that no session ran into is
  found
- [Keeping the checks fast](#keeping-the-checks-fast)
- [Measuring a change made for speed or memory](#measuring-a-change-made-for-speed-or-memory): paired runs against the
  commit before it

## Determinism

A check fails only for a bug or a change. A check that fails for anything else is itself a bug, and is fixed like one.
Anything else includes the machine's load, its clock, its language and what an earlier run left behind.

- **A test waits on order, never on the clock.** It waits on the completion it controls: an event, a signal or a
  state it reads.
- **A race is forced, never sampled.** A test of a race holds one side until the other has run. Every run then takes
  the interleaving it tests, rather than repeating in the hope of meeting it.
- **A deadline only guards a stall.** It ends a run that stopped making progress, and it's set well past the slowest
  run that finishes. It never decides whether something was fast enough.
- **A failure says what was lost:** what was expected, what was found, and where, so it can be read without running
  it again.
- **A test leaves nothing behind.** The files, processes, containers, databases and connections it creates end with
  it, whether it passes or fails.
- **A test pins what it reads from the machine:** the culture, the time zone, the clock, line endings and paths, so
  it runs the same on every machine and platform.
- **A flaky check is a bug,** in the test or in the code, never noise. A retry or a widened timeout hides the
  failure rather than removing it. The one exception is
  [the .NET runtime's bare stack overflow](#the-net-runtimes-bare-stack-overflow), which no change to a project
  removes.

### A failure

- **A failure is reproduced before it's fixed,** in a small probe that shows it: the one test, a loop or a timed
  run, on a quiet machine. The failure is never studied by rerunning a whole suite on a loaded machine, where each
  run says something different.
- **A fix is proven by the failure it removes:** the probe fails before the fix and passes after it. A fix for a
  failure under load is proven by repeating the test while something else loads the machine.
- **A file a probe swaps or puts back takes the current time.** An incremental build, as MSBuild's, compiles an input
  only where it's newer than its outputs, so a file copied in with its source's older time leaves the run on the
  earlier build's code, passing or failing for the wrong code. A tool that finds changed files by their time and builds
  incrementally gives a changed file dated before its last build the current time first.
- **A change to a check proves the check still fails where it must:** the failure it exists to catch is planted,
  and the check is seen to catch it.
- **A failure that shows only in CI is explained:** why the machine can't reproduce it, the diagnostics added so the
  next run shows its cause, and a deterministic reproduction wherever one can be made. An intermittent failure that
  can't be reproduced stays open, whatever later runs show.

### The .NET runtime's bare stack overflow

The .NET runtime that PowerShell runs on crashes now and then on CI's Linux hosts. The process prints a bare
`Stack overflow.`, with no frames after it, and exits with code 134. Its cause isn't traced. The open issues
[dotnet/runtime#138394](https://github.com/dotnet/runtime/issues/138394) and
[dotnet/runtime#139803](https://github.com/dotnet/runtime/issues/139803) show the runtime's alternate signal stack, at
16 KB, too small on x64 hosts with AVX-512, though the crashes they describe differ: a SIGSEGV with exit code 139, and
the runtime's crash reporter failing.

- **It's known by its message:** a line that is, or ends with, `Stack overflow.`, with no frame after it, in the
  check's own output or in a child process's output that a problem quotes. An overflow in managed code prints the
  frames it repeated after that line. An overflow in a project's own native code prints the bare line too, and a
  deterministic one meets it again on its second run.
- **A check that fails beside that message alone runs once more, and its second run decides.** It runs again only
  where every problem its first run found shows the message, and a case that failed before a crash is one of them, so
  a failure of another kind fails at once. Dev-Workflows' gate does this for each share of its cases: it writes the
  share's first run's output, names the share it ran once more with the lines that showed the crash, and then writes
  its second run's output. In GitHub Actions, it also warns of the share in the run's summary.
- **A check the gate's shares don't hold runs once more by hand,** through a dispatch, as
  [Repetition is by hand](#repetition-is-by-hand) sets out: the documents' check, which runs in the gate's own
  PowerShell, another job's step, or a project's own checks.
- **The rerun goes once the crash is traced and its .NET fix is taken,** as Dev-Workflows' roadmap records.

## The gates

A project has two gates, and states each in its own documentation with what it runs.

- **The fast gate** builds what the unit and component suites need once, and runs them on that build. It also runs
  the project's other quick checks, such as its script tests, and returns in minutes. In CI, it runs on an outside
  contributor's pull request, as [When CI runs each gate](#when-ci-runs-each-gate) sets out.
- **Every commit builds, and every change passes its affected set before `dev` moves to it.** Each commit builds
  on its own and holds a whole change, as [Commits](commits.md#what-a-commit-holds) asks: its session commits it once
  its [inner loop](#the-inner-loop) has built and tested what it holds. [Integration](#integration) then runs the
  [affected set](#the-affected-set) of the change's tip, where a check's pass on an earlier commit counts, under the
  same configuration, where no file changed since then reaches that check. A map of what each check reads decides
  what a change reaches, never a guess, and a file the map doesn't name reaches every check.
- **The full gate** runs every check the project has: packaging, integration, and every browser, runtime and
  platform the machine can host, naming each one it can't.

What each way of working verifies:

| Development scenario | Required verification |
| --- | --- |
| Working alone | The inner loop while the change is made, and the [affected set](#the-affected-set) of its tip before `dev` moves: [integration](#integration) |
| An agent working on its own branch | The inner loop and the targeted checks of its items |
| An agent's branch landing on the integration branch | A build of each commit whose build inputs the landing's rebase changed |
| The integration branch | The combined result's affected set on the machine, before `dev` moves: [integration](#integration) |
| The [SDK taker](../README.md#the-sdk-taker)'s patch | The full gate on its own integration branch, in CI |
| `dev` advancing from an integration branch | The combined result's affected set, passed on the exact commit `dev` moves to |

Integration verifies a change's tip, and no run checks each commit before the tip on its own. Each of those commits
still builds on its own and holds a whole change, as [Commits](commits.md#what-a-commit-holds) asks: its session built
it, and the landing builds each commit its rebase rewrote where the rebase changed what a build reads.

## The tiers

A change is checked in three tiers, each with a budget.

| Tier | When | Budget | What runs |
| --- | --- | --- | --- |
| [The inner loop](#the-inner-loop) | While a change is made | Seconds | The checks of what changed, filtered, against hosts already running |
| [Integration](#integration) | Each coherent change or batch, before `dev` moves to it | The length of its checks, on the machine | The combined result's [affected set](#the-affected-set): every check the machine can run that the change reaches, computed rather than guessed, on a snapshot while work goes on |
| [The full gate in CI](#the-full-gate-in-ci) | In CI, on the triggers [When CI runs each gate](#when-ci-runs-each-gate) lists for it | CI's, sharded across runners | Everything, on every platform |

One session's change and several agents' batch take the same tiers, since the number of agents that made a change
never changes what it verifies. Each lands on `dev` through integration, once its affected set passes and the
[review](#reviewing-a-change) it needs is done. Several agents' work lands as
[Landing several agents' work](agents.md#landing-several-agents-work) sets out.

A tier that outgrows its budget is sped up, the longest step first, and never by leaving a check out, as
[keeping the checks fast](#keeping-the-checks-fast) sets out.

### The inner loop

While a change is made, it's checked in seconds, by the narrowest check that can show it wrong.

- **The narrowest check first.** A change is checked first by the tests of the code it changes, run alone, on the
  build already on disk. A suite that shows it wrong is run again alone, never the gate around it.
- **A check that needs a host runs against a warm one.** The host, a server, a browser or a database, is kept running
  between runs, and restarts when what it runs has changed. A run's time then goes to its checks rather than to
  starting what they need.
- **One configuration while iterating.** A check that runs in several runtimes, browsers or platforms runs in one of
  them while the change is made. It runs in all of them once the change is otherwise done.
- **A new test helper is proved on one case** before a suite runs on it, since a helper's mistake fails every case
  that uses it.
- **A filtered run builds what its checks read, once.** A run narrowed to some checks builds once, and packs and
  publishes only what those checks read as packed or published files. Its hosts start from that build, rather than
  from a publish of every host before the first check. It publishes into the output the last run left, unless a
  selected check counts what that output holds. An unfiltered run builds everything afresh.
- **A build outside CI stamps nothing that changes with each commit,** such as .NET's source revision in every
  assembly, so a commit that changes nothing a project compiles leaves its build up to date. CI's builds stamp the
  commit, where the stamp is read.

### The affected set

Before a change lands on `dev`, the checks of everything it reaches pass, in minutes.

- **What a change reaches is computed, never guessed:** the parts it changed and everything that depends on them,
  shared foundations included. Where what it reaches can't be determined reliably, the set widens until it can be
  trusted. A change to what everything rests on, such as the build, the hosts or code every part shares, reaches
  everything. Its affected set is the full gate.
- **It runs on a snapshot,** a worktree or an export of the commit with its own build output, and never on the tree
  being edited, so the next change is made while it runs.
- **Its checks run in stages, the cheapest first, and stop at the first failure.** The failure is fixed, the fix
  passes that stage, and the stages go on from there.
- **The set runs whole,** integration tests included, never a list of checks chosen in its place. A constraint, such
  as disk, time or the machine's load, is reported, never answered by narrowing a check.
- **A change split into commits runs its wider checks once, on its final state.** These are the browser checks for
  what it touches, the format check, and the full gate where its reach calls for it. Each of its commits builds on its
  own, as [The gates](#the-gates) sets out.
- **Every project has a check map, computes its affected set with `Get-AffectedSet` and runs it with
  `Invoke-AffectedSet`.** The map, `.config/checks.json`, names each check, the command that runs it and what reaches
  it, as [the affected set's design](proposals/affected-set-design.md) sets out. `Invoke-AffectedSet` skips a check
  whose inputs match a pass recorded on the machine. The landing reads the map, and no default stands in for a
  missing one: a project's gate can leave out a check the machine runs, and a default would drop it in silence.
- **A project's map keeps the selection the project has:** its own dependency analysis, module-level filtering and
  incremental builds reach the map through its checks' `select` commands, projects and narrowing, never through a
  coarser rule. One check that runs everything the machine can run, reached by every path, is a starting point only
  for a project without reliable selection.

#### Checks the machine can't run

A check the machine can run stays in the affected set wherever the change reaches it, however long it takes. Only a
check the machine can't run is left to CI: one on a platform the machine lacks, or one that needs an emulator or a
service it doesn't have.

- **The check map names it as a check that runs in `ci`,** with the paths that reach it. `Get-AffectedSet` names each
  such check the change reaches, and `Invoke-AffectedSet` never runs it, so the nightly run and the candidate verify
  it.
- **No project decision makes a check the machine can run a `ci` check,** whatever it costs. An exception to this
  rule is a change to the approved policy.
- **A failure that shows only in CI keeps the rules of [a failure](#a-failure):** it's explained, its diagnostics are
  added, and it's reproduced locally and deterministically wherever it can be.

### Integration

Integration verifies a coherent change or batch once, on the machine, before `dev` moves to it. A coherent change is
one session's change, and a batch is the changes several agents, or one session, developed at the same time. Several
agents' batch lands from an integration branch once every agent's branch is on it.

- **Where it runs:** in the landing's snapshot, a worktree slot detached at the combined tip with its own build
  output, through the tooling's `Complete-Landing`. The set runs from the merge base with `dev`, and holds every check
  the machine can run that any change in the batch reaches, however long it takes. The session goes on with the next
  change while it runs.
- **What it checks:** the interactions between the changes, since each check runs on the tip, where every change's
  effect on it shows. A pass recorded on an agent's branch counts only where no other change in the batch touched what
  that check reads.
- **When `dev` moves:** once a pass covers every check of the tip's set, and the review and the walk the batch needs
  are recorded for what the tip holds, by fast-forward to that exact commit, as
  [Agents](agents.md#landing-several-agents-work) sets out. Where `dev` moved meanwhile, the landing rebases the branch
  onto it, builds each rewritten commit whose build inputs changed, and runs the rebased tip's set, where a pass whose
  inputs the rebase left unchanged still counts.
- **What it leaves to CI:** each check the machine can't run, which the landing names, for the nightly run and the
  candidate to verify, as [Checks the machine can't run](#checks-the-machine-cant-run) sets out.
- **When it fails:** the failure goes back to the session or the agent whose change reaches the failing check, as
  the set names the changed paths that reached it, reproduced in a [probe](#a-failure), and is never studied by
  running the set again.

### The full gate in CI

The full gate runs everything, on every platform, in CI, sharded across runners so it takes as long as its longest
shard. It runs on the triggers [When CI runs each gate](#when-ci-runs-each-gate) lists for it.

- **It verifies what integration landed:** the nightly run checks `dev` where it moved, and each candidate runs it on
  its exact commit. A failure it finds is reproduced in a local probe and fixed through the cycle, so CI is never how
  a fix is developed, debugged or confirmed.
- **Independent checks run apart:** each goes on after another fails, and a check whose prerequisite failed is
  skipped, so one run shows every defect it can reach.
- **A run's budget holds its time:** a check that nears its time limit warns, so a slow runner shows before the limit
  fails the run.

## Reviewing a change

A change is reviewed before it lands, once its checks pass, and its risk decides who reads it.

- **The session reviews its own diff before each commit,** as a reader would. It checks that:
  - the change does what its task asked, and nothing beside it;
  - each fix has the probe that fails before it and passes after it;
  - its tests keep the rules of [Determinism](#determinism);
  - its names keep the project's naming rules;
  - it carries the documents and the changelog line it makes false.
- **Risky changes get one independent review for each coherent batch,** rather than one for each change or each of
  its components. A risky change is one that adds a feature, changes a public contract, touches security, migrates
  data, or changes how an area is built.
  - A batch is reviewed once its work is integrated, beside its affected set, and lands once both pass.
  - A risky change that lands on `dev` on its own joins the next batch: the changes landed since the last review are
    reviewed together before a candidate is cut or updated.
  - A change that deletes data or touches security gets its own review before it lands.
  - An earlier review runs where later work depends on a design decision the review settles, where the maintainer
    asked for one, or where going on would cause substantial rework a review would avoid.
- **The independent reviewer is an agent that never gets the session's reasoning or the conclusion it expects,** so
  its reading isn't anchored on the session's. It works in the reviewer's role, under the restrictions
  [The independent reviewer](agents.md#the-independent-reviewer) sets out, and only the primary session starts it. It
  gets:
  - the change's diff;
  - its task, as the maintainer approved it, and the intended behavior;
  - the project's rules, and the requirements and contracts the change keeps;
  - the documents the change touches;
  - the decisions recorded for the area;
  - the review's boundaries, and for a security review the security boundaries and the behavior expected at them.
- **Each reader weighs what the change costs to keep against what it saves.** Complexity must justify its ongoing
  cost, wherever that cost is incurred, with correctness, quality and reliability kept. For a change to Dev-Workflows
  itself, [the guiding principle](../README.md#the-guiding-principle) names whose work it weighs. The reader weighs:
  - the work it removes, simplifies or automates;
  - the work it adds, and for whom;
  - how that work grows as the project does;
  - whether less complexity reaches the same outcome.
- **The review runs as a loop, to its end,** before what it reviews lands, or before a candidate is cut or updated
  for changes already on `dev`, as [The review loop](#the-review-loop) sets out.
- **Several agents' work is reviewed once, on the integration branch.** Each agent reviews its own diff before each
  commit. The primary session starts the independent reviewer on the integration branch while its affected set runs,
  and on an agent's branch for an item that deletes data or touches security, as
  [Landing several agents' work](agents.md#landing-several-agents-work) sets out.
- **A change no session makes gets a check of its own where it lands:**
  - An outside contributor's pull request gets the independent review a risky change gets, and lands only on the
    maintainer's word.
  - The [SDK taker](../README.md#the-sdk-taker)'s automated patch lands on its integration run alone. The patch moves
    only the pinned SDK to a newer patch of its feature band and the lock files its restore moved.
  - Any other change, automated or not, is reviewed by its risk.
- **The task's report names the review:** who reviewed the change, what they found, and what was done about each
  finding, as [When a task ends](reporting.md#when-a-task-ends) sets out.
- **The maintainer reviews any change's code whenever they choose.** Before a release's candidate is cut, the
  maintainer reads what the release carries: its changelog entry and the changes behind it.

### The review loop

1. The primary session, or the delegated agent that made the change, reviews its own diff before each commit.
2. The primary session briefs the independent reviewer, which reports its findings.
3. The primary session weighs each finding on its evidence, and accepts it, accepts part of it or dismisses it. A
   dismissal gives its technical reason and evidence. A partial acceptance says which part holds.
4. The primary session fixes an accepted finding in work it built directly, unless delegating brings a material
   benefit, and a delegated agent fixes the rest. Either tests the fix. Where a finding needs an architectural
   decision, the primary session takes it, within the maintainer's approval rules.
5. The independent reviewer verifies each fix. The reviewer that made the finding is continued for it where it's still
   available, since it already holds the finding, and a fresh one gets the finding otherwise.
6. A disagreement that code, documents, reproduction or a check can't settle goes to the maintainer, who decides it.
   An answer a later session must keep goes into the decision record, as
   [Records](records.md#what-outlives-a-session) sets out.

- **Either side may be wrong.** The reviewer may challenge a fix or a dismissal, and neither side holds to a
  conclusion because it reached it first.
- **A finding counts as fixed only once verified.** The work is complete once every accepted finding is fixed and
  verified, and every disagreement settled.
- **Each finding gives what a fix needs,** without repeating the investigation: the issue, its severity and impact,
  the files and locations, the conditions it occurs under, the evidence and reproduction steps, the expected behavior,
  what a correct solution must guarantee, and the verification it needs.
- **A fix's verification gets** the original finding, its reproduction steps, the expected behavior and the change.
- **Evidence a public record mustn't hold,** such as a vulnerability's, is kept as the project's security policy says.

## A check made by hand becomes a tool

A check a session repeats by hand, whose answer is the same for every reader, is proposed as a tool. Every project
then runs it the same way, on the machine and in CI.

- **A check of this kind reads the change and answers pass or fail,** naming where it failed, such as whether a
  document's diagram parses. A check that needs judgment, such as whether that diagram reads well, stays in review.
- **The tool goes where the check applies.** Where only one project needs it, it goes in that project's own scripts.
  Where every project would run it, it goes in the shared tooling, through a [request](requesting.md#filing-a-request)
  to Dev-Workflows.
- **The session proposes the tool to the maintainer,** since a new tool adds scope. The proposal names the check, what
  it catches and what it costs. Once it's approved, the session builds it as any feature: its tests and its changelog
  line, and, in the shared tooling, a consumer's pre-test before its release.
- **The tool runs in the gate the check belongs to,** from the same code on the machine and in CI. It costs nothing in
  a project that holds nothing for it to check.

## A fix runs in minutes

A fix takes minutes, held to the same standard. In the words that set the rule:

> The process is meant to be much faster while keeping the same standard.

A fix addresses the smallest coherent scope that resolves the underlying defect correctly. Where the defect needs
substantial architectural change, the immediate correction comes apart from later improvements wherever that's
technically appropriate.

What proves a fix is the probe that shows the bug, failing before the fix and passing after it. What's cut is the
broad repetition around it.

1. **A branch for the one fix.**
2. **The smallest program that shows the bug,** run in whatever context reproduces it: a probe page, a script or a
   small console app, seconds a run.
3. **The fix, proven by that probe:** it fails before the fix and passes after it.
4. **Only the tests and checks the change reaches:** its [affected set](#the-affected-set), worked out rather than
   guessed, in one runtime while iterating and in the others it reaches once.
5. **One integration for a batch of fixes,** its combined affected set on the machine, and never one for each fix.
6. **A time budget in each brief,** such as 30 minutes for a typical fix. A fix that goes over it is reported with
   why, and never answered by widening the run.
7. **A failure CI finds is reproduced in a local probe within minutes,** never rediscovered by another full run. CI
   is never how a fix is developed, debugged or confirmed.

**A batch of fixes is proven in two builds,** rather than two for each fix:

1. The batch's fixes and their tests are written first.
2. One build, and one run of every new test through one filter, in which each passes.
3. The same tests run against the commit before the batch, in a snapshot worktree, one build more, in which each
   fails for its finding's reason.

A single test is isolated only where the batch shows something unexpected, and each fix is still committed on its
own.

The loop changes how fast a fix moves, never what proves it: a fix is proven by the failure it removes, and a flaky
check is still a bug, as [Determinism](#determinism) sets out.

## What CI runs, and when

CI runs each gate on the triggers [When CI runs each gate](#when-ci-runs-each-gate) lists, and nothing else starts
it, because:

- on a private repository, even a small job costs minutes on every push;
- the gate a change ran before its push is that change's check.

### When CI runs each gate

| Trigger | Verification |
| --- | --- |
| A push of the [SDK taker](../README.md#the-sdk-taker)'s branch, `integration/sdk-<version>` | The full gate, sharded, on which the taker lands its patch, since no machine verifies the automation's patch |
| A push to `candidate` | The full gate, on the candidate's exact commit, with the packing and the gate record a release reads |
| A push to a [long-term line's branch](branches.md#long-term-lines), `release/X.Y` | The full gate, which the line's patch requires on the exact commit it releases |
| The schedule, nightly unless the project sets another period, where `dev` moved to a commit no run settled | The full gate, under [the schedule's rules](#a-schedule-runs-where-its-branch-moved): [the nightly run](#the-nightly-run) |
| A dispatch by hand | What it's dispatched for, such as the full gate at the end of a phase of work, with [its reason](#a-dispatched-run-states-its-reason) |
| A pull request from an outside contributor into a public repository | The fast gate, since nobody ran its gate before it |
| A push of a release tag | [The release check](releases.md#the-release-check) |
| The schedule of a check whose input changes outside the repository | That check alone, as a light job of its own, whatever the commit, as [a schedule](#a-schedule-runs-where-its-branch-moved) sets out |

- **A push to `dev` or to a fix or feature branch runs nothing in CI.** The change's [integration](#integration),
  the [affected set](#the-affected-set) of its tip on the machine before `dev` moves, is its check, for one session's
  change and several agents' batch alike.
- **A pull request from the project's own branches runs nothing.**
- **A quiet CI is still watched:** the [CI watcher](#watching-ci) reports a scheduled workflow that's overdue, so a
  schedule that stopped is found.

### Every run that checks a commit runs every job

The trigger decides whether a run starts, and a run that checks a commit runs every job, so what CI verifies never
depends on a pattern that may miss a path. A scheduled run checks nothing where its commit is settled, as
[A schedule runs where its branch moved](#a-schedule-runs-where-its-branch-moved) sets out.

- **A run that checks nothing still gives the workflow's status.** A workflow a path filter skips reports no status. A
  check a ruleset requires then waits for it forever, and the release command finds no gate run on the candidate. A
  job its condition skips counts as passed instead. So the workflow runs in three parts:
  1. A first job decides whether the run checks its commit.
  2. Each job runs where the run checks it.
  3. A last job gives the workflow's one status: every job that ran passed.
- **The jobs that build what a release publishes run on every push to `candidate`:** the packing of its packages and
  the gate record. The release publishes packages built from the candidate's own commit, and refuses a run that holds
  none.
- **Dev-Workflows' [`actions/schedule-plan`](../README.md#the-checks) decides it,** in the first job, so it holds for
  every project that calls the action.

### A schedule runs where its branch moved

A scheduled run checks its branch's commit only where no run of the workflow settled it. It then runs every job, and
otherwise none, so a run without a change costs only the job that finds it.

- **Each project sets its period,** nightly by default, in its workflow's schedule and in the watcher's schedules of its
  [`dev-workflows.json`](../README.md#a-projects-dev-workflowsjson), which the [CI watcher](../README.md#the-ci-watcher)
  reads. A shorter period, such as six hours, suits a project where an earlier warning is worth the minutes.
- **A shorter period warns earlier only as far as GitHub fires the schedule on time.** GitHub's load decides that: a
  scheduled run can start hours late, or not at all.
- **Each scheduled run bills at least a minute,** even where its branch didn't move: about 30 minutes a month nightly,
  and about 120 every six hours.
- **A commit is checked once.** A run of the workflow settled a commit where it passed or failed on it, on any event
  but a pull request, whose run checks a merge, and a scheduled run that skipped it settled it too. A failing commit
  then runs once, rather than on every schedule until the branch moves.
- **A run without a verdict gives its commit one retry.** A run has no verdict when it was cancelled, or failed in the
  infrastructure. A run failed in the infrastructure when a job of it failed without a step of its own failing, as
  when its runner was lost or its setup failed before its first step. A second run without a verdict on the commit
  settles it.
- **[`actions/schedule-plan`](../README.md#the-checks) decides it,** so it holds for every project that calls the
  action, public ones included.

A check whose input changes outside the repository keeps a schedule of its own, whatever the commit, since its answer
changes without one. Examples are a nightly scan of the dependencies for advisories, and a weekly canary against the
newest SDK. Such a check runs as a light job of its own, never as a reason to run the whole gate.

#### A scheduled run that checks another branch

A scheduled run runs the default branch's workflow, so the commit GitHub gives it is the default branch's tip. A run
that checks another branch, as a nightly run checks `dev`, gives `actions/schedule-plan` the commit it checks. The
action records that commit with the run, so the next scheduled run reads the commit the last one checked, rather than
the commit GitHub gave it.

A scheduled run that checks another branch takes its checks from that branch:

- The checks are a workflow of their own, called with `workflow_call` and given the commit they check.
- The default branch's workflow calls them from its own commit on every other trigger. On the schedule, it calls
  them at the branch, as `uses: <owner>/<repo>/.github/workflows/<checks>.yml@dev`.
- The default branch's workflow keeps what decides whether the run checks anything, and the status the rulesets
  require.

The jobs that check `dev` and the code they run then come from the same commit. A change to the checks, such as a
part of the build renamed, reaches the nightly run before it's released.

The checks' workflow lands on the branch before any run of a workflow that calls it there. GitHub loads every workflow
a run calls as it loads the run's workflow, even one called by a job its condition skips. A run that calls a workflow
the branch lacks fails at once and starts no job. So a project moving its checks into a workflow of their
own pushes that workflow to `dev` first, in a commit of its own, and then the workflow that calls it.

A scheduled run's checks are also reported on the commit GitHub gave it. A nightly run that failed on `dev` then shows
a failed check on `main`'s tip, the commit last released. The mark blocks nothing, since no ruleset requires a
scheduled run's checks. The CI watcher's report of [the nightly run](#the-nightly-run) links the failed run. An issue
`actions/nightly-issues` files names the commit of `dev` that failed.

### Repetition is by hand

The nightly run runs each check once. A flaky check is a bug, and one failure finds it, so repeating every check every
night spends minutes and finds nothing more.

A run is dispatched again only for one of three failures:

- **an intermittent failure,** through a dispatch input that repeats the failing check and measures how often it
  fails;
- **a failure in the infrastructure,** such as a runner lost partway through a run;
- **the .NET runtime's bare stack overflow** in a check the gate's shares don't hold, once, as
  [The .NET runtime's bare stack overflow](#the-net-runtimes-bare-stack-overflow) sets out.

### A newer run cancels the one it supersedes

Each workflow has a concurrency group for each event and ref, as
`${{ github.workflow }}-${{ github.event_name }}-${{ github.ref }}`. When a newer run of the same event on the same
ref starts, the group cancels the run in progress. Counting a change from the commit the workflow last passed on makes
this safe: the newer run checks what the cancelled one would have, and keeps what it would have kept.

A run of another event never cancels it, since what each event's run gives differs:

- A release needs the gate passed on a push to `candidate`, or to a long-term line's branch, and the packages
  that run keeps. A run dispatched there leaves the push run to finish.
- The nightly run checks `dev` from the default branch's workflow. A run dispatched on the default branch leaves that
  check to finish, and only the next scheduled run supersedes it.

A release or a publication is the exception: its run waits its turn, with `cancel-in-progress: false`, and is never
cancelled. A run stopped partway through pushing packages to a registry, or to a tag's release, can leave the registry
holding part of a release while consumers restore it.

### A dispatched run states its reason

A run dispatched by hand states why, in a required input of the dispatch that names the run, so the list of runs
says why each one ran.

A failure is reproduced on the machine before CI is dispatched for it, in a [probe](#a-failure): the probe shows its
cause in seconds, where a dispatch spends a whole run to show the failure again.

### Each job stops at a time limit

Each job a workflow runs on a runner sets `timeout-minutes`, so a job that stalls fails within that time rather than
at GitHub's default of six hours. The limit is at least ten minutes, and about twice the job's longest passing run, or
one limit every job of the workflow shares, about twice the longest passing run of the workflow's longest job. A job
that calls a reusable workflow takes the limits that workflow's jobs set. The release workflow's jobs take the
project's [`timeoutMinutes`](../README.md#the-release-workflow), 120 where it's left out.

### Each job caches the downloads its inputs pin

A job caches each download its checkout or the runner's image pins, keyed by what pins it, and nothing else, through
Dev-Workflows' [`actions/download-cache`](../README.md#the-checks). A run whose pins haven't changed takes the
download from GitHub's cache, so it doesn't wait on a mirror outside.

- **What pins each download:**
  - NuGet's packages, every `packages.lock.json`;
  - npm's packages, every `package-lock.json`;
  - Playwright's browsers, and on Linux the system packages its `install --with-deps` downloads, Playwright's version
    and the runner's image;
  - the .NET SDK and its workloads, the SDK and the workload set `global.json` pins, and the runner's image, where
    the job installs the SDK into a folder of its own.
- **A cache never holds build output,** a package the job made, or anything else that could stand in for a change.
  The download is saved right after its command, before any step of the job builds.
- **A download nothing pins isn't cached,** as NuGet's packages without lock files, which a restore resolves afresh
  at each run. Its command runs uncached.
- **Only a push or a dispatch on the default branch, or a scheduled run, saves a cache,** as the nightly run does where
  `dev` moved, and every branch's runs read it. That keeps the repository's caches to the default branch's, which
  GitHub would otherwise evict to make room for branches' caches nothing reads again. A run another event starts on
  the default branch, as `pull_request_target` does, can run a pull request's code, so it saves nothing.
- **Each key holds the runner's operating system and architecture,** so a job never restores another platform's
  download.
- **A miss downloads as a run does without the cache,** and each tool checks what the cache gives it, against its
  lock file or its own folder.

### A private project's minutes

A private repository's runs on GitHub's hosted runners are billed by the minute. Each job's time is rounded up to the
minute on its own, so a run of parallel jobs bills more than its wall-clock time: four jobs of 20 seconds each bill
four minutes.

- **A private project runs on Linux runners,** unless the platform is what's checked, since GitHub bills a Windows
  minute as two of Linux's and a macOS minute as ten.
- **A run's cost is measured before anything is cut:** its billable minutes for each run, each job and each trigger.
  A run is made cheaper before it's made to check less, through caching and fewer jobs repeating the same setup. No
  check is weakened only to save minutes.
- **The organization holds the money,** through a GitHub Actions budget whose ceiling stops usage, and GitHub's
  alerts. The ceiling, the alerts and each repository's budget of minutes are the whole of the spending control.
- **Each repository states a monthly budget of minutes** in its
  [`dev-workflows.json`](../README.md#a-projects-dev-workflowsjson), where the
  [CI watcher](../README.md#the-ci-watcher) reads it. The watcher reports a month past the budget, so an overrun is
  found in days rather than on the bill.
- **A release waits where the ceiling stops CI,** since it needs its full run on the exact commit it releases, and
  nothing stands in for that run.

## Platforms

The platforms a project runs on are tiers too. A project developed on one platform and run on another has a tier
for the other platform, and the developer runs that tier locally. A project developed on Windows and deployed on
Linux, for example, runs its checks in a Linux container. A failure that only one platform shows is then found in
minutes, rather than by CI.

A project states the platforms it runs on, and how each one's tier is run.

**The lowest runtime a project declares is one its CI tests,** such as a minimum PowerShell, .NET or Node.js version
in its manifest, its scripts' requirements or its package's engines. A declared version nothing tests is a claim
nothing checks, so a project either tests it in CI or raises what it declares to the lowest version it tests.

## Resources

A run's resources are budgeted, since CI's runner is smaller than a developer's machine.

- **A project states what its runs take:** the disk, the memory and the connections of each. A run is checked against
  that budget, so a run that outgrows CI's runner fails on the developer's machine first.
- **A test releases what it takes as it ends,** not when its suite does, so what a run holds at once is what its
  running tests need.
- **A heavy run starts once the machine has room,** across every project on it, as
  [Agents](agents.md#the-machines-budget) sets out.

## The machine, before a gate

The machine is checked before a gate runs: its clock, its free disk, and the containers and processes earlier runs
left behind. Before the gate runs, the session clears a fault found there where [Permissions](permissions.md) lets
it, and reports it otherwise, so it's never hunted as a bug.

## The browser walk

A change to what a browser runs is walked in a visible browser before it's pushed. The walk covers the pages it
touched, slowly enough for the maintainer to follow. It's made once per change set, the changes pushed together. The
walk finds what the checks miss.

A visible run keeps each window it opens within the screen's work area, so whoever watches sees every check. A browser
that places each new window a step from the last, as Chromium does, carries the windows of a run that opens one for
each check off the screen, so the run maximizes each window as its page opens.

## Watching CI

A CI run that fails, or never starts, is found whether or not a session is working: at once by a session, and within
hours between sessions.

- **Each session reads its project's latest runs** as it starts and after each push, and
  [reports](reporting.md#a-failure-is-reported-at-once) a run that failed or didn't start at once.
- **Between sessions, a [scheduled watcher](../README.md#the-ci-watcher) in the maintainer's automation repository
  reads each watched project's runs.** It reads the last 72 hours of runs through GitHub's API. It reports each
  incident once, in an issue in the project's own repository: a run that failed or didn't start, and a scheduled
  workflow that's overdue.
- **The watcher reads as often as GitHub fires its schedule of every six hours.** GitHub's load decides that,
  and the schedule can fire hours late, or not at all. A late run catches up through its 72-hour window.
- **Each session checks the watcher as it starts,** and reports one whose latest success is more than a day old, as
  it reports a failed run.
- **The sessions' reading is the backstop outside Actions.** The next session reads what a late watcher hasn't read
  yet. It also finds a watcher that stopped, as one does when its account's Actions are blocked.

## The nightly run

The nightly run verifies `dev` completely where it moved: the full gate, each check once, the checks the machine
can't run included. It runs on the project's schedule, nightly by default, where `dev` moved to a commit no run
settled, as [a schedule](#a-schedule-runs-where-its-branch-moved) runs, and an unchanged `dev` gets no run. It checks
`dev`'s tip with the checks `dev` holds, as
[a scheduled run that checks another branch](#a-scheduled-run-that-checks-another-branch) sets out.

- **Where it passes, it publishes the project's [tip build](versions.md#tip),** where the project makes them.
- **The [CI watcher](../README.md#the-ci-watcher) reports a nightly run that failed,** naming the jobs that failed. A
  failure that comes back on a later night joins the incident already reported.
- **A project may also file each job that failed as an issue labeled `nightly`,** through Dev-Workflows'
  [`actions/nightly-issues`](../README.md#the-checks).
- **A failure is reported, investigated and resolved** while unrelated work goes on landing: a session reproduces it
  in a probe and fixes it through the cycle, as [A failure](#a-failure) sets out.
- **An issue reporting a nightly failure is closed only with the failure's cause, its fix and the evidence:** the
  probe that failed before the fix and passes after it.

## Keeping the checks fast

- **No check is weakened to save time.** Coverage is never traded for speed. Only work done twice, or work no selected
  check reads, is left out.
- **No step repeats another's work.** The tests run on the build the gate has just made. A check holding what the
  build already enforces is cut to what it adds: a formatting check, for example, is left to the text no compiler
  reports.
- **Independent work runs side by side.** Tests stand in classes named for their subjects, and the classes run in
  parallel. The independent cases of a check run together. A test that needs the machine to itself says so.
- **Every step records its time,** and a change to the gate is measured step by step before and after it. What to
  speed up is read from those records, the longest step first.

## Measuring a change made for speed or memory

A change made for speed or memory is measured in paired runs against the commit before it:

- The two run in turn, on the same machine and the same inputs.
- The machine is checked first, and each run starts once the machine has room.
- They run often enough that the difference stands clear of the runs' spread.

The change is kept only where the runs show it helps. A change that doesn't help is reverted, however sound it looks.
