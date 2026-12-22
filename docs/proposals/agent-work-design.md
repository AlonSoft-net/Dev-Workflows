# Agent work design

How Dev-Workflows builds the agent-work half of
[the standards for documentation and agent work](documentation-and-agent-work/Dev-Workflows-Documentation.md#part-ii-model-selection-context-and-resource-management):
which model does each job, the context each receives, how an independent review runs, and the capacity a session may
take beyond the default limits. It's written for the maintainer, who approves it, and for the sessions that build it
in `1.0.0-rc.4`, as
[the decision](../../DECISIONS.md#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup)
sets out. [The documentation standards design](documentation-standards-design.md) builds the proposal's other half.
Nothing in this design is built before it's approved.

The design is Part II of the proposal, as the maintainer wrote it, apart from the departures
[listed below](#departures-from-the-proposal).

## The roles

Every session and agent works in one of three roles. The role decides its model and its effort.

| Role | Does | Model | Effort |
| --- | --- | --- | --- |
| The primary session | Owns the result: design, decisions, implementation, orchestration, briefs, weighing findings, verification and integration, and everything the maintainer hears | Opus | Extra high (`xhigh`) |
| A delegated agent | Every assignment the primary session delegates, except an independent review or investigation: implementation, fixes, tests, refactoring, documentation, verification runs and investigating a defect | Opus | High |
| The independent reviewer | The reviews the review policy requires, security and architecture reviews, investigations of security, sensitive code and a regression in sensitive behavior, and verifying a fix made for one of its findings | Opus | High, or extra high where the review's risk calls for it |

- **The primary session is the session the maintainer started.** The agents it starts, and the agents they start, are
  its delegation tree.
- **The rules name the role, never the model.** The table above is the one statement of each role's model and effort,
  and it lives in [Agents](../agents.md). Every other rule, skill and brief names the role and links to it.
- **The table names each model by its family's alias,** `opus`, which Claude Code resolves to the newest model of
  that family, as it resolves `fable`. A newer generation of a family arrives with no change to Dev-Workflows. Only a role that moves
  to another family, or another effort, changes the table and the two agent definitions below, in one commit.
- **Sensitive code is code whose mistakes are hard to undo or expose something:** credentials and permissions,
  releases and publishing, and data migrations. Every other defect's investigation is a delegated agent's.

### Fable, on the maintainer's word

The independent reviewer runs on Opus, since Opus at high or extra high effort is often enough for the issue at hand.
Fable is used only in the reviewer's cases above, and only once the maintainer approves it for the task, as
[the decision](../../DECISIONS.md#the-independent-reviewer-runs-on-opus-and-fable-only-on-the-maintainers-word) sets out.

- **A session asks before it uses Fable,** with the work's other open questions: the case, why Opus isn't enough for
  it, and the task it's for.
- **An approval names its task and ends with it,** as an approved capacity does, and grants nothing else.
- **Fable runs as the independent reviewer,** through the reviewer's definition with Fable named for that one agent,
  under every restriction below, and one Fable instance at a time to a primary session.

### How the roles are started

- **The primary session's model and effort are the maintainer's setting,** chosen as the maintainer starts the session.
  Dev-Workflows ships no setting for them.
- **Dev-Workflows ships two agent definitions,** Claude Code's subagent files, and a session starts each role through
  its definition rather than by naming a model:
  - `dev-workflows-delegated-agent`, with the delegated agent's model and effort, and every tool a subagent has;
  - `dev-workflows-independent-reviewer`, with the independent reviewer's model and effort, and the tools set out in
    [its restrictions](#the-independent-reviewers-restrictions).

  Each definition's body is a short statement of its role's rules, for the agent that runs it, and links to Agents.

### Effort follows the role

The rule that matched effort to a task's complexity, "low for a typo … high for architecture and security", gives way
to the roles. The role fixes the model and the effort. The task's complexity and risk decide who does the work and
how it's verified:

| Task | Who does it | How it's verified |
| --- | --- | --- |
| A typo, a name, a style | The primary session, directly | Its own diff review |
| A small bug fix | The primary session, directly | Its own diff review and the probe that proves the fix |
| A feature | The primary session, directly, or delegated agents for large independent parts | Its affected set, and the independent reviewer, since it adds a feature |
| Architecture, security | The primary session | The independent reviewer |

Working directly stays the default. A delegated agent is started only for a clear, material benefit, as
[Resource efficiency](../agents.md#resource-efficiency) keeps.

## The independent reviewer's restrictions

The independent reviewer investigates and reports. It identifies defects, vulnerabilities and weaknesses, challenges
assumptions and decisions, examines code and tests, establishes reproduction steps and evidence, says what a correct
solution must guarantee and what verification is missing, and verifies that a fix resolves its finding.

It never:

- changes source code, tests, documentation or a project's configuration, or applies a patch;
- commits;
- starts an agent, or delegates work;
- makes a decision on the primary session's behalf.

### How they hold

| Restriction | Held by |
| --- | --- |
| No file-editing tool | The definition's tool list: it lists Read, Grep, Glob, the shells and Skill, and leaves out Edit, Write, NotebookEdit, Agent and every publishing tool |
| No agent of its own | The definition's tool list, which leaves out Agent |
| Nothing changed or committed through a shell | The rule, stated in the definition's body and in Agents: the shell runs reads, checks and probes, and a probe's files go in `.sandbox` |
| Fresh context | The definition: a definition's agent starts fresh, and it's never started as a fork |

Claude Code checks a subagent against the tools its definition lists, so the first two hold whatever the brief says.
A shell can write files, and Claude Code's permission rules match a command's text, which its documentation says isn't
a security boundary. The shell's restriction is therefore a rule, as every permission is. Whether the reviewer gets a
shell at all is [an open question](#open-questions).

### Who starts the reviewer

- **Only the primary session starts the independent reviewer.** A delegated agent that needs a review or an
  investigation reports it to the primary session. The reviewer starts none, through its tools.
- **The one-Fable limit therefore holds across the whole delegation tree,** counted in one place. A reviewer counts
  toward the session's agents, and no extension of capacity raises the Fable limit.
- **Several reviews run one after another,** or combined into one assignment where they're related.

## Context

Each role receives the context its assignment needs, as the proposal's table sets out, and [Agents](../agents.md)
states it in full.

- **The primary session works in its own context,** for design, architecture and the work it does directly.
- **A delegated agent gets a focused brief:** the approved design, the requirements and the decisions recorded for its
  area, or, for a defect, its symptoms, reproduction steps and evidence, or, for a fix, the accepted finding and its
  evidence. The work's rules file and the agent's brief carry it, as
  [the orchestrating skill](../../.claude/skills/dev-workflows-orchestrating/SKILL.md) describes them.
- **The independent reviewer starts fresh,** with a brief that never suggests its conclusion. It gets what's reviewed,
  the intended behavior, the requirements and contracts, the decisions recorded for the area, the files and changes,
  and the review's boundaries. A security review adds the security boundaries and the behavior expected at them. A
  fix's verification gets the original finding, its reproduction steps, the expected behavior and the change.

## Reviews

The review policy keeps its trigger: a risky change gets an independent review before it lands, as
[Reviewing a change](../verification.md#reviewing-a-change) sets out. The independent reviewer performs it, and the
loop runs to its end before the change lands:

1. The primary session, or the delegated agent that made the change, reviews its own diff before each commit.
2. The primary session briefs the independent reviewer, which reports its findings.
3. The primary session weighs each finding on its evidence, and accepts it, accepts part of it or dismisses it. A
   dismissal gives its technical reason and evidence. A partial acceptance says which part holds.
4. A delegated agent implements and tests each accepted fix. Where a finding needs an architectural decision, the
   primary session takes it, within the maintainer's approval rules.
5. The independent reviewer verifies each fix. The reviewer that made the finding is continued for it where it's still
   available, since it already holds the finding, and a fresh one gets the finding otherwise.
6. A disagreement that code, documents, reproduction or a check can't settle goes to the maintainer, who decides it.

- **Either side may be wrong.** The reviewer may challenge a fix or a dismissal, and neither side holds to a
  conclusion because it reached it first.
- **A finding counts as fixed only once verified.** The work is complete once every accepted finding is fixed and
  verified, and every disagreement settled.
- **Each finding gives what a fix needs,** without repeating the investigation: the issue, its severity and impact,
  the files and locations, the conditions it occurs under, the evidence and reproduction steps, the expected behavior,
  what a correct solution must guarantee, and the verification it needs.
- **The task's report names the review:** who reviewed, what they found, and what was done about each finding, as
  [When a task ends](../reporting.md#when-a-task-ends) sets out. Evidence a public record mustn't hold, such as a
  vulnerability's, is kept as the project's security policy says. What the records hold beyond the report is the
  documentation standards' part.

## Capacity

| Resource | Default | Automatic exception | Beyond that |
| --- | ---: | ---: | --- |
| Agents to a session | 2 | 3 | The total the maintainer approves |
| Run slots on the machine | 3 | 4 | The total the maintainer approves |
| Fable instances to a primary session | None | None | 1, for a task the maintainer approves it for |

A session plans around the defaults. Free capacity is never itself a reason to start an agent or a heavy run, and a
session releases an exception's capacity once it's done with it.

### The third agent

A session may run a third agent of its own, without asking, where its benefit justifies its context and its model
usage: an independent review that would otherwise hold the work, an unrelated failure to investigate, or another
independent task that shortens the work materially. The third agent keeps every rule, the Fable limit included.
Nothing records or counts it but the session.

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
- **The wait shows it,** in the line the tooling already writes once while a run waits, and `Get-RunSlot` lists the
  fourth slot with the three.
- **A run given an approved count takes no automatic slot,** so an approval never compounds with the exception.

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
  approval for one piece of work needs no decision record entry, as [Records](../records.md#what-outlives-a-session)
  sets out.

An approved run-slot total reaches the tooling as the count `Invoke-HeavyRun` and `Enter-RunSlot` already take,
`-Count`. Every run takes the lowest free slot up to its own count, so the machine never holds more runs at once than
the highest count in use. Concurrent approvals never add up, and the highest one decides the machine's capacity, as the
proposal asks.

## Compatibility

Every project stays in compliance whichever release it follows, and takes the roles, the reviews and the exceptions up
once it takes `1.0.0-rc.4`.

- **What a project takes with its release is a project rule:** the roles, the reviewer's restrictions, the context, the
  review loop and the request for capacity. They're in `1.0.0-rc.4`'s project rules, skills and agent definitions, so
  a project on an earlier release keeps its own.
- **The machine rules carry only the limits the machine shares,** the agents to a session and the run slots, and they
  reach every project on the machine. A session on an earlier release keeps that release's lower limits, in one note
  that takes in the two-slot note. The machine rules' bullets read:

  > - **Run at most two agents of your own at once,** and a third where its benefit justifies it, as Agents sets out.
  >   More waits for the maintainer's word. Every session's agents share the machine's run slots.
  > - **Take every heavy run through one of the tooling's run slots,** such as through `Invoke-HeavyRun`, so no more
  >   than three share the machine across every project, and a fourth only where the tooling finds the machine has
  >   room. More waits for the maintainer's word. A heavy run is …
  > - **A session on an earlier release keeps its lower limits:** one whose rules or skills name two run slots takes
  >   only the first two, as its tooling counts two, and one whose rules name no third agent runs at most two.

- **The run slots stay compatible with every earlier tooling.** Tooling from `1.0.0-preview.26` on counts slots one to
  three, and earlier tooling one and two. Neither opens the fourth slot's file, nor any file an approved count reaches.
  A session on an earlier release therefore never takes more than its release allows, and the machine never holds more
  runs at once than the newest tooling's limit. Only its `Get-RunSlot` leaves the fourth slot out of its list.
- **The agent definitions reach a project as the skills do,** installed by `Install-Instructions.ps1 -Project` into the
  project's `.claude/agents/`, with the same outcomes and digests. Claude Code prefers a project's definition to a
  user-level one of the same name, so none is installed at the user level.

## Where each part is stated

Each rule is stated in full once, and every other place states it in a sentence and links there.

| Part | Stated in full in | Stated short in |
| --- | --- | --- |
| The roles and each role's model and effort | [Agents](../agents.md), a section of its own | The project rules, the orchestrating skill, the agent definitions |
| The reviewer's restrictions and its limit | Agents | The project rules, [Permissions](../permissions.md), the reviewer's definition |
| Context | Agents | The orchestrating skill's brief, the verifying skill's reviewer brief |
| The review loop and weighing findings | [Reviewing a change](../verification.md#reviewing-a-change) | The project rules' Verifying, the verifying skill, the reviewer's definition |
| Capacity: limits, exceptions, requests, approvals | Agents, in Resource efficiency and The machine's budget | The machine rules, the project rules, [Reporting](../reporting.md#asking), Permissions, the orchestrating skill |
| The fourth slot's conditions | The machine's budget | The tooling's help, the README's tooling section |

## What changes in Dev-Workflows

- `instructions/machine.md`: the agents and run-slot bullets and the earlier-release note, as
  [Compatibility](#compatibility) gives them.
- `instructions/project.md`: Resource efficiency names the roles in place of the effort rule, the reviewer's
  restrictions and capacity; Verifying names the review loop.
- [Agents](../agents.md): sections for the roles, the reviewer's restrictions, context and capacity; Resource
  efficiency's effort table gives way to the roles' table; The machine's budget gains the fourth slot and an approved
  count; Landing several agents' work names the reviewer's role.
- [Verification](../verification.md): Reviewing a change gains the loop, the reviewer's brief and the weighing of
  findings; Resources names the fourth slot.
- [Permissions](../permissions.md): capacity beyond the exceptions waits for the maintainer's word, and more capacity
  grants no permission.
- [Reporting](../reporting.md): Asking names the request for capacity.
- [The development cycle](../development-cycle.md) and [its design](../development-cycle-design.md): the machine
  rules' limits read as above.
- `.claude/skills/dev-workflows-orchestrating/SKILL.md`: starting each role through its definition, the limits, the
  approved count, and where an approval is kept.
- `.claude/skills/dev-workflows-verifying/SKILL.md`: starting the reviewer, its brief, a finding's contents, weighing
  findings and verifying a fix, and the fourth slot.
- `.claude/agents/`: the two agent definitions, new.
- `modules/Machine.psm1`: `Enter-RunSlot` takes the fourth slot under its conditions, `Get-RunSlot` lists it, and the
  help of all three slot commands names an approved count. Its tests pin the machine's readings, so no case depends on
  the machine's load.
- `commands/Install-Instructions.ps1`: installs the agent definitions with the skills.
- `build.ps1`: its map has `.claude/agents/` reach the checks the skills reach, and its link check reads the
  definitions' links at the release.
- The README: the tooling's slots and the instructions a project installs.
- The changelog's `1.0.0-rc.4` entry, and the decision record's entry for this design.

## Departures from the proposal

- **The rules name roles, and the role's table names each model by its family's alias,** rather than naming Opus and
  Fable throughout. The rules then stay true when a newer generation arrives.
- **Only the primary session starts the independent reviewer.** The proposal bars a delegated agent from starting one
  to get around the limit. Barring it outright lets the primary session count the limit alone, with nothing to track
  across the tree.
- **The independent reviewer runs on Opus, and Fable only on the maintainer's word,** in the reviewer's cases, as
  [the decision](../../DECISIONS.md#the-independent-reviewer-runs-on-opus-and-fable-only-on-the-maintainers-word) sets out. The proposal gave every
  independent review to Fable.
- **Sensitive code is named:** credentials and permissions, releases and publishing, and data migrations. The proposal
  leaves it open, and the reviewer's cases need it.
- **The fourth slot's room is a stated threshold,** under three-quarters busy and a quarter of memory free, read on
  Windows and Linux. The proposal leaves "sufficient" open, and the tooling needs a number to read against.
- **A fix's verification continues the reviewer that made the finding** where it's still available, which keeps the
  one-reviewer limit and spares a second reading of the same code.
- **The machine rules carry only the shared limits.** The roles, the reviews and the requests are project rules, so a
  project takes them up with its release, as the freeze and the decision require.

## Turned down

- **A hook that caps the reviewers or filters the reviewer's shell commands:** a project's hook runs only once its
  folder is trusted, a command filter matches text and isn't a boundary, and the cap already holds by who may start
  the reviewer.
- **Shipping the primary session's model and effort as a project setting:** a project's settings are its own, and the
  maintainer chooses the primary session's model as they start it.
- **A setting or an environment variable for an approved run-slot total:** the slot commands already take a count, and
  a setting would outlast the approval it carries.
- **A record of the third agent or the fourth slot:** each lasts a run or a task, and the session or the slot's file
  already knows it.
- **A user-level copy of the agent definitions:** it would reach projects on earlier releases, which a project's own
  copy doesn't.
- **A check that the documents' role table and the definitions agree:** they change together in one commit, which
  review reads.

## Open questions

These are for the maintainer, each with its recommendation.

1. **Does the independent reviewer get a shell?** With one, it runs probes and the checks that verify a fix, and the
   rule holds it to reading. Without one, Claude Code holds it read-only, and every reproduction and verification run
   is a delegated agent's. *Recommended: the shell,* since independent verification means running the probe itself,
   and the rule already holds every session's permissions.
2. **Who fixes an accepted finding in work the primary session built directly?** The proposal gives every accepted fix
   to a delegated agent. *Recommended: the primary session fixes it directly where delegating brings no material
   benefit,* as working directly stays the default, and the reviewer still verifies the fix. The design changes in one
   step of the loop if this is approved.
3. **Is the fourth run slot built?** It adds a reading of the processors and memory on two systems, and tests that pin
   it, to the slot code every project uses. It gains a heavy run's start where the three running ones leave the
   machine idle, such as a browser suite waiting on its pages. *Recommended: build it, as above,* since a reading that
   fails falls back to the three slots, and its cost stays in one function.
