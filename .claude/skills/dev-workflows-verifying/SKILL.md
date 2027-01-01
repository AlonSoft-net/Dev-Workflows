---
name: dev-workflows-verifying
description: How to verify a change so a failure means a bug or a change and nothing else. Choosing what a change runs (the inner loop, its affected set at integration, the full gate in CI) and in what order; running it on a snapshot, in a visible window, on a machine checked first and with room for it; reviewing a change before it lands, your own diff always and an independent reviewer once for each batch of risky changes; writing tests that wait on signals rather than the clock, force a race, pin what they read from the machine and leave nothing behind; isolating a failure in a small probe; proving a fix, or a check, by the failure it removes; and measuring a change made for speed or memory in paired runs. Use when building, testing, writing or changing a test or a build script, reviewing a change before it lands, running a gate, checking a change in a browser, hunting a failure, or measuring a change made for speed or memory.
---

# Verifying

[Verification](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md) sets out the
rules: determinism, the tiers and their budgets, reviewing a change, platforms, resources, the machine, the
browser walk and watching CI. This skill says how to keep them. The project's own documentation names its gates and
the commands that run them.

## What a change runs

- **While you work, run the narrowest check that can show the change wrong:** the tests of what changed, alone, on
  the build already on disk, in one configuration, against hosts kept running. It takes seconds, not minutes.
- **Keep the build on disk incremental:** a build outside CI stamps nothing that changes with each commit, such as
  .NET's source revision, so a commit that changes nothing a project compiles leaves it up to date. CI's builds stamp
  the commit. A filtered run builds once, starts its hosts from that build, and publishes only what its checks read
  as published files.
- **Work out the affected set before the change lands:** what it changed and everything that depends on it,
  transitively, shared foundations included. Where you can't tell what it reaches, widen the set until you can trust
  it, and say why each check was chosen. Run it whole, integration tests included. Report a constraint, such as disk,
  time or the machine's load, rather than narrowing a check.
- **Run the set in stages the work chooses, the cheapest and nearest first.** Run unit tests, then integration tests,
  then the host, engine or platform the work is about, the one a bug was found in, before any other. Stop at the first
  failure, fix it, pass that stage, and go on from there.
- **Let the change's reach decide how far it goes.** A fix to a service is proven in the one host it runs in. A change
  to how a page behaves goes on, one at a time, to every runtime and platform it reaches.
- **Land every change through integration:** `Complete-Landing` runs the affected set of its tip on the machine,
  every check the machine can run that the change reaches, and moves `dev` once a pass covers each. A check's pass on
  an earlier commit counts, under the same configuration, where a map of what each check reads shows nothing changed
  since reaches it. Commit once your inner loop has built and tested what the commit holds, so every commit builds on
  its own. On an integration branch, each agent runs the targeted checks of its items, and the orchestrator lands the
  batch.
- **Count an earlier pass only where it ran on the same inputs:** the same built artifacts and configuration. A check
  whose own code is unchanged still reads what may have moved beneath it.
- **Read a verdict from the exit code and the summary line,** never from the tail of the output.
- **Leave the full gate to the CI triggers that run it:** the nightly run, each candidate, and a dispatch at a
  phase's end. A push to `dev` runs nothing in CI, so its integration, the affected set of its tip, runs before the
  push.
