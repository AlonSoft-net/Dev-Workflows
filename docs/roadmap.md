# Roadmap

[Features status](features-status.md) · [Changelog](../CHANGELOG.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

The order of Dev-Workflows' future work, one line to an outcome. The [features status](features-status.md) holds the
work under way, and the [changelog](../CHANGELOG.md) what each release changed.

## Next

1. **[The affected set's rule and tooling](accepted/affected-set-design.md)** — the tooling computes a change's
   affected set, and the gate skips a check whose inputs are unchanged, in `1.0.0-rc.5`, as
   [the decision](../DECISIONS.md#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository) sets out, answering requests 14 and 15.
2. **[Requests 26](../REQUESTS.md#26-one-feature-built-in-stages-runs-its-independent-stages-side-by-side-and-verifies-them-once)
   and [28](../REQUESTS.md#28-agents-landing-on-a-moving-integration-branch-verify-their-own-work-once)** — a
   feature's independent stages built side by side, and agents that verify their own work once as they land, in
   `1.0.0-rc.5`, from one design.
3. **[The gate within two minutes](features-status.md#outstanding-work)** — Dev-Workflows' gate passing within its aim
   while another project's run holds a run slot, in `1.0.0-rc.5`.
4. **[Request 21](../REQUESTS.md#21-a-candidates-gate-runs-what-its-change-reaches)** — a candidate's gate runs what
   its change reaches, in `1.0.0-rc.5`, from a design the maintainer approves. It builds on the affected set.
5. **[Pre-tests without a session in each repository](../DECISIONS.md#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository)** — a consumer's pre-test runs without a
   session of its own, so a candidate's tests don't wait on each repository's session, in `1.0.0-rc.5`, from a design
   the maintainer approves.
6. **[The gaps the features status lists](features-status.md#outstanding-work)** — each closed in `1.0.0-rc.5`.
7. **[Requests 17 to 20](../DECISIONS.md#requests-17-to-20-are-answered-in-110)** — answered in `1.1.0`, with the
   wordings the decision gives.
8. **[A tip build in two jobs](../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110)** — one job
   packs without a token and another publishes, in `1.1.0`. Its design waits for the maintainer's approval.
9. **[The lowest runtime a project declares is tested in CI](../DECISIONS.md#the-lowest-runtime-a-project-declares-is-tested-in-ci-from-110)**
   — a rule for `1.1.0`.
10. **[The pre-test configuration built through NuGet's own implementation](../DECISIONS.md#nugets-own-implementation-builds-the-pre-test-configuration-from-110)**
    — in `1.1.0`, its design proposed once `1.1.0` opens.

## Later

None.

## Proposed

None.

## Deferred

None.

## Rejected proposals

None.
