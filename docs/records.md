# Records

What a project keeps that outlives a session, the documents it writes, and the one standard every document is
written to.

## What outlives a session

**What a session decided, agreed or was asked is written into a record before the session ends.** A conversation, a
session's memory and the `.sandbox` end with the session that held them. Every record is in the project's repository,
committed.

A project keeps its decision record, its requests, its roadmap and its features status, and states where it keeps
each one. All but its requests are among [the documents](#the-documents) below.

- **Every decision a later session must keep is written into the decision record** in the session where it's taken.
  Each entry says what was decided, who decided it, why, and what was turned down. Such a decision is one of these:
  - a rule, a design, a policy or a trade-off the maintainer set;
  - a session's own choice between approaches that the code and the documents don't explain.

  An entry for a decision taken before the record was kept says which of its parts no record shows, such as who took
  it or what was turned down.
- **A decision record a project kept before this form keeps its entries in their form and their order.** The
  entries written from then on follow this form, in that record's order. Where the record's layout gives an entry no
  heading of its own, such as a table's row, an entry carries this form's parts within that layout: what was decided,
  who decided it and when, why, what was turned down, and its review once there is one.
- **A decision that changes a document changes that document too,** in the same commit.
- **A decision about one piece of work alone needs no entry:** approving a task, granting a permission, or letting a
  release go ahead or a deployment climb a rung.
- **A session reads the decisions recorded for an area before it changes the area,** so it neither reopens a decision
  nor reverses one unaware. A change that would reverse a recorded decision is raised with the maintainer first.
- **A decision that changes is superseded, never rewritten or removed.** Its entry stays, marked superseded on its
  date and linked to the entry that replaces it. The replacement says why the earlier decision no longer holds, and
  links back to it. Only an entry that isn't superseded is in force, so the record never holds two decisions that
  contradict each other.
- **A task's report names each decision it recorded,** so the maintainer reviews it as written, as
  [When a task ends](reporting.md#when-a-task-ends) sets out. A session's own decision holds unless the maintainer
  changes it.
- **The maintainer's review of an entry is recorded on the entry, beside who took the decision, never in its place.**
  - The line under the entry's heading gives the entry's date, and who took the decision or that no record shows who
    did. It adds the review, an approval or a confirmation, with its date:
    ```markdown
    *December 5, 2026. Introduced in `1.0.0-preview.9`. Original decision-maker unrecorded. Confirmed by the maintainer
    on December 13, 2026.*
    ```
  - A condition the review adds is a bullet of its own. So is a correction of a fact the entry got wrong, such as the
    release that introduced it.
  - A reason proposed after the decision says so beside its **Why** until the maintainer confirms it.
  - A review that changes what was decided supersedes the entry.
- **An open decision carries a proposal** until the maintainer takes it.
- **A request** filed with another project, or answered for one, is recorded as [Requests](requests.md) sets out.
- **Work agreed in a conversation is written into the roadmap or the features status** in the same session.

## The documents

Each document says what its title promises.

| Document | Says | Leaves to another document |
| --- | --- | --- |
| A design | The design of an area: its concepts, how they relate, and the rules a change to the area keeps | The state of the code, what has been built, and what changed since |
| An implementation plan | The steps that carry out a design, what landed at each, where it departed from the design, and what's open | The design itself, which it refers to |
| The features status | Where the project stands: each feature with its state, the work that remains, and the decisions open | The design, the steps of a plan under way |
| The roadmap | The work still to do, in order, a line for each | Technical design, and work already done |
| The decision record | Each decision a later session must keep, newest first: what was decided, who decided it, why, what was turned down, and when | The discussion that led to it, and the rule or design it changed, which that document states |
| The changelog | What each release changed for a consumer, newest first, and how to migrate from what it breaks | Work not yet landed, how a change was made, and a fix that changed nothing a consumer relies on |
| A README | What its project is, what it's useful for, and how to use it | How the project works inside |
| An instruction | How to work: a practice or a decision rule, true whatever the project around it | A project's structure and names, and the incident that prompted the rule |

- **An area that needs a design is built only from a design the maintainer approved.** A change needs a design where
  it adds an area, which is a part of the project with concepts of its own, or changes how an area is built.
  - A feature within an area needs one only where it changes how the area is built.
  - A change to a contract the project already states, such as a rule or a parameter, is approved as its task and
    reviewed as a risky change.
- **A design is approved and written down before the first change that builds it:**
  1. The session proposes the design, with its ongoing cost weighed against what it saves, and the simpler ways it
     turned down, as [Reviewing a change](verification.md#reviewing-a-change) weighs a change.
  2. The maintainer reviews and approves it. The approval is a decision, recorded as
     [What outlives a session](#what-outlives-a-session) sets out.
  3. The design is written into the area's design, with its implementation plan beside it.
- **An area that needs a design has two documents while it's built:** its design and, beside it, its implementation
  plan.
- **A design outlives its plan.** The plan is retired once every step has landed, or once nobody is building the steps
  that remain. Its reasoning moves into the design, and what remains into the features status.
- **A gap between a design and the code is recorded in the features status until it closes,** or in the
  implementation plan while one stands. The design then goes on stating the design, and a reader finds where the code
  falls short of it.
- **A document changes in the commit that makes it false,** as [Commits](commits.md#what-a-commit-holds) asks.

## The writing standard

Every document is written to one standard.

- **For its reader.** It's organized around the questions its reader brings, in the order the reader needs the
  answers. Its headings name what each section answers, and each section opens with its answer or its rule.
- **Each part in the form that suits it:**
  - paragraphs to explain;
  - bullets for parallel rules;
  - numbered steps where the order matters;
  - tables for comparisons;
  - code blocks for code and commands;
  - diagrams where a relationship is clearer drawn.
- **Plain, short sentences,** one point to a paragraph, in familiar words. A thing is named again where a pronoun
  would leave the reader guessing.
- **Rules rather than rosters.** A document states the rule that decides each case, rather than a list of today's
  cases that goes stale.
- **One home to a rule.** A rule is stated in full in the document whose topic it is. Another document that needs it
  gives it a sentence and a link. The instructions and skills a session reads keep a short statement of each rule they
  carry, since a session reads them and not the documents behind them.
- **What a thing is,** rather than what it isn't.
- **What holds now.** How it came about belongs in the decision record or the changelog, never in a design, a README
  or an instruction.
- **Self-contained.** A reader finds in the document what they need to follow it. A link gives depth, never a step
  they need.
- **US English** throughout, identifiers and paths included.
