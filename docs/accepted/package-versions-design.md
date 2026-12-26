# Package versions design

How a project that publishes packages releases only the packages that changed, while its maintainer still manages
one product version. It answers
[request 16](../../REQUESTS.md#16-a-release-publishes-only-the-packages-that-changed).

It's written for whoever builds or changes the release tooling, for a project that publishes packages, and for a
project that takes another's packages. [The roadmap](../roadmap.md) says where building it stands.

## The principle

Managing a release of any number of packages feels as close as possible to managing a release of one. The maintainer
chooses one product version, approves one release and runs one release command. A consumer upgrades to a product
release in one command, however many of its packages it references. Everything between is Dev-Workflows' own work, and
no project carries an exception of its own.

## The projects it reaches

**Every project that publishes packages versions them individually,** with no setting. A project publishes packages
where its release in `dev-workflows.json` gives `packagesArtifact`, the artifact its full gate keeps them in.
Individual versions reach every package the repository produces, and leave the product version and the assemblies'
versions alone.

- **A `dev-workflows.json` that sets `packageVersioning`** is refused by each operation that releases a project or
  installs a release, with a message that says to remove it. The shared automation goes on reading a file that keeps
  `single` or `individual`, while its project follows an earlier release.
- **Each release with packages but an alpha has a release manifest.** A step that needs it fails where it's missing or
  invalid.
- **A project that names no packages artifact** is released by its tag alone, and runs no comparison pass.
- **A package whose files carry the product version is published in every release.** Packages that promise one
  version between them, such as one library published to npm and to NuGet, each carry it, so they stay at one version
  with no setting and no group, as
  [Packages that promise one version between them](individual-versions-for-every-project-design.md#packages-that-promise-one-version-between-them)
  sets out.
- **A project's first release with a release manifest publishes every package once,** as the
  [first release with a release manifest](#kinds-of-release-and-their-edges) does. Its consumers then follow its
  packages' own versions, as [Consumers](#consumers) sets out.

## Terms

| Term | What it is |
| --- | --- |
| Product version | The version of a project's release: its declaration, its tag, its changelog entry, its candidate, and the release the request records name |
| Package version | The version a package carries: the product version of the most recent release that changed it |
| Release line | The releases that follow one another: `main`'s releases, or a long-term line's on `release/X.Y` |
| Baseline | The highest release below this one by Semantic Versioning's precedence that isn't an alpha, whose release manifest this release compares against |
| Fingerprint | A digest of a package's content packed at a fixed comparison version, which decides whether the package changed |
| Artifact digest | The SHA-256 of a package file as the full gate built it, which proves the file published is the file verified |
| Release manifest | `release-manifest.json`, the complete package set of one product release, every package with its version |

A fingerprint and an artifact digest answer different questions and never stand in for each other. A fingerprint is
the same for the same content at any version. An artifact digest changes with every byte of the file, its version
among them.

## Package versions

**A package's version is the product version of the most recent release that changed it.** A release publishes only
the packages that changed. An unchanged package keeps its version and isn't published again. Nobody sets a package's
version: the release tooling derives it.

Where only Maps changes in `preview.33`, and Charts in `preview.34`:

| Package | `preview.32` | `preview.33` | `preview.34` |
| --- | --- | --- | --- |
| `Product.Core` | 32 | 32 | 32 |
| `Product.Maps` | 32 | **33** | 33 |
| `Product.Charts` | 32 | 32 | **34** |
| `Product.Localization` | 32 | 32 | 32 |
| `Product.Localization.Json` | 32 | 32 | 32 |

A package's version names the release that published it, so its tag, its GitHub release and the artifact digests that
release recorded are found from the version alone. Everything that has to trust a carried-forward package uses that.

The product version keeps its one declaration, in the project's sources, as
[Versions](../versions.md#what-carries-a-version) sets out. Package versions have no declaration: they're derived each
time a candidate is built.

## What a release publishes

A release publishes a package for one of three reasons, decided in this order:

1. **It changed:** its fingerprint differs from the baseline's, or the baseline doesn't hold it.
2. **A dependency it pins exactly was published,** while the release is a pre-release.
3. **It's a pre-release of a stage the release leaves,** as every `1.0.0-preview.N` package is when the release is
   `1.0.0-rc.1`.

Every other package is carried forward at its version. A package published raises its floors, as
[Dependency floors](#dependency-floors) sets out, but a floor is never a reason to publish.

### Fingerprints

The candidate's gate packs every package a second time, at the comparison version `0.0.0-fingerprint`, with no
commit stamped. Everything in the package that names a release is then the same for every release, so what's left to
differ is what the package ships.

For .NET, the comparison pass sets these as global properties on its pack command, since the compiler makes its
choices as a project is evaluated, before a targets file the project imports is read:

| Property | Why |
| --- | --- |
| `Version=0.0.0-fingerprint` | Fixes every version the package and its assemblies carry |
| `ContinuousIntegrationBuild=true` | Maps source paths, so the folder a build runs in leaves no trace |
| `EnableSourceLink=false` | Source Link writes the commit into the symbols, and the assembly carries their identity |
| `IncludeSourceRevisionInInformationalVersion=false` | Keeps the commit out of the informational version |
| `RepositoryCommit=fingerprint` | Fixes the commit the nuspec's repository names |
| `RepositoryBranch=fingerprint` | Fixes the branch it names |

A nuspec whose repository names any other commit or branch is refused.

The fingerprint is a SHA-256 over the package's entries, each as its path and the SHA-256 of its bytes, sorted
ordinally, and headed by the algorithm's version. An npm entry adds its execute permission, which npm keeps as it
installs the package. A package holding a path twice, or a path with a control character, is refused.

| Part of the package | In the fingerprint |
| --- | --- |
| Compiled assemblies and reference assemblies | Yes |
| Embedded resources, static web assets, locale files, scripts | Yes |
| Shipped build files, such as `build/` and `buildTransitive/` targets | Yes |
| The README, the license and the notice | Yes, with a documentation link at the release's tag read as version-neutral, as [Documentation links at the release's tag](#documentation-links-at-the-releases-tag) sets out |
| Dependencies on other projects' packages, with their versions | Yes |
| Dependencies on the same project's packages | By id, target framework and, in a nuspec, whether each is a [declared pin](exact-dependency-pins-design.md#concepts), since [propagation](#propagation) decides their versions: the nuspec or `package.json` is read with their ranges left out, and a declared pin's range read as a pin |
| An npm entry's execute permission | Yes |
| A static web assets manifest's times: each asset's `LastWriteTime` and each endpoint's `Last-Modified` header | No, since a build stamps a file it generates as it writes it, and the asset's content shows in its own bytes, its fingerprint, its integrity and its `ETag` |
| The package's own version, the commit and the release-notes link | No, constant at the comparison version |
| ZIP timestamps, the OPC parts `[Content_Types].xml`, `_rels/` and `package/services/`, and `.signature.p7s` | No |
| Symbols, the `.snupkg` | No, since they follow the assemblies they describe |

A package packed at another version than the comparison version, or with a dependency on the same project's package at
another version, is refused, since either would put a release's version into its fingerprint.

**Deterministic.** The compiler derives each assembly's identity from its content, and those properties leave no
commit in it. What a build can still pick up is its surroundings: a static web assets manifest records the folder it
was built in, and a Razor component library's assembly varies with its folder. The comparison pass holds the folder
constant:

- **It builds at one fixed path,** beside the project's own checkout, in the folder that holds it, the same for every
  release, so a repository checked out beside the project resolves there too.
- **It builds twice, in turn,** each time in a fresh checkout at that path with its own intermediate and output
  directories. The second checks out the same tree as another commit, on a branch of its own, so whatever a package
  takes from the commit or the branch differs between the two.

The gate fails where any package's two fingerprints differ, so a compiler's or a packer's nondeterminism shows, and so
does a package that names the commit. A source of nondeterminism is then found as a failure rather than as a package
published for nothing. Fingerprints are taken only in a full gate, on the operating system and the SDK the project
pins, and a fingerprint taken anywhere else is never compared.

**No missed change.** Every byte a consumer receives is in the fingerprint, but for what's constant by construction
and what propagation decides, so a change to what a package ships always changes it. A change to a dependency of
another project, such as a raised floor on `Microsoft.Extensions.Logging`, is part of the package's content and
changes it too.

**An SDK update** that changes compiled output changes the fingerprints of the packages it changes, and they're
published. An update that leaves the output alone publishes nothing.

**The algorithm has a version,** recorded in every release manifest. A release whose algorithm differs from its
baseline's publishes every package once, as a project's first release with a release manifest does, since
fingerprints of two algorithms can't be compared. It's an explicit migration: the release notes say every package was
published because the algorithm changed, and no historical toolchain or comparison is kept to avoid it.

#### Documentation links at the release's tag

**A link in a package's documentation into the project's own repository at the declared release's tag is read as
version-neutral,** so a package whose documentation only moves its links to the next release keeps its fingerprint, as
[its decision](../../DECISIONS.md#a-packages-fingerprint-reads-its-documentations-links-at-the-releases-own-tag-as-version-neutral) sets out. Shipped documentation keeps linking at the release it
ships with, as the writing standard asks: a package carried forward keeps its README with links at the release that
published it, and a package published anew carries links at the release that publishes it.

- **An eligible link** is a link the documents check reads in a Markdown file the package ships: an inline link or
  image, a reference definition, or an HTML link or image, in prose outside code blocks and inline code. Its target is
  a GitHub link into a repository at a ref, the form the documents check reads, with the project's own repository and
  the tag `v<the declared version>` exactly.
- **The fingerprint hashes the file with each eligible link's tag read as `[release]`,** a ref no tag can be, and
  with everything else as the package holds it: the link's path, query and fragment, and all the text around it.
- **Nothing else is normalized:** a link to another repository or to an earlier release, a version in prose or an
  example, a dependency's declaration and executable content stay as they are. The README stays in the fingerprint.
- **Only the fingerprint reads it so.** The published package, its artifact's digest and the documents check's link
  validation are unchanged.

### Propagation

Content comparison and propagation are separate steps. The first finds the packages that changed in themselves. The
second walks the dependency graph from them, in dependency order, to find what else must be published.

- **While the release is a pre-release,** a package depends on the same project's packages at their exact versions,
  as [Packages](../packages.md#dependencies) sets out. A package whose exact pin names a package being published is
  published too, transitively, or NuGet would reject the set: `Maps 33` pinning `[Localization 33]` beside `Core 32`
  pinning `[Localization 32]` doesn't resolve. A change low in the graph therefore publishes everything above it.
  That's accepted: during the previews it costs publications, and never correctness.
- **From the stable release on,** a dependency names its lowest compatible version, and a dependency's new version
  publishes nothing above it, as [Dependency floors](#dependency-floors) sets out.
- **A package that declares a pin on a package being published is published too, at every stage,** transitively, as
  far as the declared pins reach, as [Exact dependency pins](exact-dependency-pins-design.md#propagation) sets out.

### Stage promotion

Moving between stages is itself a reason to publish, so a good preview advances to a release candidate without an
artificial change.

| Transition | Published |
| --- | --- |
| `preview.32` to `preview.33` | The packages that changed, and their propagation |
| `preview.33` to `rc.1` | Every package still at a pre-release of an earlier stage, at `rc.1` |
| `rc.1` to `rc.2` | The packages that changed, and their propagation |
| `rc.2` to `1.0.0` | Every package still at a pre-release, at `1.0.0` |
| `1.0.0` to `1.1.0-preview.1` | The packages that changed, and their propagation |
| `1.1.0-preview.2` to `1.1.0` | Every package at a `1.1.0` pre-release, at `1.1.0` |

A stable release never depends on a pre-release, and the rule guarantees it: by the stable release, every package
still at a pre-release is promoted.

### A release with nothing to publish

**A release that changes no package publishes none.** Its release manifest lists every package at the version its
baseline gives, and the release check holds each to its own release's digest and to every destination. Its GitHub
release holds the release manifest and its digests alone, with notes that say the release publishes no package. The
release command says so before the maintainer approves the release.

A project that publishes no packages at all, such as an application, is released by its tag, and the rule doesn't
reach it.

## Dependency floors

One rule holds for .NET and npm alike, and nobody sets a floor:

- **An unchanged stable package keeps its floors,** since it isn't published again.
- **A stable package published again raises its floors** on the same project's packages to their versions in the
  release manifest, the set it was built and tested with.
- **A dependency's new stable version alone publishes nothing above it,** but for a package that declares a pin on
  it.
- **A pre-release keeps its exact pins,** and their [propagation](#propagation).
- **A declared pin stays exact at every stage,** as [Exact dependency pins](exact-dependency-pins-design.md) sets out.

No analysis decides whether an older floor would still hold. A newer package can rely on a dependency's corrected
behavior without referencing a single new member, as a package relying on a fix to the build targets another package
ships does, so binary compatibility alone can't establish it.

**Package validation** compares each package with its own previous version, the one its baseline entry names, rather
than with the product's previous release, which may never have published it.

## The release manifest

One release manifest belongs to each product release and lists the complete package set, carried-forward packages
included.

```json
{
  "manifest": 1,
  "repository": "owner/product",
  "version": "1.0.0-preview.34",
  "commit": "<the tagged commit's SHA>",
  "baseline": {
    "version": "1.0.0-preview.33",
    "manifest": "sha256:…"
  },
  "packages": {
    "Product.Charts": "1.0.0-preview.34",
    "Product.Core": "1.0.0-preview.32",
    "Product.Localization": "1.0.0-preview.32",
    "Product.Localization.Json": "1.0.0-preview.32",
    "Product.Maps": "1.0.0-preview.33"
  },
  "fingerprints": {
    "algorithm": 2,
    "packages": {
      "Product.Charts": "sha256:…",
      "Product.Core": "sha256:…"
    }
  }
}
```

- **Keys are package ids,** as the packages are published.
- **`packages`** is what a consumer and a tool read: each package's version in this release.
- **`fingerprints`** is what the next candidate compares against. It holds a fingerprint for every package, so the
  baseline is always one release manifest away.
- **`baseline`** is the release this one was decided against: its product version, and the SHA-256 of its release
  manifest, or `null` where that release holds none. `baseline` itself is `null` where no release is below this one.
- **Artifact digests stay out of it.** They stay in the gate's record and beside each package on the GitHub release
  that published it.

**Where it comes from.** The candidate's gate writes it beside the packages it built and records it in the gate's
record. The release check holds it to that record. The release workflow attaches it to the tag's GitHub release with
the packages, before publishing any. Each package keeps declaring its dependencies in its own metadata, so the
release manifest is never needed to install a package, only to take a release's whole set.

## Building with individual versions

The candidate's gate builds in two passes:

1. **The comparison pass** packs every package at `0.0.0-fingerprint`, twice at one fixed path, as
   [Fingerprints](#fingerprints) sets out, takes the fingerprints, reads the baseline's release manifest from its
   GitHub release, and decides what's published and at which version.
2. **The release pass** writes each package's version and floors to a versions file for the run, packs every package
   from it, and keeps those being published. It drops each carried-forward package's rebuild before anything restores
   from its folder, since the rebuild has the published package's id and version with other bytes. A check that needs
   the complete set restores each carried-forward package as published, as
   [Carried-forward packages](#carried-forward-packages) sets out.

Dev-Workflows ships what reads the versions file into each ecosystem's build:

- for .NET, a targets file MSBuild reads after each project's `Directory.Build.targets`, and in a multi-targeted
  project's outer build, which packs it, through arguments the job gives its pack, so no project imports it. It sets
  each project's `Version` and `PackageVersion`, so a project reference packs as a dependency at its package version
  and, under a pre-release, at it exactly. It fails the pack of a packable project it gives no version, and of one
  whose id or version is set again after it;
- for npm, a step that writes each `package.json`'s version and its dependencies on the same project's packages
  before `npm pack`.

A project's own build never decides a version. The full gate on any branch runs the comparison pass too, reading the
release manifest of the latest release, so a candidate's outcome is known before it's cut.

**Each pack job runs the comparison pass through Dev-Workflows' action,** in the job's checkout of the commit it checks.
The job gives the action three things:

- the PowerShell that writes to its output the product version the commit declares;
- the PowerShell that packs the job's packages: into the folder `PACKAGES_DIRECTORY` names, passing the MSBuild
  arguments `PACKAGE_PROPERTIES` holds to .NET's pack, and packing npm's packages, and their dependencies on each
  other, at the version `PACKAGE_VERSION` holds;
- the folder holding the decisions of the jobs before it, where it follows any.

Each command runs in a PowerShell of its own, in the checkout, as a workflow's `pwsh` step runs its script, without
the variable that carries the action's token.

The action fails where any package's two builds fingerprint differently. It refuses a commit that holds submodules,
since its builds check out the commit without them. It refuses a package that depends on another of the project's
packages, one the baseline's release manifest lists or one at the comparison version, where neither the job nor an
earlier job holds that package, since the jobs run in the order of their packages' dependencies. It writes the job's
decisions, and the versions of its own and the earlier jobs' packages, which the release pass reads. It keeps the
decisions with the run, for the jobs after it and the step that gathers the packages, each leg of a matrix under a
name of its own.

**Where the version the commit declares is released already, or is an alpha,** the action compares against that
release, or for an alpha against its baseline, names the packages that changed since, still holds each package's two
builds to each other, and decides nothing. No release can take a released version again, and an alpha publishes no
package, so decisions would serve no release. It reads no earlier job's decisions and keeps none. The next candidate,
of a product version not yet released, decides what's published.

### Carried-forward packages

A carried-forward package is taken as it was published, and never rebuilt:

| Purpose | Source |
| --- | --- |
| Installation and integration tests | The GitHub release that published it, or the registry |
| Its artifact digest | The GitHub release that published it |
| Its availability | The registry |

- **A check restores into a cache of its own,** so no copy an earlier restore left stands in for the package.
- **It holds what the restore resolved to the release manifest** through `Test-PackageResolution`, as
  [Consumers](#consumers) sets out.
- **A rebuild of a carried-forward package never stands in for it,** since the rebuild has the published package's id
  and version with other bytes.

### More than one pack job

A project can pack its packages in more than one job, such as one for each operating system a package needs.

- **The jobs run in the order of their packages' dependencies:** a job's packages depend only on its own and on
  earlier jobs' packages.
- **Each job takes its own fingerprints,** twice, and decides its own packages against the baseline's release
  manifest.
- **A job reads the decisions of each earlier job,** so a package that pins an earlier job's package exactly is
  published where that package is, and its dependencies name their versions.
- **The step that gathers the packages merges every job's decisions into one release manifest,** through
  Dev-Workflows' release manifest action, and writes it beside the packages. The jobs' decisions agree on the version,
  the baseline and the fingerprint algorithm. The step refuses a package that two jobs decided, and holds the packages
  to the decisions, as [Verification](#verification) sets out.
- **A job whose packages are never published,** such as one that packs them only to check them, packs at a version of
  its own choosing and takes no part in the decision.

## Verification

The candidate's gate shows the release correct, and the release check shows that what's released is exactly what
passed:

| Check | Holds when | Candidate's gate | Release check |
| --- | --- | --- | --- |
| Reproducible | Each package's two comparison builds fingerprint alike | Yes | No |
| Reasons | Each package published has one of the three reasons, and each carried-forward package has none | Yes | No |
| Versions derived | Each package published carries the product version, and each carried-forward package its baseline version | Yes | No |
| Versions | Each package is at the version the release manifest lists | Yes | Yes |
| Dependencies | Each dependency on the same project's package names its package version, exactly under a pre-release and as the release manifest's version for each package published from the stable release on, and no stable package depends on a pre-release | Yes | Through the files it holds to their digests |
| The set | The complete set installs and runs together at the release manifest's versions | Yes | No |
| Release manifest | The release manifest names the tested set, and the gate's record names the release manifest | Yes | Yes |
| Carried forward | Each carried-forward package's file, taken from the GitHub release its version names, matches the artifact digest that release recorded | Yes | Yes |
| On the registry | Each carried-forward package is on every destination it's published to, at its version, with its file's content, as [the publishing design](publishing-design.md#every-package-at-every-destination) compares it | No | Yes |
| Baseline | The baseline the release manifest records is still the product version's baseline, its release manifest by its digest | Records it | Yes |
| Released files | The packages attached and published are exactly those the gate built and recorded, each by its artifact digest | Records them | Yes |

**The baseline is checked by one implementation at each stage before the packages are attached:** by the release
command before it signs, promotes or pushes the tag, by the release check, and by the release workflow again just
before it attaches the packages, which starts their publication. A rerun after that goes on from what was attached. A
baseline that changed since the candidate, as where a long-term patch is released during the pre-test, refuses the
release until the candidate's gate runs again, which compares afresh.

**Trusted copies.** nuget.org repository-signs each package it accepts, so a package downloaded from it differs from
the file the gate built. A carried-forward package is therefore checked against the file attached to the GitHub
release that published it, byte for byte, by the artifact digest recorded there. nuget.org is asked only whether it
holds the version.

## Publication

- **Only the packages published in this release are pushed,** in dependency order, to every feed.
- **A publication that stops partway runs again** and pushes what the feeds lack, each once its artifact digest
  matches. It uses the release manifest and the packages the first run checked and attached to the tag's GitHub
  release, and never builds or decides again. Carried-forward packages are never pushed.
- **A GitHub release that exists without its digests,** as one created by hand, is checked before anything changes
  on it. An attachment with the name and the digest the release expects is kept. One with an expected name and
  another digest, and any other attachment, refuse the release.
- **The GitHub release's notes list the packages it published** and their versions, written by the release workflow
  from the release manifest, beside the release manifest itself. The workflow writes them between markers of its own
  and updates that part alone on each run, so notes written by hand outside it stay. Markers that are malformed or
  ambiguous refuse the release. The notes also name each package the release before it listed and this one doesn't,
  read from that release's release manifest, and are written alike on a GitHub release made outside the workflow.
- **The destinations are set in one configuration,** which the release command, the release check and the
  publication workflow read: nuget.org and the npm registry, unless the project configures others. Credentials stay
  out of it, as the [publishing design](publishing-design.md) sets out.
- **A registry lookup retries what may pass on its own:** a transient network failure, a server error or a rate limit, a
  bounded number of times with increasing delays, honoring `Retry-After`, within one deadline its tries and waits share.
  A try still running at the deadline is stopped there, however its answer is arriving, and the lookup has no other
  timeout to configure. It retries a missing version only where the version is expected, as for a carried-forward
  package, and fails at once on a permanent configuration or authentication error. A version still missing fails, naming
  the registry, the package and the version.
- **A lookup's deadline is ten minutes,** and an hour for a version the registry accepted, which nuget.org can take
  most of an hour to list: after a push, or a push answered as a duplicate. Its waits for that listing grow to five
  minutes, and repeat until the hour ends.

## Kinds of release and their edges

| Case | Behavior |
| --- | --- |
| A project's first release | Has no baseline, so every package is published |
| A project's first release with a release manifest | Publishes every package once, establishing its first release manifest and its fingerprints |
| A new package | Isn't in the baseline, so it's published at the product version |
| A removed package | Is missing from the release manifest, and the release notes name it. Its deprecation stays the maintainer's step, as [Packages](../packages.md#identity) sets out |
| A long-term patch | Compares against its line's previous release, and publishes what changed at the patch's version |
| A release after a long-term patch | Compares against the patch where it's the highest release below, as `1.3.0` on `main` against `1.2.1` on `release/1.2`, so a package unchanged since the patch keeps the patch's version |
| A tip build | Publishes every package at the tip version, since a tip build promises nothing and the next replaces it. It serves development and early integration, and never stands in for a candidate's final pre-test, since a set of one version can pass where the candidate's mixed versions fail |
| A release that changes no package | Publishes none, and its release manifest carries every package forward |
| A single-package project | Follows the same rules with one entry, and needs no configuration |
| A project without packages | Is released by its tag alone |

## Consumers

**One command upgrades a consumer to a product release.** Dev-Workflows' command reads a release manifest, from the
product's GitHub release or from a candidate's feed, and sets the version of every reference the consumer already has
to one of the product's packages. It reads an MSBuild attribute in either quote, as MSBuild does, and keeps the quote
a version is given in:

- a `PackageReference`'s version;
- a `PackageVersion` in `Directory.Packages.props`;
- a `GlobalPackageReference`'s version, which applies to every project that takes its versions from that file;
- a version property its references share, which it replaces with each reference's own version, since the product's
  packages no longer share one, removing its definition from each `PropertyGroup` once no MSBuild file reads it,
  through a property function included, unless the .NET SDK reads it to version the consumer's own build, as it reads
  `VersionPrefix`;
- a dependency in `package.json`, in each field npm installs from, leaving `peerDependencies` as they are, so a folder
  that names a package of the product as a peer alone fails the check after restoring where it resolves another
  version.

The command also reads the versions from a file that lists them as a release manifest does. The product's own examples
upgrade this way to the versions their build's pack jobs decided, since no release holds those packages yet.

It adds no package the consumer doesn't already resolve and removes none, so the consumer keeps choosing which
packages it installs. It knows the product's packages by the release manifest's ids, never by a prefix they share,
so another project's package under the same prefix is left alone. It never changes a tool manifest, such as
`.config/dotnet-tools.json`, since a consumer takes a tool on its own, even one the release manifest lists. It refuses
a `packages.config` that lists one of the product's packages, since it sets versions in MSBuild files alone.

It refuses one of the product's packages taken as an MSBuild SDK, naming the file: in `global.json`'s `msbuild-sdks`,
or in an MSBuild file through a `Project`'s `Sdk`, alone or with its version, an `Sdk` element or an `Import`'s `Sdk`.
An SDK takes the version `global.json` or the file naming it gives, which no package reference sets.

**Every package of the product a consumer resolves takes the release manifest's version,** the ones a project or an
npm folder reaches only through another as well as the ones it references. NuGet resolves a dependency's lowest
applicable version, so a consumer referencing `Product.Core 1.2.0` alone would otherwise keep `Product.Localization`
at the `1.2.0` floor where the release carries `1.2.1`. Each project is pinned for what it resolves, since another
project referencing a package directly doesn't move the version this one resolves.

- **With central package management,** the command pins each such package with a `PackageVersion` in the central
  file the project takes its versions from, where the project evaluates none, and turns on
  `CentralPackageTransitivePinningEnabled` in that file, which pins a version without adding a reference. It reads both
  through MSBuild for each project, so another central file's versions and settings never stand in for the project's
  own. A project that keeps transitive pinning off after that fails the command.
- **Without it,** the command adds a reference to each such package at the release manifest's version in the project
  that reaches it, a package the project already resolves. A project outside the consumer's folder fails the command.
- **A package a project references in any of its frameworks is one it references,** so a framework that reaches it
  only through another is never pinned with a second reference, and the check after restoring finds the framework
  that resolves another version.
- **On npm,** it pins each such package through `overrides`.
- **It adds each pin in a group of its own,** at the end of the file, so a pin never lands inside a reference or a
  conditional group.
- **It restores what NuGet's restore graph names,** as MSBuild evaluates it for a restore: the consumer's whole
  solution, every project in it whatever its kind and each project they reference, and each other project under the
  consumer's folder, of any kind, whose restore graph resolves one of the product's packages, as its references, its
  lock file or its last restore's assets file show. Such a project is a sample outside the solution, or one whose
  reference comes from a file it imports or applies to one of its frameworks. A project the solution file lists is the
  solution's, even where its restore graph leaves it out, as it leaves out a shared project. It restores never in locked
  mode, and with `--force-evaluate`, so every lock file is rewritten, its tests' included, and a locked restore
  elsewhere reads what the command pinned. A restore that fails, such as for a workload the machine lacks or an advisory
  the consumer refuses, fails the command with the restore's own message.
- **A project with no assets file,** as in a fresh clone, is restored once, alone and with its own configuration, where
  its references name none of the product's packages, so its assets file shows whether it reaches one through another
  package. It restores as the consumer's own restore does: a project that keeps a lock file restores through a copy of
  it in the consumer's `.sandbox`, so its pins hold where they're current, and its lock file and its references' stay as
  they are; one without restores without writing one. This holds for each project in the restore graph of a project
  outside the solution, the projects it references included, wherever they are, since a pre-test restores that project
  alone.
- **A project whose restore graph MSBuild can't read,** such as a test's fixture or a project for a workload the machine
  lacks, is read from its text, its lock file and its last restore's assets file beside it. Where one of them names one
  of the product's packages, MSBuild's error fails the command, and so does a lock file or an assets file that can't be
  read, naming that file. Otherwise the command leaves the project as it is and lists it among what it returns as not
  read, naming it.
- **It searches the consumer's folder without following a link,** a symbolic link or a junction, which may lead
  outside the folder or above it.
- **It installs with npm alone.** It installs each folder that keeps npm's lock file, `npm-shrinkwrap.json`, which npm
  reads first, or `package-lock.json`, and whose `package.json` or lock file names one of the product's packages. It
  refuses a folder that depends on the product and installs with yarn, pnpm or bun, through a lock file of its own or
  of the workspace it belongs to, and any such lock file under the consumer's folder that names one of the product's
  packages, such as one it reaches through another, since those keep pins and lock files of their own. A name within a
  scope, such as `@other/charts`, is never taken for the unscoped package it ends in.
- **After restoring,** it holds what each project and npm folder resolved to the release manifest through
  `Test-PackageResolution`.
- **It leaves the build and the tests** to the consumer's gate, and the consumer's own documents to the consumer.

**`Test-PackageResolution` checks what a restore resolved,** for NuGet and npm alike, and changes nothing. It reads
what each project resolves from the assets file its restore graph names, wherever the consumer's build writes it, and
what each npm folder resolves from its lock file, directly and through other packages. It fails where any of the
product's packages resolves to a version other than the release manifest's, naming the project or folder, the version
expected and the version resolved, and where a project has no assets file where its restore graph names one. A project
whose last restore logged an error fails too, whatever package the error names, since that restore resolved part of the
project's graph at most. A project the restore writes no assets file for, such as one that keeps `packages.config`,
resolves no package through NuGet's restore. An npm lock file records each package a `package.json` names in
`dependencies`, `devDependencies` or `optionalDependencies`, and a peer dependency only where npm's configuration
installs it, so a peer needs no record, and a peer the lock file records is checked as any other package. A consumer
resolves only the product's packages it uses. A check of the complete set also fails where a
package the release manifest lists is resolved by no project or folder it checks.

**Pre-testing a candidate uses the same command against the candidate's actual release manifest and packages,** in the
consumer's snapshot worktree, committing nothing, as
[How a consumer tests a candidate](../requesting.md#how-a-consumer-tests-a-candidate) sets out. The candidate's feed
holds the complete set: the packages the gate built, and every carried-forward package taken from the GitHub release its
version names and checked by its artifact digest. The command checks the feed against its release manifest: each
package the manifest lists, at its version, in one file, and no other package.

- **The command writes a NuGet configuration file in the consumer's `.sandbox`** for each solution or project it
  restores, holding the configuration the restore graph names for it, merged from each of its files as NuGet merges
  them, its sources and mappings included, and the sources the restore reads. Its package sources are the enabled
  sources its mapping names, and every enabled source where NuGet Audit, on unless a project turns it off, reads them,
  as where the configuration enables no audit source. Its audit sources are the enabled ones. It keeps the credentials
  and client certificates of the sources it keeps. NuGet matches a mapping to its source without case, and a credential,
  a client certificate or a disabled source to its source by the exact case of its key, and the file matches each the
  same way. A line of `disabledPackageSources` after the section's last `<clear />` disables the source it names
  whatever its value, `false` included. The file is read alone, so it leaves out every other source, a disabled one and
  the line disabling it included, since a source's location can carry a token. It adds the feed, and maps each package
  the feed holds to it by its exact id, and removes that exact id from any other source's mapping, which would make that
  source eligible too. Every other package stays on the source the consumer maps it to. A consumer whose own
  configuration clears its sources still finds the candidate's packages, and a package the feed doesn't hold is never
  sent to it. Since the feed holds the complete set, no package of the product is sent anywhere else.
- **A consumer that maps no package keeps every source its restore takes:** the command maps every other package to
  each source its configuration enables and to each source MSBuild adds, such as through
  `RestoreAdditionalProjectSources`, which NuGet names by its location.
- **The file stays for the consumer's own restore against the feed,** so it holds the credentials a restore reads and
  never the API keys a push reads, and is created its owner's alone, replacing any file at its path, so no one else
  opens it at any moment. On Windows, its access list holds the current user alone, with full control and no entry
  inherited from its folder. Elsewhere, its mode lets its owner alone read and write it.
- **A solution restores with one configuration,** where NuGet reads each project's own folder, so the command refuses
  a solution whose projects read different configuration files, as their restore graph names them.
- **Each other project restores alone,** without the projects it references, with a configuration merged from the files
  its restore graph names for it. The consumer's own restore of it reads that configuration for it alone, and each
  project it references reads its own, so a sample that reads a configuration of its own and references a project of the
  solution restores as the consumer's own restore restores it. A pre-test's restores write the assets files of the
  projects the solution's restore reaches and of each project restored alone. A project such a restore reaches that
  resolves one of the product's packages, as its references, its lock file or its assets file show, fails the command
  before it sets a version where no restore of a pre-test writes its assets file, since an assets file an earlier build
  left is no current one. The command names it. A project the search collects restores alone where it resolves one of
  the product's packages, since the other project's restore graph reads it as its own does.
- **The feed holds only the release's version of each of the candidate's packages,** so where a package depends on an
  earlier version of another, NuGet resolves the release's version by an approximate match, and warns for a project
  that keeps no lock file. The command's first restore takes NuGet's other warnings as warnings, and that one as a
  message, which a `-warnaserror` in a response file can't make an error. The command pins each package NuGet matched
  that way, which clears the warning. It knows such a package by the warning, or, for a project that keeps
  a lock file, by a version above the highest that any package of the same target asks for at least. It then restores
  again with the consumer's own warning settings, so a warning the consumer takes as an error still fails the
  pre-test.
- **npm installs each of the product's packages from its file in the feed,** since a folder serves no registry. The
  command pins each of the feed's packages that a folder using the product doesn't depend on directly before it
  installs, since npm finds a package reached through another in the feed alone.
- **Each test restores into a package folder of its own,** since the candidate carries the version its release will
  publish. The folder is in the `.sandbox/packages` of the consumer's main working tree, whatever worktree the test
  runs in, and is named for the consumer's path and the feed's digests. Each consumer and each of its worktrees takes
  its own, and a candidate cut again under the same version is restored afresh. npm installs from copies of the feed's
  files in a folder named for the digests, since npm keeps what it installed from a path while the path stays the
  same. A `.consumer` file in the package folder names the consumer, and the cleanup releases the folder once the
  consumer is gone or a later test of it replaced the folder. After restoring, the command fails where a package of the feed
  that a project resolves isn't the feed's file.

**A tool built against a product release** reads the release manifest through Dev-Workflows' command that downloads
it from the release and checks it against the release's record. The tool writes its own record of what it was built
against from there. Dev-Workflows reads and verifies release manifests, and never knows a tool's record format.

## The records

- **`CHANGELOG.md`** describes what a consumer can notice in each release. A change listed under a release is carried
  by the packages that release published, each at the release's version. The changelog doesn't list package versions,
  since the candidate command dates it before the gate decides them.
- **The GitHub release notes** list the packages the release published, written by the release workflow.
- **The release manifest** is the complete inventory.
- **The request records** keep naming the product release that answers a request.

## Adoption

### A project that publishes packages

- **Its `dev-workflows.json`** names the packages artifact in its release, and sets no `packageVersioning`.
- **Its pack jobs** pack through the arguments that read Dev-Workflows' targets for the versions file. Its exact
  pinning of pre-release dependencies stays as it is, now reading each referenced project's package version.
- **Its package metadata that names a release,** such as a release-notes link, reads the package's own version, so
  it's constant at the comparison version.
- **Its full gate** runs both passes, the reproducibility check, and the full-set install check at the release
  manifest's versions.
- **Its release workflow** takes Dev-Workflows' actions that attach the release manifest, verify the carried-forward
  packages and push only what the release published.
- **Its packages' files carry no release's version,** such as a version in a README's example, unless the package is
  to be published in every release, as packages that promise one version between them are. A documentation link at
  the release's tag doesn't carry it, as
  [Documentation links at the release's tag](#documentation-links-at-the-releases-tag) sets out.
- **Its package validation** compares each package with its own previous version.
- **Its README's install section** points a host at the upgrade command for upgrading.

### A tool that records the release it was built against

A tool that bundles some of a product's packages, and checks at run time that a project resolves the versions it was
built against, records and checks each package it relies on, since under individual versioning one package can move
while another doesn't.

- **Its record** keeps the product release it was built against, and gains the version of each package it bundles,
  read from the release manifest of that release through Dev-Workflows' command.
- **Its release check** holds those versions to the release manifest.
- **At run time,** it compares the version a project resolves for each package with its record. A difference is
  uncertainty, never incompatibility by itself, as before.
- **A later product release** that leaves those packages alone keeps them at their versions, so the tool recognizes
  them as a match without knowing the release exists, and needs no release of its own.

### A consumer of a project that publishes packages

- **A shared version property stops working** at the first release that carries a package forward, since the
  product's packages no longer share one version. The upgrade command replaces it with each reference's own version
  once, and keeps them current after.
- **Packages reached only through another** are pinned to the release manifest's versions too.
- **Pre-testing** moves from overriding one version to running the upgrade command against the candidate's feed.
- **Requests** keep naming the product release.

## Migration

1. **Dev-Workflows** releases the capability: the rules, the actions, the build integration, the upgrade command and
   the command that reads a release manifest.
2. **A project** takes that release, removes `packageVersioning` from its `dev-workflows.json` where it's there, and
   takes up [Adoption](#a-project-that-publishes-packages). Its next release publishes every package once, with its
   first release manifest or for the fingerprint's new algorithm. A consumer's shared version property still works for
   that release.
3. **A tool that records the release it was built against** takes the release manifest reading and the per-package
   check, and its next release records the packages of the product release it targets.
4. **Each consumer** runs the upgrade command at the first release of the product after its baseline.

Each step lands in its own project, through its own session and gates.

## Turned down

- **Normalizing compiled assemblies after building them,** which is fragile where a fixed comparison version makes
  the content equal by construction.
- **An aggregate package pinning a release's set,** which takes the choice of packages from the consumer.
- **Independent semantic versions per package,** which brings back the per-package decisions this design removes. A
  product major's over-signalling to packages with only additions is accepted.
- **Listing package versions in the changelog,** which the candidate command can't know when it dates the entry.
- **Another compatibility numbering for a tool that records a release,** where a version difference already means
  uncertainty.
- **Checking carried-forward packages against nuget.org's copies byte for byte,** which its repository signature
  changes.
- **Keeping a republished package's floors where its member references still resolve,** which needs an analyzer of
  its own and still can't establish behavioral compatibility.
- **A tip build standing in for a candidate's final pre-test,** since a set of one version can pass where the
  candidate's mixed versions fail.
- **Rebuilding the baseline's tag with a new fingerprint algorithm,** which depends on the old toolchain still
  building.
- **Packing the same compiled assemblies twice for the reproducibility check,** which can't see a compiler's
  nondeterminism.
- **Leaving a static web assets manifest's folder out of the fingerprint,** which still leaves a Razor component
  library's assembly varying with its folder.
- **Setting each checked-out file's time before the comparison build,** which can't reach a file the build generates,
  such as a scoped CSS bundle.
- **Setting a generated file's time inside the build,** which hooks the SDK's own targets and breaks as they change.
- **A setting that keeps one version across every package,** `packageVersioning`'s `single`, where the packages that
  promise one version keep it through their own files, as
  [Individual versions for every project](individual-versions-for-every-project-design.md#turned-down) sets out.
