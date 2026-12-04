# Environments

An application runs in more places than the machine it's written on, and each place has a job. This document sets out
the environments an application's releases pass through, how a release is deployed to them, and what keeps each one
safe: its secrets, its data's migrations, its flags, the clients that lag it, and how it's watched. A library has
none of these; its release ends in [publication](releases.md#publication).

## The ladder

An application's environments form a ladder, each rung with a job of its own:

| Rung | What runs there | What verifies there |
| --- | --- | --- |
| The developer's machine | The working tree, with local stand-ins for the services it needs | The [inner loop](verification.md#the-inner-loop) and the [affected set](verification.md#the-affected-set) |
| The stand-in | A machine or a container that plays the server: its operating system, its layout and its services, deployed to by the project's own scripts | Every deployment, restore and maintenance script before the server sees it, and each release's deployment before the testing site's |
| The testing site | A release on the server, reached by its testers alone | The release's walk by its testers, on the server's data and services |
| Production | The release the application's users reach | Its watching: health, backups and failures |

- **The developer's machine and the stand-in run any commit;** the testing site and production run releases alone.
- **A release climbs one rung at a time:** it's deployed to the stand-in, then the testing site, then production, and
  reaches a rung only once the rung below it ran it.
- **The project states each rung:** where it is, what runs there, what verifies there and what promotes a release to
  the next.

## Deployment

A deployment puts a release on a rung. It's a step of its own after the [release](releases.md#deployment), taken
only at the maintainer's word for the testing site and production, as [Permissions](permissions.md) sets out; a
deployment to the stand-in needs no ask.

- **It deploys a signed release tag on `main`,** checked as the [release check](releases.md#the-release-check) checks
  it, and builds the tag's own commit, on the server or by a build the tag's signature vouches for. A rung never runs
  a working tree, an image built elsewhere, or a commit no tag names.
- **It's rehearsed on the stand-in first:** a change to the deployment's own scripts, and each release's deployment,
  runs there before the server.
- **It tells the application's users while it works:** the application says it's being updated while the new release
  starts, and opens again once that release answers it's ready.
- **It keeps the release before it** to go back to. Going back is a deployment of the earlier tag, and across a
  migration it's the restore of the backup taken before that migration.
- **It's recorded:** for each rung, the release it runs and when it was deployed, kept where the project states, as a
  GitHub deployment of the tag to the rung's environment does.

## Secrets

- **A secret is never in a repository, never printed, and never read by a session.** Each one lives where it's used,
  as the server's environment file, a CI secret or a key on its holder's machine, and documents name it without
  showing it.
- **A session works without them.** An outside service a check needs is met by a simulator of that service, which
  stands in for it on the developer's machine and in CI, never by faking the application's own behavior. A check
  that needs a real secret runs where the secret lives.
- **The project states each secret's home,** who holds it, and how it's replaced.

## Data migrations

- **A migration runs forward only:** one per change, written with it, its SQL reviewed with it, and never edited once
  committed; a correction is the next migration.
- **A deployment that migrates takes a backup first,** and the backup is shipped off the server before the migration
  runs.
- **A restore is drilled:** on a schedule, a backup from off the server is restored onto the stand-in, and the
  application started on it, so a restore is proven before it's needed.

## Flags

- **A flag lives in the product,** in its settings or its state, changed through its own screens or a file the
  operator places, and recorded as any change is.
- **It's tested like any behavior,** each of its states.
- **It never stands in for a branch:** unfinished work stays on its branch, never on `dev` behind a flag.

## Clients that lag

A client released through a store, or installed and updated by its users, meets server releases older and newer than
itself.

- **The server keeps answering every client version still in use,** and the project states the oldest version it
  answers.
- **A change to what the server answers is additive** until the oldest version that relied on the old answer no longer
  runs.
- **The client tells its user to update** when the server no longer answers its version, rather than failing.

## Watching each rung

- **Each rung's health is checked** after every deployment and on a schedule.
- **Its backups are checked:** shipped off the server, and restorable, as the drill proves.
- **A failure reaches the maintainer** as a CI run's does, at once and without a session watching, as
  [Watching CI](verification.md#watching-ci) sets out for CI.

## What a project states

An application states, in its own documentation:

- each rung: where it is, what runs there, what verifies there and what promotes a release to the next;
- its deployment command, and the record of what each rung runs;
- each secret's home, who holds it and how it's replaced;
- its migrations' tool, and where its backups go and how the restore is drilled;
- its flags;
- the oldest client version its server answers;
- how each rung is watched, and how a failure reaches the maintainer.
