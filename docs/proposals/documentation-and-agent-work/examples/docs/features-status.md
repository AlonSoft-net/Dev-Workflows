# Feature status

**Latest release** [`1.0.0-rc.2`](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/CHANGELOG.md#100-rc2) · **On dev** [`1.0.0-rc.3`](../CHANGELOG.md#100-rc3) · [Roadmap](roadmap.md) · [Decisions](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md) · [Requests](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/REQUESTS.md)

## Needs a decision

| Question | Recommendation | What it affects |
| --- | --- | --- |
| How should the release tools choose their publishing destinations? | Review a single shared configuration with registry defaults and separate credentials. The direction is agreed. The detailed design still needs approval. | [Individual package versions, step 15](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-implementation-plan.md#steps) |
| How should a tip build separate packing and publishing? | Pack without a token in the first job. Publish the resulting files in the second. Keep the existing action available. | [Tip builds for `1.1.0`](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) |
| When should requests 17–20 be answered? | Consider all four for `1.1.0` with the proposed changes to verification and agent follow-up. | [Proposals for each request](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/features-status.md#decisions-open) |

## In progress

| Work | Stage | Next step or blocker | Target |
| --- | --- | --- | --- |
| [Individual package versions](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-design.md) | Implementing | Steps 1–14 landed. Agree on the publishing design, then test mixed versions with consumers in an isolated trial. [Plan](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/package-versions-implementation-plan.md#steps) | `1.0.0-rc.3` |
| [Two-job tip builds](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) | Awaiting approval | [Approve the design](#needs-a-decision) before implementation. | `1.1.0` |

## Outstanding work

| Gap | What closes it | Dependency |
| --- | --- | --- |
| [The full gate takes 9–14 minutes under load](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/docs/features-status.md#work-outstanding) | Meet the five-minute budget under comparable load. The aim is two minutes. | Investigate repeated MSBuild and restore calls in the upgrade command. |

## Awaiting release

| Outcome | Target release | Evidence |
| --- | --- | --- |
| Project commands no longer inherit the action’s token variable. | `1.0.0-rc.3` | [Migration steps](../CHANGELOG.md#breaking-changes) |
| Nested PowerShell runs can share a slot. | `1.0.0-rc.3` | [Local development fixes](../CHANGELOG.md#local-development) |

## Available

| Released capability or area | Availability | Reference |
| --- | --- | --- |
| Development rules, instructions and tooling | `1.0.0-rc.2` | [Published release](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.2/README.md) |
