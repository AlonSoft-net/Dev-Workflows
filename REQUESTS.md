# Requests

The requests other projects filed with Dev Workflows, as [Requests](docs/requests.md) sets out, newest first: each
under Dev Workflows' number, with what was needed and the release that answers it.

## 2. The documents' check is shared tooling

*Answered in `1.0.0-preview.9`*

- **Needed:** the check that every document's links and anchors resolve lived in Dev Workflows' own gate, so each
  project that wanted it ported it.
- **Answer:** the module's `Test-DocumentLink` checks every Markdown document's relative links and anchors, and its
  links into the repository at a release, and [`actions/documents`](actions/documents/action.yml) runs it in CI
  without the module. Dev Workflows' own gate uses it.

## 1. `actions/reach` counts from the commit a run checks

*Asked by two projects, and answered in `1.0.0-preview.9`*

- **Needed:** a scheduled run runs the default branch's workflow, so the commit GitHub gives it is the default
  branch's tip, while a project's nightly run checks `dev`'s. `actions/reach` counted from the run's own commit, so a
  nightly run couldn't count `dev`'s change from `dev`'s last pass.
- **Answer:** `actions/reach` takes the commit and the ref a run checks, as its `commit` and `ref` inputs, the run's
  own by default. A run that checks another commit records it, and a later run counts from the commit the last
  passing run checked, as [What CI runs, and when](docs/verification.md#a-schedule-runs-where-its-branch-moved) sets
  out.
