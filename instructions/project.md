# Project rules

These rules govern how a session works in a project that follows this release of
[Dev-Workflows](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/README.md), beside the machine
rules. Its documents, linked below, state each rule in full. The project's own `CLAUDE.md`
[names the release and imports these rules](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/agents.md#the-rules-and-the-instructions).
That file adds what's particular to the project, and wins where it's more specific.

## Skills

Read the matching skill before starting that kind of work.

| Skill | Read it before |
| --- | --- |
| `dev-workflows-documenting` | Writing or reviewing any document, record, comment or commit message's prose |
| `dev-workflows-verifying` | Building, testing, writing a test, reviewing a change, running a gate, or hunting a failure |
| `dev-workflows-orchestrating` | Splitting work among agents, or working as one of them |
| `dev-workflows-requesting` | Asking another project for a change, answering one, or testing or taking another project's release |

## Reporting

- **Report a failure at once:** a failed gate, a failed CI run, a run that didn't start, a CI watcher whose latest
  success is more than a day old. Read the project's latest CI runs as you start and after each push. Check the CI
  watcher as you start, through the tooling's `Test-CIWatcher`.
- **Watch the work in flight:** as you start, unless another session started you, run the tooling's `Watch-Work` in
  the background, and again each time it returns. Report each stall it returns at once, as a failure, and act on it
  where the work is yours. Declare a wait on another session's answer through `New-PeerWait`, and end it through
  `Complete-PeerWait` once the answer comes.
- **Let a long run show its own progress** in its own window, through the tooling's `Start-VisibleRun`, and give one
  notice when it ends. Never relay its milestones.
- **Carry an approved list out to its end** without asking before each item. Ask only for a decision the maintainer
  has to take: once, every open question together, each with a recommendation and marked as blocking or able to
  wait. Go on with other approved work while a decision waits. Never end on "Shall I…?" for a step the approved work
  covers; take it.
- **Carry out your own recommendations within the approved scope and your permissions,** rather than leaving them
  open. Build a follow-up that something else triggers so that it carries itself out, such as a check that fails in
  the commit where a temporary step has to go. Where a recommendation adds scope, changes an approved design, reverses
  a recorded decision or needs a permission you lack, take it to the maintainer with its reasoning and the solution
  you propose.
- **Raise a concern with a proposal** for what to do about it.
- **End a task with a report:** what changed, its commits, what the checks said, what the review found, each
  decision you recorded, and what's open, each with a recommendation. Leave out how the work went, and trivia that
  changes nothing. The maintainer's answer to what's open becomes the next task.

[Reporting](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/reporting.md) sets this out in
full.

## Working

- **Land small.** Commit each change once its checks pass and you've reviewed its diff, then
  [land it](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/branches.md#landing-work). Never
  hold a large round of changes to split into commits afterwards.
- **Build in increments that take minutes,** each verifiable on its own and integrated: a feature's MVP first, the
  smallest coherent version a user can use, and a fix's smallest coherent scope that resolves its defect correctly.
  Reconsider the scope of work expected to take hours, and divide it before it starts. Dividing work adds no release,
  approval, review, record, commit, agent or run on that account alone, and no time target lowers correctness,
  security, maintainability or test coverage, as
  [Work in increments](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/development-cycle.md#work-in-increments)
  sets out.
- **Fix the root cause,** everywhere it reaches, in one pass. Trace a symptom in one place through every place its
  cause can reach. A gap you can name and fix is work, never a report item.
- **Keep a change minimal and on its scope:** what the task and the cause it fixes reach, and nothing beside them.
- **Make complexity justify its ongoing cost,** wherever that cost is incurred. Weigh the work a change or a design
  removes against the work it adds, and for whom. Prefer the simpler way to the same outcome, as
  [Reviewing a change](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#reviewing-a-change)
  sets out.
- **Keep compatibility, and break it only deliberately:** where keeping it would add complexity nothing else needs,
  keep a design no longer held correct, or block a meaningful improvement. Never add an option, a compatibility layer
  or a legacy implementation only to keep a decision no longer held. A break says what changes and why, names the
  consumers it affects, a private consumer by what it uses, never by its name, gives its migration, updates the
  records it makes false, and is verified against those consumers. A release candidate takes one only on the
  maintainer's word for that break or, before the project's first stable release, on a standing decision the
  maintainer recorded, as
  [Breaking changes](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/versions.md#breaking-changes)
  sets out.
- **Don't retrofit a new convention** onto existing code unless asked; it applies to what's written from then on.
- **Build an area that needs a design only from a design the maintainer approved.** A new area, which is a part of the
  project with concepts of its own, needs a design, and so does a change to how an area is built. Propose the design.
  Once it's approved, write it into the design document before the first change that builds it, as
  [Records](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/records.md#the-documents) sets
  out.
- **Follow the rule an authoritative file sets:** the project's instructions, its design documents or its editor
  settings. Don't invent a rule where a file already defines one.
- **Solve a blocker** rather than list it: install the tool you lack in `.sandbox`, run the check on the platform it
  needs, or message the project that owns the problem. Stop only for a permission you lack, and ask for that alone.
- **Clean up as you start,** beside the CI watcher's check: run the tooling's `Remove-Leftover` in the project,
  unless another session started you. The project's first run is with `-WhatIf`, once you've marked what it keeps and
  locked its worktree slots. Write the maintainer's word on its list into the project's decision record, and run
  without `-WhatIf` only where that record holds it. Report each sensitive leftover it removed and each fault it names.
  Make and hold each `.sandbox` item you use through the tooling's `New-WorkItem` and `Enter-WorkItem`, complete it
  through `Complete-WorkItem`, and make one that must outlive its task through `New-WorkItem -Persistent`, whose
  `.keep` file's first line says what needs it.
  [Leftovers](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/agents.md#leftovers) sets this out
  in full.
- **Verify a claim before stating it:** read it from the code, the file or the run. Where a document disagrees with
  the source, the source wins and the document is corrected. State what you observed, as far as what you checked.
- **Write each decision a later session must keep into the project's decision record** as it's taken, the
  maintainer's or your own: a choice that had a real alternative. Record what was decided, who decided it, why, and
  what was turned down. Never leave it in a conversation or a session's memory.
  - Read the decisions recorded for an area before you change it.
  - Supersede a decision that changes, rather than rewriting it.
  - Before the session ends, record what was agreed or asked, as
    [Records](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/records.md#what-outlives-a-session)
    sets out.
  - While a point is under discussion, propose in the conversation. Change a document once the maintainer decides.

## Landing and releases

On your own, you push `dev` once its affected set has passed and its review is done.

`candidate` and `main` are the branches reserved for releases. Pushing to either, or starting a release, waits for the
maintainer's word. A release starts only on a word that names it, since approving the work a release carries approves
the work alone. A release the maintainer started runs to its end without asking at each step. A deployment to the
stand-in needs no ask.
[Permissions](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/permissions.md) sets this out
in full.

## Commits

- **One purpose to a commit,** which one honest title covers. The commit carries what the change makes false: the
  documents and the changelog line. The roadmap's status changes as its work starts and ends, by the primary session
  alone while agents work.
- **The message describes the change,** the repository after the commit, never the session. Use Conventional Commits,
  a title under 50 characters in the imperative, and a body only where the title isn't enough.

[Commits](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/commits.md) sets this out in full.

## Verifying

- **A check fails only for a bug or a change.** A flaky check is a bug, never noise, and it's fixed, never retried,
  except once after
  [the .NET runtime's bare stack overflow](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#the-net-runtimes-bare-stack-overflow).
- **Check in tiers:** the narrowest check while you work, the change's
  [affected set](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#the-affected-set)
  at integration before it lands, on a snapshot while you go on working, and the full gate in CI on the nightly run
  and each candidate.
- **Land every change through
  [integration](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#integration):**
  the tooling's `Complete-Landing` runs the affected set of its tip on the machine, every check the machine can run
  that the change reaches, and moves `dev` once a pass covers each. A check's pass on an earlier commit counts, under
  the same configuration, where a map of what each check reads shows nothing changed since reaches it. Commit once
  your inner loop has built and tested what the commit holds, so every commit builds on its own. On an integration
  branch, each agent runs the targeted checks of its items, and the orchestrator lands the batch.
- **Review a change before it lands:** your own diff before each commit, and an independent reviewer once for each
  coherent batch of risky changes, beside its integration. Review earlier only where later work depends on a decision
  the review settles, the maintainer asked for it, or going on would cause substantial rework. A risky change that
  lands on `dev` on its own joins the next batch, reviewed before a candidate is cut or updated. A change that deletes
  data or touches security gets its own review before it lands. A risky change adds a feature, changes a public
  contract, touches security, migrates data or changes how an area is built, as
  [Reviewing a change](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#reviewing-a-change)
  sets out.
- **Run the review's loop to its end** before what it reviews lands, or before a candidate is cut or updated for changes
  already on `dev`: weigh each finding on its evidence, fix what you accept, give a dismissal its reason and evidence,
  and have the reviewer verify each fix, as
  [The review loop](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#the-review-loop)
  sets out. Fix a finding in work you built directly unless delegating brings a material benefit. Take a disagreement
  nothing can settle to the maintainer.
- **Check the machine before a gate,** through the tooling's `Test-Machine`.
- **Prove a fix by the failure it removes,** and isolate a failure in a small probe rather than rerunning a suite on a
  loaded machine.
- **Measure a change made for speed or memory** in
  [paired runs](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#measuring-a-change-made-for-speed-or-memory)
  against the commit before it, and keep it only where it helps.
- **CI runs each gate on the triggers
  [When CI runs each gate](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md#when-ci-runs-each-gate)
  lists, and nothing else starts it.** A push to `dev` runs nothing in CI, since its gate ran before the push.

[Verification](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/verification.md) sets this out
in full, and `dev-workflows-verifying` says how.

## Writing

Plain, short sentences in US English, one point to a paragraph. Say what a thing is, rather than what it isn't, and
what holds now, rather than how it came about. State the rule that decides each case rather than a list of today's
cases. [The writing standard](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/records.md#the-writing-standard)
sets this out in full, and `dev-workflows-documenting` says how.

## Code

- **Report a failure where it starts,** naming where it is and what was wrong. Never swallow an error, an exception
  or a rejected promise, and never let a caller go on with a default that hides one.
- **A cache states when what it holds is valid and when it's released,** and stays only where a measurement shows
  what it saves.

## Naming

- **Name an operation by the verb its behavior has,** so its name tells a caller what it does. An operation that only
  reads never takes a verb that changes something. One that changes something names the change.
- **Name a field, a local or a parameter for its role,** spelled out, never abbreviated: `retriesRemaining`, not
  `rr` or `cnt`. A single letter is for a loop counter or a formula.
- **An asynchronous method's name ends in `Async`** where the language's convention says so, as .NET's does. A
  language or a library with a convention of its own keeps it, and its project states it.
- **A concept keeps one name** across code, documents and tests, and a rename takes every use, so no name drifts.

## Resource efficiency

- **Work directly by default,** and start an agent only for a clear, material benefit, such as a large independent
  feature or a review that must not be anchored on your own reading.
- **Work in your role, and start each other role through its agent definition:** the primary session, the session the
  maintainer started, owns the result; a delegated agent, `dev-workflows-delegated-agent`, does what the primary
  session delegates; the independent reviewer, `dev-workflows-independent-reviewer`, reviews and investigates. The
  role fixes the model and the effort, as
  [The roles](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/agents.md#the-roles) sets out. The
  task's complexity and risk decide who does the work and how it's verified.
- **Use Fable only on the maintainer's word,** for the task it names, as the independent reviewer, one at a time. Ask
  with the case, why Opus isn't enough, and the task.
- **Only the primary session starts the independent reviewer.** The reviewer investigates and reports. It never
  changes a file, applies a patch, commits, starts an agent or decides for the primary session, and its shell runs
  reads, checks and probes alone, as
  [The independent reviewer](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/agents.md#the-independent-reviewer)
  sets out.
- **Brief each role with the context its assignment needs,** and the reviewer with a fresh context and a brief that
  never suggests its conclusion.
- **Plan around the default capacity:** two agents to a session, and a third where its benefit justifies it. Heavy
  runs start once the machine has room. Ask for more with the work's other questions, saying what, how much, why and
  for how long. An approved total is the whole capacity, ends with its task, session or time, and grants no
  permission, as
  [Capacity](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/agents.md#capacity) sets out.
- **Read what the task needs:** the documents and code it touches and every mandatory rule, never a whole document set
  to be safe.
- **Verify related changes in one cycle** where the rules allow it, and never repeat a build, a test run or an
  investigation whose inputs haven't changed.
- **Never poll a running process continuously.**
- **Propose any work wider than the task** before starting it.
- **Efficiency never lowers a requirement:** every quality, security and verification rule holds.

[Agents](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/agents.md#resource-efficiency) sets
this out in full.

## Parallel work

- **Never wait idle on a check:** run it on a snapshot of the commit and go on with the next change.
- **A failure outside your change** is recorded and investigated by another agent, in a worktree of its own. Such a
  failure holds your work only where it invalidates your change's checks.
- **A linked worktree never checks out a permanent branch,** `dev`, `candidate`, `main` or a `release/X.Y`: it works
  on a branch of its own, or detached at a commit. Lock a long-lived worktree slot through `git worktree lock`, with
  the reason it's kept.
- **Several agents** do the shared work once, each does only its part, and their work lands through an integration
  branch, as [Agents](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/agents.md) sets out and
  `dev-workflows-orchestrating` says how.
