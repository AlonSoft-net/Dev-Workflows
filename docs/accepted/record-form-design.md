# Record form design

It carries out [the decision](../../DECISIONS.md#every-projects-records-take-the-form-their-templates-give-in-100-rc7)
that every project's records take the one form [Dev-Workflows' templates](../templates/README.md) give them,
Dev-Workflows' own first. It's written for whoever builds it in `1.0.0-rc.7` and for each project that takes the
release.

Each template fixes its record's form: the navigation line under the title, the sections and their order, each entry's
heading, status line and fields, and how each item opens. The documents check holds every project's five root records
to that form, every entry in them included, so a record that departs from it fails. `Convert-RecordForm` rewrites the
part of a record a script can change without losing a word, and lists the rest for the project's session.

## Concepts

- **A record's form** is what its template fixes. What each entry says is the project's own.
- **The five root records** are `README.md`, `CHANGELOG.md`, `DECISIONS.md`, `REQUESTS.md` and `docs/roadmap.md`.
  Each has its template: [repository-readme.md](../templates/repository-readme.md),
  [CHANGELOG.md](../templates/CHANGELOG.md), [DECISIONS.md](../templates/DECISIONS.md),
  [REQUESTS.md](../templates/REQUESTS.md) and [roadmap.md](../templates/roadmap.md).
- **The mechanical part** of a conversion changes layout and labels alone, such as a field's name, a status line's
  order, a navigation line or a heading's number. Every word of each entry stays, which the command verifies.
- **The editorial part** needs a reader's judgment, such as a changelog item's category, a roadmap row that stands for
  a whole release, or a field the template has no place for.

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
   `[Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) · [Decisions](DECISIONS.md) · [Requests](REQUESTS.md)`,
   each path the project's own.

### The changelog

- **The navigation line** is `[Roadmap](docs/roadmap.md) · [Decisions](DECISIONS.md)`. No prose stands between it and
  the first entry. What an introduction said goes into the README or a link on the navigation line.
- **Each entry** is headed by its version, as ``## `1.0.0` ``, with its date line first: `*Unreleased*` or
  `*December 26, 2026*`. A paragraph may follow the date line, giving contract versions or the requests the release
  answers, by the project's own numbers.
- **Every entry, a published one included,** holds only the eight categories, in their order, each once and none
  empty: Breaking changes, Security, Added features, Changed behavior, Deprecated features, Removed features, Fixed
  issues and Performance improvements.
- **Each item opens with a bold lead,** as `- **The affected usage** what changes`.
- **Each breaking change gives its migration as its sub-item,** `  - **Migration** — the steps`.

### The decision record

- **The navigation line** is `[Roadmap](docs/roadmap.md) · [Rejected proposals](docs/roadmap.md#rejected-proposals)`.
  A large record's index follows it, and each area's titles close it, as now.
- **Each entry** is a second-level heading stating the decision as an outcome. An explicit anchor before it stays.
- **Its status line** comes first: `*December 26, 2026 · Decided by the maintainer · Accepted · In force*`. Where no
  record shows who took the decision, `Decision-maker not recorded` stands in place of `Decided by <who>`. The
  outcome is Accepted, or Rejected for a decision that declined a proposal. The force is `In force`,
  `Superseded on <date>, by <link>` or `Superseded in part on <date>, by <link>: <the part>`, as now.
- **Its fields** are among Decision, Why, Alternatives, Applies to, Review and Supersedes, in that order, each
  written `- **Decision:** …` or followed by a nested list. Every entry gives Decision and Why. Supersedes is given
  once for the entries it replaces in full and once for those it replaces in part, as the check already reads it.
- **A field the project declares** follows Supersedes, once, where the project's own rules require it of a decision.
  The project names each in `dev-workflows.json`, as `"records": { "decisionFields": ["Legal documents"] }`, which
  `ConvertFrom-ProjectFile` reads and checks as it checks every other key, and the check allows no other field.

### The record of requests

