# Roadmap

**Latest release** [{{published version}}]({{release link}}) · **On dev** [{{development version}}](../CHANGELOG.md) · [Changelog](../CHANGELOG.md) · [Decisions](decisions.md) · [Requests](requests.md)

<!-- For an application, link to the deployment record. For a new project use “No release yet”. Keep every heading, in order, and use “None.” for a known empty section. -->

{{One to three sentences: where the project stands, what's live, and what's in focus, each linking the row it names.}}

## Progress

<!-- A row for each piece of agreed work, done first. A number is kept for good. Proposal: a link to each proposal in docs/proposals that sets out the work, kept once the work is released, empty where none does, or *Unknown* where a migration's records don't settle it. Model time: measured with Measure-WorkTime once done, a range such as ~3–6 h before. Status: ☑ Released, ☑ On dev, ◐ Designing, ◐ Awaiting approval, ◐ Implementing, ◐ Verifying, ☐ Next or ☐ Later, with “ · Blocked” after work not done, or *Unknown* where a migration finds no record of the state. A Person estimate column may follow Release, filled only where the estimate was made before the work started. -->

| # | Work | Proposal | Release | Model time | Status |
| --- | --- | --- | --- | --- | --- |
| {{1}} | [{{Outcome}}](../CHANGELOG.md#{{release-anchor}}) | [{{Its design}}](proposals/{{subject}}-design.md) | {{Version}} | {{Measured hours}} | ☑ Released |
| **{{Version}}** | | | | **{{Total hours}}** | |
| {{2}} | {{Outcome}} | [{{Its design}}](proposals/{{subject}}-design.md) | {{Version}} | {{~Estimated range}} | ◐ Implementing |
| {{3}} | {{Outcome}} | | {{Version}} | {{~Estimated range}} | ☐ Next |

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| {{Question the maintainer can answer}} | {{Recommended answer and brief reason}} | [{{Affected outcome}}]({{record link}}) |

## The work

<!-- A heading for each row that isn't done, its number and its name. Two or three sentences: what it delivers, where it stands or what blocks it, and its links. Remove the heading when the row is done. -->

### {{2}}. {{Outcome}}

{{What it delivers. Where it stands, or the condition that unblocks it.}} [{{Design or plan}}]({{link}})

### {{3}}. {{Outcome}}

{{What it delivers, and what it waits for.}} [{{Decision or request}}]({{link}})

## Outstanding work

| Gap | What closes it | Dependency |
| --- | --- | --- |
| {{Approved gap}} | {{Observable result that will close it}} | {{Prerequisite or None}} |

## Proposed

- **{{Idea}}** — {{Problem it would solve.}} {{Question still to settle?}}

## Deferred

| Work | Why it waits | Reconsider when |
| --- | --- | --- |
| [{{Outcome}}]({{decision or request link}}) | {{Specific reason}} | {{Observable trigger}} |

## Rejected proposals

<!-- Links only. The full rationale belongs in the decision record. -->

- [{{Declined proposal}}](decisions.md#{{decision-anchor}})
