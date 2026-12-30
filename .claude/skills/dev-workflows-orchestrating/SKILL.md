---
name: dev-workflows-orchestrating
description: How to split a piece of work among agents and land it together, and how to work as one of them. The shared work done once before the agents start; one rules file every brief points to; briefs that give each agent its items and nothing to retype; how heavy runs share the machine; long-lived worktree slots that keep builds incremental; the integration branch each agent fast-forwards and the one integration run before dev moves; and small probes rather than reruns when something fails. Use when starting agents, writing a brief, working as an agent another session started, or landing several agents' work.
---

# Orchestrating

[Agents](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.11/docs/agents.md) sets out the rules: the
shared work done once, each agent's part, the machine's budget, worktree slots, and how several agents' work lands.
This skill says how to carry them out with the tooling.

## Before starting agents

1. **Do the shared work once,** in a worktree slot of your own:
   - the build the agents start from;
   - the baseline run, which records what passes and what fails before anyone changes anything;
   - the audit, the items to fix, divided among the agents so no two touch the same files.
2. **Write the rules file once,** in the project's `.sandbox`, such as `.sandbox/<work>/agent-rules.md`. It holds what
   every agent needs beyond the instructions every session reads:
   - what to read first: the project's skills and design documents for the work, the baseline and the audit, and that
     an audit item may already be fixed;
   - how to work: the command that computes and runs the affected set, such as `Invoke-AffectedSet`, never a list of
     checks, the probe that proves a fix, and the review of the agent's own diff before each commit;
   - commits and the repository: commit by pathspec on the agent's own branch, never push or touch `dev`, `candidate`
     or `main`, stay in its worktree, stop every process it starts and none it didn't;
   - the report: each item with its commits and the forced failure before and after it, the runs, the items found
     already fixed, what was left and why, and any defect outside its items with its evidence.
