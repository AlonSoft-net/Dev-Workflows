# Publishing design

Where a project's packages are published, how each destination gets its own credential, and how a release proves
every package is at every destination. It's written for whoever builds or changes the release tooling, and for a
project that adds a destination. The [trial repository](trial-repository-design.md) proves it end to end.

## The configuration

`dev-workflows.json` takes one optional property, `publishing`. It lists each ecosystem's destinations, as addresses
only. No credential and no registry setting goes in it.

```json
"publishing": {
  "nuget": ["https://nuget.pkg.github.com/AlonSoft-net/index.json", "https://packages.example.org/v3/index.json"],
  "npm": ["https://npm.pkg.github.com/", "https://packages.example.org/npm/"]
}
```

- **Absent:** NuGet packages go to nuget.org and npm packages to the npm registry.
- **Present:** it's the whole configuration, with no defaults filled in.
  - It lists every ecosystem the project packs, each with one destination or more.
  - Each destination is an absolute `https` address, listed once.
  - Each is a [kind of registry](#credentials-stay-with-their-destination) the module supports.
- **Invalid:** every step that reads it refuses, naming the problem. Nothing falls back to a public registry.

One function in the module reads it, with the rest of `dev-workflows.json`. The release command, `release-check`,
`publish-packages` and [the fill](#filling-a-destination) all use it. It reads `release` too, the values of
[the release workflow](#the-release-workflow-is-dev-workflows-template). A NuGet destination's
address is its service index, and an npm destination's is its registry.

## Credentials stay with their destination

The module knows each kind of registry it publishes to, and recognizes the kind from the destination's address. For
each request, one resolver decides which credential goes with it and in what form, or that none does.

| Kind | Recognized by | What a credential reaches | Its form |
| --- | --- | --- | --- |
| nuget.org and the npm registry | `api.nuget.org`, `registry.npmjs.org` | Nothing: reads are anonymous, and publication keeps its trusted publishing | As before `publishing` |
| GitHub Packages | `nuget.pkg.github.com`, `npm.pkg.github.com` | Those two hosts alone | NuGet: the GitHub token as the push key and the read credential. npm: `_authToken`, scoped to `//npm.pkg.github.com/` |
| Any other NuGet server | Its service index's address | The publish resource its own service index names | The API key for a push, in NuGet's `X-NuGet-ApiKey` header. Reads are anonymous |
| Any other npm registry | Its address | That address's path alone | `_authToken`, scoped to the registry's address and path |

- **A registry that needs another form is added to the module as a new kind first,** with its tests, before any
  project can use it. A hosted service's feed credentials are an example of such a form.
- **The workflow gives each credential for its destination's address,** through `publish-packages`'
  `registry-credentials` input, one line each: `<address> <secret>`. The GitHub token comes from the action's
  `github-token` input.
- **A NuGet server's push key goes to the publish resource its own service index names,** and to no other address.
  - `publish-packages` reads the destination's service index and takes its `PackagePublish/2.0.0` resource: the exact
    address the index lists.
  - That resource's path can differ from the index's. A server whose index is `/v3/index.json` can take pushes at
    `/api/v2/package`.
  - The resource has to be on the index's origin: the same scheme, host and port. A publish resource on another
    origin is refused, naming both addresses.
  - A push that's redirected isn't followed with the key. It fails, naming the address it was sent to.
  - A symbols push follows the same rule with the index's `SymbolPackagePublish/4.9.0` resource.
- **Two registries on the same host stay apart.** An npm credential reaches only its registry's path. A NuGet key
  reaches only the one resource its own index names, never an address that only shares its host or its path's
  beginning.
- **The module's own requests follow redirects themselves.** Each address a request is redirected to gets the
  credential that address resolves to on its own, usually none. A GitHub Packages download that redirects to a
  storage host sends no credential there.
- **npm:** `publish-packages` writes a temporary `.npmrc` holding only the destination's credential, scoped as the
  table says, so npm sends it nowhere else.

The module's tests prove the resolver with stand-in servers that record the headers each address received. They cover:

- a redirect from each kind of registry to a storage host;
- a service index whose publish resource is on the index's origin under another path, which gets the key;
- a service index whose publish resource is on another origin, which is refused;
- a push that's redirected, which fails without sending the key on;
- an address that only begins like a trusted one, such as `nuget.pkg.github.com.example.org`;
- two registries on the same host under different paths.

## Every package at every destination

A package at a destination is checked by its content as well as its version:

- **NuGet:** the package downloaded from the destination holds the same entries, with the same bytes, as the
  release's file. Only `.signature.p7s` is left out, because nuget.org adds it when it signs a package.
- **npm:** the destination's `dist.integrity` for the version equals the SHA-512 of the release's tarball. Where a
  registry gives no integrity value, the tarball is downloaded and hashed instead.

A symbols package isn't compared.

That check runs at three points:

1. **The release check,** before anything is published. Each package the release carries forward must be at every
   destination the tag's configuration lists, with the right content.
2. **`publish-packages`.** A version the destination already holds is skipped where its content matches. It's refused
   where the content differs, naming the destination, the package and the version.
3. **The publication check,** the last part of `publish-packages`, once it has published.
   - It reads the release's complete set of packages, published and carried forward, from the release manifest, or
     in a fill of a release made before release manifests, from the packages that release attached.
   - It checks every package at every destination it published to, naming each package a destination lacks or holds
     with other content.

The release check and the publication check compare through one function of the module: its waits for a version not
yet listed, its reads with each destination's credential, and its report of a destination whose read failed.

## One step publishes and checks

`publish-packages` publishes the release to every destination its `destinations` input names, in one step, and then
runs the publication check. Each part is a function of the module of its own, shared with the release check where
both do it.

1. **Before anything is published, it refuses** where:
   - `destinations` names other destinations than the configuration lists, as [Failing closed](#failing-closed) sets
     out;
   - the configuration lists no destination for an ecosystem of the release's packages;
   - a destination's credential is missing, or nuget.org takes a NuGet package and `release.nugetUser` is absent;
   - a copy a destination already holds has other content than the release's file.
2. **It sets up only what the release's packages need:** Node, with an npm that meets
   [npm's dist-tags](#npms-dist-tags)' requirements, where it publishes an npm package, and a nuget.org key, through
   nuget.org's trusted publishing, where it publishes a NuGet package there. `dotnet` runs outside the checkout, so a
   project's `global.json` doesn't choose the SDK that pushes.
3. **It publishes to each destination in dependency order,** past what the destination holds. A symbols package goes
   to each NuGet destination whose service index names a symbols publish resource.
4. **It runs the publication check** at every destination it published to.

[The fill](#filling-a-destination) runs the same step with one `destination` in place of `destinations`.

## The release workflow is Dev-Workflows' template

Each project's `.github/workflows/release.yml` is the release workflow template of the Dev-Workflows release it
follows, rendered with the project's values. The template holds the steps that check and publish, and every release
holds the file to the template, so:

- **The publication check can't be left out, skipped or let fail quietly.** It's part of the one step that publishes,
  which carries no `if` and no `continue-on-error`.
- **Each job's `if` chooses its trigger alone:** a release tag's push, or the fill's dispatch.
- **Both publishing jobs run in the project's environment** and declare the concurrency group `dev-workflows-publish`
  with `queue: max`, as [npm's dist-tags](#npms-dist-tags) require.

### Its values

`dev-workflows.json` gives the values in `release`, and the function that reads `publishing` validates them:

| Value | What it is | Its format |
| --- | --- | --- |
| `gateWorkflow` | The full-gate workflow's file name | A file name ending in `.yml` or `.yaml` |
| `versionCommand` | PowerShell that writes the product version the checked-out commit declares | One line |
| `runner` | The runner's label, or a list of labels | Letters, digits, `.`, `_` and `-` |
| `packagesArtifact` | The artifact the full-gate run keeps the packages in, absent where the project publishes none | Letters, digits, `.`, `_` and `-` |
| `name` | The project's name on its GitHub releases | One line, required with `packagesArtifact` |
| `environment` | The GitHub environment the publishing jobs run in | An environment's name, required with `packagesArtifact` |
| `nugetUser` | The nuget.org account whose trusted-publishing policy names the workflow, which `publish-packages` reads | Letters, digits, `.`, `_` and `-` |
| `timeoutMinutes` | The minutes each job runs before GitHub cancels it, 120 where it's absent | A whole number from 1 to 2147483647, and at least 60 where the project publishes packages |

Each value but `timeoutMinutes` is rendered as a single-quoted YAML scalar, and `timeoutMinutes` as a number, so no
value adds YAML of its own. A value holding `${{` is refused, since GitHub Actions evaluates an expression even inside
a quoted scalar.

### What the configuration switches

Four parts of the template are rendered only where the project needs them. The configuration is `publishing`, or its
defaults where it's absent. Each job's `timeout-minutes` is rendered wherever the job is, as the configuration's
`timeoutMinutes` or 120. A template from before `1.0.0-rc.5` renders it only where `timeoutMinutes` is given, and a
project that follows such a release is held to that rendering.

| Part | Rendered where |
| --- | --- |
| The publishing job, the fill and the fill's dispatch inputs | `packagesArtifact` is given |
| The publishing job's `id-token: write` | nuget.org or the npm registry is listed |
| The publishing job's `packages: write` | GitHub Packages is listed |
| The publishing job's registry credentials, the environment's secret `DEV_WORKFLOWS_REGISTRY_CREDENTIALS` | A NuGet server or another npm registry is listed |

A project's publishing job then holds only the permissions and the credentials its destinations use.

The fill holds all three wherever it's rendered. Its destination comes from the candidate's configuration, which can
list a kind of destination the default branch's doesn't, and the release that adds that kind waits for the fill.

### Rendering and comparing

- **The install command writes the file,** beside the release's project rules and skills, rendered from the project's
  `dev-workflows.json`. Each action is called at the release's commit, with the version in a comment beside it.
  Dev-Workflows' own release workflow calls its actions from the tag's checkout, as `./actions/release-check`.
- **One function renders the template and compares the file with it,** line by line, with both files' line endings
  normalized. It names the first line that differs and what the template gives there, and says that the install
  command writes the file.
- **Three points run it:**
  1. the release command, before it tags, on the candidate commit's `release.yml` and `dev-workflows.json`, read with
     `git show`, against the template of the release the commit's `.claude/dev-workflows.json` names. It runs nothing
     from the commit;
  2. the release check, at the tag, against its own release's template;
  3. the fill's first step, on the default branch's workflow.
- **A project that follows a release from before the template** is held to that release's own rules.

## npm's dist-tags

Every npm publication keeps a newer dist-tag where it is. Before publishing a version, `publish-packages` reads the
package's dist-tags at the destination:

- **The stage's tag is absent, or names an older version:** the version is published under the stage's tag.
- **The stage's tag names a newer version:** the version is published under its own temporary tag,
  `dev-workflows-publish-<version>`, which the run then removes.

Four things keep this safe while other publications run:

- **Publications are serialized.**
  - Every job that publishes, the release's and the fill's, declares the concurrency group `dev-workflows-publish`
    with `queue: max`.
  - A project's publications then run one at a time, and each waits its turn.
  - GitHub's default cancels a waiting run when another arrives, so the template declares `queue: max`.
- **Each decision reads fresh tags.** The dist-tags are read inside the serialized job, just before each version is
  published. No decision rests on tags another publication has since changed.
- **A run removes only the temporary tags this mechanism owns.**
  - A tag is the mechanism's where its name is `dev-workflows-publish-` and a version, and it names that version. Every
    other tag stays where it is, and one with the prefix that names another version is reported.
  - Such a tag exists only once its version is published, since npm adds it together with the version. Removing it
    changes nothing another publication relies on, in this project or elsewhere: that publication's own removal finds
    it gone, and its verification asks only that it's gone.
  - Each run removes every such tag of each npm package of the release's complete set, at each npm destination,
    whether or not it published the package. A rerun after an interruption removes what the interrupted run left, and
    the next publication removes what an abandoned one left.
- **The result is verified.**
  - After publishing, the run reads the dist-tags again.
  - The stage's tag must name the version it published there, or the newer version it found, unchanged.
  - No tag the mechanism owns may remain on the package.
  - Any other result fails the publication, naming each tag.

Trusted publishing on the npm registry has two requirements for the temporary tag:

- Removing a tag through trusted publishing needs npm 11.21.0 or later, or 12.2.0 or later on npm 12.
- The package's trusted publisher has to allow `npm dist-tag`, which is off by default.

How the design handles them:

- Only a temporary tag needs either, published or removed. Publishing a project's newest version needs neither.
- `publish-packages` sets up an npm that meets the version. It checks the version before it changes a temporary tag on
  the npm registry, and refuses an older npm, naming the version needed.
- Where the permission is off, the version is still published and the newer tag is left untouched. Removing the
  temporary tag then fails the run, naming the setting. The first run after the setting is turned on removes the tag.

## Filling a destination

A release whose configuration adds a destination refuses until every package it carries forward is there. The fill
puts them there: the `fill` job of the project's release workflow, started by `workflow_dispatch`. It takes three
inputs:

| Input | What it is | What's checked |
| --- | --- | --- |
| `version` | The released version that supplies the packages | Its tag and GitHub release exist, and no upload is left unfinished |
| `configuration-commit` | The full SHA of the candidate commit that supplies the configuration | It's on `candidate`, its `dev-workflows.json` gives `publishing`, and its gate passed, found the way the release check finds a tag's |
| `destination` | The address to fill | The commit's configuration lists it, for its ecosystem, and the release holds a package of that ecosystem |

**It runs only from the default branch.** GitHub lets a dispatched workflow run on any branch or tag that holds it.
Two things keep the fill on the default branch, and one limit remains:

- **The fill's first step refuses a run anywhere else:** a run that isn't a `workflow_dispatch`, or whose ref, as the
  event names it, isn't the repository's default branch. It also holds the default branch's workflow to
  [the template](#the-release-workflow-is-dev-workflows-template).
- **The credentials are kept to the default branch and release tags.**
  - The fill job runs in the project's GitHub environment, `release.environment`, whose deployment rules admit only
    the default branch and release tags, `v*`.
  - A release job that publishes with that environment's credentials runs in it too.
  - The release check and the fill's first step read those rules, and refuse an environment with none, such as the
    one GitHub creates when a job names an environment the repository lacks, or with a rule that admits any other
    branch or tag. The refusal names the rules to set.
  - The secrets for registries other than the public ones belong to that environment, and nuget.org's and npm's
    trusted publishers can name it as well.
  - A run anywhere else gets none of them.
- **The limit:** `GITHUB_TOKEN`'s `packages: write` isn't held by an environment. Any workflow pushed by someone with
  write access can ask for it.

**It reads the configuration from one verified commit:**

1. **The fill's first step verifies the commit** and gives its SHA as an output.
2. **`publish-packages` takes that output** as its `configuration-commit` input. It reads `dev-workflows.json` at that
   commit with `git show`; nothing from the commit is checked out or run. In a release, it reads the tag's
   configuration instead.

**It rebuilds the named release's complete set of packages,** according to how that release versioned them, as its
tag's configuration says:

- **Individual:** the release has a release manifest attached, checked by its digests. The manifest lists each
  package, its version and the release that published it. Each file comes from that release, checked by that release's
  digests.
- **Single:** the release attaches every package at its own version and has no release manifest. The set is the
  release's package attachments, checked by its digests.

The files are the released ones, byte for byte. Nothing is built or packed again.

**It publishes to the named destination alone,** through `publish-packages`, whose publication check then checks the
release at that destination.

- It reports each package as already there, published, or refused.
- A fill that stops halfway is run again with the same inputs. It skips what's already in place, each package checked
  by its content, and goes on.

Before a project adds a destination, its default branch has to use a Dev-Workflows release that has the fill. The
release check's refusal names the fill and that requirement.

## Failing closed

A missing or invalid configuration never publishes to a public registry. Three layers each hold this on their own:

1. An invalid configuration refuses every step that reads it.
2. `publish-packages` publishes only to the destinations its `destinations` input names, which the install command
   rendered into the workflow from the configuration, and refuses unless the configuration lists exactly those. A
   project that loses its `publishing`, or its `dev-workflows.json`, reads the public defaults, which the workflow's
   destinations don't match, and the release check's comparison with the template names the difference first. A
   project that uses the defaults on purpose renders them, and publishes as before. Nothing rendered stands behind the
   fill's destination, so the fill publishes only by a `dev-workflows.json` that gives `publishing`, and refuses a
   configuration commit that would read as the defaults.
3. A project that publishes nowhere public holds no credential for a public registry, and no trusted publisher names
   it.

npm's public access is requested only from `https://registry.npmjs.org/`. Elsewhere, the registry's own rule applies;
on GitHub Packages a new package is private.

## Permissions

The release's publishing job gets `contents: write` and `actions: read`, the last to read gate records, with
`id-token: write` and `packages: write` where [the configuration switches them on](#what-the-configuration-switches).
The fill gets `contents: read`, `actions: read`, `id-token: write` and `packages: write`. Both run in the project's
environment, `release.environment`. Only nuget.org and the npm registry are offered the job's OIDC token, for their
trusted publishing. Reading the environment's deployment rules takes no permission beyond these.

## Compatibility

What a project changes to take the release that brings this design:

- **Nothing about destinations, where it keeps nuget.org and the npm registry:** without `publishing`, it publishes
  there as before.
- **Its release workflow becomes the template.** It gives the template's values in `dev-workflows.json`'s `release`,
  and the install command writes `release.yml`. A step its release workflow ran beyond checking and publishing moves to
  a workflow of its own.
- **A project that publishes packages runs its publishing jobs in an environment,** which `release.environment` names
  and whose deployment rules admit only the default branch and release tags. It creates the environment with those
  rules before its first release, which the release check refuses otherwise. A trusted-publishing policy that names an
  environment keeps that name.
- **A job timeout its release workflow set** becomes `release.timeoutMinutes`, which the template renders on each job.
- **A project that lints its workflows with actionlint** ignores the diagnostic on the template's `queue: max`, as the
  README's release workflow section sets out.
- **`publish-packages` takes `destinations`,** or `destination` in the fill, in place of `nuget-source`,
  `npm-registry`, `nuget-api-key` and `nuget-symbols`. The template gives it, and the separate publication check is
  gone into it.
- **A project with an older line on the npm registry** sets its trusted publisher to allow `npm dist-tag`.
- **A Dev-Workflows release before the one that brings this design** refuses `publishing`, as one before
  `1.0.0-rc.3` refuses `packageVersioning`.

## Turned down

- **The fill reading its configuration from the default branch:** the default branch lacks a new destination until the
  release that adds it reaches that branch.
- **Running the fill from the candidate's workflow:** it would run the candidate's own code with publishing rights.
- **One token for every destination, or a generic address-and-token pair:** this sends the GitHub token to any
  registry, or misses forms a registry needs.
- **A NuGet key scoped to the configured address's path:** a server's publish resource can sit under another path than
  its service index, so a legitimate push would be refused.
- **Checking a version by its listing alone:** this misses a destination that holds different contents under the same
  version.
- **Relying on the next release to catch a missing publication check:** the next release may never catch it. It may
  publish every package again, or never come.
- **One shared temporary tag:** two publications would remove it from each other.
- **A temporary tag for each run attempt:** telling a finished attempt's tag from a running one's takes GitHub's API,
  and a version's own tag needs neither.
- **A release workflow that Dev-Workflows calls as a reusable workflow:** nuget.org's trusted publishing reads the
  called workflow's identity, its `job_workflow_ref`, so a policy would have to name Dev-Workflows' workflow rather
  than the project's.
- **Reading the release workflow's YAML,** with a reader of Dev-Workflows' own or a library: the template holds the
  same guarantees by comparison, with no parser to maintain or to install in each release.
- **A publication check the workflow runs as a step of its own:** a step can be left out or skipped, and the check
  inside `publish-packages` can't.
- **Checking the job's environment through its OIDC token:** the template already fixes the declaration, the
  environment's rules enforce what it admits, and a project without trusted publishing would need a token for it.
- **GitHub's default concurrency:** it cancels a waiting publication when a third arrives.
- **One job timeout the template fixes:** a lookup can wait an hour for a package's listing, so no one limit fits
  every project's releases.
- **Stating the environment's deployment rules without checking them:** GitHub creates a missing environment with no
  rules on the first run that names it, and a rule that admits another branch hands its credentials to that branch.
