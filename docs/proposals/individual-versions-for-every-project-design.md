# Individual versions for every project design

*Proposed for `1.0.0-rc.7`, as
[the decision](../../DECISIONS.md#per-package-versioning-becomes-every-projects-in-100-rc7) plans it. It authorizes
nothing until the maintainer approves it.*

Every project that publishes packages versions them individually: each release publishes the packages that changed,
and carries every other package forward at the version of the release that last published it, as the
[package versions design](../accepted/package-versions-design.md) sets out. `packageVersioning` and its `single` value
go, as a breaking change with its migration. A project's `dev-workflows.json` that still sets `packageVersioning` is
refused, with a message that says to remove it.

Three rules make one model serve every project:

- **A package whose files carry the product version is published in every release.** Packages that promise one
  version between them, such as one library published to npm and to NuGet, each carry it, so they stay at one version
  with no setting and no group.
- **A release may publish no package.** Its release manifest then carries every package forward, and the release is
  its tag, its changelog entry and its release manifest.
- **A project publishes packages where its release names a packages artifact.** Each such release but an alpha has a
  release manifest. A project that names none is released by its tag alone, as now.

It's written for whoever changes the release tooling, and for each project that takes the release.

## Concepts

- **Individual package versions** are the only model: a package's version is the product version of the most recent
  release that published it, as [Package versions](../accepted/package-versions-design.md#package-versions) sets out.
- **A project that publishes packages** is one whose `release` in `dev-workflows.json` gives `packagesArtifact`, the
  artifact its full gate keeps the packages in. The release workflow's template already renders its publishing jobs
  from that value alone.
- **A version-carrying package** is a package whose files name the product version, such as a bundled script that
  reports its own version, or a README that links into the repository at the release's tag. The comparison pass packs
  every package at `0.0.0-fingerprint`, which fixes the package's metadata but leaves its files as the commit holds
  them. Each release declares a new product version, so a version-carrying package's fingerprint differs from its
  baseline's in every release.
- **Packages that promise one version between them** are packages a project holds to one version, by its own rule and
  its own gate, such as the npm and NuGet packages of one library. Dev-Workflows keeps that promise where each of them
  is version-carrying.

## Behavior and constraints

### What every project's release publishes

The three reasons to publish stay as the package versions design orders them: a package changed, or a package it pins
was published, or it's at a pre-release of a stage the release leaves. Every other package is carried forward.

| Project | Its release |
| --- | --- |
| Publishes several packages | The packages that changed, their propagation and their promotion. Each other package is carried forward |
| Publishes packages that promise one version between them | Each of them, at the product version, where each is version-carrying. Each other package as above |
| Publishes one package | The package where it changed or a stage is left. Otherwise nothing, and the package is carried forward |
| Publishes no package | Its tag, as now. No comparison pass runs and no release manifest is written |

### Packages that promise one version between them

**A version-carrying package is published in every release, and nothing in the tooling groups packages.** The
fingerprint reads every file the package ships. A file that names the product version therefore changes with each
release's declaration, so the package's fingerprint differs from the baseline's, and its reason is `changed`.

- **The promise stays the project's own.** A project whose packages promise one version keeps its own check that each
  of them carries the version the sources declare. A package carried forward would then fail that check, since its
  rebuild is dropped and the published copy names an earlier version, so a broken promise fails the project's own
  gate.
- **A version-carrying package's own check compares with the declaration, never with MSBuild's `Version`.** The
  comparison pass sets `Version` to `0.0.0-fingerprint` as a global property, so a pack target that holds a bundle to
  `$(Version)` fails in the comparison pass. The target reads the version from the file that declares it.
- **The adoption rule changes from a requirement to a consequence.** A package whose files carry a release's version is
  published in every release. A project keeps the version out of a package's files unless it wants that, as a project
  whose packages promise one version does.

### A release with nothing to publish

**A release that changes no package publishes none.** Its release manifest lists every package at the version its
baseline gives, the release check holds each to its own release's digest and to every destination, and the GitHub
release holds the release manifest alone, with notes that say the release publishes no package.

- **The refusal goes.** `Test-PackageDecision` refuses today a release whose decisions publish nothing and promote no
  stage. It runs in the step that writes the release manifest, which every full gate runs, so it fails the nightly gate
  too, wherever the declared version is unreleased and no package has changed since the baseline.
- **The release command names it.** Its result says the candidate publishes no package and carries every package
  forward, so the maintainer sees it before approving the release.
- **The publishing job publishes nothing and passes.** `publish-packages` reads the complete set from the release
  manifest and publishes only the packages the directory holds, which are none.

A project with one package whose release changes only its documents or its tooling publishes no package. Its
consumers' `Update-ProductRelease` then changes nothing.

### The first release under this design

**A project's first release with a release manifest publishes every package once.** Its baseline is the highest release
below it that isn't an alpha. That release's GitHub release holds no release manifest, so `Read-BaselineManifest` gives
the baseline's version with no release manifest, and every package takes the reason `first`.

- **The release manifest records the baseline as `{ "version": "<the earlier release>", "manifest": null }`,** as the
  format already allows, and the release check and the release command hold that baseline as they hold any other.
- **Its fingerprints are of the algorithm's version 2,** which the
  [exact dependency pins design](../accepted/exact-dependency-pins-design.md#the-fingerprint-algorithm) brings in the
  same release. A project already on individual versions publishes every package once for that reason. A project new
  to it publishes every package once because its baseline holds no release manifest. Neither publishes twice.
- **Its release notes say why every package was published:** the first release with a release manifest, or the
  fingerprint's new algorithm.
- **Its carried-forward packages start at its second release,** which takes them from the first release's GitHub
  release, by the digests it recorded.

### What reads the setting, and what each becomes

| Reader | Today | Under this design |
| --- | --- | --- |
| `ConvertFrom-ProjectFile`, in `modules/ProjectFile.psm1` | Takes `packageVersioning` as `single` or `individual`, `single` where absent, and gives `PackageVersioning` | Refuses a file that holds `packageVersioning`, with the message under [Failure cases](#failure-cases). Gives no `PackageVersioning` |
| `actions/comparison-pass` | Reads the setting, and does nothing under `single`. Gives a `versioning` output | Runs wherever a job calls it. The `versioning` output goes |
| `actions/release-check` | Checks the release manifest under `individual`, and refuses there a release without a packages artifact. Gives a `versioning` output | Checks the release manifest wherever the release names a packages artifact and the version isn't an alpha. The `versioning` output goes |
| `actions/release-packages` | Writes the notes' package list and holds the baseline under `individual` | Does both for every release with packages |
| `actions/publish-packages` | Takes the complete set from the release manifest under `individual`, and from the directory under `single` | Takes it from the release manifest. A fill of a release from before this design, whose GitHub release holds none, takes the release's attached packages as its set |
| `actions/fill-check` | Reads the tag's `dev-workflows.json` for its `versioning` output | Reads no tag's file. The `versioning` output goes |
| `actions/release-manifest` | Writes nothing where no pack job decided, naming shared versions as one cause | Writes nothing where no pack job decided, for a version released already or an alpha |
| `templates/release.yml` | Passes the check's and the fill's `versioning` output to `release-packages` and `publish-packages` | Passes none |
| `New-Release` | Holds the baseline under `individual`, and takes a file it can't read as `individual` | Holds the baseline wherever the candidate's gate keeps a packages artifact and the version isn't an alpha. A file it can't read is its own failure |
| `Install-Instructions` | Renders the release workflow from the file | Refuses a file that holds the setting, so the project removes it as it takes the release |
| The watcher, the SDK taker and the automation sync command, through `Read-ProjectFile` | Read every project's file on `dev` | Count a file that holds the setting as one they can't read, as they count any refused file |

**The fill stops reading the tag's file** because a tag released under an earlier release can hold `packageVersioning`,
which this release refuses. A released GitHub release never changes, and its files are held to the digests it
recorded, so whether it holds a release manifest is a fact about that release. Every release from this design on holds
one, and only a release made before it lacks one.

### The tests

- **`tests/Modules.Tests.ps1`,** the case of a project's `dev-workflows.json`: the cases that read `single`,
  `individual` and the absent setting give way to one refusal of the setting, in each of its forms. The unknown job's
  message loses `packageVersioning` from the properties it lists.
- **`tests/Actions.Tests.ps1`:**
  - the case of a project whose packages share the product version becomes the case of a project with one package,
    which comes through the record, the release check, the release's packages and their publication, its first
    release publishing it and its second carrying it forward;
  - a case of a project that publishes no package, whose release check passes on its tag alone;
  - a case of two version-carrying packages, both published in a release that changes neither otherwise;
  - a case of a release that publishes no package, through the release check, the release's packages and their
    publication;
  - a case of the fill of a release whose GitHub release holds no release manifest;
  - every other case drops `"packageVersioning": "individual"` from the file it writes, and the refusal of an unreadable
    file names the new message.
- **`tests/Commands.Tests.ps1`,** the release command's baseline case: the file it writes drops the setting, and a case
  holds a candidate that publishes no package to a result that names it.

### The documents

The change rewrites each document the setting appears in: the package versions design's
[Choosing the versioning model](../accepted/package-versions-design.md#choosing-the-versioning-model),
[A release with nothing to publish](../accepted/package-versions-design.md#a-release-with-nothing-to-publish),
[Adoption](../accepted/package-versions-design.md#adoption) and its turned-down entries that keep the setting;
[Individual package versions](../versions.md#individual-package-versions) in the versions document; the README's
[Individual package versions](../../README.md#individual-package-versions) and its `packageVersioning` bullet; the
packages document's identity; the requests document's pre-test under `single`; the publishing design's two mentions;
and the trial repository design's `dev-workflows.json`.

## Failure cases

- **A `dev-workflows.json` that sets `packageVersioning`,** to any value, is refused wherever the file is read:
  *"`<owner>/<name>`'s dev-workflows.json sets packageVersioning, which Dev-Workflows `<version>` doesn't take: every
  project's packages carry versions of their own. Remove packageVersioning from the file."*
- **A release with packages whose full gate wrote no release manifest** fails the release command and the release
  check. Each names what the gate lacks: each pack job runs `actions/comparison-pass` and packs through its module, and
  the job that gathers the packages runs `actions/release-manifest`.
- **A version-carrying package whose pack holds its files to `$(Version)`** fails the comparison pass. The pack command's
  own error names the target, and the project's target reads the declaration instead.
- **Packages that promise one version, of which one stops carrying the version,** diverge: the one is carried
  forward. The project's own check that each carries the declared version fails its gate, as
  [Packages that promise one version between them](#packages-that-promise-one-version-between-them) sets out.

## Examples

A project publishes one library as `@sample/lib` on npm and `Sample.Lib` on NuGet. The npm package ships
`src/Versions.mjs`, which declares the version, and the NuGet package ships a bundle that reports it. Its last release,
`1.0.0-preview.6`, was made before this design. Its release `1.0.0-preview.7` changes the library, and
`1.0.0-preview.8` changes only the repository's contributing guide.

| Package | `1.0.0-preview.7` | `1.0.0-preview.8` |
| --- | --- | --- |
| `@sample/lib` | `first`, published | `changed`, published: `Versions.mjs` names `1.0.0-preview.8` |
| `Sample.Lib` | `first`, published | `changed`, published: the bundle names `1.0.0-preview.8` |

A project publishes one NuGet tool, `Sample.Tool`, whose files carry no version. Its release `1.2.1` changes only its
contributing guide. The comparison pass finds the package unchanged, so `1.2.1` publishes no package. Its release
manifest lists `Sample.Tool` at `1.2.0`, and its GitHub release holds the release manifest and notes that say it
publishes no package.

## Compatibility and migration

**The break:** `packageVersioning` goes, and every project that publishes packages runs the comparison pass and writes
a release manifest. It's taken under
[the standing decision](../../DECISIONS.md#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release)
for release candidates. The changelog gives each migration under Breaking changes.

| Project | Its migration, in the commit that takes this release |
| --- | --- |
| Already on individual versions, with several packages | Removes `packageVersioning` from `dev-workflows.json`. Nothing else changes. Its first release publishes every package once, for the fingerprint's version 2 |
| Publishing several packages under one version | Removes the setting where it's there. Takes up [Adoption](../accepted/package-versions-design.md#a-project-that-chooses-it): each pack job runs the comparison pass and packs through its module, the gathering job writes the release manifest, package validation compares with each package's own previous version, and the README points a host at `Update-ProductRelease`. Keeps the version in the files of the packages that promise one version, and holds those files to the declaration |
| Publishing one package | The same adoption, with one entry. A release that changes only its documents or tooling publishes no package |
| Publishing no package | Nothing. It names no packages artifact, and its release is its tag |

- **A consumer of a project that moves to individual versions** takes the project's releases through
  `Update-ProductRelease`, from the first release with a release manifest. `Update-ProductRelease` refuses a release
  whose GitHub release holds none, so the consumer takes an earlier release as it does now. Its pre-test of a
  candidate runs `Update-ProductRelease` against the candidate's feed, as
  [Pre-testing a candidate](../requests.md#pre-testing-a-candidate) sets out for a producer on individual versions.
- **A consumer's shared version property** keeps working for packages that promise one version, since each release
  publishes all of them. For other packages, `Update-ProductRelease` replaces it at the first release that carries one
  forward, as [Consumers](../accepted/package-versions-design.md#consumers) sets out.
- **The automation reads every project's file on `dev`,** so a project that still sets the key is unread by the
  watcher and the SDK taker once the machine's automation moves to this release. The automation moves once each such
  project has taken it.
- **A release made before this design** keeps working with the fill and with `Read-BaselineManifest`: its GitHub
  release holds no release manifest, and both read that as such a release.

## Turned down

- **Keeping `single` as a setting,** as a difference in requirements. The difference it served, packages that promise
  one version, is kept by their files alone, so the setting would stay only for compatibility, which
  [the defaults decision](../../DECISIONS.md#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason)
  rules out.
- **A declared group of packages,** in `dev-workflows.json`, published together where any member changes. It's a
  setting, a decision rule, a release-check rule, and a constraint that a group's members share one pack job, since a
  later job can't publish an earlier job's package. It states again what the packages' files already make true.
- **A group declared in each package's own build,** as an MSBuild property and a `package.json` field. It's two
  statements, in two ecosystems, that can disagree.
- **Inferring a group from the packages' ids,** such as `@sample/lib` and `Sample.Lib`. Ids follow each ecosystem's
  conventions, so the rule would guess.
- **Keeping the refusal of a release with nothing to publish.** It blocks a release whose change is real and outside the
  packages, and it fails the nightly gate between a declaration's advance and the first package change.
- **Publishing every package in a release that changes none,** as `single` does. A consumer then upgrades to identical
  content under a new version, which individual versions exist to avoid.
- **Accepting `packageVersioning: "individual"` as a value that changes nothing.** It keeps a setting that sets nothing,
  and a file that says `single` would still need refusing.
- **Reading the tag's file in the fill, tolerating the old key there.** It keeps a reading of a removed setting, where
  the released GitHub release already says whether it holds a release manifest.

## Verification

- **The refusal:** a file with `packageVersioning`, in each form, fails `ConvertFrom-ProjectFile` with the message, and
  so fails the release check, the release command and `Install-Instructions`.
- **The release path, for each kind of project:** one package, several, version-carrying packages, and no package, each
  through the record, the release check, the release's packages and their publication, as
  [The tests](#the-tests) lists.
- **The first release:** a project whose earlier release holds no release manifest publishes every package with the
  reason `first`, its release manifest records that baseline with `manifest: null`, and its release check holds that
  baseline.
- **A release with nothing to publish:** the full gate writes its release manifest, the release command names it, and
  the release check, `release-packages` and `publish-packages` pass it, publishing nothing. The same case fails on the
  commit before the change.
- **The fill of a release from before this design** saves and publishes its attached packages as its set.
- **The consumers' pre-tests:** each project that publishes packages pre-tests the candidate. The two projects that
  publish one library to two ecosystems show both packages published at the candidate's version. The framework project
  shows its first release under the fingerprint's version 2. The projects that publish no package show their release
  checks unchanged.

## Related decisions

- [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](../../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110)
- [Per-package versioning becomes every project's in `1.1.0`, once the projects with several packages confirm it](../../DECISIONS.md#per-package-versioning-becomes-every-projects-in-110-once-the-projects-with-several-packages-confirm-it)
- [Dev-Workflows gives every project one default, and a setting needs a concrete reason](../../DECISIONS.md#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason)
- [Request 16 goes into `1.0.0-rc.3` as an opt-in](../../DECISIONS.md#request-16-goes-into-100-rc3-as-an-opt-in)
- [A stable package may pin another exactly, under the fingerprint's version 2](../../DECISIONS.md#a-stable-package-may-pin-another-exactly-under-the-fingerprints-version-2)
- [Release candidates break where a better design calls for it, until the first stable release](../../DECISIONS.md#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release)

## Report

### Questions for the consumers

For the two projects that each publish one library to npm and NuGet under one version:

1. Both packages carry the version in their files, the npm package in its version module and the NuGet package in
   its bundle, and your own test holds them to the declaration. Is that a promise you keep, since it's what keeps both
   packages at one version under this design?
2. Your NuGet pack target holds the bundle to `$(Version)`, which the comparison pass sets to `0.0.0-fingerprint`. Can
   it hold the bundle to the version your sources declare instead?
3. The comparison pass builds in two fresh checkouts at one path. Can your pack command build the bundle from a clean
   checkout, and pack the npm package at the version `PACKAGE_VERSION` gives?

For the project that publishes one tool to NuGet, and for the project that publishes one .NET library to NuGet:

4. A release that changes no file of your package publishes nothing, and carries the package forward. Does anything of
   yours rely on each release publishing the package?
5. Adoption adds the comparison pass to your pack job and the release manifest to your gathering job. Does your gate
   pack in one job?

For the framework project, already on individual versions:

6. You remove `packageVersioning` in the commit that takes this release, and your first release with it publishes
   every package once, for the fingerprint's version 2. Does anything else of yours read the setting?

For the two projects that publish no package: none. Their `dev-workflows.json` names no packages artifact, so nothing
changes for them.

### Questions for the maintainer

- **Do packages that promise one version stay together through their files, with no group?** Recommended: yes. Both
  projects already carry the version in both packages and test it, so the rule costs no tooling, and a broken promise
  fails their own gate. A declared group would cost a setting, a decision rule, a release-check rule and a one-job
  constraint for what the files already guarantee.
- **Does a release that changes no package publish nothing, rather than being refused?** Recommended: yes. The refusal
  blocks a real release whose change lies outside the packages, and today it fails the nightly gate of a project on
  individual versions between a declaration's advance and its first package change. The release command naming it keeps
  the maintainer's view of a candidate that publishes nothing.
- **Does the machine's automation move to this release only once the framework project has taken it?** Recommended:
  yes. The automation reads each project's file on `dev`, and refuses the key once it's on this release, so the
  framework project would go unwatched until it takes the release. It's the only project that sets the key.

### Estimate

About 3 to 4 model hours in Dev-Workflows. The change reaches one reader, five actions, the template, two commands, the
three test files' cases and eight documents, and adds two paths: a release that publishes nothing and a fill without a
release manifest. It's close in size to [a release taken whole](../../CHANGELOG.md#100-preview27) in
`1.0.0-preview.27`, 3.8 hours. Each project that adopts individual versions adds its own adoption, in its own session.
