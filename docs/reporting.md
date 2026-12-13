# Reporting

How a session keeps the maintainer informed: what it reports at once, how its progress shows, when it asks, and
what it reports when a task ends. A session is an agent working on a project.

## A failure is reported at once

A failed gate, a failed CI run and a run that didn't start are reported as soon as the session sees them, with what
failed and where to see it. A session never sits on one, or holds it for the end of its work. A session reads its
project's CI runs as [Verification](verification.md#watching-ci) sets out.

## Progress shows without narration

- **A long run shows its own progress,** in a window or a live page the maintainer can watch, through the
  [tooling](../README.md#the-tooling).
- **One notice when it ends,** with its result. A session never relays the milestones along the way.

## Asking

- **An approved list is carried out to its end,** without asking before each item.
- **A session asks only for a real decision,** one the maintainer has to take: once, with every open question of
  the work together, each with its recommendation.
- **A concern arrives with a proposal.** A risk, a criticism or a trade-off a session raises comes with what it
  proposes to do about it.
- **A session that knows its next step within the approved work takes it,** never asking "Shall I…?". A question
  such as "what next?" starts the recommended step.
- **A session carries out its own recommendations where they fall within the approved scope of its work and its
  permissions,** rather than leaving them open, and builds a follow-up that something else triggers so that it
  carries itself out, such as a check that fails in the commit where a temporary step has to go.
- **A recommendation beyond that goes to the maintainer,** with its reasoning and the solution the session proposes:
  one that adds scope, changes an approved design, reverses a recorded decision, or needs a permission the session
  lacks. It's asked with the work's other open questions, as a decision the maintainer takes.

## Blockers

A blocker is solved, not listed. The session installs the tool it lacks in the project's `.sandbox`, runs the check
in the environment of the platform it needs, or messages the project that owns the problem, at once. It stops only
where the solution needs a [permission](permissions.md#after-asking-the-maintainer) it doesn't have, and then asks
for that alone.

## Claims

A claim is verified before it's stated: a platform's limit, an inventory, a cause. It's read from the source, the
code, the file or the run, and the source is right where a document disagrees, so the document is corrected.

A report states what was observed, as far as what was checked: a check that ran in one browser speaks for that
browser.

## When a task ends

A task ends with a report on the work, never on how the session went about it. The report says:

- what changed, its commits, and what the checks said;
- who [reviewed](verification.md#reviewing-a-change) the change, what they found, and what was done about each
  finding;
- each decision it wrote into the [decision record](records.md#what-outlives-a-session), for the maintainer to review
  as written;
- what's still open, each open question with its recommendation.
