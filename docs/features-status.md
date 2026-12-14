# Features status

Where Dev-Workflows stands: each feature under way, with its state and the work that remains, the work outstanding
beside the features, and the decisions open. The [README](../README.md) states each released feature, and the
[changelog](../CHANGELOG.md) what each release changed.

## Features under way

| Feature | Stated in | State | Work that remains |
| --- | --- | --- | --- |
| The documents' check of Mermaid diagrams, and its reading of code blocks through Markdig | `Test-DocumentDiagram` and `Test-DocumentLink` in [The tooling](../README.md#the-tooling), and [`actions/documents`](../actions/documents/action.yml) | On `dev`, for `1.0.0-preview.26` | The candidate's pre-tests, as [Pre-testing the documents' check](#pre-testing-the-documents-check) sets out |
| The documents, the project and machine rules and the skills rewritten to read more easily, with every rule kept | Every document, `instructions/` and the skills, and the README's [How it fits together](../README.md#how-it-fits-together) | On `dev`, for `1.0.0-preview.26` | The candidate's check of its machine rules, as [Pre-testing the machine rules](#pre-testing-the-machine-rules) sets out |

## Pre-testing the documents' check

Once the maintainer starts `1.0.0-preview.26`, the known consumers that run the documents' check test its candidate
the way each takes Dev-Workflows' releases, as [Pre-testing a candidate](requests.md#pre-testing-a-candidate) sets
out. They're found when the release starts, as [Filing a request](requests.md#filing-a-request) sets out, and their
pre-tests together cover each of these scenarios:

| Scenario | Expected result |
| --- | --- |
| A workflow that calls `actions/documents`, in a project whose documents hold a diagram | Each diagram is found and parsed |
| A workflow that calls `actions/documents`, in a project whose documents hold none | The check passes, and installs no parser |
| A local build that calls the module's check, in a project whose documents hold a diagram | The links and each diagram are checked |
| A local build that calls the module's check, in a project whose documents hold none | The check passes, and installs no parser |
| Each such project's existing documents | The documents and links checked match the release the project pins, and each difference is one the changelog names, such as a link in a code block no longer checked |

- **A build that calls only `Test-DocumentLink`** checks no diagram, so its pre-test branch also calls
  `Test-DocumentDiagram` and confirms it finds each diagram the project holds.
- **A project whose own script checks its links,** reading a Dev-Workflows checkout only to verify its pin, runs
  none of the documents' check, and its pre-test covers none of these scenarios.
- **A build that imports `actions/DevWorkflows.psm1`,** as releases before `1.0.0-preview.19` shipped the module,
  imports `modules/Dev-Workflows.psd1` for the run, as that release's changelog entry says.

## Pre-testing the machine rules

`1.0.0-preview.26` changes what the machine rules say, so every known consumer checks its candidate, whatever it uses,
as [A change to the machine rules](requests.md#a-change-to-the-machine-rules) sets out. Each consumer stays on the
release it pins, reads the candidate's machine rules beside that release's project rules and skills, and names each
rule that conflicts.

- **The candidate's machine rules restate the same rules more plainly.** They add one item to what waits for the
  maintainer: landing an outside contributor's pull request, which
  [After asking the maintainer](permissions.md#after-asking-the-maintainer) already lists.

## Work outstanding

None.

## Decisions open

- **Dev-Workflows' own fast gate.** Its gate, `./build.ps1`, is both its fast and its full gate, as the
  [README](../README.md#dev-workflows-releases) states, so each commit's fast gate runs all of it. On December 14,
  2026, a run took about two and a half minutes on the machine: the commands' cases 76 s, the actions' 32 s, the
  module's 27 s, and the documents, the watcher and the taker 21 s together. The automation sync command's case alone
  took 25 to 60 s, by the machine's load. The gate reports each part's time. Proposal: "Dev-Workflows keeps one gate
  while a run stays under five minutes. Past that, its fast gate leaves out the longest end-to-end cases, the
  automation sync command's first, and the full gate in CI keeps them."
