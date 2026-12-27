# Records

What a project keeps that outlives a session, the documents it writes, the documentation standard that places and
shapes them, and the one standard every document is written to.

## What outlives a session

**What a session decided, agreed or was asked is written into a record before the session ends.** A conversation, a
session's memory and the `.sandbox` end with the session that held them. Every record is in the project's repository,
committed.

A project keeps its decision record, its requests and its roadmap, and states where it keeps each one. All but its
requests are among [the documents](#the-documents) below.

- **Every decision a later session must keep is written into the decision record** in the session where it's taken.
  Each entry says what was decided, who decided it, why, and what was turned down. Such a decision is a choice that
  had a real alternative, and one of these:
  - a rule, a design, a policy or a trade-off the maintainer set;
  - a session's own choice between approaches that the code and the documents don't explain.

  A step that follows a rule or a design, with nothing else it could have done, takes no entry.

  An entry for a decision taken before the record was kept says which of its parts no record shows, such as who took
  it or what was turned down.
- **Every second-level heading of the decision record is an entry,** but its Index and its Decisions by area. Any
  other section of the record sits at a deeper level or outside the record.
- **A decision record a project kept before this form is restructured into it as the project takes the standard,**
  keeping identifiers, meaning, rationale, authorship, dates, alternatives, supersessions and inbound links, in two
  changes reviewed apart: the mechanical one, shown by a script to lose nothing, then the editorial one, as
  [the readable records design](proposals/readable-records-design.md#restructuring-an-old-record) sets out. No
  decision stays a row of a table, and the check fails a table whose header names a Decision column.
- **A decision record over 50 entries or 64 KB has an index by area,** and a smaller one may have one.
- **A project that keeps several decision records merges them into `docs/decisions.md`** as it adopts the standard, each
  record's entries restructured into this form, and every link to them re-pointed.
- **A decision that changes a document changes that document too,** in the same commit.
- **A decision about one piece of work alone needs no entry:** approving a task, granting a permission, or letting a
  release go ahead or a deployment climb a rung.
- **A session reads the decisions recorded for an area before it changes the area,** so it neither reopens a decision
  nor reverses one unaware. A change that would reverse a recorded decision is raised with the maintainer first.
- **A decision that changes is superseded, never rewritten or removed.** Its entry stays, and its line states the
  supersession and links the entry that replaces it. The replacement carries **Supersedes:** and a link back, with
  *in part:* and the part where it replaces only a part, and says why the earlier decision no longer holds. Only an
  entry that isn't superseded in full is in force, so the record never holds two decisions that contradict each
  other.
- **A task's report names each decision it recorded,** so the maintainer reviews it as written, as
  [When a task ends](reporting.md#when-a-task-ends) sets out. A session's own decision holds unless the maintainer
  changes it.
- **The maintainer's review of an entry is recorded on the entry, beside who took the decision, never in its place.**
  - The line under the entry's heading, its first paragraph, wholly emphasized in single asterisks, is its status
    line. It gives the entry's date, the day the decision was taken, or *Recorded on* the day it was recorded where
    the day it was taken is unknown, who took the decision, or *Decision-maker not recorded* in its place where no
    record shows who did, either date with either, its outcome, Accepted or Rejected for a decision that declined a
    proposal, the implementation state where the project keeps one, and its force: *In force*, *Superseded on* the date
    *by* its replacement, or *Superseded in part on* the date *by* each replacement with the part it replaced:
    ```markdown
    *December 5, 2026 · Decided by the maintainer · Accepted · In force*
    ```
  - Where no record gives a fact, the entry says so in fixed words, which a session writes only where the project's
    records establish nothing:
    - an unknown decision date: *Recorded on* the day the decision was recorded, which never stands for the day it
      was taken or dates a supersession;
    - an unknown decision-maker: *Decision-maker not recorded*;
    - an unknown supersession date: *Superseded, its date not recorded, by* its replacement, or *Superseded in part,
      its date not recorded, by* each replacement with the part it replaced;
    - an unknown reason: `- **Why:** Not recorded.`
  - The entry's fields follow, each written `- **Decision:** …` or followed by a nested list: Decision and Why, which
    every entry gives, then Alternatives, Applies to, Review and Supersedes, in that order, as the
    [decision template](templates/decisions.md) gives them. A field the project's own rules require of a decision
    follows Supersedes, once, where the project's `dev-workflows.json` names it under `records`, as
    `"records": { "decisionFields": ["Legal documents"] }`.
  - The review, an approval or a confirmation with its date, a condition it adds and a correction of a fact the entry
    got wrong, such as the release that introduced it, is its Review.
  - A reason proposed after the decision says so beside its **Why** until the maintainer confirms it.
  - A review that changes what was decided supersedes the entry.
- **An open decision carries a proposal** until the maintainer takes it.
- **A request** filed with another project, or answered for one, is recorded as [Requests](requesting.md) sets out.
- **A large decision record has an index by area,** areas first: a short table of its areas at its top, and each
  area's titles, newest first, at its end, as
  [the readable records design](proposals/readable-records-design.md#titles-anchors-and-the-index) sets out.
- **Work agreed in a conversation is written into the roadmap** in the same session.

## The documents

Each document says what its title promises.

| Document | Says | Leaves to another document |
| --- | --- | --- |
| A proposal | What's proposed: its design, its requirements and its constraints | Whether it was approved, which the decision record says, and its implementation, which the roadmap tracks |
| A design | The design of an area: its concepts, how they relate, and the rules a change to the area keeps | The state of the code, what has been built, and what changed since |
| An implementation plan | The steps that carry out a design, what landed at each, where it departed from the design, and what's open | The design itself, which it refers to |
| The roadmap | Where the project stands and what comes next: each piece of agreed work with its state and time, the decisions open and the gaps | The design, the steps of a plan under way, and the detail of work done |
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
  that remain. Its reasoning moves into the design, and what remains into the roadmap.
- **A gap between a design and the code is recorded in the roadmap's Outstanding work until it closes,** or in the
  implementation plan while one stands. The design then goes on stating the design, and a reader finds where the code
  falls short of it.
- **A document changes in the commit that makes it false,** as [Commits](commits.md#what-a-commit-holds) asks.

## The documentation standard

The documentation standard gives every repository the same places and the same records. A maintainer moving between
projects finds the next decision, the work under way, the next planned change and the last release in the same place
in each. A consumer opening a release sees its upgrade steps first.
[The templates and the examples](templates/README.md) show each record, and a project links them at the release it
pins rather than copying them. It keeps a template of its own only for what's particular to it.

### Adopting it

**Every project meets the standard, and adopts it in one change:** the commit that takes its first release from
`1.0.0-rc.5` on. The change:

1. moves the project's documents to [their places](#where-each-document-lives), with every link to them, an
   absolute link into the repository at a branch included. A document of another type, such as a survey, goes to
   `docs/proposals/` where it proposes something, or to `docs/` where it's a general document;
2. writes the roadmap to the standard, as
   [Moving to one roadmap](proposals/readable-records-design.md#moving-to-one-roadmap) sets out. Every item goes to its
   new home, wherever the old records keep it, and a state the records don't settle is marked *Unknown* for the
   maintainer, never inferred;
3. writes the changelog's entries in categories;
4. gives the README [its sections and the four links](#the-readme);
5. passes [the check](#the-check) wherever its documents are checked, with no `standard` input left in its workflows.
   A documents job checks out the repository's history, `fetch-depth: 0`, where its documents link into it at a tag
   or a commit, as a link to a removed document's last copy does.

A link from outside the repository names a release or a commit, so it keeps working once its target moves:

- **A document that ships outside the repository,** such as a package's README, links into it at the release it ships
  with. The project's documents check pins each document that ships, by its folder or by its own path, as the
  action's `pinned` input does, so a link there at any other ref, a branch or a commit included, fails. So does a
  relative link, but one to an anchor of the document's own, or one within a pinned folder. A folder is pinned where
  it's installed whole, and any other document that ships, such as a package's README, by its own path. An image
  links at the release with `?raw=true`. The check names the release being made, as the `release` input does, since
  that tag doesn't exist until the release is cut. A copy already published with links at a branch breaks when they
  move, and the package's next release replaces it.
- **Another project's document** that links a moved document at a branch breaks the same way, so the change asks that
  project to re-point the link.

**The five records take the form their templates give them, every entry included,** a published one too:
`README.md`, `CHANGELOG.md`, `docs/decisions.md`, `docs/requests.md` and `docs/roadmap.md`, as
[the record form design](proposals/record-form-design.md) sets out. A record kept in another form is converted as the
project takes `1.0.0-rc.7`, in a commit of its own before its take. The tooling's `Convert-RecordForm` makes the
mechanical part of the change, layout and labels alone, verifies that every entry's words stay and returns what's
left for the session's hand.

**Every proposal sits in `docs/proposals/`, and the roadmap takes [its sections](#the-roadmap), from `1.0.0-rc.7`
on.** A project makes both changes in the same commit before its take. `Convert-RecordForm` moves each proposal of
`docs/accepted/` to `docs/proposals/` and of `docs/rejected/` to `docs/proposals/rejected/`, with every link to them.
It moves each roadmap row to the section its status gives, each released row to its changelog entry's Work table,
and each explanation to Work details, as
[the record form design](proposals/record-form-design.md#the-roadmap-of-100-rc7) sets out, and leaves each cell
only the session can fill empty, on its worklist. The session then:

1. resolves each proposal the converter left because its new path holds one already: a change proposed under the
   approved document's name takes the name `<subject>-<change>-proposal.md`, so the approved document keeps its
   name, and `Convert-RecordForm` runs again and moves it;
2. fills each cell the converter left empty from the records: each item's next step, expected outcome, area or what
   unblocks it, its Work details' Goal, Scope, Done when and References, and each released item's proposal;
3. settles each state its records give, and leaves *Unknown.* only what they don't, its question under Needs a
   decision for the maintainer. An approval or an implementation is never inferred;
4. groups the deferred work that shares its reason and its condition, and links from the roadmap each proposal no
   item builds, under Proposed, Needs a decision or Deferred.

### Where each document lives

A document's directory says what kind of document it is, and its filename says its type and its subject.

| Directory | Holds |
| --- | --- |
| `docs/` | General documents: guides, references, specifications, catalogs and the project's records |
| `docs/proposals/` | Every proposal, design and implementation plan, whatever its approval or its implementation |
| `docs/proposals/rejected/` | Rejected proposals worth keeping for their history |
| `docs/templates/` | Reusable structures for each document type: its required content, its headings and its conventions |
| `docs/examples/` | Completed examples of documents written to the standard |

A proposal's place never says whether it was approved or built. Each record keeps its own part, and no other record
repeats it:

| Record | Says of a proposal |
| --- | --- |
| The proposal | What's proposed: its design, its requirements and its constraints |
| [The decision record](#what-outlives-a-session) | Whether it was approved or rejected, when, by whom and why |
| [The roadmap](#the-roadmap) | Its implementation still to release: each item that builds it, its state and its target |
| [The changelog](#the-changelog) | What each release delivered: each item it released, with its proposal and its model time |

- **A directory is made only once a document needs it,** and no other sits under `docs/`. A document is a file
  directly in its directory. A proposal of several files keeps them in one folder named by its subject, in
  `docs/proposals/` or `docs/proposals/rejected/`, and the folder stays together.
- **The repository's own records stay at its root,** but for the decision record and the record of requests:
  `README.md`, `CHANGELOG.md` and `SECURITY.md`, and a history the project keeps of something of its own, named
  `<SUBJECT>-HISTORY.md`, such as `VERSION-HISTORY.md`. The decision record is `docs/decisions.md`, and the record of
  requests `docs/requests.md`. Runnable samples may live in a repository-level `examples/`.
- **A design, a plan or a specification is named `<subject>-<type>.md`:** `<subject>-design.md`,
  `<subject>-implementation-plan.md` or `<subject>-specification.md`, the subject in lowercase words joined by
  hyphens. Related documents share their subject and link each other. A general document keeps its established name,
  and a document keeps its name when it moves.
- **A document that moves has every link to it updated** in the same change.

The decision record holds every approval and every rejection, and a proposal moves only once it's rejected:

- **Proposed:** a new proposal, design or plan goes to `docs/proposals/`, and the roadmap links it in the same change:
  under Proposed, under Needs a decision while it waits for an answer, or from the row that builds it. Its place there
  never implies approval, and a proposal authorizes nothing until a decision approves it.
- **Approved:** an approved proposal stays where it is, and the decision that approves it links it. Each document is
  approved on its own. Starting, finishing, deferring or releasing the work moves nothing: the roadmap and the
  changelog record those.
- **Amended:** a change to an approved proposal that needs approval is proposed in a document of its own in
  `docs/proposals/`, named by the approved document's subject and the change, as `<subject>-<change>-proposal.md`, so
  the approved version stays as it was approved. Once the change is approved, the approved document takes it in the
  change that records the decision, and the amendment's document is removed. A rejected amendment goes as any
  rejected proposal does.
- **Rejected:** a rejected proposal is kept only where it adds history the decision record lacks. It moves to
  `docs/proposals/rejected/`, the decision that rejected it links it, and it's never current guidance. Otherwise it's
  removed.
- **Deferred:** a deferred proposal stays where it is, and the roadmap records the deferral, its entry under
  Deferred linking the proposal. Deferring an approved proposal keeps its approval, and deferring a proposal neither
  approves nor rejects it.
- **Completed:** a plan retires once its last step has landed, as [The documents](#the-documents) sets out. An
  approved design stays while the behavior it describes is current.
- **Superseded:** a superseded document says so at its top, links its replacement and the decision that replaced it,
  and stays until it's removed.

Every proposal stays traceable through the records, so a reader finds what was approved, what was built, what's still
open and which versions delivered it:

- **Each decision that approves or rejects a proposal links it,** where the proposal is kept.
- **The roadmap or the changelog links every proposal outside `docs/proposals/rejected/`,** from the change that
  writes it: the roadmap under Proposed, Needs a decision or Deferred, or from the Work details of the item that
  builds it, and the changelog's Work table once its work is released.
- **An item whose work a proposal sets out has Work details,** whose References link the proposal, and its row in the
  changelog's Work table keeps the link once the work is released. A proposal built across several releases is
  linked from the Work row of each.
- **A released item keeps its number in its release's Work table,** which joins the item to the release that
  delivered it.

### The README

The README opens with its title and a paragraph of what the project does, who uses it and what it makes possible.
`## First use` is its first section, `## Example` its second, and `## Project` its last, any other section between
them. The Project section opens with its navigation line, which gives these four links together, in this order and
under these labels, whatever path a project already uses, and may add other links after them:

| Reader's question | Label | Location in a new project |
| --- | --- | --- |
| Where does the project stand? What needs my attention, and what comes next? | Roadmap | `docs/roadmap.md` |
| What was released? What do I need to change? | Changelog | `CHANGELOG.md` |
| What was decided or rejected, and why? | Decisions | `docs/decisions.md` |
| What did another project ask for? | Requests | `docs/requests.md` |

Each fact has one home. A second document names the item and links to it.

### The roadmap

The roadmap is the maintainer's starting point, and the one document that tracks the work still to release. Its first
screen says where the project stands, what's being worked on, what's next and what's preventing progress, and it
grows more detailed further down. It holds seven sections, at the second level, in this order and nothing else at that
level, the same in every project:

| Section | Holds | Columns |
| --- | --- | --- |
| Progress | Where the project stands, and the open work in progress, next and blocked | Its two lines, then its three tables |
| Needs a decision | An open question the maintainer can answer | Question · Recommendation · Affects |
| On dev | Work done on `dev`, in no published release yet | # · Change · Target · Model time |
| Outstanding work | Approved work that isn't selected for Next | # · Work · Area · Expected outcome |
| Work details | A block for an item that needs more than its row | Goal, Scope, Done when and References |
| Proposed | An idea awaiting approval | Proposal · Expected benefit |
| Deferred | Work deliberately set aside | Work · Why it waits · Revisit when |

Progress opens with two lines, *No release yet* in place of the latest release before a project's first:

```markdown
**Latest release** [`<version>`](../CHANGELOG.md#<anchor>) · **[On dev](#on-dev)** `<version>`

**Current focus** <One sentence about the current goal.>
```

Its three tables follow, each under a third-level heading, in this order:

| Table | Holds | Columns |
| --- | --- | --- |
| In progress | Work actively moving | # · Work · Target · Stage · Next step |
| Next | Work selected to start next | # · Work · Target · Expected outcome |
| Blocked | Work that can't move until something happens | # · Work · Target · Paused at · What unblocks it |

Stage is Designing, Awaiting approval, Implementing or Verifying. Paused at is the stage the work resumes at: one of
those, Next, or Outstanding.

- **Each item has one row,** in the section that gives its state, and the row moves as its state changes. No column
  repeats the state its section gives, and Stage refines it.
- **An item's number is kept for good,** never reused or renumbered as its row moves or the work is reordered, and the
  changelog keeps it once the work is released. New work takes the next number after the highest the roadmap and the
  changelog give.
- **Priority orders each table,** the next to start first. A number is for reference.
- **Target is the release the work is meant for,** or — where none is assigned. **Model time** is measured once the
  work is done, through the tooling's `Measure-WorkTime` over the work's commits, or — where no measurement is
  available. A dash never means zero.
- **A cell is short.** Simple work fits its row. An item that needs more links its title to its block in Work details,
  `[<Title>](#work-<number>)`.
- **A Work details block** opens with `<a id="work-<number>"></a>` and `### <number>. <Title>`, its row's number and
  title. Its fields are among **Goal**, **Scope**, **Done when**, a list of observable results, and **References**, in
  that order. An open item's block gives Goal, Scope and Done when, and an item on dev may give References alone. A
  project's own subsections and tables may follow Scope. References link the proposal that sets out the work and its
  decisions and requests. The row keeps the state and the target, and the block goes once the work is released.
- **Work deferred for one reason is one row:** related work that shares its reason and its condition is grouped, the
  identifiers of its parts kept with its title, so no reason is repeated.
- **An empty table reads *None.*,** and *Unknown.* is kept for what's genuinely unconfirmed, as a migration leaves it for
  the maintainer to settle. An item whose state a migration couldn't settle is under Blocked, paused at *Unknown.*,
  until the maintainer settles it.
- **Released work leaves the roadmap.** As a release is published, each of its rows in On dev moves to its changelog
  entry's Work table, with its number, its outcome, its proposal and its model time, and its Work details go.
- **A rejected proposal leaves the roadmap.** The decision record keeps the decision, linking the proposal where it's
  kept in `docs/proposals/rejected/`.
- **An open decision carries a recommendation,** and an approval is never inferred from a proposed target.
- **Outstanding work is approved work with no place in Next,** Deferred is work that waits for something to change, and
  a rejection closes a proposal. A new decision can reopen a rejected one, linking back to it.
- **`dev` shows each row's start and end as it happens,** while several agents' work waits on an integration branch:
  the primary session commits it to `dev`, and agents never change the roadmap, as
  [Landing several agents' work](agents.md#landing-several-agents-work) sets out.

[The readable records design](proposals/readable-records-design.md#the-roadmap) sets out the roadmap in full.

### The changelog

The changelog keeps one entry to a release, newest first, after its navigation line,
`[Roadmap](docs/roadmap.md) · [Decisions](docs/decisions.md)`, with no text between them. Each entry is headed by its
version in backticks, and its first line is its date line, `*Unreleased*` or `*December 26, 2026*`, which the release
tooling reads and dates. One paragraph may follow it, giving the contract versions or the requests the release answers.
Within every entry, a published one included, the changes come under these categories, in this order, each once, an
empty one left out:

| Category | Holds |
| --- | --- |
| Breaking changes | Existing usage that must change: the old behavior, the new one, and the **Migration** beside it |
| Security | A security change, and what affected consumers should do, under the project's disclosure policy |
| Added features | A new capability: its entry point and any setting that turns it on |
| Changed behavior | An existing behavior or default that changed compatibly |
| Deprecated features | Something still supported and to be replaced: its replacement and any agreed deadline |
| Removed features | A retired capability: its replacement or the way forward |
| Fixed issues | A visible defect: the symptom or the operation it affected first, then what now works |
| Performance improvements | A meaningful change in speed, memory or resource use, with the workload of a measured claim |

Each change is classified once:

1. A change that existing usage must follow is a breaking change, with its migration beside it, even where it's a
   security change.
2. Otherwise, a change whose security impact is the main reason to act is under Security.
3. Every other change goes under the category that best describes its outcome for the reader. A retirement that needs
   no migration is under Removed features.
4. A long category groups its changes under fourth-level headings by product area. In a short one, each change opens
   with the component or the action it affects.

A change is a bullet of its own, the highest-impact fixes first, opening with a bold lead, as
`- **The affected usage** what changes`. A breaking change gives its migration as its sub-item,
`  - **Migration** — the steps`.

**A published entry ends with its Work,** a third-level section after its categories, which keeps each roadmap item
the release delivered. Its table's columns are # · Work · Proposal · Model time, one row to an item, in the order of
their numbers, and a total row closes it, `| | **Total** | | **<hours>** |`. Work is the item's outcome, Proposal links
each proposal that set out the work, empty where none did, or reads *Unknown* where a migration's records don't settle
it, and Model time is the measured time, or — where no measurement is available. A proposal the repository no longer
holds is linked at the commit or the tag that holds it. The rows move from the roadmap's On dev as the release is
published.

### How the records change together

Each event changes the records it reaches in the same change:

| Event | Changes |
| --- | --- |
| An idea is raised | It goes under Proposed, linking its proposal where one is written. A decision it needs now goes under Needs a decision, with its recommendation |
| Work is agreed, before it starts | It takes a row under Next or Outstanding work, with Work details where its row isn't enough, linking its proposal where one sets out the work, and a decision a later session must keep is recorded |
| Design begins | Its row moves to In progress, at the stage Designing, then Awaiting approval once its question is under Needs a decision |
| A design is approved | The decision is recorded, linking the design, which stays in `docs/proposals/`, and the design and its plan are written before building. The item's Work details link them. Work scheduled for later goes under Outstanding work |
| Work starts | Its row is under In progress, at the stage Implementing, with its next step |
| A step lands | The plan marks it, and a change a consumer can notice joins the unreleased entry. The row's next step moves on |
| Work is blocked | Its row moves to Blocked, paused at its stage, naming what unblocks it, and moves back once it's unblocked |
| Building and its checks finish | The row moves to On dev, with its measured model time. A finished plan retires, its reasoning and its open gaps moved first |
| A candidate enters the release | The candidate command dates the changelog's entry as the release's first candidate is cut. A date alone doesn't prove publication |
| A release is published | Its rows leave On dev for the entry's Work table, with their proposals, and their Work details go. The requests it answers are closed, and Progress names it the latest release. An application's deployment is recorded when it happens |
| Work is deferred | Its row moves to Deferred, grouped with work that waits for the same reason, keeping its number with its title and linking its proposal. What already shipped is kept |
| A proposal is rejected | The decision is recorded, linking the proposal where it's kept in `docs/proposals/rejected/`, and the proposal leaves the roadmap |
| A decision changes | The old entry's line reads superseded, the two entries link each other, and the document that states the rule changes |

### The other documents

Each document type gives its information in this order. A technical explanation's headings keep the vocabulary of its
subject.

| Document | Reading order |
| --- | --- |
| A repository's README | Purpose, first use, a working example, the project's links |
| A design | Purpose, concepts, behavior and constraints, failure cases, examples, related decisions |
| An implementation plan | The approved design, the ordered steps and their verification, open issues and departures |
| A decision | The decision and its date, who decided it, why, what was turned down, its review or what superseded it |
| A request | The need, the workaround meanwhile, its status and target, how it's known to be done, the release that answered it |
| A specification | Scope, terms, rules, valid and invalid examples, the contract's history |
| A guide | Goal, prerequisites, steps, expected result, troubleshooting |
| A catalog | Area, what's available, a line of purpose each, a link to its reference |

The decision record and the requests keep their earlier entries in their form, as
[What outlives a session](#what-outlives-a-session) sets out.

### The check

The documents action holds every repository's documents to the standard, with no input to turn it off, through the
module's `Test-DocumentStandard`. A project's own documents check, on the machine or in CI, runs the action's
`Test-Document.ps1` or calls `Test-DocumentStandard` beside `Test-DocumentLink`, with the repository's `-Repository`
either way, so a decision's link by the repository's address counts. The check reads actual Markdown elements, outside
code and comments, so a fenced example never counts:

- each document's place and filename, and that a plan has a design of its subject;
- the README's four links, and that `docs/features-status.md` is gone where the roadmap holds what it held;
- the roadmap's sections, in order, Progress's two lines and its three tables, each table's columns or *None.* or
  *Unknown.*, each item's number used once across the roadmap and the changelog's Work tables, each Stage and Paused
  at from the list, each cell the session fills filled, each Work details block for an item that isn't released,
  under its anchor and its row's number and title, with its Goal, Scope, Done when and References, an On dev row
  for no published release, and each deferral's reason and condition;
- the changelog's entries: at least one headed by its version, the unreleased entry, the one that reads
  *Unreleased*, written in categories, and each entry that uses a category holding the categories in order, none
  empty, with each breaking change's migration, and each Work table's columns, its numbers, each Proposal, which links
  proposals in `docs/proposals/`, reads *Unknown* or is empty, and its total row;
- the five records' form, every entry included, each problem naming the record's line: each record's navigation
  line, the README's paragraph and its First use, Example and Project sections, each changelog entry's date line,
  categories, bold leads and migration sub-items, each decision's status line and fields, each request's heading,
  status line and fields, and the roadmap's form, as
  [the record form design](proposals/record-form-design.md#the-form-of-each-record) sets out;
- the requests, `docs/requests.md`, and no `REQUESTS.md` at the root;
- the decision record, `docs/decisions.md`, and no `DECISIONS.md` at the root, which holds each decided document's
  decision, and whose entries, every second-level heading but the Index and Decisions by area, each state one force,
  pair each supersession both ways, each **Supersedes:** linking its entries as `[<title>](#<anchor>)`, keep their
  identifiers and headings unique, and appear once in its index where it has one;
- the decision record's shape: no decision held as a table's row, and an index where it holds over 50 entries or
  64 KB;
- no table cell in the decision record, the roadmap or the changelog's Work tables over 400 characters of plain
  text;
- no template placeholder, text in double braces, left outside `docs/templates/`. A workflow's expression, `${{ }}`,
  is none.

It reads a link as the link check does: inline or by reference, its label wrapped across lines too, and a decision's
link by the repository's address too. An entry's force and its **Supersedes:** link an entry as `[<title>](#<anchor>)`
alone. It reads the Markdown documents alone, so it names a folder under `docs/` only where the folder holds one.

A proposal its records don't trace is named apart, as unrecorded, so the maintainer can decide it:

- a rejected proposal that no decision links;
- a proposal of an item at the stage Implementing or Verifying, on dev or released, where no decision links it;
- a proposal outside `docs/proposals/rejected/` that neither the roadmap nor a changelog's Work table links.

A link to any file of a proposal's own folder counts for the folder. A problem or an unrecorded proposal fails the
check. A pass says the records have their shape. Whether a migration is
right, a recommendation useful or a trigger real is a review's question.

The check also reports advisory findings, where a reader may struggle: a large document with few headings, finished
work in an active section, an active item without a link, a long Work details block, and in the roadmap a current
focus over one sentence, an item or a released item's proposal left *Unknown*, deferred rows that repeat another's
reason and condition, and released items that all give one model time. A finding never fails the check, as
[Advisory findings](proposals/readable-records-design.md#advisory-findings) sets out.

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
