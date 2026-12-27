# Roadmap

## Progress

**Latest release** [`{{latest release}}`](../CHANGELOG.md#{{release-anchor}}) · **[On dev](#on-dev)** `{{development version}}`

**Current focus** {{One sentence about the current goal.}}

<!--
Keep Progress first, and the same headings, in this order, in every project.
Keep one row for each item, in the section that gives its state. Move it between sections without changing its number.
A new item takes the next number after the highest the roadmap and the changelog give.
Order each table by priority, the next to start first. A number is for reference.
Target is the intended release. Use — for an unassigned target or a measurement that isn't available, never for zero.
Replace an empty table with *None.* Use *Unknown.* only where the contents are unconfirmed.
Link a title to Work details only where the reader needs more than its row. Simple work fits its row.
For a new project, write “No release yet” in place of the latest release.
-->

### In progress

<!-- Only work that is actively moving. Stage is Designing, Awaiting approval, Implementing or Verifying. -->

| # | Work | Target | Stage | Next step |
| ---: | --- | --- | --- | --- |
| {{id}} | [{{Title}}](#work-{{id}}) | `{{version}}` | {{Stage}} | {{The next concrete action}} |

### Next

<!-- Work selected to start next, the first to start first. A target can be unassigned. -->

| # | Work | Target | Expected outcome |
| ---: | --- | --- | --- |
| {{id}} | {{Title}} | — | {{What will change for the user or the project}} |

### Blocked

<!-- Move the row here from its section, and keep the stage it resumes at: Designing, Awaiting approval, Implementing,
Verifying, Next or Outstanding. A row whose state a migration couldn't settle is paused at *Unknown.* -->

| # | Work | Target | Paused at | What unblocks it |
| ---: | --- | --- | --- | --- |
| {{id}} | {{Title}} | `{{version}}` | {{Stage}} | {{The specific event, action or decision it needs}} |

## Needs a decision

<!-- One row for each open question, with its recommendation. Refer to the items it affects by number, as #12. Keep
ideas under Proposed. -->

| Question | Recommendation | Affects |
| --- | --- | --- |
| {{What needs deciding?}} | {{The recommended answer and its reason}} | {{Item numbers, an area or a release}} |

## On dev

<!-- Work done on dev, in no published release yet, with its model time from Measure-WorkTime. As the release is
published, move each of its rows to the changelog entry's Work table, with its number, its outcome, its proposal and its
model time, and remove its Work details. -->

| # | Change | Target | Model time |
| ---: | --- | --- | ---: |
| {{id}} | {{The completed change}} | `{{version}}` | {{hours}} h |

## Outstanding work

<!-- Approved work that isn't selected for Next. No release is promised. -->

| # | Work | Area | Expected outcome |
| ---: | --- | --- | --- |
| {{id}} | {{Title}} | {{Area}} | {{What completing it will achieve}} |

## Work details

<!-- A block only for an item that needs more than its row, numbered and named as its row. Keep the anchor when the
title changes, and leave the state and the target to the row. An open item's block gives Goal, Scope and Done when,
and an item on dev may give References alone. A project's own subsections or tables may follow Scope. References
link the proposal that sets out the work, and its decisions and requests. -->

<a id="work-{{id}}"></a>

### {{id}}. {{Title}}

**Goal** {{Why the work matters.}}

**Scope** {{What changes, and its important limits.}}

**Done when**

- {{An observable result}}
- {{Another result, or a specific verification}}

**References** [{{The proposal}}](proposals/{{subject}}-design.md) · [{{A decision}}](decisions.md#{{decision-anchor}})

## Proposed

<!-- Ideas awaiting approval. Link the title to the proposal where one is written. Move approved work to its section,
and a rejected proposal out of the roadmap: the decision record keeps it. -->

| Proposal | Expected benefit |
| --- | --- |
| [{{Proposal title}}](proposals/{{subject}}-proposal.md) | {{The problem it would solve, or the opportunity it would create}} |

## Deferred

<!-- Work deliberately set aside. Keep the identifiers of its parts with its title. Group related work that shares its
reason and its condition in one row. -->

| Work | Why it waits | Revisit when |
| --- | --- | --- |
| {{Title}} · {{identifiers}} | {{The reason it waits}} | {{A specific milestone, date or condition}} |
