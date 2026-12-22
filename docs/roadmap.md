# Roadmap

[Features status](features-status.md) · [Changelog](../CHANGELOG.md) · [Decisions](../DECISIONS.md) · [Requests](../REQUESTS.md)

The order of Dev-Workflows' future work, one line to an outcome. The [features status](features-status.md) holds the
work under way, and the [changelog](../CHANGELOG.md) what each release changed.

## Next

1. **[Records readable at size](../DECISIONS.md#records-stay-readable-at-size-in-the-release-after-100-rc4)** — the documentation standard's records navigable
   by subject and free of piled-up history, measured by how quickly a reader finds where a project stands, in the
   release after `1.0.0-rc.4`.
2. **[The affected set's rule and tooling](accepted/affected-set-design.md)** — the tooling computes a change's
   affected set, and the gate skips a check whose inputs are unchanged. Its design is approved for `1.1.0`, as
   [the decision](../DECISIONS.md#the-affected-sets-design-is-approved-for-110) sets out, answering requests 14 and 15.
3. **[Requests 17 to 20](../DECISIONS.md#requests-17-to-20-are-answered-in-110)** — answered in `1.1.0`, with the
   wordings the decision gives.
4. **[A tip build in two jobs](../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110)** — one job
   packs without a token and another publishes, in `1.1.0`. Its design waits for the maintainer's approval.
5. **[The lowest runtime a project declares is tested in CI](../DECISIONS.md#the-lowest-runtime-a-project-declares-is-tested-in-ci-from-110)**
   — a rule for `1.1.0`.
6. **[The pre-test configuration built through NuGet's own implementation](../DECISIONS.md#nugets-own-implementation-builds-the-pre-test-configuration-from-110)**
   — in `1.1.0`, its design proposed once `1.1.0` opens.

## Later

None.

## Proposed

- **[Consumer verification without a session in each repository](../DECISIONS.md#110-considers-consumer-verification-without-a-session-in-each-repository)**
  — a consumer's pre-test runs without a session of its own, so a candidate's tests don't wait on each repository's
  session. Whether `1.1.0` takes it is settled with the development efficiency work.

## Deferred

| Work | Why it waits | Reconsider when |
| --- | --- | --- |
| [A candidate's gate runs what its change reaches](../REQUESTS.md#21-a-candidates-gate-runs-what-its-change-reaches) | The maintainer keeps it in mind, with no design and no change for now | Unknown: the maintainer hasn't named the trigger |

## Rejected proposals

None.
