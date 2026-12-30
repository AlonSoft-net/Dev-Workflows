# Requests

How one project asks another for a change, how the change is tested before it's published, and how the asking
project takes the release that carries it. The project that asks is the consumer. The project that makes the change
is the producer.

## Filing a request

- **A consumer files a numbered request** with the producer, saying what it needs and what it does meanwhile.
- **Each side keeps the request in a [record](records.md#what-outlives-a-session) of its own.**
  - The consumer keeps it under its own number, with the producer's number for it once the producer has one.
  - The producer keeps it under a number of its own, with what's needed, the release the maintainer plans to answer
    it in, and the release that answers it.
- **The producer never names a private consumer in anything public.** Its record, its changelog and its commits say
  what a request needs, never who asked for it.
- **A producer's known consumers declare themselves.** They are:
  - each project on the maintainer's machine whose own instructions, such as its `CLAUDE.md`, say that it takes the
    producer's releases;
  - each project with an open request in the producer's record.

  The instructions name the producer, and the version stays where the project pins it. A project following
  Dev-Workflows names the release in its `CLAUDE.md`, and one taking a package can point to the file that pins it. A
  package reference alone declares nothing. A private consumer's declaration stays in its own repository, so no
  public record names it.

  Asking before building a change and pre-testing a candidate reach the known consumers alone.
- **The producer asks the known consumers a change reaches before building it.** It asks how each uses what the change
  touches, its layout, its configuration and the cases it runs, so the design covers each of them.
- **The producer answers with the release that carries the change,** and tells the consumer once that release is
  published.

## Asking what a release needs

**Before a release's candidate is cut, the producer asks each known consumer what it needs of the release,** so the
release can carry it:

1. **The producer sends the question to each known consumer's session:** a gap, a failure, or something a rule or
   the tooling makes slow or hard, that no request records yet. It names what the release already carries.
2. **Each need a consumer names becomes a request,** filed and recorded as [Filing a request](#filing-a-request)
   sets out. "Nothing" is an answer too.
3. **The maintainer decides, for each request filed before the release, whether the release carries it.** The
   producer recommends carrying each one that can be ready in it, so the release answers as many requests as it can.
4. **A request the release carries is built, checked and pre-tested like any of its changes,** so the release stays
   stable.
5. **The candidate is released only once every request filed by then is decided,** a request filed during its
   pre-tests among them.

## Pre-testing a candidate

**A candidate is tested before it's published by each known consumer that uses what it changes:**

- each consumer whose open request it answers;
- each whose use it breaks;
- each other that uses what it changes.

The round runs in three steps:

1. Once the candidate's gate passes, the producer readies it the way each such consumer takes its releases. It
   gives each the candidate and a time to answer by.
2. Each such consumer tests what the candidate changes, the way it takes the producer's releases.
3. Each answers before the producer releases the candidate, since a fix found after the release's tag is the next
   version.

**A consumer whose `dev` tip holds a check map is pre-tested by the producer's session,** in a clone of the consumer
in the producer's `.sandbox`, through Dev-Workflows' [`Invoke-PreTest`](../README.md#individual-package-versions), so
the round waits on no consumer's session, as [the session-free pre-test design](proposals/session-free-pretest-design.md)
sets out. What only the consumer's repository can test, a GitHub Action or a reusable workflow run in its CI and a
walk of screens its checks hold none of, still waits for its session.

**Whatever a consumer finds is fixed on the producer's `dev`,** in the same release, whether the candidate caused it
or not. The consumer tests the corrected candidate again, until a round finds nothing new.

The maintainer decides what a round leaves open:

- **A consumer that hasn't answered by the time given** is named to the maintainer, who decides whether the candidate
  waits for it.
- **A finding the producer disputes** goes to the maintainer with the producer's reasoning.

### A change to the machine rules

**A candidate that changes what the machine rules say is checked by every known consumer,** whatever it uses. A
machine installs the newest release's machine rules, so they reach every project on it at once.

- A change only to the release their links name says nothing new, since every release makes it.
- Each consumer stays on the release it pins. It reads the candidate's machine rules beside that release's project
  rules and skills, and answers whether they hold together, naming each rule that conflicts.
- A conflict is fixed in the candidate, since the machine rules stay compatible with every release a project on the
  machine follows.

A candidate that changes only a release's project rules, skills or tooling reaches a project once the project takes
that release. The consumers that use what it changes test it.

### A new feature

**A new feature is used for real before it's released,** such as a new Action, a new input or a new behavior of a
command. At least one consumer that will use it runs it on the candidate, in the work it's for. That consumer runs it
the way it takes the producer's releases, such as adopting a new Action on a branch with the candidate's commit
pinned.

- Reading a feature, or running it in a mode that only reads, tests a fix to an existing feature, never a new one.
- Where no consumer has used a new feature for real, the maintainer decides whether the release waits for it.

### How a consumer tests a candidate

**A consumer tests a candidate the way it takes the producer's releases,** and commits none of it to its own line.

- **A package** is packed by the producer into a local feed, a folder on the machine. For that run alone, the
  consumer adds the local feed as a source and moves its references to the candidate's versions. It runs its
  [affected set](verification.md#the-affected-set) of that take against the packed candidate, the checks its move to
  the candidate's versions reaches, computed the way it computes its own changes', and walks the screens the change
  touches.

  The consumer restores the candidate into a package cache of its own for the run. The candidate carries the version
  its release will publish, so a cached copy of it would stand in for the published one afterwards. The cache is in
  the `.sandbox` of the consumer's main working tree, one for each worktree and each build of the candidate, so a
  snapshot worktree's depth stays out of its paths, and the consumer removes it once the round ends.

  The producer fills the feed through Dev-Workflows' [`New-CandidateFeed`](../README.md#individual-package-versions),
  which adds each package the candidate carries forward from the release that published it, since each package
  carries [a version of its own](versions.md#individual-package-versions). The consumer moves its references by
  running `Update-ProductRelease` against that feed.
- **A .NET tool** is installed from the candidate's feed with Dev-Workflows'
  [`Install-CandidateTool`](../README.md#individual-package-versions), into a folder of its own for each build of the
  candidate, and run by the path the command returns. The consumer removes the folder once the round ends.

  A local tool restored through the tool manifest would run whatever build of that version .NET's tool resolver cache
  last recorded, so a candidate cut again under the same version, or the published package afterwards, would run an
  earlier build.
- **A tip build** stands in for a packed candidate where the producer publishes [tip builds](versions.md#tip).
  The producer's nightly run builds the candidate's commit, and the consumer takes that build from the producer's
  GitHub feed.
- **A GitHub Action or a reusable workflow** runs only in CI, and a consumer takes it by its commit. The consumer pins
  the candidate's commit in a commit on a branch of its own. It runs on that branch the workflows that use what the
  candidate changes, then removes the branch, unmerged.

  The CI run is the test. Where the consumer's own checks hold each pin to a release, their failure on the
  candidate's pin is expected.
- **An Action only a release or a publication runs is never started for a test,** since its run would release or
  publish. Instead:
  - the consumer runs its script from the candidate's checkout in a mode that only reads, where it has one;
  - the consumer checks the inputs its workflow gives against the candidate's `action.yml`;
  - the producer tests the rest on a test repository of its own;
  - the consumer names what it couldn't test, for the maintainer to decide.
- **A command or a rule** is taken from the producer's checkout, so the consumer tests it from a checkout of the
  candidate the producer names. It runs each changed command against its repository in a mode that only reads, and
  reads each changed rule against how it works.

## Release notes

**A release's notes are its changelog entry.** The entry lists the requests the release answers. For each change that
breaks what the release before it allowed, it says how to migrate, as
[the release record](releases.md#the-release-record) sets out. A consumer's move to the release follows from its
notes.

**The producer tells its known consumers once a release is published,** naming the consumers it concerns and why:

- each whose request it answers;
- each it fixes a failure or a security flaw for.

The others stay on the release they pin.

## Taking a release

- **A consumer takes a release when it needs it,** where the release:
  - answers its request;
  - fixes a failure it meets, or a security flaw in what it uses;
  - carries a change it's about to use.

  Otherwise it stays on the release it pins. Once it needs one, it moves to the newest release, migrating as each
  entry from its pin to that release says. Its session takes the release on its own where the project's rules allow
  it, and never only because a release exists.
- **A consumer pins exactly and restores locked.** It depends on each release of another project at one exact
  version, restored from a lock file. A lock out of step with what's declared then fails the restore. A release
  reaches a consumer only by a commit that names it.
  - A consumer of a producer's packages, which carry [versions of their own](versions.md#individual-package-versions),
    takes a release through Dev-Workflows' [`Update-ProductRelease`](../README.md#individual-package-versions). The
    command moves each reference to the producer's packages to the version the release manifest gives, and pins each
    package it reaches only through another.
- **Each release is taken in a commit of its own,** between pieces of work, never inside a feature, with its own
  checks. A regression then points at the release or at the change, never both.
- **A release is taken whole, in that commit.** Every part of it the consumer pins moves to it together, such as the
  release's packages, the Actions and reusable workflows its workflows call, the rules and skills its sessions read,
  the links its documents give to the release's documents, the tooling its scripts import or run and the commands it
  runs. A consumer never pins one part of a release beside a part of an earlier one. The documents check holds a
  take to it: every link into Dev-Workflows and every path into a release's checkout outside a record's entries, and
  every call of its actions, names the release whose tooling runs the check.
  - **Every link to the release's documents outside a record's entries moves,** and the documents check fails one
    that doesn't. The records are `CHANGELOG.md`, `docs/decisions.md`, `docs/requests.md` and a root
    `<SUBJECT>-HISTORY.md`. Outside their entries, a link that tells what an earlier release did links that release's
    entry in Dev-Workflows' changelog, at the release the project follows.
  - **In a record's entries, what the link's sentence says decides:**
    - a link in a statement of what holds now moves, such as one to the release the project follows or to a rule it
      follows, in a decision in force;
    - a link in an account of what happened keeps its release, such as one to an earlier release the project took or
      to a feature or a rule as that release had it, in a changelog entry or a decision in force alike;
    - every link of a superseded decision keeps its release.
  - **A migration the release's notes give a commit of its own** lands before the take, while the consumer still pins
    its earlier release, such as a workflow GitHub must find on `dev` before the workflow that calls it.
  - **A setting the release or an earlier release's migration changes outside the consumer's files,** such as a
    ruleset, moves once the take lands: through the producer's automation where it holds that setting, and otherwise
    on the maintainer's word, before the consumer's next release.
- **That commit closes the consumer's records** of the requests the release answers, naming the release.
- **A patch of the .NET SDK a project pins is taken for it,** where the project takes its patches through the
  [SDK taker](../README.md#the-sdk-taker). It's taken in a commit of its own,
  `build: take the .NET SDK <version>`, through an integration run, within a day of the patch, as GitHub fires the
  taker's schedule.