- **The navigation line** is `[Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md)`.
- **Each request** is headed `## <number>. <the requested outcome>`, by the project's own whole number. The requests
  the project filed and those it answers make one list. A heading that carried a prefix, such as `R11`, keeps its old
  anchor as an explicit id before it, so every link to it still resolves.
- **Its status line** comes first: `*<state> · <target>*`, the state Open, Planned, In progress, Answered, Deferred
  or Rejected, and the target an agreed version or Unscheduled.
- **Its fields** are among Need, Current workaround, Related record, Acceptance, Evidence and Answered in, in that
  order, each written `- **Need** — …`. Every request gives Need. An answered request gives Answered in, and a
  deferred or rejected one links its decision there instead.

### The roadmap

The check already holds the roadmap's seven sections, their order and their tables. It adds:

- **The navigation line** opens `**Latest release** <version> · **On dev** <version>`, or `No release yet`, then
  Changelog, Decisions and Requests.
- **Each row's status** is one of the template's, with ` · Blocked` only after work not done, or *Unknown* where a
  migration found no record of the state.
- **The done rows come first,** and each released version's rows are followed by its total row,
  `| **1.0.0** | | | **4.2 h** | |`.
- **Advisory:** an opening of more than three sentences, a row whose work is a whole release rather than a piece of
  agreed work, a row left *Unknown*, and done rows that all give one model time.

## The conversion command

`Convert-RecordForm -Path <root>` converts the five root records of the repository at the root, in place, and
returns the editorial worklist. With `-WhatIf` it lists each change and writes nothing. `-Repository` names the
repository a copy's `dev-workflows.json` is read for, where no origin names it.

1. **It rewrites the mechanical part,** as the table below gives it.
2. **It verifies each entry's words,** layout and labels aside, against the record before it, every record before
   it writes any, and writes no record whose words would change or that isn't UTF-8. Once the others are written, it
   names the entry where a record's words would change, and the line where a record isn't UTF-8.
3. **It returns the worklist:** each departure it left, by record and line, in the check's own words.
4. **It's idempotent:** a converted record converts to itself.

| Today | The form |
| --- | --- |
| No navigation line, or another one | The template's, with the project's own links after it |
| A decision's `*<date>, by <who>, approving <link> · <force>*` | `*<date> · Decided by <who> · Accepted · <force>*`, and `- **Applies to:** <link>` |
| A decision's `*<date>, by <who> · <force>*` | `*<date> · Decided by <who> · Accepted · <force>*` |
| A decision's `*[Recorded on ]<date>[. Introduced in <release>]. Original decision-maker unrecorded[. Confirmed by <whom> on <date>, or Reasons confirmed by …][ · <outcome>][ · <state>] · <force>*`, its parts after the date set apart by `. ` or ` · ` | `*<date> · Decision-maker not recorded · Accepted · [<state> · ]<force>*`, its outcome where it gives one, and what it says of the release that introduced the entry and of the confirmation opening its Review, in their words |
| A decision's `*<date>. Decided by <who> · …*` or `*<date> · Decided by <who> · …*`, with or without its outcome and its implementation state | The template's status line, Accepted where it gives no outcome, its state kept |
| A decision's `Superseded by <link>` or `Superseded in part by <link>`, undated | `Superseded on <date>, by <link>`, the date the linked entry's |
| A decision's Decided | Decision |
| A decision's Turned down or Declined | Alternatives |
| A decision's Kind, where the index lists the entry under that area | Removed, since the index gives it |
| A decision's Kind that adds a qualifier to the area the index gives | The qualifier alone, as the entry writes it, on the worklist for the session to place |
| A decision's field written in another form, as `- **Decision**: …` | `- **Decision:** …` |
| A decision's or a request's fields in another order | The template's order, a field the project declares after Supersedes |
| A request's Needed | Need |
| A request's Done when | Acceptance |
| A request's Answer | Answered in |
| A request's Asked by, or Producer's record | Related record |
| A request's field written in another form, as `- **Need:** …` | `- **Need** — …` |
| A request headed `R11. …` or `R011 · …` | `11. …`, with its old anchor as an explicit id |
| A changelog item's `**Migration:** …` inline | Its sub-item `  - **Migration** — …` |
| A changelog sub-item `  - **Migration:** …` | `  - **Migration** — …` |
| A changelog item without a bold lead | Its opening clause, up to the first comma, colon or full stop before a space or the line's end within twelve words, in bold |
| A changelog date in another form | `*Month D, YYYY*` |
| A changelog date line that carries more after its date, such as its contract versions | The date line alone, and what it carried in the paragraph after it, on the worklist for a test that parses the old line |
| A roadmap navigation line without Latest release or On dev | Latest release the changelog's first dated entry, or No release yet, and On dev its first unreleased entry |
| A group of the roadmap's progress table with a done row after an open one | Its done rows first, each group's order otherwise kept |

