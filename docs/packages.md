# Packages

What a project's packages hold, how they declare their dependencies and their metadata, how they're verified, and how
consumers receive them, on npm and on NuGet. How a commit becomes a release, and the step that publishes its packages,
are in [releases](releases.md).

## Identity

- **A package has one id,** which it keeps once published. A package published under a new id is a new package. The
  package it replaces is deprecated, and the deprecation names the new one.
- **Every package a release publishes carries the release's product version,** as the
  [version rules](versions.md#what-carries-a-version) set out. A project that
  [versions its packages individually](versions.md#individual-package-versions) carries each other package forward,
  at the version of the release that last published it.

## Contents

- **A package holds what a consumer needs to use it:**
  - its runtime files;
  - the declarations a consumer compiles or type-checks against;
  - the resources it loads as it runs, such as scripts, stylesheets and locale files;
  - its README, and its license and notice.
- **A package holds nothing else.** The repository's tests and tooling, build output that belongs to another package,
  and every credential stay out of it.
- **A file is in a package because the project names it.** A file added to the repository joins a package only when
  the project means it to.

## Dependencies

- **A package declares every package it needs at run time,** each with the lowest version it works with. What only its
  build or its tests use stays undeclared to consumers.
- **A dependency on another package of the same project names that package's version in the same release.** A
  consumer installing one package of a release then resolves the others to that release, or to a later compatible
  one.
  - While the release is a pre-release, the dependency names that version exactly, since pre-releases may break each
    other.
  - From the stable release on, the dependency names that version as its lowest.
- **A NuGet package can declare a dependency on another of its project's packages exact,** in its own build, where it
  works beside no other version of that package, as a test driver that reads a package's internals does. The
  dependency stays exact at every stage, and the package is published wherever the package it pins is, as
  [Exact dependency pins](accepted/exact-dependency-pins-design.md) sets out.
- **A dependency the consumer's host supplies,** such as a framework the consumer already runs, is declared as one the
  consumer provides.

## Metadata

Every package carries what it is, under what license, where its source is and which commit it was built from, and
where its documentation and its release notes are.

| | npm | NuGet |
| --- | --- | --- |
| What it is | `description` | `Description` |
| Its license, as an SPDX expression | `license` | `PackageLicenseExpression` |
| Its source repository | `repository` | `RepositoryUrl`, published with `PublishRepositoryUrl` |
| The commit it was built from | The provenance attestation trusted publishing records | `RepositoryCommit`, which Source Link sets |
| Its documentation | `homepage`, and the README the package holds | `PackageProjectUrl`, and the README `PackageReadmeFile` names |
| Its release notes | The README's link to the changelog | `PackageReleaseNotes`, linking to the release's changelog entry at its tag |

## Verification

A release's packages are verified as consumers receive them. A repository whose build and tests pass has verified its
sources. The packages it packs are verified on their own:

- **Each package's files match the list the project keeps of them.** A missing script, stylesheet, locale file,
  declaration or resource fails, and so does a file the package shouldn't hold.
- **Each package installs into a consumer outside the source checkout,** from a local feed holding the release's
  packages. The consumer builds where the ecosystem builds, and runs a representative use of every package.
- **Each package's declared dependencies resolve** from that feed and the public registries, with nothing the source
  checkout supplies.
- **From the first stable release on, each package's public API stays compatible** with its own previous version,
  where the ecosystem's tools check it. A NuGet package can be checked from the first release candidate on, as
  [Validating from the first release candidate](#validating-from-the-first-release-candidate) sets out.

The full gate runs the verification on the packages it builds, and those are the packages the release
[publishes](releases.md#publication).

## Publication

- **A package is published to its ecosystem's public registry,** the npm registry or nuget.org, and to any other feed
  the project states for it.
- **A pre-release never becomes the default install.** A consumer installs one only by asking for it: by its version,
  or by its stage's channel where the ecosystem has channels.
- **Packages publish in dependency order:** each package after the packages of the release it depends on. A consumer
  then never finds a package whose dependency of the same release is missing.
- **A release is published once every package is on every feed.** A publication that stops partway
  [runs again](releases.md#publication).
- **A release pushes only the packages it publishes.** A package it carries forward is on every feed already, from the
  release that published it.

## npm

- `files` lists what the package holds, and `exports` and `types` what a consumer imports and type-checks against.
- `dependencies` holds what the package needs at run time, `peerDependencies` what the consumer's host supplies, and
  `devDependencies` what its build and tests use.
- A dependency on a package of the same project is the release's own version exactly under a pre-release, as
  `X.Y.Z-beta.N`, and `^X.Y.Z` from the stable release on.
- A stable release is published under the `latest` dist-tag, and a pre-release under the dist-tag named for its
  stage, `beta`, `preview` or `rc`.
- `npm pack` writes the tarball the verification installs, and publication publishes that tarball.
- A version consumers should leave is deprecated with `npm deprecate`, and stays published.

## NuGet

- A project's references become its package's dependencies. A reference used only to build is kept from consumers
  with `PrivateAssets="all"`.
- A dependency on a package of the same project is the release's own version exactly under a pre-release, as
  `[X.Y.Z-beta.N]`, and `X.Y.Z` as its lowest version from the stable release on.
- A pre-release installs only when a consumer asks for one by its version, so it never becomes the default.
- Source Link is on, with `PublishRepositoryUrl` and `ContinuousIntegrationBuild` set for the build that packs.
- A package that holds assemblies publishes its symbols beside it, as a `.snupkg`.
- Package validation, `EnablePackageValidation`, checks each package's assemblies across its targets. From the first
  stable release on, it also checks them against the package's own previous version, through
  `PackageValidationBaselineVersion`. A project may check from its first release candidate on, as
  [Validating from the first release candidate](#validating-from-the-first-release-candidate) sets out.
- A version consumers should leave is deprecated, naming its replacement where it has one, and unlisted.

### Validating from the first release candidate

A project may validate each package against its own previous version from its first release candidate on, rather than
from its first stable release. Dev-Workflows recommends it for a project that publishes NuGet packages, and requires it
of none. A break then shows in the release candidate that makes it: an accidental one fails, and an intentional one
is suppressed where its review sees it. A project that adopts it:

- **Sets `EnablePackageValidation`** on every package, so each is checked across its targets.
- **Compares each package with its own previous version where that version is a release candidate or a stable
  release,** through `PackageValidationBaselineVersion`. The first release candidate is the first baseline, and
  needn't keep its preview's contract. From the first stable release on, [the NuGet rule](#nuget) holds.
- **Reads that version from the baseline's release manifest** where the project
  [versions its packages individually](versions.md#individual-package-versions): the package's entry under
  `packages`, read through `Read-ReleaseManifest`, which checks the manifest against the digests attached to the
  baseline's GitHub release. A package carried forward is listed
  there at the version that last published it, the version it's compared with. The product's previous version can't
  stand in, since the package wasn't published at it. The release pass gives each package that version, as through a
  file the project writes from the manifest and imports.
- **Validates a package with no such version across its targets alone:** a new package, and every package of the
  first release candidate. The release pass declares it, setting `PackageHasNoBaseline` to `true` in place of the
  version.
- **Gives the [comparison pass](accepted/package-versions-design.md#fingerprints) no baseline.** That pass decides
  which packages changed, and the pack that publishes checks their compatibility. At `0.0.0-fingerprint`, a package's
  assemblies carry version 0.0.0.0 unless the project sets `AssemblyVersion` itself, which validation against a
  baseline fails as CP0003.
- **Fails a pack that has no baseline, unless it's the comparison pack or declares that it has none,** and permits
  unnecessary suppressions in those two alone. `Directory.Build.targets` does both, after the file that sets the
  baselines:

  ```xml
  <PropertyGroup Condition="'$(Version)' == '0.0.0-fingerprint'">
    <ComparisonPack>true</ComparisonPack>
  </PropertyGroup>

  <PropertyGroup Condition="'$(PackageValidationBaselineVersion)' == '' and '$(PackageValidationBaselinePath)' == '' and ('$(ComparisonPack)' == 'true' or '$(PackageHasNoBaseline)' == 'true')">
    <ApiCompatPermitUnnecessarySuppressions>true</ApiCompatPermitUnnecessarySuppressions>
  </PropertyGroup>

  <PropertyGroup>
    <RunPackageValidationDependsOn>$(RunPackageValidationDependsOn);RequirePackageValidationBaseline</RunPackageValidationDependsOn>
  </PropertyGroup>

  <Target Name="RequirePackageValidationBaseline">
    <Error Condition="'$(PackageValidationBaselineVersion)' == '' and '$(PackageValidationBaselinePath)' == '' and '$(ComparisonPack)' != 'true' and '$(PackageHasNoBaseline)' != 'true'"
           Text="$(PackageId) has no baseline for package validation: set PackageValidationBaselineVersion to the version that last published it, or PackageHasNoBaseline to true where no release candidate or stable release published it." />
    <Touch Files="$(IntermediateOutputPath)PackageValidation.stamp" AlwaysCreate="true" />
    <ItemGroup>
      <NuGetPackInput Include="$(IntermediateOutputPath)PackageValidation.stamp" />
    </ItemGroup>
  </Target>
  ```

  A pack is one of three cases:
  - **The comparison pack** takes no baseline. The comparison version it packs at marks it.
  - **A package with no previous version** takes none either, as its declaration says.
  - **Every other pack needs a baseline,** a pack outside a release included, such as a CI check's or one run by
    hand. It takes the latest release's baselines, as the release pass does, which shows a break before the
    candidate too. Where the file that sets them is missing or leaves the package out, the target fails the pack, so
    a missing baseline never passes as a pack without one. A baseline that can't be found fails the restore that
    fetches it, as NU1102.

  Without a baseline, every baseline suppression is unnecessary, so the first two permit them. A pack with a baseline,
  given by its version or by its path, still fails on an unnecessary suppression.

  The file the target touches is among validation's inputs, so validation runs again on every pack. A pass against one
  baseline then never stands for another, also where the comparison pass and the release pass pack over the same
  build output in one job.

#### An intentional break

Where validation finds an intentional break, the package project's `CompatibilitySuppressions.xml` suppresses it.
Each suppression:

- answers an intentional break the changelog documents under Breaking changes;
- names that incompatibility alone: its diagnostic, its member and its assemblies;
- is reviewed with the change, and committed with it and its changelog line;
- goes once the package's baseline advances to a version that holds the change. Validation then fails it as
  unnecessary, so it goes in the first change after the release that carried the break.

The file goes once it holds no suppression still needed.

`dotnet pack -p:ApiCompatGenerateSuppressionFile=true` writes the file. It suppresses every incompatibility the pack
found, an accidental break beside the intended one included, so the file is reviewed before it's committed.

A project never lets an intentional break through by disabling validation, through `EnablePackageValidation` or
`DisablePackageBaselineValidation`, by suppressing compatibility diagnostics broadly, as through `NoWarn`, or by
permitting unnecessary suppressions in a pack with a baseline.

#### Proving it

A project proves its validation with a case for each of these:

- an accidental break fails;
- an intentional break, suppressed alone, passes;
- an accidental break beside a suppressed one still fails;
- an obsolete suppression fails;
- advancing the baseline past a break removes the need for its suppression;
- a package carried forward is compared with the version that last published it;
- the comparison pack, and a pack that declares it has no baseline, pass where the file holds baseline suppressions;
- a pack with neither a baseline nor that declaration fails, with or without a suppression file;
- a baseline that can't be found fails;
- a pack that changes only its baseline, over the same build output, validates against the new one, as the release
  pass does after the comparison pass in one job.

#### Its limits

These are the validator's behaviors on the .NET SDK 11.0.101, the version they were tested on. A project that takes
another SDK checks them again through its proving cases, since the steps above rest on them.

- **Validation checks the API's shape, never its behavior.** Some breaks pass it, such as an interface member that
  loses its default implementation, and so does every change of behavior. Validation supplements the review, the
  changelog and the consumers' pre-tests, and its pass shows no more than that the shape it checks holds.
- **Validation runs again only where a package's inputs or its suppression files changed,** and the baseline isn't
  among them. A pack at another version builds the package's assemblies again, so it validates again, as the release
  pass does after the comparison pass. Without the file the target touches, a pack at the same version that changes
  only its baseline reuses the earlier result, and validates nothing.
- **Without a baseline, every baseline suppression is unnecessary,** so a pack without one fails where the suppression
  file holds any, unless it permits them.
- **The permit covers every suppression.** In a pack without a baseline, an obsolete suppression between a package's
  targets passes too, and fails only at the package's first pack with a baseline.
- **A pack that fails validation has still written its package,** since validation runs after the pack. Its output
  folder then holds a package that failed, so read a pack's output only once the pack has passed.
- **At `0.0.0-fingerprint`, a package's assemblies carry version 0.0.0.0** unless the project sets `AssemblyVersion`,
  and validation against a baseline fails them as CP0003.
