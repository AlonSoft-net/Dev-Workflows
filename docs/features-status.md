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
- **A tip build in two jobs,** one that packs without a token and one that publishes, planned for `1.1.0`, as
  [the decision](../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) sets out. Its design waits
  for the maintainer's approval.

## Work outstanding

- **Dev-Workflows' gate, past its budget.** A full run took nine to fourteen minutes while other projects' runs
  loaded the machine, past the two-minute aim and the five-minute budget
  [the README](../README.md#dev-workflows-releases) sets. The Modules part takes most of it, and the upgrade command's
  two cases the largest share. Under that load, the cases take about three minutes and one and a half, a minute less
  each since they restore and install less and turn .NET's telemetry off. They still run the command about forty times
  against stand-in feeds. What remains is inside the command: a project outside the solution takes an MSBuild run of
  its own, each property read is an MSBuild run of its own, and every target restores again once the command pins a
  package or restores against a candidate's feed. Actions, Commands and Build take about a minute each.

## Decisions open

- **When and how requests 17 to 20 are answered:**
  [request 17](../REQUESTS.md#17-a-batch-of-fixes-is-proven-in-two-builds),
  [18](../REQUESTS.md#18-a-build-outside-ci-stamps-nothing-that-changes-with-each-commit),
  [19](../REQUESTS.md#19-a-filtered-check-run-builds-once-and-starts-its-hosts-from-that-build) and
  [20](../REQUESTS.md#20-a-follow-up-goes-to-the-agent-that-did-the-work) each add to Verification or Agents, which
  [the freeze](../DECISIONS.md#dev-workflows-freezes-its-rules-at-100-rc1) leaves to `1.1.0` for a rule a project may
  take up. The proposal is to answer the four in `1.1.0`, beside the affected set's rule, worded so:
  - request 17 runs the batch's tests against the commit before it in a snapshot worktree, since putting the fixed
    sources back in the working tree is a restore, which [Permissions](permissions.md#after-asking-the-maintainer)
    leaves to the maintainer's word;
  - request 18 states the practice in the verifying skill, as the way the inner loop's build already on disk stays
    incremental, so no project falls out of compliance;
  - request 19 sharpens the inner loop's filtered run, which already publishes only what its checks need: a host
    starts from the build, and only what a check reads as published files is published;
  - request 20 keeps a failure an agent finds while it works on its items with another agent, so its work isn't held,
    and sends the agent's leftovers and the defects it found back to it once it has reported.

  The asking project agrees with these wordings.
