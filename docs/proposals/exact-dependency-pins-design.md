# Exact dependency pins design

*Proposed for `1.0.0-rc.7`, answering
[request 36](../../REQUESTS.md#36-a-stable-package-can-pin-another-of-its-projects-packages-exactly), as
[the decision](../../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110) plans
it. It authorizes nothing until the maintainer approves it.*

A package can need another package of its project at exactly the version it was built with, at every stage. A test
driver that reads an interop package's internals through `InternalsVisibleTo` fails at run time beside any other
version of that package, so it pins the interop package exactly. Under individual package versioning, two parts of the
tooling refuse that pin from the first stable release on:

- **The release check refuses it.** `Test-ReleasePackage`, in `modules/ReleasePass.psm1`, gives a stable NuGet
  dependency on one of the release's packages only as its version or as `[version, )`, so it reports an exact
  `[1.0.0]`.
- **The decisions carry the pinning package forward.** `Get-PackageDecision`, in `modules/Packages.psm1`, publishes a
  package because one it depends on is published only under a pre-release. A stable release that changes only the
  pinned package carries the pinning package forward, still pinning the pinned package's earlier version, and a host
  that restores both fails with NU1107.

This design lets a package declare an exact pin on another of its project's packages, keeps that pin exact at every
stage, and propagates it as a pre-release's pins propagate. Every other dependency keeps the rule
[Packages](../packages.md#dependencies) states: exact under a pre-release, its lowest version from the stable release
on. It serves a project that versions its packages individually. A project whose packages share the product version
publishes every package in every release, so its exact pins always name the release's own versions, and nothing
changes for it.

## Concepts

- **A pin** is a dependency of one package on another of its project's packages that names one version exactly,
  `[1.2.0]` in NuGet's notation.
- **A declared pin** is a pin the package itself declares, in its project's own build: a target or an item of the
  project's that packs the dependency exactly, whatever the version.
- **A written pin** is a pin the release pass writes. Under a pre-release, the release pass's versions file packs every
  project reference exactly, as [Building with individual
  versions](../accepted/package-versions-design.md#building-with-individual-versions) sets out. A written pin exists
  only under a pre-release.
- **A floor** is a dependency that names its lowest version, `1.2.0` or `[1.2.0, )`. From the stable release on, every
  dependency that isn't a declared pin is a floor.

A declared pin is a contract of the package, as a floor is. A written pin is a rule of the pre-release stage.

## Telling a declared pin from a written one

**The comparison pass's packages show each declaration.** The comparison pass packs every package at
`0.0.0-fingerprint` with the properties `Get-ComparisonBuildSetting` gives, and without the release pass's versions
file, so nothing of the tooling's pins a dependency in it. A dependency on one of the project's packages that the
comparison pack gives as `[0.0.0-fingerprint]` is a declared pin. One it gives as `0.0.0-fingerprint`, or as a range
open above, is a floor.

- **The fingerprint carries each declared pin.** `Get-PackageFingerprint` reduces a dependency on one of the project's
  packages to its id today, so its range takes no part in the fingerprint. It then reduces it to its id and whether
  it's pinned. A package that starts or stops pinning a dependency changes its fingerprint, and is published, since
  its contract changed. A floor's range still takes no part, so `1.2.0` and `[1.2.0, )` fingerprint alike.
- **The pack job's decisions record each package's declared pins,** as the ids it pins, beside its fingerprint in
  `package-decisions.json`. The release check and the step that gathers the packages read them there. The release
  manifest doesn't carry them: a package's own metadata states its dependencies, and the manifest is never needed to
  install a package.
- **A declaration must hold at the release's own version too.** A project's target that pins only under a
  pre-release version, as one conditioned on `VersionSuffix` does, pins in the comparison pack of a pre-release and
  not in a stable release's. That is consistent: under a pre-release every dependency is pinned anyway. A target whose
  condition differs between the comparison pack and the release pack, such as one that reads `Version`, fails the
  release check, as [Failure cases](#failure-cases) sets out.

## Behavior and constraints

### The release check

`Test-ReleasePackage` gives each dependency on a package the release decided as one form, by the dependency's kind and
the release's stage:

| Dependency | Pre-release | From the stable release on |
| --- | --- | --- |
| NuGet, a declared pin | `[version]` | `[version]` |
| NuGet, any other | `[version]` | `version` or `[version, )` |
| npm | `version` | `^version` |

- **A declared pin stays exact at every stage,** and names the version the release gives its dependency, as every
  dependency does.
- **A stable package never depends on a pre-release,** as now. Stage promotion guarantees it for a pin as for a floor.
- **npm keeps its rule.** npm installs a second version of a package beside the first rather than failing the
  install, and no npm package has asked for a pin, so an npm dependency is never read as declared.

### Propagation

**A package that pins a package being published is published too, at every stage, as far as the pins reach.**
`Get-PackageDecision` walks the graph today only while the release is a pre-release, where every dependency is a pin.
From the stable release on, it walks the declared pins alone:

```text
while the release is a pre-release:   publish P where any dependency of P is published
from the stable release on:           publish P where any package P declares a pin on is published
```

A package published for its pin takes the reason `propagated`, as a pre-release's do. A dependency's new stable version
still publishes nothing above a floor, as [Dependency floors](../accepted/package-versions-design.md#dependency-floors)
sets out.

**More than one pack job** keeps its order: a job reads the earlier jobs' decisions, so a package that pins an earlier
job's package is published where that package is, as [More than one pack
job](../accepted/package-versions-design.md#more-than-one-pack-job) already states for a pre-release.

### The fingerprint algorithm

**The fingerprint's text changes, so its algorithm becomes version 2.** A package's fingerprint under version 1 can't
be compared with one under version 2, so each project that versions its packages individually publishes every
package once, in its first release taken with this change, and its release notes say why, as
[Fingerprints](../accepted/package-versions-design.md#fingerprints) sets out for any change of the algorithm.

### What the release pass builds

**The release pass writes no pin of its own from the stable release on.** A declared pin comes from the project's own
build, in the release pack as in the comparison pack. The versions file's pre-release target,
`DevWorkflowsPinProjectReferences`, already leaves a version that starts with `[` as it is, so a declared pin passes
through it unchanged.

## Failure cases

- **A declaration that holds in one pack and not the other** fails the release check. The release pack gives a
  dependency as a floor where the comparison pack declared a pin, or as a pin where the comparison pack declared a
  floor. The check names the package, the dependency, the range it found and the range the declaration gives. Nothing
  is published.
- **A pin on a version other than the release's** fails the release check, as any dependency at another version does
  today.
- **A pin on a package outside the project** is no concern of the tooling's. The check reads only dependencies on
  packages the release decided.
- **A decisions file without the declared pins,** as one an earlier release's comparison pass wrote, fails the step
  that gathers the packages. The decisions files are a run's own, written and read by the same release of the actions,
  so this arises only where a workflow mixes two releases' actions.

## Examples

A project ships `Sample.Interop` and `Sample.Testing`, whose driver pins `Sample.Interop`, and `Sample.Charts`, which
depends on `Sample.Interop` as a floor. Its release `1.4.0` changes only `Sample.Interop`.

| Package | Its declaration | Decision in `1.4.0` | Dependency it publishes with |
| --- | --- | --- | --- |
| `Sample.Interop` | — | `changed`, published at `1.4.0` | — |
| `Sample.Testing` | A pin on `Sample.Interop` | `propagated`, published at `1.4.0` | `[1.4.0]` |
| `Sample.Charts` | A floor on `Sample.Interop` | `unchanged`, carried forward at `1.3.0` | `1.3.0`, as published |

A host that takes `1.4.0` whole restores `Sample.Interop 1.4.0` beside `Sample.Testing 1.4.0`, which pins it, and
beside `Sample.Charts 1.3.0`, whose floor `1.4.0` satisfies.

## Compatibility and migration

- **A project that declares no pin** sees one change: its first release with this change publishes every package
  once, for the algorithm's new version. Its dependencies, decisions and checks are otherwise as they were.
- **A project that declares a pin** keeps its declaration, and its stable releases now pass with it.
- **A project's own pre-release pin target,** which pins every project reference while the version is a pre-release,
  stays valid, since the release pass's versions file does the same and leaves its pins as they are. It's redundant
  under the release pass, and a project may remove it.
- **The rule in [Packages](../packages.md#dependencies) gains the declared pin:** a dependency a package declares exact
  stays exact at every stage. The package versions design's [Propagation](../accepted/package-versions-design.md#propagation)
  and [Dependency floors](../accepted/package-versions-design.md#dependency-floors) gain the stable release's walk of
  declared pins. The changelog's entry gives the algorithm's new version as a change every consumer that versions
  individually notices.

## Turned down

- **A setting that names the pinned dependencies,** in `dev-workflows.json` or as MSBuild metadata the tooling reads.
  The package's own build already states the pin, and a second statement can disagree with it.
- **Propagating every dependency from the stable release on,** which publishes everything above any change and undoes
  the floors' purpose.
- **Keeping the fingerprint's algorithm at version 1,** with a pin's mark added to the text. Fingerprints of one
  version would then mean two things, and the baseline's comparison would read every package that pinned before the
  change as changed without saying why.
- **Reading the baseline's published packages for their pins,** to find a package whose declaration changed without a
  new fingerprint. The fingerprint already carries the declaration, and the read would download every carried-forward
  package in every pack job.
- **Pins for npm,** which nothing has asked for and whose install doesn't fail where versions differ.

## Verification

- **The release check's cases:** a stable pack with a declared pin passes; a stable pack with a pin the comparison
  pack didn't declare fails; a stable pack with a floor the comparison pack declared a pin for fails; a pre-release
  keeps its rule.
- **The decisions' cases:** a stable release that changes only a pinned package publishes the pinning package as
  `propagated`, transitively, across two pack jobs too; a package with a floor on it stays carried forward.
- **The fingerprint's cases:** a package that starts pinning changes its fingerprint; two packs that differ only in a
  floor's form fingerprint alike; the algorithm reads as version 2.
- **The trial and a consumer's pre-test:** a stable candidate of a project with a pinned driver passes its release
  check, and its pre-test restores the driver beside the pinned package without NU1107. Each fix proves itself by the
  failure it removes: the same case fails on the commit before it.

## Related decisions

- [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](../../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110)
- [Per-package versioning becomes every project's in `1.1.0`, once the projects with several packages confirm it](../../DECISIONS.md#per-package-versioning-becomes-every-projects-in-110-once-the-projects-with-several-packages-confirm-it)
- [Dev-Workflows gives every project one default, and a setting needs a concrete reason](../../DECISIONS.md#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason)
- [Release candidates break where a better design calls for it, until the first stable release](../../DECISIONS.md#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release)

## Report

### Questions for the consumers

For the consumer that versions its packages individually, and asked for the pin:

1. Does your driver declare its pin in its own project, so the comparison pack gives `[0.0.0-fingerprint]`, or does it
   rely on the pre-release target alone?
2. Your `Directory.Build.targets` pins every project reference while `VersionSuffix` is set. Do you keep it for builds
   outside the release pass, such as the tip build, or can it go now that the release pass writes those pins?
3. Your first release with this change publishes every package once, for the fingerprint's new algorithm. Is a
   release that publishes everything acceptable in your next candidate, or does it need to wait for a release that
   publishes most packages anyway?

For every other consumer, which shares one version across its packages: none. Nothing changes for a project under
single versioning.

### Questions for the maintainer

- **Does the algorithm's new version go into this change?** Recommended: yes. Without it, a package that starts or
  stops pinning keeps its fingerprint, and a carried-forward package can pin an earlier version of a package the
  release publishes, the failure the request reports. Its cost is one release that publishes every package, for the
  one consumer that versions individually.

### Estimate

About 2 to 3 model hours. The change reaches four functions and their cases: the fingerprint, the decisions, the
release check and the decisions file. It is close in size to request 21's change in `1.0.0-rc.5`, 1.2 hours, with the
fingerprint's algorithm and its cases added.
