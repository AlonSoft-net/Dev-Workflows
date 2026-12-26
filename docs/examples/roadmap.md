# Roadmap

**Latest release** [`1.0.0-rc.2`](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/CHANGELOG.md#100-rc2) · **On dev** [`1.0.0-rc.3`](CHANGELOG.md#100-rc3) · [Changelog](CHANGELOG.md) · [Decisions](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md) · [Requests](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/REQUESTS.md)

`1.0.0-rc.2` is the latest release, and `1.0.0-rc.3` is on its way, with [two fixes on dev](#progress) and
[individual package versions](#5-individual-package-versions) being built.

## Progress

| # | Work | Proposal | Release | Model time | Status |
| --- | --- | --- | --- | --- | --- |
| 1 | [The rules frozen as the first release candidate](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/CHANGELOG.md#100-rc1) | | `1.0.0-rc.1` | 0.3 h | ☑ Released |
| **`1.0.0-rc.1`** | | | | **0.3 h** | |
| 2 | [A license, a security policy and release commands without hooks](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/CHANGELOG.md#100-rc2) | | `1.0.0-rc.2` | 3.0 h | ☑ Released |
| **`1.0.0-rc.2`** | | | | **3.0 h** | |
| 3 | [Project commands no longer inherit the action's token variable](CHANGELOG.md#breaking-changes) | | `1.0.0-rc.3` | 0.3 h | ☑ On dev |
| 4 | [Nested PowerShell runs share a slot](CHANGELOG.md#local-development) | | `1.0.0-rc.3` | 0.3 h | ☑ On dev |
| 5 | Individual package versions | [The design](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-design.md) and [its plan](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-implementation-plan.md) | `1.0.0-rc.3` | ~6–10 h | ◐ Implementing |
| 6 | Two-job tip builds | | `1.1.0` | ~4–8 h | ◐ Awaiting approval |
| 7 | Run only the checks affected by a change | [The design](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/affected-set-design.md) | `1.1.0` | ~12–20 h | ☐ Next |

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| How should the release tools choose their publishing destinations? | Review a single shared configuration with registry defaults and separate credentials. The direction is agreed. The detailed design still needs approval. | [Individual package versions, step 15](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-implementation-plan.md) |
| How should a tip build separate packing and publishing? | Pack without a token in the first job. Publish the resulting files in the second. Keep the existing action available. | [Tip builds for `1.1.0`](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) |

## The work

### 5. Individual package versions

Each package of a product carries its own version, so a release publishes only what changed. Steps 1–14 have landed.
Next, the publishing design is agreed, then mixed versions are tested with consumers in an isolated trial.
[Design](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-design.md)

### 6. Two-job tip builds

A tip build packs without a token in one job and publishes the files in another. It waits for the design's
[approval](#needs-a-decision).
[Decision](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110)

### 7. Run only the checks affected by a change

The gate skips a check whose inputs haven't changed. The design is approved, and building starts when `1.1.0` opens.
[Design](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/affected-set-design.md)

## Outstanding work

| Gap | What closes it | Dependency |
| --- | --- | --- |
| The full gate takes 9–14 minutes under load | Meet the five-minute budget under comparable load. The aim is two minutes. | Investigate repeated MSBuild and restore work |

## Proposed

- **[Verification and agent follow-up](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/REQUESTS.md)** — Requests 17–20 cover proving a batch of fixes, reproducible local builds, filtered checks and returning follow-up work to the original agent. Should `1.1.0` include them?

## Deferred

None.

## Rejected proposals

None. See [how to record a rejection](decisions-and-deferrals.md#a-standalone-rejection).
