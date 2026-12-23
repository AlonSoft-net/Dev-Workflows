# Features status

**Latest release** [`1.0.0-rc.3`](https://github.com/AlonSoft-net/Dev-Workflows/releases/tag/v1.0.0-rc.3) · **On dev** [`1.0.0-rc.4`](../CHANGELOG.md#100-rc4) · [Roadmap](roadmap.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

Where Dev-Workflows stands: the decisions open, the work under way, the gaps agreed, what waits for a release, and
what's available. The [roadmap](roadmap.md) orders the work still to come.

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| When [request 26](../REQUESTS.md#26-one-feature-built-in-stages-runs-its-independent-stages-side-by-side-and-verifies-them-once) is answered: one feature built in stages, its independent stages side by side | The release after `1.0.0-rc.4`, whose scope is closed. Its design weighs two points against the rules: records written last, where a commit carries what it makes false, and one review for the combined change | [Agents](agents.md#resource-efficiency) and the orchestrating skill |

## In progress

| Work | Stage | Next step or blocker | Target |
| --- | --- | --- | --- |
| [Request 27](../REQUESTS.md#27-a-release-whose-packages-a-registry-accepted-passes-however-long-the-registry-takes-to-list-them): a release's listing at nuget.org waited for up to an hour | Verifying | Every known consumer's pre-test on the candidate, once the release starts | `1.0.0-rc.4` |
| Dev-Workflows' first removal through `Remove-Leftover`, approved as [the decision](../DECISIONS.md#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed) sets out | Implementing · Blocked | `1.0.0-rc.4`'s release, then a `-WhatIf` from its released checkout that names nothing beyond the approved list and kinds, and no fault | After `1.0.0-rc.4`'s release |
| [Cleanup](accepted/cleanup-design.md)'s defects from the maintainer's reviews, and its independent reviews' findings | Verifying | Every known consumer's pre-test on the candidate, once the release starts | `1.0.0-rc.4` |
| [A work registry](proposals/work-registry-design.md), which records each `.sandbox` item's lifecycle, and the cleanup's paths compared in the spelling the file system gives | Designing | The design's answers on identity, PID namespaces, taking a hold, a second completion and the extraction limit, before its first step is built | Two steps after `1.0.0-rc.4` |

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
| Nothing refuses a project's `release.timeoutMinutes` too short for an accepted package's hour-long listing wait | The release check refusing a value under 60 | None |
| On Windows, every file in a pre-test's package folder or a candidate tool's folder is held to the build tools' 259 characters, the tool store's lock files aside. The folder adds 35 characters to the consumer's main working tree, so a main working tree of 47 characters restored a .NET 11 release candidate's packages with one character to spare. A tool as deep as the one request 23 is for, which only the .NET host reads, installs only for a consumer whose root has at most 72 characters | A measurement, with long paths off, of which of the folder's files a build and the .NET host read, and the check held to those, or a shorter key | None |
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

On Linux, .NET reads no creation time, so an extraction that keeps the archive's write times, as `tar` does, can make
a folder another session is using read as untouched for the window. On Windows and macOS the creation time is read, as
[the window](accepted/cleanup-design.md#leftovers) states. The status-change time, which no extraction sets back,
waits for the work registry's design, as
[the decision](../DECISIONS.md#100-rc4-waits-for-the-cleanups-fixes-and-its-first-removal-for-a-fresh-list) sets out.

## Awaiting release

| Outcome | Target release | Evidence |
| --- | --- | --- |
| [The documentation standard and structure](records.md#the-documentation-standard), with its check | `1.0.0-rc.4` | [The changelog's entry](../CHANGELOG.md#100-rc4) |
| [Agent work](accepted/agent-work-design.md): the roles, the independent reviewer, Fable on the maintainer's word, context and capacity | `1.0.0-rc.4` | [The changelog's entry](../CHANGELOG.md#100-rc4) |
| [Cleanup](accepted/cleanup-design.md) of what's no longer needed, branches and worktrees included, with `Remove-Leftover` | `1.0.0-rc.4` | [The changelog's entry](../CHANGELOG.md#100-rc4) |
| [A release candidate takes compatible additions, and a break only on the maintainer's decision](versions.md#breaking-changes) | `1.0.0-rc.4` | [Request 22](../REQUESTS.md#22-a-release-candidate-takes-compatible-additions) |
| [A standing decision for the breaks before a first stable release](versions.md#a-standing-decision-before-the-first-stable-release), and [package validation from the first release candidate](packages.md#validating-from-the-first-release-candidate) | `1.0.0-rc.4` | [Request 24](../REQUESTS.md#24-a-release-candidate-before-a-projects-first-stable-release-breaks-wherever-a-better-design-calls-for-it) |
| [A .NET tool candidate installed and run as itself](requests.md#how-a-consumer-tests-a-candidate), through `Install-CandidateTool` | `1.0.0-rc.4` | [Request 23](../REQUESTS.md#23-a-consumers-test-of-a-net-tool-candidate-runs-that-candidate) |
| [A pre-test's package folder within Windows' path limit](requests.md#how-a-consumer-tests-a-candidate) in a snapshot worktree | `1.0.0-rc.4` | [Request 25](../REQUESTS.md#25-a-pre-tests-package-folder-keeps-its-paths-within-windows-limit-in-a-snapshot-worktree) |

## Available

| Released capability or area | Availability | Reference |
| --- | --- | --- |
| The rules, the skills, the tooling, the actions and the automation | `1.0.0-rc.3` | [The README](../README.md) states each, and [the changelog](../CHANGELOG.md) what each release changed |
