# Publishing implementation plan

The steps that build the [publishing design](publishing-design.md) into `1.0.0-rc.3`, and the
[trial repository](trial-repository-design.md) that proves it, what landed at each, where the work departed from the
designs, and what's open. Each step lands on `dev` once its checks pass, and the plan retires once the last one has.

## Steps

1. **The designs and this plan,** written before the first change that builds them. Done.
2. **The configuration:** one function reads and validates `publishing`, and every step that reads it refuses an
   invalid one. `publish-packages` takes its destination as `nuget-source` or `npm-registry`, refuses one the
   configuration doesn't list, and refuses `npm`, naming its replacement. Done. It reads the configuration from the
   checkout, or from `configuration-commit` without checking it out, and refuses a workspace that isn't the top of a
   checkout, so a job that checked nothing out can't pass for one without a configuration. The README and the
   changelog state `publishing`, these inputs, the checkout they need and the migration from `npm` once a release
   publishes to a configured destination, as request 16's lines waited until `individual` worked through a release.
3. **Credentials:** the kinds of registry and the one resolver, `publish-packages`' `registry-credentials` and
   `github-token` inputs, a NuGet push key sent only to the publish resource the destination's own service index names,
   and npm's temporary `.npmrc`, proven against stand-in servers that record the headers each address received. Done.
   A read follows each redirect itself, resolving the credential for each address it's sent to, and a push is never
   redirected. The tests' stand-ins take the place of `Invoke-RestMethod` and `Invoke-WebRequest` rather than of a
   server, recording each address with its headers and refusing a request that would let the cmdlet follow a redirect.
   A probe against a listener on Windows and Linux showed that, with redirects off, both cmdlets send one request and
   hand the redirect back. The trial's registries prove it against servers.
4. **Every package at every destination:** the content check, in `publish-packages`, which skips a matching version
   and refuses a different one, in the release check, for each carried-forward package at every destination, and in
   the publication check, `actions/publication-check`. The module's comparison has landed: a NuGet package is
   downloaded through the lookup's redirects and credentials, and an npm tarball only where the registry gives no
   SHA-512 integrity. A probe of a public package that its author signed and nuget.org countersigned found nuget.org's
   copy differs from the author's file in `.signature.p7s` alone. `publish-packages` compares each package's copy at
   its destination, nuget.org's and the npm registry's included, before anything is pushed, and refuses the run before
   any push where a copy differs, under `-WhatIf` alike. A push or a publish the destination answers as a duplicate is
   compared once the destination lists the version, within the lookup's deadline. Symbols packages aren't compared.
   The release check compares each carried-forward package at every destination the tag's configuration lists,
   reading GitHub Packages with its `token` input and any other registry with its `registry-credentials` input, and
   its refusal of a destination that lacks one names the fill. The release workflow gives it those inputs in step 5.
   The publication check reads the release's complete set, each package the release manifest carries forward taken
   from its own release, at every destination the configuration lists or at the one destination named, and names
   every package a destination lacks or holds with other content. Its configuration is read by the same function
   `publish-packages` reads it with. Done. It landed as an action of its own, which step 5 moves into
   `publish-packages`, as the design now sets out.
5. **One step and the template:** `publish-packages` publishing to every destination and then checking them, with
   the publication check moved into it; the release workflow template, its `release` values and the parts the
   configuration switches; the install command writing it; and the one comparison, run by the release command before
   it tags, by the release check at the tag and by the fill. The README's release workflow and the changelog's
   migration are brought to it. Done. The release check and the fill read the commit the workflow calls their actions
   at from the name of the folder GitHub fetched them into, so a workflow that pins a branch or a tag is refused. The
   release command refuses a commit whose `.claude/dev-workflows.json` records no release, and also holds the
   packages to a destination for each of their ecosystems before it tags. Dev-Workflows' own release workflow is held
   to its rendering by the module's cases, so a version opened without rendering it again fails the fast gate rather
   than the release. The install command warns, and writes no workflow, where the project's `dev-workflows.json`
   gives no `release`.
6. **npm's dist-tags:** each version's temporary tag, the removal of every tag the mechanism owns on each run, the npm
   version check, and the verification after publishing. Done. `publish-packages`' setup installs npm 11.21.0 where the
   runner's npm can't change a temporary tag through trusted publishing.
7. **The fill:** the job's first step, which refuses a run off the default branch and verifies the configuration
   commit, the release's set rebuilt from its own files under either package versioning, and the publication to the
   one destination, which `publish-packages` checks. Done. `actions/fill-check` reads `candidate` from the job's
   checkout, which fetches every branch, finds the gate run of the workflow the default branch's `release` names, and
   refuses a destination the configuration commit doesn't list before it downloads anything. It saves the version's
   GitHub release files, and `publish-packages` rebuilds the whole set from them, as a release does.
8. **The trial, built locally:** the fixture, the workflows, the hosted registries' start and save scripts, and the
   scenario runner with its storage report, run in WSL against the registries in Docker. Done, without a scenario
   runner. Scripts start a series' first commit and each stage's, start and end a series' registries, and run the
   ephemeral runners. Each release goes through the candidate and release commands by hand, since the trial run before
   rc.3's candidate is the three proofs the maintainer chose.
9. **The trial, created and run:** the repository with its environment and rulesets, its $0 budget, its runners, its
   first commit and the `registry-storage` branch, and every scenario, each series' use reported. Done, cut to the
   maintainer's three proofs and the concurrency check. The remaining stages and scenarios stay with the test suite.
   Series 1, individually versioned, ran through `1.0.0-preview.4`:
   - `preview.1` published every package to GitHub Packages, and `preview.2` only the package that changed.
   - `preview.3` published Charts and Grid again through Core's exact pins.
   - `preview.4` added the trial's NuGet and npm registries. Three fills dispatched at once ran one at a time, none
     cancelled. The first put `preview.3`'s NuGet packages in the new NuGet registry, and the others found them there.
     The release then published to all four destinations, its carried-forward packages held at each.
   - The trial found that the fill lacked the credentials of a kind of destination the default branch didn't list,
     and the fix's review that npm offered the job's OIDC token to registries without trusted publishing. Both are
     fixed.
   - A commit pushed to `candidate` seconds after its own push to `dev` started no gate. The candidate command's
     pushes started it every time.
   - The series used 13 artifacts of 40 KB, ten package versions on GitHub Packages, and 92 KB of registry storage.
