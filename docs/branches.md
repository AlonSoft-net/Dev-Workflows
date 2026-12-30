# Branches

A project has three permanent branches, and a branch for each [long-term line](#long-term-lines) it supports. Every
other branch is a fix branch, a feature branch or an integration branch.

| Branch | What it holds |
| --- | --- |
| `dev` | The integrated work. Every change lands here first. |
| `candidate` | The candidate, the commit of `dev` selected for release, under its gate. |
| `main` | The latest release. It's the default branch, and it advances only by [a release](releases.md#releasing-a-candidate). |

## Starting

- A new project's `main` starts at its root commit, the one commit `main` holds that isn't a release. `dev` branches
  from it. `candidate` is created by the first candidate's fast-forward.
- A project taking up these rules keeps `main` where it stands, and branches `dev` from its tip. The commits `main`
  held before then predate the rules.

## Landing work

- **A change lands on `dev` as soon as it's finished,** through [integration](verification.md#integration): the
  tooling's `Complete-Landing` runs the [affected set](verification.md#the-affected-set) of its tip, and moves `dev`
  once it passes and the [review](verification.md#reviewing-a-change) the change needs is done. It's never held back
  for a larger round.
- **It lands directly, or by a pull request from a branch of its own.** That branch starts from `dev`, and is named
  for what it delivers:
  - `fix/<name>` for a correction of behavior that's wrong, which is what a `fix` commit carries;
  - `feature/<name>` for every other change.
- **A pull request into `dev` lands by fast-forward.** Its branch is rebased onto `dev`, and `dev` advances to its
  head commit, `git push origin <branch>:dev`, which marks the pull request merged.
- **Several agents' work lands through an integration branch,** `integration/<name>`, kept on the machine. `dev`
  fast-forwards to it once its batch was reviewed and the combined result's affected set passes, as
  [Agents](agents.md#landing-several-agents-work) sets out.
- **A new patch of the .NET SDK a project pins lands the same way,** through `integration/sdk-<version>`. Where the
  project takes its patches through the [SDK taker](../README.md#the-sdk-taker), the SDK taker makes that branch and
  lands it.
- **A push to `dev`, to a fix branch or to a feature branch runs nothing in CI:** the change's affected set ran before
  the push. A pull request from an outside contributor runs the fast gate in CI, as
  [Verification](verification.md#when-ci-runs-each-gate) sets out.
- **Every commit on a permanent branch carries a verified signature.** A rebase signs the commits it rewrites with the
  key of whoever rebases them.
- **`candidate` and `main` only ever fast-forward.** Neither takes a commit of its own, a merge commit, a force push or
  a deletion.
- **The rules that keep a permanent branch's history bind everyone:** its signatures, its linear history and the bans
  on force pushes and deletion, so every permanent branch only fast-forwards.
- **The admins, the maintainer among them, may push past the rest:** the pull request and the gate's check that
  `dev`, `main` and `release/X.Y` ask for. A direct push to `dev` lands through that bypass, since CI runs nothing on
  it. Only the admins update `main`, which moves only through the release command, at the maintainer's word.
- **The SDK taker's App may push past the pull request alone,** where the project takes its patches through the SDK
  taker, to land on `dev` a patch its integration run passed. The patch meets the gate through that run.
- **These rules are the repository's rulesets,** which Dev-Workflows defines and its
  [rulesets command](../README.md#the-rulesets-command) checks and applies. A project's settings then follow the
  release it follows, rather than a copy made by hand.

## Long-term lines

A [long-term line](versions.md#long-term), `X.Y`, has a branch of its own, `release/X.Y`, which starts at its
release's tag and holds the line's patches.

- **A fix reaches it after it lands on `dev`,** where the fix qualifies:
  1. A fix branch from `release/X.Y` takes the fix's commit by cherry-pick.
  2. The fix branch passes its affected set.
  3. It lands on `release/X.Y` by fast-forward, as a change lands on `dev`.
- **A fix reaches every supported line the same way,** one at a time.
- **A push to `release/X.Y` runs the full gate in CI,** so a patch is released on a commit the full gate passed on.
- **Its patch is released from its tip,** tagged there by the release command, while `main` stays at the newest
  release, as [Releases](releases.md#long-term-patches) sets out.
- **It keeps the permanent branches' rules:** signed commits, a linear history, fast-forwards alone, and neither a
  force push nor a deletion. Once its support ends, the branch stays, unchanged.

## Stabilizing a candidate

A project stabilizes one candidate at a time. Every release comes from `dev`'s history, so `main` always holds the
newest release. `dev` keeps moving throughout, since the release takes the commit the consumers tested and nothing
later.

1. The release's version and its changelog entry's date are set on `dev`, so the commit that passes is the one `main`
   receives and the release's tag names.
2. `dev`'s tip becomes the candidate: `candidate` fast-forwards to it, and the gate runs on that SHA and records it.
   It runs every job, as [When CI runs each gate](verification.md#when-ci-runs-each-gate) sets out.
3. The known consumers test the candidate's commit, while work goes on landing on `dev`.
4. A fix for the candidate lands on `dev`, and `dev`'s tip replaces the candidate. The candidate command lists what
   landed on `dev` since the candidate's commit, the maintainer selects `dev`'s tip, and the replacement runs its own
   gate and its own round of consumers' tests. A replacement takes `dev`'s tip whole, so the next release's
   version is declared on `dev` once this one is released.
5. The release command releases the commit the consumers tested, while `candidate` still points at it.

A stabilization the maintainer calls off leaves `candidate` where it stands, and the next candidate moves it forward
from there.
