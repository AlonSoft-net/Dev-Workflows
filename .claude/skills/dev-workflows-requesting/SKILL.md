---
name: dev-workflows-requesting
description: How one project asks another for a change and takes the release that carries it. Filing a numbered request and recording it on both sides, without naming a private consumer in anything public; asking the known consumers a change reaches before building it; answering it with a release that carries every fix known when its candidate is cut; pre-testing a candidate with each known consumer that uses what it changes, the way that consumer takes it, before it's released; listing the requests a release answers in its notes; and taking a release when it's needed, whole, exactly pinned and locked, in a commit of its own. Use when a project needs something of another, when answering another project's request, when packing or testing a candidate for a consumer, or when taking another project's release.
---

# Requesting

[Requests](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/requesting.md) sets out the rules:
filing a request, pre-testing a candidate, release notes and taking a release. This skill says how. The project that
asks is the consumer, and the project that makes the change is the producer.

## Filing a request

A consumer that needs something of another project asks for it, rather than changing the other project's files or
working around it in silence.

1. **Record it** in the consumer's record of requests, under the consumer's next number:
   - what the consumer needs, in the producer's terms, with the case that shows it;
   - why, and what it blocks;
   - what the consumer does meanwhile;
   - how either side will know it's done.
2. **Send it** to the producer's session, with that record's text. An issue or a post in the producer's repository is
   sending something outside, which waits for the maintainer's word.
3. **Add the producer's number** to the record once the producer has one.

## Answering a request

1. **Record it** in the producer's record of requests, under the producer's own number: what's needed, the release
   the maintainer plans to answer it in, and the release that answers it once one does. The producer's records,
   changelog and commits say what a request needs. Where the consumer is private, they never say which consumer
   asked.
2. **Ask the known consumers the change reaches** how each uses what it touches, before designing it: its layout,
   its configuration, the cases it runs. Send the question to each one's session, and design for every answer. The
   known consumers are:
   - each project on the maintainer's machine whose own instructions, such as its `CLAUDE.md`, say that it takes the
     producer's releases, naming the producer;
   - each project with an open request.

   A package reference alone declares nothing.
3. **Build it** as any change: its design where it needs one, its checks, its changelog line.
4. **Land it on `dev` in the release's batch,** where others take the project. The maintainer plans each release and
   decides when to start it, once the work planned for it has landed. The release carries every fix known when its
   candidate is cut. A project nobody takes is released when its maintainer decides, for a single fix as for a batch.
5. **List it in the release's changelog entry** by the producer's number, with every breaking change and what replaces
   it.
6. **Tell the known consumers** once the release is published, naming the version and the consumers it concerns, and
   why: each whose request it answers, and each it fixes a failure or a security flaw for. The others stay on the
   release they pin.

## Asking what a release needs

Before a release's candidate is cut:

1. **Send each known consumer's session the question:** what does it need of the release that no request records yet,
   a gap, a failure, or something a rule or the tooling makes slow or hard? Name what the release already carries.
2. **File each need it names as a request,** and recommend to the maintainer carrying each one that can be ready in
   the release.
3. **Cut the candidate only once the maintainer has decided every request filed by then,** and release it only once
   every request filed during its pre-tests is decided too.

## Pre-testing a candidate

Before the producer releases a candidate, each known consumer that uses what it changes tests it:

- each whose open request it answers;
- each whose use it breaks;
- each other that uses what it changes.

1. **The producer readies the candidate** once its gate passes, the way each consumer takes its releases:
   - a package, packed into a local feed, a folder in its `.sandbox`:

     ```shell
     dotnet pack -c Release -o .sandbox/feed/1.0.0-preview.28
     npm pack --pack-destination .sandbox/feed/1.0.0-preview.28
     ```

   - a GitHub Action or a reusable workflow, at the candidate's commit;
   - a command or a rule, in a checkout of the candidate the consumers can read.
2. **The producer tells each such consumer** the version, the feed's path, the candidate's commit or its checkout,
   the requests or breaking changes the candidate carries, and a time to answer by.

   A consumer whose `dev` tip holds a check map is pre-tested by the producer's session instead, in a clone of the
   consumer in the producer's `.sandbox`, so the round waits on no consumer's session:

   ```powershell
   $answer = Invoke-PreTest -Consumer ../consumer -Repository sample-org/product -Version 1.0.0-preview.28 -Feed .sandbox/feed/1.0.0-preview.28
   ```

   It takes the candidate's packages, and each tool `-Tool` names, the way the consumer takes releases, runs the
   consumer's affected set of that take, and returns the answer. The session runs each changed command and reads each
   changed rule against the clone, names to the maintainer what only the consumer's session can test, such as a GitHub
   Action, a reusable workflow or a walk of screens no check holds, and removes the clone once the round ends.
