# Requests

[Roadmap](roadmap.md) · [Changelog](../CHANGELOG.md)

The requests other projects filed with Dev-Workflows, as [Requests](requesting.md) sets out, newest first: each
under Dev-Workflows' number, with what was needed and the release that answers it.

## 48. A change to the check map reaches each check whose paths name it

*Open · Unscheduled*

- **Need** — a change to the check map reaches each check whose `paths` name the map, beside the checks whose own
  definitions it changes. Today [the map is placed by those definitions
  alone](proposals/affected-set-design.md#what-reaches-a-check), so a check that reads the map doesn't run where the
  change alters another check's definition.
  - The case: a project's build tests hold the map's lists to the project's own models: its shared build paths, the
    paths it reads, its test projects and the checks that open an example. A change to the map that alters only
    another check's definition doesn't reach the check those tests run in, so a list that drifts lands unchecked.
- **Current workaround** — the project's fast check runs the build tests that read the map, which take seconds.
- **Acceptance** — a release in which a change to the map reaches each check whose `paths` name it.

## 47. A check's `projects` takes a list of patterns, and a project joins each check that matches it

*Open · Unscheduled*

- **Need** — a check's `projects` takes a list of path patterns, and a project that several checks match runs in
  each of them. Today `projects` takes one pattern, and [a project two checks match belongs to the
  first](proposals/affected-set-design.md#what-reaches-a-check) alone, with no warning.
  - The case: a project's five integration test projects share their folder's shape with a project that builds from
    the packages and runs in the examples' step, so one pattern can't name the five. Its Linux tier runs the same
    projects in a check of its own, which has none of them where the Windows check matches them first.
- **Current workaround** — the project names the five integration test projects in two checks, and its Linux tier
  runs its tests in a check reached by its paths.
- **Acceptance** — a release whose `projects` takes a list of patterns, and in which a project runs in each check
  whose patterns match it.

## 46. A select check places only the paths it can place

*Open · Unscheduled*

- **Need** — a check that names a `select` command places only the paths it names, through a pattern in its
  `select` or through its command's answer naming the paths it couldn't place. A path no check places then reaches
  every check whole, whatever select checks the map holds.
  - Today [a path is placed where a `select` command is given
    it](proposals/affected-set-design.md#what-reaches-a-check), and a select command is given every changed path
    `noCheck` doesn't name. In a map with a select check, every such path is placed, so none reaches every check
    whole.
  - The case: a project's map gives each stage a check of its own, with its browser checks behind select commands. A
    new file the build reads at the repository's root, such as a second response file, would reach the browser
    checks' select commands alone, and no other stage.
- **Current workaround** — the project's browser select command fails, naming the path and the fix, where it's given
  a path outside every project that no other check's `paths` and no `everyCheck` entry names. The landing then stops
  before anything runs.
- **Acceptance** — a release in which a path no check places reaches every check whole, whatever select checks the
  map holds.

## 45. The tooling answers whether the machine has room for a heavy run now

*Open · Unscheduled*

- **Need** — the tooling exports a query that answers whether the machine has room for a heavy run now, judged as
  `Invoke-HeavyRun` judges it before it starts one, so a gate starts a step beside another only where the machine
  has room for it.
  - The case: a project's fast gate runs its steps in turn: its documents check, 18 to 27 s, its build, 87 to 288 s,
    its tests, about 56 s, its script tests, about 6 s, and its task programs' build, 17 to 44 s. The documents check,
    the script tests and the task programs' build read nothing the build writes, so they could run beside it.
  - The module keeps its reading of the machine's room to itself, and exports `Invoke-HeavyRun` and `Test-Machine`
    alone, so a gate can't tell whether the machine has room for a second step.
- **Current workaround** — the gate runs its steps one after another.
- **Acceptance** — a release that exports the query, reading the room as `Invoke-HeavyRun` reads it.

## 44. `Remove-Leftover`'s help states the window its items are judged by

*Answered · `1.0.0-rc.11`*

- **Need** — `Get-Help Remove-Leftover` states the window an item is judged by as [Leftovers](agents.md#leftovers)
  does: it counts from the latest of the item's registration, its last hold's end, its work's completion and anything
  written in it, so an item the registry doesn't know has a full window from its registration.
  - The case: a project's first run of the cleanup with the registry kept `.sandbox` folders last written twelve days
    before, each one "released, and its window counts from when it was registered". The help says an item is a
    leftover once the window has passed since anything in it was written, so the run read as a fault.
- **Current workaround** — the project reads the rule from [Leftovers](agents.md#leftovers).
- **Acceptance** — a release whose `Remove-Leftover` help states the window as Leftovers does.
- **Answered in** — [`1.0.0-rc.11`](../CHANGELOG.md#100-rc11), as [Leftovers](agents.md#leftovers) sets out.

## 43. A candidate dates every file that carries the release's date

*Rejected · Unscheduled*

- **Need** — the candidate command dates each file a project names as carrying the release's date, in the signed
  commit that dates the changelog's entry.
  - The case: a project ships each release's notes with its website, in a file whose date reads `null` until the
    release is cut. A test fails the gate where that date differs from the changelog's, so the project's candidate
    failed its gate 12 minutes in, with only the changelog dated.
- **Current workaround** — from its next release, the project's build gives the notes the date of the changelog's
  entry, and its notes file holds no date, so the project needs no change to the candidate command. Until then, once
  the candidate is cut, the notes take the date in a commit of their own on `dev`, and `New-Candidate.ps1 -Replace`
  moves the candidate to that commit.
- **Acceptance** — a release whose candidate command dates the files a project names beside the changelog, and a
  candidate cut with it whose notes and changelog give the same date in one commit.
- **Answered in** — [its decision](decisions.md#a-releases-one-dated-record-is-its-changelogs-entry-and-request-43-is-turned-down)

## 42. A consumer's pre-test runs what its take of the candidate reaches

*Answered · `1.0.0-rc.10`*

- **Need** — a consumer pre-testing a candidate runs the checks its take of the candidate reaches, and walks the
  screens the change touches, rather than its whole fast gate. `Invoke-PreTest` already runs the consumer's affected
  set of the take, and a consumer testing a candidate itself would run the same.
  - The case: a product's release carried two fixes. Its candidate's gate passed in 18 minutes, and the release then
    waited about 75 minutes on a consumer's pre-test, which ran the consumer's whole fast gate.
  - With [request 41](#41-a-change-to-a-shared-build-file-reaches-what-its-changed-lines-reach), a take reaches the
    code that uses what the release changed.
- **Current workaround** — the consumer runs its whole fast gate.
- **Related record** — [its decision](decisions.md#a-consumers-pre-test-runs-its-affected-set-of-the-take-in-100-rc10)
- **Acceptance** — [How a consumer tests a candidate](requesting.md#how-a-consumer-tests-a-candidate) asks for the
  consumer's affected set of its take, computed the way the consumer computes it, and the walk of the screens the
  change touches.
- **Answered in** — [`1.0.0-rc.10`](../CHANGELOG.md#100-rc10), as [How a consumer tests a
  candidate](requesting.md#how-a-consumer-tests-a-candidate) sets out.

## 41. A change to a shared build file reaches what its changed lines reach

*Answered · `1.0.0-rc.10`*

- **Need** — the check map places a change to a file `everyCheck` names by the lines it changes, wherever their reach
  is certain, so the change stops reaching every check:
  - A version advance, a change to `Directory.Build.props` that sets only `Version`, `VersionPrefix` or
    `VersionSuffix`, reaches the checks that pack, since nothing else reads the version.
  - A release's take, a change to `Directory.Packages.props` that changes only package versions, reaches the .NET
    projects that reference each package whose version changed, and what depends on them. A take's affected set, and
    the pre-test `Invoke-PreTest` runs from it, are then the checks of the code that uses what the release changed.
  - The case: a product's version advance reached every browser check, so its fix landed through an integration
    branch, whose full gate ran 25 minutes in CI.
- **Current workaround** — the project computes its own affected set, which places a version-only change to its build
  properties itself.
- **Related record** — [its decision](decisions.md#a-change-to-a-shared-build-file-reaches-what-its-changed-lines-reach-in-100-rc10)
- **Acceptance** — `Get-AffectedSet` gives a version-only change to `Directory.Build.props` the checks that pack
  alone, and a change to one package's version in `Directory.Packages.props` the checks of the projects that reference
  it and what depends on them. Any other change to either file still reaches every check.
- **Answered in** — [`1.0.0-rc.10`](../CHANGELOG.md#100-rc10), as [A version-only
  change](proposals/affected-set-design.md#a-version-only-change) sets out.

## 40. A batch's affected set runs beside its integration run

*Answered · `1.0.0-rc.9`*

- **Need** — the orchestrator pushes the integration branch as the combined result's affected set starts on the
  machine, rather than once it passes, and cancels the integration run as soon as the machine's run fails. `dev` still
  moves only once the integration run passes on the branch's tip.
  - The case: a product's batch of five fixes planned a 40-minute affected set on the machine, then a 60-minute
    integration run in CI. Where the affected set is close to the full gate, the two run the same checks one after
    the other. Run at once, they save about 40 minutes, and a failure the machine finds still cancels the CI run
    before it spends more than the machine's run takes.
  - The same request asked that a batch's forced failures be proven in a few builds.
    [Request 17](#17-a-batch-of-fixes-is-proven-in-two-builds) answered that in `1.0.0-rc.7`, as [A fix runs in
    minutes](verification.md#a-fix-runs-in-minutes) sets out.
- **Current workaround** — the project runs the two at once where its maintainer approves it for a batch.
- **Related record** — [its decision](decisions.md#a-batchs-affected-set-runs-beside-its-integration-run-in-100-rc9).
- **Acceptance** — a release's [integration run](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#the-integration-run), [landing
  steps](agents.md#landing-several-agents-work) and orchestrating skill say so, and the project verifies a batch that
  way.
- **Answered in** — [`1.0.0-rc.9`](../CHANGELOG.md#100-rc9), as [The integration
  run](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#the-integration-run) and [Landing several agents' work](agents.md#landing-several-agents-work)
  set out.

## 39. A decision entry carries a field its project's own rules require

*Answered · `1.0.0-rc.7`*

- **Need** — an entry of the decision record can give a field its project's own rules require of it, after the
  template's six, while the documents check holds the rest of the record's form:
  - The case: a project's rules require a legal-impact assessment of each decision that touches personal data,
    payments or cookies, which 138 of its entries give as a field of their own. Folded into Why or Applies to, the
    assessment would be hard to find. The same entries give what the project asks of another project as a field too.
  - Meanwhile the project keeps its record as it is, and converts it as it takes `1.0.0-rc.7`.
  - Done when the record form says how such a field is declared and where it goes, and the project's converted record
    passes the documents check with it.
- **Related record** — [its
  decision](decisions.md#request-39-goes-into-100-rc7-a-decision-may-carry-the-fields-its-project-declares) sets out the
  plan.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7): a project declares such fields in `dev-workflows.json`, as
  `"records": { "decisionFields": [...] }`, and the documents check allows each after Supersedes, as
  [The decision record](proposals/record-form-design.md#the-decision-record) sets out.

## 38. The tooling checks every link a project's documents give

*Answered · `1.0.0-rc.7`*

- **Need** — the documents check reads the links it leaves alone today:
  - a link into another repository, at the ref it names, read from a checkout of that repository, as a project links
    one it builds against at that project's release;
  - a link into Dev-Workflows, at the release the project follows, with each action a workflow calls pinned to that
    release's tag's commit.
  - The case: three projects each keep a link check of their own for these, of 239, 340 and 351 lines, which checks
    their own links too, beside the tooling's. Their reviews found gaps the tooling's check already handles: an
    address whose case differs, `tree` and `raw` links, a link's query, and a link with no path, which stopped one of
    them.
  - Meanwhile the projects that asked keep their own checks.
  - Done when each such project's gate checks every link through the tooling, and its own files hold no link check.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7): `Test-DocumentLink -Checkout` and the documents action's
  `checkouts` read links into other repositories, at the release a checkout is given with, and every link into
  Dev-Workflows, every path into a release's checkout and every call of its actions name the release the project
  follows.

## 37. `Measure-WorkTime` measures a piece of work from where it starts

*Answered · `1.0.0-rc.7`*

- **Need** — `Measure-WorkTime` gives the model time a piece of work took from where the work starts. It sums the
  intervals between the work's commits and counts the first commit as 15 minutes, so work that lands in one commit,
  or a few, reads several times too low:
  - an agent that works an hour and lands one commit measures 15 minutes;
  - a take of a release, made in one commit after hours of preparation, review and gating, measures 0.3 hours.
  - The scope: a branch made within the hour before its first commit, as an agent's branch is made from its
    integration branch as the agent starts, counts from the commit it was made from. Work started from an older
    commit keeps today's rule. Branches worked side by side are summed branch by branch, so two agents' work counts
    each agent's time. The measure stays a lower bound read from commits alone.
  - The case: in one project's batch, an agent's one-commit row measured 0.3 hours and two agents' commits 0.8 hours,
    where the agents ran about 1.3 and 1.1 hours. Three projects' takes of `1.0.0-rc.6` each measured 0.3 hours.
  - Meanwhile the projects that asked give what it measures, which understates the work.
  - Done when `Measure-WorkTime` gives the time a piece of work took, one that landed in a single commit included.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7), as [Measuring model
  time](proposals/readable-records-design.md#measuring-model-time) sets out.

## 36. A stable package can pin another of its project's packages exactly

*Answered · `1.0.0-rc.7`*

- **Need** — a package that depends on another package of its project at exactly that package's version, at every
  stage, the stable releases included. From the first stable release on, two parts of the tooling refuse it:
  - The release check, `Test-ReleasePackage`, gives a stable NuGet dependency on a package the release decided only
    as its version or as `[version, )`, so it reports an exact `[1.0.0]`.
  - The publishing decisions publish a package because a package it depends on is published only under a
    pre-release. A stable release that changes only the pinned package carries the pinning package forward, still
    pinning the pinned package's earlier version. A host that restores the pinned package's new version beside it
    then fails with NU1107.
  - Asked: the release check accepts a dependency the package itself declares exact, at any version, and a package
    that pins another exactly is published whenever that one is, at a stable version too.
  - The case: a project's bUnit test driver reads its interop package's internals through `InternalsVisibleTo`, so a
    driver and an interop package from different releases can fail at run time. The driver pins the interop package
    exactly.
  - Meanwhile the project that asked keeps the exact pin. Under a pre-release, both parts already expect it, so the
    project's next release candidate isn't blocked. Its first stable release that carries the driver is.
  - Done when a release's release check passes a stable pack with an exact pin, and its decisions publish the pinning
    package when only its dependency changed.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7): [Packages](packages.md#dependencies) keeps a dependency a
  package declares exact exact at every stage, and publishes the package wherever it publishes the package it pins.

## 35. The documents action loads in a GitHub run

*Answered · `1.0.0-rc.6`*

- **Need** — `actions/documents/action.yml` loads in a GitHub run. In `1.0.0-rc.5`, its description is a plain
  scalar that holds a colon and a space, which YAML reads as the end of a key, so the runner fails the job before any
  step runs.
  - The case: a project's integration run at `1.0.0-rc.5` fails its documents job with "Mapping values are not allowed
    in this context", at line 2, column 715, and every other job passes.
  - Meanwhile the project that asked holds each landing that waits on its integration run.
  - Done when a release's documents action loads in a GitHub run, its documents job reaching its steps.
- **Answered in** — [`1.0.0-rc.6`](../CHANGELOG.md#100-rc6), as [the
  decision](decisions.md#100-rc6-carries-the-documents-actions-fix-and-100-rc5s-tag-stays) sets out.

## 34. A CI run caches what it downloads, keyed by what pins it

*Answered · `1.0.0-rc.7`*

- **Need** — a rule, with the action or template a project uses for it, that a run caches each download its inputs
  pin, keyed by what pins it: NuGet's packages by the lock files, npm's by its lock file, Playwright's browsers and
  the system packages its `install --with-deps` takes by Playwright's version and the runner's image, and the .NET
  workloads by their manifest's version. A cache never holds build output or anything that could stand in for a
  change, and a miss downloads as a run does now.
  - The case: every Linux browser job, three to each full run, downloads WebKit's system packages from Ubuntu's
    mirror, so a slow mirror holds every one of them.
  - Meanwhile the project that asked downloads them on each run.
  - Done when [Verification](verification.md) or the CI templates state the rule, with the action that carries
    it.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7): [Each job caches the downloads its inputs
  pin](verification.md#each-job-caches-the-downloads-its-inputs-pin) states the rule, and `actions/download-cache`
  carries it.

## 33. A watchdog finds work that stopped progressing

*Answered · `1.0.0-rc.7`*

- **Need** — a watchdog for the machine that checks, every five minutes or so, that each piece of work in flight is
  progressing: each CI run of a watched project, its job's current step and log; each run slot's holder, alive, with
  its visible run's log growing; each background command a session started; each agent, its output growing; and each
  session waiting on a peer's answer.
  - Work that hasn't moved within the window its kind sets is a stall. The watchdog tells the owning session and the
    maintainer once for each stall, with where it stopped and what it was doing: for a CI job, its current step and
    the tail of its log, read while it runs. It stops nothing itself.
  - The reading is mechanical, so a tooling command does it, and whichever session is alive runs it where the
    schedule didn't, as the CI watcher catches up through its window.
  - Its backstop is a time limit on every CI job, for the hours nothing watches.
  - The case: an integration run's Linux browser job stalled for an hour in Playwright's
    `install --with-deps webkit`, downloading Ubuntu's packages at a few KB/s. No check failed it, GitHub's default
    limit is six hours, and the CI watcher reads only runs that failed or didn't start. Its log could be read only
    after the run was cancelled.
  - Meanwhile the project that asked stops every CI job at 45 minutes and its canary at 90, and a session watches its
    own runs.
  - Done when the tooling has the watchdog and the documents state it, the time limit on every CI job among it.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7): its watchdog, as [the work
  watchdog](../README.md#the-work-watchdog) sets out, and its time limit on every CI job in `1.0.0-rc.5`, as [Each job
  stops at a time limit](verification.md#each-job-stops-at-a-time-limit) sets out.

## 32. A pre-test's NuGet configuration keeps the candidate out of the machine's shared cache

*Answered · `1.0.0-rc.5`*

- **Need** — the NuGet configuration a pre-test writes names the candidate's feed and no package folder. The
  tooling's own restore passes its package folder, but a build that restores with that configuration outside the
  tooling uses the machine's shared cache, where the candidate then stands under its release's version. The
  configuration names the pre-test's package folder as its `globalPackagesFolder`.
  - The case: a pre-test's build restored five candidate packages into the shared cache. A later take of the
    release, which kept one of them at that version, restored the cached candidate, so its lock files recorded the
    candidate's hash, and CI's restore from nuget.org failed with NU1403. The two builds differed only in their build
    stamps.
  - Meanwhile the project that asked restored its lock files into a clean folder.
  - Done when the configuration names the pre-test's package folder. A probe showed a restore with it put the
    package there, where without it the package went to the shared cache.
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as [Individual package
  versions](../README.md#individual-package-versions) and the requesting skill set out.

## 31. A file a probe puts in place takes the current time, so an incremental build compiles it

*Answered · `1.0.0-rc.5`*

- **Need** — [Verification](verification.md) and the verifying skill ask for a fix proven in a small probe, and
  say nothing of a file's time. An incremental build, as MSBuild's, compiles an input only where it's newer than its
  outputs. A probe that compares two versions of a file by copying each into place, through a copy that keeps the
  source's time, as `Copy-Item` and `cp -p` do, leaves the second version older than the build, so the run uses the
  earlier build and passes or fails for the wrong code. A tool that finds changed files by time and size, then builds
  incrementally, reports such a file as changed and leaves it uncompiled. A probe that swaps a file or puts one back
  gives it the current time, through a copy that doesn't keep the source's time or by setting its time afterwards. A
  tool that finds changes by time and builds incrementally gives a changed file dated before its last build the
  current time first.
  - The case: four runs of a probe that swapped a file's versions were invalid before it was noticed. In a minimal
    app, `Program.cs` changed to print "second", with a one-hour-old time put on it, built and printed "first". Given
    the current time, it printed "second".
  - Meanwhile the project that asked keeps its own fix: its check loop records when its build ended, and gives each
    changed file dated before then the current time.
  - Done when [Verification](verification.md) or the verifying skill states the rule.
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as [A failure](verification.md#a-failure) sets out.

## 30. A visible run keeps the windows it opens within the screen's work area

*Answered · `1.0.0-rc.5`*

- **Need** — [Verification](verification.md) and the verifying skill ask for a change's walk and a check loop
  in a visible browser, and say nothing of where its windows stand. A run that opens a browser context for each
  check, as a Playwright suite does, opens a window for each. Chromium places each new window a step below and to the
  right of the last, so a run of a few dozen checks carries its windows off the screen, where the person watching
  can't see them. Windows' own placement, which WebKit's windows on Windows take, wraps within the screen. A visible
  run keeps each window it opens within the screen's work area: as each Chromium page opens, it maximizes the page's
  window through the DevTools protocol, `Browser.getWindowForTarget` and then `Browser.setWindowBounds` with the
  window state maximized. The page keeps the viewport its context emulates, and the system, which knows the work
  area, sizes the window. The page's `screen.avail*` reports the emulated viewport, so it can't size the window.
  - The case: a project's check loop, run visible, opened dozens of windows cascading off a 3440 by 1392 work area. A
    probe of 12 contexts measured the windows' tops at 10, 20 and on to 120 pixels, one step further each. After the
    fix, every window stands within the work area, maximized.
  - Meanwhile the project that asked keeps its own fix.
  - Done when [Verification](verification.md) or the verifying skill states that a visible run keeps its
    windows within the screen, with that mechanism or its rule.
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as [The browser walk](verification.md#the-browser-walk)
  sets out.

## 29. Each change and each batch pass their computed affected set before CI

*Answered · `1.0.0-rc.5`*

- **Need** — [Verification](verification.md),
  [Landing several agents' work](agents.md#landing-several-agents-work) and the orchestrating skill say:
  - before an agent lands, it passes its whole computed affected set, integration tests included, and after its rebase
    onto the integration branch it passes that set again wherever the rebase brought anything in, as the step "It runs
    its checks again where the rebase changed what they read" already says;
  - the rules file an orchestrator writes names the affected set's command, never a list of checks, where the
    orchestrating skill asks it to hold "the checks each kind of change runs, filtered";
  - once every agent has landed, the orchestrator passes the affected set on the combined result, counted from the
    batch's starting commit, on the machine, and fixes its failures there. The batch is then pushed once, and `dev`
    moves only once CI's full gate passes on that exact commit. Verification keeps broad runs off the machine today,
    since one would hold the machine every agent needs, and this one runs after the agents have finished;
  - a constraint, such as disk, time or the machine's load, is reported, never answered by narrowing a check;
  - a failure that shows only in CI is explained: why it can't be reproduced locally, the diagnostics added, and a
    deterministic reproduction wherever one can be made. An intermittent failure that can't be reproduced stays open,
    whatever later runs show;
  - CI's gates run independent checks apart, each going on after another fails, and skip a check whose prerequisite
    failed, where today the stages stop at the first failure, so one run shows one defect;
  - a run's budget holds its time too, and a check that nears its time limit warns;
  - [request 28](#28-agents-landing-on-a-moving-integration-branch-verify-their-own-work-once)'s other points stand:
    an agent's forced failures are proven once, before it lands; agents start only as far as the run slots carry
    them; and a report's open items beyond the approved work go to the maintainer's list.

  The case: a product's integration branch over one day: 15 CI runs, 8 failed and 2 cancelled.
  - Five failures were defects the change's own affected set finds in minutes: a missing translation, a schema test
    missing a new table, a migration test a later migration broke, two tests of every role and every address, and a
    misordered `using` directive. The agents' rules had replaced the affected set with a list chosen to save disk, and
    let a clean rebase go unchecked.
  - The integration branch was pushed after every landing, so newer pushes cancelled runs in progress, one after 57
    minutes.
  - The gate stopped at its first failing step, so a run that failed on the translation hid the schema test's failure
    until the next run, 47 minutes later.
  - A sixth failure was the slowest suite reaching its time limit on a slow runner.
  - Why: a defect found on the machine costs minutes, and the same defect found by CI costs a run to find and another to
    confirm. The integration run stays the check of what the affected sets miss: the interactions between changes, and
    the faults that show only under CI's load. The project that asked follows this cycle meanwhile, so nothing waits on
    the answer.
- **Acceptance** — a release's verification and landing guidance says so.
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as [Landing several agents'
  work](agents.md#landing-several-agents-work) and [The full gate in CI](verification.md#the-full-gate-in-ci)
  set out.

## 28. Agents landing on a moving integration branch verify their own work once

*Answered · `1.0.0-rc.5`*

- **Need** — [Landing several agents' work](agents.md#landing-several-agents-work) and the orchestrating skill
  say:
  - after a rebase onto the integration branch, an agent runs again only the checks that read a file the rebase
    brought a conflict into, and leaves a clean rebase to the integration run, which checks the combined result. The
    step "It runs its checks again where the rebase changed what they read" reads as a rerun after every rebase that
    brings in a change near the agent's work;
  - an agent proves its forced failures once, before it lands, and never again after a rebase;
  - the orchestrator starts agents only as far as the run slots carry them, since an agent beyond them waits for a
    slot;
  - a report's open items that aren't defects in the approved work go to the maintainer's list, never into another
    agent round;
  - the gate's whole-tree checks that take seconds, such as a format check, run before an agent lands, since CI's
    gate starts with them.

  The case: a product's release candidate, built by nine agents on one machine with six run slots, landing on one
  integration branch.
  - Each agent rebased three or four times as others landed, and ran its checks again each time, 30 to 40 minutes a
    pass.
  - Agents waited 40 minutes or more for a slot.
  - The orchestrator sent agents back for further rounds, some beyond the approved design.
  - A misordered `using` directive from one landing failed a whole CI run at its first step.
  - Why: the integration run exists to check the combined result, so checking each agent's work again after every clean
    rebase repeats that check once for each landing, on the machine the agents share. The project that asked gives its
    agents these rules meanwhile, so nothing waits on the answer, and it may be answered with [request
    26](#26-one-feature-built-in-stages-runs-its-independent-stages-side-by-side-and-verifies-them-once).
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as [the
  decision](decisions.md#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository)
  sets out. [Landing several agents' work](agents.md#landing-several-agents-work) and the orchestrating skill
  say it. An agent proves each forced failure once, before it lands, and runs the whole-tree checks that take seconds
  before it lands. A session starts agents only as far as the run slots carry them, and an open item of a report that
  isn't a defect in the approved work goes to the maintainer's list.
  - Withdrawn in part, on December 23, 2026, by the project that asked, in
    [request 29](#29-each-change-and-each-batch-pass-their-computed-affected-set-before-ci): an agent running again
    after a rebase only the checks a conflict reached. An agent runs its checks again where the rebase changed what they
    read, as before. The other points stand.

## 27. A release whose packages a registry accepted passes, however long the registry takes to list them

*Answered · `1.0.0-rc.4`*

- **Need** — `actions/publish-packages` passes a release whose packages nuget.org accepted, where nuget.org takes up
  to an hour to list them. It still fails where nuget.org refuses a package, or doesn't list one within that hour.
  - The case: a product's release pushed its 18 packages to nuget.org, and nuget.org accepted each. The action then
    asked nuget.org for the first package's listing, over its waits of 5 to 320 seconds, and failed as the lookup's
    ten minutes ended, naming the packages nuget.org didn't list yet. nuget.org listed all 18 packages 51 minutes
    after the pushes, and the publication, run again for the same tag, passed.
  - Why: a release whose packages are accepted and correct fails, and someone has to notice, wait for nuget.org and run
    it again. The lookup's waits were set to cover as long as nuget.org takes to list a package it accepted, and
    nuget.org's validation and indexing can take most of an hour.
- **Answered in** — [`1.0.0-rc.4`](../CHANGELOG.md#100-rc4), as [the
  decision](decisions.md#request-27-goes-into-100-rc4-as-a-correctness-defect) sets out. A registry lookup for a version
  the registry accepted, in `actions/publish-packages`' check after its pushes and after a push answered as a duplicate,
  waits up to an hour for the listing, its waits growing to five minutes and repeating until the hour ends, as
  [Publication](proposals/package-versions-design.md#publication) sets out. Every other lookup keeps its ten
  minutes, and a lookup's failure names the seconds its deadline had. Tests on a recorded clock find a version listed
  past ten minutes, fail one never listed at the hour, and end a lookup that expects no accepted version at ten minutes.

## 26. One feature built in stages runs its independent stages side by side and verifies them once

*Answered · `1.0.0-rc.5`*

- **Need** — the orchestrating skill and [Agents](agents.md) say how to plan one feature built in stages that
  depend on each other:
  - the session finds which stages build on another stage's code, and starts an agent at once on each stage that
    doesn't, each on a branch of its own;
  - each agent writes its stage's code and tests first, then runs them once and fixes them until they pass;
  - the stages are integrated and run together, and fixed until the combined run passes;
  - one independent review covers the combined change, with focused tests on its sensitive paths;
  - the records are written last;
  - an estimate follows the pace the project's history measures, never a padded guess for each item.

  [Agents](agents.md) starts agents on a large independent feature and on a list of fixes, and lets related
  changes share a verification cycle. Its defaults, working directly, at most two agents, and a review before a risky
  change lands, lead a session to build one stage after another, each with its own run, review and fixes.
  - The case: a security feature of ten stages, in dependency order. Built one at a time, each of its first two stages
    took about three and a half hours, an hour or more of it the stage's review and the fixes it found. Five of the
    remaining stages read nothing of each other's code.
  - Why: stages that read nothing of each other's code wait on each other's runs and reviews. The project that asked
    works this way meanwhile, on its maintainer's word and with more agents approved.
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as [the
  decision](decisions.md#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository)
  sets out. [A feature built in stages](agents.md#a-feature-built-in-stages) and the orchestrating skill say
  how. The stages that build on no other start at once, as far as capacity carries, each on a branch of its own. Each
  agent writes its code and tests first and runs them once. The stages run together in the integration run, one
  independent review covers the combined change, and the records are written last. An estimate follows the pace
  `Measure-WorkTime` measures. More agents than the session's capacity still wait for the maintainer's word.

## 25. A pre-test's package folder keeps its paths within Windows' limit in a snapshot worktree

*Answered · `1.0.0-rc.4`*

- **Need** — `Update-ProductRelease` restores a candidate into a package folder whose files' paths stay within
  Windows' 260-character limit where the consumer runs it in a snapshot worktree under its `.sandbox/worktrees`, as
  [How a consumer tests a candidate](requesting.md#how-a-consumer-tests-a-candidate) has it do. Where a path would
  pass the limit, the command fails and names the path, rather than leaving the failure to the build that follows.
  The command restores into `<Path>/.sandbox/packages/<version>/<digest>`, which in a snapshot worktree nests a second
  `.sandbox` inside the first.
  - The case: a consumer's pre-test of a product's `1.0.0-rc.3`, in a snapshot worktree, restored a package whose
    assembly's path reached 274 characters. The restore passed, and the build failed with MSB3106 from
    `ResolveAssemblyReference`. The same folder in the consumer's main checkout gives 245 characters, and its gate
    passed against a folder of its own whose path is 228.
  - Why: a pre-test the rules call for fails on a path the consumer's own files don't set.
- **Answered in** — [`1.0.0-rc.4`](../CHANGELOG.md#100-rc4), as [the
  decision](decisions.md#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed)
  sets out. `Update-ProductRelease` restores a pre-test into a folder of the `.sandbox/packages` of the consumer's
  main working tree, one for each consumer and build of the candidate, so a snapshot worktree's depth stays out of its
  paths, as [How a consumer tests a candidate](requesting.md#how-a-consumer-tests-a-candidate) sets out. On
  Windows, a restore that leaves a path past 259 characters fails, naming the package, the path, its length and the
  limit. `Remove-Leftover` keeps the folder while its consumer's worktree is there and no later pre-test of that
  consumer replaced it. A test restores the request's
  case, 274 characters in the earlier layout, from a deeply nested snapshot worktree, from two worktrees at once and
  for a candidate cut again at one version. On the .NET SDK 11.0.101 with long paths off, MSBuild accepts a path of
  259 characters and fails at 260 with MSB3106.

## 24. A release candidate before a project's first stable release breaks wherever a better design calls for it

*Answered · `1.0.0-rc.4`*

- **Need**
  - A project's maintainer decides once, in the project's decision record, that until its first stable release a
    release candidate takes every break that makes a better design and keeps
    [Breaking changes](versions.md#breaking-changes). That standing decision is the maintainer's explicit
    decision each such break needs. [Stages](versions.md#stages) has a release candidate take a break as the
    exception, on the maintainer's explicit decision.
  - Package validation checks each package against the release before it from the project's first release candidate
    on. A deliberate break passes it through the package project's `CompatibilitySuppressions.xml`, committed with the
    change and its changelog line. [The NuGet rules](packages.md#nuget) check against the release before it from
    the first stable release on.
  - The case: a probe on the .NET SDK 11.0.101 showed:
    - a removed member fails the pack, as CP0002;
    - `-p:ApiCompatGenerateSuppressionFile=true` writes the file, and the pack then passes;
    - an accidental break beside the suppressed one still fails;
    - the next release, packed against the release that carried the break, fails with "Unnecessary suppressions
      found", so the file goes in the first change after that release;
    - the validator didn't flag an interface member that lost its default implementation, so the changelog and the
      review stay the record of a break.
  - Why: before the first stable release, a better design costs each consumer one migration, while a worse one costs
    every consumer until the next major version.
- **Answered in** — [`1.0.0-rc.4`](../CHANGELOG.md#100-rc4), as [the
  decision](decisions.md#a-standing-decision-can-approve-the-breaks-before-a-first-stable-release-and-packages-can-be-validated-from-the-first-release-candidate)
  sets out. A project's maintainer may record a standing decision that its release candidates before its first stable
  release take deliberate breaks, which is the explicit decision each of them needs, as [A standing decision before the
  first stable release](versions.md#a-standing-decision-before-the-first-stable-release) sets out. Validating
  packages from the first release candidate is a compatible addition, recommended for a project that publishes NuGet
  packages and required of none, as [Validating from the first release
  candidate](packages.md#validating-from-the-first-release-candidate) sets out. A probe on the .NET SDK 11.0.101
  confirmed the request's case, and found three more steps an adopting project takes:
  - the comparison pack, and a package that declares it has no previous version, permit unnecessary suppressions,
    since without a baseline every baseline suppression fails as unnecessary. Any other pack without a baseline fails,
    so a missing baseline never passes as a pack without one;
  - the comparison pass takes no baseline, since its assemblies' version, 0.0.0.0 where the project doesn't set it,
    fails validation against one as CP0003;
  - validation runs again on every pack, since the SDK reruns it only where the package's inputs or its suppression
    files changed, and reuses its result where only the baseline did.

## 23. A consumer's test of a .NET tool candidate runs that candidate

*Answered · `1.0.0-rc.4`*

- **Need** — a consumer's test of a candidate that is a .NET tool runs the candidate it was given, and the
  consumer's take after the round runs the published package.
  [How a consumer tests a candidate](requesting.md#how-a-consumer-tests-a-candidate) has the consumer restore the
  candidate into a package cache of its own, which doesn't reach a local tool. .NET resolves a local tool through a
  cache of the machine's own, `~/.dotnet/toolResolverCache`. It maps each tool's package and version to the path a
  restore found it at, and trusts that path without checking it.
  - The case: a candidate replaced at the same version after its first round was restored into a new package cache
    for its retest. `dotnet tool restore` reported success and restored nothing, and the tool ran the first round's
    build. After the release, a restore and a reinstall still found the first round's removed folder, until that
    version's element was removed from the tool's entry in the resolver cache. A candidate installed into a tool path
    of its own, through `dotnet tool install --tool-path`, ran the replacement.
- **Answered in** — [`1.0.0-rc.4`](../CHANGELOG.md#100-rc4), as [the
  decision](decisions.md#100-rc4-closes-its-scope-with-the-shared-runners-and-requests-23-and-25-and-starts-once-theyve-landed)
  sets out. A consumer installs a candidate's tool with `Install-CandidateTool`, as [How a consumer tests a
  candidate](requesting.md#how-a-consumer-tests-a-candidate) sets out. It installs the exact package and version from
  the candidate's feed through `dotnet tool install --tool-path`, into a folder of its own for each consumer, feed and
  tool, checks the installed package against the feed's file, and returns the executable to run. A tool installed by its
  path reaches neither the tool manifest nor the tool resolver cache, so a build cut again at the same version runs as
  itself, and so does the published package after the round. A producer under [`single`
  versioning](versions.md#individual-package-versions) gives the folder its `dotnet pack -o` fills as the feed. A
  test runs the request's sequence with three builds at one version, the published one, a candidate and its replacement,
  each printing which it is.

## 22. A release candidate takes compatible additions

*Answered · `1.0.0-rc.4`*

- **Need** — a release candidate takes compatible additions as well as compatible fixes: new components, new
  compatible APIs and new optional parameters. Nothing breaks the contract before the next major version, and the
  stable release adds nothing beyond what a release candidate exercised.
  [Stages](versions.md#stages) has a release candidate change only by compatible fixes.
  - The case: a component a host asked for waits, under that rule, for the minor release after the stable one, where
    its project's next release candidate could carry it.
- **Answered in** — [`1.0.0-rc.4`](../CHANGELOG.md#100-rc4), as [the
  decision](decisions.md#a-break-is-deliberate-and-a-release-candidate-takes-one-only-on-the-maintainers-decision) sets
  out. A release candidate takes compatible additions, each held to the same promise from the release candidate that
  adds it, and the stable release adds nothing beyond its release candidates, as [Stages](versions.md#stages) sets
  out. It departs from the request in one point: a release candidate takes a break too, on the maintainer's decision and
  with its migration, as [Breaking changes](versions.md#breaking-changes) sets out, where the request had nothing
  break the contract before the next major version. `1.0.0-rc.4` carries three.

## 21. A candidate's gate runs what its change reaches

*Answered · `1.0.0-rc.5`*

- **Need** — a push to `candidate` filters its jobs the way a scheduled run does, and the release command and the
  release check accept that run for a tag. The change is counted from the newest commit the candidate holds that the
  full gate passed on, and a job the change doesn't reach counts as passed. The packages a release publishes are still
  built from the candidate's own commit.
  [Within a run, each job runs where its change reaches it](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#within-a-run-each-job-runs-where-its-change-reaches-it)
  has a push to `candidate` reach every job.
  - The case: a one-line fix to a deployment's setting, landed after a candidate's full gate passed, ran the whole
    gate again before the tag, about 44 minutes, though it reached few of the project's checks.
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as
  [A candidate runs what its change reaches](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#a-candidate-runs-what-its-change-reaches)
  sets out. `actions/reach`'s `full-branches` defaults to `integration/** release/**`, so a push to `candidate` counts
  from the newest commit the candidate holds that the workflow passed on, such as the integration run that landed it
  where the landing didn't rebase it, and runs the jobs that change reaches. The full gate runs where the workflow never
  passed on a commit the candidate holds, and where the change changes the workflow. The jobs that pack a release's
  packages and record the gate run on every push to `candidate`, and where a project publishes packages, the release
  refuses a run that kept none.

## 20. A follow-up goes to the agent that did the work

*Answered · `1.0.0-rc.7`*

- **Need** — work an agent left, and a defect it found beside its items, go back to that agent, whose context is
  warm, unless the follow-up needs a reading that isn't anchored on its own. A fresh agent spends 15 to 20 minutes
  reading the rules, skills and code before its first edit.
  [An agent does only its part](agents.md#an-agent-does-only-its-part) has another agent investigate a failure
  outside an agent's items.
  - The case: a project spent a fresh agent's start on the leftovers of an agent that had just reported.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7), as [An agent does only its
  part](agents.md#an-agent-does-only-its-part) sets out.

## 19. A filtered check run builds once, and starts its hosts from that build

*Answered · `1.0.0-rc.7`*

- **Need** — a run filtered to some checks builds once, and publishes only what its selected checks read as
  published files. It starts its hosts from that build, rather than publishing every host before its first check.
  [The inner loop](verification.md#the-inner-loop) has a filtered run build, pack and publish only what its
  checks need.
  - The case: a project's chart checks in two runtimes went from four minutes of building and publishing to about
    one.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7), as [The inner loop](verification.md#the-inner-loop) sets
  out.

## 18. A build outside CI stamps nothing that changes with each commit

*Answered · `1.0.0-rc.7`*

- **Need** — a build that stamps the commit, such as .NET's source revision in every assembly, leaves every project
  out of date after any commit, so the incremental build compiles everything again. The commit is stamped only in
  CI's builds, where the stamp is read.
  - The case: a project's build after a commit that changed nothing it compiles went from a full compile of its
    solution to 50 seconds.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7), as [The inner loop](verification.md#the-inner-loop) sets
  out.

## 17. A batch of fixes is proven in two builds

*Answered · `1.0.0-rc.7`*

- **Need** — [A fix runs in minutes](verification.md#a-fix-runs-in-minutes) proves each fix by its own probe,
  failing before the fix and passing after it, so a batch of fixes pays two builds for each fix. A batch is proven in
  two builds:
  1. The batch's fixes and their tests are written first.
  2. One build, and one run of every new test through one filter, in which each passes.
  3. Every fixed source put back as it was before the batch, one build more, and the same run, in which each new test
     fails for its finding's reason.

  A single test is isolated only where the batch shows something unexpected, and each fix is still committed on its
  own.
  - The case: a project's agents, with 6 to 12 fixes each, went from two builds for each fix to two for each batch,
    and each new test was still seen failing before its fix.
- **Answered in** — [`1.0.0-rc.7`](../CHANGELOG.md#100-rc7), as [A fix runs in
  minutes](verification.md#a-fix-runs-in-minutes) sets out.

## 16. A release publishes only the packages that changed

*Answered · `1.0.0-rc.3`*

- **Need** — a release publishes every package at the release's version, and a dependency on the same project's
  package names that version, as [Packages](packages.md#dependencies) sets out. So every release looks like a new
  release of every package. A tool that records the release it was built against has to follow releases that changed
  nothing it uses. A project keeps one product version, and each package carries the product version of the most
  recent release that changed it.
  - A release publishes a package whose fingerprint changed. The fingerprint is a hash over the package's entries,
    packed at the fixed version `0.0.0-fingerprint` with no commit stamped.
  - Under a pre-release, it also publishes each package that pins a published one exactly. At a stage change, it
    publishes each package still at a pre-release of the stage it leaves.
  - A candidate that publishes nothing and promotes no stage is refused. A project without packages is released by its
    tag, as before.
  - Each release's manifest lists its complete package set, with versions and fingerprints. The candidate's full gate
    writes it, and the release check verifies it.
  - A consumer command sets a consumer's references from a manifest, and pins the product's packages the consumer
    resolves through another.
- **Evidence** — the design: the asking project wrote the whole design: fingerprints, propagation, dependency floors,
  the candidate's two passes, verification, publication, and adoption by each project.
- **Answered in** — [`1.0.0-rc.3`](../CHANGELOG.md#100-rc3), as [the design](proposals/package-versions-design.md) sets
  out.

## 15. The tooling computes a change's affected set, and the gate skips a check whose inputs are unchanged

*Answered · `1.0.0-rc.5`*

- **Need** — two commands in the tooling.
  - One maps the files a change touches, through the project references, to the test projects and test classes they
    reach. A change inside one module's folder reaches that module's tests and the architecture tests. A change to a
    shared starting point, such as the service registration, the host's startup or the test support code, reaches
    every test project that uses it.
  - One runs the fast gate's fixed checks and that affected set. It records each check's pass against a hash of what
    the check reads, and skips a check whose inputs match a recorded pass, as [the gates](verification.md#the-gates)
    allow.
  - The case: a project chose by hand the test classes each change reaches. Two of its integration runs failed on test
    classes its narrow runs hadn't chosen, each found after a round trip of 15 to 20 minutes through CI. The affected
    set would have run those classes on the machine in minutes.
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as [the design](proposals/affected-set-design.md) sets
  out. `Get-AffectedSet` maps a change's files to the checks they reach, through `everyCheck`, a check's paths,
  .NET project references narrowed to module folders, or a select command. `Invoke-AffectedSet` runs the fixed checks
  and that set, records each pass against a SHA-256 hash of what the check reads and its configuration, and skips a
  check whose inputs match a recorded pass.

## 14. A change set too wide for one machine lands through an integration branch

*Answered · `1.0.0-rc.5`*

- **Need** — a session working alone lands a change on `dev` once its
  [affected set](verification.md#the-affected-set) passes on the machine, and a change that reaches everything
  has the full gate as its affected set. Where a change reaches nearly every check, its affected set holds a run slot
  for most of an hour and finds what the full gate in CI finds.
  - The case: a stylesheet fix to one shared component reached 124 of a project's 129 browser check classes. Its
    affected set ran 2,252 rows in 40 minutes on one machine. CI's sharded full gate checked it, with two other change
    sets, in 18 minutes.
  - The rule asked for: a project names a limit on what its affected set runs on one machine. A change set past that
    limit, or one that reaches every check, runs three things where it's made: its targeted checks, the probe that
    proves its fix, and the fast gate. It then lands as commits on an integration branch. That branch's
    [integration run](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#the-integration-run) is its broad run, and `dev` moves only once that run
    passes.
- **Answered in** — [`1.0.0-rc.5`](../CHANGELOG.md#100-rc5), as [the design](proposals/affected-set-design.md) sets
  out. A project's check map names a `limit` for a check, and an `integration` check for one the machine can't run. A
  change that reaches a limited check whole or past its limit, or reaches an integration check, is wide, and
  `Get-AffectedSet` names the check that made it so and why. A wide change runs its targeted checks, its probe and the
  fast gate where it's made, then lands on an integration branch, whose integration run is its broad run, as [A wide
  change lands through an integration branch](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.5/docs/verification.md#a-wide-change-lands-through-an-integration-branch)
  sets out.

## 13. The rulesets command finds a ruleset its `-Apply` made holding

*Answered · `1.0.0-preview.22`*

- **Need** — GitHub leaves a rule's boolean parameter out where it's false, its default, so it returns the Promotion
  ruleset's update rule as `{"type": "update"}`. The rulesets command read the missing
  `update_allows_fetch_and_merge` as unset, which differs from the definition's false. A run without `-Apply` straight
  after `-Apply` reported Promotion as differing and failed, and the automation sync command wrote the ruleset again
  on every run. A run without `-Apply` after `-Apply` finds every ruleset holding.
- **Answered in** — [`1.0.0-preview.22`](../CHANGELOG.md#100-preview22). The rulesets command reads a boolean parameter
  GitHub leaves out as false, so a rule GitHub stores at its defaults holds, and one set to true still differs.

## 12. The documents' check reads only what git doesn't ignore

*Answered · `1.0.0-preview.20`*

- **Need** — `Test-DocumentLink`, and so [`actions/documents`](../README.md#the-checks), reads each Markdown document
  the file system holds under the root, past the folders its `-Exclude` names, so it enters a folder git ignores that
  `-Exclude` doesn't name. In a project's own checkout, it reads an agent's worktree that `.git/info/exclude` ignores,
  such as one under `.claude/worktrees/`, and counts that worktree's documents beside the project's: a stale
  worktree's broken link fails the project's documents check. The check reads the documents git tracks, and the
  untracked ones it doesn't ignore, so it reads what a commit of the checkout would hold. Meanwhile a project can name
  the folder in its `-Exclude`, which matches a folder's name, such as `worktrees`, and skips every folder of that name.
- **Answered in** — [`1.0.0-preview.20`](../CHANGELOG.md#100-preview20). Where the root is in a git working tree,
  `Test-DocumentLink` reads the documents `git ls-files` lists, tracked and untracked alike, past what git ignores, and
  still past the folders `-Exclude` names. A root its repository ignores is read as a folder of its own, and a root that
  holds no Markdown document fails the check.

## 11. A dispatched run leaves a candidate's push run to finish

*Answered · `1.0.0-preview.19`*

- **Need** — a workflow's concurrency group is its ref's, as
  [A newer run cancels the one it supersedes](verification.md#a-newer-run-cancels-the-one-it-supersedes) sets
  out, so a run dispatched on `candidate`, or on a long-term line's branch, while the push run there is in progress
  cancels it. The dispatched run passes the same checks, but the release needs the full gate passed on a push to that
  branch, and the packages kept by that run alone: the release command and the release check find a cancelled push
  run and no packages for the commit. Pushing again changes nothing, since the branch is already at the commit.
  Re-running the cancelled push run, which keeps its event, is the way out. A run dispatched there leaves the push
  run in progress to finish.
- **Answered in** — [`1.0.0-preview.19`](../CHANGELOG.md#100-preview19). A workflow's concurrency group is its event's
  and ref's, `${{ github.workflow }}-${{ github.event_name }}-${{ github.ref }}`, as [A newer run cancels the one it
  supersedes](verification.md#a-newer-run-cancels-the-one-it-supersedes) sets out, so a run cancels only an older
  run of the same event on the same ref.

## 10. The SDK taker's commit moves only the lock files the patch moves

*Answered · `1.0.0-preview.18`*

- **Need** — a commit that changes a version a lock file records, such as a project's own version, can leave the
  project-reference lines of its `packages.lock.json` files naming the old version, since a locked restore accepts
  them. The restore [`actions/sdk-locks`](../actions/sdk-locks/action.yml) runs on the taker's branch evaluates every
  package afresh and rewrites them. The taker's first commit then fails its integration run for lock files the SDK
  patch didn't move, and the run repeats with them in the commit. The taker's commit carries what the patch moves,
  and its first run passes where the patch moves no lock file.
- **Answered in** — [`1.0.0-preview.18`](../CHANGELOG.md#100-preview18).
  [`actions/sdk-locks`](../actions/sdk-locks/action.yml) restores, evaluating every package afresh, on every
  branch, and on any branch but the taker's, with the pinned SDK, it fails the run where a lock file moves, naming the
  files and keeping them as the artifact `sdk-locks`. A commit that leaves the lock files out of step fails where it's
  made, so the taker's commit carries only what the patch moves. The [SDK taker](../README.md#the-sdk-taker)'s
  requirements say how a project keeps its lock files in step.

## 9. `actions/sdk-locks` restores on the taker's branches alone

*Answered · `1.0.0-preview.18`*

- **Need** — [`actions/sdk-locks`](../actions/sdk-locks/action.yml) restores on every branch whose name starts with
  `integration/sdk-`, so a project's own integration branch, such as `integration/sdk-taker`, is restored as the
  taker's and fails for lock files no SDK patch moved. It restores on the taker's branch `integration/sdk-<version>`
  alone, as its description says.
- **Answered in** — [`1.0.0-preview.18`](../CHANGELOG.md#100-preview18).
  [`actions/sdk-locks`](../actions/sdk-locks/action.yml) restores only where the branch's name holds a
  released SDK version, `integration/sdk-<major>.<minor>.<patch>`, the version the taker takes. The
  [SDK taker](../README.md#the-sdk-taker)'s removal of its superseded branches reaches branches of that form alone, so
  a branch made from the taker's commit under another name stays.

## 8. The SDK taker leaves no other pin of the SDK behind

*Answered · `1.0.0-preview.17`*

- **Need** — a project can pin the SDK a second time outside `global.json`, such as a Dockerfile's
  `FROM mcr.microsoft.com/dotnet/sdk:11.0.100`. The taker moves `global.json` alone, and where CI never builds that
  image, its commit passes the integration run and lands. The next image build then fails, since the image's SDK is
  older than the pin and no `rollForward` rolls back. The taker moves every pin of the SDK, or fails the take where one
  would be left behind.
- **Answered in** — [`1.0.0-preview.17`](../CHANGELOG.md#100-preview17). The [SDK taker](../README.md#the-sdk-taker)
  fails a repository's take where a Dockerfile, a Containerfile, a compose file or a `devcontainer.json` on `dev` names
  the SDK's image at a fixed patch. Such a file takes the image's tag as a build argument read from `global.json`, so
  `global.json` stays the SDK's only pin. The taker leaves the image alone, since a commit moving it would land an image
  CI may never build.

## 7. The SDK taker's commit carries the lock files the patch moves

*Answered · `1.0.0-preview.15`*

- **Need** — a patch of the .NET SDK can move a project's lock files as well as its pin. The web SDK references
  `Microsoft.AspNetCore.App.Internal.Assets` at the runtime patch the SDK carries, so 11.0.100 to 11.0.101 moves that
  entry in `packages.lock.json` from 11.0.0 to 11.0.1. A project's CI restores in locked mode, so the taker's commit of
  `global.json` alone fails its integration run with a lock out of step. The taker's commit carries every lock file the
  patch moves, and its integration run passes.
- **Answered in** — [`1.0.0-preview.15`](../CHANGELOG.md#100-preview15), and for a checkout below the workspace's root
  in `1.0.0-preview.16`. [`actions/sdk-locks`](../actions/sdk-locks/action.yml), in the project's full workflow,
  restores with the patch on the taker's branch, and where that moves a lock file, keeps the moved lock files as an
  artifact and fails the run. The [SDK taker](../README.md#the-sdk-taker) makes its commit again with them, and the run
  repeats. The project's restore runs only in its own CI, never beside the taker's token. A workflow that checks the
  repository out below the workspace's root, beside other checkouts, names that folder as the action's `path`.

## 6. The SDK taker reads the pin from the `global.json` a project keeps it in

*Answered · `1.0.0-preview.15`*

- **Need** — a project can keep its SDK pin in a `global.json` below the repository's root, such as
  `nuget/global.json`, where a `global.json` at the root would reach its NuGet package as content. The taker reads and
  commits only the root's `global.json`, so it takes no patch into such a project. The taker takes a patch into the
  `global.json` that holds the project's pin, through an integration run.
- **Answered in** — [`1.0.0-preview.15`](../CHANGELOG.md#100-preview15). The [SDK taker](../README.md#the-sdk-taker)
  reads every `global.json` on `dev`, at any depth, and moves the pin in each that pins a released SDK, in its one
  commit. Files that pin different released versions fail the take, so a stray pin shows at once.

## 5. Each new .NET SDK patch reaches `dev` through an integration run

*Answered · `1.0.0-preview.14`*

- **Need** — a project that pins its .NET SDK exactly in `global.json` stops building on a machine that takes
  Microsoft's updates, since a new patch replaces the one before it within its feature band. Once a day, for each such
  project, a scheduled workflow reads Microsoft's release feed for the pinned channel. Where a newer patch of the
  pinned feature band exists, it commits the bump on an integration branch of its own, lets the project's full
  workflow run there, and fast-forwards `dev` once that run passes. A run that fails leaves `dev` alone and is
  reported as the CI watcher reports a failed run.
- **Answered in** — [`1.0.0-preview.14`](../CHANGELOG.md#100-preview14). The [SDK taker](../README.md#the-sdk-taker)
  does this in each repository its GitHub App is installed in. It commits the bump through GitHub's API, which signs it,
  and lands it with the App's bypass of the rulesets that ask `dev` for a pull request, which the [rulesets
  command](../README.md#the-rulesets-command) checks with `-TakerApp`.

## 4. `Start-VisibleRun` records the command's own exit code

*Answered · `1.0.0-preview.12`*

- **Need** — `Start-VisibleRun` wrote to its exit file the exit code of the PowerShell that ran the command, which
  reported only whether the command's last statement succeeded. A command whose real exit code was 3 wrote 1 where a
  native command ran last, and 0 inside `Invoke-HeavyRun`, so a failed build or test held in a run slot read as
  passed.
- **Answered in** — [`1.0.0-preview.12`](../CHANGELOG.md#100-preview12). The exit file holds the command's own exit
  code: the one it exits with, otherwise the code of the last native command or script it ran where that isn't 0, inside
  `Invoke-HeavyRun` too, and otherwise 1 where its last statement failed or a terminating error stopped it.

## 3. CI runs what's new, at the cost a project sets

*Answered · `1.0.0-preview.11`*

- **Need**
  - A scheduled run skips a commit it already checked, whether that run passed or failed, while a newer commit still
    counts from the last that passed. The nightly run counted from the last commit it passed on, so a failing commit
    ran again every night until `dev` moved. A cancelled run, or one that failed in the infrastructure, may be
    retried once.
  - [What CI runs, and when](verification.md#what-ci-runs-and-when) states these rules:
    - a check whose input changes outside the repository keeps a schedule of its own;
    - each project sets its schedule's period, nightly by default;
    - a failure is reproduced on the machine before CI is dispatched for it, and a dispatch is repeated only for an
      intermittent failure or an infrastructure failure;
    - a run's billable minutes are measured before it's cut, and a run is made cheaper before it checks less;
    - the organization's Actions budget, with a ceiling that stops usage, holds the money, and a release waits where
      the ceiling stops CI.
- **Related record** — asked by three projects.
- **Answered in** — [`1.0.0-preview.11`](../CHANGELOG.md#100-preview11). `actions/reach` skips, in a scheduled run, a
  commit an earlier scheduled run failed on, and gives a run
  that was cancelled or failed in the infrastructure one retry, as
  [a schedule](verification.md#a-schedule-runs-where-its-branch-moved) runs. What CI runs, and when, states the
  schedule's period and the check with an outside input there,
  [a dispatch's reproduction and its repetition](verification.md#repetition-is-by-hand), and
  [the minutes and the money](verification.md#a-private-projects-minutes).

## 2. The documents' check is shared tooling

*Answered · `1.0.0-preview.9`*

- **Need** — the check that every document's links and anchors resolve lived in Dev-Workflows' own gate, so each
  project that wanted it ported it.
- **Answered in** — [`1.0.0-preview.9`](../CHANGELOG.md#100-preview9). The module's `Test-DocumentLink` checks every
  Markdown document's relative links and anchors, and its links into the repository at a release, and
  [`actions/documents`](../actions/documents/action.yml) runs it in CI without the module. Dev-Workflows' own gate uses
  it.

## 1. `actions/reach` counts from the commit a run checks

*Answered · `1.0.0-preview.9`*

- **Need** — a scheduled run runs the default branch's workflow, so the commit GitHub gives it is the default
  branch's tip, while a project's nightly run checks `dev`'s. `actions/reach` counted from the run's own commit, so a
  nightly run couldn't count `dev`'s change from `dev`'s last pass.
- **Related record** — asked by two projects.
- **Answered in** — [`1.0.0-preview.9`](../CHANGELOG.md#100-preview9). `actions/reach` takes the commit and the ref a
  run checks, as its `commit` and `ref` inputs, the run's
  own by default. A run that checks another commit records it, and a later run counts from the commit the last
  passing run checked, as [What CI runs, and when](verification.md#a-schedule-runs-where-its-branch-moved) sets
  out.
