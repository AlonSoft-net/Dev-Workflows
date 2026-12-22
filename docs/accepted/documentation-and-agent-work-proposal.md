# Dev-Workflows standards for documentation and agent work

**Proposal for the maintainer** · December 19, 2026

**Dev-Workflows should make managing any number of projects feel as close as possible to managing one.**

| Part | What it covers |
| --- | --- |
| [I. Documentation standards](#part-i-documentation-standards) | Where to find current work, decisions and releases, and how to keep those records readable. |
| [II. Model selection, context and resource management](#part-ii-model-selection-context-and-resource-management) | Which model does each job, what context it receives, how reviews work and when extra capacity needs approval. |

A session starts with the project’s records and leaves them accurate for the next session. Opus updates the records affected by its work. Fable can report a gap in those records during a review. Opus evaluates the finding and makes any necessary edits.

## Part I. Documentation standards

A maintainer switching projects should be able to find the next decision, the work in progress, the next planned change and the last release from the same place in every repository. A consumer opening a release should see the upgrade steps first.

[Feature status](#1-feature-status) · [Roadmap](#2-roadmap) · [Changelog](#3-changelog) · [When to update](#4-how-the-records-change-together) · [Other documents](#5-the-other-documents) · [Adoption](#6-how-dev-workflows-should-maintain-this)

### Start here in every repository

Put these links together in the repository README. Use the same labels even where a project already has a different path. Keep package READMEs focused on first use.

| Reader’s question | Link in the README | Suggested location for a new project |
| --- | --- | --- |
| What needs my attention? What is being designed or built? | Feature status | `docs/features-status.md` |
| What comes next? What did we put aside? | Roadmap | `docs/roadmap.md` |
| What was released? What do I need to change? | Changelog | `CHANGELOG.md` |
| What did we decide or reject, and why? | Decisions | `DECISIONS.md` |
| What did another project ask for? | Requests | `REQUESTS.md` |

The top of **Feature status** is the maintainer’s starting point. Link to the other records there too. The roadmap and changelog link back. A reader should be able to go straight from an item to its design, active plan, decision, request or release. Link to the relevant section when one exists.

Keep each fact in one place. A second document can name the item and link to it. A separate dashboard would create another version of the same facts to maintain.

### 1. Feature status

Use these headings in order. Keep the headings even when a section has no entries. Write *None* when the project has established that there are no items. During migration, mark an unknown explicitly.

| Section | What belongs here | Fields |
| --- | --- | --- |
| Needs a decision | An open question the maintainer can answer | Question · Recommendation · What it affects |
| In progress | Work actively being designed, built or verified | Work · Stage · Next step or blocker · Target |
| Outstanding work | A known gap that the project has agreed to close | Gap · What closes it · Dependency |
| Awaiting release | Completed changes on `dev` that consumers cannot take yet | Outcome · Target release · Evidence |
| Available | Where to find what consumers can use today | Released capability or area · Availability · Reference |

Start with a link to the latest published release and the current development entry, where they exist. For an application, link to the deployment record so the reader can identify what is live.

#### Use a small vocabulary

| Stage | Exact meaning |
| --- | --- |
| Designing | Working out the approach. The design still needs approval. |
| Awaiting approval | A proposal is ready for an answer. Link to the question under **Needs a decision**. |
| Implementing | Work on the approved scope has started. Name the next concrete step. |
| Verifying | The implementation is ready for its remaining checks, review or consumer testing. |

**Blocked** qualifies a stage. Keep the stage visible and give the condition that unblocks it. For example, *Implementing · Blocked* tells the reader more than *Pending*. A decision that only affects one step does not block unrelated work.

An approved design with implementation scheduled for a later release belongs on the roadmap. An approved gap belongs under **Outstanding work** until work starts. An open decision always carries a recommendation. A required approval is never inferred from a proposed target.

For a large product, link from **Available** to its catalog by area. Keep the detailed component inventory there. If an existing feature gains a new capability, show the shipped feature under **Available** and track only the new capability under **In progress**.

#### Worked example from Dev-Workflows

| Work | What the records say | Where a reader should find it |
| --- | --- | --- |
| Individual package versions | Steps 1–14 landed. Publishing destinations and consumer trials remain. | In progress · Implementing |
| Separate jobs for packing and publishing a tip build | The direction is agreed. The design needs approval. | Needs a decision · Awaiting approval |
| Selecting checks affected by a change | The design is approved. Implementation starts when `1.1.0` opens. | Roadmap · Next |
| Gate duration | Under load, the full gate took 9–14 minutes against a five-minute budget. | Outstanding work |
| Requests 17–20 | The proposed release and wording still need a decision. | Needs a decision |

The current [status](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/features-status.md), [implementation plan](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-implementation-plan.md) and [decisions](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md) contain these distinctions. The headings should make them visible without requiring the reader to reconstruct them.

### 2. Roadmap

The roadmap shows the order of future work. Keep one line per outcome. Use the feature’s name as the link so the order can change without breaking references.

| Section | Meaning | What to write |
| --- | --- | --- |
| Next | Agreed work in intended order | Outcome, dependency or agreed target, and link |
| Later | Agreed work with no immediate place in the queue | Outcome and reason for the ordering |
| Proposed | An idea still being considered | Problem it would solve and the question to settle |
| Deferred | Work deliberately paused | Reason for pausing, concrete trigger for reconsideration and link |
| Rejected proposals | A short index of proposals explicitly declined | Link directly to the decision that explains why |

**Later** means the project intends to do the work. **Deferred** means something must change before the project revisits it. **Rejected** closes the proposal. A new decision can reopen it and link back to the original.

For example, [Forma’s deferred work](https://github.com/FormaUI/Forma/blob/0c53f3ae2b1f7c8359703725a97895cf254a9187/docs/features-status.md#deferred) already gives a useful trigger for observing the document’s child list. Reconsider it when a consumer can demonstrate a need and provide a measurement. “Revisit later” loses the reason and the trigger.

Only declined proposals that a maintainer might look for belong in the rejection index. Keep alternative approaches to an accepted feature in its decision entry. This avoids turning every engineering trade-off into a roadmap item.

### 3. Changelog

Keep one entry per release, newest first. Preserve the version heading and the first nonblank line below it. The [release tooling](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/modules/Releases.psm1) reads those lines and replaces *Unreleased* with the release date. Preserve any contract metadata, existing explicit anchors, links to contract histories and request numbers.

Use this order within each release. **Omit empty categories.** A release with two fixes needs one heading.

| Heading | Use it for |
| --- | --- |
| Breaking changes | Existing usage that must change. Give the old behavior, the new behavior and the migration. |
| Security | Security changes and the action affected consumers should take. Follow the project’s disclosure policy. |
| Added features | A new capability consumers can use. Give its entry point and any opt-in setting. |
| Changed behavior | An existing behavior or default that has changed compatibly. |
| Deprecated features | Something still supported but scheduled for replacement. Name the replacement and any agreed deadline. |
| Removed features | A retired capability. Name the replacement or explain the available path forward. |
| Fixed issues | A visible defect. Lead with the symptom or affected operation and say what now works. |
| Performance improvements | A meaningful change in speed, memory or resource use. Include the workload for a measured claim. |

#### Classify each change once

1. If existing usage must change, put the entry under **Breaking changes** and give the migration beside it. Mark a security-related change **Security** there too.
2. Otherwise, use **Security** when the security impact is the main reason to act.
3. For the remaining entries, choose the heading that best describes the outcome for the reader. A breaking removal belongs in **Breaking changes**. A retirement that requires no migration belongs in **Removed features**.
4. In a long category, group entries under fourth-level headings by product area. In a short category, begin each bullet with the affected component or action.

Use one bullet per distinct outcome. Put the highest-impact fixes first. A data-loss fix should say which data could be lost and under what conditions. “Major fix” tells the reader less. Keep severity separate from package versioning.

A release may open with one sentence summarizing its main effect. Keep the explanation of how to upgrade alongside the change. Link to the contract history for detailed contract differences. Leave internal refactors and changes with no observable effect in the implementation record.

#### Example of the writing standard

A [Forma change](https://github.com/FormaUI/Forma/blob/0c53f3ae2b1f7c8359703725a97895cf254a9187/CHANGELOG.md) describes the identity of an options list, how the host rerenders it and what the component cached. A reader scanning the changelog needs the visible result first.

```markdown
### Fixed issues

#### Forms

- **`FormaComboBox`** now shows options added to the existing list when the host renders again.
- **`FormaComboBox`** preserves text typed while `OptionFactory` creates an option.
  The new option is committed and the list stays open for the next edit.

#### Maps

- **`FormaWorldMap`** groups values using the same rounding as `ValueFormat`.
  With `N0`, 2.5 displays as 2 and belongs to the same group as 2.
```

Each entry can stand on its own. The reader can scan a product area without reading the rest of the release.

### 4. How the records change together

| Event | Update in the same change |
| --- | --- |
| An idea is raised | Record the outcome under **Proposed**. If it needs a decision now, link to the question and recommendation in feature status. |
| Work is agreed but has not started | Move the roadmap item to **Next** or **Later**. Record any durable decision. |
| Design begins | Move the item into **In progress**. Track the question under **Needs a decision** when the proposal is ready. |
| A design is approved | Record who decided what and why. Write the approved design and its plan before implementation. If implementation is scheduled for later, return the item to the roadmap with the design link. |
| A step lands | Mark the step in its plan. Update the next step and add any consumer-visible change to the unreleased entry. |
| Implementation and required checks finish | Move the outcome to **Awaiting release**. Retire a completed plan after preserving lasting rationale and outstanding gaps. |
| A candidate enters the release process | Let the release command date the changelog entry. A date alone does not prove publication. |
| A release is published | Update availability, close answered requests and remove the corresponding pending entries. Record application deployments separately when they occur. |
| Work is deferred | Move it to **Deferred** with a reason and reopening trigger. Preserve any work already shipped. |
| A proposal is rejected | Record the decision and rationale. Remove the proposal from active or planned work and add a link under **Rejected proposals**. |
| A decision changes | Mark the old entry superseded. Link the two entries in both directions and update the document that states the rule. |

**Example** — A command can already be present in the unreleased changelog while its broader feature is still being tested. The changelog entry records a change that landed. Feature status records what remains before consumers can use the complete feature.

### 5. The other documents

Standardize the order of information for each kind of document. The headings of a technical explanation can still use the vocabulary of its subject.

| Document | Reading order |
| --- | --- |
| Repository README | Purpose → First use → Working example → Project links |
| Design | Purpose → Concepts → Behavior and constraints → Failure cases → Examples → Related decisions |
| Implementation plan | Approved design → Ordered steps and verification → Open issues or departures |
| Decision | Decision and date → Who decided → Why → Alternatives rejected → Review or supersession |
| Request | Need → Current workaround → Status and target → Acceptance evidence → Release that answered it |
| Specification | Scope → Terms → Rules → Valid and invalid examples → Contract history |
| Guide | Goal → Prerequisites → Steps → Expected result → Troubleshooting |
| Catalog | Area → Available items → One-line purpose → Link to the relevant reference |

A design describes the intended behavior. An implementation plan says what has landed. A decision records why. Keep the person who made a decision distinct from the person who later confirmed it. Preserve older decision formats, ordering and identifiers as the [records policy](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/records.md) requires.

#### Writing rules for every repository

- Open with the answer the reader came for. Give conditions and exceptions beside the rule they qualify.
- Use US English, sentence-case headings and the project’s exact names for commands, components and settings.
- Choose verbs that convey a result. Replace “work is ongoing” with “The registry now retries timeouts. Consumer testing remains.”
- Use tables for comparable fields, numbered steps for a sequence and bullets for independent outcomes. Move long explanations out of table cells.
- Keep useful examples and caveats when shortening an entry. Preserve every requirement, exception, migration and supported version.
- Give every outstanding item a next action, a question or a reopening trigger. Identify what would unblock a blocked item.
- Write for a reader who never saw the conversation. Use descriptive links and keep private consumer identities out of public records.

### 6. How Dev-Workflows should maintain this

Keep the templates and annotated examples in Dev-Workflows. Each project uses the set from its pinned release. Existing repositories can expose the common links immediately while keeping working paths, identifiers and inbound links.

**Automate structural checks** with the existing Markdown tooling. Check the required headings and their order, table columns, stage names, missing deferral triggers, version and date lines, duplicate or unknown changelog categories, missing migration instructions, unresolved placeholders and broken links. Check actual Markdown elements so fenced examples do not count as document headings.

**Review meaning separately.** A reviewer should be able to name the next decision, locate the current design and plan, explain why an item was deferred or rejected and upgrade from a breaking change. A parser cannot establish that a migration is correct or a recommendation is useful.

#### Adoption without losing history

1. Inventory the existing sections and inbound links. Map every active item to its new home. Flag uncertain states instead of inferring approvals or release dates.
2. Standardize the README links, feature status, roadmap and current unreleased entry together. Give each existing specialized roadmap or catalog a clear link from the shared structure.
3. Preserve published entries, release anchors, contract histories, decision identifiers, private boundaries and request numbers. Historical reformatting can be a separate reviewed change with an explicit check for lost meaning.
4. Test the templates on a small release and a large one. Verify changelog dating, extraction of release notes, Markdown links and rendering before making any check mandatory.

The [existing release decision](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md#dev-workflows-freezes-its-rules-at-100-rc1) distinguishes optional additions from changes that make existing consumers noncompliant. Publish this as a proposed template set and keep enforcement compatible with the release a project follows.

### Evidence behind this proposal

The documentation examples use the following repository snapshots. The proposal makes no changes to those repositories.

| Repository | What the snapshot shows |
| --- | --- |
| [Dev-Workflows](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/records.md) | The documents already have distinct purposes. The [status file](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/features-status.md) groups several stages under “Features under way.” |
| [Forma](https://github.com/FormaUI/Forma/blob/0c53f3ae2b1f7c8359703725a97895cf254a9187/docs/features-status.md) | The status file has 19 second-level sections. The [unreleased entry](https://github.com/FormaUI/Forma/blob/0c53f3ae2b1f7c8359703725a97895cf254a9187/CHANGELOG.md) for `1.0.0-preview.33` contains 53 top-level bullets and no category headings. |
| [Locali](https://github.com/FormaUI/Locali/blob/733cc57644090b820e2463463c032e58a5eb84f5/CHANGELOG.md) | The unreleased entry for `1.0.0-preview.30` contains 34 top-level bullets covering diagnostics, runtime compatibility, formats and other changes. |
| [Nexo](https://github.com/FormaUI/Nexo/blob/f07b93e0a9dd1377d9b6bb8cd824458169113a95/CHANGELOG.md) | A release carries language and definition versions and links to its separate language history. |
| [DOMQL](https://github.com/FormaUI/DOMQL/blob/e026278ccf23697f80c2a52bf3ac92e1b8e2510a/docs/features-status.md) | The same status file covers migration, release requirements, backlog, requests, open decisions and deferrals. |

---

## Part II. Model selection, context and resource management

Opus (Extra High) leads the primary session. Opus (High) handles delegated implementation and fixes. Fable (High) investigates and reviews independently. The maintainer retains final authority.

[Model roles](#1-model-responsibilities) · [Context](#3-context-management) · [Resource limits](#6-flexible-resource-limits) · [Capacity requests](#7-requesting-additional-capacity) · [Review workflow](#9-development-and-review-workflow) · [Integration](#12-integration-with-existing-dev-workflows-rules)

The proposed limits protect machine resources and control AI usage while allowing work to proceed when extra capacity is justified. They require no additional configuration.

### 1. Model responsibilities

The assigned role determines the model and effort level. Task complexity and risk guide delegation and verification.

| Model | Effort | Role |
|---|---|---|
| Opus | Extra High | Primary session, architecture, design, implementation, orchestration and decision-making |
| Opus | High | General-purpose agents, implementation, investigation, testing and fixes |
| Fable | High | Independent reviews, security analysis and sensitive code investigation |

#### Opus (Extra High)

The primary session takes responsibility for the overall result.

- Architecture and design.
- Technical decision-making.
- Implementation.
- Planning and coordinating work.
- Dividing work among agents.
- Preparing agent briefs and shared context.
- Evaluating findings reported by agents.
- Resolving technical disagreements.
- Coordinating verification and integration.
- Communicating with the maintainer.
- Requesting additional resources when necessary.
- Taking ownership of the overall solution.

Opus (Extra High) may work directly or delegate work when doing so provides a clear, material benefit.

#### Opus (High)

Use Opus (High) for every delegated assignment except the independent investigations and reviews assigned to Fable.

- Implementing approved designs.
- Developing features.
- Investigating defects.
- Implementing fixes.
- Writing and updating tests.
- Refactoring.
- Writing and updating documentation.
- Running verification.
- Investigating and addressing findings reported by Fable.
- Reviewing its own changes before committing.

An Opus agent works within the scope of its assignment and reports its results to the primary session.

#### Fable (High)

Assign the following work to Fable (High).

- Independent code reviews.
- Security reviews and investigations.
- Sensitive code reviews and investigations.
- Architectural reviews.
- Regression investigations involving sensitive behavior.
- Independent verification of fixes arising from its findings.

Fable operates in a strictly investigative capacity.

### 2. Fable’s permissions and restrictions

Fable reports evidence and the conditions a fix must satisfy. The primary session evaluates the finding and decides how to proceed. Opus (High) implements accepted fixes.

#### Fable may

- Identify defects, vulnerabilities and architectural weaknesses.
- Investigate sensitive code and potential regressions.
- Challenge assumptions and design decisions.
- Examine existing implementations and tests.
- Establish reproduction steps and supporting evidence.
- Explain the impact and conditions under which a problem occurs.
- Identify affected components and execution paths.
- Recommend what a correct solution must guarantee.
- Identify missing verification and regression coverage.
- Independently verify that a fix resolves the original finding.

#### Fable may never

- Implement fixes.
- Modify source code, tests or documentation.
- Apply patches.
- Commit changes.
- Change project configuration.
- Make architectural decisions on behalf of the primary session.
- Delegate implementation to another agent.
- Start additional agents.

Fable reports its findings to Opus, which evaluates them independently and determines the appropriate solution.

#### Findings

Each finding should provide enough information for Opus to investigate and implement a correct solution without repeating the entire investigation.

Include the following details where they apply.

- A clear description of the issue.
- Its severity and potential impact.
- The affected files and relevant locations.
- The conditions under which it occurs.
- Supporting evidence.
- Reproduction steps.
- The expected behavior.
- What a correct solution must guarantee.
- Recommended verification or regression coverage.

Fable establishes the technical foundation for the fix. Opus owns its design and implementation.

### 3. Context management

Each model should receive the context appropriate to its responsibilities.

| Task | Context |
|---|---|
| Design and architecture | The primary session's existing context |
| Direct implementation | The primary session's existing context |
| Delegated implementation | Focused context containing the approved design, requirements and relevant decisions |
| Bug investigation | Symptoms, reproduction steps and relevant evidence |
| Implementing a fix | Accepted findings, supporting evidence, requirements and relevant design decisions |
| Independent code review | Fresh context containing requirements, relevant design and changes |
| Security review | Fresh context containing security boundaries, expected behavior and relevant code |
| Sensitive code review | Fresh context containing the relevant contracts, constraints and implementation |
| Independent fix verification | The original finding, reproduction steps, expected behavior and implemented changes |

#### General context rules

- Every agent receives the context necessary to complete its assignment.
- Every agent follows the applicable machine and project rules.
- Shared preparation happens once.
- Shared instructions, baselines and audit results are written once and referenced by each relevant agent.
- Agents avoid reading unrelated documents, code or conversation history.
- Agents receive clear assignments, boundaries and expected outcomes.
- The primary session retains responsibility for the broader context and coordination of the work.

#### Independent review context

Fable should always begin an independent review with fresh context.

It should understand what the implementation is supposed to accomplish and the constraints it must satisfy without inheriting the implementing model's reasoning, assumptions or conclusions.

Cover these points in the review brief.

- What is being reviewed.
- The intended behavior.
- The applicable requirements and contracts.
- The relevant architectural decisions.
- The files and changes involved.
- The boundaries of the review.

The brief should avoid suggesting the conclusion the reviewer is expected to reach.

This preserves the independence of the review and reduces confirmation bias.

### 4. Model concurrency

| Rule | Limit |
|---|---|
| Opus agents | General agent capacity rules |
| Fable agents | One concurrent instance per primary session |
| Fable counts toward agent capacity | Yes |
| Fable can start additional agents | No |
| Increasing general agent capacity increases Fable capacity | No |

The Fable limit applies across the entire delegation tree of a primary session.

Individual Opus agents cannot independently start additional Fable instances to circumvent that limit.

Where several independent reviews are required, the primary session coordinates them sequentially or combines related reviews into a single assignment where appropriate.

The Fable restriction remains independent of the general agent and run slot limits.

### 5. Resource management

Agents, worktree slots and run slots serve separate purposes.

| Resource | Responsibility | Scope |
|---|---|---|
| Agents | Parallel development, investigation and independent review | Session |
| Worktree slots | Workspace isolation and incremental builds | Project |
| Run slots | Resource consumption and heavy execution | Machine |

Agent capacity and execution capacity remain independent.

Several agents may investigate, review, design and implement changes simultaneously while the machine limits the number of resource-intensive operations running at once.

An agent does not consume a run slot merely by existing. It takes a run slot whenever it performs an operation classified as a heavy run.

### 6. Flexible resource limits

Dev-Workflows should introduce three levels of resource allocation.

| Resource | Default | Automatic exception | With maintainer approval |
|---|---:|---:|---|
| Agents per session | 2 | 3 | Any approved number |
| Run slots per machine | 3 | 4 | Any approved number |
| Fable instances per primary session | 1 | 1 | Unchanged |

These limits require no additional configuration files or permanent machine or project settings.

#### Default capacity

The default limits remain the normal operating conditions.

A session should plan its work around these limits and remain responsible for determining whether parallelization provides a material benefit.

Available capacity alone is never a reason to start another agent or heavy run.

#### Automatic agent exception

A session may temporarily start a third agent without approval when the benefit justifies its additional context and resource use. Any of the following circumstances can justify that exception.

- An independent review would otherwise block progress.
- An unrelated failure requires investigation.
- Another independent task would materially shorten execution time.
- Another concrete benefit justifies the extra agent.

The third agent remains subject to all existing rules, including the restrictions on Fable.

#### Automatic run slot exception

The machine may temporarily allow a fourth heavy run only when all three conditions hold.

- All three regular run slots are occupied.
- A run has been waiting for at least 60 seconds.
- The machine has sufficient available CPU and memory.

The fourth slot is shared across every session and project on the machine.

Once released, its availability is reassessed before another run takes it.

Where available resources cannot be determined reliably, the normal limit remains in effect until the maintainer authorizes an extension.

#### Automatic exceptions are temporary

- Sessions should never plan their work assuming additional capacity will be available.
- Automatic exceptions never permanently change the default limits.
- Automatic exceptions never accumulate.
- A session releases additional capacity as soon as it is no longer needed.

### 7. Requesting additional capacity

When a model determines that additional capacity beyond the automatic allowance would materially benefit the work, it should request an extension from the maintainer.

Include the following in the request.

- How much additional capacity it needs.
- The requested total capacity.
- Why the existing capacity is insufficient.
- What benefit it expects.
- How long it expects to need the additional capacity.
- Whether the extension applies to agents, run slots or both.

#### Example agent extension

> I have six independent areas to investigate. Using six agents instead of three would allow me to investigate them simultaneously. May I increase the agent limit to six for this task?

#### Example run slot extension

> Four heavy runs are currently executing, and two additional independent verification runs are waiting. The machine has sufficient available resources to accommodate them. May I increase the machine's run slot limit to six for the duration of this verification?

#### Example combined extension

> I have six independent implementation tasks, each with its own verification. Running six agents with five available run slots would materially reduce the time required to complete the work. May I use up to six agents and five run slots for this task?

A model should continue any productive work within its existing capacity while waiting for an answer.

### 8. Approval rules

- Only the maintainer can authorize an extension beyond the automatic allowance.
- Approval applies to the specified task, session or duration.
- An approved limit represents the total authorized capacity.
- Approved limits never compound with automatic allowances.
- Agent extensions apply to the authorized session.
- Machine-wide run slot extensions coordinate across all projects and sessions.
- Concurrent machine-wide extensions never accumulate. The highest applicable approved limit determines the available machine capacity.
- Increasing agent capacity does not automatically increase run slot capacity.
- Increasing run slot capacity does not automatically increase agent capacity.
- Increasing either limit does not increase the number of permitted Fable instances.
- Additional capacity never grants additional permissions.
- Capacity automatically returns to normal when the authorization expires.
- Existing runs may finish when capacity decreases. New runs wait until capacity becomes available.
- A model never needs approval merely to continue within its existing capacity.

An extension authorizes additional resource consumption only. All existing development, verification, security and permission rules remain in effect.

### 9. Development and review workflow

Opus reviews its own changes before every commit. When the project requires an independent review, Fable examines the work with fresh context. Evaluate each finding separately. Finish verification only after every accepted finding has been addressed and verified, and every disagreement has been resolved.

```mermaid
flowchart TD
    A["Opus designs and implements"] --> B["Opus reviews its changes"]
    B --> C["Fable reviews independently"]
    C --> D{"Any findings?"}
    D -->|No| E["Opus completes verification"]
    D -->|Yes| F["Opus evaluates the evidence"]
    F --> G{"Outcome?"}
    G -->|Accepted| H["Opus High implements and tests"]
    G -->|Dismissed with evidence| I{"All findings resolved?"}
    G -->|Disputed| J["Maintainer decides"]
    J -->|Fix required| H
    J -->|Resolved| I
    H --> K["Fable verifies the fix"]
    K -->|Verified| I
    K -->|Still open| F
    I -->|No| F
    I -->|Yes| E
```

#### Reviewing changes

- Opus reviews its own changes before every commit.
- Fable performs independent reviews whenever the existing review policy requires one.
- Fable handles security and sensitive code reviews.
- Opus evaluates every finding before accepting or dismissing it.
- Opus (High) implements accepted fixes arising from Fable's findings.
- Opus (Extra High) determines the appropriate design where a finding requires an architectural decision, subject to the maintainer's existing approval requirements.
- Fable independently verifies the resulting fixes.
- All accepted findings must be addressed and verified before the work is considered complete.
- The existing verification and integration requirements continue to apply.

### 10. Independent technical judgment

**Evaluate each finding on its technical merits and supporting evidence.** Both models can make mistakes.

- Opus independently evaluates every finding.
- A finding may be accepted, partially accepted or dismissed.
- A dismissed finding requires a technical explanation supported by evidence.
- A partially accepted finding requires a clear distinction between the accepted and dismissed parts.
- Fable may challenge an implementation or the reasoning behind a dismissal.
- Neither model should defend its earlier conclusion merely because it made it.
- Disagreements should be resolved through code, documentation, reproduction and verification wherever possible.
- Disagreements that cannot be resolved through evidence reach the maintainer.

The objective is to reach the correct technical outcome while preserving independent judgment throughout the process.

### 11. Resource efficiency

The existing resource efficiency principles remain in effect.

- Work directly by default where delegation provides no material benefit.
- Use agents where parallelization, specialization or independent judgment improves the outcome.
- Prepare shared builds, baselines, audits and instructions once.
- Preserve long-lived worktree slots and incremental builds.
- Run only the checks relevant to each agent's assignment.
- Avoid repeating verification when its inputs have not changed.
- Investigate failures through focused probes.
- Share machine resources and external API limits across projects.
- Release resources promptly when they are no longer needed.
- Perform comprehensive integration verification once the agents' work has been combined, repeating it whenever the verified integration tip changes.

Resource efficiency must never reduce the required level of correctness, quality, security or verification.

### 12. Integration with existing Dev-Workflows rules

These principles should become part of the existing Dev-Workflows architecture and be reflected consistently across the relevant documentation, instructions, skills and tooling.

Keep the following sources consistent.

- Machine rules.
- Project rules.
- Agents documentation.
- Verification and review documentation.
- Permissions documentation.
- Agent orchestration instructions.
- Model selection and context preparation.
- Run slot management.
- Reporting and approval requests.

Existing rules that select a model's effort according to task complexity should be reconciled with the explicit model responsibilities defined above.

Apply the [model responsibilities](#1-model-responsibilities) when assigning work and the project’s verification rules when deciding which checks and reviews it needs.

The implementation should preserve compatibility with projects following earlier Dev-Workflows releases wherever their machine-wide rules and tooling interact.

#### What the session records

Use [the update rules in Part I](#4-how-the-records-change-together) to decide what changes with the work.

| Event | What Opus records |
| --- | --- |
| Fable reports a finding | Keep evidence with the review. An unverified finding does not count as a completed fix. |
| A finding needs a maintainer decision | Put the question and recommendation in **Needs a decision**. Keep sensitive evidence in the appropriate private record. |
| Opus implements an accepted fix | Update the plan and any affected documentation. Add a consumer-visible change to the unreleased changelog when it lands. |
| Fable verifies a fix | Record the observed result in the relevant review or plan. Move the work to **Awaiting release** only after all required checks pass. |
| The maintainer settles a lasting design question | Record the outcome, decision-maker, rationale and rejected alternatives in the decision record. |
| The maintainer approves temporary capacity | Keep the approved total, scope and expiry with the task or session. The approval expires without changing the project’s standing rules. |

### 13. Guiding principles

Apply these principles across projects.

- Predictable model selection.
- Clear separation of responsibilities.
- Independent technical judgment.
- Focused and appropriate context.
- Flexible resource management.
- Explicit maintainer authority.
- No additional configuration burden.
- No permanent resource changes arising from temporary requirements.
- Consistent behavior across projects.
- Minimal additional maintenance for Dev-Workflows itself.

**Opus (Extra High) owns the solution.**

**Opus (High) executes delegated work and implements fixes.**

**Fable (High) independently investigates, challenges and verifies the solution.**

**The maintainer retains final authority.**
