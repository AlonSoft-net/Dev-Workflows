# Records

What a project keeps that outlives a session, the documents it writes, and the one standard every document is
written to.

## What outlives a session

Every record is in the project's repository, committed. A conversation, a session's memory and the `.sandbox` end
with the session that held them, so what a session decided, agreed or was asked is written into a record before it
ends.

| Record | What it holds |
| --- | --- |
| Decisions | Each decision: what was decided, why, and what was turned down |
| [Requests](requests.md) | Each request the project filed with another project, or answered for one |
| The roadmap | The work still to do, in the order it's done |
| The features status | Where the project stands: each feature with its state, the work that remains, and the decisions open for the maintainer |
| [The changelog](releases.md#the-release-record) | What each release changed |

- **A decision is recorded with why, and with what was turned down,** so a later session neither reopens it nor
  reverses it unaware. A change that would reverse a recorded decision is raised with the maintainer first.
- **An open decision carries a proposal,** and once the maintainer takes it, it's recorded where the project keeps
  its decisions, or in the document it changes.
- **Work agreed in a conversation is written into the roadmap or the features status** in the same session.
- **A project states where it keeps each record.**

## The documents

Each document says what its title promises.

| Document | Says | Leaves to another document |
| --- | --- | --- |
| A design | The design of an area: its concepts, how they relate, and the rules a change to the area keeps | The state of the code, what has been built, and what changed since |
| An implementation plan | The steps that carry out a design, what landed at each, where it departed from the design, and what's open | The design itself, which it refers to |
| The features status | Where the project stands: each feature with its state, the work that remains, and the decisions open | The design, the steps of a plan under way |
| The roadmap | The work still to do, in order, a line for each | Technical design, and work already done |
| The changelog | What each release changed for a consumer, newest first, and how to migrate from what it breaks | Work not yet landed, how a change was made, and a fix that changed nothing a consumer relies on |
| A README | What its project is, what it's useful for, and how to use it | How the project works inside |
| An instruction | How to work: a practice or a decision rule, true whatever the project around it | A project's structure and names, and the incident that prompted the rule |

- **An area that needs a design has two documents while it's built:** its design and, beside it, its implementation
  plan. A design outlives its plan: once every step has landed, or nobody is building the steps that remain, the plan
  is retired, its reasoning moved into the design and what remains into the features status.
- **A document changes in the commit that makes it false,** as [Commits](commits.md#what-a-commit-holds) asks.

## The writing standard

Every document is written to one standard.

- **For its reader.** It's organized around the questions its reader brings, in the order they need the answers,
  under headings that name what each section answers, and each section opens with its answer or its rule.
- **Each part in the form that suits it:** paragraphs to explain, bullets for parallel rules, numbered steps where
  the order matters, tables for comparisons, code blocks for code and commands, and diagrams where a relationship is
  clearer drawn.
- **Plain, short sentences,** one point to a paragraph, in familiar words, naming a thing again where a pronoun
  would leave the reader guessing.
- **Rules rather than rosters.** A document states the rule that decides each case, rather than a list of today's
  cases that goes stale.
- **What a thing is,** rather than what it isn't.
- **What holds now.** How it came about belongs in a decision's record or the changelog, never in a design, a README
  or an instruction.
- **Self-contained.** A reader finds in the document what they need to follow it, and a link gives depth, never a
  step they need.
- **US English** throughout, identifiers and paths included.
