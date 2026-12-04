# Agents

How several agents work on a project at once, and how every session shares the machine. A session is an agent
working on a project, started by the maintainer or by another session. A session that splits a piece of work among
agents it starts is their orchestrator.

## The rules and the instructions

A session follows two releases of Dev Workflows, which can differ, each for its own part:

- **A project's rules are its pinned documents:** those of the Dev Workflows release the project's `CLAUDE.md` names,
  at that release's tag.
- **How a session works is the installed instructions:** those of the newest release any project on the machine
  follows, installed at the user level, as [the instructions](../README.md#the-instructions) set out.

## The shared work happens once

The orchestrator does once what each agent would otherwise repeat, before it starts them:

- **the build,** which the agents start from rather than build again;
- **the baseline run,** what passes and what fails before any agent changes anything, so an agent tells a failure
  its work caused from one that was there before it;
- **the audit,** the items the work fixes, divided among the agents.

What every agent needs beyond the instructions every session reads is written once, in a file in the project's
`.sandbox`: the baseline, the audit, and the rules particular to the work. Every brief points to that file rather
than retyping it, and gives the agent its items and what's already ruled out.

## An agent does only its part

- **It fixes its items and nothing else,** and runs only the checks they touch: its
  [inner loop](verification.md#the-inner-loop) and the [affected set](verification.md#the-affected-set) of its
  items, never the whole gate.
- **It proves each fix by a forced failure,** the failure seen before the fix and gone after it, as
  [Verification](verification.md#a-failure) sets out.
- **A failure outside its items goes to the orchestrator,** with the probe that shows it, and is investigated apart,
  by another agent in a worktree of its own. It holds the agent's work only where it invalidates the agent's own
  checks.
- **It works in a [worktree slot](#worktree-slots)** of its own.

## The machine's budget

At most two heavy runs share the machine at once, across every project on it. A heavy run is any of:

- a gate;
- a whole test project;
- a browser suite;
- anything that starts database servers, browsers or an emulator.

A heavy run takes a slot through the [tooling's](../README.md#the-tooling) slot command, which holds the machine's
slots in `~/.dev-workflows/slots`, in the machine's [Dev Workflows home](../README.md#the-dev-workflows-home), so
every session of every project counts the same two. A run that finds both taken waits for one to free. A run of a
few filtered checks against warm hosts takes no slot.

## Worktree slots

An agent works in a long-lived worktree slot: one of a set of worktrees the project keeps between pieces of work,
each with its own build output. A slot is moved to the agent's branch rather than created afresh, so its build is
incremental rather than from nothing.

## Landing several agents' work

Several agents' work reaches `dev` through an integration branch, `integration/<name>`, which the orchestrator
branches from `dev` and names for the work it merges.

1. Each agent works on a branch of its own, from the integration branch.
2. Once its items are done and their checks pass, the agent rebases its branch onto the integration branch's tip,
   resolves its own conflicts, runs its checks again where the rebase changed what they read, and fast-forwards the
   integration branch to its head, before it reports.
3. Once every agent's work is in, the [integration run](verification.md#the-integration-run) runs everything once
   on the integration branch, on a quiet machine.
4. `dev` fast-forwards to the integration branch only once the integration run passes. Where `dev` moved meanwhile,
   the integration branch is rebased onto it and the run repeats.

A failure in the integration run is isolated in a [probe](verification.md#a-failure), never studied by running the
whole suite again, and goes to the agent whose work it reaches.
