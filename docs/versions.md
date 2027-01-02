# Versions

Every version is a [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html) version, and each release's
version is higher, by SemVer's precedence, than the version of every release before it.

## What carries a version

- **The product version** is the version of a project's release, which the release's tag names. Every package the
  release publishes carries it as its package version. The release carries each other package forward, at the version
  of the release that last published it, as [Individual package versions](#individual-package-versions) sets out.
- **A contract version** is the version of a specification or a language the project defines. It moves
  independently of the product version:
  - a release records the contract versions it implements;
  - a release that fixes only the implementation advances the product version and keeps the contract versions it
    had.

  A contract version is released with the release that records it, under that release's tag.
- **Each version has one declaration,** the one place in the project's sources that states it. Everything else
  that names the version repeats it from there: the package metadata the build writes, the changelog and the
  histories, and a link to a past release.

## Individual package versions

Every project that publishes packages versions each on its own, with no setting: a package carries the product version
of the most recent release that published it. A project publishes packages where its release in
[`dev-workflows.json`](../README.md#a-projects-dev-workflowsjson) names a packages artifact. A project that names none is
released by its tag alone.

- **A release publishes a package for one of three reasons,** each at the product version:
  - it changed since its baseline, the highest release below it that isn't an alpha, or the baseline doesn't hold
    it;
  - it pins exactly a package the release publishes, while the release is a pre-release;
  - it's a pre-release of a stage the release leaves, as every `1.0.0-preview.N` package is when the release is
    `1.0.0-rc.1`.
- **Every other package is carried forward** at its version in the baseline. A release that changes no package
  publishes none.
- **A package whose files carry the product version is published in every release,** so packages that promise one
  version between them, such as one library published to npm and to NuGet, stay at one version where each of them
  carries it.
- **A package's change is decided by its fingerprint,** the digest of its content packed at a fixed version, compared
  with the baseline's.
- **The release manifest lists every package's version in the release,** the carried-forward packages included. It's
  attached to the release's GitHub release as `release-manifest.json`, and a consumer takes the release's whole set
  through it.

The [package versions design](proposals/package-versions-design.md) sets out the fingerprint, the baseline and the build.

## Stages

A major version, `X.0.0`, passes through its stages in this order, and each stage's promise covers the project's
public contract.

| Stage | Version | Promise |
| --- | --- | --- |
| Alpha | `X.0.0-alpha.N` | None: anything can change from one alpha to the next, and a change that breaks what the release before it allowed says nothing of how to migrate. An alpha is never published to a package registry: its release is its tag, with the artifacts its release attaches, such as a program's binaries for each platform |
| Beta | `X.0.0-beta.N` | Meant to be steadier than an alpha, with the same promise: anything can change, and a breaking change says nothing of how to migrate. Unlike an alpha, a beta is published as a package where the project publishes |
| Preview | `X.0.0-preview.N` | The contract can change from one preview to the next, and a change that breaks what the release before it allowed says how to migrate |
| Release candidate | `X.0.0-rc.N` | The contract is protected: a release candidate changes by compatible fixes and compatible additions, and an addition holds the same promise from the release candidate that adds it. A break is the exception, made only on the maintainer's explicit decision, which before the first stable release can be a standing one, and with its migration, as [Breaking changes](#breaking-changes) sets out |
| Stable | `X.0.0` | Semantic Versioning's promise: a patch release fixes compatibly, a minor release adds compatibly, and only a major release breaks |

- **The first release of a major version** is preceded by at least one preview and one release candidate. Alphas and
  betas may come before the first preview.
- **The stable release adds nothing beyond its release candidates:** each capability `X.0.0` ships was exercised in a
  release candidate. After it, Semantic Versioning's promise holds.
- **A version moves only forward through the stages:** alpha, beta, preview, release candidate, stable. Each release's
  version is higher than the version before it, and Semantic Versioning orders the stages that way.
- **A minor or a patch release is published stable directly, unless its changes are worth trying first.** Then it's
  published after pre-releases of its own, such as `X.Y.0-preview.N` or `X.Y.Z-rc.N`. Those change only
  what the release adds, and keep everything the stable releases before it promise.
- **A pre-release identifier** is `alpha.N`, `beta.N`, `preview.N` or `rc.N`, numbered from 1, with a dot before the
  number, so `preview.10` follows `preview.9`.
- **A compatible fix** brings the implementation to what the contract states. A change to what the contract states
  is a change to the contract, whatever it corrects.
- **A compatible addition** adds to the contract and keeps everything it states: a new component, a new compatible API
  or a new optional parameter. A change that breaks existing behavior, or the removal of an existing API, breaks the
  contract, whatever it adds.

What each stage and kind of release takes:

| Change | Preview | Release candidate | Stable patch | Stable minor |
| --- | --- | --- | --- | --- |
| A compatible fix | Yes | Yes | Yes | Yes |
| A new component | Yes | Yes | No | Yes |
| A new compatible API | Yes | Yes | No | Yes |
| A new optional parameter | Yes | Yes | No | Yes |
| A change that breaks existing behavior | Yes, with its migration | On the maintainer's decision, with its migration | No | No |
| The removal of an existing API | Yes, with its migration | On the maintainer's decision, with its migration | No | No |

A major release, `X+1.0.0`, takes any change, through its own previews and release candidates.

## Kinds of release

A project releases in three kinds, each with what it promises and where it's published. Every one comes from a commit
its full gate passed on: a tip build from the nightly run's, and a monthly or a long-term release through the same
[release command and release check](releases.md).

| Kind | Version | Published to | Supported |
| --- | --- | --- | --- |
| [Tip](#tip) | The release in development's, as `1.3.0-0.tip.20261205.17` | The project's GitHub feed alone | Never |
| [Monthly](#monthly) | The release's, by the [stages](#stages) | The public registries, but for an alpha | Until the next month's release |
| [Long-term](#long-term) | One monthly release a year, then its patches | The public registries | Two years |

A project takes up the monthly and the long-term kinds at its `1.0.0`. Until then, its releases are pre-releases, made
when the maintainer decides. It can publish tip builds sooner, since a tip build promises nothing.

### Tip

A tip build is a pre-release of `dev`'s tip, which the nightly run makes each time it passes. The nightly run checks
`dev` only where it moved.

- **Its version is the release in development's, without its pre-release identifier, followed by `-0.tip.`, the
  run's UTC date and the run's number,** as `1.3.0-0.tip.20261205.17` while `1.3.0-preview.2` is declared.
- **A tip build of `1.3.0` stays below every pre-release and release of `1.3.0`,** so a consumer that pins a version
  never takes one by accident. Its first identifier, `0`, is a number, and an identifier of digits sorts below every
  identifier of letters. So a tip build sorts below `alpha`, `beta`, `preview` and `rc`, and every pre-release sorts
  below its release, in Semantic Versioning, npm and NuGet alike.
- **A second build of the same day gets a version of its own,** sorting above the first, since identifiers of digits
  compare as numbers, as `.10` sorts above `.9`.
- **It's published to the project's GitHub feed alone,** never to nuget.org or npm's public registry, and on npm under
  the dist-tag `tip`, never `latest`.
- **It's packed and published in two jobs,** so the job that runs the project's pack command holds no token that
  writes, as [Tip builds](releases.md#tip-builds) sets out.
- **It's never supported:** nothing is fixed in a tip build, and the next one replaces it.
- **A consumer pre-testing a candidate** can take the candidate's tip build in place of a feed packed by hand, as
  [Requests](requesting.md#pre-testing-a-candidate) sets out.

### Monthly

A monthly release is the regular release, published to the public registries on a monthly schedule: the
[release flow](releases.md) on a calendar, its version advanced by the [stages](#stages) and the rules for
[advancing a version](#advancing-a-version).

- **It's supported until the next month's release.** A fix goes into the next release, and is never backported to
  a monthly release.

### Long-term

Once a year, one monthly release is named long-term. Its line, `X.Y`, takes a branch of its own, `release/X.Y`, from
its release's tag, and is supported for two years, so each line overlaps the next by a year.

- **A fix qualifies for a long-term line** where it fixes a security issue or a bug that breaks a consumer. A feature
  never does.
- **A fix lands on `dev` first,** then is backported to each supported line, through the same gates, as
  [Branches](branches.md#long-term-lines) sets out. It's released from the line's branch as a patch, `X.Y.Z+1`.
- **A line's patch follows every release of its line,** and is never a pre-release.

## The public contract

A project states its public contract in its own documentation, and the stages' promises cover what it states:

- for a package, its public API: the types, members and behavior a consumer reaches;
- for a specification or a language, its syntax and its semantics;
- for a file format, a protocol or a command line a consumer depends on, that format, protocol or command line.

## Breaking changes

Compatibility is a strong preference: a project keeps its breaking changes few, and makes each one deliberately. A
break is the right choice where keeping compatibility would add complexity nothing else needs, keep a design the
project no longer holds correct, or block a meaningful improvement to its correctness, consistency, simplicity or
maintainability. A project never adds an option, a compatibility layer, a legacy implementation or a setting only to
keep a decision it no longer holds.

Each break:

- says what changes and why;
- names the consumers it affects, a private consumer by what it uses, never by its name, as
  [Filing a request](requesting.md#filing-a-request) sets out;
- gives its migration, beside it under the changelog's Breaking changes;
- updates the documents and the decision record it makes false;
- is verified against the consumers it affects, which pre-test the candidate that carries it, as
  [Requests](requesting.md#pre-testing-a-candidate) sets out.

Which releases take a break follows the [stages](#stages). A preview takes one with its migration. A release candidate
takes one only on the maintainer's explicit decision, recorded in the project's decision record: a decision for that
break, or, before the project's first stable release,
[a standing one](#a-standing-decision-before-the-first-stable-release). A stable release takes one only as a major
version. A project that takes a release adapts to what the release requires, as its migration says.

### A standing decision before the first stable release

A project's maintainer may record, once, a standing decision that the project's release candidates before its first
stable release take deliberate breaks. That decision is the explicit decision each break within its scope needs. A
break within its scope then needs no approval or decision entry of its own.

- **Compatibility stays a strong preference.** A break under the decision still meaningfully improves the project's
  correctness, consistency, simplicity, maintainability or public API.
- **Each break under it still meets every point above:** it says what changes and why, names the consumers it
  affects, a private consumer by what it uses, gives its migration under the changelog's Breaking changes, updates
  the documents it makes false and supersedes the decisions it changes, and is verified against those consumers. It
  passes its checks and the [independent review](verification.md#reviewing-a-change) a change to the public contract
  takes.
- **A significant architectural decision is still recorded** as any decision is, whether or not it breaks anything.
- **The decision ends when the project publishes its first stable release.** From then on, the stable rules hold, and
  a decision made before that release grants no exception to them.
- **A project without one** takes each break in a release candidate on an explicit decision for that break.

Before the first stable release, correcting a poor design costs the project's consumers one migration, while keeping
it costs every later consumer and maintainer. A release candidate is still meant to be fit for release, so each break
it takes is deliberate, justified, documented and verified.

The decision is an entry in the project's decision record, here in the form of
[the shared template](templates/decisions.md):

```markdown
## Release candidates break where a better design calls for it, until the first stable release

*May 4, 2026 · Decided by the maintainer · Accepted · In force*

- **Decision:** until the project publishes its first stable release, each release candidate takes a deliberate
  break wherever it meaningfully improves the project, under the rule for breaking changes. The decision ends when
  that release is published.
- **Why:** a better contract costs consumers one migration now, where a worse one costs every later consumer.
- **Alternatives:** a decision for each break, which adds an approval and an entry to every break this decision
  already justifies.
```

## Advancing a version

- **The declared product version is the version the next release carries.**
- **After a release,** the first change a consumer can notice advances the declaration and opens the changelog's
  next entry, in the same commit.
- **Where the maintainer explicitly asks for the next version to open before such a change,** it opens in a commit of
  its own, which advances the declaration and opens the entry, and the changes that follow join it. Ordinary
  development takes no approval and no commit for it beyond that.
- **The declaration advances by the smallest step that change requires:**
  - from `X.Y.Z-alpha.N` to `X.Y.Z-alpha.N+1`, or from `X.Y.Z-beta.N` to `X.Y.Z-beta.N+1`, for any change;
  - from `X.Y.Z-preview.N` to `X.Y.Z-preview.N+1`, for any change the preview's promise allows;
  - from `X.Y.Z-rc.N` to `X.Y.Z-rc.N+1`, for a compatible fix, a compatible addition, or a break the maintainer
    decided on, the changes a release candidate takes;
  - from a stable `X.Y.Z` to `X.Y.Z+1` for a fix, to `X.Y+1.0` for an addition, or `X.Y+1.0-preview.1` where it's
    tried first, and to `X+1.0.0-preview.1` for a break. Where the maintainer chooses, a version tried first starts
    at its first alpha or beta instead, as `X+1.0.0-alpha.1`.
- **The declaration is provisional until the release.** A later change that requires a larger step raises it, as an
  addition after a fix raises `X.Y.Z+1` to `X.Y+1.0`.
- **Leaving a stage is the maintainer's decision,** made when the contract is ready and set in the declaration. The
  last alpha is followed by the first beta or preview, the last beta by `X.0.0-preview.1`, the last preview,
  `X.0.0-preview.N`, by `X.0.0-rc.1`, and the last release candidate by `X.0.0`.
- **A contract version advances when its contract changes, or when the maintainer moves it to its next stage.** It
  advances by the same stages and steps as the product version.
  - The first change to the contract after a release advances its declaration and opens the next entry of its
    history, in the same commit.
  - Each later change before the next release joins that entry.
  - Moving a contract from `X.0.0-rc.N` to `X.0.0` changes only its version, and its history entry says so.
