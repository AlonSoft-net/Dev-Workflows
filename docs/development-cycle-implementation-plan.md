# Development cycle implementation plan

The steps that build the [development cycle design](development-cycle-design.md), in three phases that each land on
their own:

1. each project's own instructions;
2. one App and a private home for the automation;
3. releases without a promotion pull request, piloted in one library.

Each phase states what changes, how a project on an earlier release keeps working, and what shows the phase is done.
A step is marked done on its own line once it lands.

## Phase 1: each project's own instructions

Ships in `1.0.0-preview.18`, so a project can stay on the release it pins.

### What changes

1. The four skills' sources move to Dev-Workflows' `.claude/skills/`, and the README's table of instructions links
   them there. Done.
2. The working rules split into the machine rules and the project rules, by the design's
   [rule](development-cycle-design.md#the-machine-rules). The permission that names `candidate` and `main` becomes the
   design's branch-neutral wording, and the project rules name `dev`, `candidate` and `main`. Done.
3. Dev-Workflows gains its own `CLAUDE.md`, which imports its working tree's project rules. Done.
4. The install command installs the machine rules at the user level, and a release's project rules and skills into a
   project, from that release's checkout. Given a release from before this one, it installs that release's working
   rules as the project's rules, with their tooling section pointed at that release's checkout. It removes the
   user-level Dev-Workflows skills an earlier release installed, keeping a copy the user changed beside it, as
   `-Force` does. Done.
5. The README's [Adopting a release](../README.md#adopting-a-release), [The instructions](../README.md#the-instructions),
   [Installing them](../README.md#installing-them) and [Dev-Workflows' releases](../README.md#dev-workflows-releases),
   whose compatibility line stops asking each project to take every preview, change to match. So do Agents'
   [The rules and the instructions](agents.md#the-rules-and-the-instructions) and [Permissions](permissions.md), and
   the changelog says how a project moves. Done.
6. Once the release is out, the machine migrates, at the maintainer's word:
   1. Each pinned project's own session installs, in a commit of its own, the rules and skills of the release the
      project already pins.
   2. The machine rules are installed and the user-level skills removed, in one step.
   3. Every running session restarts at a clean stopping point, since a session keeps the instructions it started
      with.

### How earlier pins keep working

A project seeded from `1.0.0-preview.17` reads the rules and skills it read before, from its own repository, and its
sessions import the tooling of `1.0.0-preview.17` from that release's checkout. Its workflows and its action pins
stay as they are. Every release's tooling counts the same two run slots.

### Done when

- Fresh sessions in a project moved to `1.0.0-preview.18`, and in one left on `1.0.0-preview.17`, each run a
  Dev-Workflows skill and import the tooling, and the skill that runs and the module that loads are its own pin's.
- A heavy run in each of the two waits on the same two run slots.
- A Dev-Workflows session reads its working tree's rules.
- A session in a folder that pins no release reads the machine rules and finds no Dev-Workflows skill.

## Phase 2: one App and a private home for the automation

Starts once phase 1 has landed. A fix to the automation goes live when the automation repository's pin moves; what a
project can drop from its workflows ships in the release that follows.

### What changes

1. Until this phase lands, the SDK taker takes no new feature, and a request about it is answered here.
2. The maintainer creates the private automation repository: the scheduled workflows, the App's client ID and key, and
   the watch list. Its workflows run the scripts from a pinned Dev-Workflows commit. Departs from the design as first
   written: each project's own `dev-workflows.json` replaces the watch list, and the automation sync command writes the
   workflows, the client ID and the key, as [A project's file and the automation sync
   command](development-cycle-design.md#a-projects-file-and-the-automation-sync-command) sets out. Done.
3. An owner of each organization adds Issues write to the App, and keeps its installation on selected repositories: each
   project that pins a release, and the test repository. Departs: each installation is on all repositories, and each job
   acts only where a file takes it. GitHub refused the automation sync command's add to an installation on selected
   repositories, both through the App's device-flow sign-in and through an owner's own token, so the command names a
   project such an installation misses instead. Done.
4. The watcher moves to the shared App, with its narrower token, and the watcher's own App is deleted. Done.
5. The SDK taker restores with the new SDK in a job that holds no secret, and commits the pins and the lock files in
   one commit. Its second commit for moved lock files goes. Done.
6. The watcher keys incidents as the design sets out, finds earlier reports through the issue search, reads a window
   of 72 hours, pages through runs, issues and comments, and reports nightly failures. A command of the module reads
   the watcher's latest successful run, and the project rules' start check calls it. Done.
7. `take-sdk.yml` and `watch-ci.yml` leave Dev-Workflows' repository. The README's [CI
   watcher](../README.md#the-ci-watcher) and [SDK taker](../README.md#the-sdk-taker) describe the new home and the App's
   selected repositories, and the changelog says a project no longer needs `actions/nightly-issues`, and needs
   `actions/sdk-locks` only as the check that holds its lock files in step on its own branches, which request 10 made
   it. The taker no longer needs it on its branch. Done, with the [automation sync
   command](../README.md#set-up-automation) the departures in steps 2 and 3 call for.

### How earlier pins keep working

The SDK taker's requirements of a project, and the App each ruleset lets through, stay as they are. A project keeps
`actions/sdk-locks` as its lock-file check, and `actions/nightly-issues` until it removes it, an edit to its own
workflow that takes no release:

- On the taker's branch, `actions/sdk-locks` finds current the lock files the taker's one commit carries, and passes.
- A nightly failure in a project still running `actions/nightly-issues` is reported both there and by the watcher,
  until the project removes the step.

### Done when

- An SDK patch lands on the test repository's `dev`, pinned one patch behind, lock files included, with no one
  involved.
- A failure that lasts past 72 hours, its issue closed as acknowledged, is reported once. A recovery and then a new
  failure are reported once more.
- A schedule that stops is reported once.
- A watcher fix goes live by moving the automation repository's pin, with no Dev-Workflows release and no change in
  any project.
- A session's start check reports a watcher whose latest success is more than a day old.
- A probe first shows the issue search finding the watcher's key in a comment on a closed issue.

## Phase 3: releases without a promotion pull request

Piloted in Nexo, a library that publishes to NuGet and npm through trusted publishing, which takes the release that
carries this phase.

### What changes

1. The full gate records, beside the packages it keeps on a push to `candidate`, the commit it checked, the version
   that commit declares, and each package's name and digest. Done.
2. The candidate command stops once `candidate` has moved, and opens no pull request. Moving a candidate that's
   already cut to `dev`'s new tip shows what landed on `dev` since, and takes the maintainer's explicit selection.
   Done.
3. The release command takes the commit the consumers tested and holds the release to the design's
   [checks](development-cycle-design.md#releases), reading data alone. It refuses where `candidate` has moved off that
   commit. Done.
4. The release check stops requiring a merged promotion pull request, and holds the tag to the gate's record of its
   commit and version. Done.
5. The Promotion ruleset's definition becomes an update restriction on `main`, which the rulesets command applies in
   place. Done.
6. [Releases](releases.md#releasing-a-candidate), the README's flow and its commands change to match, and
   [Branches](branches.md#stabilizing-a-candidate) drops the pause on `dev` while a candidate is stabilized. The
   changelog says how a project moves: it adds `actions/gate-record` to its full gate, removes `promotion.yml` and
   applies the rulesets. Departs: Dev-Workflows' own `promotion.yml` stayed for `1.0.0-preview.21`, the release that
   carries this phase, which `1.0.0-preview.20`'s commands released, and went once it was out. Done.
7. Nexo takes the release in a commit of its own and releases its next version this way. Nexo took
   `1.0.0-preview.21` and released `1.0.0-preview.5` with no promotion pull request, and a consumer's pre-test finding
   replaced its first candidate through `-Replace`. Done.

### How earlier pins keep working

A project on an earlier release keeps its promotion pull request. It runs the candidate and release commands, the
checks and the rulesets of the release it pins, and its Promotion ruleset stays as it is until the project takes this
release and applies the new definition.

### Done when

- Nexo releases a version with no promotion pull request. The gate's record matches the commit, the version and the
  packages; `main` and the tag land in one push; the release check passes; and NuGet and npm receive the packages
  through trusted publishing.
- A publication that stopped after NuGet resumes and publishes the same files to npm.
- The release command refuses a release once `candidate` no longer points at the commit the consumers tested.
- GitHub's effective rules for `main` show the update restriction, and a push to `main` by the App in the test
  repository is refused with "Cannot update this protected ref".
- `dev` moves on to a later commit while the candidate is tested, and the candidate's commit is the one released.

## Decisions

- **`dev` keeps moving while a candidate is tested.** Most candidates pass on their first cut, so a pause would hold
  `dev` for nothing. The release command takes the commit the consumers tested, and the candidate command moves a
  candidate cut already only to the `dev` tip the maintainer selects, so nothing reaches a release untested. Turned
  down: lifting the pause before the release command took the tested commit, which a release made the earlier way
  couldn't survive.
