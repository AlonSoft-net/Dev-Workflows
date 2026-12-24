# Roadmap

**Latest release** [`1.0.0-rc.4`](https://github.com/AlonSoft-net/Dev-Workflows/releases/tag/v1.0.0-rc.4) · **On dev** [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5) · [Changelog](../CHANGELOG.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

Dev-Workflows' latest release is [`1.0.0-rc.4`](#progress), row 31, and `1.0.0-rc.5` on `dev` closes every loose end and
makes the work as fast as it can be. Heavy runs that wait only for room and the affected set are on `dev`, and
[the gate within two minutes](#35-the-gate-within-two-minutes) is next, since it makes the rest faster. The rest of
the release follows.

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
| 38 | A work registry | `1.0.0-rc.5` | ~1–2 h | ◐ Verifying |
| 35 | The gate within two minutes | `1.0.0-rc.5` | ~1–3 h | ◐ Implementing |
| 39 | The remaining gaps closed | `1.0.0-rc.5` | ~1–2 h | ◐ Implementing |
| **`1.0.0-rc.5`** | | | **~13–17 h** | |
| 41 | Requests 17 to 20 | `1.1.0` | ~1–2 h | ☐ Later |
| 42 | A tip build in two jobs | `1.1.0` | ~2–4 h | ☐ Later |
| 43 | The lowest runtime a project declares, tested in CI | `1.1.0` | ~1–3 h | ☐ Later |
| 44 | The pre-test configuration built through NuGet's own implementation | `1.1.0` | ~2–4 h | ☐ Later |
| **`1.1.0`** | | | **~6–13 h** | |

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| Which release answers [request 30](../REQUESTS.md#30-a-visible-run-keeps-the-windows-it-opens-within-the-screens-work-area), a visible run's windows kept within the screen, and [request 31](../REQUESTS.md#31-a-file-a-probe-puts-in-place-takes-the-current-time-so-an-incremental-build-compiles-it), a file a probe puts in place given the current time? | `1.0.0-rc.5`: each is one rule in verification and the verifying skill, and the release closes every loose end | The verification document and the verifying skill |
| Should a candidate count its reach from the integration run that passed where the landing rebased it over roadmap commits? Today it counts from an earlier pass, as [verification](verification.md#a-candidate-runs-what-its-change-reaches) states, so its gate runs more than changed | Yes, in `1.0.0-rc.5`: compare the candidate's tree with the commit that passed, found through the landing's record, rather than requiring the candidate to hold it | [Request 21's design](accepted/candidate-reach-design.md) and each candidate's run time |
| Should the work registry land though its commands take 0.2 to 0.4 seconds a call on the Windows drive read from WSL, past the tenth of a second [its design](#38-a-work-registry) allows before the maintainer sees the measurement? On NTFS and ext4 each takes under 0.1 s, and the cleanup's listing is three to four times faster on all three | Yes, in `1.0.0-rc.5`: the time is the mount's, about 80 ms of it reading a path's spelling folder by folder and the rest the registry's own reads and writes, so no small change brings it under, and a session on Windows or on ext4 takes under 0.1 s. Reading the spelling from the `.sandbox` down waits for a project that works from that drive | The work registry's design and its commands' speed |
| Should a later run keep a remnant in `.removing` that something wrote into after its move, rather than finish its removal, as [the cleanup's design](accepted/cleanup-design.md) has it? | Yes, in `1.0.0-rc.5`: the run reads the remnant's writes against its move, and keeps one written since as a fault for the maintainer | The cleanup's design and its removal of remnants |
| Which lever brings [the gate](#35-the-gate-within-two-minutes) under its five-minute budget next? It takes 360 to 420 seconds under another project's load, and most of its cases' work is the processes they start: the upgrade command's restores and MSBuild reads, git, and a PowerShell for each run of an action's script | Measure the gate on a Dev Drive, where the antivirus scans a file after it's opened: an administrator makes the volume, and it reaches each project's runs. Each lever within the decisions takes under 30 seconds off the gate: one MSBuild node for the upgrade command's restores, which changes a consumer's restores, and one PowerShell for a case's release checks. .NET's runtime settings saved nothing | The gate's budget, the machine's setup, and the upgrade command's restores |
| Should the cleanup remove a release checkout in the machine's Dev-Workflows home that no project pins? | Yes, in `1.0.0-rc.5`: the install command records each project's pin, the cleanup removes a checkout no record and not the machine rules pin, and the maintainer confirms the first `-WhatIf` listing. The machine rules grant that removal | [The cleanup's design](accepted/cleanup-design.md) and the machine rules' permissions |

## The work

### 35. The gate within two minutes

Dev-Workflows' gate passes within its two-minute aim while another project's heavy run loads the machine. It takes
360 to 420 seconds under that load, as [Outstanding work](#outstanding-work) measures and
[the decision](../DECISIONS.md#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is) keeps as
the aim.

### 38. A work registry

A registry records each `.sandbox` item's lifecycle, and the cleanup compares paths in the spelling the file system
gives, closing three gaps under [Outstanding work](#outstanding-work). It's being built in two steps, registration and
then the holds and their commands, from [its approved design](proposals/work-registry-design.md), which moves to the
accepted designs as it lands.

### 39. The remaining gaps closed

Each gap under [Outstanding work](#outstanding-work) that rows 35 and 38 don't close is closed, as
[the decision](../DECISIONS.md#100-rc5-closes-every-loose-end-and-makes-the-work-as-fast-as-it-can-be) sets out: the
cleanup's sensitive names, its dates, its links, its listing's speed and the release checkouts it keeps. The release
check's timeout, the requesting skill's restore folder and the 259-character check are closed.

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
| Dev-Workflows' gate takes 360 to 420 seconds beside other projects' runs, past its five-minute budget and its two-minute aim | The gate passing within two minutes under that load | None |
| Release checkouts in the machine's Dev-Workflows home stay, one for each release installed | Cleanup removing a checkout no project pins | A record of which projects pin which release |
| An item a run moved aside is removed by the next run as what a removal left, even where a process wrote into it after the move, as one can on Linux and macOS: where the run stopped before its check, or where it could neither move the item back, rename it nor mark it | A later run reading a remnant for a write after its move, and keeping it as a fault where it finds one | The maintainer's decision under [Needs a decision](#needs-a-decision) |
| A tooling folder in a worktree's `.sandbox`, replaced under its own name by another old folder between the worktree's verdict and its move, escapes the check after the move | The verdict recording the identity of each entry at the `.sandbox`'s top, as the work registry's records do | The work registry's design |
| A `.sandbox` item that holds a repository with a commit stays until someone removes it, a reference clone included | The work registry's design for a disposable reference clone, which shows that the clone holds no work of its own, as [the decision](../DECISIONS.md#a-repository-inside-a-sandbox-item-stays-where-it-holds-a-commit) sets out | The work registry's design |
| `Remove-Leftover` names a file sensitive by its type alone. An environment template such as `.env.example`, a public certificate and a `nuget.config` that holds no credentials are named, and a file whose name says it holds a password, a token or a key, in a type no secret has, isn't | A file named sensitive where its kind or its name says it holds a secret: a template and a public certificate aside, a `nuget.config` only with `packageSourceCredentials`, and a small file whose name says it holds a secret | None |
| A reason's date in `Remove-Leftover`'s listing is the UTC day, unlabeled, so a write within the local offset of midnight reads as the local day before or after | The date shown as the local day, or labeled UTC | None |
| `Remove-Leftover` lists a `.sandbox` of about 2,900 items in about 500 seconds, as a session starts | A listing measured faster in paired runs, or the rules letting a session list in its own window as it starts work | None |
| A link in a `.sandbox` is kept only by a `.keep` written through it, into what it links to | A link kept by a file beside it, its reason naming the link and where it leads | None |
| On Linux, an item's time is its newest write time alone | The work registry's first step, for an item as it arrives. An extraction into an item already registered, while nothing holds it, stays a stated limit | The work registry's first step |

The gate's parts run side by side, at most six shares of their cases at once, the shares starting in rounds across
the parts. Two full runs took 360 and 417 seconds beside other projects' runs, past the five-minute budget
[the README](../README.md#dev-workflows-releases) sets. The cases' own times come to about 2,000 seconds under that
load, so six at once can't take less than about 330. The longest are the case of a project that versions its packages
individually, about 200 seconds, and the upgrade command's three cases, about 130 to 170 seconds each. Each `dotnet`
run in the upgrade cases takes one to two seconds: a restore graph for each project outside the solution, and a
restore of every target again once the command pins a package or restores against a candidate's feed, which the
command keeps. The two-minute aim stays the goal the gate's speed is improved toward, as
[the decision](../DECISIONS.md#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is) sets
out. Release checkouts stay as
[the decision](../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets out.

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
