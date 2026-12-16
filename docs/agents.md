# Agents

How several agents work on a project at once, and how every session shares the machine. A session is an agent
working on a project, started by the maintainer or by another session. A session that splits a piece of work among
agents it starts is their orchestrator.

## The rules and the instructions

A session reads two sets of instructions, as [the instructions](../README.md#the-instructions) set out:

- **The machine rules hold in every folder.** They carry the standing permissions, what keeps the shared machine safe,
  and the maintainer's conventions. They're installed at the user level, from the newest release any project on the
  machine follows.
- **A project's rules are its pinned release's.** They're the project rules and skills of the Dev-Workflows release
  the project's `CLAUDE.md` names, installed in the project, and that release's documents, at its tag. A newer release
  on the machine changes nothing in a project until the project takes it.

A folder that pins no release reads the machine rules alone.

## Resource efficiency

A session weighs development time, the credit its model calls consume, and quality together. Parallel agents are a
tool for independent work, never the default. Each agent reads its context afresh, and every run it adds queues for
the [machine's three run slots](#the-machines-budget).

- **A session works directly by default.** It starts an agent only where the agent brings a clear, material benefit,
  such as:
  - a large feature independent of the rest of the work;
  - a review that must not be anchored on the session's own reading.
- **A session runs at most two agents of its own at once,** unless the maintainer approves more. The agents of every
  session on the machine share its three run slots.
- **The effort matches the task's complexity and risk:**

  | Task | Default approach |
  | --- | --- |
  | A typo, a name, a style | Direct, low effort |
  | A small bug fix | Direct, medium effort |
  | A feature | Direct, medium or high effort |
  | Architecture, security | High effort |
  | Large independent features | Up to two agents in parallel |
  | A risky change's review | An independent reviewer, as [Reviewing a change](verification.md#reviewing-a-change) sets out |

- **A session reads what the task needs:** the documents and code it touches, and every rule the project makes
  mandatory, never a whole document set to be safe.
- **Related changes share a verification cycle** where the project's rules allow it. The changes that land together
  run one [affected set](verification.md#the-affected-set). A build, a test run or an investigation is never repeated
  where its inputs haven't changed.
- **A session never polls a running process continuously.** It waits on the run's notice or its exit file, and polls
  remote state at the intervals [Shared API limits](#shared-api-limits) sets.
- **No work is added unasked:** a scope wider than the task is proposed to the maintainer first.
- **Efficiency never lowers a requirement:** every quality, security and verification rule holds as before.

## The shared work happens once

The orchestrator does once what each agent would otherwise repeat, before it starts them:

- **the build,** which the agents start from rather than build again;
- **the baseline run,** what passes and what fails before any agent changes anything, so an agent tells a failure
  its work caused from one that was there before it;
- **the audit,** the items the work fixes, divided among the agents.

What every agent needs beyond the instructions every session reads is written once, in a file in the project's
`.sandbox`: the baseline, the audit, and the rules particular to the work. Every brief points to that file rather
than retyping it. The brief gives the agent its items, what's already ruled out, and a time budget, such as 30
minutes for a typical fix.

## An agent does only its part

- **It fixes its items and nothing else,** and runs only the checks they touch: its
  [inner loop](verification.md#the-inner-loop) and the [affected set](verification.md#the-affected-set) of its
  items, never the whole gate.
- **It proves each fix by a forced failure,** the failure seen before the fix and gone after it, as
  [Verification](verification.md#a-failure) sets out.
- **A fix runs in minutes,** through the loop [Verification](verification.md#a-fix-runs-in-minutes) sets out: a
  branch for the one fix, the smallest probe that shows the bug, the fix proven by it, and the checks the change
  reaches. A fix that goes over its budget is reported with why, never answered by widening the run.
- **A failure outside its items goes to the orchestrator,** with the probe that shows it. Another agent investigates
  it apart, in a worktree of its own. The failure holds the agent's work only where it invalidates the agent's own
  checks.
- **It works in a [worktree slot](#worktree-slots)** of its own.

## The machine's budget

At most three heavy runs share the machine at once, across every project on it. A heavy run is any of:

- a gate;
- a whole test project;
- a browser suite;
- anything that starts database servers, browsers or an emulator.

A heavy run takes a slot through the [tooling's](../README.md#the-tooling) `Invoke-HeavyRun`, or, where it holds the
slot across steps of its own, such as a container's, through `Enter-RunSlot` and `Exit-RunSlot`. The tooling holds the
machine's slots in `~/.dev-workflows/slots`, in the machine's [Dev-Workflows home](../README.md#the-dev-workflows-home),
so the sessions of every project share the same slots.

- A session on a release whose rules or skills name two run slots takes only the first two, as its tooling counts
  two.
- A run that finds every slot taken waits for one to free.
- A heavy run nested in another in the same PowerShell, such as a script that takes its own slot run through
  `Invoke-HeavyRun { ./build.ps1 }`, runs in the other's slot. One in a process of its own or in a thread job takes a
  slot of its own, so a heavy run that waits on one holds two.
- A run of a few filtered checks against warm hosts takes no slot.
- A host kept running to serve, such as a development server, holds a slot while it starts: while it builds, starts
  its database servers and migrates. It takes the slot through `Enter-RunSlot` and frees it through `Exit-RunSlot`
  before it serves. A heavy run that drives the host, such as a browser suite, takes a slot of its own.

### Shared API limits

Every session and agent on the machine calls outside services under the same accounts, so they share each service's
rate limits. GitHub's API, for one, allows one account 5,000 requests an hour, whichever session makes them. One
session that polls greedily starves the rest, and a poller the limit cuts off reads as a failed run.

- **Poll at the pace the state changes.** A CI run, a deployment or a queue is read every one to three minutes, never
  every few seconds. The interval is chosen by how fast the state moves and how soon the answer matters.
  `gh run watch` takes `--interval 60` or more, since its default is three seconds.
- **Spread the pollers.** Where several sessions or agents poll at once, each takes a different interval rather than
  all the same pace: one every minute, another every minute and a half, another every three.
- **One watcher for one thing.** A session doesn't start a second watcher on a run another already watches. A brief
  tells each agent which state it may poll and how often.
- **A refusal for the limit is not a result.** A run read as failed because the API refused the read is still
  running. The limit's reset is read from its own endpoint, `gh api rate_limit` for GitHub, which costs nothing. The
  reading resumes after the reset.

## Worktree slots

An agent works in a long-lived worktree slot: one of a set of worktrees the project keeps between pieces of work,
each with its own build output. A slot is moved to the agent's branch rather than created afresh, so its build is
incremental rather than from nothing.

## Landing several agents' work

Several agents' work reaches `dev` through an integration branch, `integration/<name>`, which the orchestrator
branches from `dev` and names for the work it merges.

1. Each agent works on a branch of its own, from the integration branch.
2. Each agent reviews its own diff before each commit. Where an item is risky, the orchestrator starts an independent
   reviewer on the agent's branch once its checks pass. The agent fixes what holds up, as
   [Reviewing a change](verification.md#reviewing-a-change) sets out. The reviewer counts toward the agents that
   [run at once](#resource-efficiency).
3. Once its items are done, their affected set passes and their review is done, the agent puts its work on the
   integration branch, before it reports:
   1. It rebases its branch onto the integration branch's tip and resolves its own conflicts.
   2. It runs its checks again where the rebase changed what they read.
   3. It fast-forwards the integration branch to its head.
4. Once every agent's branch is on it, the integration branch is pushed. The
   [integration run](verification.md#the-integration-run) then builds, tests and checks everything at once: the
   project's full workflow on the branch, in CI, sharded.
5. `dev` fast-forwards to the commit that run passed on, the branch's tip, only once it passes. Where `dev` moved
   meanwhile, the integration branch is rebased onto it and pushed again, and the run repeats.

A failure in the integration run goes back to the agent whose change it reaches, reproduced in a
[probe](verification.md#a-failure), and is never studied by running the run again.
