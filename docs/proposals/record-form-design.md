# Record form design

It carries out [the decision](../decisions.md#every-projects-records-take-the-form-their-templates-give-in-100-rc7)
that every project's records take the one form [Dev-Workflows' templates](../templates/README.md) give them,
Dev-Workflows' own first. It's written for whoever builds it in `1.0.0-rc.7` and for each project that takes the
release.

Each template fixes its record's form: the navigation line under the title, the sections and their order, each entry's
heading, status line and fields, and how each item opens. The documents check holds every project's five records to
that form, every entry in them included, so a record that departs from it fails. `Convert-RecordForm` rewrites the
part of a record a script can change without losing a word, and lists the rest for the project's session.

## Concepts

- **A record's form** is what its template fixes. What each entry says is the project's own.
- **The five records** are `README.md` and `CHANGELOG.md` at the repository's root, and `docs/roadmap.md`,
  `docs/decisions.md` and `docs/requests.md`, as
  [the decision on their paths](../decisions.md#the-decision-record-and-the-record-of-requests-live-in-docs-from-100-rc7)
  sets out. The documents check fails a decision record or a record of requests kept at the root.
  Each has its template: [repository-readme.md](../templates/repository-readme.md),
  [CHANGELOG.md](../templates/CHANGELOG.md), [decisions.md](../templates/decisions.md),
  [requests.md](../templates/requests.md) and [roadmap.md](../templates/roadmap.md).
- **The mechanical part** of a conversion changes layout and labels alone, such as a field's name, a status line's
  order, a navigation line or a heading's number. Every word of each entry stays, which the command verifies.
- **The editorial part** needs a reader's judgment, such as a changelog item's category, a released roadmap row of a
  release the changelog doesn't name, or a field the template has no place for.

## The form of each record

The check holds each rule below as an objective check: a record that breaks one fails. A rule marked advisory reports
where a reader may struggle and fails nothing, as the [readable records](readable-records-design.md#the-checks) set
out.

A navigation line is the first line after the title. It opens with its template's links, in order, and may add a link
the project's readers need after them, such as a catalog, a deployment record or an index.

### The README

1. The title, then a paragraph of what the project does, who uses it and what it makes possible.
2. `## First use`, the first section: the prerequisites, the installation and the shortest complete path to a result.
3. `## Example`: one representative example with its result.
4. Any other section a reader needs, such as a guide's chapters.
5. `## Project`, the last section, holding the navigation line
   `[Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) · [Decisions](docs/decisions.md) · [Requests](docs/requests.md)`,
   each path the project's own.

### The changelog

- **The navigation line** is `[Roadmap](docs/roadmap.md) · [Decisions](docs/decisions.md)`. No prose stands between
  it and the first entry. What an introduction said goes into the README or a link on the navigation line.
- **Each entry** is headed by its version, as ``## `1.0.0` ``, with its date line first: `*Unreleased*` or
  `*December 26, 2026*`. A paragraph may follow the date line, giving contract versions or the requests the release
  answers, by the project's own numbers.
- **Every entry, a published one included,** holds only the eight categories, in their order, each once and none
  empty: Breaking changes, Security, Added features, Changed behavior, Deprecated features, Removed features, Fixed
  issues and Performance improvements.
- **Each item opens with a bold lead,** as `- **The affected usage** what changes`.
- **Each breaking change gives its migration as its sub-item,** `  - **Migration** — the steps`.

### The decision record

- **The navigation line** is `[Roadmap](roadmap.md)`. A large record's index follows it, and each area's titles close
  it, as now.
- **Each entry** is a second-level heading stating the decision as an outcome. An explicit anchor before it stays.
- **Its status line** comes first: `*December 26, 2026 · Decided by the maintainer · Accepted · In force*`. Its date
  is the day the decision was taken. Where only the day it was recorded is known, the date reads `Recorded on <date>`,
  which never stands for the day it was taken or dates a supersession. Where no record shows who took the decision,
  `Decision-maker not recorded` stands in place of `Decided by <who>`. Either date goes with either decision-maker.
  The outcome is Accepted, or Rejected for a decision that declined a proposal. The force is `In force`,
  `Superseded on <date>, by <link>` or `Superseded in part on <date>, by <link>: <the part>`, as now. Where no record
  gives the date it was superseded, the force reads `Superseded, its date not recorded, by <link>` or
  `Superseded in part, its date not recorded, by <link>: <the part>`.
- **Its fields** are among Decision, Why, Alternatives, Applies to, Review and Supersedes, in that order, each
  written `- **Decision:** …` or followed by a nested list. Every entry gives Decision and Why, which reads
  `- **Why:** Not recorded.` where no record gives the reason. Supersedes is given once for the entries it replaces
  in full and once for those it replaces in part, as the check already reads it.
- **A field the project declares** follows Supersedes, once, where the project's own rules require it of a decision.
  The project names each in `dev-workflows.json`, as `"records": { "decisionFields": ["Legal documents"] }`, which
  `ConvertFrom-ProjectFile` reads and checks as it checks every other key, and the check allows no other field.

### The record of requests

- **The navigation line** is `[Roadmap](roadmap.md) · [Changelog](../CHANGELOG.md)`.
- **Each request** is headed `## <number>. <the requested outcome>`, by the project's own whole number. The requests
  the project filed and those it answers make one list. A heading that carried a prefix, such as `R11`, keeps its old
  anchor as an explicit id before it, so every link to it still resolves.
- **Its status line** comes first: `*<state> · <target>*`, the state Open, Planned, In progress, Answered, Deferred
  or Rejected, and the target an agreed version or Unscheduled.
- **Its fields** are among Need, Current workaround, Related record, Acceptance, Evidence and Answered in, in that
  order, each written `- **Need** — …`. Every request gives Need. An answered request gives Answered in, and a
  deferred or rejected one links its decision there instead.

### The roadmap

The roadmap takes the sections [Records](../records.md#the-roadmap) gives it, as
[the readable records design](readable-records-design.md#the-roadmap) sets them out:

- **Progress's first line** is its navigation line, `**Latest release** <version> · **[On dev](#on-dev)** <version>`,
  `No release yet` for the latest release before the first, and its second `**Current focus** <one sentence>`.
- **Each item has one row,** in In progress, Next, Blocked, On dev or Outstanding work, its number used once across
  the roadmap and the changelog's Work tables, its Stage or its Paused at from the template's list.
- **Each Work details block** has its anchor, its row's number and title, and its fields among Goal, Scope, Done when
  and References, in that order, an open item's giving Goal, Scope and Done when.
- **Each published changelog entry ends with its Work table,** # · Work · Proposal · Model time, and its total row,
  `| | **Total** | | **4.2 h** |`.

## The conversion command

`Convert-RecordForm -Path <root>` converts the five records of the repository at the root, in place, and
returns the editorial worklist. With `-WhatIf` it lists each change and writes nothing. `-Repository` names the
repository a copy's `dev-workflows.json` is read for, where no origin names it. `-Release` names the release being
made, the one the project's documents check is given, where the root keeps no `VERSION`.

1. **It moves the decision record and the record of requests** from `DECISIONS.md` and `REQUESTS.md` to
   `docs/decisions.md` and `docs/requests.md`, where the project keeps them at the root, and rewrites every link to
   either in the repository's documents, its anchor kept. A link into the repository at a release's tag other than the
   one `VERSION` names, or at a commit, keeps the old path, which the ref holds, and goes on the worklist. A mention of
   an old path outside a link's target, a link's text among them, goes on the worklist too, in a document and in every
   other text file the repository keeps, such as a `.dockerignore`, a test or a script. Such a file stays as it is,
   since only a session can tell what its mention means. A file holding a NUL is binary and left out.
2. **It rewrites the mechanical part,** as the table below gives it.
3. **It verifies each entry's words,** layout and labels aside, against the record before it, every record before
   it writes any, and writes no record whose words would change or that isn't UTF-8. Once the others are written, it
   names the entry where a record's words would change, and the line where a record isn't UTF-8.
4. **It returns the worklist:** each departure it left, by record and line, in the check's own words.
5. **It's idempotent:** a converted record converts to itself.

Each row converts only where a rule of the records guarantees the two forms say the same, and the table names that
rule. A rule of [Records](../records.md) before `1.0.0-rc.7` is named as the old rules.

| Today | The form | The rule that guarantees it |
| --- | --- | --- |
| No navigation line, or another one | The template's, with the project's own links after it, and the text it gave after them in a paragraph of its own | The template gives each record's navigation line; the project's links and text stay as they are |
| A decision's `*[Recorded on ]<date>, by <who>, approving <link> · <force>*` | `*[Recorded on ]<date> · Decided by <who> · Accepted · <force>*`, and `- **Applies to:** <link>` | An approval of a proposal accepts it, and the template's Applies to names the design or rule a decision applies to |
| A decision's `*[Recorded on ]<date>, by <who> · <force>*` | `*[Recorded on ]<date> · Decided by <who> · <force>*` | Records: the status line gives the entry's date, the day it was taken or Recorded on the day it was recorded, who took the decision and its force |
| A decision's `*[Recorded on ]<date>. Decided by <who> · …*` or `*[Recorded on ]<date> · Decided by <who> · …*`, with or without its outcome and its implementation state | The template's status line, its outcome and its state where it gives them | The same rule |
| A decision's `*[Recorded on ]<date>[. Introduced in <release>]. Original decision-maker unrecorded[. Confirmed by <whom> on <date>, or Reasons confirmed by …][ · <outcome>][ · <state>] · <force>*`, its parts after the date set apart by `. ` or ` · ` | `*[Recorded on ]<date> · Decision-maker not recorded · [<outcome> · ][<state> · ]<force>*`, and what it says of the release that introduced the entry and of the confirmation opening its Review, in their words | Records, old and new, and the maintainer's decision that keeps Recorded on: the status line gives the entry's date, Recorded on naming the day it was recorded where the day it was taken is unknown, and says where no record shows who took the decision; the review, a confirmation and a correction of the release that introduced the entry, is its Review |
| A decision's Decided | Decision | The template's field for what was decided |
| A decision's Turned down or Declined | Alternatives | The template's field for the approaches declined |
| A decision's Kind, where the index lists the entry under that area | Removed | Records: a large record's index lists each entry under its area |
| A decision's Kind that adds a qualifier to the area the index gives | The qualifier alone, as the entry writes it, on the worklist for the session to place | The same rule, for the area alone |
| A decision's field written in another form, as `- **Decision**: …` | `- **Decision:** …` | The template's form of a field |
| A decision's or a request's fields in another order | The template's order, a field the project declares after Supersedes, and the list as tight or loose as it was | Records and Requests: the fields come in the template's order |
| A request's Needed | Need | The template's field for what the consumer needs |
| A request's Done when | Acceptance | The template's field for when the request is met |
| A request's Answer | Answered in | The template's field for the release that answers it |
| A request's Producer's record | Related record | The template's field for the record on the other side |
| A request's field written in another form, as `- **Need:** …`, a field the template has no place for included | `- **Need** — …`, its label kept, and the list as tight or loose as it was | The template's form of a field |
| A request headed `R11. …` or `R011 · …` | `11. …`, with its old anchor as an explicit id | The template: a request keeps its number, and its anchor stays |
| A changelog item's `**Migration:** …` inline | Its sub-item `  - **Migration** — …` | Records: a breaking change gives its migration as its sub-item |
| A changelog sub-item `  - **Migration:** …` | `  - **Migration** — …` | The same rule, for its form |
| A changelog item without a bold lead | Its opening clause, up to the first colon or full stop before a space or the line's end within twelve words, in bold. A comma ends none, since it can part a list's items, nor does the full stop of an abbreviation such as e.g., and an item with neither stays for the session | Records: a change opens with a bold lead; the emphasis alone changes |
| A changelog date in another form | `*Month D, YYYY*` | Records: the date line's form; the date stays |
| A changelog date line that carries more after its date, such as its contract versions | The date line alone, and what it carried in the paragraph after it, on the worklist for a test that parses the old line | Records: one paragraph after the date line gives the contract versions or the requests the release answers |

Its rows for the roadmap of `1.0.0-rc.7` follow, under [The roadmap of `1.0.0-rc.7`](#the-roadmap-of-100-rc7).

Everything else stays for the session, on the worklist:

- a decision with no author, which the converter never infers;
- an outcome the status line doesn't give, since the old rules gave none and recorded a rejected proposal as a
  decision too;
- the date of a supersession the line doesn't give, since the replacement's date is when it was recorded, which for
  an entry recorded after its decision isn't when the supersession took effect;
- the roadmap's Latest release and On dev where its navigation line doesn't give them, since a changelog entry is
  dated as its first candidate is cut, and a date alone doesn't prove publication;
- a field the template has no place for, such as a request's Asked by, which names who asked where Related record
  names a record on the other side;
- a changelog entry without categories, an introduction to move, a README's sections, and a released roadmap row of
  a release the changelog doesn't name.

### The roadmap of `1.0.0-rc.7`

A roadmap with a progress table, the form before `1.0.0-rc.7`, takes the maintainer's form of
[the roadmap](readable-records-design.md#the-roadmap). The maintainer's rules for it guarantee each row:

| Before | The form | The rule that guarantees it |
| --- | --- | --- |
| The header line's Latest release and On dev | Progress's first line, `**Latest release** <as given> · **[On dev](#on-dev)** <its version>`. Its links to the changelog, the decisions and the requests go, and the project's own links stay after it | The template gives Progress's first line; the records it links are the ones the template's links lead to, and the project's own links stay as they are |
| The opening's sentences | `**Current focus**` and the sentences after it, for the session to make one | The template's Current focus says where the project stands now |
| A ☑ Released row | A row of its release's changelog entry's Work table, `\| <#> \| <work> \| <proposal> \| <model time> \|`, its link to that entry dropped and its other links pointed from the root, in the order of their numbers, and the release's total row after them. A release with no entry in the changelog, or a row that stands for a whole release the changelog doesn't name, stays for the session | Released work leaves the roadmap, its number, outcome and model time kept in the changelog |
| A released version's total row | The Work table's total row, `\| \| **Total** \| \| **<hours>** \|`, its hours as given, or the sum of its rows' where it gave none and each gives a measured time. A row whose work names its own release stands for the whole release, and beside the release's other rows, which its time may count too, a total none is given for stays for the session | The same rule |
| A ☑ On dev row | On dev's row, `\| <#> \| <work> \| <release> \| <model time> \|` | The section gives the state |
| A ◐ Designing, ◐ Awaiting approval, ◐ Implementing or ◐ Verifying row | In progress's row, its Stage the status's word and its Next step empty, for the session | The same rule, and Stage gives the activity |
| A ☐ Next row | Next's row, its Expected outcome empty, for the session | The same rule |
| A ☐ Later row | Outstanding work's row, its Area and Expected outcome empty, for the session, its release dropped where it's empty, —, - or Unscheduled. A release that names a condition, as After `X`, stays for the session | Outstanding work is approved work with no place in Next |
| A row whose status ends · Blocked | Blocked's row, paused at the status's word, Later as Outstanding, and What unblocks it empty, for the session | The section gives the state, and Paused at the stage it resumes at |
| A row of *Unknown* status | Blocked's row, paused at *Unknown.*, What unblocks it empty, for the session | A row of unknown status is open, and stays until the maintainer settles it |
| A row's Proposal, of a row that stays on the roadmap | Its links in the item's Work details' References, a block made for it where the item has none | References link the proposal that sets out the work |
| A row's model time estimate | Dropped, as the template keeps no estimate, and an On dev row's cell left for the session to fill with its measurement or — | An estimate is no measurement, and On dev gives the measured time |
| The work's `### <#>. <title>` and its text | Work details' block, `<a id="work-<#>"></a>` and the heading, its text kept for the session to write as Goal, Scope, Done when and References | The template's Work details block for an item that needs more than its row |
| Needs a decision's What it affects | Affects | The template's column for what a question affects |
| Outstanding work's `\| <gap> \| <what closes it> \| None \|` | Outstanding work's row, the next number, `\| <#> \| <gap> \| \| <what closes it> \|`, its Area empty for the session | Outstanding work is approved work, and What closes it the outcome its completion achieves |
| Outstanding work's row with a dependency | Blocked's row, the next number, paused at Outstanding, What unblocks it the dependency | A prerequisite not yet met blocks the work it precedes |
| Proposed's `- **<idea>** — <text>` | Proposed's row, `\| <idea> \| <text> \|` | The template's columns for an idea and what it would bring |
| Deferred's Reconsider when | Revisit when | The template's column for the deferral's condition |
| Rejected proposals, each item linking a decision | Removed | A rejected proposal leaves the roadmap, and the decision record keeps it. An item that links no decision stays for the session |
| The sections in another order | The template's order, The work as Work details | The template's order |

The converter verifies that each word of a released row reaches its changelog entry's Work table, and that every
other word stays in the roadmap but the removed rejected proposals', which the decision record keeps. A cell the
template adds, such as a Next step, stays empty for the session, and the check names it.

### Adding a conversion row

Dev-Workflows owns the conversion and adds to it as projects' records show new forms. A session adds a row on its own
where the transformation:

- normalizes layout, formatting, labels or field order;
- keeps all substantive content and historical meaning;
- introduces no assumption, interpretation or inferred fact;
- is deterministic and idempotent;
- has automated regression coverage and an independent review.

A row whose equivalence no rule guarantees leaves that part on the worklist. Another historical form of a concept a
row already converts needs no approval. A change to a target template, to the record semantics or to this policy
needs the maintainer's. Each project's session decides what needs knowledge of its own records.

## Rollout

1. **`1.0.0-rc.7` carries the check and the command,** and Dev-Workflows' own five records converted, in the same
   change set, so its own gate holds them first.
2. **Each project tries the conversion in its pre-test of the candidate:** in the pre-test's worktree, it runs
   `Convert-RecordForm` from the candidate's checkout, does its worklist and runs the candidate's documents check,
   committing none of it to its own line, as [Pre-testing a candidate](../requesting.md#pre-testing-a-candidate) sets
   out.
3. **Each project's take of `1.0.0-rc.7`** makes the conversion, as the release's migration, in a commit of its own,
   `docs: take the records' template form`, with the released command, and lands it with the take's commit through
   an integration branch, since neither passes the documents check without the other. The take then passes the
   check, and no later change can drift from the form.

## Compatibility and migration

This is a breaking change: from `1.0.0-rc.7`, the documents check fails a record that departs from its template's form,
a published entry included, and a decision record or a record of requests at the root. A link from another repository to
either at a branch breaks with the move, and the project that holds it fixes it as its documents check names it. A link
at a release's tag keeps resolving. It affects every project that follows Dev-Workflows, each of which departs today.
The migration is the rollout's third step. It supersedes the rule that a published entry never has to change, which the
[documentation standards design](documentation-standards-design.md#adoption) and [Records](../records.md#the-documents)
stated, as the maintainer's proposal allows: historical reformatting is a separate reviewed change, with an explicit
check for lost meaning.

## Failure cases

- **A record the command can't read,** such as an entry without a status line, stays as it is, and the worklist
  names it.
- **A rewrite that would change an entry's words** is refused, naming the entry, and nothing of that record is
  written. Every other record is written first, so one error names each record refused.
- **A record that isn't UTF-8** is left as it is, naming its line, and a root that isn't a folder is refused.
- **A record that exists at both its paths,** such as `DECISIONS.md` beside `docs/decisions.md`, is refused, naming
  both, and neither is written.
- **A request number two lists share** is left for the session, which renumbers one and keeps its old anchor.

## Turned down

- **The templates changed to fit Dev-Workflows' current records,** which would leave the form the maintainer wrote.
- **Each session converting by hand,** which can't keep every word of a record of more than a thousand entries.
- **Published entries kept as they are,** which leaves every record looking as it did.
- **Advisory findings alone,** which fail nothing, so a record stays as it was.

## Verification

- **The check:** a departure planted from each objective rule fails it, naming the record, the line and the rule,
  and each template's own example passes.
- **The command:** run on an export of every project's `dev`, a copy it writes in. Every entry's words stay, a second
  run changes nothing, and the worklist lists what's left, the documents check's problems included.
- **Dev-Workflows' records:** converted, they pass the check in its own gate.
- **The consumers' pre-tests:** each project shows its converted records passing the candidate's documents check.

## Related decisions

- [Every project's records take the form their templates give, in `1.0.0-rc.7`](../decisions.md#every-projects-records-take-the-form-their-templates-give-in-100-rc7)
- [The decision record and the record of requests live in `docs/`, from `1.0.0-rc.7`](../decisions.md#the-decision-record-and-the-record-of-requests-live-in-docs-from-100-rc7)
- [Dev-Workflows owns the records' mechanical conversion, and converts only what a rule guarantees](../decisions.md#dev-workflows-owns-the-records-mechanical-conversion-and-converts-only-what-a-rule-guarantees)
- [A decision record that keeps its old shape fails the documents check, from `1.0.0-rc.7`](../decisions.md#a-decision-record-that-keeps-its-old-shape-fails-the-documents-check-from-100-rc7)
- [Every project meets the documentation standard, with no switch to turn it off](../decisions.md#every-project-meets-the-documentation-standard-with-no-switch-to-turn-it-off)
