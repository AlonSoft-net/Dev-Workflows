# Documentation structure design

One structure for the documents of every repository Dev-Workflows manages, so a reader finds a general document at
the root of `docs/` and sees at once whether a design or a plan is proposed, accepted or rejected. It's written for
the maintainer, who approves it, and for each repository's sessions, which follow it. It's built in `1.0.0-rc.4`,
with [the documentation standards](documentation-standards-design.md) and aligned with them, as
[the decision](../decisions.md#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup)
sets out. Nothing in it is built before it's approved.

## The directories

A document's directory says its approval, and its filename says its type and its subject.

| Directory | Holds |
| --- | --- |
| `docs/` | General documents a reader consults regularly: guides, references, specifications, catalogs, `features-status.md`, `roadmap.md` |
| `docs/proposals/` | Designs, implementation plans and other documents awaiting a decision |
| `docs/accepted/` | Accepted designs, implementation plans and other approved proposals |
| `docs/rejected/` | Rejected documents worth keeping for their history |
| `docs/templates/` | Templates that set each document type's structure and content |
| `docs/examples/` | Worked examples of documents written to the standards |

- **A directory is made only once a document needs it.** No other directory sits under `docs/`, and a document is a
  file directly in its directory.
- **A proposal of several files keeps them together** in one folder named by its subject, such as
  `docs/proposals/documentation-and-agent-work/`. Once accepted, each file goes where its type belongs: a design to
  `docs/accepted/`, a template to `docs/templates/`, an example to `docs/examples/`.
- **The repository's own records stay at its root,** but for the decision record and the record of requests:
  `README.md`, `CHANGELOG.md` and `SECURITY.md`. The decision record is `docs/decisions.md`, and the record of
  requests `docs/requests.md`, as
  [the decision on their
  paths](../decisions.md#the-decision-record-and-the-record-of-requests-live-in-docs-from-100-rc7) sets out.
- **Runnable samples and example projects** may live in a repository-level `examples/`, apart from `docs/examples/`.

## Filenames

- **A design, a plan or a specification is `<subject>-<type>.md`:** `<subject>-design.md`,
  `<subject>-implementation-plan.md`, `<subject>-specification.md`. The subject is lowercase words joined by hyphens.
- **Related documents share their subject,** so they sort together: `publishing-design.md` beside
  `publishing-implementation-plan.md`, and each links to the other.
- **A general document keeps its established name,** such as `verification.md` or `features-status.md`.
- **A document keeps its name when it moves** between directories. A rename needs a reason of its own.

## The lifecycle

The decision record holds every approval and every rejection. A document's directory follows the decision, and never
stands in for it.

- **Proposed:** a new design, plan or other proposal goes to `docs/proposals/` and stays there until it's decided. A
  proposal authorizes nothing.
- **Accepted:** once the maintainer approves a document, it moves to `docs/accepted/`, in the change that records the
  decision.
  - Each document is accepted on its own. A design can be accepted while its plan still waits.
  - A change to an accepted document that needs approval is proposed in `docs/proposals/` under the same filename. The
    accepted version stays the authoritative copy until the change is approved, and then the proposal replaces it.
  - Acceptance says nothing about whether building has started, finished or been released. The plan, the features
    status and the changelog record those.
- **Rejected:** a rejected document is kept only where it adds history the decision record lacks. It moves to
  `docs/rejected/`, links the decision that rejected it, and is never current guidance. Otherwise it's removed, and
  the decision record keeps what was turned down.
- **Deferred:** a deferred document stays where it is. The roadmap records the deferral, its reason and what would
  bring it back. Deferring an accepted design keeps its approval, and deferring a proposal neither accepts nor rejects
  it.
- **Completed:** a plan retires once its last step has landed, as [Records](../records.md#the-documents) sets out:
  its reasoning moves into the design and the plan is removed. An accepted design stays in `docs/accepted/` while the
  behavior it describes is current.
- **Superseded:** a superseded document says so at its top, links its replacement and the decision that replaced it,
  and stays in `docs/accepted/` until it's removed. It's never moved to `docs/rejected/`.

A document that changes directory has every link to it updated in the same change.

## The Documents check

The Documents check validates every repository's structure, as
[the standards' check](documentation-standards-design.md#the-check) sets out. It reads each document's place, name and
links, and never reads a directory as approval.

- **Placement:**
  - a design, a plan or a specification awaiting a decision isn't at the root of `docs/`;
  - a general document, such as `features-status.md`, isn't in a lifecycle directory;
  - `docs/` holds no directory beside the six, and none of them nests another, except a proposal's folder of its own.
- **Filenames:** each document's name follows its type's convention, and a plan has a design of the same subject.
- **Links:** every relative link resolves, to the file and to the section its anchor names, wherever the format gives
  sections anchors.
- **Records, apart from the structure:** a separate result holds each document in `docs/accepted/` or
  `docs/rejected/` to a decision that links it. A document no decision links fails as unrecorded, naming the document,
  so the maintainer can decide it. The check never infers approval, and a pass of the structure says nothing about it.

## Templates and examples

- **Dev-Workflows keeps the shared templates and examples,** in its own `docs/templates/` and `docs/examples/`. A
  managed repository links them at the release it pins, rather than copying them.
- **A repository adds its own only for what's particular to it,** without repeating a shared one.
- **A template and its example share a filename,** where both exist.
- **A template shows a type's structure,** the information it requires and the writing conventions. An example shows a
  finished document of that type, with realistic content.

The templates and examples of [the standards for documentation](documentation-and-agent-work-proposal.md) become these,
as [the standards design](documentation-standards-design.md#the-templates-and-the-examples) sets out.

## Adoption and migration

A repository moves its documents in one change, the commit that takes its first release from `1.0.0-rc.5` on, with
the rest of [the standards' adoption](documentation-standards-design.md#adoption).

Dev-Workflows migrates first, in `1.0.0-rc.4`, and serves as the reference: its own documents follow the structure,
and its release notes give the procedure every repository follows.

### The procedure

1. **List the documents** under `docs/`, each with its type, read from its filename and its content.
2. **Classify each by its recorded approval:** find the decision that accepted, rejected or deferred it. A document's
   filename, age, place or whether it's built is never evidence.
3. **Flag what the record doesn't settle:** each document whose approval no decision records goes to the maintainer,
   with what's known of it. The migration waits for those decisions.
4. **Move each document** with `git mv`, so its history follows it, keeping its name and contents.
5. **Update every reference** to a moved document: links in documents, instructions, skills, scripts, workflows and
   checks.
6. **Run the Documents check,** and fix what it names until it passes.
7. **Commit the move in the commit that takes the release.**

Links into a repository at a release tag keep working, since a tag doesn't change. A link to a branch from outside
the repository can break, and the release notes say so.

## What changes in Dev-Workflows

- [Records](../records.md) and the `dev-workflows-documenting` skill state the structure, the lifecycle and the
  filenames.
- The Documents check gains placement, filenames and the records result.
- The README's description of where designs live follows the structure.
- The release notes of `1.0.0-rc.4` give the procedure.

## Turned down

- **A document's status in its filename,** such as `-proposed`: the directory carries it, and a move would rename it.
- **Approval read from a document's directory:** a document moved by mistake would read as approved.
- **Implementation records as a document type:** a finished plan retires, and its reasoning lives in the design.
- **A copy of the shared templates in each repository:** copies drift from the standard they show.
