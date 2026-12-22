# Cleanup implementation plan

The steps that carry out [the cleanup design](../accepted/cleanup-design.md), approved as
[the decision](../../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets out, in
`1.0.0-rc.4`. Each step lands with its checks, and is marked here as it lands. The plan retires once its last
step has landed.

## Steps

1. **`Remove-Leftover` finds and removes leftovers** in `.sandbox`, branches and worktrees, under every guard,
   sensitive leftovers first, with `-WhatIf`, in a module of its own, with a case for each rule and guard. Done. It
   departs from the design in one way: with `-WhatIf` it reads the remote twice, a fetch and a dry run of the prune,
   since a fetch that prunes removes the stale remote-tracking references. A removal fetches once.
2. **The rules state it:** the machine rules' permission and rule on secrets, the project rules' run at a session's
   start, Agents' leftovers, guards and worktree rule, Permissions, the orchestrating skill and the README. Done.
3. **Dev-Workflows takes it:** its kept items marked, its slots locked, its gate script and the maintainer's notes in
   kept folders, and its first run listed for the maintainer. Done. The first removal waits for the maintainer's word on
   that list.
