# Roadmap

## Progress

**Latest release** [`1.0.0-rc.2`](CHANGELOG.md#100-rc2) · **[On dev](#on-dev)** `1.0.0-rc.3`

**Current focus** Build individual package versions for `1.0.0-rc.3`, whose two fixes are on dev already.

### In progress

| # | Work | Target | Stage | Next step |
| ---: | --- | --- | --- | --- |
| 5 | [Individual package versions](#work-5) | `1.0.0-rc.3` | Implementing | Agree the publishing destinations, then test mixed versions with consumers in a trial. |
| 6 | [Two-job tip builds](#work-6) | `1.1.0` | Awaiting approval | The maintainer's answer on packing and publishing apart. |

### Next

| # | Work | Target | Expected outcome |
| ---: | --- | --- | --- |
| 7 | Run only the checks a change affects | `1.1.0` | The gate skips each check whose inputs haven't changed. |

### Blocked

*None.*

## Needs a decision

| Question | Recommendation | Affects |
| --- | --- | --- |
| How should the release tools choose their publishing destinations? | One shared configuration, with each registry's default and its own credential. The direction is agreed, and the detail needs approval. | #5 |
| How should a tip build separate packing and publishing? | Pack without a token in the first job, and publish the files in the second, keeping the existing action available. | #6 |

## On dev

| # | Change | Target | Model time |
| ---: | --- | --- | ---: |
| 3 | Project commands no longer inherit the action's token variable. | `1.0.0-rc.3` | 0.3 h |
| 4 | Nested PowerShell runs share a slot. | `1.0.0-rc.3` | 0.3 h |

## Outstanding work

| # | Work | Area | Expected outcome |
| ---: | --- | --- | --- |
| 8 | The full gate under load | Verification | The full gate meets its five-minute budget under comparable load, and aims at two minutes. |

## Work details

<a id="work-5"></a>

### 5. Individual package versions

**Goal** A release publishes only the packages that changed, so a consumer takes only what moved.

**Scope** Each package of a product carries its own version. Steps 1–14 have landed. The publishing destinations and a
trial with consumers remain.

**Done when**

- A release publishes only the packages whose version changed.
- Each consumer passes its gate on a trial with mixed versions.

**References** [The design](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-design.md) · [its plan](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-implementation-plan.md) · [Request 16](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/REQUESTS.md#16-a-release-publishes-only-the-packages-that-changed)

<a id="work-6"></a>

### 6. Two-job tip builds

**Goal** A tip build's token never reaches the code that packs.

**Scope** The first job packs without a token, and the second publishes the files it made.

**Done when**

- The packing job runs with no token in its environment.
- The publishing job publishes the files the packing job made, unchanged.

**References** [The decision](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110)

## Proposed

| Proposal | Expected benefit |
| --- | --- |
| [Verification and agent follow-up](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/REQUESTS.md) | A batch of fixes proven at once, reproducible local builds and filtered checks, and follow-up work returned to the agent that made it. |

## Deferred

| Work | Why it waits | Revisit when |
| --- | --- | --- |
| Hosted runners for the browser walk · 9–11 | Each browser walk runs on the machine, which has room for them until a project's suite outgrows it. | A project's browser walk misses its budget on the machine. |
