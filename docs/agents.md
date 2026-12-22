# Agents

The role each session and agent works in, with its model, its context and the capacity it may take, how several agents
work on a project at once, and how every session shares the machine. A session is an agent working on a project,
started by the maintainer or by another session. A session that splits a piece of work among agents it starts is
their orchestrator.

## The rules and the instructions

A session reads two sets of instructions, as [the instructions](../README.md#the-instructions) set out:

- **The machine rules hold in every folder.** They carry the standing permissions, what keeps the shared machine safe,
  and the maintainer's conventions. They're installed at the user level, from the newest release any project on the
  machine follows.
- **A project's rules are its pinned release's.** They're the project rules and skills of the Dev-Workflows release
  the project's `CLAUDE.md` names, installed in the project, and that release's documents, at its tag. A newer release
  on the machine changes nothing in a project until the project takes it.

A folder that pins no release reads the machine rules alone.

## The roles

Every session and agent works in one of three roles. The role decides its model and its effort.

| Role | Does | Model | Effort |
| --- | --- | --- | --- |
| The primary session | Owns the result: design, decisions, implementation, orchestration, briefs, weighing findings, verification and integration, and everything the maintainer hears | `opus` | Extra high (`xhigh`) |
| A delegated agent | Every assignment the primary session delegates, except an independent review or investigation: implementation, fixes, tests, refactoring, documentation, verification runs and investigating a defect | `opus` | High |
| The independent reviewer | The reviews the review policy requires, security and architecture reviews, investigations of security, sensitive code and a regression in sensitive behavior, and verifying a fix made for one of its findings | `opus` | High, or extra high where the review's risk calls for it |

- **The primary session is the session the maintainer started.** The agents it starts, and the agents they start, are
  its delegation tree.
- **This table is the one statement of each role's model and effort.** Every other rule, skill and brief names the
  role and links here.
- **Each model is named by its family's alias,** which Claude Code resolves to the newest model of that family. A
  newer generation of a family arrives with no change to Dev-Workflows. A role that moves to another family, or
  another effort, changes this table and the two agent definitions in one commit.
- **Sensitive code is code whose mistakes are hard to undo or expose something:** credentials and permissions,
  releases and publishing, and data migrations. Every other defect's investigation is a delegated agent's.

### Fable, on the maintainer's word

The independent reviewer runs on Opus, since Opus at high or extra high effort is often enough for the issue at hand.
Fable, the `fable` alias, is used only in the reviewer's cases above, and only once the maintainer approves it for the
task.

- **A session asks before it uses Fable,** with the work's other open questions: the case, why Opus isn't enough for
  it, and the task it's for.
- **An approval names its task and ends with it,** as approved capacity does, and grants nothing else.
- **Fable runs as the independent reviewer,** through the reviewer's definition with Fable named for that one agent,
  under every restriction below, and one Fable instance at a time to a primary session.

### How the roles are started

- **The primary session's model and effort are the maintainer's setting,** chosen as the maintainer starts the session.
  Dev-Workflows ships no setting for them.
- **A session starts each other role through its agent definition,** never by naming a model. Dev-Workflows ships two,
  Claude Code's subagent files, which a project installs with its skills:
  - `dev-workflows-delegated-agent`, with the delegated agent's model and effort, and every tool a subagent has;
  - `dev-workflows-independent-reviewer`, with the independent reviewer's model and effort, and the tools
    [its restrictions](#the-independent-reviewer) allow.

  Each definition's body states its role's rules in short, for the agent that runs it, and links here.
- **A review whose risk calls for extra high effort names that effort for that one reviewer,** as it starts it, and
  the definition's model and restrictions still hold.

## The independent reviewer

The independent reviewer investigates and reports. It identifies defects, vulnerabilities and weaknesses, challenges
assumptions and decisions, examines code and tests, establishes reproduction steps and evidence, says what a correct
solution must guarantee and what verification is missing, and verifies that a fix resolves its finding.

It never:

- changes source code, tests, documentation or a project's configuration, or applies a patch;
- commits;
- starts an agent, or delegates work;
- makes a decision on the primary session's behalf.

### How the restrictions hold

| Restriction | Held by |
| --- | --- |
| No file-editing tool | The definition's tool list: Read, Grep, Glob, the shells and Skill, and no Edit, Write, NotebookEdit, Agent or publishing tool |
| No agent of its own | The definition's tool list, which has no Agent |
| Nothing changed or committed through a shell | The rule, in the definition's body and here: the shell runs reads, checks and probes, and a probe's files go in `.sandbox` |
| Fresh context | The definition: a definition's agent starts fresh, and the reviewer is never started as a fork |

Claude Code holds a subagent to the tools its definition lists, so the first two hold whatever the brief says. A shell
can write files, and Claude Code's permission rules match a command's text, which isn't a security boundary. The
shell's restriction is therefore a rule, as every permission is. The reviewer has a shell, since independent
verification means running the probe itself.

### Who starts the reviewer

- **Only the primary session starts the independent reviewer.** A delegated agent that needs a review or an
  investigation reports it to the primary session. The reviewer starts none, since its tools have no Agent.
- **The one-Fable limit therefore holds across the whole delegation tree,** counted in one place. A reviewer counts
  toward the session's agents, and no capacity the maintainer approves raises the Fable limit.
- **Several reviews run one after another,** or combined into one assignment where they're related.

## Context

Each role receives the context its assignment needs, and nothing it would have to set aside.

| Role | Receives |
| --- | --- |
| The primary session | Its own context, for design, architecture and the work it does directly |
| A delegated agent | A focused brief: the approved design, the requirements and the decisions recorded for its area; for a defect, its symptoms, reproduction steps and evidence; for a fix, the accepted finding and its evidence |
| The independent reviewer | A fresh context, and a brief that never suggests its conclusion: what's reviewed, the intended behavior, the requirements and contracts, the decisions recorded for the area, the files and changes, and the review's boundaries |

- **A delegated agent's context is the work's rules file and its brief,** as
  [The shared work happens once](#the-shared-work-happens-once) sets out.
- **A security review adds** the security boundaries and the behavior expected at them.
- **A fix's verification adds** the original finding, its reproduction steps, the expected behavior and the change.

## Resource efficiency

A session weighs development time, the credit its model calls consume, and quality together. Parallel agents are a
tool for independent work, never the default. Each agent reads its context afresh, and every run it adds queues for
the [machine's run slots](#the-machines-budget).

- **A session works directly by default.** It starts an agent only where the agent brings a clear, material benefit,
  such as:
  - a large feature independent of the rest of the work;
  - a review that must not be anchored on the session's own reading.
- **A session runs at most two agents of its own at once,** and a third where [Capacity](#capacity) allows it. The
  agents of every session on the machine share its run slots.
- **The role fixes the model and the effort,** as [The roles](#the-roles) sets out. The task's complexity and risk
  decide who does the work and how it's verified:

  | Task | Who does it | How it's verified |
  | --- | --- | --- |
  | A typo, a name, a style | The primary session, directly | Its own diff review |
  | A small bug fix | The primary session, directly | Its own diff review and the probe that proves the fix |
  | A feature | The primary session, directly, or delegated agents for large independent parts | Its affected set, and the independent reviewer, since it adds a feature |
  | Architecture, security | The primary session | The independent reviewer |

- **A session reads what the task needs:** the documents and code it touches, and every rule the project makes
  mandatory, never a whole document set to be safe.
- **Related changes share a verification cycle** where the project's rules allow it. The changes that land together
  run one [affected set](verification.md#the-affected-set). A build, a test run or an investigation is never repeated
  where its inputs haven't changed.
- **A session never polls a running process continuously.** It waits on the run's notice or its exit file, and polls
  remote state at the intervals [Shared API limits](#shared-api-limits) sets.
- **No work is added unasked:** a scope wider than the task is proposed to the maintainer first.
- **Efficiency never lowers a requirement:** every quality, security and verification rule holds as before.

## Capacity

| Resource | Default | Automatic exception | Beyond that |
| --- | ---: | ---: | --- |
| Agents to a session | 2 | 3 | The total the maintainer approves |
| Run slots on the machine | 3 | 4 | The total the maintainer approves |
| Fable instances to a primary session | None | None | 1, for a task the maintainer approves it for |

A session plans around the defaults. Free capacity is never itself a reason to start an agent or a heavy run, and a
session releases an exception's capacity once it's done with it. The fourth run slot's conditions are in
[The machine's budget](#the-fourth-run-slot).

### The third agent

A session may run a third agent of its own, without asking, where its benefit justifies its context and its model
usage:

- an independent review that would otherwise hold the work;
- an unrelated failure to investigate;
- another independent task that shortens the work materially.

The third agent keeps every rule, the Fable limit included. Nothing records or counts it but the session.

### Capacity beyond the exceptions

A session that would gain materially from more capacity asks the maintainer, with the work's other open questions,
and goes on with what it has while it waits. The request says:

- whether it's for agents, run slots or both;
- the total it asks for, and how much that adds;
- why the capacity it has isn't enough, and what it gains;
- how long it needs it.

The maintainer's answer sets a total for a task, a session or a time:

- **An approved total is the whole capacity,** never added to an automatic exception.
- **Agents and run slots are approved apart.** More of one never brings more of the other, nor Fable.
- **More capacity grants no permission.** Every other rule holds.
- **It ends with its task, session or time,** and changes no standing rule. Runs holding the extra capacity then
  finish, and new runs wait for the default capacity.
- **The session keeps the approval with the work,** in the work's rules file in `.sandbox` where agents share it. An
  approval for one piece of work needs no decision record entry, as
  [Records](records.md#what-outlives-a-session) sets out.

An approved run-slot total reaches the tooling as the count its slot commands take, as
[An approved count](#an-approved-count) sets out.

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

At most three heavy runs share the machine at once, across every project on it, and a fourth where
[the machine has room](#the-fourth-run-slot). A heavy run is any of:

- a gate;
- a whole test project;
- a browser suite;
- anything that starts database servers, browsers or an emulator.

A heavy run takes a slot through the [tooling's](../README.md#the-tooling) `Invoke-HeavyRun`, or, where it holds the
slot across steps of its own, such as a container's, through `Enter-RunSlot` and `Exit-RunSlot`. The tooling holds the
machine's slots in `~/.dev-workflows/slots`, in the machine's [Dev-Workflows home](../README.md#the-dev-workflows-home),
so the sessions of every project share the same slots.

- A session on an earlier release keeps its lower limits. One whose rules or skills name two run slots takes only the
  first two, as its tooling counts two, and one whose rules name no third agent runs at most two.
- A run that finds every slot taken waits for one to free.
- A heavy run nested in another in the same PowerShell, such as a script that takes its own slot run through
  `Invoke-HeavyRun { ./build.ps1 }`, runs in the other's slot. One in a process of its own or in a thread job takes a
  slot of its own, so a heavy run that waits on one holds two.
- A run of a few filtered checks against warm hosts takes no slot.
- A host kept running to serve, such as a development server, holds a slot while it starts: while it builds, starts
  its database servers and migrates. It takes the slot through `Enter-RunSlot` and frees it through `Exit-RunSlot`
  before it serves. A heavy run that drives the host, such as a browser suite, takes a slot of its own.

### The fourth run slot

The fourth slot is a fourth lock file in `~/.dev-workflows/slots`, beside the three, so every session of every project
shares it. A run on the tooling's default count takes it only when all three hold:

- the three regular slots are held;
- the run has waited at least 60 seconds;
- the machine has room.

The machine has room when, over the run's last 60 seconds of waiting, its processors were under three-quarters busy on
average, and at least a quarter of its physical memory is available. The tooling reads both on Windows and Linux.
On any other system, or where a reading fails, the machine has no room, and the run waits for a regular slot.

- **Each run that would take the fourth slot reads the machine first,** so the slot's availability is reassessed each
  time it's freed.
- **The wait shows it,** in the line the tooling writes once while a run waits, and `Get-RunSlot` lists the fourth
  slot with the three.
- **A run given an approved count takes no automatic slot,** so an approval never compounds with the exception.

### An approved count

An approved run-slot total reaches the tooling as the count `Invoke-HeavyRun`, `Enter-RunSlot` and `Get-RunSlot`
take, `-Count`:

```powershell
Invoke-HeavyRun -Count 5 { ./build.ps1 }
```

Every run takes the lowest free slot up to its own count, so the machine never holds more runs at once than the
highest count in use. Concurrent approvals never add up, and the highest one decides the machine's capacity.

### Earlier tooling

The run slots stay compatible with every earlier tooling. Tooling from `1.0.0-preview.26` on counts slots one to
three, and earlier tooling one and two. Neither opens the fourth slot's file, nor any file an approved count reaches.
A session on an earlier release therefore never takes more than its release allows, and the machine never holds more
runs at once than the newest tooling's limit. Only its `Get-RunSlot` leaves the fourth slot out of its list.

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
2. Each agent reviews its own diff before each commit. Where an item is risky, the primary session starts
   [the independent reviewer](#the-independent-reviewer) on the agent's branch once its checks pass, and the review's
   loop runs to its end, as [Reviewing a change](verification.md#reviewing-a-change) sets out. The reviewer counts
   toward the agents that [run at once](#resource-efficiency).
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
