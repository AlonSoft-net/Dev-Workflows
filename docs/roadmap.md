# Roadmap

## Progress

**Latest release** [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7) · **[On dev](#on-dev)** —

**Current focus** Move every project's records to their templates' form as it takes `1.0.0-rc.7`.

### In progress

*None.*

### Next

*None.*

### Blocked

*None.*

## Needs a decision

| Question | Recommendation | Affects |
| --- | --- | --- |
| Which items built [the development cycle design](proposals/development-cycle-design.md)? The decisions that link it record work four releases carried, and no changelog entry links it. | Link items 19, 21, 23 and 29, whose releases carried those decisions: the automation in a repository of its own, releasing the commit the consumers tested, one cycle for every project, and the SDK taker's run for each owner. Leave items 26, 27, 31 and 45 without it, since their commits brought the design up to date with work of their own. | The Proposal cells of the changelog's Work rows 19, 21, 23, 26, 27, 29 and 45, and whether row 31's links it too |
| Which release carries #71? A consumer that reads its commands from `Import-Module -PassThru` breaks on `1.0.0-rc.7`, which returns two modules, and no version after it is open, so the fix's changelog line has no entry yet. | Open `1.0.0-rc.8` for it, and add its changelog line as the entry opens, so every project takes the fix before it takes `1.0.0-rc.7`'s import. | #71 and `1.0.0-rc.8` |
| Does item 53, every project held to the documentation standard, build [the readable records design](proposals/readable-records-design.md)? The changelog's section for its release links the design's compatibility, and the item for its work links the documentation standard alone. | Link it, since the design's compatibility sets out how every project meets the standard in its readable form, which is the item's work. | The Proposal cell of the changelog's Work row 53 |

## On dev

| # | Change | Target | Model time |
| ---: | --- | --- | ---: |
| 71 | An import of the tooling that returns its module alone | — | 0.7 h |

## Outstanding work

| # | Work | Area | Expected outcome |
| ---: | --- | --- | --- |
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
