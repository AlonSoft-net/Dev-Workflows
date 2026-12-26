# Documentation standards design

How Dev-Workflows builds the records half of
[the standards for documentation and agent work](documentation-and-agent-work-proposal.md#part-i-documentation-standards):
the records every repository keeps, the sections each holds, and how they change together. It's written for the
maintainer, who approves it, and for the sessions that build it in `1.0.0-rc.4`, as
[the decision](../../DECISIONS.md#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup)
sets out. [The documentation structure](documentation-structure-design.md) places each document, and this design sets
what the records hold. [The agent work design](agent-work-design.md) builds the proposal's other half. Nothing in it is
built before it's approved.

From `1.0.0-rc.5`, [the readable records design](readable-records-design.md) sets what the features status, the
roadmap and the decision record hold in place of this design.

From `1.0.0-rc.7`, [the record form design](record-form-design.md) supersedes in part its rule that a published
changelog entry never changes, as
[the decision](../../DECISIONS.md#every-projects-records-take-the-form-their-templates-give-in-100-rc7) sets out:
every entry of the five root records, a published one included, takes the form its template gives it.

## The standard

The standard is Part I of the proposal, as the maintainer wrote it, apart from the departures
[listed below](#departures-from-the-proposal). Every repository keeps these records:

| Record | What the standard sets |
| --- | --- |
| The README | Five links together, under the labels Features status, Roadmap, Changelog, Decisions and Requests |
| The features status, `docs/features-status.md` | Needs a decision, In progress, Outstanding work, Awaiting release, Available |
| The roadmap, `docs/roadmap.md` | Next, Later, Proposed, Deferred, Rejected proposals |
| The changelog | Eight categories within each entry, from Breaking changes to Performance improvements |
| The decision record and the requests | The reading order the proposal gives each, within the form [Records](../records.md) already keeps |

- **The features status's sections come in that order, and each is a table of its fields or *None*.** A stage under
  In progress is Designing, Awaiting approval, Implementing or Verifying, which *Blocked* may qualify.
- **The roadmap's sections come in that order,** and each deferral gives its reason and the trigger that reopens it.
- **A changelog entry's categories come in a fixed order,** the empty ones left out, and each breaking change gives its
  migration beside it.
- **The records change together.** Each event the proposal's update table names, from an idea raised to a release
  published, changes the records it lists in the same change.
- **Every other document follows its type's reading order:** a design, an implementation plan, a specification, a
  guide and a catalog.
- **Each fact has one home.** A second document names the item and links to it.

## Where the standard is stated

- **[Records](../records.md) states it in full:** the records, their sections and fields, the stage vocabulary, the
  changelog's categories, the update rules and the reading orders. Its table of document types gives way to this,
  which says more.
- **The `dev-workflows-documenting` skill keeps a short statement** of each rule a session needs while writing, and
  names the templates.
- **The templates and the examples show each record,** as [the next section](#the-templates-and-the-examples) sets out.
- **The proposal is kept as the maintainer wrote it.** Once both its halves are accepted, its text moves to
  `docs/accepted/documentation-and-agent-work-proposal.md`, the name the structure's filename rule gives it, as the
  record of what the standard was built from.

## The templates and the examples

The proposal's eleven templates and four examples become the shared set, shipped with each release. A repository links
them at the release it pins, as [the structure](documentation-structure-design.md#templates-and-examples) sets out.

- **Each is a file directly in its directory:** `docs/templates/` and `docs/examples/`. A template the proposal keeps
  under `docs/` within its folder, such as `templates/docs/roadmap.md`, becomes `docs/templates/roadmap.md`.
- **The folder's index becomes `docs/templates/README.md`,** the table of which template serves which situation. The
  repository README's template becomes `docs/templates/repository-readme.md`, since the index holds `README.md`.
- **A template's links stay relative to where its copy goes,** such as `../CHANGELOG.md` from `docs/roadmap.md`, so a
  copy works unchanged. The examples keep their links to the snapshots they illustrate.

## The check

`actions/documents` holds every repository to the standard's checks, the structure's and the records', with no
input to turn them off. [The structure's checks](documentation-structure-design.md#the-documents-check) hold each
document's place, filename and links. The records' checks read actual Markdown elements, so a fenced example never
counts:

- **The README** gives a link under each of the five labels.
- **The features status** holds its five sections at the second level, in order, and nothing else at that level. Each
  holds its table, with its fields as columns in order, or *None*. Each stage under In progress is one of the four,
  with *Blocked* after it where it applies.
- **The roadmap** holds its five sections in order, and each deferral gives its reason and its trigger.
- **The changelog's unreleased entry, and every entry that uses a category,** holds only the eight categories, in
  order, each once and none empty. Each breaking change gives its migration. An entry written before the repository
  adopted the standard uses no category, so the check never asks a published entry to change. From `1.0.0-rc.7`,
  every entry holds the categories, as [the record form design](record-form-design.md#the-changelog) sets out.
- **The changelog holds an entry headed by its version,** as ``## `1.0.0` ``, which the release tooling reads.
- **The decision record, `DECISIONS.md`, exists,** since each decided document's approval is recorded there.
- **No template placeholder,** text in double braces, is left outside `docs/templates/` and code. A workflow's
  expression, `${{ }}`, is none.

The check reads a link as `Test-DocumentLink` does, through one reader of inline and reference links whose label can
wrap across lines, and it reads a decision's link by the repository's address too.

The module exports these checks as `Test-DocumentStandard`, which the action and a repository's own build call, as
they call `Test-DocumentLink`. A pass says the records have their shape. Whether a migration is right, a
recommendation useful or a trigger real is a review's question, as the proposal sets out.

## Adoption

Every repository meets the standard, and adopts it in one change, the commit that takes its first release from
`1.0.0-rc.5` on:

1. It moves its documents, by [the structure's procedure](documentation-structure-design.md#the-procedure).
2. It rewrites its features status and roadmap to the standard. Every item goes to its new home, and a state the
   records don't settle is marked *Unknown* for the maintainer, never inferred.
3. It writes its unreleased changelog entry in categories, and leaves its published entries as they are. From
   `1.0.0-rc.7`, it converts every entry to its template's form, as
   [the record form design](record-form-design.md#rollout) sets out.
4. It gives its README the four links, as [The README](../records.md#the-readme) sets out.
5. It removes the `standard` input from its workflows, and passes the check.

Reformatting published records is never needed. Where a repository wants it, it's a change of its own, reviewed for
lost meaning, as the proposal asks.

Dev-Workflows adopts first, in `1.0.0-rc.4`. Its own records follow the standard, with a roadmap of its own, and its
`1.0.0-rc.4` entry is the first written in categories. The templates are tried on a large project and a small one
before the check holds any consumer, as the proposal asks: Dev-Workflows' own documents, and a small consumer's
migration in `1.0.0-rc.5`'s pre-test, which checks the changelog's dating and the release notes taken from it too.

## What changes in Dev-Workflows

- [Records](../records.md) states the standard, and the `dev-workflows-documenting` skill its short form.
- `docs/templates/` and `docs/examples/` hold the shared set, from the proposal's folder.
- `modules/Documents.psm1` gains the records' checks, which `actions/documents` runs on every repository.
- `build.ps1` holds Dev-Workflows' own documents to the standard.
- The README gives the five links, the action's standard check and where the templates are.
- Dev-Workflows' features status, its new roadmap and its `1.0.0-rc.4` changelog entry follow the standard.

## Departures from the proposal

- **The record is the features status,** under the label Features status, rather than Feature status. It's the name
  the file, the records and every repository already use, and a concept keeps one name.
- **Published changelog entries keep their form.** The check reads only the unreleased entry and the entries that use
  a category.
- **The templates sit flat in `docs/templates/`,** with the README's template renamed, so they follow the structure's
  rule that a document is a file directly in its directory.

## Turned down

- **A switch to turn the structure's or the records' check off:** every repository meets both, as
  [the decision](../../DECISIONS.md#every-project-meets-the-documentation-standard-with-no-switch-to-turn-it-off)
  sets out.
- **Checking the form of the decision record and the requests:** their earlier entries keep their form, as
  [Records](../records.md#what-outlives-a-session) sets out, so a check would have to know where each record's new
  form starts, for little over what review finds.
- **A dashboard beside the features status:** it would hold a second copy of the same facts, as the proposal says.
