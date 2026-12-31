# Roadmap

## Progress

**Latest release** [`1.0.0-rc.12`](../CHANGELOG.md#100-rc12) · **[On dev](#on-dev)** —

**Current focus** Each project takes `1.0.0-rc.11` or a later release: its check map, its workflows' triggers, its
landings through `Complete-Landing`, and from `1.0.0-rc.12` its name.

### In progress

| # | Work | Target | Stage | Next step |
| ---: | --- | --- | --- | --- |
| 85 | [A program that does what the scripts do, with the records kept as data and the documents rendered from them](proposals/workflow-engine-design.md) | — | Awaiting approval | The maintainer decides the design and its open decisions |
| 79 | [Changes verified locally through integration, and CI for the nightly run and releases](#work-79) | — | Implementing | Each project takes `1.0.0-rc.11` or a later release, as [the implementation plan's step 10](proposals/local-integration-implementation-plan.md#10-each-project-takes-the-release) sets out |
| 74 | [The Linux checks' PowerShell processes that crash with a stack overflow](decisions.md#the-linux-checks-stack-overflow-is-traced-to-its-host-before-the-code-changes) | — | Verifying | Read the host the Linux job names in the next run whose summary warns of a share run once more after the crash, against the AVX-512 signal stack of [dotnet/runtime#138394](https://github.com/dotnet/runtime/issues/138394), and take the rerun out once the crash's .NET fix is taken |

### Next

*None.*

### Blocked

| # | Work | Target | Paused at | What unblocks it |
| ---: | --- | --- | --- | --- |
| 83 | [Dev-Workflows gives its own name](decisions.md#dev-workflows-gives-its-own-name-once-no-earlier-work-watchdog-reads-its-file) | — | Next | Every project on the machine that follows a release from `1.0.0-rc.7` to `1.0.0-rc.11` takes `1.0.0-rc.12` or a later one, as the pin records in the Dev-Workflows home show |

## Needs a decision

| Question | Recommendation | Affects |
| --- | --- | --- |
| Is [the workflow engine design](proposals/workflow-engine-design.md) approved, with its [open decisions](proposals/workflow-engine-design.md#open-decisions): the release line, the names, the install, the records' storage, whether new records take numbers, how a host's runner signs the gate's attestation, when the MCP server comes, and item 84? | Approve it with the design's recommendations: release `1.0.0` from what `1.0.0-rc.12` holds and build the program as `2.0.0`, the install building it from the release's tag, one JSON file for each record, new records named by slug without a number, a signing key the host keeps as a secret, the MCP server after the records move, and item 84's rule landed now | Item 85, how every later change to the tooling is built, and the release line |
| Which items built [the development cycle design](proposals/development-cycle-design.md)? The decisions that link it record work four releases carried, and no changelog entry links it. | Link items 19, 21, 23 and 29, whose releases carried those decisions: the automation in a repository of its own, releasing the commit the consumers tested, one cycle for every project, and the SDK taker's run for each owner. Leave items 26, 27, 31 and 45 without it, since their commits brought the design up to date with work of their own. | The Proposal cells of the changelog's Work rows 19, 21, 23, 26, 27, 29 and 45, and whether row 31's links it too |
| Does item 53, every project held to the documentation standard, build [the readable records design](proposals/readable-records-design.md)? The changelog's section for its release links the design's compatibility, and the item for its work links the documentation standard alone. | Link it, since the design's compatibility sets out how every project meets the standard in its readable form, which is the item's work. | The Proposal cell of the changelog's Work row 53 |

## On dev

*None.*

## Outstanding work

| # | Work | Area | Expected outcome |
| ---: | --- | --- | --- |
| 72 | [A test of each way a project uses Dev-Workflows](decisions.md#dev-workflows-verifies-its-own-changes-and-a-candidate-is-released-on-its-own-gate) | Verification | The gate catches what a project's pre-test of a candidate would, so no release waits on another project. |
| 67 | [The fast gate beside other projects' runs](#work-67) | Verification | The fast gate meets its two-minute aim beside other projects' runs, as well as its five-minute budget. |

## Work details

<a id="work-79"></a>

### 79. Changes verified locally through integration, and CI for the nightly run and releases

**Goal** Ordinary development is fast, continuous and proportionate to the work it does, and keeps the product's
quality and integrity, as [the decision](decisions.md#changes-are-verified-locally-through-integration-and-ci-verifies-the-nightly-run-and-each-release) sets out.

**Scope**

- The revised cycle and verification designs, with the changes they make to the tooling, the rules, the skills, the
  templates, the workflows and the adopting projects, and their implementation plan.
- A study of how agents' work is split, delegated, reviewed and handed back, and of whole features and fixes from
  their request to their release.
- The study's measurements, corrected: unique defects told apart from repeated, flaky, infrastructure and
  environmental failures, and no saving counted twice.

**Design** [The local integration design](proposals/local-integration-design.md), approved with
[its amendments](decisions.md#the-local-integration-design-and-its-plan-are-approved-with-amendments), and
[its implementation plan](proposals/local-integration-implementation-plan.md)

**Done when**

- Every step of the implementation plan has landed.

<a id="work-67"></a>

### 67. The fast gate beside other projects' runs

**Goal** Dev-Workflows' fast gate meets its two-minute aim while other projects' runs share the machine.

**Scope** The fast gate leaves out the full tier, as [the fast and full gates design](proposals/fast-and-full-gates-design.md)
sets out. In two paired runs beside other projects' runs, it took 195 and 237 seconds. Its longest part was the
module's cases, at 194 and 235 seconds, and the gate's own cases took 178 and 208.

**Done when**

- The fast gate is measured without other projects' runs.
- Its longest part is divided further wherever the gate still misses two minutes.

## Proposed

*None.*

## Deferred

*None.*
