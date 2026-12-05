# Branches

A project has three permanent branches, and every other branch is a fix branch, a feature branch or an integration
branch.

| Branch | What it holds |
| --- | --- |
| `dev` | The integrated work. Every change lands here first. |
| `candidate` | The candidate, the commit of `dev` selected for release, under its full gate. |
| `main` | The latest release. It's the default branch, and it advances only by [promotion](releases.md#promotion). |

## Starting

- A new project's `main` starts at its root commit, the one commit `main` holds that isn't a release, and `dev`
  branches from it. `candidate` is created by the first candidate's fast-forward.
- A project taking up these rules keeps `main` where it stands, and branches `dev` from its tip. The commits `main`
  held before then predate the rules.

## Landing work

- A change lands on `dev` as soon as it's finished and its [affected set](verification.md#the-affected-set) passes,
  never held back for a larger round.
- It lands directly or by a pull request from a branch of its own, branched from `dev` and named for what it
  delivers:
  - `fix/<name>` for a correction of behavior that's wrong, which is what a `fix` commit carries;
  - `feature/<name>` for every other change.
- Several agents' work lands through an integration branch, `integration/<name>`, which `dev` fast-forwards to once
  its integration run passes, as [Agents](agents.md#landing-several-agents-work) sets out.
- A pull request into `dev` lands by fast-forward: its branch is rebased onto `dev`, and `dev` advances to its head
  commit, `git push origin <branch>:dev`, which marks the pull request merged.
- Every commit on a permanent branch carries a verified signature. A rebase signs the commits it rewrites with the
  key of whoever rebases them.
- A push to `dev`, to a fix branch or to a feature branch runs nothing in CI: the change's affected set ran before the
  push. A pull request from an outside contributor runs the fast gate in CI, as
  [Verification](verification.md#ci-runs-on-four-occasions) sets out.
- `candidate` and `main` only ever fast-forward. Neither takes a commit of its own, a merge commit, a force push or
  a deletion.
- The rules that keep a permanent branch's history, its signatures, its linear history and the bans on force pushes
  and deletion, bind everyone. The maintainer may push past only the rule that work reaches `dev` and `main`
  through a pull request.
- These rules are the repository's rulesets, which Dev Workflows defines, and its
  [rulesets command](../README.md#the-rulesets-command) checks and applies, so a project's settings follow the release
  it follows rather than a copy made by hand.

## Stabilizing a candidate

A project stabilizes one candidate at a time, and every release comes from `dev`'s history, so `main` always holds
the newest release.

1. Stabilization begins: merges into `dev` unrelated to the release pause, and other work goes on in its
   branches.
2. `dev`'s tip becomes the candidate: its SHA is recorded, `candidate` fast-forwards to it, and the full gate runs on
   that SHA. Selecting the tip leaves no unrelated work between the candidate and a later fix.
3. A fix for the candidate lands on `dev`, from a fix branch or directly, the one merge the pause admits, and the
   corrected tip goes to `candidate` for a fresh full run.
4. The release's version and its changelog entry's date are set on `dev` before the final run, so the commit that
   passes is the one `main` receives and the release's tag names.
5. Once `main` holds the release, merges into `dev` resume.

A stabilization the maintainer calls off resumes merges into `dev` too, and the next candidate moves `candidate`
forward from the commit it holds.