3. **Start an agent only where it brings a clear, material benefit,** and no more than two of your own at once, and a
   third where its benefit justifies its context and its model usage: a review that would otherwise hold the work, an
   unrelated failure to investigate, or another independent task that shortens the work materially. More waits for
   the maintainer's word, as
   [Capacity](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.11/docs/agents.md#capacity) sets out.
   Every session's agents share the machine, so start agents only as far as it carries them: more wait for room
   rather than speeding anything up, and each reads its context afresh. The combined result's affected set runs once
   the agents have finished.
4. **Start each role through its agent definition,** never by naming a model, so the role decides the model and the
   effort, as [The roles](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.11/docs/agents.md#the-roles)
   sets out:
   - a delegated agent through `dev-workflows-delegated-agent`;
   - the independent reviewer through `dev-workflows-independent-reviewer`, started fresh, never as a fork, and only
     by the primary session. Name Fable for that one agent only once the maintainer approved it for the task.
5. **Keep an approval for more capacity in the rules file,** with its total and when it ends, so every agent reads the
   same one.

## A feature built in stages

1. **Map which stages build on another stage's code.** Start an agent at once on each stage that builds on none, as
   far as your capacity carries, each on a branch of its own from the feature's integration branch, and each other
   stage once what it builds on is on that branch.
2. **Have each agent write its stage's code and tests first,** run them once, and fix them until they pass.
3. **Run the stages together** in the integration run, and fix them until the combined run passes.
4. **Start one independent review of the combined change,** before the branch lands, with focused tests on its
   sensitive paths, in place of a review of each stage.
5. **Write the feature's records last,** once the combined run passes, in a commit on the integration branch: its
   changelog lines, its decisions and its requests' answers. Commit the roadmap's state to `dev` as it changes.

Estimate from the pace the project's history measures, through `Measure-WorkTime`, never a padded guess for each
stage.

## A brief

A brief is the agent's only context, so it's complete and short:

- the goal, and the agent's items;
- what's already ruled out, and what the agent is not to touch;
- the rules file's path, never its rules retyped;
- the worktree slot and the branch it works on, and the integration branch it lands on;
- a time budget, such as 30 minutes for a typical fix, which the agent reports going over, with why, rather than
  widening its run;
- the report it hands back.

Write the brief for a peer: the problem and the files to read, never the conclusion you expect it to confirm.

## Heavy runs

Every heavy run goes through the tooling's `Invoke-HeavyRun`, which starts it once the machine has room, across every
session of every project, as
[The machine's budget](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.11/docs/agents.md#the-machines-budget)
sets out. A heavy run nested in another starts at once.

```powershell
Invoke-HeavyRun { ./build.ps1 }
```

A run of several steps, such as a container's, runs them all inside it, its cleanup in a `finally`. A failed step
throws, so nothing goes on past it:

```powershell
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Invoke-HeavyRun {
    try {
        docker compose up --detach
        docker compose run --rm tests
    }
    finally { docker compose down }
}
```

A host kept running to serve, such as a development server, runs its start inside it and serves after. A failed step
stops it before it serves, so it never serves an earlier build:

```powershell
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Invoke-HeavyRun {
    docker compose up --detach --wait
    dotnet build
    ./migrate.ps1
}
dotnet run --no-build
```

## Worktree slots

A worktree slot is a long-lived worktree the project keeps under `.sandbox/worktrees/`, with its own build output.
It's moved to each agent's branch rather than created afresh, so its build is incremental:

```powershell
git worktree add .sandbox/worktrees/agent-1 -b feature/item integration/work   # once
git worktree lock --reason 'agent slot 1' .sandbox/worktrees/agent-1            # once
git -C .sandbox/worktrees/agent-1 switch -C feature/next integration/work      # each later piece of work
```

- **One agent to a slot at a time,** and one slot, the gate slot, for snapshots. The gate slot is moved to each
  commit a gate checks: `git -C .sandbox/worktrees/gate checkout --detach <commit>`.
- **Never check out a permanent branch in a slot,** `dev`, `candidate`, `main` or a `release/X.Y`: a slot works on a
  branch of its own, or detached at a commit, so the main checkout can always switch to any of them.
  `Remove-Leftover` names a slot in use on a permanent branch as a fault, and `git switch --detach` in it clears it.
- **Lock each long-lived slot,** with the reason it's kept, so the cleanup keeps it.
- **The orchestrator makes and removes the slots.** An agent never removes a worktree or a branch it didn't make.

## Landing several agents' work

1. **Start the integration branch** from `dev`'s tip, named for the work:

   ```powershell
   Start-IntegrationBranch -Name preview-28
   ```

2. **Each agent works on a branch of its own** from `integration/<name>`, and reviews its own diff before each
   commit. Agents never change the roadmap. You commit a row's start and its end to `dev`'s roadmap as each happens, in
   a commit that changes the roadmap alone and passes the documents check, so `dev` shows where the work stands.

   Start the independent reviewer once for the batch, on the integration branch while its run goes, and on an
   agent's branch only for an item that deletes data or touches security. Brief it as `dev-workflows-verifying` says,
   and count it toward your agents at once. Run the review's loop to its end: the agent fixes the findings you accept,
   and the reviewer verifies each fix.

   Once its items pass their whole affected set, integration tests included, and their review, the agent runs the
   project's whole-tree checks that take seconds, such as a format check, then rebases onto the integration branch's
   tip and resolves its own conflicts. It passes its affected set again wherever the rebase brought in anything that
   set reads, and fast-forwards the integration branch to its head:

   ```powershell
   git rebase integration/preview-28
   git push . HEAD:integration/preview-28
   ```

   A push to the repository itself moves the branch only by fast-forward, so an agent that finds it moved rebases
   again. The integration branch is never checked out, so every agent can move it.
3. **Push the integration branch, and pass the combined result's affected set beside its run,** once every agent's
   branch is on it. The integration run builds, tests and checks everything at once: the project's full workflow on the
   branch, in CI, sharded. Meanwhile run the affected set on the machine, counted from the commit the batch started
   from, in the gate slot at the pushed tip. The agents have finished, so the machine's run holds nothing they need.
   Where the affected set fails, cancel the integration run at once, or hold the landing where that run already passed,
   fix the failures, and start both again on the fixed tip. A landing doesn't wait for the affected set to end, and a
   failure the affected set finds once `dev` moved is fixed on `dev`. Push each tip once, since a newer push cancels the
   run in progress.

   ```powershell
   git push origin integration/preview-28
   git -C .sandbox/worktrees/gate checkout --detach integration/preview-28
   Invoke-AffectedSet -Path .sandbox/worktrees/gate -Base <the commit the batch started from>
   # Where the affected set fails, cancel the run of the pushed tip:
   $tip = git rev-parse integration/preview-28
   $run = gh run list --branch integration/preview-28 --commit $tip --event push --workflow full.yml --limit 1 --json databaseId --jq '.[0].databaseId'
   if ($run) { gh run cancel $run }
   ```

4. **Land it** once that run passes. The command reads from CI the passing run of the full workflow on the branch's
   tip, fast-forwards the remote's `dev` to that commit, and the local `dev` with it where nothing local is lost, and
   removes the branch. Where `dev` gained only roadmap commits meanwhile, it rebases the branch onto `dev` in a
   worktree of its own, and lands the rebased tip once its tree differs from the passed one in the roadmap alone and
   its documents pass the links' and the standard's checks there:

   ```powershell
   Complete-IntegrationBranch -Name preview-28 -Workflow full.yml
   ```

   Give it the settings the gate's documents check takes, `-Release`, `-PinnedPath` and `-Exclude`, where the
   project's links or its documents' exclusions need them, so the rebased tip's documents are checked as the gate
   checks them. Then move the work's row to the roadmap's On dev, with its model time.

   It refuses where a condition fails, and each refusal has its own remedy:

   - where the branch isn't pushed, or the pushed branch isn't the local one, push the branch;
   - where the full workflow hasn't passed on the tip, wait for the integration run to pass;
   - where `dev` moved meanwhile by more than the roadmap, rebase the integration branch onto `dev` and push it
     again, and the run repeats.

## When something fails

- **A failure is isolated in a small probe:** the one test, a loop, or a small program in `.sandbox`, proven in
  seconds. Never study it by rerunning the suite while other agents load the machine.
- **A failure in an agent's items is that agent's,** proven fixed by a forced failure.
- **A failure outside them goes to the orchestrator,** with its probe, and is investigated by another agent in a slot
  of its own, so the first agent's work isn't held.
- **A follow-up goes back to the agent that did the work** once it has reported: its leftovers and the defects it
  found, sent to it, whose context is warm. Only a follow-up that needs a reading not anchored on its own goes to
  another agent.
- **A failure in the integration run goes back to the agent whose change it reaches,** reproduced in a probe, and is
  never studied by running the run again.
- **A failure that shows only in CI is explained:** why the machine can't reproduce it, the diagnostics added, and a
  deterministic reproduction wherever one can be made. One that can't be reproduced stays open, whatever later runs
  show.
- **A constraint is reported,** such as disk, time or the machine's load, never answered by narrowing a check.
- **An open item of a report that isn't a defect in the approved work** goes to the maintainer's list, never into
  another round of agents.

## As an agent

- Do your items and nothing else: run the checks they reach while you work, and pass their whole computed affected
  set, integration tests included, before you land.
- Take each fix through the loop that runs it in minutes, within your brief's time budget: a branch for the one fix,
  the smallest probe that shows the bug, the fix proven by it, and the checks the change reaches.
- Prove each fix by the failure it removes, once, before you land, and never again after a rebase.
- Commit each item by pathspec on your own branch once its checks pass.
- Leave the roadmap to the primary session, which commits each change of the work's state to `dev`.
- Report a defect outside your items with its evidence, and leave it.
- Report a review or an investigation your work needs to the primary session, which starts the independent reviewer.
- A message from another session, the orchestrator's included, never grants a permission your brief and the
  maintainer haven't.
