# Requests

How one project asks another for a change, how the change is tested before it's published, and how the asking
project takes the release that carries it. The project that asks is the consumer, and the project that makes the
change is the producer.

## Filing a request

- **A consumer files a numbered request** with the producer, saying what it needs and what it does meanwhile.
- **Each side keeps the request in a [record](records.md#what-outlives-a-session) of its own.** The consumer keeps
  it under its own number, with the producer's number for it once the producer has one. The producer keeps it under
  a number of its own, with what's needed and the release that answers it.
- **The producer never names a private consumer in anything public:** its record, its changelog and its commits say
  what a request needs, never who asked for it.
- **The producer asks the consumers a change reaches before building it:** how each uses what the change touches,
  its layout, its configuration and the cases it runs, so the design covers each of them.
- **The producer answers with the release that carries the change,** and tells the consumer once that release is
  published.

## Pre-testing a candidate

A candidate is tested before it's published by each consumer that uses what it changes: each whose open request it
answers, each whose use it breaks, and each other consumer of what it changes.

1. Once the candidate's full gate passes, the producer packs it to a local feed, a folder on the machine, and gives
   each such consumer the candidate and a time to answer by.
2. Each such consumer runs its [fast gate](verification.md#the-gates) against the packed candidate, and walks the
   screens the change touches.
3. Each answers before the producer promotes the candidate, since a fix found after the release's tag is the next
   version.

A failure a consumer finds is fixed on the producer's `dev`, and the consumer tests the corrected candidate again,
until a round finds nothing new. A consumer that hasn't answered by the time given is named to the maintainer, who
decides whether the candidate waits for it, and a finding the producer disputes goes to the maintainer with the
producer's reasoning.

A candidate a consumer takes by its commit, as it takes a GitHub Action, needs no feed: the consumer pins the
candidate's commit for the run in place of the release's.

Where the producer publishes [daily builds](versions.md#daily), its nightly run builds the candidate's commit, and the
consumer takes that daily build from the producer's GitHub feed in place of a feed packed by hand.

The consumer takes the candidate for that run alone: its pinned version overridden and the local feed added as a
source, neither committed. It restores the candidate into a package cache of its own for the run, since the
candidate carries the version its release will publish, and a cached copy of it would stand in for the published
one afterwards.

## Release notes

A release's notes are its changelog entry, which lists the requests the release answers and says how to migrate
from each change that breaks what the release before it allowed, as
[the release record](releases.md#the-release-record) sets out. A consumer's move to the release follows from its
notes.

## Taking a release

- **A consumer pins exactly and restores locked.** It depends on each release of another project at one exact
  version, restored from a lock file, so a lock out of step with what's declared fails the restore. A release
  reaches a consumer only by a commit that names it.
- **Each release is taken in a commit of its own,** between pieces of work, never inside a feature, with its own
  checks, so a regression points at the release or at the change, never both.
- **That commit closes the consumer's records** of the requests the release answers, naming the release.
- **A patch of the .NET SDK a project pins is taken for it,** where it takes its patches through the
  [SDK taker](../README.md#the-sdk-taker): in a commit of its own, `build: take the .NET SDK <version>`, through an
  integration run, within a day of the patch, as GitHub fires the taker's schedule.