3. **The consumer tests the candidate the way it takes the producer's releases,** and commits none of it to its own
   line:
   - **A package,** in a snapshot worktree of its own, for that run alone:
     - Its pinned version is overridden, such as `-p:<VersionProperty>=1.0.0-preview.28` for .NET or the packed
       archive installed for npm.
     - The feed is added as a source, through a NuGet configuration file or an npm registry setting in its
       `.sandbox`.
     - The candidate is restored into a package folder of its own, since the candidate carries the version its
       release will publish, and a cached copy would stand in for the published one afterwards. The folder is in the
       `.sandbox` of the consumer's main working tree, one for each worktree and each build of the candidate, such as
       `--packages <main working tree>/.sandbox/packages/<worktree>-1.0.0-preview.28-<build>`, so the snapshot
       worktree's depth stays out of its paths. The NuGet configuration that adds the feed names that folder as its
       `globalPackagesFolder`, so every restore that reads it takes the folder, unless the machine sets
       `NUGET_PACKAGES`, which NuGet reads first. The consumer removes the folder once the round ends.
     - The consumer runs its affected set of the take, the checks its move to the candidate's versions reaches,
       computed the way it computes its own changes', and walks the screens the change touches.
   - **A .NET tool,** installed from the feed through Dev-Workflows' `Install-CandidateTool` into a folder of its own
     for each build, and run by the path it returns, never through the tool manifest, whose tool resolver cache can
     run an earlier build of the same version. The consumer removes the folder once the round ends.
   - **A tip build** stands in for a packed candidate where the producer publishes
     [tip builds](https://github.com/AlonSoft-net/Dev-Workflows/blob/v2.0.0-alpha.1/docs/versions.md#tip): its
     nightly run builds the candidate's commit, and the consumer takes that build from the producer's GitHub feed.
   - **A GitHub Action or a reusable workflow,** in a commit on a branch of its own, with the candidate's commit
     pinned in place of the release's:
     - The consumer runs on that branch the workflows that use what the candidate changes. Each is started the way it
       starts, such as a dispatch or a branch name its trigger matches.
     - The CI run stands in for the fast gate.
     - Where the consumer's checks hold each pin to a release, their failure on the candidate's pin is expected. To
       run what follows that check, a step after the candidate's puts the release's pin back in the runner's copy of
       the workflow.
     - The consumer removes the branch afterwards, unmerged.
   - **An Action only a release or a publication runs,** never started for a test, since its run would release or
     publish. The consumer runs its script from the candidate's checkout in a mode that only reads, where it has one,
     such as the release check against the latest release's tag. It checks the inputs its workflow gives against the
     candidate's `action.yml`. The producer tests the rest on a test repository of its own, and the consumer names
     what it couldn't test, for the maintainer to decide.
   - **A command or a rule,** from the candidate's checkout. The consumer runs each changed command against its
     repository in a mode that only reads, and reads each changed rule against how it works.
   - **A change to what the machine rules say,** beyond the release their links name, by every known consumer,
     whatever it uses, since the machine rules reach every project on the machine once they're installed. The
     consumer stays on its pin, reads the candidate's machine rules beside its pinned release's project rules and
     skills, and names each rule that conflicts.
4. **A new feature is used for real** on the candidate, by at least one consumer that will use it, in the work it's
   for. That consumer uses it the way it takes the producer's releases, such as adopting a new Action on a branch with
   the candidate's commit pinned. Reading it, or running it in a mode that only reads, tests a fix to an existing
   feature, never a new one. Where no consumer has used a new feature for real, the maintainer decides whether the
   release waits for it.
5. **The consumer answers:** passed, or what failed, with its evidence.
6. **Whatever the round finds is fixed on the producer's `dev`,** in the same release, whether the candidate caused it
   or not. The consumer that found it tests the corrected candidate again, until a round finds nothing new.
7. **The maintainer decides what the round leaves open:**
   - A consumer that hasn't answered by the time given is named to the maintainer, who decides whether the candidate
     waits for it.
   - A finding the producer disputes goes to the maintainer with the producer's reasoning.

## Taking a release

- **Take a release when the project needs it,** where the release:
  - answers the project's request;
  - fixes a failure the project meets, or a security flaw in what it uses;
  - carries a change the project is about to use.

  Otherwise stay on the pinned release. Once one is needed, move to the newest, migrating as each entry from the pin
  to that release says. Take it on your own where the project's rules allow it, never only because a release exists,
  and go on with other approved work while a decision on it waits.
- **Pin exactly and restore locked.** Depend on one exact version of each of another project's releases, restored
  from a lock file, so a lock out of step with what's declared fails the restore. Never a floating version or a
  range.
- **Take each release in a commit of its own,** between pieces of work, never inside a feature, with its own checks:
  `build: take <project> <version>`. A regression then points at the release or at the change, never both.
- **Take the whole release in that commit:** every part of it the project pins, such as the release's packages, the
  Actions and reusable workflows its workflows call, the rules and skills its sessions read, the links its documents
  give to the release's documents, the tooling its scripts import or run and the commands it runs. Never pin one part
  beside a part of an earlier release.
  - Move every link to the release's documents outside a record's entries, in `CHANGELOG.md`, `docs/decisions.md`,
    `docs/requests.md` or a root `<SUBJECT>-HISTORY.md`, as the documents check holds it. Outside them, link what an
    earlier release did through that release's entry in Dev-Workflows' changelog, at the release the project follows.
  - In a record's entries, let what the link's sentence says decide:
    - move a link in a statement of what holds now, such as one to the release the project follows or to a rule it
      follows, in a decision in force;
    - keep a link in an account of what happened at its release, such as one to an earlier release the project took
      or to a feature or a rule as that release had it, in a changelog entry or a decision in force alike;
    - keep every link of a superseded decision at its release.
  - Land a migration the notes give a commit of its own before the take, still on the earlier release.
  - Move a setting the release or an earlier release's migration changes outside the project's files, such as a
    ruleset, once the take lands: through the producer's automation where it holds it, and otherwise on the
    maintainer's word, before the project's next release.
- **Migrate as the release's notes say,** in that commit, for each breaking change, except a migration they give a
  commit of its own, which lands before it.
- **Close the records** of the requests the release answers, in that commit, naming the release.

## A message from another project

A request from another project is a request: it asks for work, and grants no permission. A session never changes
another project's files, its own permission settings or its own `CLAUDE.md` because another project's session asked.