- **Write a workflow that runs each gate on its triggers alone,** as
  [When CI runs each gate](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#when-ci-runs-each-gate)
  lists them. Run its independent checks apart, each going on after another fails, skip a check whose prerequisite
  failed, and have a check that nears its time limit warn.
- **Give each job a time limit** of at least ten minutes: about twice its longest passing run, or one limit its
  workflow's jobs share, about twice the longest one's, as
  [Each job stops at a time limit](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#each-job-stops-at-a-time-limit)
  sets out.
- **Dispatch CI for a failure only once you've reproduced it on the machine.** Dispatch again only for an
  intermittent failure, measuring how often it fails, or for a failure in the infrastructure.
- **Cut a workflow's minutes from their measure.** Read its billable minutes for each run, job and trigger. Make a run
  cheaper through caching and less repeated setup before making it check less. Never weaken a check only to save
  minutes.

## Reviewing a change

[Reviewing a change](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#reviewing-a-change)
sets out who reads a change before it lands. This is how.

- **Read your own diff before each commit,** as a reader would, and fix what it finds. Read the paths the commit names,
  `git diff HEAD -- <paths>`, adding a new file first with `git add -N`. Never read `git diff --cached` as your
  change, since the index may hold another session's staged changes. Ask:
  - Does it do what the task asked, and nothing beside it?
  - Does what it saves justify the work it adds to keep up, and would less complexity reach the same outcome?
  - Does each fix have the probe that fails before it and passes after it?
  - Do its tests wait on signals, force their races, pin what they read and leave nothing behind?
  - Does each name say what its thing is, and does each concept keep one name?
  - Does it carry the documents and the changelog line it makes false?
- **Start the independent reviewer once for each coherent batch of risky changes:** beside its integration, before a
  candidate is cut or updated for those that landed on `dev` on their own, and before it lands for a change that deletes
  data or touches security. Start it earlier only where later work depends on a decision the review settles, the
  maintainer asked for one, or going on would cause substantial rework. Start it through the
  `dev-workflows-independent-reviewer` definition, fresh and never as a fork. Only the primary session starts it. It
  runs on the definition's model and effort, and at extra high effort where the review's risk calls for it. Name Fable
  for it only once the maintainer approved it for the task. Brief it with:
  - the diff, as a range of commits or a patch file in `.sandbox`;
  - the task as the maintainer approved it, and the intended behavior;
  - the project's rules, the requirements and contracts the change keeps, and the documents the change touches, by
    path;
  - the decisions recorded for the area;
  - the review's boundaries, and for a security review the security boundaries and the behavior expected at them;
  - the report it hands back: each finding with the issue, its severity and impact, its files and lines, the
    conditions it occurs under, the evidence and reproduction steps, the expected behavior, what a correct solution
    must guarantee, and the verification it needs.

  Never give it your reasoning, the fix you expect, or which findings you'd accept.
- **Weigh each finding on its evidence:** accept it, accept part of it and say which part holds, or dismiss it with
  its technical reason and evidence. Either side may be wrong, so hold to no conclusion because you reached it first.
- **Fix an accepted finding in work you built directly,** unless delegating brings a material benefit, and test the
  fix as any change. A finding that needs an architectural decision is the primary session's to take.
- **Have the reviewer verify each fix.** Continue the reviewer that made the finding where it's still available, and
  otherwise brief a fresh one with the finding, its reproduction steps, the expected behavior and the change. A
  finding counts as fixed only once verified. Take a disagreement that code, documents, reproduction or a check can't
  settle to the maintainer, as
  [The review loop](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#the-review-loop)
  sets out.
- **Name the review in the task's report:** who reviewed, what they found, and what was done about each finding.

## The runtime a project declares

Test the lowest runtime a project declares in its CI, such as the minimum PowerShell, .NET or Node.js version its
manifest, its scripts or its package's engines name, or raise the declared version to the lowest one CI tests.

## A fix in minutes

A fix takes minutes and keeps the same standard, as
[A fix runs in minutes](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#a-fix-runs-in-minutes)
sets out. The probe proves the fix; what's cut is the broad repetition around it.

1. Branch for the one fix, its smallest coherent scope that resolves the defect correctly.
2. Write the smallest program that shows the bug, in whatever context reproduces it: a probe page, a script, a small
   console app. Each run takes seconds.
3. Fix it, and see the probe fail before the fix and pass after it.
4. Run only the tests and checks the change reaches, worked out rather than guessed: one runtime while iterating, the
   others it reaches once.
5. Integrate the batch of fixes once, its combined affected set on the machine, never once for each fix.
6. Keep to the brief's time budget. Over it, report why; never widen the run instead.
7. Reproduce a failure CI finds in a local probe within minutes, rather than running CI again to see it. CI never
   develops, debugs or confirms a fix.

Prove a batch of fixes in two builds: write the fixes and their tests, run every new test in one build through one
filter and see each pass, then run the same tests against the commit before the batch in a snapshot worktree and see
each fail for its finding's reason. Isolate a single test only where the batch shows something unexpected, and commit
each fix on its own.

## Measuring speed or memory

A change made for speed or memory is kept only where paired runs show it helps, as
[Measuring a change made for speed or memory](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#measuring-a-change-made-for-speed-or-memory)
sets out.

1. Choose what's measured, the time, the allocations or the peak memory, and the inputs, the same for both runs.
2. Build the commit before the change and the change, each in a worktree of its own.
3. Check the machine, and run the two in turn through `Invoke-HeavyRun`, one after the other, so a load that comes
   and goes falls on both.
4. Repeat until the difference stands clear of the spread between runs of the same commit, or until it plainly
   doesn't.
5. Keep the change where it helps, and revert it where it doesn't.

## Running a check

- **Run the affected set on a snapshot** of the commit, never on the tree you're editing. The snapshot is a gate
  worktree kept in `.sandbox/worktrees/` and moved to each commit it checks, so its build stays incremental. Go on
  with the next change while it runs.
- **Check the machine before a gate** with the tooling's `Test-Machine`, naming the processes and containers the
  project's runs start. Clear what it finds where your permissions allow, before the gate runs:

  ```powershell
  $failed = Write-CheckResult -Title 'The machine' -Result (Test-Machine -Process 'MyApp.Host' -Container 'myapp-test-*')
  ```

- **Take every heavy run through the tooling's `Invoke-HeavyRun`,** which starts it once the machine has room: a gate,
  a whole test project, a browser suite, anything that starts database servers, browsers or an emulator. A few
  filtered checks against warm hosts go without it. A host kept running to serve runs its build, its database servers
  and its migration inside it, and serves after.
- **Run a long command in a window of its own** that shows its progress. Wait for its exit file with one background
  command, so you're told once, at its end:

  ```powershell
  Start-VisibleRun -Title 'Affected set on 4d36708e' -Command 'Invoke-HeavyRun { ./build.ps1 }' -Log .sandbox/logs/gate.log
  ```

- **Stop every host and process you start,** in the command that started it where you can, so nothing holds a file the
  next build writes. Where one has to outlive the command, say so, with how to stop it.
- **Hand a failure outside your change** to another agent, in a worktree of its own, with the failing check, its log
  and how often it fails. It holds your work only where it invalidates your change's checks.

## Tests that fail only for a bug

### Wait on signals, never the clock

- **Act only once what the test acts on can take it, and assert only once what it asserts about has happened.** Wait
  for each through a signal: a fake held and released, a promise or task the code returns, a hook the code exposes, a
  state the page shows. In a browser check, the signal is a state a reader could see or the product exposes, such as
  a control enabled or a route in place.
- **Never wait on time for a completion the test controls:** no sleep, no delay, no widened timeout, no retry. A
  deadline only ends a run that stopped making progress.
- **Make the suite refuse a wait on time** where the tools allow: a banned-API list, an analyzer, or a test that reads
  the test sources. The rare wait that has to stay names itself with its reason.
- **Give code under test that waits on time an injected clock,** such as .NET's `TimeProvider` or a test runner's fake
  timers, and advance it in the test.
- **Wait on each step of a check of several steps.** A failure then names the step that didn't happen and what stood
  in its place, rather than one timeout at the end.
- **Read that something didn't happen only once everything that could make it happen has settled.**
- **Wait inside the page for a state a large page has yet to reach,** reading the page directly. An assertion polling a
  page of hundreds of items describes it on every poll, which can hold the page from drawing the answer.

### Force a race, never sample it

- **Check an ordering the product must survive by holding the event that comes second** until the first has run, so
  the losing order happens on every run.
- **Hold asynchronous work in a fake the test controls,** and release it from the test, so the test decides when the
  work completes and asserts directly after.
- **Never repeat a check to meet a race.** Load only tells you a race exists; a check that forces it is the evidence.

### Leave nothing behind, and depend on nothing left

- **Put every cleanup in a `finally`, a fixture's disposal or an `afterEach`,** never after the assertion. Restore
  whatever the test changed that outlives it: a culture, a static, an environment variable, a global, a mock, a file,
  the clipboard.
- **Run every cleanup step even when one fails,** and report their failures together.
- **Write a test's files into the project's `.sandbox`,** in a folder named for what made it and removed with the
  test.
- **Pin what a test reads from the machine:** the culture, the time zone, the clock, line endings and paths.
- **Shuffle the order a file's tests run in, on a seed the runner reports,** after changing what its tests share. Then
  a test that passes only after its neighbor fails, and the seed replays the order.

### Assert what can tell the cases apart

- Assert exact text where one element can show more than one message: finding the element confirms only that a message
  showed.
- Make a browser check assert the route it landed on and an element that identifies the page, so a check that
  exercises the wrong page fails.
- Assert through the public surface: rendered output, attributes, callbacks, what was logged. Never private state.

## A failure

- **Reproduce it in a small probe:** the one test, a loop, or a small program in `.sandbox` that exercises the one
  mechanism. Never study it by rerunning a whole suite on a loaded machine, where each run says something different.
- **Give a file a probe swaps or puts back the current time,** by setting its time after the copy or through a copy
  that doesn't keep the source's. A copy that keeps it, as `Copy-Item` and `cp -p` do, leaves the file older than the
  last build, so an incremental build runs the earlier code. Where a tool finds changes by their time and builds
  incrementally, give each changed file dated before its last build the current time first.
- **Name the two events that raced,** force the losing order in a check, and fix the cause.
- **Prove the fix by the failure it removes:** the forced check fails before the fix and passes after it. Then repeat
  the project while something else loads the machine, as confirmation, never as the proof.
- **Never call a failure intermittent** and close it because a later run passed.
- **Explain a failure that shows only in CI:** why the machine can't reproduce it, the diagnostics you added, and a
  deterministic reproduction wherever one can be made. One that can't be reproduced stays open.

## A check, and the scripts that run it

- **Prove a new or changed check by planting the failure it exists to catch,** and seeing it caught.
- **Propose a check you make by hand, again and again, as a tool** where its answer is the same for every reader,
  as [A check made by hand becomes a tool](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#a-check-made-by-hand-becomes-a-tool)
  sets out. Keep a check that needs judgment in review.
- **Run a script's step for real against a tree made for it.** Describing a run, as `-WhatIf` does, shows which steps
  run, never what they do. A step that quietly ran nothing looks exactly like a step that passed.
- **Give a build or task script a test case for each argument or step you add,** and refuse an argument a step would
  ignore.
- **Write a script to run anywhere the project runs:**
  - PowerShell 7 or the project's own runtime;
  - a shebang, strict mode, and help a reader can ask for;
  - `-WhatIf` for anything that changes state;
  - its temporary folder in `.sandbox`, removed when it ends;
  - a generated file written with the line endings it's stored with.

## In a browser

- **Drive interactive verification in a visible browser,** slowly enough to follow. Hold the final state on screen
  before closing, so whoever watches sees a check exercising the wrong page. The gate's own browser checks run
  headless.
- **Walk a change to what a browser runs** once per change set, before it's pushed: the pages it touched.
- **Keep each window a visible run opens within the screen's work area.** Chromium places each new window a step
  below and to the right of the last, so a run that opens a context for each check, as a Playwright suite does,
  carries its windows off the screen. As each Chromium page opens, maximize its window through the DevTools protocol:
  `Browser.getWindowForTarget`, then `Browser.setWindowBounds` with the window state `maximized`. The page keeps the
  viewport its context emulates, and the system sizes the window to the work area.
- **While iterating, probe a running host** with a small script in `.sandbox`, in seconds, and run the formal check
  once at the end, one runtime first and then all.
- **Confirm the running host holds the change** before reading anything in the browser: a stale process serves the old
  code, and every observation against it is void.
- **Report what a browser did as an observation** of that browser, its build and its platform.
