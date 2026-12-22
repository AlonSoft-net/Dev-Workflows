# Features status

Where Dev-Workflows stands: each feature under way, with its state and the work that remains, the work outstanding
beside the features, and the decisions open. The [README](../README.md) states each released feature, and the
[changelog](../CHANGELOG.md) what each release changed.

## Features under way

- **Standards for documentation and agent work,** the maintainer's
  [proposal](accepted/documentation-and-agent-work-proposal.md), planned for `1.0.0-rc.4`, as
  [the decision](../DECISIONS.md#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup) sets
  out. Its two designs, [the records'](proposals/documentation-standards-design.md) and
  [agent work's](proposals/agent-work-design.md), are approved, as [the decision](../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations)
  sets out, and being built.
- **One documentation structure in every repository Dev-Workflows manages,** planned for `1.0.0-rc.4` with the
  standards for documentation, as
  [the decision](../DECISIONS.md#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup)
  sets out. Its [design](proposals/documentation-structure-design.md) is approved, as
  [the decision](../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets out, and being built.
- **Cleanup of what's no longer needed,** planned for `1.0.0-rc.4`, as
  [the decision](../DECISIONS.md#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup) sets
  out. Its [design](proposals/cleanup-design.md) is approved, as
  [the decision](../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets out.
  `Remove-Leftover` and the rules that run it as a session starts are built, as [Leftovers](agents.md#leftovers) sets
  out. What remains is Dev-Workflows taking it: its kept items marked, its slots locked, and its first run listed for
  the maintainer, as [the plan](proposals/cleanup-implementation-plan.md) sets out.
- **The affected set's rule and tooling,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#the-affected-sets-design-is-approved-for-110) sets out. Its
  [design](affected-set-design.md) is approved, and building it starts once `1.1.0` opens.
- **Requests 17 to 20,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#requests-17-to-20-are-answered-in-110) sets out, with the wordings it gives.
- **A tip build in two jobs,** one that packs without a token and one that publishes, planned for `1.1.0`, as
  [the decision](../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) sets out. Its design waits
  for the maintainer's approval.
- **A rule that the lowest runtime a project declares is tested in CI,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#the-lowest-runtime-a-project-declares-is-tested-in-ci-from-110) sets out.
- **The pre-test configuration built through NuGet's own implementation,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#nugets-own-implementation-builds-the-pre-test-configuration-from-110) sets out. Its
  design is proposed once `1.1.0` opens.
- **Consumer verification without a session in each repository,** considered for `1.1.0` as part of the development
  efficiency work, as
  [the decision](../DECISIONS.md#110-considers-consumer-verification-without-a-session-in-each-repository) sets out.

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

- **Release checkouts in the machine's Dev-Workflows home,** one for each release installed, which cleanup leaves, as
  [the decision](../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets
  out. Removing one waits for a record of which projects pin which release.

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
