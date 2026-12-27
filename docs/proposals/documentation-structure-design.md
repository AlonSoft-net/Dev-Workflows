# Documentation structure design

One structure for the documents of every repository Dev-Workflows manages, so a reader finds a general document at
the root of `docs/` and every proposal in `docs/proposals/`, and reads what was approved and what was built from the
records. It's written for the maintainer, who approves it, and for each repository's sessions, which follow it. It was
built in `1.0.0-rc.4`, with [the documentation standards](documentation-standards-design.md) and aligned with them,
as [the decision](../decisions.md#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup)
sets out, and `1.0.0-rc.7` keeps every proposal in one place, as
[its decision](../decisions.md#every-proposal-sits-in-docsproposals-and-the-records-trace-it-from-100-rc7) sets out.

## The directories

A document's directory says what kind of document it is, and its filename says its type and its subject.

| Directory | Holds |
| --- | --- |
| `docs/` | General documents: guides, references, specifications, catalogs and the project's records |
| `docs/proposals/` | Every proposal, design and implementation plan, whatever its approval or its implementation |
| `docs/proposals/rejected/` | Rejected proposals worth keeping for their history |
| `docs/templates/` | Reusable structures for each document type: its required content, its headings and its conventions |
| `docs/examples/` | Completed examples of documents written to the standard |

- **A directory is made only once a document needs it.** No other directory sits under `docs/`, and a document is a
  file directly in its directory.
- **A proposal of several files keeps them together** in one folder named by its subject, such as
  `docs/proposals/documentation-and-agent-work/`, in `docs/proposals/` or `docs/proposals/rejected/`. The folder
  stays together whatever is decided.
- **The repository's own records stay at its root,** but for the decision record and the record of requests:
  `README.md`, `CHANGELOG.md` and `SECURITY.md`. The decision record is `docs/decisions.md`, and the record of
  requests `docs/requests.md`, as
  [the decision on their
  paths](../decisions.md#the-decision-record-and-the-record-of-requests-live-in-docs-from-100-rc7) sets out.
- **Runnable samples and example projects** may live in a repository-level `examples/`, apart from `docs/examples/`.

## What each record says

A proposal's place never says whether it was approved or built. Each record keeps its own part, so no record repeats
another and none is added beside them:

| Record | Says of a proposal |
| --- | --- |
| The proposal | What's proposed: its design, its requirements and its constraints |
| The decision record | Whether it was approved or rejected, when, by whom and why |
| The roadmap | Its implementation: each row that builds it, the row's status and progress, and the version it goes in |
| The changelog | What each release delivered |

## Filenames

- **A design, a plan or a specification is `<subject>-<type>.md`:** `<subject>-design.md`,
  `<subject>-implementation-plan.md`, `<subject>-specification.md`. The subject is lowercase words joined by hyphens.
- **Related documents share their subject,** so they sort together: `publishing-design.md` beside
  `publishing-implementation-plan.md`, and each links to the other.
- **A general document keeps its established name,** such as `verification.md`.
- **A document keeps its name when it moves** between directories. A rename needs a reason of its own.

## The lifecycle

The decision record holds every approval and every rejection. A proposal moves only once it's rejected, and its place
never stands in for a decision.

- **Proposed:** a new proposal, design or plan goes to `docs/proposals/`, and the roadmap links it in the same change:
  under Proposed, under Needs a decision while it waits for an answer, or from the item that builds it. Its place there
  never implies approval, and a proposal authorizes nothing until a decision approves it.
- **Approved:** an approved proposal stays where it is, and the decision that approves it links it.
  - Each document is approved on its own. A design can be approved while its plan still waits.
  - Starting, finishing, deferring or releasing the work moves nothing. The roadmap and the changelog record those.
- **Amended:** a change to an approved proposal that needs approval is proposed in a document of its own in
  `docs/proposals/`, named by the approved document's subject and the change, as `<subject>-<change>-proposal.md`.
  The approved document stays the authoritative version until the change is approved. Then it takes the change, in
  the change that records the decision, and the amendment's document is removed. A rejected amendment goes as any
  rejected proposal does.
- **Rejected:** a rejected proposal is kept only where it adds history the decision record lacks. It moves to
  `docs/proposals/rejected/`, the decision that rejected it links it, and it's never current guidance. Otherwise it's
  removed, and the decision record keeps what was turned down.
- **Deferred:** a deferred proposal stays where it is. The roadmap records the deferral, its reason and what would
  bring it back, its entry under Deferred linking the proposal. Deferring an approved proposal keeps its approval,
  and deferring a proposal neither approves nor rejects it.
- **Completed:** a plan retires once its last step has landed, as [Records](../records.md#the-documents) sets out:
  its reasoning moves into the design and the plan is removed. An approved design stays while the behavior it
  describes is current.
- **Superseded:** a superseded document says so at its top, links its replacement and the decision that replaced it,
  and stays until it's removed. It's never moved to `docs/proposals/rejected/`.

A document that changes directory has every link to it updated in the same change.

## Traceability

Every proposal stays traceable through the records, from its approval to each release that delivers it, so a reader
finds what was approved, what was built, what's still open and which versions delivered it.

- **Each decision that approves or rejects a proposal links it,** where the proposal is kept.
- **The roadmap links every proposal outside `docs/proposals/rejected/`,** from the change that writes it: under
  Proposed, Needs a decision or Deferred, or from the Work details of an item that builds it.
- **An open item's Work details link its proposals** in its References: each proposal that sets out the item's work,
  the one its decision approved and each one the changelog's item for its work links.
- **A released item's row in its changelog entry's Work table links them** in its Proposal cell, as the item's row
  moves there with the release, so the row joins its proposal to the release that delivered it. A proposal built
  across several releases is linked from the row of each. A row whose work no proposal sets out leaves the cell
  empty, and a migration marks *Unknown* a cell the records don't settle.

## The Documents check

The Documents check validates every repository's structure, as
[the standards' check](documentation-standards-design.md#the-check) sets out. It reads each document's place, name and
links, and never reads a directory as approval.

- **Placement:**
  - a design, a plan or a specification awaiting a decision isn't at the root of `docs/`;
  - a general document isn't in `docs/proposals/`;
  - `docs/` holds no directory beside `proposals/`, `templates/` and `examples/`. `docs/proposals/` holds `rejected/`
    and a proposal's folder of its own, and `docs/proposals/rejected/` a rejected proposal's folder. No other folder
    nests. A `docs/accepted/` or `docs/rejected/` fails, naming where its documents belong.
- **Filenames:** each document's name follows its type's convention, and a plan has a design of the same subject.
- **Links:** every relative link resolves, to the file and to the section its anchor names, wherever the format gives
  sections anchors.
- **The Proposal cells:** each row's cell in a changelog entry's Work table links proposals in `docs/proposals/`,
  inline or by reference, reads *Unknown* or is empty. A link to `docs/proposals/` or its rejected folder names no
  proposal, and fails. A cell left *Unknown* is an advisory finding.
- **Records, apart from the structure:** a separate result names each proposal its records don't trace, as unrecorded,
  so the maintainer can decide it:
  - a rejected proposal no decision links;
  - the proposal of an item at the stage Implementing or Verifying, on dev or released, where no decision links it;
  - a proposal outside `docs/proposals/rejected/` that neither the roadmap nor a changelog's Work table links.

  A link to any file of a proposal's own folder, or to the folder, counts for the folder. The check never infers
  approval, and a pass of the structure says nothing about it.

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

A repository moves its proposals in the commit before it takes `1.0.0-rc.7`, with its records' conversion, as
[Adopting it](../records.md#adopting-it) sets out. Dev-Workflows migrates first, in `1.0.0-rc.7`, and serves as the
reference.

### The procedure

1. **Run `Convert-RecordForm`.** It moves each proposal of `docs/accepted/` to `docs/proposals/` and of
   `docs/rejected/` to `docs/proposals/rejected/`, whole: a file, or its own folder with every file in it. It rewrites
   every link to them and their own links, and moves the roadmap to its form, each row's proposals in its item's
   References and each released row in its changelog entry's Work table. Its worklist names each link at a tag it keeps, each mention of an old path and each link to or mention of a retired
   folder.
2. **Resolve each collision:** a proposal whose new path holds a file or a folder already, or that another moves to,
   stays where it is with every file, on the worklist, so nothing is overwritten or split. A change proposed under the
   approved document's name takes the name `<subject>-<change>-proposal.md`, so the approved document keeps its name,
   and the converter runs again and moves it.
3. **Link each item's proposals** from the decisions that link them and the changelog items for its work, and each
   proposal no item builds from Proposed, Needs a decision or Deferred. A relationship the records don't settle is
   marked *Unknown*, and its question goes under Needs a decision, linking the proposal, for the maintainer. An
   approval or an implementation is never inferred.
4. **Update every mention** of an old path the worklist names: in documents, instructions, skills, scripts, workflows
   and checks.
5. **Run the Documents check,** and fix what it names until it passes.

Links into a repository at a release tag keep working, since a tag doesn't change. A link to a branch from outside
the repository can break, and the release notes say so.

## Turned down

- **A document's status in its filename,** such as `-proposed`: the records carry it, and a status change would rename
  the document.
- **Approval read from a document's directory:** a document moved by mistake would read as approved, and the move
  repeats what the decision record says.
- **A directory for accepted proposals,** `docs/accepted/`: the decision record says what's approved, and moving a
  document on approval broke every link to it for no information the records lack.
- **The proposal linked from the Work cell:** the Work cell says what the item delivers, and its Work details or its
  Work table's Proposal cell link the proposals.
- **A status record or an index of proposals:** the decision record and the roadmap already say what one would.
- **Implementation records as a document type:** a finished plan retires, and its reasoning lives in the design.
- **A copy of the shared templates in each repository:** copies drift from the standard they show.
