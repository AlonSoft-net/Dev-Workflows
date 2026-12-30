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
| No file-editing tool | The definition's tool list: Read, Grep, Glob and the shells, and no Edit, Write, NotebookEdit, Skill, Agent or publishing tool |
| No agent of its own | The definition's tool list, which has no Agent, and no Skill, since a skill can run in a forked subagent |
| Nothing changed or committed through a shell | The rule, in the definition's body and here: the shell runs reads, checks and probes, and a probe's files go in `.sandbox` |
| Fresh context | The definition: a definition's agent starts fresh, and the reviewer is never started as a fork |

Claude Code holds a subagent to the tools its definition lists, so the first two hold whatever the brief says. A shell
can write files, and Claude Code's permission rules match a command's text, which isn't a security boundary. The
shell's restriction is therefore a rule, as every permission is. The reviewer has a shell, since independent
verification means running the probe itself. It reads the skills it needs, their `SKILL.md` files, with Read.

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
tool for independent work, never the default. Each agent reads its context afresh, and every run it adds loads
[the machine](#the-machines-budget).

- **A session works directly by default.** It starts an agent only where the agent brings a clear, material benefit,
  such as:
  - a part of a feature that's independent of the session's next step, and large enough to repay its brief, its
    reading and its hand-back, as [A feature built in stages](#a-feature-built-in-stages) sets out;
  - a review that must not be anchored on the session's own reading.
- **A session never waits idle on an agent while approved work remains.** It goes on with the feature's next part, or
  with other approved work, and takes up each hand-back when it comes.
- **A session runs at most two agents of its own at once,** and a third where [Capacity](#capacity) allows it. The
  agents of every session on the machine share it.
- **The role fixes the model and the effort,** as [The roles](#the-roles) sets out. The task's complexity and risk
  decide who does the work and how it's verified:

  | Task | Who does it | How it's verified |
  | --- | --- | --- |
  | A typo, a name, a style | The primary session, directly | Its own diff review |
  | A small bug fix | The primary session, directly | Its own diff review and the probe that proves the fix |
  | A feature | The primary session, directly, or delegated agents for the parts that repay them | Its affected set at integration, and one independent review of its parts as a batch, since it adds a feature |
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
| Fable instances to a primary session | None | None | 1, for a task the maintainer approves it for |

A session plans around the defaults. Free capacity is never itself a reason to start an agent or a heavy run, and a
session releases an exception's capacity once it's done with it. It starts agents only as far as the machine carries
them, since an agent's heavy runs wait while the machine is short rather than shortening the work.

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

- the total it asks for, and how much that adds;
- why the capacity it has isn't enough, and what it gains;
- how long it needs it.

The maintainer's answer sets a total for a task, a session or a time:

- **An approved total is the whole capacity,** never added to an automatic exception.
- **More agents never bring Fable.**
- **More capacity grants no permission.** Every other rule holds.
- **It ends with its task, session or time,** and changes no standing rule. Agents working under it then finish,
  and new ones keep to the default.
- **The session keeps the approval with the work,** in the work's rules file in `.sandbox` where agents share it. An
  approval for one piece of work needs no decision record entry, as
  [Records](records.md#what-outlives-a-session) sets out.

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

- **It fixes its items and nothing else,** and runs the checks they reach: its
  [inner loop](verification.md#the-inner-loop) and the targeted checks of its items while it works. It runs no
  affected set of its own, since [integration](verification.md#integration) runs the combined set once its branch is
  on the integration branch.
- **It proves each fix by a forced failure,** the failure seen before the fix and gone after it, as
  [Verification](verification.md#a-failure) sets out. It proves each once, before it lands, and never again after a
  rebase.
- **A fix runs in minutes,** through the loop [Verification](verification.md#a-fix-runs-in-minutes) sets out: a
  branch for the one fix, the smallest probe that shows the bug, the fix proven by it, and the checks the change
  reaches. A fix that goes over its budget is reported with why, never answered by widening the run.
- **A failure outside its items goes to the orchestrator,** with the probe that shows it. Another agent investigates
  it apart, in a worktree of its own, so the agent's own work isn't held. The failure holds the agent's work only
  where it invalidates the agent's own checks.
- **A follow-up goes back to the agent that did the work,** once it has reported: what it left of its items, and the
  defects it found beside them. Its context is warm, where a fresh agent spends its first minutes reading the rules,
  the skills and the code. A follow-up that needs a reading not anchored on the agent's own goes to another.
- **It works in a [worktree slot](#worktree-slots)** of its own.

## A feature built in stages

One session builds a feature by default, in increments, its MVP first, as
[Work in increments](development-cycle.md#work-in-increments) sets out. An agent takes a stage of it only where the
stage repays what an agent costs, and the stages built side by side are verified once:

1. **The session maps which stages build on another stage's code.** A stage its own next step depends on stays with
   the session. It starts an agent on a stage that builds on none only where the stage is large enough to repay its
   brief, its reading and its hand-back, as far as [capacity](#capacity) carries, each on a branch of its own from
   the feature's integration branch. A stage that builds on another starts once that stage is on the integration
   branch.
2. **The session goes on with its own stage, or with other approved work, while the agents work,** and takes up each
   hand-back when it comes. It never waits idle on an agent while approved work remains.
3. **Each stage's code and its tests are written first,** then run once, and fixed until they pass.
4. **The stages are verified together** in [integration](verification.md#integration), and are fixed until the
   combined result's affected set passes.
5. **One independent review covers the feature's parts as one batch,** before the integration branch lands, with
   focused tests on its sensitive paths. It's the review the feature's risky change needs, so no stage is reviewed
   apart.
6. **The feature's records are written last,** once the combined set passes, in a commit on the integration branch:
   its changelog lines, its decisions and its requests' answers. The roadmap's state reaches `dev` as it changes, as
   [Landing several agents' work](#landing-several-agents-work) sets out.

An estimate follows the pace the project's history measures, through the tooling's `Measure-WorkTime`, never a
padded guess for each stage.

## The machine's budget

A heavy run starts once the machine has room for it, across every project on it. A heavy run is any of:

- a gate;
- a whole test project;
- a browser suite;
- anything that starts database servers, browsers or an emulator.

A heavy run goes through the [tooling's](../README.md#the-tooling) `Invoke-HeavyRun`, which reads the machine's load
before the run starts. The machine has room when, over a five-second reading, its processors were under three-quarters
busy on average, and at least a quarter of its physical memory is available, or 4 GB where a quarter is more. While the
machine is short, the run waits and reads it again, so each run starts as soon as the machine has room for it, and none
holds a place another waits for.

- **The wait shows it,** in the line the tooling writes as a run starts waiting, and again every five minutes while it
  waits, which gives the processors' share and the memory available, each beside where a run starts. The wait lasts
  while the machine is short, however long that is.
- **A run that waited reads the machine again before it starts,** after a random 0, 5, 10 or 15 seconds once it
  finds room, and starts where it still has room. A run whose reading starts after another run started reads that
  run's load, so runs that waited together mostly start apart.
- **The tooling reads the load on Windows and Linux.** On any other system, or where a reading fails, the run starts
  at once and says why.
- **A heavy run nested in another starts at once,** such as a script that runs its own heavy runs, run through
  `Invoke-HeavyRun { ./build.ps1 }`, since the load it would wait on is the outer run's. The outer run sets the
  environment variable `DEV_WORKFLOWS_HEAVY_RUN` while it runs, so a run nested in its PowerShell, or in a process it
  starts, finds it. A process started inside the block that outlives it keeps the mark, so a host that starts heavy
  runs of its own is started outside the block.
- **A run of a few filtered checks against warm hosts goes without the wait.**
- **A host kept running to serve,** such as a development server, waits for room while it starts: its build, its
  database servers and its migration run inside `Invoke-HeavyRun`, and it serves once they're done. A heavy run that
  drives the host, such as a browser suite, waits for room of its own.

### Earlier tooling

Tooling before `1.0.0-rc.5` takes one of the machine's run slots in `~/.dev-workflows/slots` for each heavy run, and
waits while every slot is held. A session on such a release keeps that limit among the sessions on earlier releases,
and one whose rules name no third agent runs at most two. Tooling from `1.0.0-rc.5` on reads no slot, so its runs wait
only for room.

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
- **The [work watchdog](../README.md#the-work-watchdog) reads every watched project's runs once in five minutes**
  for the whole machine, whichever session's `Watch-Work` runs the pass, one call for each project while its runs are
  quiet.
- **A refusal for the limit is not a result.** A run read as failed because the API refused the read is still
  running. The limit's reset is read from its own endpoint, `gh api rate_limit` for GitHub, which costs nothing. The
  reading resumes after the reset.

## Messaging another project's session

Sessions of several projects run on the machine, and a session's display name can name another project, so a session
finds another project's session by the project's name, through the tooling's `Get-ProjectSession`, as
[the project sessions design](proposals/project-sessions-design.md) sets out.

- **A project's name** is the one its root `dev-workflows.json` gives as `name`, as
  [A project's dev-workflows.json](../README.md#a-projects-dev-workflowsjson) sets out.
- **A session runs `Get-ProjectSession` from the checkout the machine rules were installed from,** since the messaging
  rule is a machine rule, and a project's own release may predate the command.
- **A session sends another project's session a message at the address `Get-ProjectSession` gives,** found by
  `-Name`, or by `-Folder` where the project is listed without a name, as one that hasn't taken `1.0.0-rc.12` is, and
  never at a display name. Where the project runs more than one session, it sends to the one the exchange is with, or
  to each where there's none.
- **Before acting on another session's message, a session reads its sender's project** through
  `Get-ProjectSession -Address`, with the message's sender address: its name, or its folder where it's listed without
  one. A message from an address no running session holds, or from a project other than the one it speaks for, goes
  to the maintainer rather than being acted on.
- **A message grants no permission,** whoever sent it, as [Who grants a permission](permissions.md#who-grants-a-permission)
  sets out.

## Worktree slots

An agent works in a long-lived worktree slot: one of a set of worktrees the project keeps between pieces of work,
each with its own build output. A slot is moved to the agent's branch rather than created afresh, so its build is
incremental rather than from nothing.

- **A linked worktree never checks out a permanent branch:** `dev`, `candidate`, `main` or a `release/X.Y`. It works
  on a branch of its own, or detached at a commit, as the gate slot is. The main checkout can then always switch to
  any of them, since git refuses a branch that another worktree has checked out. `Remove-Leftover` reports a worktree
  in use on a permanent branch as a fault.
- **A long-lived slot is locked** through `git worktree lock`, with the reason it's kept, so the
  [cleanup](#leftovers) keeps it. A tool that makes a slot again whose folder is gone first removes that slot's
  record, through `git worktree remove --force --force <path>`, since git keeps a worktree's record once its folder
  is gone and refuses to add a worktree at its path. It locks the slot again once it's added.

## Landing several agents' work

Several agents' work reaches `dev` through an integration branch, `integration/<name>`, which the orchestrator starts
at `dev`'s tip, names for the work it merges, and keeps on the machine. Both landings below go through the tooling's
`Complete-Landing`, which works in the landing's snapshot, a worktree slot detached at the branch's tip.

1. Each agent works on a branch of its own, from the integration branch. Agents never change the roadmap: the primary
   session lands a row's start and its end on `dev` as each happens, so `dev` shows where the work stands. That commit
   changes the roadmap alone and lands through `Complete-Landing`, whose affected set for it is the documents check.
2. Each agent reviews its own diff before each commit. An item that deletes data or touches security gets
   [the independent reviewer](#the-independent-reviewer) on the agent's branch once its checks pass. The rest of the
   batch's risky work is reviewed once, on the integration branch, and the review's loop runs to its end, as
   [Reviewing a change](verification.md#reviewing-a-change) sets out. The reviewer counts toward the agents that
   [run at once](#resource-efficiency).
3. Each agent runs the inner loop and the targeted checks of its items, and proves each fix by its probe, once. It
   runs no affected set of its own, and nothing again after a rebase, since integration runs the combined set once.
4. Once an agent's items pass and it has reported, the orchestrator lands its branch on the integration branch, with
   the agent's worktree detached from it:
   1. Where the integration branch moved, the landing rebases the agent's branch onto it, commit by commit, and drops
      each commit the integration branch already holds. A conflict refuses the landing, naming its files: the branch
      is rebased onto the integration branch, its conflicts resolved, and the landing runs again.
   2. It builds each commit whose build inputs the rebase changed, where no recorded pass covers them.
   3. It fast-forwards the integration branch and removes the agent's branch. It refuses where a working tree has the
      integration branch checked out.
5. Once every agent's branch is on it, the orchestrator lands the integration branch on `dev`, which runs
   [integration](verification.md#integration): the combined result's affected set, in the snapshot, counted from the
   merge base with `dev`. The independent reviewer reads the batch's risky work meanwhile. Its fixes join the branch,
   the review is recorded once its loop ends, and the landing runs again, where each check a recorded pass covers
   skips.
6. `dev` fast-forwards to the branch's tip once a pass covers every check the machine runs, and a record of each
   review and walk the batch needs covers every path it holds, at the content the tip holds. The landing removes the
   branch, and the local `dev` follows where nothing local is lost. Where `dev` moved meanwhile, the landing rebases the
   branch onto it, builds each rewritten commit whose build inputs changed, and runs the rebased tip's set. Where `dev`
   moves while the landing runs, the push refuses, and the landing runs again.
7. The primary session moves the work's row to the roadmap's On dev in the commit that follows the landing, with its
   model time.

A failure at integration goes back to the agent whose change reaches the failing check, as the set names the changed
paths that reached it, reproduced in a [probe](verification.md#a-failure), and is never studied by running the set
again. An open item of an agent's report that isn't a defect in the approved work goes to the maintainer's list, never
into another round of agents.

## Leftovers

A leftover is something a project's sessions made that no work needs any longer and that holds nothing unsaved. The
[tooling's](../README.md#the-tooling) `Remove-Leftover` finds a project's leftovers and removes them: the items in
each working tree's `.sandbox`, the local and remote branches, and the worktrees, and the release checkouts no install
pins in the machine's Dev-Workflows home.
[The cleanup design](proposals/cleanup-design.md) and [the work registry design](proposals/work-registry-design.md)
give the reason for each rule.

A project's sessions clean up what they created, and leave another project's resources to that project's sessions,
since only they know whether work still needs them:

- **A container, a volume or a network** a project's sessions or agents created, and **an image they built**, is
  removed by any of its sessions once no work needs it, on its own, as [Permissions](permissions.md#on-its-own) sets
  out. The session removes each by name, never through a prune across the machine.
- **A resource is the project's** only where its name, its labels or the project's records show it, such as a name
  or a label the project's own scripts give it. One nothing shows is treated as another project's, and goes to the
  maintainer where no project is shown.
- **A resource another running session or agent of the project uses** stays until that session releases it. A
  session asks the project's other running sessions before removing one they may use.
- **A pulled image** is shared, since any project may use it, and stays until the maintainer decides.
- **Another project's resource** is that project's sessions' to remove. A session asks that project's session, or
  the maintainer where that project has no session running, rather than removing it.
- **The `.sandbox` items** go through the work registry and `Remove-Leftover`, as the rest of this section sets out.

### When it runs

- **A session runs `Remove-Leftover` in its project as it starts,** beside its check of the CI watcher. No work of its
  own is in progress then, and the leftovers of every earlier session are there to find. An agent another session
  started doesn't run it, since its orchestrator's work is in progress around it. The maintainer may run it at any
  time.
- **A project's first run is with `-WhatIf`,** once it takes `1.0.0-rc.4`. The session first marks what the project
  keeps and locks its worktree slots, then shows the maintainer the one list. The session writes the maintainer's
  word on that list into the project's decision record, and runs without `-WhatIf` only where that record holds it.
  Every later run needs no ask, as [Permissions](permissions.md#on-its-own) sets out.
- **`-WhatIf` lists what it would remove and what it keeps,** each with its reason, and removes nothing. It still
  fetches the remote, without pruning, so the fetch moves the remote's tracking references as any fetch does.
- **It acts on one project, and on the machine's Dev-Workflows home:** the repository its working directory is in, its
  worktrees and their `.sandbox`, the remote `dev` tracks, and the home's [release checkouts](#release-checkouts). It
  never touches another project's files, anything else in the home, or another remote. It reads
  the remote once, in one fetch, and with `-WhatIf` once more, in that fetch's dry run. It reads the open pull
  requests in one call, within [the shared API limits](#shared-api-limits). It needs git 2.41 or later.
- **The session's report names only what needs the maintainer:** each sensitive leftover it removed, and each fault it
  found, such as a worktree on a permanent branch. What it removed otherwise is trivia.

### What's a leftover

Every rule but the branches' shares one measure, the window: seven days in which nothing wrote to the thing.
Work in progress writes to what it uses, so a thing untouched for the window belongs to finished work. A branch has a
retention of its own instead, set out below.
A file's time is the later of when it was last written and when it was made, since an extraction or a copy can give
it a write time in the past.

- **An item** is an entry at the top of a working tree's `.sandbox`: a folder, a file, a link or a clone. In `tmp`,
  `logs`, `probes`, `clones` and `worktrees`, each entry is an item of its own. An item is a leftover once the window
  has passed since the latest of its registration, its last hold's end, its work's completion, anything in it written,
  and on Linux and macOS its top's status change, unless a session holds it or it's kept, as
  [Work items](#work-items) sets out. A folder with a `.git` file whose git folder isn't its repository's common one
  is a linked worktree, at any depth. One git lists for this project is decided by the worktree rule, even under a
  linked folder, and an item that holds any other stays.
- **A local branch** is a leftover when it's none of the [permanent branches](branches.md), no working tree has it
  checked out, is rebasing it, has a rebase that updates it or is bisecting from it, every commit on it is reachable
  from the remote's `dev`, and its retention has run 24 hours.
- **A remote branch** is a leftover when it's none of the permanent branches, every commit on it is reachable from
  `dev`, its retention has run 21 days, and no open pull request has it as its base, or as its head from the same
  repository. The remote-tracking references to what the remote no longer has are pruned.
- **A branch's retention** starts at the later of when its tip became fully merged into the remote's `dev`, as the
  reflog of the remote's `dev` shows it, and when the branch last moved, so a move starts it again. A tip counts as
  merged from an entry only where every later entry holds it too, so one a rewind took off `dev` counts from its
  return. Where no entry of that reflog is as old as the retention, the oldest entry that holds the tip, the first
  recorded observation of the merged state, stands for when it merged, and the branch stays. Where the remote's `dev`
  has no reflog that reaches where it stands, every branch stays, and so does a branch with no reflog of its own. A
  local branch and the remote branch of the same name are each judged on their own, and a branch whose commits reached
  `dev` only as equivalent patches stays until a session removes it.
- **A linked worktree** is a leftover when it isn't locked, it holds no change and no file git doesn't ignore, every
  commit its `HEAD` reaches is on the remote, or on its `dev` as an equivalent patch, nothing was committed, checked
  out or staged in it within the window, nothing in it was written within the window, no repository nested in it
  holds unsaved work, its `.sandbox` holds nothing that stays, no session holds it, and its last hold didn't end
  within the window. The tooling's folders in its `.sandbox` are read as its content is, for their times, their
  repositories and their secrets. Its secrets are named as an item's are. One whose `HEAD` names no commit stays. The
  main working tree is never removed.
- **A worktree's record whose folder is gone** is removed on its own where every commit its `HEAD` reaches is on the
  remote and its record shows nothing committed, checked out or staged within the window, since the folder may have
  been moved by hand. A record that a worktree in a `.sandbox` still uses stays as a fault, naming
  `git worktree repair` as the remedy.
- **A release checkout** in the machine's Dev-Workflows home is a leftover when no install pins its release, as
  [Release checkouts](#release-checkouts) sets out.

### What's kept

- **An item with a `.keep` file at its top is kept whole.** The file's first line says what needs it, such as "the
  clone the release commands use". A session makes an item meant to outlive its task through
  `New-WorkItem -Persistent`, which writes its `.keep`.
- **A link is kept by a file beside it,** named for the link with `.keep` after it, since a file at a link's top is
  in what it links to. Its reason names the link and where it leads. A `.keep` file at the top of what it links to
  keeps it too.
- **A `.keep` file at the top of an entry folder keeps the folder whole,** as an item of its own. At the top of
  `worktrees`, it keeps the folder's other entries, and each worktree keeps its own rule.
- **A file that must outlive its task lives in a kept folder,** since a loose file can't hold a marker.
- **The folders the tooling writes and reads again are kept whole without a marker:** `tools`, `gate`, `upgrade` and
  `packages`.
- **A pre-test's package folder is kept while its consumer's folder is there and reads it.** In the main working tree's
  `.sandbox/packages`, a folder with a `.consumer` file at its top is an item of its own. It stays while the folder the
  file's first line names is there, in the main working tree or a worktree git lists, and no later pre-test of that
  consumer and tool replaced it. It's a leftover by the item rule once that folder is gone or a later pre-test replaced
  it, as [the cleanup design](proposals/cleanup-design.md#in-sandbox) sets out.
- **A locked worktree is kept,** as a [worktree slot](#worktree-slots) is.
- **A tracked file no longer needed is removed by a commit,** never by the cleanup. A test or a probe goes in the
  commit that removes what it covers.

### Release checkouts

The machine's Dev-Workflows home holds a checkout of each release a project or the machine rules follow. A checkout is
its release's tag cloned, so one no install pins any longer is a leftover, and a session that needs it again clones it
as its rules say.

- **A pin record names the releases something needs.** It's a file in the home's `pins` folder, written through
  `Set-ReleasePin`, that holds what needs the releases, `pinnedBy`, and the releases, `releases`. Its name is a
  digest of `pinnedBy`, so writing it again replaces it. A record stays until the maintainer removes it, so a project
  that's gone keeps its release's checkout.
- **The install command writes a pin record** for each folder it installs instructions in, a project's `.claude` or
  the machine rules' folder, naming the release installed there, so the record follows the folder's release.
- **The automation sync writes a pin record** as `the automation sync`, naming the release it runs from and each
  release a repository it keeps follows, since it reads their checkouts. A run that couldn't list an installation's
  repositories or read a repository's release keeps the releases the record already names.
- **A checkout is a folder at the top of the home named for a release's tag** that holds that release's `VERSION`.
  Nothing else in the home is read, and a link is never followed.
- **A checkout is a leftover where no pin record names its release,** nothing was made or written at its top within
  the window, and it holds nothing its release doesn't: no change, no file its release didn't ship, ignored or not, no
  branch, stash or note, no commit in a reflog that neither its tag nor its remote's branches hold, no other
  worktree, and a `HEAD` at its tag's commit. One whose own configuration names a filter command, which `git status`
  would run, stays without its status being read.
- **A checkout the running `Remove-Leftover` comes from, or that holds the session's location, stays.**
- **A pin record that can't be read keeps every checkout,** and so does any other failure reading the home. The run
  warns, naming it, and goes on with the project's own steps.
- **No checkout goes until the home's first listing is confirmed,** by the file `.confirmed` in the pins folder, whose
  first line records the maintainer's word on that listing. A `.confirmed` without a first line confirms nothing. An
  install from before `1.0.0-rc.5` wrote no pin record, so the first listing is where a release a project still pins
  shows as a leftover. Installing that project's release again from a later release's checkout writes its record.
- **One run at a time works on the home,** under a lock of its own beside the project's. A run that finds the lock
  held leaves every checkout, and warns.
- **A checkout is moved into the home's own `.removing` folder before it's removed,** and read again there, its pin
  records with it. A pin record written, or a write into it, as the run removes it moves it back. A remnant there is
  finished as a `.sandbox`'s is.

### The guards

Every removal passes all of these first. Where one fails, the thing stays and the command says why.

| Guard | What it protects | How it's read |
| --- | --- | --- |
| Unsaved git work | Changes, files git doesn't ignore, whatever the repository's configuration hides, and stashes. Any commit that any reference of a repository an item holds reaches, or any reference's reflog, `HEAD` and its own tracking references included, since the cleanup reads no remote but the project's, so those tracking references can't show a commit saved. A warning git gives as it reads those commits counts as one. A worktree's commits that no tracking reference the run read holds | git, in each repository an item holds, and in each worktree |
| A running process | A run, a server or an editor using the thing | The session doesn't work in it, and the system lets it be moved aside in one rename |
| Another session's work | Work in progress the command can't otherwise see | The window; a branch's retention; a branch checked out anywhere; a locked worktree; an open pull request |
| What the tooling needs | The tooling's own folders, the permanent branches, the main working tree | The module's list, and the rules above |
| What a session keeps | Anything meant to outlive its task, or that it uses | A `.keep` file, a hold in the work registry, or a worktree's lock |

- **A bare repository an item holds is a repository too:** a folder holding `HEAD`, `objects` and `refs` and no
  `.git`. It's read through its git folder, and it's unsaved while any branch or tag holds a commit its remotes don't,
  or while git refuses to read it. A scratch bare remote stays.
- **A repository's filter command keeps what holds it.** Where a repository's own configuration, or a file it
  includes, names a `filter.<name>.clean` or `filter.<name>.process` command, git status would run it, so the thing
  stays. Every repository's configuration is read before any status runs, since a status runs its submodules' filters
  too. The system's and the user's configuration are left out.
- **A thing is moved aside before it's removed,** into its `.sandbox`'s `.removing` folder, in one rename, under a
  name that gives the run's start. On Windows, the rename fails while any process holds a file in it or works in it,
  so that thing stays. A removal that stops partway leaves its remnant there, and the next run removes it, unless
  something wrote into it after the start its name gives: then it stays as a fault for the maintainer, as does a
  remnant whose name gives no start. Windows shows such a write by a file's write time or a folder's making, and
  Linux and macOS by a file's last status change.
- **A thing is read again once it's moved aside.** Where something in it was written after the run started, a `.keep`
  file is now at its top, a session now holds it, or a worktree is now locked, it's moved back and stays. A hold
  taken as it's moved finds it gone and fails, so a session never holds what the run removes. A worktree is read
  again with its `.sandbox`, past the changes the run made there itself, and stays where the read can't tell those
  from another process's.
  Where its path was made again meanwhile, it can't be moved back, so it waits in `.removing` as a `.kept` folder
  for the maintainer. Where it can't be renamed either, as while a process holds a file in it, a `.kept` file beside
  it marks it, and a later run leaves it there.
- **A branch is removed at the tip it was judged at,** in one step, once the run has read it again: a local branch's
  working trees and that its tip is still reachable from `dev`, and a remote branch's open pull requests. A remote
  branch goes in one atomic push whose leases name its tip and the remote's `dev` it was judged on, so it stays where
  either moved on the remote. One that moved meanwhile stays, and so does one a working tree checked out, started
  rebasing, put in a rebase's updates or started bisecting from meanwhile, one an open pull request took meanwhile, and
  one whose eligibility can't be read again. Its configuration goes with it. A branch that names another is removed
  itself, never the branch it names.
- **One run at a time works on a project.** A run holds a lock file in the main working tree's `.sandbox/.removing`,
  and a second run started meanwhile stops, naming it. Off Windows, a run denied access to the lock, as where a run
  on Windows holds it beside WSL, stops and says that a run on another system may hold it.
- **On Linux and macOS a rename succeeds while a process holds the folder,** so the window guards alone.
- **Who made a thing doesn't decide whether it goes.** Its maker's session has usually ended by the time the thing is
  found, and the guards protect what any session still uses.

### Work items

The work registry, `.sandbox/.registry`, records each item's registration, its identity, its holds and its
completions. The cleanup decides by what it records, so a session's use of an item keeps it, and a file's old time
can't make a new item look finished.

- **A session makes and holds its items through the tooling's commands.** `New-WorkItem` makes an item, registers it
  with its purpose and holds it, and `Enter-WorkItem` holds one that exists. `Complete-WorkItem` records its work
  completed, `Exit-WorkItem` releases a hold, and `Get-WorkItem` lists each item's state, changing nothing.
- **A hold keeps its item while the session's process runs:** in Claude Code the host process, and elsewhere the
  calling PowerShell. `-Until` gives a hold an end time instead, which a place with no machine ID, as most containers
  are, requires. A hold that can't be read, or that another place took, keeps its item as uncertain. Ending one whose
  place never comes back, through `Exit-WorkItem -Hold`, waits for the maintainer's word.
- **`Remove-Leftover` registers each item it finds,** so an item the registry doesn't know gets a full window from
  then, whatever times its files hold. It records the item's identity where the system confirms one: on NTFS and ReFS
  on Windows, and on Linux and macOS where the file system records a birth time. An item made again at a registered
  path, and one whose record is damaged or lost, is registered again with a new window, by the cleanup or by the
  command that holds it. A damaged or lost record's holds carry to the new record and stay in force. On a file system
  where no identity is confirmed, a registered item is uncertain and stays.
- **A reference clone `New-WorkItem -Clone` makes** holds no work of its own while its references and their reflogs
  reach no commit beyond those its record lists, and it holds no change, no file git doesn't ignore and no stash.
- **Paths are compared in the spelling the file system gives,** so two spellings of one item name one item, and two
  items whose names differ in case alone stay two on a volume that tells them apart.

### Sensitive data

Sensitive data is a credential, a private key, a certificate, or a browser's profile with its cookies and site data.

- **A session removes a secret it writes to disk once the step that needs it ends,** in the command that wrote it
  where it can, as it stops every process it starts. A tool that starts a browser gives it a profile of its own and
  removes it the same way.
- **A secret kept between tasks lives in a kept item** whose `.keep` says it holds one.
- **`Remove-Leftover` removes sensitive leftovers first and names each one,** so the session's report says where a
  secret was found. It recognizes them by their kind, their content or their name: a key file or a key store, a
  package registry's credential file, an environment file but not its template, a certificate that holds a private
  key, a `nuget.config` that gives `packageSourceCredentials`, a small data file whose name says it holds a secret,
  such as `api-token.txt`, and a folder that holds a browser's profile. A public key's name doesn't count: public
  just before its key, or public just after it at the name's end, as in `browser-tools-key.public.json`, where the
  key isn't an API, private, access or secret key. A thing it keeps once it has read it whole
  names its secrets too, and with `-WhatIf` so does an item a `.keep` file keeps.
