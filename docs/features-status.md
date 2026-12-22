# Features status

**Latest release** [`1.0.0-rc.3`](https://github.com/AlonSoft-net/Dev-Workflows/releases/tag/v1.0.0-rc.3) · **On dev** [`1.0.0-rc.4`](../CHANGELOG.md#100-rc4) · [Roadmap](roadmap.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

Where Dev-Workflows stands: the decisions open, the work under way, the gaps agreed, what waits for a release, and
what's available. The [roadmap](roadmap.md) orders the work still to come.

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| Does the cleanup compare paths by each volume's case rule, and in which release? | Resolve each path to the spelling the file system lists before comparing, and compare exactly everywhere. Build it with the work registry's first step, whose keys need the same spelling, and test it on a case-sensitive Windows folder and in a macOS job, which costs nothing for a public repository | [The guards](accepted/cleanup-design.md#the-guards) on macOS's default volume, where a path spelled in another case reads as another path, and on a case-sensitive Windows folder |
| Which tracking references show that a repository inside a `.sandbox` item, such as a clone, holds nothing unsaved? | Its own, only where its fetches alone wrote them, as their reflogs record, and none where a push wrote one or a reflog can't be read. A run can't check another repository's remote without fetching into it under that repository's configuration, and counting none of them keeps every item that holds a repository. A push is the one way the repository's own work reaches a tracking reference the remote may have dropped since | [The guard for unsaved git work](accepted/cleanup-design.md#the-guards), for the repositories in clones and probes |
| Does Dev-Workflows' first removal through `Remove-Leftover` take the fresh list? | Yes. The fresh `-WhatIf` names the same 128 items as the list of December 22: 122 entries in `logs`, five other items at the `.sandbox`'s top and the gate slot's probe. It keeps the same five sensitive items and names no fault. It was taken before the review's last fixes to the cleanup, none of which changes this repository's list. Take `-WhatIf` again from a released checkout of `1.0.0-rc.4`, once that release is out, and remove from there where it names no item beyond these and no fault | [The first removal](../DECISIONS.md#100-rc4-waits-for-the-cleanups-fixes-and-its-first-removal-for-a-fresh-list) in this repository's `.sandbox` |
| Does Dev-Workflows record each `.sandbox` item's lifecycle in a work registry, and in which release? | Build it in two steps: registration records with the top's status-change time first, then holds bound to the session's process, with the commands and a rule for sessions | [The work registry design](proposals/work-registry-design.md) and [the window](accepted/cleanup-design.md#leftovers) |

## In progress

| Work | Stage | Next step or blocker | Target |
| --- | --- | --- | --- |
| [Cleanup](accepted/cleanup-design.md)'s four defects from the maintainer's review, and its independent review's findings | Verifying | The consumers' pre-tests on the candidate | `1.0.0-rc.4` |
| [A work registry](proposals/work-registry-design.md), which records each `.sandbox` item's lifecycle | Awaiting approval | The maintainer's decision on the design and its releases | Unscheduled |

## Outstanding work

| Gap | What closes it | Dependency |
| --- | --- | --- |
| Dev-Workflows' gate takes about 210 seconds under another project's run, past its two-minute aim | The gate passing within two minutes under that load | None |
| Release checkouts in the machine's Dev-Workflows home stay, one for each release installed | Cleanup removing a checkout no project pins | A record of which projects pin which release |
| A tooling folder in a worktree's `.sandbox`, replaced under its own name by another old folder between the worktree's verdict and its move, escapes the check after the move | The verdict recording the identity of each entry at the `.sandbox`'s top, as the work registry's records do | The work registry's design |
| On Linux, an item's time is its newest write time alone | The work registry, or the status-change time where the registry still reads times | The work registry's design |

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

## Available

| Released capability or area | Availability | Reference |
| --- | --- | --- |
| The rules, the skills, the tooling, the actions and the automation | `1.0.0-rc.3` | [The README](../README.md) states each, and [the changelog](../CHANGELOG.md) what each release changed |
