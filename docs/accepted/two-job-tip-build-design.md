# Two-job tip build design

It's written for whoever builds it in `1.0.0-rc.7` and for a project that publishes tip builds, as
[its decision](../../DECISIONS.md#a-tip-build-packs-and-publishes-in-two-jobs-and-actionstip-build-goes-in-100-rc7) sets out.

A [tip build](../versions.md#tip) is packed and published in one job today. `actions/tip-build` runs the project's
version and pack commands, then publishes with the token that writes the owner's packages, in the same step. Each
command runs in a PowerShell of its own without the variable that carries the token, as
[`SECURITY.md`](../../SECURITY.md) states. That keeps the token out of the command's environment and not out of its
reach: on a hosted runner, code a job runs can reach every token the job holds.

This design splits the tip build into two jobs. The pack job runs the project's code and holds no token that writes.
The publish job holds the token and runs none of the project's code. It serves every project that publishes tip
builds, and the maintainer, whose packages feed no project code can write to.

## Concepts

- **The pack job** checks out the commit, runs the project's version and pack commands, checks what they packed, and
  hands the packages on as an artifact of the run. Its token reads, and nothing it holds writes.
- **The publish job** takes the artifact and publishes it to the owner's GitHub feed with the token that writes the
  owner's packages. It checks out nothing of the project's, and runs no command the project gives.
- **The tip build's artifact** is the handoff: the packages the pack job made, under the name `tip-build`, kept for a
  day.
- **`actions/tip-pack`** is the pack job's action, and **`actions/tip-publish`** the publish job's. Each is a step of
  its job, as `release-packages` and `publish-packages` are steps of the release workflow's job.

The two actions split what `Publish-TipBuild.ps1` does today, at the line between packing and publishing.

## Behavior and constraints

### The pack job

`actions/tip-pack` takes the inputs that pack today, `version-command` and `pack-command`, and nothing that publishes.

1. **It makes the tip version,** `X.Y.Z-0.tip.YYYYMMDD.N`, from the version the commit declares, the run's UTC date and
   its number, through `Get-TipVersion`, as now.
2. **It runs the pack command** with that version in `TIP_VERSION` and a folder of its own in `TIP_PACKAGES`, in a
   PowerShell of its own, through `Invoke-ProjectCommand`.
3. **It refuses a package at any other version,** through `Test-TipPackage`, so the artifact never holds a release's
   version.
4. **It uploads the packages as the artifact `tip-build`,** through `actions/upload-artifact` at a pinned commit, and
   gives the tip version as its output `version`.

The job's workflow gives it `contents: read` and no `packages` permission. A step of the project's own that reads with
the job's token, as one that reads a release's manifest does, keeps reading.

### The publish job

`actions/tip-publish` takes `version`, the pack job's output, `nuget` and `npm`, which choose the feeds as today, and
`token`, the workflow's token by default.

1. **It downloads the artifact `tip-build`** through `actions/download-artifact` at a pinned commit.
2. **It checks the packages again:** each is at `version`, and `version` is a tip version. The pack job ran the
   project's code, so the publish job holds its own check of what it publishes.
3. **It publishes each package after the packages it depends on,** through `Get-PublicationOrder`: NuGet's to the
   owner's GitHub feed, and npm's to GitHub's npm registry under the dist-tag `tip`, with `--ignore-scripts`, so no
   lifecycle script of a package runs. A package the feed already holds is skipped and reported, as now.

The job's workflow gives it `packages: write` alone, runs it on Linux, and starts it only where the pack job passed.
It needs no checkout, no SDK beyond the runner's and no project file.

### The workflow

A project's nightly workflow calls the two jobs where it calls `tip-build` today:

```yaml
tip-pack:
  needs: [commit, status]
  if: <the condition the tip build takes today>
  permissions:
    contents: read
  steps:
    - uses: actions/checkout@<pinned>
    - id: tip
      uses: AlonSoft-net/Dev-Workflows/actions/tip-pack@<release SHA>
      with:
        version-command: <as today>
        pack-command: <as today>
  outputs:
    version: ${{ steps.tip.outputs.version }}

tip-publish:
  needs: tip-pack
  runs-on: ubuntu-24.04
  permissions:
    packages: write
  steps:
    - uses: AlonSoft-net/Dev-Workflows/actions/tip-publish@<release SHA>
      with:
        version: ${{ needs.tip-pack.outputs.version }}
```

Each job sets its time limit, as [Each job stops at a time limit](../verification.md#each-job-stops-at-a-time-limit)
asks. The publish job's limit is ten minutes.

## Failure cases

- **A pack command that fails, or packs at another version,** fails the pack job, and the publish job doesn't start.
  Nothing is published.
- **An artifact that holds a package at another version than `version`,** or a `version` that isn't a tip version,
  fails the publish job before it publishes anything.
- **A push the feed refuses** fails the publish job, naming the package and the feed's answer. The packages published
  before it stay, as now, and the next tip build replaces them all.
- **A missing artifact,** as where a project's workflow runs the publish job without the pack job, fails the download
  step.

## Examples

A nightly run of a project at `1.3.0-preview.2`, its 17th run, on December 5, 2026:

- The pack job packs `Sample.Core` and `Sample.Charts` at `1.3.0-0.tip.20261205.17`, and uploads both as `tip-build`.
- The publish job downloads them, checks both are at that version, and pushes `Sample.Core`, then `Sample.Charts`, to
  the owner's GitHub feed.

## Compatibility and migration

- **A project that publishes tip builds moves its tip job to the two jobs above,** in its take of the release that
  carries them. It keeps its commands and its condition. Its pack job loses `packages: write`.
- **`actions/tip-build` is removed** in `1.0.0-rc.7`, as [its decision](../../DECISIONS.md#a-tip-build-packs-and-publishes-in-two-jobs-and-actionstip-build-goes-in-100-rc7) sets out: a
  break [the standing decision](../../DECISIONS.md#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release)
  covers. A project that calls it moves to the two jobs in its take of `1.0.0-rc.7`, and `SECURITY.md` says a tip build
  packs in a job that holds no token that writes.
- **The README's tables of actions** gain the two actions, and [Tip](../versions.md#tip) says a tip build is packed and
  published in two jobs.

## Turned down

- **One action with a mode that packs or publishes,** which puts an input that changes what the action does where two
  actions each say what they do.
- **A reusable workflow** that holds both jobs. The pack job's runner, its SDK and its setup are the project's, which a
  reusable workflow would have to take as inputs, and its caller couldn't add steps before the pack.
- **A digest of each package, passed from the pack job to the publish job.** The pack job's outputs come from the same
  code as its artifact, so a digest proves nothing the publish job's own check of the versions doesn't. The artifact
  is the run's own, and GitHub keeps one uploaded artifact from being replaced unless its uploader asks to overwrite.
- **Publishing from the pack job's operating system.** NuGet's and npm's packages publish the same from any runner,
  and a Linux runner is the cheapest.
- **Holding the tip version's date and number to the publish job's run.** The pack job chooses the packages' ids and
  the version's `X.Y.Z` from the commit, as it must, so a pack job that runs changed code can publish a version above
  every tip whatever date and number the publish job holds it to. The publish job's check keeps a release's version
  out of the feed, and the pack job runs the commit's code and the dependencies its lock files pin, which the
  project's review and gate already hold.

## Verification

- **The actions' cases,** run by the gate: the pack script packs, refuses a package at another version, and writes
  the version; the publish script refuses an artifact at another version and a version that isn't a tip version,
  publishes in dependency order, and skips a package the feed holds. Each case runs against a feed made for it, as
  `tip-build`'s cases do now.
- **The workflow's shape,** by the gate's reading of each action's metadata as GitHub reads it.
- **The trial:** a tip build made in two jobs publishes to the trial's GitHub feed, and the pack job's token can't
  push. The second is proved by a push from the pack job that the feed refuses for its permissions. The trial ran on
  December 26, 2026, in run 51936903079 of the trial repository, on its self-hosted runners:
  - the pack job's push of `DevWorkflowsTests.Core` with its own token got `403 (Forbidden)`;
  - the publish job pushed `DevWorkflowsTests.Core`, `.Charts` and `.Grid` in that order, and the npm package, and
    the feed listed each at `1.0.0-0.tip.20261226.2`.

## Related decisions

- [A tip build packs and publishes in two jobs, and `actions/tip-build` goes, in `1.0.0-rc.7`](../../DECISIONS.md#a-tip-build-packs-and-publishes-in-two-jobs-and-actionstip-build-goes-in-100-rc7)
- [A tip build packs and publishes in separate jobs from `1.1.0`](../../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110)
- [The nightly run publishes a tip build](../../DECISIONS.md#the-nightly-run-publishes-a-tip-build)
- [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](../../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110)
- [A workflow calls Dev-Workflows' actions by the release's full commit SHA](../../DECISIONS.md#a-workflow-calls-dev-workflows-actions-by-the-releases-full-commit-sha)
- [Release candidates break where a better design calls for it, until the first stable release](../../DECISIONS.md#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release)

