# Roadmap

**Latest release** [`1.0.0-rc.4`](https://github.com/AlonSoft-net/Dev-Workflows/releases/tag/v1.0.0-rc.4) · **On dev** [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5) · [Changelog](../CHANGELOG.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

Dev-Workflows' latest release is [`1.0.0-rc.4`](#progress), row 31, and `1.0.0-rc.5` on `dev` closes every loose end and
makes the work as fast as it can be. The work registry, the gate's shares and requests 30 and 31 are on `dev`. A
candidate's reach after a rebased landing, the cleanup's last two gaps and a time limit on every CI job are on `dev`
too, and the gate's two-minute aim waits for the maintainer's word on where it goes.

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
| **The release candidates so far** | | | **49.1 h** | |
| 45 | Heavy runs that wait only for room | `1.0.0-rc.5` | 1.3 h | ☑ On dev |
| 33 | The affected set | `1.0.0-rc.5` | 1.1 h | ☑ On dev |
| 32 | Records readable at size, with this roadmap | `1.0.0-rc.5` | 3.5 h | ☑ On dev |
| 34 | Requests 26 and 28 | `1.0.0-rc.5` | 0.6 h | ☑ On dev |
| 36 | Request 21 | `1.0.0-rc.5` | 1.2 h | ☑ On dev |
| 46 | One review for each batch, and lighter records | `1.0.0-rc.5` | 1.2 h | ☑ On dev |
| 40 | Request 29 | `1.0.0-rc.5` | 0.3 h | ☑ On dev |
| 37 | Pre-tests without a session in each repository | `1.0.0-rc.5` | 0.3 h | ☑ On dev |
| 38 | A work registry | `1.0.0-rc.5` | 2.0 h | ☑ On dev |
| 47 | Requests 30 and 31 | `1.0.0-rc.5` | 0.2 h | ☑ On dev |
| 39 | The remaining gaps closed | `1.0.0-rc.5` | 2.3 h | ☑ On dev |
| 48 | A candidate's reach after a rebased landing | `1.0.0-rc.5` | 1.1 h | ☑ On dev |
| 49 | A time limit on every CI job | `1.0.0-rc.5` | ~0.5 h | ☑ On dev |
| 35 | The gate within two minutes | `1.0.0-rc.5` | ~1–3 h | ◐ Implementing |
| **`1.0.0-rc.5`** | | | **~17–19 h** | |
| 41 | Requests 17 to 20 | `1.1.0` | ~1–2 h | ☐ Later |
| 42 | A tip build in two jobs | `1.1.0` | ~2–4 h | ☐ Later |
| 43 | The lowest runtime a project declares, tested in CI | `1.1.0` | ~1–3 h | ☐ Later |
| 44 | The pre-test configuration built through NuGet's own implementation | `1.1.0` | ~2–4 h | ☐ Later |
| 50 | Request 33's watchdog | `1.1.0` | ~3–5 h | ☐ Later |
| 51 | Request 34: CI caches its pinned downloads | `1.1.0` | ~1–3 h | ☐ Later |
| **`1.1.0`** | | | **~10–21 h** | |

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| Where the gate's two-minute aim goes, now that a Dev Drive takes about 9% off | `1.0.0-rc.5` closes row 35 at what landed, and `1.1.0` takes the aim with the levers left, each measured: one PowerShell for a case's release checks, and one MSBuild node for the upgrade command's restores. The projects stay where they are, since moving every project onto a Dev Drive moves each path the machine records for its 9% | [Row 35](#35-the-gate-within-two-minutes), `1.0.0-rc.5`'s release, and the Dev Drive the measurement made |

## The work

### 35. The gate within two minutes

Dev-Workflows' gate passes within its two-minute aim while another project's heavy run loads the machine. It takes
300 to 420 seconds under that load, as [Outstanding work](#outstanding-work) measures and
[the decision](../DECISIONS.md#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is) keeps as
the aim. A paired measurement on a Dev Drive, as
[the maintainer decided](../DECISIONS.md#100-rc5-takes-the-sessions-recommendations-on-its-six-open-questions), took
about 9% off: over four pairs of runs beside other projects' runs, the gate took 268 to 352 seconds there and 308 to
359 on C:, the Dev Drive the faster in three pairs. Where the aim goes next waits for the maintainer, as
[Needs a decision](#needs-a-decision) asks.

### 50. Request 33's watchdog

Planned for `1.1.0`, from a design the maintainer approves, as [the decision](../DECISIONS.md#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110)
sets out.

### 51. Request 34: CI caches its pinned downloads

Planned for `1.1.0`, from a design the maintainer approves, as [the decision](../DECISIONS.md#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110)
sets out.

### 41. Requests 17 to 20

Planned for `1.1.0`, with the wordings [the decision](../DECISIONS.md#requests-17-to-20-are-answered-in-110) gives.

### 42. A tip build in two jobs

One job packs without a token, and another publishes, as
[the decision](../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) sets out. Its design waits for
the maintainer's approval.

### 43. The lowest runtime a project declares, tested in CI

A rule for `1.1.0`, as [the decision](../DECISIONS.md#the-lowest-runtime-a-project-declares-is-tested-in-ci-from-110)
sets out.

### 44. The pre-test configuration built through NuGet's own implementation

Its design is proposed once `1.1.0` opens, as
[the decision](../DECISIONS.md#nugets-own-implementation-builds-the-pre-test-configuration-from-110) sets out.

## Outstanding work

| Gap | What closes it | Dependency |
| --- | --- | --- |
| Dev-Workflows' gate takes 300 to 420 seconds beside other projects' runs, past its five-minute budget and its two-minute aim | The gate passing within two minutes under that load | None |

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
