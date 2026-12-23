# Roadmap

**Latest release** [`1.0.0-rc.4`](https://github.com/AlonSoft-net/Dev-Workflows/releases/tag/v1.0.0-rc.4) · **On dev** [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5) · [Changelog](../CHANGELOG.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

Dev-Workflows' latest release is [`1.0.0-rc.4`](#progress), row 31, and `1.0.0-rc.5` on `dev` closes every loose end and
makes the work as fast as it can be. In focus are
[readable records with this roadmap](#32-records-readable-at-size-with-this-roadmap) and
[the affected set](#33-the-affected-set) after them.

## Progress

Model time is the active time a model took, measured from the work's commits by `Measure-WorkTime`, a range where
it's an estimate. The releases before this table took 87.4 hours in all.

| # | Work | Release | Model time | Status |
| --- | --- | --- | --- | --- |
| 1 | [The versioning rules, and the promotion and release checks](../CHANGELOG.md#100-preview1) | `1.0.0-preview.1` | 1.0 h | ☑ Released |
| 2 | [A release's packages published in dependency order](../CHANGELOG.md#100-preview2) | `1.0.0-preview.2` | 0.3 h | ☑ Released |
| 3 | [A release tag signed with any key the maintainer's account holds](../CHANGELOG.md#100-preview3) | `1.0.0-preview.3` | 0.3 h | ☑ Released |
| 4 | [A promotion from `candidate`](../CHANGELOG.md#100-preview4) | `1.0.0-preview.4` | 0.3 h | ☑ Released |
| 5 | [The release command](../CHANGELOG.md#100-preview5) | `1.0.0-preview.5` | 0.6 h | ☑ Released |
| 6 | [Dev-Workflows: the rules, the instructions and the tooling](../CHANGELOG.md#100-preview6) | `1.0.0-preview.6` | 1.7 h | ☑ Released |
| 7 | [The CI watcher across several owners](../CHANGELOG.md#100-preview7) | `1.0.0-preview.7` | 0.5 h | ☑ Released |
| 8 | [The shared API limits](../CHANGELOG.md#100-preview8) | `1.0.0-preview.8` | 1.3 h | ☑ Released |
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
| **The previews** | | | **42.8 h** | |
| 28 | [The first release candidate](../CHANGELOG.md#100-rc1) | `1.0.0-rc.1` | 0.3 h | ☑ Released |
| 29 | [The license, the security policy and hookless release commands](../CHANGELOG.md#100-rc2) | `1.0.0-rc.2` | 3.0 h | ☑ Released |
| 30 | [Request 16, publishing destinations and PowerShell 7.6](../CHANGELOG.md#100-rc3) | `1.0.0-rc.3` | 20.6 h | ☑ Released |
| 31 | [The documentation standard, the roles and capacity, and the cleanup](../CHANGELOG.md#100-rc4) | `1.0.0-rc.4` | 20.7 h | ☑ Released |
| **The release candidates so far** | | | **44.6 h** | |
| 32 | Records readable at size, with this roadmap | `1.0.0-rc.5` | ~5–8 h | ◐ Implementing |
| 33 | The affected set | `1.0.0-rc.5` | ~5–9 h | ◐ Implementing |
| 34 | Requests 26 and 28 | `1.0.0-rc.5` | ~2–3 h | ◐ Verifying |
| 35 | The gate within two minutes | `1.0.0-rc.5` | ~2–5 h | ☐ Next |
| 36 | Request 21 | `1.0.0-rc.5` | ~2–4 h | ◐ Awaiting approval |
| 37 | Pre-tests without a session in each repository | `1.0.0-rc.5` | ~3–6 h | ◐ Awaiting approval |
| 38 | A work registry | `1.0.0-rc.5` | ~4–8 h | ◐ Implementing |
| 39 | The remaining gaps closed | `1.0.0-rc.5` | ~3–6 h | ◐ Implementing |
| 40 | Request 29 | `1.0.0-rc.5` | ~4–8 h | ◐ Awaiting approval |
| **`1.0.0-rc.5`** | | | **~30–57 h** | |
| 41 | Requests 17 to 20 | `1.1.0` | ~1–2 h | ☐ Later |
| 42 | A tip build in two jobs | `1.1.0` | ~2–4 h | ☐ Later |
| 43 | The lowest runtime a project declares, tested in CI | `1.1.0` | ~1–3 h | ☐ Later |
| 44 | The pre-test configuration built through NuGet's own implementation | `1.1.0` | ~2–4 h | ☐ Later |
| **`1.1.0`** | | | **~6–13 h** | |

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| Does a candidate's gate run only what its change reaches by the project's choice, or by default? | By the project's choice, through `actions/reach`'s `full-branches`, with Dev-Workflows taking it up in its own CI: a default would refuse the release of a project whose packing reads the reach | [Request 21's design](proposals/candidate-reach-design.md) |
| Does `1.0.0-rc.5` take request 29? | Yes, whole: its landing guidance names the affected set this release builds, and a gate whose independent checks run apart shows every defect in one run | [Request 29](../REQUESTS.md#29-each-change-and-each-batch-pass-their-computed-affected-set-before-ci) |
| Does a producer's session pre-test a consumer on the machine, in a clone, or through CI? | On the machine, in a clone, running the consumer's check map: no new infrastructure and no CI minutes, with CI considered once the machine proves the limit | [The session-free pre-test's design](proposals/session-free-pretest-design.md) |

## The work

### 32. Records readable at size, with this roadmap

This roadmap takes the place of the features status and the roadmap before it, each piece of work measured by
`Measure-WorkTime`. Each decision states its force, the decision record gains an index by area, and the documents check
fails on what's objectively wrong in either. They're being built from
[their design](accepted/readable-records-design.md), Dev-Workflows' own records first.

### 33. The affected set

The tooling computes a change's affected set, and the gate skips a check whose inputs are unchanged, answering requests
[14](../REQUESTS.md#14-a-change-set-too-wide-for-one-machine-lands-through-an-integration-branch) and
[15](../REQUESTS.md#15-the-tooling-computes-a-changes-affected-set-and-the-gate-skips-a-check-whose-inputs-are-unchanged).
It's being built from [its approved design](accepted/affected-set-design.md), and Dev-Workflows' gate takes it up
in place of `build.ps1`'s `-Since`.

### 34. Requests 26 and 28

A feature's independent stages are built side by side and verified once, and agents landing on a moving integration
branch prove their forced failures once, as requests
[26](../REQUESTS.md#26-one-feature-built-in-stages-runs-its-independent-stages-side-by-side-and-verifies-them-once) and
[28](../REQUESTS.md#28-agents-landing-on-a-moving-integration-branch-verify-their-own-work-once) ask, but for the point
[request 29](../REQUESTS.md#29-each-change-and-each-batch-pass-their-computed-affected-set-before-ci) withdrew. Agents
and the orchestrating skill say both, and their independent review is next.

### 35. The gate within two minutes

Dev-Workflows' gate passes within its two-minute aim while another project's run holds a run slot. It takes about 210
seconds under that load, as [Outstanding work](#outstanding-work) measures and
[the decision](../DECISIONS.md#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is) keeps as
the aim.

### 36. Request 21

A candidate's gate runs what its change reaches, as
[request 21](../REQUESTS.md#21-a-candidates-gate-runs-what-its-change-reaches) asks, counted from the newest commit the
workflow passed on, while its packages and its record are built on every candidate.
[Its design](proposals/candidate-reach-design.md) waits for the maintainer's approval.

### 37. Pre-tests without a session in each repository

A consumer's pre-test of a candidate runs without a session of its own, so a candidate's tests don't wait on each
repository's session, as
[the decision](../DECISIONS.md#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository)
sets out. The producer's session runs the consumer's check map in a clone of the consumer, and
[its design](proposals/session-free-pretest-design.md) waits for the maintainer's approval.

### 38. A work registry

A registry records each `.sandbox` item's lifecycle, and the cleanup compares paths in the spelling the file system
gives, closing three gaps under [Outstanding work](#outstanding-work). It's being built in two steps, registration and
then the holds and their commands, from [its approved design](proposals/work-registry-design.md), which moves to the
accepted designs as it lands.

### 39. The remaining gaps closed

Each gap under [Outstanding work](#outstanding-work) that rows 35 and 38 don't close is closed, as
[the decision](../DECISIONS.md#100-rc5-closes-every-loose-end-and-makes-the-work-as-fast-as-it-can-be) sets out: the
cleanup's sensitive names, its dates, its links, its listing's speed and the release checkouts it keeps, and the release
check's timeout, the 259-character check and the requesting skill's restore folder.

### 40. Request 29

Each change and each batch pass their computed affected set before CI, the orchestrator's on the combined result on
the machine, and CI's gates run their independent checks apart, as
[request 29](../REQUESTS.md#29-each-change-and-each-batch-pass-their-computed-affected-set-before-ci) asks. Whether
`1.0.0-rc.5` takes it waits for the maintainer's decision.

### 41. Requests 17 to 20

Answered in `1.1.0`, with the wordings [the decision](../DECISIONS.md#requests-17-to-20-are-answered-in-110) gives.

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
| Dev-Workflows' gate takes about 210 seconds under another project's run, past its two-minute aim | The gate passing within two minutes under that load | None |
| Release checkouts in the machine's Dev-Workflows home stay, one for each release installed | Cleanup removing a checkout no project pins | A record of which projects pin which release |
| A tooling folder in a worktree's `.sandbox`, replaced under its own name by another old folder between the worktree's verdict and its move, escapes the check after the move | The verdict recording the identity of each entry at the `.sandbox`'s top, as the work registry's records do | The work registry's design |
| The requesting skill's manual restore, `--packages .sandbox/packages/<version>`, nests in a snapshot worktree as request 25's restore did | The skill's restore folder outside the snapshot worktree, keeping consumers and builds apart and released after the round | None |
| A `.sandbox` item that holds a repository with a commit stays until someone removes it, a reference clone included | The work registry's design for a disposable reference clone, which shows that the clone holds no work of its own, as [the decision](../DECISIONS.md#a-repository-inside-a-sandbox-item-stays-where-it-holds-a-commit) sets out | The work registry's design |
| `Remove-Leftover` names a file sensitive by its type alone. An environment template such as `.env.example`, a public certificate and a `nuget.config` that holds no credentials are named, and a file whose name says it holds a password, a token or a key, in a type no secret has, isn't | A file named sensitive where its kind or its name says it holds a secret: a template and a public certificate aside, a `nuget.config` only with `packageSourceCredentials`, and a small file whose name says it holds a secret | None |
| A reason's date in `Remove-Leftover`'s listing is the UTC day, unlabeled, so a write within the local offset of midnight reads as the local day before or after | The date shown as the local day, or labeled UTC | None |
| `Remove-Leftover` lists a `.sandbox` of about 2,900 items in about 500 seconds, as a session starts | A listing measured faster in paired runs, or the rules letting a session list in its own window as it starts work | None |
| A link in a `.sandbox` is kept only by a `.keep` written through it, into what it links to | A link kept by a file beside it, its reason naming the link and where it leads | None |
| On Windows, every file in a pre-test's package folder or a candidate tool's folder is held to the build tools' 259 characters, the tool store's lock files aside, which leaves a consumer with a deep main working tree little room | A measurement, with long paths off, of which of the folder's files a build and the .NET host read, and the check held to those, or a shorter key | None |
| On Linux, an item's time is its newest write time alone | The work registry's first step, for an item as it arrives. An extraction into an item already registered, while nothing holds it, stays a stated limit | The work registry's first step |

The gate's parts run side by side, at most six shares of their cases at once. Three full runs took 209 to 217 seconds
while another project's run held a second run slot, against 578 to 621 seconds with the parts in turn: within the
five-minute budget [the README](../README.md#dev-workflows-releases) sets. Run side by side, the cases take about
twice as long as alone, so the gate's time is the machine's. Actions' cases end last, at about 200 seconds, and
Commands' take about 100. The upgrade command's three cases take 108 to 131 seconds each under that load, and about a
minute each alone. Each `dotnet` run in them takes one to two seconds: a restore graph for each project outside the
solution, and a restore of every target again once the command pins a package or restores against a candidate's feed,
which the command keeps. The two-minute aim stays the goal the gate's speed is improved toward, as
[the decision](../DECISIONS.md#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is) sets
out. Release checkouts stay as
[the decision](../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets out.

On Windows, a pre-test's package folder adds 35 characters to the consumer's main working tree, so a main working
tree of 47 characters restored a .NET 11 release candidate's packages with one character to spare. A tool as deep as
the one request 23 is for, which only the .NET host reads, installs only for a consumer whose root has at most 72
characters.

On Linux, .NET reads no creation time, so an extraction that keeps the archive's write times, as `tar` does, can make
a folder another session is using read as untouched for the window. On Windows and macOS the creation time is read, as
[the window](accepted/cleanup-design.md#leftovers) states. The status-change time, which no extraction sets back,
waits for the work registry's design, as
[the decision](../DECISIONS.md#100-rc4-waits-for-the-cleanups-fixes-and-its-first-removal-for-a-fresh-list) sets out.

## Proposed

None.

## Deferred

None.

## Rejected proposals

None.
