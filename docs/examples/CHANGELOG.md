# Changelog

[Roadmap](roadmap.md) · [Decisions](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/DECISIONS.md) · [Earlier releases](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/CHANGELOG.md#100-rc1)

## `1.0.0-rc.3`

*Unreleased*

Projects can opt into individual package versions. Check the command and publishing changes below before upgrading.

### Breaking changes

- **Security · Command credentials.** Project commands no longer inherit `TIP_TOKEN` from `actions/tip-build` or `GH_TOKEN` from `actions/release-check`.
  - **Migration** — If a command relied on either variable, supply its own credential through the workflow. [Command behavior](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/README.md#the-checks)
- **Existing GitHub releases.** Before changing a release, `actions/release-packages` checks every attachment. It keeps files with the expected name and digest. Unexpected files, digest mismatches and unfinished uploads stop the run.
  - **Migration** — Review the reported attachment, preserve any file you need, remove the conflicting or unfinished upload and rerun the release.
- **Release note markers.** With either versioning mode, `actions/release-packages` replaces only the notes between `<!-- dev-workflows:notes -->` and `<!-- /dev-workflows:notes -->`. It keeps handwritten text outside the markers and treats unmarked notes from earlier releases as handwritten.
  - **Migration** — If notes already use `dev-workflows:notes`, keep exactly one start marker and one end marker around the generated text. Remove other uses of the marker name.

### Security

- **Package verification.** `actions/publish-packages` and `actions/release-packages` check every file in the package directory against its recorded digest and exact name, including case. This covers hidden files and subdirectories. An unlisted package stops the run. Verified hidden packages are published too.

### Added features

#### Individual package versions

- **Publish only changed packages.** Set `"packageVersioning": "individual"` in [`dev-workflows.json`](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/README.md#a-projects-dev-workflowsjson) to publish changed packages at the product version. Unchanged packages keep their published versions. Omitting the setting or choosing `single` keeps the existing behavior. [Request 16](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/REQUESTS.md#16-a-release-publishes-only-the-packages-that-changed)
- **Release manifest.** `actions/comparison-pass` selects package versions during packing. `actions/release-manifest` writes every version and the baseline used to select it. If that baseline changes before attachment, the release command, `actions/release-check` and `actions/release-packages` stop the release. Rerun the candidate’s full gate.
- **Workflow integration.** `actions/release-check` verifies the release against its manifest. Pass its `versioning` output to the `versioning` input of `actions/release-packages`. Under individual versioning the release notes list the packages published.
- **Consumer tools.** `Update-ProductRelease` updates references, `Test-PackageResolution` checks what the last restore actually resolved and `New-CandidateFeed` prepares a local feed for consumer testing. [Individual package versions](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/README.md#individual-package-versions)

### Changed behavior

- **Registry lookups.** The release command, `actions/release-check` and `actions/publish-packages` retry network failures, timeouts, server errors and rate limits. A response must start within 30 seconds. On PowerShell 7.4 or later the same limit applies to pauses during the response.
- **Carried-forward packages.** If the registry has yet to list an expected version, `actions/release-check` retries for up to ten minutes. A failed lookup identifies the registry, package and version.

### Fixed issues

#### Workflow commands and errors

- **Skipped checks.** An `exit` inside `version-command` or `pack-command` can no longer end an action successfully before it runs its checks. A failing final native command fails the action. `actions/tip-build`, `actions/gate-record` and `actions/release-check` run project commands in separate PowerShell processes outside the action’s strict mode.
- **Registry errors.** The release command and `actions/publish-packages` report the registry’s actual error when it cannot be reached.
- **Unreadable packages.** The release command, `actions/publish-packages`, `actions/tip-build` and `actions/release-check` identify the file that could not be read.

#### Local development

- **Nested heavy runs.** A script started through `Invoke-HeavyRun` reuses the outer slot in the same PowerShell runspace. Import this release’s module before starting the outer run. If the outer run uses an older module, the nested run still takes a second slot. [Run slots](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/README.md#the-tooling)
- **Relative slot paths.** `Enter-RunSlot` and `Get-RunSlot` now resolve relative paths from PowerShell’s current location. This prevents indefinite waits and false reports that a free slot is occupied.
- **Diagram checks.** `Test-DocumentDiagram` installs the Mermaid parser in place, one installation at a time. Concurrent checks share the installation, and a scanner or indexer holding a new file no longer breaks it.
- **Visible runs.** `Start-VisibleRun` uses UTF-8 for input and output. Characters such as check marks survive in both the window and the log regardless of the console code page.

## `1.0.0-rc.2`

*December 16, 2026*

### Security

- **`SECURITY.md` says how to report a vulnerability privately,** through the repository's Security tab.

### Added features

- **Dev-Workflows is licensed under the Apache License 2.0,** and so is every earlier release.
- **The candidate command and the release command run none of the git hooks the project's clone configures,** its
  fsmonitor hook included.

### Work

| # | Work | Proposal | Model time |
| ---: | --- | --- | ---: |
| 2 | A license, a security policy and release commands without hooks | | 3.0 h |
| | **Total** | | **3.0 h** |
