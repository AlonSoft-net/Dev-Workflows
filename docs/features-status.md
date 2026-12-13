# Features status

Where Dev-Workflows stands: each feature under way, with its state and the work that remains, the work outstanding
beside the features, and the decisions open. The [README](../README.md) states each released feature, and the
[changelog](../CHANGELOG.md) what each release changed.

## Features under way

| Feature | Stated in | State | Work that remains |
| --- | --- | --- | --- |
| The documents' check of Mermaid diagrams, and its reading of code blocks through Markdig | `Test-DocumentDiagram` and `Test-DocumentLink` in [The tooling](../README.md#the-tooling), and [`actions/documents`](../actions/documents/action.yml) | On `dev`, for `1.0.0-preview.26` | The candidate's pre-tests, as [Pre-testing the documents' check](#pre-testing-the-documents-check) sets out |
| The documents, the project and machine rules and the skills rewritten to read more easily, with every rule kept | Every document, `instructions/` and the skills, and the README's [How it fits together](../README.md#how-it-fits-together) | On `dev`, for `1.0.0-preview.26` | The candidate's check of its machine rules, as [Pre-testing the machine rules](#pre-testing-the-machine-rules) sets out; the [decisions open](#decisions-open) |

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

- **A case for the release check's path for a long-term line's patch,** for `1.0.0-preview.26`. No project has cut a
  long-term line yet, and nothing tests that path of the release check. The case shows three things:
  - a valid patch on its line's branch passes without its commit on `main`;
  - a full gate that passed on `candidate` alone doesn't satisfy it;
  - a patch whose commit its line's branch doesn't hold is refused.

## Decisions open

- **The fast gate's clause "where a change reaches everything".** [The gates](verification.md#the-gates) says the
  fast gate "runs before every push, where a change reaches everything, and every commit passes it". Read one way,
  it runs before a push only where the change reaches everything. But every commit passes it, and the affected set of
  a change that reaches everything is the full gate. Proposal: drop the clause, so the fast gate runs before every
  push.
- **"Say what a thing can do where the code allows either"** in the `dev-workflows-documenting` skill's doc comments
  reads two ways. Proposal: "Where the code allows two cases, such as an optional parameter, say what the member
  does in each: "the entries the menu renders, where any are given", never the general case alone." The maintainer
  confirms the intent first.
- **The scope of "Never write … a clause about conditions or defaults"** in the same skill. The sentence leaves open
  whether the ban covers only a summary or every comment, while an inline comment may state a constraint the code
  can't express. Proposal: a summary only, written "a clause about conditions or defaults, in a summary", with the
  bullet turned into a list.
- **"CI runs on four occasions, and nothing else starts it"** in
  [What CI runs, and when](verification.md#what-ci-runs-and-when). The same section and the workflows start three
  more runs: an outside contributor's pull request runs the fast gate, a check whose input changes outside the
  repository keeps a schedule of its own, and the release workflow runs the release check on a tag's push. Proposal: "The full gate runs in CI on four occasions alone", with the other
  runs listed after it, and the project rules' CI bullet worded the same way.
