# Roadmap

**Latest release** [`1.0.0-rc.6`](https://github.com/AlonSoft-net/Dev-Workflows/releases/tag/v1.0.0-rc.6) · **On dev** [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7) · [Changelog](../CHANGELOG.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

Dev-Workflows' latest release is [`1.0.0-rc.6`](#progress). `1.0.0-rc.5` closes every loose end, makes the work as fast
as it can be, and holds every project to the documentation standard, and `1.0.0-rc.6` fixes its documents action,
which GitHub failed to load. `1.0.0-rc.7`, open on `dev`, takes every open request and the rest of the work
planned for `1.1.0`.

## Progress

Model time is the active time a model took, measured from the work's commits by `Measure-WorkTime`, a range where
it's an estimate. The releases before this table took 92.2 hours in all.

| # | Work | Release | Model time | Status |
| --- | --- | --- | --- | --- |
| 1 | [The versioning rules, and the promotion and release checks](../CHANGELOG.md#100-preview1) | `1.0.0-preview.1` | 1.0 h | ☑ Released |
| 2 | [A release's packages published in dependency order](../CHANGELOG.md#100-preview2) | `1.0.0-preview.2` | 0.3 h | ☑ Released |
| 3 | [A release tag signed with any key the maintainer's account holds](../CHANGELOG.md#100-preview3) | `1.0.0-preview.3` | 0.3 h | ☑ Released |
| 4 | [A promotion from `candidate`](../CHANGELOG.md#100-preview4) | `1.0.0-preview.4` | 0.3 h | ☑ Released |
| 5 | [The release command](../CHANGELOG.md#100-preview5) | `1.0.0-preview.5` | 0.6 h | ☑ Released |
| 6 | [Dev-Workflows: the rules, the instructions and the tooling](../CHANGELOG.md#100-preview6) | `1.0.0-preview.6` | 1.7 h | ☑ Released |
| 7 | [The CI watcher across several owners](../CHANGELOG.md#100-preview7) | `1.0.0-preview.7` | 0.6 h | ☑ Released |
| 8 | [The shared API limits](../CHANGELOG.md#100-preview8) | `1.0.0-preview.8` | 1.5 h | ☑ Released |
| 9 | [Rulesets that name their branches](../CHANGELOG.md#100-preview9) | `1.0.0-preview.9` | 1.4 h | ☑ Released |
| 10 | [The kinds of release, and long-term lines](../CHANGELOG.md#100-preview10) | `1.0.0-preview.10` | 1.6 h | ☑ Released |
| 11 | [Resource efficiency](../CHANGELOG.md#100-preview11) | `1.0.0-preview.11` | 0.8 h | ☑ Released |
| 12 | [Request 4: a visible run's own exit code](../CHANGELOG.md#100-preview12) | `1.0.0-preview.12` | 0.3 h | ☑ Released |
| 13 | [A late schedule the CI watcher reports as overdue](../CHANGELOG.md#100-preview13) | `1.0.0-preview.13` | 0.4 h | ☑ Released |
| 14 | [Request 5: the SDK taker](../CHANGELOG.md#100-preview14) | `1.0.0-preview.14` | 0.8 h | ☑ Released |
| 15 | [Request 6: every `global.json` taken](../CHANGELOG.md#100-preview15) | `1.0.0-preview.15` | 1.0 h | ☑ Released |
| 16 | [Request 7: SDK locks below the workspace's root](../CHANGELOG.md#100-preview16) | `1.0.0-preview.16` | 0.3 h | ☑ Released |
| 17 | [Request 8: the SDK's image in container files](../CHANGELOG.md#100-preview17) | `1.0.0-preview.17` | 2.8 h | ☑ Released |
| 18 | [Weekly releases](../CHANGELOG.md#100-preview18) | `1.0.0-preview.18` | 2.7 h | ☑ Released |
| 19 | [Request 11: a run cancels only its own event's run](../CHANGELOG.md#100-preview19) | `1.0.0-preview.19` | 6.3 h | ☑ Released |
| 20 | [Request 12: the documents git tracks](../CHANGELOG.md#100-preview20) | `1.0.0-preview.20` | 1.2 h | ☑ Released |
| 21 | [Releasing the commit the consumers tested](../CHANGELOG.md#100-preview21) | `1.0.0-preview.21` | 1.1 h | ☑ Released |
| 22 | [Request 13: a ruleset's boolean parameters](../CHANGELOG.md#100-preview22) | `1.0.0-preview.22` | 1.8 h | ☑ Released |
| 23 | [The development cycle](../CHANGELOG.md#100-preview23) | `1.0.0-preview.23` | 1.1 h | ☑ Released |
| 24 | [The maintainer's reviews in the cycle](../CHANGELOG.md#100-preview24) | `1.0.0-preview.24` | 0.3 h | ☑ Released |
| 25 | [The decision record](../CHANGELOG.md#100-preview25) | `1.0.0-preview.25` | 0.8 h | ☑ Released |
| 26 | [When CI runs each gate, and the fast gate on every commit](../CHANGELOG.md#100-preview26) | `1.0.0-preview.26` | 8.3 h | ☑ Released |
| 27 | [A release taken whole](../CHANGELOG.md#100-preview27) | `1.0.0-preview.27` | 3.8 h | ☑ Released |
| **The previews** | | | **43.1 h** | |
| 28 | [The first release candidate](../CHANGELOG.md#100-rc1) | `1.0.0-rc.1` | 0.3 h | ☑ Released |
| 29 | [The license, the security policy and hookless release commands](../CHANGELOG.md#100-rc2) | `1.0.0-rc.2` | 2.9 h | ☑ Released |
| 30 | [Request 16, publishing destinations and PowerShell 7.6](../CHANGELOG.md#100-rc3) | `1.0.0-rc.3` | 25.2 h | ☑ Released |
| 31 | [The documentation standard, the roles and capacity, and the cleanup](../CHANGELOG.md#100-rc4) | `1.0.0-rc.4` | 20.7 h | ☑ Released |
| **`1.0.0-rc.1` to `1.0.0-rc.4`** | | | **49.1 h** | |
| 45 | [Heavy runs that wait only for room](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 1.3 h | ☑ Released |
| 33 | [The affected set](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 1.1 h | ☑ Released |
| 32 | [Records readable at size, with this roadmap](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 3.5 h | ☑ Released |
| 34 | [Requests 26 and 28](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 0.6 h | ☑ Released |
| 36 | [Request 21](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 1.2 h | ☑ Released |
| 46 | [One review for each batch, and lighter records](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 1.2 h | ☑ Released |
| 40 | [Request 29](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 0.3 h | ☑ Released |
| 37 | [Pre-tests without a session in each repository](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 0.3 h | ☑ Released |
| 38 | [A work registry](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 2.0 h | ☑ Released |
| 47 | [Requests 30 and 31](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 0.2 h | ☑ Released |
| 39 | [The remaining gaps closed](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 2.3 h | ☑ Released |
| 48 | [A candidate's reach after a rebased landing](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 1.1 h | ☑ Released |
| 49 | [A time limit on every CI job](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 1.1 h | ☑ Released |
| 35 | [The gate's shares balanced, and a Dev Drive measured](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 1.5 h | ☑ Released |
| 53 | [Every project held to the documentation standard](../CHANGELOG.md#100-rc5) | `1.0.0-rc.5` | 3.0 h | ☑ Released |
| **`1.0.0-rc.5`** | | | **20.7 h** | |
| 55 | [The documents action loads in a GitHub run](../CHANGELOG.md#100-rc6) | `1.0.0-rc.6` | 0.3 h | ☑ Released |
| **`1.0.0-rc.6`** | | | **0.3 h** | |
| 41 | Requests 17 to 20 | `1.0.0-rc.7` | ~1–2 h | ☐ Next |
| 42 | A tip build in two jobs | `1.0.0-rc.7` | ~2–4 h | ☐ Next |
| 43 | The lowest runtime a project declares, tested in CI | `1.0.0-rc.7` | ~1–3 h | ☐ Next |
| 44 | The pre-test configuration built through NuGet's own implementation | `1.0.0-rc.7` | ~2–4 h | ☐ Next |
| 50 | Request 33's watchdog | `1.0.0-rc.7` | ~3–5 h | ☐ Next |
| 51 | Request 34: CI caches its pinned downloads | `1.0.0-rc.7` | ~1–3 h | ☐ Next |
| 52 | The gate within two minutes | `1.0.0-rc.7` | ~1–3 h | ☐ Next |
| 54 | Per-package versioning for every project | `1.1.0` | ~1–3 h | ☐ Later |
| 56 | Request 36: a stable package pins another exactly | `1.0.0-rc.7` | ~2–4 h | ☐ Next |
| 57 | Each known consumer asked what it needs before a candidate | `1.0.0-rc.7` | ~0.5–1 h | ☐ Next |
| 58 | Request 37: work time measured from where the work starts | `1.0.0-rc.7` | ~0.5–1 h | ☐ Next |
| 59 | Request 38: every link checked through the tooling | `1.0.0-rc.7` | ~2–4 h | ☐ Next |
| 60 | A decision record's old shape fails the documents check | `1.0.0-rc.7` | ~1–2 h | ◐ Implementing |
| **`1.0.0-rc.7`** | | | **~18–36 h** | |
| **`1.1.0`** | | | **~1–3 h** | |

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| Should per-package versioning stay a setting? Two projects publish one library to npm and NuGet, and rely on both packages carrying one version | Yes: keep `single` and the `packageVersioning` setting, a genuine difference in requirements, and turn row 54 down | [Individual package versions](../README.md#individual-package-versions) and row 54 |

## The work

### 50. Request 33's watchdog

Planned for `1.0.0-rc.7`, from a design the maintainer approves, as [the decision](../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110) sets out.

### 51. Request 34: CI caches its pinned downloads

Planned for `1.0.0-rc.7`, from a design the maintainer approves, as [the decision](../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110) sets out.

### 56. Request 36: a stable package pins another exactly

Planned for `1.0.0-rc.7`, from a design the maintainer approves, as [the decision](../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110) sets out.
[Request 36](../REQUESTS.md#36-a-stable-package-can-pin-another-of-its-projects-packages-exactly) asks that a stable package may pin another of its project's packages exactly. Today
[Packages](packages.md#dependencies) gives a stable dependency as its lowest version, and
[propagation](accepted/package-versions-design.md#propagation) publishes nothing above a stable dependency's new
version, so the design changes both for a dependency the package declares exact.

### 57. Each known consumer asked what it needs before a candidate

[Requests](requests.md) and the requesting skill state the rule [the decision](../DECISIONS.md#a-release-asks-its-known-consumers-what-they-need-before-its-candidate-and-decides-each-request-before-its-released) takes: the producer asks each known
consumer what it needs before it cuts a release's candidate, and the maintainer decides each request filed before the
release.

### 58. Request 37: work time measured from where the work starts

Planned for `1.0.0-rc.7`, with the scope [the decision](../DECISIONS.md#100-rc7-carries-requests-37-and-38) gives.

### 59. Request 38: every link checked through the tooling

Planned for `1.0.0-rc.7`, as [the decision](../DECISIONS.md#100-rc7-carries-requests-37-and-38) sets out: links into another repository at the ref
they name, and links and action pins into Dev-Workflows at the release a project follows.

### 60. A decision record's old shape fails the documents check

The documents check fails decisions held as table rows, a large record without an index, and a table cell over 400
characters, as [the decision](../DECISIONS.md#a-decision-record-that-keeps-its-old-shape-fails-the-documents-check-from-100-rc7) sets out. Every project's records move into the form at its take of
`1.0.0-rc.6`.

### 52. The gate within two minutes

Dev-Workflows' gate passes within its two-minute aim while another project's heavy run loads the machine, where it
takes 300 to 420 seconds. `1.0.0-rc.7` tries the two levers left, one PowerShell for a case's release checks and one
MSBuild node for the upgrade command's restores, and keeps each only where paired runs show it helps, as
[the decision](../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110) sets out.

### 54. Per-package versioning for every project

Planned for `1.1.0`, as [the decision](../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110)
sets out for a project's confirmation that's missing: two projects that publish one library to two ecosystems rely
on both packages carrying one version. Whether the work stays is under [Needs a decision](#needs-a-decision).

### 41. Requests 17 to 20

Planned for `1.0.0-rc.7`, with the wordings
[their decision](../DECISIONS.md#requests-17-to-20-are-answered-in-110) gives.

### 42. A tip build in two jobs

One job packs without a token, and another publishes, as
[its decision](../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) sets out. Planned for
`1.0.0-rc.7`, and its design waits for the maintainer's approval.

### 43. The lowest runtime a project declares, tested in CI

A rule for `1.0.0-rc.7`, as [its decision](../DECISIONS.md#the-lowest-runtime-a-project-declares-is-tested-in-ci-from-110)
sets out.

### 44. The pre-test configuration built through NuGet's own implementation

Its design is proposed for `1.0.0-rc.7`, as
[its decision](../DECISIONS.md#nugets-own-implementation-builds-the-pre-test-configuration-from-110) sets out.

## Outstanding work

| Gap | What closes it | Dependency |
| --- | --- | --- |
| Dev-Workflows' gate takes 300 to 420 seconds beside other projects' runs, past its five-minute budget and its two-minute aim | [Row 52](#52-the-gate-within-two-minutes): the gate passing within two minutes under that load | None |

The gate's parts run side by side, at most six shares of their cases at once, the shares starting in rounds across
the parts. Two full runs took 360 and 417 seconds beside other projects' runs, past the five-minute budget
[the README](../README.md#dev-workflows-releases) sets. The cases' own times come to about 2,000 seconds under that
load, so six at once can't take less than about 330. The longest are the case of a project that versions its packages
individually, about 200 seconds, and the upgrade command's three cases, about 130 to 170 seconds each. Each `dotnet`
run in the upgrade cases takes one to two seconds: a restore graph for each project outside the solution, and a
restore of every target again once the command pins a package or restores against a candidate's feed, which the
command keeps. The two-minute aim stays the goal the gate's speed is improved toward, as
[the decision](../DECISIONS.md#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is) sets
out.

## Proposed

None.

## Deferred

None.

## Rejected proposals

None.
