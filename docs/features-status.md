# Features status

**Latest release** [`1.0.0-rc.3`](https://github.com/AlonSoft-net/Dev-Workflows/releases/tag/v1.0.0-rc.3) · **On dev** [`1.0.0-rc.4`](../CHANGELOG.md#100-rc4) · [Roadmap](roadmap.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

Where Dev-Workflows stands: the decisions open, the work under way, the gaps agreed, what waits for a release, and
what's available. The [roadmap](roadmap.md) orders the work still to come.

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| Where do the trial's jobs run, so it costs nothing? | A self-hosted runner in WSL on the maintainer's machine, registered to the trial alone and running only while a series runs, with the trial's $0 budget created once the repository exists | [The trial repository's spending](accepted/trial-repository-design.md#spending) |
| How does cleanup read when a file came on Linux, where .NET reads no creation time? | Read the last change to each item's status there, which no extraction sets back, through a step the cases replace, since a case can't set it back either | [The window](accepted/cleanup-design.md#leftovers) |

In December's first 19 days the organization's private repositories used 1,720 of the 3,000 included Linux minutes,
about 90 a day, which leaves about 200 by the month's end, and the organization's Actions budget allows $30 of paid
use a month. A $0 budget scoped to the trial stops only the trial's own paid use, so minutes the trial takes from the
allowance turn the other private repositories' later runs into paid ones, at $0.006 a minute. The choices are GitHub's
runners under the spending guard, which leaves the trial about 200 minutes a month; the self-hosted runner, which uses
no included minutes; and a public trial repository, whose runs are free, which reverses
[the decision](../DECISIONS.md#the-trial-repository-is-permanent-and-never-reset) that it's private.

On Linux, an item's time is its newest write time alone, since .NET reads no creation time there. An extraction
that keeps the archive's write times, as `tar` does, can then make a folder another session is using read as untouched
for the window. On Windows and macOS the creation time is read, as
[the window](accepted/cleanup-design.md#leftovers) states.

## In progress

None.

## Outstanding work

| Gap | What closes it | Dependency |
| --- | --- | --- |
| Dev-Workflows' gate takes about 210 seconds under another project's run, past its two-minute aim | The gate passing within two minutes under that load | None |
| Release checkouts in the machine's Dev-Workflows home stay, one for each release installed | Cleanup removing a checkout no project pins | A record of which projects pin which release |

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
