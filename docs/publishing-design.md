# Publishing design

Where a project's packages are published, how each destination gets its own credential, and how a release proves
every package is at every destination. It's written for whoever builds or changes the release tooling, and for a
project that adds a destination. Its [implementation plan](publishing-implementation-plan.md) says where building it
stands, and the [trial repository](trial-repository-design.md) proves it end to end.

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

One function in the module reads it, as it reads `packageVersioning`. The release command, `release-check`,
`publish-packages`, the publication check and [the fill](#filling-a-destination) all use it. A NuGet destination's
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

That check runs at three points:

1. **The release check,** before anything is published. Each package the release carries forward must be at every
   destination the tag's configuration lists, with the right content.
2. **`publish-packages`.** A version the destination already holds is skipped where its content matches. It's refused
   where the content differs, naming the destination, the package and the version.
3. **The publication check,** `actions/publication-check`, the last step of the job that publishes.
   - It reads the configuration and the release's complete set of packages, published and carried forward.
   - It checks every package at every destination.
   - It fails on a destination the workflow left out, naming every package that destination lacks.

## The release workflow's shape is checked

A release never reports success without the publication check. A shared function reads the release workflow's text,
as the release command does for the release check's inputs. It refuses unless all of these hold:

- **The publication check runs after every publication.** It's a step of the job that runs every `publish-packages`
  step, placed after the last of them.
- **Nothing can skip the check or let it fail quietly.**
  - Neither the check nor its job carries `continue-on-error`.
  - The check carries no `if`.
  - The job's own `if` may only choose its trigger: a release tag's push or the fill's dispatch.
- **The job is serialized.** It declares the concurrency group that [npm's dist-tags](#npms-dist-tags) require.
- **The fill job is protected.** It runs in the `publish` environment that
  [Filling a destination](#filling-a-destination) requires.

Two points run that function:

1. **The release command,** on the workflow at the commit being released, before it tags anything.
2. **The release check,** on the workflow at the tag, in the release run itself, so a tag pushed by hand is held too.

A failure names the workflow, the job, and the missing or misplaced step. When the publication check itself fails, the
job fails, and so does the workflow.

## npm's dist-tags

Every npm publication keeps a newer dist-tag where it is. Before publishing a version, `publish-packages` reads the
package's dist-tags at the destination:

- **The stage's tag is absent, or names an older version:** the version is published under the stage's tag.
- **The stage's tag names a newer version:** the version is published under a temporary tag that belongs to the run
  attempt, `dev-workflows-publish-<run id>-<attempt>`. The run removes that tag once the version is published.

Four things keep this safe while other publications run:

- **Publications are serialized.**
  - Every job that publishes, the release's and the fill's, declares the concurrency group `dev-workflows-publish`
    with `queue: max`.
  - A project's publications then run one at a time, and each waits its turn.
  - GitHub's default cancels a waiting run when another arrives, so the workflow check refuses a group without
    `queue: max`.
- **Each decision reads fresh tags.** The dist-tags are read inside the serialized job, just before each version is
  published. No decision rests on tags another publication has since changed.
- **A run removes its own tag, and another attempt's only once that attempt has completed.**
  - The tag names the run and the attempt that made it.
  - A tag another attempt left is removed only once GitHub reports that attempt completed, read from the run attempt
    itself, `GET /repos/{owner}/{repo}/actions/runs/{run_id}/attempts/{attempt_number}`.
  - A rerun keeps its run's ID with a new attempt number, so its earlier attempt's tag is removed once that attempt
    has completed, and is never mistaken for the current attempt's.
- **The result is verified.**
  - After publishing, the run reads the dist-tags again.
  - The stage's tag must name the version it published there, or the newer version it found, unchanged.
  - Its own temporary tag must be gone.
  - Any other result fails the publication, naming each tag.

Trusted publishing on the npm registry has two requirements for the temporary tag:

- Removing a tag through trusted publishing needs npm 11.21.0 or later, or 12.2.0 or later on npm 12.
- The package's trusted publisher has to allow `npm dist-tag`, which is off by default.

How the design handles them:

- Only a publication under a temporary tag needs either. Publishing a project's newest version needs neither.
- `publish-packages` checks the npm version before it publishes under a temporary tag. It refuses an older npm, naming
  the version needed.
- Where the permission is off, the version is still published and the newer tag is left untouched. Removing the
  temporary tag then fails the run, naming the setting. The first run after the setting is turned on removes the tag.

## Filling a destination

A release whose configuration adds a destination refuses until every package it carries forward is there. The fill
puts them there: the `fill` job of the project's release workflow, started by `workflow_dispatch`. It takes three
inputs:

| Input | What it is | What's checked |
| --- | --- | --- |
| `version` | The released version that supplies the packages | Its tag and GitHub release exist, and no upload is left unfinished |
| `configuration-commit` | The full SHA of the candidate commit that supplies the configuration | It's on `candidate`, and its full gate passed, found the way the release check finds a tag's |
| `destination` | The address to fill | The commit's configuration lists it, for its ecosystem |

**It runs only from the default branch.** GitHub lets a dispatched workflow run on any branch or tag that holds it.
Two things keep the fill on the default branch, and one limit remains:

- **The fill's first step refuses a run anywhere else:** a run that isn't a `workflow_dispatch`, or whose ref, as the
  event names it, isn't the repository's default branch.
- **The credentials are kept to the default branch and release tags.**
  - The fill job runs in a GitHub environment, `publish`, whose deployment rules admit only the default branch and
    release tags.
  - A release job that publishes with that environment's credentials runs in it too.
  - The secrets for registries other than the public ones belong to that environment, and nuget.org's and npm's
    trusted publishers can name it as well.
  - A run anywhere else gets none of them.
- **The limit:** `GITHUB_TOKEN`'s `packages: write` isn't held by an environment. Any workflow pushed by someone with
  write access can ask for it.

**It reads the configuration from one verified commit:**

1. **The fill's first step verifies the commit** and gives its SHA as an output.
2. **`publish-packages` and the publication check take that output** as their `configuration-commit` input. They read
   `dev-workflows.json` at that commit with `git show`; nothing from the commit is checked out or run. In a release,
   both read the tag's configuration instead.

**It rebuilds the named release's complete set of packages,** according to how that release versioned them, as its
tag's configuration says:

- **Individual:** the release has a release manifest attached, checked by its digests. The manifest lists each
  package, its version and the release that published it. Each file comes from that release, checked by that release's
  digests.
- **Single:** the release attaches every package at its own version and has no release manifest. The set is the
  release's package attachments, checked by its digests.

The files are the released ones, byte for byte. Nothing is built or packed again.

**It publishes to the named destination alone,** through `publish-packages`, and then runs the publication check for
that destination.

- It reports each package as already there, published, or refused.
- A fill that stops halfway is run again with the same inputs. It skips what's already in place, each package checked
  by its content, and goes on.

Before a project adds a destination, its default branch has to use a Dev-Workflows release that has the fill. The
release check's refusal names the fill and that requirement.

## Failing closed

A missing or invalid configuration never publishes to a public registry. Three layers each hold this on their own:

1. An invalid configuration refuses every step that reads it.
2. `publish-packages` publishes only to the destination its inputs name, `nuget-source` or `npm-registry`, and refuses
   one the configuration doesn't list. A project that loses its `dev-workflows.json` reads the public defaults, which
   inputs naming another destination don't match.
3. A project that publishes nowhere public holds no credential for a public registry, and no trusted publisher names
   it.

npm's public access is requested only from `https://registry.npmjs.org/`. Elsewhere, the registry's own rule applies;
on GitHub Packages a new package is private.

## Permissions

The job that publishes gets `contents: write`, `packages: write` and `actions: read`, the last to read run attempts
and gate records. It runs in the `publish` environment where the project has one.

## Compatibility

What a project changes to take the release that brings this design:

- **Nothing about destinations, where it keeps nuget.org and the npm registry and publishes only its newest line.**
  Without `publishing`, it publishes as before. The release workflow's shape, in the next point, still has to hold.
- **The release workflow** needs the publication check as the last step of the publishing job, and the concurrency
  group with `queue: max`. The release command refuses a workflow without them, naming each, and the changelog says
  how to migrate.
- **A project that adds a destination** also needs the fill job, in a `publish` environment it creates for the
  default branch and its release tags.
- **`publish-packages`' input** `npm: 'true'` becomes `npm-registry: https://registry.npmjs.org/`. The action refuses
  `npm`, naming the replacement.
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
  publish every package again, use single versioning, or never come.
- **One shared temporary tag:** two publications would remove it from each other.
- **A leftover tag's run read without its attempt:** a rerun keeps its run's ID, so the run's state doesn't say
  whether the attempt that made the tag has ended.
- **GitHub's default concurrency:** it cancels a waiting publication when a third arrives.
