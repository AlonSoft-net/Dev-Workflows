# Download cache design

*Proposed for `1.0.0-rc.7`, answering
[request 34](../../REQUESTS.md#34-a-ci-run-caches-what-it-downloads-keyed-by-what-pins-it), as
[the decision](../../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110) plans
it. It authorizes nothing until the maintainer approves it.*

A CI job downloads the same things on every run: NuGet's packages, npm's packages, Playwright's browsers and the
system packages its `install --with-deps` takes, and the .NET SDK with its workloads. Each download waits on a server
outside, so a slow mirror holds every job that needs it. Each Linux browser job of one consumer's full run downloads
WebKit's system packages from Ubuntu's mirror, three to a run.

This design gives every project one rule and one action for it: a job caches each download its inputs pin, keyed by
what pins it, so a run whose pins haven't changed takes the download from GitHub's cache. A miss downloads as a run
does now. It serves every project whose CI downloads what it pins, and the shared runners and mirrors it no longer
waits on.

## Concepts

- **A pinned download** is one whose content a file in the checkout, or the runner's image, decides exactly. The same
  pins download the same bytes.
- **The pins** of a download are what decide it, and **its key** is a hash of them, with the runner's operating
  system, the command that downloads, and the kind of download.
- **The download cache** holds one pinned download, under its key, in GitHub's Actions cache.
- **`actions/download-cache`** is the action that carries the rule. A job calls it once for each download, giving the
  kind of download and the command that downloads.

## Behavior and constraints

### The rule

**A job caches each download its inputs pin, keyed by what pins it, and nothing else.** [Verification](../verification.md)
states the rule beside the time limit on every job, and the action carries it.

- **A cache never holds build output,** nor a package the job made, nor anything else that could stand in for a
  change. The action saves the download right after the command that downloads, before any step of the job builds.
- **A download nothing pins isn't cached.** Without a lock file, NuGet's restore resolves floating versions at each
  run, so a cache keyed by the project files would serve yesterday's resolution. The action says so and runs the
  command uncached.
- **A miss downloads as now.** The command runs whether the cache hit or missed. On a hit, it finds what it needs in
  place and downloads nothing.
- **The tool verifies what the cache gives.** NuGet's restore checks each package against its lock file's content
  hash, npm's install checks each against its lock file's integrity, and Playwright and the SDK check their own
  folders. A cache that holds the wrong bytes fails the restore rather than standing in.

### What each kind pins

| Kind | Its pins | What the cache holds |
| --- | --- | --- |
| `nuget` | Every `packages.lock.json` in the checkout | NuGet's global packages folder |
| `npm` | Every `package-lock.json` in the checkout | npm's cache folder, which `npm ci` installs from |
| `playwright` | Playwright's version, from the lock file that pins it, and the runner's image, `ImageOS` and `ImageVersion` | The browsers' folder, and on Linux the system packages `install --with-deps` downloaded |
| `dotnet` | The SDK `global.json` pins, the workload set its `workloadVersion` pins, and the runner's image | The folder the job installs the SDK into, with its workloads |

- **A `dotnet` download is cached only where the job installs the SDK into a folder of its own,** as
  `DOTNET_INSTALL_DIR` gives `actions/setup-dotnet`, and where `global.json` pins a workload set. Without that pin,
  `dotnet workload install` takes the newest set at each run, which nothing in the checkout decides.
- **The key holds the command's text,** so a job that installs other workloads or other browsers with the same pins
  takes a cache of its own.

### Where a cache is saved

**A cache is saved only by a run on the repository's default branch,** which GitHub lets every branch's runs read. A
run on any other branch reads the default branch's caches and saves nothing. A project's nightly run runs from the
default branch, so it refreshes each cache whose pins changed on `dev`, and an integration branch, a candidate or a
long-term line reads what it saved. Saving from every branch would fill the repository's ten gigabytes with caches
that a branch's deletion leaves unread, and GitHub would evict the default branch's to make room.

### The action

```yaml
- uses: AlonSoft-net/Dev-Workflows/actions/download-cache@<release SHA>
  with:
    kind: playwright
    command: pwsh tests/Sample.Browser.Tests/bin/Release/net10.0/playwright.ps1 install --with-deps webkit
```

The action computes the key from the checkout and the runner, restores the cache through `actions/cache/restore` at a
pinned commit, runs the command in a PowerShell of its own through `Invoke-ProjectCommand`, and on a miss in a run of
the default branch saves through `actions/cache/save`. Its output `hit` says whether the cache served the download.

## Failure cases

- **A kind whose pins the checkout lacks,** as `nuget` without a lock file, runs the command uncached and says which
  pin is missing. The job goes on, since its download is the one it makes today.
- **A command that fails** fails the step, and nothing is saved.
- **A cache GitHub can't serve,** as one evicted or a cache service that refuses, is a miss. The action says why, and
  the command downloads.
- **A restored cache whose content a tool refuses** fails the command with the tool's own error, such as NU1403 from
  NuGet's restore. That's a defect of the cache's key, and is fixed there.

## Examples

A browser job on `ubuntu-24.04`, image `20261220.1`, whose lock file pins Playwright `1.58.0`:

- The first run on the default branch misses, downloads WebKit and its system packages as today, and saves them under
  a key of `playwright`, Linux, the image, `1.58.0` and the command.
- Every later run on any branch, until the image or Playwright's version moves, restores them and downloads nothing
  from Ubuntu's mirror but its package lists.
- A run on a new image misses, and the next nightly run saves the new image's cache.

## Compatibility and migration

- **The action is an addition.** A project takes it into each job that downloads, one step for each download, in place
  of the command it runs today, in its take of the release that carries it.
- **A job that installs the SDK into the runner's own folder** keeps doing so and caches its NuGet and npm downloads
  alone. Moving its SDK into a folder of its own lets it cache the SDK and its workloads too.
- **A project with no lock files** gets no NuGet cache until it keeps them.

## Turned down

- **The caches `actions/setup-dotnet` and `actions/setup-node` offer,** which save in a step after the job ends, so
  they hold what every step of the job restored, a package the job packed and restored included.
- **One step that caches every kind at once,** which restores a browser cache of hundreds of megabytes into a job that
  runs no browser.
- **Caches keyed by a prefix,** restoring the newest cache whose key shares the kind and the image. A near hit restores
  stale content beside the new, and each save then holds both.
- **Caching the system packages by installing them from the cache ourselves,** in place of Playwright's
  `install --with-deps`. It would skip the mirror's package lists too, at the cost of a second reading of what
  Playwright installs.

## Verification

- **The action's cases,** run by the gate: the key for each kind from a checkout made for the case; the key changing
  with each pin, the image and the command; no save off the default branch; a kind without its pins running uncached.
- **The build's first step** confirms, on a hosted Linux runner, that `install --with-deps` leaves the system packages
  it downloaded in apt's archive, where the cache can take them. Where the image cleans the archive, the action keeps
  the packages for the step through apt's `Keep-Downloaded-Packages` setting.
- **A consumer's browser job,** measured in [paired runs](../verification.md#measuring-a-change-made-for-speed-or-memory):
  its download steps' times with a hit, against the same job without the cache.

## Related decisions

- [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](../../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110)
- [Request 33's time limit goes into `1.0.0-rc.5`, and its watchdog and request 34 into `1.1.0`](../../DECISIONS.md#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110)
- [A workflow calls Dev-Workflows' actions by the release's full commit SHA](../../DECISIONS.md#a-workflow-calls-dev-workflows-actions-by-the-releases-full-commit-sha)
- [Dev-Workflows gives every project one default, and a setting needs a concrete reason](../../DECISIONS.md#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason)

## Report

### Questions for the consumers

For every known consumer whose CI restores, installs or downloads:

1. Which downloads does each of your jobs make, and do lock files pin your NuGet and npm packages?
2. Do your jobs install the .NET SDK into a folder of their own, and does your `global.json` pin a workload set?
3. Does your nightly run run on the default branch, so it can save the caches every branch reads?
4. For the consumer that asked: how long does each browser job's Playwright step take on a run you'd call normal, so
   the paired runs have a baseline?

### Questions for the maintainer

- **May caches be saved only on the default branch?** Recommended: yes. It keeps one set of caches that every branch
  reads, within the repository's ten gigabytes. Its cost is that a lock file's change misses on every branch until
  the next nightly run saves it.

### Estimate

About 2 to 3 model hours: one composite action with four kinds of key, its cases, the rule in the documents, and the
paired runs on a consumer's browser job. It is larger than `1.0.0-rc.5`'s time limit on every CI job, 1.1 hours, by
the kinds and their probes on a hosted runner.
