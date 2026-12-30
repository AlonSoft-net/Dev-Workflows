# Roadmap

## Progress

**Latest release** [`1.0.0-rc.10`](../CHANGELOG.md#100-rc10) · **[On dev](#on-dev)** —

**Current focus** Design the cycle that verifies changes locally through integration, and leaves CI to the nightly run and
each release.

### In progress

| # | Work | Target | Stage | Next step |
| ---: | --- | --- | --- | --- |
| 79 | [Changes verified locally through integration, and CI for the nightly run and releases](#work-79) | — | Awaiting approval | Build [the implementation plan](proposals/local-integration-implementation-plan.md)'s steps in order, from the records it corrects, once the maintainer approves it and [the design](proposals/local-integration-design.md) |
| 74 | [The Linux checks' PowerShell processes that crash with a stack overflow](decisions.md#the-linux-checks-stack-overflow-is-traced-to-its-host-before-the-code-changes) | — | Verifying | Read the host the Linux job names in the next run whose summary warns of a share run once more after the crash, against the AVX-512 signal stack of [dotnet/runtime#138394](https://github.com/dotnet/runtime/issues/138394), and take the rerun out once the crash's .NET fix is taken |

### Next

*None.*

### Blocked

*None.*

## Needs a decision

| Question | Recommendation | Affects |
| --- | --- | --- |
| Do [the local integration design](proposals/local-integration-design.md) and [its implementation plan](proposals/local-integration-implementation-plan.md) carry item 79? | Approve both: the machine verifies each change's combined result with every check it can run, CI runs every job on the nightly run where `dev` moved and on each candidate, and a private project's CI minutes fall where its integration runs go | Item 79; the affected set, candidate reach, fast and full gates and development cycle designs it amends; every project's check map, workflows and rules |
| Which items built [the development cycle design](proposals/development-cycle-design.md)? The decisions that link it record work four releases carried, and no changelog entry links it. | Link items 19, 21, 23 and 29, whose releases carried those decisions: the automation in a repository of its own, releasing the commit the consumers tested, one cycle for every project, and the SDK taker's run for each owner. Leave items 26, 27, 31 and 45 without it, since their commits brought the design up to date with work of their own. | The Proposal cells of the changelog's Work rows 19, 21, 23, 26, 27, 29 and 45, and whether row 31's links it too |
| Does item 53, every project held to the documentation standard, build [the readable records design](proposals/readable-records-design.md)? The changelog's section for its release links the design's compatibility, and the item for its work links the documentation standard alone. | Link it, since the design's compatibility sets out how every project meets the standard in its readable form, which is the item's work. | The Proposal cell of the changelog's Work row 53 |

## On dev

*None.*

## Outstanding work

| # | Work | Area | Expected outcome |
| ---: | --- | --- | --- |
| 78 | [`Remove-Leftover`'s help states the window its items are judged by](requests.md#44-remove-leftovers-help-states-the-window-its-items-are-judged-by) | Cleanup | The help states the window as Leftovers does. |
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

**Done when**

- The maintainer approves the designs and the implementation plan, which then carries the work.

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
