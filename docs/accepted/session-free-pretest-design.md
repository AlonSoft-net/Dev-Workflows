# Session-free pre-test design

How a consumer's pre-test of a candidate runs without a session in the consumer's repository, so a candidate's round
waits on no repository's session. It carries out
[the decision](../../DECISIONS.md#100-rc5-takes-the-affected-set-request-21-and-pre-tests-without-a-session-in-each-repository)
that `1.0.0-rc.5` builds it.

It's written for whoever builds it, and for a project taking it up, as [the decision](../../DECISIONS.md#a-producers-session-pre-tests-each-consumer-on-the-machine-in-a-clone)
sets out.

## The pre-test the producer runs

**The producer's session pre-tests a consumer itself, in a clone of the consumer,** where the consumer has no session
to do it. It does what [How a consumer tests a candidate](../requesting.md#how-a-consumer-tests-a-candidate) asks of the
consumer, in five steps:

1. **It clones the consumer's `dev` tip** into the producer's `.sandbox`, from the consumer's repository on the
   machine. The clone is the producer's, so nothing in the consumer's own checkout changes.
2. **It takes the candidate in the clone, the way the consumer takes releases:**
   - packages through `Update-ProductRelease` against the candidate's feed;
   - a .NET tool through `Install-CandidateTool`;
   - a command or a rule from the candidate's checkout.
3. **It runs the consumer's affected set of that take** through `Invoke-AffectedSet`, against the consumer's
   [check map](../accepted/affected-set-design.md#the-check-map), counted from the consumer's `dev` tip, as one heavy
   run. A take changes what the build reads, such as `Directory.Packages.props`, so the map reaches the checks that
   read it.
4. **It reads each changed rule and runs each changed command against the clone,** in a mode that only reads, as the
   consumer would.
5. **It records the answer with the round:** passed, or what failed with its evidence. It names to the maintainer
   what it couldn't test, under [What waits for a session](#what-waits-for-a-session).

A failure is fixed on the producer's `dev`, as today, and the corrected candidate is pre-tested again the same way.
The clone and its package folder are removed once the round ends.

## What the consumer holds

**A consumer is pre-tested this way once it has a check map,** the `.config/checks.json` it writes as it takes up the
affected set. The map names its checks and what reaches them, so the producer runs exactly what the consumer's own
gate would, and guesses nothing. A consumer without one is pre-tested by its own session, as today.

## What waits for a session

- **A GitHub Action or a reusable workflow:** its test is a CI run on a branch in the consumer's repository, which only
  the consumer's session, or the producer's on the maintainer's word, pushes. The producer checks the inputs the
  consumer's workflows give against the candidate's `action.yml`, and runs the action's script in a mode that only
  reads, where it has one.
- **A walk of the screens a change touches,** where the consumer's checks hold none of them.

## Permissions

**The maintainer's approval of this design lets a producer's session clone a consumer and run its check map's checks
in that clone.** Reading another project's files needs no word already. The clone changes no file of the consumer's.
Pushing to the consumer's repository, or changing its checkout, waits for the maintainer's word, as now. The checks
run as the producer's heavy runs, and the producer stops every process they start.

## Where it runs

**The pre-test runs on the machine, in the producer's session.** It needs no new infrastructure and no CI minutes,
and reuses the pre-test tooling consumers run today. It loads the machine with each consumer's checks, each as a heavy run
once the machine has room.

## What changes

- [Requests](../requesting.md)' Pre-testing a candidate: who may run a consumer's pre-test, and how.
- The requesting skill: the five steps, and what to name to the maintainer.
- A command that runs the five steps for one consumer, given its repository on the machine and the candidate, so a
  session runs one command for each consumer rather than the steps by hand. Its cases run it against a consumer made
  for the case, with a check map, a feed and a candidate.
