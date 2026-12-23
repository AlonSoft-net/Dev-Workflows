# Candidate reach design

How a candidate's gate runs only the jobs its change reaches, while the release still publishes packages built from
the candidate's own commit. It answers
[request 21](../../REQUESTS.md#21-a-candidates-gate-runs-what-its-change-reaches).

It's written for the maintainer deciding it, and for whoever builds it or a project taking it up.

## The rule

**A push to `candidate` counts its change from the newest commit the candidate holds that the full-gate workflow
passed on, and runs the jobs that change reaches.** A job the change doesn't reach counts as passed, as it does in a
scheduled run. [Within a run, each job runs where its change reaches it](../verification.md#within-a-run-each-job-runs-where-its-change-reaches-it)
already sets out how the jobs are filtered. A push to `candidate` stops being a run that reaches every job.

- **The pass it counts from is any passing run of the same workflow** on a commit the candidate holds: the
  integration run whose branch landed, an earlier candidate, the nightly run or a dispatched run. That's the rule
  `actions/reach` keeps for a schedule today.
- **A change to the workflow itself still reaches every job,** as it does in any run.
- **A push to a long-term line's branch, `release/X.Y`, keeps reaching every job.** A patch is rare, and its line's
  branch has no integration run to count from.

## What runs on every candidate

**The jobs that build what a release publishes run on every push to `candidate`, whatever the change reaches:** the
packing of the release's packages, and the gate record, through `actions/gate-record`. Their condition reads the event
and the branch, never what the change reaches. The release then publishes packages built from the candidate's commit,
as now.

The release command and the release check need no new rule. Each holds the release to the full-gate workflow's one
status on the candidate's exact commit, to the record naming that commit and its version, and to the packages the run
holds. A filtered run meets each where its packing and its record ran. A run whose packing was filtered out holds no
packages, so both refuse it, naming what's missing.

## What it accepts

- **A job left out ran last on an earlier commit,** on the runner image of that day. The nightly run accepts the
  same. The packages are built on the candidate's own run, on the current image.
- **A check whose input changes outside the repository** keeps its own schedule, as
  [A schedule runs where its branch moved](../verification.md#a-schedule-runs-where-its-branch-moved) sets out, so a
  candidate never stands in for it.

## Taking it up

**Option A, opt-in:** a project takes it up by listing `candidate` out of `actions/reach`'s `full-branches` on a
candidate push, and by making its packing and record jobs' conditions read the event rather than the reach. A project
that does neither keeps its full candidate gate.

**Option B, the default:** `actions/reach`'s `full-branches` default becomes `integration/** release/**`. A project
whose packing reads the reach then finds its candidate run holding no packages, and its release refused, until it
changes that condition. That's a break, which a release candidate takes only on the maintainer's word.

The session recommends option A, and Dev-Workflows taking it up in its own `ci.yml` in `1.0.0-rc.5`: its candidate run
then reaches what changed since the integration run that landed, with its record kept on every push.

## What changes

- [Verification](../verification.md)'s trigger table and its list of the runs that reach every job, and
  [Branches](../branches.md)' candidate, which runs "under its full gate".
- `actions/reach`'s help and README row, with option A's input or option B's default.
- Cases: a candidate push that reaches one job, counted from an integration run's commit; one whose change reaches
  nothing but still packs and records; and the release command and the release check accepting the filtered run and
  refusing one that holds no packages.
- Dev-Workflows' `ci.yml`, which today runs every check on a push to `candidate`.
