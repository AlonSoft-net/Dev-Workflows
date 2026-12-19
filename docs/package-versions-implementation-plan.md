# Package versions implementation plan

The steps that build the [package versions design](package-versions-design.md) into `1.0.0-rc.3`, what landed at
each, where the work departed from the design, and what's open. Each step lands on `dev` once its checks pass, and
the plan retires once the last one has.

## Steps

1. **The design and this plan,** written before the first change that builds them. Done.
2. **The setting:** `dev-workflows.json` accepts `packageVersioning`, `single` or `individual`, and refuses any other
   value. Checks hold a project publishing a NuGet and an npm package to the record, the release check, the release's
   packages and their publication exactly as `1.0.0-rc.2` gives them, without the setting, with `single`, and with a
   release manifest left in its packages directory, with the setting or without it. Done.
3. **Fingerprints:** a command that fingerprints the packages in a directory by the design's algorithm, NuGet's and
   npm's, and one that holds two comparison builds' fingerprints to each other, naming each package that differs.
   Done. The fingerprint command also refuses a package packed at another version than the comparison version, and a
   dependency on the same project's package at another version, either of which would put a release's version into
   the fingerprint.
4. **The comparison pass and the decision:** the pass runs the project's pack command twice, each into a folder of its
   own with .NET's comparison properties as global properties, and holds the two builds' fingerprints to each other.
   The decision reads the fingerprints, the product version, the baseline's release manifest and the decisions of
   earlier pack jobs, and gives each package its version and its reason, propagating exact pins under a
   pre-release and promoting a stage. The decision is done: a package that both depends on one being published and
   leaves a stage is published for the first, as the design's order of reasons gives it. Each pack job decides its
   own packages. The pass is Dev-Workflows' comparison-pass action, to the interface the asking project confirmed.
   Done. Where the declared version is released already, the pass compares with that release, names the packages
   changed since, and decides nothing, as the maintainer decided.
5. **The baseline:** a command that finds the release before the product version on its line and reads its release
   manifest from its GitHub release, checked against the digests attached there. A baseline without one makes the
   release the first under the design. Done. The baseline is the highest release below the version that isn't an
   alpha, which the maintainer made the design's: for a patch that's its line's previous release, and `main`'s first
   release after a long-term patch compares against the patch.
6. **The release pass:** the versions file, written as MSBuild for .NET and applied to each `package.json` for npm;
   the carried-forward packages' rebuilds dropped from the pack's folder; the release manifest, merged from every pack
   job's decisions and written beside the packages the release publishes, refusing a package two jobs decided and a
   candidate that publishes nothing and promotes no stage; and the check that the packages kept are exactly those
   published, each at its version with the dependencies its plan gives it. Done. A pack job's script runs the pass
   around its own pack through the module the comparison pass names, and the step that gathers the packages runs an
   action of its own, since that job runs no comparison pass. Each job's decisions name the fingerprint algorithm,
   which the release manifest takes from them.
7. **The release actions:** under `individual`, the release check holds the release manifest to the record, the tag's
   version and the carried-forward packages' digests on their own releases, and release-packages lists the packages
   published in the release's notes. The README states the setting and lists the comparison pass among its actions,
   and the changelog gains request 16's line, once `individual` works through a release. Done. The release check
   reads the setting from the tag and gives it to release-packages as an output, holds the set through the candidate
   feed command, and asks each carried-forward package's public registry whether it holds it, as
   [Verification](package-versions-design.md#verification) sets out. The release's notes also name each package the
   release before it listed and this one doesn't, so the release check reads that release's release manifest too, and
   release-packages writes the notes on a GitHub release created outside the workflow as well. The README lists the
   release manifest action too.
8. **The candidate feed:** a command that fills a folder with the candidate's packages and every carried-forward
   package, each taken from its own release and checked by its digest. Done. The command also refuses a rebuild of a
   carried-forward package among the candidate's packages, and removes a feed that stops partway, so no folder of
   some of the packages stands in for the whole set.
9. **The consumer commands:** the command that reads a release's release manifest, done with the baseline, and the
   upgrade command, which moves a consumer to a release from its release manifest, central package management,
   project references and npm alike, and writes the pre-test's NuGet configuration for a candidate's feed. Each reads
   its GitHub token from `GH_TOKEN` or `GITHUB_TOKEN`, as `gh` does. Done.
10. **The rules:** [Versions](versions.md), [Packages](packages.md), [Releases](releases.md) and
    [Requests](requests.md) state individual package versioning for a project that chooses it, saying "release
    manifest" in full, and the README the commands and the exception to the freeze. Done. The rules, the README and
    the actions' help call a release's version the product version, as the design does, where they called it the
    package version.
11. **The baseline's check:** the release manifest records its baseline, and the release command, before it signs,
    promotes or pushes the tag, and the release check, before anything is published, hold it to the baseline the
    product version has then, through one implementation. A publication run again uses the release manifest and the
    packages first checked. Done.
12. **What a restore resolved:** `Test-PackageResolution` holds what each project and npm folder resolved to a release
    manifest. It reads the consumer, and checks what was resolved, through the functions the upgrade command reads
    and checks through. Done.
13. **Registry retries:** the shared registry lookup retries what may pass on its own, as
    [Publication](package-versions-design.md#publication) sets out. Done.
14. **A GitHub release that exists:** `release-packages` checks every attachment before it changes anything, and
    keeps the notes written outside its markers, under either package versioning. Done.
15. **The publishing destinations:** one configuration that the release command, the release check and the
    publication workflow read, built from the [publishing design](publishing-design.md) by its
    [implementation plan](publishing-implementation-plan.md).
16. **Pre-testing:** the project that asked chooses `individual` against the `1.0.0-rc.3` candidate, and its
    consumers upgrade through the upgrade command. The setting stays off the project's `dev` until `1.0.0-rc.3` is
    released, since the automation reads `dev` with the newest release's reader, which refuses a property it doesn't
    take. The pre-test runs through isolated trial releases in the
    [trial repository](trial-repository-design.md), and shows mixed package versions from producer to consumer, as
    [the decision](../DECISIONS.md#request-16s-pre-test-shows-mixed-package-versions-from-producer-to-consumer) lists.
