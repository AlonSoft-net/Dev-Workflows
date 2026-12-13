# Features status

Where Dev-Workflows stands: each feature under way, with its state and the work that remains, and the decisions open.
The [README](../README.md) states each released feature, and the [changelog](../CHANGELOG.md) what each release
changed.

## Features under way

| Feature | Stated in | State | Work that remains |
| --- | --- | --- | --- |
| The documents' check of Mermaid diagrams, and its reading of code blocks through Markdig | `Test-DocumentDiagram` and `Test-DocumentLink` in [The tooling](../README.md#the-tooling), and [`actions/documents`](../actions/documents/action.yml) | On `dev`, for `1.0.0-preview.26` | The candidate's pre-tests, as [Pre-testing the documents' check](#pre-testing-the-documents-check) sets out |

## Pre-testing the documents' check

Once the maintainer starts `1.0.0-preview.26`, the known consumers that run the documents' check test its candidate
the way each takes Dev-Workflows' releases, as [Pre-testing a candidate](requests.md#pre-testing-a-candidate) sets
out. They're found when the release starts, as [Filing a request](requests.md#filing-a-request) sets out, and their
pre-tests together cover each of these scenarios:

| Scenario | Verified |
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

## Decisions open

None.
