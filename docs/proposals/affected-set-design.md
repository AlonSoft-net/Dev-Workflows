# Affected set design

How a project names its checks and what reaches each, how the tooling works out and runs the checks a change reaches,
and how a change too wide for one machine lands. It answers
[request 14](../requests.md#14-a-change-set-too-wide-for-one-machine-lands-through-an-integration-branch) and
[request 15](../requests.md#15-the-tooling-computes-a-changes-affected-set-and-the-gate-skips-a-check-whose-inputs-are-unchanged).

It's written for whoever builds or changes the affected set's tooling, and for a project taking it up.
[The roadmap](../roadmap.md) says where building it stands.

## The check map

A project names its checks in one file, `.config/checks.json`: each check, the command that runs it, and what reaches
it. Two commands read the map. `Get-AffectedSet` works out what a change reaches, and `Invoke-AffectedSet` runs it.
The example holds both kinds of reached check, a narrowed .NET check and a selected one, as two projects would each use
one.

```json
{
  "everyCheck": [
    "Directory.Build.props", "Directory.Build.targets", "Directory.Packages.props", "global.json", "nuget.config",
    ".editorconfig", "*.slnx", ".config/dotnet-tools.json"
  ],
  "noCheck": ["docs/**", ".github/**"],
  "configuration": ["dotnet --version"],
  "checks": [
    { "name": "Documents", "runs": "always", "paths": ["**"], "script": "build.ps1", "arguments": { "Only": "Documents" } },
    {
      "name": "Build",
      "runs": "always",
      "builds": true,
      "paths": ["**"],
      "configuration": ["dotnet workload list"],
      "script": "build.ps1",
      "arguments": { "Only": "Build" }
    },
    {
      "name": "Tests",
      "runs": "reached",
      "projects": "tests/*/*.csproj",
      "paths": ["src/**/*ServiceCollectionExtensions.cs"],
      "narrow": [{
        "from": "src/**/Modules/{name}/**",
        "to": "Modules/{name}",
        "uses": { "Monitoring": ["Settings", "Watchers"], "Watchers": ["Monitoring"] }
      }],
      "configuration": [
        "docker info --format '{{.ServerVersion}}' *> $null; if ($LASTEXITCODE) { throw 'Docker is not running.' }; $id = docker image inspect postgres:16 --format '{{.Id}}' 2>$null; if ($LASTEXITCODE) { 'absent' } else { $id }"
      ],
      "script": "build.ps1",
      "arguments": { "Only": "Test" }
    },
    {
      "name": "Browser",
      "runs": "reached",
      "select": { "script": "scripts/build/affected.ps1" },
      "limit": 50,
      "configuration": ["(Get-Item $env:ProgramFiles/Google/Chrome/Application/chrome.exe).VersionInfo.ProductVersion"],
      "script": "scripts/build/browser.ps1"
    },
    { "name": "Examples", "runs": "reached", "paths": ["examples/**", "tests/smoke/**"], "script": "scripts/build/browser.ps1", "arguments": { "Examples": true } },
    { "name": "Examples on Linux", "runs": "integration", "paths": ["examples/**", "tests/smoke/**"] }
  ]
}
```

- **A check is the project's own command,** a PowerShell script in the repository with the arguments the map gives it.
  The tooling calls it in the PowerShell the run uses and reads its exit code, and never runs a test runner itself. A
  check carries the project's logic: what it builds, the hosts it starts, the browsers it installs, the emulator it
  manages.
- **A check runs `always`, where `reached`, or in the `integration` run.**
  - A check that runs always is one of the fast gate's fixed checks.
  - A check that runs where reached runs only where the change reaches it.
  - A check that runs in the integration run is one the machine can't run, such as one on a platform the machine
    lacks, or one that needs an emulator it doesn't have. The map names the paths it reads, and the tooling never runs
    it. A check the machine can run, however long it takes, runs where reached.
- **The map's order is the order the checks run in,** the cheapest first.
- **Every path counts, whatever its kind:** source, markup, a stylesheet, a script, a locale file, a project file.

## What reaches a check

The rules decide whether a check that runs where reached runs, and with what selection, and whether a check that runs
in the integration run is reached. A check that runs always runs whatever the change. For a check that runs always,
`paths` names what it reads, for [the record](#the-record-of-passes).

A path reaches a check by the first of these that holds:

1. **A path `everyCheck` names reaches every check whole,** unless it's [a version-only
   change](#a-version-only-change). These are the shared starting points: the files the build reads outside every
   project, and the support code every check shares.
2. **A path the check's `paths` names reaches it whole.**
3. **A path in a .NET project's folder reaches a check that names projects,** where the check's project is that project
   or depends on it through project references, directly or not. It reaches the project whole, unless a
   [narrowing](#narrowing) rule places it.
   - `projects` is a pattern, and each project file it matches makes a check of its own, named by the project, which
     receives its project as `-Project`. A project two checks match belongs to the first.
   - The tooling reads the project references from the project files git holds. A path belongs to the project whose
     folder holds it most deeply.
4. **A check that names a `select` command asks it.** The tooling runs the command with the changed paths as `-Path`,
   and the command prints JSON:
   - `selection`, the items the change reaches;
   - `whole`, whether the change reaches the check whole;
   - `count`, in the project's own unit;
   - `inputs`, which is optional: for each selected item, a digest of every path that reaches it, with its content, as
     [the record](#the-record-of-passes) uses it.

   ```json
   { "selection": ["Forms.SelectTests"], "whole": false, "count": 14, "inputs": { "Forms.SelectTests": "<sha256>" } }
   ```

   The command answers for every path it's given, so it reports `whole` for a path it can't place. Its selection and
   its digests come from one model, and its own tests hold the two in step: a path is among an item's inputs exactly
   where the item is among what that path reaches.

**A path no check places reaches every check whole,** unless `noCheck` names it. A path is placed where a reached or
integration check's `paths` names it, where it's in a .NET project's folder and a check names projects, or where a
`select` command is given it. A check that runs always places nothing, so a path that only the documents' check reads
still reaches every check.

**A change to the map reaches each check whose own definition it changes, whole.** The map is placed by that rule
alone, so adding one check reruns that check and no other.

Patterns read `*` within a folder's name and `**` across folders, as GitHub's path filters do.

## A version-only change

A change to a file named `Directory.Build.props` or `Directory.Packages.props` that `everyCheck` names is placed by
what it changes, where it changes versions alone. The tooling reads the file at the merge base and in the working tree
as XML, and compares the two with their versions set aside.

- **A product version's change** to `Directory.Build.props` changes only the text of `Version`, `VersionPrefix` and
  `VersionSuffix` elements of a `PropertyGroup`. It reaches each check whose `paths` names the file, whole, beside the
  checks that run always. A project names the file in the `paths` of each check whose result the version can change,
  such as the one that packs, or a test that reads the version.
- **A package version's change** to `Directory.Packages.props` changes only the `Version` attribute of `PackageVersion`
  items, each whose version changed naming one package: an `Include` with no `;`, `$`, `@`, `%`, `*` or `?` in it and
  no space around it. It reaches each check whose `paths` names the file, whole. It also stands for a change to each
  lock file the repository holds that names a package whose version changed, its ID compared without case. A lock file
  is a `packages.lock.json`, or a `packages.<project>.lock.json`, and names every package its project resolves,
  directly or not.
- **The lock files it stands for reach checks by the rules above, whatever `noCheck` names,** and a `select` command is
  given them, since `noCheck` places a change to a lock file, and a package version's change isn't one.
- **Where a project file the repository holds has no lock file in its folder,** a package version's change reaches
  every check whole, since what it reaches can't be told. A project file is one whose extension ends in `proj`, as
  `.csproj`, `.wixproj` and `.proj` do.
- **Any other change to either file reaches every check whole:** an element, an attribute, an item, a comment or
  whitespace added, removed or changed beyond its version, whitespace before the first node included, a file added or
  removed, and a file that isn't XML on either side. The line endings and the whitespace at the file's end are set
  aside.
- **A package whose version takes the product version,** as `Version="$(Version)"` does, resolves anew with each
  product version's change, and its projects' lock files show it only once a restore rewrites them. A project names
  `Directory.Build.props` in the `paths` of the checks of the projects that resolve such a package.
- **A check's inputs still hold the whole file,** as [the record](#the-record-of-passes) reads them, so a pass recorded
  before a version-only change doesn't cover a check after it.

## Narrowing

A check that names projects runs its project whole, unless a `narrow` rule places a path inside it:

- **A path that matches a rule's `from` reaches the folder its `to` names,** inside each project the path reaches.
  `{name}` stands for one folder's name, the same on both sides.
- **It also reaches the folder of each name that uses that name,** directly or not, as the rule's `uses` declares. A
  name `uses` doesn't list uses no other. The uses may form a cycle.
- **A path in a project's own folder under a `to` folder reaches that folder.**
- **A narrowing to a folder a reached project doesn't hold reaches that project whole.**
- **Any other path that reaches the project reaches it whole,** a test project's shared support code among them.

The check receives the folders it's narrowed to as `-Selection`, paths relative to its project, and turns them into its
runner's filter. A folder selects every test in it and in the folders under it. A narrowing rule is the project's
statement that what it narrows reaches nothing past its folder and the folders of the names that use it. The project
holds its code to that statement, as with an architecture test that fails where a module names another that `uses`
doesn't list.

## The affected set

`Get-AffectedSet` reads the map and the change, and returns the checks the run would hold: those that run always, and
those the change reaches.

- **The change runs from a base to the working tree:** from the merge base of the commit checked out and `-Base`, by
  default the remote's `dev`, or its default branch where it has no `dev`. It holds the changes not committed and the
  files git doesn't ignore. An agent passes its integration branch as `-Base` for its own changes alone.
- **Each check it returns** gives its name, its command, its project where it has one, its selection or `whole`, its
  count, the changed paths that reached it, and the recorded pass that covers it, where one does. `-Json` prints the
  same as JSON.
- **The change is wide where a check with a `limit` is reached whole, or past its limit, or where it reaches a check
  that runs in the integration run.** The result says which check made it wide and why. A narrowed check's count is the
  number of its folders, and a selected check's is the one its command printed. A project that names no limit and no
  integration check has no wide change.
- **It changes nothing itself.** It runs only the `select` and configuration commands the map names.

## Running it

`Invoke-AffectedSet` runs the checks that run always, and the checks the change reaches, each with its selection.

- **It stops between checks, never inside one.** A check runs its whole selection and reports every failure it finds.
  The run stops at the first check that fails, and names it.
- **It skips a check whose inputs match a recorded pass,** as the next section sets out, and names the pass it counted.
- **It runs as one heavy run through `Invoke-HeavyRun` where a check runs,** so it starts once the machine has room.
  A run that skips every check doesn't wait. A check that runs heavy runs of its own, in the run's PowerShell or in a
  process it starts, starts them at once, nested in the run.
- **It runs where it's called,** on a snapshot worktree as the rules ask, on the build that worktree holds.
- **A wide change runs the checks that run always,** and every reached check but those that made it wide, a limited
  check under its limit included. The checks that made it wide are left to the integration run, and the run says so.
- **A failure is reported where it starts.** A command the map names that doesn't exist, a `select` command that fails
  or prints something other than its JSON, and a configuration command that fails each stop the run, naming the
  command.

## The record of passes

Each check that passes is recorded against a hash of what it reads. A later run that would read the same skips it.

- **A check's inputs are the paths that would reach it,** the rules above applied to every path the repository holds,
  each with the content the working tree holds, and its configuration.
  - A check that runs always reads the paths its `paths` names, those `everyCheck` names, and those no check places.
  - A narrowed folder reads the paths that reach its project, apart from those narrowed only to other folders.
  - A selected item reads what its command's `inputs` digest covers, and the paths `everyCheck` names. Where the
    command gives no digest, the item reads every path the repository holds.
- **A check run whole is recorded whole,** and its pass counts for each of its folders or selected items.
- **The configuration** is the operating system with its version and architecture, the PowerShell version, the
  Dev-Workflows release, the culture and the time zone, and the check's own definition in the map. It's also the
  output of each command the map's `configuration` names, for every check, and the check's own `configuration`, for
  that check: a runtime's version, a workload's, a browser's, a container image's digest. A file such as a tool
  manifest is an input through the paths.
- **The configuration is read before a check, to find a pass, and again once it passes, to record it.** A check that
  fetches what it runs on, as a test that pulls a container image, then records what it ran on. A configuration
  command prints a fixed word, such as `absent`, for something not yet fetched.
- **A configuration command fails where it throws.** The tooling runs it as PowerShell in the repository's root, with
  `$ErrorActionPreference` set to `Stop` and `$PSNativeCommandUseErrorActionPreference` off, and doesn't read its exit
  code. A command that calls a native program checks that program's exit code itself, and throws where it can't
  answer, as where Docker isn't running.
- **The hash** is SHA-256 over the configuration and each input path with its git blob id, sorted, or the command's
  digest for a selected item. A path git ignores is no input. A check that reads one names a configuration command for
  it.
- **A check that builds what later checks read runs on every run,** as `builds` marks it, since a later check reads
  its output. An incremental build makes that run cheap.
- **The record is one file in the main working tree's `.sandbox`,** so every worktree of the repository reads it. Each
  pass is a line: the hash, the check, the folder or selected item, the commit and the time. Runs append under a lock.
- **A pass is valid while its hash matches,** and released after 14 days, when a run next writes the file. Removing the
  file releases every pass.
- **A run records only passes,** never a failure or a skip, and nothing a wide change left out.
- **CI keeps no record.** A run in CI runs its jobs where `actions/reach` finds them reached.

## The rules

### A wide change lands through an integration branch

- **A session working alone lands a change on `dev` once its affected set passes on the machine,** unless the change is
  wide, as its check map decides.
- **A wide change runs three things where it's made:** its targeted checks, the probe that proves its fix, and the fast
  gate on its final state.
- **It then lands as commits on an integration branch named for the work,** whose integration run is its broad run.
  `dev` moves only once that run passes on the branch's tip.
  - Other work keeps landing on `dev` meanwhile. Where `dev` moved, the branch is rebased onto it and pushed again,
    and the run repeats.
  - A failed run's fix goes on top of the branch, and the whole run repeats.
  - Each commit on the branch builds on its own and holds a whole change.
- **The integration run belongs to merging several agents' work, and to a wide change.**

| Development scenario | Required verification |
| --- | --- |
| A wide change, working alone | Its targeted checks, its probe and the fast gate on its final state, then the integration run on the branch's tip |

### The affected set is the check map's

A project with a check map computes its affected set with `Get-AffectedSet`, and runs it with `Invoke-AffectedSet`. A
project without one computes it its own way, and states how, as [The affected set](../verification.md#the-affected-set)
asks. [Verification](../verification.md#the-tiers) and [Agents](../agents.md#landing-several-agents-work) state the tiers and
how several agents' work lands.

## Taking it up

A project takes it up in its own commit, once it follows `1.0.0-rc.5` or later:

1. Its gate script gains a mode that runs one step, such as `-Only <Step>`, and takes `-Project` and `-Selection` for a
   narrowed or selected check.
2. It writes `.config/checks.json`: its fixed checks, its reached checks, its integration checks, its shared starting
   points, the paths that reach no check, its configuration commands, and, for a wide change, its limit.
3. A project with its own selection writes a `select` command that prints the selection, `whole`, the count and, to
   have its items skipped, their digests.
4. Its gate calls `Invoke-AffectedSet`, and its documentation states the map as how it computes its affected set.
