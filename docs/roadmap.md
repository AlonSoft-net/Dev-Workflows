# Roadmap

## Progress

**Latest release** [`1.0.0-rc.6`](../CHANGELOG.md#100-rc6) · **[On dev](#on-dev)** `1.0.0-rc.7`

**Current focus** Release `1.0.0-rc.7`, and move every project's records to their templates' form as it takes the
release.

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
| Does item 53, every project held to the documentation standard, build [the readable records design](proposals/readable-records-design.md)? The changelog's section for its release links the design's compatibility, and the item for its work links the documentation standard alone. | Link it, since the design's compatibility sets out how every project meets the standard in its readable form, which is the item's work. | The Proposal cell of the changelog's Work row 53 |

## On dev

| # | Change | Target | Model time |
| ---: | --- | --- | ---: |
| 41 | Requests 17 to 20 | `1.0.0-rc.7` | 0.3 h |
| 42 | [A tip build in two jobs](#work-42) | `1.0.0-rc.7` | 0.4 h |
| 43 | The lowest runtime a project declares, tested in CI | `1.0.0-rc.7` | 0.3 h |
| 44 | [The pre-test configuration built through NuGet's own implementation](#work-44) | `1.0.0-rc.7` | 0.5 h |
| 50 | [Request 33's watchdog](#work-50) | `1.0.0-rc.7` | 0.9 h |
| 51 | [Request 34: CI caches its pinned downloads](#work-51) | `1.0.0-rc.7` | 0.3 h |
| 56 | [Request 36: a stable package pins another exactly](#work-56) | `1.0.0-rc.7` | 0.4 h |
| 57 | Each known consumer asked what it needs before a candidate | `1.0.0-rc.7` | 0.3 h |
| 58 | [Request 37: work time measured from where the work starts](#work-58) | `1.0.0-rc.7` | 0.5 h |
| 59 | Request 38: every link checked through the tooling | `1.0.0-rc.7` | 0.6 h |
| 60 | [A decision record's old shape fails the documents check](#work-60) | `1.0.0-rc.7` | 0.0 h |
| 54 | [Per-package versioning for every project](#work-54) | `1.0.0-rc.7` | 2.5 h |
| 61 | Workflows linted by actionlint | `1.0.0-rc.7` | 0.4 h |
| 62 | A link's problem names its line | `1.0.0-rc.7` | 0.3 h |
| 63 | [Every project's records in their templates' form](#work-63) | `1.0.0-rc.7` | 6.0 h |
| 52 | [The gate within two minutes](#work-52) | `1.0.0-rc.7` | 3.0 h |
| 64 | [Merged branches removed on a retention of their own](#work-64) | `1.0.0-rc.7` | 0.2 h |
| 65 | [Every proposal in `docs/proposals/`, traced from its records](#work-65) | `1.0.0-rc.7` | 1.6 h |
| 66 | [The roadmap by the work's state](#work-66) | `1.0.0-rc.7` | 4.8 h |
| 68 | Each gate share on a console of its own, ended with the gate | `1.0.0-rc.7` | 0.7 h |
| 69 | A forced import that loads every component anew | `1.0.0-rc.7` | 0.6 h |
| 70 | A candidate's checkout installed in a project | `1.0.0-rc.7` | 0.0 h |

## Outstanding work

| # | Work | Area | Expected outcome |
| ---: | --- | --- | --- |
| 67 | [The fast gate beside other projects' runs](#work-67) | Verification | The fast gate meets its two-minute aim beside other projects' runs, as well as its five-minute budget. |

## Work details

<a id="work-66"></a>

### 66. The roadmap by the work's state

**Goal** The roadmap's first screen says where the project stands, what's being worked on, what's next and what's
preventing progress, and released work leaves it for the changelog.

**Scope** The documents check and the converter take the maintainer's form of the roadmap and of the changelog's Work
tables, and every project's roadmap moves to it with its `1.0.0-rc.7` take.

**Done when**

- The documents check holds every roadmap, and every published changelog entry's Work table, to the form.
- The converter moves a roadmap of the form before `1.0.0-rc.7` to it, losing no word.
- Dev-Workflows' own roadmap and changelog pass the check in the form.

**References** [The readable records design](proposals/readable-records-design.md#the-roadmap) · [the record form](proposals/record-form-design.md#the-roadmap-of-100-rc7) · [the decision](decisions.md#the-roadmap-shows-the-open-work-by-its-state-and-released-work-leaves-it-for-the-changelog-from-100-rc7)

<a id="work-42"></a>

### 42. A tip build in two jobs

**References** [Two-job tip builds](proposals/two-job-tip-build-design.md)

<a id="work-44"></a>

### 44. The pre-test configuration built through NuGet's own implementation

**References** [The pre-test's NuGet configuration](proposals/pre-test-nuget-configuration-design.md)

<a id="work-50"></a>

### 50. Request 33's watchdog

**References** [The work watchdog](proposals/work-watchdog-design.md)

<a id="work-51"></a>

### 51. Request 34: CI caches its pinned downloads

**References** [The download cache](proposals/download-cache-design.md)

<a id="work-56"></a>

### 56. Request 36: a stable package pins another exactly

**References** [Exact dependency pins](proposals/exact-dependency-pins-design.md) · [package versions](proposals/package-versions-design.md)

<a id="work-58"></a>

### 58. Request 37: work time measured from where the work starts

**References** [Readable records](proposals/readable-records-design.md)

<a id="work-60"></a>

### 60. A decision record's old shape fails the documents check

**References** [Readable records](proposals/readable-records-design.md)

<a id="work-54"></a>

### 54. Per-package versioning for every project

**References** [Individual versions for every project](proposals/individual-versions-for-every-project-design.md) · [package versions](proposals/package-versions-design.md)

<a id="work-63"></a>

### 63. Every project's records in their templates' form

**References** [The record form](proposals/record-form-design.md)

<a id="work-52"></a>

### 52. The gate within two minutes

**References** [Fast and full gates](proposals/fast-and-full-gates-design.md)

<a id="work-64"></a>

### 64. Merged branches removed on a retention of their own

**References** [The cleanup](proposals/cleanup-design.md)

<a id="work-65"></a>

### 65. Every proposal in `docs/proposals/`, traced from its records

**References** [The documentation structure](proposals/documentation-structure-design.md)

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
