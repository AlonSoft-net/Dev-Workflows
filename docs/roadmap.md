# Roadmap

## Progress

**Latest release** [`1.0.0-rc.9`](../CHANGELOG.md#100-rc9) · **[On dev](#on-dev)** —

**Current focus** Trace the Linux checks' bare stack overflow to the host it crashes on.

### In progress

| # | Work | Target | Stage | Next step |
| ---: | --- | --- | --- | --- |
| 74 | [The Linux checks' PowerShell processes that crash with a stack overflow](decisions.md#the-linux-checks-stack-overflow-is-traced-to-its-host-before-the-code-changes) | — | Verifying | Read the host the Linux job names in the next run whose summary warns of a share run once more after the crash, against the AVX-512 signal stack of [dotnet/runtime#138394](https://github.com/dotnet/runtime/issues/138394), and take the rerun out once the crash's .NET fix is taken |

### Next

*None.*

### Blocked

*None.*

## Needs a decision

| Question | Recommendation | Affects |
| --- | --- | --- |
| Should a change to a shared build file reach only what its changed lines reach, as [request 41](requests.md#41-a-change-to-a-shared-build-file-reaches-what-its-changed-lines-reach) asks? Today a change to a file `everyCheck` names reaches every check. | Yes, through a design for it that you approve first, since it changes how the affected set is built: a change to the version properties alone reaches the checks that pack, one to package versions alone reaches the projects that reference each package and what depends on them, and any other change still reaches every check. | [The affected set design](proposals/affected-set-design.md) and `Get-AffectedSet` |
| Should a consumer's pre-test run its affected set of the take, rather than its whole fast gate, as [request 42](requests.md#42-a-consumers-pre-test-runs-what-its-take-of-the-candidate-reaches) asks? | Yes: `Invoke-PreTest` already runs it, and the take's affected set holds every check the candidate reaches. | [How a consumer tests a candidate](requesting.md#how-a-consumer-tests-a-candidate) |
| Should the candidate command date files a project names beside its changelog, as [request 43](requests.md#43-a-candidate-dates-every-file-that-carries-the-releases-date) asks? | No: the changelog's entry is the release's one dated record, and a file that holds its date too is a second source of it, kept in step by hand. The project's build gives the notes the date of the changelog's entry, so the candidate's one dated commit holds both. The project that asked does so from its next release, and needs no change to the command. | [The candidate command](../README.md#the-candidate-command) and `New-Candidate.ps1` |
| Which items built [the development cycle design](proposals/development-cycle-design.md)? The decisions that link it record work four releases carried, and no changelog entry links it. | Link items 19, 21, 23 and 29, whose releases carried those decisions: the automation in a repository of its own, releasing the commit the consumers tested, one cycle for every project, and the SDK taker's run for each owner. Leave items 26, 27, 31 and 45 without it, since their commits brought the design up to date with work of their own. | The Proposal cells of the changelog's Work rows 19, 21, 23, 26, 27, 29 and 45, and whether row 31's links it too |
| Does item 53, every project held to the documentation standard, build [the readable records design](proposals/readable-records-design.md)? The changelog's section for its release links the design's compatibility, and the item for its work links the documentation standard alone. | Link it, since the design's compatibility sets out how every project meets the standard in its readable form, which is the item's work. | The Proposal cell of the changelog's Work row 53 |

## On dev

| # | Change | Target | Model time |
| ---: | --- | --- | ---: |
| 75 | [A share that fails beside the .NET runtime's bare stack overflow alone runs once more](decisions.md#a-check-that-fails-beside-the-net-runtimes-bare-stack-overflow-runs-once-more) | — | 0.2 h |

## Outstanding work

| # | Work | Area | Expected outcome |
| ---: | --- | --- | --- |
| 72 | [A test of each way a project uses Dev-Workflows](decisions.md#dev-workflows-verifies-its-own-changes-and-a-candidate-is-released-on-its-own-gate) | Verification | The gate catches what a project's pre-test of a candidate would, so no release waits on another project. |
| 67 | [The fast gate beside other projects' runs](#work-67) | Verification | The fast gate meets its two-minute aim beside other projects' runs, as well as its five-minute budget. |

## Work details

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
