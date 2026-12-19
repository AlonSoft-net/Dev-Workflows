# Features status

Where Dev-Workflows stands: each feature under way, with its state and the work that remains, the work outstanding
beside the features, and the decisions open. The [README](../README.md) states each released feature, and the
[changelog](../CHANGELOG.md) what each release changed.

## Features under way

- **A release that publishes only the packages that changed,**
  [request 16](../REQUESTS.md#16-a-release-publishes-only-the-packages-that-changed), planned for `1.0.0-rc.3` as an
  opt-in, as [the decision](../DECISIONS.md#request-16-goes-into-100-rc3-as-an-opt-in) sets out. Its
  [design](package-versions-design.md) holds the answers of the projects it reaches, and its
  [implementation plan](package-versions-implementation-plan.md) says where building it stands.
- **The affected set's rule and tooling,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#the-affected-sets-design-is-approved-for-110) sets out. Its
  [design](affected-set-design.md) is approved, and building it starts once `1.1.0` opens.
- **Requests 17 to 20,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#requests-17-to-20-are-answered-in-110) sets out, with the wordings it gives.
- **A tip build in two jobs,** one that packs without a token and one that publishes, planned for `1.1.0`, as
  [the decision](../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) sets out. Its design waits
  for the maintainer's approval.
- **Standards for documentation and agent work,** the maintainer's
  [proposal](proposals/documentation-and-agent-work/README.md), planned for `1.1.0`, as
  [the decision](../DECISIONS.md#the-standards-for-documentation-and-agent-work-are-proposed-for-110) sets out. Its
  parts are designed and approved once `1.1.0` opens.

## Work outstanding

- **Dev-Workflows' gate, past its two-minute aim.** Its parts run side by side, at most six shares of their cases at
  once. Three full runs took 209 to 217 seconds while another project's run held a second run slot, against 578 to
  621 seconds with the parts in turn: within the five-minute budget [the README](../README.md#dev-workflows-releases)
  sets, past its two-minute aim. Run side by side, the cases take about twice as long as alone, so the gate's time is
  the machine's. Actions' cases end last, at about 200 seconds, and Commands' take about 100. The upgrade command's
  three cases take 108 to 131 seconds each under that load, and about a minute each alone. Each `dotnet` run in them
  takes one to two seconds: a restore graph for each project outside the solution, and a restore of every target
  again once the command pins a package or restores against a candidate's feed. The gate is sped up as
  [the decision](../DECISIONS.md#dev-workflows-gate-runs-its-independent-parts-in-parallel) sets out.

## Decisions open

- **The upgrade command's MSBuild runs and restores,** proposed to the maintainer on December 19, 2026. The proposal
  is to supersede the part of
  [the decision](../DECISIONS.md#dev-workflows-gate-runs-its-independent-parts-in-parallel) that consolidates the
  command's MSBuild property queries and removes its redundant restores, and to keep the command as it is. The upgrade
  cases' own setup restores only what they read, and what remains in the command saves little or costs correctness:
  - before the command changes anything, each project's properties and items are read in one MSBuild run already,
    `Get-MSBuildEvaluation`'s. Once it turns transitive pinning on, it reads that property again for each project the
    pin reaches, which it needs, since only MSBuild tells whether a file the project imports turns it off again;
  - reading the restore graphs of all the projects outside a solution in one MSBuild run took 2.5 seconds for three
    projects against 4.4 one at a time, about 5 seconds over the upgrade cases, while a project MSBuild can't read
    fails the run for every project together;
  - the second restore of every target is needed, since a central file the command changes, or a project file another
    one imports, reaches projects no restore graph names, and a pre-test's last restore applies the consumer's own
    warning settings to every target.
- **The publishing destinations' design and the trial repository's,** proposed to the maintainer on December 19,
  2026, as [the publishing destinations](../DECISIONS.md#the-publishing-destinations-have-one-configuration),
  [a destination added after releases](../DECISIONS.md#a-publishing-destination-added-after-releases-is-filled-from-their-verified-packages)
  and [the trial repository](../DECISIONS.md#a-private-trial-repository-tests-the-release-tooling-end-to-end) set out.
  Neither is built nor created before the maintainer approves it.
- **The release that builds the pre-test configuration through NuGet's own implementation,** as
  [the decision](../DECISIONS.md#the-pre-test-configuration-is-built-through-nugets-own-implementation) sets out. The
  proposal is `1.1.0`: the command's own reading matched NuGet's in every case the last review probed, and `1.0.0-rc.3`
  carries request 16.
