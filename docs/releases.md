# Releases

A release is either of:

- a candidate that passed its gate and its consumers' tests, released to `main` and tagged there;
- a long-term line's patch, tagged at its line's branch.

What follows the tag is the project's own step:

- a library's release workflow [publishes](#publication) the tagged commit's packages to its feeds;
- an application [deploys](#deployment) the tagged commit.

Each is separate from the release, so a commit stays released when its publication or its deployment fails. Either
runs again for the same tag.

## When a release is cut

The maintainer plans each release and decides when its candidate is cut, once they've read what the release carries:
its changelog entry and the changes behind it, as [Reviewing a change](verification.md#reviewing-a-change) sets out.
The producer's [record of requests](requesting.md#filing-a-request) marks each request a release is planned to answer.

**A project others take releases a batch of changes:** every fix and change known when its candidate is cut. A
consumer takes a release only when it needs one, so a release costs only the consumers that need it.

Changes collect on `dev`, and a release is ready to be cut once the work planned for it has landed. The maintainer
decides when to start it. Once started, the release goes through its required checks, its consumers' pre-tests and its
publication without further approval, unless a decision or an exception needs the maintainer.

A project nobody takes, such as an application whose release is its deployment, is released when its maintainer
decides, for a single fix as for a batch.

Before the candidate is cut, the producer asks each known consumer what it needs of the release, and the maintainer
decides each request they file, as [Asking what a release needs](requesting.md#asking-what-a-release-needs) sets out.

Before it's released, a candidate is pre-tested, as [Requests](requesting.md#pre-testing-a-candidate) sets out:

- each known consumer that uses what it changes tests it;
- a consumer uses each new feature it carries for real.

Whatever a consumer finds goes into the same release, whether the candidate caused it or not, so no release is tagged
with a fix already known.

## Releasing a candidate

The [release command](../README.md#the-release-command) releases the commit the known consumers tested. It moves
`main` to that commit and pushes the signed [tag](#the-tag) with it, in one atomic push, so `main` holds the
candidate's exact commit, and every commit `main` has advanced to is a release.

- **The gate records what it checked.** Its run on a push to `candidate` keeps a record beside the packages it
  built, through Dev-Workflows' `actions/gate-record`. The record names:
  - the commit it checked;
  - the version that commit declares;
  - each package's file name and SHA-256 digest.
- **`dev` keeps moving while the consumers test,** since the release takes the commit they tested and nothing later.
  A candidate that needs a fix is replaced, as [Branches](branches.md#stabilizing-a-candidate) sets out.
- **`main` moves only through the release command, at the maintainer's word.** The ruleset kept under the name
  Promotion lets only its bypass actors update `main`. Branch history keeps `main` signed and linear.

The release command reads everything below as data, and runs none of the candidate's code. It holds the release to:

| Check | Holds when |
| --- | --- |
| Candidate | `candidate` still points at the commit the consumers tested |
| Gate | The project's full-gate workflow passed on that commit's exact SHA, in a run on a push to `candidate`, in this repository |
| Record | The gate's record names that commit, the version being released and the packages the run holds, each file by name and digest |
| Version | The version is higher, by precedence, than every release's before it, the packages carry it, and on the release's first attempt every feed lacks them at it |
| Baseline | Where the release has packages, the baseline the [release manifest](proposals/package-versions-design.md#the-release-manifest) beside them records is the version's baseline still, its release manifest matching the digest recorded |
| Changelog | The changelog's newest entry at that commit is the version's, dated |
| Release workflow | The commit's release workflow is the [release workflow template](proposals/publishing-design.md#the-release-workflow-is-dev-workflows-template) of the Dev-Workflows release its `.claude/dev-workflows.json` names, rendered from its `dev-workflows.json`; a release from before the template holds the workflow to its own rules |
| Destinations | The [publishing configuration](proposals/publishing-design.md#the-configuration) at that commit lists a destination for each ecosystem of the packages the run holds |

**A release that stopped partway resumes from where it stopped.** A tag the clone holds for the commit is pushed as it
is. A release whose tag is pushed, with `main` at its commit, is done.

## Long-term patches

A patch of a [long-term line](versions.md#long-term), `X.Y.Z` with `Z` above zero, never moves `main`. `main` holds
the newest release, and the line's patch is older than it. The patch is released from its line's branch,
`release/X.Y`, instead.

- **Its candidate is the branch's tip,** which the full gate passed on, on a push to the branch, and recorded.
- **Its version follows every release of its line,** and its changelog entry at that commit is dated.
- **The release command tags the tip** and pushes the tag alone. The [release check](#the-release-check) holds the
  tag to the line's branch in place of `main`.

## Tip builds

A [tip build](versions.md#tip) is published by the project's nightly workflow once the nightly run passed where `dev`
moved, in two jobs. Dev-Workflows' `actions/tip-pack` packs it in a job that holds no token that writes, and
`actions/tip-publish` publishes it in a job that runs none of the project's code.

- It's packed from the commit the run checked, at its tip version.
- It's published to the project's GitHub feed alone, and never tagged or released.
- Each action refuses a package at any other version, so a tip build never publishes a release's.

## The tag

- A release's tag is named `v` and the product version, as `v1.0.0-preview.1`. It marks the commit the release moved
  `main` to, or a long-term line's patch on its branch.
- It's annotated, with the project's name and the version as its message, as `<Project> 1.0.0-preview.1`.
- The release command signs it with the maintainer's key, one their GitHub account holds, under an email that account
  has verified, so GitHub verifies the signature.
- A release tag is created only through the release command, at the maintainer's word, and a pushed tag is never
  moved or deleted.

## The release check

The release check runs on the tag's push, before anything is published, and holds the release to:

| Check | Holds when |
| --- | --- |
| Tag | Its name is `v` and a version by the [version rules](versions.md), it's annotated, and GitHub verifies its signature |
| Commit | `main`'s history holds its commit; for a long-term line's patch, its line's branch holds it, and its version follows every release of its line |
| Gate | The project's full-gate workflow passed on that exact SHA, in a run on a push to `candidate`, or to a long-term line's branch for its patch, in this repository |
| Record | The full gate's record names that commit and the tag's version |
| Version | The tag's version equals the product version's declaration at the tagged commit |
| Packages | The full-gate run holds the packages it built, or an earlier run of the release attached them to the tag's GitHub release, and the GitHub release holds no file an upload left unfinished |
| Changelog | The changelog at the tagged commit holds the version's entry, dated |
| Release workflow | The tagged commit's `.github/workflows/release.yml` is the [release workflow template](proposals/publishing-design.md#the-release-workflow-is-dev-workflows-template) of the Dev-Workflows release whose release check runs, rendered from the commit's `dev-workflows.json` |
| Environment | Where `release.environment` names one, the environment has deployment rules, and each admits the default branch or the release tags, `v*` |
| Release manifest | Where the release has packages and isn't an alpha, the [release manifest](proposals/package-versions-design.md#the-release-manifest) beside the packages names the tagged commit and the tag's version, the packages are exactly those it publishes, each package it carries forward matches the digest its own GitHub release recorded and is held, with that file's content, at every destination the tag's [publishing configuration](proposals/publishing-design.md#every-package-at-every-destination) lists for its ecosystem, and the baseline the release manifest records is the release's baseline still, its release manifest matching the digest recorded, until the packages are attached to the tag's GitHub release |

Publication runs only once every check holds, and publishes the packages the full gate built from the tagged commit.

## Publication

- The project's own release workflow publishes, on the tag's push, through each feed's trusted publishing where the
  feed offers it, so each run holds a credential that expires with it.
- A release publishes to every destination its [publishing configuration](proposals/publishing-design.md) lists, and checks
  its whole set of packages at each of them once it has published.
- A release publishes the packages built and [verified](packages.md#verification) by the latest full-gate run that
  passed on its commit, and builds none. The release workflow's first run attaches them to the tag's GitHub release,
  with each package's SHA-256 digest, before it publishes any. It then publishes them as
  [packages](packages.md#publication) sets out.
- The full gate builds the packages the release publishes, beside its release manifest, as
  [Individual package versions](versions.md#individual-package-versions) sets out. The first run attaches the release
  manifest with them, once the baseline it records is the release's baseline still. The GitHub release's notes list
  the packages it publishes, or say it publishes none, and name each package that baseline listed that this one
  doesn't.
- A failed publication runs again for the same tag. The rerun publishes the attached packages the feeds lack, each
  once its digest matches. A run that failed before the upload of the digests finished published nothing, so the run
  after it takes the packages from the full-gate run afresh, once each file an upload left unfinished is removed from
  the GitHub release.
- A GitHub release that exists for the tag without its digests, as one a run left partway or one created by hand, has
  every file it holds checked before anything on it changes. A file the release attaches, by name and digest, is
  kept. A file of that name with another digest, a file the release doesn't attach, and a file an upload left
  unfinished refuse the release, each named, until it's removed from the GitHub release.
- The release workflow writes its part of the GitHub release's notes between the markers
  `<!-- dev-workflows:notes -->` and `<!-- /dev-workflows:notes -->`, before any notes the GitHub release already
  holds, and replaces only that part on a later run, so notes written by hand outside it stay. Notes that name
  `dev-workflows:notes` anywhere but in one start marker followed by one end marker refuse the release.
- A release's contents are fixed once it's published, and a fix to them is the next version.
- A published version is never deleted. One that consumers should leave is deprecated or unlisted, and the next
  release replaces it.
- A project that publishes no package is released by its tag alone, and so is an
  [alpha](versions.md#stages), whatever packages the project builds.

## Deployment

An application's release ends in deployment rather than publication.

- **The release check holds its tag** as it holds a library's, with no packages to hold.
- **The release command hands the tag to the project's deployment.** Once `main` and the tag have landed, it names
  the project's deployment command for the tag, and never runs it.
- **Deploying it is a step of its own,** taken at the maintainer's word for the testing site and production, as
  [Permissions](permissions.md) sets out.
- **The release climbs the project's environments** one rung at a time, rehearsed on the stand-in first, as
  [Environments](environments.md#deployment) sets out.

## The release record

- **The changelog,** `CHANGELOG.md` at the project's root, holds one entry per release, newest first. An entry is
  headed by its version and dated when the release's first candidate is cut, reading *Unreleased* until then. An
  entry:
  - names the contract versions the release implements;
  - lists every change a consumer can notice;
  - lists the [requests](requesting.md) the release answers, by the project's own numbers;
  - says how to migrate from each change that breaks what the release before it allowed.
- **A contract's history** holds one entry per contract version: what the version changed in the contract, what it
  breaks and how to migrate. A changelog entry names the contract version and links to its history entry, leaving the
  contract's changes to the history.
- **An application's deployments** are recorded: for each rung of its [environments](environments.md#the-ladder), the
  release it runs and when it was deployed.
- **A record kept before a project's first release** stays as that period's archive, and the changelog links to it.
