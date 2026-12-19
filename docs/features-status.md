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
- **The publishing destinations,** planned for `1.0.0-rc.3` with request 16, as
  [the decision](../DECISIONS.md#the-publishing-destinations-are-built-from-the-third-revision-with-five-corrections)
  sets out. Its [design](publishing-design.md) is approved, and its
  [implementation plan](publishing-implementation-plan.md) says where building it stands. The
  [trial repository](trial-repository-design.md) proves it and request 16 end to end.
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

- **Where the trial's jobs run, so it costs nothing.** In December's first 19 days the organization's private
  repositories used 1,720 of the 3,000 included Linux minutes, about 90 a day, which leaves about 200 by the month's
  end, and the organization's Actions budget allows $30 of paid use a month. A $0 budget scoped to the trial stops
  only the trial's own paid use, so minutes the trial takes from the allowance turn the other private repositories'
  later runs into paid ones, at $0.006 a minute. The choices:
  - GitHub's runners under [the spending guard](trial-repository-design.md#spending), which leaves the trial about 200
    minutes a month;
  - a self-hosted runner in WSL on the maintainer's machine, registered to the trial alone and running only while a
    series runs, which uses no included minutes;
  - a public trial repository, whose runs are free, which reverses
    [the decision](../DECISIONS.md#the-trial-repository-is-permanent-and-never-reset) that it's private.

  The proposal is the self-hosted runner, and that the session creates the trial's $0 budget once the repository
  exists. Building the destinations doesn't wait for this.
- **One documentation structure in every repository Dev-Workflows manages,** asked for by the maintainer on December
  19, 2026: `docs/` for general documents, `docs/proposals/`, `docs/accepted/` and `docs/rejected/` for a document's
  approval, `docs/templates/` and `docs/examples/` for the shared templates and examples, and filenames that name a
  document's type and subject. It changes the rules, the skills, the checks and every repository's `docs/`, so it
  needs a design approved first. The proposal is to take it up with
  [the standards for documentation](../DECISIONS.md#the-standards-for-documentation-and-agent-work-are-proposed-for-110)
  in `1.1.0`, to write its design now as a proposal, to move Dev-Workflows' own documents in `1.1.0`'s first change,
  and to have each other repository move its own when it takes `1.1.0`.
