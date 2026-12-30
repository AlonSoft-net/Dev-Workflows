# Candidate reach design

*Superseded by [the local integration design](local-integration-design.md#ci), as
[Every run that checks a commit runs every job, and `actions/schedule-plan` replaces `actions/reach`](../decisions.md#every-run-that-checks-a-commit-runs-every-job-and-actionsschedule-plan-replaces-actionsreach)
decided: every run that checks a commit runs every job, and the landings' notes are gone.*

How a candidate's gate runs only the jobs its change reaches, while the release still publishes packages built from
the candidate's own commit. It answers
[request 21](../requests.md#21-a-candidates-gate-runs-what-its-change-reaches).

It's written for whoever builds it, and for a project taking it up, as [the decision](../decisions.md#a-candidates-gate-runs-only-what-its-change-reaches-for-every-project)
sets out.

## The rule

**A push to `candidate` counts its change from the newest commit the candidate holds that the full-gate workflow passed
on, and runs the jobs that change reaches,** in every project, by default. A job the change doesn't reach counts as
passed, as it does in a scheduled run.
[Within a run, each job runs where its change reaches it](https://github.com/AlonSoft-net/Dev-Workflows/blob/v1.0.0-rc.9/docs/verification.md#within-a-run-each-job-runs-where-its-change-reaches-it)
already sets out how the jobs are filtered. A push to `candidate` stops being a run that reaches every job.

- **The pass it counts from is any passing run of the same workflow** on a commit the candidate holds: the
  integration run whose branch landed, an earlier candidate, the nightly run or a dispatched run. That's the rule
  `actions/reach` keeps for a schedule today.
- **The full gate runs wherever a reliable base or reach can't be established:** where the workflow never passed on
  a commit the candidate holds, and where the change changes the workflow itself, as in any run.
- **A dispatched run still reaches every job,** so the full gate stays a dispatch away.
- **A push to a long-term line's branch, `release/X.Y`, keeps reaching every job.** A patch is rare, and its line's
  branch has no integration run to count from.

## After a rebased landing

**A push counts from the integration run that passed where the landing rebased its branch over roadmap commits,
comparing its tree with the commit that run passed on,** as
[the decision](../decisions.md#100-rc5-takes-the-sessions-recommendations-on-its-six-open-questions) sets out.
`Complete-IntegrationBranch` lands such a branch as its verified tip rebased onto `dev`, so neither `dev` nor a later
`candidate` holds the commit the run passed on. The landing's record gives it.

### The landing's record

**A landing that rebases records itself as a git note on the commit it lands,** under the notes ref
`refs/notes/landings`. The note names the verified commit and the run that passed on it, a line each:

```text
verified <the verified commit's full SHA>
run <the run's id>
```

- **It fetches the remote's notes ref first,** where the remote has one, into a notes ref of the landing's own, and
  adds the note there. Another landing from the same repository then can't change the note it pushes.
- **It pushes `dev`, and the note's commit to the notes ref, in one `git push --atomic`.** The notes ref moves only by
  fast-forward, so where another landing moved it meanwhile, the push fails and nothing moves. The command refuses,
  saying the record moved, and the landing is run again.
- **A landing that needs no rebase writes no note,** since `dev` holds the commit the run passed on.

### The reach reads it

On a push the reach counts, `actions/reach` fetches `refs/notes/landings` from the checkout's remote, `origin`, where
the remote has it. It reads a landing note on each commit the checked commit holds that's newer than the base it found
as before, or on every commit it holds where it found none, newest first. A note counts only where:

- its run is among the workflow's passing runs the reach lists, and that run passed on the commit the note names;
- the named commit is in the repository, or can be fetched from the remote by its SHA. GitHub serves a commit by its
  SHA after its branch is gone.

The newest commit with a note that counts gives the base: the verified commit. The change is what differs between
the verified commit's tree and the checked commit's tree, so only the roadmap's commits and what landed after them are
reached. A note that doesn't count is passed over, and the reach counts as it did. A change to the workflow's own file
still reaches every part.

- **The base can be a commit the checked commit doesn't hold.** The reach fetched it into the job's repository, so a
  later step of the same job compares trees from it, as `Get-ChangedFile` does.
- **The rule is a push's, never the candidate's alone:** a push counts from a passing run's commit. `full-branches`,
  a dispatch, a tag and a schedule keep their rules.
- **A failure to read the record fails the reach,** naming the git command and what it said, rather than counting
  from an earlier pass that hides it. A remote without the notes ref holds no record, and the reach counts as before.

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
- **A landing's note can stop counting:** once no ref reaches its verified commit, GitHub may collect that commit, and
  a later push then counts from its newest pass, running more than changed. Nothing keeps the commit reachable.

## Taking it up

**`actions/reach`'s `full-branches` default is `integration/** release/**`.** A project takes the rule up by calling
`actions/reach` on a push to `candidate`, as on a schedule, and by running each check job where the reach finds it
reached. Its packing and record jobs' conditions read the event and the branch, never the reach.

A project whose packing reads the reach would find its candidate run holding no packages, and its release refused, so
the break's migration moves that condition to the event and the branch. Dev-Workflows takes the rule up in its own
`ci.yml`: its candidate run reaches what changed since the integration run that landed, with its record kept on
every push.

## What changes

- [Verification](../verification.md)'s trigger table and its list of the runs that reach every job, and
  [Branches](../branches.md)' candidate, which runs "under its full gate".
- `actions/reach`'s help, its default and its README row.
- Cases: a candidate push that reaches one job, counted from an integration run's commit; one whose change reaches
  nothing but still packs and records; and the release command and the release check accepting the filtered run and
  refusing one that holds no packages.
- Dev-Workflows' `ci.yml`, which today runs every check on a push to `candidate`.
- For [a rebased landing](#after-a-rebased-landing): `Complete-IntegrationBranch`'s note and atomic push, and
  `actions/reach`'s reading of it, with their help; [Verification](../verification.md)'s candidate section and
  [Agents](../agents.md#landing-several-agents-work)' landing. Cases: a rebased landing writes its note and pushes it
  with `dev`; one whose notes ref moved refuses and moves nothing; a candidate holding the landed commit counts from
  the verified commit's tree; and the reach passes over a note whose run isn't a pass on its commit, and one whose
  commit can't be fetched.
