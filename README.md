# Dev Workflows

How every project works: how it versions, branches and releases its work, how it verifies a change, how agents work
on it, what it records, how it asks another project for a change, how its sessions report to the maintainer, and what
a session does on its own. It covers libraries and applications alike. Each project follows one release of Dev
Workflows, and states in its own documentation only what's particular to it.

## What a release carries

| Part | What it is | How a project takes it |
| --- | --- | --- |
| [The rules](#the-rules) | The documents below | Its `CLAUDE.md` names the release it follows, and states only what's particular to the project |
| [The instructions](#the-instructions) | The working rules and the shared skills every session reads | Installed at the user level, in `~/.claude/CLAUDE.md` and `~/.claude/skills/`, from the release, by a command of the tooling |
| [The tooling](#the-tooling) | A PowerShell module, GitHub Actions and commands | Its workflows call the actions by the release's commit, and its scripts import the module from the release |

A project takes all three from one release, so the rules it follows, the instructions its sessions read and the
tooling that checks it agree.

## The rules

The rules are the documents below. A change reaches a release this way:

```mermaid
flowchart TD
    work["feature/*, fix/* or integration/*"] -->|"its checks pass · fast-forward"| dev["dev"]
    dev -->|"select tip · fast-forward"| candidate["candidate"]
    candidate -->|"full gate passes · promotion PR · fast-forward"| main["main"]
    main --> tag["Signed release tag"]
    tag -->|"release checks pass"| publish["Publish packages, or deploy"]
```

Candidate fixes land on `dev` first, then advance `candidate` and run the full gate again. Failed publication
retries the same tag.

| Document | What it sets out |
| --- | --- |
| [Versions](docs/versions.md) | What carries a version, the stages a version passes through and what each promises, and how a version advances |
| [Branches](docs/branches.md) | The three permanent branches, how each change reaches `dev` as soon as it's finished, and how a candidate is stabilized |
| [Releases](docs/releases.md) | How a candidate becomes a release: promotion, the tag, the checks before each step, publication or deployment, and the release record |
| [Environments](docs/environments.md) | For an application: the environments its releases climb, how a release is deployed, and its secrets, migrations, flags, lagging clients and watching |
| [Commits](docs/commits.md) | What a commit holds, how it's made, and how its message is written |
| [Verification](docs/verification.md) | What makes a check's failure mean a bug, the tiers a change is checked in and their budgets, what a run depends on beyond the code, and how CI is watched |
| [Packages](docs/packages.md) | What a package holds, how it declares its dependencies and metadata, how it's verified and how consumers receive it, on npm and on NuGet |
| [Agents](docs/agents.md) | How several agents work on a project at once: the shared work done once, each agent's part, the machine's budget, and how their work lands |
| [Records](docs/records.md) | What a project keeps that outlives a session, the documents it writes, and the standard they're written to |
| [Requests](docs/requests.md) | How a project asks another for a change, how the change is tested before it's published, and how the release that carries it is taken |
| [Reporting](docs/reporting.md) | How a session keeps the maintainer informed: failures at once, progress without narration, when it asks, and its report when a task ends |
| [Permissions](docs/permissions.md) | What a session does on its own, what waits for the maintainer's word, and who grants a permission |

## Projects

The projects that follow Dev Workflows:

| Project | Repository | Its versions |
| --- | --- | --- |
| Forma | [FormaUI/Forma](https://github.com/FormaUI/Forma) | Its packages |
| Locali | [FormaUI/Locali](https://github.com/FormaUI/Locali) | Its tool's package |
| Nexo | [FormaUI/Nexo](https://github.com/FormaUI/Nexo) | Its packages, and the Nexo language |
| DOMQL | [FormaUI/DOMQL](https://github.com/FormaUI/DOMQL) | Its packages, and the DOMQL specification |
| Épica | A private repository of [AlonSoft-net](https://github.com/AlonSoft-net) | Its application's releases, each deployed |

## Adopting a release

A project adopts one release of Dev Workflows at a time:

1. Its `CLAUDE.md` names the release and links to these documents at the release's tag, as
   `https://github.com/AlonSoft-net/Dev-Workflows/blob/<tag>/README.md`, and keeps only what's particular to the
   project.
2. The release's [instructions](#the-instructions) are installed at the user level.
3. Its workflows call the release's [actions](#the-checks) by the release's full commit SHA, with the version in a
   comment beside it, and its scripts use the release's [tooling](#the-tooling).

Moving to a later release is a change of its own in each project.

## What a project states itself

Each project states, in its own documentation:

- the Dev Workflows release it follows, in its `CLAUDE.md`;
- its public contract, which the stages' promises cover;
- the declaration of each of its versions;
- its fast gate and its full gate, and the workflow that runs the full gate on a candidate;
- how it computes a change's affected set, the platforms it runs on and how each one's tier is run, and what its runs
  take;
- its packages: each one's id, the files it holds, the targets it supports, its feeds, the packages of its own it
  depends on, and the commands that verify it;
- the workflow that publishes a release, or for an application, its [environments](docs/environments.md#what-a-project-states)
  and how a release is deployed;
- its changelog, and the history of each contract it defines;
- where it keeps its other records: its decisions, its requests, its roadmap and its features status.

## The instructions

The working rules and the shared skills every session reads, installed at the user level from a release.

## The tooling

The PowerShell module, the GitHub Actions and the commands a release ships. The actions are [the checks](#the-checks)
below, and the commands include [the release command](#the-release-command).

## The checks

Dev Workflows ships the promotion check, the release check, and the steps that attach and publish a release's
packages, as GitHub Actions. A project's workflows call them by the full commit SHA of the Dev Workflows release it
follows, with the version in a comment beside it:

```yaml
- uses: AlonSoft-net/Dev-Workflows/actions/promotion-check@<full commit SHA> # v1.0.0-preview.6
```

| Action | Where a project calls it | What it does |
| --- | --- | --- |
| [`actions/promotion-check`](actions/promotion-check/action.yml) | In the workflow a pull request into `main` runs, with the pull request's head commit checked out | Holds the pull request to the [promotion check](docs/releases.md#promotion) |
| [`actions/release-check`](actions/release-check/action.yml) | First in the workflow a release tag's push runs, with the tag checked out | Holds the tag to the [release check](docs/releases.md#the-release-check), and gives the release's version and its full-gate run |
| [`actions/release-packages`](actions/release-packages/action.yml) | After the release check, before anything is published | Attaches the full-gate run's packages to the tag's GitHub release with their digests, or takes the ones attached already, and saves them for the workflow to [publish](docs/releases.md#publication) |
| [`actions/publish-packages`](actions/publish-packages/action.yml) | After `release-packages`, once for each feed | Publishes the saved packages in [dependency order](docs/packages.md#publication), past what the feed already holds: NuGet packages to the feed named, with symbols where it takes them, and npm packages under the dist-tag of their stage |

- **The full-gate workflow** uploads the packages it built and verified as an artifact, under the name the actions
  take as `packages-artifact`, kept for as long as GitHub allows.
- **The promotion check reads the full-gate run,** so the pull request is opened once the candidate's full run has
  passed, or its check runs again once it has.
- **The release workflow publishes** what `release-packages` saved through `publish-packages`, with the key each
  feed's trusted publishing gives the run.
- **The checks read** with `contents: read`, `actions: read` and `pull-requests: read`, and `release-packages` writes
  the release with `contents: write`.

## The release command

[`commands/New-Release.ps1`](commands/New-Release.ps1) releases a project's candidate once the maintainer has decided to
release it. It holds the release to the rules before anything is pushed, signs the tag in the project's clone and
verifies the signature, then pushes `main` and the tag in one atomic push, so both land or neither does:

```powershell
pwsh -NoProfile -File <checkout>/commands/New-Release.ps1 -Repository FormaUI/Forma -Version 1.0.0-preview.4 -Path <clone>
```

- **It runs from a checkout of a released Dev Workflows tag,** outside the project's clone, so what's being released
  can't change what the command does. It reads the candidate as text and runs none of its code.
- **It reads the release check's settings** from the project's release workflow at the candidate's commit, so a
  project states them once.
- **It resumes a release that stopped partway:** a signed tag the clone holds for the candidate is pushed as it is,
  and `main` already at the candidate isn't pushed again.
- **A standing permission can name it alone,** for an agent that releases at the maintainer's word: what the
  permission allows is what the command checks, not any push to `main`.

## The CI watcher

[`watch-ci.yml`](.github/workflows/watch-ci.yml) is the scheduled watcher [Watching CI](docs/verification.md#watching-ci)
sets out. Every hour it reads each watched project's CI runs of the last day through GitHub's API, and reports what needs
a look in an issue labeled `ci-watch` in the project's own repository:

- the latest run of each workflow on each branch, where it failed, timed out or never started;
- a scheduled workflow whose latest scheduled run started more than twice its period ago, or that never ran on its
  schedule.

A finding is reported once: in the open `ci-watch` issue as a comment, or in a new issue where none is open. The
watcher's log is public, as this repository is, so it masks every watched repository's name before it prints anything,
and prints counts alone; what it found goes only into the watched repository's issue.

It reads with a GitHub App, which the maintainer sets up once:

1. **Create the App,** owned by AlonSoft-net, with no webhook and these repository permissions: Actions, read;
   Issues, read and write; Metadata, read.
2. **Install it** in each organization the watched repositories sit under, FormaUI and AlonSoft-net, on those
   repositories alone.
3. **Give this repository its settings:** the App's client ID as the variable `WATCHER_CLIENT_ID`, a private key of
   the App as the secret `WATCHER_PRIVATE_KEY`, and the watch list as the secret `WATCHED_REPOSITORIES`, one repository
   a line as `owner/name`, each followed by its scheduled workflows as `file=period`, as `ci.yml=6h`. The list is a
   secret so that a private repository's name never shows in the public log.
4. **An owner beyond these two** takes a step of its own in the workflow, minting its token as the others do.

The watcher runs once `WATCHER_CLIENT_ID` is set, and does nothing before. A repository it can't read fails its run,
named by nothing, so a watcher that stopped shows as its own failed run, and a session's reading at its start is the
backstop past it.

## Dev Workflows' releases

Dev Workflows follows its own rules, and states here what they leave to a project:

- **Its public contract** is these rules: what a project following a release does, and what the checks hold it to.
  A change that leaves a project following the release before it out of compliance, or makes a check refuse what it
  accepted, breaks the contract; a rule a project may take up is an addition; a rewording that changes no
  obligation is a fix.
- **Its version** is declared in [`VERSION`](VERSION), and the [changelog](CHANGELOG.md) records each release.
- **Its gate,** `./build.ps1`, checks that every link and anchor the documents give resolves and that `VERSION`
  and the changelog's newest entry agree, and runs the cases of the module's functions. A link into Dev Workflows
  at the release being made is checked as a relative one is, and the instructions link into Dev Workflows at that
  release alone, since they're read where they're installed. It's both its fast and its full gate, and `ci.yml` runs
  it.
- **It publishes no package,** so a release is its tag alone. Its `promotion.yml` and `release.yml` run the checks
  from the commit they check.
