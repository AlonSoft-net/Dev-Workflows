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
- **A rule that the lowest runtime a project declares is tested in CI,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#the-lowest-runtime-a-project-declares-is-tested-in-ci-from-110) sets out.
- **The pre-test configuration built through NuGet's own implementation,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#nugets-own-implementation-builds-the-pre-test-configuration-from-110) sets out. Its
  design is proposed once `1.1.0` opens.

## Work outstanding

- **Dev-Workflows' gate, past its two-minute aim.** Its parts run side by side, at most six shares of their cases at
  once. Three full runs took 209 to 217 seconds while another project's run held a second run slot, against 578 to
  621 seconds with the parts in turn: within the five-minute budget [the README](../README.md#dev-workflows-releases)
  sets, past its two-minute aim. Run side by side, the cases take about twice as long as alone, so the gate's time is
  the machine's. Actions' cases end last, at about 200 seconds, and Commands' take about 100. The upgrade command's
  three cases take 108 to 131 seconds each under that load, and about a minute each alone. Each `dotnet` run in them
  takes one to two seconds: a restore graph for each project outside the solution, and a restore of every target
  again once the command pins a package or restores against a candidate's feed, which the command keeps. The
  two-minute aim stays the goal the gate's speed is improved toward, as
  [the decision](../DECISIONS.md#dev-workflows-gate-keeps-its-parts-in-parallel-and-the-upgrade-command-as-it-is)
  sets out.

## Decisions open

- **The publishing destinations' third revision and the trial repository's,** which take
  [the five corrections](../DECISIONS.md#the-publishing-designs-third-revision-answers-five-corrections-before-anything-outside-is-created),
  proposed to the maintainer on December 19, 2026, with one question: whether
  [the trial](../DECISIONS.md#the-trial-uses-nothing-that-costs-money) has a second destination, hosted in its own
  runs, or none. The proposal is the registries hosted in its runs. Nothing outside is created before the maintainer
  approves it.
