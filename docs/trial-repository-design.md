# Trial repository design

The private, permanent repository that proves the release tooling end to end: real candidates, signed tags, GitHub
releases, and publications to two destinations. It's written for whoever builds or runs the trial, and for whoever
changes the release tooling it proves: the [package versions design](package-versions-design.md) and the
[publishing design](publishing-design.md). The [publishing implementation plan](publishing-implementation-plan.md)
says where building it stands.

## The repository

`AlonSoft-net/Dev-Workflows-Tests`, private and permanent. It serves later changes to the release tooling as well as
the ones it was made for.

- `dev-workflows.json` sets `packageVersioning` and `publishing`. `publishing` lists GitHub Packages, and the
  [hosted registries](#the-hosted-registries), `https://localhost:5555/v3/index.json` and `https://localhost:4873/`,
  in the series that add them.
- `fixture/` holds the base source every series starts from:
  - three NuGet packages with exact pins between them: `DevWorkflowsTests.Core`, `.Charts` on `Core`, and `.Grid` on
    `Charts`;
  - one npm package, `@alonsoft-net/dev-workflows-tests-web`, scoped because GitHub's npm registry requires the
    owner's scope;
  - a consumer that pins them exactly and restores them from GitHub Packages.
- `src/` and `consumer/` hold the series under way.
- `.github/workflows/` holds two workflows:
  - the full gate, on `candidate` and on each long-term line's branch;
  - the release workflow, on a tag, and on `workflow_dispatch` for the fill.

  Both use Dev-Workflows' actions at the candidate commit under test. The publishing job runs in the `publish`
  environment and the serialized concurrency group.
- `registries/` holds the hosted registries' configuration and the two scripts that start and save them.
- `scenarios/` holds a script for each scenario, which drives it and checks its outcome.

## Where its jobs run

The trial's jobs run on two self-hosted runners in WSL on the maintainer's machine, so a series takes none of the
organization's included minutes.

- **Two runners,** so a job waits for another only where the workflow's concurrency group holds it. One runner alone
  would run the publications one at a time with the group missing.
- **A WSL distribution of their own is the boundary,** used for nothing else, with Docker for the hosted registries.
  Docker makes a runner's user root inside it, so the distribution keeps the machine out of reach:
  - it mounts none of the machine's drives, and can't start the machine's programs;
  - each runner runs under an unprivileged user of its own.
- **Each runner serves the trial alone:**
  - it's registered to the trial repository, under a label only the trial's workflows name;
  - it's ephemeral: it takes one job, and is registered afresh, from a clean folder, for the next.
- **They run only while a series runs.** The scenario runner starts them, holds a run slot for each while they run,
  and stops them when the series ends.
- **Its workflows run on its own branches, tags and dispatches,** never on a pull request.

## Series of versions, never a reset

The trial only moves forward. It never force-pushes, and never deletes a tag, a release or a package.

**A series follows the stages, as every project's versions do.** A major version's first release comes after at least
one preview and one release candidate. An individually versioned series proves one rule at each release:

| Version | What it proves |
| --- | --- |
| `N.0.0-preview.1` | The series' first publication, and its baseline |
| `N.0.0-preview.2` | Only the changed packages published |
| `N.0.0-preview.3` | Exact pins propagating a change through the pre-release |
| `N.0.0-rc.1` | A stage promoted: every preview package published again at the release candidate |
| `N.0.0` | Stable promotion |
| `N.0.1` | Stable dependency floors: a package published again raises its floors, and a dependency's new version alone publishes nothing |
| `N.1.0` | Stable packages at versions of their own in one release |

The next series starts at `N+1.0.0-preview.1`. A single-versioned series runs the same stages, with every package at
each release's version.

**Each series sets its own starting state.** A new major version alone doesn't give a fresh baseline. The series'
first release takes the previous series' last release as its baseline, so a package unchanged since then would be
carried forward. The series' first commit therefore:

1. copies `fixture/` over `src/` and `consumer/`;
2. writes the series' number into every package, so each package differs from the baseline and the first release
   publishes every package;
3. sets the product version to `N.0.0-preview.1`, and the series' package versioning.

A scenario that needs a package carried forward from the start leaves that package's number unchanged. The first
commit is an ordinary commit through `candidate`, so the rulesets apply as they do for any project.

- **Each release is real,** with its signed tag and its GitHub release. The history of every series stays.
- **A scenario that needs a particular state starts a series of its own,** rather than undoing another series.
- **A long-term line is a series' stable release named long-term,** with its branch `release/N.Y`, as
  [Branches](branches.md) sets out for long-term lines. It's kept for the scenarios that publish two lines.
- **Routine testing needs no right to delete packages.** The workflows use `GITHUB_TOKEN` and the hosted registries'
  tokens, made in each run. The local scripts use a token with `read:packages` and `write:packages`.

## The hosted registries

The trial's second destination is two registries it hosts itself, at no cost: BaGetter for NuGet and Verdaccio for
npm, each a widely used server for its ecosystem. One script starts them and one saves them, and the trial's runs and
its local scripts use both the same way.

### Where they run

- **In a run:** as containers on the Linux runner of each job that reads or writes the second destination.
- **Locally:** as the same containers in Docker on the machine the trial's [local scripts](#local-runs) run on.
- **At the loopback address:** BaGetter at `https://localhost:5555/` and Verdaccio at `https://localhost:4873/`.
  `localhost` needs no name mapped, on a runner or on the machine.

### What they keep

Their storage is the trial's `registry-storage` branch. The start script reads the branch's tip into the containers.
The save script writes the storage back as an ordinary commit, and pushes it.

- **Only package data and the metadata that rebuilds the registry is saved:**
  - BaGetter's package files, and its database of package metadata, saved once the container has stopped so the
    database is complete;
  - each of Verdaccio's package folders: the package's `package.json`, which holds its versions and dist-tags, and its
    tarballs.
- **The save script holds the storage to a list of those paths,** and refuses anything else in it, naming the file.
  Verdaccio's `.verdaccio-db.json`, which holds the secret that signs its tokens, its password file, and every private
  key stay out of Git that way.
- **A job that writes saves the storage in a step that runs whatever the job's outcome,** failure and cancellation
  included, so a publication that stops partway keeps what it published.
- **One job writes the storage at a time:** the jobs that touch it share the serialized concurrency group, and a local
  session runs only while no trial run does.

### What they answer

- **Nothing from a public registry.** Verdaccio's configuration has no uplinks, and no package rule proxies to one.
  BaGetter's mirroring is off. The start script asks each for a public package, and refuses to go on unless the answer
  is not found.
- **From reviewed images.** Each image is pinned to a reviewed version and its digest, in the start script. An update
  is a commit of its own, reviewed like any change.

### Authentication, made in every run

- **Each start makes everything they authenticate with:** a certificate authority and a certificate for `localhost`,
  a BaGetter API key, and a Verdaccio user and its token. Verdaccio makes a new signing secret, since none is saved.
- **None of it is saved or stored as a secret.** The tokens go to `publish-packages` through `registry-credentials`,
  and end with the job or the local session.
- **The authority is trusted only by that job's or that session's processes:** .NET through `SSL_CERT_FILE`, a bundle
  of the system's authorities and the trial's, and npm through `NODE_EXTRA_CA_CERTS`. The configuration's `https` rule
  holds unchanged.
- **BaGetter's publish resource is `/api/v2/package`,** beside its service index at `/v3/index.json`, so every push to
  it proves the rule that a NuGet key goes to the publish resource its own service index names.

## Local runs

The release command checks every destination before it tags, so the trial's local scripts host the registries as its
runs do:

- **They run on Linux, as the runners do: in WSL on a Windows machine.** .NET on Windows trusts only the system's store
  of authorities, which a single process can't extend.
- **They start the same containers from the `registry-storage` branch's tip,** with the same start script,
  configuration and certificate setup. Then they run the release command or a scenario against them, save what
  changed, and stop the containers, in the command that started them.
- **They sign the trial's tags and commits** with the machine's own signing setup, as any release does.

## Spending

The trial uses nothing that costs money.

- **No paid service.** The hosted registries run in the trial's own runs, and locally, and its jobs run on
  [its own runners](#where-its-jobs-run).
- **A $0 budget scoped to the trial repository,** for Actions and Packages, with usage stopped at the limit. The
  organization's own spending policy stays as it is.
- **Before a series, the scenario runner reads the organization's usage for the month.** It refuses to start where the
  private repositories' included minutes and storage left, less what the others are on pace to use by the month's end, don't cover
  the series. The series' need is the last series' measured use, with a margin.
- **After a series, the runner reports what it used:** each job's minutes as billed, and the storage its packages and
  artifacts take.
- **The trial's own artifacts are kept one day.** The gate records a release and a fill read stay for the repository's
  retention, since both read them after the gate.

## Scenarios

Each scenario runs on a series of its own where it needs one.

- **Releases and versions:**
  - a series' first publication and baseline;
  - a release publishing only its changed packages;
  - exact pins propagating through a pre-release;
  - a stage promoted, with every preview package published again;
  - stable promotion, dependency floors, and independent stable versions;
  - the mixed set installing and running, and a consumer upgrade;
  - a single-versioned series;
  - signed tags.
- **Publication:**
  - an interrupted publication, run again safely;
  - a GitHub release that already exists, its attachments and notes kept;
  - a baseline that changes while a candidate is checked;
  - a configuration lost or broken, which refuses, with nothing new on nuget.org or the npm registry;
  - each package private after every publication.
- **Destinations and the fill:**
  - **A destination the workflow leaves out.**
    - The configuration lists the second destination, but the workflow publishes only to GitHub Packages.
    - The release command and the release check refuse the workflow.
    - With that check bypassed in a test commit, the publication check fails the run, naming each package the
      destination lacks.
  - **A workflow without the publication check, or with it skippable.** The release command and the release check
    refuse it, naming the step.
  - **A destination that holds the expected version with other contents.** A different package with the same name and
    version is put on the second destination first. The publication and the fill refuse, naming it.
  - **A destination added on `candidate` before it reaches `main`.** The fill runs from `main` with that commit as its
    configuration, and the release then passes.
  - **A fill dispatched on another branch.** It refuses before reading anything, and gets no environment secret.
  - **A single-versioned release without a release manifest,** filled from its own attachments.
  - **A fill interrupted halfway and resumed.**
    1. For the first run alone, the start script sets BaGetter to refuse the fill's second package. That setting is
       never saved. The run then stops after the first package, at the same point on every run.
    2. The job's save step keeps the storage.
    3. Before the fill runs again, the scenario checks that the saved storage holds the first package, with the
       release's bytes, and nothing after it.
    4. The second run, with the same inputs, must report that exact package as already there, checked by its content,
       and publish the rest.
- **Credentials:**
  - each destination accepts only its own credential, and both publications pass;
  - the GitHub token never reaches the hosted registries, and their tokens never reach GitHub. The module's tests also
    prove this against recorded headers.
- **The hosted registries:**
  - each answers not found for a public package;
  - the saved storage holds only the paths the save script allows, and a file outside them refuses the save.
- **npm's dist-tags and concurrency:**
  - **A fill of an older release where `latest` names a newer version.** Afterwards, `latest` still names the newer
    version and no temporary tag is left.
  - **Two releases of different lines at once.** A long-term line's patch, such as `1.1.1`, and the newer line's
    release, such as `2.1.0`, are tagged together. The checks:
    - the second publication waits for the first instead of being cancelled, while the other runner is idle, so the
      wait is the concurrency group's;
    - both complete;
    - both destinations hold both sets;
    - `latest` names `2.1.0`;
    - neither run's temporary tag is left.
  - **Three publications at once.** Each runs in turn, none is cancelled, and every destination holds the three sets,
    since `queue: max` keeps every pending run, where GitHub's default keeps one and cancels it when another arrives.
  - **The concurrency group left out, in a test commit.** The publications overlap, which shows the scenarios would
    see the group missing.
  - **A tag an earlier attempt left** is proven by the module's tests, against a stand-in registry and stand-in run
    attempts: a rerun removes it once that attempt has completed.

## Permissions

- The publishing job gets `contents: write`, `packages: write` and `actions: read`, in the `publish` environment.
  - It uses `GITHUB_TOKEN` and the hosted registries' tokens it makes.
  - The repository stores no secret for any registry, public or not.
- The rulesets are the ones the rulesets command applies to every project, `release/*` branches included.
- No App installation beyond the organization's existing one.

## Creating it

Each of these is an outside action, done once the publishing design's corrections are built:

1. creating the private repository, its `publish` environment and its rulesets;
2. pushing its first commit and the `registry-storage` branch;
3. publishing its first packages, to GitHub Packages and into the hosted registries' storage.

The $0 budget scoped to the repository is set before its first run.
