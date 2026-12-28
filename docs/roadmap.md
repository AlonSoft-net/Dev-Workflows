# Roadmap

## Progress

**Latest release** [`1.0.0-rc.8`](../CHANGELOG.md#100-rc8) · **[On dev](#on-dev)** —

**Current focus** Move every project's records to their templates' form as it takes `1.0.0-rc.8`.

### In progress

*None.*

### Next

*None.*

### Blocked

*None.*

## Needs a decision

| Question | Recommendation | Affects |
| --- | --- | --- |
| Should a batch's affected set run beside its integration run, as [request 40](requests.md#40-a-batchs-affected-set-runs-beside-its-integration-run) asks? Today the branch is pushed once the machine's run passes. | Yes: push the branch as the machine's run starts, and cancel the integration run when the machine's run fails. `dev` still moves only on CI's pass, and the batch saves the wait for the machine's run. A failure costs the CI minutes spent until the machine finds it. | [The integration run](verification.md#the-integration-run), [Landing several agents' work](agents.md#landing-several-agents-work) and the orchestrating skill |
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
