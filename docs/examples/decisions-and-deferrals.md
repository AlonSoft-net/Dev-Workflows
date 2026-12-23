# Later, deferred or rejected?

The next action tells the reader which label to use.

| Situation | Where it belongs | What moves it forward |
| --- | --- | --- |
| The design is approved for a future release. | Roadmap · Progress, as ☐ Next | The agreed work reaches the front of the queue. |
| The team wants the capability, with no immediate place in the queue. | Roadmap · Progress, as ☐ Later | The project changes its priorities. |
| Someone has suggested a capability and the team has made no commitment. | Roadmap · Proposed | A decision on whether to pursue it. |
| Work is deliberately paused. | Roadmap · Deferred | The specific condition recorded with the item occurs. |
| An active task cannot proceed. | Roadmap · Progress, as ◐ Implementing · Blocked, its condition under The work | The named blocker is removed. Keep the current status visible. |
| The maintainer declined a proposal. | Decisions, linked from Roadmap · Rejected proposals | A new decision explicitly reopens or supersedes it. |

## A real deferral

[Forma’s status file](https://github.com/FormaUI/Forma/blob/0c53f3ae2b1f7c8359703725a97895cf254a9187/docs/features-status.md#deferred) already captures a useful example.

| Work | Why it waits | Reconsider when |
| --- | --- | --- |
| Observe changes to the document’s child list | No consumer needs it yet and the cost is unknown. | A consumer demonstrates the need and provides a cost measurement. |

The maintainer can tell what would justify reopening it without reading the original conversation.

## A real alternative that was turned down

[Dev-Workflows chose an explicit package-versioning setting](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md#a-project-chooses-its-package-versioning-in-dev-workflowsjson). Using the presence of a release manifest to select the policy was an alternative within that decision. A leftover manifest could otherwise change how a project publishes its packages.

The alternative stays beside the accepted design in the decision record. It does not need its own roadmap item.

## A standalone rejection

This fictional export feature shows how the same proposal would appear in two places. It carries no project decision.

**Roadmap · Rejected proposals**

- [Send every export as an email attachment](#send-every-export-as-an-email-attachment)

**Decision record**

### Send every export as an email attachment

*Example date · Decided by the maintainer · Rejected · In force*

- **Decision** — Keep exports available from the signed-in workspace. Decline automatic email attachments.
- **Why** — A forwarded attachment remains available after a user loses workspace access.
- **Alternative** — Send an optional notification linking to the export. The workspace checks access when the recipient opens it.

If requirements change, link this record to the new decision. Keep the original reason intact.
