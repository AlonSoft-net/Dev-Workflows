# Roadmap

## Progress

**Latest release** [`1.0.0`](../CHANGELOG.md#100) · **[On dev](#on-dev)** `2.0.0-alpha.1`

**Current focus** Build the workflow engine under `2.0.0`, as each project takes `1.0.0-rc.11` or a later release: its
check map, its workflows' triggers, its landings through `Complete-Landing`, and from `1.0.0-rc.12` its name.

### In progress

| # | Work | Target | Stage | Next step |
| ---: | --- | --- | --- | --- |
| 85 | [A program that does what the scripts do, with the records kept as data and the documents rendered from them](proposals/workflow-engine-design.md) | `2.0.0` | Implementing | [The language comparison](decisions.md#montaflows-implementation-language-is-compared-with-go-and-rust-with-lua-embedded-before-any-migration) of C#, Go and Rust with Lua, from its feasibility study, and beside it [step 2](proposals/workflow-engine-implementation-plan.md#2-the-documents-check)'s `documents.check` until the gate runs it, and [step 4](proposals/workflow-engine-implementation-plan.md#4-measured-admission-and-the-machine-store)'s admission to its MVP. [The language-specific work waits](decisions.md#the-engines-language-specific-work-waits-for-the-language-decision-and-its-first-mvps-go-on) |
| 79 | [Changes verified locally through integration, and CI for the nightly run and releases](#work-79) | — | Implementing | Each project takes `1.0.0-rc.11` or a later release, as [the implementation plan's step 10](proposals/local-integration-implementation-plan.md#10-each-project-takes-the-release) sets out |
| 74 | [The Linux checks' PowerShell processes that crash with a stack overflow](decisions.md#the-linux-checks-stack-overflow-is-traced-to-its-host-before-the-code-changes) | — | Verifying | Read the host the Linux job names in the next run whose summary warns of a share run once more after the crash, against the AVX-512 signal stack of [dotnet/runtime#138394](https://github.com/dotnet/runtime/issues/138394), and take the rerun out once the crash's .NET fix is taken |

### Next

*None.*

### Blocked

| # | Work | Target | Paused at | What unblocks it |
| ---: | --- | --- | --- | --- |
| 83 | [Dev-Workflows gives its own name](decisions.md#dev-workflows-gives-its-own-name-once-no-earlier-work-watchdog-reads-its-file) | — | Next | Every project on the machine that follows a release from `1.0.0-rc.7` to `1.0.0-rc.11` takes `1.0.0-rc.12` or a later one, as the pin records in the Dev-Workflows home show |

## Needs a decision

| Question | Recommendation | Affects |
| --- | --- | --- |
| How is [the documents check's allocation budget](proposals/workflow-engine-design.md#goals) read? The check allocates 4.4 to 4.7 times its input on CI's runners, and 5.2 times on a machine with 16 processors, where the goals allow four, with git's reads counted and the history's documents not counted as input. | As the command line runs the check: a process's first run, git's reads included, and the history's documents counted as input, since the check reads them. The time budget holds that way on every runner, and the check's own text work comes down to meet the allocation. | [The plan's step 2](proposals/workflow-engine-implementation-plan.md#2-the-documents-check), increment 5 |
| Which release answers [request 45](requests.md#45-the-tooling-answers-whether-the-machine-has-room-for-a-heavy-run-now), a query for whether the machine has room for a heavy run now? | `2.0.0`, where [admission](proposals/workflow-engine-design.md#admission) admits each workflow step by its own measured demand, so a gate's independent steps start side by side wherever they fit. A `1.x` release would open a `release/1.0` line, which [the decision on `1.0.0`](decisions.md#100-carries-100-rc12s-capabilities-and-the-engine-follows-under-200) turned down as a long-term line to keep. | [Request 45](requests.md#45-the-tooling-answers-whether-the-machine-has-room-for-a-heavy-run-now) |
| Which YAML library reads and edits the configuration? [The comparison](proposals/configuration-and-workflows-design.md#what-the-comparison-shows) measured YamlDotNet, VYaml, SharpYaml and OneYaml. It waits for [the language decision](decisions.md#the-engines-language-specific-work-waits-for-the-language-decision-and-its-first-mvps-go-on), and the recommendation holds if .NET stays. | SharpYaml for both, with flow sequences taken out of the subset, so a list such as `needs` is a block sequence and SharpYaml's editable tree serves. It's the fastest, shows every construct the subset excludes on its events, and is maintained. OneYaml edits flow sequences too, but it's two months old, with two contributors. | [The plan's step 1](proposals/workflow-engine-implementation-plan.md#1-the-foundation-and-the-distribution), increment 6, and the subset in [the configuration and workflows design](proposals/configuration-and-workflows-design.md#the-yaml-it-accepts) |
| Which Linux baseline does the release support? A binary built on Ubuntu 24.04 needs glibc 2.34. It waits for [the language decision](decisions.md#the-engines-language-specific-work-waits-for-the-language-decision-and-its-first-mvps-go-on), and the recommendation holds if .NET stays. | glibc 2.34, which Ubuntu 22.04, Debian 12 and RHEL 9 carry, so the binary builds on the runner's image. An older baseline needs an older build image. | [The plan's step 1](proposals/workflow-engine-implementation-plan.md#1-the-foundation-and-the-distribution), increment 5 |
| Is SQLite linked statically into the binary? [The investigations](proposals/workflow-engine-design.md#what-the-investigations-show) linked it on every platform. It waits for [the language decision](decisions.md#the-engines-language-specific-work-waits-for-the-language-decision-and-its-first-mvps-go-on), and the recommendation holds if .NET stays. | Yes, from sqlite.org's amalgamation with e_sqlite3's compile options, pinned by its digests. The distribution is then one file on every platform, with the provider's exact options and no other toolchain, at a compile of 22 to 31 s for each platform, cached, and a list of the provider's entry points kept in step with it by a check. Turn down the third-party static packages. | [The plan's step 1](proposals/workflow-engine-implementation-plan.md#1-the-foundation-and-the-distribution), increments 4 and 5 |
| Does a platform's publish leave out the plain runtime pack? The compiler never reads it, and it's 42 MB of each platform's restore. It waits for [the language decision](decisions.md#the-engines-language-specific-work-waits-for-the-language-decision-and-its-first-mvps-go-on), and the recommendation holds if .NET stays. | Yes, through `PublishAotUsingRuntimePack`, with a gate check that each compiler response file names no plain runtime pack, so an SDK that starts reading it fails. It's documented only for iOS-like platforms, and it refuses `dotnet build -r` of the program, so only a publish builds a platform. | [The plan's step 1](proposals/workflow-engine-implementation-plan.md#1-the-foundation-and-the-distribution), increment 4 |
| How does each platform's build get its native toolchain? It waits for [the language decision](decisions.md#the-engines-language-specific-work-waits-for-the-language-decision-and-its-first-mvps-go-on), and the recommendation holds if .NET stays. | Linux: a container image pinned by digest, with packages from a dated snapshot, the one route that pins the C runtime too. Its 150 s install is the cost to reduce, such as by an image built once, which needs a registry. macOS: the image's Xcode, its version and signature checked. Windows: the MSVC toolset named, and the Windows SDK's version recorded. | [The plan's step 1](proposals/workflow-engine-implementation-plan.md#1-the-foundation-and-the-distribution), increments 4 and 5, and the Linux baseline |
| Are the binaries signed for their operating systems? Gatekeeper rejects the macOS binary's ad hoc signature, though a downloaded copy started from a terminal runs, and the Windows binary carries no Authenticode signature. | Not for an alpha: the install verifies each binary by the pin's digest and starts it through the launcher. Decide on Apple's Developer ID and an Authenticode certificate, each paid for, before a stable release. | [The plan's step 1](proposals/workflow-engine-implementation-plan.md#1-the-foundation-and-the-distribution), increment 5 |
| Which items built [the development cycle design](proposals/development-cycle-design.md)? The decisions that link it record work four releases carried, and no changelog entry links it. | Link items 19, 21, 23 and 29, whose releases carried those decisions: the automation in a repository of its own, releasing the commit the consumers tested, one cycle for every project, and the SDK taker's run for each owner. Leave items 26, 27, 31 and 45 without it, since their commits brought the design up to date with work of their own. | The Proposal cells of the changelog's Work rows 19, 21, 23, 26, 27, 29 and 45, and whether row 31's links it too |
| Does item 53, every project held to the documentation standard, build [the readable records design](proposals/readable-records-design.md)? The changelog's section for its release links the design's compatibility, and the item for its work links the documentation standard alone. | Link it, since the design's compatibility sets out how every project meets the standard in its readable form, which is the item's work. | The Proposal cell of the changelog's Work row 53 |

## On dev

*None.*

## Outstanding work

| # | Work | Area | Expected outcome |
| ---: | --- | --- | --- |
| 72 | [A test of each way a project uses Dev-Workflows](decisions.md#dev-workflows-verifies-its-own-changes-and-a-candidate-is-released-on-its-own-gate) | Verification | The gate catches what a project's pre-test of a candidate would, so no release waits on another project. |
| 67 | [The fast gate beside other projects' runs](#work-67) | Verification | The fast gate meets its two-minute aim beside other projects' runs, as well as its five-minute budget. |

## Work details

<a id="work-79"></a>

### 79. Changes verified locally through integration, and CI for the nightly run and releases

**Goal** Ordinary development is fast, continuous and proportionate to the work it does, and keeps the product's
quality and integrity, as [the decision](decisions.md#changes-are-verified-locally-through-integration-and-ci-verifies-the-nightly-run-and-each-release) sets out.

**Scope**

- The revised cycle and verification designs, with the changes they make to the tooling, the rules, the skills, the
  templates, the workflows and the adopting projects, and their implementation plan.
- A study of how agents' work is split, delegated, reviewed and handed back, and of whole features and fixes from
  their request to their release.
- The study's measurements, corrected: unique defects told apart from repeated, flaky, infrastructure and
  environmental failures, and no saving counted twice.

**Design** [The local integration design](proposals/local-integration-design.md), approved with
[its amendments](decisions.md#the-local-integration-design-and-its-plan-are-approved-with-amendments), and
[its implementation plan](proposals/local-integration-implementation-plan.md)

**Done when**

- Every step of the implementation plan has landed.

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
