# Agent work implementation plan

The steps that carry out [the agent work design](../accepted/agent-work-design.md), approved as
[the decision](../../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets out, in
`1.0.0-rc.4`. Each step lands with its checks, and is marked here as it lands. The plan retires once its last
step has landed.

## Steps

1. **The rules state the roles, the reviewer's restrictions, Fable on the maintainer's word, context, reviews and
   capacity:** Agents in full, and the machine rules, the project rules, Verification, Permissions, Reporting, the
   development cycle and the two skills in short. Done.
2. **The two agent definitions ship,** in `.claude/agents/`, installed into a project with its skills, with the
   build's map and link check reading them. Done.
3. **The run slots take a fourth slot** under its three conditions, and `Get-RunSlot` lists it, with cases that pin
   the machine's readings. Done.
4. **The README states the slots and the definitions a project installs.** Done.
