# Requests

The requests other projects filed with Dev Workflows, as [Requests](docs/requests.md) sets out, newest first: each
under Dev Workflows' number, with what was needed and the release that answers it.

## 1. `actions/reach` counts from the commit a run checks

*Answered in `1.0.0-preview.9`*

- **Needed:** a scheduled run runs the default branch's workflow, so the commit GitHub gives it is the default
  branch's tip, while a project's nightly run checks `dev`'s. `actions/reach` counted from the run's own commit, so a
  nightly run couldn't count `dev`'s change from `dev`'s last pass.
- **Answer:** `actions/reach` takes the commit and the ref a run checks, as its `commit` and `ref` inputs, the run's
  own by default. A run that checks another commit records it, and a later run counts from the commit the last
  passing run checked, as [What CI runs, and when](docs/verification.md#a-schedule-runs-where-its-branch-moved) sets
  out.
