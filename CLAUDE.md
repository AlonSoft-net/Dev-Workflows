# Dev-Workflows

Dev-Workflows follows its own rules from this working tree, rather than from a release:

@instructions/project.md

- **The skills are this working tree's,** in `.claude/skills/`.
- **The rules' links name the release being made.** Read the documents they name in this working tree.
- **Import the tooling from this working tree:**

  ```powershell
  Import-Module ./modules/Dev-Workflows.psd1
  ```

- **Land an integration branch with the gate's documents settings,** so a landing past the roadmap's commits checks
  the links and the standard as the gate does:

  ```powershell
  Complete-IntegrationBranch -Name <name> -Workflow ci.yml -Release "v$((Get-Content VERSION -Raw).Trim())" -PinnedPath instructions/project.md, instructions/machine.md, .claude/skills, .claude/agents -Exclude .git, .sandbox, node_modules, templates
  ```

- **The candidate, release, install and cleanup commands run from a released checkout** in the machine's
  Dev-Workflows home, so what's being changed can't change what they do.
