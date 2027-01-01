---
name: dev-workflows-documenting
description: How to write prose that does its one job, for its reader. Each kind of prose says one thing (a doc comment what a thing is, a design the design, an implementation plan the steps and what landed, the roadmap where the project stands and what comes next, the decision record each decision taken, the changelog what each release changed, a README what its project is and how to use it, an instruction the rule), organized around the reader's questions, in the form each part needs, in manageable sentences, self-contained, without history it doesn't serve, and reviewed before it's finished. Use when writing, restructuring or reviewing any document, record, README, changelog entry, instruction, doc comment or remarks block, and when deciding whether a code change touches any prose at all.
---

# Documenting

Every piece of prose has one job, and the job decides what goes in it.
[Records](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/records.md#the-documents) sets out
the documents a project keeps and the one standard they're written to. This skill says how to write them.

| Prose | Says | Never says |
| --- | --- | --- |
| A doc comment, a summary or an inline comment | What its part says, as [Doc comments and comments](#doc-comments-and-comments) lists | How it does it, why it was chosen, what came before, what it doesn't do, what may happen, how it's to be used |
| A remarks block | How a non-trivial thing works | Why it was designed that way, what was tried |
| A specification | A language, format or protocol: its syntax, semantics, validity rules and guarantees, with examples that make the contract precise | Implementation architecture, delivery, usage walkthroughs |
| A design | The design | The state of the code, what has been built, what changed since |
| An implementation plan | The steps, their gates, what landed and where it departed from the design, what's open | The design itself, restated |
| A catalog | What exists, one line each | Parameters, approach, technical design, anything not started |
| The roadmap | Where the project stands and what comes next: each open piece of agreed work in the section its state gives, what's on dev, the open decisions and the outstanding work | The design, the steps of a plan under way, released work |
| The decision record | Each decision a later session must keep, newest first: what was decided, who decided it, why, what was turned down, and when | The discussion that led to it, the rule or design it changed |
| The changelog | What each release changed for a consumer, newest first, and how to migrate from what it breaks | Work not yet landed, how a change was made, a fix nothing relied on |
| A README | What its project is, what it's useful for, and how to use it | Who consumes it, how it works inside, what may happen |
| An instruction, a skill or a project's working rules | How to work | The project's structure and names, the change that prompted the rule |

## Write for the reader

Make a document easy to understand, scan and return to, and keep its technical precision. A technically accurate
explanation still needs revising when its structure makes the answer hard to find.

### Organize around the reader's questions

- Name the intended reader and the questions the document answers. Arrange the sections in the order the reader
  needs them, under headings that make each answer easy to find.
- Open each section with its answer or its governing rule, then the explanation, examples and exceptions.
- Introduce a concept before relying on it, and define a term where the reader first needs it.
- Keep the normal procedure together, and give advanced or uncommon cases sections of their own.
- Keep a prerequisite, a limitation or a warning beside the step or rule it affects.
- Never order a document by when its author discovered, discussed or built its subject.

### Choose the form

- Paragraphs to explain an idea or develop an argument.
- Bullets for parallel rules, alternatives or independent facts.
- Numbered steps where the order matters.
- Tables for mappings or comparisons with consistent attributes, with long explanations beside the table rather than in
  its cells.
- Code blocks for code, commands, configuration and syntax.
- Diagrams where a relationship, a dependency or an order of events is clearer drawn.
- Examples where a rule becomes clearer through a concrete input, action or result.

Don't turn a dense paragraph into an equally dense bullet or table cell. An item that needs several explanations gets a
subsection, and related sentences stay together as a paragraph.

### Write manageable sentences

- One main point to a paragraph, the subject and the action stated directly, in familiar words.
- Name a thing again where a pronoun would leave the reader guessing.
- Separate a rule from its rationale, example and exception where combining them would make the reader untangle
  clauses.
- Turn a long inline enumeration into a list.
- Review a sentence past about 35 words and a paragraph past about 100. These are editing signals, not limits.
- Say a negative plainly with its verb, "it can't be cast", "it isn't a reserved word", never "it is cast to no type".
- Say what a thing is. A clause ruling out what it isn't teaches the reader nothing and sends them looking for why it
  was worth denying.

### Keep it self-contained

- Explain in the document what its reader needs to understand it or complete the task. A link gives depth, never an
  essential step.
- Repeat a fact from elsewhere where it makes the explanation clearer, and keep every copy consistent. Duplication is
  acceptable; a contradiction is a defect.
- State a rule in full in its home, the document whose topic it is, and elsewhere in a sentence with a link. An
  instruction or a skill keeps a short statement of each rule it carries, since a session reads it and not the
  documents behind it.
- A document that ships outside its repository, such as a package's README or an installed instruction, links
  absolutely, at the release it ships with.

### Keep history where it belongs

- Describe the current behavior, the contract or the intended design, as the document's purpose calls for.
- State a rationale where it explains a constraint, a tradeoff or a decision the reader faces. State it directly,
  without recounting how it came about.
- Keep progress and history in the documents that track them: the implementation plan, the changelog, the decision
  record.

### Edit without losing meaning

- Keep every requirement, qualification, default, exception and guarantee when restructuring. Never weaken "must" to
  "should" or drop a condition to shorten a sentence.
- Keep identifiers, commands, examples and anchors unless changing them is the task.
- Correct a statement the change made false, and reorganize a crowded section rather than appending to it.
- Read the surrounding sections after an edit, so the document stays coherent.

### Review before finishing

Read the result as someone arriving without the conversation:

- Is the document's purpose clear at once, and can each answer be found from its headings?
- Does each paragraph or item have one clear purpose, and are rules, defaults, examples and exceptions distinct?
- Would a list, a table, an example or a diagram make a dense passage clearer?
- Can the intended reader follow the main procedure with what's given?
- Did restructuring keep the meaning and the qualifications, and does repeated information still agree?
- Do the links, anchors, code fences, tables and examples still work?
- Does a diagram you changed read well, rendered where it's read, at that width, in a light and a dark theme? The
  documents' check proves it parses. Only a look shows an arrow through a label or text too small to read. A renderer
  of your own can wrap and route it differently from the one its readers see.

Fix what fails before presenting the result.

## Doc comments and comments

Each part of a member's documentation has its own purpose:

| Location | Purpose |
| --- | --- |
| Summary | What the member represents or does |
| Parameter documentation | The values a parameter accepts, what happens when an optional one is given or omitted, and its default |
| Return documentation | What the member returns under each condition that applies |
| Remarks | Further behavior, constraints and non-trivial mechanisms |
| Inline comments | Important constraints the code can't express clearly |

- **Say what the thing is or does,** in the member's own name and at the full breadth of its type. A parameter named
  `items`, typed as a list of menu entries, is "the entries the menu renders", never "the buttons".
- **Document each supported behavior and the conditions under which it applies.** For an optional parameter, say
  what happens when a value is given and when it's omitted. For a menu whose entries default to an empty collection:

  ```csharp
  /// <param name="items">
  /// The entries to render. When omitted, the menu renders without entries.
  /// </param>
  ```

- **Document every public type and member** with a one-line summary. Let an override inherit its base's
  documentation, as `<inheritdoc />` does in C#, rather than restate it.
- **Keep a summary to what the member represents or does.** It never says how the member works, and never a default,
  which the parameter documentation holds. It states a condition only where the member's purpose can't be understood
  without it, and the parameter, return and remarks documentation hold the rest.
- **Write an inline comment only where the code can't express an important constraint,** and keep it to one line.
- **Put a non-trivial mechanism in a remarks block** under the summary, where a reader couldn't recover it from the
  code: a traversal order that decides which of two matches wins, a value held so racing callers share one load. The
  block describes the mechanism, never the reasoning that chose it.
- **Never write, in any comment,** a thing's history, the alternatives turned down, its callers, what it might do or
  doesn't do, or progress markers such as "for now", "later" or "TODO". Delete a comment that carries nothing rather
  than rewording it.
- **Re-read the prose around what you change** and fix what the change made false.

## READMEs

A README answers what its reader opened it to find, in this order:

1. What the project is.
2. What it's useful for.
3. How to use it, with a representative example and a complete path to first use.

An internal project's README says how the rest of the code uses it. Cut every sentence that doesn't serve that reader:
who consumes the project, what may or may not happen, internals the reader didn't come for.

## Designs, plans and specifications

- **A design is written once the maintainer has approved it,** before the first change that builds its area. It's
  proposed in the conversation, then written into the design document, with its implementation plan beside it.
- **A design states the design as it's meant to be:** the concepts, their names, how they relate, and the rules a
  change to the area keeps. It has a code sketch only where the shape itself is the design. It changes when the
  design changes, never because code that follows it landed.
- **An implementation plan stands beside a design while the area is built.** It holds the steps and their gates,
  what landed at each, where it departed from the design and why, and what's open. A finished step is marked done on
  its own item, never in a separate progress section. The plan refers to the design rather than restating it.
- **A plan retires** once every step has landed or nobody is building its remaining steps. Its reasoning moves into
  the design first, and what remains moves to the roadmap.
- **A specification states what an implementation must guarantee,** in a document of its own beside the design that
  implements it, each linking to the other.
- **Neither carries what belongs in the code:** signatures, member lists, file names, test names, counts or commit
  references.

## Catalogs, the roadmap, the decision record and the changelog

- **A catalog** keeps each entry to its name and one line of what it is, and refers to an entry by name, never by
  position. A capability joins the catalog when its roadmap item lands.
- **The roadmap changes in the change that changes what it records:** work agreed, started, blocked, landed or
  released, a decision opened or taken, work deferred or taken up. Each item has one row, which moves as its state
  changes, and keeps its number for good. A simple item fits its row, and one that needs more links its Work details
  block, which goes once the item is released. Every open decision carries a recommendation. A decision taken moves
  into the decision record and into the document it changes.
- **A decision record's entry is written in the session where the decision is taken,** newest first. It has a heading
  that states the decision, its date and who took it, then why and what was turned down, each in a sentence or two.
  It never retells the discussion. Where the decision changed a rule or a design, the entry links the document that
  states it.
- **An entry's line under its heading ends with its state:** the implementation state where the project keeps one,
  then its force, *In force*, *Superseded by* its replacement, linked, or *Superseded in part by* each replacement
  with the part it replaced. Every entry states its force, so an entry read alone says whether it holds.
- **A decision record kept before this form is restructured into it as the project takes the standard,** in a
  mechanical change a script shows loses nothing, then an editorial one, reviewed apart. No decision stays a row of a
  table, and a record over 50 entries or 64 KB has an index by area.
- **A project keeps one decision record,** and merges any other into it, each one's entries restructured into this
  form.
- **A decision that changes keeps its entry.** Its line states the supersession and links the replacement. The
  replacement carries **Supersedes:** and a link back, with *in part:* and the part where it replaces only a part, and
  its why says why the earlier decision no longer holds. An entry is never edited to say something new, nor removed.
- **A large decision record has an index by area,** areas first: a table of its areas at its top, and each area's
  titles, newest first, at its end. An entry has a concise title and a heading no other entry shares.
- **The maintainer's review of an entry goes on the entry, beside who took the decision, never in its place.**
  - The review adds who approved or confirmed the entry, and when. An entry whose decider no record shows says the
    original decision-maker is unrecorded.
  - A condition the review adds is a bullet of its own, and so is a correction of a fact the entry got wrong.
  - A reason proposed after the decision says so beside its why until the maintainer confirms it.
  - A review that changes what was decided supersedes the entry.
- **A gap between a design and the code is recorded in the roadmap's Outstanding work until it closes,** or in the
  implementation plan while one stands. The design goes on stating the design, never the code's shortfall.
- **The changelog's newest entry gains a line in the commit that makes the change,** for each change a consumer can
  notice, or for a feature built in stages, in a commit once its stages pass together. The line names each feature by
  the document that states it. For a change that breaks what the release before it allowed, it says how to migrate.
  The entry lists the requests the release answers.
- **Neither the roadmap nor the changelog records** a fix, a refactoring or a document that changes nothing a
  consumer relies on.

## The documentation standard

A project keeps its documents and records as
[The documentation standard](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/records.md#the-documentation-standard)
sets out, starting each from [the templates](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/templates/README.md):

- **Each document in its place.** A design, a plan or another proposal is in `docs/proposals/` whatever is decided,
  and a rejected one worth keeping in `docs/proposals/rejected/`. A general document is at the root of `docs/`. A
  design, a plan or a specification is named `<subject>-design.md`, `<subject>-implementation-plan.md` or
  `<subject>-specification.md`. A proposal's place never says its status: the decision that approves or rejects it
  links it, an open item's Work details link it from the roadmap, and a released item's row in its changelog entry's
  Work table links it.
- **The README's four links:** Roadmap, Changelog, Decisions and Requests.
- **The roadmap:** Progress, Needs a decision, On dev, Outstanding work, Work details, Proposed and Deferred, each
  its table or *None.* Progress opens with the latest release, what's on dev and the current focus, then its In
  progress, Next and Blocked tables. Each item has one row, in the section its state gives, numbered for good and
  ordered by priority. Stage is Designing, Awaiting approval, Implementing or Verifying, and a blocked item names the
  stage it's paused at and what unblocks it. *Unknown.* is for what a migration's records don't settle. Work deferred
  for one reason is one row, with its reason and the condition that reopens it. The roadmap links every proposal
  that isn't rejected, and released work leaves it for its changelog entry's Work table.
- **The decision record:** each entry states one force, each supersession links both ways, and a large record has
  its index.
- **The changelog's entry in categories,** in this order, each once: Breaking changes, Security, Added features,
  Changed behavior, Deprecated features, Removed features, Fixed issues and Performance improvements. A breaking change gives its **Migration** beside it.
- **The records change together:** an event changes every record it reaches in the same change, as the standard's
  table sets out.

## Instructions

An instruction, such as a skill or a project's working rules, says how to work, so it stays true when the project
around it changes.

- State a practice or a decision rule. Add an example only where the rule is unclear without one. An example is
  generic but meaningful, from the project's own code or well-known real-world code, and phrased to stay true when
  names change. A record of a past incident isn't an example.
- Refer to a document by its role, "the project's verification design", never by a path that assumes how
  repositories sit side by side.
- Leave out project structure, names and directory layouts. State the principle another project would have taught
  rather than pointing at that project.

## Whether a change touches prose

- **Fix the prose a change made false** in the same change: a summary, a comment, a README sentence, the changelog,
  the roadmap.
- **Change an instruction only when a rule changes,** a design only when the design changes, and a plan when a step
  lands or departs from the design. Landing code that follows a design is neither a rule change nor a design change.