Everything else stays for the session: a decision with no author, which the converter never infers, an outcome of
Rejected, a field the template has no place for, a changelog entry without categories, an introduction to move, a
README's sections, and a roadmap row that stands for a whole release, rewritten as rows of the work it carried.

## Rollout

1. **`1.0.0-rc.7` carries the check and the command,** and Dev-Workflows' own five records converted, in the same
   change set, so its own gate holds them first.
2. **Each project tries the conversion in its pre-test of the candidate:** in the pre-test's worktree, it runs
   `Convert-RecordForm` from the candidate's checkout, does its worklist and runs the candidate's documents check,
   committing none of it to its own line, as [Pre-testing a candidate](../requests.md#pre-testing-a-candidate) sets
   out.
3. **Each project's take of `1.0.0-rc.7`** lands the conversion first, as the release's migration, in a commit of its
   own, `docs: take the records' template form`, made with the released command. The take then passes the check, and
   no later change can drift from the form.

## Compatibility and migration

This is a breaking change: from `1.0.0-rc.7`, the documents check fails a root record that departs from its template's
form, a published entry included. It affects every project that follows Dev-Workflows, each of which departs today.
The migration is the rollout's third step. It supersedes the rule that a published entry never has to change, which
the [documentation standards design](documentation-standards-design.md#adoption) and
[Records](../records.md#the-documents) stated, as the maintainer's proposal allows: historical reformatting is a
separate reviewed change, with an explicit check for lost meaning.

## Failure cases

- **A record the command can't read,** such as an entry without a status line, stays as it is, and the worklist
  names it.
- **A rewrite that would change an entry's words** is refused, naming the entry, and nothing of that record is
  written. Every other record is written first, so one error names each record refused.
- **A record that isn't UTF-8** is left as it is, naming its line, and a root that isn't a folder is refused.
- **A request number two lists share** is left for the session, which renumbers one and keeps its old anchor.

## Turned down

- **The templates changed to fit Dev-Workflows' current records,** which would leave the form the maintainer wrote.
- **Each session converting by hand,** which can't keep every word of a record of more than a thousand entries.
- **Published entries kept as they are,** which leaves every record looking as it did.
- **Advisory findings alone,** which fail nothing, so a record stays as it was.

## Verification

- **The check:** a departure planted from each objective rule fails it, naming the record, the line and the rule,
  and each template's own example passes.
- **The command:** run with `-WhatIf` on an export of every project's `dev`. Every entry's words stay, a second run
  changes nothing, and the worklist lists what's left.
- **Dev-Workflows' records:** converted, they pass the check in its own gate.
- **The consumers' pre-tests:** each project shows its converted records passing the candidate's documents check.

## Related decisions

- [Every project's records take the form their templates give, in `1.0.0-rc.7`](../../DECISIONS.md#every-projects-records-take-the-form-their-templates-give-in-100-rc7)
- [A decision record that keeps its old shape fails the documents check, from `1.0.0-rc.7`](../../DECISIONS.md#a-decision-record-that-keeps-its-old-shape-fails-the-documents-check-from-100-rc7)
- [Every project meets the documentation standard, with no switch to turn it off](../../DECISIONS.md#every-project-meets-the-documentation-standard-with-no-switch-to-turn-it-off)
