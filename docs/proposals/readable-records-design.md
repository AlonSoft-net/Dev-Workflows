# Readable records design

How Dev-Workflows keeps a project's records readable as they grow: one roadmap that shows where the project stands
and what comes next, decision records a reader can navigate by subject, and checks that catch a record that's wrong.
It's written for the maintainer, who approved it, and for the sessions that build it in `1.0.0-rc.5`, as
[readable records](../decisions.md#records-stay-readable-at-size-in-the-release-after-100-rc4),
[their three choices](../decisions.md#readable-records-index-by-area-state-each-entrys-force-and-fail-on-their-objective-checks-at-once)
and [one roadmap](../decisions.md#one-roadmap-holds-where-the-project-stands-and-what-comes-next-its-status-reaching-dev-as-it-changes)
set out. It changes what [the documentation standards design](documentation-standards-design.md) sets for the
features status, the roadmap and the decision record, and keeps the rest of it.

## The measure

A reader new to the project finds where it stands, the work under way, what needs the maintainer, what's blocked and
why, what's next and when, and where the detail lives, within about 30 seconds of the rendered overview. That's about
two screens and at most one followed link. An agent finds the same answers without loading unrelated history.

A change to the standard is measured with representative questions against the records before and after it, each
answer located by its text, as the assessment measured them. The thresholds below mark where a reader may struggle.
No threshold invites shortening text mechanically: a finding says where the detail goes, and the 30-second question
decides.

## Reading levels

A record answers at three levels: an overview, a section to a subject, and the full reference. Each level links the
next, and detail is kept whole in its own home.

- **A summary cell is a summary,** about a sentence, readable alone. Its explanation, evidence and history go in the
  record its row links.
- **One state lives in one place.** A state, such as done or in progress, is recorded once, and a summary links it
  rather than copying it.
- **Each active item links its detail:** its design, plan, decision or request.
- **A long section groups its rows by area** under fourth-level headings, as the changelog's long categories do.
- **When a record grows hard to navigate,** current work is separated from history, independent subjects are split by
  area, the record gets an index, detail moves to the record that owns it, and a finished plan retires. A reader
  understands one action from the overview and at most one linked document. There are no length limits.

## The roadmap

The roadmap, `docs/roadmap.md`, is the one document that tracks the work still to release. It replaces the features
status and the roadmap of earlier releases. Someone opening it understands, from its first screen, where the project
stands, what's being worked on, what's next and what's preventing progress, and reads further only for more detail:
each section down the page is more detailed than the one before. It holds these sections at the second level, in this
order and nothing else at that level, the same in every project, with no setting:

| Section | Holds | Columns |
| --- | --- | --- |
| Progress | Where the project stands, and the open work in progress, next and blocked | Its two lines, then In progress, Next and Blocked |
| Needs a decision | An open question the maintainer can answer | Question · Recommendation · Affects |
| On dev | Work done on `dev`, in no published release yet | # · Change · Target · Model time |
| Outstanding work | Approved work that isn't selected for Next | # · Work · Area · Expected outcome |
| Work details | A block for each item that needs more than its row | Goal, Scope, Done when and References |
| Proposed | An idea awaiting approval | Proposal · Expected benefit |
| Deferred | Work deliberately set aside | Work · Why it waits · Revisit when |

A table with nothing in it reads *None.* A table whose contents are unconfirmed reads *Unknown.*, which a migration
leaves for the maintainer to settle, and nothing else does.

### Progress

Progress comes first, and opens with two lines:

```markdown
**Latest release** [`1.0.0-rc.6`](../CHANGELOG.md#100-rc6) · **[On dev](#on-dev)** `1.0.0-rc.7`

**Current focus** One sentence about the current goal.
```

A project with no release yet writes *No release yet* in place of the latest release. Three tables follow, each under a
third-level heading:

| Table | Holds | Columns |
| --- | --- | --- |
| In progress | Work actively moving | # · Work · Target · Stage · Next step |
| Next | Work selected to start next, the first to start first | # · Work · Target · Expected outcome |
| Blocked | Work that can't move until something happens | # · Work · Target · Paused at · What unblocks it |

Stage is the activity under way: Designing, while the approach is worked out, Awaiting approval, while its question is
under Needs a decision, Implementing, or Verifying, while its remaining checks, review or consumer testing run. Paused
at is the stage blocked work resumes at: one of those, Next, or Outstanding for approved work that wasn't selected.

### The items

An item is a piece of agreed work. It has one row, in the section that gives its state, and the row moves as the state
changes, so no column repeats the state and the roadmap states it once.

- **An item's number is kept for good,** never reused or renumbered as its row moves or the work is reordered, so a
  link to it stays valid. The changelog keeps it once the work is released. New work takes the next number after the
  highest the roadmap and the changelog give.
- **Priority orders each table,** the next to start first. The number is for reference and orders nothing.
- **Target is the release the work is meant for,** or — where none is assigned.
- **A cell is short.** Simple work fits its row. An item that needs more links its title to its Work details,
  `[<Title>](#work-<number>)`.
- **Work done before a project adopts the form may take one item to a release,** named for the release's main effect,
  where the project's history doesn't separate its pieces of work. From adoption on, an item is a piece of work.

### On dev and the release

On dev holds each item done on `dev` and in no published release, with its Change, the completed outcome, its Target
and its Model time. As a release is published, each of its rows leaves the roadmap for the release's changelog entry,
which keeps the item's number, its outcome, its proposal and its model time in its Work table, as
[the changelog's Work](../records.md#the-changelog) sets out, and the item's Work details go. The changelog is then the
one record of what each release delivered and the time it took, and the roadmap holds only what's still to release.

### Work details

A Work details block explains an item its row can't. It's optional: simple work has none.

```markdown
<a id="work-148"></a>

### 148. Account settings

**Goal** Why the work matters.

**Scope** What changes, and its important limits.

**Done when**

- An observable result.

**References** [The design](proposals/account-settings-design.md) · [The decision](decisions.md#the-account-settings)
```

- **The block's anchor and heading give its row's number and title,** and the anchor stays when the title changes. Its
  state and its target stay in the row.
- **Its fields are among Goal, Scope, Done when and References, in that order.** An open item's block gives Goal,
  Scope and Done when. An item on dev may give References alone, which keep its proposal linked until it's
  released. A project's own subsections and tables may follow Scope.
- **References link the proposal that sets out the work,** and its decisions and requests. An item whose work a
  proposal sets out has a block, so its proposal is linked while it's open.
- **A block belongs to an item still on the roadmap,** and goes as the item is released.

### The other sections

- **Needs a decision** holds each open question with its recommendation, and names the items it affects by number,
  as #12. An approval is never inferred from a proposed target.
- **Outstanding work** is approved work with no place in Next yet, its Area and its Expected outcome given, with no
  release promised.
- **Proposed** holds each idea awaiting approval, its title linking its proposal where one is written.
- **Deferred** holds work set aside until something changes, its reason and its condition given once. Related work
  that shares the reason and the condition is one row, the identifiers of its parts kept with its title.
- **A rejected proposal leaves the roadmap.** The decision record keeps the decision, linking the proposal where it's
  kept in `docs/proposals/rejected/`. A new decision can reopen it, linking back to it.

### Measuring model time

`Measure-WorkTime` reads the author times of a revision range or a list of commits, which a rebase, a cherry-pick and an
amend keep, and returns the active time. It counts each branch the commits were worked on apart and sums them, so
agents working side by side each count: a commit continues its parent's branch where its parent is among the commits
and authored no later, and a commit authored before its parent, rebased onto work done beside it, starts a branch of
its own. A branch's first commit counts from the commit it was made from, where that one took its place within the
hour before, and as a fresh start of 15 minutes otherwise. Within a branch, each commit adds its interval since the one
before, and an interval of more than an hour is a fresh start. It reads only what the history holds, so time spent
before the commit a piece of work was made from makes it a lower bound. It's the measure every row uses, so rows
compare with each other.

The session that finishes a piece of work measures it, over the commits it knows the work made, and writes the result
in the change that moves the row to On dev. A project that adopts the form measures its history by release, between
its release tags. A row whose time isn't available gives —, which never means zero.

### The status on `dev` while agents work

`dev` shows each row's start and end as it happens, while several agents' work waits on an integration branch:

1. **The primary session commits a row's start straight to `dev`,** and marks its end in the commit that follows the
   landing. A step between leaves the row as it is. The commit changes the roadmap alone, and passes the documents
   check before it's pushed.
2. **Agents never change the roadmap.** Their commits carry every other record their change makes false, the
   changelog line and the design included.
3. **`Complete-IntegrationBranch` rebases the integration branch onto `dev` where `dev` gained roadmap commits
   alone,** in a temporary worktree of its own, so the primary session never rebases a branch no worktree checks out.
   The rebase brings in the roadmap's commits alone, so it has no conflict.
4. **It lands the rebased tip on the run that passed before the rebase,** where the rebased tree differs from the
   passed one in the roadmap alone and the links' and the standard's checks pass on the rebased tip. A diagram parses
   on its own, and each roadmap commit passed the whole documents check before it was pushed. Any other difference
   needs a run of its own, as it does today.
5. **The primary session moves the row to On dev** in the commit that follows the landing, with its model time.

## Decision records

### Each entry states its lifecycle

The line under an entry's heading, after its date and who decided it, ends with its state:

- the implementation state, where the project keeps one, such as *Accepted* or *Implemented*;
- then its force: *In force*; *Superseded by* the entry that replaced it, linked; or *Superseded in part by* that
  entry, naming the part replaced and what stays in force.

Every entry states its force, *In force* included, so an entry read alone says whether it holds, and an agent needn't
infer that no mark means in force. The migration generates the line for each entry, and it's reviewed.

### Supersession links both ways, in one form

The superseded entry's state links its replacement. The replacement carries **Supersedes:** and a link, with *in
part:* and the part where it replaces only a part. The replacement says why the earlier decision no longer holds.

### Titles, anchors and the index

- **An entry has a concise title and a stable anchor,** with an explicit `<a id>` where the record gives entries an
  identifier. Every second-level heading of the record is an entry, but its Index and its Decisions by area.
- **A large decision record has an index by area, areas first:** a short table of the record's areas at its top, each
  linking its list, and each area's list of titles, newest first, at the record's end. The areas are the project's
  own, for its domain. The index is written by hand, and the index check verifies it.
- **A record over 50 entries or 64 KB has an index,** and a smaller record may have one.

### Restructuring an old record

A decision record kept before the standard is restructured as its project takes the standard, keeping identifiers,
meaning, rationale, authorship, dates, alternatives, supersessions and inbound links, in two changes reviewed apart:

1. **The mechanical change:** each row becomes an entry, a heading with its identifier and an explicit anchor, and its
   fields as the entry's parts, in the record's order. A script compares each entry's text with its row's, layout
   aside, and lists every reference to an identifier from the project's other documents, each of which must name an
   entry.
2. **The editorial change:** titles, the lifecycle line, the index, and simpler wording where the meaning and every
   qualification stay. It's reviewed against the mechanical result, so every difference is an editorial one.

No decision stays a row of a table: the check fails a table in the record whose header names a Decision column. A
project that keeps several decision records merges them into `docs/decisions.md`, each one's entries restructured, and
every link to them re-pointed.

## Retiring a delivery history

A finished delivery history leaves the active records once everything live in it has a home:

1. List what the history still holds that's live: open tasks, questions, dependencies, enduring rationale and
   requirements.
2. Give each one a home. Each active phase that has a design gets a plan holding its open tasks verbatim, its
   objective and its dependencies. A phase with none gives each open task a row in the roadmap's section its state
   gives, with a whole number of its own and Work details that name the task's old number. A question goes to Needs a
   decision, and rationale and requirements go to a design or a decision.
3. Verify by script that each open item has exactly one home.
4. Keep the history's finished items as rows of their releases' Work tables in the changelog, one line each, and link
   the history at its last commit from the changelog.
5. Re-point the inbound links: a link that cites the history goes to the pinned copy, and one that cites live work
   goes to its new home.

The current state never needs git history: the roadmap states it, and the pinned link serves the history alone.

## The checks

`Test-DocumentStandard` gains the checks below. An objective check finds something wrong whoever reads it, and fails
the documents check from the release that adds it, so a project fixes what it finds in the commit that takes the
release. An advisory finding marks where a reader may struggle, and only reports, since whether text reads well is a
reviewer's judgment.

### Objective checks

| Check | What it verifies |
| --- | --- |
| Links and anchors resolve | Every relative link names a file, every anchor a heading or an id, and a link pinned to a commit a ref, path and anchor that exist. It runs today |
| The roadmap's shape | The sections, in order, and Progress's two lines and three tables. Each table's columns, *None.* or *Unknown.* Each item's number used once across the roadmap and the changelog's Work tables. Each Stage and Paused at from the list, and each cell the session fills filled. Each Work details block under an item's anchor, number and title, with its four fields in order. No On dev row for a published release, and each deferral's reason and condition |
| The changelog's Work | Each published entry's Work table, last: its columns, its numbers, each Proposal, which links proposals, reads *Unknown* or is empty, and its total row |
| Supersession pairs | Each *Superseded by* names an entry whose **Supersedes:** names it back, and each **Supersedes:** names an entry marked superseded by it |
| Lifecycle consistency | Each entry has exactly one force. An entry another one supersedes doesn't read *In force*. No index lists an entry superseded in full as in force |
| Index completeness | Where a record has an index, each entry in force appears in it exactly once, and each of its links resolves |
| Unique identifiers and anchors | No two entries share an identifier or a heading, since GitHub numbers a repeated heading and a link written for one silently reaches the other |
| The record's shape | No table holds decisions as its rows. A record over 50 entries or 64 KB has an index. No cell of a table in the roadmap, the decision record or a changelog's Work table is over 400 characters of plain text |

The decision record's checks read entries that have headings, at the record's entry level.

### Advisory findings

| Finding | Reports |
| --- | --- |
| A large document with few headings | Over 32 KB, and over 16 KB to each heading |
| Finished work in an active section | A row of Needs a decision or Outstanding work, or a Work details block, that reads done |
| An active item without a link | An item in In progress, Next, Blocked or Outstanding work that links, in its row and its Work details, no design, plan, decision or request. An item at the stage Designing is exempt |
| A long Work details block | A block over 250 words |
| A current focus over one sentence | Progress's Current focus of more than one sentence |
| An item left *Unknown.* | An item paused at *Unknown.*, or a released item whose proposal reads *Unknown* |
| A repeated deferral | A Deferred row whose reason and condition another row repeats, where one row reads easier |
| One model time for every released item | Released items in the changelog's Work tables that all give one model time |

## Compatibility

`1.0.0-rc.5` takes these breaks on [the maintainer's decision](../decisions.md#records-stay-readable-at-size-in-the-release-after-100-rc4),
each with its migration. They affect every project, since `actions/documents` holds every repository to the
standard, and every caller of `Test-DocumentStandard`.

| Break | Migration |
| --- | --- |
| The features status and the roadmap become one roadmap | Move each row to its new home, as [the list below](#moving-to-one-roadmap) sets out |
| The README gives four links | Its links are labeled Roadmap, Changelog, Decisions and Requests |
| Each decision entry states its lifecycle | Add the line to every entry, generated and reviewed |
| Supersession links both ways, in one form | Fix each one-way pair the check names, and move each mark to the one form |
| The new objective checks fail | Fix what they find, in the commit that takes the release |
| The documents check always holds the standard, on [a later decision](../decisions.md#every-project-meets-the-documentation-standard-with-no-switch-to-turn-it-off) | Adopt the standard, as [Adopting it](../records.md#adopting-it) sets out, and remove the `standard` input |

### Moving to one roadmap

1. Measure the project's history by release, between its release tags, and write a row of each released version's
   Work table in the changelog for each release, or for each piece of work where the history separates them.
2. Make each In progress row a row of In progress at its stage, each Next item a row of Next, and each Later item a
   row of Outstanding work, each with Work details where its row isn't enough.
3. Make each Awaiting release row a row of On dev.
4. Make what Available lists rows of its releases' Work tables, or move it to the catalog the README links.
5. Move Needs a decision, Outstanding work, Proposed and Deferred as they are, and leave each rejected proposal to the
   decision that rejects it.
6. Move each live item the steps above don't name to its home, wherever the old records keep it: in a section of
   another name, in prose, or in another document, such as a second roadmap or a history. Done work becomes a row of
   a Work table or of On dev, open work a row in the section its state gives or of Deferred, an open decision a row
   of Needs a decision, and a request an entry of `docs/requests.md`. A list of what's built goes to the catalog the
   README links, and a history retires as [Retiring a delivery history](#retiring-a-delivery-history) sets out.
7. Re-point each link to the features status and to each document the roadmap replaces: one that cites its history
   goes to the copy at the last commit that held it, and one that cites live work goes to the roadmap. Then remove
   them.

The rest is compatible: reading levels, summary cells, one state in one place, links to the detail, grouped rows,
titles and the index, restructuring an old record, retiring a delivery history, and the advisory findings.

## What changes in Dev-Workflows

- [Records](../records.md) states the one roadmap, the lifecycle and the index, and the `dev-workflows-documenting`
  skill their short form.
- [Agents](../agents.md#landing-several-agents-work) and the `dev-workflows-orchestrating` skill state the status on
  `dev` while agents work, and `Complete-IntegrationBranch` accepts a rebase that changed the roadmap alone.
- `modules/Documents.psm1` gains the checks and `Measure-WorkTime`.
- `docs/templates/` and `docs/examples/` hold the roadmap in its new form, and lose the features status.
- Dev-Workflows' own records migrate first, in the release itself: its roadmap, its README's links and its decision
  record, with its lifecycle lines and an index of its areas. The checks run on its records before they run on any
  consumer's.

## Turned down

- **Explaining every item below the table, done ones included,** which grows with every release.
- **A status column in each table,** which repeats the state its section gives.
- **Released work kept in the roadmap,** which grows with every release and pushes the open work off the first screen.
- **Rejected proposals indexed in the roadmap,** which the decision record already keeps.
- **A status reaching `dev` only with the integration branch,** which hides the work from a maintainer watching `dev`
  until it lands.
- **The whole decision index at the top of the record,** which moves a recent decision from 1.3 screens to 2.8.
- **Marking only the superseded entries,** where a forgotten mark looks the same as no mark.
- **One advisory release before the objective checks fail.**
- **An index generated from an area field on every entry,** which adds a field and a command for an index whose areas
  and titles are editorial.
- **A person estimate written after the work,** which would be a guess presented as an estimate.
- **Keeping deferred, proposed and rejected work in Progress,** which holds the open work alone.
