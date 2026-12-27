# Roadmap

**Latest release** [`1.0.0-rc.6`](https://github.com/AlonSoft-net/Dev-Workflows/releases/tag/v1.0.0-rc.6) · **On dev** [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7) · [Changelog](../CHANGELOG.md) · [Decisions](decisions.md) · [Requests](requests.md)

Dev-Workflows' latest release is [`1.0.0-rc.6`](#progress). `1.0.0-rc.5` closes every loose end, makes the work as fast
as it can be, and holds every project to the documentation standard, and `1.0.0-rc.6` fixes its documents action,
which GitHub failed to load. `1.0.0-rc.7`, open on `dev`, takes every open request and the rest of the work
planned for `1.1.0`.

## Progress

Model time is the active time a model took, measured from the work's commits by `Measure-WorkTime`, a range where
it's an estimate. The releases before this table took 92.2 hours in all.

| # | Work | Proposal | Release | Model time | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | [The versioning rules, and the promotion and release checks](../CHANGELOG.md#100-preview1) | | `1.0.0-preview.1` | 1.0 h | ☑ Released |
| **`1.0.0-preview.1`** | | | | **1.0 h** | |
| 2 | [A release's packages published in dependency order](../CHANGELOG.md#100-preview2) | | `1.0.0-preview.2` | 0.3 h | ☑ Released |
| **`1.0.0-preview.2`** | | | | **0.3 h** | |
| 3 | [A release tag signed with any key the maintainer's account holds](../CHANGELOG.md#100-preview3) | | `1.0.0-preview.3` | 0.3 h | ☑ Released |
| **`1.0.0-preview.3`** | | | | **0.3 h** | |
| 4 | [A promotion from `candidate`](../CHANGELOG.md#100-preview4) | | `1.0.0-preview.4` | 0.3 h | ☑ Released |
| **`1.0.0-preview.4`** | | | | **0.3 h** | |
| 5 | [The release command](../CHANGELOG.md#100-preview5) | | `1.0.0-preview.5` | 0.6 h | ☑ Released |
| **`1.0.0-preview.5`** | | | | **0.6 h** | |
| 6 | [Dev-Workflows: the rules, the instructions and the tooling](../CHANGELOG.md#100-preview6) | | `1.0.0-preview.6` | 1.7 h | ☑ Released |
| **`1.0.0-preview.6`** | | | | **1.7 h** | |
| 7 | [The CI watcher across several owners](../CHANGELOG.md#100-preview7) | | `1.0.0-preview.7` | 0.6 h | ☑ Released |
| **`1.0.0-preview.7`** | | | | **0.6 h** | |
| 8 | [The shared API limits](../CHANGELOG.md#100-preview8) | | `1.0.0-preview.8` | 1.5 h | ☑ Released |
| **`1.0.0-preview.8`** | | | | **1.5 h** | |
| 9 | [Rulesets that name their branches](../CHANGELOG.md#100-preview9) | | `1.0.0-preview.9` | 1.4 h | ☑ Released |
| **`1.0.0-preview.9`** | | | | **1.4 h** | |
| 10 | [The kinds of release, and long-term lines](../CHANGELOG.md#100-preview10) | | `1.0.0-preview.10` | 1.6 h | ☑ Released |
| **`1.0.0-preview.10`** | | | | **1.6 h** | |
| 11 | [Resource efficiency](../CHANGELOG.md#100-preview11) | | `1.0.0-preview.11` | 0.8 h | ☑ Released |
| **`1.0.0-preview.11`** | | | | **0.8 h** | |
| 12 | [Request 4: a visible run's own exit code](../CHANGELOG.md#100-preview12) | | `1.0.0-preview.12` | 0.3 h | ☑ Released |
| **`1.0.0-preview.12`** | | | | **0.3 h** | |
| 13 | [A late schedule the CI watcher reports as overdue](../CHANGELOG.md#100-preview13) | | `1.0.0-preview.13` | 0.4 h | ☑ Released |
| **`1.0.0-preview.13`** | | | | **0.4 h** | |
| 14 | [Request 5: the SDK taker](../CHANGELOG.md#100-preview14) | | `1.0.0-preview.14` | 0.8 h | ☑ Released |
| **`1.0.0-preview.14`** | | | | **0.8 h** | |
| 15 | [Request 6: every `global.json` taken](../CHANGELOG.md#100-preview15) | | `1.0.0-preview.15` | 1.0 h | ☑ Released |
| **`1.0.0-preview.15`** | | | | **1.0 h** | |
| 16 | [Request 7: SDK locks below the workspace's root](../CHANGELOG.md#100-preview16) | | `1.0.0-preview.16` | 0.3 h | ☑ Released |
| **`1.0.0-preview.16`** | | | | **0.3 h** | |
| 17 | [Request 8: the SDK's image in container files](../CHANGELOG.md#100-preview17) | | `1.0.0-preview.17` | 2.8 h | ☑ Released |
| **`1.0.0-preview.17`** | | | | **2.8 h** | |
| 18 | [Weekly releases](../CHANGELOG.md#100-preview18) | | `1.0.0-preview.18` | 2.7 h | ☑ Released |
| **`1.0.0-preview.18`** | | | | **2.7 h** | |
| 19 | [Request 11: a run cancels only its own event's run](../CHANGELOG.md#100-preview19) | *Unknown* | `1.0.0-preview.19` | 6.3 h | ☑ Released |
| **`1.0.0-preview.19`** | | | | **6.3 h** | |
| 20 | [Request 12: the documents git tracks](../CHANGELOG.md#100-preview20) | | `1.0.0-preview.20` | 1.2 h | ☑ Released |
| **`1.0.0-preview.20`** | | | | **1.2 h** | |
| 21 | [Releasing the commit the consumers tested](../CHANGELOG.md#100-preview21) | *Unknown* | `1.0.0-preview.21` | 1.1 h | ☑ Released |
| **`1.0.0-preview.21`** | | | | **1.1 h** | |
| 22 | [Request 13: a ruleset's boolean parameters](../CHANGELOG.md#100-preview22) | | `1.0.0-preview.22` | 1.8 h | ☑ Released |
| **`1.0.0-preview.22`** | | | | **1.8 h** | |
| 23 | [The development cycle](../CHANGELOG.md#100-preview23) | *Unknown* | `1.0.0-preview.23` | 1.1 h | ☑ Released |
| **`1.0.0-preview.23`** | | | | **1.1 h** | |
| 24 | [The maintainer's reviews in the cycle](../CHANGELOG.md#100-preview24) | | `1.0.0-preview.24` | 0.3 h | ☑ Released |
| **`1.0.0-preview.24`** | | | | **0.3 h** | |
| 25 | [The decision record](../CHANGELOG.md#100-preview25) | | `1.0.0-preview.25` | 0.8 h | ☑ Released |
| **`1.0.0-preview.25`** | | | | **0.8 h** | |
| 26 | [When CI runs each gate, and the fast gate on every commit](../CHANGELOG.md#100-preview26) | *Unknown* | `1.0.0-preview.26` | 8.3 h | ☑ Released |
| **`1.0.0-preview.26`** | | | | **8.3 h** | |
| 27 | [A release taken whole](../CHANGELOG.md#100-preview27) | *Unknown* | `1.0.0-preview.27` | 3.8 h | ☑ Released |
| **`1.0.0-preview.27`** | | | | **3.8 h** | |
| **The previews** | | | | **43.1 h** | |
| 28 | [The first release candidate](../CHANGELOG.md#100-rc1) | | `1.0.0-rc.1` | 0.3 h | ☑ Released |
| **`1.0.0-rc.1`** | | | | **0.3 h** | |
| 29 | [The license, the security policy and hookless release commands](../CHANGELOG.md#100-rc2) | *Unknown* | `1.0.0-rc.2` | 2.9 h | ☑ Released |
| **`1.0.0-rc.2`** | | | | **2.9 h** | |
| 30 | [Request 16, publishing destinations and PowerShell 7.6](../CHANGELOG.md#100-rc3) | [Package versions](proposals/package-versions-design.md), [publishing](proposals/publishing-design.md) and [the trial repository](proposals/trial-repository-design.md) | `1.0.0-rc.3` | 25.2 h | ☑ Released |
| **`1.0.0-rc.3`** | | | | **25.2 h** | |
| 31 | [The documentation standard, the roles and capacity, and the cleanup](../CHANGELOG.md#100-rc4) | [The standards proposal](proposals/documentation-and-agent-work-proposal.md), [the documentation standards](proposals/documentation-standards-design.md), [the documentation structure](proposals/documentation-structure-design.md), [agent work](proposals/agent-work-design.md) and [the cleanup](proposals/cleanup-design.md) | `1.0.0-rc.4` | 20.7 h | ☑ Released |
| **`1.0.0-rc.4`** | | | | **20.7 h** | |
| **`1.0.0-rc.1` to `1.0.0-rc.4`** | | | | **49.1 h** | |
| 45 | [Heavy runs that wait only for room](../CHANGELOG.md#100-rc5) | *Unknown* | `1.0.0-rc.5` | 1.3 h | ☑ Released |
| 33 | [The affected set](../CHANGELOG.md#100-rc5) | [The affected set](proposals/affected-set-design.md) | `1.0.0-rc.5` | 1.1 h | ☑ Released |
| 32 | [Records readable at size, with this roadmap](../CHANGELOG.md#100-rc5) | [Readable records](proposals/readable-records-design.md) | `1.0.0-rc.5` | 3.5 h | ☑ Released |
| 34 | [Requests 26 and 28](../CHANGELOG.md#100-rc5) | | `1.0.0-rc.5` | 0.6 h | ☑ Released |
| 36 | [Request 21](../CHANGELOG.md#100-rc5) | | `1.0.0-rc.5` | 1.2 h | ☑ Released |
| 46 | [One review for each batch, and lighter records](../CHANGELOG.md#100-rc5) | | `1.0.0-rc.5` | 1.2 h | ☑ Released |
| 40 | [Request 29](../CHANGELOG.md#100-rc5) | | `1.0.0-rc.5` | 0.3 h | ☑ Released |
| 37 | [Pre-tests without a session in each repository](../CHANGELOG.md#100-rc5) | [Session-free pre-tests](proposals/session-free-pretest-design.md) | `1.0.0-rc.5` | 0.3 h | ☑ Released |
| 38 | [A work registry](../CHANGELOG.md#100-rc5) | [The work registry](proposals/work-registry-design.md) | `1.0.0-rc.5` | 2.0 h | ☑ Released |
| 47 | [Requests 30 and 31](../CHANGELOG.md#100-rc5) | | `1.0.0-rc.5` | 0.2 h | ☑ Released |
| 39 | [The remaining gaps closed](../CHANGELOG.md#100-rc5) | | `1.0.0-rc.5` | 2.3 h | ☑ Released |
| 48 | [A candidate's reach after a rebased landing](../CHANGELOG.md#100-rc5) | [A candidate's reach](proposals/candidate-reach-design.md) | `1.0.0-rc.5` | 1.1 h | ☑ Released |
| 49 | [A time limit on every CI job](../CHANGELOG.md#100-rc5) | | `1.0.0-rc.5` | 1.1 h | ☑ Released |
| 35 | [The gate's shares balanced, and a Dev Drive measured](../CHANGELOG.md#100-rc5) | | `1.0.0-rc.5` | 1.5 h | ☑ Released |
| 53 | [Every project held to the documentation standard](../CHANGELOG.md#100-rc5) | *Unknown* | `1.0.0-rc.5` | 3.0 h | ☑ Released |
| **`1.0.0-rc.5`** | | | | **20.7 h** | |
| 55 | [The documents action loads in a GitHub run](../CHANGELOG.md#100-rc6) | | `1.0.0-rc.6` | 0.3 h | ☑ Released |
| **`1.0.0-rc.6`** | | | | **0.3 h** | |
| 41 | Requests 17 to 20 | | `1.0.0-rc.7` | 0.3 h | ☑ On dev |
| 42 | A tip build in two jobs | [Two-job tip builds](proposals/two-job-tip-build-design.md) | `1.0.0-rc.7` | 0.4 h | ☑ On dev |
| 43 | The lowest runtime a project declares, tested in CI | | `1.0.0-rc.7` | 0.3 h | ☑ On dev |
| 44 | The pre-test configuration built through NuGet's own implementation | [The pre-test's NuGet configuration](proposals/pre-test-nuget-configuration-design.md) | `1.0.0-rc.7` | 0.5 h | ☑ On dev |
| 50 | Request 33's watchdog | [The work watchdog](proposals/work-watchdog-design.md) | `1.0.0-rc.7` | 0.9 h | ☑ On dev |
| 51 | Request 34: CI caches its pinned downloads | [The download cache](proposals/download-cache-design.md) | `1.0.0-rc.7` | 0.3 h | ☑ On dev |
| 56 | Request 36: a stable package pins another exactly | [Exact dependency pins](proposals/exact-dependency-pins-design.md) and [package versions](proposals/package-versions-design.md) | `1.0.0-rc.7` | 0.4 h | ☑ On dev |
| 57 | Each known consumer asked what it needs before a candidate | | `1.0.0-rc.7` | 0.3 h | ☑ On dev |
| 58 | Request 37: work time measured from where the work starts | [Readable records](proposals/readable-records-design.md) | `1.0.0-rc.7` | 0.5 h | ☑ On dev |
| 59 | Request 38: every link checked through the tooling | | `1.0.0-rc.7` | 0.6 h | ☑ On dev |
| 60 | A decision record's old shape fails the documents check | [Readable records](proposals/readable-records-design.md) | `1.0.0-rc.7` | 0.0 h | ☑ On dev |
| 54 | Per-package versioning for every project | [Individual versions for every project](proposals/individual-versions-for-every-project-design.md) and [package versions](proposals/package-versions-design.md) | `1.0.0-rc.7` | ~4–5 h | ☑ On dev |
| 61 | Workflows linted by actionlint | | `1.0.0-rc.7` | 0.4 h | ☑ On dev |
| 62 | A link's problem names its line | | `1.0.0-rc.7` | 0.3 h | ☑ On dev |
| 63 | Every project's records in their templates' form | [The record form](proposals/record-form-design.md) | `1.0.0-rc.7` | 6.0 h | ☑ On dev |
| 52 | The gate within two minutes | [Fast and full gates](proposals/fast-and-full-gates-design.md) | `1.0.0-rc.7` | 3.0 h | ☑ On dev |
| 64 | Merged branches removed on a retention of their own | [The cleanup](proposals/cleanup-design.md) | `1.0.0-rc.7` | ~1.0 h | ☑ On dev |
| 65 | Every proposal in `docs/proposals/`, traced from the roadmap | [The documentation structure](proposals/documentation-structure-design.md) | `1.0.0-rc.7` | ~3.0 h | ☑ On dev |
| **`1.0.0-rc.7`** | | | | **~22.2–23.2 h** | |

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| Which rows built [the development cycle design](proposals/development-cycle-design.md)? The decisions that link it record work four releases carried, and no changelog entry links it. | Link rows 19, 21, 23 and 29, whose releases carried those decisions: the automation in a repository of its own, releasing the commit the consumers tested, one cycle for every project, and the SDK taker's run for each owner. Leave rows 26, 27, 31 and 45 without it, since their commits brought the design up to date with work of their own. | The Proposal cells of rows 19, 21, 23, 26, 27, 29 and 45, and whether row 31's links it too |
| Does row 53, every project held to the documentation standard, build [the readable records design](proposals/readable-records-design.md)? The changelog's section for its release links the design's compatibility, and the item for its work links the documentation standard alone. | Link it, since the design's compatibility sets out how every project meets the standard in its readable form, which is the row's work. | Row 53's Proposal cell |

## The work

None.

## Outstanding work

| Gap | What closes it | Dependency |
| --- | --- | --- |
| Dev-Workflows' fast gate takes 195 to 237 seconds beside other projects' runs, within its five-minute budget and past its two-minute aim | The fast gate measured without other projects' runs, and its longest part divided further where it still misses | None |

The fast gate leaves out the full tier, as [the fast and full gates design](proposals/fast-and-full-gates-design.md)
sets out. In two paired runs beside other projects' runs, its longest part was the module's cases, at 194 and 235
seconds, and the gate's own cases took 178 and 208.

## Proposed

None.

## Deferred

None.

## Rejected proposals

None.
