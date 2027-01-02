# Changelog

[Roadmap](docs/roadmap.md) · [Decisions](docs/decisions.md)

## `2.0.0-alpha.1`

*Unreleased*

### Changed behavior

- **`2.0.0` keeps no compatibility with `1.x`.** It rebuilds Dev-Workflows' infrastructure around the
  [workflow engine](docs/proposals/workflow-engine-design.md), and every project migrates to it, keeping its history,
  as [the decision](docs/decisions.md#200-keeps-no-compatibility-with-1x-and-is-designed-as-one-whole-from-what-dev-workflows-has-learned)
  sets out. An alpha promises no migration from the alpha before it.
- **An alpha's release can attach artifacts,** such as the program's binaries for each platform, and still publishes
  nothing to a package registry, as [Stages](docs/versions.md#stages) sets out.

## `1.0.0`

*December 31, 2026*

### Changed behavior

- **`1.0.0` is Dev-Workflows' first stable release,** with `1.0.0-rc.12`'s capabilities unchanged. From it, the
  stable rules hold: a break comes only in a major version, as [Breaking changes](docs/versions.md#breaking-changes)
  sets out, and the standing decision that let release candidates take deliberate breaks ends.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 86 | The first stable release | | 0.9 h |
| | **Total** | | **0.9 h** |

## `1.0.0-rc.12`

*December 30, 2026*

### Breaking changes

- **A project's `dev-workflows.json` gives `name`, the name the project goes by,** as [A project's
  dev-workflows.json](README.md#a-projects-dev-workflowsjson) sets out, and the install command refuses to install
  `1.0.0-rc.12` or a later release in a project that gives none.
  - **Migration** — add `"name": "<the project's name>"` to the `dev-workflows.json` at the repository's root, in the
    commit that takes the release, or add the file with it.

### Added features

- **`Get-ProjectSession` lists the running sessions on the machine by the project each works in,** as
  [Messaging another project's session](docs/agents.md#messaging-another-projects-session) sets out: `-Name` gives
  the addresses of a project's sessions, `-Folder` those of the project a folder is in, named or not, and `-Address`
  the project a message came from.

### Changed behavior

- **A session messages another project's session at the address `Get-ProjectSession` gives,** run from the machine
  rules' checkout, and reads a message's sender's project through it, as
  [Messaging another project's session](docs/agents.md#messaging-another-projects-session) sets out, rather than going
  by a display name.
- **A project's sessions remove the containers, volumes and networks they created, and the images they built,** by
  name, once no work needs them, as [Leftovers](docs/agents.md#leftovers) sets out, and the machine rules let a session
  do it on its own. A resource is the project's only where its name, its labels or the project's records show it. A
  pulled image stays until the maintainer decides, and another project's resources stay with that project's
  sessions.

### Fixed issues

- **`Invoke-GitCommand` reads the repository of the folder it's given,** whatever repository `GIT_DIR`,
  `GIT_WORK_TREE` or `GIT_COMMON_DIR` names in the caller's environment, as a hook's or an alias's shell sets them,
  and so does the work watchdog, which reads each project's folder through it.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 81 | A project's sessions clean up what they created | | 1.0 h |
| 82 | Each project's sessions found by its name | [The project sessions design](docs/proposals/project-sessions-design.md) | 2.2 h |
| | **Total** | | **3.2 h** |

## `1.0.0-rc.11`

*December 30, 2026*

### Breaking changes

- **A check in the check map runs `always`, `reached` or `ci`,** as [Checks the machine can't
  run](docs/verification.md#checks-the-machine-cant-run) sets out. A check whose `runs` is `ci` is one the affected set
  leaves to CI. A map that names `integration` or a `limit` is refused, naming its migration. `Get-AffectedSet` returns
  no `Wide` or `WideBy`, and a check no `Left`.
  - **Migration** — in `.config/checks.json`, make each check whose `runs` is `integration` `ci` where the machine can't
    run it, and `always` or `reached` where it can, and remove each `limit`. Read a check the set leaves to CI from its
    `Runs`, `ci`, rather than from `Left`.
- **`Complete-Landing` replaces `Complete-IntegrationBranch`,** as [Integration](docs/verification.md#integration) and
  [Landing several agents' work](docs/agents.md#landing-several-agents-work) set out. It lands the current branch, or
  `-Branch`, on the remote's `dev` once its tip's affected set passes in the landing's snapshot, or with `-Onto` an
  agent's branch on its batch's integration branch. It rebases where its target moved, and builds each commit whose
  build inputs the rebase changed. It reads no CI run, takes no `-Workflow`, `-Release`, `-PinnedPath`, `-LinkBranch` or
  `-Exclude`, and writes no note. One landing at a time holds a snapshot, and it needs git 2.45 or later.
  - **Migration** — land a change with `Complete-Landing`, and a risky one with `Complete-Landing -Require Review` once
    `Add-ReviewRecord` records its review, rather than pushing an integration branch for a CI run. Use git 2.45 or
    later.
- **`Invoke-AffectedSet` records no pass for a check that changed the working tree while it ran,** as [The record of
  passes](docs/proposals/affected-set-design.md#the-record-of-passes) sets out: the commit checked out, the index or a
  path git doesn't ignore. It stops at that check and names what changed.
  - **Migration** — have each check write only what git ignores, such as its test results and its build output.
- **`actions/release-check` and `actions/release-packages` take no `changelog` input:** a project's changelog is the
  root's `CHANGELOG.md`, as [Where each document lives](docs/records.md#where-each-document-lives) sets out, and the
  release check, the release's notes and the candidate and release commands read it there.
  - **Migration** — leave the input out, and keep the changelog at the root's `CHANGELOG.md`.
- **`actions/schedule-plan` replaces `actions/reach`,** as [Every run that checks a commit runs every
  job](docs/verification.md#every-run-that-checks-a-commit-runs-every-job) and [The checks](README.md#the-checks) set
  out. It decides only whether a scheduled run checks its commit: a scheduled run skips a commit a run of the workflow
  settled, one that passed or failed on it on any event but a pull request, or that a scheduled run skipped, and gives
  one retry to a run that was cancelled or failed in the infrastructure. It takes the commit the run checks, and records
  the one a scheduled run checks as the artifact `schedule-plan`. A run whose artifact is gone recorded nothing, and an
  artifact the action can't read fails the run. No run filters its jobs, so a candidate's run, like every run that
  checks a commit, runs every job. The landings' notes go, and so do the module's `Read-ReachPart`, `Find-ReachBase`,
  `Find-LandingBase`, `Get-ChangedFile` and `Get-ReachedPart`. `Find-EarlierCheck` becomes `Find-SettlingRun`.
  - **Migration** — in the plan job, call `actions/schedule-plan` with the commit the run checks in place of
    `actions/reach`, keep `actions: read`, and drop the history and the git access only `actions/reach` needed. Take
    each job's condition on the reach out, and the inputs that carried it to a checks workflow, once the default
    branch's workflow no longer passes them. The first scheduled run after the take checks its commit, since no earlier
    run recorded it.
- **Every project has a check map, `.config/checks.json`, which `Complete-Landing` reads,** and no default stands in for
  a missing one, as [The affected set](docs/verification.md#the-affected-set) sets out.
  - **Migration** — write the map, keeping the project's own selection through its checks' `select` commands, projects
    and narrowing, and verify that it selects at least what that selection did.

### Added features

- **`Add-ReviewRecord` records that a change was reviewed or walked,** each path at the content a commit gives it,
  `-Commit` or the one checked out, which `Complete-Landing -Require` reads, as
  [Integration](docs/verification.md#integration) sets out.

### Changed behavior

- **A version opens in a commit of its own where the maintainer asks for it to open before the change that needs it,**
  which advances the declaration and opens the entry, as [Advancing a version](docs/versions.md#advancing-a-version)
  sets out. Ordinary development takes no approval and no commit for it beyond that.
- **A producer whose own gate holds a test of each way its consumers use it releases its candidate on that gate,**
  without its consumers' pre-tests, as [Pre-testing it](docs/development-cycle.md#5-pre-testing-it) sets out. A defect a
  consumer meets after the release becomes such a test in the fix that answers it.
- **A check that builds has its pass recorded like any other,** as [The record of
  passes](docs/proposals/affected-set-design.md#the-record-of-passes) sets out. Where no check after it runs, its pass
  skips it. Where one does, it runs, though a pass covers it or the change doesn't reach it, since only the build
  establishes the output that check reads.
- **`Start-IntegrationBranch`'s branch stays on the machine,** and lands through `Complete-Landing`, as [Landing several
  agents' work](docs/agents.md#landing-several-agents-work) sets out.
- **The candidate command commits the dated changelog entry only once its tooling's documents check passes it,** as [The
  candidate command](README.md#the-candidate-command) sets out. Where the check names a problem of the changelog, or the
  signed commit fails, it restores the file and stops, with nothing committed or pushed.
- **Every commit builds on its own, and every change lands through integration,** its tip's affected set on the machine,
  rather than each commit passing the fast gate before its push, as [The gates](docs/verification.md#the-gates) sets
  out.
- **A coherent batch of risky changes is reviewed once, beside its integration,** and earlier only where later work
  depends on a decision the review settles, as [Reviewing a change](docs/verification.md#reviewing-a-change) sets out.
- **Work is built in increments that take minutes,** a feature's MVP first and a fix's smallest coherent scope, as [Work
  in increments](docs/development-cycle.md#work-in-increments) sets out.
- **A decision's questions go to the maintainer in one ask,** each with a recommendation and marked as blocking or able
  to wait, while other approved work goes on, as [Asking](docs/reporting.md#asking) sets out.
- **One session builds a feature by default, and an agent takes a part of it only where the part repays it:** a part
  independent of the session's next step, and large enough to repay its brief, its reading and its hand-back, as [A
  feature built in stages](docs/agents.md#a-feature-built-in-stages) sets out. The session never waits idle on an agent
  while approved work remains, and a feature's parts take one batch review.

### Fixed issues

- **`Remove-Leftover`'s help states the window an item is judged by,** as [Leftovers](docs/agents.md#leftovers) does:
  from the latest of its registration, its last hold's end, its work's completion and anything written in it, an item
  the registry doesn't hold counting from the run that registers it. Answers request 44.
- **A pin record and the record of passes are replaced once another process that held them open closes them, on
  Windows:** `Set-ReleasePin`, which the project install runs, `Invoke-AffectedSet`, which `Complete-Landing` runs,
  and `Add-ReviewRecord` try a refused move again for a few seconds, as
  [the work registry](docs/proposals/work-registry-design.md#writing-the-registry) does. Where it stays refused, the
  record stays as it was, and the failure names the record, and the file written to replace it where that stays too.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 78 | Request 44: `Remove-Leftover`'s help states the window its items are judged by | | 0.5 h |
| 80 | A pin record and the record of passes are replaced once another process that held them open closes them | | 0.3 h |
| | **Total** | | **0.8 h** |

## `1.0.0-rc.10`

*December 29, 2026*

### Changed behavior

- **A check that fails beside the .NET runtime's bare stack overflow alone runs once more, and its second run
  decides,** as [The .NET runtime's bare stack overflow](docs/verification.md#the-net-runtimes-bare-stack-overflow)
  sets out: a process that prints `Stack overflow.` with no frames after it. It's the one exception to never
  retrying a check, until the crash's .NET fix is taken. Dev-Workflows' gate runs such a share once more itself, and
  writes both runs and a warning of it.
- **A consumer that tests a packed candidate runs its affected set of the take,** the checks its move to the
  candidate's versions reaches, and walks the screens the change touches, rather than its whole fast gate, as [How a
  consumer tests a candidate](docs/requesting.md#how-a-consumer-tests-a-candidate) sets out. Answers request 42.
- **A change of versions alone to `Directory.Build.props` or `Directory.Packages.props` reaches what its versions
  reach,** as [A version-only change](docs/proposals/affected-set-design.md#a-version-only-change) sets out, rather
  than every check. Any other change to either file still reaches every check. Answers request 41.
  - A product version's change reaches the checks whose `paths` name the file, beside the checks that run always.
  - A package version's change reaches those checks too, and what the lock files that name the package reach: their
    projects' checks, the checks of the projects that depend on them, and a `select` command, which is given them.
    Where a project file has no lock file, it still reaches every check.
  - A project names `Directory.Build.props` in the `paths` of each check whose result the product version can change,
    such as the one that packs. It names `Directory.Packages.props` in the `paths` of each check whose result a
    package's version can change and that no lock file reaches, such as an analyzer's check over `**/*.cs`.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 75 | A share that fails beside the .NET runtime's bare stack overflow alone runs once more | | 0.2 h |
| 76 | Request 42: a consumer's pre-test runs its affected set of the take | | 0.0 h |
| 77 | Request 41: a change of versions alone to a shared build file reaches what its versions reach | [The affected set design](docs/proposals/affected-set-design.md) | 0.4 h |
| | **Total** | | **0.6 h** |

## `1.0.0-rc.9`

*December 28, 2026*

### Changed behavior

- **A batch's affected set runs on the machine beside its integration run,** as [The integration
  run](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#the-integration-run) sets out: the orchestrator pushes the integration branch as it starts
  the combined result's affected set, and cancels the integration run as soon as the machine's run fails. `dev` moves
  only once the integration run passes, and a failure the machine's run finds holds the landing. Answers request 40.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 73 | Request 40: a batch's affected set beside its integration run | | 1.0 h |
| | **Total** | | **1.0 h** |

## `1.0.0-rc.8`

*December 27, 2026*

### Fixed issues

- **An import of the tooling returns the Dev-Workflows module alone, as `1.0.0-rc.6` did:** from `1.0.0-rc.7`,
  `Import-Module` with `-PassThru` returned a module of the script that removes an earlier import's components beside
  it, so a caller that read its commands from the result broke. The manifest now runs that script as its first nested
  module.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 71 | An import of the tooling that returns its module alone | | 0.7 h |
| | **Total** | | **0.7 h** |

## `1.0.0-rc.7`

*December 27, 2026*

### Breaking changes

- **Every project's five records take the form their templates give them, every entry included,** or the documents check
  fails, as [the record form design](docs/proposals/record-form-design.md) sets out. The five are `README.md` and
  `CHANGELOG.md` at the root, and `docs/roadmap.md`, `docs/decisions.md` and `docs/requests.md`: the decision record and
  the record of requests move into `docs`, and the check fails a `DECISIONS.md` or a `REQUESTS.md` at the root.
  Dev-Workflows' rules on requesting move to [`docs/requesting.md`](docs/requesting.md), so `docs/requests.md` holds its
  record of requests as every project's does. The form covers the README's paragraph and its First use, Example and
  Project sections, each record's navigation line, every changelog entry in categories with each change's bold lead,
  each decision's status line and fields, each request's heading, status line and fields, and the roadmap's form. Each
  problem names its record's line. `Convert-RecordForm` makes the mechanical part of the change, layout and labels
  alone, and returns what's left. A decision may give each field the project's `dev-workflows.json` declares under
  `records`. A decision whose supersession date no record gives reads `Superseded, its date not recorded, by` its
  replacement, or `Superseded in part, its date not recorded, by` each one, and one whose reason none gives reads
  `- **Why:** Not recorded.`, as [What outlives a session](docs/records.md#what-outlives-a-session) sets out.
  - **Migration** — a pre-test of the candidate runs `Convert-RecordForm` from the candidate's checkout in the
    pre-test's worktree, does its worklist there and runs the candidate's documents check, committing nothing to the
    project's line. The take's commit, `build: take Dev-Workflows 1.0.0-rc.7`, makes the conversion with the released
    command, since neither passes the documents check without the other: `Convert-RecordForm -Path . -WhatIf` lists
    each change, `Convert-RecordForm -Path .` makes them, and the session does each item of the worklist it returns
    by hand. Where no `VERSION` at the root names the release the project's documents check is given, the project
    gives that release as `-Release`, so a link at its tag takes a moved record's or proposal's new path. A project
    whose decisions give a field of their own gives `"records": { "decisionFields": [...] }` in `dev-workflows.json`
    in its working tree before it runs `Convert-RecordForm`, so the command orders that field after the template's.
    The key goes in the take's commit, since `1.0.0-rc.6` refuses `records`. A copy of the records without an origin
    names its repository with `-Repository`. `Convert-RecordForm` moves `DECISIONS.md` and
    `REQUESTS.md` to `docs/decisions.md` and `docs/requests.md` and rewrites every link to them in the repository's
    documents. A link into the repository at a release's tag other than the release being made, or at a commit,
    keeps the old path the ref holds. The worklist names each such link, and each mention of an old path outside a
    link's target, in a document or in any other text file the repository keeps, which the session points at the new
    path or keeps. A link from another repository to either record at a branch breaks with the move, and the project
    that holds it fixes the link where its documents check names it. Dev-Workflows' rules on requesting are
    `docs/requesting.md` from `1.0.0-rc.7`, so the take repoints every link to Dev-Workflows' `docs/requests.md`
    there: one without an anchor still resolves, to its record of requests, and no check names it.
- **Every proposal sits in `docs/proposals/`, and the records trace it,** as
  [Where each document lives](docs/records.md#where-each-document-lives) sets out. `docs/accepted/` and `docs/rejected/`
  leave the structure, and the documents check fails either: an approved proposal stays where it was proposed, and a
  rejected one worth keeping moves to `docs/proposals/rejected/`. An item's Work details on the roadmap link each
  proposal that sets out its work, and once the item is released, the Proposal cell of its changelog entry's Work
  table does, or reads *Unknown*, or is empty. The roadmap links every proposal outside `docs/proposals/rejected/`
  from the change that writes it. The check names as unrecorded a rejected proposal no decision links, the proposal
  of an item being implemented or verified, on dev or released, that no decision links, and a proposal outside
  `docs/proposals/rejected/` that neither the roadmap nor a Work table links, a link into a proposal's own folder
  counting for the folder. A change to an approved proposal is proposed in a document of its own, so the approved
  version stays.
  - **Migration** — in the take's commit, `Convert-RecordForm` moves each
    proposal of `docs/accepted/` to `docs/proposals/` and of `docs/rejected/` to `docs/proposals/rejected/` whole, a
    file or its own folder, with every link to them. Its worklist names each link at a tag and each mention of an old
    path, as for the records, and each link to or mention of a retired folder, such as a project rule that says where an
    approved design goes. A proposal whose new path is taken stays where it is, on the worklist: a change proposed under
    the approved document's name takes the name `<subject>-<change>-proposal.md`, and the converter runs again. The
    session links each item's proposals from the decisions that link them and the changelog items for its work, links
    each proposal no item builds from Proposed, Needs a decision or Deferred, and marks *Unknown* a Proposal cell the
    records don't settle, its question under Needs a decision for the maintainer.
- **The roadmap shows the open work by its state, and released work leaves it for the changelog,** or the documents
  check fails, as [The roadmap](docs/records.md#the-roadmap) sets out. Its seven sections are Progress, Needs a
  decision, On dev, Outstanding work, Work details, Proposed and Deferred. Progress opens with the latest release,
  what's on dev and the current focus, then the work in progress, next and blocked, each a table of its own. Each item
  has one row, in the section its state gives, and keeps its number for good. A simple item fits its row, and one that
  needs more links its Work details block, with its goal, scope, results and references. As a release is published,
  its On dev rows move to its changelog entry's new Work table, `# · Work · Proposal · Model time` with a total row,
  and a rejected proposal leaves the roadmap for the decision record. The progress table, its statuses, The work and
  Rejected proposals go, and the decision record's navigation line links the roadmap alone.
  - **Migration** — in the take's commit, `Convert-RecordForm` moves
    each progress row to the section its status gives, each released row to its release's Work table with the
    release's total row, The work to Work details and each row's proposals to its References, and removes Rejected
    proposals where each links its decision. A row of *Unknown* status goes under Blocked, paused at *Unknown.* The
    session fills each cell the form adds, such as a Next step or an Expected outcome, makes each Work details block's
    Goal, Scope and Done when from the explanation it kept, settles each *Unknown.* the records settle, groups
    deferred work that shares its reason and condition, and does the rest of the worklist by hand.
- **A decision record that keeps its old shape fails the documents check,** as
  [What outlives a session](docs/records.md#what-outlives-a-session) and [The check](docs/records.md#the-check) set out:
  decisions held as a table's rows, a `docs/decisions.md` over 50 entries or 64 KB with no index, and a table cell over
  400 characters of plain text in `docs/decisions.md` or `docs/roadmap.md`. Each was an advisory finding that failed
  nothing, so a record kept before the standard could pass unchanged.
  - **Migration** — in the commit that takes this release, or before it, restructure the record as
    [Restructuring an old record](docs/proposals/readable-records-design.md#restructuring-an-old-record) sets out: each
    table row an entry of its own, an index by area where the record is large, and each long cell's detail in the entry
    or the explanation it summarizes.
- **A project's links into Dev-Workflows, its paths into a release's checkout and its calls of Dev-Workflows'
  actions name the release it follows,** the release of the tooling that checks them, or the documents check fails, as
  the [README](README.md#the-tooling) sets out. A link or a path in an entry of `CHANGELOG.md`, `docs/decisions.md`,
  `docs/requests.md` or a root `<SUBJECT>-HISTORY.md` keeps the ref it names. Each call under `.github` pins that
  release's commit, with its tag in a comment beside it. A take that left a link, a path or a pin on an earlier release
  passed before. Answers request 38.
  - **Migration** — in the commit that takes this release, move each link into Dev-Workflows and each
    `~/.dev-workflows/<tag>/` path outside a record's entries to the release, and pin each call of its actions and
    workflows to the release's commit with `# <tag>` beside it, as
    [taking a release](docs/requesting.md#taking-a-release) sets out.
- **A tip build is packed and published in two jobs, through `actions/tip-pack` and `actions/tip-publish`, and
  `actions/tip-build` is removed,** as [Tip builds](docs/releases.md#tip-builds) sets out. The pack job runs the
  project's commands and holds no token that writes. The publish job holds the token, runs none of the project's code,
  and publishes npm packages without their lifecycle scripts.
  - **Migration** — in the commit that takes this release, replace the nightly workflow's `tip-build` step with the two
    jobs [the design's workflow](docs/proposals/two-job-tip-build-design.md#the-workflow) shows. The pack job holds
    `contents: read` and calls `actions/tip-pack` with the same `version-command` and `pack-command`. The publish job
    needs it, runs on Linux, holds `packages: write` alone, and calls `actions/tip-publish` with the pack job's
    `version` and the `nuget`, `npm` and `token` inputs the step gave `tip-build`.
- **Every project that publishes packages versions them individually, and a `dev-workflows.json` that sets
  `packageVersioning` is refused by the release check, the release command, the comparison pass and the install
  command,** as [Individual package versions](docs/versions.md#individual-package-versions) sets out. The CI watcher,
  the SDK taker, the work watchdog and the automation sync command go on reading a file that keeps it. Each release
  publishes the packages that changed and carries every other package forward, at the version of the release that last
  published it. A package whose files carry the product version is published in every release, so packages that
  promise one version between them stay at one version. Every release with packages but an alpha has a release
  manifest. The `versioning` outputs of `actions/release-check`, `actions/fill-check` and `actions/comparison-pass`,
  and the `versioning` inputs of `actions/release-packages` and `actions/publish-packages`, are removed.
  - **Migration** — in the commit that takes this release, remove `packageVersioning` from `dev-workflows.json`, and
    render the release workflow again through the install command. A project that publishes packages under one version
    takes up [Adoption](docs/proposals/package-versions-design.md#a-project-that-publishes-packages): each pack job runs
    `actions/comparison-pass` and packs through its module, the job that gathers the packages runs
    `actions/release-manifest`, package validation compares each package with its own previous version, and the README
    points a host at `Update-ProductRelease`. A package that's to keep the product version keeps it in its files, and
    the project holds those files to the version its sources declare. The project's first release with a release
    manifest publishes every package once, and its consumers then take its releases through `Update-ProductRelease`. A
    consumer's shared version property keeps working for packages that promise one version, since every release
    publishes them, and `Update-ProductRelease` replaces it for the others at the first release that carries one
    forward.

### Added features

- **`actions/download-cache` caches each download a job's checkout or the runner's image pins,** keyed by what pins it:
  NuGet's packages, npm's packages, Playwright's browsers and the system packages its `install --with-deps` downloads
  on Linux, and the .NET SDK with its workloads, as
  [Each job caches the downloads its inputs pin](docs/verification.md#each-job-caches-the-downloads-its-inputs-pin)
  sets out. Only a push or a dispatch on the default branch, or a scheduled run, saves a cache. Answers request 34.
- **The link check reads links into other repositories from their checkouts,** through `Test-DocumentLink -Checkout`
  and the documents action's `checkouts`, as the
  [documents action](README.md#the-checks) sets out: each one's ref, its path, and its anchor or
  lines. A checkout given as `<path>=<release>` holds its links to the release the project builds against. It reads
  `/raw/` links as it reads `/blob/` and `/tree/` ones, and a branch as the origin holds it. Answers request 38.
- **A NuGet package can pin another of its project's packages exactly at every stage,** declaring the pin in its own
  build, as [Packages](docs/packages.md#dependencies) sets out. From the stable release on, the release check holds
  the pin exact, and a release publishes the pinning package wherever it publishes the package it pins. Answers
  request 36.
- **A project declares the fields its own rules require of a decision** in `dev-workflows.json`, as
  `"records": { "decisionFields": ["Legal documents"] }`, and the documents check allows each after Supersedes, once,
  as [The decision record](docs/proposals/record-form-design.md#the-decision-record) sets out. Answers request 39.

- **The work watchdog finds work in flight that stopped moving,** through `Watch-Work`, which a session runs in the
  background, as [the work watchdog](README.md#the-work-watchdog) sets out: a CI job of a watched project whose step
  runs past twice its time in the latest passing run, a visible run whose log stopped growing, an agent whose
  transcript stopped growing in an unfinished turn, and a wait on a peer, which `New-PeerWait` declares and
  `Complete-PeerWait` ends, an hour without its answer. It tells the owning session once for each stall, and stops
  nothing. `Start-VisibleRun` records each run for it in the Dev-Workflows home's `watch` folder. Answers request 33.

### Changed behavior

- **`Remove-Leftover` removes a merged branch on a retention of its own,** as
  [A branch's retention](docs/proposals/cleanup-design.md#a-branchs-retention) sets out: a local branch 24 hours after
  its tip came onto the remote's `dev` and it last moved, where it waited seven days from its last move, and a remote
  branch 21 days after, where it waited seven. A branch counts as merged only where every commit on it is reachable
  from `dev`, so one whose commits reached `dev` only as equivalent patches stays until a session removes it. A tip a
  rewind took off `dev` counts from its return, and a branch with no reflog stays. The run reads a branch's
  eligibility again just before it removes it, and removes a remote branch in one atomic push that leases the
  remote's `dev` too, so a `dev` that moved keeps it.
- **The package fingerprint's algorithm is version 2,** which reads whether each dependency on the project's own
  packages is a declared pin. A project publishes every package once, in its first release taken with this release,
  as [Fingerprints](docs/proposals/package-versions-design.md#fingerprints) sets out: each for the reason `algorithm`
  where its baseline has a release manifest, or `first` where it has none.
- **A package's fingerprint reads each documentation link into the project's own repository at the release's tag as
  version-neutral,** as
  [Documentation links at the release's tag](docs/proposals/package-versions-design.md#documentation-links-at-the-releases-tag)
  sets out, so a package whose README only moves its links to the next release is carried forward. The published
  package, its digest and the documents check are unchanged.
- **A release that changes no package publishes none,** as
  [A release with nothing to publish](docs/proposals/package-versions-design.md#a-release-with-nothing-to-publish) sets
  out, where it was refused. Its release manifest carries every package forward, the release command's result says
  so, and its GitHub release's notes say it publishes no package.
- **The comparison pass checks out its builds beside the project's checkout,** in the folder that holds it, so a build
  that reads a repository checked out beside the project resolves there too, as
  [Fingerprints](docs/proposals/package-versions-design.md#fingerprints) sets out.
- **A pre-test's NuGet configuration is read and written through the NuGet of the .NET SDK the consumer's folder
  selects,** in a PowerShell of its own, as [the pre-test configuration's design](docs/proposals/pre-test-nuget-configuration-design.md)
  sets out. The file holds what the consumer's restore reads: of two sources of one name, the one at the higher
  protocol version, and a setting two files give under keys in different cases, under each key. A configuration NuGet
  refuses fails the pre-test with NuGet's message, as it fails the restore. Each value keeps the `%NAME%` references
  the consumer wrote, for the restore to expand, and the credentials an environment variable gives stay out of the
  file.
- **A session runs `Watch-Work` in the background as it starts,** and again each time it returns, and reports each
  stall it returns at once, as [Work that stopped moving](docs/reporting.md#work-that-stopped-moving) and the project
  rules set out. A delegated agent doesn't run it.
- **A release asks its known consumers what they need before its candidate,** and its candidate is released only once
  the maintainer has decided every request they filed, as
  [Asking what a release needs](docs/requesting.md#asking-what-a-release-needs) sets out.
- **A batch of fixes is proven in two builds,** as [A fix runs in minutes](docs/verification.md#a-fix-runs-in-minutes)
  sets out: one build in which every new test passes, and one of the commit before the batch, in a snapshot worktree,
  in which each fails for its finding's reason. Answers request 17.
- **A build outside CI stamps nothing that changes with each commit,** and **a filtered run builds once and starts
  its hosts from that build,** as [The inner loop](docs/verification.md#the-inner-loop) sets out. Answers requests 18
  and 19.
- **The lowest runtime a project declares is one its CI tests,** or the project raises what it declares to the lowest
  version CI tests, as [Platforms](docs/verification.md#platforms) sets out.
- **`Measure-WorkTime` counts a piece of work from where it starts, branch by branch,** as
  [Measuring model time](docs/proposals/readable-records-design.md#measuring-model-time) sets out. A branch's first
  commit counts from the commit it was made from, where that one came within the hour before, rather than as a flat
  15 minutes, and branches worked side by side count apart, so two agents' work counts each agent's time. Answers
  request 37.
- **`Test-TipPackage` names a version that isn't a tip version, `X.Y.Z-0.tip.YYYYMMDD.N`, as a problem,** as well as
  each package at another version than the one given, so a release's version given to it fails the check.
- **`Test-DocumentLink` reads the root's repository from its origin where `-Repository` isn't given,** and checks
  the root's links into its own repository against its history, as it does where `-Repository` names it. It left
  those links unchecked before.
- **Each problem the link check names in a link gives the line the link starts on,** as `README.md:12 links to …`,
  rather than the document alone.
- **A heavy run that waits for room says so again every five minutes,** with the processors' share and the memory
  available, rather than once as the wait starts, so a visible run's log grows while it waits, as
  [The machine's budget](docs/agents.md#the-machines-budget) sets out.
- **A heavy run starts with 4 GB of memory available where a quarter of the machine's memory is more,** rather than
  waiting for a quarter however much memory the machine has, as
  [The machine's budget](docs/agents.md#the-machines-budget) sets out.
- **A follow-up goes back to the agent that did the work,** and a failure outside its items goes to another agent so
  its work isn't held, as [An agent does only its part](docs/agents.md#an-agent-does-only-its-part) sets out. Answers
  request 20.

### Fixed issues

- **A project pre-tests a Dev-Workflows candidate from the candidate's checkout:** `Install-Instructions -Project`
  refused a checkout that holds no tag of its release, as a candidate's doesn't until its release. It now calls the
  release workflow's actions at the checkout's `HEAD`, the candidate's commit, and warns that a take installs from the
  release's tagged checkout, since the project's release command refuses a pin at any other commit. A checkout that
  isn't a repository of its own, or holds no commit, is refused.
- **A check map whose checks' scripts import the tooling again with `-Force` runs to its end:** `Invoke-AffectedSet`
  ended its PowerShell with a stack overflow at the second such check. Each script of the map now runs in a session
  state of its own, in strict mode, without `-WhatIf` and with the call's preferences, as it did before.
- **A forced import of the tooling in a session that imported it loads every component anew:** a component that
  imports another kept the instance the earlier import loaded, so `Invoke-AffectedSet` ran the earlier
  `Invoke-HeavyRun`, its code and its state. The manifest removes its components before it loads them again.
- **A release check whose baseline has no GitHub release passes,** where its step failed once every check had held:
  a GitHub read that the check handled left its exit code to the step.
- **The link check reads HTML links and GitHub line links:** an `a` element's `href` and an `img` element's `src`
  are checked as Markdown links are. A link's query is read apart from its path, so a relative `guide.md?plain=1`
  names `guide.md`. A line link, `#L<n>` or `#L<n>-L<m>`, into a file GitHub shows as its source, or into a file in a
  markup GitHub renders, such as Markdown, after a query that holds `plain=1`, names lines its file holds, rather than
  a heading.
- **A link's target in angle brackets is read within them, spaces and all,** inline, as
  `[the guide](<docs/my guide.md>)`, and in a reference definition. The link check read an inline one as a path that
  opens with `<`, and cut a definition at its first space. A package's fingerprint reads an inline one at the release's
  tag as version-neutral, as it reads every other link there.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 41 | Requests 17 to 20 | | 0.3 h |
| 42 | A tip build in two jobs | [Two-job tip builds](docs/proposals/two-job-tip-build-design.md) | 0.4 h |
| 43 | The lowest runtime a project declares, tested in CI | | 0.3 h |
| 44 | The pre-test configuration built through NuGet's own implementation | [The pre-test's NuGet configuration](docs/proposals/pre-test-nuget-configuration-design.md) | 0.5 h |
| 50 | Request 33's watchdog | [The work watchdog](docs/proposals/work-watchdog-design.md) | 0.9 h |
| 51 | Request 34: CI caches its pinned downloads | [The download cache](docs/proposals/download-cache-design.md) | 0.3 h |
| 52 | The gate within two minutes | [Fast and full gates](docs/proposals/fast-and-full-gates-design.md) | 3.0 h |
| 54 | Per-package versioning for every project | [Individual versions for every project](docs/proposals/individual-versions-for-every-project-design.md) and [package versions](docs/proposals/package-versions-design.md) | 2.5 h |
| 56 | Request 36: a stable package pins another exactly | [Exact dependency pins](docs/proposals/exact-dependency-pins-design.md) and [package versions](docs/proposals/package-versions-design.md) | 0.4 h |
| 57 | Each known consumer asked what it needs before a candidate | | 0.3 h |
| 58 | Request 37: work time measured from where the work starts | [Readable records](docs/proposals/readable-records-design.md) | 0.5 h |
| 59 | Request 38: every link checked through the tooling | | 0.6 h |
| 60 | A decision record's old shape fails the documents check | [Readable records](docs/proposals/readable-records-design.md) | 0.0 h |
| 61 | Workflows linted by actionlint | | 0.4 h |
| 62 | A link's problem names its line | | 0.3 h |
| 63 | Every project's records in their templates' form | [The record form](docs/proposals/record-form-design.md) | 6.0 h |
| 64 | Merged branches removed on a retention of their own | [The cleanup](docs/proposals/cleanup-design.md) | 0.2 h |
| 65 | Every proposal in `docs/proposals/`, traced from its records | [The documentation structure](docs/proposals/documentation-structure-design.md) | 1.6 h |
| 66 | The roadmap by the work's state | [The readable records design](docs/proposals/readable-records-design.md#the-roadmap) and [the record form](docs/proposals/record-form-design.md#the-roadmap-of-100-rc7) | 4.5 h |
| 68 | Each gate share on a console of its own, ended with the gate | | 0.7 h |
| 69 | A forced import that loads every component anew | | 0.6 h |
| 70 | A candidate's checkout installed in a project | | 0.5 h |
| | **Total** | | **24.8 h** |

## `1.0.0-rc.6`

*December 25, 2026*

### Fixed issues

- **The documents action loads in a GitHub run:** GitHub's runner failed a documents job of `1.0.0-rc.5` before its
  first step, since the action's description, a plain scalar, held a colon and a space, which YAML reads as the end of
  a key. `actions/documents/action.yml` gives the description as a folded block. Answers request 35.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 55 | The documents action loads in a GitHub run | | 0.3 h |
| | **Total** | | **0.3 h** |

## `1.0.0-rc.5`

*December 24, 2026*

### Breaking changes

#### The records

Taking this release, every project holds its documents and records to the documentation standard, in their readable
form, and meets it once it migrates as each change says. The changes give a project one document that tracks progress,
and a decision record whose every entry says whether it holds, as
[the readable records design](docs/proposals/readable-records-design.md#compatibility) sets out.

- **The documents check always holds a repository to the documentation standard,** as
  [The check](docs/records.md#the-check) sets out. `actions/documents`, its `Test-Document.ps1` and
  `Complete-IntegrationBranch` always run the standard's check, with no `standard` input or `-Standard` to turn it
  off. The check fails where `REQUESTS.md` is missing at the root, as it fails where `DECISIONS.md` is.
  - **Migration** — adopt the standard in the commit that takes this release, as
    [Adopting it](docs/records.md#adopting-it) sets out. Remove the action's `standard` input from the project's
    workflows, and `-Standard` from each call of `Test-Document.ps1` and `Complete-IntegrationBranch`. A documents check
    of the project's own, on the machine or in CI, runs `Test-Document.ps1` with `-Repository`, or calls
    `Test-DocumentStandard` beside `Test-DocumentLink`. A documents job checks out the repository's history,
    `fetch-depth: 0`, where the documents link into it at a tag or a commit. The check pins each document that ships,
    by its folder or its own path, through `pinned`, and names the release being made, through `release`.
- **One roadmap holds where a project stands and what comes next,** `docs/roadmap.md`, in seven sections: Progress,
  Needs a decision, The work, Outstanding work, Proposed, Deferred and Rejected proposals, as
  [The roadmap](docs/records.md#the-roadmap) sets out. It replaces the features status, `docs/features-status.md`, and
  the roadmap's Next and Later, and the check fails where the features status remains.
  [The template](docs/templates/roadmap.md) and [the example](docs/examples/roadmap.md) show it.
  - **Migration** — move each item to the roadmap, wherever the old records keep it, as
    [Moving to one roadmap](docs/proposals/readable-records-design.md#moving-to-one-roadmap) sets out, marking a state
    no record settles *Unknown*. Then remove `docs/features-status.md` and each document the roadmap replaces, and
    re-point each link to them, asking each project that links them at a branch to re-point its own.
- **The README gives four links,** Roadmap, Changelog, Decisions and Requests, where it gave five.
  - **Migration** — remove the README's Features status link.
- **Each entry of the decision record states its force** at the end of the line under its heading: *In force*,
  *Superseded by* its replacement, or *Superseded in part by* each replacement with the part it replaced. Every
  second-level heading but the Index and Decisions by area is an entry. The check fails where an entry has no line,
  states no force or more than one, or reads in force while another entry supersedes it.
  - **Migration** — end each entry's line with its force, as
    [What outlives a session](docs/records.md#what-outlives-a-session) sets out. Move an entry kept under a grouping
    heading, such as a year's, to the second level, and rename or remove any other second-level section. A record kept
    as a table moves its tables' sections below the second level, and writes each new entry as a second-level entry in
    the form. A project that keeps several decision records merges them into `DECISIONS.md`, re-pointing each link to
    them.
- **A supersession links both ways:** the superseded entry's line links its replacement, and the replacement's
  **Supersedes:** links it back, with *in part* and the part where it replaces only a part. The check fails on a pair
  that links one way, and on a **Supersedes:** that links no entry as `[<title>](#<anchor>)`.
  - **Migration** — add the
    missing half of each pair, link each entry a **Supersedes:** names in that form, and rewrite a `- **Supersedes** —`
    bullet as `- **Supersedes:**`, the form the check reads.
- **No two entries of the decision record share a heading or an identifier,** and where the record has an index, each
  entry in force appears in it once. The check fails otherwise.
  - **Migration** — retitle an entry whose heading repeats, re-pointing each link to it, and complete the index.
- **A pinned path that names no document the check reads fails,** the documents action's `pinned` input and
  `-PinnedPath` alike, where it pinned nothing and passed. A pinned path names a document, or a folder that holds one,
  and never the root.
  - **Migration** — correct or remove each pinned path the check names.
- **A pinned document's relative link fails,** but one to an anchor of its own, or one within the pinned folder that
  holds it, since the document is read where it's installed. A link into the repository is resolved without its
  query, so an image's `?raw=true` passes.
  - **Migration** — pin a folder only where it's installed whole, and any other
    document that ships, such as a package's README, by its own path. Link each pinned document into the repository
    absolutely, at the release, an image with `?raw=true`.

#### Releases

- **A project that publishes packages gives `release.timeoutMinutes` of at least 60, or leaves it out,** where it took
  any whole number from 1. A registry can take an hour to list a package it accepted, so a shorter job was cancelled
  in that wait. Its `dev-workflows.json` is refused otherwise, wherever it's read: by the install command, the release
  command, the release check and the automation. A project that gives no `packagesArtifact` keeps any value from 1.
  - **Migration** — raise `release.timeoutMinutes` to 60 or more, or remove it, before the automation is synced from this
    release.

#### The tooling

- **A heavy run waits only while the machine is short,** where it waited for one of three run slots, and took a
  fourth where the machine had room. `Invoke-HeavyRun` starts a run once the machine has room: its processors under
  three-quarters busy over a five-second reading, and at least a quarter of its memory available. A heavy run nested
  in another starts at once, in its PowerShell or in a process it starts, as
  [The machine's budget](docs/agents.md#the-machines-budget) sets out. A slot capped the runs while the machine had
  room for more, and held its place while its run sat idle.
  - `Enter-RunSlot`, `Exit-RunSlot` and `Get-RunSlot` are removed, with `Invoke-HeavyRun`'s `-Count` and `-Directory`
    and `Remove-Leftover`'s `-RunSlotDirectory`.
  - `Remove-Leftover` no longer keeps an item because a run slot is held from inside it.
  - The machine rules ask for every heavy run through `Invoke-HeavyRun`, where they asked for one of the run slots.
  - **Migration** — run the steps between an `Enter-RunSlot` and its `Exit-RunSlot` inside `Invoke-HeavyRun { … }`,
    and remove `-Count`, `-Directory` and `-RunSlotDirectory` from each call. A project whose start scripts take a slot
    around a gate or a host's start makes that change. One that calls `Invoke-HeavyRun` alone needs none.

#### CI

- **A push to `candidate` runs the jobs its change reaches,** counted from the newest commit the candidate holds that
  the workflow passed on, such as the integration run that landed it, where it reached every job. `actions/reach`'s
  `full-branches` defaults to `integration/** release/**`, without `candidate`. The jobs that pack a release's packages
  and record the gate still run on every push to `candidate`, and the full gate runs where the workflow never passed on
  a commit the candidate holds, as
  [A candidate runs what its change reaches](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#a-candidate-runs-what-its-change-reaches)
  sets out. A run whose packing reads the reach holds no packages where its change leaves the packing out, and the
  release refuses it. Answers request 21.
  - **Migration** — call `actions/reach` on a push to `candidate`, as on a schedule, and run each check job where it's
    reached. Give the jobs that pack the release's packages and record the gate a condition on the event and the branch,
    never on the reach.

### Security

- **`Remove-Leftover` names a secret by its kind, its content or its name,** and removes it first: a small data file
  whose name says it holds a password, a token or a key, and a `nuget.config` that holds `packageSourceCredentials`.
  A certificate counts only with its private key. A public key's name, such as `browser-tools-key.public.json`, and an
  environment template, such as `.env.example`, don't count, as [Sensitive data](docs/agents.md#sensitive-data) sets
  out.

### Added features

- **The work registry,** `.sandbox/.registry`, records each `.sandbox` item's registration, identity, holds and
  completions. `New-WorkItem`, `Enter-WorkItem`, `Exit-WorkItem`, `Complete-WorkItem` and `Get-WorkItem` make, hold,
  release, complete and list items, as [Work items](docs/agents.md#work-items) and
  [the work registry design](docs/proposals/work-registry-design.md) set out. `New-WorkItem -Clone` makes a reference
  clone the cleanup removes while it reaches no commit beyond the ones it was made with.
- **`Invoke-PreTest`** pre-tests a candidate from the producer's session, in a clone of a consumer whose `dev` tip
  holds a check map: it takes the candidate there the way the consumer takes releases, runs the consumer's affected
  set of that take, and returns the answer, so a candidate's round waits on no consumer's session, as
  [Pre-testing a candidate](docs/requesting.md#pre-testing-a-candidate) sets out.
- **`Measure-WorkTime`** returns the active time a revision range or a list of commits took, by their author times,
  counting the first commit and each after a gap of more than an hour as a fresh start of 15 minutes, as
  [Measuring model time](docs/proposals/readable-records-design.md#measuring-model-time) sets out. The roadmap's Model
  time column records it.
- **The documents check reports advisory findings** where a reader may struggle: a long table cell, a large document
  with few headings, a large decision record without an index, finished work in an active section, an active item
  without a link and a long explanation. A finding never fails the check, as [The check](docs/records.md#the-check)
  sets out.
- **A pinned path names a document as well as a folder,** through the documents action's `pinned` input and
  `-PinnedPath`, so a package's README at the root links at its release.
- **`Complete-IntegrationBranch` lands past the roadmap's commits:** where `dev` gained commits that change the
  roadmap alone, it rebases the integration branch onto `dev` in a worktree of its own, and lands the rebased tip on
  the run that passed once its documents pass the links' and the standard's checks there, as
  [Landing several agents' work](docs/agents.md#landing-several-agents-work) sets out. The primary session commits
  each row's start and end to `dev`'s roadmap as it happens, and agents never change the roadmap.
- **A feature built in stages** runs the stages that build on no other side by side, each agent writing its code and
  tests first, and verifies them once: the stages run together in the integration run, one independent review covers
  the combined change, and the records are written last, as
  [A feature built in stages](docs/agents.md#a-feature-built-in-stages) sets out. Answers request 26.
- **`Get-AffectedSet` and `Invoke-AffectedSet`** work out and run a change's
  [affected set](docs/verification.md#the-affected-set) from the project's check map, `.config/checks.json`: the
  checks that run always and those the change reaches. A check whose inputs match a pass recorded on the machine is
  skipped, and what a wide change can't run on the machine is left to its integration run, as
  [the affected set's design](docs/proposals/affected-set-design.md) sets out. Answers request 15.
- **`Remove-Leftover` removes the release checkouts no install pins** from the machine's Dev-Workflows home. The
  install command writes a pin record for each folder it installs instructions in, and the automation sync command
  one for the releases it reads, through `Set-ReleasePin`. A checkout no record names, untouched for the window and
  holding nothing its release doesn't, goes once the home's first listing is confirmed, as
  [Release checkouts](docs/agents.md#release-checkouts) sets out. The machine rules' standing permission covers that
  removal once the home's first listing is confirmed. An install from before this release wrote no record,
  so the first listing shows each release a project still pins as a leftover: install that project's release again
  from this release's checkout, which writes its record, before the maintainer confirms the listing. Register the
  automation sync's daily run again from this release's checkout, with `-Register`, so its record follows the releases
  it reads.
- **`Complete-IntegrationBranch` records a landing it rebased** as a git note on the landed commit, under
  `refs/notes/landings`, naming the commit the integration run passed on and that run. It pushes the note with `dev`
  in one atomic push, and refuses where the record moved meanwhile, as
  [Landing several agents' work](docs/agents.md#landing-several-agents-work) sets out.
- **A wide change lands through an integration branch:** one that reaches a check past its limit, or a check only the
  integration run can run, runs its targeted checks, its probe and the fast gate where it's made, and its integration
  run is its broad run, as
  [A wide change lands through an integration branch](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.5/docs/verification.md#a-wide-change-lands-through-an-integration-branch)
  sets out. Answers request 14.

### Changed behavior

- **`actions/reach` counts a push past a rebased landing from the commit its integration run passed on,** comparing that
  commit's tree with the checked commit's, so a candidate after the landing runs only what changed since, as
  [A candidate runs what its change reaches](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#a-candidate-runs-what-its-change-reaches)
  sets out. Its `base` output can then name a commit the checked commit doesn't hold, which the action fetches, so a
  step that reads `base` diffs against it rather than walking the history between the two. A push's reach reads
  `refs/notes/landings` from `origin`, so the checkout keeps the credentials it fetches with.
- **`Remove-Leftover` registers each item it finds,** and an item's window counts from the latest of its
  registration, its last hold's end, its completion and its newest write, and on Linux and macOS its top's status
  change. The first run registers every item, so nothing in `.sandbox` is removed for the window after it.
- **`probes` and `clones` are entry folders,** each of whose entries is an item, and a `.keep` file at an entry
  folder's top keeps the folder whole. A list approved before shows each entry in place of its folder.
- **A link is kept by a `.keep` file beside it,** named for the link, whose reason names where the link leads. A
  `.keep` inside what it links to still keeps it.
- **`Remove-Leftover` compares paths in the spelling the file system gives,** case-sensitively on Windows too, and
  gives each date in a reason as the local day.
- **The project rules ask a session to make and hold its items through the work registry's commands.**
- **Risky changes get one independent review for each batch,** on the integration branch while its run goes, where
  each risky change got its own before it landed. A risky change landed on `dev` on its own joins the next batch,
  reviewed before the candidate is cut, and a change that deletes data or touches security keeps its own review, as
  [Reviewing a change](docs/verification.md#reviewing-a-change) sets out.
- **The records are written where a reader needs them:** a decision entry records a choice that had a real
  alternative, and a roadmap row's status changes when its work starts and when it ends, as
  [What outlives a session](docs/records.md#what-outlives-a-session) and
  [How the records change together](docs/records.md#how-the-records-change-together) set out.
- **An agent landing on an integration branch proves each forced failure once,** before it lands, and runs the
  whole-tree checks that take seconds, such as a format check, before it lands, as
  [Landing several agents' work](docs/agents.md#landing-several-agents-work) sets out. A session starts agents only as
  far as the machine carries them, and an open item of a report that isn't a defect in the approved work goes to the
  maintainer's list. Answers request 28, but for the point the project that asked withdrew.
- **Each change and each batch pass their computed affected set before CI:** an agent passes its whole set before it
  lands and again wherever its rebase brought anything in, and the orchestrator passes the combined result's set on
  the machine before it pushes the integration branch once, as
  [Landing several agents' work](docs/agents.md#landing-several-agents-work) sets out. A failure that shows only in CI
  is explained, and CI's gates run their independent checks apart, as
  [The full gate in CI](docs/verification.md#the-full-gate-in-ci) sets out. Answers request 29.
- **A file a probe swaps or puts back takes the current time,** so an incremental build compiles it rather than run
  the earlier build's code, as [A failure](docs/verification.md#a-failure) sets out. Answers request 31.
- **Every CI job stops at a time limit** of at least ten minutes: about twice its longest passing run, or one limit
  its workflow's jobs share, about twice the longest one's, as
  [Each job stops at a time limit](docs/verification.md#each-job-stops-at-a-time-limit) sets out. The release
  workflow's jobs take 120 minutes where `dev-workflows.json`'s `release` leaves `timeoutMinutes` out, where they ran
  for GitHub's six hours. A project whose release job runs longer gives `timeoutMinutes`. Answers request 33 in part:
  its watchdog is planned for `1.1.0`.
- **A visible run keeps each window it opens within the screen's work area,** maximizing each Chromium window as its
  page opens, as [The browser walk](docs/verification.md#the-browser-walk) sets out. Answers request 30.
- **A consumer restores a package candidate outside its snapshot worktree,** into a package cache in the `.sandbox` of
  its main working tree, one for each worktree and each build of the candidate, removed once the round ends, as
  [How a consumer tests a candidate](docs/requesting.md#how-a-consumer-tests-a-candidate) sets out, so a snapshot
  worktree's depth stays out of the cache's paths, as it stays out of `Update-ProductRelease`'s.
- **`Install-CandidateTool` installs a tool however deep its folder,** since the .NET host and runtime read a tool's
  files past Windows' 259 characters with long paths off. A pre-test's package folder is still held to 259
  characters: past them, MSBuild fails a package's assembly, and skips a package's import without an error.

### Fixed issues

- **A pre-test's NuGet configuration keeps the candidate out of the machine's shared cache:** the configuration
  `Update-ProductRelease` and `Install-CandidateTool` write for a pre-test names the pre-test's own package folder as
  NuGet's global packages folder. A build that restores with it outside the tooling then takes that folder too, so no
  later restore of the release finds the candidate under its version. Answers request 32.
- **A remnant something wrote into after its move stays:** `Remove-Leftover` names what it moves aside for its run's
  start, and keeps a remnant of a removal that stopped partway as a fault where something wrote into it after that
  start, as it keeps one whose name gives no start. Windows shows such a write by a file's write time or a folder's
  making, and Linux and macOS by a file's last status change.
- **A worktree whose `.sandbox` changed between its verdict and its move stays:** `Remove-Leftover` reads the
  identities of its `.sandbox`'s entries and its holds again after the move, so a tooling folder replaced under its
  own name, or a hold taken on it meanwhile, keeps it.

### Performance improvements

- **The documents check reads a long document faster,** since a line without an HTML comment is no longer scanned
  for one. `Test-DocumentStandard` on Dev-Workflows' own documents took 4 to 6 seconds in three paired runs, against
  42 to 66 seconds before.
- **`Remove-Leftover` lists a `.sandbox` three to four times faster.** On a `.sandbox` of 200 items, among them a
  clone, a folder of 50,000 files and 1,000 logs, its listing took 6 to 15 seconds on NTFS against 20 to 39 before,
  and 6 to 8 on ext4 against 16 to 20.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 32 | Records readable at size, with this roadmap | [Readable records](docs/proposals/readable-records-design.md) | 3.5 h |
| 33 | The affected set | [The affected set](docs/proposals/affected-set-design.md) | 1.1 h |
| 34 | Requests 26 and 28 | | 0.6 h |
| 35 | The gate's shares balanced, and a Dev Drive measured | | 1.5 h |
| 36 | Request 21 | | 1.2 h |
| 37 | Pre-tests without a session in each repository | [Session-free pre-tests](docs/proposals/session-free-pretest-design.md) | 0.3 h |
| 38 | A work registry | [The work registry](docs/proposals/work-registry-design.md) | 2.0 h |
| 39 | The remaining gaps closed | | 2.3 h |
| 40 | Request 29 | | 0.3 h |
| 45 | Heavy runs that wait only for room | *Unknown* | 1.3 h |
| 46 | One review for each batch, and lighter records | | 1.2 h |
| 47 | Requests 30 and 31 | | 0.2 h |
| 48 | A candidate's reach after a rebased landing | [A candidate's reach](docs/proposals/candidate-reach-design.md) | 1.1 h |
| 49 | A time limit on every CI job | | 1.1 h |
| 53 | Every project held to the documentation standard | *Unknown* | 3.0 h |
| | **Total** | | **20.7 h** |

## `1.0.0-rc.4`

*December 23, 2026*

This release adds the documentation standard, the roles and the capacity agents work under, and the cleanup of what
sessions leave behind. A release candidate now takes compatible additions, and a break only on the maintainer's
decision, which before a project's first stable release can be a standing one. Three new project rules are breaking
changes. Answers requests 22 to 25 and 27.

### Breaking changes

Taking this release, a project follows three new project rules, and meets them once it migrates as each one says.
They affect every project that takes this release. They give every project one way of working with worktrees, keep a
worktree from holding a permanent branch, and keep a long-lived slot from being removed, as
[the cleanup design](docs/proposals/cleanup-design.md#compatibility) sets out.

- **A linked worktree never checks out a permanent branch,** `dev`, `candidate`, `main` or a `release/X.Y`, where a
  linked worktree could check out any branch before. It works on a branch of its own, or detached at a commit.
  - **Migration** — in each linked worktree on a permanent branch, run `git switch -c <branch>` or `git switch --detach`.
- **A long-lived worktree slot is locked,** through `git worktree lock`, with the reason it's kept. A slot needed no
  lock before, and `Remove-Leftover` removes an unlocked worktree it finds a leftover.
  - **Migration** — run `git worktree lock --reason "<what keeps it>" <path>` for each slot. A script that makes a lost
    slot again first removes its record, through `git worktree remove --force --force <path>`, since git refuses to add
    a worktree where one's record remains, and locks it again once it's added.
- **A session runs `Remove-Leftover` as it starts,** as [Leftovers](docs/agents.md#leftovers) sets out, where a
  session ran no cleanup before. It runs with `-WhatIf` until the maintainer's word on that list is in the project's
  decision record.
  - **Migration** — mark each `.sandbox` item the project keeps with a `.keep` file whose first line says what needs the
    item, and migrate the worktree slots as the two changes above say. Then run `Remove-Leftover -WhatIf`, take its list
    to the maintainer, and write the maintainer's word on it into the project's decision record.

### Added features

- **The documentation standard,** as [The documentation standard](docs/records.md#the-documentation-standard) sets
  out: where each document lives by its recorded approval, the README's five links, the features status's and the
  roadmap's sections, the changelog's categories, how the records change together, and each document's reading order.
  [The shared templates and examples](docs/templates/README.md) show each record. A project adopts it in one change,
  when it chooses, and moves its documents this way:
  1. List the documents under `docs/`, each with its type.
  2. Classify each by the decision that accepted, rejected or deferred it. A document's filename, age, place or
     whether it's built is never evidence.
  3. Take each document whose approval no decision records to the maintainer. The move waits for the decision.
  4. Move each document with `git mv`, keeping its name and its contents.
  5. Update every reference to a moved document: in documents, instructions, skills, scripts, workflows and checks.
  6. Turn on the documents action's `standard` input, and fix what it names until it passes, in the same change.

  A link into the repository at a release tag keeps working. A link to a branch from outside the repository can break.
- **`actions/documents`' `standard` input,** off by default, holds a repository's documents to the standard through
  the module's `Test-DocumentStandard`. A document in `docs/accepted/` or `docs/rejected/` that no decision links fails
  apart, as unrecorded.
- **Three roles,** the primary session, a delegated agent and the independent reviewer, each with its model and
  effort, as [The roles](docs/agents.md#the-roles) sets out. Fable runs only on the maintainer's word.
- **The independent reviewer's restrictions, the context each role receives, and the review loop,** as
  [The independent reviewer](docs/agents.md#the-independent-reviewer) and
  [The review loop](docs/verification.md#the-review-loop) set out.
- **Capacity:** a third agent where its benefit justifies it, and more agents or run slots on the maintainer's word,
  as [Capacity](docs/agents.md#capacity) sets out.
- **Two agent definitions,** `dev-workflows-delegated-agent` and `dev-workflows-independent-reviewer`, which the
  install command installs into a project's `.claude/agents/` with its skills.
- **A fourth run slot,** which a run on the default count takes once the three are held, it has waited 60 seconds and
  the machine has room, as
  [The fourth run slot](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.4/docs/agents.md#the-fourth-run-slot)
  sets out. `Get-RunSlot` lists it.
- **`Remove-Leftover`,** which finds what a project's sessions left behind and no longer need, in `.sandbox`, among the
  local and remote branches and among the worktrees, and removes it under the guards
  [Leftovers](docs/agents.md#leftovers) sets out. Sensitive leftovers go first and are named. `-WhatIf` lists each
  thing with its reason and removes nothing. It needs git 2.41 or later.
- **Package validation from the first release candidate,** which a project adopts when it chooses, as
  [Validating from the first release candidate](docs/packages.md#validating-from-the-first-release-candidate)
  sets out: each package compared with its own previous version from the first release candidate on, and an
  intentional break suppressed alone in the package project's `CompatibilitySuppressions.xml`. A pack whose baseline
  is missing fails, and validation runs again on every pack. Dev-Workflows recommends it for a project that publishes
  NuGet packages. Answers request 24.
- **`Install-CandidateTool`,** which installs a candidate's .NET tool from its feed into a folder of its own for each
  build, through `dotnet tool install --tool-path`, checks the installed package against the feed's, and returns the
  executable to run, as [How a consumer tests a candidate](docs/requesting.md#how-a-consumer-tests-a-candidate) sets
  out. A producer under [`single` versioning](docs/versions.md#individual-package-versions) gives the folder its
  `dotnet pack -o` fills, and the tool installs at the release's version. A pre-test runs the build it was given,
  even where an earlier build has the same version, and the published package runs after the round. Answers
  request 23.
- **`Invoke-NativeCommand`,** which runs a native command whatever the caller's preferences and console, and returns
  its exit code, its output and its error output. With `-ShowOutput`, it also shows each line as the command writes
  it. `Invoke-GitCommand` takes input lines and returns the same fields.
- **The cleanup's machine rules:**
  - the standing permission to remove what `Remove-Leftover` finds, once the maintainer has approved a project's first
    run, listed with `-WhatIf`;
  - the rule that a session removes a secret it writes to disk once the step that needs it ends, unless a kept item
    holds it between tasks.

### Changed behavior

- **A release candidate takes compatible additions** as well as compatible fixes, as
  [Stages](docs/versions.md#stages) sets out: a new component, a new compatible API or a new optional parameter, each
  held to the same promise from the release candidate that adds it. The stable release adds nothing beyond its release
  candidates. Answers request 22.
- **A break is deliberate,** as [Breaking changes](docs/versions.md#breaking-changes) sets out: it says what changes
  and why, names the consumers it affects, a private consumer by what it uses, gives its migration, and is verified
  against them. A release candidate takes one only on the maintainer's decision. The project rules say so, and
  Dev-Workflows' own releases follow them. Before a project's first stable release, that decision can be a standing
  one, as
  [A standing decision before the first stable release](docs/versions.md#a-standing-decision-before-the-first-stable-release)
  sets out, and a break under it needs no approval of its own. Answers request 24.
- **The project rules name roles** in place of matching effort to a task.
- **`-Count` on `Invoke-HeavyRun` and `Enter-RunSlot` is an approved total,** under which a run takes no automatic
  fourth slot.
- **The machine rules allow a third agent and a fourth run slot.** A session on an earlier release keeps its lower
  limits.
- **`Complete-IntegrationBranch` fast-forwards the local `dev` too,** in the working tree that has it checked out,
  so the rules a session loads there are `dev`'s. It leaves the local `dev` where its working tree holds changes or an
  ignored file the landing would overwrite, where a working tree is rebasing or bisecting it, or where it holds
  commits of its own, and says why.

### Fixed issues

- **The documents' link check reads a link whose label wraps across lines, and a reference link,** as
  [`Test-DocumentLink`](modules/Documents.psm1) sets out, so a broken one of either fails the check. A link in a code
  span of several backticks is text, as in a span of one.
- **The tooling's native commands read alike whatever the caller's settings.** Its git, gh, node, npm, dotnet and docker
  calls, in the modules, the commands, the gate, the watcher, the actions and the SDK taker, read the command's exit
  code whatever the session's `$ErrorActionPreference` and `$PSNativeCommandUseErrorActionPreference`. They write their
  input and read their output as UTF-8 whatever the console's code page and the session's output encoding, and restore
  both afterwards. A failure's message keeps the command's own words and gives its exit code, and a command that isn't
  installed fails, naming it. Git names a path outside ASCII as it is, so repositories, worktrees, branches and files
  named in Spanish or Hebrew read correctly.
- **`Update-ProductRelease` restores a pre-test into the `.sandbox/packages` of the consumer's main working tree,** in
  a folder for each consumer and build of the candidate, where it restored into the consumer's own
  `.sandbox/packages/<version>`. A snapshot worktree's restore stays within Windows' path limit, and on Windows a
  restore that leaves a path past 259 characters fails, naming the package, the path, its length and the limit.
  `Remove-Leftover` keeps the folder while its consumer is in a working tree and no later pre-test of that consumer
  replaced it. Answers request 25.
- **`actions/publish-packages` waits up to an hour for a registry to list a package it accepted,** after a push or a
  push answered as a duplicate, where it failed the release once the lookup's ten minutes ended. Its waits grow to
  five minutes and repeat until the hour ends. Each package it waits for has an hour of its own. Every other registry
  lookup keeps its ten minutes, and a lookup's failure names the seconds its deadline had. A project's
  `release.timeoutMinutes` gives the job at least an hour beyond its pushes, or is left out, as
  [The release workflow](README.md#the-release-workflow) sets out. Answers request 27.
- **A command run through `pwsh -File` with `-WhatIf` reads and checks as its run does,** and describes only what it
  would change, where the tooling's modules took its `-WhatIf` and only described their reads. A described
  `Install-Instructions` named an unchanged release workflow as updated, and accepted a `dev-workflows.json` that
  lists a publishing address twice.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 31 | The documentation standard, the roles and capacity, and the cleanup | [The standards proposal](docs/proposals/documentation-and-agent-work-proposal.md), [the documentation standards](docs/proposals/documentation-standards-design.md), [the documentation structure](docs/proposals/documentation-structure-design.md), [agent work](docs/proposals/agent-work-design.md) and [the cleanup](docs/proposals/cleanup-design.md) | 20.7 h |
| | **Total** | | **20.7 h** |

## `1.0.0-rc.3`

*December 20, 2026*

### Added features

- **The tooling requires PowerShell 7.6 or later,** as [The tooling](README.md#the-tooling) states: the module, the
  actions, the commands and the automation refuse an earlier PowerShell before running anything. GitHub's hosted
  runners already run 7.6. A machine or a self-hosted runner on an earlier version installs PowerShell 7.6 before it
  takes this release.
- **Answers request 16:** a project that sets `"packageVersioning": "individual"` in its
  [`dev-workflows.json`](README.md#a-projects-dev-workflowsjson) versions each package on its own, as
  [Individual package versions](README.md#individual-package-versions) sets out. Each release publishes the packages
  that changed at the product version, carries every other one forward at the version of the release that published
  it, and lists each package's version in its release manifest.
  - `actions/comparison-pass` decides each package's version in a pack job, and `actions/release-manifest` writes the
    release manifest beside the packages.
  - The release manifest records the baseline its versions were decided against. The release command,
    `actions/release-check` and `actions/release-packages` refuse a release whose baseline has changed since, until
    its packages are attached, so its candidate's full gate runs again.
  - `actions/release-check` holds the release to its release manifest. It holds each package the release carries
    forward to its copy at every destination it's published to, compared by content, and reads a private npm
    registry with its new `registry-credentials` input. It gives how the project versions its packages as its
    `versioning` output, which `actions/release-packages` takes as its `versioning` input to list the packages the
    release publishes in its notes.
  - `Update-ProductRelease` moves a consumer's references to a release's versions, `Test-PackageResolution` checks
    what a consumer's restore resolved against them, and `New-CandidateFeed` fills a candidate's feed for its
    pre-test.
  - Under a pre-release, the release pass packs a project reference as a dependency on its exact version, and leaves
    a version already in brackets as it is. A project whose own target brackets a project reference's version skips
    one already in brackets, since the release pass's target can run first in a multi-targeted project's outer build.
  - A project that leaves the setting out, or sets it to `single`, releases as before.
- **A project publishes its packages to the destinations its `dev-workflows.json` lists in `publishing`,** as
  [Publishing](docs/proposals/publishing-design.md) sets out: NuGet servers, GitHub Packages and npm registries of its own, or
  nuget.org and the npm registry where it lists none, as before.
  - The project's `.github/workflows/release.yml` is Dev-Workflows' release workflow template, rendered from the values
    `dev-workflows.json` gives in `release`, as [The release workflow](README.md#the-release-workflow) sets out. The
    install command writes it. The release command, `actions/release-check` and the fill hold it to the template of the
    release the project follows, naming the first line that differs.
  - `release.timeoutMinutes` gives each job of the release workflow the minutes it runs before GitHub cancels it.
    Without it, GitHub's own limit applies.
  - `actions/release-check` and the fill refuse a release environment with no deployment rules, such as the one
    GitHub creates when a job names an environment the repository lacks, or with a rule that admits any branch or tag
    but the default branch and `v*`. The refusal names the rules to set.
  - actionlint 1.7.12 reports the template's `queue: max` as an unexpected key, which GitHub accepts. A project that
    lints its workflows ignores that diagnostic in the release workflow alone, as
    [The release workflow](README.md#the-release-workflow) sets out.
  - `actions/publish-packages` publishes to every destination the configuration lists in one run. It refuses unless
    the configuration lists exactly the destinations the workflow names, so a configuration that's lost or broken
    never publishes to a public registry. It checks every destination and credential before it publishes anything, and
    the release's whole set, its carried-forward packages included, at every destination after.
  - It pushes a NuGet package's symbols where the destination's service index names a symbols resource. An npm version
    whose stage's dist-tag names a newer version publishes under a temporary tag of its own, which the run removes, so
    a patch of an older line leaves `latest` where it is.
  - The release workflow's fill job puts a released version's packages at a destination a later configuration adds,
    started by a `workflow_dispatch` on the default branch, through the new `actions/fill-check`. It publishes only by
    a configuration commit whose `dev-workflows.json` gives `publishing`, and holds every permission and credential a
    destination can take.
  - The release command holds the packages to a destination for each of their ecosystems, before it tags.
  - `actions/publish-packages` takes `destinations`, or `destination` in the fill, and `versioning`, in place of
    `nuget-source`, `npm-registry`, `nuget-api-key` and `nuget-symbols`. The template gives them.
  - To take this release, a project:
    1. gives its release workflow's values in `dev-workflows.json`'s `release`, and runs the install command, which
       writes `release.yml`. A step its release workflow ran beyond checking and publishing moves to a workflow of its
       own;
    2. where it publishes packages, creates the GitHub environment `release.environment` names before its first
       release, with deployment rules that admit only the default branch and release tags, `v*`, and keeps a
       registry's credentials in that environment's secret `DEV_WORKFLOWS_REGISTRY_CREDENTIALS`. A trusted-publishing
       policy that names an environment keeps that name;
    3. where it publishes to nuget.org, names the account whose trusted-publishing policy names the workflow as
       `release.nugetUser`;
    4. where it keeps an older line on the npm registry, sets its trusted publisher to allow `npm dist-tag`;
    5. where its release workflow set a job timeout, gives it as `release.timeoutMinutes`;
    6. where it lints its workflows with actionlint, ignores the diagnostic on `queue`.
- **A heavy run nested in another in the same PowerShell runs in the other's run slot,** as
  [The tooling](README.md#the-tooling) states. A script that takes its own slot, run through `Invoke-HeavyRun`, then
  holds one slot rather than two. This takes effect once the PowerShell that starts the outer run imports this
  release's module: a run nested in one an earlier release's module started still takes a slot of its own.
- **`actions/publish-packages` and `actions/release-packages` hold every file under the packages' folder to its
  digests,** by the exact name the digests list, a file in a subfolder or a hidden one included, and `publish-packages`
  publishes a hidden package as it does any other. A package the digests don't list fails the check wherever it is,
  such as one in a subfolder, which `publish-packages` published unchecked, and so does one the digests list in
  another case.
- **`actions/release-packages` checks every file a GitHub release that exists for the tag holds before it changes
  anything,** rather than removing them all. It keeps a file the release attaches, by name and digest, and refuses any
  other, or one an upload left unfinished, naming each: remove such a file from the GitHub release, and run the
  release again. It writes its part of the release's notes between `<!-- dev-workflows:notes -->` and
  `<!-- /dev-workflows:notes -->`, under either package versioning, and replaces that part alone, so notes written by
  hand beside it stay. Notes that name `dev-workflows:notes` anywhere but in one start marker followed by one end
  marker refuse the release. A release an earlier release's action left partway holds notes without the markers,
  which the next run keeps as notes written by hand.
- **`actions/release-check` and `actions/release-packages` decide alike which files a GitHub release holds.** A file an
  upload left unfinished refuses the release in both, named, until it's removed from the GitHub release, where both
  read digests left so as attached.
- **`actions/publish-packages` compares each package's copy at its destination with the release's file by its content
  before it publishes anything,** at nuget.org and the npm registry too, and skips a copy with the release's content. A
  copy with other content refuses the run before anything is published, naming each such copy and how it differs. A
  push or a publish the destination answers as a duplicate is compared once the destination lists the version, which
  can take up to the lookup's ten minutes of waits for its listing.
- **A registry lookup,** in the release command, `actions/release-check` and `actions/publish-packages`, takes ten minutes
  at most, its tries and waits together. Each try waits 30 seconds at most for an answer to start, and as long at any
  pause within it, or what's left of the ten minutes where that's less. A try still running as the ten minutes end is
  stopped there, however its answer is arriving. The lookup asks again after a network failure, a timeout, a server
  error or a rate limit, waiting longer each time, and longer still where the registry's `Retry-After` asks, but never
  past the ten minutes. Where they leave no time to wait before another try, the lookup ends rather than asking again
  without a wait, and a `Retry-After` that leaves no time for another try fails it at once. `actions/release-check` also
  asks again for a carried-forward package its registry doesn't list yet. A lookup that fails names the registry, the
  package and the version.
- **`Start-VisibleRun`'s window reads and writes UTF-8,** so a command's output keeps its characters, such as a check
  mark, in the window and in the log, whatever the console's code page.
- **`actions/tip-build`, `actions/gate-record` and `actions/release-check` run a project's `version-command` and
  `pack-command` in a PowerShell of their own,** as [The checks](README.md#the-checks) states. An `exit` in either
  command no longer ends the action as a success before its checks run, and a native command that fails last fails
  it. The commands run outside the action's strict mode, and without the variable that carries the action's token:
  `TIP_TOKEN` in `tip-build` and `GH_TOKEN` in `release-check`. A command that read that variable takes a token of
  its own instead.
- **An error that stops a statement in a `Start-VisibleRun` command,** such as a script that isn't found, stops the
  whole command and fails the run, wherever it's raised below the command, in a script the command runs too, unless
  a `try` or a `trap` in the command handles it, as [The tooling](README.md#the-tooling) states. Such a run read as
  passed where a script block held the statement, as `Invoke-HeavyRun`'s does, or where another statement followed
  it. The error fails the run whatever `$ErrorActionPreference` the command sets, and the rest of the command doesn't
  run, so a script's cleanup that must run belongs in a `finally`. A non-terminating error fails the run only where
  the command's last statement writes it, as before.
- **The log of a `Start-VisibleRun` command that an error stopped shows the error with its script stack trace,** which
  names the script and the line that raised it.

### Changed behavior

- **`Enter-RunSlot` and `Get-RunSlot` read a relative folder from PowerShell's location,** so `Enter-RunSlot` no longer
  waits forever on it, and `Get-RunSlot` no longer reads its free slots as held.
- **A registry that can't be reached fails `actions/publish-packages` and the release command with the registry's own
  error,** where they named a property the error lacks. A package file that can't be read fails them,
  `actions/tip-build` and `actions/release-check` naming the file, where the error named none.
- **A native command whose failure `$PSNativeCommandUseErrorActionPreference` makes stop a `Start-VisibleRun` command
  gives the run its own exit code,** where the run wrote 1.

### Fixed issues

- **`Test-DocumentDiagram` installs Mermaid's parser in place,** one run at a time, so the install no longer fails where a
  virus scanner or an indexer holds a file npm has just written, and two runs at once install it once.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 30 | Request 16, publishing destinations and PowerShell 7.6 | [Package versions](docs/proposals/package-versions-design.md), [publishing](docs/proposals/publishing-design.md) and [the trial repository](docs/proposals/trial-repository-design.md) | 25.2 h |
| | **Total** | | **25.2 h** |

## `1.0.0-rc.2`

*December 16, 2026*

### Security

- **[`SECURITY.md`](SECURITY.md) says how to report a vulnerability privately:** through the repository's Security tab,
  or by email to security@alonsoft.net.

### Added features

- **Dev-Workflows is licensed under the [Apache License 2.0](LICENSE),** and so is every earlier release, as
  [License](README.md#license) states. [`NOTICE`](NOTICE) names its copyright holder.
- **The [candidate command](README.md#the-candidate-command) and the [release command](README.md#the-release-command)
  run none of the git hooks the project's clone configures,** its fsmonitor hook included.
- **The [SDK taker](README.md#the-sdk-taker) takes each account's patches in a workflow run of its own,** which its daily
  run dispatches for each account the App is installed on.

### Changed behavior

- **This release's rules, skills and ruleset definitions are `1.0.0-rc.1`'s unchanged,** and its tooling changes only by
  the fixes above. A project on `1.0.0-rc.1` is covered by the license without taking this release.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 29 | The license, the security policy and hookless release commands | *Unknown* | 2.9 h |
| | **Total** | | **2.9 h** |

## `1.0.0-rc.1`

*December 15, 2026*

### Changed behavior

- **The rules are frozen.** This release candidate carries `1.0.0-preview.27`'s rules, skills and tooling unchanged, and
  from it on a release changes them only by compatible fixes until `2.0.0`, as
  [Stages](docs/versions.md#stages) sets out. A rule a project may take up waits for a minor release after `1.0.0`,
  and a change that leaves a project out of compliance for `2.0.0`.
- **Taking it from `1.0.0-preview.27` moves only the release a project names:** its `CLAUDE.md`, its
  `.claude/dev-workflows.json`, its links to these documents, its Actions pins and its tooling. From an earlier
  release, a project migrates as each entry from its pin to `1.0.0-preview.27` says.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 28 | The first release candidate | | 0.3 h |
| | **Total** | | **0.3 h** |

## `1.0.0-preview.27`

*December 15, 2026*

### Added features

- **A decision record a project kept before `1.0.0-preview.25` keeps its entries in their form and their order.** The
  entries written from then on follow the form [What outlives a session](docs/records.md#what-outlives-a-session)
  sets, in the record's order, and an entry for a decision taken before the record was kept says which of its parts
  no record shows. Where the record's layout gives an entry no heading of its own, such as a table's row, an entry
  carries the form's parts within that layout.
- **A version can be an alpha, `X.Y.Z-alpha.N`, or a beta, `X.Y.Z-beta.N`,** which come before its previews, as
  [Stages](docs/versions.md#stages) sets out. An alpha promises nothing and is released by its tag alone:
  [`actions/release-packages`](actions/release-packages/action.yml) attaches and saves no package for it, and
  [`actions/publish-packages`](actions/publish-packages/action.yml) refuses to publish one. A beta carries no
  migration notes either, and is published as a preview is, under npm's `beta` dist-tag. The candidate and release
  commands, `actions/gate-record` and the release check accept both. The automation sync command never moves the
  automation's pin to an alpha.
- **The nightly run's build is the [tip build](docs/versions.md#tip),** `X.Y.Z-0.tip.YYYYMMDD.N`, which sorts below every
  alpha, beta, preview and release candidate of its version. To migrate from the daily build:
  - call [`actions/tip-build`](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-preview.27/actions/tip-build/action.yml)
    in place of `actions/daily-build`, and read `$env:TIP_VERSION` and `$env:TIP_PACKAGES` in its pack command in place
    of `$env:DAILY_VERSION` and `$env:DAILY_PACKAGES`;
  - call `Get-TipVersion` and `Test-TipPackage` in place of `Get-DailyVersion` and `Test-DailyPackage`;
  - take a build from npm under the dist-tag `tip` in place of `daily`, which stays on the last daily build until the
    project removes it.

  A daily build already in a feed sorts above every tip build, alpha and beta of its version, so a consumer that takes
  a feed's highest pre-release takes the daily build until the project removes its daily builds from the feed.
- **A host kept running to serve,** such as a development server, holds a run slot while it starts, through
  `Enter-RunSlot` and `Exit-RunSlot`, and none while it serves, as
  [The machine's budget](docs/agents.md#the-machines-budget) sets out.
- **[`actions/gate-record`](actions/gate-record/action.yml) takes `path`,** the repository's checkout, for a job that
  checks the repository out under a path, as [The checks](README.md#the-checks) sets out.
- **[`Enter-RunSlot` and `Exit-RunSlot`](README.md#the-tooling) take one of the machine's run slots,** once one is free,
  and free it, for a heavy run that holds its slot across steps of its own, such as a container's. They count the
  machine's slots as `Invoke-HeavyRun` does, which takes its slot through them. A project whose scripts count the
  slots themselves takes the slot through them instead, so the count moves with each release it takes. The machine
  rules ask a heavy run to take one of the tooling's run slots, as `Invoke-HeavyRun` takes one.
- **`Get-RunSlot` lists a held slot whose holder file lacks a field,** or holds one it can't read, as held with no holder
  named, rather than throwing.

### Changed behavior

- **A project takes a release whole,** in the one commit that takes it: every part of it the project pins moves to it
  together, such as the Actions its workflows call, its rules and skills, the links its documents give to the
  release's documents, the tooling its scripts import or run and the commands it runs, as
  [Taking a release](docs/requesting.md#taking-a-release) sets out. A link that names its release for what that release
  did keeps that release. A migration a release's notes give a commit of its own lands before that commit, on the
  earlier release, and the rulesets move once the take lands, with each step of an earlier release's migration that
  applies rulesets, as [Adopting a release](README.md#adopting-a-release) sets out.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 27 | A release taken whole | *Unknown* | 3.8 h |
| | **Total** | | **3.8 h** |

## `1.0.0-preview.26`

*December 15, 2026*

### Added features

- **One table lists every trigger that starts CI and the gate each runs,** in
  [When CI runs each gate](docs/verification.md#when-ci-runs-each-gate), the subsection that was "CI runs on four
  occasions": the full gate on an integration branch, `candidate`, a long-term line's branch and the schedule where `dev`
  moved; what a dispatch asks for; the fast gate on an outside contributor's pull request; the release check on a
  release tag's push; and a check of its own on the schedule of a check whose input changes outside the repository.
  The rules link to it and name no count of occasions.
- **Each part of a member's documentation has its own purpose:** the summary what the member represents or does, the
  parameter documentation what an optional parameter does when given and when omitted, the return documentation what
  it returns under each condition, the remarks further behavior and mechanisms, and an inline comment a constraint the
  code can't express. A summary states a condition only where the member's purpose needs it, and never a default, as
  the `dev-workflows-documenting` skill's
  [Doc comments and comments](.claude/skills/dev-workflows-documenting/SKILL.md#doc-comments-and-comments) sets out.
- **Every commit passes the fast gate before it's pushed,** except one that lands through an integration branch. A
  previous successful run on the same commit, inputs and configuration satisfies this, and so does a broader
  verification that includes every fast-gate check. A check's pass on an earlier commit counts too, under the same
  configuration, where a map of what each check reads shows nothing changed since reaches it. On an integration
  branch, each agent's changes pass their affected set, the integration run verifies the combined result on the
  branch's tip, and `dev` moves only to the exact commit that run passed on, as
  [The gates](docs/verification.md#the-gates) sets out.
- **The documents, the project and machine rules and the skills read more easily,** with every rule kept: each section
  leads with its rule, sentences are shorter, and lists carry what were long inline enumerations. A rule has one
  home, stated in full there and in a sentence with a link elsewhere, while the instructions and skills keep a short
  statement of each rule they carry, as [The writing standard](docs/records.md#the-writing-standard) sets out. The
  README opens with a map of how the parts fit together, in [How it fits together](README.md#how-it-fits-together).
  The machine rules' list of what waits for the maintainer names landing an outside contributor's pull request, as
  [After asking the maintainer](docs/permissions.md#after-asking-the-maintainer) already did. Where a document
  contradicted the code, it now states what the code does, such as what the SDK taker requires of a project in
  [The SDK taker](README.md#the-sdk-taker).
- **Dev-Workflows has a guiding principle:** it should make managing any number of projects feel as close as possible to
  managing one, and complexity must justify its ongoing cost, wherever that cost is incurred, as
  [The guiding principle](README.md#the-guiding-principle) sets out. A design and a review weigh what a change costs
  to keep against what it saves, and prefer the simpler way to the same outcome, as
  [Reviewing a change](docs/verification.md#reviewing-a-change) sets out.
- **A candidate that changes what the machine rules say,** beyond the release their links name, is checked by every known
  consumer, each staying on the release it pins and reading the candidate's machine rules beside that release's
  project rules and skills, as
  [Pre-testing a candidate](docs/requesting.md#pre-testing-a-candidate) sets out.
- **The documents' check parses every Mermaid diagram the documents hold,** by Mermaid's own parser at the versions
  Dev-Workflows pins, and names each one that doesn't parse by its document, the line of its error and Mermaid's
  message, as `Test-DocumentDiagram` and [`actions/documents`](actions/documents/action.yml) run it. Node.js runs the
  parser, 20.19 or later in 20, 22.13 or later in 22, or 24 or later, and npm installs it into the project's
  `.sandbox/tools` only where a document holds a diagram, so a project without one needs neither. A project whose
  runner or machine lacks such a Node.js and holds a diagram installs one.
- **The documents' check reads code blocks as CommonMark does,** through Markdig, the Markdown parser PowerShell ships: a
  fence in a list or a quote, a fence indented as a list item's content, and an indented code block. A link in a code
  block isn't checked, and a diagram in a list or a quote is.
- **`dev-workflows-documenting` asks for a look at a diagram you changed,** rendered where it's read, at that width, in
  a light and a dark theme.
- **A check a session repeats by hand,** whose answer is the same for every reader, is proposed as a tool: in the
  project's own scripts, or in the shared tooling through a request where every project would run it, as
  [A check made by hand becomes a tool](docs/verification.md#a-check-made-by-hand-becomes-a-tool) sets out.
- **[`Start-VisibleRun`](README.md#the-tooling) names the project in each window it opens,** so a machine that several
  projects share shows whose run each window is. The title reads `<project>: <title>`, and the window's opening line
  adds the time the run started, with its offset from UTC, and its directory. The project is the folder of the
  repository's main working tree. The log opens with that line too, and its closing line reads
  `== <project>: <title>: passed after …`, so a caller that reads the closing line matches the project's name in it. A
  caller that names its project in `-Title` drops it there, or the name shows twice.
- **The limit of two agents is a session's own:** a session runs at most two agents of its own at once, and the agents of
  every session share the machine's run slots, as [Resource efficiency](docs/agents.md#resource-efficiency) sets out.
  The machine rules state both.

### Changed behavior

- **A decision that changes is superseded,** never rewritten: its entry stays, marked superseded and linked to the entry
  that replaces it, which says why the earlier decision no longer holds. The maintainer's review of an entry is
  recorded on it, beside who took the decision, never in its place, with any condition or correction the review adds,
  and a reason proposed after the decision is marked so until the maintainer confirms it, as
  [What outlives a session](docs/records.md#what-outlives-a-session) sets out.
- **A session carries out its own recommendations only within the approved scope of its work and its permissions.** One
  that adds scope, changes an approved design, reverses a recorded decision or needs a permission it lacks goes to
  the maintainer, with its reasoning and the solution it proposes, as [Asking](docs/reporting.md#asking) sets out.
- **A release starts only on the maintainer's word that names it:** approving the work a release carries approves the work
  alone, as [After asking the maintainer](docs/permissions.md#after-asking-the-maintainer) sets out. A release is
  ready once its planned work has landed, and once started it goes through its checks, its consumers' pre-tests and
  its publication without further approval, unless a decision or an exception needs the maintainer, as
  [When a release is cut](docs/releases.md#when-a-release-is-cut) sets out.
- **Only the SDK taker's automated patch,** a newer patch of the pinned feature band and the lock files its restore moved,
  lands without a review. Any other change, automated or not, is reviewed by its risk, as
  [Reviewing a change](docs/verification.md#reviewing-a-change) sets out.
- **`Get-RunSlot` gives a holder's start as a `DateTimeOffset` in the machine's time,** as a visible run's opening line
  gives it, where it gave a `DateTime` in UTC.
- **The machine has three run slots,** where it had two: `Invoke-HeavyRun` and `Get-RunSlot` count three, as
  [The machine's budget](docs/agents.md#the-machines-budget) sets out. A session on an earlier release counts two, so
  it takes only the first two slots until its project takes this release, as the machine rules say for a session
  whose own rules or skills name two.

### Fixed issues

- **[The development cycle](docs/development-cycle.md) is drawn in two halves that meet at `dev`,** at a size GitHub shows
  without zooming: its phases name the sections that set out their steps, each actor has a color, the main path is
  drawn thick, and a candidate that fails its gate or its pre-test goes back through a fix on `dev` to a new candidate,
  verified again.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 26 | When CI runs each gate, and the fast gate on every commit | *Unknown* | 8.3 h |
| | **Total** | | **8.3 h** |

## `1.0.0-preview.25`

*December 13, 2026*

### Added features

- **Every decision a later session must keep,** the maintainer's or a session's own, is written into the project's
  decision record in the session where it's taken, with who decided it, why, and what was turned down. A session
  reads the decisions recorded for an area before it changes the area, and the task's report names each decision it
  recorded, for the maintainer to review, as [What outlives a session](docs/records.md#what-outlives-a-session) sets
  out. A project that takes this release creates its decision record, states where it keeps it beside its other
  records, and writes into it the decisions in force that a later session must keep.
- **A change that adds an area, which is a part of a project with concepts of its own, or changes how an area is built**
  starts from a design the maintainer has approved. The design is written into its design document before the first
  change that builds it, and the approval goes into the decision record, as
  [The documents](docs/records.md#the-documents) sets out.
- **A change is reviewed before it lands,** once its checks pass, as
  [Reviewing a change](docs/verification.md#reviewing-a-change) sets out, and `dev-workflows-verifying` says how:
  - the session reviews its own diff before each commit, which the machine rules now ask too;
  - a risky change also gets an independent reviewer, who sees the diff, the task, the rules, the documents it
    touches and the recorded decisions, and never the session's reasoning;
  - several agents' work is reviewed before it reaches the integration branch, an outside contributor's pull request
    gets the independent review and lands only on the maintainer's word, and the SDK taker's patch lands on its
    integration run alone;
  - the task's report says who reviewed the change, what they found, and what was done about each finding.
- **[The development cycle](docs/development-cycle.md) shows the design the maintainer approves,** the decisions the work
  raises, the review before a change lands, and the maintainer's reading of what a release carries before it's cut.
- **A session carries out its own recommendations rather than leaving them open,** and builds a follow-up that something
  else triggers so that it carries itself out, as [Asking](docs/reporting.md#asking) sets out.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 25 | The decision record | | 0.8 h |
| | **Total** | | **0.8 h** |

## `1.0.0-preview.24`

*December 13, 2026*

### Added features

- **[The development cycle](docs/development-cycle.md) shows where the maintainer reviews the work:** each task before it
  starts, the browser walk, each task's report, a pre-test that needs a decision, and each deployment past the
  stand-in.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 24 | The maintainer's reviews in the cycle | | 0.3 h |
| | **Total** | | **0.3 h** |

## `1.0.0-preview.23`

*December 12, 2026*

### Added features

- **[The development cycle](docs/development-cycle.md) shows the whole cycle in one place:** each step from a change to a
  consumer taking its release, who acts at it, and the document that sets its rule.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 23 | The development cycle | *Unknown* | 1.1 h |
| | **Total** | | **1.1 h** |

## `1.0.0-preview.22`

*December 10, 2026*

### Added features

- **Answers request 13:** [the rulesets command](README.md#the-rulesets-command) reads a boolean rule parameter GitHub
  leaves out as false, GitHub's default, so a ruleset its `-Apply` made holds. It read the parameter as unset until
  now, and GitHub stores the Promotion ruleset's update rule without `update_allows_fetch_and_merge`, so Promotion
  differed from its definition after every `-Apply`: a run without `-Apply` failed, and
  [the automation sync command](README.md#set-up-automation) wrote the ruleset again on every run.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 22 | Request 13: a ruleset's boolean parameters | | 1.8 h |
| | **Total** | | **1.8 h** |

## `1.0.0-preview.21`

*December 10, 2026*

### Added features

- **A project releases the commit its known consumers tested,** with no promotion pull request, as
  [Releasing a candidate](docs/releases.md#releasing-a-candidate) sets out. `dev` keeps moving while a candidate is
  tested, since the release takes that commit and nothing later, so
  [Stabilizing a candidate](docs/branches.md#stabilizing-a-candidate) no longer pauses it. A project takes this release
  with no candidate in flight, since a candidate cut before it keeps no gate record for this release's release command
  to read, and releases one in flight with its earlier release's commands first. It moves as it takes this release:
  1. Its full-gate workflow runs [`actions/gate-record`](README.md#the-checks) on a push to `candidate` and to each
     long-term line's branch, once the packages are built, so the run records the commit it checked, the version that
     commit declares and each package's file name and digest. Its `packages` input names the folder the run uploads
     as its packages artifact, holding those files alone, since the release command holds the record to that artifact
     file by file.
  2. It applies this release's rulesets with the [rulesets command](README.md#the-rulesets-command): Promotion lets the
     admins alone update `main`, in place of the promotion check it required.
  3. It removes `promotion.yml`, drops `promotionCheck` from its
     [`dev-workflows.json`](README.md#a-projects-dev-workflowsjson), and drops `pull-requests: read` from its release
     workflow.
- **The [candidate command](README.md#the-candidate-command) stops once `candidate` has moved,** and opens no pull
  request. Given a candidate `main` hasn't taken and a `dev` that moved past it, it lists what landed on `dev` since
  and moves nothing, and `-Replace` with `dev`'s tip replaces the candidate. It no longer takes
  `-PromotionWorkflow`, nor runs a promotion check again.
- **The [release command](README.md#the-release-command) takes `-Commit`,** the commit the known consumers tested, and
  refuses once `candidate` has moved off it. It holds the release to the gate's record, which names that commit, the
  version and each package the run holds by its digest, and no longer takes `-PromotionWorkflow`.
- **The [release check](docs/releases.md#the-release-check) holds a tag to the full gate's record of its commit and
  version,** in place of a merged promotion pull request. `actions/promotion-check` is removed.
- **The candidate command, the automation sync command, the release check and the tooling's changelog, workflow and
  digest readers read a path given relative to PowerShell's location from there.** .NET read it from the process's own
  directory until now, which `Set-Location` doesn't move, so a relative path could name another file or none.

### Changed behavior

- **The rulesets command takes `-PromotionCheck`,** and a project's `dev-workflows.json` names `promotionCheck`, only
  for an earlier release's definitions, whose Promotion ruleset requires that check.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 21 | Releasing the commit the consumers tested | *Unknown* | 1.1 h |
| | **Total** | | **1.1 h** |

## `1.0.0-preview.20`

*December 10, 2026*

### Added features

- **The [candidate command](README.md#the-candidate-command),** run again once the full gate has passed on a candidate
  that moved under an open promotion, runs the promotion check again where it failed before that gate passed. The
  check runs as `candidate` moves, so it failed there until now, and waited for someone to run it again by hand. It
  names a check that failed after the gate passed, and takes the promotion workflow's file name as
  `-PromotionWorkflow`, `promotion.yml` where none is given.

### Changed behavior

- **Answers request 12:** [`actions/documents`](README.md#the-checks) and `Test-DocumentLink` read, where the root is in a
  git working tree, only the documents git doesn't ignore: each one it tracks, and each untracked one it doesn't
  ignore. They read every document the file system held under the root until now, so a folder git ignores, such as an
  agent's worktree under `.claude/worktrees/`, was read too, and a stale copy's broken link failed the check. A project
  that named such a folder in `-Exclude` for this alone can remove it. A root its repository ignores, such as a copy
  under an ignored folder, is read as a folder of its own, and a root that holds no Markdown document fails the check.

### Fixed issues

- **A project others take is released as soon as the work planned for the release has landed,** with every fix known by
  then, as [When a release is cut](docs/releases.md#when-a-release-is-cut) sets out, rather than at most once a week.
  Whatever a consumer's pre-test finds goes into the same release, whether the candidate caused it or not.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 20 | Request 12: the documents git tracks | | 1.2 h |
| | **Total** | | **1.2 h** |

## `1.0.0-preview.19`

*December 10, 2026*

### Added features

- **The [install command](README.md#installing-them) writes `dev-workflows.json` with LF line endings on every
  platform,** as it's stored. On Windows it wrote the file's lines with CRLF until now, and Git warned as it staged
  the file.
- **The [CI watcher](README.md#the-ci-watcher) and the [SDK taker](README.md#the-sdk-taker) run in the maintainer's
  private automation repository,** through one GitHub App installed on all of each account's repositories, and a project
  takes each in its [`dev-workflows.json`](README.md#a-projects-dev-workflowsjson) at its repository's root. A project that takes SDK
  patches replaces `.github/sdk-taker.json` on `dev` with `{ "sdkTaker": {} }` in `dev-workflows.json`, and a watched
  project adds `watcher`, with the scheduled workflows and the minutes budget the watch list held until now.
- **The [automation sync command](README.md#set-up-automation) keeps the default branch and the rulesets of each project
  whose file names its checks,** and the automation repository's workflows and settings, in step with the projects' files,
  and names each project an installation on selected repositories misses. It signs in to the App as the maintainer
  through GitHub's device flow, runs daily once registered, and moves the automation's pin to each newer release that
  holds it, or to a commit it's given, so a fix to the automation goes live with its release, or before it. It holds
  each project to the rulesets of the Dev-Workflows release the project's `.claude/dev-workflows.json` records.
- **Dev-Workflows writes its name with its hyphen everywhere,** as its repository does, and a project writes it the same way
  in its own documents. The automation sync command registers its daily run as the task `Dev-Workflows automation`, so a
  machine that registered `Dev Workflows automation` unregisters that task and runs the command with `-Register` again.
- **The CI watcher reads a window of 72 hours every six hours,** and reports each incident once, keyed as its section sets
  out, finding earlier reports in open and closed issues alike through GitHub's issue search. It names a nightly run's
  failed jobs, so a project can remove `actions/nightly-issues` from its workflow, as
  [the nightly run](docs/verification.md#the-nightly-run) sets out. A schedule that hasn't reached the default branch
  yet is reported as never run, until the release that carries it.
- **`Test-CIWatcher` checks the watcher as a session starts,** and the [project rules](instructions/project.md) call it. It
  reports a watcher whose latest success is more than a day old, and, where the machine runs the automation sync
  command, a last run of it that failed or is more than two days old, as a failed run is reported.
- **A project's scripts import the tooling of the release its `.claude/dev-workflows.json` records,** never the checkout
  the machine rules name, as [The tooling](README.md#the-tooling) says.
- **A nightly run takes its checks from `dev`,** as
  [A schedule runs where its branch moved](docs/verification.md#a-schedule-runs-where-its-branch-moved) sets out, so a
  change to the checks reaches the nightly run before its release. A project moves the jobs that check a commit into a
  workflow of their own, called with `workflow_call` and given the commit, and a job that files nightly issues moves
  with them. Its workflow calls that workflow from its own commit on every other occasion, and at `dev` on the
  schedule. The project pushes the new workflow to `dev` in a commit of its own before the workflow that calls it,
  since GitHub loads a workflow each job calls even where the job's condition skips it, and a run that calls one `dev`
  lacks fails before any job starts.
- **[The module](README.md#the-tooling) is `modules/Dev-Workflows.psd1`,** a manifest that loads a component module for each
  area, and it exports the commands `actions/DevWorkflows.psm1` exported. A project that takes this release imports
  `modules/Dev-Workflows.psd1` in place of `actions/DevWorkflows.psm1`, in its scripts and wherever its documents give
  the import, and a call it qualifies by the module's name, as `DevWorkflows\Get-RunSlot`, names `Dev-Workflows`. The
  [install command](README.md#installing-them) writes each release's own import in the project rules, and the machine
  rules import the manifest of the checkout they were installed from. The actions keep their paths.

### Changed behavior

- **Answers request 11:** a workflow's run cancels only the run in progress of the same event on the same ref, through the
  concurrency group `${{ github.workflow }}-${{ github.event_name }}-${{ github.ref }}`, as
  [A newer run cancels the one it supersedes](docs/verification.md#a-newer-run-cancels-the-one-it-supersedes) sets
  out. A run dispatched on `candidate` cancelled the push run there until now, so the release found neither the full
  gate passed on the push nor the packages it keeps. A project moves each workflow that cancels the run in progress
  to the new group, which also replaces the scheduled run's group of its own.
- **The [rulesets command's](README.md#the-rulesets-command) `-Apply` switches a repository's default branch to `main`,**
  where the repository has one, before it writes the rulesets. `-DefinitionsDirectory` holds a repository to the
  definitions in another folder, such as another release's `rulesets/`.
- **The SDK taker restores with the new SDK in a job that holds no token,** and its one commit carries the pins and the
  lock files the patch moves. [`actions/sdk-locks`](README.md#the-checks) stays as the check that holds a project's
  lock files in step on every branch, and finds the taker's current.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 19 | Request 11: a run cancels only its own event's run | *Unknown* | 6.3 h |
| | **Total** | | **6.3 h** |

## `1.0.0-preview.18`

*December 10, 2026*

### Added features

- **[The instructions](README.md#the-instructions) come at two scopes.** The machine rules, installed at the user level
  as `~/.claude/CLAUDE.md`, hold the standing permissions, what keeps the shared machine safe, the maintainer's
  conventions and where the tooling is, and name no branch: starting a release, or advancing a branch a project
  reserves for releases, waits for the maintainer's word. A project's rules and skills are those of the release it
  pins, installed in the project as `.claude/dev-workflows/rules.md`, which its `CLAUDE.md` imports, and in
  `.claude/skills/`, and they import that release's tooling. A project stays on its release until it needs a later
  one, and [Dev-Workflows' releases](README.md#dev-workflows-releases) no longer asks each project to take each
  preview.
- **Answers request 10:** [`actions/sdk-locks`](actions/sdk-locks/action.yml) holds a project's lock files, on every branch
  but the SDK taker's, to what a restore that evaluates every package afresh writes with the pinned SDK. Where one
  moves, it fails the run, naming the moved files, and keeps them as the artifact `sdk-locks`. A locked restore accepts
  the lines a version change leaves behind, such as a project reference naming the project's old version, so a commit
  that changes a version the lock files record restores with `--force-evaluate` and carries them, as the [SDK
  taker](README.md#the-sdk-taker)'s requirements say. The taker's first commit failed for such lines until now. A
  project whose lock files are out of step today restores with `--force-evaluate` and commits them, in a commit of its
  own, before it takes this release.

### Changed behavior

- **A machine moves to the two scopes in three steps,** with the [install command](README.md#installing-them) of this
  release's checkout:
  1. In each project that follows a release, install the instructions of the release it already pins,
     `Install-Instructions.ps1 -Project <project> -Release <tag>`, add the line `@.claude/dev-workflows/rules.md` to
     its `CLAUDE.md`, and commit them in a commit of their own.
  2. Install the machine rules, `Install-Instructions.ps1`, which removes the Dev-Workflows skills installed at the
     user level. Where `~/.claude/CLAUDE.md` was changed since it was installed, the install stops before it changes
     anything, and `-Force` installs the machine rules, keeping the changed copy beside them.
  3. Restart every running session, which keeps the instructions it started with.

  A project that takes this release installs its instructions the same way, without `-Release`.
- **Answers request 9:** [`actions/sdk-locks`](actions/sdk-locks/action.yml) restores only on the SDK taker's branch
  `integration/sdk-<version>`, where the version is a released SDK's, such as `integration/sdk-11.0.101`, and the [SDK
  taker](README.md#the-sdk-taker) removes only its own branches of that form. A project's own branch whose name starts
  with `integration/sdk-`, such as `integration/sdk-taker`, was restored as the taker's until now, and one made from the
  taker's commit was removed.

### Fixed issues

- **[Releases](docs/releases.md#when-a-release-is-cut) go out at most once a week,** a batch of what collected on `dev`, and
  only a security fix or a consumer blocked with no way around the gap goes out sooner. A consumer takes a release when
  it needs it, and the release's notice names the consumers it concerns, as
  [Requests](docs/requesting.md#taking-a-release) sets out. A new feature is used for real by a consumer on the
  candidate before it's released. The `dev-workflows-requesting` skill says how.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 18 | Weekly releases | | 2.7 h |
| | **Total** | | **2.7 h** |

## `1.0.0-preview.17`

*December 9, 2026*

### Added features

- **The [rulesets command](README.md#the-rulesets-command),** given `-TakerApp`, holds every ruleset that asks `dev` for
  a pull request to the SDK taker's App's bypass, the repository's own and its organization's, whatever its name. One
  the definitions don't hold that lacks the App is named, with the settings it's changed in.
- **The [rulesets command](README.md#the-rulesets-command) names an App that an organization's ruleset lets through
  beyond the definitions,** such as the SDK taker's, rather than counting it as a difference, since one organization
  ruleset serves repositories that take SDK patches and repositories that don't.
- **The [promotion check](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-preview.17/docs/releases.md#promotion),**
  the [release check](docs/releases.md#the-release-check) and the release commands find the full gate's run as soon as
  it passes, reading each run's own conclusion. GitHub's list of runs filtered by status lags minutes behind a run's
  end, and failed them in that time.
- **[`actions/sdk-locks`](actions/sdk-locks/action.yml) runs each restore in the folder of the project or solution it
  restores,** so the `global.json` nearest above that folder chooses the SDK. A checkout below the workspace's root, or
  a pin in a folder below the repository's root, restored with the newest SDK on the runner's path until now. A
  `restore` target that doesn't exist fails before anything is restored.
- **The [SDK taker](README.md#the-sdk-taker)'s requirements leave `rollForward` to the project:** `latestPatch` lets a
  machine with a newer patch of the band build while the pin waits, and `disable` holds every machine to the pin. The
  taker never reads it.
- **The SDK taker's App is created installable on any account where a repository it serves sits under another owner,**
  as its [setup](README.md#the-sdk-taker) says.
- **[Releases](docs/releases.md#when-a-release-is-cut) has the maintainer plan each release and decide when its
  candidate is cut.** A project others take releases a batch of changes collected on `dev`, once the work planned for
  it has landed, or sooner where a consumer is blocked with no way around the gap. A project nobody takes is released
  when its maintainer decides.
- **[Requests](docs/requesting.md) has a producer's known consumers declare themselves:** each project on the
  maintainer's machine whose own instructions say it takes the producer's releases, as a project's `CLAUDE.md` names the
  Dev-Workflows release, beside each project with an open request, so no public record names a private one. The producer
  asks them before building a change, and each that uses what a candidate changes tests it before it's promoted, within
  a time the producer gives, until a round finds nothing new. Each tests a candidate the way it takes the producer's
  releases: a package from a local feed, a GitHub Action pinned at the candidate's commit on a branch of its own, or its
  script run in a mode that only reads where only a release, a promotion or a publication runs it, and a command or a
  rule from the candidate's checkout. The `dev-workflows-requesting` skill says how.

### Changed behavior

- **The [SDK taker](README.md#the-sdk-taker) takes patches into a repository that holds `.github/sdk-taker.json` on
  `dev`,** and reads its owners from its App's installations, so its App is installed on all of each owner's
  repositories and the variable `TAKER_OWNERS` is no longer read. A repository the taker served adds the file, holding
  `{}`, to go on taking its patches.
- **The [SDK taker](README.md#the-sdk-taker)'s requirements say that a machine with a newer patch of the band than the
  pin moves a project's lock files when it restores out of locked mode,** and that the project keeps that change out of
  its commits, since the taker's commit carries it.

### Fixed issues

- **Answers request 8:** the [SDK taker](README.md#the-sdk-taker) fails a repository's take where a Dockerfile, a
  Containerfile, a compose file or a `devcontainer.json` names the SDK's image, `mcr.microsoft.com/dotnet/sdk`, at a
  fixed patch, since its commit would leave that pin behind. Such a file takes the image's tag as a build argument read
  from `global.json`.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 17 | Request 8: the SDK's image in container files | | 2.8 h |
| | **Total** | | **2.8 h** |

## `1.0.0-preview.16`

*December 9, 2026*

### Added features

- **Answers request 7 for a workflow that checks the repository out below the workspace's root:**
  [`actions/sdk-locks`](actions/sdk-locks/action.yml) takes the repository's checkout as `path`, as `actions/checkout`
  takes it, the workspace's root by default. Its `restore` targets are relative to that checkout, and a checkout that
  isn't a repository fails before anything is restored.
- **The [SDK taker](README.md#the-sdk-taker)'s example reads the SDK pin into a variable of its own,** so a pin `jq` can't
  read fails the step. A workflow that took the example from `1.0.0-preview.15`, which wrote `version=null` and went
  on, moves the read out of `echo`'s arguments, as the README shows.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 16 | Request 7: SDK locks below the workspace's root | | 0.3 h |
| | **Total** | | **0.3 h** |

## `1.0.0-preview.15`

*December 9, 2026*

### Added features

- **The [SDK taker](README.md#the-sdk-taker) asks a project's CI to install exactly the pinned SDK,** into a folder of the
  run's own. `actions/setup-dotnet` given `global.json` installs the feature band's newest patch where `rollForward`
  is `latestPatch`, so a project that sets up its SDK that way moves to reading the pin and passing it as
  `dotnet-version`, as the README shows.

### Changed behavior

- **Answers request 6:** the [SDK taker](README.md#the-sdk-taker) reads every `global.json` on a project's `dev`, at the
  root or in any folder below it, and moves the pin in each that pins a released SDK. Files that pin different
  released versions fail the take.
- **Answers request 7:** where an SDK patch moves a project's lock files, the new
  [`actions/sdk-locks`](actions/sdk-locks/action.yml) in the project's full workflow keeps the moved lock files and
  fails the run on the taker's branch, and the [SDK taker](README.md#the-sdk-taker) makes its commit again with them.
  A project that keeps lock files adds the action to one job of its full workflow, before its locked restore.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 15 | Request 6: every `global.json` taken | | 1.0 h |
| | **Total** | | **1.0 h** |

## `1.0.0-preview.14`

*December 9, 2026*

### Added features

- **Answers request 5:** the [SDK taker](README.md#the-sdk-taker) takes each new patch of the .NET SDK a project pins into
  the project's `dev`, once a day. It makes the commit `build: take the .NET SDK <version>` on
  `integration/sdk-<version>`, the project's full workflow runs there, and `dev` fast-forwards to it once that run
  passes, as [Branches](docs/branches.md#landing-work) and [Requests](docs/requesting.md#taking-a-release) state. A
  project takes its patches this way once the taker's App is installed on its repository and bypasses each ruleset that
  asks `dev` for a pull request.
- **The [rulesets command](README.md#the-rulesets-command) takes the SDK taker's App as `-TakerApp`,** which then bypasses
  Pull requests.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 14 | Request 5: the SDK taker | | 0.8 h |
| | **Total** | | **0.8 h** |

## `1.0.0-preview.13`

*December 8, 2026*

### Added features

- **The [CI watcher](README.md#the-ci-watcher) reports a scheduled workflow as overdue once its latest scheduled run
  started more than its period and a day ago,** rather than twice its period, so a schedule GitHub fires hours late
  isn't reported as stopped.
- **The README's CI watcher and [Watching CI](docs/verification.md#watching-ci) state that the watcher reads as often as
  GitHub fires its hourly schedule,** at times hours late or not at all, with each session's own reading as the
  backstop, and [a schedule's](docs/verification.md#a-schedule-runs-where-its-branch-moved) period rule states that a
  shorter period warns earlier only as far as GitHub fires it on time.

### Changed behavior

- **The CI watcher counts the month's CI minutes against each budget in its first run of each UTC day,** the first since
  its latest run that passed on an earlier day, rather than only in its run of the hour after midnight UTC, which
  GitHub can skip.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 13 | A late schedule the CI watcher reports as overdue | | 0.4 h |
| | **Total** | | **0.4 h** |

## `1.0.0-preview.12`

*December 8, 2026*

### Added features

- **Answers request 4:** [`Start-VisibleRun`](README.md#the-tooling) writes the command's own exit code to its exit file:
  the one it exits with, otherwise the code of the last native command or script it ran where that isn't 0, inside
  `Invoke-HeavyRun` too, and otherwise 1 where its last statement failed. A failed build or test held in a run slot
  read as passed before. A command that ended with `; exit $LASTEXITCODE` to get its code can keep it or drop it.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 12 | Request 4: a visible run's own exit code | | 0.3 h |
| | **Total** | | **0.3 h** |

## `1.0.0-preview.11`

*December 8, 2026*

### Added features

- **Answers request 3:** [What CI runs, and when](docs/verification.md#what-ci-runs-and-when) states that each project
  sets its schedule's period, nightly by default, and that a check whose input changes outside the repository keeps
  a schedule of its own. A failure is reproduced on the machine before CI is dispatched for it, and a run is
  dispatched again only for an intermittent failure or one in the infrastructure. A private project measures a run's
  billable minutes before cutting it, and makes it cheaper before it checks less. The organization's Actions budget,
  whose ceiling stops usage, holds the money, and a release waits where that ceiling stops CI. The verifying skill
  carries the dispatch and the minutes rules.

### Changed behavior

- **[Resource efficiency](docs/agents.md#resource-efficiency):** a session works directly by default, starts an agent only
  for a clear, material benefit, runs at most two at once unless the maintainer approves more, matches its effort to
  the task's complexity and risk, reads what the task needs, verifies related changes in one cycle, and never polls a
  running process continuously. The installed instructions and the orchestration skill carry the rules, so a project
  takes them by installing this release's instructions.
- **Answers request 3:** [`actions/reach`](README.md#the-checks) skips, in a scheduled run, a commit an earlier scheduled
  run failed on, so a failing commit runs once rather than on every schedule until `dev` moves. A run that was
  cancelled, or that failed in the infrastructure, gives its commit one retry. A newer commit still counts from the
  newest one the workflow passed on, as [a schedule](docs/verification.md#a-schedule-runs-where-its-branch-moved)
  runs. A run that skips a commit records it as skipped, with the newest commit the workflow passed on for a later run
  to count from. A project takes it by moving its pin of the action, with nothing else to change.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 11 | Resource efficiency | | 0.8 h |
| | **Total** | | **0.8 h** |

## `1.0.0-preview.10`

*December 5, 2026*

### Added features

- **[Kinds of release](docs/versions.md#kinds-of-release):** a daily build of the release in development,
  `X.Y.Z-daily.YYYYMMDD.N`, published to the project's GitHub feed alone and never supported; the monthly release on
  the public registries, supported until the next month's; and once a year a long-term release, whose line takes
  backported fixes of security issues and of bugs that break a consumer for two years, on a branch of its own,
  `release/X.Y`, where a push runs CI's full gate. A project following an earlier release takes up the monthly and
  the long-term kinds at its `1.0.0`, can publish daily builds sooner, and adds `release/**` to the branches whose
  push runs its CI.
- **[`actions/reach`](README.md#the-checks) reads its `full-branches` as patterns,** as GitHub's branch filters do, and
  by default a push to `candidate`, to an integration branch or to a long-term line's branch reaches every part.
- **[`actions/daily-build`](README.md#the-checks) packs the release in development as a daily build from the nightly
  run that passed,** its version numbered by the run, and publishes it to the owner's GitHub feed alone, refusing a
  package at any other version. It reports a package the feed already held as skipped, and a run that published
  nothing new as such.
- **`commands/New-Release.ps1` and the release check release a long-term line's patch from its branch,** its tag alone
  pushed, as [Releases](docs/releases.md#long-term-patches) sets out.
- **The [rulesets](README.md#the-rulesets-command) cover each long-term line's `release/X.Y`** beside `dev`, `candidate`
  and `main`. A project that applied `1.0.0-preview.9`'s rulesets applies them again.
- **[`actions/documents`](README.md#the-checks) checks every link into the repository:** at the release given, or at a
  branch its `branches` input names, `main` by default, as the commit checked holds it, and at a tag or a commit as
  the repository's history holds it. A project whose documents link into it at a tag or a commit checks the
  repository out with its history, `fetch-depth: 0`, for the documents' job.
- **[A scheduled run](docs/verification.md#a-newer-run-cancels-the-one-it-supersedes) that checks a branch other than
  its ref,** as the nightly run checks `dev`, has a concurrency group of its own, so a run dispatched on the default
  branch never cancels it. A project's CI workflow takes the group
  `${{ github.workflow }}-${{ github.event_name == 'schedule' && 'schedule' || github.ref }}`.
- **[A release or a publication run](docs/verification.md#a-newer-run-cancels-the-one-it-supersedes) waits its turn and
  is never cancelled,** so a registry never holds part of a release. A project's release workflow takes
  `cancel-in-progress: false`.
- **[`actions/nightly-issues`](README.md#the-checks) files each job the nightly run failed as an issue labeled
  `nightly`,** or adds the night to the issue open for it, as [the nightly run](docs/verification.md#the-nightly-run)
  does.

### Changed behavior

- **[`actions/documents`](README.md#the-checks) checks the documents in folders whose names start with a dot,** such as
  `.github`, on Linux too, where it left them out.
- **The [working rules](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-preview.10/instructions/CLAUDE.md)** report a failure where it starts and never swallow one, state when a
  cache's contents are valid and when they're released, name an operation by the verb its behavior has, and measure a
  change made for speed or memory in paired runs, keeping it only where it helps.
  [Records](docs/records.md#the-documents) keeps a gap between a design and the code in the features status until it
  closes.

### Fixed issues

- **The [candidate command](README.md#the-candidate-command) makes a project's first candidate,** creating `candidate` at
  `dev`'s tip where the remote has none yet, where it stopped before.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 10 | The kinds of release, and long-term lines | | 1.6 h |
| | **Total** | | **1.6 h** |

## `1.0.0-preview.9`

*December 5, 2026*

### Added features

- **Answers request 2:** the module's `Test-DocumentLink` checks that every Markdown document's relative links and
  anchors resolve, and its links into the repository at a release, and
  [`actions/documents`](README.md#the-checks) runs it in CI.
- **The [working rules](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-preview.9/instructions/CLAUDE.md)** keep a change minimal and on its scope, retrofit no new convention
  unasked, follow the rule an authoritative file sets, and name a thing for its role, spelled out, with `Async`
  where the language's convention asks for it and one name for one concept everywhere.
- **CI runs on [four occasions](docs/verification.md#when-ci-runs-each-gate) alone,** each running everything: the
  integration run, a push to `candidate`, the nightly run where `dev` moved, and a dispatch with its reason. A push
  to `dev` or to a fix or feature branch runs nothing in CI, its gate having run before the push, and an outside
  contributor's pull request runs the fast gate. A project that took `1.0.0-preview.8`'s every-push CI triggers it on
  a push to `candidate` and to `integration/**`, on its schedule, on a dispatch and on an outside contributor's pull
  request, in place of every push, and meets Gate on `dev` through the admins' bypass.
- **Answers request 1:** [`actions/reach`](README.md#the-checks) takes the commit and the ref a run checks, as its
  `commit` and `ref` inputs, the run's own by default, and records a commit other than the run's own, so a
  scheduled run checking `dev` counts `dev`'s change from the commit its last passing run checked.

### Changed behavior

- **The [rulesets](README.md#the-rulesets-command) name the branches they cover:** Gate requires the gate's status on
  `main` and `dev`, and Promotion the promotion check's on `main`, where they named the default branch. The rulesets
  command reads a ruleset naming the default branch as the branch it names in that repository, and holds a
  repository's default branch to `main`, saying how to change it. A project that applied `1.0.0-preview.8`'s
  rulesets applies them again.
- **The [integration run](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#the-integration-run) builds, tests and checks everything at once:** the
  project's full workflow on the pushed integration branch, in CI, sharded, and `dev` moves only once it passes.
  `Complete-IntegrationBranch` reads that run from CI, taking `-Workflow` in place of `-Commit`. A project following
  an earlier release pushes its integration branch for the integration run rather than running it on the machine,
  and lands it with `-Workflow`.

### Fixed issues

- **[A fix runs in minutes](docs/verification.md#a-fix-runs-in-minutes):** a branch for the one fix, the smallest probe
  that shows the bug, the fix proven by it, only the checks the change reaches, one broad run in CI for a batch of
  fixes, a time budget in each brief, and a failure CI finds reproduced in a local probe.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 9 | Rulesets that name their branches | | 1.4 h |
| | **Total** | | **1.4 h** |

## `1.0.0-preview.8`

*December 5, 2026*

### Added features

- **[Agents](docs/agents.md#shared-api-limits) sets out how every session and agent on a machine shares an outside
  service's rate limits:** each polls remote state every one to three minutes at an interval of its own, one watcher
  watches one thing, and a refusal for the limit is no result. A session following an earlier release polls that way,
  `gh run watch` only with `--interval 60` or more.
- **The [CI watcher](README.md#the-ci-watcher) reads a project's monthly budget of CI minutes from its line of the
  watch list,** as `minutes=3000`, and once a day reports a month whose minutes so far passed it.
- **[`commands/Set-Rulesets.ps1`](README.md#the-rulesets-command) holds a repository's rulesets to the definitions in
  `rulesets/`,** with the project's own check names, and with `-Apply` creates or updates them, never deleting one. A
  project following an earlier release checks its rulesets with it, and takes them from the release it follows rather
  than a copy made by hand.

### Changed behavior

- **[`actions/reach`](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/actions/reach/action.yml) works out
  which of a workflow's parts a change reaches,** counting from the newest commit the workflow passed on that the change
  holds, so each job runs only where the change reaches it.
- **[What CI runs, and when](docs/verification.md#what-ci-runs-and-when) sets out what a project's CI runs:** each job
  where a change reaches it, a schedule only where its branch moved, repetition only by hand, a newer run cancelling
  the one it supersedes, a dispatched run's reason, and a private project's Linux runners and monthly budget of
  minutes. A project following an earlier release moves each workflow's path filter into its jobs, through
  `actions/reach`, with a last job giving the workflow's one status; gives each workflow a concurrency group for each
  ref that cancels the run in progress, and each dispatch a required reason; drops repetition from its schedules; and,
  where it's private, states its budget in the CI watcher's watch list.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 8 | The shared API limits | | 1.5 h |
| | **Total** | | **1.5 h** |

## `1.0.0-preview.7`

*December 4, 2026*

### Added features

- **The [CI watcher](README.md#the-ci-watcher) watches the owners the variable `WATCHED_OWNERS` lists,** as a JSON list,
  each in a job of its own with one token from the App's installation there. Its setup adds `WATCHED_OWNERS`, and the
  watcher does nothing until it's set.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 7 | The CI watcher across several owners | | 0.6 h |
| | **Total** | | **0.6 h** |

## `1.0.0-preview.6`

*December 4, 2026*

### Added features

- **Versioning is now [Dev-Workflows](README.md),** at `AlonSoft-net/Dev-Workflows`: how every project works, libraries
  and applications alike. A release carries the rules, the instructions every session reads and the tooling, and a
  project [adopts](README.md#adopting-a-release) all three from one release. A project following an earlier release
  moves by pointing its `CLAUDE.md` at `https://github.com/AlonSoft-net/Dev-Workflows/blob/<tag>/README.md`, and
  each `uses:` in its workflows at `AlonSoft-net/Dev-Workflows/actions/<action>@<full commit SHA>`, in place of
  `FormaUI/Versioning`.
- **[Verification](docs/verification.md) sets out how a change is checked:** determinism, four tiers with budgets from
  the inner loop to the full gate in CI, the platforms and resources a run depends on, the machine checked before a
  gate, the browser walk, CI watched between sessions, and the nightly run's issues. A project following an earlier
  release computes a change's affected set, runs its full gate nightly on `dev` and files each of its failures as an
  issue, has its gates record each step's time, and states its platforms' tiers and its runs' budgets.
- **[Records](docs/records.md) sets out the records that outlive a session,** decisions with why and what was turned
  down among them, the document types, and the one standard they're written to. A project following an earlier
  release commits each record to its repository and states where it keeps each one.
- **[Requests](docs/requesting.md) sets out how a consumer files a numbered request with a producer,** tests a candidate
  that answers it or breaks what it uses before the candidate is promoted, and takes each release exactly pinned,
  restored locked, in a commit of its own. A release's changelog entry lists the requests it answers. A project
  following an earlier release pins and restores the other projects' releases it takes that way.
- **[Reporting](docs/reporting.md) sets out how a session keeps the maintainer informed:** a failure reported at once,
  progress shown without narration, an approved list carried out to its end, a question asked once with a
  recommendation, a blocker solved, a claim verified, and a report when a task ends.
- **Each change is [committed](docs/commits.md#making-a-commit) by pathspec and [lands](docs/branches.md#landing-work)
  on `dev` as soon as it's finished and its affected set passes,** and several agents' work lands through an
  integration branch, `integration/<name>`. A project following an earlier release lands each change as it's
  finished, in place of a round of changes split into commits afterwards.
- **[Permissions](docs/permissions.md) sets out what a session does on its own,** committing an approved task's changes
  once their checks pass and pushing `dev` once its checks have passed among them, and what waits for the
  maintainer's word.
- **[Environments](docs/environments.md)** sets out, for an application, the ladder of environments its releases climb
  from the developer's machine through a stand-in and a testing site to production, how a release is deployed from
  its signed tag and rehearsed on the stand-in first, and what keeps each rung safe: secrets no session reads,
  forward-only migrations with a backup before each and a drilled restore, flags in the product, clients that lag
  the server, and each rung watched. A [release](docs/releases.md#deployment) of an application ends in its
  deployment, and its record says which release each rung runs. An application following an earlier release states
  its rungs and records what each one runs.
- **`commands/New-Release.ps1` takes an application's deployment command with `-Deploy`,** and names it for the tag once
  the release has landed, without running it.
- **The [CI watcher](README.md#the-ci-watcher) reads every watched project's runs each hour,** and reports in an issue in
  the project's own repository a run that failed, timed out or never started, and a scheduled workflow that's
  overdue. A project is watched once the maintainer adds it to the watch list.
- **The module the actions and commands share is `actions/DevWorkflows.psm1`,** which was `actions/Versioning.psm1`. A
  script that imports the module imports it by its new name; its functions are unchanged.
- **`Start-VisibleRun` runs a long command in a window of its own,** titled with what it is. The window shows the
  output as it comes, keeps it in a log, writes the exit code beside the log and closes when the command ends.
- **`Invoke-HeavyRun` runs a heavy run once one of the machine's run slots is free,** and `Get-RunSlot` lists what
  holds them. Every project on the machine shares two slots, in `~/.dev-workflows/slots`.
- **`Start-IntegrationBranch` starts an integration branch,** `integration/<name>`, at `dev`'s tip, and
  `Complete-IntegrationBranch` fast-forwards `dev` to the commit its integration run passed on, as
  [Agents](docs/agents.md#landing-several-agents-work) sets out.
- **`Test-Machine` checks the machine before a gate,** as [Verification](docs/verification.md#the-machine-before-a-gate)
  sets out: its clock against a server's, Docker's clock, the free disk, and the processes and containers the
  project names that earlier runs left.
- **The [instructions](README.md#the-instructions) every session reads:** the working rules, and the shared skills for
  documenting, verifying, orchestrating agents and requesting a change of another project. They govern how a
  session works, and the documents of the release a project follows govern its rules, as
  [Agents](docs/agents.md#the-rules-and-the-instructions) sets out.
- **`commands/Install-Instructions.ps1` installs a release's instructions at the user level,** from a checkout in the
  machine's [Dev-Workflows home](README.md#the-dev-workflows-home), `~/.dev-workflows/`, and records the release in
  `dev-workflows.json` beside them. It keeps a file the user changed unless `-Force`, and refuses a release older
  than the one installed.
- **A machine installs the instructions of the newest release any of its projects follows.** Until `1.0.0`, from which
  a release stays compatible within its major version, a project takes each preview promptly, in a change of its
  own, as [Dev-Workflows' releases](README.md#dev-workflows-releases) sets out.

### Changed behavior

- **[Agents](docs/agents.md) sets out how several agents work on a project at once:** the shared work done once, each
  agent doing only its part, at most two heavy runs on the machine at once through the slot command, worktree slots,
  and an integration branch through which their work reaches `dev`. A project following an earlier release takes
  its heavy runs through the slot command.
- **[`commands/New-Candidate.ps1`](README.md#the-candidate-command) makes `dev`'s tip a release candidate:** it dates the
  version's changelog entry in a commit on `dev`, moves `candidate` to it with `dev` in one atomic push, and once the
  full gate has passed there, opens the promotion pull request.
- **`commands/New-Release.ps1` writes the candidate's files it reads to the checkout's `.sandbox`,** where it wrote them
  to the system's temporary folder.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 6 | Dev-Workflows: the rules, the instructions and the tooling | | 1.7 h |
| | **Total** | | **1.7 h** |

## `1.0.0-preview.5`

*November 8, 2026*

### Added features

- **`commands/New-Release.ps1` releases a project's candidate:** it holds the release to the rules, signs the tag in the
  project's clone and pushes `main` and the tag in one atomic push, and resumes a release that stopped partway.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 5 | The release command | | 0.6 h |
| | **Total** | | **0.6 h** |

## `1.0.0-preview.4`

*November 5, 2026*

### Added features

- **The promotion check tells a pull request into `main` from `dev` to fast-forward `candidate` to its commit and
  promote it from there,** in place of opening it against `dev`.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 4 | A promotion from `candidate` | | 0.3 h |
| | **Total** | | **0.3 h** |

## `1.0.0-preview.3`

*November 5, 2026*

### Added features

- **The release check accepts a release tag whose signature GitHub verifies,** so the maintainer signs with any key
  their GitHub account holds. It refuses a tag whose tagger email the signing account hasn't verified, so a
  release is tagged under an email that account has verified.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 3 | A release tag signed with any key the maintainer's account holds | | 0.3 h |
| | **Total** | | **0.3 h** |

## `1.0.0-preview.2`

*November 5, 2026*

### Added features

- **`actions/publish-packages` publishes a release's saved packages to a feed in dependency order,** past what the feed
  already holds.
- **The promotion check tells a pull request into `main` from anywhere but `candidate` to target `dev`.**

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 2 | A release's packages published in dependency order | | 0.3 h |
| | **Total** | | **0.3 h** |

## `1.0.0-preview.1`

*November 5, 2026*

### Added features

- **The rules every FormaUI project follows** for its versions, its branches, its commits, its releases and its packages.
- **The promotion check, the release check and the step that attaches a release's packages,** as GitHub Actions a
  project's workflows call.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 1 | The versioning rules, and the promotion and release checks | | 1.0 h |
| | **Total** | | **1.0 h** |
