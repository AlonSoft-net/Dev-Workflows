# Decisions

[Roadmap](roadmap.md)

The decisions a later session must keep for Dev-Workflows, newest first, as
[What outlives a session](records.md#what-outlives-a-session) sets out: each with what was decided, who decided
it, why, and what was turned down. Where a decision set a rule or a design, its entry links the document that states
it. A session's own decision holds unless the maintainer changes it on reviewing the session's report. A decision
that changes keeps its entry, marked superseded and linked to the entry that replaces it.

## Index

The decisions in force, by area. Each area lists its decisions, newest first, at [the record's end](#decisions-by-area).

| Area |
| --- |
| [Documentation and records](#documentation-and-records) |
| [Cleanup](#cleanup) |
| [Agents and the machine](#agents-and-the-machine) |
| [Packages and pre-tests](#packages-and-pre-tests) |
| [Releases and versions](#releases-and-versions) |
| [Publishing and the trial](#publishing-and-the-trial) |
| [CI and verification](#ci-and-verification) |
| [The SDK taker and automation](#the-sdk-taker-and-automation) |
| [Repository and licensing](#repository-and-licensing) |
| [Other](#other) |

## The documents check's looks at links are traced on Linux

*January 2, 2027 · Decided by the session, on the independent review's findings · Accepted · In force*

- **Decision:** on Linux, a test of the built program records each call the documents check makes to the file system,
  through strace, and fails on each look that follows a link out of the root or names a place one leads to. It fails
  too where it can't read a line of the record, or where the record lacks any of the check's own reads of the places it
  lists and reads. CI's Linux engine job installs strace from Ubuntu's archive where the runner lacks it, and outside
  CI the test skips where strace isn't installed.
- **Why:** the check lists a folder and reads a link with the same results whether or not it follows the link, so only
  the calls it makes show that it reads nothing outside its repository. A listing planted to follow each link passed
  every other test. strace reads the calls of the program as it's built, in whatever language.
- **Alternatives:**
  - a test through the reader's place reader alone, which a listing that follows links beneath it passes;
  - a library loaded into the program to record its calls, which needs a C compiler in the gate and misses a program
    that calls the kernel directly, as Go's runtime does;
  - no test of the calls, with the review alone holding the guarantee.
- **Applies to:** [The documents check](proposals/workflow-engine-design.md#the-documents-check)

## The documents check reads Markdown as GitHub renders it

*January 2, 2027 · Decided by the session, on the independent review's findings · Accepted · In force*

- **Decision:** `documents.check` reads a document's block structure as commonmark.js 0.31.2, CommonMark's reference
  implementation, and cmark-gfm, GitHub's renderer, read it, as [The documents
  check](proposals/workflow-engine-design.md#the-documents-check) sets out. Where the specification's text differs from
  both, the check follows them: a line that opens with a complete `pre`, `script`, `style` or `textarea` tag, such as
  `</pre>`, starts an HTML block, as cmark-gfm's `_scan_html_block_start_7` reads it, where the specification leaves
  those names out.
- **Why:** a document's links are read on GitHub, so the check reads each document as GitHub renders it. Markdig, which
  `1.x`'s check uses, reads a line of whitespace alone and an empty list item otherwise than both implementations do,
  which the review's cases showed.
- **Alternatives:**
  - Markdig's reading, kept for the same results as `1.x`;
  - the specification's text where GitHub renders otherwise.
- **Applies to:** [The documents check](proposals/workflow-engine-design.md#the-documents-check)

## Every engine command exits by one rule, and the documents check reads nothing outside its repository

*January 2, 2027 · Decided by the session, on the independent review's findings · Accepted · In force*

- **Decision:**
  - every command exits with 0 where it did what it was asked, 1 where a check found problems, 2 where it refused, a
    command line it can't read among them, 125 where the engine failed, and 130 where the run was interrupted or
    cancelled, as [The front ends](proposals/workflow-engine-design.md#the-front-ends) sets out. 130 is for the run's
    own cancel alone: an interrupt or a termination the program receives, or its caller's cancel. With `--json`,
    standard output holds the contract or nothing;
  - the documents check reads nothing outside its repository. A path that climbs out of the root is a missing path, and
    so is one whose real place is outside the root's, each link along it followed as Linux and macOS follow it, on every
    platform, and one the check may not look at. In a tree that holds still while it's read, a missing path is never
    read, and listing a folder or following a link, the check looks at no place but those within the root and the root's
    own ancestors;
  - a ref is checked by git's rules for a ref's name, or as an object ID, before git reads it, so revision syntax is a
    missing ref.
- **Why:**
  - a caller tells a check's findings from a command it couldn't run only where their codes differ, and a command line
    the check couldn't read exited 1, as its findings do;
  - a link is a path its document's author chooses, and links through a symbolic link or a junction read files outside
    the repository, which the review reproduced on Linux and on Windows. A link `t` to `s/..`, where `s` links to the
    root, reached the root's parent.
- **Alternatives:**
  - System.CommandLine's exit code 1 for a command line it can't read;
  - 130 for any cancellation, which reports an internal timeout as an interrupt;
  - a path's real place from each link's final target, with a later `..` taken as text, which the review showed reaching
    the root's parent;
  - comparing a path's text with the root's, which a link passes;
  - following a link as Windows does, with a `..` in its target taken as text against the path reached so far, which
    gives the check another answer on Windows than on Linux and macOS.
- **Applies to:** [The front ends](proposals/workflow-engine-design.md#the-front-ends) and [The documents
  check](proposals/workflow-engine-design.md#the-documents-check)

## The documents check starts git's reads side by side, and keeps its buffers for one run

*January 2, 2027 · Decided by the session, on the independent review's findings · Accepted · In force*

- **Decision:** as [Processing and performance](proposals/workflow-engine-design.md#processing-and-performance) sets
  out:
  - opening a repository starts git's three listing processes side by side, and the history's reader starts once the
    check finds the first link that reads the history;
  - a git process that has ended is waited for alone, with no list of the machine's processes;
  - a run's buffers are pooled for that run, and released with it.
- **Why:** paired runs measured each:
  - the listing processes side by side took the check on the gate's inputs from 447 to 382 ms, faster in 30 pairs of 30,
    for about 70 ms more processor time, and a session waits on the check;
  - the history's reader started only where a link needs it took a check with no history links from 9 processes to 7,
    and its processor time down by 31 ms, with no change on the gate's inputs;
  - stopping git's process tree listed every process on Windows, about 1.8 MB of a check's allocation;
  - a pool for the process's life kept up to 32 buffers of each size, of up to 64 MB each, and never released them, in a
    process that can run many checks, as the MCP server does. It saved nothing measurable in the command line's one run.
- **Alternatives:**
  - git's reads one after another, which spends less processor time and more of the session's wait;
  - the history's reader started with every open;
  - the process's shared pool;
  - no pools, each file read into a buffer of its size and each parse given one scratch buffer, which measured the same
    allocation, 10,564 KB against 10,590 for a first run, since a run's pools reuse their buffers.
- **Applies to:** [Processing and performance](proposals/workflow-engine-design.md#processing-and-performance)

## The engine's language-specific work waits for the language decision, and its first MVPs go on

*January 2, 2027 · Decided by the session, under the maintainer's direction · Accepted · In force*

- **Decision:** while [the language is compared](#montaflows-implementation-language-is-compared-with-go-and-rust-with-lua-embedded-before-any-migration):
  - **This waits for the decision:** step 1's increments 4 to 7, dependency management, the Native AOT distribution,
    the YAML reader and the install with its launcher; step 3, whose configuration is read through that YAML reader;
    MontaFlow's name in the engine's code; the documents check's allocation work and its diagram and standard checks;
    admission's increments after its MVP; and the roadmap's questions whose answer depends on the language: the YAML
    library, the Linux baseline, SQLite's static link, the plain runtime pack and each platform's native toolchain.
  - **This goes on:** the documents check to its MVP, where the gate runs it in place of `Test-DocumentLink`, and
    admission to its MVP, where `Invoke-HeavyRun`'s callers call the engine, each through its review loop; fixes to
    what has landed; the trust model; and the comparison itself.
- **Why:** the waiting work is written for .NET's ecosystem or tunes C# code, so another language would redo it or
  drop it. The two MVPs lead the operational priorities, each shortens every landing once the gate uses it, and their
  tests' scenarios state what a port would have to keep.
- **Alternatives:**
  - building step 1's increments beside the comparison, which invests in infrastructure the decision may make
    unnecessary;
  - holding every change to the C# code until the decision, which holds the documents check and admission back for as
    long as the comparison takes.
- **Applies to:** [The workflow engine implementation plan](proposals/workflow-engine-implementation-plan.md)

## MontaFlow's implementation language is compared with Go and Rust, with Lua embedded, before any migration

*January 2, 2027 · Decided by the maintainer · Accepted · In force*

- **Decision:** the engine's implementation language is open for reconsideration. C# with Native AOT, the approved
  implementation, is the baseline. Go and Rust are compared with it, each with Lua embedded as the preferred language
  for a project's programmable extensions, R12 of the maintainer's proposal.
  - **The comparison is bounded,** in small independent increments that reuse the measurements, fixtures and probes
    already made. It builds only the representative parts that show a meaningful difference between the candidates,
    never MontaFlow three times. Its phases are technical feasibility; a representative implementation measured on
    equivalent workloads, one combined executable among them; development and maintenance; and the decision.
  - **Each candidate is judged** by how well it serves MontaFlow's responsibilities through the product's life, by its
    own strengths and conventions. Familiarity with C# counts, and never decides apart from the product's
    requirements. The existing implementation sets no constraint on the choice, and a marginal performance gain with
    no meaningful effect on development is no reason to change.
  - **The architecture stays independent of the language:** R1 to R11, the configuration's semantics, the operations'
    contracts, the hooks, the policies, admission, the verification guarantees, result reuse, the records, trust, the
    distribution's integrity, the visualization and the front ends hold whichever language is chosen. Another
    language doesn't reproduce the current stack's complexity where its own ecosystem doesn't need it.
  - **Lua is optional for a project,** and a project that uses the built-in operations and the declarative
    configuration needs no scripting. R12's requirements are reviewed with the comparison before the design takes
    them.
  - **Nothing is authorized yet:** no language migration, no rewrite, no permanent adoption of a scripting runtime and
    no new production dependency. The findings come back with a recommendation first: the language, the Lua runtime,
    the SQLite and YAML implementations, the distribution model, the dependency management, the consequences for R1
    to R12, the plan's changes, the cost of changing now, the benefits, and what stays uncertain, with measurements
    told apart from judgments and assumptions.
  - **Meanwhile,** no substantial investment goes into implementation-specific infrastructure the decision may make
    unnecessary, and useful development doesn't wait on results it doesn't need. The .NET-specific dependency
    management holds while .NET is the implementation. No competing architectural proposal or parallel production
    implementation is kept.
- **Why:** MontaFlow is effectively a new product, with a new architecture and no compatibility to keep, so its
  language costs least to change now, and its responsibilities, scripting among them, should decide it.
- **Alternatives:**
  - implementing MontaFlow in each language to compare them;
  - changing the language for a marginal performance gain.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md),
  [the configuration and workflows design](proposals/configuration-and-workflows-design.md) and
  [their implementation plan](proposals/workflow-engine-implementation-plan.md)

## The dependency design, the configuration design and the MontaFlow identity are approved, with amendments

*January 2, 2027 · Decided by the maintainer, on the session's proposals · Accepted · In force*

- **Decision:** the engine's revised implementation direction is approved, with these amendments. The decision
  extends [the configurable workflows
  decision](#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs) and
  [dependency management's](#dependency-management-keeps-its-locked-restores-until-a-replacement-shows-equal-or-stronger-guarantees),
  whose requirements hold where it doesn't supersede them.
  - **Dependency management:** native NuGet lock files record the portable dependency graph and each applicable
    platform's graph, and the generated lock files' duplication is accepted.
    - An engine-generated manifest holds only what NuGet doesn't establish on its own and no authoritative source
      establishes reliably.
    - Engine operations generate, update, validate and inspect the dependency information. An update makes every
      direct, transitive, platform, SDK, compiler and native toolchain change reviewable.
    - Protected gate and release builds restore into isolated package folders that start empty. Integrity is
      established before any build or publish consumes what was restored, restore, verification and compilation stay
      separate where that's needed, and no later implicit restore changes verified inputs.
    - Ordinary development uses populated caches, whose trust boundaries are defined explicitly. A verification from a
      development environment never satisfies a requirement for a protected build environment. Validating a populated
      cache is investigated for its cost and necessity before it adds work to ordinary development.
    - **Signatures:** accept mode, where requiring signatures can't give consistent, supported behavior. NuGet's
      signature verification on macOS, which Microsoft recommends leaving disabled, is never a mandatory production
      requirement. The integrity guarantees come from the approved dependency information and content verification.
      Stronger signature requirements are investigated where a platform supports them reliably, and the guarantees
      each platform gives are documented.
    - **Still to resolve:** whether each runtime pack downloaded is needed, each platform's exact restore
      requirements, the native compiler's, linker's and SDK's requirements, provisioning the toolchains independently
      of a runner's defaults, NU1004 on each supported developer machine, and telling an expected negative probe
      result from a probe's own failure. Restricting Native AOT to platform-specific builds is verified to keep the
      compatibility and analysis checks.
    - No other project takes this policy without a design of its own and its approval.
  - **Native AOT and SQLite:** linking SQLite statically into the Native AOT executable is investigated for each
    platform's support, the distribution's size, start and execution, the build's complexity, dependency integrity,
    licensing and maintenance, and the chosen SQLite provider's compatibility.
    - One self-contained executable is preferred where it's technically and operationally justified.
    - Where a separate native library stays, the distribution, the pin, the signed manifest, the install, cache
      verification and recovery cover every executable dependency.
    - The whole distribution is verified before any part of it runs, and installing or replacing it is atomic.
  - **The trust model:** its architectural direction is approved, and its final approval waits for a revised
    proposal.
    - **Root authority:** root keys are kept offline, independent of development and release-signing keys, and root
      operations are exceptional. A two-of-three threshold for root changes is investigated, with keys stored
      independently and recovery from a key's loss or compromise. Several keys needn't mean several people.
    - **Release signing:** ordinary releases are signed by a separately authorized release key, kept apart from Git
      commit and tag signing. A root's rotation is verified under both the previous and the replacement root.
    - **What the design accounts for:** trust's first establishment, a key's replacement, loss and compromise,
      revocation, expiration, rollback, stale trust information, recovery after long periods offline, and a machine
      that skipped several root revisions. Established TUF infrastructure is weighed before equivalent mechanisms
      are built.
    - **Initial trust:** a fingerprint in a release's own README doesn't establish that release's authority. A clean
      machine and a project's first adoption get a bootstrap established independently, and a previously trusted
      project pin may establish trust where it applies. The authority and the assumptions behind each initial trust
      are documented.
    - **Release authenticity:** a host-independent release signature is the preferred authority, and a host's
      provenance and attestations are additional evidence wherever they exist. The evidence is verified against
      expectations established independently: the repository's identity, the exact source commit, the authorized
      build workflow and its revision, the build's inputs and configuration, the platform and toolchain, the required
      verification, the artifacts' digests, and the release's identity and purpose.
    - **Authorization:** a valid signature counts only where its signer is authorized for the operation and the
      signed statement meets the operation's requirements. A release's authorization stays independent of the
      candidate and the environment it runs in.
    - **Offline operation:** running an installation already trusted, installing an artifact against an established
      pin, adopting a new release, updating the trusted authorities, and a protected release or publishing operation
      are distinct, each with its freshness, expiration and revocation requirements. Running an installation already
      trusted contacts no remote service.
    - **Delivery:** the full model develops beside the other stages. The install's integrity is built and
      demonstrated before any executable artifact is distributed for consumption, and ordinary development takes no
      unnecessary approval ceremony.
  - **Configuration and workflows:** [the detailed design](proposals/configuration-and-workflows-design.md) is
    approved, with amendments.
    - Execution order, a dependency's satisfaction, required outputs and required verification guarantees are
      distinct. A disabled or inapplicable step may satisfy an ordering dependency where that's appropriate, and never
      a requirement for an output or a guarantee it didn't produce. Planning validates these wherever it can.
    - An earlier success establishes that the operation completed against its recorded inputs. Before another
      operation uses its outputs, their existence, identity, integrity and applicability are established, and a
      missing, changed or invalid output is regenerated. Reuse never repeats an external side effect or bypasses
      authorization.
    - Identical resolved inputs produce an identical plan. The inputs are the repository's state, the policies, the
      capabilities, the dependency information, earlier results and every other declared planning input, beyond the
      configuration. Planning never depends on the machine's passing load, and planning and inspection have no
      execution side effects.
    - Every documented configuration example is accepted by the schema and the parser, and is one of the
      configuration's automated tests. The list edits are written in the subset the reader accepts.
    - A project that skipped engine releases migrates through explicit tooling that applies each successive schema
      migration, with no intermediate release installed. One schema is active in normal operation.
    - An extension's permissions are enforced as the design sets out. A process boundary isolates dependencies and
      establishes no permission isolation of its own. Declared, granted and enforceable permissions are distinct, for
      external commands, the file system, credentials, the network and protected operations, and an untrusted
      configuration or extension never gains authority by declaring it.
    - The integration workflow with `documents.check` is an architectural and operational MVP. It stands for complete
      integration verification only once every applicable requirement is built.
  - **The product's identity:** MontaFlow, a development orchestration engine, is the preferred identity: the command
    `montaflow`, the configuration `montaflow.yaml`, the root namespace `AlonSoft.MontaFlow` and the repository
    MontaFlow.
    - The identity is consistent throughout the architecture, with no permanent compatibility name or alias.
    - The remaining practical naming conflicts are investigated, with the formal clearance appropriate before public
      distribution.
    - Naming and distribution decisions are kept apart from the engine's independent development.
  - **Priorities:** the distribution's measurements, the documents' verification, resource admission, the machine
    store, dependency management, and configuration and workflows go on wherever they're technically independent,
    and resource admission keeps a high priority.
    - The trust model and the identity never hold back independent work.
    - Ordinary development, integration, protected verification and release keep their distinct requirements, and
      release integrity's cost never enters every ordinary development operation.
    - No release or public distribution is authorized.
  - **Design for the vision, build for the need:** the architecture accommodates MontaFlow's complete long-term vision,
    and the implementation goes on through meaningful capabilities, each usable on its own.
    - Boundaries and contracts are established early, and an abstraction only where the architecture justifies it.
      Nothing of a future capability is built speculatively, and no temporary solution adds architectural debt.
    - Simple scenarios stay simple, and complexity grows with a project's needs. Extensibility never costs
      performance, correctness or maintainability.
    - The architecture evolves with experience, and an earlier decision is reconsidered where implementation,
      measurements or new requirements show a better approach.
    - **Choosing an MVP:** by its frequency of use, its effect on development time, the operational problems it
      solves, its value to several projects, its architectural dependencies, and the work and waiting it removes.
      The first priorities are fast local runs of single operations, the documents' verification, resource admission
      across concurrent projects, the affected set and incremental verification, reusing valid verification results,
      local integration and landing, configurable workflows with a project's customization, and preparing and
      verifying a candidate. Configuration's and workflow composition's foundations come early, since the others
      depend on their contracts, and the order changes where dependencies or measurements justify it.
    - **An MVP:** each substantial capability has one, identified by the problem it solves, its smallest useful
      scenario, the foundations it needs, the guarantees it keeps, how its effect is measured, and what later
      increments bring. It's production quality within its supported scope. Incomplete functionality is acceptable
      where it's identified, and compromised correctness, integrity or architecture isn't. A technically functional
      foundation is an implementation milestone, and an operational MVP also gives its users meaningful value.
      Defining or delivering an increment adds no administrative requirement.
    - **The long-term vision:** advanced workflow composition, reusable operations and workflow libraries, more hosts
      and execution environments, project policies and extensions, coordination across projects, visual workflow
      composition with drag-and-drop editing, execution visualization, historical analysis and performance
      optimization, and more automation and agent integrations. These inform the architecture and are no
      prerequisite of the first MVP.
    - **Complete scenarios are measured** beside each operation's benchmarks: correcting a small defect, building a
      small feature, changing documentation, integrating several related changes, working across several projects at
      once, and preparing and releasing a candidate, each with its execution, waiting, repeated work, approvals and
      administrative overhead. The infrastructure shows, as it evolves, that it improves development.
    - **The guiding principle:** MontaFlow makes managing any number of projects feel as close as possible to managing
      one, and its sophistication shows in what developers accomplish with minimal effort.
- **Why:** a design that knows its destination avoids architectural limits, rewrites and temporary solutions, and
  MVPs chosen by today's problems deliver value continuously. Requiring signatures can't behave consistently on every
  platform, so integrity rests on the dependency information and content verification. A release's own README can't
  vouch for that release, and a signature proves who signed, never that the signer was authorized. Configuration alone
  doesn't fix a plan's inputs, and a process boundary alone doesn't isolate permissions. MontaFlow is free on the
  package registries and code hosts that were searched, where Monta is an EV charging platform's command and mark.
- **Alternatives:**
  - one lock file holding every platform's runtime identifiers, which made each restore download every platform's
    packs;
  - NuGet's signature verification required on every platform, macOS included;
  - a fingerprint in the release's README as the first trust;
  - a step that's disabled satisfying every kind of dependency;
  - migrating a project's configuration through each intermediate engine release;
  - the names `dev-workflows` and `AlonSoft.DevWorkflows`, and Monta, with a compatibility alias for an old name.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md),
  [the configuration and workflows design](proposals/configuration-and-workflows-design.md) and
  [their implementation plan](proposals/workflow-engine-implementation-plan.md)
- **Supersedes:** in part:
  - [The workflow engine design is approved, with
    amendments](#the-workflow-engine-design-is-approved-with-amendments): the names `AlonSoft.DevWorkflows` and
    `dev-workflows`;
  - [The engine is built around configurable workflows, and each project configures what it
    needs](#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs): the entry
    point's name, `dev-workflows.yaml`.

## The engine is built around configurable workflows, and each project configures what it needs

*January 2, 2027 · Decided by the maintainer, on the session's proposal · Accepted · Superseded in part on January 2, 2027, by [The dependency design, the configuration design and the MontaFlow identity are approved, with amendments](#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments): the entry point's name, `dev-workflows.yaml`*

- **Decision:** [the workflow engine design](proposals/workflow-engine-design.md) is restructured around configurable
  workflows, the engine's central execution infrastructure. [The configuration and workflows
  design](proposals/configuration-and-workflows-design.md) sets out their model. The decision extends
  [the revision of the same day](#the-workflow-engine-designs-revision-for-200-is-approved-with-amendments) and
  [the `2.0.0` direction](#200-keeps-no-compatibility-with-1x-and-is-designed-as-one-whole-from-what-dev-workflows-has-learned),
  whose requirements hold where it doesn't supersede them.
  - **One architecture:** configuration, resolution, policy enforcement, execution planning, resource admission,
    execution and results form one pipeline.
    - The documents check, the affected set, integration, landing, release, publishing and deployment are operations
      and workflows built on it, with no execution mechanism of their own.
    - The engine is standalone, host-independent, agent-independent, configurable, extensible, deterministic,
      efficient and maintainable, and suits projects of every size.
  - **Configuration:** a constrained subset of YAML 1.2, read into a strongly typed model independent of its format.
    - One entry point, `dev-workflows.yaml` at the repository's root, references any further files explicitly. Each
      fact has one source, and the resolved configuration can be inspected whole.
    - A project writes YAML. Records, contracts, results and the engine's generated manifests are JSON, documents are
      Markdown, diagrams are Mermaid, and the machine's state is SQLite. A format an external tool or standard
      establishes stays as it is.
    - No secret is stored in committed configuration, and no diagnostic, plan, document or log discloses a resolved
      one.
    - The engine reads its current schema alone, and explicit migration tooling converts an earlier one.
  - **Workflows:** a workflow is a declarative definition of steps that use operations, with their dependencies,
    conditions, hooks, policies and resource requirements.
    - The order comes from the dependencies, never from the document's order.
    - The built-in workflows work with no configuration. A project adopts, extends, overrides, adds, removes, disables
      or replaces steps, or defines workflows of its own, written as differences from what it inherits.
    - The engine validates, plans and explains a workflow before it executes it, and renders Mermaid diagrams of
      definitions, plans and executions. A future visual designer edits the same model.
    - An extension declares its identity, contracts, configuration schema, capabilities, resources, permissions and
      failure behavior, and the engine checks its contract before executing it. An extension runs as a process where
      loading an assembly doesn't suit Native AOT.
  - **Policies and trust:** a candidate never establishes or weakens the authority it's evaluated under.
    - Each project names an explicit trusted source for its policies: a protected branch, a previously trusted
      release, or an independently trusted, authenticated source. The engine never falls back to another source, and
      each execution records the policy revision it used.
    - A policy change needs authorization under the previously trusted policy.
    - An approval establishes the approver's identity and authority independently of the candidate, through logical
      roles that a project maps to identities through its providers. It names the exact subject it approves.
    - The engine evaluates the policy, and revalidates authorization and integrity before each protected operation.
      The candidate never controls the enforcement, its credentials or its authorization context.
  - **Conditions:** applicability, required capabilities, resource availability, authorization and successful
    verification are kept apart.
    - Machine load never decides which mandatory verification runs.
    - A condition is deterministic against its declared inputs. One that waits on an earlier result stays unresolved
      in the plan until the result exists.
  - **Declared inputs:** operations declare their inputs by default. One dependency model serves the affected set,
    planning, result reuse, incremental execution, invalidation and the explanation of each.
    - Whether an operation is affected and whether its earlier result is still valid are separate questions.
    - Incomplete information widens the affected set, and an operation with unknown or uncontrolled external inputs
      never qualifies for reuse.
    - A result is reused only while its complete relevant inputs stay valid, and losing the record of it runs the
      verification again.
  - **Hooks:**
    - Execution hooks, `before` and `after`, are part of their operation's execution contract, and their failure
      fails it.
    - Outcome hooks, `onSuccess`, `onFailure`, `onCancel` and `finally`, respond to the outcome and never change it.
    - Inherited hooks nest. Whatever verification or a release requires is an execution requirement, never an
      outcome hook.
    - Git hooks and agent hooks integrate the engine with their environments, and every hook calls the same engine
      operations.
  - **YAML's implementation:** YamlDotNet, VYaml, SharpYaml and OneYaml are investigated before a custom parser is
    considered.
    - A library that accepts more than the subset is acceptable where the engine reliably rejects the rest before it
      interprets the configuration.
    - A custom parser needs a concrete advantage that justifies its maintenance.
    - The engine generates an editor-compatible JSON Schema from its model.
  - **Scope:** the engine owns workflow resolution, planning, local admission, execution and verification, and may
    delegate execution to configured hosts and runners. It provides no code host, distributed scheduler or general CI
    service. The complete model is designed now and built as workflows need it, starting with the built-in
    integration workflow.
  - **The first operation is `documents.check`:** one implementation, invoked directly and through workflows with the
    same contracts, policies, admission, diagnostics and results. The workflow MVP then uses it.
  - **Defaults and projects:** one coherent infrastructure with a complete set of defaults. Customization is a
    first-class capability that a project needn't justify.
    - Engine invariants, built-in defaults, project policies, project workflows and project extensions are kept
      apart.
    - A project's need is met in the narrowest place that fits: a configurable operation, a reusable operation, a
      customization, a project extension, or a general engine capability.
    - No project takes operations, dependencies, policies or configuration it doesn't need.
  - **Configuration's transition:** each area moves to its new configuration as it's replaced. Its old configuration,
    and the code that reads it, retire in the same transition, so a JSON file and a YAML file are never two sources of
    authority. Dev-Workflows' own transition is designed explicitly, so the release tooling that builds the first
    `2.x` release keeps what it needs until its replacement is ready.
  - **Names:** an operation's identifier is stable, lowercase and dotted, such as `documents.check`. It names the
    operation across the engine, the configuration, the command line, the MCP server and the documents.
  - **Bootstrap and self-hosting:** a new engine is built and released through an independently trusted toolchain
    established before it.
    - The `1.x` release infrastructure builds the first `2.x` release, and a trusted pinned engine each later one.
    - No release has to be understood by its predecessor. A reproducible build from source recovers without an
      unbroken chain of binaries.
    - Trust in the bootstrap, in a project's pin, in an artifact against that pin, in a new release's authenticity
      and in a change of pin are each established on their own.
    - An alpha's release is its tag with the artifacts it attaches, such as the program's binaries for each platform,
      and publishes nothing to a package registry.
  - **Development performance:** performance is a fundamental requirement.
    - An operation runs directly, and feedback is immediate.
    - A small defect is reproduced, fixed and verified without the integration or release workflow.
    - An increment adds no approval, review, roadmap entry, integration cycle or release on its own account.
    - The whole cycle is measured, its waits included.
  - **Records:** item 84 keeps the roadmap's Stage and Next step columns where they're useful, updated through the
    work items' records.
- **Why:** Dev-Workflows manages projects of different kinds and sizes, from a small library and a programming
  language to a website and a commercial application, and one fixed process serves them badly. The engine holds the
  deterministic work, the projects state their requirements, and developers and agents concentrate on development.
- **Alternatives:**
  - the engine as a set of commands with one fixed cycle for every project;
  - affected-set conditions named by hand in each workflow;
  - hooks whose every failure fails the operation;
  - a custom YAML parser chosen before the libraries are investigated;
  - a release policy read from the candidate;
  - each release required to be understood by its predecessor.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md),
  [the configuration and workflows design](proposals/configuration-and-workflows-design.md) and
  [their implementation plan](proposals/workflow-engine-implementation-plan.md)
- **Supersedes:** in part:
  - [Every project follows the same rules, patterns and
    cycle](#every-project-follows-the-same-rules-patterns-and-cycle): a need one project shows met for every project
    or none, and a project whose rule departs aligning;
  - [Dev-Workflows gives every project one default, and a setting needs a concrete
    reason](#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason): a setting only for a
    genuine difference in requirements, with its justification;
  - [The engine's assemblies form layers in one direction, and each kind of name has one
    form](#the-engines-assemblies-form-layers-in-one-direction-and-each-kind-of-name-has-one-form): the form of an
    operation's name;
  - [A version can be an alpha or a beta](#a-version-can-be-an-alpha-or-a-beta): an alpha's release as its tag alone.

## The workflow engine design's revision for `2.0.0` is approved, with amendments

*January 2, 2027 · Decided by the maintainer, on the session's proposal · Accepted · In force*

- **Decision:** [the workflow engine design](proposals/workflow-engine-design.md) and
  [its implementation plan](proposals/workflow-engine-implementation-plan.md) are revised against
  [the `2.0.0` direction](#200-keeps-no-compatibility-with-1x-and-is-designed-as-one-whole-from-what-dev-workflows-has-learned),
  as the session proposed, with these amendments:
  - **Independence from `1.x`:** each stage builds its area to the approved `2.0.0` requirements and replaces the
    `1.x` implementation outright, with no compatibility layer, permanent wrapper or legacy mode.
    - The `1.x` implementation is a source of experience and regression cases. A stage keeps its relevant test
      scenarios and guarantees.
    - The `1.x` implementation and its tests retire once the replacement gives the coverage required.
  - **Native AOT is the preferred distribution,** subject to measurements and to its dependencies' compatibility.
    - The measurements come first:
      - Native AOT on Windows, Linux and macOS;
      - SQLite's and the MCP SDK's compatibility;
      - benchmarks of representative commands and document processing;
      - the cold start, repeated runs, memory and the distribution's size.
    - An alpha's release attaches its platform binaries and publishes none to a package registry.
    - The install covers:
      - a clean machine;
      - trust established independently;
      - verifying downloaded and cached binaries;
      - concurrent and interrupted installs;
      - upgrades, downgrades and recovery;
      - identifying the platform and its supported runtime requirements;
      - building and verifying Dev-Workflows itself;
      - installing from an authorized mirror or a local distribution.
    - A project's pin identifies the exact release and the artifacts it accepts.
    - The install's integrity is established before any executable binary is distributed for consumption. The full
      release attestation may follow separately.
  - **The engine owns the rules, the templates and their rendering.**
    - A project's install needs no checkout of Dev-Workflows.
    - Each host's workflows stay minimal and are generated from the engine's definitions.
    - No release reference is duplicated, and no copy of a rule is kept by hand.
  - **Deterministic enforcement:** every deterministic operation moves into the engine wherever it fits. The
    instructions keep what needs judgment, context or an explicit decision.
    - Git hooks give immediate local feedback. Release integrity, authorization and protected branches are enforced
      independently of them.
    - Resources have four lifetimes: an execution's, a session's, a work's, and the project's permanent records. A
      process ending releases only the resources whose lifetime is its own.
    - An interrupted session leaves its recoverable work intact. Automatic cleanup never discards uncommitted
      changes, outstanding work or valuable development state.
  - **Records:** there's one active record schema.
    - Only explicit migration tooling converts a schema, apart from normal operation.
    - Historical information, permanent identities, project-local numbers and meaningful references are kept.
    - What the authoritative records determine reliably is derived.
    - Item 84 is taken into the records stage, and its branch retires once its pending work is accounted for.
    - Routine operational progress takes no commit of its own.
  - **Contracts:** each engine version implements its own contract, and a caller resolves and uses the project's
    pinned engine. An unsupported contract fails with an explanation of what to do.
  - **The machine store** is infrastructure versioned on its own.
    - Projects on different supported engine releases use it safely at once.
    - No temporary `1.x` operational state is migrated.
    - Removing the `1.x` installation accounts for existing pins, running processes, recoverable work and whatever
      can't be reconstructed.
  - **Project configuration:** one authoritative configuration under one versioned schema.
    - Conventions and derived information are preferred wherever they're reliable.
    - The configuration states a project's requirements, and the engine implements them.
    - Secrets stay outside the committed configuration.
  - **Priorities:**
    - The foundation, the distribution's measurements, the documents check and measured admission go on
      independently where they technically can.
    - Admission keeps a high priority, since the wait for the machine's capacity can dominate the whole cycle.
    - The trust model is designed beside the independent stages.
    - Running `--version` through a pinned install establishes the distribution. The first operational MVP also does
      useful work, such as the documents check or measured admission.
    - Work goes on in small increments, each verified on its own.
    - The earlier decisions are reviewed within their areas as each stage reaches them, never as a preliminary
      exercise that delays the work.
- **Why:** reviewed against the `2.0.0` direction, the design kept `1.x` in twelve places, through compatibility,
  earlier implementation choices or workarounds:
  - wrappers and results held equal to the PowerShell's;
  - an install built from the tag, with the .NET SDK on every machine and runner;
  - release checkouts and copied rules;
  - procedures that agents carry out by hand;
  - every earlier record schema read forever;
  - every contract version a caller asks for answered.

  On the maintainer's machine, a framework-dependent ReadyToRun build starts `--version` in a median of 120 to
  194 ms, over the 100 ms budget. The SDK also costs each CI job a download of 201 to 258 MB.
- **Alternatives:**
  - the design as approved on December 31, 2026;
  - a framework-dependent ReadyToRun install built from the release's tag;
  - for dependencies, the session's proposal, which
    [the maintainer turned down](#dependency-management-keeps-its-locked-restores-until-a-replacement-shows-equal-or-stronger-guarantees).
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md) and
  [its implementation plan](proposals/workflow-engine-implementation-plan.md)
- **Supersedes:** in part, [The workflow engine design is approved, with
  amendments](#the-workflow-engine-design-is-approved-with-amendments):
  - the install;
  - the stages' order;
  - the PowerShell retired in the last stage;
  - the coexistence with the PowerShell tooling;
  - item 84 revised before it lands.

## Dependency management keeps its locked restores until a replacement shows equal or stronger guarantees

*January 2, 2027 · Decided by the maintainer · Accepted · In force*

- **Decision:** the engine's dependency management is designed again as a whole. Its lock files and locked restores
  stay until a replacement has shown guarantees equal to theirs or stronger.
  - The design covers:
    - exact versions of direct dependencies;
    - transitive resolution;
    - each package's content integrity;
    - platform-specific dependencies;
    - the runtime, compiler and Native AOT packs;
    - the SDK's and the native toolchains' requirements;
    - reproducible restores on every supported platform, from a clean or a populated package cache;
    - detecting an unexpected dependency change;
    - each platform's package verification.
  - The lock files' format is open to replacement. The options include lock files for each platform, one dependency
    manifest, or another mechanism native to the platform that gives the guarantees without unnecessary restores or
    duplication.
  - No other project takes a new dependency policy until its design is approved.
- **Why:** exact versions, a mapped package source and required signatures don't on their own give every guarantee
  that locked, reproducible restores give.
- **Alternatives:** exact versions in one central file, one mapped package source and required signatures, in place
  of the lock files, as the session proposed.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md#dependencies)

## `2.0.0-alpha.1` opens before the engine's first change a consumer notices

*January 2, 2027 · Decided by the maintainer · Accepted · In force*

- **Decision:** `2.0.0-alpha.1` opens on the maintainer's word of January 2, 2027, before the architecture's revision
  and the install it reaches, so the work toward `2.0.0` is built under its version.
- **Why:** `2.0.0` keeps no compatibility with `1.x`, so the version the work is built under is settled before the
  architecture is revised.
- **Alternatives:** opening it with the engine's first change a consumer notices, as first decided.
- **Applies to:** [Versions](versions.md#stages)
- **Supersedes:** in part, [The engine lands after `1.0.0`'s candidate, and its first pre-releases are
  alphas](#the-engine-lands-after-100s-candidate-and-its-first-pre-releases-are-alphas): when `2.0.0-alpha.1` opens

## `2.0.0` keeps no compatibility with `1.x`, and is designed as one whole from what Dev-Workflows has learned

*January 2, 2027 · Decided by the maintainer · Accepted · In force*

- **Decision:** `2.0.0` establishes one coherent infrastructure, designed from the experience and measurements of
  running Dev-Workflows across its projects, rather than from the choices its first design made.
  - **No compatibility with `1.x`:** command names and parameters, configuration and record formats, directory
    structures, APIs and contracts, the installation and the workflows' structure can all change. `2.0.0` adds no
    compatibility layer, legacy mode, transitional API, alias or permanent wrapper for an earlier implementation.
  - **Migration:** every managed project migrates, through migration tooling where it's needed, keeping its valuable
    information, its history, its releases' integrity and the guarantees that stay relevant. A migrated project uses
    the new infrastructure alone. The `1.x` tooling goes on working on its own until its replacement is ready.
  - **Decisions reconsidered:** each decision, requirement and rule is weighed against what's known now. One
    survives on its merits, never because it was approved. A replacement for an approved decision states its
    consequences, for the maintainer's approval.
  - **No workarounds:** a problem is solved at its source, and a mechanism that conflicts with the architecture is
    itself reconsidered, in the engine, the installation, dependency management, verification, records, releases,
    agents and hosts.
  - **The installation and dependency management are designed whole:** platform-specific builds, reproducible
    resolution and locked restores, the SDK and runtime requirements, installation and upgrades, validated reuse of
    a build, cache invalidation, integrity, concurrent installations, recovery from an interrupted one, and
    uninstallation. Framework-dependent and self-contained deployment, ReadyToRun and Native AOT are weighed by the
    engine's actual requirements, and the lock files, the restore and the build's configuration are open to change.
  - **One authoritative implementation for each responsibility:** the command line, the MCP server, the automation,
    the host adapters and any later front end call the same engine operations. A rule the engine can enforce
    deterministically is the engine's, so an agent never carries out by hand a procedure the infrastructure can
    perform.
  - **Increments:** the infrastructure is delivered in functional MVPs and small increments, each verified on its
    own and each part of the intended architecture, with no temporary implementation already known to need
    replacing. A stage may span several releases.
  - **Guarantees:** correctness, security, determinism, reproducibility, test isolation, release integrity and
    maintainability hold, and how each is achieved is reconsidered wherever a better way exists.
- **Why:** Dev-Workflows now has far more context, practical experience and measurements than when its system was
  first designed, and keeping compatibility would carry that design's flaws into the engine.
- **Alternatives:** growing the engine beside the `1.x` tooling under its compatibility, with wrappers while the
  stages move, as [the workflow engine design](proposals/workflow-engine-design.md) was approved; and, for the
  install, a restore in two stages that fits a platform's build to the lock files as they are.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md) and
  [its implementation plan](proposals/workflow-engine-implementation-plan.md), which are reviewed against it and
  revised on the maintainer's approval.

## The engine builds with exactly the SDK it pins, and takes from `VERSION` only the version it reports

*December 31, 2026 · Decided by the session, on the independent review's findings · Accepted · In force*

- **Decision:** the engine's `global.json` pins the .NET SDK with `rollForward` set to `disable`, so every machine and
  runner builds it with that patch alone, and CI installs that patch exactly. The engine's build reads the
  repository's `VERSION` as its informational version, the version `dev-workflows --version` reports, and leaves each
  assembly's package version as the SDK's default.
- **Why:** the SDK fixes the version of the trimming tasks every assembly of the engine's sources takes, so a newer
  patch asks for a version the lock files don't record, and the locked restore fails. A package version taken from
  `VERSION` becomes each project reference's range in the lock files, so each version a project opens would move them.
- **Alternatives:** `rollForward` set to `latestPatch`, with the lock files taken again for each patch a machine has;
  and the package version taken from `VERSION`, with the lock files carried by each version's opening.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md#tests-and-the-build)

## The engine's assemblies form layers in one direction, and each kind of name has one form

*December 31, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · Superseded in part on January 2, 2027, by [The engine is built around configurable workflows, and each project configures what it needs](#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs): the form of an operation's name*

- **Decision:** the engine is built as [its design's architecture](proposals/workflow-engine-design.md#architecture)
  sets out:
  - its assemblies form layers that reference each other in one direction: `Contracts` references nothing, `Core`
    references `Contracts` alone and turns its model into contracts, each adapter and front end references `Core`
    alone, and the program only composes them;
  - the command line and the MCP server are front ends, each in an assembly of its own;
  - a record has three shapes, its file, its model and its contract, and each changes without the others;
  - `Core` keeps a folder for each concept, a type's name says its role, and each kind of name has one form:
    operations, commands, MCP tools, JSON fields and values, and files. An operation takes one name of each kind.
- **Why:** with `Core` and `Contracts` each referencing nothing, every front end would turn the engine's model into
  contracts on its own. A front end in an assembly of its own keeps its library, System.CommandLine or the MCP SDK, out
  of every other assembly, and reaches the engine only through `Core`'s operations. One shape for a record's file and
  its contract would make each migration of a project's records a breaking change for every caller. One form for each
  kind of name tells a reader what kind a name is, and gives one surface's name from another's.
- **Alternatives:** the design as approved, with `Core` and `Contracts` each referencing nothing, one program assembly
  holding the command line and the MCP server, and `Contracts` holding each record kind's schema; a shared layer
  beneath `Core`, which nothing needs yet; and the .NET Generic Host by default, which waits on a measurement of its
  start.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md#architecture)

## The engine's code is in `engine/`

*December 31, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** the engine's solution, its assemblies, their tests and its benchmarks are in the folder `engine/` at
  the repository's root, beside the PowerShell tooling's folders, as
  [the design's architecture](proposals/workflow-engine-design.md#tests-and-the-build) sets out.
- **Why:** the install builds the program from the release's tag, so one tag versions the rules, the PowerShell tooling
  and the program, and a project's pin names all three. One folder leaves the PowerShell tooling's layout as it is, and
  gives the check map one path for the engine.
- **Alternatives:** a repository of its own, with versions, tags and a pin in every project of its own, and a gate
  that checks two repositories against each other; and the engine's assemblies in `src/`, their tests beside the
  PowerShell tooling's in `tests/`.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md#tests-and-the-build)
- **Supersedes:** in part, [The repository's layout](#the-repositorys-layout): the folder `engine/`, which holds the
  engine with its own tests

## The workflow engine stands on its own, with no wider product in its design

*December 31, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** Dev-Workflows evolves into the workflow engine [its design](proposals/workflow-engine-design.md) sets
  out, as a product of its own. The design names no wider product that takes the engine, and nothing in it is shaped
  for one: its technology, contracts and front ends answer Dev-Workflows' own needs.
- **Why:** building toward another product's design would pull the engine toward that product's scope, while the
  engine already has to work on its own. Evolving Dev-Workflows directly is simpler, and keeps each choice justified
  by what Dev-Workflows needs.
- **Alternatives:** the engine built so a wider product can take it as its own workflow engine, as first approved; and
  Dev-Workflows evolved into that wider product.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md)
- **Supersedes:** in part, [The workflow engine design is approved, with
  amendments](#the-workflow-engine-design-is-approved-with-amendments): the wider product that consumes the engine,
  and the engine's integration with it

## `1.0.0` carries `1.0.0-rc.12`'s capabilities, and the engine follows under `2.0.0`

*December 31, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** `1.0.0`, Dev-Workflows' first stable release, carries `1.0.0-rc.12`'s capabilities unchanged. It's
  cut from `dev` while nothing on it since `1.0.0-rc.12` changes what a consumer uses, and its release starts on the
  maintainer's word of December 31, 2026. The workflow engine and item 84's revision land once its candidate is cut.
- **Why:** a stable release adds nothing beyond its release candidates, as [Stages](versions.md#stages) requires, and
  `dev` has held only records since `1.0.0-rc.12`, so `1.0.0` can be cut from it at once.
- **Alternatives:** a `release/1.0` branch from `1.0.0-rc.12`'s tag, which lets `dev` take the engine at once but adds
  a long-term line to keep; and a `1.0.0-rc.13` carrying item 84's revision, which holds the stable release for a
  change that breaks the roadmap's format.
- **Applies to:** [Versions](versions.md#stages)

## The engine lands after `1.0.0`'s candidate, and its first pre-releases are alphas

*December 31, 2026 · Decided by a session · Accepted · Superseded in part on January 2, 2027, by [`2.0.0-alpha.1` opens before the engine's first change a consumer notices](#200-alpha1-opens-before-the-engines-first-change-a-consumer-notices): when `2.0.0-alpha.1` opens*

- **Decision:** the workflow engine lands on `dev` once `1.0.0`'s candidate is cut, and is built on a branch of its
  own until then. Its first change a consumer can notice opens `2.0.0-alpha.1`, and its pre-releases become previews
  from the first release a project takes, as
  [the implementation plan](proposals/workflow-engine-implementation-plan.md) sets out.
- **Why:** a stable release adds nothing beyond its release candidates, as [Stages](versions.md#stages) requires, so
  `1.0.0` can carry only the current release candidate's capabilities, and engine code on `dev` before its candidate
  would ride in its tag. An alpha promises no migration, which fits a program only Dev-Workflows runs, and a preview
  gives a project that takes it a migration for each break.
- **Alternatives:** the engine landed on `dev` at once, with `1.0.0` cut from a `release/1.0` branch, which adds a
  long-term line to keep; and previews from the first change, which promise migrations no consumer needs yet.
- **Applies to:** [The workflow engine implementation plan](proposals/workflow-engine-implementation-plan.md)

## The workflow engine design is approved, with amendments

*December 31, 2026 · Decided by the maintainer, on the session's proposal · Accepted · Superseded in part on December 31, 2026, by [The workflow engine stands on its own, with no wider product in its design](#the-workflow-engine-stands-on-its-own-with-no-wider-product-in-its-design): the wider product that consumes the engine, and the engine's integration with it · Superseded in part on January 2, 2027, by [The workflow engine design's revision for `2.0.0` is approved, with amendments](#the-workflow-engine-designs-revision-for-200-is-approved-with-amendments): the install, the stages' order, the PowerShell retired in the last stage, the coexistence with the PowerShell tooling, and item 84 revised before it lands · Superseded in part on January 2, 2027, by [The dependency design, the configuration design and the MontaFlow identity are approved, with amendments](#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments): the names `AlonSoft.DevWorkflows` and `dev-workflows`*

- **Decision:** [the workflow engine design](proposals/workflow-engine-design.md) is approved: the tooling moves to
  one .NET program, `dev-workflows`, in stages, with its records kept as data, its documents rendered from them, and
  no host required. These amendments hold, and [its implementation plan](proposals/workflow-engine-implementation-plan.md)
  carries them:
  - **The release line:** `1.0.0` is prepared from the current release candidate's capabilities, under the ordinary
    release requirements and on the maintainer's authorization. The engine is developed under `2.0.0`, from its
    appropriate pre-release stage, and every project keeps working on its pinned release throughout the migration.
  - **The names:** `AlonSoft.DevWorkflows` for the assemblies and `dev-workflows` for the command. The wider product
    stays the one that consumes the engine, and the engine stays usable without it, without a particular agent or
    host, and without a running service.
  - **The install:** it builds the program from the release's tag with the pinned SDK at first. The install, a cold
    start, a repeated run and the cost added to a CI runner are measured, and a valid build output is reused across
    jobs rather than built again. A Native AOT distribution is a later decision.
  - **The records:** one JSON file for each record, and the Markdown documents generated from them.
    - Every record keeps an immutable machine identity. A work item and a request also keep a permanent number in
      the project, a readable slug, and a title that can change without changing its identity. Existing numbers and
      references stay valid.
    - A new number is assigned as the record's first landing is prepared, in the change that adds it, before the
      final verification. Two landings that allocate at once resolve deterministically, with no commit of their own,
      no central numbering service, and no reliance on git's conflicts alone.
    - A generated document is reproducible from the combined records after a merge or a rebase, with or without a
      merge driver.
  - **Progress:** live progress is kept apart from the permanent records.
    - Investigating, implementing, testing, reviewing, waiting for resources or for another session, and fixing a
      failed verification are the engine's operational state, and later the wider product's monitoring. Their changes
      take no commit, push or verification run.
    - The permanent records keep the milestones: work starting and ending, decisions, what needs approval, what
      blocks, deferrals and releases, each committed with the work that establishes it wherever possible.
    - Item 84 is revised to this before it lands.
  - **Admission:** measured admission is approved, and built beside the documents check, since waiting for the
    machine's room can dominate the whole cycle.
    - Its design covers concurrent reservations, recovery from abandoned reservations and crashed processes, the
      starvation of expensive checks, short interactive operations beside long jobs, measurements distorted by
      contention, child processes, containers and shared infrastructure, checks whose demand changes substantially,
      and checks never measured.
    - A small operation never routinely waits behind an unrelated large one where both can run safely.
    - Feedback latency and overall throughput are both measured.
  - **The machine store:** SQLite is the machine's operational store.
    - Compatibility between engine versions installed at once is designed before the shared database is built: older
      and newer engines running together, upgrades and downgrades, interrupted migrations, recovery from invalid or
      unavailable state, and coexistence with the PowerShell tooling.
    - No migration a newer engine makes stops another project's supported pinned release from working, and no
      project's upgrade forces another to upgrade.
  - **Hosts, runners and attestations:** host independence, the host interfaces, capability declarations and adapter
    contract tests are approved, and signed in-toto attestations as the direction.
    - The trust model is designed before the replacement for today's release verification is built. It covers
      establishing trust independently; signing keys' ownership, isolation, rotation and revocation; local
      verification kept apart from release authorization; the project's required runners, platforms and checks; the
      identities of the repository, the commit, the workflow, the configuration, the run's purpose and the artifacts;
      several attestations for one commit; preserving and synchronizing git notes; recovery where an attestation is
      unavailable; and verification against expectations established independently.
    - A candidate never establishes its own trust or reduces what its release must verify. A project may require
      independent CI verification, though the engine runs without a host.
    - Signing mechanisms are interchangeable providers, and a protected signing key is an acceptable first one once
      the trust model is approved.
    - Today's release verification stays until its replacement has shown equivalent guarantees.
  - **MCP:** the MCP server comes once the record commands exist. The command line, the MCP server and the wider
    product's integration call the same engine operations and enforce the same rules, and no front end implements a
    business or workflow rule of its own.
  - **Delivery:** the migration is staged, and each stage brings a usable capability and shows its benefit before the
    implementation it replaces retires.
    - The first five stages, in order: the foundation and the launcher, the documents check, measured admission, the
      records and their rendering, and the rule fragments. The rest follow the design's architecture.
    - The budgets are targets, validated by representative measurements, and behavior, correctness and coverage are
      kept.
    - The engine's own improvement is told apart from the whole development time's, and the time to feedback, the
      time to integration, the waits for resources and whole cycles go on being measured.
  - **What comes next:** the design and an implementation plan take these decisions. The design of signing and release
    verification never holds up the earlier stages, which don't depend on it.
- **Why:** the measurements show that text processing in PowerShell, each command's start and the wait for the
  machine's room dominate the tooling's time, and that the records cost more of a model's time than of the machine's.
  A compiled engine with records as data and measured admission fixes each at its cause, and one that needs no host
  stays sound as projects, machines and hosts are added.
- **Alternatives:** rewriting everything at once; speeding up the PowerShell; a binary PowerShell module; a daemon for
  the machine; a CI service, scheduler or code host of Dev-Workflows' own; a gate's result read from one host's runs;
  checks marked light or heavy by hand; Native AOT binaries on a host's releases as the only install; a record named by
  its number alone or by its slug alone; live progress committed to the repository; and SQLite for the repository's
  records.
- **Applies to:** [The workflow engine design](proposals/workflow-engine-design.md) and
  [its implementation plan](proposals/workflow-engine-implementation-plan.md)
- **Supersedes:** in part, [The tooling is written in PowerShell 7](#the-tooling-is-written-in-powershell-7): the
  tooling moves to the .NET workflow engine in stages, and the PowerShell stays until the last stage retires it

## Each project gives its name, and `Get-ProjectSession` finds its sessions by it

*December 30, 2026 · Decided by the maintainer, on the session's proposal · Accepted · In force*

- **Decision:** every project's root `dev-workflows.json` gives `name`, the name the project goes by, from
  `1.0.0-rc.12`, and the install command refuses that release or a later one in a project that gives none.
  `Get-ProjectSession` lists the machine's running sessions from Claude Code's session records, each with the project
  its main working tree names and its address. A session sends another project's session a message at the address it
  gives, and reads a sender's project through it. `1.0.0-rc.12` carries it with the cleanup rule.
- **Why:** a session's display name is one its user gave it or one Claude Code derived, so it can name another
  project, and messages sent by a display name reached the wrong project's session more than once. The session
  records hold each session's folder and address, so a project's name in its own file tells which project's session
  each address belongs to.
- **Alternatives:** the name optional, defaulting to the repository's name, which leaves two ways to name a project;
  the name alone, checked by hand against the records; `1.0.0-rc.12` released without it, and the name in
  `1.0.0-rc.13`.
- **Applies to:** [Messaging another project's session](agents.md#messaging-another-projects-session),
  [The project sessions design](proposals/project-sessions-design.md)

## `Get-ProjectSession` names only the projects its release reads, and finds an unnamed one by its folder

*December 30, 2026 · Decided by the session, on the review of the maintainer's design · Accepted · In force*

- **Decision:**
  - `Get-ProjectSession` lists the sessions of a project that follows a later release than its own without the
    project's name, as the work watchdog leaves such a project to that release's watchdogs.
  - `-Folder` finds the sessions of the project any folder is in, by its main working tree, whether the project gives
    a name or not. A session finds a project listed without a name by it, and reads such a sender's project by its
    folder.
  - A session runs `Get-ProjectSession` from the checkout the machine rules were installed from.
  - A record whose session ended, or that's gone by the time it's read, is passed over before its other fields are
    read. A running session's record that gives no folder or address stops the command, as one it can't read does.
- **Why:**
  - A later release's setting in one project's file would otherwise stop every listing on the machine, for every
    project.
  - Until each project takes `1.0.0-rc.12`, most give no name, and a session whose release predates the command
    couldn't follow the rule that's installed for every session.
  - The records are Claude Code's own format, which the work watchdog turned down reading. Here they're the only
    source of a session's address, so the command depends on them and stops where one changes, which shows at once,
    while an ended session's record can't misdirect a message.
- **Alternatives:**
  - reading only `name` from another project's file, which adds a second parser beside the one that refuses an
    unknown setting;
  - listing a project without its name wherever its file is refused, which hides a file that its own release refuses
    too;
  - matching the last part of a folder's path, which two clones share;
  - passing over a running session's record that lacks a field, which turns a change to the format into a list
    that's silently empty.
- **Applies to:** [The project sessions design](proposals/project-sessions-design.md)

## Dev-Workflows gives its own name once no earlier work watchdog reads its file

*December 30, 2026 · Decided by the session, on the review of the maintainer's design · Accepted · In force*

- **Decision:** Dev-Workflows' own `dev-workflows.json` gives a setting a release adds once no project on the machine
  follows an earlier release whose work watchdog reads the file, as the install's pin records show. For `name`, that's
  once every project that follows a release from `1.0.0-rc.7` to `1.0.0-rc.11` takes `1.0.0-rc.12` or a later one.
  Until then, its sessions are found by its folder.
- **Why:** each work watchdog from `1.0.0-rc.7` on reads the file of every project whose session runs one, and leaves
  only a project whose release record names a later release. Dev-Workflows follows its own working tree, so it has no
  such record, and the watchdogs of `1.0.0-rc.7` to `1.0.0-rc.11` refuse `name`, which each of their sessions would
  report as a stall.
- **Alternatives:**
  - giving it once the automation sync installs `1.0.0-rc.12`, which every earlier watchdog would report;
  - a release record in Dev-Workflows' own `.claude`, which no install wrote, and which every version it opens would
    have to move.
- **Applies to:** [The project sessions design](proposals/project-sessions-design.md#a-projects-name)

## `Invoke-GitCommand` reads the repository of the folder it's given

*December 30, 2026 · Decided by the session, on a review finding · Accepted · In force*

- **Decision:** `Invoke-GitCommand` unsets `GIT_DIR`, `GIT_WORK_TREE` and `GIT_COMMON_DIR` for its call, and sets
  each back after it, so git reads the repository its folder is in, whatever repository the caller's environment
  names.
- **Why:** a hook's or an alias's shell sets these variables for its own repository, and git then reads that
  repository whatever folder it's given. A command that reads another project's folder, as the work watchdog does,
  would read each folder as the caller's repository.
- **Alternatives:**
  - unsetting them only in the commands that read another project's folder, which leaves each later caller to
    remember it;
  - unsetting every variable `git rev-parse --local-env-vars` lists, which would drop the index a hook works on,
    `GIT_INDEX_FILE`, and the settings an outer git call passes down, `GIT_CONFIG_PARAMETERS`.

## `1.0.0-rc.12` carries the cleanup rule, and `1.0.0-rc.11`'s tag stays

*December 30, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** the rule that a project's sessions clean up what they created is released as `1.0.0-rc.12`, and
  `v1.0.0-rc.11` stays at `120cdf4`.
- **Why:** three projects were taking `1.0.0-rc.11` at `120cdf4`, one with its take pushed, and a moved tag would
  leave each take pinning a commit the tag no longer marks. A pushed tag is never moved, as
  [The tag](releases.md#the-tag) sets out.
- **Alternatives:** `1.0.0-rc.11` released again with the rule, its tag moved, so each take pins a commit the tag no
  longer marks; the rule held for the next release's batch, which leaves the machine rules without it until then.
- **Applies to:** [The tag](releases.md#the-tag)

## A project's sessions clean up what they created, and a pulled image stays until the maintainer decides

*December 30, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** a project's sessions own the containers, volumes and networks any of its sessions or agents created,
  and the images they built. Any of its sessions removes one on its own once no work needs it, as `Remove-Leftover`
  removes what earlier sessions left in the project's `.sandbox`. It removes each by name, where its name, its labels
  or the project's records show the project created it, and never while another running session of the project
  uses it.
  A pulled image is shared, and stays until the maintainer decides. Another project's resources are that project's
  sessions' to remove: a session asks that project's session about one, or the maintainer where that project has no
  session running, and Dev-Workflows' session clears no other project's resources.
- **Why:** the project whose sessions created a resource knows whether its work still needs it, as Forma's session
  knew its build volumes belong to working trees git still lists. A rule held to the session that created a resource
  leaves an ended session's to the maintainer, though the project's next session knows as much. Any project may use a
  pulled image, so no one project can tell that no work needs it.
- **Alternatives:** each session removing only what it created itself, an ended session's resources left to the
  maintainer; a pulled image removed by the project that pulled it once its own work no longer needs it.
- **Applies to:** [Leftovers](agents.md#leftovers), [Permissions](permissions.md#on-its-own),
  [The shared machine](../instructions/machine.md#the-shared-machine)
- **Supersedes:** [Each session cleans up what it made, and another project's resources are its own sessions'](#each-session-cleans-up-what-it-made-and-another-projects-resources-are-its-own-sessions)

## Each session cleans up what it made, and another project's resources are its own sessions'

*December 30, 2026 · Decided by the maintainer · Accepted · Superseded on December 30, 2026, by
[A project's sessions clean up what they created, and a pulled image stays until the maintainer decides](#a-projects-sessions-clean-up-what-they-created-and-a-pulled-image-stays-until-the-maintainer-decides)*

- **Decision:** each session removes the containers, volumes, images and networks it made once no work needs them,
  beside its `.sandbox` items, which the work registry and `Remove-Leftover` clean up. A resource another project made
  is that project's sessions' to remove: a session asks that project's session about it rather than removing it, and
  Dev-Workflows' session clears no other project's resources.
- **Why:** the session that made a resource knows whether work still needs it. Forma's build volumes belong to working
  trees git still lists, and its package cache serves every Linux run, which no session outside Forma could tell.
- **Alternatives:** Dev-Workflows' session clearing every project's Docker resources on each project's answer, as it
  asked two projects' sessions to answer on December 30, 2026.
- **Applies to:** [Leftovers](agents.md#leftovers), [The shared machine](../instructions/machine.md#the-shared-machine)

## Another part's script cases move into runspaces only where paired runs show the saving

*December 30, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** the Build part's cases run the gate, `Invoke-AffectedSet` and each part's list of cases in a runspace
  of their own, as step 8 built them, and every other part's script cases keep their own PowerShells. A part's cases
  move into runspaces only where paired runs show the saving.
- **Why:** each of those cases sets its own environment, working folder and exit code, which a runspace shares with
  its process. The 11 seconds of the gate the move would save at six shares at once is an estimate no paired run
  measured.
- **Alternatives:** every part's script cases in runspaces at once.
- **Applies to:** [Step 8 of the plan](proposals/local-integration-implementation-plan.md#8-dev-workflows-own-gate-is-measured-and-sped-up-where-its-slowest)
- **Supersedes:** [The gate's own cases run the gate in runspaces, and the other parts' cases keep their PowerShells](#the-gates-own-cases-run-the-gate-in-runspaces-and-the-other-parts-cases-keep-their-powershells)

## A record replaced while another process holds it open is moved again for a few seconds

*December 30, 2026 · Decided by Dev-Workflows' session, for item 80 · Accepted · In force*

- **Decision:** a pin record and the record of passes are written beside themselves and moved into place, and a move
  the system refuses is tried again for the work registry's 5 seconds. Where it's still refused, the record stays as
  it was, the written file is removed, and the failure names the record, and the written file too where it can't be
  removed.
- **Why:** Windows refuses to replace a file while any process holds it open, even one that shares it for deletion. A
  run reading the record of passes holds it so, and a fast gate on a loaded machine failed its install case where the
  pin record it had just written was still held.
- **Alternatives:** readers opening the record with another sharing mode, which a probe showed none helps; a rename
  with POSIX semantics through native code, which still fails against a handle that doesn't share deletion.
- **Applies to:** [Writing the registry](proposals/work-registry-design.md#writing-the-registry)

## The gate's own cases run the gate in runspaces, and the other parts' cases keep their PowerShells

*December 30, 2026 · Decided by Dev-Workflows' session, on the maintainer's decision that the tests' script cases run
in a runspace of their own · Accepted · Superseded on December 30, 2026, by
[Another part's script cases move into runspaces only where paired runs show the saving](#another-parts-script-cases-move-into-runspaces-only-where-paired-runs-show-the-saving)*

- **Decision:** the Build part's cases run the gate, `Invoke-AffectedSet` and each part's list of cases in a runspace
  of their own in the case's process, at the case's location. The runspace captures the console's output and error
  writers, `Out-Host` and every stream in the order written, as a PowerShell of its own writes them to its output, and
  the process's environment, current directory, console encodings and console writers are restored once it ends. A
  case that stops the gate or its process still starts a PowerShell for it. The other parts' cases keep their child
  PowerShells.
- **Why:** the Build part runs as one PowerShell, so its 34 runs of the gate, each importing the tooling afresh, ran
  one after another at the gate's end, and paired fast gates took about 18 seconds less with them in runspaces. The
  other parts' 45 or so child PowerShells divide across the parts' shares, about 70 seconds of the cases' work and
  about 11 of the gate's time at six shares at once, and each sets its own environment, working folder and exit code,
  which a runspace shares with its process. Each run of the gate leaves the type its job is made through loaded in
  the Build part's process, about 6 MB over its 34 runs, until its cases end.
- **Alternatives:** every script case in a runspace, which costs each case's environment and exit code handling for
  about 11 seconds; a runspace for the Build part's cases that stop the gate, whose process their case ends.
- **Applies to:** [Step 8 of the plan](proposals/local-integration-implementation-plan.md#8-dev-workflows-own-gate-is-measured-and-sped-up-where-its-slowest)

## The release actions read the changelog at the root, and take no changelog input

*December 30, 2026 · Decided by the maintainer, on the session's report during `1.0.0-rc.11`, and extended to
`actions/release-packages` by Dev-Workflows' session · Accepted · In force*

- **Decision:** `actions/release-check` and `actions/release-packages` take no `changelog` input. A project's changelog
  is the root's `CHANGELOG.md`, where the documents check reads it, and the release check, the release's notes and the
  candidate and release commands read it there. `1.0.0-rc.11` takes the break under
  [the standing decision](#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release).
- **Why:** the input let the release tooling read a changelog the documents check never reads, so a project could
  date and release an entry no check had passed. No project gives the input.
- **Alternatives:** keeping the input and refusing any path but `CHANGELOG.md`, which keeps a setting with one valid
  value; removing it from `actions/release-check` alone, which leaves the release's notes linking a changelog the
  release check doesn't read.
- **Applies to:** [Where each document lives](records.md#where-each-document-lives)

## A check's pass is recorded only where its tree didn't change while it ran

*December 30, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** `Invoke-AffectedSet` records a check's pass only where the commit and the working tree it ran on, as
  their index, status and changed files give them, are what they were when the set was worked out. Otherwise it stops
  at that check and names each file that changed. A project has its checks write only what git ignores.
- **Why:** a pass vouches for the inputs hashed before the check ran. A tree that changed under the check, through
  another landing in the same snapshot or through the check's own output, would record a pass for content nothing
  checked, and a file a check leaves that git doesn't ignore reaches every check's inputs.
- **Alternatives:** leaving untracked files out of the comparison, which lets a check's stray output widen the next
  change unseen; comparing the commit alone, which misses an edit to the working tree.
- **Applies to:** [The record of passes](proposals/affected-set-design.md#the-record-of-passes)

## One session builds a feature by default, and an agent takes only a part that repays it

*December 30, 2026 · Decided by the maintainer, in the local integration design's agents' work, and worded by Dev-Workflows' session · Accepted · In force*

- **Decision:**
  - one session builds a feature by default, and an agent takes a part of it only where the part is independent of
    the session's next step and large enough to repay its brief, its reading and its hand-back;
  - the session never waits idle on an agent while approved work remains, and takes up each hand-back when it comes;
  - a feature's parts are reviewed once, as a batch.
- **Why:** in the largest feature measured, the four agents that built parts of it cost at most about 38 minutes in
  briefs, reading and hand-backs against 307 minutes of their work, while its session waited idle 99 minutes on them,
  and a review of each of its 8 steps took 223 minutes of reviewers' work, as
  [the design's agents' work](proposals/local-integration-design.md#agents-work) sets out.
- **Alternatives:** an agent at once on each stage that builds on no other, as far as capacity carries, which leaves
  the session idle where its next step depends on a stage, and briefs an agent for a part too small to repay it.
- **Applies to:** [Resource efficiency](agents.md#resource-efficiency),
  [A feature built in stages](agents.md#a-feature-built-in-stages) and the orchestrating skill

## Every commit builds, and a change's tip passes its affected set before `dev` moves to it

*December 30, 2026 · Decided by the maintainer, in the local integration design's guarantees, and worded by Dev-Workflows' session · Accepted · In force*

- **Decision:**
  - every commit builds on its own: its session commits it once the inner loop has built and tested what it holds,
    and the landing builds each commit its rebase rewrote where the rebase changed what a build reads;
  - every change lands through integration, one session's change and several agents' batch alike: `Complete-Landing`
    runs the affected set of its tip on the machine, and moves `dev` once a pass covers every check the machine runs;
  - the fast gate runs in CI on an outside contributor's pull request, and no rule runs it on each commit before a
    push.
- **Why:** [the design's guarantees](proposals/local-integration-design.md#the-guarantees) keep what the fast gate on
  every commit guaranteed, every commit on `dev` checked, through each change's affected set before `dev` moves, which
  the landing command holds, and each commit's build. A gate on each commit of a change repeats what the inner loop
  and its tip's affected set establish, and no gate runs on a commit while a change goes on. The two entries that
  integrated an agents' batch in CI were recorded before the decision that replaced them could link back.
- **Alternatives:** the fast gate on each commit of a change a session lands alone, which repeats a whole gate for
  every commit of an increment.
- **Applies to:** [The gates](verification.md#the-gates), [Commits](commits.md#what-a-commit-holds) and the project
  rules' Verifying
- **Supersedes:** [Every commit passes the fast gate before it's pushed, except one that lands through an integration branch](#every-commit-passes-the-fast-gate-before-its-pushed-except-one-that-lands-through-an-integration-branch)
- **Supersedes:** [A batch's affected set runs beside its integration run, in `1.0.0-rc.9`](#a-batchs-affected-set-runs-beside-its-integration-run-in-100-rc9)
- **Supersedes:** [Several agents' work is integrated in CI, never on the machine](#several-agents-work-is-integrated-in-ci-never-on-the-machine)

## Every run that checks a commit runs every job, and `actions/schedule-plan` replaces `actions/reach`

*December 30, 2026 · Decided by the maintainer, in the local integration design, and in its details by Dev-Workflows' session · Accepted · In force*

- **Decision:**
  - every run that checks a commit runs every job, a candidate's among them, and no job is filtered by what its
    change reaches, as [the local integration design](proposals/local-integration-design.md#ci) sets out;
  - `actions/schedule-plan` replaces `actions/reach`: it decides only whether a scheduled run checks its commit, and
    records the commit a scheduled run checks;
  - a run of the workflow settles a commit on any event but a pull request, whose run checks a merge: where it passed
    or failed on it, or skipped it as a scheduled run, and two runs that ended without a verdict settle it too;
  - the landings' notes, `refs/notes/landings`, go, and with them the functions that read a change's reach;
  - the action keeps its record as the artifact `schedule-plan` and reads no `reach` artifact, so each project's first
    scheduled run after it takes the release checks its commit;
  - Dev-Workflows' own change lands on `dev` as the release's candidate is cut, and no earlier, since the released
    `main`'s nightly workflow runs `./actions/reach` from its checkout of `dev`.
- **Why:**
  - a filter leaves a job out on a path its patterns don't name, where the machine's check map would have widened;
  - a run that passed or failed on the commit, on any event, gave the verdict a scheduled run would give it again;
  - reading the old artifact would keep code for one run in each project;
  - removing `actions/reach` from `dev` before `main` takes the release would fail each nightly run until then.
- **Alternatives:** counting only scheduled runs as settling a commit, which checks again a commit its candidate's run
  passed on; reading the `reach` artifact too; keeping `actions/reach` on `dev` until the release after this one.
- **Applies to:** [Verification](verification.md#every-run-that-checks-a-commit-runs-every-job) and
  [the README's checks](../README.md#the-checks)
- **Supersedes:** [A candidate's gate runs only what its change reaches, for every project](#a-candidates-gate-runs-only-what-its-change-reaches-for-every-project)
- **Supersedes:** in part, [`1.0.0-rc.5` takes the session's recommendations on its six open questions](#100-rc5-takes-the-sessions-recommendations-on-its-six-open-questions):
  a candidate's reach after a rebased landing.

## Dev-Workflows' own candidates take no pre-tests, and an agent runs no checks of its own again after a rebase

*December 30, 2026 · Decided by Dev-Workflows' session, on the review of the records · Accepted · In force*

- **Decision:** two entries give way to the maintainer's decisions that replaced them, and the records say so:
  - Dev-Workflows' own candidates are released on its own gate, without its consumers' pre-tests, as
    [Dev-Workflows verifies its own changes, and a candidate is released on its own gate](#dev-workflows-verifies-its-own-changes-and-a-candidate-is-released-on-its-own-gate)
    decided. Another producer's candidate is still pre-tested by its consumers, as
    [Pre-testing a candidate](requesting.md#pre-testing-a-candidate) sets out.
  - An agent runs no affected set of its own, and nothing again after a rebase, since integration runs the combined
    result's affected set once, as
    [The local integration design and its plan are approved, with amendments](#the-local-integration-design-and-its-plan-are-approved-with-amendments)
    decided.
- **Why:** the review of the records found both entries in force against the decisions that replaced them, whose
  entries were recorded before they could link back.
- **Alternatives:** adding the links to the replacing entries, which were already on `dev`, where an entry doesn't
  change.
- **Applies to:** [The development cycle](development-cycle.md#5-pre-testing-it)
- **Supersedes:** in part, [A release asks its known consumers what they need before its candidate, and decides each request before it's released](#a-release-asks-its-known-consumers-what-they-need-before-its-candidate-and-decides-each-request-before-its-released):
  the pre-tests of Dev-Workflows' own candidates.
- **Supersedes:** [An agent runs its checks again where a rebase changed what they read, and passes its computed affected set](#an-agent-runs-its-checks-again-where-a-rebase-changed-what-they-read-and-passes-its-computed-affected-set)

## The local integration design and its plan are approved, with amendments

*December 30, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** [the local integration design](proposals/local-integration-design.md) and
  [its implementation plan](proposals/local-integration-implementation-plan.md) are approved, with these amendments,
  and are built without another approval round:
  - **An increment is verifiable on its own and can be integrated.** Several coherent increments may share one
    integration run, and an increment brings no affected-set run, landing, review, commit or approval of its own.
    Development goes on while integration runs wherever the next work doesn't depend on its outcome. The MVP delivers
    usable functionality, and later increments come in the same release or later ones.
  - **A build's evidence is kept apart from its output.** A build that passed on the required inputs is recorded, and
    a successful integration lands without rebuilding only to prove the build passed. Its output's availability for
    later checks is a separate question. The landing also reads the required independent review and manual
    verification, and reconsiders them where a later change invalidates their results.
  - **A check the machine can run stays in local integration** wherever the change reaches it, however expensive. No
    recorded project decision makes it CI-only, and any future exception changes the approved policy. A failure
    reproducible only in CI keeps the rules for diagnostics, investigation and local reproduction.
  - **A project's migration keeps its selection:** its affected-set selection, dependency analysis, module-level
    filtering and incremental builds. One check that runs everything is a starting point only for a project without
    reliable selection. A migration is verified to keep coverage, and timed against the existing implementation.
  - **The MVP is approved,** the performance work goes on apart from the release, and the release proceeds on the
    maintainer's authorization once the core changes, the migration support, the rules, the documents and their
    verification are done.
  - **A version opens in a commit of its own where the maintainer explicitly asks,** beside its advance with the
    first change that needs it, with no approval or commit added to ordinary development.
  - **The measurements are reconciled and measured again after adoption,** with the failures of unknown local
    detectability kept apart, and the time to a working implementation, a usable MVP, each increment, local
    verification and `dev` measured apart from the time to release. The corrections don't hold up implementation.
  - **Model effort is studied in comparable paired tasks before any default changes,** by total completion time,
    correctness, review findings, rework and verification failures. Shorter reasoning helps only where the whole
    cycle improves.
  - Release authorization, standing permissions and the Docker cleanup stay separate decisions.
- **Why:** the design makes ordinary development fast and continuous, and the amendments keep its guarantees exact
  where the design left them open.
- **Alternatives:** a landing that rebuilds to prove a build passed; a project decision that moves a runnable check to
  CI; a project's precise selection replaced by one check that runs everything; a release that waits for the
  performance work; and an approval or a commit added to ordinary development to open a version.
- **Applies to:** [The local integration design](proposals/local-integration-design.md) and
  [its implementation plan](proposals/local-integration-implementation-plan.md)

## Work is built in increments that take minutes

*December 30, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a development iteration takes minutes. An implementation expected to take hours has its scope
  reconsidered, and is divided into smaller increments, each verifiable on its own, before implementation begins:
  - **A feature** starts from its overall design and intended capabilities. Its MVP comes first: the smallest
    coherent, usable version, which introduces the essential functionality and is functional, maintainable and
    consistent with the intended design's architecture. The MVP is verified and integrated, and more functionality
    follows in increments, delivered in the same release, the next or across several, by priority and complexity.
  - **A fix** addresses the smallest coherent scope that resolves the underlying defect correctly. Where the defect
    needs substantial architectural change, the immediate correction is separated from later improvements wherever
    that's technically appropriate.
  - **Feedback takes seconds, and an ordinary fix and a feature's increment take minutes.** Substantial
    functionality is several small increments, each producing a verifiable result. Where work runs past its expected
    time, its cause is identified, its decomposition reconsidered, and the work goes on with the smallest meaningful
    next step. No time target compromises correctness, security, maintainability or test coverage.
  - **Decomposition simplifies development.** Defining an increment doesn't by itself require a release, a design
    approval, an independent review, a planning document or a complete verification cycle, and dividing a feature
    into increments adds no agents, reviews, approval requests, records, commits or verification runs on that
    account alone.
- **Why:** better and faster development, through feedback that comes sooner and changes small enough to verify and
  integrate on their own.
- **Alternatives:** an implementation of hours built and verified whole; and a decomposition that multiplies the
  agents, reviews, approvals, records, commits or verification runs a feature takes.
- **Applies to:** [The development cycle](development-cycle.md), through
  [the local integration design](proposals/local-integration-design.md#increments)

## Changes are verified locally through integration, and CI verifies the nightly run and each release

*December 30, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the development cycle's new direction and its eight rule changes are approved, with these
  clarifications:
  - **Development** uses targeted local builds, tests and manual checks suited to the change. **Integration**
    verifies the combined result locally, once for each coherent change or batch. Neither depends on remote CI, and
    the number of agents never changes what a change must verify. Development, integration and review go on
    concurrently wherever they can.
  - **Every commit stays buildable,** without a separate build of each intermediate commit where the verification
    already run establishes it.
  - **The affected set verifies the final combined state,** and reuses a pass whose complete inputs are unchanged. A
    rebase or a further fix recomputes it against the combined result. Where dependency information is incomplete or
    unreliable, it widens on its own. A check the machine can run stays in local integration, however expensive.
    Only a check the machine can't run is left to CI. The definition of a wide change is revisited.
  - **The nightly run verifies `dev` completely where it moved,** the checks the machine can't run included, and an
    unchanged `dev` gets no second identical run. A defect only CI can catch may reach `dev` and be found there. A
    nightly failure is reported, investigated and resolved, while unrelated work goes on.
  - **Each candidate revision runs the complete CI pipeline on its exact commit,** and collects every independent
    failure in one run where it can. A failure is reproduced and fixed locally and integrated into `dev`, and the
    updated candidate is verified again. The release approvals, consumer verification, release integrity and
    promotion requirements stay as they are, and the longer candidate run is accepted.
  - **A project's session takes a dependency's release on its own** where it needs that release and the rules allow
    it, never only because the release exists. A session goes on with other approved work while a decision waits,
    and gathers related questions, telling a decision that blocks implementation from one that can wait. Release
    authorization and design approval stay as they are. Standing permissions for actions outside the machine are
    considered apart, and this decision grants none.
  - **A coherent batch is reviewed once,** rather than after each component, unless later work depends on a design
    decision, a review was asked for, or going on would cause substantial avoidable rework. A review's depth follows
    the change's risk and complexity.
  - **Every project's verification performance is investigated,** with requests prepared, in this order: unneeded
    rebuilds and restores, tests run on valid existing builds, database and test environment start-up, infrastructure
    reused with tests kept isolated, independent steps run concurrently, fewer whole-solution operations, and the
    slowest remaining checks. Each improvement is measured in comparable runs before and after it. Parallel runs
    account for the machine's contention across projects, and correctness, determinism, isolation and coverage are
    kept.
  - **The revised cycle and verification designs come with an implementation plan,** covering the tooling, the rules,
    the skills, the templates, the workflows and the adopting projects, and are approved before anything is built.
- **Why:** across 945 changes, the change itself was short, and its time went to waiting: on remote CI during
  integration, on gates that repeated each other, and on decisions. CI's place is a release's independent
  verification, not ordinary development.
- **Alternatives:** keeping CI's integration run for changes the machine can't verify, which keeps remote CI in
  ordinary integration; and a candidate that runs only what its change reaches, which keeps it faster but leaves the
  release's commit verified in part.
- **Applies to:** [The development cycle](development-cycle.md) and [Verification](verification.md)

## The development cycle's time is investigated by stage before anything is cut

*December 30, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the time ordinary development takes is investigated in the development cycle itself: each change,
  from the moment its work begins until it reaches `dev`, and each release from its candidate to `main`. A simpler
  architecture is proposed from what that measures. The proposal names each rule it changes, the guarantee that rule
  gives, how the guarantee is kept and the improvement the measurements predict. Nothing is built until the
  maintainer approves its design. The design meets the maintainer's requirements:
  - a small change stays small through every stage, with feedback from incremental builds, targeted tests and the
    running application;
  - neither remote CI nor a local copy of the whole CI pipeline is part of a change's ordinary iteration;
  - several changes developed at once share their integration verification, and the number of agents never decides
    how much verification a change gets;
  - an integration branch adds no dependency on remote CI;
  - CI verifies a release independently, and is never how a fix is developed, debugged or confirmed. Scheduled runs
    may go on beside development without blocking it.
- **Why:** Dev-Workflows changed often because the process was being improved, so its release frequency is partly a
  consequence of the slowness rather than its cause. Freezing it might cut its upkeep, but it doesn't explain why an
  ordinary change takes hours or days.
- **Alternatives:** freezing Dev-Workflows and cutting its records, which a study of whole sessions' time
  recommended first.
- **Applies to:** [The development cycle](development-cycle.md)

## A version-only change to a shared build file reaches the checks whose paths name it

*December 29, 2026 · Decided by the maintainer, on [request 41](requests.md#41-a-change-to-a-shared-build-file-reaches-what-its-changed-lines-reach) · Accepted · In force*

- **Decision:** a change to `Directory.Build.props` or `Directory.Packages.props` that changes only versions reaches the
  checks whose `paths` name the file. A package version's change also stands for a change to each lock file that names
  a changed package, as [A version-only change](proposals/affected-set-design.md#a-version-only-change) sets out,
  whatever `noCheck` names. No setting marks the checks that read the version.
- **Why:** a check's `paths` already names what it reads, so a project names the file there for a check whose result
  the version can change, and a project that does nothing gets the default. A check a version-only change leaves out
  on `dev` still runs in CI's full gate on every candidate. A lock file names every package its project resolves,
  directly or not, so the lock files tell what a package's change reaches, and a project file without one widens the
  change to every check.
- **Alternatives:** a `readsVersion` setting on a check, which gives the same reach through a property of its own; the
  checks that pack, as the request asked, which the tooling can't tell from a check's definition; and the project
  files' package references in place of the lock files, which miss a package a project resolves through another; and
  `noCheck` applied to the lock files a package's change stands for, which would leave the change reaching nothing
  where `noCheck` names the lock files.
- **Applies to:** [A version-only change](proposals/affected-set-design.md#a-version-only-change)

## A change to a shared build file reaches what its changed lines reach, in `1.0.0-rc.10`

*December 29, 2026 · Decided by the maintainer, on [request 41](requests.md#41-a-change-to-a-shared-build-file-reaches-what-its-changed-lines-reach) · Accepted · In force*

- **Decision:** the check map places a change to a file `everyCheck` names by the lines it changes, where their reach
  is certain, from a design the maintainer approves before the first change that builds it. `1.0.0-rc.10` carries it
  in one release with request 42 and the rerun after the .NET runtime's bare stack overflow.
- **Why:** a version advance reached every check, so a product's fix waited on a 25-minute integration run. One
  release that carries all three spares each project a second take.
- **Alternatives:** `1.0.0-rc.10` at once with the rerun and request 42, and request 41 in `1.0.0-rc.11`, which would
  ship the smaller part sooner at the cost of a second release; and each project placing a version-only change
  itself, as the request's workaround does.
- **Applies to:** [The affected set design](proposals/affected-set-design.md) and `Get-AffectedSet`

## A consumer's pre-test runs its affected set of the take, in `1.0.0-rc.10`

*December 29, 2026 · Decided by the maintainer, on [request 42](requests.md#42-a-consumers-pre-test-runs-what-its-take-of-the-candidate-reaches) · Accepted · In force*

- **Decision:** a consumer that tests a packed candidate runs its affected set of the take, the checks its move to the
  candidate's versions reaches, computed the way it computes its own changes', and walks the screens the change
  touches, rather than its whole fast gate. `1.0.0-rc.10` carries it.
- **Why:** the take's affected set holds every check the candidate reaches, and `Invoke-PreTest` already runs it. In
  the request's case, the whole fast gate held a release about 75 minutes after its candidate's gate passed.
- **Alternatives:** the consumer's whole fast gate, as before, which runs checks the take can't reach.
- **Applies to:** [How a consumer tests a candidate](requesting.md#how-a-consumer-tests-a-candidate)

## A release's one dated record is its changelog's entry, and request 43 is turned down

*December 29, 2026 · Decided by the maintainer, on [request 43](requests.md#43-a-candidate-dates-every-file-that-carries-the-releases-date) · Accepted · In force*

- **Decision:** the candidate command dates the changelog's entry alone. A project whose other files show a release's
  date gives them the entry's date from its build, rather than holding the date in them, and request 43 is turned
  down.
- **Why:** a file that holds the release's date beside the changelog is a second record of it, kept in step by hand.
  The command would need each project's list of such files and a way to date each one's format, for one project's
  case, and the project that asked meets its need from its build.
- **Alternatives:** the candidate command dating each file a project names, as the request asked; and the command
  running a step of the project's own to date them, which would run the project's code from a release command.
- **Applies to:** [The candidate command](../README.md#the-candidate-command)

## A check that fails beside the .NET runtime's bare stack overflow runs once more

*December 28, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a check that fails beside the .NET runtime's bare `Stack overflow.` alone, every problem it found
  showing it, runs once more, and its second run decides. Dev-Workflows' gate runs each such share of its cases once
  more, writing both runs' output and naming the crash between them. It's the one exception to never retrying a check,
  and it goes once the crash is traced and its .NET fix is taken.
- **Why:** the crash comes from the runtime, on some of CI's Linux hosts, so no change to a project removes it, and a
  check that fails on it holds a release for nothing. The bare message, with no frames after it, tells it apart from
  an overflow in managed code, and a failure of another kind beside it fails at once.
- **Alternatives:** Dev-Workflows' Linux checks on ARM hosts, which have no AVX-512, at the cost of the x64 Linux hosts
  every project's CI runs on; a library loaded into PowerShell that enlarges the runtime's alternate stack, as the
  issue's reproduction does for each thread, which is fragile and hard to maintain; and the rerun on Linux alone,
  which the message makes needless, since it tells the crash apart from an overflow in managed code on every platform,
  and which would leave the rerun unchecked on Windows.
- **Applies to:** [The .NET runtime's bare stack overflow](verification.md#the-net-runtimes-bare-stack-overflow)
- **Supersedes:** in part, [The Linux checks' stack overflow is traced to its host before the code changes](#the-linux-checks-stack-overflow-is-traced-to-its-host-before-the-code-changes): the code left as it is.

## The Linux checks' stack overflow is traced to its host before the code changes

*December 28, 2026 · Decided by a session · Accepted · Superseded in part on December 28, 2026, by [A check that fails beside the .NET runtime's bare stack overflow runs once more](#a-check-that-fails-beside-the-net-runtimes-bare-stack-overflow-runs-once-more): the code left as it is*

- **Decision:** the stack overflows of nightly run 52271193082 leave the code as it is. The Linux job that crashed
  names its host's processor, whether it has AVX-512, the signal stack its kernel asks for and the kernel's version,
  and roadmap item 74 stays open until a crash is traced to its host.
- **Why:** four PowerShell processes crashed in that run, on code that passed the full gate twice the day before. Two
  of them never load the Dev-Workflows module, so the module's import isn't the cause. Each printed "Stack overflow."
  with no frames, which .NET prints for a fault in native code. Two open .NET runtime issues,
  [dotnet/runtime#138394](https://github.com/dotnet/runtime/issues/138394) and
  [dotnet/runtime#139803](https://github.com/dotnet/runtime/issues/139803), describe crashes from the alternate signal
  stack on AVX-512 hosts. No probe reproduced the crash, in 272 PowerShell starts in WSL, on a host without AVX-512.
- **Alternatives:** undoing `1.0.0-rc.8`'s change to how the module loads, which the evidence clears; and reporting
  the crash to the .NET runtime now, an outside post that waits for the maintainer and for a host the crash is traced
  to.
- **Applies to:** [the roadmap's item 74](roadmap.md#in-progress)

## A batch's affected set runs beside its integration run, in `1.0.0-rc.9`

*December 28, 2026 · Decided by the maintainer, on [request 40](requests.md#40-a-batchs-affected-set-runs-beside-its-integration-run) · Accepted · Superseded on December 30, 2026, by [Every commit builds, and a change's tip passes its affected set before `dev` moves to it](#every-commit-builds-and-a-changes-tip-passes-its-affected-set-before-dev-moves-to-it)*

- **Decision:** the orchestrator pushes the integration branch as it starts the combined result's affected set on the
  machine, and cancels the integration run as soon as the machine's run fails. `dev` moves only once the integration run
  passes on the branch's tip, and a failure the machine's run finds holds the landing. A landing doesn't wait for the
  machine's run to end, and a failure the machine's run finds once `dev` moved is fixed on `dev`. `1.0.0-rc.9` is opened
  to carry it.
- **Why:** where the affected set is close to the full gate, the machine's run and the integration run check the
  same things, and running them one after the other adds the machine's run to every batch's wait: about 40 minutes
  in the request's case. A failure the machine finds still cancels the CI run before it costs more than the
  machine's run takes.
- **Alternatives:** the machine's run before the push, as request 29 set, which spends no CI minutes on a batch the
  machine fails, at the cost of the wait; and a landing that waits for the machine's run to end, which adds the rest of
  that run to every batch whose integration run passes first.
- **Applies to:** [The integration run](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#the-integration-run) and [Landing several agents'
  work](agents.md#landing-several-agents-work)
- **Supersedes:** in part, [`1.0.0-rc.5` takes request 29 whole](#100-rc5-takes-request-29-whole): the
  orchestrator's affected set before CI.

## Dev-Workflows verifies its own changes, and a candidate is released on its own gate

*December 27, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** Dev-Workflows takes other projects' requests, and builds and verifies each one itself. No other
  project or its session pre-tests a Dev-Workflows candidate, and no release waits on one. The gate holds a test of
  each way a project uses Dev-Workflows, and a defect a project meets after a release becomes such a test in the fix
  that answers it, as [the project's instructions](../CLAUDE.md) set out.
- **Why:** a change Dev-Workflows makes is its own to prove, and waiting on other projects' sessions held each release
  for hours. Each defect the `1.0.0-rc.7` pre-tests found was a shape of project Dev-Workflows' own tests didn't
  model.
- **Alternatives:**
  - the same rule for every producer, whose gate can't model a consumer's own screens;
  - each known consumer pre-testing the candidate that changes what it uses, as before.

## The manifest runs the script that removes an earlier import's components as its first nested module

*December 27, 2026 · Decided by the session, on a consumer's finding · Accepted · In force*

- **Decision:** the tooling's manifest lists `Remove-LoadedComponent.ps1` first among its nested modules, rather than
  as a script it processes. A forced import still removes the modules an earlier import loaded from the modules folder
  before it loads its components, and `Import-Module -PassThru` returns the Dev-Workflows module alone.
- **Why:** a script the manifest processes becomes a module of its own, which the import returned beside
  Dev-Workflows from `1.0.0-rc.7`, so a caller that read its commands from the result broke. Listed as a nested
  module, the script runs in the manifest's own session state, and the import returns one module, as it did before.
- **Alternatives:**
  - a migration line telling each consumer to take the module named Dev-Workflows from the result, which every
    consumer that reads it would carry;
  - a module of its own as the first nested module, which a check that imports each module alone loads, removing the
    others it loaded.

## A candidate's checkout renders a project's release workflow at its `HEAD`

*December 27, 2026 · Decided by the session, on a consumer's pre-test · Accepted · In force*

- **Decision:** where the Dev-Workflows checkout a project install reads holds no tag of its release, as a
  candidate's checkout doesn't until its release, `Install-Instructions -Project` calls the release workflow's actions
  at the checkout's `HEAD`. It warns that a take installs from the release's tagged checkout, and refuses a checkout
  that isn't a repository of its own or holds no commit, as [the install command](../README.md#installing-them)
  sets out.
- **Why:** a consumer pre-tests an Action by pinning the candidate's commit, which the candidate's checkout holds.
  The refusal stopped the take the pre-test makes. A take from an untagged checkout is still held to the tag: the
  warning names it, and the project's release command refuses a pin at any commit but its release's tag.
- **Alternatives:**
  - a `-Commit` parameter or a switch that states a pre-test, an argument each pre-test would give, where the
    warning and the release command already hold a take to the tag;
  - the refusal, with each pre-test tagging a clone of the candidate by hand.

## The roadmap shows the open work by its state, and released work leaves it for the changelog, from `1.0.0-rc.7`

*December 27, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** every project's roadmap takes the maintainer's template, as [Records](records.md#the-roadmap) and
  [the readable records design](proposals/readable-records-design.md#the-roadmap) set out:
  - Progress comes first: the latest release, the version on `dev` and the current focus, then the work in
    progress, next and blocked. Needs a decision, On dev, Outstanding work, Work details, Proposed and Deferred
    follow, each more detailed than the one before.
  - Each item has one row, in the section that gives its state, with no status column. Its number is kept for good,
    priority orders each table, and Work details are optional, simple work fitting its row.
  - Related deferred work that shares its reason and its condition is one row. An empty section reads *None.*, and
    *Unknown.* is kept for what's genuinely unconfirmed.
  - Released work leaves the roadmap for its changelog entry, which keeps its number, its outcome and its model time.
    A rejected proposal leaves it too, the decision record keeping it.
  - Every project keeps the same structure, with no setting. It's a breaking change in `1.0.0-rc.7`, applied to every
    project at once.
- **Why:** someone opening the roadmap should understand at once where the project stands, what's being worked on,
  what's next and what's preventing progress, and read on only for more detail. A table of every item, done and open,
  with its state in a column, put the released work first, made the reader scan for each state, and grew with every
  release.
- **Alternatives:**
  - the progress table of `1.0.0-rc.5`, done and open work in one table with a status column;
  - a release history in the roadmap, which the changelog keeps.
- **Supersedes:** in part, [One roadmap holds where the project stands and what comes next, its status reaching `dev` as it changes](#one-roadmap-holds-where-the-project-stands-and-what-comes-next-its-status-reaching-dev-as-it-changes):
  the progress table of done and open work, and an explanation below it for each open item.
- **Supersedes:** in part, [The work goes faster: speed first, one review for each batch, and lighter records](#the-work-goes-faster-speed-first-one-review-for-each-batch-and-lighter-records):
  the roadmap's statuses, a deferred row's number left unused, and the advisory finding on an explanation over 100
  words.
- **Supersedes:** in part, [The converter adds each released version's missing total row](#the-converter-adds-each-released-versions-missing-total-row):
  where the total row goes, which is its release's Work table in the changelog, as `| | **Total** | | **<hours>** |`.

## A gate's shares end with the gate's process, and a share the gate stops runs none of its own cleanup

*December 27, 2026 · Decided by the session, on the review of the gate's shares · Accepted · In force*

- **Decision:** on Windows, each share of the gate runs on a console of its own, without a window, and in a job the
  gate's process holds, which the system stops with every process in it once the gate's process ends. A share still
  running when the gate is stopped has three seconds to end, and is then stopped with every process it started,
  running none of its own cleanup. The scratch its cases made stays in `.sandbox/tmp`, for the cleanup to remove.
- **Why:** one console's code page is every process's on it, so a share whose cases set one changed what a share
  beside it read, and a check failed for no bug. On a console of its own, a share gets neither the gate's
  interruption nor its window's close, so the job binds it to the gate's process however that ends. An interruption
  is rare, and what it leaves is what the cleanup removes.
- **Alternatives:**
  - one console for every share, with the cases leaving its code page alone, which the tooling's modules set too,
    around their native commands;
  - telling each share to stop through a file or an event it watches, so its cleanup runs, a mechanism of its own for
    a rare case;
  - a scratch folder for each share that the gate removes, which every test file would take from the gate.

## The roadmap's conversion reads each old row by the section its state gives, and leaves the rest to the session

*December 27, 2026 · Decided by the session building the roadmap's form · Accepted · In force*

- **Decision:** `Convert-RecordForm` moves a roadmap of the form before `1.0.0-rc.7` into the maintainer's form as
  [the record form design](proposals/record-form-design.md#the-roadmap-of-100-rc7) sets out, reading the old rows
  this way:
  - a row of *Unknown* status goes under Blocked, paused at *Unknown.*, until the maintainer settles it;
  - an Outstanding gap takes the next number as an item of Outstanding work, and one with a dependency goes under
    Blocked, paused at Outstanding, its dependency what unblocks it;
  - a row's Proposal moves to its item's Work details References, in a block made for it where the item has none,
    and an item on dev may have a block of References alone;
  - a row's estimate of model time goes, since the form keeps the measured time alone;
  - each item of Rejected proposals that links its decision goes, the decision keeping the rejection, and an item
    that links none stays for the session. The decision record's navigation line links the roadmap alone;
  - each cell the form adds, such as a Next step, stays empty for the session, and the check names it.
- **Why:** the maintainer's rules give each section the state it holds, and these readings follow from them without
  inferring anything the old records don't give. An item whose state no record settles waits on the maintainer,
  which is what Blocked shows.
- **Alternatives:**
  - an *Unknown* row under In progress, which would show work moving that may not be;
  - a status column kept for migrated rows, which the maintainer's rules turn down;
  - the estimate kept in a column of its own, which no project's measured time needs.

## Every proposal sits in `docs/proposals/`, and the records trace it, from `1.0.0-rc.7`

*December 27, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the documentation structure keeps every proposal, design and implementation plan in
  `docs/proposals/`, whatever its approval or its implementation, and a rejected proposal worth keeping in
  `docs/proposals/rejected/`, as [the documentation structure design](proposals/documentation-structure-design.md)
  sets out. `docs/accepted/` and `docs/rejected/` leave the structure, and a proposal of several files keeps its own
  folder.
  - A proposal says what's proposed, its design, its requirements and its constraints. The decision record says
    whether it was approved or rejected, when, by whom and why, the roadmap its implementation and the versions it
    goes in, and the changelog what each release delivered. No status record, index or setting is added.
  - An approved proposal stays where it was proposed, and starting, finishing, deferring or releasing its work moves
    nothing. A change to it that needs approval keeps the approved version authoritative until it's approved.
  - Every approval or rejection links its proposal where it's kept, and every item links its proposal for good: the
    roadmap while its work is open, and its release's changelog entry once it's released, a proposal built across
    several releases from each. The documents check enforces these relationships wherever it can establish them
    reliably.
  - It's a breaking change in `1.0.0-rc.7`, and every project Dev-Workflows manages migrates at once, Dev-Workflows
    included. A historical relationship the records don't settle goes to the maintainer, never inferred.
- **Why:** a proposal's place stood in for its approval, so approving it moved it and broke every link to it, and its
  place said nothing of what was built or released. The records already hold each, and one place for every proposal
  keeps its links stable.
- **Alternatives:** keeping `docs/accepted/` and `docs/rejected/`, the structure of `1.0.0-rc.4`.
- **Supersedes:** in part, [The documentation structure is proposed now and built in `1.1.0` with the documentation standards](#the-documentation-structure-is-proposed-now-and-built-in-110-with-the-documentation-standards):
  `docs/accepted/` and `docs/rejected/` for a document's approval.
- **Supersedes:** in part, [The development cycle's and package versions' designs are accepted](#the-development-cycles-and-package-versions-designs-are-accepted):
  where each goes once accepted, which is where it is.

## Each proposal is traced from its decision, its item and its release, and an amendment is a document of its own

*December 27, 2026 · Decided by the session building the proposals' structure · Accepted · In force*

- **Decision:** in the documentation structure's traceability, as
  [the documentation structure design](proposals/documentation-structure-design.md#traceability) sets out:
  - an item whose work a proposal sets out links it from its Work details' References while it's on the roadmap, and
    its row in its release's changelog Work table links it in a Proposal column once it's released, empty where no
    proposal set out the work, and *Unknown* where a migration's records don't settle it, its question under Needs a
    decision;
  - an item links each proposal its decision approved and each one the changelog's item for its work links, so
    Dev-Workflows' released items link the designs their decisions and changelog items name. An item the records
    don't settle reads *Unknown*, its question under Needs a decision: the items of the development cycle design,
    which no changelog item links, and the item whose changelog section, rather than its item, links the readable
    records design;
  - the roadmap or a changelog's Work table links every proposal outside `docs/proposals/rejected/` from the moment
    it's written, so every proposal is traceable throughout its lifecycle;
  - the documents check names as unrecorded a rejected proposal no decision links, a proposal of an item at the stage
    Implementing or Verifying, on dev or released that no decision links, and a proposal outside
    `docs/proposals/rejected/` neither the roadmap nor a changelog's Work table links, a link into a proposal's own
    folder counting for the folder;
  - a change to an approved proposal that needs approval is proposed as `<subject>-<change>-proposal.md`, removed once
    the approved document takes the change;
  - `Convert-RecordForm` moves each proposal of the two retired folders whole, a file or its own folder, rewriting
    every link to it and to a path within its folder. A proposal whose new path holds a file or a folder already, or
    that another moves to or into, stays with every file for the session, so it never overwrites or splits one, and
    each link to or mention of a retired folder is on the worklist.
- **Why:** an item's Work details and its release's Work table are where its proposal is read while the work is open
  and once it's released. A decision's link, the roadmap's and the changelog's can be read reliably, and whether an
  item's work matches a proposal can't, so the check holds the links alone. An amendment can no longer share the
  approved document's filename, since both sit in `docs/proposals/`.
- **Alternatives:**
  - a Proposal column in the roadmap's progress table, which the maintainer's roadmap of `1.0.0-rc.7` has no place
    for;
  - the proposals listed under the open items' explanations alone, where a released item has none;
  - a check of the proposals a decision links alone, which leaves a proposal no decision has reached untraced;
  - the converter merging or renaming a file whose new path is taken.

## A remote branch goes in an atomic push that leases `dev`, and a branch with no reflog stays

*December 27, 2026 · Decided by the session building the branches' retention · Accepted · In force*

- **Decision:** in the branches' retention, as
  [the cleanup design](proposals/cleanup-design.md#a-branchs-retention) sets out:
  - a remote branch goes in one atomic push, its leases naming the branch's tip and the remote's `dev` it was judged
    on, which the push leaves as it stands, so a `dev` that moved on the remote keeps every branch that run;
  - a branch with no reflog stays, since when it last moved can't be read, and one whose reflog's entries expired
    falls back to its tip's commit time;
  - the open pull requests are read again in full before each removal.
- **Why:** the run's tracking reference of `dev` dates from its fetch, so only the push itself can show the remote's
  `dev` unchanged, and an atomic push does it with no call of its own. A branch's commit time is earlier than its last
  move, so it can't stand for a move no reflog recorded. A project with under a hundred open pull requests reads them
  in one call.
- **Alternatives:**
  - `git ls-remote` before each push, a call to each branch that leaves a gap before the push;
  - the tip's commit time for a branch with no reflog;
  - two calls to each branch for the pull requests that head it or take it as their base.

## A merged local branch goes after 24 hours, and a merged remote branch after 21 days

*December 27, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** `Remove-Leftover` removes a merged branch on a retention of its own, in `1.0.0-rc.7`, as
  [the cleanup design](proposals/cleanup-design.md#a-branchs-retention) sets out:
  - a local branch 24 hours after it merged, and a remote branch 21 days after, each judged on its own;
  - the retention starts when the branch's tip becomes fully merged into the remote's `dev`, as the reflog of the
    remote's `dev` shows it, and where that can't be established, at the first recorded observation of the merged
    state. A move starts it again;
  - every commit on the branch is reachable from `dev`, so a branch whose commits reached `dev` only as equivalent
    patches stays;
  - a local branch checked out in any worktree, and a remote branch an open pull request has as its head or its base,
    never go;
  - the run reads a branch's eligibility again just before it removes it, and removes nothing that changed since, or
    whose eligibility it can't read again. The remote's protection rules still decide every push;
  - the same rule holds in every project, with no setting.
- **Why:** agents make branches faster than a seven-day window clears them. One project keeps 25 merged local branches
  made within four days, and another, whose cleanup never removed anything, 125. A merged branch holds nothing `dev`
  lacks, so a day guards the work still using it, such as a new integration branch, and nothing more. A remote branch
  is shared with every clone and with pull requests, so it stays three weeks.
- **Alternatives:**
  - the shared seven-day window, counted from a branch's last move;
  - the same day's retention for local and remote branches;
  - counting a branch whose commits reached `dev` as equivalent patches as merged, as the cleanup did.
- **Supersedes:** in part, [`1.0.0-rc.4`'s four designs are approved, with the session's recommendations](#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations): the window for branches.

## The converter names old record paths in the run that moves the records, and never rewrites a link's text

*December 26, 2026 · Decided by a session · Accepted · In force*

- **Decision:**
  - `Convert-RecordForm` lists each mention of `DECISIONS.md` or `REQUESTS.md`, and each link into the repository
    that keeps one at a tag or a commit, in the run that moves the records, and in no later run.
  - It rewrites a link's target to a moved record, and never the link's text, even where the text is the old path.
    The note names that text, and the project's session sets it.
- **Why:** after the move, a mention of an old path may be history, such as a superseded rule's own text, so a list
  made on every run would never empty. A link's text is words the session chose: `DECISIONS.md` could become
  `docs/decisions.md`, `decisions.md` or a title, and no rule says which.
- **Alternatives:**
  - listing the mentions on every run, which one project's pre-test proposed, since a tree converted by an earlier
    copy never gets the list. Its session has the list from a run on its unmoved tree;
  - writing the new path into a link's text where the text is the old path, which takes a choice only the session
    can make.

## An unknown supersession date and an unknown reason are written in fixed words

*December 26, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - An entry superseded on a date no record gives reads `Superseded, its date not recorded, by <link>`, or
    `Superseded in part, its date not recorded, by <link>: <the part>`.
  - An entry whose reason no record gives reads `- **Why:** Not recorded.`
  - The check accepts both, and [Records](records.md#what-outlives-a-session), the decision template and the record
    form design state them.
  - Each project's session writes them only where its records establish nothing, and Dev-Workflows' converter never
    writes them.
- **Why:** a record carried over from an older form can lack a supersession's date or a decision's reason. A fixed
  wording lets every project's record say so the same way and pass the check, without a guessed date or reason.
- **Alternatives:**
  - leaving such an entry on the worklist until its session finds the fact, which never ends where no record holds it;
  - letting each project choose its own wording, which breaks the one standard every project's records keep.

## Dev-Workflows' changelog keeps the leads a comma ended where they end at the change's subject

*December 26, 2026 · Decided by a session, on [A request's Asked by and a changelog item's comma convert no more](#a-requests-asked-by-and-a-changelog-items-comma-convert-no-more) · Accepted · In force*

- **Decision:** of the 88 bold leads the comma row gave Dev-Workflows' changelog, the 81 that end at the change's
  subject stay. The seven that cut a list, a pair or the subject's alternative end where the change's subject or its
  first clause does, every word kept.
- **Why:** the narrowed row leaves a lead to the session where no rule guarantees it, and Dev-Workflows' session read
  each. A lead such as **A registry lookup,** names the change's subject; one such as **The integration run builds,**
  cuts "builds, tests and checks" in two.
- **Alternatives:** removing all 88 and writing each lead again, which changes 81 leads that already read as the
  record means.

## A status line's date is the decision's, or its recording's where the decision's own date is unknown

*December 26, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - `<date>` means the decision was taken on that date. `Recorded on <date>` means it was recorded on that date, and
    its own date is unknown. Both forms are canonical in every project.
  - The date and the decision-maker are independent, so either form of the date goes with `Decided by <who>` or
    `Decision-maker not recorded`.
  - The decision template, [Records](records.md#what-outlives-a-session), the record form design, the converter, the
    check and their tests state and keep the distinction. The converter keeps `Recorded on`.
  - Nothing treats a recording date as a decision date, or infers a supersession's effective date from one.
  - It applies to every project alike, with no exception, setting or switch.
- **Why:** an entry carried over from a table that kept no decision date gives only the day it was recorded. Dropping
  `Recorded on` made more than a thousand such entries in one project's record read as decided on that day, and
  nothing told the two kinds apart.
- **Alternatives:**
  - dropping `Recorded on`, as the converter first did, which loses that the decision's date is unknown;
  - a separate marker beside the date, `Decision date not recorded`, which says the same at greater length.
- **Supersedes:** in part, [Dev-Workflows owns the records' mechanical conversion, and converts only what a rule guarantees](#dev-workflows-owns-the-records-mechanical-conversion-and-converts-only-what-a-rule-guarantees):
  that dropping `Recorded on` keeps the entry's date.

## The converter adds each released version's missing total row

*December 26, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 27, 2026, by [The roadmap shows the open work by its state, and released work leaves it for the changelog, from `1.0.0-rc.7`](#the-roadmap-shows-the-open-work-by-its-state-and-released-work-leaves-it-for-the-changelog-from-100-rc7): where the total row goes*

- **Decision:** where a released version's rows in the roadmap's progress table end without its total row, the
  converter adds it, `| **<release>** | | | **<hours>** | |`, the sum of the rows' measured model times. A release with
  a row that gives no measured time stays for the session, on the worklist.
- **Why:** every roadmap keeps one form, and no session adds the rows by hand. A release given as one row, which
  [Records](records.md#the-roadmap) allows for work done before a project adopts the table, gets its total row too.
- **Alternatives:**
  - a release's single row standing as its own total, which leaves roadmaps two forms;
  - each session adding the missing rows by hand, 37 in one project's roadmap alone.

## A request's Asked by and a changelog item's comma convert no more

*December 26, 2026 · Decided by a session, on [the maintainer's conversion policy](#dev-workflows-owns-the-records-mechanical-conversion-and-converts-only-what-a-rule-guarantees) and one project's pre-test · Accepted · In force*

- **Decision:** two rows of the record form design convert less:
  - a request's Asked by stays its own field, written in the template's form, and the worklist names it as a field
    the template has no place for. Producer's record still becomes Related record.
  - a changelog item's bold lead ends at a colon or a full stop before a space or the line's end, never at a comma.
    An item with neither within twelve words stays for the session.
- **Why:** a pre-test showed each row changing what a record says while keeping its words:
  - Asked by names who asked, where Related record names a record on the other side, so `Asked by: a second host`
    became a record that isn't one.
  - A comma can separate a list's items as well as end a lead, so "**The markup a paste,** a drop from outside the
    canvas or Paste from Word brings…" cut a list in two. In every project's changelog, no cut at a colon or a full
    stop lands after an abbreviation.
- **Alternatives:** keeping both rows, which the words-kept check can't catch, since only the label or the emphasis
  changes.

## Dev-Workflows' own decisions keep the outcome and the dates their conversion gave them

*December 26, 2026 · Decided by a session, on [the maintainer's conversion policy](#dev-workflows-owns-the-records-mechanical-conversion-and-converts-only-what-a-rule-guarantees) · Accepted · In force*

- **Decision:** the 265 entries the conversion gave Accepted keep it, and the 15 supersessions it dated keep their
  dates. The policy leaves both to the project's session, and Dev-Workflows' session settled them from the record.
- **Why:**
  - Rejected is for a decision that declined a proposal, and a declined proposal leaves the planned work for the
    roadmap's Rejected proposals. That section has always read None, and `docs/rejected/` has never held a file.
    Each entry's heading states a decision that holds. A review's point an entry keeps is an alternative the entry
    declined, which stays in the decision's own entry, as [Records](records.md#the-roadmap) sets out.
  - Each of the 15 dates is its replacement's date, which is the date its decision was taken, since no entry has
    ever been dated Recorded on.
- **Alternatives:** leaving the outcomes and dates out until each entry is read again, which leaves the record
  failing its own check with nothing more to learn.

## Dev-Workflows' rules on requesting move to `docs/requesting.md`

*December 26, 2026 · Decided by a session, on [the maintainer's decision on the records' paths](#the-decision-record-and-the-record-of-requests-live-in-docs-from-100-rc7) · Accepted · In force*

- **Decision:** Dev-Workflows' rules on asking another project for a change, answering one and taking a release move
  from `docs/requests.md` to `docs/requesting.md`, named as the `dev-workflows-requesting` skill is, so
  `docs/requests.md` holds Dev-Workflows' record of requests as every project's does. Every link to the rules in the
  repository moves in the same change, and a link at an earlier release's tag keeps resolving.
- **Why:** the maintainer's decision puts every project's record of requests at `docs/requests.md`, where
  Dev-Workflows kept these rules.
- **Alternatives:**
  - another path for Dev-Workflows' record of requests alone, which would make it the one project whose records sit
    elsewhere;
  - another path for every project's record of requests, which changes the maintainer's decision.

## The decision record and the record of requests live in `docs/`, from `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - Every project keeps its decision record at `docs/decisions.md` and its record of requests at `docs/requests.md`,
    beside `docs/roadmap.md`, from `1.0.0-rc.7`. `README.md` and `CHANGELOG.md` stay at the repository's root.
  - Each project moves them in its take of `1.0.0-rc.7`, with the record form: `Convert-RecordForm` moves the two files
    and rewrites every link to them in the repository, as
    [the record form design](proposals/record-form-design.md#the-conversion-command) sets out. Nothing stays at
    the old paths, and the documents check fails a decision record or a record of requests at the root.
  - Dev-Workflows moves its own first, in `1.0.0-rc.7`.
- **Why:** a project's process records sit with its other documents, named in lowercase as they are. The files that
  GitHub, the package registries and the release tooling read at the root stay there.
- **Alternatives:**
  - every record but the README in `docs/`, the changelog included;
  - the move in the release after `1.0.0-rc.7`, a second migration for every project;
  - a pointer file left at each old path.
- **Supersedes:** in part, [Every project's records take the form their templates give, in `1.0.0-rc.7`](#every-projects-records-take-the-form-their-templates-give-in-100-rc7):
  that the decision record and the record of requests are root records.

## Dev-Workflows owns the records' mechanical conversion, and converts only what a rule guarantees

*December 26, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [A status line's date is the decision's, or its recording's where the decision's own date is unknown](#a-status-lines-date-is-the-decisions-or-its-recordings-where-the-decisions-own-date-is-unknown): that dropping `Recorded on` keeps the entry's date*

- **Decision:**
  - The conversion rows found in building `Convert-RecordForm` are approved, each converting only what an existing
    rule guarantees keeps the record's meaning and factual content. What no rule guarantees stays for the project's
    session, as [the record form design](proposals/record-form-design.md#the-conversion-command) sets out:
    - dropping `Recorded on` keeps the entry's date, which the status line gives under the rules before
      `1.0.0-rc.7` and after;
    - an outcome where the record gives none, the date of an undated supersession, and the roadmap's Latest release
      and On dev have no such rule, and stay for the session.
  - A status line whose record shows no one who took the decision gives `Decision-maker not recorded`, as
    [What outlives a session](records.md#what-outlives-a-session) and the decision template state.
  - Dev-Workflows adds a conversion row on its own where the transformation:
    - normalizes layout, formatting, labels or field order;
    - preserves all substantive content and historical meaning;
    - introduces no assumption, interpretation or inferred fact;
    - is deterministic and idempotent;
    - has automated regression coverage and an independent review.
  - Another historical form of a concept already approved needs no approval. A change to a target template, the
    record semantics or the conversion policy needs the maintainer's.
  - Dev-Workflows owns the mechanical conversion across every project and keeps improving it. Each project's session
    decides what needs knowledge or interpretation of its historical records.
- **Why:** a conversion keeps a record's meaning only where a rule makes the new form say what the old one said. A
  form whose meaning no rule fixes needs the knowledge of the project whose history it is.
- **Alternatives:**
  - each new row taken to the maintainer;
  - each row a session finds added without a rule's guarantee, as the command's build first did;
  - the wording `Decided by an unrecorded decision-maker`.

## The record form design's earlier rows add no outcome either

*December 26, 2026 · Decided by a session, on [the maintainer's conversion policy](#dev-workflows-owns-the-records-mechanical-conversion-and-converts-only-what-a-rule-guarantees) · Accepted · In force*

- **Decision:** the design's row that gave a decision's `*<date>, by <who> · <force>*` the outcome Accepted converts
  the rest of the line and leaves the outcome for the project's session, as the policy leaves the rows found later.
  A line that approves a proposal, `*<date>, by <who>, approving <link> · <force>*`, still takes Accepted.
- **Why:** before `1.0.0-rc.7`, a status line gave no outcome, and a rejected proposal was recorded as a decision too,
  so no rule makes an entry without an outcome an accepted one.
- **Alternatives:** the row as the design first gave it.

## `Convert-RecordForm` stays one of the module's commands

*December 26, 2026 · Decided by a session · Accepted · In force*

- **Decision:** `Convert-RecordForm` stays one of the module's commands after every project has taken `1.0.0-rc.7`.
- **Why:** a project that adopts Dev-Workflows later, with records in another form, meets the same check, and without
  the command could convert them only by hand, which the
  [record form design](proposals/record-form-design.md#turned-down) turned down.
- **Alternatives:** a migration command of `1.0.0-rc.7` alone, removed through a check that fails once every project
  has taken that release.

## A setting a release adds reaches every reader before a project gives it

*December 26, 2026 · Decided by a session, on [the maintainer's principle](#each-operation-holds-a-projects-file-to-what-its-responsible-for-and-shared-infrastructure-serves-every-release-a-project-follows) · Accepted · In force*

- **Decision:**
  - The automation sync command runs from a release's checkout with `-Register` as the release's last step, and the
    release's projects take it only once that run has moved the automation's pin, as the
    [README](../README.md#set-up-automation) sets out. The CI watcher, the SDK taker and the sync then read every
    setting the release adds, such as `records` in `1.0.0-rc.7`, before any project's file gives it.
  - The work watchdog leaves a project that follows a later release than its own to that release's watchdogs, as
    [the work watchdog design](proposals/work-watchdog-design.md) sets out, since that project's file may give
    settings the watchdog's release doesn't take.
- **Why:** a released parser refuses a setting it doesn't know, and can't change. A project that gave `records` while
  the automation ran `1.0.0-rc.6` would drop out of the CI watcher and the SDK taker, and once a later release adds a
  setting, every session on `1.0.0-rc.7` would report its project's file as a stall.
- **Alternatives:**
  - a parser that leaves out the settings of a later release, which would weaken, for every reader, the one place that
    refuses an unknown setting;
  - a project giving a new setting only once every project on the machine follows a release that takes it, which
    would tie each project's adoption to the others'.

## Each operation holds a project's file to what it's responsible for, and shared infrastructure serves every release a project follows

*December 26, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - Every project follows the same conventions and contracts, and adopts each release of Dev-Workflows on its own.
    The shared infrastructure serves projects at different stages of that adoption.
  - Each operation enforces the configuration requirements of its own responsibilities, and a breaking change in
    one area doesn't disable what's unrelated to it.
  - Parsing and validating a project's file stay in one place, which still refuses a malformed file and an unknown
    setting.
  - No project-specific exception, configuration switch or alternative workflow is added to accommodate a migration.
  - For `packageVersioning`: the release check, the release command, the comparison pass and the install refuse it.
    The work watchdog, the CI watcher, the SDK taker and the automation sync go on serving a project that keeps it
    while that project follows an earlier release. A project removes it in the commit that takes `1.0.0-rc.7`.
  - This holds for every later release and every project that follows Dev-Workflows.
- **Why:** refusing the setting wherever it's read would drop a project on an earlier release, whose file holds it
  validly there, from the work watchdog and its CI watcher until it takes `1.0.0-rc.7`, though neither uses it.
- **Alternatives:** refusing it everywhere, and moving the machine's automation to `1.0.0-rc.7` only once that project
  takes it.
- **Supersedes:** in part, [A `dev-workflows.json` that sets `packageVersioning` is refused, in
  `1.0.0-rc.7`](#a-dev-workflowsjson-that-sets-packageversioning-is-refused-in-100-rc7): that it's refused wherever it's read.

## Request 39 goes into `1.0.0-rc.7`: a decision may carry the fields its project declares

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** a project names the fields its own rules require of a decision in `dev-workflows.json`, as
  `"records": { "decisionFields": ["Legal documents"] }`, and the documents check allows each after Supersedes,
  once, and no other field outside the template's six, as [the record form design](proposals/record-form-design.md#the-decision-record)
  sets out. The project that asked merges its legal fields into one, and moves what it asks of another project into
  its record of requests. It answers [request 39](requests.md#39-a-decision-entry-carries-a-field-its-projects-own-rules-require).
- **Why:** a rule a project must keep, such as a legal-impact assessment of each decision, needs a field a reader can
  find, and one declared field keeps the rest of the record's form held.
- **Alternatives:** no field beyond the template's six, which buries the assessment in Why; and a seventh field in the
  template for every project.

## Dev-Workflows' gate splits into a fast gate and a full gate, in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** the cost that remains justifies two gates, as the one-gate decision allows. `./build.ps1` runs the fast
  gate, every case but the full tier's and the full tier's groups a change reaches, and `./build.ps1 -Gate Full` runs
  every case, in CI's integration, candidate and nightly runs, as
  [the fast and full gates design](proposals/fast-and-full-gates-design.md) sets out.
- **Why:** paired runs put the gate at about 2,200 core-seconds on a machine 82 to 86% busy. The 26 cases of 20
  seconds or more took 63% of it, each tool call they make is one their command makes as designed, and no trim at the
  level of a case survived measurement.
- **Alternatives:** one gate of every case; an empty git template for the tests' repositories, inside the spread of
  paired runs; dividing the Commands and Build parts into shares; and rewriting the upgrade command's refusal
  scenarios against stand-in restore graphs now.
- **Supersedes:** in part, [Dev-Workflows keeps one gate, within a time budget](#dev-workflows-keeps-one-gate-within-a-time-budget):
  the one gate.

## Every project's records take the form their templates give, in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer, on the session's proposal · Accepted · Superseded in part on December 26, 2026, by [The decision record and the record of requests live in `docs/`, from `1.0.0-rc.7`](#the-decision-record-and-the-record-of-requests-live-in-docs-from-100-rc7): that the decision record and the record of requests are root records*

- **Decision:**
  - Every project's five root records, Dev-Workflows' own first, take the form [the templates](templates/README.md)
    give them, every published entry included. Where the templates and Dev-Workflows' own records differ, the
    templates win, and Dev-Workflows' records and rules change to match them.
  - `1.0.0-rc.7`'s documents check fails a record that departs from that form, and `Convert-RecordForm` converts its
    mechanical part, verifying that no entry's words change, as [the record form design](proposals/record-form-design.md)
    sets out. Each project tries the conversion in its pre-test of the candidate, and lands it, with its session's
    editorial part, as the migration of its take.
- **Why:** Dev-Workflows gave two forms that disagree, its templates and its own records, and each project copied
  one, the other or a mix. The check held neither in full, so every project passed with records of its own shape,
  Dev-Workflows' included. A record of more than a thousand entries can't be converted by hand without losing words.
- **Alternatives:** the templates changed to fit Dev-Workflows' current records; each session converting by hand; the
  check alone, without a command; and published entries kept as they are.
- **Supersedes:** in part, [The standard's check reads the unreleased changelog entry, and every link as the link
  check reads it](#the-standards-check-reads-the-unreleased-changelog-entry-and-every-link-as-the-link-check-reads-it):
  that a published entry without categories is left as it is.
- **Supersedes:** in part, [An old decision record writes each new entry in the form, and several records merge into
  one](#an-old-decision-record-writes-each-new-entry-in-the-form-and-several-records-merge-into-one): that a record's
  published entries keep their layout.

## A `dev-workflows.json` that sets `packageVersioning` is refused, in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [Each operation holds a project's file to what it's responsible for, and shared infrastructure serves every release a project follows](#each-operation-holds-a-projects-file-to-what-its-responsible-for-and-shared-infrastructure-serves-every-release-a-project-follows): that it's refused wherever it's read*

- **Decision:** every project that publishes packages versions them individually, as
  [Per-package versioning becomes every project's in `1.0.0-rc.7`](#per-package-versioning-becomes-every-projects-in-100-rc7)
  decided, and a `dev-workflows.json` that sets `packageVersioning`, to any value, is refused wherever it's read, with
  a message that says to remove it, as [Individual package versions](versions.md#individual-package-versions)
  sets out. The fill reads no tag's `dev-workflows.json`.
- **Why:** with one model, the setting sets nothing, and a file that says `single` would still need refusing. A tag
  released before this release can hold the key, and its GitHub release already says whether it holds a release
  manifest.
- **Alternatives:** accepting `"individual"` as a value that changes nothing; and reading the tag's file in the fill,
  tolerating the old key there.
- **Applies to:** [the individual versions for every project design](proposals/individual-versions-for-every-project-design.md)
- **Supersedes:** [A project chooses its package versioning in `dev-workflows.json`](#a-project-chooses-its-package-versioning-in-dev-workflowsjson).
- **Supersedes:** in part, [Request 16 goes into `1.0.0-rc.3` as an opt-in](#request-16-goes-into-100-rc3-as-an-opt-in):
  the opt-in.

## A package's fingerprint reads its documentation's links at the release's own tag as version-neutral

*December 26, 2026 · Decided by the maintainer, on the session's proposal · Accepted · In force*

- **Decision:** in `1.0.0-rc.7`, as part of
  [individual versions for every project](#individual-versions-for-every-project-are-built-as-their-design-sets-out-in-100-rc7):
  - shipped documentation keeps linking into the project's repository at the release's tag, as the writing standard
    asks;
  - the fingerprint treats the release tag in those links as version-neutral, and nothing else does:
    - it normalizes only recognized documentation links into the project's own repository at the declared release's
      tag;
    - it keeps each link's destination path, query string and fragment, and all the content around it;
    - links to other repositories and to earlier releases stay as they are;
    - version numbers in prose, examples, dependency declarations and executable content stay as they are;
    - the README stays in the fingerprint;
    - the published package and its artifact's digest are never changed;
    - the documents check's link validation stays as it is;
  - a package carried forward keeps its original README and its links at the release that published it. A package
    published anew carries links at the release that publishes it;
  - it's part of the fingerprint's algorithm version 2, before `1.0.0-rc.7` ships, so the migration republishes every
    package once;
  - regression tests show that:
    1. advancing only the release tag in eligible links leaves the fingerprint unchanged;
    2. changing a README's content changes it;
    3. changing a link's destination, query or fragment changes it;
    4. changing the tag of a link to another repository changes it;
    5. the published README keeps its actual links at the release's tag;
    6. a package carried forward keeps its original version and documentation links;
  - a project's shipped documentation that declares the product's own version where no consumer needs it drops that
    declaration in the project, rather than the normalization widening to take it in;
  - individual package versions stay every project's one model, with no setting.
- **Why:** a packed README that links at the release's tag changes in every release, so every package was published
  in every release and nothing was carried forward. The project with 66 packages published all 66 in its last
  release, where its earlier releases carried 45 to 54 of them forward while its READMEs linked to a branch.
- **Alternatives:** packed READMEs linking to a branch, which reverses the rule for shipped documentation and shows a
  reader of an older package today's documents; leaving every package published in every release; and widening the
  normalization to other declarations of the version.

## The comparison pass builds beside the project's checkout

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** in `1.0.0-rc.7`: the comparison pass checks out each of its two builds in the folder that holds the
  project's own checkout, at one fixed path, so a path the project's build takes from its checkout's parent, such as
  a repository checked out beside it, resolves there as it does in the project's gate. Nothing configures it.
- **Why:** a project whose build references a repository checked out beside it can't pack in the runner's temporary
  folder, and individual versions make the pass every such project's. `1.0.0-rc.7` republishes every package once for
  the fingerprint's version 2, so the moved path costs no extra release.
- **Alternatives:** linking each folder beside the project's checkout into the temporary folder, which reaches the same
  outcome with more to build and test; and a setting that names the repositories a build needs.

## The answers of the projects with no open session come from their files, and their pre-tests confirm them

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** for the individual-versions design, the answers of the two projects that have no open session are read
  from their files and recorded as read, not confirmed. Building goes on, and each project confirms them when it
  pre-tests the candidate, before `1.0.0-rc.7` is released.
- **Why:** their files settle the design's questions: one has the same shape as a project that answered, and the
  other is one package whose README links at its release. The pre-test comes before the release in any case.
- **Alternatives:** holding the build until a session is opened for each.

## The gate within two minutes is reached by reducing the gate's total cost, in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - [The gate within two minutes](roadmap.md#progress) stays in `1.0.0-rc.7`, aimed at
    the gate's total cost. Splitting cases alone can't reach it: about 2,000 seconds of cases across six processes
    already exceed the five-minute budget with perfect scheduling.
  - The two proposed levers, one MSBuild node for the upgrade command's restores and one PowerShell for a case's
    release checks, aren't built, since the probes put their effect at seconds against a spread of about 150 seconds.
  - For each expensive case, the work finds:
    - where its time goes;
    - its redundant setup, process starts, restores and repeated runs;
    - which scenarios need a run end to end, and which can exercise the same behavior directly.
  - It splits independent scenarios where that helps, and keeps the behavior covered, each case isolated and each
    failure detected.
  - Production correctness is never weakened for a test's speed, and concurrency rises only on evidence that it helps.
  - Representative paired runs under comparable load measure it, and the report gives the cumulative time, the wall
    time and the longest cases, before and after.
  - The two-minute target and the five-minute budget hold. Where the remaining cost justifies a fast gate and a full
    gate apart, that design goes to the maintainer for approval in `1.0.0-rc.7`, on the existing decision and
    affected-check infrastructure.
  - The row doesn't close because the proposed levers proved ineffective.
- **Why:** the gate's 545 seconds are set by four cases of 126 to 264 seconds each, which no share can split, and the
  rest of its cost is the cases' own work.
- **Alternatives:** dropping the levers and splitting the cases later; splitting the slow cases alone; and measuring
  the levers anyway.

## Individual versions for every project are built as their design sets out, in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** `1.0.0-rc.7` makes individual package versions every project's from
  [the individual versions for every project design](proposals/individual-versions-for-every-project-design.md),
  with the session's recommendation on each of its questions:
  - packages that promise one version between them stay at one version through the version their files carry, with no
    setting and no group;
  - a release that changes no package publishes none, and its release manifest carries every package forward, rather
    than being refused;
  - the machine's automation moves to `1.0.0-rc.7` once the project that sets `packageVersioning` has taken it;
  - building starts once the projects that publish packages answer the design's questions, and each pre-tests the
    candidate.
- **Why:** the version a package's files carry already keeps a promise of one version, so a group would state it
  twice. A refused release blocks a change outside the packages and fails the nightly gate between a declaration's
  advance and the first package change. The project that sets the key stays watched until it takes the release.
- **Alternatives:** keeping the refusal of a release that changes no package, and leaving the setting for a later
  release; and the alternatives [the design](proposals/individual-versions-for-every-project-design.md#turned-down)
  lists.

## A heavy run starts with 4 GB of memory available where a quarter is more

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** in `1.0.0-rc.7`, as [The machine's budget](agents.md#the-machines-budget) sets out: a heavy run
  starts once its processors were under three-quarters busy and at least a quarter of the machine's memory is
  available, or 4 GB where a quarter is more. The wait's line gives the memory available and where a run starts, in GB.
- **Why:** a quarter of a large memory is more than a run needs, while other work holds the rest for long stretches. On
  December 26, 2026, this machine's 32 GB stood at 3 to 4 GB available, a gate waited over an hour for 8 GB, and
  another project's session reported the quarter out of reach.
- **Alternatives:** keeping a quarter however much memory the machine has; and a fixed amount alone, which holds a
  small machine to more than a quarter of its memory.
- **Supersedes:** in part, [Heavy runs wait only while the machine is short, and no slot counts
  them](#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them): the quarter of the memory a run
  waits for however much memory the machine has.

## The pre-test configuration holds what the consumer's files say, and NuGet's writer writes it alone

*December 26, 2026 · Decided by the session, building the pre-test configuration as its design sets out · Accepted · In force*

- **Decision:**
  - Each value keeps the `%NAME%` references the consumer wrote, as
    [the design](proposals/pre-test-nuget-configuration-design.md#reading-through-nuget) sets out. The process
    reads what NuGet decides with the environment's values, and copies the items while each environment variable holds
    its own reference. The folders NuGet resolves are written in full. The item copied for a source is the one NuGet
    read, the first of the source's key, protocol version and location, since a section can give one key at two
    versions.
  - The file holds the credentials the consumer's files give, and none a `NuGetPackageSourceCredentials_<source>`
    variable gives. The restore reads the variables from its own environment.
  - NuGet's save writes the file alone. A probe on December 26, 2026 showed it writes over the file it's given: on
    Windows the same file and access list, under the SDKs 10.0.116 and 11.0.101, and on Linux the same inode and mode
    600, under `NuGet.Configuration` 7.0.4 and 8.0.1 on Ubuntu 24.04, the versions those SDKs ship. The design's
    fallback, the command writing the file's text, isn't built, and the access check after the save stays.
  - The upgrade case compares the credentials a file holds as a set. NuGet writes them source by source, where the
    earlier reader wrote them in its reading's order, and their order means nothing to NuGet. The file's mapping lists
    the sources in NuGet's merged order, the farther file's first, which means nothing to NuGet either.
- **Why:** NuGet expands a reference each time it reads a value, and its source reader gives a source the credentials
  its variable holds, so a plain copy would put on disk a secret the consumer kept in its environment. The probe
  settled the branch the design left open.
- **Alternatives:** writing the expanded values or the variables' credentials into the file; clearing the environment
  while the items are copied, under which NuGet refuses a credential whose user name reads empty; building the text
  fallback, which no platform needs; and writing the credentials in NuGet's merged order, which lists the farther
  file's first and still differs from the earlier reader's.

## The work watchdog reads the project of each session running it beside those the pins name

*December 26, 2026 · Decided by the session, building request 33's watchdog as the maintainer approved it · Accepted · In force*

- **Decision:** each `Watch-Work` records its session's project in `~/.dev-workflows/watch/sessions`, bound to the
  session's process as a visible run's record is. Every pass of
  [the work watchdog](proposals/work-watchdog-design.md) reads the runs of each live session's project, beside the
  projects the install's pin records name, where its `dev-workflows.json` turns the CI watcher on. A pass removes the
  record of a session whose process ended.
- **Why:** a project that follows its own working tree, as Dev-Workflows does, pins no release, so the pin records name
  no folder of it, and its runs would go unwatched while its own sessions run the watchdog. Every pass reads it, so a
  CI stall keeps its first `found` time whichever session runs the pass, and goes to another session a pass after it
  was found.
- **Alternatives:**
  - Reading the pin records alone, as the design's pass sets out.
  - Reading the project of the session that runs the pass alone, beside the pins. A pass another session runs would
    then drop the stall, and the next pass that read it would find it anew, so its handover would keep waiting.

## The work watchdog reads an agent's transcript of the last day, and its hand-back as its end

*December 26, 2026 · Decided by the session, building request 33's watchdog as the maintainer approved it · Accepted · In force*

- **Decision:**
  - A pass reads the agents' transcripts Claude Code wrote within the last day, and only those that haven't grown
    within the agent's window of fifteen minutes.
  - An agent's last turn is finished where it ends in a reply that ends the turn, in the result of the agent's
    `SubagentHandback` call, or in its session's interruption. A pass reads a transcript's last megabyte, and reads
    further back, four times as far each time, only where the tool call a last result answers lies before it.
- **Why:** an agent's run ends at its hand-back, whose result is the transcript's last record, so the design's rule, a
  result with no reply after it, reads every agent that reported as stalled. A transcript holds nothing that says its
  agent was stopped, so one stopped mid-call reads as stalled; the day bounds those reports to the agents of the day,
  rather than every agent the machine ever ran.
- **Alternatives:** reading Claude Code's records of its live sessions, `~/.claude/sessions`, to read only the agents of
  a live session, which ties the watchdog to a second internal format; and reading every transcript, whatever its age.

## A heavy run that waits for room says so every five minutes

*December 26, 2026 · Decided by the session, building request 33's watchdog as the maintainer approved it · Accepted · In force*

- **Decision:** `Invoke-HeavyRun` says why a run waits for room as the wait starts, and again every five minutes while it
  lasts, so a visible run's log grows well inside the fifteen minutes in which
  [the work watchdog](proposals/work-watchdog-design.md) reads it as still.
- **Why:** a run said once why it waited, then nothing until it started. One project's gate waited 23 minutes for
  memory with an empty log, which the watchdog would report as a stall.
- **Alternatives:** the watchdog reading a run that holds no room as waiting, which needs the run to record its wait
  where the watchdog reads it, and leaves a reader of the log seeing nothing for as long.

## Per-package versioning becomes every project's in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** `1.0.0-rc.7` makes [individual package versions](versions.md#individual-package-versions) the
  only way a project versions its packages, with no `packageVersioning` setting, as a breaking change with its
  migration, built from a design the maintainer approves. The design keeps one version for packages that promise one
  between them, such as one library published to npm and NuGet, which two projects do and hold in step by a test of
  their own.
- **Why:** one way to version packages serves every project, as
  [the defaults decision](#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason) asks,
  and the promise those two projects rely on is the design's to keep, rather than a setting's.
- **Alternatives:** keeping `single` and the setting, as the session recommended; and waiting for `1.1.0`.
- **Supersedes:** in part, [Per-package versioning becomes every project's in `1.1.0`, once the projects with several packages confirm it](#per-package-versioning-becomes-every-projects-in-110-once-the-projects-with-several-packages-confirm-it):
  its condition, every such project's confirmation; and
  [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110): that without every
  confirmation it stays planned for `1.1.0`.

## Workflows are linted by actionlint, and a link's problem names its line, in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - Dev-Workflows' gate runs actionlint, at a pinned version whose download is checked by its digest, over each CI
    and automation workflow and the release workflow template rendered with every part and with none. A key GitHub
    doesn't know and an expression's syntax are then checked on the machine. The diagnostic on `queue` stays ignored,
    as [the README's note](#the-readme-notes-actionlints-diagnostic-on-queue) sets out.
  - Each problem the documents check names in a document's link gives the line the link starts on,
    `<document>:<line>`, as its problems in a path and in a call do.
- **Why:** the gate read a workflow as YAML alone, so a fault in its schema or an expression showed only in a run on
  GitHub. A link's problem named by its document alone leaves the reader to search a long document for it.
- **Alternatives:** a `1.1.0` row for each, as the session recommended.
- **Supersedes:** in part, [Dev-Workflows' gate reads each action's metadata and each workflow as GitHub reads them](#dev-workflows-gate-reads-each-actions-metadata-and-each-workflow-as-github-reads-them):
  that a workflow's schema and an expression's syntax stay unchecked.

## A root history named `<SUBJECT>-HISTORY.md` is a record of the past

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** a file at a repository's root named `<SUBJECT>-HISTORY.md`, the subject in capitals, such as
  `VERSION-HISTORY.md`, is a record of the past, as `CHANGELOG.md`, `DECISIONS.md` and `REQUESTS.md` are. The link
  check keeps the ref of a link or a path in its entries, past its first second-level heading, and
  [Where each document lives](records.md#where-each-document-lives) places it at the root.
- **Why:** two projects keep such a history, of a language's versions and of a runtime's versions, whose entries link
  another project's commits as they stood. A name every project shares holds them to one convention with no setting.
- **Alternatives:** a setting naming each project's records, which
  [the defaults decision](#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason) turns
  down; and keeping the three records alone, which has a project write such a link as text.
- **Supersedes:** in part,
  [The link check reads another repository from a checkout given for it, and holds a project to the release of the tooling it runs](#the-link-check-reads-another-repository-from-a-checkout-given-for-it-and-holds-a-project-to-the-release-of-the-tooling-it-runs):
  the three records whose entries keep the refs they name, which a root history joins.

## The work watchdog reads agents' transcripts and every watched project's runs

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:**
  - Request 33's watchdog is built in `1.0.0-rc.7` from
    [the work watchdog design](proposals/work-watchdog-design.md).
  - It reads Claude Code's agent transcripts, and reports a transcript whose records it doesn't recognize, so a change
    in their format shows as a report rather than as agents it stopped seeing.
  - A session's `Watch-Work` reads every watched project's runs, under the maintainer's own GitHub account, so a CI
    stall reaches the maintainer where no session works in its project.
- **Why:** a transcript is the only record of an agent's progress, and work in flight can stop moving without failing:
  a job's time limit ends it only at about twice its longest passing run, and a run on the machine, an agent or a wait
  on another session has no limit at all.
- **Alternatives:** leaving each agent to its primary session, as today; and reading only the runs of the session's own
  project.

## CI caches its pinned downloads, saved only on the default branch

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** request 34 is built in `1.0.0-rc.7` from
  [the download cache design](proposals/download-cache-design.md). A cache is saved only by a push or a dispatch
  on the repository's default branch, or by a scheduled run, and every branch's runs read it. A run of another event
  saves nothing, since `pull_request_target` and `workflow_run` carry the default branch's ref while running code a
  pull request can change.
- **Why:** one set of caches stays within the repository's ten gigabytes. Caches saved from every branch would fill
  them with entries a branch's deletion leaves unread, and GitHub would evict the default branch's to make room. The
  cost is that a branch whose lock file changed misses until the next nightly run saves it.
- **Alternatives:** saving a cache from every branch, and from every run whose ref is the default branch's.

## A stable package may pin another exactly, under the fingerprint's version 2

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** request 36 is built in `1.0.0-rc.7` from
  [the exact dependency pins design](proposals/exact-dependency-pins-design.md). The fingerprint's algorithm
  becomes version 2 in the same change, so a project that versions its packages individually publishes every package
  once, in its first release taken with it.
- **Why:** under version 1, a package that starts or stops pinning keeps its fingerprint, and a package carried forward
  can pin an earlier version of a package the release publishes, the failure the request reports.
- **Alternatives:** keeping the algorithm's version 1, which leaves that failure.

## A tip build packs and publishes in two jobs, and `actions/tip-build` goes, in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:**
  - The tip build in two jobs is built in `1.0.0-rc.7` from
    [the two-job tip build design](proposals/two-job-tip-build-design.md): `actions/tip-pack` packs in a job whose
    token only reads, and `actions/tip-publish` publishes from a job that runs none of the project's code.
  - `actions/tip-build` is removed in `1.0.0-rc.7`, a break
    [the standing decision](#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release)
    covers. A project that calls it moves its tip job to the two jobs in its take of `1.0.0-rc.7`.
- **Why:** keeping `tip-build` keeps two ways to make a tip build, one of them weaker, which
  [the defaults decision](#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason) turns
  down. The decision that kept it was taken for a minor release, where a break isn't allowed. One project calls it.
- **Alternatives:** keeping `actions/tip-build` beside the two actions.
- **Supersedes:** in part, [A tip build packs and publishes in separate jobs from `1.1.0`](#a-tip-build-packs-and-publishes-in-separate-jobs-from-110):
  that `actions/tip-build` stays beside the two jobs.

## The pre-test's NuGet configuration is built as its design sets out, in `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:** the pre-test's NuGet configuration is built through `NuGet.Configuration` in `1.0.0-rc.7`, from
  [the pre-test NuGet configuration design](proposals/pre-test-nuget-configuration-design.md), keeping the
  selection's rules as [the decision](#the-pre-test-configuration-is-built-through-nugets-own-implementation) and the
  decisions after it set them.
- **Why:** those decisions settle what's built, and the design leaves the maintainer no question of its own.
- **Alternatives:** the alternatives [the design](proposals/pre-test-nuget-configuration-design.md#turned-down)
  lists.

## The link check reads another repository from a checkout given for it, and holds a project to the release of the tooling it runs

*December 26, 2026 · Decided by the session, building request 38 as the maintainer approved it · Accepted · Superseded in part on December 26, 2026, by [A root history named `<SUBJECT>-HISTORY.md` is a record of the past](#a-root-history-named-subject-historymd-is-a-record-of-the-past): that three records' entries keep their refs*

- **Decision:**
  - A link into another GitHub repository is checked where a checkout of that repository is given:
    `Test-DocumentLink -Checkout`, or the documents action's `checkouts`, each a working tree's top whose origin names
    the repository. A link into a repository with no checkout given is left alone. A branch is read as the origin's,
    as GitHub serves it, so a local branch left behind never stands in for it.
  - A checkout given as `<path>=<release>` holds its repository's links to that release, as a project's links name the
    release of another project it builds against, so its next take of that project moves them.
  - The release a project follows is the release of the tooling that runs its check, by that tooling's `VERSION`,
    since a project runs the tooling of the release it follows. No input names it.
  - Outside Dev-Workflows, a link into Dev-Workflows and a path into a release's checkout, `~/.dev-workflows/<tag>/`,
    name that release, and a link at it resolves in the tooling's own files.
  - A link or a path in an entry of `CHANGELOG.md`, `DECISIONS.md` or `REQUESTS.md` at the root, past its preamble,
    keeps the ref it names, since an entry tells what happened under its release. A link at a commit elsewhere fails
    as one at another release does, since a permalink would stay at its commit through every take.
  - Each call of Dev-Workflows' actions and workflows under `.github` pins that release's commit, with its tag beside
    it. The commit is the one the tooling's checkout is at. Run from files without their history, as an action is,
    the tooling holds every call to the one commit most calls name, and the machine's fast gate, which runs the
    tooling from the release's checkout, holds them to the release's own commit.
- **Why:** each of the three projects that asked kept a check of its own of a few hundred lines for these links,
  beside the tooling's, and the reviews of those checks found gaps the tooling handles. A project that runs the
  tooling of one release while it links another is a take left half done, and nothing failed it.
- **Alternatives:**
  - finding the other repositories' checkouts beside the project, which a CI checkout of the project at the
    workspace's root can't give;
  - fetching each linked repository over the network during the check, which makes the fast gate depend on the
    network and on credentials for private repositories;
  - an input naming the release a project follows, which a project could set apart from the tooling it runs;
  - reading the action's own ref from the runner, which a composite action's run step doesn't give reliably;
  - reading links in files other than Markdown, which the projects that asked don't need;
  - a setting through which a project names its other records of the past, which
    [their convention](#a-root-history-named-subject-historymd-is-a-record-of-the-past) replaces.

## A decision record that keeps its old shape fails the documents check, from `1.0.0-rc.7`

*December 26, 2026 · Decided by the maintainer, on the session's proposal · Accepted · In force*

- **Decision:**
  - From `1.0.0-rc.7`, the documents check fails a `DECISIONS.md` that holds decisions as the rows of a table, one
    over 50 entries or 64 KB with no index, and a table cell over 400 characters of plain text in `DECISIONS.md` or
    `docs/roadmap.md`.
  - A record kept before the standard is restructured into entries in the commit that takes the standard. It keeps
    its identifiers, meaning, rationale, authorship, dates, alternatives, supersessions and inbound links.
  - The other advisory findings stay advisory.
  - Every project's records move into this form now, in its take of `1.0.0-rc.6`. Dev-Workflows' session lands the
    takes still missing, and a project already on `1.0.0-rc.6` fixes what the stricter check finds in it.
- **Why:** a take of `1.0.0-rc.6` passed its documents check with its decision record unchanged: 249 decisions in one
  table, 284 cells over 400 characters, and 1,117 entries with no index. The findings that named it fail nothing, so
  a project's documents looked as they had before its take.
- **Alternatives:** keeping them advisory; and failing every advisory finding, whose other thresholds, a document's
  size to its headings and an explanation's words, are editorial signals rather than the record's shape.
- **Supersedes:** in part, [Records stay readable at size, in the release after `1.0.0-rc.4`](#records-stay-readable-at-size-in-the-release-after-100-rc4): that a record kept before the standard may be restructured, and the
  advisory thresholds for a large record's index and a long table cell.

## `1.0.0-rc.7` carries requests 37 and 38

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · In force*

- **Decision:**
  - `1.0.0-rc.7` carries [request 37](requests.md#37-measure-worktime-measures-a-piece-of-work-from-where-it-starts),
    work time measured from where the work starts, and
    [request 38](requests.md#38-the-tooling-checks-every-link-a-projects-documents-give), every link a project's
    documents give checked through the tooling.
  - Request 37 takes the scope its asking project gave it: a branch made within the hour before its first commit
    counts from the commit it was made from, work started from an older commit keeps today's rule, and branches
    worked side by side are summed branch by branch. The measure stays a lower bound read from commits alone.
- **Why:** a release carries as many requests as it can, and neither needs a design of its own.
- **Alternatives:** a release after `1.0.0-rc.7` for request 37, which its asking project proposed so that it
  wouldn't hold `1.0.0-rc.7`.

## `1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`

*December 26, 2026 · Decided by the maintainer, on the session's recommendation · Accepted · Superseded in part on December 26, 2026, by [Per-package versioning becomes every project's in `1.0.0-rc.7`](#per-package-versioning-becomes-every-projects-in-100-rc7): that per-package versioning waits for every confirmation*

- **Decision:**
  - `1.0.0-rc.7` opens on `dev` and carries every open request: requests 17 to 20, request 33's watchdog, request 34
    and [request 36](requests.md#36-a-stable-package-can-pin-another-of-its-projects-packages-exactly).
  - It carries the rest of the work planned for `1.1.0` too: a tip build in two jobs, the lowest runtime a project
    declares tested in CI, the pre-test configuration built through NuGet's own implementation, and the gate within
    two minutes.
  - Per-package versioning becomes every project's in it once each project that publishes several packages confirms
    that nothing relies on every package carrying the product version. Without every confirmation, it stays planned
    for `1.1.0`.
  - Each item that needs a design is built from a design the maintainer approves: request 33's watchdog, request 34,
    request 36, the tip build in two jobs and the pre-test configuration.
  - Every other part of the superseded decisions holds: their wordings, designs and conditions.
- **Why:** a release carries as many requests as it can. `1.0.0-rc.6` is published and taken, and a release tag never
  moves, so the next release is `1.0.0-rc.7`.
- **Alternatives:** moving `v1.0.0-rc.6` over the new work, which the Release tags ruleset refuses and which would
  leave the projects that took `1.0.0-rc.6` naming a tag that no longer marks what they tested; and the requests
  alone, with `1.1.0` keeping the rest.
- **Supersedes:** in part, [Requests 17 to 20 are answered in `1.1.0`](#requests-17-to-20-are-answered-in-110): their release; [Request 33's time limit goes into `1.0.0-rc.5`, and its watchdog and request 34 into `1.1.0`](#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110): the release of its watchdog and of request 34;
  [`1.0.0-rc.5` closes the gate's speed work at what landed, and `1.1.0` takes its two-minute aim](#100-rc5-closes-the-gates-speed-work-at-what-landed-and-110-takes-its-two-minute-aim): the release of its two-minute aim; [Per-package versioning becomes every project's in `1.1.0`, once the projects with several packages confirm it](#per-package-versioning-becomes-every-projects-in-110-once-the-projects-with-several-packages-confirm-it): its release; [NuGet's own implementation builds the pre-test configuration from `1.1.0`](#nugets-own-implementation-builds-the-pre-test-configuration-from-110): its release;
  [The lowest runtime a project declares is tested in CI, from `1.1.0`](#the-lowest-runtime-a-project-declares-is-tested-in-ci-from-110): its release; and [A tip build packs and publishes in separate jobs from `1.1.0`](#a-tip-build-packs-and-publishes-in-separate-jobs-from-110): its release.

## A release asks its known consumers what they need before its candidate, and decides each request before it's released

*December 26, 2026 · Decided by the maintainer, worded by the session · Accepted · Superseded in part on December 30, 2026, by [Dev-Workflows' own candidates take no pre-tests, and an agent runs no checks of its own again after a rebase](#dev-workflows-own-candidates-take-no-pre-tests-and-an-agent-runs-no-checks-of-its-own-again-after-a-rebase): the pre-tests of Dev-Workflows' own candidates*

- **Decision:**
  - Before a release's candidate is cut, the producer asks each known consumer what it needs of the release, and
    records each need it names as a request, so the release can carry it.
  - Each known consumer that uses what the candidate changes tests it, as
    [Pre-testing a candidate](requesting.md#pre-testing-a-candidate) sets out, and may file a request from what it
    finds.
  - The maintainer decides, for each request filed before the release, whether the release carries it. The session
    recommends carrying each one that can be ready in it, so the release answers as many requests as it can.
  - A request the release carries is built, checked and pre-tested like any of its changes, so the release stays
    stable.
  - The candidate is released only once every request filed by then is decided.
  - [Requests](requesting.md) and the requesting skill state it from `1.0.0-rc.7`.
- **Why:** `1.0.0-rc.6` was released before a consumer said what it needed, and that consumer's request then arrived
  for a release already published.
- **Alternatives:** releasing once the pre-tests pass, with a request filed meanwhile left to a later release; and one
  release for each request.

## `1.0.0-rc.6` carries the documents action's fix, and `1.0.0-rc.5`'s tag stays

*December 25, 2026 · Decided by the maintainer, on the session's proposal after a consumer's integration run at `1.0.0-rc.5` · Accepted · In force*

- **Decision:** the fix for [request 35](requests.md#35-the-documents-action-loads-in-a-github-run), the documents
  action's description that GitHub fails to load, is released as `1.0.0-rc.6`. `v1.0.0-rc.5` stays where it is, and a
  project takes `1.0.0-rc.6` in its place.
- **Why:** a release tag never moves and is never deleted, as the Release tags ruleset holds. A project calls
  Dev-Workflows' actions at a release's commit, so one that took `1.0.0-rc.5` moves its pins either way, and one that
  hasn't takes `1.0.0-rc.6` once.
- **Alternatives:** releasing `1.0.0-rc.5` again at the fixed commit, which needs the ruleset off and leaves a stale
  tag wherever the old one was fetched; and the fix in `1.1.0`, which holds every landing of a project at
  `1.0.0-rc.5`.

## Dev-Workflows' gate reads each action's metadata and each workflow as GitHub reads them

*December 25, 2026 · Decided by the maintainer, on the session's proposal, on request 35 · Accepted · Superseded in part on December 26, 2026, by [Workflows are linted by actionlint, and a link's problem names its line, in `1.0.0-rc.7`](#workflows-are-linted-by-actionlint-and-a-links-problem-names-its-line-in-100-rc7): that a workflow's schema and an expression's syntax stay unchecked*

- **Decision:**
  - A case of the actions' suite reads each action's metadata, each CI and automation workflow, and the release
    workflow template rendered with every part and with none. It reads them through YamlDotNet.Signed 5.3.0, the
    version GitHub's runner references, as the runner reads an action's metadata: one document, through the library's
    parser. In an action's metadata it refuses an anchor and an alias, as the runner does, and in a workflow it takes
    them, as GitHub does.
  - The case pins the package's SHA-512 and its library's SHA-256, and keeps the library under `.sandbox/tools`,
    replacing one that doesn't match.
  - Planted texts prove it names what the runner refuses: a description holding a colon and a space, as
    `1.0.0-rc.5`'s documents action gave, a URL with a port in a flow mapping, two documents, and an anchor in an
    action's metadata.
  - A change to a CI workflow reaches the actions' part of the gate, so the case reads it.
  - The case reads YAML alone. The runner's schema for an action's metadata, such as an unknown key, and an
    expression's syntax stay unchecked.
- **Why:** the maintainer asked that what can be checked on the machine is checked there, before anything runs
  remotely. No check of Dev-Workflows' own read the file a consumer's run failed on, since its workflows never use the
  documents action.
- **Alternatives:** YamlDotNet's latest release, which loads texts the runner refuses, such as a URL with a port in a
  flow mapping; a check of each line for a plain scalar's colon, which catches that one fault; and Dev-Workflows'
  documents job running its own action, which reaches that action alone, and only in CI.

## Dev-Workflows' release job stops at ten minutes, which the previous release's command renders too

*December 25, 2026 · Decided by the session, as `1.0.0-rc.5`'s release command refused its release workflow · Accepted · In force*

- **Decision:** Dev-Workflows' own `dev-workflows.json` gives its release `timeoutMinutes` of 10, the least
  [Each job stops at a time limit](verification.md#each-job-stops-at-a-time-limit) allows. Its release job runs
  in under a minute. Its release workflow reads `timeout-minutes: 10`.
- **Why:** Dev-Workflows' release is made by the previous release's command, which renders the commit's own template
  with its own renderer. `1.0.0-rc.4`'s renderer gives no default for a limit that's left out, and renders the line
  as 0. With the limit given, both releases render the same file, and the limit follows the rule its other jobs
  follow.
- **Alternatives:** running the release command from the candidate's checkout, where the command runs from a released
  checkout; and giving 120 for the renderer's sake alone.

## Release candidates break where a better design calls for it, until the first stable release

*December 25, 2026 · Decided by the maintainer, on the session's proposal during `1.0.0-rc.5` · Accepted · In force*

- **Decision:**
  - Until Dev-Workflows publishes its first stable release, each release candidate takes a deliberate break wherever
    it meaningfully improves the project, under [Breaking changes](versions.md#breaking-changes). This is the
    standing decision that
    [A standing decision before the first stable release](versions.md#a-standing-decision-before-the-first-stable-release)
    sets out, so a break within its scope needs no approval or entry of its own.
  - Each break still meets every condition [Breaking changes](versions.md#breaking-changes) sets, its
    independent review included. The session's report names it.
  - The decision ends when Dev-Workflows publishes its first stable release.
- **Why:** a better contract costs consumers one migration now, where a worse one costs every later consumer. The
  `1.0.0-rc.5` round asked twice for small breaks that reached no consumer.
- **Alternatives:** a decision for each break, which adds an approval and an entry to every break this decision
  already justifies.

## A pinned document's relative link fails, but one to an anchor of its own or within its pinned folder

*December 25, 2026 · Decided by the maintainer, on the session's proposal after a consumer's pre-test of the `1.0.0-rc.5` candidate · Accepted · In force*

- **Decision:** the documents check fails a pinned document's relative link, but one to an anchor in the document
  itself, or one within the pinned folder that holds it, as [Adopting it](records.md#adopting-it) sets out.
  `1.0.0-rc.5` takes the break, with its migration: pin a folder only where it's installed whole, and any other
  document that ships, such as a package's README, by its own path. Link each pinned document into the repository
  absolutely, at the release, an image with `?raw=true`, which the check resolves without its query. Dev-Workflows
  pins its two instructions by their own paths, since each installs on its own.
- **Why:** a pinned document is read where it's installed. There a relative link breaks: a package registry may not
  resolve it, or resolves it at the default branch rather than the release. The rule already held a shipped document
  to its release, and the check held its absolute links alone. A pinned folder, such as a skill's, is installed whole,
  so a link within it resolves.
- **Alternatives:** leaving a pinned document's relative links unchecked, and failing a link within a pinned folder.

## A pinned path that names no document, or the root, fails

*December 25, 2026 · Decided by the maintainer, on the session's proposal after a consumer's pre-test of the `1.0.0-rc.5` candidate · Accepted · In force*

- **Decision:**
  - The documents check fails a pinned path that names no document it reads, and one that names the repository's
    root, where such a path pinned nothing and passed. `1.0.0-rc.5` takes the break, with its migration: correct or
    remove each pinned path the check names.
  - The same word covers the matching `1.0.0-rc.5` changes: a pin written as `./docs`, or one that names a document,
    pins what it names, where it pinned nothing.
- **Why:** a project adopting the standard pins its shipped documents for the first time, and a path that names
  nothing, such as `.` or a misspelled file, checked nothing without a word. No known consumer passed a pinned path.
- **Alternatives:** leaving such a path silent, which after the first stable release only a major version could
  change.

## A pinned path names a folder or a document, and a project's own check names the release and its pinned paths

*December 25, 2026 · Decided by the session, answering the consumers' pre-tests of the `1.0.0-rc.5` candidate · Accepted · In force*

- **Decision:**
  - A pinned path names a folder or a document, so a package's README at the repository's root is pinned by its own
    path.
  - A project's own documents check names the release being made and its pinned paths, as
    [Adopting it](records.md#adopting-it) sets out. A pre-test runs that check, and adds neither.
- **Why:** a pinned path matched a folder alone, so a README at the root couldn't be pinned. The release and the
  documents that ship are the project's to know, and its own check already names them.
- **Alternatives:** pinning the root folder, which pins every document; and a pre-test command that adds `-Release`
  and `-PinnedPath` itself, which would need to know each consumer's shipped documents.
- **Supersedes:** in part, [A migration marks an unknown Unknown, and an outside link is checked by the release and
  the pinned folders](#a-migration-marks-an-unknown-unknown-and-an-outside-link-is-checked-by-the-release-and-the-pinned-folders): its pinned folders.

## A migration marks an unknown *Unknown*, and an outside link is checked by the release and the pinned folders

*December 25, 2026 · Decided by the session, answering the consumers' pre-tests of the `1.0.0-rc.5` candidate · Accepted · Superseded in part on December 25, 2026, by [A pinned path names a folder or a document, and a project's own check names the release and its pinned paths](#a-pinned-path-names-a-folder-or-a-document-and-a-projects-own-check-names-the-release-and-its-pinned-paths): its pinned folders*

- **Decision:**
  - A migration marks a state no record settles *Unknown*, as a row's status or in place of a section's table, as
    [The roadmap](records.md#the-roadmap) sets out. The check accepts it and counts such a row as open. It
    gives no finding of its own for it, and an unknown row that links nothing gets the open row's finding.
  - A project's documents check pins each folder whose documents ship, and names the release being made, so a
    shipped document's link at any other tag fails, as [Adopting it](records.md#adopting-it) sets out.
  - A project whose migration moves a document that another project links at a branch asks that project to re-point
    the link. The check reads no other repository's links.
- **Why:** the standard asked a migration to mark an unknown explicitly, and the check refused every mark. *Unknown*
  is written as *None* is. The mark is explicit already, and the advisory findings are a set the maintainer
  approved. The pinned folders already hold a document to the release alone, and the links into another repository
  are that repository's to know about.
- **Alternatives:** a status `☐ Unknown` with an advisory finding for each, which adds a status and a finding to the
  approved sets; a new check of a shipped README's links at another tag, which the pinned folders already give; and
  a rule and a check for every link into another repository.

## An old decision record writes each new entry in the form, and several records merge into one

*December 25, 2026 · Decided by the session, answering the consumers' pre-tests of the `1.0.0-rc.5` candidate · Accepted · Superseded in part on December 26, 2026, by [Every project's records take the form their templates give, in `1.0.0-rc.7`](#every-projects-records-take-the-form-their-templates-give-in-100-rc7): its published entries kept in their layout*

- **Decision:**
  - A decision record kept as tables keeps its published rows in that layout, below the second level, and each entry
    written from then on is a second-level entry in the record's form, which the check reads, as
    [What outlives a session](records.md#what-outlives-a-session) sets out.
  - A project that keeps several decision records merges them into `DECISIONS.md` as it adopts the standard, each
    one's published entries kept in their layout, and every link to them re-pointed.
- **Why:** the check reads a second-level heading as an entry, and counts a document as decided only through a link
  in `DECISIONS.md`. New decisions written as table rows would go unchecked for good, since no project has to
  restructure its record, and a design decided in another record would fail as unrecorded. Either would leave a
  project outside the standard by its layout, which [Every project meets the documentation standard, with no switch
  to turn it off](#every-project-meets-the-documentation-standard-with-no-switch-to-turn-it-off) rules out.
- **Alternatives:** new entries written as table rows, unchecked until a restructuring; and the other records kept in
  `docs/`, outside the check, with `DECISIONS.md` linking each document they decide, which leaves a standing second
  record.

## Per-package versioning becomes every project's in `1.1.0`, once the projects with several packages confirm it

*December 25, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110): its release · Superseded in part on December 26, 2026, by [Per-package versioning becomes every project's in `1.0.0-rc.7`](#per-package-versioning-becomes-every-projects-in-100-rc7): its condition*

- **Decision:** Dev-Workflows asks each project that publishes several packages whether anything relies on every
  package carrying the product version. Where nothing does, `1.1.0` makes
  [individual package versions](versions.md#individual-package-versions) the only way a project versions its
  packages, with no `packageVersioning` setting, as a breaking change with its migration.
- **Why:** [the defaults decision](#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason)
  adds a setting only for a genuine difference in requirements, and
  [request 16's opt-in](#request-16-goes-into-100-rc3-as-an-opt-in) was kept because a release candidate couldn't
  change every project's releases at once.
- **Alternatives:** keeping the setting, as a difference between a project whose packages change at different paces
  and one whose packages don't.

## A workflow's jobs may share one time limit, and the other `1.0.0-rc.5` pre-test points stay as designed

*December 25, 2026 · Decided by the maintainer, on the session's recommendations · Accepted · In force*

- **Decision:**
  - A job's time limit is at least ten minutes, and about twice its longest passing run, or one limit every job of
    its workflow shares, about twice the longest passing run of the workflow's longest job, as
    [Each job stops at a time limit](verification.md#each-job-stops-at-a-time-limit) sets out.
  - The other points the consumers' pre-tests raised stay as designed: the cleanup's listing shown as a table, which
    can hide a verdict its default list shows; how the cleanup names a secret inside a new work item; where
    `Measure-WorkTime` starts a piece of work and how it counts a gap; and the run slots a project's scripts take
    while they move to `Invoke-HeavyRun`.
  - `1.0.0-rc.5` is released before a consumer has used `Invoke-PreTest`, the landing notes or the advisory findings
    for real. Each project tries them once it takes the release.
- **Why:** one limit for a workflow's jobs is simpler to keep than one for each job, and still ends a stalled job
  long before GitHub's six hours. Each other point works as its design intends.
- **Alternatives:** a limit of at least twice the longest passing run, which bounds nothing from above; and a change
  to any of the other points.
- **Supersedes:** in part, [Request 33's time limit goes into `1.0.0-rc.5`, and its watchdog and request 34 into
  `1.1.0`](#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110): a limit of about
  twice each job's own longest passing run.

## Every project meets the documentation standard, with no switch to turn it off

*December 25, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - `actions/documents` always holds a repository to the documentation standard, with no `standard` input, and
    `Complete-IntegrationBranch` a rebased tip, with no `-Standard`, as [The check](records.md#the-check) sets
    out.
  - It's a breaking change in `1.0.0-rc.5`, on the maintainer's word for it. A project adopts the standard in the
    commit that takes the release, as [Adopting it](records.md#adopting-it) sets out.
- **Why:** Dev-Workflows brings every project to the same standard, in its documents as in its process, and
  [the defaults decision](#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason) adds a
  switch only for a genuine difference in requirements. No project's requirements differ here.
- **Alternatives:** keeping the switch in `1.0.0-rc.5` and removing it in `1.1.0`, each project adopting the standard
  after it takes `1.0.0-rc.5`, which the session recommended so that taking the release needs no move of documents.
- **Supersedes:** in part, [`1.0.0-rc.4`'s other new rules are compatible
  additions](#100-rc4s-other-new-rules-are-compatible-additions): the documentation standard, which a project adopted
  when it chose.
- **Supersedes:** in part, [The readable records' details follow the session's
  choices](#the-readable-records-details-follow-the-sessions-choices): `Complete-IntegrationBranch`'s `-Standard`.

## The `1.0.0-rc.5` pre-tests' fixes follow the session's choices

*December 25, 2026 · Decided by the session, answering the consumers' pre-tests of the `1.0.0-rc.5` candidate · Accepted · In force*

- **Decision:**
  - A public key's name doesn't make a small data file a secret: public just before its key, or public just after
    it at the name's end, as in `browser-tools-key.public.json`, where the key isn't an API, private, access or secret
    key, as [Sensitive data](agents.md#sensitive-data) sets out. Every other secret word in the name still
    counts, so `api-key.public.json`, `public-api-key.json` and `signing-key-for-public-site.json` do.
  - `Get-WorkItem` gives each time in local time, as its reasons give their dates.
- **Why:** dotnet watch writes a public key's file beside its private one, and the cleanup named it a secret by its
  word key, so a report named a secret where there was none. Only the word beside the key says the key is public. A
  time in UTC, shown without its zone, read as another day beside a reason's local day.
- **Alternatives:** turning off the word key wherever public stands in the name, which misses a name such as
  `signing-key-for-public-site.json`, or wherever public stands beside it, which misses `api-key.public.json` and
  `deploy-key-public-repo.txt`; reading a data file's content, whose format doesn't say whether it holds a
  secret; and a `DateTimeOffset` for each time, which compares and formats unlike the module's other times.
- **Supersedes:** in part, [The work registry follows the choices of the session that built
  it](#the-work-registry-follows-the-choices-of-the-session-that-built-it): a file named for a secret by a key beside
  the word public.

## `1.0.0-rc.5` closes the gate's speed work at what landed, and `1.1.0` takes its two-minute aim

*December 24, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110): the release of its two-minute aim*

- **Decision:**
  - `1.0.0-rc.5` closes its work on the gate's speed at what landed: the shares balanced across the gate's parts, and
    the paired measurement on a Dev Drive.
  - `1.1.0` takes the two-minute aim with the two levers left: one PowerShell for a case's release checks, and one
    MSBuild node for the upgrade command's restores. Each is kept only where paired runs show it helps.
  - The projects stay where they are, off a Dev Drive, and the session removes the Dev Drive the measurement made.
- **Why:** the Dev Drive took about 25 seconds, or 9%, off a gate of 268 to 359 seconds, faster in three of four
  pairs. Moving every project onto one would move each path the machine records, its pins, worktrees, automation and
  editor settings, for that. Each lever left takes under 30 seconds off, and the release needn't wait for them.
- **Alternatives:** holding `1.0.0-rc.5` for the aim; moving the projects onto a Dev Drive; and keeping the Dev Drive
  for later measurements.

## Request 33's time limit goes into `1.0.0-rc.5`, and its watchdog and request 34 into `1.1.0`

*December 24, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 25, 2026, by [A workflow's jobs may share one time limit, and the other `1.0.0-rc.5` pre-test points stay as designed](#a-workflows-jobs-may-share-one-time-limit-and-the-other-100-rc5-pre-test-points-stay-as-designed): a limit of about twice each job's own longest passing run · Superseded in part on December 26, 2026, by [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110): the release of its watchdog and of request 34*

- **Decision:**
  - `1.0.0-rc.5` takes request 33's backstop: every CI job stops at a time limit, about twice its longest passing run
    and at least ten minutes, as [Each job stops at a time limit](verification.md#each-job-stops-at-a-time-limit)
    sets out. A test fails a workflow job of Dev-Workflows' own that runs on a runner without one.
  - The release workflow's jobs take 120 minutes where a project leaves `timeoutMinutes` out, the session's choice.
    A template from before `1.0.0-rc.5` still renders a job's limit only where the project gives one, so the release
    command holds a project that follows that release to that release's rendering.
  - `1.1.0` takes request 33's watchdog and request 34's cache rule, each from a design the maintainer approves.
- **Why:** the time limit is small, and ends a stalled job's six hours. The watchdog and the cache rule each bring
  concepts of their own, which need a design. 120 minutes gives a release that publishes a few packages the hour of
  registry listing its job needs beyond its pushes.
- **Alternatives:** both requests whole in `1.0.0-rc.5`; requiring `timeoutMinutes` in every project's
  `dev-workflows.json`, which every project would then have to change; and leaving a release's limit to GitHub where
  it's left out.
- **Supersedes:** in part, [release.timeoutMinutes keeps a project's job
  timeout](#releasetimeoutminutes-keeps-a-projects-job-timeout) and [Request 27 goes into `1.0.0-rc.4`, as a
  correctness defect](#request-27-goes-into-100-rc4-as-a-correctness-defect): GitHub's own limit for a release job
  whose project leaves `timeoutMinutes` out.

## A pre-test's NuGet configuration names the pre-test's own package folder

*December 24, 2026 · Decided by the session, answering request 32 · Accepted · In force*

- **Decision:** the NuGet configuration a pre-test writes, for `Update-ProductRelease`'s restores and
  `Install-CandidateTool`'s install, names the pre-test's package folder as its `globalPackagesFolder`, in place of any
  the consumer's files give. `1.0.0-rc.5` takes it.
- **Why:** a build that restores with that configuration outside the tooling then takes the pre-test's folder, so the
  shared cache never holds a candidate under its release's version. The tooling's own restores pass `--packages`,
  which NuGet reads first. A machine that sets `NUGET_PACKAGES` still restores there, since NuGet reads it before the
  file too.
- **Alternatives:** a warning from a take's restore wherever a cached package came from a source its configuration
  doesn't name, since naming the folder removes the cause, and the warning would read every package's metadata on
  each take.

## The home's first listing is confirmed, and its removal runs from `1.0.0-rc.5`'s checkout

*December 24, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - The maintainer confirmed the home's first `-WhatIf` listing, of December 24, 2026. Its 22 release checkouts,
    `1.0.0-preview.6` to `1.0.0-preview.27`, go. `1.0.0-rc.1`, `1.0.0-rc.3` and `1.0.0-rc.4` stay, since an install
    pins each, and so does `1.0.0-rc.2`, written within the window.
  - The pins folder's `.confirmed` records that word, so each later run removes the release checkouts the home's step
    finds, as [the cleanup's design](proposals/cleanup-design.md#release-checkouts) sets out.
  - The first removal runs from `1.0.0-rc.5`'s released checkout, the first release that carries the home's step, as
    [Dev-Workflows runs its cleanup from a released checkout](#dev-workflows-runs-its-cleanup-from-a-released-checkout)
    keeps. It lists again first, and removes only what that listing names.
- **Why:** none of the 22 has a pin record or holds anything its release doesn't, and every project takes a release
  candidate or later.
- **Alternatives:** running the removal now, from the working tree.

## `1.0.0-rc.5` takes the session's recommendations on its six open questions

*December 24, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 30, 2026, by [Every run that checks a commit runs every job, and `actions/schedule-plan` replaces `actions/reach`](#every-run-that-checks-a-commit-runs-every-job-and-actionsschedule-plan-replaces-actionsreach): a candidate's reach after a rebased landing*

- **Decision:**
  - requests 30 and 31 are answered in `1.0.0-rc.5`, each by a rule in verification and the verifying skill;
  - a candidate counts its reach from the integration run that passed where the landing rebased it over roadmap
    commits, comparing its tree with the commit that passed, found through the landing's record;
  - the work registry lands though its commands take 0.2 to 0.4 seconds a call on the Windows drive read from WSL,
    past the tenth of a second [its design](proposals/work-registry-design.md#measuring-it) allows before the
    maintainer sees the measurement;
  - a later run keeps a remnant in `.removing` that something wrote into after its move, as a fault for the
    maintainer, rather than finish its removal;
  - the gate is measured next on a Dev Drive, where the antivirus scans a file after it's opened, once an
    administrator makes the volume;
  - the cleanup removes a release checkout in the machine's Dev-Workflows home that no project pins: the install
    command records each project's pin, the cleanup removes a checkout that no record and not the machine rules pin,
    the maintainer confirms its first `-WhatIf` listing, and the machine rules grant the removal.
- **Why:** each was the session's recommendation:
  - comparing trees runs only what changed, where requiring the candidate to hold the commit that passed runs more
    after a rebased landing;
  - the registry's time on that drive is the mount's, about 80 ms of it reading a path's spelling folder by folder,
    while a session on Windows or on ext4 takes under 0.1 s and the cleanup's listing is three to four times faster;
  - a remnant written into since its move holds what a process put there, which finishing the removal would lose;
  - a Dev Drive reaches every project's runs, where each lever within the recorded decisions takes under 30 seconds
    off the gate;
  - a checkout no project pins serves no project, and a record of the pins tells it apart.
- **Alternatives:** answering requests 30 and 31 in `1.1.0`; counting a candidate's reach from an earlier pass;
  holding the registry until its commands take under 0.1 s on that drive; finishing a remnant's removal whatever was
  written into it; one MSBuild node for the upgrade command's restores and one PowerShell for a case's release checks,
  ahead of the Dev Drive's measurement; and keeping every release checkout.

## The gate starts its shares in rounds across its parts, six at once

*December 24, 2026 · Decided by the session, building [the gate within two minutes](roadmap.md#progress) · Accepted · In force*

- **Decision:** Modules divides three more shares, of `Remove-Leftover`'s cases and of the integration branch's and
  the release's, and Actions two more, of the release's and a publication's cases and of the documents', the gate's
  and the fill's. The shares start in rounds across the parts: each part's other cases in the first round, then each
  part's named shares in their order, so no part's shares all start ahead of the next part's. The bound stays at six,
  as [The gate runs its parts side by side, in shares, inside its one run slot](#the-gate-runs-its-parts-side-by-side-in-shares-inside-its-one-run-slot)
  set it.
- **Why:** paired full gates on the machine, beside other projects' runs, took 503 and 576 seconds before and 417 and
  360 after. At ten at once they took 438 and 360 seconds, and the documents' check, which runs in the gate's own
  PowerShell beside the shares, rose from about 25 seconds to about 165.
- **Alternatives:**
  - dividing Commands, whose cases take no pattern, and whose one share ends before the longest;
  - starting the shares longest first by their recorded times, which keeps each share's time between runs;
  - a bound of ten.

## The work registry follows the choices of the session that built it

*December 23, 2026 · Decided by the session building [the work registry](proposals/work-registry-design.md) · Accepted · Superseded in part on December 25, 2026, by [The `1.0.0-rc.5` pre-tests' fixes follow the session's choices](#the-100-rc5-pre-tests-fixes-follow-the-sessions-choices): a file named for a secret by a key beside the word public*

- **Decision:** where [the design](proposals/work-registry-design.md) left the choice to its build:
  - the registry is a module of its own, and `Get-WorkItem` sits in the cleanup's module, beside the walk it reads;
  - the native calls that read an item's identity are defined through the runtime's own emitter, which compiles
    nothing;
  - an identity names its file system by the file system's type and its ID or volume serial, so a mount replaced
    under the same path reads as a first read;
  - on a file system whose identities aren't confirmed, a registered item is Uncertain and nothing is written for it.
    A new item gets its record without an identity, and a worktree whose `.sandbox` holds entries stays;
  - the cleanup registers no worktree. A hold on one is honored, and `Get-WorkItem` gives it the state Worktree;
  - `New-WorkItem -Clone` records the clone's references and `HEAD`, and the cleanup counts the commits beyond them;
  - a file is named for a secret by whole words of its name, among data file types alone, up to 64 KB;
  - a reason's date is the local day;
  - the registry's housekeeping deletes only files written before the run started, so a write during the run stays;
  - a record written afresh for a damaged or lost one takes the GUID its newest readable hold names, so the item's
    holds stay its own, whether the cleanup or a command writes it;
  - the cleanup, `New-WorkItem` and `Enter-WorkItem` each replace a stale or damaged record and register the item
    afresh. Each deletes the record only while it's still the one it read, by its GUID or, where it's damaged, while
    it still can't be read, and the cleanup's check after a move counts a hold of the record now as well as one of
    the record its verdict read;
  - `New-WorkItem` removes the folder it made where a later step fails, unless a hold of the item stands, and leaves a
    record it wrote to the housekeeping. A folder another made at the path as it ran stays;
  - a worktree's holds are judged as an item's are, even on a file system whose identities aren't confirmed;
  - `Get-WorkItem` reads git's list of worktrees, so it names a worktree only where git lists it;
  - on macOS, a process's start is read through `ps` in the C locale and UTC;
  - what changed as the run removed it, where it can neither go back nor be renamed, is marked by a `.kept` file
    beside it, and a later run leaves it in place.
- **Why:** each keeps the design's guarantees at the least cost. The emitter defines the calls in milliseconds, where
  compiling them took about two seconds a run under load. A replaced mount, an unconfirmed identity and a worktree
  each read as new or kept, so an uncertain reading never removes an item.
- **Alternatives:**
  - one module for the registry and the listing, which would hold the walk twice;
  - compiling the native calls through `Add-Type`;
  - a reason's date labeled UTC, which leaves the reader to convert it;
  - registering worktrees, whose own rule decides them;
  - keeping an item Uncertain where its record is damaged or lost, which still loses a live hold once a command
    registers the item afresh;
  - copying a lost record's holds under a new GUID, which rewrites holds while their holders run;
  - a time filter on the replacement of a record, which a clock that differs between systems defeats;
  - an identity check before `New-WorkItem` removes its folder, where a standing hold already decides it;
  - reading git's own files for its worktrees, rather than its list;
  - a process's start as an epoch time on macOS, which its `ps` doesn't give without native calls;
  - stopping the run where an item can neither go back nor be renamed, which leaves it for the next run to remove.

## A heavy run that waited reads the machine again after a random wait before it starts

*December 24, 2026 · Decided by the session, on the batch review of `1.0.0-rc.5`'s first work · Accepted · In force*

- **Decision:** as [The machine's budget](agents.md#the-machines-budget) sets out:
  - a heavy run that waited for room reads the machine again after a random 0, 5, 10 or 15 seconds once it finds
    room, and starts where it still has room. A run that finds room at once starts at once;
  - the wait lasts while the machine is short, however long that is, with its one line saying why;
  - a process started inside `Invoke-HeavyRun` that outlives it keeps the mark, so a host that starts heavy runs of its
    own is started outside the block. Heavy runs in two runspaces of one process share the mark, since the environment
    is the process's, so a session starts its heavy runs from one runspace;
  - `Remove-Leftover` keeps no folder for the heavy run working in it, as no slot names that folder. A leftover's own
    rules keep a folder a run writes to.
- **Why:** runs that wait together read the machine on the same schedule, so they find room in the same five seconds
  and all start, each before the others' load shows. A wait of whole five-second steps lets a later run's reading
  start after an earlier run started, without a hold between sessions.
- **Alternatives:**
  - a limit on the wait, which would start a run on a machine that's still short and slow every run on it;
  - repeating the waiting line, since the window keeps the one line, and the start says how long the run waited.

## The affected set's tooling follows the choices of the session that built it

*December 23, 2026 · Decided by the session building [the affected set](proposals/affected-set-design.md) · Accepted · In force*

- **Decision:**
  - **Dev-Workflows' check map holds one selected check, `Gate`,** whose items are the gate's parts, the documents'
    check among them, so the parts a change reaches run side by side in one run of the gate.
  - **Its select command is a script of its own, `.config/select-parts.ps1`,** which holds which paths reach which
    part, and runs in the caller's PowerShell without importing the module.
  - **`build.ps1 -Part` takes the alias `-Selection`,** the parameter a selected check is given.
  - **A select command is given every changed path but those `noCheck` names and the map itself,** and a check's own
    paths win over `noCheck`.
  - **A wide change leaves out only the checks that made it wide,** so a limited check under its limit still runs.
  - **The passes go in a new file, `.sandbox/gate/check-passes.txt`,** since the old record's lines would read as
    malformed.
- **Why:** a documents check run always would run before the parts rather than beside them, and a check for each part
  would take about three times as long. A select command that imported the module would replace the session's copy of
  it. A second parameter would give the gate two names for one list.
- **Alternatives:** a documents check run always; a check for each part; a `-Path` mode on `build.ps1` for the select
  command; a second parameter beside `-Part`; and leaving out every reached check of a wide change.
- **Supersedes:** in part, [A check's pass on an earlier commit counts where nothing changed since
  reaches it](#a-checks-pass-on-an-earlier-commit-counts-where-nothing-changed-since-reaches-it): its application
  through `./build.ps1 -Since`.

## Heavy runs wait only while the machine is short, and no slot counts them

*December 24, 2026 · Decided by the maintainer, on the session's proposal · Accepted · Superseded in part on December 26, 2026, by [A heavy run starts with 4 GB of memory available where a quarter is more](#a-heavy-run-starts-with-4-gb-of-memory-available-where-a-quarter-is-more): the quarter of the memory a run waits for however much memory the machine has*

- **Decision:** in `1.0.0-rc.5`, as [The machine's budget](agents.md#the-machines-budget) sets out:
  - a heavy run starts once the machine has room: over a five-second reading, its processors were under three-quarters
    busy, and at least a quarter of its memory is available. While the machine is short, the run waits and says once
    why;
  - nothing counts the runs, and nothing is held between sessions, so `Enter-RunSlot`, `Exit-RunSlot`, `Get-RunSlot`,
    `-Count` and the slots' folder go;
  - a heavy run nested in another starts at once. The outer run sets `DEV_WORKFLOWS_HEAVY_RUN` while it runs, which
    its processes inherit;
  - where the load can't be read, the run starts at once and says why;
  - a host's start and a run of several steps run inside `Invoke-HeavyRun`, and the changelog gives the migration.
- **Why:** on December 24, 2026, all four slots were held by other projects' runs while the machine stood at 54% of its
  processors, so a run waited with the machine half idle. A slot caps the runs whatever the machine can take, and holds
  its place while its run sits idle. The machine's own load is what a run waits on.
- **Alternatives:**
  - keeping a count beside the load, which keeps the wait the count makes;
  - spacing the starts through a shared file, which is a hold between sessions again. A run that starts beside another
    shows in the next run's reading;
  - waiting on a run nested in another, which would wait on the load the outer run makes, for as long as it runs.
- **Supersedes:** [Heavy runs share three run slots across the
  machine](#heavy-runs-share-three-run-slots-across-the-machine),
  [A heavy run nested in another runs in the other's run slot](#a-heavy-run-nested-in-another-runs-in-the-others-run-slot),
  [A host holds a run slot while it starts](#a-host-holds-a-run-slot-while-it-starts) and
  [`1.0.0-preview.27` exports `Enter-RunSlot` and `Exit-RunSlot`](#100-preview27-exports-enter-runslot-and-exit-runslot).
- **Supersedes:** in part, [`1.0.0-rc.4`'s four designs are approved, with the session's
  recommendations](#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations): the fourth run slot; and
  [The gate runs its parts side by side, in shares, inside its one run slot](#the-gate-runs-its-parts-side-by-side-in-shares-inside-its-one-run-slot):
  the one run slot it takes.

## The work goes faster: speed first, one review for each batch, and lighter records

*December 24, 2026 · Decided by the maintainer, on the session's proposal · Accepted · Superseded in part on December 27, 2026, by [The roadmap shows the open work by its state, and released work leaves it for the changelog, from `1.0.0-rc.7`](#the-roadmap-shows-the-open-work-by-its-state-and-released-work-leaves-it-for-the-changelog-from-100-rc7): the roadmap's statuses, a deferred row's number and the advisory finding on an explanation*

- **Decision:** in `1.0.0-rc.5`, and applied from now on:
  - **The work that makes the rest faster comes first:** heavy runs that wait only for room, the affected set and the
    gate within two minutes, then the release's other work.
  - **Risky changes get one independent review for each batch,** on the integration branch while its run goes. One
    that lands on `dev` on its own joins the next batch, reviewed before the candidate is cut. A change that deletes
    data or touches security keeps its own review before it lands, as
    [Reviewing a change](verification.md#reviewing-a-change) sets out.
  - **A decision entry records a choice that had a real alternative,** as
    [What outlives a session](records.md#what-outlives-a-session) sets out. A step that follows a rule or a
    design takes none.
  - **A roadmap row's status changes when its work starts and when it ends,** and a step between leaves it.
  - **The session lands each fix as it makes it,** rather than holding fixes for a round.
- **Why:** the maintainer found work taking hours to days where a model's step takes seconds. The time went to slow
  checks every later step waits on, a review and a record for each change, and fixes held for a round. Faster checks
  shorten every later step, and a review of a batch reads the same risk once.
- **Alternatives:** a review of every risky change, and a status update for every step.
- **Supersedes:** in part, [A change is reviewed before it lands, by its
  risk](#a-change-is-reviewed-before-it-lands-by-its-risk): a risky change's own independent review before it lands;
  [One roadmap holds where the project stands and what comes next, its status reaching `dev` as it changes](#one-roadmap-holds-where-the-project-stands-and-what-comes-next-its-status-reaching-dev-as-it-changes):
  each change of state committed to `dev`; and
  [Every decision is written into the decision record, for the maintainer to review](#every-decision-is-written-into-the-decision-record-for-the-maintainer-to-review):
  which choices are decisions.

## A candidate's gate runs only what its change reaches, for every project

*December 23, 2026 · Decided by the maintainer · Accepted · Superseded on December 30, 2026, by [Every run that checks a commit runs every job, and `actions/schedule-plan` replaces `actions/reach`](#every-run-that-checks-a-commit-runs-every-job-and-actionsschedule-plan-replaces-actionsreach)*

- **Decision:** for [request 21](requests.md#21-a-candidates-gate-runs-what-its-change-reaches), as
  [the candidate reach design](proposals/candidate-reach-design.md) sets out:
  - a candidate's gate runs only the checks its change reaches, by default in every project;
  - it counts the change from the newest commit the candidate holds that the full-gate workflow passed on;
  - it runs the full gate wherever a reliable base or reach can't be established;
  - the release's packages are always built from the candidate itself;
  - the gate record is always produced for the candidate's exact commit;
  - a dispatched run keeps running the full gate.

  Where that breaks a project, the changelog gives the migration, and the projects it affects adapt.
- **Why:** every project benefits from the improvement when it upgrades, as
  [the defaults decision](#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason) sets out.
- **Alternatives:** taking it up by each project's choice, through `actions/reach`'s `full-branches`, which the session
  recommended to spare a project whose packing reads the reach a break.

## Dev-Workflows gives every project one default, and a setting needs a concrete reason

*December 23, 2026 · Decided by the maintainer · Accepted · Superseded in part on January 2, 2027, by [The engine is built around configurable workflows, and each project configures what it needs](#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs): a setting only for a genuine difference in requirements, with its justification*

- **Decision:** Dev-Workflows establishes one consistent, sensible default for every project, and applies the
  principle to its future decisions:
  - an improved workflow reaches every project when it upgrades;
  - a setting, a switch or an opt-in is added only for a genuine difference in requirements, and each has a concrete
    justification;
  - a break this needs is documented with its migration, and the projects it affects adapt.
- **Why:** preserving an inferior workflow through more configuration is rarely worth its long-term complexity.
  Compatibility is desirable, but the possibility that someone prefers the previous behavior isn't enough on its own.
- **Alternatives:** an opt-in kept only because a project might prefer the old behavior.

## A producer's session pre-tests each consumer on the machine, in a clone

*December 23, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a consumer's pre-test without a session of its own runs in the producer's session, on the machine, in
  a clone of the consumer, as [the session-free pre-test design](proposals/session-free-pretest-design.md) sets
  out.
- **Why:** it needs no new infrastructure and no CI minutes, and reuses the pre-test tooling consumers run today.
- **Alternatives:** running it in each consumer's CI through the automation, which needs a feed CI can read, the App's
  write permission to push a branch, and CI minutes.

## `1.0.0-rc.5` takes request 29 whole

*December 23, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 28, 2026, by [A batch's affected set runs beside its integration run, in `1.0.0-rc.9`](#a-batchs-affected-set-runs-beside-its-integration-run-in-100-rc9): the orchestrator's affected set before CI*

- **Decision:** `1.0.0-rc.5` answers
  [request 29](requests.md#29-each-change-and-each-batch-pass-their-computed-affected-set-before-ci) whole: each
  change and each batch pass their computed affected set before CI, the orchestrator's on the combined result on the
  machine; CI's gates run their independent checks apart and go on after a failure; and a run's budget holds its
  time, warning as a check nears its limit.
- **Why:** a defect found on the machine costs minutes, where one CI finds costs a run to find and another to confirm,
  and the release builds the affected set this rests on.
- **Alternatives:** the guidance alone in `1.0.0-rc.5`, with the CI gates' changes in `1.1.0`; and all of it in `1.1.0`.

## The readable records' details follow the session's choices

*December 23, 2026 · Decided by a session · Accepted · Superseded in part on December 25, 2026, by [Every project meets the documentation standard, with no switch to turn it off](#every-project-meets-the-documentation-standard-with-no-switch-to-turn-it-off): `Complete-IntegrationBranch`'s `-Standard`*

- **Decision:** in building
  [readable records](#readable-records-index-by-area-state-each-entrys-force-and-fail-on-their-objective-checks-at-once)
  from [their design](proposals/readable-records-design.md):
  - **`Complete-IntegrationBranch` rebases the integration branch itself** where `dev` gained commits that change only
    the roadmap, in a temporary detached worktree. It lands the rebased tip on the run that passed once the rebased
    tree differs from the passed one in `docs/roadmap.md` alone and the links' and the standard's checks pass there.
  - **The roadmap's statuses are a mark and a word:** ☑ Released, ☑ On dev, ◐ Designing, ◐ Awaiting approval,
    ◐ Implementing, ◐ Verifying, ☐ Next and ☐ Later, with " · Blocked" after work not done.
  - **A project's history before the roadmap takes one row to a release,** named for its changelog entry's main
    effect and measured between release tags.
  - **`Measure-WorkTime` sums the intervals between consecutive commits by their author times,** the first commit and
    each that follows an interval over an hour counting as a fresh start of 15 minutes, so the time it gives is a lower
    bound.
  - **Deferred and proposed work stay out of the progress table:** a deferred row moves to Deferred, its number left
    unused, and a proposal stays under Proposed until it's agreed.
  - **The sixth advisory finding is an explanation in The work over 100 words.**
  - **An entry's force ends the emphasized line under its heading,** after " · ": In force; Superseded, or Superseded
    in part, optionally "on" its date, "by" a link to the replacement, a part's form naming the part after a colon.
    The replacement gives `- **Supersedes:**`, with "in part," for a part.
  - **An entry's line is its whole first paragraph,** wholly emphasized in single asterisks, so it may wrap. Every
    second-level heading but Index and Decisions by area is an entry, and the check fails one that gives no line.
  - **An entry may give several `- **Supersedes:**` bullets,** each full or in part on its own.
  - **The index's table has one column, Area,** and each area lists bare links, since each entry's line states its
    force.
  - **`Complete-IntegrationBranch` takes the documents check's settings as parameters,** `-Release`, `-LinkBranch`,
    `-PinnedPath`, `-Exclude` and `-Standard`, as the documents action takes them as inputs.
- **Why:**
  - A hand rebase of the integration branch needs a detached worktree and a forced move of the branch, which is never
    checked out, and the command already makes a worktree for the documents check.
  - The statuses keep the features status's stages and the roadmap's Next and Later, so a migration maps each row one
    to one.
  - Dev-Workflows' 31 releases read as 31 rows, 92.2 hours by the rounded rows.
  - A gap over an hour is a break, and the commit after it shows work since a fresh start, as the first commit does.
  - A commit's author time stays through a rebase, a cherry-pick and an amend, where its committer time moves to when
    the history was rewritten.
  - Dev-Workflows' lines wrap at 120 characters, so a line that couldn't wrap would overrun them.
  - A diagram parses on its own, and each roadmap commit passed the whole documents check before it was pushed, so
    only the links and the standard can break where the commits combine. The diagrams' check also needs Node.js and
    npm, which a project's machine may lack.
  - A count of each area's decisions in the index would drift, and no check reads it.
- **Alternatives:**
  - the primary session rebasing by hand before the command, the design's first wording, and the integration run
    repeated after a rebase that brought in roadmap commits alone;
  - the three marks alone, ☑ ◐ ☐, which lose the stage;
  - a count of the decisions in force in the index's table;
  - reading the documents check's settings from the project's workflow, which would parse its YAML;
  - the diagrams' check on the rebased tip, which the design's wording, the documents check, took in.

## An agent runs its checks again where a rebase changed what they read, and passes its computed affected set

*December 23, 2026 · Decided by a session, on [request 29](requests.md#29-each-change-and-each-batch-pass-their-computed-affected-set-before-ci) · Accepted · Superseded on December 30, 2026, by [Dev-Workflows' own candidates take no pre-tests, and an agent runs no checks of its own again after a rebase](#dev-workflows-own-candidates-take-no-pre-tests-and-an-agent-runs-no-checks-of-its-own-again-after-a-rebase)*

- **Decision:**
  - Request 28's point that an agent runs again, after a rebase, only the checks a conflict reached is out of
    `1.0.0-rc.5`, since the project that asked withdrew it in request 29.
    [Landing several agents' work](agents.md#landing-several-agents-work) keeps the step "It runs its checks
    again where the rebase changed what they read." Request 28's other points stand.
  - Dev-Workflows' own agents pass their change's computed affected set before they land, through the gate's
    `-Since`, and again after a rebase that brought anything in. A list of checks never stands in its place, and a
    constraint is reported rather than narrowing a check.
- **Why:** a clean rebase can bring in a change that breaks what an agent built. The project that asked found, in one
  day, five defects that its agents' own affected sets would have caught in minutes.
- **Alternatives:** the withdrawn point, which leaves a clean rebase unchecked until the integration run.

## A candidate's tool folder takes any depth, and a pre-test's package folder stays within 259 characters

*December 23, 2026 · Decided by a session, on a measurement · Accepted · In force*

- **Decision:** `Install-CandidateTool` holds its folder to no path limit. On Windows, a pre-test's package folder holds
  every file to 259 characters, as before.
- **Why:** measured on the .NET SDK 11.0.101 on Windows, with long paths off:
  - a tool whose files reached 339 characters installed and ran through its command;
  - a consumer's build passed with the package's assembly for a target it doesn't build at 266 characters, and the
    package's `.nupkg.sha512` at 262;
  - the build read a package's `buildTransitive` props at 259 characters, and at 260 skipped it without an error and
    passed, its import's `Exists` condition reading false.

  So a build reads imports that fail silently past the limit, and telling the files it reads from the rest means
  reading each project's assets for its targets, for a few characters in the common layout.
- **Alternatives:**
  - holding the package folder only to the files a project's assets name;
  - a key of eight characters, whose collisions the folder's reuse would hide.
- **Supersedes:** in part, [A candidate's tool installs from a plain pack's folder under single versioning](#a-candidates-tool-installs-from-a-plain-packs-folder-under-single-versioning): its check that holds the tool's folder to 259 characters; and
  [A pre-test's packages and a candidate's tool go in the main working tree's `.sandbox`, a folder for each consumer and build](#a-pre-tests-packages-and-a-candidates-tool-go-in-the-main-working-trees-sandbox-a-folder-for-each-consumer-and-build): the limit on a tool's folder.

## A release's timeout under an hour is refused only where the project publishes packages

*December 23, 2026 · Decided by a session · Accepted · In force*

- **Decision:** reading `dev-workflows.json`, a release's `timeoutMinutes` under 60 is refused where the project
  publishes packages, giving `packagesArtifact`, and accepted otherwise.
- **Why:** a registry can take an hour to list a package it accepted, so a shorter timeout fails a release that
  published. A project that publishes no package waits for no registry, and the one known consumer with a timeout of
  10 minutes publishes none. The maintainer's word that `1.0.0-rc.5` closes each gap the features status listed
  covers it, the floor being one of them.
- **Alternatives:** a floor for every project, which would break a consumer that publishes nothing.
- **Supersedes:** in part, [release.timeoutMinutes keeps a project's job
  timeout](#releasetimeoutminutes-keeps-a-projects-job-timeout): its whole number of 1 or more, where the project
  publishes packages.

## `1.0.0-rc.5` takes the affected set, request 21 and pre-tests without a session in each repository

*December 23, 2026 · Decided by the maintainer, on the session's list of the work · Accepted · In force*

- **Decision:** [`1.0.0-rc.5`](#100-rc5-closes-every-loose-end-and-makes-the-work-as-fast-as-it-can-be) carries:
  - every loose end: readable records with one roadmap; requests 26 and 28; the work registry's two steps and the
    gaps it closes; the gate within two minutes under another project's run; a faster `Remove-Leftover` listing;
    the removal of release checkouts no project pins; and each gap the features status lists;
  - the affected set's rule and tooling, from [its approved design](proposals/affected-set-design.md);
  - [request 21](requests.md#21-a-candidates-gate-runs-what-its-change-reaches), a candidate's gate running what its
    change reaches, from a design the maintainer approves;
  - a consumer's pre-test that runs without a session in its repository, from a design the maintainer approves.
- **Why:** the maintainer's aim for the release is the fastest work at the best quality. These three shorten every
  gate, every candidate and every pre-test.
- **Alternatives:** moving `1.1.0`'s other work into `1.0.0-rc.5`: requests 17 to 20, the tip build in two jobs, the
  lowest runtime a project declares tested in CI, and the pre-test configuration built through NuGet's own
  implementation. Each is a new feature rather than a loose end, and leaving them keeps the release within what one
  pre-test round covers.
- **Supersedes:** in part, the release each of these names, what each decided otherwise standing:
  [The affected set's design is approved for `1.1.0`](#the-affected-sets-design-is-approved-for-110),
  [The affected set's rule and tooling wait for `1.1.0`](#the-affected-sets-rule-and-tooling-wait-for-110) and
  [1.1.0 considers consumer verification without a session in each repository](#110-considers-consumer-verification-without-a-session-in-each-repository).

## One roadmap holds where the project stands and what comes next, its status reaching `dev` as it changes

*December 23, 2026 · Decided by the maintainer, on the session's proposal · Accepted · Superseded in part on December 24, 2026, by [The work goes faster: speed first, one review for each batch, and lighter records](#the-work-goes-faster-speed-first-one-review-for-each-batch-and-lighter-records): each change of state committed to `dev` · Superseded in part on December 27, 2026, by [The roadmap shows the open work by its state, and released work leaves it for the changelog, from `1.0.0-rc.7`](#the-roadmap-shows-the-open-work-by-its-state-and-released-work-leaves-it-for-the-changelog-from-100-rc7): the progress table of done and open work, and an explanation for each open item*

- **Decision:** for [readable records](#records-stay-readable-at-size-in-the-release-after-100-rc4), in `1.0.0-rc.5`:
  - **The features status and the roadmap become one document,** the roadmap, which opens with a progress table: a
    row for each piece of work, done and open, with its release, the time a model took or is estimated to take, and
    its state. The time of done work is measured from its history, and an estimate follows that pace. A project that
    estimated a person's time before the work started keeps that estimate in a column of its own.
  - **Below the table, each open item has a short explanation:** what it delivers, where it stands or what blocks it,
    and its links. A done row links its changelog entry, so the document stays short as the project grows. The
    decisions open, the known gaps, and the proposed, deferred and rejected work follow.
  - **While several agents work on an integration branch, the primary session commits each change of state straight
    to `dev`** as it happens: an item started, an agent's work on the integration branch, a block, the work done.
    Agents never edit the table, so only the primary session resolves its rows when the branch rebases.
  - **It's built now,** from [the readable records design](proposals/readable-records-design.md), and
    Dev-Workflows migrates its own records first. Each project migrates when it takes the release.
- **Why:** a large project kept its progress table under 2,225 lines of delivery history, and its status reached
  `dev`, which the maintainer watches, only when an integration branch landed. One table at the top answers where
  the project stands and what comes next at a glance, and two documents tracking progress split that answer.
- **Alternatives:**
  - explaining every item below the table, done ones included, which grows with every release;
  - status changes reaching `dev` only with the integration branch;
  - writing the design only, with building waiting for a separate approval.
- **Supersedes:** in part, [`1.0.0-rc.4`'s four designs are approved, with the session's
  recommendations](#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations): the record keeping the
  name features status.

## `1.0.0-rc.5` closes every loose end and makes the work as fast as it can be

*December 23, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - `1.0.0-rc.5` is the next release. It carries
    [readable records](#records-stay-readable-at-size-in-the-release-after-100-rc4), the release after `1.0.0-rc.4`
    that decision names, with [one roadmap](#one-roadmap-holds-where-the-project-stands-and-what-comes-next-its-status-reaching-dev-as-it-changes).
  - It closes every loose end the project has, and makes the work as optimized and as fast as it can be, at the best
    quality and stability.
  - Dev-Workflows is the standard for all of the maintainer's work.
  - The session lists the work this takes, and the maintainer confirms each item whose recorded decision places it in
    a later release.
- **Why:** the maintainer's word on opening the version.
- **Alternatives:** `1.0.0`, after which every later records change would have to be compatible.

## Readable records index by area, state each entry's force, and fail on their objective checks at once

*December 23, 2026 · Decided by the maintainer, on the session's readability assessment · Accepted · In force*

- **Decision:** for [readable records](#records-stay-readable-at-size-in-the-release-after-100-rc4):
  - **A large decision record's index goes areas first:** a short table of the record's areas at its top, and each
    area's list of titles at its end. In Dev-Workflows' record, a reader reached an old decision in 1.0 screens this
    way, against 2.6 with the whole index at the top.
  - **Every entry states its force,** "In force" included, so an entry read alone says whether it holds. The migration
    generates the line.
  - **The four new objective checks fail the documents check from the release that adds them:** supersession pairs,
    lifecycle consistency, index completeness, and unique identifiers and anchors. A project fixes what they find in
    the commit that takes the release.
  - The session's own choices, which hold unless the maintainer changes them: the index is written by hand and
    verified by the index check, and the advisory finding for where active work's detail lives stays, though it
    found nothing in the measured records.
- **Why:**
  - Areas first keeps a recent decision near the top, at 0.7 screens, and costs a reader who skips the index 0.7.
  - With every entry stating its force, an agent needn't infer that no mark means in force, and a forgotten mark
    can't pass for one.
  - On the measured records, each new objective check found only real problems, and a reliable check costs nothing
    on a record that's right.
- **Alternatives:**
  - the whole index at the top, which moves a recent decision from 1.3 screens to 2.8;
  - marking only the superseded entries;
  - one advisory release before the objective checks fail;
  - generating the index from an area field on every entry, which adds a field and a command for an index whose
    areas and titles are editorial.

## Dev-Workflows' first removal took the approved list and the run logs that became eligible

*December 23, 2026 · Decided by a session, under [the scope decision](#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed) · Accepted · In force*

- **Decision:**
  - The first `Remove-Leftover` removal ran from the released `1.0.0-rc.4` checkout, after a `-WhatIf` there. It
    removed 188 `.sandbox` items: the 174 of the list of December 22, and 14 run logs in `.sandbox/logs` that passed
    the window since. It removed exactly what the `-WhatIf` listed. No branch, worktree or repository was among them,
    nothing in them was named sensitive, and no fault was reported.
  - The 14 are six fast-gate logs with their exit files, the automation sync's output from `1.0.0-rc.1`, and a
    `gh run watch` log of `1.0.0-rc.1`'s candidate run. The session counted the last as a run log under the approval:
    one run wrote it, and it holds that run's output alone.
  - The scope decision is the maintainer's word on the project's first run, so a session now removes what
    `Remove-Leftover` finds, as the machine rules let it.
- **Why:** the scope decision approved the list and these kinds, subject to the final `-WhatIf`, which named nothing
  beyond them and no fault.
- **Alternatives:** stopping the removal for the `gh run watch` log, which holds a CI run's status alone.

## A candidate's tool installs from a plain pack's folder under single versioning

*December 23, 2026 · Decided by a session · Accepted · Superseded in part on December 23, 2026, by [A candidate's tool folder takes any depth, and a pre-test's package folder stays within 259 characters](#a-candidates-tool-folder-takes-any-depth-and-a-pre-tests-package-folder-stays-within-259-characters): its check that holds the tool's folder to 259 characters*

- **Decision:**
  - `Install-CandidateTool` reads a feed with neither a release manifest nor `SHA256SUMS` as a plain pack's folder,
    the one `dotnet pack -o` fills for a producer under
    [`single` versioning](versions.md#individual-package-versions), the default. It installs the NuGet package
    of `-Id` at `-Version` from that folder, and fails before it installs anything where the folder holds no such
    package.
  - A feed with either file is a candidate's, read through its release manifest, so a candidate's feed that lost its
    manifest is refused, whether its digests match or not.
  - The tool's folder takes its key from the SHA-256 of the tool's package where the feed has no `SHA256SUMS`, so each
    build of a candidate at one version still installs into a folder of its own.
  - The check that holds the folder's files to 259 characters on Windows stays. The features status records the gap
    until a measurement shows whether the .NET host runs a tool past that length with long paths off.
  - It's fixed in `1.0.0-rc.4` as a correctness defect, under the exception
    [the scope decision](#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed)
    makes.
- **Why:** request 23's producer is under `single` versioning, so its candidate is a plain pack's folder, with no
  release manifest or digests. The command refused that folder, the feed the request is for.
- **Alternatives:**
  - a release manifest and digests for a producer under `single` versioning, which no step of its release writes;
  - telling a plain pack's folder by its missing manifest alone, which installed from a candidate's feed that lost
    its manifest without checking its digests;
  - lifting the path check from a tool's folder before that measurement.
- **Supersedes:** in part, [A pre-test's packages and a candidate's tool go in the main working tree's `.sandbox`, a
  folder for each consumer and
  build](#a-pre-tests-packages-and-a-candidates-tool-go-in-the-main-working-trees-sandbox-a-folder-for-each-consumer-and-build):
  its key and its `Install-CandidateTool` bullet.

## The modules whose functions take no `-WhatIf` keep a command's `-WhatIf` out

*December 23, 2026 · Decided by a session · Accepted · In force*

- **Decision:**
  - Each of the tooling's modules whose functions take no `-WhatIf` sets its own `$WhatIfPreference` to `$false`. A
    command run through `pwsh -File` with `-WhatIf`, whose preference is then global, reads and checks in those
    modules as its run does, and describes only the changes the command itself makes.
  - The modules that export a function taking `-WhatIf`, `Cleanup`, `Integration` and `Machine`, keep taking it from
    their caller, so a caller's `-WhatIf` or a session's global preference describes their changes. A script or a
    module that takes `-WhatIf` reads a member through a script block, never through `ForEach-Object`'s member form,
    which `-WhatIf` only describes.
  - Two cases keep this: one runs a script through `pwsh -File` with `-WhatIf` and reads each module's preference, and
    one parses every script that takes `-WhatIf` for the member form.
  - It's fixed in `1.0.0-rc.4` as a correctness defect, under the exception
    [the scope decision](#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed)
    makes.
- **Why:** `pwsh -File` runs a script in the global scope, so its `-WhatIf` reached every module. A described run read
  nothing through the member form, and a module's own `New-Item` only described itself: a described
  `Install-Instructions` named an unchanged release workflow as updated, and accepted a publishing address listed
  twice. Within its own module, `Remove-Leftover`'s `-WhatIf` read the remote's branches other than dev as none, so
  its listing could differ from its removal.
- **Alternatives:**
  - rewriting the member form in every module, which leaves the modules' other cmdlets described, and makes a missing
    property throw under strict mode where the member form skipped it;
  - the same preference in every module, which would make a session's global `-WhatIf` remove what `Remove-Leftover`
    only lists today;
  - documenting `pwsh -Command` for a described run, which leaves the fault in the documented way to run a command.

## Request 27 goes into `1.0.0-rc.4`, as a correctness defect

*December 23, 2026 · Decided by a session · Accepted · Superseded in part on December 24, 2026, by [Request 33's time limit goes into `1.0.0-rc.5`, and its watchdog and request 34 into `1.1.0`](#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110): a `release.timeoutMinutes` left out, which gives 120 minutes rather than GitHub's own limit*

- **Decision:**
  - [Request 27](requests.md#27-a-release-whose-packages-a-registry-accepted-passes-however-long-the-registry-takes-to-list-them) is answered in `1.0.0-rc.4`, under the
    exception [the scope decision](#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed) makes for a correctness defect:
    `actions/publish-packages` fails a release whose packages the registry accepted, so a correct release reads as
    failed.
  - A registry lookup for a version the registry accepted waits for its listing for up to an hour, its waits growing
    to five minutes at most and repeating until the hour ends. Its tries and its waits still share one deadline, as
    [A registry lookup ends by one deadline](#a-registry-lookup-ends-by-one-deadline) has it, and a failure names the
    seconds that deadline had. Every other lookup keeps its ten minutes.
  - The hour applies by the lookup's role, `-Accepted`, in every ecosystem: `actions/publish-packages`' check after
    its pushes, and its check after a push answered as a duplicate, since a registry can answer a conflict for a
    version it accepted and doesn't list yet. The release check's lookup of a carried-forward package, the release
    command's and the dist-tag reads keep ten minutes, since a version missing there is a fault an hour would only
    delay.
  - Each package's lookup has its own hour, and a destination's packages are read in turn. Once the first package of
    a destination's set is missing at its hour's end, the rest are read once, as before. The waits add up only where a
    registry lists a release's packages one after another, each late, so a project's `release.timeoutMinutes` gives
    the job at least an hour beyond its pushes, or is left out for GitHub's own limit. A push answered as a duplicate
    waits for its listing among the pushes.
  - An accepted lookup retries a server error or a network failure on the same schedule until its hour ends, so a
    registry that stays down holds the check for an hour at each destination before it fails.
- **Why:** nuget.org listed a release's accepted packages 51 minutes after their pushes. The lookup's ten minutes, set
  to cover as long as nuget.org takes to list a package, failed the release at ten. A release someone has to run again
  by hand is work the tooling exists to spare, and the fix changes one bound before the candidate is cut.
- **Alternatives:**
  - answering it in a later release, which leaves each product's releases to nuget.org's timing, and a rerun by hand,
    until then;
  - ending the publication once its pushes are accepted, and checking the listing in a later job, which changes every
    project's release workflow for a bound the lookup can hold itself;
  - a lookup with no deadline, which leaves a version nuget.org never lists to the job's timeout;
  - the hour for every lookup that expects a version, which gives the release check and the dist-tag reads an hour
    for no reason;
  - the hour for nuget.org alone, which adds a branch by registry that nothing else needs;
  - a separate count of transient failures within the hour, since an accepted lookup retries a server error or a
    network failure on the same schedule until its deadline, and still fails at once on an authentication or a
    configuration error;
  - one hour shared by a destination's set and the publication's duplicates, which threads a deadline through the set
    check and the pushes for a case the evidence doesn't show: nuget.org listed the request's 18 packages together.

## The tooling runs its native commands through one runner, `Invoke-NativeCommand`

*December 23, 2026 · Decided by a session · Accepted · In force*

- **Decision:**
  - `Invoke-NativeCommand` lives in `modules/GitHub.psm1`, beside the git and gh runners, and is exported, so the
    modules, the commands, the watcher and the actions reach it. It runs any command by name, so a test's stand-in
    function of the same name still takes the command's place, and a command that isn't installed fails, naming it.
  - It sets `$PSNativeCommandUseErrorActionPreference` to off and `$OutputEncoding` to UTF-8 without a byte order mark
    as local variables, and switches the console's output encoding to UTF-8 only where it isn't already, restoring it
    in a `finally`. It returns `Code`, `Output`, `ErrorOutput` and `Text`, and writes `-StandardInput` only where
    it's given.
  - With `-ShowOutput`, it writes each line to the host as the command writes it, and still returns every line. The SDK
    locks' restores in CI take it, so a restore's progress, or the point where it hangs, shows in the run's log.
  - `Invoke-GitCommand` builds on it and adds `-c core.quotePath=false`, so git names a path outside ASCII as it is.
    The cleanup's own git runner builds on `Invoke-GitCommand`, keeping `--no-optional-locks` and
    `core.fsmonitor=false`.
  - A failure's message gives the command's own words and its exit code. The watcher's still never shows GitHub's
    words.
  - The actions load the module from their own checkout, as every action does.
  - The publishing actions' `dotnet nuget push`, `npm publish` and `npm --version` keep their own calls. They run only
    in the release and nightly workflows, on Linux runners under the action's own settings, which the caller's
    preferences and console don't reach, and they carry the publishing credentials.
- **Why:** a preference or a code page the caller set changed what the tooling read: a failure stopped on PowerShell's
  own exception rather than the command's words, and a name outside ASCII came back garbled. One runner fixes it in
  one place, and two copies of the encoding handling in `Documents.psm1` go.
- **Alternatives:**
  - a module of its own for the runner, which adds a file and an import for nothing;
  - separate runners for git and gh;
  - resolving the command's path first, which would pass over a test's stand-in;
  - setting `$ErrorActionPreference` too, which nothing needs;
  - the restores calling dotnet directly to keep their output streaming, which would keep a second way to run a native
    command;
  - `-z` on each git caller in place of `core.quotePath=false`;
  - moving the publishing actions' calls in `1.0.0-rc.4`.

## A pre-test's packages and a candidate's tool go in the main working tree's `.sandbox`, a folder for each consumer and build

*December 22, 2026 · Decided by a session · Accepted · Superseded in part on December 23, 2026, by [A candidate's tool installs from a plain pack's folder under single versioning](#a-candidates-tool-installs-from-a-plain-packs-folder-under-single-versioning): its key and its `Install-CandidateTool` bullet · Superseded in part on December 23, 2026, by [A candidate's tool folder takes any depth, and a pre-test's package folder stays within 259 characters](#a-candidates-tool-folder-takes-any-depth-and-a-pre-tests-package-folder-stays-within-259-characters): the limit on a tool's folder*

- **Decision:**
  - `Update-ProductRelease` restores a pre-test into `<main working tree>/.sandbox/packages/<key>`, and
    `Install-CandidateTool` installs a candidate's tool into a folder there too. The key is the first 16 hexadecimal
    characters of a SHA-256 over the consumer's full path and the hash of the feed's `SHA256SUMS`, and a tool's key
    adds its id. The main working tree is the first entry `git worktree list --porcelain` gives. Outside a
    repository, or in a bare one, the folder is in the consumer's own `.sandbox`.
  - A `.consumer` file at the folder's top names the consumer's path on its first line, and a tool's id on its second in
    a tool's folder. `Remove-Leftover` keeps the folder while that path lies in the main working tree or a listed
    worktree, naming the innermost, and while no later pre-test of the same consumer and tool replaced it: among the
    folders naming one consumer and tool, only the one whose `.consumer` file was written last is kept for its consumer.
    Every other folder is removed once the window passes, under every guard. A consumer reads only the folder its latest
    restore or install took, so a consumer kept for good, such as the main working tree or a locked worktree slot, holds
    one folder of each kind rather than one for each candidate. The `.consumer` file is written as the folder is made,
    so a pre-test that fails after that replaces the earlier folder too. Until the consumer's next pre-test restores
    afresh, its last restore reads a folder the cleanup removes once the window passes. An entry of `.sandbox/packages`
    with no such file, and a linked worktree's own `.sandbox/packages`, are kept whole.
  - On Windows, every file a build or the tool can read in the folder is held to 259 characters once the restore or
    the install ends. On the .NET SDK 11.0.101 with long paths off, MSBuild accepts an assembly path of 259 characters
    and fails at 260 with MSB3106. The tool store's lock files, in `.store/.locks`, are passed over, since the .NET SDK
    writes and reads them with long-path support and no build reads them.
  - `Install-CandidateTool` takes the release's repository and version, and reads the feed's manifest for that
    release through `Read-FeedManifest`. It maps every NuGet id in the feed to the feed, and keeps the consumer's own
    configuration files, which `dotnet nuget config paths` lists, for the dependencies' sources and credentials. Its
    configuration is written in `.sandbox/upgrade` and removed after the install. A rerun installs from scratch, and
    a failed install removes its folder.
  - The tool's test gives `NUGET_*`, `DOTNET_CLI_HOME` and the CLI's first-run settings values of its own, so no test
    writes the machine's caches, `PATH` or certificates.
  - Each test that restores or installs into such a folder states the deepest checkout it holds from, 90 characters,
    and fails at once from a deeper one, naming the bound. That covers the gate's and the agents' worktrees and CI's
    checkout.
- **Why:** the folder's place no longer depends on how deep the snapshot worktree sits, and its key keeps consumers,
  concurrent pre-tests and builds at one version apart, as [the scope decision](#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed) requires. A tool installed by
  its path never reaches the tool resolver cache, which maps a version to the build restored first.
- **Alternatives:**
  - the feed and the id alone on `Install-CandidateTool`, which would trust whatever manifest the feed holds;
  - mapping only the tool's id, which misses a tool's runtime-specific packages;
  - the parent of `--git-common-dir` as the main working tree, which is wrong for a repository whose git folder sits
    elsewhere;
  - checking the assemblies' paths alone;
  - keeping a folder only where its consumer is a working tree's root, which misses a consumer in a subfolder;
  - reusing a tool folder that already exists, which could hold another build;
  - reading only the closest `nuget.config`;
  - counting the tool store's lock files, which refuses a working install wherever the consumer's main working tree is
    deeper than about 140 characters;
  - keeping every folder while its consumer is there, which keeps a folder for each candidate a lasting consumer
    pre-tested;
  - a step that removes the folder at the round's end, which a consumer can leave undone, and which can't tell when no
    build reads the folder any more;
  - writing the `.consumer` file once the restore passes, which leaves a failed pre-test's folder without one, kept
    whole for good;
  - shortening the tests' shared scratch folder name instead of the cases' own folders, which every test file's
    convention uses.

## Records stay readable at size, in the release after `1.0.0-rc.4`

*December 22, 2026 · Decided by the maintainer, on the session's assessment of three consumers' records · Accepted · Superseded in part on December 26, 2026, by [A decision record that keeps its old shape fails the documents check, from `1.0.0-rc.7`](#a-decision-record-that-keeps-its-old-shape-fails-the-documents-check-from-100-rc7): that a record kept before the standard may be restructured, and the advisory thresholds for a large record's index and a long table cell*

- **Decision:**
  - **The release:** the release after `1.0.0-rc.4` carries the work, and rc.4's scope stays closed. Each change is
    classified by what it requires. A mandatory improvement that meaningfully benefits the projects' long-term quality
    may break, with a documented migration, rather than the design bending to stay a compatible addition.
  - **Old decision records may be restructured,** keeping identifiers, meaning, rationale, authorship, dates,
    alternatives, supersessions and inbound links. A mechanical restructuring, shown to lose no content, is reviewed
    apart from any editorial improvement, which may simplify wording while keeping the meaning and every material
    qualification. This changes the rule that a record kept before the standard keeps its entries in their form.
  - **A large decision record is navigated by subject:** areas the project chooses for its domain, concise titles and
    links to stable anchors, the index generated or verified from the records so it can't drift. 50 entries is a first
    advisory threshold, and a smaller record may have an index too.
  - **A decision's lifecycle tells implemented from in force:** a decision implemented and later superseded, in full
    or in part, says what still applies and links its replacement, so a reader finds the current rule without its
    history.
  - **A finished delivery history is kept by a link pinned to its last commit,** discoverable from the current
    documents, once its open work, questions, dependencies, lasting rationale and requirements have a home.
  - **Five advisory checks are approved in principle,** with their definitions, thresholds, rationale and false
    positives stated. What can be established reliably, a broken reference, a contradictory state or an invalid
    supersession, is enforced more strongly than a length, and no threshold invites shortening text mechanically.
  - **Readability is the measure:** a reader new to the project finds where it stands, the work under way, what needs
    the maintainer, what's blocked and why, what's next and when, and where the detail lives, within about 30 seconds
    of the rendered overview, and an agent finds it without loading unrelated history. It's measured with
    representative questions against the original and the proposed documents.
  - **Dev-Workflows adopts its own standard,** its decision record among the migration cases.
- **Why:** a record can meet every structural rule and still be hard to read. The assessment found decisions kept in
  table cells without addresses, a roadmap whose future came after its history, and a status mixing finished work,
  inventories and request logs into its overview.
- **Alternatives:** classifying every change as compatible at the design's cost; a flat index of every decision; a
  restructuring that mixes mechanical and editorial changes.
- **Supersedes:** in part, from the release after `1.0.0-rc.4`, [A decision record kept before its form keeps its
  entries](#a-decision-record-kept-before-its-form-keeps-its-entries): a record kept before the standard may be
  restructured. What it decided otherwise stands.

## A pack with no baseline fails unless it's the comparison pack or declares none, and validation runs on every pack

*December 22, 2026 · Decided by Dev-Workflows' session, on [the maintainer's safeguard](#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed) for request 24 · Accepted · In force*

- **Decision:** [Validating from the first release candidate](packages.md#validating-from-the-first-release-candidate)
  gives one `Directory.Build.targets` snippet that:
  - marks the comparison pack by the comparison version, `0.0.0-fingerprint`, which that pass sets as a global
    property;
  - has the release pass declare a package with no previous version through `PackageHasNoBaseline`, where it would
    give the baseline's version;
  - permits unnecessary suppressions in those two alone, and fails every other pack without a baseline, through a
    target added to the SDK's `RunPackageValidationDependsOn`, which runs before validation's own check of its inputs.
    A pack outside a release, such as a CI check's, takes the latest release's baselines, as the release pass does;
  - touches a file that target adds to validation's inputs, so validation runs again on every pack.
- **Why:** the default is the strict case, so only a pack that is the comparison pack or says it has no previous
  version escapes a baseline, and a missing or incomplete baselines file fails the pack. A probe on the .NET SDK
  11.0.101 showed each part catching what it's for:
  - with the snippet, a pack with neither a baseline nor the declaration failed, with or without a suppression file.
    The comparison pack and a declared package passed with baseline suppressions in the file, and a baseline given
    stayed strict, failing an obsolete suppression;
  - with the permit tested on a missing baseline alone, those packs without a baseline passed;
  - without the touched file, a pack that added a baseline, or moved it from one version to another, over the same
    build output passed a break the clean pack failed. With it, both failed. The comparison pass followed by the
    release pass over the same build output failed the break either way, since the version recompiles the assembly,
    so the touched file is what makes it hold where nothing recompiles.
- **Alternatives:**
  - a stamp holding the baseline's identity, rerunning validation only when it changes: it has to name every input
    that decides the result, a replaced baseline file included, to save the few seconds a validation takes;
  - removing the SDK's own record of a pass, which has a private name;
  - a clean build before each pass, which the maintainer's decision rules out as the only guard;
  - marking the release pass rather than the comparison pack, which would let any other pack, one run by hand
    included, pass without a baseline;
  - letting a pack outside a release declare `PackageHasNoBaseline`, or count as the comparison pack, which is the
    missing baseline the guard rejects for a package that has a previous version.

## `1.0.0-rc.4` closes its scope with the shared runners and requests 23 and 25, and starts once they've landed

*December 22, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - **Package validation:** the session's decision stands: one `CompatibilitySuppressions.xml`, validation on
    throughout the comparison pass, and a strict release pass that still fails an obsolete suppression. Only a
    comparison pack and a package with no applicable previous version take the permit. A package that has a previous
    version fails its release validation where its baseline is missing or can't be established, so a missing
    baseline never turns a release pack into one that permits unnecessary suppressions. A changed baseline never
    reuses an earlier pass, also where the comparison pass and the release pass run in one job. The SDK's behaviors
    the documents rely on are stated as limits of the SDK version tested.
  - **The shared git and gh runners:** the tooling reads a native command's exit code, and keeps a genuine failure's
    diagnostic, exit code and context, whatever the caller's `$ErrorActionPreference` and
    `$PSNativeCommandUseErrorActionPreference`. A missing command is a failure. Git's and gh's input and output are
    read and written as UTF-8 whatever the console's code page, and the caller's settings are restored after success
    and failure. One implementation serves every module, and the cleanup's safety restrictions stay.
  - **Request 23:** a consumer's pre-test of a .NET tool installs the candidate through `dotnet tool install
    --tool-path` into a folder that tells apart builds at the same version. It installs the exact package and version
    from the candidate's feed, keeps the sources its dependencies need, runs the executable by its resolved path, and
    leaves the consumer's tool manifest, its tool installations and the machine's tool resolver cache as they were, so
    the published package installs and runs as before.
  - **Request 25:** a compatible fix. The restore takes a shorter folder, under the tooling's control and outside the
    snapshot worktree's own `.sandbox`, which keeps consumers, concurrent pre-tests and candidates at one version apart.
    It keeps the digests' check and the consumer's own package cache, holds the packages for the whole pre-test, and is
    released after it, never while a consumer needs it. A path past Windows' limit fails the restore, naming the
    package, the path, its length and the limit, without relying on the machine's long-path policy.
  - **The first removal:** the 174 items of the list of December 22, subject to a final `-WhatIf` from the released
    `1.0.0-rc.4` checkout. Beyond them, items that become eligible before the removal: the tooling's run logs, their
    exit files, and completed test folders whose content is shown to be the tests' alone. Each was made before the
    release, passes the window and every guard, and holds nothing sensitive and no unsaved work, with no fault. A
    folder's place under `tmp` or its name alone shows nothing. Anything else, or a fault, stops the removal for the
    maintainer. The approval reaches no repository, worktree, branch, other scratch folder or unknown file.
  - **The scope:** these are `1.0.0-rc.4`'s last additions. Later enhancements, refactorings and unrelated requests go
    to later releases, unless they show a correctness, safety or release-blocking defect. The work registry and the
    file system's case stay after `1.0.0-rc.4`.
  - **The release:** `1.0.0-rc.4` starts, with no further word, once this work has landed on `dev`, taken its
    independent review and passed its checks and the full gate in CI. Every known consumer pre-tests the candidate. The
    project that asked for requests 22 and 24 verifies them, a .NET tool consumer verifies request 23 with two builds at
    one version, the consumer that reported request 25 verifies it in its own snapshot worktree on Windows, and the
    shared runners are run under the preferences and code pages they're for. Only the candidate those checks verified
    is published.
- **Why:** a missing baseline that passes silently would release a break unseen. A preference or a code page the
  caller set shouldn't change what the tooling reads. A pre-test that runs an earlier build, or a folder the consumer's
  own layout can't hold, gives no evidence about the candidate. Closing the scope lets the release finish.
- **Alternatives:** further additions to `1.0.0-rc.4`.
- **Supersedes:** in part, [A pack without a baseline permits unnecessary suppressions, and the comparison pass takes
  none](#a-pack-without-a-baseline-permits-unnecessary-suppressions-and-the-comparison-pass-takes-none): which packs
  the permit reaches, and the clean build that stood in for validation that can't be reused. What it decided otherwise
  stands.

## A standing decision can approve the breaks before a first stable release, and packages can be validated from the first release candidate

*December 22, 2026 · Decided by the maintainer, on [request 24](requests.md#24-a-release-candidate-before-a-projects-first-stable-release-breaks-wherever-a-better-design-calls-for-it) · Accepted · In force*

- **Decision:**
  - A project's maintainer may record a standing decision that the project's release candidates before its first
    stable release take deliberate breaks. It's the explicit decision each break within its scope needs, so no such
    break needs an approval or an entry of its own.
    - Each break still meets [Breaking changes](versions.md#breaking-changes), passes its checks and takes the
      independent review.
    - A significant architectural decision is still recorded, whether or not it breaks anything.
    - The decision ends when the project publishes its first stable release, and grants no exception to the stable
      rules.
    - A project without one decides each break.

    [A standing decision before the first stable release](versions.md#a-standing-decision-before-the-first-stable-release)
    states it.
  - Validating packages from the first release candidate is a compatible addition, recommended for a project that
    publishes NuGet packages and required of none. An intentional break passes it through the package project's
    `CompatibilitySuppressions.xml`, one suppression to each documented break, removed once the package's baseline
    holds the change.
    [Validating from the first release candidate](packages.md#validating-from-the-first-release-candidate) states
    it, with the validator's limits.
  - `1.0.0-rc.4` carries both, and its consumers' pre-tests cover them. No consumer migrates. The project that asked
    keeps its validation as it is, and may record its standing decision. The decision approves their content alone,
    and starts no release.
- **Why:** before the first stable release, correcting a poor design costs consumers one migration, while keeping it
  costs every later consumer and maintainer. A release candidate is still meant to be fit for release, so each break
  it takes is deliberate, justified, documented and verified. Validating from the first release candidate shows a
  break in the release candidate that makes it.
- **Alternatives:** a decision for each break in every project, which the session recommended; and early validation
  required of every project, which would have been a breaking change for each one that publishes NuGet packages.
- **Supersedes:** in part, [A break is deliberate, and a release candidate takes one only on the maintainer's
  decision](#a-break-is-deliberate-and-a-release-candidate-takes-one-only-on-the-maintainers-decision): its point
  that each break in a release candidate is made on the maintainer's explicit decision, which before a project's first
  stable release a standing decision meets. What it decided otherwise stands.

## A pack without a baseline permits unnecessary suppressions, and the comparison pass takes none

*December 22, 2026 · Decided by Dev-Workflows' session, on its probe of request 24 · Accepted · Superseded in part on December 22, 2026, by [`1.0.0-rc.4` closes its scope with the shared runners and requests 23 and 25, and starts once they've landed](#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed): which packs the permit reaches, and the clean build that stood in for validation that can't be reused*

- **Decision:** a project that validates from its first release candidate:
  - permits unnecessary suppressions in a pack without a baseline, and only there;
  - gives the comparison pass no baseline;
  - validates against a baseline from a clean build.

  [Validating from the first release candidate](packages.md#validating-from-the-first-release-candidate)
  states these.
- **Why:** the maintainer's decision has a pack without a baseline, the comparison pass included, keep working where
  the suppression file holds baseline suppressions. A probe on the .NET SDK 11.0.101 showed:
  - such a pack fails with "Unnecessary suppressions found", and passes where it permits them. A pack with a baseline
    still fails an obsolete suppression, given by its version or by its path, where the permit's condition tests
    both. Tested on the version alone, the permit let an obsolete suppression pass against a baseline given by path;
  - the comparison pass, given a baseline, fails as CP0003, since its assemblies carry version 0.0.0.0 where the
    project doesn't set it;
  - validation runs again only where the package's inputs or its suppression files changed. So a pack that added a
    baseline after a passing pack of the same inputs passed a break, and failed it from a clean build.
- **Alternatives:** a second suppression file for the baseline suppressions, read only with a baseline, which splits
  the one file the maintainer's decision names and the one file generation writes; and turning validation off in
  the comparison pass, which the decision rules out.

## The review of the cleanup's git fixes settles what the run's read of the remote holds

*December 22, 2026 · Decided by Dev-Workflows' session, on the independent review of the two git fixes `1.0.0-rc.4` waits for · Accepted · In force*

- **Decision:**
  - A tracking reference shows nothing where it's symbolic, or where any source a refspec names for it is one a
    negative refspec leaves out, as
    [the cleanup's design](proposals/cleanup-design.md#who-removes-leftovers-and-when) states.
  - The cleanup judges by the commits the tracking references held when the run read them, the remote's `dev`
    included, rather than by their names.
  - The cleanup reads git's output as UTF-8 whatever the console's code page, and writes git's input without a byte
    order mark whatever the session's output encoding. It reads git's exit code itself whatever the session's
    preference for native commands.
  - Where the remote's `dev` is fetched into more than one tracking reference, every branch stays, as where none is.
  - A tracking reference git can't read before the fetch, such as one whose object is missing, keeps every branch and
    worktree, and the run fetches nothing, in the listing and the removal alike. A read of them that fails after the
    fetch keeps every branch and worktree too.
  - The removal reports each tracking reference its prune removed, read from their names alone, even where its fetch or
    a later read failed, and warns where those names can't be read.
  - A failed git command is named by what it wrote to its error stream, where it wrote anything there, and a warning git
    gives as it reads a nested repository's commits keeps the item.
- **Why:**
  - git's prune passes over a symbolic reference and over one with any source left out, so either can hold what the
    remote no longer has. For an exact refspec this is stricter than git, which keeps more.
  - A name is read again when it's used, so the commit it names can differ from the one the run read. Reading each
    name costs git a lookup, about half a millisecond for each on every call, which object IDs avoid.
  - Under a console that reads another code page, a name with a letter outside ASCII read wrongly, and git refused
    it. Under an encoding that writes a byte order mark, git refused the first reference on its input. Under
    preferences that stop at a native command's failure, the run stopped at its first read that expects git to exit
    with an error, such as a read of the stashes where there are none.
  - Two references fetched from `dev` are one more configuration to judge, and keeping every branch is the safe
    reading.
  - The listing's fetch failed on a reference whose object was missing, so the listing kept everything. The removal's
    prune dropped that reference first and went on, so the removal removed what the listing had kept.
  - git prunes before it fetches, so a fetch or a read that failed after the prune left references removed that the
    run didn't report. A name is listed beside a missing object, where a read of the objects fails.
  - A fetch run dry that fails has already listed the references it would prune, which the reason carried. A
    warning read as a commit named the item for commits it may not hold.
- **Alternatives:** counting a reference any of whose sources a refspec doesn't leave out, as the first fix did; taking
  either of two references fetched from `dev` as the remote's `dev`; naming a failed git command by its lines that start
  with `fatal:`, `error:` or `warning:`, which leaves out a cause git reports on other lines, such as the remote's
  refusal.

## A repository inside a `.sandbox` item stays where it holds a commit

*December 22, 2026 · Decided by the maintainer, on the session's question about the evidence that a clone's work is saved · Accepted · In force*

- **Decision:**
  - The cleanup keeps every `.sandbox` item that holds a repository with a commit that any of its references or
    their reflogs reaches, `HEAD` and its own tracking references included, and says why. It counts none of that
    repository's own tracking references as evidence that the commit is saved, as
    [the guard for unsaved git work](proposals/cleanup-design.md#the-guards) states.
  - The cleanup sends no request to a nested repository's remote.
  - The work registry's design investigates clones made as disposable reference copies. Such a clone stays eligible
    for removal only where the tooling can establish that it holds no work of its own. A repository made for
    development, or found without enough known about its purpose and history, stays protected. The design looks
    for a way to tell fetched changes from work made in the repository that doesn't rest on the reflog alone.
  - `1.0.0-rc.4`'s scope doesn't grow for this.
- **Why:** a reflog of fetches alone doesn't show that the remote still holds what it advertised. A commit made in a
  clone can reach its remote from another repository that fetched it from the clone. The clone's next fetch writes
  its tracking reference, and the remote can delete the branch after that. The clone's reflogs then record fetches
  alone, while the commit is saved nowhere else. A few clones kept until someone removes them cost less than a rule
  that can discard work unseen.
- **Alternatives:** counting a clone's own tracking references where its reflogs record fetches alone, which the
  session recommended; counting them all, as before, which leaves a commit that the remote dropped counted as saved;
  fetching a nested repository's remote during the cleanup.

## `1.0.0-rc.4` waits for two git fixes, and the work registry is approved for after it

*December 22, 2026 · Decided by the maintainer, on a review of `1.0.0-rc.4` at 79217bc · Accepted · In force*

- **Decision:**
  - `1.0.0-rc.4` stays held until:
    - the cleanup reads the remote's `dev` from the reference fetched from its `refs/heads/dev`, never from a tracking
      reference's name, and keeps every branch whose verdict reads `dev` where it can't establish it;
    - only the remote references the run read show that work is saved, the same in the listing and the removal, for
      worktrees, missing worktree records and every other place a cached tracking reference stands as that evidence;
    - each fix has regression cases that fail before it and pass after it;
    - the fixes pass an independent review, the affected checks and the full CI gate;
    - a fresh `-WhatIf` list is taken from the final code.
  - Its earlier work stands: the four cleanup fixes, the gap between a branch's last read and its removal, the
    compatibility rule with its three breaking rules, and the other rules as compatible additions. The public contract
    tells a requirement on a project's configuration, files or worktrees from an instruction for how sessions work, and
    the documentation standard stays an optional adoption.
  - The first removal waits for these fixes. A fresh `-WhatIf` from the final code is compared with the 128-item list,
    every difference, newly eligible item and fault is explained, and the list goes to the maintainer. Once
    `1.0.0-rc.4` is released, `-WhatIf` runs again from its released checkout before the approved removal, and nothing
    new is accepted without the maintainer.
  - Every known consumer verifies the candidate against its pinned release, since the release changes the machine
    rules, and uses the new capabilities as consumer verification asks. Forma verifies request 22 and the release's
    departure from it.
  - The [work registry](proposals/work-registry-design.md) is approved as option C, built in two steps after
    `1.0.0-rc.4`: the registration records first, then the holds and the commands. `.keep` stays, and an item's state
    is derived, never stored. Before it's built, its design:
    - tells an identity it confirmed from one it can't, and keeps an item, with a fresh window, where a file system
      changed, a mount was replaced or an identity can't be compared;
    - treats a hold as Uncertain where the run can't tell it observes the hold's PID namespace, rather than ending it;
    - has `Enter-WorkItem` check the record's GUID and the item's identity as it takes a hold, with concurrent cases;
    - says what a second completion records, after completed work is held again;
    - states the extraction into a registered item's subfolder as a limit everywhere it's named.
  - The cleanup resolves each path to the spelling the file system gives and compares exactly, built with the
    registry's first step, with cases on each kind of volume, links and junctions included.
  - The worktree `mermaid-install-race` and its branch are removed once its tree is clean, its branch holds nothing
    unmerged, it holds nothing untracked or ignored worth keeping, and no session uses it. The worktree `linux` is
    removed only where its whole diff, tests, documents and untracked files included, is on `dev`.
- **Why:** under a custom refspec a tracking reference named for `dev` can hold another branch, so a branch could be
  judged against itself and its only copy removed. A stale tracking reference can stand for a commit the remote no
  longer has, and the listing and the removal judged by different sets. The registry exists to protect work that
  writes nothing, which ending a live hold defeats.
- **Alternatives:** starting the release with the two findings open; ending another PID namespace's hold as a stated
  limit, which the session proposed; a first removal on a list taken before the final code; Forma's pre-test alone.
- **Supersedes:** in part, [`1.0.0-rc.4` waits for the cleanup's fixes, and its first removal for a fresh
  list](#100-rc4-waits-for-the-cleanups-fixes-and-its-first-removal-for-a-fresh-list): its hold and its first removal's
  steps. What it decided otherwise stands.

## The cleanup's independent review settles three choices and keeps three points

*December 22, 2026 · Decided by Dev-Workflows' session, on the independent review of `1.0.0-rc.4`'s fixes and its verification · Accepted · In force*

- **Decision:**
  - Three choices in the fixes:
    - `Remove-Leftover` refuses a git older than 2.41, whose `fetch --porcelain` names what a prune would remove
      without removing it;
    - it fetches by every configured refspec that fetches into the remote's tracking references, so it prunes what the
      project's own fetch would prune, and nothing else;
    - a run's start is the earlier of its own clock and the time the file system gives its lock, less a minute.
  - Three points stay as the cleanup has them:
    - a branch can be checked out between the removal's last read of the working trees and the removal itself, the
      gap `git branch -D` has too;
    - the one-run lock holds between Windows and WSL on a Windows drive;
    - the walk that reads an item's times lists a folder as it goes, since a throw inside it releases the folder.
  - A tooling folder replaced under its own name between a worktree's verdict and its move is left to the work
    registry's design, as [the features status](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.4/docs/features-status.md#outstanding-work) records.
- **Why:**
  - An older git has no way to list a prune without making it, and a second way to read the stale set would be a
    second implementation to keep in step.
  - The configured refspecs are the project's own view of its remote. The standard one alone pruned the tracking
    references of a pull request and of a tag, which the project's own fetch keeps.
  - WSL's clock steps back by about a second, and a probe showed a file time on the Windows drive trailing the
    process's clock.
  - Probes showed the lock refusing a second run in every direction across the two systems, and a throw in the walk
    leaving no handle open.
  - The same-name replacement needs an identity for each entry, which the registry designs.
- **Alternatives:** reading the stale set through `ls-remote` for an older git; the standard branch refspec alone; and
  a fixed minute before the process's own start, which a skew between clocks larger than the minute defeats.

## The changelog's categories name what each holds

*December 22, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a changelog entry's eight categories, in this order, are Breaking changes, Security, Added features,
  Changed behavior, Deprecated features, Removed features, Fixed issues and Performance improvements. The template,
  the example, the standard's check and `1.0.0-rc.4`'s own entry use them.
- **Why:** the maintainer finds them better organized, each name saying what its changes are.
- **Alternatives:** the one-word names the design had: Added, Changed, Deprecated, Removed, Fixed and Performance.
- **Supersedes:** in part, [`1.0.0-rc.4`'s four designs are approved, with the session's recommendations](#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations):
  the names of six of the changelog's categories in
  [the documentation standards](proposals/documentation-standards-design.md). What it decided otherwise stands.

## `1.0.0-rc.4`'s other new rules are compatible additions

*December 22, 2026 · Decided by Dev-Workflows' session, on the independent review of the compatibility rule · Accepted · Superseded in part on December 25, 2026, by [Every project meets the documentation standard, with no switch to turn it off](#every-project-meets-the-documentation-standard-with-no-switch-to-turn-it-off): the documentation standard's opt-in*

- **Decision:** each new rule `1.0.0-rc.4` carries beside [its three breaking ones](#100-rc4s-worktree-and-cleanup-rules-are-breaking-changes-kept-mandatory) is a
  compatible addition:
  - the roles, each started through its agent definition, the independent reviewer's restrictions, the briefs and the
    review loop;
  - Fable only on the maintainer's word, and the capacity;
  - keeping compatibility, and breaking it only deliberately;
  - the machine rules' standing permission to remove leftovers, and the removal of a secret written to disk;
  - the documentation standard, which a project adopts when it chooses, with the documents action's `standard` input
    off by default.
- **Why:** each asks a session to work a certain way from then on, and nothing of a project's files, settings or
  worktrees, so a project that met the rules before still meets them. The agent definitions arrive with the install
  a project runs to take a release, as its skills do.
- **Alternatives:** counting them as breaking changes, which would give each a migration with no step.

## Landing an integration branch moves the local `dev` too

*December 22, 2026 · Decided by the maintainer, on the session's proposal · Accepted · In force*

- **Decision:** `Complete-IntegrationBranch` fast-forwards the local `dev` once it has moved the remote's, in the
  working tree that has it checked out, or as a branch where none has. The local `dev` stays, and a warning says
  why, where that working tree holds a change to a tracked file or an ignored file the landing would overwrite, where
  a working tree is rebasing `dev` or bisecting from it, or where the local `dev` holds a commit the landed one
  doesn't.
- **Why:** a session loads its rules from the main checkout, so a checkout left behind gives the next session older
  rules. Dev-Workflows' own main checkout stood 53 commits behind `dev` after rc.4's content landed, showing the
  documents in their old structure and loading rc.3's project rules.
- **Alternatives:** leaving the local `dev` to each session, as the command's help said, which left that checkout
  behind.

## `1.0.0-rc.4` waits for the cleanup's fixes, and its first removal for a fresh list

*December 22, 2026 · Decided by the maintainer, on a review of the cleanup · Accepted · Superseded in part on December 22, 2026, by [`1.0.0-rc.4` waits for two git fixes, and the work registry is approved for after it](#100-rc4-waits-for-two-git-fixes-and-the-work-registry-is-approved-for-after-it): its hold and its first removal's steps*

- **Decision:**
  - `1.0.0-rc.4` is held until:
    - the compatibility rule is revised and its breaking changes are documented;
    - the cleanup's four defects are fixed:
      - `-WhatIf` prunes under `fetch.prune` or `remote.<name>.prune`;
      - the real run's fetch prunes local tags;
      - a local branch's removal doesn't check its tip atomically;
      - a moved worktree's check leaves out its `.sandbox`;
    - the features status's stale question on the trial's runners is corrected;
    - an independent review is done;
    - the affected checks and the full CI gate pass;
    - the consumers the release affects verify its candidate, before it's published.
  - The first `Remove-Leftover` removal waits for those fixes. A fresh `-WhatIf` list from the final code is compared
    with the 128-item list of December 22. Each difference, newly eligible item and fault is explained, and only then
    does the list go to the maintainer. The removal still runs from a released checkout.
  - The status-change time on Linux and macOS, which the maintainer approved, waits for the design of a work registry,
    which records each `.sandbox` item's lifecycle. The design is presented, with its alternatives, before anything of
    it is built.
- **Why:** the first approval gives standing permission for later runs, remote branches included, so the cleanup needs
  more confidence than the first list's old logs and notes suggest. A registry could replace the timestamp handling
  for managed work, so it's designed before more is built on timestamps.
- **Alternatives:** starting the release with the defects known, and approving the first list now, both of which the
  session proposed.

## A break is deliberate, and a release candidate takes one only on the maintainer's decision

*December 22, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 22, 2026, by [A standing decision can approve the breaks before a first stable release, and packages can be validated from the first release candidate](#a-standing-decision-can-approve-the-breaks-before-a-first-stable-release-and-packages-can-be-validated-from-the-first-release-candidate): its point that each break in a release candidate is made on the maintainer's explicit decision, which before a project's first stable release a standing decision meets*

- **Decision:**
  - Compatibility is a strong preference. A project keeps its breaking changes few. It breaks where keeping
    compatibility would add complexity nothing else needs, keep a design it no longer holds correct, or block a
    meaningful improvement. It adds no option, compatibility layer, legacy implementation or setting only to keep a
    decision it no longer holds.
  - Each break:
    - says what changes and why;
    - names the consumers it affects;
    - gives its migration;
    - updates the documents and the decision record;
    - is verified against the consumers it affects.

    A project that takes a release adapts to what it requires.
  - Release candidates:
    - compatible fixes and additions stay the default;
    - a break is the exception, made on the maintainer's explicit decision with its migration;
    - each capability holds the same promise from the release candidate that adds it;
    - the first stable release adds nothing beyond what its release candidates exercised;
    - stable releases follow Semantic Versioning.
  - Dev-Workflows and every project that follows it apply this. [Stages](versions.md#stages) and
    [Breaking changes](versions.md#breaking-changes) state it, and the project rules carry it. `1.0.0-rc.4`
    carries it, answering [request 22](requests.md#22-a-release-candidate-takes-compatible-additions).
- **Why:** compatibility serves consumers, while an option or a compatibility layer kept only for a decision no longer
  held costs every later change. Given its migration, a project that takes a release can adapt to it.
- **Alternatives:** a release candidate that never breaks, which the entry this one supersedes decided.
- **Supersedes:** [A release candidate takes compatible additions, and Dev-Workflows' own releases follow
  it](#a-release-candidate-takes-compatible-additions-and-dev-workflows-own-releases-follow-it).

## `1.0.0-rc.4`'s worktree and cleanup rules are breaking changes, kept mandatory

*December 22, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** three project rules stay mandatory, each a deliberate break under [the rule for breaking
  changes](#a-break-is-deliberate-and-a-release-candidate-takes-one-only-on-the-maintainers-decision):
  - a linked worktree never checks out a permanent branch;
  - a long-lived worktree slot is locked;
  - a session runs `Remove-Leftover` as it starts, under the first removal's approval and the guards.

  The changelog's Breaking changes gives each one's migration, as
  [the cleanup design](proposals/cleanup-design.md#compatibility) sets out.
- **Why:** they give every project one way of working with worktrees, keep a worktree from holding a permanent branch,
  and keep a long-lived slot from being removed. The contract counts a rule that leaves a project out of compliance
  as a break, whether or not a check refuses it.
- **Alternatives:** counting them as compatible additions, which the session proposed; and an opt-in for them.
- **Supersedes:** in part, [`1.0.0-rc.4` carries the standards for documentation and agent work, the documentation structure and cleanup](#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup):
  its point that each piece arrives as an addition, for these three rules. What it decided otherwise stands.

## A moved worktree is read again with its `.sandbox`, and the cleanup keeps four of its reviews' points

*December 22, 2026 · Decided by the maintainer, on a review of the cleanup · Accepted · In force*

- **Decision:**
  - A worktree's check after it's moved aside reads its `.sandbox`, past the changes the run made there itself, as
    [the guards](proposals/cleanup-design.md#the-guards) set out. A file made or written there after the run
    started keeps the worktree, and so does a new `.keep` file, repository or worktree. Where the read can't tell the
    run's own changes from another process's, the worktree stays.
  - Four points stay as the cleanup has them:
    - the one-run lock in the main working tree's `.sandbox/.removing`;
    - a read-only file on a volume without the delete that passes over the read-only attribute stays, with a warning;
    - on Windows, an item's time reads the creation time the system records, even where an archiver restored it;
    - a worktree moved by hand is matched to this repository's record by the name its git folder ends in.
- **Why:** another session can write in a worktree's `.sandbox` between the run's judgement and its move. A check
  that left out the whole `.sandbox` then removed the worktree with that write. The run's own removals change the times
  of the folders it removed items from, so those alone are passed over. The four points keep the reasons the entry
  this one supersedes gives.
- **Alternatives:** leaving out the whole `.sandbox` after the move, which loses a file written there during the run.
- **Supersedes:** [The cleanup keeps five of its reviews' points as they
  are](#the-cleanup-keeps-five-of-its-reviews-points-as-they-are).

## The cleanup keeps five of its reviews' points as they are

*December 22, 2026 · Decided by Dev-Workflows' session, on the independent reviews of the cleanup's fixes · Accepted · Superseded on December 22, 2026, by [A moved worktree is read again with its `.sandbox`, and the cleanup keeps four of its reviews' points](#a-moved-worktree-is-read-again-with-its-sandbox-and-the-cleanup-keeps-four-of-its-reviews-points)*

- **Decision:** five points the reviews raised stay as the cleanup has them:
  - a worktree's check after it's moved aside leaves out its `.sandbox`;
  - the one-run lock stays in the main working tree's `.sandbox/.removing`;
  - a read-only file on a volume without the delete that passes over the read-only attribute, such as FAT, exFAT or
    some SMB shares, stays, with a warning that names it on each run;
  - on Windows, an item's time reads the creation time the system records, even where an archiver restored it, as
    7-Zip does with `-mtc`;
  - a worktree moved by hand is matched to this repository's record by the name its git folder ends in, even where
    another repository's dead worktree in a `.sandbox` bears that name.
- **Why:**
  - The run's own removals in a worktree's `.sandbox` change its folders' times, so reading them would move back each
    worktree whose `.sandbox` items the run removed. A path written again after the move is caught as a change.
  - Every project that takes the release keeps an ignored `.sandbox`, which already holds the tooling's folders and
    what a run moves aside.
  - Nothing is lost there, the warning reports the failure where it starts, and no volume here can prove a fallback
    that clears the attribute.
  - An archiver restores a creation time only when asked to, and the default extractions give the extraction time.
  - The name match keeps the record of a worktree moved to another depth, or in a project folder renamed, as
    `git worktree repair` matches it. A false match keeps a record and loses nothing.
- **Alternatives:** reading a worktree's `.sandbox` file by file after the move, the lock in the git common directory,
  clearing the attribute of a file with one link where that delete isn't supported, reading the status-change time on
  Windows, and matching only a worktree with relative paths by name, which loses a renamed project's records.

## Dev-Workflows runs its cleanup from a released checkout

*December 22, 2026 · Decided by Dev-Workflows' session, on an independent review's finding · Accepted · In force*

- **Decision:** Dev-Workflows' sessions run `Remove-Leftover` from a released checkout in the machine's Dev-Workflows
  home, as they run the candidate, release and install commands, and never from the working tree. Its `CLAUDE.md`
  says so. Its first removal waits for a release that carries the command, beside the maintainer's word on its list.
- **Why:** Dev-Workflows imports its tooling from its working tree, where the cleanup can be under change, and a
  removal run by code being changed could remove what the released code keeps.
- **Alternatives:** running it from the working tree, as Dev-Workflows' other tooling commands run.

## The standard's check reads the unreleased changelog entry, and every link as the link check reads it

*December 22, 2026 · Decided by Dev-Workflows' session, on an independent review's finding · Accepted · Superseded in part on December 26, 2026, by [Every project's records take the form their templates give, in `1.0.0-rc.7`](#every-projects-records-take-the-form-their-templates-give-in-100-rc7): a published entry without categories left as it is*

- **Decision:** [the documentation standard's check](records.md#the-check) holds the changelog's unreleased
  entry to the categories, with each entry that uses one, rather than the newest entry. The unreleased entry is the
  one that reads *Unreleased*, alone or followed by ` · `, as the release tooling reads it. It reads a link as
  `Test-DocumentLink` does, through one reader of inline and reference links whose label can wrap across lines, and
  it reads a decision's link by the repository's address too. A workflow's `${{ }}` is no
  template placeholder. [The standards design](proposals/documentation-standards-design.md#the-check) states it.
- **Why:** a project whose newest entry was published before it adopted the standard would fail until its next
  release, where the design says a published entry never has to change. A link read one way by one check and another
  way by the other left a wrapped or a reference link unchecked by both.
- **Alternatives:**
  - the newest entry, which fails a published one;
  - a second link reader for the standard, which would drift from the link check's;
  - naming a list before an entry's first category, since an entry's introduction can list the requests it answers
    beside its categories.

## A release candidate takes compatible additions, and Dev-Workflows' own releases follow it

*December 22, 2026 · Decided by the maintainer · Accepted · Superseded on December 22, 2026, by [A break is deliberate, and a release candidate takes one only on the maintainer's decision](#a-break-is-deliberate-and-a-release-candidate-takes-one-only-on-the-maintainers-decision)*

- **Decision:** from a version's first release candidate on, its public contract is protected, as
  [Stages](versions.md#stages) and [Advancing a version](versions.md#advancing-a-version) set out:
  - a release candidate takes compatible fixes and compatible additions: new components, new compatible APIs and new
    optional parameters;
  - existing public APIs, documented behavior and guarantees hold until the next major version, and each addition
    holds them from the release candidate that adds it;
  - a preview may break the contract, with its migration, and a release candidate never does;
  - the stable release adds nothing beyond what a release candidate exercised, and Semantic Versioning applies after
    it.

  Dev-Workflows' own releases follow the same stages. From `1.0.0-rc.1` on, a release changes its rules by compatible
  fixes and additions, and a change that leaves a project out of compliance waits for `2.0.0`. `1.0.0-rc.4` carries
  it, answering [request 22](requests.md#22-a-release-candidate-takes-compatible-additions).
- **Why:** a component a consumer needs ships in a release candidate, rather than waiting for the minor release after
  the stable one. A release candidate still breaks nothing a consumer relies on.
- **Alternatives:** a release candidate that takes compatible fixes alone; and Dev-Workflows keeping its rules frozen
  while the projects it manages add in theirs.
- **Supersedes:** [Dev-Workflows freezes its rules at `1.0.0-rc.1`](#dev-workflows-freezes-its-rules-at-100-rc1).

## The development cycle's and package versions' designs are accepted

*December 22, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 27, 2026, by [Every proposal sits in `docs/proposals/`, and the records trace it, from `1.0.0-rc.7`](#every-proposal-sits-in-docsproposals-and-the-records-trace-it-from-100-rc7): where each goes once accepted*

- **Decision:** [the development cycle design](proposals/development-cycle-design.md) and
  [the package versions design](proposals/package-versions-design.md) are accepted. Each goes to `docs/accepted/` with the
  other accepted designs once Dev-Workflows moves its documents to
  [the documentation structure](proposals/documentation-structure-design.md).
- **Why:** the structure's migration places a design by its recorded approval, and no decision recorded either's,
  while both describe behavior that's built, released and in use.
- **Alternatives:** leaving them at the root of `docs/` until later.

## `1.0.0-rc.4`'s four designs are approved, with the session's recommendations

*December 22, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 22, 2026, by [The changelog's categories name what each holds](#the-changelogs-categories-name-what-each-holds): its names for six of the changelog's categories · Superseded in part on December 23, 2026, by [One roadmap holds where the project stands and what comes next, its status reaching `dev` as it changes](#one-roadmap-holds-where-the-project-stands-and-what-comes-next-its-status-reaching-dev-as-it-changes): the record keeping the name features status · Superseded in part on December 24, 2026, by [Heavy runs wait only while the machine is short, and no slot counts them](#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them): the fourth run slot · Superseded in part on December 27, 2026, by [A merged local branch goes after 24 hours, and a merged remote branch after 21 days](#a-merged-local-branch-goes-after-24-hours-and-a-merged-remote-branch-after-21-days): the window for branches*

- **Decision:** the four designs `1.0.0-rc.4` builds are approved:
  [the documentation structure](proposals/documentation-structure-design.md),
  [the documentation standards](proposals/documentation-standards-design.md),
  [agent work](proposals/agent-work-design.md) and [cleanup](proposals/cleanup-design.md). With them come
  the session's recommendations on their open points:
  - the record keeps the name features status;
  - the independent reviewer has a shell, which the rules hold to reading, checks and probes;
  - the primary session fixes a finding in work it built directly, unless delegating brings a material benefit, and
    the reviewer verifies the fix;
  - the fourth run slot is built, taken when the processors averaged under three-quarters busy over a 60-second wait
    and a quarter of the memory is free;
  - cleanup runs as each session starts, rather than in the build or the gate;
  - a standing permission lets a session remove what `Remove-Leftover` finds, merged remote branches included, once a
    project's first run, listed with `-WhatIf`, has the maintainer's word;
  - a new machine rule has a session remove a secret it wrote to disk once the step that needs it ends;
  - the window is seven days, and the maintainer's own notes in `.sandbox` move into a kept folder;
  - the release checkouts in the machine's Dev-Workflows home stay outside `1.0.0-rc.4`.

  [The reviewer's model](#the-independent-reviewer-runs-on-opus-and-fable-only-on-the-maintainers-word) is decided
  apart. The session writes each design's implementation plan beside it before building it.
- **Why:** the designs give each recommendation's reason. A release checkout can be judged unneeded only against a
  record of which projects pin which release, which the machine doesn't keep.
- **Alternatives:** what each design turns down, and on the open points: a reviewer without a shell, every fix
  delegated, the fourth slot left unbuilt, cleanup in the build or before each gate, an ask for each item removed, and
  a different window.

## The independent reviewer runs on Opus, and Fable only on the maintainer's word

*December 22, 2026 · Decided by the maintainer, on the agent work design · Accepted · In force*

- **Decision:** in [the agent work design](proposals/agent-work-design.md), the independent reviewer runs on
  Opus, at high effort, or extra high where the review's risk calls for it. Fable is used only in the reviewer's
  cases:
  - the reviews the review policy requires, and security and architecture reviews;
  - investigations of security, of sensitive code and of a regression in sensitive behavior;
  - verifying a fix made for one of its own findings.

  Even then, a session asks the maintainer before using Fable, saying why Opus isn't enough, and an approval holds
  for the task it names. Sensitive code is code whose mistakes are hard to undo or expose something: credentials and
  permissions, releases and publishing, and data migrations, as the session proposed.
- **Why:** Opus at extra high or high effort may well be enough for the issue at hand, so Fable is used where the
  maintainer judges it's needed.
- **Alternatives:** Fable for every independent review and investigation, as the proposal gave it; and reading a
  sensitive review as any risky change's review, as the design's draft did, which made every feature's investigation
  Fable's.

## `1.0.0-rc.4` carries the standards for documentation and agent work, the documentation structure and cleanup

*December 22, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 22, 2026, by [`1.0.0-rc.4`'s worktree and cleanup rules are breaking changes, kept mandatory](#100-rc4s-worktree-and-cleanup-rules-are-breaking-changes-kept-mandatory): its point that each piece arrives as an addition: three of the cleanup's project rules are breaking changes*

- **Decision:** `1.0.0-rc.4` is the next release, and its theme is three pieces of work:
  - the documentation structure, from [its design](proposals/documentation-structure-design.md);
  - both parts of
    [the standards for documentation and agent work](proposals/documentation-and-agent-work-proposal.md): the
    records every repository keeps, and which model does each job, with the context, reviews and capacity that go
    with it;
  - cleanup of what's no longer needed, branches and worktrees included.

  Each is designed and approved before any of it is built. Each arrives as an addition, as `1.0.0-rc.3`'s individual
  package versions did under [the freeze](#dev-workflows-freezes-its-rules-at-100-rc1), and as the standards'
  proposal asks: a project stays in compliance whichever release it follows, and takes each piece up once it takes
  `1.0.0-rc.4`.
- **Why:** the maintainer chose them as the next release's theme. Why each is wanted stands in the decision it
  supersedes.
- **Alternatives:** keeping them for `1.1.0`, after `1.0.0`.
- **Supersedes:** in part, the release named by
  [The documentation structure is proposed now and built in `1.1.0` with the documentation standards](#the-documentation-structure-is-proposed-now-and-built-in-110-with-the-documentation-standards),
  [The standards for documentation and agent work are proposed for `1.1.0`](#the-standards-for-documentation-and-agent-work-are-proposed-for-110),
  [`1.1.0` cleans up what's no longer needed](#110-cleans-up-whats-no-longer-needed) and
  [its extension to branches and worktrees](#110s-cleanup-takes-branches-and-worktrees-and-no-worktree-holds-the-main-checkouts-branch).
  What each decided otherwise stands.

## 1.1.0's cleanup takes branches and worktrees, and no worktree holds the main checkout's branch

*December 22, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 22, 2026, by [`1.0.0-rc.4` carries the standards for documentation and agent work, the documentation structure and cleanup](#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup): its release: it's built in `1.0.0-rc.4`*

- **Decision:** the cleanup [`1.1.0` adds](#110-cleans-up-whats-no-longer-needed) also removes the local branches,
  the remote branches and the worktrees that are no longer needed. A worktree never takes a branch the main checkout
  uses, such as `dev`: it works on a branch of its own, or detached at a commit.
- **Why:** a worktree made on `dev` held it after its one commit landed, so the main checkout couldn't switch to
  `dev` until the worktree was removed. Finished branches and worktrees stay beside the ones in use: Dev-Workflows
  keeps seven worktrees beside its main checkout, and seven local branches merged into `dev` already.
- **Alternatives:** none yet; the design weighs the ways to build it.

## 1.1.0 cleans up what's no longer needed

*December 22, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 22, 2026, by [`1.0.0-rc.4` carries the standards for documentation and agent work, the documentation structure and cleanup](#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup): its release: it's built in `1.0.0-rc.4`*

- **Decision:** `1.1.0` adds cleanup. The build removes what's no longer needed and can be deleted, in `.sandbox`
  above all: sensitive information and other data, and probes, tests, designs and documents that are no longer
  needed. Its design is proposed, and approved by the maintainer, once `1.1.0` opens.
- **Why:** what a session leaves in `.sandbox` stays on the machine after its work ends, sensitive information
  included, and nothing removes it.
- **Alternatives:** none yet; the design weighs the ways to build it.

## rc.3's candidate is cut again once, for the pre-tests' findings

*December 20, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the job timeout, the environment check and the actionlint note land in one batch, with Forma's
  migration line for its own targets, under one review and one replacement candidate. Each consumer renders its
  release workflow from the new candidate and verifies what the batch changes. Its earlier results stand for the
  rest, where the rules let them.
- **Why:** the findings came from the consumers' pre-tests, and one candidate tests them together.
- **Alternatives:** a candidate for each finding.

## The README notes actionlint's diagnostic on queue

*December 20, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the template keeps `queue: max`. [The release workflow](../README.md#the-release-workflow) notes that
  actionlint 1.7.12 reports it as an unexpected key, gives the ignore for that one diagnostic in the release workflow
  alone, and says when the ignore goes.
- **Why:** GitHub accepts the key, which keeps a waiting publication from being cancelled, and a project that lints
  its workflows fails on the template without the ignore. Locali's pre-test raised it.
- **Alternatives:** leaving the note to a later release; changing `queue: max`.

## The release check and the fill hold the environment to its rules

*December 20, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** `actions/release-check` and `actions/fill-check` read the release environment and its deployment
  rules, and refuse, naming the rules to set, unless the environment has deployment rules and each admits the
  default branch or the release tags, `v*`, as [Filling a destination](proposals/publishing-design.md#filling-a-destination)
  sets out.
- **Why:** GitHub creates a missing environment with no rules on the first run that names it, and a rule that admits
  another branch hands that branch the environment's credentials. Reading the rules takes no permission beyond what
  the jobs hold. Forma's pre-test raised it.
- **Alternatives:** stating the rules in the documents alone.

## release.timeoutMinutes keeps a project's job timeout

*December 20, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 23, 2026, by [A release's timeout under an hour is refused only where the project publishes packages](#a-releases-timeout-under-an-hour-is-refused-only-where-the-project-publishes-packages): its whole number of 1 or more, where the project publishes packages · Superseded in part on December 24, 2026, by [Request 33's time limit goes into `1.0.0-rc.5`, and its watchdog and request 34 into `1.1.0`](#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110): GitHub's own limit where it's left out, which gives 120 minutes from that release's template*

- **Decision:** `release.timeoutMinutes`, optional, a whole number of 1 or more, is rendered as `timeout-minutes` on
  each job of the release workflow, as [The release workflow](../README.md#the-release-workflow) sets out. Left out,
  GitHub's own limit applies. A project whose release workflow set a timeout keeps it by giving it as
  `release.timeoutMinutes`.
- **Why:** projects already set a job timeout, and taking the template mustn't take it away, which makes this a
  compatibility fix. Watching runs and cancelling them by hand isn't a lasting safeguard.
- **Alternatives:** keeping `1.0.0-rc.3` as it is and planning the setting for `1.1.0`; one timeout the template
  fixes, since a lookup can wait ten minutes for a package's listing.

## 1.1.0 considers consumer verification without a session in each repository

*December 20, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 23, 2026, by [`1.0.0-rc.5` takes the affected set, request 21 and pre-tests without a session in each repository](#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository): its release: `1.0.0-rc.5` builds it*

- **Decision:** `1.1.0`'s development efficiency work considers how Dev-Workflows supports consumer verification
  without an active AI session in every repository it manages. Whether a project's compatibility can be assessed
  doesn't depend on a development session being available. It's part of
  [the development efficiency work](#development-efficiency-and-maintainer-visibility-support-the-guiding-principle),
  and `1.0.0-rc.3`'s scope stays as it is.
- **Why:** a consumer's pre-test needs a session in its repository. In `1.0.0-rc.3`'s round, DOMQL and DOMQL.NET
  seemed to have none, and the maintainer waived their pre-tests on that, as
  [the decision](#rc3-doesnt-wait-for-domqls-and-domqlnets-pre-tests) sets out.
- **Alternatives:** building it in `1.0.0-rc.3`.

## rc.3 doesn't wait for DOMQL's and DOMQL.NET's pre-tests

*December 20, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** `1.0.0-rc.3` doesn't wait for DOMQL's and DOMQL.NET's consumer pre-tests, whose full form is waived
  for this release. Nexo and Locali, which publish to the same ecosystems, test the candidate. The session checks
  both projects' compatibility from their repositories, changing neither. Each project takes `1.0.0-rc.3` through its
  normal migration and verification when it adopts it.
- **Why:** the session found no session named for either repository, and the consumers that publish the same way
  test the same actions.
- **Alternatives:** holding the release until a session runs in each repository.
- **Review:** the outcome: both were pre-tested after all. Nexo's session, which holds DOMQL and DOMQL.NET too, tested each
  on the candidate, and each passed. The session's check read each project's release workflow, version command,
  packages, destinations and environment, and rendered the candidate's release workflow template with each one's
  values. It found no incompatibility:
  - each project's version command renders into the template and gives the version its current workflow reads;
  - `actions/publish-packages` publishes what each one's steps of its own published: the NuGet package with its
    symbols to nuget.org, and DOMQL's npm package to the npm registry under the dist-tag of its stage;
  - the migration the changelog gives covers the rest: the nuget.org account moves from a repository variable to
    `release.nugetUser`, and each `release` environment, which admits release tags alone, adds the default branch,
    which only the fill needs.

## rc.3's candidate follows a trial of three proofs

*December 20, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** before rc.3's candidate, the trial proves that a release publishes only its changed packages, makes one
  release through the release workflow to the trial's own NuGet and npm registries with their credentials, and fills
  a released version into a destination that lacks its packages. The concurrency group with `queue: max` is verified
  on real GitHub Actions. The remaining stages and scenarios stay covered by the test suite.
- **Why:** the full trial would take three and a half to four and a half hours, mostly waiting on runs, for behavior
  the test suite already covers. These proofs are what only real GitHub Actions and real registries show.
- **Alternatives:** the full trial as designed; `preview.2` alone, which would prove the destinations other than
  GitHub Packages only through the publish script's smoke run, outside the release workflow.

## The fill holds every permission and credential a destination can take

*December 20, 2026 · Decided by the session · Accepted · In force*

- **Decision:** the release workflow template renders the fill job's `id-token: write`, `packages: write` and
  `registry-credentials` wherever it renders the fill, as
  [What the configuration switches](proposals/publishing-design.md#what-the-configuration-switches) sets out. The
  publishing job keeps only the parts its destinations need.
- **Why:** the fill runs from the default branch's workflow, rendered from the default branch's configuration, while
  its destination comes from the candidate's. A release that adds the first destination of a kind, such as a NuGet
  server, refuses until the fill puts its carried-forward packages there, and main takes that configuration only
  through the release. A fill without that kind's credential or permission was refused, so the release could never
  land. The trial found it. A trusted publisher still has to name the workflow for `id-token: write` to reach a public
  registry, so a project that publishes nowhere public stays without a credential for one.
- **Alternatives:** requiring the kind on the default branch before the destination is added, which only the blocked
  release can do; running the fill from the candidate's workflow, already turned down for running the candidate's code
  with publishing rights.

## The trial's registries run for a series, beside its runners

*December 19, 2026 · Decided by the maintainer, on the session's proposal · Accepted · In force*

- **Decision:** the scenario runner starts BaGetter and Verdaccio in the runners' WSL distribution when a series starts,
  saves their storage to `registry-storage` after each scenario, whatever its jobs' outcome, and stops them when the
  series ends. Each series' credentials are the `publish` environment's secret `DEV_WORKFLOWS_REGISTRY_CREDENTIALS`
  while it runs, and the runners start trusting the trial's authority through `SSL_CERT_FILE` and
  `NODE_EXTRA_CA_CERTS`, as [The hosted registries](proposals/trial-repository-design.md#the-hosted-registries) sets out.
  The session creates the trial repository's $0 budgets for Actions and Packages.
- **Why:** the release workflow is exactly the template, which holds no step of the trial's own and passes a registry's
  credential only from the environment's secret. Registries that outlive the jobs are saved whatever a job's outcome,
  cancellation included, which a step inside the job can't promise.
- **Alternatives:** a part of the template for the trial's start and save steps, which every project's workflow would
  carry; the runners' job hooks, which GitHub doesn't document as running when a job is cancelled.
- **Supersedes:** in part, [The trial's interruption is a refusal it sets up, and its registries answer at
  localhost](#the-trials-interruption-is-a-refusal-it-sets-up-and-its-registries-answer-at-localhost): its point on the
  step that saves the storage.

## The fill publishes only by a configuration that gives `publishing`

*December 19, 2026 · Decided by the session · Accepted · In force*

- **Decision:** the fill refuses a configuration commit whose `dev-workflows.json` is missing or gives no `publishing`,
  as [Failing closed](proposals/publishing-design.md#failing-closed) sets out. A release on the public defaults publishes
  as before.
- **Why:** a release's destinations are rendered into its workflow, so a lost `publishing` doesn't match them and is
  refused. The fill's destination is an input with nothing rendered behind it, so a commit that reads as the defaults
  would let it reach a public registry. The fill puts packages at a destination a later configuration adds, so a
  project that fills lists its destinations.
- **Alternatives:** also requiring the default branch's configuration to list the fill's destination, since the
  destination the fill puts packages at is one the candidate's configuration adds, which the default branch doesn't
  list yet.

## Publication and its check run in one step, and each release workflow is Dev-Workflows' template

*December 19, 2026 · Decided by the maintainer, and the template's values, its switched parts, the `destinations` input and the symbols rule by the session · Accepted · In force*

- **Decision:**
  - `publish-packages` publishes to every destination the configuration lists, in one step. It refuses before the
    first publication whatever it can check then, and checks the whole release at each destination afterwards, as
    [One step publishes and checks](proposals/publishing-design.md#one-step-publishes-and-checks) sets out. The separate
    publication check is removed, the fill runs the same step with its one destination, and separate functions of the
    module do each part.
  - Each project keeps its own `release.yml`, rendered from Dev-Workflows' template of the release it follows. A small
    set of values from `dev-workflows.json`'s `release`, each validated by its format, fills it, and four parts are
    switched on only where the project's destinations need them. The install command writes it, and the release
    command, the release check and the fill compare it with the template through one function, as
    [The release workflow is Dev-Workflows' template](proposals/publishing-design.md#the-release-workflow-is-dev-workflows-template)
    sets out.
  - The workflow names its destinations in `publish-packages`' `destinations` input, rendered from the configuration,
    and a run refuses unless the configuration lists exactly those. A lost configuration therefore can't send the
    packages to the public defaults, and a project on the defaults keeps them.
  - The template declares the job's environment, and the environment's deployment rules decide what it admits.
  - A symbols package goes to each NuGet destination whose service index names a symbols publish resource.
- **Why:** nuget.org's trusted publishing validates the called workflow, so a policy would have to name a reusable
  workflow of Dev-Workflows' own rather than the project's. A check inside the step that publishes can't be left out
  or skipped. Comparing the file with a template gives the shape's guarantees without parsing YAML. The workflow's own
  list of destinations is what kept a lost configuration from the public registries, and the comparison keeps it.
- **Alternatives:** a reusable release workflow; a YAML reader of Dev-Workflows' own, and a YAML library installed in
  each release; the publication check as a step of its own; checking the environment through the job's OIDC token,
  which the session proposed; values that carry YAML of their own.

## Each npm version publishes under its own temporary tag, and a run removes every tag the mechanism owns

*December 19, 2026 · Decided by the maintainer, and the ownership rule by the session · Accepted · In force*

- **Decision:** where the stage's tag names a newer version, the version is published under
  `dev-workflows-publish-<version>`. Each run removes every such tag that names its own version, of each npm package of
  the release, whether or not it published the package, and verifies none is left, as
  [npm's dist-tags](proposals/publishing-design.md#npms-dist-tags) sets out. The release and the fill share one
  serialization group. The run-attempt tracking and its reads of GitHub's API are removed.
- **Why:** such a tag exists only once its version is published, so removing it changes nothing another publication
  relies on, in this project or elsewhere, while a concurrency group serializes only one repository's jobs. A
  version's own tag needs no API to say whose it is.
- **Alternatives:** a temporary tag for each run attempt, which the session proposed; removing every tag that carries
  the prefix, whatever it names.
- **Supersedes:** [Every npm publication keeps a newer dist-tag](#every-npm-publication-keeps-a-newer-dist-tag).
- **Supersedes:** in part, [The publishing destinations are built from the third revision, with five
  corrections](#the-publishing-destinations-are-built-from-the-third-revision-with-five-corrections): its last
  correction, on another attempt's temporary dist-tag.

## The trial's spending is held by its $0 budget, and its scenarios keep what only real infrastructure shows

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - The scenario runner no longer works out the shared minutes left, since the trial's jobs run on its own runners.
    The repository's $0 budget stays, with usage stopped at the limit, where GitHub supports it. Each series reports
    the storage its packages and artifacts take. Disposable artifacts expire after a day and are removed at the
    series' end, and the gate records and packages a later release or fill reads are kept, as
    [Spending](proposals/trial-repository-design.md#spending) sets out. The organization's spending policy stays as it is.
  - Module tests establish what holds without real infrastructure. The trial keeps one scenario for each thing only
    GitHub and real registries show, as [Scenarios](proposals/trial-repository-design.md#scenarios) sets out, and runs the
    same template and `publish-packages` as every project.
- **Why:** private packages and artifacts still take the organization's shared storage, while self-hosted runners take
  no hosted minutes. A scenario a module test establishes repeats work and proves nothing new.
- **Alternatives:** the minutes guard; each scenario repeated under both package versionings.
- **Supersedes:** [The trial spends nothing, under a budget of its
  own](#the-trial-spends-nothing-under-a-budget-of-its-own).

## Both checks of the destinations stay, through one implementation

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the release check verifies the carried-forward packages before anything is published, and
  `publish-packages` checks the complete release after publishing. Both compare through one function, so their
  comparison, destination resolution, waits and failure reports can't diverge.
- **Why:** a publication can't be undone, so a missing or wrong carried-forward package has to be found before the
  first package is published.
- **Alternatives:** removing the check before publication, which the session proposed.

## Work starts from the design's requirements and the existing code

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - for `1.1.0`: its design carries these practices into the shared rules, for Dev-Workflows and every
    project, with every rule, skill and design they affect reconciled to them:
    - **before implementing:** the approved design is read for its requirements, constraints, invariants and failure
      conditions, and the existing code for what can be reused, extended or consolidated. A responsibility several
      operations share is put in one place. The test cases are derived from the requirements, independently of the
      implementation and before it, with negative cases, boundaries, interruptions, recovery and interactions between
      features where they apply. A simpler architecture that meets the same requirements is considered first;
    - **while implementing:** related changes are built as one whole, existing code is reused, and no rule, validation or
      reading of configuration is duplicated. Root causes are fixed everywhere they reach, responsibilities stay clear,
      and nothing is added that the requirements don't need: no abstraction, dependency, parser, infrastructure or
      defensive mechanism;
    - **in review and verification:** the combined change is reviewed, and every accepted finding is fixed together, by
      the implementer where that's appropriate. A further review comes only where the fixes bring new risk or invalidate
      the review. The required tests run in turn, every independent failure is collected before a correction round, and
      the verification repeats until the corrected revision passes. A failed prerequisite may stop the tests that depend
      on it, and the others go on;
    - **the preparation is ordinary work:** a working checklist from the approved design, with no new mandatory
      document, approval stage, permanent checklist, report or tool unless a requirement or a demonstrated need calls
      for one.
  - from now on: a session applies these practices wherever today's rules allow, starting with step 5 of
    the publishing work. A staged run still stops at the first stage that fails, and within a stage every independent
    failure is collected.
- **Why:** reviews kept finding what preparation would have: steps built as scripts of their own, rules duplicated,
  tests that shared the implementation's assumptions, and design requirements first noticed in review.
- **Alternatives:** relying on independent reviewers to find the cases preparation should have found.

## Publishing reads the workspace's configuration without checking which repository it is

*December 19, 2026 · Decided by the session · Accepted · In force*

- **Decision:** the publishing configuration is read from `dev-workflows.json` at the top of the workspace's checkout,
  and the repository's name serves its messages alone. The checkout's remote isn't checked against the repository.
- **Why:** a remote's address isn't a reliable identity, through SSH, GitHub Enterprise Server, renames and mirrors, so
  a check would refuse correct runs in every project. A configuration commit that isn't in the checkout already fails,
  and a job that checks another repository out at the top is a change to the project's own workflow, which the
  template's comparison refuses.
- **Alternatives:** checking the remote's address against the repository.

## The trial's jobs run on isolated runners of its own, and its concurrency scenarios don't rest on them

*December 19, 2026 · Decided by the maintainer, and the runners' isolation by the session · Accepted · In force*

- **Decision:**
  - The trial's jobs run on two self-hosted runners in a WSL distribution of their own, isolated from the machine, as
    [Where its jobs run](proposals/trial-repository-design.md#where-its-jobs-run) sets out.
  - The $0 budget scoped to the trial repository alone is approved, and the session sets it before the trial's first
    run.
  - The concurrency scenarios prove that the workflow's concurrency group serializes the publications, whatever
    runners are free: the second publication waits while a runner is idle, and a test commit without the group shows
    them overlap.
  - Three publications at once prove that `queue: max` keeps every pending one.
- **Why:** a series' jobs would otherwise take the organization's shared minutes. One runner alone would serialize the
  publications by itself, so a scenario on it would pass with the group missing. GitHub's default keeps one pending
  run and cancels it when another arrives, which two publications at once can't show.
- **Alternatives:** GitHub's hosted runners for the trial's jobs; and one self-hosted runner, which the session
  proposed.

## Development efficiency and maintainer visibility support the guiding principle

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:**
  - two supporting principles serve [the guiding principle](../README.md#the-guiding-principle), which stays
    as it is. Both apply equally to Dev-Workflows itself and to every project it manages:
    - **Development efficiency:** work is delivered in the least total time that keeps correctness, quality, security
      and reliability, and no verification requirement is lowered for it. Unnecessary work is removed, and related work
      is batched as far as its dependencies, complexity, risk and reviewability allow.
    - **Maintainer visibility:** the progress of long-running work stays visible to the maintainer without the
      maintainer interrupting the session.
  - for `1.1.0`: its design carries these rules, with every rule, skill, design and tool they affect
    reconciled to them:
    - the fast gate runs on the final commit of a related stack, and each commit before it builds on its own and passes
      its affected set, which is designed so it doesn't repeat the same checks another way;
    - every independent failure a run shows is collected before a correction round begins, the failures are fixed
      together, and the required verification is repeated until everything passes;
    - a progress report about every 15 minutes during long-running work: what's done, the current activity, the
      verification's state, what remains, blockers and the time left;
    - an activity that runs well past its estimate, and an inefficiency that recurs, is investigated, and its cause and
      a proposed fix are reported;
    - the tooling times the heavy runs and the visible runs, and their waits for a run slot, by itself, and no record is
      kept by hand for a small activity.
  - from now on: a session applies every practice today's rules already allow:
    - the review comes once the affected set passes, and the fast gate runs once the review's fixes are in;
    - the session that holds the context fixes the reviewer's findings, all together, and a second review reads only a
      fix that's itself risky, by the same reviewer;
    - one independent review covers a batch of related work, of whatever size its dependencies, complexity, risk and
      reviewability allow;
    - the Linux tier runs once for a batch, before it's pushed, and at once for a change about the platform;
    - cases that need the same stand-in share one, such as one stand-in registry, each keeping its own state;
    - progress reports about every 15 minutes start at once, on the maintainer's word.
- **Why:** a step's measured time went mostly to work repeated around its code: a gate run again after the review's
  fixes, fix rounds and second reviews by agents that read the context afresh, a Linux run for each step, and a
  stand-in registry written again in each case. The rules a project may take up wait for a minor release after
  `1.0.0`, as [the freeze](#dev-workflows-freezes-its-rules-at-100-rc1) sets out.
- **Alternatives:**
  - a fixed limit of two steps to a batch, which the session proposed;
  - taking the rule changes into `1.0.0-rc.3`;
  - timing each small activity by hand.

## The release check reads each destination with the inputs it already has, and a credential of its own

*December 19, 2026 · Decided by the session · Accepted · In force*

- **Decision:** `actions/release-check` reads each destination a carried-forward package is compared at as
  [the publishing design](proposals/publishing-design.md#credentials-stay-with-their-destination) sends credentials:
  GitHub Packages with its existing `token` input, and a private npm registry with a new `registry-credentials`
  input, one line to a destination, as `publish-packages` takes it. nuget.org, the npm registry and any other NuGet
  server are read anonymously. Its step reads the credentials and removes them from the
  environment before the check runs anything. A destination that answers without its credential, such as a 401,
  fails the check, naming the address and the answer.
- **Why:** `token` already reads the repository's runs, artifacts and releases, and GitHub Packages takes the same
  token, so a second input would carry the same value. One format for `registry-credentials` lets the release
  workflow give both actions the same secret.
- **Alternatives:**
  - a `github-token` input, as `publish-packages` has, which would hold the same token as `token`;
  - refusing a configured registry before reading it where its credential isn't given, since a registry can let a
    package be read anonymously.

## A `Start-VisibleRun` command runs inside a try, so an error that stops a statement fails the run

*December 19, 2026 · Decided by the session · Accepted · In force*

- **Decision:** `Start-VisibleRun` runs its command inside a try with a catch, as
  [The tooling](../README.md#the-tooling) states. An error that stops a statement anywhere below the command, in a
  script the command runs too, fails the run unless a `try` or a `trap` in the command handles it, whatever
  `$ErrorActionPreference` the command sets. The rest of the command doesn't run, so cleanup that must run belongs
  in a `finally`.
- **Why:** a gate must never pass on a script that isn't found, as `Invoke-HeavyRun { & ./missing.ps1 }` did.
- **Alternatives:** setting `$ErrorActionPreference = 'Stop'` in the run's PowerShell, which stops every
  non-terminating error too and changes more than the defect needs; and leaving the command as it ran, where a
  script that isn't found passes.

## A symbols package isn't compared at its destination

*December 19, 2026 · Decided by the session · Accepted · In force*

- **Decision:** `publish-packages` compares each NuGet package and npm package at its destination by its content, as
  [Every package at every destination](proposals/publishing-design.md#every-package-at-every-destination) sets out, and
  leaves symbols packages out. It reports a symbols push the destination answers as a duplicate as that answer, never
  as a symbols package the destination holds.
- **Why:** a NuGet server has no standard way to read a symbols package back, so there's no copy to compare.
- **Alternatives:** comparing symbols packages through a server-specific API.

## The documentation structure is proposed now and built in `1.1.0` with the documentation standards

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 22, 2026, by [`1.0.0-rc.4` carries the standards for documentation and agent work, the documentation structure and cleanup](#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup): its release: it's built in `1.0.0-rc.4` · Superseded in part on December 27, 2026, by [Every proposal sits in `docs/proposals/`, and the records trace it, from `1.0.0-rc.7`](#every-proposal-sits-in-docsproposals-and-the-records-trace-it-from-100-rc7): `docs/accepted/` and `docs/rejected/` for a document's approval*

- **Decision:** every repository Dev-Workflows manages keeps one documentation structure: general documents at the
  root of `docs/`, `docs/proposals/`, `docs/accepted/` and `docs/rejected/` for a document's approval,
  `docs/templates/` and `docs/examples/` for the shared templates and examples, and filenames that name a document's
  type and subject. It's built in `1.1.0`, as part of
  [the standards for documentation](#the-standards-for-documentation-and-agent-work-are-proposed-for-110) and aligned
  with them, and `1.0.0-rc.3` stays frozen. [Its design](proposals/documentation-structure-design.md) is proposed
  now, an exception to that decision's timing for the proposal alone. Building it waits for `1.1.0` and the design's
  approval. The design:
  - leaves out implementation records, and keeps a plan's retention: a plan retires once its last step lands;
  - has the Documents check validate placement, filenames and internal links, sections included, apart from approval,
    which a document's place never shows;
  - lets each repository migrate and turn the check on in one change when it takes `1.1.0`, through a repeatable
    procedure the release notes give;
  - makes Dev-Workflows the reference, migrating its own documents first.

  Forma was told on December 19, 2026, so it doesn't reorganize its documents in the meantime.
- **Why:** the growing number of designs and plans makes the documents hard to navigate, in Dev-Workflows and above
  all in Forma, and a document's directory should show whether it's proposed, accepted or rejected.
- **Alternatives:** taking it into `1.0.0-rc.3` as an exception to the freeze, and implementation records as a document
  type.

## The trial's interruption is a refusal it sets up, and its registries answer at localhost

*December 19, 2026 · Decided by the session · Accepted · Superseded in part on December 19, 2026, by [The trial's registries run for a series, beside its runners](#the-trials-registries-run-for-a-series-beside-its-runners): its point on the step that saves the storage*

- **Decision:** as [the trial repository design](proposals/trial-repository-design.md) sets out:
  - the interrupted fill's scenario stops the fill by BaGetter refusing its second package, set up for that run alone,
    rather than by cancelling the run;
  - the hosted registries answer at `https://localhost:<port>`, on a runner and on the machine, rather than at a name
    mapped to the loopback address;
  - the trial's local scripts run on Linux, in WSL on a Windows machine, where a process trusts the trial's
    certificate authority through `SSL_CERT_FILE` and `NODE_EXTRA_CA_CERTS`, as a runner's processes do;
  - the step that saves the registries' storage runs whatever the job's outcome, cancellation included.
- **Why:** a cancellation races the fill's end, which a test can't force, while a refusal stops the fill after its
  first package on every run. `localhost` needs no hosts entry, which on the maintainer's machine takes administrator
  rights. .NET on Windows trusts only the system's store of authorities, which a single process can't extend.
- **Alternatives:**
  - cancelling the fill once its first package appears, a race the scenario would sample;
  - trusting the trial's authority in the Windows store, a change to the whole machine, with a key that could stand in
    for any site;
  - running the release command in a container, where the tag can't be signed with the machine's own signing setup.

## The trial spends nothing, under a budget of its own

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded on December 19, 2026, by [The trial's spending is held by its $0 budget, and its scenarios keep what only real infrastructure shows](#the-trials-spending-is-held-by-its-0-budget-and-its-scenarios-keep-what-only-real-infrastructure-shows)*

- **Decision:** the trial has no paid usage. A $0 budget scoped to the trial repository holds it where GitHub supports
  one, and the organization's spending policy stays as it is. The remaining shared allowance is verified before the
  trial runs, each series' compute and storage is reported, and the trial's disposable artifacts are kept a short
  time, as [Spending](proposals/trial-repository-design.md#spending) sets out.
- **Why:** an organization-wide hard limit could interrupt unrelated projects once the shared allowance runs out.
- **Alternatives:** a $0 budget for the whole organization, which the session proposed.

## The publishing destinations are built from the third revision, with five corrections

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 19, 2026, by [Each npm version publishes under its own temporary tag, and a run removes every tag the mechanism owns](#each-npm-version-publishes-under-its-own-temporary-tag-and-a-run-removes-every-tag-the-mechanism-owns): its last correction, on another attempt's temporary dist-tag*

- **Decision:** [the third revision](#the-publishing-designs-third-revision-answers-five-corrections-before-anything-outside-is-created)
  is approved, as the [publishing design](proposals/publishing-design.md) and the
  [trial repository design](proposals/trial-repository-design.md) state it, with BaGetter and Verdaccio hosted in the
  trial's runs as its second destination. No further revision of the whole design is needed. Its implementation and
  acceptance tests take five corrections:
  - **a publication that stops partway keeps what it published:** the interrupted fill's scenario checks that the
    saved storage holds the first package before the fill runs again, and the second run finds and skips that exact
    package;
  - **the release command reaches the hosted registries locally:** the trial's local scripts start the same containers
    from the saved storage, with the same configuration and certificate setup as its runs;
  - **the saved storage holds no secret:** only package data and the metadata that rebuilds the registry,
    authentication made again in every run, no public upstream or mirroring, and images pinned to reviewed versions
    and digests;
  - **a NuGet server's push key goes to the publish resource its own service index names,** on the index's origin,
    rather than to whatever lies under the configured address's path;
  - **another attempt's temporary dist-tag is removed only once that attempt has completed,** as the run attempt
    itself reports.

  Creating the trial repository, its `publish` environment and rulesets, its first commits and its private
  publications is authorized once these corrections are built. Changes to the organization's billing stay outside
  that authorization.
- **Why:** a cancelled job may never save the storage, and a resumed fill would then find nothing to skip. The release
  command checks every destination before it tags, and a name mapped inside a runner can't be reached from the
  machine. Verdaccio's storage holds the secret that signs its tokens, and it proxies the public registry by default.
  A NuGet server's publish resource can sit under another path than its service index. A rerun keeps its run's ID
  with a new attempt number.
- **Alternatives:** another complete revision of the design.

## The publishing design's third revision answers five corrections before anything outside is created

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the architecture of
  [the destinations' revision](#the-publishing-destinations-architecture-is-approved-and-a-revised-design-answers-five-issues)
  and [the permanent trial repository](#the-trial-repository-is-permanent-and-never-reset) are approved. Before any
  outside resource is created, the design takes five corrections:
  - **the trial's series follow the stages:** each series runs a preview, a release candidate and stable releases,
    from `N.0.0-preview.1` to `N.1.0`, and its first commit sets its own starting state, since a new major version
    alone gives no fresh baseline;
  - **each kind of registry authenticates its own way** behind the one credential resolver, `dev-workflows.json`
    unchanged. An npm credential is scoped to its feed's paths, since two organizations' feeds can share a host;
  - **the publication check is mandatory:** the release command and the release check refuse a release workflow that
    doesn't run it after every publication, in a way nothing can skip;
  - **npm's temporary tag is safe under concurrency,** as
    [every npm publication keeps a newer dist-tag](#every-npm-publication-keeps-a-newer-dist-tag) sets out;
  - **the fill runs only from the default branch,** with its credentials kept there, and `publish-packages` and the
    publication check read the configuration at the one candidate commit the fill verified.

  A further scenario publishes two releases of different lines at once.
- **Why:** the series started at `N.0.0`, which the stages forbid. A generic address and token can't express a
  registry's own forms, such as a feed's scoped credentials. The next release may never catch a publication check a
  workflow leaves out. Two publications could remove each other's temporary tag, and a dispatched workflow can run on
  any branch.
- **Alternatives:** creating the outside resources from the second revision.

## Every npm publication keeps a newer dist-tag

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded on December 19, 2026, by [Each npm version publishes under its own temporary tag, and a run removes every tag the mechanism owns](#each-npm-version-publishes-under-its-own-temporary-tag-and-a-run-removes-every-tag-the-mechanism-owns)*

- **Decision:** every npm publication, not only a fill, keeps a newer dist-tag. Where the stage's tag names a newer
  version, the version is published under a temporary tag the run owns, which only that run removes. A project's
  publications are serialized, the dist-tags are read again just before each version is published, and the result is
  verified after. Removing a tag through the npm registry's trusted publishing needs a recent npm and the package's
  permission to manage dist-tags.
- **Why:** a patch of a long-term line, published after a newer line's release, would otherwise move `latest` back.
- **Alternatives:** a rule for fills alone, and one temporary tag shared by every publication.

## The trial uses nothing that costs money

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the trial repository and its destinations use no paid service. Its second destination, where it has
  one, is free: registries hosted in its own runs, or none, with the multi-destination logic proven by Dev-Workflows'
  own tests.
- **Why:** the maintainer doesn't want to pay for the trial.
- **Alternatives:** an Azure Artifacts feed, which the session proposed, and which needs a paid Azure subscription.

## A registry lookup's deadline stops a try still running

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** [a registry lookup's one deadline](#a-registry-lookup-ends-by-one-deadline) stops the whole of a try
  still running when it comes, however its answer is arriving, as
  [Publication](proposals/package-versions-design.md#publication) sets out, and a regression test covers an answer that
  keeps arriving. The lookup has no further timeout to configure.
- **Why:** PowerShell's `-OperationTimeoutSeconds` bounds each pause while an answer arrives, so an answer that kept
  arriving went on past the deadline.
- **Alternatives:**
  - leaving an answer that keeps arriving to a try's own timeouts, as the session proposed;
  - a further configurable timeout.
- **Review:**
  - its implementation approved by the maintainer on December 19, 2026;
  - accepted on review: two narrow cases where the deadline's message names the wrong cause, a stop as the answer's
    JSON is read and a stop as a try's failure is recorded. The lookup still ends at its deadline.
  - added on review: a deterministic test of what each try's stop is armed for, beside the test against a server
    whose answer keeps arriving.

## The publishing destinations' architecture is approved, and a revised design answers five issues

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the architecture the destinations' draft proposes is approved: several destinations for an ecosystem,
  the `publishing` configuration, `npm-registry` in place of `npm`, and an explicit fill, which fills one named
  release's complete set from its original verified artifacts, never rebuilt. A revised design answers five issues
  before any of it is built:
  - **the fill's configuration:** the fill takes the released version that supplies the packages, the verified
    candidate commit whose configuration it reads as data, and the destination to fill, checked against that
    configuration. Its workflow stays on the default branch;
  - **credentials:** a GitHub credential reaches only the GitHub endpoints explicitly trusted, and every other
    registry's credential is resolved on its own, for a redirect and a NuGet service index's resources too, which can
    point to other domains;
  - **the whole set at every destination:** the release checks that every package it needs is at every destination
    configured before it declares success, so a destination the workflow leaves out fails it;
  - **npm's dist-tags:** a fill keeps any newer dist-tag a package has;
  - **single versioning:** under individual versioning, a fill reconstructs the complete set from the verified
    manifest and the releases each package came from, and under single versioning from the named release's verified
    package attachments.
- **Why:** the draft's fill read its configuration from the default branch, which lacks a destination until the
  release that adds it reaches it, and it left credentials, a destination left out, newer dist-tags and single
  versioning without a rule.
- **Alternatives:** building the draft as it stands.

## The trial repository is permanent and never reset

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** [the trial repository](#a-private-trial-repository-tests-the-release-tooling-end-to-end) is a
  permanent private repository, approved in principle. It's never reset:
  - it keeps its signed tags and its release history;
  - each series of tests starts at a new range of versions;
  - its fixture's source is restored through ordinary commits;
  - routine testing deletes no package.

  Beside GitHub Packages, it publishes to a second isolated private destination, which may be a temporary registry
  hosted within the test run. Its scenarios add a configured destination the workflow leaves out, a destination that
  holds the expected version with other contents, a fill of an older release that keeps newer npm dist-tags, a
  destination added on `candidate` before it reaches `main`, a single-versioned release without a manifest,
  credentials kept apart between registries, and a fill interrupted halfway and resumed. A revised design is approved
  before the repository is created or any package is published.
- **Why:** a reset force-pushes `main` and `candidate` and deletes release tags, which the rulesets forbid, and needs
  permission to delete packages, which routine testing shouldn't hold.
- **Alternatives:** resetting the repository between series of tests.

## NuGet's own implementation builds the pre-test configuration from `1.1.0`

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110): its release*

- **Decision:** the pre-test configuration built through `NuGet.Configuration`, as
  [the decision](#the-pre-test-configuration-is-built-through-nugets-own-implementation) sets out, comes in `1.1.0`.
  Its design is proposed once `1.1.0` opens.
- **Why:** the command's own reading matched NuGet's in every case the last review probed, and `1.0.0-rc.3` carries
  request 16.
- **Alternatives:** building it in `1.0.0-rc.3`.

## The lowest runtime a project declares is tested in CI, from `1.1.0`

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110): its release*

- **Decision:** a rule that the lowest runtime version a project declares is one its CI tests is taken up for `1.1.0`.
- **Why:** Dev-Workflows' tooling declared PowerShell 7.0 while its CI tested only 7.6, as
  [the tooling's requirement](#the-tooling-requires-powershell-76-the-version-its-ci-tests) found, and a rule a project
  may take up waits for a minor release after `1.0.0`, as [the freeze](#dev-workflows-freezes-its-rules-at-100-rc1)
  sets out.
- **Alternatives:** taking it into `1.0.0-rc.3`, under the freeze.

## Dev-Workflows' gate keeps its parts in parallel and the upgrade command as it is

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** Dev-Workflows keeps one gate, as
  [Dev-Workflows keeps one gate, within a time budget](#dev-workflows-keeps-one-gate-within-a-time-budget) sets out.
  Its independent parts run in parallel, at most six PowerShells at once, within the one run slot the gate takes, as
  [the gate runs its parts side by side](#the-gate-runs-its-parts-side-by-side-in-shares-inside-its-one-run-slot)
  sets out. The five-minute budget holds, and the two-minute aim stays the goal the gate's speed is improved toward.
  The gate's time is measured in representative runs while other projects work on the machine. The upgrade command
  keeps its MSBuild runs and restores as they are. This supersedes
  [Dev-Workflows' gate runs its independent parts in parallel](#dev-workflows-gate-runs-its-independent-parts-in-parallel),
  which consolidated the command's MSBuild property queries and removed its redundant restores.
- **Why:** the parallel gate took 209 to 217 seconds under load, within the budget. What remains in the command saves
  little or costs correctness:
  - it reads each project's properties and items in one MSBuild run before it changes anything, and reads transitive
    pinning again only for the projects a pin reaches, since only MSBuild tells whether a file the project imports
    turns it off;
  - reading every restore graph in one MSBuild run saved about five seconds over the upgrade cases, while one project
    MSBuild can't read failed the run for every project;
  - the second restore of every target is needed, since a file the command changes reaches projects no restore graph
    names, and a pre-test's last restore applies the consumer's warning settings to every target.
- **Alternatives:** consolidating the command's MSBuild property queries, reading the restore graphs in one run, and
  removing its second restore.
- **Supersedes:** [Dev-Workflows' gate runs its independent parts in
  parallel](#dev-workflows-gate-runs-its-independent-parts-in-parallel).

## The gate runs its parts side by side, in shares, inside its one run slot

*December 19, 2026 · Decided by Dev-Workflows' session, building [the gate's parts run in parallel](#dev-workflows-gate-runs-its-independent-parts-in-parallel) · Accepted · Superseded in part on December 24, 2026, by [Heavy runs wait only while the machine is short, and no slot counts them](#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them): the one run slot it takes*

- **Decision:** `build.ps1` runs the documents' check in the gate's own PowerShell, and each other part's cases in a
  PowerShell of their own beside it, at most six at once, inside the one run slot the gate takes, as
  [the README](../README.md#dev-workflows-releases) sets out. Modules and Actions divide their cases into shares, each
  in a PowerShell of its own, named by patterns of their longest cases' names, and the upgrade command's case of moving
  a consumer is two cases, of a release manifest's consumers and of a candidate's feed, so no one share is the
  longest path. Each part's output is written whole, in the parts' order.
- **Why:** the parts ran in turn, about 468 seconds in all on a quiet machine and about ten minutes under load, past the
  five-minute budget
  [Dev-Workflows keeps one gate, within a time budget](#dev-workflows-keeps-one-gate-within-a-time-budget) sets. Their
  cases share nothing but the machine. Six is the bound from whole gates under the machine's load: 241 s at four,
  206 s at six and 201 s at eight, so past six the time barely moves while the load on the shared machine grows.
  Three runs at six took 209 to 217 s, against 578 to 621 s with the parts in turn.
- **Alternatives:**
  - thread jobs in the gate's own process, since the cases set environment variables, such as git's configuration and
    NuGet's package folder, which every thread of a process shares;
  - dividing a part's cases by their count, which can put the two longest upgrade cases in one share.
- **Review:** Confirmed by the maintainer on December 19, 2026.

## The standards for documentation and agent work are proposed for `1.1.0`

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 22, 2026, by [`1.0.0-rc.4` carries the standards for documentation and agent work, the documentation structure and cleanup](#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup): its release: it's built in `1.0.0-rc.4`*

- **Decision:** the maintainer's proposal of standards for documentation and agent work is taken up for `1.1.0`, not
  `1.0.0-rc.3`. It's kept as the maintainer wrote it, with its templates and examples, in
  [its folder](proposals/documentation-and-agent-work-proposal.md). Its first part proposes the same records,
  headings and update rules in every repository. Its second proposes which model does each job, the context each
  receives, how an independent review runs, and the capacity a session may take beyond the default limits. Each part
  is designed and approved once `1.1.0` opens, before any of it is built.
- **Why:** `1.0.0-rc.3` carries the work already approved, and a rule a project may take up waits for a minor release
  after `1.0.0`, as [the freeze](#dev-workflows-freezes-its-rules-at-100-rc1) sets out.
- **Alternatives:** taking any part of it into `1.0.0-rc.3`.

## The tooling requires PowerShell 7.6, the version its CI tests

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** Dev-Workflows' tooling, its module and the scripts of its actions, its commands and its automation,
  requires PowerShell 7.6, a long-term release Microsoft supports until November 14, 2028. The lowest PowerShell
  version the tooling declares is one its CI tests. The module's manifest, each script's requirement, the documents
  and CI state the same version.
- **Why:** PowerShell 7.4 and 7.5 reached the end of Microsoft's support on November 10, 2026. The tooling declared 7.0
  while only 7.6 was tested, so nothing tested the version it declared, and a registry lookup's bound on a stalled
  answer needs 7.4 or later.
- **Alternatives:**
  - PowerShell 7.4, past its support;
  - keeping 7.0, with a branch for the versions before 7.4.

## Dev-Workflows' gate runs its independent parts in parallel

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded on December 19, 2026, by [Dev-Workflows' gate keeps its parts in parallel and the upgrade command as it is](#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is)*

- **Decision:** Dev-Workflows keeps one gate, as
  [Dev-Workflows keeps one gate, within a time budget](#dev-workflows-keeps-one-gate-within-a-time-budget) sets out. Its
  independent parts run in parallel, a bounded number at once, within the one run slot the gate takes. The upgrade
  command's repeated MSBuild property queries are consolidated, and its redundant restores removed where correctness
  permits. The two-minute aim and the five-minute budget hold, and the gate's time is measured in representative runs
  while other projects work on the machine.
- **Why:** the upgrade command's two cases alone took about four and a half minutes under load, so running the parts in
  parallel may fall short on its own. One gate is simpler to keep than two.
- **Alternatives:**
  - a separate fast and full gate;
  - running the parts in parallel alone.

## A registry lookup ends by one deadline

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a registry lookup ends by one overall deadline, which its tries and waits share, apart from each try's
  own timeout. The changelog states that deadline, and the lookup's tests show it apart from a try's timeout.
- **Why:** the waits for a carried-forward package to be listed added up to 635 seconds, before any try's own time or
  a longer `Retry-After`, where the changelog promised ten minutes.
- **Alternatives:** bounding each wait alone.

## A file an upload left unfinished refuses the release in both release actions

*December 19, 2026 · Decided by the session, on its independent review · Accepted · In force*

- **Decision:** a GitHub release that holds a file an upload left unfinished refuses `release-check` and
  `release-packages` alike, naming the file, until it's removed from the GitHub release, whether the digests were
  attached or not. `New-CandidateFeed` refuses a package or digests left so, and each reader of a release manifest
  refuses a release manifest or its digests left so.
- **Why:** once `release-check` read unfinished digests as not attached, it read the full-gate run's packages and
  passed, where `release-packages` then refused the same release. A file left so holds nothing to read.
- **Alternatives:** `release-check` reading the full-gate run's packages past such a file, which leaves the two actions
  deciding the same release differently.

## Both release actions decide alike that a file is attached

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** one shared function decides whether a GitHub release holds a file the release attaches, and both
  `release-check` and `release-packages` use it. A regression test covers both actions.
- **Why:** `release-check` took `SHA256SUMS` as attached by its name alone, where `release-packages` also needed its
  upload finished, so an interrupted upload led the two to different conclusions.
- **Alternatives:** each action deciding on its own.

## A publishing destination added after releases is filled from their verified packages

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the design of [the publishing destinations](#the-publishing-destinations-have-one-configuration) gives
  an explicit way to fill a destination a project adds after it has released. Each package the current release needs
  is published there at its original version, from the verified artifacts of the release that published it. A
  configuration that's missing or invalid never falls back to publishing to a public registry, the npm publication's
  request for public access included. The maintainer reviews the design before it's built.
- **Why:** under individual package versioning, an unchanged package is carried forward and never published again, so
  a destination added later would lack packages the current release needs.
- **Alternatives:** a new destination holding only what's published after it was added.

## A script sets the encoding it reads and writes

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a script that reads or writes another program's text sets the encoding it uses itself, as
  Dev-Workflows' tooling does. The machine's own settings are left as they are.
- **Why:** an encoding a script sets holds wherever the script runs, where a machine-wide setting holds only on the
  machine that has it, and changes every other program there.
- **Alternatives:** setting UTF-8 for the whole machine, for other projects' scripts.

## The pre-test configuration is built through NuGet's own implementation

*December 19, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the NuGet configuration the upgrade command writes for a pre-test is built through NuGet's own
  configuration implementation, `NuGet.Configuration`, rather than the command's own reading of NuGet's files. Its
  design and the release that carries it are proposed to the maintainer before it's built.
- **Why:** each review of the command's own reading found another place where it read NuGet's files differently from
  NuGet, and NuGet's implementation is what the restore itself reads.
- **Alternatives:** keeping the command's own reading, which matched NuGet's in every case the last review probed.

## Requests 17 to 20 are answered in `1.1.0`

*December 19, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110): their release*

- **Decision:** [requests 17](requests.md#17-a-batch-of-fixes-is-proven-in-two-builds),
  [18](requests.md#18-a-build-outside-ci-stamps-nothing-that-changes-with-each-commit),
  [19](requests.md#19-a-filtered-check-run-builds-once-and-starts-its-hosts-from-that-build) and
  [20](requests.md#20-a-follow-up-goes-to-the-agent-that-did-the-work) are answered in `1.1.0`, beside the affected
  set's rule, worded so:
  - request 17 runs the batch's tests against the commit before it in a snapshot worktree, since putting the fixed
    sources back in the working tree is a restore, which [Permissions](permissions.md#after-asking-the-maintainer)
    leaves to the maintainer's word;
  - request 18 states the practice in the verifying skill, as the way the inner loop's build already on disk stays
    incremental, so no project falls out of compliance;
  - request 19 sharpens the inner loop's filtered run, which already publishes only what its checks need: a host
    starts from the build, and only what a check reads as published files is published;
  - request 20 keeps a failure an agent finds while it works on its items with another agent, so its work isn't held,
    and sends the agent's leftovers and the defects it found back to it once it has reported.

  The asking project agreed to these wordings.
- **Why:** each adds to Verification or Agents, which
  [the freeze](#dev-workflows-freezes-its-rules-at-100-rc1) leaves to a minor release for a rule a project may take up.
- **Alternatives:** answering them before `1.1.0`.

## The resolution check needs no lock record of an npm peer

*December 18, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** `Test-PackageResolution`, and `Update-ProductRelease` after it installs, need an npm lock file to record
  each of the product's packages a `package.json` names in `dependencies`, `devDependencies` or
  `optionalDependencies`, and no peer dependency. A peer the lock file records is checked at its version as any other
  package, as [the package versions design](proposals/package-versions-design.md#consumers) states.
- **Why:** npm installs a peer only as its configuration asks. It leaves out a peer marked optional, and every peer
  where `legacy-peer-deps` is set, so a check that needed a record of each peer failed a consumer that installed as
  configured.
- **Alternatives:**
  - reading `legacy-peer-deps` from the consumer's npm configuration, which npm gathers from the project's, the
    user's and the global `.npmrc` and the environment;
  - leaving out only the peers marked optional, which still fails a consumer under `legacy-peer-deps`.
- **Review:** Confirmed by the maintainer on December 19, 2026.

## A failed restore fails the resolution check

*December 18, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** `Test-PackageResolution` fails each project whose last restore logged an error, naming each error's
  code and package, whether or not the package is one of the product's, as
  [the package versions design](proposals/package-versions-design.md#consumers) states.
- **Why:** a restore that failed resolved part of the project's graph at most. The product's packages the project
  would reach through the package that failed go unrecorded, so the check can't tell which they are.
- **Alternatives:** failing only an error that names one of the product's packages, which passes a project that
  reaches them through the package that failed.
- **Review:** Confirmed by the maintainer on December 19, 2026.

## Request 16's pre-test shows mixed package versions from producer to consumer

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the asking project's pre-test of the `1.0.0-rc.3` candidate runs through isolated trial releases and
  shows:
  1. an initial release, which establishes the baseline;
  2. a later release that changes only some of the packages;
  3. propagation through exact dependency pins;
  4. each unchanged package keeping its published version;
  5. the right dependency versions in the packages published;
  6. the complete mixed-version set installing and running;
  7. consumers upgrading through `Update-ProductRelease`;
  8. the right release notes, and only the packages needed published.

  No artificial version reaches a public registry.
- **Why:** the first release under individual package versioning publishes every package, so a trial of that release
  alone can't show that selective publication works.
- **Alternatives:** a pre-test of one release.

## A private trial repository tests the release tooling end to end

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a dedicated, reusable, private repository of the maintainer's organization tests the release tooling
  end to end: candidates and their promotion, signed release tags, single and individual package versioning, a first
  release and later ones, mixed package versions, dependency propagation, consumer upgrades, a publication interrupted
  and run again, a GitHub release that exists already and its attachments, and a baseline that changes while a
  candidate is checked. It publishes to isolated destinations with test credentials. It serves later changes to the
  release tooling as well as request 16. Its structure, permissions, publishing destinations and cleanup are
  presented for the maintainer's approval before it's created.
- **Why:** a release can be shown to work only by releasing, and a trial must never publish an artificial version to
  a public registry.
- **Alternatives:** trial releases in a project's own repository.

## The publishing destinations have one configuration

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** where a project's packages are published is set in one authoritative configuration, which the release
  command, the release check and the publication workflow all read. nuget.org and the npm registry are the defaults,
  and a project can configure others. Each package's availability is checked on every destination it needs.
  Credentials stay out of the configuration. A trial never publishes to a public registry by accident. Its design is
  proposed to the maintainer before it's built.
- **Why:** the release check asked nuget.org and the npm registry alone, so a release to any other destination, as a
  trial's, failed it.
- **Alternatives:** a destination each step is given on its own, which can differ between them.

## A GitHub release that exists is changed only where its files are known

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** under either package versioning, `release-packages` checks every attachment of a GitHub release that
  exists without its digests before it changes anything:
  - an attachment with the name and the digest the release expects is kept;
  - one with an expected name and another digest is refused;
  - any other attachment is refused.

  The workflow writes its part of the notes between markers of its own, and updates that part alone on each run, so
  notes written by hand outside them stay. Markers that are malformed or ambiguous are refused. Running it again is
  safe after someone created or edited the release by hand.
- **Why:** the workflow deleted every attachment of such a release, and under individual package versioning replaced
  its notes, which loses whatever someone attached or wrote by hand.
- **Alternatives:** taking an attachment as the workflow's by its name alone, which can't tell the workflow's file from
  another of the same name.

## A registry lookup retries what may pass on its own

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the shared registry lookup retries a transient network failure, a server error and a rate limit, a
  bounded number of times with increasing delays, honoring `Retry-After`. It retries a missing version only where the
  version is expected, as for a package the release carries forward, and fails at once on a permanent configuration or
  authentication error. A version still missing after the retries fails with the registry, the package and the
  version named, and a run can still be started again by hand. The tests replace the wait, so no test sleeps.
- **Why:** nuget.org lists a package some minutes after it accepts it, and a registry's brief failure is no fault of
  the release.
- **Alternatives:**
  - leaving each to a run started again by hand;
  - retrying a missing version everywhere, which would hold up every new package's publication by the whole retry.

## A carried-forward package is installed from either source and checked against its GitHub release

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a carried-forward package is taken from:

  | Purpose | Source |
  | --- | --- |
  | Installation and integration tests | The GitHub release that published it, or the public registry |
  | Its artifact digest | The GitHub release that published it |
  | Its availability | The public registry |

  A check restores into a cache of its own, and holds the versions resolved to the release manifest through one
  shared command, `Test-PackageResolution`, which `Update-ProductRelease` uses too. A rebuild of a carried-forward
  package never stands in for the package published. The
  [package versions design](proposals/package-versions-design.md#building-with-individual-versions) sets this out.
- **Why:** nuget.org repository-signs each package it accepts, which changes its bytes, so the artifact digest stays
  tied to the GitHub release.
- **Alternatives:** the GitHub release as the only source to install from; each project checking what its restore
  resolved its own way.

## The full gate shows a release correct, and the release check that it's what passed

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the candidate's full gate holds the release to every check of
  [Verification](proposals/package-versions-design.md#verification) but the registry's, and the release check holds it to
  the checks of what's released: each package at the release manifest's version, the release manifest and every
  carried-forward package by their digests, the dependencies through the verified files, the registry, and the
  baseline. The release manifest records the baseline it was decided against, its version and its release manifest's
  digest where it has one, or that there's none. The release command, before it signs, promotes or pushes the tag, and
  the release check, before anything is published, hold it to the baseline the product version has then, through one
  implementation. A baseline that changed refuses the release until the candidate's full gate runs again. A
  publication run again uses the release manifest and the packages first checked.
- **Why:** the release check can't make the comparison builds again, and a long-term patch released during the
  pre-test would leave the candidate's decisions against a release that's no longer its baseline.
- **Alternatives:** the full gate and the release check each holding every row, which the release check can't.

## The gate on `dev` compares a released product version with that release

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** where the product version a commit declares is released already, as on `dev` between a release and the
  change that declares the next version, the comparison pass compares against that release, names the packages that
  changed since, still checks that every package builds reproducibly, and decides nothing. Where the version is an
  alpha, it does the same against the alpha's baseline. It writes no decisions and no versions file, and reads no
  earlier pack job's decisions. The next candidate, of a product version not yet released, decides what's published.
  The [package versions design](proposals/package-versions-design.md#building-with-individual-versions) sets this out.
- **Why:** no release can take a released version again, and an alpha publishes no package, so decisions for either
  would serve no release. The packages that changed since are what the next release publishes.
- **Alternatives:** comparing against the release below the declared version, and failing the pass.
- **Supersedes:** [The comparison pass decides nothing for a released version or an
  alpha](#the-comparison-pass-decides-nothing-for-a-released-version-or-an-alpha).

## A release's baseline is the highest release below it that isn't an alpha

*December 18, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a release compares against the highest release below its product version, by Semantic Versioning's
  precedence, that isn't an alpha. Where `release/1.2` releases `1.2.1` before `main` releases `1.3.0`, `1.3.0`'s
  baseline is `1.2.1`. The [package versions design](proposals/package-versions-design.md#terms) states it.
- **Why:** a consumer upgrading from the baseline then never receives an older version of a package that didn't
  change. An alpha publishes no package, so it holds no release manifest to compare against.
- **Alternatives:** the release before it on its own line, which the design named.

## A release's version is the product version

*December 18, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** the rules, the README and the actions' help call a release's version the product version, as the
  [package versions design](proposals/package-versions-design.md) does. A package version is the version a package
  carries, which under individual package versioning is the product version of the release that last published it.
  [What carries a version](versions.md#what-carries-a-version) states it.
- **Why:** a concept keeps one name, and under individual package versioning the two are different versions.
- **Alternatives:** keeping "package version" for the release's version and naming a package's own another way, which
  would rename what the design, the code and the commands already call the product version.

## The release check gives how the project versions its packages

*December 18, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** the release check reads `packageVersioning` from the tag's `dev-workflows.json` and gives it as its
  `versioning` output. `release-packages` takes it as its `versioning` input, `single` by default, and under
  `individual` lists the packages the release publishes in its notes. The
  [README](../README.md#individual-package-versions) states it.
- **Why:** the release check runs in the tag's checkout, and `release-packages` runs without one. A release manifest
  left among a shared-version project's packages leaves that project's release as it was.
- **Alternatives:**
  - `release-packages` deciding by whether the packages hold a release manifest, which a leftover one would decide
    wrongly;
  - `release-packages` reading the file through GitHub's contents API, a second reading of what the check read.

## The release check holds the set through the candidate feed command

*December 18, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** under individual package versioning, the release check takes the packages from the tag's GitHub
  release where they're attached, checked by their digests, or else from the full-gate run, held to its record. It
  runs the candidate feed command on them into a folder of its own. The command holds the packages to the release
  manifest, and each carried-forward package to the digest its own GitHub release recorded. The check then holds the
  release manifest to the tag's commit, and asks each carried-forward package's public registry whether it holds the
  package, as the release command asks of the packages it releases. It reads the release manifest of the release
  before too, which `release-packages` reads for the notes. The
  [releases rules](releases.md#the-release-check) state it.
- **Why:** the pre-test and the release hold the set by one implementation, so they can't disagree. Where the release
  manifest of the release before doesn't match its digest, the check fails before anything is published, rather than
  every run of `release-packages`.
- **Alternatives:**
  - a copy of the feed's checks in the release check;
  - notes that leave out the packages the release no longer lists where the release before can't be read, which would
    pass a release manifest that doesn't match its digest.

## The release pass's versions file reaches MSBuild through arguments

*December 18, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** the release pass writes its versions file as an MSBuild file, and gives the pack job two arguments:
  - `-p:CustomAfterDirectoryBuildTargets=<file>`, so MSBuild reads the file after each project's
    `Directory.Build.targets`;
  - `-p:CustomAfterMicrosoftCommonCrossTargetingTargets=<file>`, so a multi-targeted project's outer build, which
    packs it, reads the file too. The outer build reads it before `Directory.Build.targets`, so an initial target
    reads the project's id again once its evaluation is final, before any other target runs.

  The file sets each project's `Version` and `PackageVersion` by its package id: its `PackageId`, else its assembly's
  name, else its project's name. Under a pre-release, it pins each project reference exactly where the project hasn't.
  A packable project's pack fails where the file gives it no version, or where its id or version is set again after
  the file. The [package versions design](proposals/package-versions-design.md#building-with-individual-versions) sets this
  out.
- **Why:** no project adds an import, and the file comes after `Directory.Build.targets`, where the asking project sets
  its packages' ids. A project that sets either property itself gives it up to the release pass's pack.
- **Alternatives:**
  - an import each project adds to its own `Directory.Build.targets`, past which a project that lacks it packs at the
    product version;
  - leaving a pre-release's exact pins to each project's own target, which a project without one packs as floors;
  - the first argument alone, past which a multi-targeted project packs at the product version, unpinned and
    unchecked.

## The step that gathers the packages runs the release manifest action

*December 18, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** the job that gathers every pack job's packages runs Dev-Workflows' `release-manifest` action. It
  downloads the decisions each comparison pass kept, merges them into `release-manifest.json` beside the packages, and
  holds the packages to them. Where no pack job kept decisions, as under shared versions, for a released version or for
  an alpha, it writes nothing and says so. A pack job's own script runs the release pass's other commands through the
  module the comparison pass names. The
  [package versions design](proposals/package-versions-design.md#more-than-one-pack-job) sets this out.
- **Why:** the gathering job runs no comparison pass, so it has no module to import the commands from.
- **Alternatives:**
  - a checkout of Dev-Workflows in the gathering job to import its module, a step each project would write;
  - reading the project's setting to tell missing decisions from none, since a released version or an alpha keeps
    none under individual package versioning too.

## A pack job's decisions name the fingerprint algorithm

*December 18, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** each pack job's `package-decisions.json` names the fingerprint algorithm its comparison pass took the
  fingerprints by. A job refuses an earlier job's decisions of another algorithm, and the release manifest takes the
  algorithm the jobs' decisions agree on.
- **Why:** the step that gathers the packages can run another release of Dev-Workflows than the pack jobs, and the
  release manifest's algorithm decides how the next candidate reads its fingerprints.
- **Alternatives:** the gathering step's own algorithm, which would label fingerprints another release took.

## The upgrade command refuses one of the product's packages taken as an MSBuild SDK

*December 17, 2026 · Decided by the maintainer, on an independent review's finding · Accepted · In force*

- **Decision:** the upgrade command refuses, naming the file, a package the release lists that the consumer takes as an
  MSBuild SDK: in `global.json`'s `msbuild-sdks`, or in an MSBuild file through a `Project`'s `Sdk`, alone or with its
  version, an `Sdk` element or an `Import`'s `Sdk`, in either quote. The
  [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** an SDK takes the version `global.json` or the file naming it gives, which no package reference sets. The
  command reported the upgrade done while the consumer still built with the earlier SDK.
- **Alternatives:**
  - moving the SDK's version, which sets versions outside the package references the command moves;
  - ignoring it, which leaves the consumer on the earlier SDK.

## The upgrade command restores a project with no assets file to read what it resolves

*December 17, 2026 · Decided by the maintainer, on an independent review's finding; its reach to the projects such a project references by Dev-Workflows' session, on a second review's finding; a project with a lock file and the refusal by the orchestrating session, on a third and a fourth · Accepted · In force*

- **Decision:** each project in the restore graph of a project outside the solution, that project and each project it
  references wherever it is, that restores through `PackageReference` and has no assets file, as in a fresh clone, is
  restored once, alone and with its own configuration, where its references name none of the product's packages: as the
  consumer's own restore restores it, through a copy of its lock file in the consumer's `.sandbox`, so its pins hold
  where they're current and its lock file and its references' stay as they are, or else without writing one. With a
  feed, a project in such a restore graph that resolves one of the product's packages, as its references, its lock file
  or its assets file show, fails the command before it sets a version where no restore of the pre-test writes its assets
  file, naming it. The command then reads whether the graph resolves one of the product's packages, as for any other
  project outside the solution. The [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** such a project can reach one of the product's packages only through another package, which no file shows
  until it's restored. Left out, it kept the earlier version after the upgrade. A pre-test restores a project outside
  the solution alone, so a project it references that was never restored, such as a library beside the consumer that the
  search of its folder never reaches, had no assets file, and the pre-test failed where the consumer's own restore
  succeeds. A lock file is no assets file: a project that kept one with no `obj`, as in a fresh clone, had nothing to
  read, and the pre-test failed late, after changing the consumer's files. A locked restore fails on a lock file out of
  step with its project, where the consumer's own restore passes and rewrites it, so the restore reads and rewrites a
  copy of it. An assets file an earlier build left is no current one either: the pre-test failed late on it, or passed
  without restoring that project against the candidate. A project that references the product's packages can't be
  restored before its versions are set, so where no pre-test restore writes its assets file, the command can only refuse
  it, and does so first.
- **Alternatives:**
  - refusing such a project, which fails the command on a fresh clone;
  - skipping it, which leaves it at the earlier version while the command reports the upgrade done;
  - restoring a project with a lock file in locked mode, which fails where the consumer's own restore passes;
  - naming why no pre-test restore writes the project's assets file, which took a check and a case for each way the
    search can leave a project out, where the project's path and the rule already show it.

## The upgrade command lists a project MSBuild can't read where its files name none of the product's packages

*December 17, 2026 · Decided by the maintainer, on an independent review's finding · Accepted · In force*

- **Decision:** the upgrade command reads every project file under the consumer's folder outside the solution, of any
  kind. A project the solution file lists, `.slnx` or `.sln`, is the solution's, even where its restore graph leaves it
  out, as it leaves out a shared project. Where MSBuild can't read a project's restore graph, the command reads the
  project's text, its lock file and its last restore's assets file beside it. Where one of them names one of the
  product's packages, MSBuild's error fails the command, and so does a lock file or an assets file that can't be read,
  naming it. Otherwise the command leaves the project as it is and returns it as not read, naming it. The
  [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** a consumer can hold a project MSBuild can't read on the machine, such as a test's fixture or a sample for a
  workload the machine lacks, which has nothing to do with the product. Reading C#, F# and VB projects alone missed a
  `.proj` that references the product.
- **Alternatives:**
  - failing the command on any project MSBuild can't read, which blocks the upgrade over a project unrelated to the
    product;
  - skipping such a project silently, which hides one that references the product.

## The comparison pass decides nothing for a released version or an alpha

*December 17, 2026 · Decided by Dev-Workflows' session · Accepted · Superseded on December 18, 2026, by [The gate on `dev` compares a released product version with that release](#the-gate-on-dev-compares-a-released-product-version-with-that-release)*

- **Decision:** where the product version a commit declares is released already, as on `dev` between a release and
  the change that declares the next version, the comparison pass reads that release's release manifest, names each
  package that changed since where the manifest's fingerprints are of the pass's algorithm, and decides nothing. Where
  the version is an alpha, it does the same against the alpha's baseline. It writes no decisions and no versions
  file, and reads no earlier pack job's decisions. Which release the gate on `dev` compares against while the
  declared version is released is open for the maintainer. The
  [package versions design](proposals/package-versions-design.md#building-with-individual-versions) sets this out.
- **Why:** no release can take a released version again, and
  [an alpha publishes no package](versions.md#stages), so decisions for either would serve no release. The
  packages that changed since the release compared against are what the next release will publish, so the pass shows
  them. An alpha's candidate still needs its full gate to pass, since
  [an alpha's release is checked as any release](#an-alphas-release-is-checked-as-any-release-and-never-moves-the-automation).
- **Alternatives:**
  - deciding against the release below the declared version, which decides versions for a release that can't happen;
  - failing the pass, which would fail every run on `dev` until the next version is declared, and every full gate of
    an alpha.

## The comparison pass refuses a commit that holds submodules

*December 17, 2026 · Decided by Dev-Workflows' session, on an independent review's finding · Accepted · In force*

- **Decision:** the comparison pass refuses a commit whose tree holds a `.gitmodules`, naming it. The
  [package versions design](proposals/package-versions-design.md#building-with-individual-versions) sets this out.
- **Why:** the pass builds in fresh checkouts of the commit, which hold no submodule's files. A package built from a
  submodule's files would be fingerprinted without them, so a change to the submodule would never publish it. The
  asking project holds none.
- **Alternatives:** initializing the submodules in each checkout, which fetches from each submodule's remote with
  credentials the job may not hold, and waits for a project that needs it.

## Each pack job runs the comparison pass through an action

*December 17, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** each pack job runs the comparison pass through Dev-Workflows' `comparison-pass` action, before its own
  pack. The job gives the action the PowerShell that prints the product version, the PowerShell that packs its
  packages into the folder `PACKAGES_DIRECTORY` names with the MSBuild arguments `PACKAGE_PROPERTIES` holds, and the
  folder of the earlier jobs' decisions. Each job decides its own packages. The action outputs the path of the module
  it ran with, so a job's own script can run the release pass's commands. The
  [package versions design](proposals/package-versions-design.md#building-with-individual-versions) sets this out.
- **Why:** the asking project packs in two jobs, one of them on Windows alone, and packs its packages and builds its
  examples from them in one script. A step runs the pass once in each job, and the module lets the script run the
  release pass between its pack and its examples. The asking project confirmed that the interface fits its jobs.
- **Alternatives:** fingerprinting in each pack job and deciding every package in a job between them, which packs each
  job's packages a second time once the decisions are known.
- **Review:** Confirmed by the asking project.

## A pre-test restores the feed's own files

*December 17, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** against a candidate's feed, the upgrade command restores into a package folder named for the feed's
  digests, and npm installs from copies of the feed's files in a folder named the same way. The command checks the
  feed against its release manifest, removes each of the feed's exact ids from any other source's mapping, and fails
  where a package of the feed that a project resolves isn't the feed's file. The
  [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** a candidate cut again under the same version kept the earlier cut's packages: NuGet reuses a package it
  extracted, and npm keeps what it installed from a path while the path stays the same. A consumer's own mapping of
  an exact id to another source makes that source eligible for the package too, and a fallback folder serves a
  package without the feed.
- **Alternatives:**
  - emptying the package folder and the consumer's installed packages at each run, which deletes what the consumer's
    own install made and extracts every package again;
  - trusting the mapping alone, which a consumer's configuration can widen.

## The pre-test's NuGet configuration keeps the consumer's credentials

*December 17, 2026 · Decided by Dev-Workflows' session; its access on Windows and the sources it keeps credentials for by the maintainer, on independent reviews' findings; disabled audit sources, the two sets and the keys' case by the orchestrating session, on a third; disabling lines whatever their value on a fourth · Accepted · In force*

- **Decision:** the NuGet configuration a pre-test restores with holds the sources the restore reads, with their
  credentials and client certificates, and none of the configuration's API keys. Its package sources are the enabled
  sources the final mapping names, the consumer's or the one the command writes, and every enabled source where NuGet
  Audit reads them, as where the merged configuration enables no audit source; its audit sources are the enabled ones.
  Audit is on unless a project turns it off, which the configuration can't tell, so the file holds its sources whatever
  the projects set. It keeps the credentials and client certificates of the package sources and audit sources it keeps.
  A credential is read by the source's key that its element's name encodes, and a client certificate by its source, each
  by the exact case of the key, as NuGet reads them, and so is a disabled source's key, which each
  `disabledPackageSources` line after the section's last `<clear />` disables whatever its value; a mapping names its
  source without case. The configuration leaves out every other source, a disabled package source or audit source and
  the line disabling it included. It stays in the consumer's `.sandbox`, created its owner's alone, replacing any file
  at its path. On Windows, its access list holds the current user alone, with full control and no entry inherited from
  its folder, as the maintainer decided. Elsewhere, its mode lets its owner alone read and write it. The
  [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** a restore given one configuration file reads that file alone, so a private source needs its credentials
  there. The consumer's fast gate restores the candidate after the command, as
  [How a consumer tests a candidate](requesting.md#how-a-consumer-tests-a-candidate) sets out, and this file gives it
  the feed beside the consumer's own sources. A restore never reads an API key, nor the credentials of a source it
  doesn't read, and the location of a source it doesn't read can carry a token. Audit is part of the restore: without an
  audit source's credentials, the pre-test's restore warned NU1900 where the consumer's own restore authenticated, and
  failed where the consumer takes warnings as errors. NuGet skips a disabled audit source and reads the package sources
  where no audit source is left, so keeping one enabled sent it the consumer's credentials and dropped the sources the
  consumer's audit reads. A source an audit source shares a key with is read as a package source only where the mapping
  names it, and a credential under a key in another case is read for no source, as probes of NuGet's own configuration
  reader and of a restore showed. On Windows, a file takes its folder's access list, which can let other users read it,
  and a handle opened before its access changes keeps reading after.
- **Alternatives:**
  - leaving the credentials out, which fails every restore from a private source;
  - keeping every credential the consumer's configuration gives, which copies those of sources the restore never
    reads;
  - keeping only the credentials of the sources the mapping names, which leaves NuGet Audit unauthenticated;
  - one set of keys both for the package sources kept and for the credentials kept, which keeps the location of a
    package source nothing reads where an audit source shares its key;
  - comparing keys without case, which keeps a credential nothing reads;
  - removing the file once the command's restores end, which leaves the consumer's gate without it;
  - leaving the file its folder's access list on Windows;
  - setting the access after creating the file, which leaves a moment when another user can open it.

## The upgrade command reads NuGet's restore graph

*December 17, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** the upgrade command learns what it restores from the restore graph NuGet builds, as MSBuild evaluates
  it: the projects a solution or a project reaches, where each writes its assets file, the configuration files and
  sources each reads, and the packages each references in any of its frameworks. A project with no assets file where
  its graph names one fails the command. The [package versions design](proposals/package-versions-design.md#consumers)
  sets this out.
- **Why:** MSBuild decides each of these: a solution lists projects of any kind, an output path can read `SolutionDir`
  or `ArtifactsPath`, an imported file or a framework's condition can add a reference, and MSBuild can add a source.
  Reading the files' text answers otherwise than the restore in each of those.
- **Alternatives:** reading the solution, the project files and NuGet's configuration files directly, which repeats
  MSBuild's evaluation and misses what it adds.

## A pre-test refuses a solution whose projects read different configurations

*December 17, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** against a candidate's feed, the upgrade command refuses a solution whose projects read different NuGet
  configuration files, as their restore graph names them. Each other project it restores restores alone, without the
  projects it references, with a configuration merged from the files its own restore graph names for it. The
  [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** a solution restore reads each project's own folder's configuration, and a restore given one configuration
  file reads that file alone, so a project's own sources would drop out of the pre-test. A project's own restore reads
  its configuration for it and each project it references reads its own, so a sample that reads a configuration of its
  own and references a project of the solution restores for the consumer, and was refused by the pre-test.
- **Alternatives:**
  - restoring each project of the solution on its own, with its own configuration, which differs from the restore the
    consumer's gate runs and multiplies the restores;
  - holding a project outside the solution and the projects it references to one configuration, which refuses a
    sample the consumer restores.

## A pre-test pins what the candidate's feed matches approximately

*December 17, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** against a candidate's feed, the upgrade command's first restore takes NuGet's warnings as warnings,
  and the approximate match's, NU1603, as a message, which a response file's `-warnaserror` can't make an error.
  The command pins each package of the product that the restore resolved by an approximate match, where a package
  depends on an earlier version than the feed holds, as it pins one that resolves to another version. It knows such a
  package by NuGet's warning, or, for a project that keeps a lock file, by a version above the highest that any
  package of the same target asks for at least. It then restores again with the consumer's own warning settings. The
  [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** the feed holds only the release's version of each of the candidate's packages. A carried-forward package
  that depends on an earlier version of a moved one resolves the release's version by an approximate match. For a
  project that keeps no lock file NuGet warns, NU1603, so a consumer that takes warnings as errors failed its pre-test
  on it. A pin clears the warning, as it does for the release itself, where the consumer's sources hold the earlier
  version and the command pins it. NuGet logs no warning for a project that keeps a lock file, so such a project went
  unpinned, and its restore against the published release resolves the earlier version.
- **Alternatives:**
  - mapping the candidate's packages to the consumer's own sources as well as the feed, which would let a restore
    take a published package's bytes in place of the candidate's;
  - leaving the warning to fail the pre-test, which fails it for the feed's shape rather than for the candidate;
  - MSBuild's `-warnNotAsError`, which MSBuild refuses unless `-warnaserror` is given too, so it failed every restore
    of a consumer without one.

## The upgrade command installs with npm alone

*December 17, 2026 · Decided by Dev-Workflows' session · Accepted · In force*

- **Decision:** the upgrade command installs with npm each npm folder whose `package.json` or npm lock file names one of
  the product's packages, the lock file being `npm-shrinkwrap.json`, which npm reads first, or `package-lock.json`. It
  refuses a folder that depends on the product and installs through a `yarn.lock`, a `pnpm-lock.yaml` or a bun lock
  file: the nearest lock file at or above it within the consumer, its own or its workspace's, where that isn't npm's.
  It refuses as well any such lock file under the consumer's folder that names one of the product's packages, where a
  name within a scope is never the unscoped one it ends in. The
  [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** yarn, pnpm and bun keep their own pins, such as `resolutions` and `pnpm.overrides`, and their own lock
  files, which an npm install neither reads nor rewrites. Editing such a folder's `package.json` and leaving its lock
  file alone would leave the consumer's install at the old versions while the command reported the upgrade done. A
  folder can reach the product through another package, which its `package.json` doesn't name.
- **Alternatives:** installing with yarn, pnpm or bun where the folder keeps their lock file, which waits for a consumer
  that needs it.

## The upgrade command also reads a file of versions

*December 17, 2026 · Decided by Dev-Workflows' session, at the asking project's request · Accepted · In force*

- **Decision:** the upgrade command also takes the product's packages and their versions from a file that lists them
  as a release manifest does, beside a GitHub release's release manifest and a candidate feed's. It holds the file to
  listing at least one package and to giving each version as text. The
  [package versions design](proposals/package-versions-design.md#consumers) sets this out.
- **Why:** the asking project's own examples build against the packages their build packed, at the versions its pack
  jobs decided. No release holds those packages yet, so neither a GitHub release nor a candidate's feed can give their
  versions.
- **Alternatives:**
  - a command of its own for a build's examples, which would repeat each step of the upgrade command;
  - holding the file to every check a release manifest gets, which a pack job's versions file can't pass, since it
    names no release.

## A project's commands run in a PowerShell of their own

*December 17, 2026 · Decided by Dev-Workflows' session, on an independent review's finding · Accepted · In force*

- **Decision:** an action runs a project's `version-command` and `pack-command` in a PowerShell of its own, in the
  checkout, as a workflow's `pwsh` step runs its script: an error stops the command, and an `exit` with any code but 0
  or a native command that fails last fails the action. The process holds every variable of the step but the one
  that carries the action's token. The [README](../README.md#the-checks) sets this out.
- **Why:** run in the action's own PowerShell, an `exit` in a command ended the action's script as a success before
  its checks ran, so `release-check` could pass a tag it never checked and `gate-record` could save no record. A
  native command that failed last left `tip-build` going on. The commands also ran under the action's strict mode,
  which a project's script isn't written for, and beside the action's token, which a project's build has no need of.
- **Alternatives:**
  - withholding every variable the GitHub CLI reads a token from, which would take away one a project's workflow sets
    for its own build, such as `GITHUB_TOKEN` for a restore from GitHub's feed;
  - running the commands in a job without the token, which changes how a project's workflow calls the actions, an
    addition [the two-job tip build](#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) makes in `1.1.0`.

## The comparison pass builds at one fixed path, twice in turn, the second time as another commit

*December 17, 2026 · Decided by Dev-Workflows' session, on the asking project's evidence · Accepted · In force*

- **Decision:** the comparison pass builds at one fixed path under the runner's temporary folder. It builds twice
  there in turn, each time in a fresh checkout, the second time as another commit of the same tree on a branch of its
  own. A NuGet comparison build also sets `RepositoryCommit` and `RepositoryBranch` to `fingerprint`. The fingerprint
  reads a static web assets manifest without its assets' `LastWriteTime` and its endpoints' `Last-Modified` headers.
  The [package versions design](proposals/package-versions-design.md#fingerprints) sets this out.
- **Why:**
  - Two checkouts of one commit, packed in two folders with the design's properties, differed in 15 of the asking
    project's 63 packages. Its static web assets manifests recorded the build folder and each file's modification
    time, and its Razor component libraries' assemblies varied with the folder. Built at one path in turn, with each
    checked-out file's time fixed, 7 still differed: each scoped CSS bundle's time, which the build stamps as it
    writes the bundle, in the manifest's `LastWriteTime` and its endpoints' `Last-Modified`. Those times differ at
    every release, so those packages would publish at every release. The bundle's content still shows in its bytes,
    its fingerprint, its integrity and its `ETag`.
  - The nuspec's repository named the commit and the branch whatever Source Link was set to, so every NuGet package
    would publish at every release. Two passes of one commit can't show that, and two of different commits can.
  - Turning off source control queries removed the commit but unmapped the assembly's debug path, putting the folder
    back.
- **Alternatives:**
  - leaving the static web assets manifest's folder out of the fingerprint, which leaves the Razor assemblies varying;
  - setting each checked-out file's time before building, which can't reach a file the build generates;
  - setting a generated file's time inside the build, which hooks the SDK's own targets and breaks as they change;
  - `EnableSourceControlManagerQueries=false`, which brings the folder back into the assembly.

## A project chooses its package versioning in `dev-workflows.json`

*December 17, 2026 · Decided by the maintainer · Accepted · Superseded on December 26, 2026, by [A `dev-workflows.json` that sets `packageVersioning` is refused, in `1.0.0-rc.7`](#a-dev-workflowsjson-that-sets-packageversioning-is-refused-in-100-rc7)*

- **Decision:** a project chooses how its packages are versioned through `packageVersioning` in its own
  `dev-workflows.json`, as the [package versions design](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.6/docs/accepted/package-versions-design.md#choosing-the-versioning-model)
  sets out.
  - `single`, the default where the setting is absent, publishes every package at the product version at every
    release, as before. `individual` gives each package the product version of the most recent release that changed
    it. Any other value is refused.
  - Every step of the full gate and the release workflow reads the setting from the commit it works on.
  - The release manifest records the outcome and never chooses the model. Under `single`, one left in the packages
    directory is ignored. Under `individual`, a step that needs one fails where it's missing or invalid.
  - Checks hold a project publishing a NuGet and an npm package exactly to `1.0.0-rc.2`'s behavior without the
    setting, with `single`, and with a release manifest left in its packages directory.
- **Why:** a project's configuration decides its release policy, and the release manifest records what that policy
  produced. A project whose packages promise one version between them, as one publishing the same library to two
  ecosystems does, is never switched by a file a pass writes or leaves behind. A project chooses once, in one line,
  and keeps no version per package.
- **Alternatives:**
  - the release manifest's presence turning it on, as the asking project's design first had it;
  - `"packageVersions": "derived"`, a setting named for the version's source, where naming the two models states both
    and makes the default explicit.

## The affected set's design is approved for `1.1.0`

*December 17, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 23, 2026, by [`1.0.0-rc.5` takes the affected set, request 21 and pre-tests without a session in each repository](#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository): its release: the affected set is built in `1.0.0-rc.5`*

- **Decision:** the [affected set's design](proposals/affected-set-design.md), which answers
  [request 14](requests.md#14-a-change-set-too-wide-for-one-machine-lands-through-an-integration-branch) and
  [request 15](requests.md#15-the-tooling-computes-a-changes-affected-set-and-the-gate-skips-a-check-whose-inputs-are-unchanged),
  is approved for `1.1.0`, as both projects that asked confirmed it.
  - A change that reaches a check the machine can't run is wide, and lands through an integration branch.
  - Dev-Workflows' own gate takes up the check map in `1.1.0`, in place of `build.ps1`'s `-Since`.
  - The design is written down now, ahead of `1.1.0`, and the features status says it's planned for then.
- **Why:** each answer the two projects gave is in the design. A wide change keeps the rule that a change's checks
  pass before it lands on `dev` true for every check, at about one CI round trip for such a change. Dev-Workflows runs
  the tooling it ships before any project takes it. A design written down outlives the session that drafted it.
- **Alternatives:**
  - landing a change that reaches a check the machine can't run on `dev`, with that check left to the next full run;
  - keeping `-Since` beside the check map;
  - writing the design down only once `1.1.0` opens;
  - a record counted from an earlier commit, as `-Since` counts one, which needs a search for the pass to count from
    and misses a rebased branch, where a content hash finds the pass by its inputs alone;
  - reading test classes out of C# sources, a map entry for each test class, and any hand-kept mapping from files to
    classes;
  - the tooling running a test runner itself, or selecting by project alone;
  - a limit in rows, which can't be counted before the checks are listed, and a limit in minutes, which no project
    records yet;
  - skipping a check that builds, whose output later checks read;
  - a selected item's digest over the changed paths alone, which after a rebase misses a path the base changed;
  - the map reaching every check, which reran every check for a change to one check's definition;
  - the current branch's upstream as the base, which on a pushed branch leaves the change set empty;
  - one record for the machine and CI, whose runners float;
  - the map in `dev-workflows.json`, the automation's file, whose reader refuses a property it doesn't know;
  - the map as `actions/reach`'s parts, since CI's jobs aren't the machine's checks;
  - a flag for a check that takes its own run slot, since a heavy run nested in another runs in the other's slot.

## Request 16 goes into `1.0.0-rc.3` as an opt-in

*December 17, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [A `dev-workflows.json` that sets `packageVersioning` is refused, in `1.0.0-rc.7`](#a-dev-workflowsjson-that-sets-packageversioning-is-refused-in-100-rc7): the opt-in*

- **Decision:** [request 16](requests.md#16-a-release-publishes-only-the-packages-that-changed), a release that
  publishes only the packages that changed, is answered in `1.0.0-rc.3`, as an exception to
  [the freeze](#dev-workflows-freezes-its-rules-at-100-rc1). A project turns it on, and a project that doesn't keeps
  publishing every package at every release. The design the asking project wrote is Dev-Workflows' design, written
  into Dev-Workflows' design documents before the first change that builds it. `1.0.0-rc.3` also carries the fixes
  known when it opens.
- **Why:** the asking project needs it for its next release. An opt-in changes nothing for a project that doesn't turn
  it on, so every project's releases stay as they are until it chooses otherwise.
- **Alternatives:** waiting for `1.1.0` with requests 14 and 15; and making it the rule for every project at once,
  which a release candidate can't do.

## A heavy run nested in another runs in the other's run slot

*December 17, 2026 · Decided by a session · Accepted · Superseded on December 24, 2026, by [Heavy runs wait only while the machine is short, and no slot counts them](#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them)*

- **Decision:** `Enter-RunSlot`, and so `Invoke-HeavyRun`, runs a heavy run nested in one that holds a slot in the
  same PowerShell runspace in that slot. The runspace's global variable `DevWorkflowsHeldRunSlots` lists each slot it
  holds: its folder, its number and the lock it holds open. A nested run counts a holding only while that lock is
  open. A slot whose object a script drops without `Exit-RunSlot` can stay held until its process ends, since the list
  holds its lock. A run in another runspace, such as a thread job's, or in a process of its own takes a slot of its
  own, as [The tooling](../README.md#the-tooling) states.
- **Why:** a session runs a project's gate through `Invoke-HeavyRun`, as the machine rules ask, and a script in it that
  takes its own slot took a second one. One run then held two of the machine's three slots. A run holding one while
  it waited for a second could wait forever, once every slot was held by a run waiting the same way. A global variable
  is the runspace's own, and outlasts a script importing the module again with `-Force`, as a project's gate script
  does. A lock the list holds open is the holding itself, so a nested run never goes on in a slot the runspace no
  longer holds.
- **Alternatives:**
  - an environment variable the holder sets and its child processes inherit. Every runspace of a process shares it,
    so a thread job's holding hides the main runspace's. It also can't tell a process the outer run waits for from one
    it runs beside or leaves running, and those would run with no slot of their own;
  - finding the holder through the process's ancestors, which each platform reads differently, and which has the same
    blind spot;
  - a holding checked by the slot's lock being held and its holder file naming the holding's token. A dropped slot
    passes it until a collection frees its lock, even while a nested run goes on in it. A holding whose lock was freed
    passes it while another holder has the lock. Either way the nested run goes on with no slot held;
  - a module's own variable, which a script importing the module again with `-Force` replaces;
  - a flag in a project's check map for a check that takes its own slot, which leaves `Invoke-HeavyRun` around any
    other such script taking two.

## The SDK taker's App bypasses the whole ruleset that asks for a pull request

*December 16, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the SDK taker's App stays a bypass actor of the whole "Pull requests" ruleset, which covers `dev`,
  `release/*` and `main`, as [`SECURITY.md`](../SECURITY.md) states. The taker writes only `dev` and its own
  `integration/sdk-*` branches.
- **Why:** whoever holds the App's private key can already write `dev`, so the other branches add little, and the key
  is what's protected.
- **Alternatives:** a ruleset of its own for `dev`, which the App alone would bypass, in `2.0.0`.

## A tip build packs and publishes in separate jobs from `1.1.0`

*December 16, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110): its release · Superseded in part on December 26, 2026, by [A tip build packs and publishes in two jobs, and `actions/tip-build` goes, in `1.0.0-rc.7`](#a-tip-build-packs-and-publishes-in-two-jobs-and-actionstip-build-goes-in-100-rc7): that `actions/tip-build` stays*

- **Decision:** `1.1.0` adds a way to make a [tip build](versions.md#tip) in two jobs: one that packs, holding no
  token, and one that publishes the packages it's handed with the token. `actions/tip-build` stays beside it. Its
  design waits for the maintainer's approval. Until then, [`SECURITY.md`](../SECURITY.md) states that `tip-build` packs
  beside the token it publishes with.
- **Why:** on a hosted runner, code a job runs can reach every token the job holds, so only a job without the token
  keeps it from the project's pack command and what that command runs. The second job changes how a project's
  nightly workflow makes a tip build, an addition [the freeze](#dev-workflows-freezes-its-rules-at-100-rc1) leaves to a
  minor release after `1.0.0`.
- **Alternatives:** leaving it as documented.

## The SDK taker takes each owner's patches in a run of its own

*December 16, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a run of the [SDK taker](proposals/development-cycle-design.md#the-sdk-taker) started without an owner, as
  its schedule starts one, reads the App's owners and dispatches the workflow once for each. Its one job that
  dispatches holds the automation repository's token with `actions: write`, used only to dispatch. An owner's
  run reads, restores and takes for that owner alone. An owner's next run waits for the one in progress, and owners'
  runs go on side by side. `1.0.0-rc.2` carries it.
- **Why:** a run's artifacts belong to that run, so the job that restores one owner's projects runs where no other
  owner's sources are kept.
- **Alternatives:** one run with a job for each owner; and a workflow for each owner, written by the automation sync
  command.

## The candidate and release commands run no git hook

*December 16, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the candidate and release commands run each git command in the project's clone with none of the hooks
  the clone configures, its fsmonitor hook included, as [The candidate command](../README.md#the-candidate-command) and
  [The release command](../README.md#the-release-command) set out. git looks for the hooks below the command's own
  file, where no folder can be. `1.0.0-rc.2` carries the fix.
- **Why:** a hook the clone configures can run the project's code, and
  [the command that signs a release runs none of the candidate's code](#the-command-that-signs-a-release-runs-none-of-the-candidates-code).
- **Alternatives:** stating in the security policy that the clone's hooks run; and the hooks folder `/dev/null`,
  which Windows reads as a folder at the drive's root that any user of the machine can make.

## The affected set's rule and tooling wait for `1.1.0`

*December 16, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 23, 2026, by [`1.0.0-rc.5` takes the affected set, request 21 and pre-tests without a session in each repository](#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository): its release: requests 14 and 15 are answered in `1.0.0-rc.5`*

- **Decision:** [request 14](requests.md#14-a-change-set-too-wide-for-one-machine-lands-through-an-integration-branch),
  a limit on what a change's affected set runs on one machine, and
  [request 15](requests.md#15-the-tooling-computes-a-changes-affected-set-and-the-gate-skips-a-check-whose-inputs-are-unchanged),
  tooling that computes a change's affected set and skips a check whose inputs are unchanged, are answered in
  `1.1.0`, the first minor release after `1.0.0`. Request 15's design is drafted once the projects that asked say how
  their gates would call its commands, and is built only once the maintainer approves it.
- **Why:** each adds what a project may take up, which
  [the freeze](#dev-workflows-freezes-its-rules-at-100-rc1) leaves to a minor release after `1.0.0`. Until then, each
  project that asked keeps the stopgap it has.
- **Alternatives:** lifting the freeze so a release candidate carries them; leaving them unplanned; and drafting
  request 15's design from the request alone, or only once `1.1.0` is planned.

## The SDK taker restores each owner's takes in one job

*December 16, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the [SDK taker](proposals/development-cycle-design.md#the-sdk-taker) restores every take of one owner in
  one job, which holds no token. A project's code that runs there runs beside the sources of the owner's other
  projects that take a patch in the same run.
- **Why:** a lock file that job writes reaches `dev` only through checks the job can't reach. The taker fails a take
  whose restore moved anything but lock files `dev` holds at the same paths. `dev` moves only once the project's full
  workflow passes on the take's integration branch, where
  [`actions/sdk-locks`](../actions/sdk-locks/action.yml) restores every package afresh and fails where a lock file
  differs. A lock file one project's code doctors therefore never reaches another project's `dev`: at worst, that
  project's take fails, which the [CI watcher](../README.md#the-ci-watcher) reports.
- **Alternatives:** a restore job for each repository. It adds a job that plans the takes, a restore job for each take,
  a step that combines their lock files, and the tests of all three, against a take that fails.

## Dev-Workflows takes vulnerability reports privately

*December 16, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** [`SECURITY.md`](../SECURITY.md) asks for a vulnerability to be reported privately. A reporter uses the
  repository's Security tab, with GitHub's private vulnerability reporting turned on for it, or emails the security
  address at the domain of the organization that publishes Dev-Workflows. Until `1.0.0`, a fix ships in the next
  release; from `1.0.0` on, in the next monthly release, backported to each long-term line still supported. Its scope
  names the credentials each part acts with and the project's code each part runs by design, and leaves a project's
  own workflows, permissions, secrets and code to the project. `1.0.0-rc.2` carries the policy.
- **Why:** Dev-Workflows' Actions run in projects' CI with the permissions their workflows grant, and its automation
  acts on repositories through a GitHub App, so a vulnerability in them reaches every project that uses them, and
  needs a private channel until it's fixed. The maintainer's other projects' policies give the same address.
- **Alternatives:** email alone, with the repository's private vulnerability reporting left off; and the legal
  address the `NOTICE` gives.

## Dev-Workflows is licensed under the Apache License 2.0

*December 16, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** Dev-Workflows is licensed under the [Apache License 2.0](../LICENSE), with the license's text
  unchanged, and every earlier release is available under it too, as [License](../README.md#license) states.
  [`NOTICE`](../NOTICE) names the copyright holder, with the legal address at the domain of the organization that
  publishes Dev-Workflows as the contact. `1.0.0-rc.2` carries the license alone, and a project needn't take it to
  be covered.
- **Why:** the repository is public, and without a license nobody else may use what it publishes; the
  maintainer's other public projects are licensed the same way. A role address can be redirected, where a
  personal one, once copied into every redistributed `NOTICE`, can't be taken back.
- **Alternatives:** leaving it unlicensed; licensing only the releases from `1.0.0-rc.2` on; a personal address,
  at the organization's domain or at another project's; and landing it on `dev` to ship with the next release,
  which would leave the repository's front page unlicensed meanwhile.
- **Review:** corrected on December 16, 2026: `1.0.0-rc.2` carries the license beside
  [the security policy](#dev-workflows-takes-vulnerability-reports-privately), which the maintainer added to it before
  its release.

## Every project takes `1.0.0-rc.1`

*December 15, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** every project on the maintainer's machine takes `1.0.0-rc.1`, whole, those that took `1.0.0-preview.27`
  included.
- **Why:** every project then follows the same release, and a project on `1.0.0-preview.27` moves in one commit that
  changes only the release it names, since `1.0.0-rc.1` carries `1.0.0-preview.27`'s rules, skills, tooling and
  ruleset definitions unchanged.
- **Alternatives:** a project that took `1.0.0-preview.27` staying on it until it needs a later release.
- **Supersedes:** [A project not yet on `1.0.0-preview.27` takes `1.0.0-rc.1` in its
  place](#a-project-not-yet-on-100-preview27-takes-100-rc1-in-its-place).

## A project not yet on `1.0.0-preview.27` takes `1.0.0-rc.1` in its place

*December 15, 2026 · Decided by the maintainer · Accepted · Superseded on December 15, 2026, by [Every project takes `1.0.0-rc.1`](#every-project-takes-100-rc1)*

- **Decision:** once `1.0.0-rc.1` is released, a project on the maintainer's machine that has taken
  `1.0.0-preview.27` stays on it until it needs a later release. Every other project takes `1.0.0-rc.1`, whole, in
  place of `1.0.0-preview.27`.
- **Why:** `1.0.0-rc.1` carries `1.0.0-preview.27`'s rules, skills and tooling unchanged, so a project that hasn't
  started its take moves once rather than twice, and one that has taken 27 has nothing to gain from moving again.
- **Alternatives:** every project moving to `1.0.0-rc.1`, those that took `1.0.0-preview.27` included; and every
  project staying on `1.0.0-preview.27`.
- **Supersedes:** [Every project takes `1.0.0-preview.27`](#every-project-takes-100-preview27).

## Dev-Workflows freezes its rules at `1.0.0-rc.1`

*December 15, 2026 · Decided by the maintainer · Accepted · Superseded on December 22, 2026, by [A release candidate takes compatible additions, and Dev-Workflows' own releases follow it](#a-release-candidate-takes-compatible-additions-and-dev-workflows-own-releases-follow-it)*

- **Decision:** `1.0.0-rc.1` is released with `1.0.0-preview.27`'s rules, skills and tooling unchanged, and from it on
  the rules, Dev-Workflows' public contract, change only by compatible fixes until `2.0.0`, as
  [Stages](versions.md#stages) sets out. A rule a project may take up waits for a minor release after `1.0.0`,
  and a change that leaves a project out of compliance for `2.0.0`.
- **Why:** leaving a stage is the maintainer's decision, made when the contract is ready, and the first release of a
  major version follows at least one preview and one release candidate.
- **Alternatives:** one more preview first, to land a rule still wanted, such as a check that a project's pins all
  agree; and staying in preview while the rules still change often.

## A take moves every link but one to what its release did

*December 15, 2026 · Decided by the session making `1.0.0-preview.27`, from its consumers' second pre-test · Accepted · In force*

- **Decision:** a whole take moves these, as [Taking a release](requesting.md#taking-a-release) sets out:
  - every link to the release's documents moves in the take's commit, wherever it sits, a decision in force included,
    except one that names its release for what that release did, such as an earlier changelog entry's link to the
    release it took, or a superseded decision's, which keeps that release;
  - a migration a release's notes give a commit of its own lands before the take, while the project still pins its
    earlier release;
  - a setting the release or an earlier release's migration changes outside the project's files, such as a ruleset,
    moves once the take lands, through the automation where it holds the setting and otherwise on the maintainer's
    word, before the project's next release.
- **Why:** the superseded entry's example kept an earlier decision's links at their release, which holds only for a
  superseded decision. A decision in force states a rule the project follows now, so a link it gives to an earlier
  release would pin two releases at once, while a changelog entry or a superseded decision records what happened in its
  release. GitHub loads a workflow a job calls before the job's condition skips it, so `1.0.0-preview.19`'s workflow
  lands on `dev` first. A ruleset is a repository setting, which no commit holds, and a project that skipped a release
  still owes that release's ruleset step.
- **Alternatives:** keeping every link in a decision record at its release, as the superseded entry's example read,
  which left a decision in force pinning an earlier release; narrowing `1.0.0-preview.19`'s order to the branches
  where CI runs the caller first, which still left a commit pinning two releases; and moving a ruleset in the take's
  commit, which no commit can do.
- **Supersedes:** [What a whole take leaves before and after its
  commit](#what-a-whole-take-leaves-before-and-after-its-commit).

## A host holds a run slot while it starts

*December 15, 2026 · Decided by the session making `1.0.0-preview.27`, from a consumer's pre-test · Accepted · Superseded on December 24, 2026, by [Heavy runs wait only while the machine is short, and no slot counts them](#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them)*

- **Decision:** a host kept running to serve, such as a development server, holds a run slot while it starts: while it
  builds, starts its database servers and migrates, and frees it before the host serves. A heavy run that drives the
  host, such as a browser suite, takes a slot of its own, as [The machine's budget](agents.md#the-machines-budget)
  sets out.
- **Why:** a slot caps the runs that load the machine at once. A host that serves sits idle between requests, so
  holding a slot for its serving life would keep one of the three slots from the gates for hours. The budget already
  lets filtered checks run against warm hosts without a slot.
- **Alternatives:** holding the slot for the host's whole serving life; and taking none for its start, which builds
  and starts database servers as a heavy run does.

## The nightly run publishes a tip build

*December 15, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the build the nightly run publishes is the tip build, from `1.0.0-preview.27`, as
  [Tip](versions.md#tip) sets out. Its version is `X.Y.Z-0.tip.YYYYMMDD.N`, it's published under npm's `tip`
  dist-tag, and `actions/tip-build` publishes it. The scheduled run that makes it keeps its name, the nightly run.
- **Why:** a build of `dev`'s tip is named for what it builds rather than for how often it's made. Its pre-release
  identifiers start with the number `0`, which sorts below every identifier of letters, so it stays below the alphas
  and betas a version can now have, where `daily` sorted above `alpha` and `beta`.
- **Alternatives:** naming it the nightly build or keeping the daily build; and keeping the version
  `X.Y.Z-daily.YYYYMMDD.N`, which would sort a build of `dev` above the alphas and betas of the version it builds.

## A version can be an alpha or a beta

*December 15, 2026 · Decided by the maintainer · Accepted · Superseded in part on January 2, 2027, by [The engine is built around configurable workflows, and each project configures what it needs](#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs): an alpha's release as its tag alone*

- **Decision:** a version passes through up to five stages, alpha, beta, preview, release candidate and stable, in
  that order, as [Stages](versions.md#stages) sets out, from `1.0.0-preview.27`.
  - An alpha promises nothing, carries no migration notes and is never published as a package: its release is its
    tag alone.
  - A beta is meant to be steadier but still carries no migration notes, and is published as a package where the
    project publishes, under npm's `beta` dist-tag.
  - The first release of a major version still needs at least one preview and one release candidate, so consumers
    get migration notes before the contract freezes.
- **Why:** a project needs stages earlier than a preview, for work too unsettled to promise migration notes, and
  Semantic Versioning orders `alpha` and `beta` below `preview`, so a version moves forward through them.
- **Alternatives:** giving alpha and beta preview's promise, which would make them previews by other names; and
  letting a major version reach its release candidate without a preview.

## An alpha's release is checked as any release, and never moves the automation

*December 15, 2026 · Decided by the session making `1.0.0-preview.27`, from its review · Accepted · In force*

- **Decision:** the release check and the release command hold an alpha to its full-gate run's packages and record,
  as they hold every release, though the alpha publishes none. The automation sync command never moves the
  automation's pin to an alpha, as [Set up automation](../README.md#set-up-automation) says.
- **Why:** the record check compares the packages the run holds with the ones it names, so exempting an alpha there
  would add a second rule to it for one case, whose only cost is a gate run again where the alpha's artifact expired.
  An alpha promises nothing, so every project's automation running on one would take that risk unasked.
- **Alternatives:** treating an alpha as a project that publishes no package in the release check and the release
  command.

## `1.0.0-preview.27` exports `Enter-RunSlot` and `Exit-RunSlot`

*December 15, 2026 · Decided by the maintainer · Accepted · Superseded on December 24, 2026, by [Heavy runs wait only while the machine is short, and no slot counts them](#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them)*

- **Decision:** the tooling exports `Enter-RunSlot` and `Exit-RunSlot`, which take one of the machine's run slots and
  free it, in `1.0.0-preview.27`, for a heavy run that holds its slot across steps of its own, such as a container's.
  `Invoke-HeavyRun` takes its slot through them, as [The tooling](../README.md#the-tooling) lists.
- **Why:** a project that needed such a run copied the slot code into its own scripts, so the copy kept counting the
  slots of the release it was copied from, and a whole take of a later release left it behind.
- **Alternatives:** leaving the export to `1.0.0-preview.28`, which the session proposed so that every project's take
  of 27 wouldn't wait for it; and leaving each project its own copy of the slot code.

## A decision record kept before its form keeps its entries

*December 15, 2026 · Decided by the session making `1.0.0-preview.27`, from its consumers' pre-test · Accepted · Superseded in part on December 22, 2026, by [Records stay readable at size, in the release after `1.0.0-rc.4`](#records-stay-readable-at-size-in-the-release-after-100-rc4): from the release after `1.0.0-rc.4`, a record kept before the standard may be restructured, keeping everything it decided*

- **Decision:** a decision record a project kept before `1.0.0-preview.25` keeps its entries as they are, in their
  form and their order, and the entries written from then on follow the form, as
  [What outlives a session](records.md#what-outlives-a-session) sets out. An entry for a decision taken before
  the record was kept says which of its parts no record shows.
- **Why:** the project rules apply a new convention to what's written from then on, never retrofitted unless the
  maintainer asks. Projects' records hold up to about a thousand entries, oldest first, most without who decided or
  what was turned down.
- **Alternatives:** rewriting every earlier entry into the form and order, with its date and decider read from git.

## What a whole take leaves before and after its commit

*December 15, 2026 · Decided by the session making `1.0.0-preview.27`, from its consumers' pre-test · Accepted · Superseded on December 15, 2026, by [A take moves every link but one to what its release did](#a-take-moves-every-link-but-one-to-what-its-release-did)*

- **Decision:** three parts of a take sit outside its one commit, as
  [Taking a release](requesting.md#taking-a-release) sets out:
  - a link that names its release for what that release did, such as one in an earlier changelog entry or decision,
    keeps that release;
  - a migration a release's notes give a commit of its own lands before the take, while the project still pins its
    earlier release;
  - a setting outside the project's files, such as a ruleset, moves once the take lands, through the automation where
    it holds the setting and otherwise on the maintainer's word, before the project's next release.
- **Why:** none of the three can move in the take's commit. Such a link states what its release did.
  GitHub loads a workflow a job calls before the job's condition skips it, so `1.0.0-preview.19`'s workflow lands on
  `dev` first. A ruleset is a repository setting, which no commit holds.
- **Alternatives:** narrowing `1.0.0-preview.19`'s order to the branches where CI runs the caller first, which still
  left a commit pinning two releases; and moving a ruleset in the take's commit, which no commit can do.

## Every project takes `1.0.0-preview.27`

*December 15, 2026 · Decided by the maintainer · Accepted · Superseded on December 15, 2026, by [A project not yet on `1.0.0-preview.27` takes `1.0.0-rc.1` in its place](#a-project-not-yet-on-100-preview27-takes-100-rc1-in-its-place)*

- **Decision:** once `1.0.0-preview.27` is released, its notice tells every project on the maintainer's machine to take
  it, whole, rather than naming only the projects it concerns.
- **Why:** the windows that name their project and the third run slot reach a project only once the project takes the
  release that carries them, and 27 carries 26's changes with the fixes that 26's review found after its release.
- **Alternatives:** each project taking it only once it needs something in it, as
  [A consumer takes a release only when it needs it](#a-consumer-takes-a-release-only-when-it-needs-it) sets out for
  other releases.

## A project takes a release whole

*December 15, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a project takes a release whole, in the one commit that takes it: every part of it the project pins
  moves to it together, as [Taking a release](requesting.md#taking-a-release) sets out.
- **Why:** the rules a project follows, the instructions its sessions read and the tooling that checks it agree only
  when all three come from one release. A part left on an earlier release misses the fixes and features of the one
  taken.
- **Alternatives:** taking a release's parts one at a time.

## A session runs at most two agents of its own at once

*December 14, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a session runs at most two agents of its own at once, unless the maintainer approves more. The agents
  of every session on the machine share its run slots, as [Resource efficiency](agents.md#resource-efficiency)
  sets out.
- **Why:** the earlier rule tied the limit to the run slots and didn't say whose agents it counts, so it read as a
  limit on the whole machine. Two agents to a session keep each session's coordination and model usage in hand, and
  the run slots cap the load all of them put on the machine.
- **Alternatives:** one limit on the agents of every session together.
- **Supersedes:** [At most two agents run at once](#at-most-two-agents-run-at-once).

## Heavy runs share three run slots across the machine

*December 14, 2026 · Decided by the maintainer · Accepted · Superseded on December 24, 2026, by [Heavy runs wait only while the machine is short, and no slot counts them](#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them)*

- **Decision:** every heavy run takes one of the machine's three run slots, across every project on it, as
  [The machine's budget](agents.md#the-machines-budget) sets out. A session on an earlier release counts two,
  and takes only the first two, until its project takes `1.0.0-preview.26`.
- **Why:** with several projects' sessions at work, two slots kept a third project's heavy run waiting while two
  others ran, and the maintainer judged the machine has room for a third.
- **Alternatives:** keeping two slots.
- **Supersedes:** [Heavy runs share two run slots across the
  machine](#heavy-runs-share-two-run-slots-across-the-machine).

## A check's pass on an earlier commit counts where nothing changed since reaches it

*December 14, 2026 · Decided by a session · Accepted · Superseded in part on December 23, 2026, by [The affected set's tooling follows the choices of the session that built it](#the-affected-sets-tooling-follows-the-choices-of-the-session-that-built-it): its application through `./build.ps1 -Since`*

- **Decision:** a check's pass on an earlier commit counts for a later one, under the same configuration, where no
  file changed between them reaches that check. A map of what each check reads decides what a change reaches, and a
  file the map doesn't name reaches every check, as [The gates](verification.md#the-gates) sets out.
  Dev-Workflows' gate applies it through `./build.ps1 -Since <commit>`, as
  [the README](../README.md#dev-workflows-releases) states:
  - the documents' check always runs, and each other part runs where a file changed since that commit reaches it;
  - `build.ps1` names the paths that reach only some parts: the documents and workflows reach the documents' check
    alone, the skills and instructions the commands' cases too, and each test file its own part;
  - it counts only a pass the machine recorded, of a commit the working tree held unchanged, under the same operating
    system and PowerShell, git and Node.js versions;
  - before a push, each commit runs it from the commit before it, oldest first, on a snapshot of it.
- **Why:** on December 14, 2026, 16 commits each ran the whole gate before their push, about 51 minutes holding a
  run slot. Under the map, 6 of them would have run the documents' check alone, about 5 seconds each, 9 one part
  beside it, and 1 every part: about 11 minutes in all. Most of the gate's cost was checks rerun on inputs that
  hadn't changed, where speeding up the slowest check saved about 5 seconds a run.
- **Alternatives:**
  - rerunning a check whose inputs didn't change;
  - naming every path each part reads, where a path left out would skip a part it reaches;
  - counting a pass the machine didn't record: a CI run's on another operating system, a run's on a working tree that
    held changes, or any of a commit the gate failed on.
- **Review:** Approved by the maintainer the same day.

## Dev-Workflows keeps one gate, within a time budget

*December 14, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 26, 2026, by [Dev-Workflows' gate splits into a fast gate and a full gate, in `1.0.0-rc.7`](#dev-workflows-gate-splits-into-a-fast-gate-and-a-full-gate-in-100-rc7): the one gate*

- **Decision:** Dev-Workflows keeps one gate while it gives fast enough feedback without needless repetition. The
  gate aims to finish within two minutes, with a budget of five under normal operating conditions. Its time is
  judged across representative runs, and one slow run never justifies restructuring it. Where the gate costs too
  much, its slowest checks are sped up first. A separate fast gate comes only once the cost that remains justifies
  keeping two, and then:
  - each check is placed by what it verifies and when its feedback is needed. The documents and their diagrams, the
    module's unit tests, the agreement of the version and the manifest, and the lightweight action and command
    tests run in both gates. The expensive end-to-end scenarios and the complete automation sync run in the fast
    gate only where a change reaches them, and always in the full gate;
  - a check the fast gate leaves out stays in the affected set wherever a change reaches it;
  - both gates run locally and in CI.

  [The README](../README.md#dev-workflows-releases) states the gate and its budget.
- **Why:** the gate's time adds up across commits. Ten commits take 25 minutes at two and a half minutes a run, and
  50 at five, on a machine several projects share. Keeping two gates costs work of its own, which only the time it
  saves can justify, as [the guiding principle](../README.md#the-guiding-principle) asks.
- **Alternatives:** five minutes as a trigger that splits the gate on its own; a separate fast gate now; and
  restructuring the gate on one slow run.

## Every commit passes the fast gate before it's pushed, except one that lands through an integration branch

*December 14, 2026 · Decided by the maintainer · Accepted · Superseded on December 30, 2026, by [Every commit builds, and a change's tip passes its affected set before `dev` moves to it](#every-commit-builds-and-a-changes-tip-passes-its-affected-set-before-dev-moves-to-it)*

- **Decision:** every commit passes the fast gate before it's pushed, except a commit that lands through an
  integration branch. A previous successful run satisfies this where it covered the same commit, inputs and
  configuration, and so does a broader verification that includes every fast-gate check. Every commit still builds
  on its own and holds a whole change, as [The gates](verification.md#the-gates) and
  [Commits](commits.md#what-a-commit-holds) set out. On an integration branch:
  - each agent verifies its own changes through their affected set, and again each check whose inputs a rebase
    changed;
  - the integration run verifies the combined result, the branch's tip, with the full gate in CI, and so does the
    SDK taker's run for its patch;
  - `dev` advances only to the exact commit that run passed on, and a tip that changes passes a run of its own.
- **Why:** the integration run verifies the branch's tip alone: a commit that breaks the build and the next one that
  fixes it pass that run together, so it can't stand for a fast-gate pass on each commit. Running the fast gate on
  every commit of the branch after every rebase would add considerable redundant work, more as the projects grow. A
  commit that builds on its own keeps debugging, reverting and bisecting possible.
- **Alternatives:** the fast gate on every commit of an integration branch after every rebase; and saying a commit on
  an integration branch meets the fast gate through the integration run, a guarantee that run doesn't give.
- **Supersedes:** [Every commit passes the fast gate before it's pushed, and a pass that covers it
  counts](#every-commit-passes-the-fast-gate-before-its-pushed-and-a-pass-that-covers-it-counts).

## Dev-Workflows' features status keeps outstanding work apart from open decisions

*December 14, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** [the features status](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.4/docs/features-status.md) lists the work outstanding beside the features apart
  from the decisions open. A gap the maintainer approved closing, such as a missing test, is outstanding work until
  it's done, never an open decision. A scenario that hasn't run yet gives its expected result.
- **Why:** once the maintainer approves closing a gap, nothing about it is left to decide, and listing it among the
  decisions open would hide that work remains. A scenario's result isn't verified until it runs.
- **Alternatives:** listing an approved gap among the decisions open; and calling a scenario's expected result
  verified before it runs.

## CI runs each gate on the triggers one table lists

*December 14, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** one table, in [When CI runs each gate](verification.md#when-ci-runs-each-gate), lists every
  trigger that starts CI and the gate each one runs:
  - the full gate on a push to an integration branch, to `candidate` or to a long-term line's branch, and on the
    schedule where `dev` moved;
  - what a dispatch asks for;
  - the fast gate on an outside contributor's pull request;
  - the release check on a release tag's push;
  - a check of its own on the schedule of a check whose input changes outside the repository.

  Nothing else starts CI. The rules, the instructions and the skills link to the table and name no count of
  occasions.
- **Why:** "CI runs on four occasions, and nothing else starts it" sat beside three more runs the same section and
  the workflows start. A count written into several documents, instructions and skills would have to change in each
  of them with every trigger, where one table changes once.
- **Alternatives:** keeping four occasions for the full gate and listing the other runs after them; and a count of
  occasions in the governing rule.
- **Supersedes:** [CI runs on four occasions alone](#ci-runs-on-four-occasions-alone).

## Each part of a member's documentation has its own purpose

*December 14, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a summary says what a member represents or does. Parameter documentation gives the values a parameter
  accepts, what happens when an optional one is given and when it's omitted, and its default. Return documentation
  says what the member returns under each condition that applies. Remarks hold further behavior, constraints and
  non-trivial mechanisms, and an inline comment holds an important constraint the code can't express clearly. A
  summary states a condition only where the member's purpose can't be understood without it, and never a default, as
  the `dev-workflows-documenting` skill's
  [Doc comments and comments](../.claude/skills/dev-workflows-documenting/SKILL.md#doc-comments-and-comments) sets out.
- **Why:** "say what a thing can do where the code allows either" read two ways, and the ban on a clause about
  conditions or defaults left open whether it covered a summary or every comment, while an inline comment may state
  a constraint. Giving each part its purpose resolves both.
- **Alternatives:** a ban on conditions and defaults in every comment; and describing an optional parameter by the
  case where it's given alone.

## Every commit passes the fast gate before it's pushed, and a pass that covers it counts

*December 14, 2026 · Decided by the maintainer · Accepted · Superseded on December 14, 2026, by [Every commit passes the fast gate before it's pushed, except one that lands through an integration branch](#every-commit-passes-the-fast-gate-before-its-pushed-except-one-that-lands-through-an-integration-branch)*

- **Decision:** every commit passes the fast gate before it's pushed. A previous successful run satisfies this where
  it covered the same commit, inputs and configuration, and so does a broader verification that includes every
  fast-gate check. The affected set and the full gate keep their own rules, as
  [The gates](verification.md#the-gates) sets out.
- **Why:** "it runs before every push, where a change reaches everything" read as if the fast gate ran before a push
  only where a change reached everything, though every commit passes it. Running it again where a pass already
  covers the commit repeats work that has been verified, against
  [the guiding principle](../README.md#the-guiding-principle).
- **Alternatives:** the reading that a change reaching less than everything skips the fast gate; and running it again
  where a pass already covers the commit.

## A rule has one home, and the documents are written for a first reading

*December 13, 2026 · Decided by a session · Accepted · In force*

- **Decision:** Dev-Workflows' documents, its project and machine rules and its skills are written so a reader finds
  each rule fast and understands it on a first reading. Each section leads with its rule, then its reason, then its
  exceptions; sentences are short, with one point each; and lists carry parallel items. A rule has one home, the
  document whose topic it is, stated in full there and in a sentence with a link elsewhere. The instructions and the
  skills keep a short statement of each rule they carry, and the development cycle keeps a bullet for each step, as
  [The writing standard](records.md#the-writing-standard) sets out. A rewrite for readability keeps every
  obligation at its strength, every heading's text and every link, and an independent reviewer compares what the
  text requires before and after. The rewrite of every document went into `1.0.0-preview.26`, the machine rules
  included, at the maintainer's word.
- **Why:** the documents stated the rules correctly but read densely, with an average sentence of 19 words and 116
  sentences over 35. A reader's time is the cost [the guiding principle](../README.md#the-guiding-principle) reduces,
  and a rule restated at length in several places costs every edit a search for its copies.
- **Alternatives:** holding the rewrite for the next release; and leaving the machine rules as they were, which would
  have spared every known consumer a check of the candidate's machine rules.
- **Review:** Approved by the maintainer the same day.

## Dev-Workflows makes managing any number of projects feel as close as possible to managing one

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** this is Dev-Workflows' guiding principle. Every change to it, its architecture, features, automation,
  documents and rules, a new rule included, is weighed by the work it removes against the work it adds, for each
  project and for Dev-Workflows itself, and by how that effort scales as more projects follow it. Complexity must
  justify its ongoing cost, wherever that cost is incurred. A design and a review in any project weigh a change the
  same way, as [The guiding principle](../README.md#the-guiding-principle) and
  [Reviewing a change](verification.md#reviewing-a-change) set out.
- **Why:** Dev-Workflows serves a growing set of projects, each with its own cycle, dependencies, releases and
  maintenance. Its value is that switching between them, verifying them and releasing them take less attention, and
  a problem found in one improves every other. Each rule, document or verification step it adds is work every
  project and Dev-Workflows carry from then on, so one that adds more than it removes works against its purpose.
- **Alternatives:** weighing a change to Dev-Workflows by its correctness alone.

## A release is ready once its planned work lands, and the maintainer starts it

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a release is ready to be cut once its planned work has landed, and the maintainer decides when to start
  it. Once started, the release goes through its required checks, its consumers' pre-tests and its publication without
  further approval, unless a decision or an exception needs the maintainer. It carries every fix known when its
  candidate is cut, and whatever a pre-test finds goes into the same release, as
  [When a release is cut](releases.md#when-a-release-is-cut) sets out.
- **Why:** "as soon as its planned work lands" read as a trigger a session could act on, and a session took the
  approval of a release's planned work as leave to start it. The maintainer decides when each release happens.
- **Alternatives:** cutting a candidate as soon as its planned work lands; and asking the maintainer again at each step
  of a release they started.
- **Supersedes:** [A release is cut as soon as its planned work lands, with every fix known by
  then](#a-release-is-cut-as-soon-as-its-planned-work-lands-with-every-fix-known-by-then).

## The documents' check reads Markdown with Markdig, the parser PowerShell ships

*December 13, 2026 · Decided by a session · Accepted · In force*

- **Decision:** the documents' check finds a document's code blocks through Markdig, the CommonMark parser PowerShell 7
  ships beside itself: fenced and indented blocks, at any depth of lists and quotes. A link in a code block isn't
  checked, and a fenced block whose info string's first word is `mermaid` is a diagram, as `Test-DocumentLink` and
  `Test-DocumentDiagram` in [The tooling](../README.md#the-tooling) set out.
- **Why:** GitHub reads code blocks as CommonMark sets out, through lists, quotes and indentation, and a parser that
  follows the specification finds the same blocks. Markdig comes with PowerShell 7, so it adds nothing to install.
- **Alternatives:** a fence reader written for the check, which would have to follow CommonMark's container rules
  itself; and a Markdown parser in Node.js, which every project would then need, with a diagram or without one.
- **Review:** Approved by the maintainer the same day.

## The diagram check runs Mermaid itself, installed only where a document holds a diagram

*December 13, 2026 · Decided by a session · Accepted · In force*

- **Decision:** the documents' check parses each diagram with the whole of Mermaid, at the versions
  `modules/mermaid` pins, under jsdom in Node.js. npm installs it when the check runs, into the project's
  `.sandbox/tools`, in a folder named for the hash of the parser's files, and only where a document holds a diagram.
  It takes Node.js 20.19 or later in 20, 22.13 or later in 22, or 24 or later, as its packages' engines ask, as
  `Test-DocumentDiagram` in [The tooling](../README.md#the-tooling) sets out.
- **Why:** Mermaid's own parse covers every diagram type, as Mermaid reads it before it draws one. An install only
  where a document holds a diagram leaves a project without one needing neither Node.js nor the packages, and the
  folder named for the hash installs afresh when the pins change.
- **Alternatives:** `@mermaid-js/parser` alone, which parses only the newer diagram types; Mermaid's command line,
  which draws each diagram in a browser it downloads; and the packages committed to the repository.
- **Review:** Approved by the maintainer the same day. Approved with: no cache of the install in CI, since it costs a
  run a few seconds; and a diagram's look reviewed where GitHub renders it, which the parse can't check.

## A check made by hand becomes a tool

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a check a session repeats by hand, whose answer is the same for every reader, is proposed as a tool:
  in the project's own scripts where only it needs the check, and in the shared tooling where every project would run
  it. A check that needs judgment stays in review, as
  [A check made by hand becomes a tool](verification.md#a-check-made-by-hand-becomes-a-tool) sets out.
- **Why:** a check made by hand is skipped or made differently by each session, and a tool makes it the same way in
  every project, on the machine and in CI. The Mermaid check in the documents' check began as a parse run by hand.
- **Alternatives:** leaving such a check to each session's diligence.

## A release starts only on the maintainer's word that names it

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a release starts only on the maintainer's word that names it, and a version opens only on the
  maintainer's word, as any change to a version does. Approving the work a release carries approves the work alone.
  Once the maintainer has started a release, it runs to its end without asking at each step, as
  [After asking the maintainer](permissions.md#after-asking-the-maintainer) sets out.
- **Why:** the maintainer decides when each release happens. A session read the approval of the work planned for the
  next preview as leave to release it.
- **Alternatives:** reading an approval of a release's work as leave to open its version or start it.

## Every known consumer checks a candidate that changes the machine rules

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a candidate that changes what the machine rules say, beyond the release their links name, is checked
  by every known consumer before it's released. Each stays on the release it pins and reads the candidate's machine
  rules beside that release's project rules and skills. A candidate that changes only project rules, skills or
  tooling is tested by the consumers that use what it changes, as
  [Pre-testing a candidate](requesting.md#pre-testing-a-candidate) sets out.
- **Why:** a machine installs the newest release's machine rules, so they reach every project on it whatever release
  it pins. The rules said they stay compatible, and nothing checked that they did.
- **Alternatives:** treating a release that changes only rules as needing no pre-test, as `1.0.0-preview.25` was
  treated.

## A session carries out its own recommendations within the approved work

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a session carries out its own recommendations where they fall within the approved scope of its work
  and its permissions. One that adds scope, changes an approved design, reverses a recorded decision or needs a
  permission the session lacks goes to the maintainer, with its reasoning and the solution it proposes, as
  [Asking](reporting.md#asking) sets out.
- **Why:** the earlier decision had a session carry out every recommendation, which would let it widen its own scope
  unchecked. The limit keeps a session's autonomy within its work, and the project's direction with the maintainer.
- **Alternatives:** carrying out every recommendation, and leaving every recommendation to the maintainer.
- **Supersedes:** [A session finishes its work without loose ends](#a-session-finishes-its-work-without-loose-ends).

## A decision that changes is superseded, never rewritten

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** an entry stays once it's written. A decision that changes is marked superseded on its date and linked
  to the entry that replaces it, and the replacement says why the earlier decision no longer holds, as
  [What outlives a session](records.md#what-outlives-a-session) sets out.
- **Why:** a growing record that rewrote its entries would lose why the project moved, and one that kept both
  without marks would hold instructions that contradict each other.
- **Alternatives:** editing an entry in place, and removing one that no longer holds.

## The decision record holds what a later session must keep

*December 13, 2026 · Decided by a session · Accepted · In force*

- **Decision:** the record holds each rule, design, policy or trade-off the maintainer set, and each choice between
  approaches a session made that the code and the documents don't explain. A decision about one piece of work alone,
  approving a task, granting a permission, or letting a release go ahead or a deployment climb a rung, gets no entry,
  as [What outlives a session](records.md#what-outlives-a-session) sets out.
- **Why:** the review of the rules that asked for the record found "every decision" without a scope: read literally,
  it would record every task's approval and every release's go-ahead, and bury the decisions a later session needs.
- **Alternatives:** recording the maintainer's decisions alone, which would leave out the choices sessions make in
  design, testing and implementation.
- **Review:** Approved by the maintainer the same day.

## A change no session makes gets a check of its own where it lands

*December 13, 2026 · Decided by a session · Accepted · In force*

- **Decision:** an outside contributor's pull request gets the independent review a risky change gets, and lands only
  on the maintainer's word. The SDK taker's patch, which moves only the pinned SDK and the lock files its restore
  moved, lands on its integration run alone, as [Reviewing a change](verification.md#reviewing-a-change) sets
  out.
- **Why:** the review rule covered the changes sessions make, and left these two undecided.
- **Alternatives:** reviewing the SDK taker's patch, since it carries no change a reviewer could weigh beyond its
  version and lock files, which its integration run checks.
- **Review:** Approved by the maintainer the same day. Approved with: the exception held strictly to the taker's
  automated patch, a newer patch of the pinned feature band and the lock files its restore moved. Any other change,
  automated or not, is reviewed by its risk.

## A new area, or a change to how an area is built, needs a design

*December 13, 2026 · Decided by a session · Accepted · In force*

- **Decision:** a change needs a design where it adds an area, which is a part of the project with concepts of its
  own, or changes how an area is built. A feature within an area needs one only where it changes how the area is
  built, and a change to a contract the project already states, such as a rule or a parameter, is approved as its
  task and reviewed as a risky change, as [The documents](records.md#the-documents) sets out.
- **Why:** the review of the rules that asked for designs found that "a change to a public contract" would ask for a
  design before every change to a project whose rules are its contract, Dev-Workflows' own included, and that "a new
  feature" and "a new area" left a session unsure which one needed a design.
- **Alternatives:** a design for every change to a public contract.
- **Review:** Approved by the maintainer the same day.

## A change is reviewed before it lands, by its risk

*December 13, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 24, 2026, by [The work goes faster: speed first, one review for each batch, and lighter records](#the-work-goes-faster-speed-first-one-review-for-each-batch-and-lighter-records): a risky change's own independent review before it lands*

- **Decision:** the session reviews its own diff before each commit. A risky change also gets an independent reviewer
  that sees the diff, the task, the rules, the documents it touches and the recorded decisions, and never the
  session's reasoning. The maintainer reviews any change's code whenever they choose, and reads what a release
  carries before its candidate is cut, as [Reviewing a change](verification.md#reviewing-a-change) sets out.
- **Why:** no rule had anyone review a change's code before it landed. Review by risk puts independent eyes where a
  mistake costs the most, keeps `dev` moving, and leaves the maintainer's attention for decisions and designs.
- **Alternatives:** the maintainer reviewing every change through a pull request, since every change would wait for
  them and `dev` would stand still between reviews; and a reviewer agent on every change, since it costs an agent per
  change, typos included.

## An area that needs a design is built only from a design the maintainer approved

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** an area that needs a design starts from a design the maintainer approved, written into its design
  document before the first change that builds it, as [The documents](records.md#the-documents) sets out.
- **Why:** the rules kept each design as a document, but let its implementation start before the maintainer had
  approved it.
- **Alternatives:** nothing else was proposed.

## Every decision is written into the decision record, for the maintainer to review

*December 13, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 24, 2026, by [The work goes faster: speed first, one review for each batch, and lighter records](#the-work-goes-faster-speed-first-one-review-for-each-batch-and-lighter-records): which choices are decisions*

- **Decision:** a decision is written into the project's decision record in the session where it's taken, with why and
  what was turned down, and the task's report names it, so the maintainer reviews it as written. A session reads the
  decisions recorded for an area before it changes it, as
  [What outlives a session](records.md#what-outlives-a-session) sets out. Dev-Workflows' decision record is this
  file.
- **Why:** decisions lived in conversations and in a session's memory, which end with the session, so a later session
  could reverse one unaware, and the maintainer couldn't review them as written.
- **Alternatives:** nothing else was proposed.

## The development cycle shows where the maintainer reviews the work

*December 13, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** [The development cycle](development-cycle.md) marks each point where the maintainer reviews the
  work, apart from the steps they take.
- **Why:** the diagram showed the maintainer's actions, and none of their reviews.
- **Alternatives:** nothing else was proposed.

## The whole cycle is kept in one document of the rules

*December 12, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** [The development cycle](development-cycle.md) shows the whole cycle, each step from a change to a
  consumer taking its release, who acts at it, and the document that sets its rule.
- **Why:** the cycle belongs beside the rules it summarizes, changed and released with them.
- **Alternatives:** the name `docs/workflow.md`, since "workflow" names a GitHub Actions workflow file in this
  repository; and a diagram on a whiteboard outside the repository, deleted once the document landed, since nothing
  would keep it current.

## Every project follows the same rules, patterns and cycle

*December 11, 2026 · Decided by the maintainer · Accepted · Superseded in part on January 2, 2027, by [The engine is built around configurable workflows, and each project configures what it needs](#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs): a need one project shows met for every project or none, and a project whose rule departs aligning*

- **Decision:** a change to Dev-Workflows serves every project alike, and a need one project shows is met for every
  project or not at all. A project whose own rule departs from Dev-Workflows aligns, as
  [The rules a change keeps](proposals/development-cycle-design.md#the-rules-a-change-keeps) sets out.
- **Why:** Dev-Workflows exists so that every project follows the same path: the same guidelines, the same patterns
  and the same cycle.
- **Alternatives:** an option on the candidate command for one project's commit scope. That project aligned its commit
  rule with the shared one instead.

## A release is cut as soon as its planned work lands, with every fix known by then

*December 10, 2026 · Decided by the maintainer · Accepted · Superseded on December 13, 2026, by [A release is ready once its planned work lands, and the maintainer starts it](#a-release-is-ready-once-its-planned-work-lands-and-the-maintainer-starts-it)*

- **Decision:** a candidate is cut as soon as the work planned for its release has landed, and released as soon as its
  pre-tests pass. Whatever a pre-test finds goes into the same release, as
  [When a release is cut](releases.md#when-a-release-is-cut) sets out.
- **Why:** a release costs nothing to a project that doesn't need it, and a known fix left out turns one release into
  two.
- **Alternatives:** a weekly release; and releasing with a known fix outstanding.

## `dev` keeps moving while a candidate is tested, and a release needs no promotion pull request

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the release command releases the commit the consumers tested, held to five checks, while `dev` goes on
  taking changes, as [Releases](proposals/development-cycle-design.md#releases) sets out.
- **Why:** most candidates pass on their first cut, so a pause would hold `dev` for nothing, and the release command
  releases nothing the consumers didn't test.
- **Alternatives:** pausing `dev` while a candidate is tested; and a promotion pull request into `main`.

## Each project's rules and skills come from the release it pins

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the machine rules stay at the user level, and each project's rules and skills are installed in the
  project from the release it pins, as [The instructions](proposals/development-cycle-design.md#the-instructions) sets out.
- **Why:** every project followed the newest release at once, so each release moved every project.
- **Alternatives:** the skills at the user level, since a user-level copy hides the project's pinned one.

## One GitHub App serves the automation, installed on all repositories

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** one GitHub App runs the CI watcher and the SDK taker for every project, installed on all of each
  owner's repositories, and each project's `dev-workflows.json` names the jobs it takes, which the
  automation sync command applies daily, as [The automation](../README.md#the-automation) and
  [Set up automation](../README.md#set-up-automation) set out.
- **Why:** no API token can add a repository to an installation on selected repositories, so each new project would
  wait on a click in the App's settings, and configuration by hand drifts from what each project asked for.
- **Alternatives:** installations on selected repositories; a classic personal access token to add repositories; and a
  separate App for the watcher, which was deleted.

## The project is named Dev-Workflows

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the name is written Dev-Workflows, and dev-workflows where a lowercase form fits, such as a path or a
  slug, everywhere.
- **Why:** a concept keeps one name across code, documents and messages.
- **Alternatives:** "Dev Workflows", with a space.

## The repository's layout

*December 10, 2026 · Decided by the maintainer · Accepted · Superseded in part on December 31, 2026, by [The engine's code is in `engine/`](#the-engines-code-is-in-engine): the folder `engine/`, which holds the engine with its own tests*

- **Decision:** `modules/` holds the module, `actions/` each action with its script, `commands/` the commands,
  `automation/` the automation's workflow templates and scripts, `rulesets/` the rulesets' definitions, and `tests/`
  the cases of each, as [Dev-Workflows' releases](../README.md#dev-workflows-releases) sets out.
- **Why:** each name says what its folder holds, and the whole layout was settled before anything moved.
- **Alternatives:** nothing else was proposed.

## A scheduled run takes its checks from the branch it checks

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the nightly run calls the checks' workflow at `dev`, so the jobs that check `dev` and the code they run
  come from the same commit, as
  [A schedule runs where its branch moved](verification.md#a-schedule-runs-where-its-branch-moved) sets out.
- **Why:** a scheduled run runs the default branch's workflow, so `main`'s jobs checked `dev`'s code, and a part of
  the build renamed on `dev` failed every nightly run until the next release.
- **Alternatives:** keeping `main`'s checks, with a temporary alias in the build for each renamed part until its
  release.

## A repository's rulesets follow the release it pins

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the automation sync command holds each repository's rulesets to the definitions of the release its
  `.claude/dev-workflows.json` records, from that release's checkout. A repository whose release isn't installed on
  the machine is left as it is, and named, as [Set up automation](../README.md#set-up-automation) sets out.
- **Why:** held to the checkout the command runs from, a release that changes the rulesets would reach every project
  at once, whatever release it follows.
- **Alternatives:** holding every repository to the definitions of the checkout the command runs from.

## A repository's default branch is `main`, and applying the rulesets switches it

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** `-Apply` on the rulesets command switches a default branch other than `main` to `main` before it
  writes the rulesets, and the automation sync command does the same where it applies them. A repository with no
  `main` yet keeps its default, and is named, as [The rulesets command](../README.md#the-rulesets-command) sets out.
- **Why:** GitHub fires a schedule from the default branch, a ruleset naming the default branch applies to it, and a
  fresh clone gets it, so the default branch is the release's.
- **Alternatives:** naming the repository every day and leaving the switch to its settings.

## The automation runs from a private repository, at a Dev-Workflows commit it pins

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a private automation repository runs the CI watcher's and the SDK taker's schedules, from the scripts
  of a Dev-Workflows commit it pins. Each release moves the pin to itself, and a fix goes live early by moving the pin
  to it, as [Where it runs](proposals/development-cycle-design.md#where-it-runs) sets out.
- **Why:** a fix to the automation reaches every project without a release and without a change in any project, a
  private repository keeps its schedules running however long it goes without a commit, and the scripts stay where
  Dev-Workflows' gate tests them.
- **Alternatives:** the schedules in Dev-Workflows' own repository, where a scheduled run takes the default branch's
  workflow, so each fix to a job waited for a release.

## The SDK taker's restore holds no secret, and its write runs no project code

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the taker restores with the new SDK in a job that holds no token and no secret. The job that holds the
  write token commits the pins and the moved lock files in one commit, and runs none of the project's code, as
  [The SDK taker](proposals/development-cycle-design.md#the-sdk-taker) sets out.
- **Why:** a restore runs the project's own code, so it never runs beside a token that writes to the repositories the
  App reaches.
- **Alternatives:** a restore beside the write token; and a second commit carrying the lock files the project's own CI
  found, as `1.0.0-preview.15` to `1.0.0-preview.18` made it.

## The command that signs a release runs none of the candidate's code

*December 10, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the release command runs from a released Dev-Workflows checkout, outside the project's clone, and reads
  the commit and the gate's record as data, as
  [The rules a change keeps](proposals/development-cycle-design.md#the-rules-a-change-keeps) and
  [The release command](../README.md#the-release-command) set out.
- **Why:** what's being released can't change what signs it.
- **Alternatives:** nothing else is recorded.

## The CI watcher reports each incident once

*December 10, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** the CI watcher keys a failure by its repository, workflow and branch and the last successful run before
  it. Later failures share the key, a success ends the incident, and a failure after that starts a new one, as
  [The CI watcher](../README.md#the-ci-watcher) sets out.
- **Why:** as the change that made it shows: keyed by each failed run, a failure that went on failing was reported
  again on every run. Keyed by the last success, it's reported once until it's fixed, and a regression after a
  recovery is reported afresh.
- **Alternatives:** a key for each failed run, as the watcher used before `1.0.0-preview.19`.
- **Review:** Introduced in `1.0.0-preview.19`.

## A consumer takes a release only when it needs it

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a consumer takes a release when it answers that consumer's request, fixes a failure it meets or a
  security flaw in what it uses, or carries something it's about to use, as
  [Taking a release](requesting.md#taking-a-release) sets out.
- **Why:** seven releases in two days each moved every project.
- **Alternatives:** every project taking every preview.

## Every known consumer hears of each release, and only those it concerns take it

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** once a release is published, the producer tells every known consumer, naming the consumers the
  release concerns and why. The others stay on the release they pin, as
  [Release notes](requesting.md#release-notes) sets out.
- **Why:** every project on the machine reads the machine rules of the newest release, so each one needs to know of
  it, while only the projects it concerns have anything to do.
- **Alternatives:** telling only the project whose request the release answers; and telling every project how to take
  it, which once moved every project at once.

## The SDK taker lands only in a project that opts in

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the SDK taker writes only to a project whose `dev-workflows.json` turns it on, as
  [The SDK taker](../README.md#the-sdk-taker) sets out. A test repository of Dev-Workflows' own stays, where the
  producer tests what runs only on a release, as [Pre-testing a candidate](requesting.md#pre-testing-a-candidate) sets
  out.
- **Why:** the taker writes to another project's `dev`, so each project chooses it.
- **Alternatives:** archiving the test repository once the taker ran live.

## `actions/sdk-locks` holds lock files to the pin on every branch

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** in a project that keeps lock files and takes its SDK patches through the SDK taker,
  `actions/sdk-locks` fails a run on any branch where a restore with the pinned SDK, evaluating every package afresh,
  moves a lock file. It stays the lock-file check now that the taker restores for itself, as
  [The checks](../README.md#the-checks) sets out.
- **Why:** a commit that leaves the lock files out of step fails where it's made, so the taker's commit carries only
  what the patch moves.
- **Alternatives:** a rule in the README alone, which a commit that forgets it would pass.

## A new feature is used for real before it's released

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** at least one consumer that will use a new feature runs it on the candidate, in the work it's for, as
  [Pre-testing a candidate](requesting.md#pre-testing-a-candidate) sets out.
- **Why:** the fixes after each release came from features released before anyone used them for real.
- **Alternatives:** a pre-test alone, in a mode that only reads.

## A producer's known consumers declare themselves

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a producer's known consumers are the projects on the maintainer's machine whose own instructions say
  they take its releases, and each project with an open request. No list of them is kept, as
  [Filing a request](requesting.md#filing-a-request) sets out.
- **Why:** a public producer can't name a private consumer, so a list in its records would leave those consumers
  unasked and untested.
- **Alternatives:** a private list of consumers, on the machine or in a private repository.

## A consumer tests a candidate the way it takes the release

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** each consumer tests a candidate the way it takes the producer's releases: a package from a local feed,
  an Action pinned at the candidate's commit on a branch of its own, and a command or a rule from the candidate's
  checkout. An Action that only a release or a publication runs is never started for a test, as
  [Pre-testing a candidate](requesting.md#pre-testing-a-candidate) sets out.
- **Why:** an Action runs only in CI, so a package's way can't test it, and starting a release's workflow would
  release.
- **Alternatives:** a package's way alone; and leaving such Actions to the producer's own CI.

## The maintainer plans each release in the record of requests

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the maintainer plans each release and decides when its candidate is cut. The record of requests marks
  the release each request is planned for, as [When a release is cut](releases.md#when-a-release-is-cut) sets
  out.
- **Why:** the rule "once the planned work has landed" said neither who plans a release nor where the plan is written.
- **Alternatives:** a plan written nowhere.

## The producer asks before building, and its consumers pre-test each candidate

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** the producer asks the known consumers a change reaches how they use what it touches, before building
  it. Each consumer that uses what a candidate changes tests it by a time the producer gives, until a round finds
  nothing new, and a consumer that hasn't answered by then is named to the maintainer, as
  [Requests](requesting.md) sets out.
- **Why:** fixes were released one at a time, each moved every project, and another fix followed.
- **Alternatives:** following it from a session's memory with the documents unchanged; and releasing each fix as it's
  built.

## Each SDK patch lands through the SDK taker's integration run

*December 9, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** a daily job commits each new patch of a project's pinned SDK on `integration/sdk-<version>`, through
  GitHub's API, which signs it. The project's full workflow runs there, and `dev` fast-forwards to the commit once it
  passes, as [The SDK taker](../README.md#the-sdk-taker) sets out.
- **Why:** it lands a patch the way the projects land their work, within their rulesets for signed commits and a
  linear history.
- **Alternatives:** Dependabot's pull requests into `dev`, which would need squash merges and a change to the
  rulesets; and taking each patch by hand.

## A session finishes its work without loose ends

*December 8, 2026 · Decided by the maintainer · Accepted · Superseded on December 13, 2026, by [A session carries out its own recommendations within the approved work](#a-session-carries-out-its-own-recommendations-within-the-approved-work)*

- **Decision:** a session carries out its own recommendations rather than listing them, and builds a follow-up that
  something else triggers so that it carries itself out. Only a decision that's the maintainer's stays open, asked once
  with a recommendation, as [Asking](reporting.md#asking) sets out.
- **Why:** the maintainer reads an open item with a recommendation as work left undone.
- **Alternatives:** ending a task with recommendations the session could carry out itself.

## At most two agents run at once

*December 7, 2026 · Decision-maker not recorded · Accepted · Superseded on December 14, 2026, by [A session runs at most two agents of its own at once](#a-session-runs-at-most-two-agents-of-its-own-at-once)*

- **Decision:** at most two agents run at once, matching the machine's two run slots, unless the maintainer approves
  more, as [Resource efficiency](agents.md#resource-efficiency) sets out.
- **Why:** two agents balance what parallel work gains against the contention for the machine, the coordination
  between agents and the model usage each adds.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.11`. Reasons confirmed by the maintainer on December 13, 2026.

## A project releases monthly from its `1.0.0`

*December 5, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** a project's regular release is monthly, supported until the next month's release, and a project takes
  up the monthly and the long-term kinds at its `1.0.0`, as [Monthly](versions.md#monthly) sets out.
- **Why:** a monthly release gives consumers a predictable upgrade schedule and keeps its maintenance manageable.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.10`. Reasons confirmed by the maintainer on December 13, 2026.

## One release a year is long-term, supported for two years

*December 5, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** once a year, one monthly release is named long-term. Its line takes a branch of its own and is
  supported for two years, so each line overlaps the next by a year, as [Long-term](versions.md#long-term) sets
  out.
- **Why:** a consumer that needs stability stays on a long-term line without the producer maintaining every release,
  and two years' support gives a year to move from one line to the next.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.10`. Reasons confirmed by the maintainer on December 13, 2026.

## CI runs on four occasions alone

*December 5, 2026 · Decision-maker not recorded · Accepted · Superseded on December 14, 2026, by [CI runs each gate on the triggers one table lists](#ci-runs-each-gate-on-the-triggers-one-table-lists)*

- **Decision:** CI runs on the integration branch, a push to `candidate` or to a long-term line's branch, the schedule
  where `dev` moved, and a dispatch with its reason. An outside contributor's pull request runs the fast gate, as
  [CI runs on four occasions](verification.md#when-ci-runs-each-gate) sets out.
- **Why:** on a private repository even a small job costs minutes on every push, and the gate a change ran before its
  push is its check.
- **Alternatives:** CI on every push, as `1.0.0-preview.8` ran it.
- **Review:** Introduced in `1.0.0-preview.9`. Confirmed by the maintainer on December 13, 2026. Corrected on December
  13, 2026: among pushes, `1.0.0-preview.9` ran CI on a push to `candidate` or to an integration branch. A push to a
  long-term line's branch joined the occasions in `1.0.0-preview.10`, which brought the long-term lines.

## Several agents' work is integrated in CI, never on the machine

*December 5, 2026 · Decision-maker not recorded · Accepted · Superseded on December 30, 2026, by [Every commit builds, and a change's tip passes its affected set before `dev` moves to it](#every-commit-builds-and-a-changes-tip-passes-its-affected-set-before-dev-moves-to-it)*

- **Decision:** the integration run is the project's full workflow on the pushed integration branch, in CI, and `dev`
  moves only once it passes, as [The integration run](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#the-integration-run) sets out.
- **Why:** a broad run on the machine would hold the machine every agent needs.
- **Alternatives:** the integration run on the machine, as releases before `1.0.0-preview.9` ran it.
- **Review:** Introduced in `1.0.0-preview.9`. Confirmed by the maintainer on December 13, 2026.

## Dev-Workflows defines each repository's rulesets

*December 5, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** the branch rules are rulesets defined in Dev-Workflows' `rulesets/`. The rulesets command checks and
  applies them, never deletes one, and leaves an organization's rulesets to its settings, as
  [Landing work](branches.md#landing-work) and [The rulesets command](../README.md#the-rulesets-command) set out.
- **Why:** a project's settings then follow the release it follows.
- **Alternatives:** rulesets copied into each repository by hand.
- **Review:** Introduced in `1.0.0-preview.8`. Confirmed by the maintainer on December 13, 2026.

## Nothing public names a private consumer

*December 4, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** Dev-Workflows' documents, records, commits, examples and logs never name a private consumer or its
  repository. Examples use placeholders, and the automation masks repository names in its logs, as
  [Filing a request](requesting.md#filing-a-request) sets out.
- **Why:** Dev-Workflows' repository and its logs are public, and some consumers' repositories are private.
- **Alternatives:** a list in the README of the projects that follow Dev-Workflows.
- **Review:** Introduced in `1.0.0-preview.7`. Confirmed by the maintainer on December 13, 2026.

## A commit carries no attribution trailer

*December 4, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** a commit message carries no attribution trailer, such as `Co-Authored-By`, as the machine rules and
  [The message](commits.md#the-message) set out.
- **Why:** the history stays on the change and the author responsible for it, whatever tools helped make it.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.6`. Reasons confirmed by the maintainer on December 13, 2026.

## Heavy runs share two run slots across the machine

*December 4, 2026 · Decision-maker not recorded · Accepted · Superseded on December 14, 2026, by [Heavy runs share three run slots across the machine](#heavy-runs-share-three-run-slots-across-the-machine)*

- **Decision:** every heavy run takes one of the machine's two run slots, across every project on it: a gate, a whole
  test project, a browser suite, anything that starts database servers, browsers or an emulator, as
  [The machine's budget](agents.md#the-machines-budget) sets out.
- **Why:** builds, browsers, databases and test suites running at once would exhaust the resources every session on
  the machine shares.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.6`. Reasons confirmed by the maintainer on December 13, 2026.

## A release tag's signature is verified through GitHub

*November 5, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** the maintainer signs each release tag with a key their GitHub account holds, under an email it has
  verified, and the release check accepts the tag once GitHub verifies its signature, as
  [The tag](releases.md#the-tag) sets out.
- **Why:** the maintainer can then sign with any key their account holds.
- **Alternatives:** a table of the release signers' key fingerprints in the rules, which the check verified tags
  against.
- **Review:** Introduced in `1.0.0-preview.3`. Confirmed by the maintainer on December 13, 2026.

## A release is verified on a `candidate` branch

*November 5, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** the commit of `dev` selected for a release goes to `candidate`, a branch that only fast-forwards, where
  its full gate runs, and the release is that commit, as
  [Stabilizing a candidate](branches.md#stabilizing-a-candidate) sets out. In `1.0.0-preview.1`, merges into
  `dev` unrelated to the release paused while a candidate was stabilized.
- **Why:** the candidate branch holds a stable commit for verification, and the release holds exactly what was tested.
  Since `1.0.0-preview.21`, it also lets development go on while the candidate is verified, as
  [`dev` keeps moving while a candidate is tested, and a release needs no promotion pull
  request](#dev-keeps-moving-while-a-candidate-is-tested-and-a-release-needs-no-promotion-pull-request) records.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.1`. Reasons confirmed by the maintainer on December 13, 2026.

## A release is published by its project's CI, through trusted publishing

*November 5, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** a project's own release workflow publishes each release on its tag's push, through each feed's trusted
  publishing where the feed offers it, so each run holds a credential that expires with it, as
  [Publication](releases.md#publication) sets out.
- **Why:** a publication from CI can be reproduced and audited, and depends on no developer's machine, and trusted
  publishing gives it a short-lived credential rather than a stored key.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.1`. Reasons confirmed by the maintainer on December 13, 2026.

## A workflow calls Dev-Workflows' actions by the release's full commit SHA

*November 5, 2026 · Decision-maker not recorded · Accepted · In force*

- **Decision:** a project's workflows call the actions of the Dev-Workflows release it follows by that release's full
  commit SHA, with the version in a comment beside it, as [Adopting a release](../README.md#adopting-a-release) sets
  out.
- **Why:** a full SHA names the exact implementation that was reviewed, where a tag can be moved, as GitHub's guidance
  for Actions recommends.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.1`. Reasons confirmed by the maintainer on December 13, 2026.

## The tooling is written in PowerShell 7

*November 5, 2026 · Decision-maker not recorded · Accepted · Superseded in part on December 31, 2026, by [The workflow engine design is approved, with amendments](#the-workflow-engine-design-is-approved-with-amendments): the tooling moves to the .NET workflow engine in stages, and the PowerShell stays until the last stage retires it*

- **Decision:** Dev-Workflows' tooling, its module, its scripts and the commands it ships, is written in PowerShell 7,
  as [The tooling](../README.md#the-tooling) sets out.
- **Why:** PowerShell 7 runs on Windows, Linux and macOS, works natively with .NET and structured objects, packages
  reusable modules, and runs the same commands on the machine and in CI.
- **Alternatives:** unrecorded.
- **Review:** Introduced in `1.0.0-preview.1`. Reasons confirmed by the maintainer on December 13, 2026.

## Decisions by area

### Documentation and records

- [The documents check's looks at links are traced on Linux](#the-documents-checks-looks-at-links-are-traced-on-linux)
- [The documents check reads Markdown as GitHub renders it](#the-documents-check-reads-markdown-as-github-renders-it)
- [The documents check starts git's reads side by side, and keeps its buffers for one run](#the-documents-check-starts-gits-reads-side-by-side-and-keeps-its-buffers-for-one-run)
- [The roadmap shows the open work by its state, and released work leaves it for the changelog, from `1.0.0-rc.7`](#the-roadmap-shows-the-open-work-by-its-state-and-released-work-leaves-it-for-the-changelog-from-100-rc7)
- [The roadmap's conversion reads each old row by the section its state gives, and leaves the rest to the session](#the-roadmaps-conversion-reads-each-old-row-by-the-section-its-state-gives-and-leaves-the-rest-to-the-session)
- [Every proposal sits in `docs/proposals/`, and the records trace it, from `1.0.0-rc.7`](#every-proposal-sits-in-docsproposals-and-the-records-trace-it-from-100-rc7)
- [Each proposal is traced from its decision, its item and its release, and an amendment is a document of its own](#each-proposal-is-traced-from-its-decision-its-item-and-its-release-and-an-amendment-is-a-document-of-its-own)
- [The converter names old record paths in the run that moves the records, and never rewrites a link's text](#the-converter-names-old-record-paths-in-the-run-that-moves-the-records-and-never-rewrites-a-links-text)
- [An unknown supersession date and an unknown reason are written in fixed words](#an-unknown-supersession-date-and-an-unknown-reason-are-written-in-fixed-words)
- [Dev-Workflows' changelog keeps the leads a comma ended where they end at the change's subject](#dev-workflows-changelog-keeps-the-leads-a-comma-ended-where-they-end-at-the-changes-subject)
- [A status line's date is the decision's, or its recording's where the decision's own date is unknown](#a-status-lines-date-is-the-decisions-or-its-recordings-where-the-decisions-own-date-is-unknown)
- [The converter adds each released version's missing total row](#the-converter-adds-each-released-versions-missing-total-row)
- [A request's Asked by and a changelog item's comma convert no more](#a-requests-asked-by-and-a-changelog-items-comma-convert-no-more)
- [Dev-Workflows' own decisions keep the outcome and the dates their conversion gave them](#dev-workflows-own-decisions-keep-the-outcome-and-the-dates-their-conversion-gave-them)
- [Dev-Workflows' rules on requesting move to `docs/requesting.md`](#dev-workflows-rules-on-requesting-move-to-docsrequestingmd)
- [The decision record and the record of requests live in `docs/`, from `1.0.0-rc.7`](#the-decision-record-and-the-record-of-requests-live-in-docs-from-100-rc7)
- [Dev-Workflows owns the records' mechanical conversion, and converts only what a rule guarantees](#dev-workflows-owns-the-records-mechanical-conversion-and-converts-only-what-a-rule-guarantees)
- [The record form design's earlier rows add no outcome either](#the-record-form-designs-earlier-rows-add-no-outcome-either)
- [`Convert-RecordForm` stays one of the module's commands](#convert-recordform-stays-one-of-the-modules-commands)
- [Request 39 goes into `1.0.0-rc.7`: a decision may carry the fields its project declares](#request-39-goes-into-100-rc7-a-decision-may-carry-the-fields-its-project-declares)
- [Every project's records take the form their templates give, in `1.0.0-rc.7`](#every-projects-records-take-the-form-their-templates-give-in-100-rc7)
- [A root history named `<SUBJECT>-HISTORY.md` is a record of the past](#a-root-history-named-subject-historymd-is-a-record-of-the-past)
- [The link check reads another repository from a checkout given for it, and holds a project to the release of the tooling it runs](#the-link-check-reads-another-repository-from-a-checkout-given-for-it-and-holds-a-project-to-the-release-of-the-tooling-it-runs)
- [A decision record that keeps its old shape fails the documents check, from `1.0.0-rc.7`](#a-decision-record-that-keeps-its-old-shape-fails-the-documents-check-from-100-rc7)
- [A pinned document's relative link fails, but one to an anchor of its own or within its pinned folder](#a-pinned-documents-relative-link-fails-but-one-to-an-anchor-of-its-own-or-within-its-pinned-folder)
- [A pinned path that names no document, or the root, fails](#a-pinned-path-that-names-no-document-or-the-root-fails)
- [A pinned path names a folder or a document, and a project's own check names the release and its pinned paths](#a-pinned-path-names-a-folder-or-a-document-and-a-projects-own-check-names-the-release-and-its-pinned-paths)
- [A migration marks an unknown *Unknown*, and an outside link is checked by the release and the pinned folders](#a-migration-marks-an-unknown-unknown-and-an-outside-link-is-checked-by-the-release-and-the-pinned-folders)
- [An old decision record writes each new entry in the form, and several records merge into one](#an-old-decision-record-writes-each-new-entry-in-the-form-and-several-records-merge-into-one)
- [Every project meets the documentation standard, with no switch to turn it off](#every-project-meets-the-documentation-standard-with-no-switch-to-turn-it-off)
- [The work goes faster: speed first, one review for each batch, and lighter records](#the-work-goes-faster-speed-first-one-review-for-each-batch-and-lighter-records)
- [The readable records' details follow the session's choices](#the-readable-records-details-follow-the-sessions-choices)
- [One roadmap holds where the project stands and what comes next, its status reaching `dev` as it changes](#one-roadmap-holds-where-the-project-stands-and-what-comes-next-its-status-reaching-dev-as-it-changes)
- [Readable records index by area, state each entry's force, and fail on their objective checks at once](#readable-records-index-by-area-state-each-entrys-force-and-fail-on-their-objective-checks-at-once)
- [Records stay readable at size, in the release after `1.0.0-rc.4`](#records-stay-readable-at-size-in-the-release-after-100-rc4)
- [`1.0.0-rc.4` closes its scope with the shared runners and requests 23 and 25, and starts once they've landed](#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed)
- [A standing decision can approve the breaks before a first stable release, and packages can be validated from the first release candidate](#a-standing-decision-can-approve-the-breaks-before-a-first-stable-release-and-packages-can-be-validated-from-the-first-release-candidate)
- [The changelog's categories name what each holds](#the-changelogs-categories-name-what-each-holds)
- [A break is deliberate, and a release candidate takes one only on the maintainer's decision](#a-break-is-deliberate-and-a-release-candidate-takes-one-only-on-the-maintainers-decision)
- [The standard's check reads the unreleased changelog entry, and every link as the link check reads it](#the-standards-check-reads-the-unreleased-changelog-entry-and-every-link-as-the-link-check-reads-it)
- [`1.0.0-rc.4` carries the standards for documentation and agent work, the documentation structure and cleanup](#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup)
- [1.1.0 cleans up what's no longer needed](#110-cleans-up-whats-no-longer-needed)
- [The documentation structure is proposed now and built in `1.1.0` with the documentation standards](#the-documentation-structure-is-proposed-now-and-built-in-110-with-the-documentation-standards)
- [The standards for documentation and agent work are proposed for `1.1.0`](#the-standards-for-documentation-and-agent-work-are-proposed-for-110)
- [Requests 17 to 20 are answered in `1.1.0`](#requests-17-to-20-are-answered-in-110)
- [The resolution check needs no lock record of an npm peer](#the-resolution-check-needs-no-lock-record-of-an-npm-peer)
- [Request 16's pre-test shows mixed package versions from producer to consumer](#request-16s-pre-test-shows-mixed-package-versions-from-producer-to-consumer)
- [A pack job's decisions name the fingerprint algorithm](#a-pack-jobs-decisions-name-the-fingerprint-algorithm)
- [The upgrade command lists a project MSBuild can't read where its files name none of the product's packages](#the-upgrade-command-lists-a-project-msbuild-cant-read-where-its-files-name-none-of-the-products-packages)
- [The affected set's design is approved for `1.1.0`](#the-affected-sets-design-is-approved-for-110)
- [Request 16 goes into `1.0.0-rc.3` as an opt-in](#request-16-goes-into-100-rc3-as-an-opt-in)
- [The SDK taker's App bypasses the whole ruleset that asks for a pull request](#the-sdk-takers-app-bypasses-the-whole-ruleset-that-asks-for-a-pull-request)
- [The affected set's rule and tooling wait for `1.1.0`](#the-affected-sets-rule-and-tooling-wait-for-110)
- [A decision record kept before its form keeps its entries](#a-decision-record-kept-before-its-form-keeps-its-entries)
- [Dev-Workflows' features status keeps outstanding work apart from open decisions](#dev-workflows-features-status-keeps-outstanding-work-apart-from-open-decisions)
- [Each part of a member's documentation has its own purpose](#each-part-of-a-members-documentation-has-its-own-purpose)
- [A rule has one home, and the documents are written for a first reading](#a-rule-has-one-home-and-the-documents-are-written-for-a-first-reading)
- [Dev-Workflows makes managing any number of projects feel as close as possible to managing one](#dev-workflows-makes-managing-any-number-of-projects-feel-as-close-as-possible-to-managing-one)
- [The documents' check reads Markdown with Markdig, the parser PowerShell ships](#the-documents-check-reads-markdown-with-markdig-the-parser-powershell-ships)
- [The diagram check runs Mermaid itself, installed only where a document holds a diagram](#the-diagram-check-runs-mermaid-itself-installed-only-where-a-document-holds-a-diagram)
- [A release starts only on the maintainer's word that names it](#a-release-starts-only-on-the-maintainers-word-that-names-it)
- [A decision that changes is superseded, never rewritten](#a-decision-that-changes-is-superseded-never-rewritten)
- [The decision record holds what a later session must keep](#the-decision-record-holds-what-a-later-session-must-keep)
- [A change is reviewed before it lands, by its risk](#a-change-is-reviewed-before-it-lands-by-its-risk)
- [An area that needs a design is built only from a design the maintainer approved](#an-area-that-needs-a-design-is-built-only-from-a-design-the-maintainer-approved)
- [Every decision is written into the decision record, for the maintainer to review](#every-decision-is-written-into-the-decision-record-for-the-maintainer-to-review)
- [The whole cycle is kept in one document of the rules](#the-whole-cycle-is-kept-in-one-document-of-the-rules)
- [`dev` keeps moving while a candidate is tested, and a release needs no promotion pull request](#dev-keeps-moving-while-a-candidate-is-tested-and-a-release-needs-no-promotion-pull-request)
- [The project is named Dev-Workflows](#the-project-is-named-dev-workflows)
- [A producer's known consumers declare themselves](#a-producers-known-consumers-declare-themselves)
- [The maintainer plans each release in the record of requests](#the-maintainer-plans-each-release-in-the-record-of-requests)
- [Nothing public names a private consumer](#nothing-public-names-a-private-consumer)
- [A commit carries no attribution trailer](#a-commit-carries-no-attribution-trailer)

### Cleanup

- [A project's sessions clean up what they created, and a pulled image stays until the maintainer decides](#a-projects-sessions-clean-up-what-they-created-and-a-pulled-image-stays-until-the-maintainer-decides)
- [A record replaced while another process holds it open is moved again for a few seconds](#a-record-replaced-while-another-process-holds-it-open-is-moved-again-for-a-few-seconds)
- [A remote branch goes in an atomic push that leases `dev`, and a branch with no reflog stays](#a-remote-branch-goes-in-an-atomic-push-that-leases-dev-and-a-branch-with-no-reflog-stays)
- [A merged local branch goes after 24 hours, and a merged remote branch after 21 days](#a-merged-local-branch-goes-after-24-hours-and-a-merged-remote-branch-after-21-days)
- [The `1.0.0-rc.5` pre-tests' fixes follow the session's choices](#the-100-rc5-pre-tests-fixes-follow-the-sessions-choices)
- [The home's first listing is confirmed, and its removal runs from `1.0.0-rc.5`'s checkout](#the-homes-first-listing-is-confirmed-and-its-removal-runs-from-100-rc5s-checkout)
- [The work registry follows the choices of the session that built it](#the-work-registry-follows-the-choices-of-the-session-that-built-it)
- [Dev-Workflows' first removal took the approved list and the run logs that became eligible](#dev-workflows-first-removal-took-the-approved-list-and-the-run-logs-that-became-eligible)
- [The review of the cleanup's git fixes settles what the run's read of the remote holds](#the-review-of-the-cleanups-git-fixes-settles-what-the-runs-read-of-the-remote-holds)
- [A repository inside a `.sandbox` item stays where it holds a commit](#a-repository-inside-a-sandbox-item-stays-where-it-holds-a-commit)
- [The cleanup's independent review settles three choices and keeps three points](#the-cleanups-independent-review-settles-three-choices-and-keeps-three-points)
- [`1.0.0-rc.4` waits for the cleanup's fixes, and its first removal for a fresh list](#100-rc4-waits-for-the-cleanups-fixes-and-its-first-removal-for-a-fresh-list)
- [`1.0.0-rc.4`'s worktree and cleanup rules are breaking changes, kept mandatory](#100-rc4s-worktree-and-cleanup-rules-are-breaking-changes-kept-mandatory)
- [A moved worktree is read again with its `.sandbox`, and the cleanup keeps four of its reviews' points](#a-moved-worktree-is-read-again-with-its-sandbox-and-the-cleanup-keeps-four-of-its-reviews-points)
- [Dev-Workflows runs its cleanup from a released checkout](#dev-workflows-runs-its-cleanup-from-a-released-checkout)
- [1.1.0's cleanup takes branches and worktrees, and no worktree holds the main checkout's branch](#110s-cleanup-takes-branches-and-worktrees-and-no-worktree-holds-the-main-checkouts-branch)

### Agents and the machine

- [Each project gives its name, and `Get-ProjectSession` finds its sessions by it](#each-project-gives-its-name-and-get-projectsession-finds-its-sessions-by-it)
- [`Get-ProjectSession` names only the projects its release reads, and finds an unnamed one by its folder](#get-projectsession-names-only-the-projects-its-release-reads-and-finds-an-unnamed-one-by-its-folder)
- [Dev-Workflows gives its own name once no earlier work watchdog reads its file](#dev-workflows-gives-its-own-name-once-no-earlier-work-watchdog-reads-its-file)
- [`Invoke-GitCommand` reads the repository of the folder it's given](#invoke-gitcommand-reads-the-repository-of-the-folder-its-given)
- [One session builds a feature by default, and an agent takes only a part that repays it](#one-session-builds-a-feature-by-default-and-an-agent-takes-only-a-part-that-repays-it)
- [A heavy run starts with 4 GB of memory available where a quarter is more](#a-heavy-run-starts-with-4-gb-of-memory-available-where-a-quarter-is-more)
- [The work watchdog reads the project of each session running it beside those the pins name](#the-work-watchdog-reads-the-project-of-each-session-running-it-beside-those-the-pins-name)
- [The work watchdog reads an agent's transcript of the last day, and its hand-back as its end](#the-work-watchdog-reads-an-agents-transcript-of-the-last-day-and-its-hand-back-as-its-end)
- [A heavy run that waits for room says so every five minutes](#a-heavy-run-that-waits-for-room-says-so-every-five-minutes)
- [The work watchdog reads agents' transcripts and every watched project's runs](#the-work-watchdog-reads-agents-transcripts-and-every-watched-projects-runs)
- [`1.0.0-rc.5` takes the session's recommendations on its six open questions](#100-rc5-takes-the-sessions-recommendations-on-its-six-open-questions)
- [The gate starts its shares in rounds across its parts, six at once](#the-gate-starts-its-shares-in-rounds-across-its-parts-six-at-once)
- [A heavy run that waited reads the machine again after a random wait before it starts](#a-heavy-run-that-waited-reads-the-machine-again-after-a-random-wait-before-it-starts)
- [Heavy runs wait only while the machine is short, and no slot counts them](#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them)
- [The modules whose functions take no `-WhatIf` keep a command's `-WhatIf` out](#the-modules-whose-functions-take-no--whatif-keep-a-commands--whatif-out)
- [The tooling runs its native commands through one runner, `Invoke-NativeCommand`](#the-tooling-runs-its-native-commands-through-one-runner-invoke-nativecommand)
- [`1.0.0-rc.4`'s four designs are approved, with the session's recommendations](#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations)
- [The independent reviewer runs on Opus, and Fable only on the maintainer's word](#the-independent-reviewer-runs-on-opus-and-fable-only-on-the-maintainers-word)
- [1.1.0 considers consumer verification without a session in each repository](#110-considers-consumer-verification-without-a-session-in-each-repository)
- [The fill holds every permission and credential a destination can take](#the-fill-holds-every-permission-and-credential-a-destination-can-take)
- [A `Start-VisibleRun` command runs inside a try, so an error that stops a statement fails the run](#a-start-visiblerun-command-runs-inside-a-try-so-an-error-that-stops-a-statement-fails-the-run)
- [The gate runs its parts side by side, in shares, inside its one run slot](#the-gate-runs-its-parts-side-by-side-in-shares-inside-its-one-run-slot)
- [A session runs at most two agents of its own at once](#a-session-runs-at-most-two-agents-of-its-own-at-once)
- [Every known consumer checks a candidate that changes the machine rules](#every-known-consumer-checks-a-candidate-that-changes-the-machine-rules)
- [A session carries out its own recommendations within the approved work](#a-session-carries-out-its-own-recommendations-within-the-approved-work)
- [A change no session makes gets a check of its own where it lands](#a-change-no-session-makes-gets-a-check-of-its-own-where-it-lands)
- [A new area, or a change to how an area is built, needs a design](#a-new-area-or-a-change-to-how-an-area-is-built-needs-a-design)

### Packages and pre-tests

- [A consumer's pre-test runs its affected set of the take, in `1.0.0-rc.10`](#a-consumers-pre-test-runs-its-affected-set-of-the-take-in-100-rc10)
- [A candidate's checkout renders a project's release workflow at its `HEAD`](#a-candidates-checkout-renders-a-projects-release-workflow-at-its-head)
- [A `dev-workflows.json` that sets `packageVersioning` is refused, in `1.0.0-rc.7`](#a-dev-workflowsjson-that-sets-packageversioning-is-refused-in-100-rc7)
- [A package's fingerprint reads its documentation's links at the release's own tag as version-neutral](#a-packages-fingerprint-reads-its-documentations-links-at-the-releases-own-tag-as-version-neutral)
- [The comparison pass builds beside the project's checkout](#the-comparison-pass-builds-beside-the-projects-checkout)
- [The answers of the projects with no open session come from their files, and their pre-tests confirm them](#the-answers-of-the-projects-with-no-open-session-come-from-their-files-and-their-pre-tests-confirm-them)
- [Individual versions for every project are built as their design sets out, in `1.0.0-rc.7`](#individual-versions-for-every-project-are-built-as-their-design-sets-out-in-100-rc7)
- [The pre-test configuration holds what the consumer's files say, and NuGet's writer writes it alone](#the-pre-test-configuration-holds-what-the-consumers-files-say-and-nugets-writer-writes-it-alone)
- [A stable package may pin another exactly, under the fingerprint's version 2](#a-stable-package-may-pin-another-exactly-under-the-fingerprints-version-2)
- [The pre-test's NuGet configuration is built as its design sets out, in `1.0.0-rc.7`](#the-pre-tests-nuget-configuration-is-built-as-its-design-sets-out-in-100-rc7)
- [Per-package versioning becomes every project's in `1.1.0`, once the projects with several packages confirm it](#per-package-versioning-becomes-every-projects-in-110-once-the-projects-with-several-packages-confirm-it)
- [A pre-test's NuGet configuration names the pre-test's own package folder](#a-pre-tests-nuget-configuration-names-the-pre-tests-own-package-folder)
- [A producer's session pre-tests each consumer on the machine, in a clone](#a-producers-session-pre-tests-each-consumer-on-the-machine-in-a-clone)
- [A candidate's tool folder takes any depth, and a pre-test's package folder stays within 259 characters](#a-candidates-tool-folder-takes-any-depth-and-a-pre-tests-package-folder-stays-within-259-characters)
- [A candidate's tool installs from a plain pack's folder under single versioning](#a-candidates-tool-installs-from-a-plain-packs-folder-under-single-versioning)
- [A pre-test's packages and a candidate's tool go in the main working tree's `.sandbox`, a folder for each consumer and build](#a-pre-tests-packages-and-a-candidates-tool-go-in-the-main-working-trees-sandbox-a-folder-for-each-consumer-and-build)
- [A pack with no baseline fails unless it's the comparison pack or declares none, and validation runs on every pack](#a-pack-with-no-baseline-fails-unless-its-the-comparison-pack-or-declares-none-and-validation-runs-on-every-pack)
- [A pack without a baseline permits unnecessary suppressions, and the comparison pass takes none](#a-pack-without-a-baseline-permits-unnecessary-suppressions-and-the-comparison-pass-takes-none)
- [The development cycle's and package versions' designs are accepted](#the-development-cycles-and-package-versions-designs-are-accepted)
- [rc.3's candidate is cut again once, for the pre-tests' findings](#rc3s-candidate-is-cut-again-once-for-the-pre-tests-findings)
- [rc.3 doesn't wait for DOMQL's and DOMQL.NET's pre-tests](#rc3-doesnt-wait-for-domqls-and-domqlnets-pre-tests)
- [Each npm version publishes under its own temporary tag, and a run removes every tag the mechanism owns](#each-npm-version-publishes-under-its-own-temporary-tag-and-a-run-removes-every-tag-the-mechanism-owns)
- [A symbols package isn't compared at its destination](#a-symbols-package-isnt-compared-at-its-destination)
- [NuGet's own implementation builds the pre-test configuration from `1.1.0`](#nugets-own-implementation-builds-the-pre-test-configuration-from-110)
- [Dev-Workflows' gate keeps its parts in parallel and the upgrade command as it is](#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is)
- [A publishing destination added after releases is filled from their verified packages](#a-publishing-destination-added-after-releases-is-filled-from-their-verified-packages)
- [The pre-test configuration is built through NuGet's own implementation](#the-pre-test-configuration-is-built-through-nugets-own-implementation)
- [A failed restore fails the resolution check](#a-failed-restore-fails-the-resolution-check)
- [A carried-forward package is installed from either source and checked against its GitHub release](#a-carried-forward-package-is-installed-from-either-source-and-checked-against-its-github-release)
- [A release's baseline is the highest release below it that isn't an alpha](#a-releases-baseline-is-the-highest-release-below-it-that-isnt-an-alpha)
- [The release check gives how the project versions its packages](#the-release-check-gives-how-the-project-versions-its-packages)
- [The release check holds the set through the candidate feed command](#the-release-check-holds-the-set-through-the-candidate-feed-command)
- [The step that gathers the packages runs the release manifest action](#the-step-that-gathers-the-packages-runs-the-release-manifest-action)
- [The upgrade command refuses one of the product's packages taken as an MSBuild SDK](#the-upgrade-command-refuses-one-of-the-products-packages-taken-as-an-msbuild-sdk)
- [The upgrade command restores a project with no assets file to read what it resolves](#the-upgrade-command-restores-a-project-with-no-assets-file-to-read-what-it-resolves)
- [The comparison pass refuses a commit that holds submodules](#the-comparison-pass-refuses-a-commit-that-holds-submodules)
- [Each pack job runs the comparison pass through an action](#each-pack-job-runs-the-comparison-pass-through-an-action)
- [A pre-test restores the feed's own files](#a-pre-test-restores-the-feeds-own-files)
- [The pre-test's NuGet configuration keeps the consumer's credentials](#the-pre-tests-nuget-configuration-keeps-the-consumers-credentials)
- [The upgrade command reads NuGet's restore graph](#the-upgrade-command-reads-nugets-restore-graph)
- [A pre-test refuses a solution whose projects read different configurations](#a-pre-test-refuses-a-solution-whose-projects-read-different-configurations)
- [A pre-test pins what the candidate's feed matches approximately](#a-pre-test-pins-what-the-candidates-feed-matches-approximately)
- [The upgrade command installs with npm alone](#the-upgrade-command-installs-with-npm-alone)
- [The upgrade command also reads a file of versions](#the-upgrade-command-also-reads-a-file-of-versions)
- [The comparison pass builds at one fixed path, twice in turn, the second time as another commit](#the-comparison-pass-builds-at-one-fixed-path-twice-in-turn-the-second-time-as-another-commit)
- [The SDK taker restores each owner's takes in one job](#the-sdk-taker-restores-each-owners-takes-in-one-job)
- [The SDK taker's restore holds no secret, and its write runs no project code](#the-sdk-takers-restore-holds-no-secret-and-its-write-runs-no-project-code)
- [The producer asks before building, and its consumers pre-test each candidate](#the-producer-asks-before-building-and-its-consumers-pre-test-each-candidate)

### Releases and versions

- [`2.0.0-alpha.1` opens before the engine's first change a consumer notices](#200-alpha1-opens-before-the-engines-first-change-a-consumer-notices)
- [`1.0.0` carries `1.0.0-rc.12`'s capabilities, and the engine follows under `2.0.0`](#100-carries-100-rc12s-capabilities-and-the-engine-follows-under-200)
- [The engine lands after `1.0.0`'s candidate, and its first pre-releases are alphas](#the-engine-lands-after-100s-candidate-and-its-first-pre-releases-are-alphas)
- [`1.0.0-rc.12` carries the cleanup rule, and `1.0.0-rc.11`'s tag stays](#100-rc12-carries-the-cleanup-rule-and-100-rc11s-tag-stays)
- [The release actions read the changelog at the root, and take no changelog input](#the-release-actions-read-the-changelog-at-the-root-and-take-no-changelog-input)
- [A release's one dated record is its changelog's entry, and request 43 is turned down](#a-releases-one-dated-record-is-its-changelogs-entry-and-request-43-is-turned-down)
- [Dev-Workflows verifies its own changes, and a candidate is released on its own gate](#dev-workflows-verifies-its-own-changes-and-a-candidate-is-released-on-its-own-gate)
- [A setting a release adds reaches every reader before a project gives it](#a-setting-a-release-adds-reaches-every-reader-before-a-project-gives-it)
- [Each operation holds a project's file to what it's responsible for, and shared infrastructure serves every release a project follows](#each-operation-holds-a-projects-file-to-what-its-responsible-for-and-shared-infrastructure-serves-every-release-a-project-follows)
- [Per-package versioning becomes every project's in `1.0.0-rc.7`](#per-package-versioning-becomes-every-projects-in-100-rc7)
- [A tip build packs and publishes in two jobs, and `actions/tip-build` goes, in `1.0.0-rc.7`](#a-tip-build-packs-and-publishes-in-two-jobs-and-actionstip-build-goes-in-100-rc7)
- [`1.0.0-rc.7` carries requests 37 and 38](#100-rc7-carries-requests-37-and-38)
- [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110)
- [A release asks its known consumers what they need before its candidate, and decides each request before it's released](#a-release-asks-its-known-consumers-what-they-need-before-its-candidate-and-decides-each-request-before-its-released)
- [`1.0.0-rc.6` carries the documents action's fix, and `1.0.0-rc.5`'s tag stays](#100-rc6-carries-the-documents-actions-fix-and-100-rc5s-tag-stays)
- [Dev-Workflows' release job stops at ten minutes, which the previous release's command renders too](#dev-workflows-release-job-stops-at-ten-minutes-which-the-previous-releases-command-renders-too)
- [Release candidates break where a better design calls for it, until the first stable release](#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release)
- [`1.0.0-rc.5` takes request 29 whole](#100-rc5-takes-request-29-whole)
- [A release's timeout under an hour is refused only where the project publishes packages](#a-releases-timeout-under-an-hour-is-refused-only-where-the-project-publishes-packages)
- [`1.0.0-rc.5` takes the affected set, request 21 and pre-tests without a session in each repository](#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository)
- [`1.0.0-rc.5` closes every loose end and makes the work as fast as it can be](#100-rc5-closes-every-loose-end-and-makes-the-work-as-fast-as-it-can-be)
- [`1.0.0-rc.4` waits for two git fixes, and the work registry is approved for after it](#100-rc4-waits-for-two-git-fixes-and-the-work-registry-is-approved-for-after-it)
- [`1.0.0-rc.4`'s other new rules are compatible additions](#100-rc4s-other-new-rules-are-compatible-additions)
- [The README notes actionlint's diagnostic on queue](#the-readme-notes-actionlints-diagnostic-on-queue)
- [The release check and the fill hold the environment to its rules](#the-release-check-and-the-fill-hold-the-environment-to-its-rules)
- [release.timeoutMinutes keeps a project's job timeout](#releasetimeoutminutes-keeps-a-projects-job-timeout)
- [rc.3's candidate follows a trial of three proofs](#rc3s-candidate-follows-a-trial-of-three-proofs)
- [Publication and its check run in one step, and each release workflow is Dev-Workflows' template](#publication-and-its-check-run-in-one-step-and-each-release-workflow-is-dev-workflows-template)
- [The release check reads each destination with the inputs it already has, and a credential of its own](#the-release-check-reads-each-destination-with-the-inputs-it-already-has-and-a-credential-of-its-own)
- [The tooling requires PowerShell 7.6, the version its CI tests](#the-tooling-requires-powershell-76-the-version-its-ci-tests)
- [A file an upload left unfinished refuses the release in both release actions](#a-file-an-upload-left-unfinished-refuses-the-release-in-both-release-actions)
- [Both release actions decide alike that a file is attached](#both-release-actions-decide-alike-that-a-file-is-attached)
- [A private trial repository tests the release tooling end to end](#a-private-trial-repository-tests-the-release-tooling-end-to-end)
- [A GitHub release that exists is changed only where its files are known](#a-github-release-that-exists-is-changed-only-where-its-files-are-known)
- [The full gate shows a release correct, and the release check that it's what passed](#the-full-gate-shows-a-release-correct-and-the-release-check-that-its-what-passed)
- [The gate on `dev` compares a released product version with that release](#the-gate-on-dev-compares-a-released-product-version-with-that-release)
- [A release's version is the product version](#a-releases-version-is-the-product-version)
- [The release pass's versions file reaches MSBuild through arguments](#the-release-passs-versions-file-reaches-msbuild-through-arguments)
- [The candidate and release commands run no git hook](#the-candidate-and-release-commands-run-no-git-hook)
- [Every project takes `1.0.0-rc.1`](#every-project-takes-100-rc1)
- [A take moves every link but one to what its release did](#a-take-moves-every-link-but-one-to-what-its-release-did)
- [A version can be an alpha or a beta](#a-version-can-be-an-alpha-or-a-beta)
- [An alpha's release is checked as any release, and never moves the automation](#an-alphas-release-is-checked-as-any-release-and-never-moves-the-automation)
- [A project takes a release whole](#a-project-takes-a-release-whole)
- [A release is ready once its planned work lands, and the maintainer starts it](#a-release-is-ready-once-its-planned-work-lands-and-the-maintainer-starts-it)
- [Each project's rules and skills come from the release it pins](#each-projects-rules-and-skills-come-from-the-release-it-pins)
- [A repository's rulesets follow the release it pins](#a-repositorys-rulesets-follow-the-release-it-pins)
- [The command that signs a release runs none of the candidate's code](#the-command-that-signs-a-release-runs-none-of-the-candidates-code)
- [A consumer takes a release only when it needs it](#a-consumer-takes-a-release-only-when-it-needs-it)
- [Every known consumer hears of each release, and only those it concerns take it](#every-known-consumer-hears-of-each-release-and-only-those-it-concerns-take-it)
- [A new feature is used for real before it's released](#a-new-feature-is-used-for-real-before-its-released)
- [A consumer tests a candidate the way it takes the release](#a-consumer-tests-a-candidate-the-way-it-takes-the-release)
- [A project releases monthly from its `1.0.0`](#a-project-releases-monthly-from-its-100)
- [One release a year is long-term, supported for two years](#one-release-a-year-is-long-term-supported-for-two-years)
- [A release tag's signature is verified through GitHub](#a-release-tags-signature-is-verified-through-github)
- [A release is verified on a `candidate` branch](#a-release-is-verified-on-a-candidate-branch)
- [A release is published by its project's CI, through trusted publishing](#a-release-is-published-by-its-projects-ci-through-trusted-publishing)
- [A workflow calls Dev-Workflows' actions by the release's full commit SHA](#a-workflow-calls-dev-workflows-actions-by-the-releases-full-commit-sha)

### Publishing and the trial

- [Request 27 goes into `1.0.0-rc.4`, as a correctness defect](#request-27-goes-into-100-rc4-as-a-correctness-defect)
- [The trial's registries run for a series, beside its runners](#the-trials-registries-run-for-a-series-beside-its-runners)
- [The fill publishes only by a configuration that gives `publishing`](#the-fill-publishes-only-by-a-configuration-that-gives-publishing)
- [The trial's spending is held by its $0 budget, and its scenarios keep what only real infrastructure shows](#the-trials-spending-is-held-by-its-0-budget-and-its-scenarios-keep-what-only-real-infrastructure-shows)
- [Both checks of the destinations stay, through one implementation](#both-checks-of-the-destinations-stay-through-one-implementation)
- [Publishing reads the workspace's configuration without checking which repository it is](#publishing-reads-the-workspaces-configuration-without-checking-which-repository-it-is)
- [The trial's jobs run on isolated runners of its own, and its concurrency scenarios don't rest on them](#the-trials-jobs-run-on-isolated-runners-of-its-own-and-its-concurrency-scenarios-dont-rest-on-them)
- [The trial's interruption is a refusal it sets up, and its registries answer at localhost](#the-trials-interruption-is-a-refusal-it-sets-up-and-its-registries-answer-at-localhost)
- [The publishing destinations are built from the third revision, with five corrections](#the-publishing-destinations-are-built-from-the-third-revision-with-five-corrections)
- [The publishing design's third revision answers five corrections before anything outside is created](#the-publishing-designs-third-revision-answers-five-corrections-before-anything-outside-is-created)
- [The trial uses nothing that costs money](#the-trial-uses-nothing-that-costs-money)
- [A registry lookup's deadline stops a try still running](#a-registry-lookups-deadline-stops-a-try-still-running)
- [The publishing destinations' architecture is approved, and a revised design answers five issues](#the-publishing-destinations-architecture-is-approved-and-a-revised-design-answers-five-issues)
- [The trial repository is permanent and never reset](#the-trial-repository-is-permanent-and-never-reset)
- [A registry lookup ends by one deadline](#a-registry-lookup-ends-by-one-deadline)
- [The publishing destinations have one configuration](#the-publishing-destinations-have-one-configuration)
- [A registry lookup retries what may pass on its own](#a-registry-lookup-retries-what-may-pass-on-its-own)
- [A tip build packs and publishes in separate jobs from `1.1.0`](#a-tip-build-packs-and-publishes-in-separate-jobs-from-110)
- [Dev-Workflows takes vulnerability reports privately](#dev-workflows-takes-vulnerability-reports-privately)
- [The nightly run publishes a tip build](#the-nightly-run-publishes-a-tip-build)

### CI and verification

- [Another part's script cases move into runspaces only where paired runs show the saving](#another-parts-script-cases-move-into-runspaces-only-where-paired-runs-show-the-saving)
- [A check's pass is recorded only where its tree didn't change while it ran](#a-checks-pass-is-recorded-only-where-its-tree-didnt-change-while-it-ran)
- [Every commit builds, and a change's tip passes its affected set before `dev` moves to it](#every-commit-builds-and-a-changes-tip-passes-its-affected-set-before-dev-moves-to-it)
- [Every run that checks a commit runs every job, and `actions/schedule-plan` replaces `actions/reach`](#every-run-that-checks-a-commit-runs-every-job-and-actionsschedule-plan-replaces-actionsreach)
- [The local integration design and its plan are approved, with amendments](#the-local-integration-design-and-its-plan-are-approved-with-amendments)
- [Changes are verified locally through integration, and CI verifies the nightly run and each release](#changes-are-verified-locally-through-integration-and-ci-verifies-the-nightly-run-and-each-release)
- [A version-only change to a shared build file reaches the checks whose paths name it](#a-version-only-change-to-a-shared-build-file-reaches-the-checks-whose-paths-name-it)
- [A change to a shared build file reaches what its changed lines reach, in `1.0.0-rc.10`](#a-change-to-a-shared-build-file-reaches-what-its-changed-lines-reach-in-100-rc10)
- [A check that fails beside the .NET runtime's bare stack overflow runs once more](#a-check-that-fails-beside-the-net-runtimes-bare-stack-overflow-runs-once-more)
- [The Linux checks' stack overflow is traced to its host before the code changes](#the-linux-checks-stack-overflow-is-traced-to-its-host-before-the-code-changes)
- [A gate's shares end with the gate's process, and a share the gate stops runs none of its own cleanup](#a-gates-shares-end-with-the-gates-process-and-a-share-the-gate-stops-runs-none-of-its-own-cleanup)
- [Dev-Workflows' gate splits into a fast gate and a full gate, in `1.0.0-rc.7`](#dev-workflows-gate-splits-into-a-fast-gate-and-a-full-gate-in-100-rc7)
- [The gate within two minutes is reached by reducing the gate's total cost, in `1.0.0-rc.7`](#the-gate-within-two-minutes-is-reached-by-reducing-the-gates-total-cost-in-100-rc7)
- [Workflows are linted by actionlint, and a link's problem names its line, in `1.0.0-rc.7`](#workflows-are-linted-by-actionlint-and-a-links-problem-names-its-line-in-100-rc7)
- [CI caches its pinned downloads, saved only on the default branch](#ci-caches-its-pinned-downloads-saved-only-on-the-default-branch)
- [Dev-Workflows' gate reads each action's metadata and each workflow as GitHub reads them](#dev-workflows-gate-reads-each-actions-metadata-and-each-workflow-as-github-reads-them)
- [A workflow's jobs may share one time limit, and the other `1.0.0-rc.5` pre-test points stay as designed](#a-workflows-jobs-may-share-one-time-limit-and-the-other-100-rc5-pre-test-points-stay-as-designed)
- [`1.0.0-rc.5` closes the gate's speed work at what landed, and `1.1.0` takes its two-minute aim](#100-rc5-closes-the-gates-speed-work-at-what-landed-and-110-takes-its-two-minute-aim)
- [Request 33's time limit goes into `1.0.0-rc.5`, and its watchdog and request 34 into `1.1.0`](#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110)
- [The affected set's tooling follows the choices of the session that built it](#the-affected-sets-tooling-follows-the-choices-of-the-session-that-built-it)
- [Landing an integration branch moves the local `dev` too](#landing-an-integration-branch-moves-the-local-dev-too)
- [The lowest runtime a project declares is tested in CI, from `1.1.0`](#the-lowest-runtime-a-project-declares-is-tested-in-ci-from-110)
- [A check's pass on an earlier commit counts where nothing changed since reaches it](#a-checks-pass-on-an-earlier-commit-counts-where-nothing-changed-since-reaches-it)
- [Dev-Workflows keeps one gate, within a time budget](#dev-workflows-keeps-one-gate-within-a-time-budget)
- [CI runs each gate on the triggers one table lists](#ci-runs-each-gate-on-the-triggers-one-table-lists)
- [A check made by hand becomes a tool](#a-check-made-by-hand-becomes-a-tool)
- [A scheduled run takes its checks from the branch it checks](#a-scheduled-run-takes-its-checks-from-the-branch-it-checks)
- [The CI watcher reports each incident once](#the-ci-watcher-reports-each-incident-once)
- [Each SDK patch lands through the SDK taker's integration run](#each-sdk-patch-lands-through-the-sdk-takers-integration-run)

### The SDK taker and automation

- [The SDK taker takes each owner's patches in a run of its own](#the-sdk-taker-takes-each-owners-patches-in-a-run-of-its-own)
- [One GitHub App serves the automation, installed on all repositories](#one-github-app-serves-the-automation-installed-on-all-repositories)
- [The automation runs from a private repository, at a Dev-Workflows commit it pins](#the-automation-runs-from-a-private-repository-at-a-dev-workflows-commit-it-pins)
- [The SDK taker lands only in a project that opts in](#the-sdk-taker-lands-only-in-a-project-that-opts-in)
- [`actions/sdk-locks` holds lock files to the pin on every branch](#actionssdk-locks-holds-lock-files-to-the-pin-on-every-branch)

### Repository and licensing

- [Every engine command exits by one rule, and the documents check reads nothing outside its repository](#every-engine-command-exits-by-one-rule-and-the-documents-check-reads-nothing-outside-its-repository)
- [The engine's language-specific work waits for the language decision, and its first MVPs go on](#the-engines-language-specific-work-waits-for-the-language-decision-and-its-first-mvps-go-on)
- [MontaFlow's implementation language is compared with Go and Rust, with Lua embedded, before any migration](#montaflows-implementation-language-is-compared-with-go-and-rust-with-lua-embedded-before-any-migration)
- [The dependency design, the configuration design and the MontaFlow identity are approved, with amendments](#the-dependency-design-the-configuration-design-and-the-montaflow-identity-are-approved-with-amendments)
- [The engine is built around configurable workflows, and each project configures what it needs](#the-engine-is-built-around-configurable-workflows-and-each-project-configures-what-it-needs)
- [The workflow engine design's revision for `2.0.0` is approved, with amendments](#the-workflow-engine-designs-revision-for-200-is-approved-with-amendments)
- [Dependency management keeps its locked restores until a replacement shows equal or stronger guarantees](#dependency-management-keeps-its-locked-restores-until-a-replacement-shows-equal-or-stronger-guarantees)
- [`2.0.0` keeps no compatibility with `1.x`, and is designed as one whole from what Dev-Workflows has learned](#200-keeps-no-compatibility-with-1x-and-is-designed-as-one-whole-from-what-dev-workflows-has-learned)
- [The engine builds with exactly the SDK it pins, and takes from `VERSION` only the version it reports](#the-engine-builds-with-exactly-the-sdk-it-pins-and-takes-from-version-only-the-version-it-reports)
- [The engine's assemblies form layers in one direction, and each kind of name has one form](#the-engines-assemblies-form-layers-in-one-direction-and-each-kind-of-name-has-one-form)
- [The engine's code is in `engine/`](#the-engines-code-is-in-engine)
- [The workflow engine stands on its own, with no wider product in its design](#the-workflow-engine-stands-on-its-own-with-no-wider-product-in-its-design)
- [The workflow engine design is approved, with amendments](#the-workflow-engine-design-is-approved-with-amendments)
- [A script sets the encoding it reads and writes](#a-script-sets-the-encoding-it-reads-and-writes)
- [A project's commands run in a PowerShell of their own](#a-projects-commands-run-in-a-powershell-of-their-own)
- [Dev-Workflows is licensed under the Apache License 2.0](#dev-workflows-is-licensed-under-the-apache-license-20)
- [The repository's layout](#the-repositorys-layout)
- [A repository's default branch is `main`, and applying the rulesets switches it](#a-repositorys-default-branch-is-main-and-applying-the-rulesets-switches-it)
- [Dev-Workflows defines each repository's rulesets](#dev-workflows-defines-each-repositorys-rulesets)
- [The tooling is written in PowerShell 7](#the-tooling-is-written-in-powershell-7)

### Other

- [Dev-Workflows' own candidates take no pre-tests, and an agent runs no checks of its own again after a rebase](#dev-workflows-own-candidates-take-no-pre-tests-and-an-agent-runs-no-checks-of-its-own-again-after-a-rebase)
- [Work is built in increments that take minutes](#work-is-built-in-increments-that-take-minutes)
- [The development cycle's time is investigated by stage before anything is cut](#the-development-cycles-time-is-investigated-by-stage-before-anything-is-cut)
- [The manifest runs the script that removes an earlier import's components as its first nested module](#the-manifest-runs-the-script-that-removes-an-earlier-imports-components-as-its-first-nested-module)
- [Dev-Workflows gives every project one default, and a setting needs a concrete reason](#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason)
- [Work starts from the design's requirements and the existing code](#work-starts-from-the-designs-requirements-and-the-existing-code)
- [Development efficiency and maintainer visibility support the guiding principle](#development-efficiency-and-maintainer-visibility-support-the-guiding-principle)
- [The development cycle shows where the maintainer reviews the work](#the-development-cycle-shows-where-the-maintainer-reviews-the-work)
- [Every project follows the same rules, patterns and cycle](#every-project-follows-the-same-rules-patterns-and-cycle)
