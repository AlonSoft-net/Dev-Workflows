# Dev-Workflows

Dev-Workflows follows its own rules from this working tree, rather than from a release:

@instructions/project.md

- **The skills are this working tree's,** in `.claude/skills/`.
- **The rules' links name the release being made.** Read the documents they name in this working tree.
- **Import the tooling from this working tree:**

  ```powershell
  Import-Module ./modules/Dev-Workflows.psd1
  ```

- **Land a change through `Complete-Landing`,** which runs its affected set, the gate's parts and groups the change
  reaches, in the landing's snapshot. Name the records the change needs, a review for a batch reviewed before it lands:

  ```powershell
  Complete-Landing -Require Review
  ```

- **The candidate, release, install and cleanup commands run from a released checkout** in the machine's
  Dev-Workflows home, so what's being changed can't change what they do.
- **A candidate is released on Dev-Workflows' own gate.** Dev-Workflows takes other projects' requests, and builds and
  verifies each one itself: no other project or its session pre-tests a candidate, and no release waits on one. The
  gate holds a test of each way a project uses Dev-Workflows, and a defect a project meets after a release becomes
  such a test in the fix that answers it.
