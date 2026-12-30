# Fast and full gates design

It carries out [the decision](../decisions.md#dev-workflows-gate-splits-into-a-fast-gate-and-a-full-gate-in-100-rc7)
that Dev-Workflows' gate splits into a fast gate and a full gate, and it's written for whoever builds it in
`1.0.0-rc.7`.

`./build.ps1` runs the fast gate: every case but the full tier's. `Invoke-AffectedSet` works out the parts and the
groups a change reaches and passes them through `-Selection`, so the groups run beside the parts.
`./build.ps1 -Gate Full` runs every case. CI runs the full gate on its triggers, and a push runs the fast gate first.

## Concepts

- **The full tier** is every case whose median time alone, over the measurement's runs, is 20 seconds or more. Those
  are the cases that each run a command or a pipeline end to end. A case joins or leaves the tier by that rule.
- **A full-tier group** is a set of those cases that read the same inputs, named by patterns of their names, as the
  gate's shares are named, with the paths whose change reaches it. The groups:

  | Group | Part | Its cases |
  | --- | --- | --- |
  | `Upgrade` | Modules | The upgrade command's cases and the pre-test cases, which both run `modules/Upgrade.psm1` |
  | `Leftover` | Modules | The slow `Remove-Leftover` cases |
  | `Landing` | Modules | An integration branch's landing |
  | `ReleasePass` | Modules | The release pass |
  | `ReleasePipeline` | Actions | The release pipeline's cases, of one package and of several, and the release check's slow cases |
  | `Reach` | Actions | A push's reach |
  | `Comparison` | Actions | The comparison pass |
  | `Sync` | Commands | The automation sync |
  | `ReleaseCommand` | Commands | The release command's and the candidate's cases |
- **The fast gate** runs every other case of every part, and the groups a change reaches. It runs before every push.
- **The full gate** runs every case. It runs in CI and wherever a run asks for it.

## Behavior and constraints

### The gate's command

- **`build.ps1` names the full tier,** each group by name and by the patterns of its cases' names, beside the
  shares it names now.
- **`-Gate Fast`, the default,** runs each part with its full-tier cases left out. `-Group <names>` adds the groups
  given by hand, and `-Selection`, which the affected set passes, names the parts and the groups together.
- **`-Gate Full`** runs every case of every part, each group as a share of its part beside the part's other shares.
- **A pattern of the full tier that names no case fails the gate,** as a share's pattern does, named once however many
  shares leave it out.
- **`-Gate`, `-Part` and `-Group` take their names as written,** and a name given twice runs once.
- **`tests/Commands.Tests.ps1` and `tests/Build.Tests.ps1` take `-Case`, `-Except` and `-List`,** as the other test
  files do, so a group or the fast gate can leave their cases in or out.

### The check map

- **`.config/checks.json` keeps one check, `Gate`,** the fast gate, whose items are its parts and the full tier's
  groups. Its select command gives the parts and the groups a change reaches, each with its own digest, and
  `build.ps1 -Selection` places each name it's given as a part or a group, so the groups run beside the parts in one
  run.
- **`-Selection` decides the run wherever it's given,** whatever `-Gate` says: each part it names runs its cases
  outside the full tier, and each group it names runs beside them. The check passes `-Gate Full`, so a run of it
  whole, as on a change to its own entry of the map, which gives no selection, runs every case.
- **The select command names each group's inputs:** every file its cases read of the repository through what they
  run, the modules, the actions' scripts, the commands and the templates, and the test file that holds its cases.
  - Every module that a module, an action or a command it names imports, and each file one of them reads beside
    itself, reaches the group too.
  - An action or a command imports the whole manifest, so every module reaches a group whose cases run one.
  - The upgrade group, for example, is reached by `modules/Upgrade.psm1`, the modules it imports, the Mermaid parser
    `modules/Documents.psm1` reads, and `tests/Modules.Tests.ps1`.
- **A path no full-tier case reads reaches no group:** the documents for people, the gate's own files and its other
  parts' cases, and the actions and the scripts no group's cases run. The select command names each.
- **A path neither names reaches every group,** so a missing input widens the run rather than skipping a check.
- **Each group's pass is kept with a digest of its inputs,** through the machinery that already counts an earlier
  pass, so a later commit that changes none of them counts that pass.

### When each gate runs

| Occasion | What runs |
| --- | --- |
| A change before `dev` moves to it | Integration: the affected set of its tip, the fast gate's parts and the full tier's groups the change reaches, through `Complete-Landing` |
| An agent's change on its branch | The inner loop and the targeted checks of its items, since integration runs the combined set |
| A candidate, the nightly run where `dev` moved, a dispatch and the SDK taker's branch | The full gate, every job, in CI |
| An outside contributor's pull request | The fast gate, in CI, since nobody ran its gate before it: `checks.yml` takes the gate as an input |

The fast gate's estimate is 130 to 150 seconds at the load the measurement saw, the other cases' 789 seconds across
six PowerShells, and close to two minutes with less contention.

## Failure cases

- **A group whose inputs are named too narrowly** lets a change past the fast gate, and CI's full gate catches it.
  A path no group names reaches every group, which bounds it.
- **A full-tier pattern that names no case,** after a case is renamed, fails the gate, naming the pattern.
- **A group's case that fails** fails the fast gate where the change reaches the group, and the full gate always.

## Compatibility and migration

The gates are Dev-Workflows' own, so no project changes. `./build.ps1` with no argument runs less than it ran, and
`-Gate Full` runs what it ran. The README's gate section, the decision record and
[the gates](../verification.md#the-gates) keep stating a project's two gates.

## Turned down

- **One gate, every case on every push,** at 425 to 445 seconds beside other projects' runs, past the five-minute
  budget.
- **An empty git template for the tests' repositories:** about 8% faster to make one, inside the spread of paired
  runs.
- **The fast gate's Commands and Build divided into shares:** neither is the fast gate's longest path in any run. The
  full gate runs each group as a share of its part, Commands' among them.
- **The upgrade command's refusal scenarios rewritten against stand-in restore graphs now:** a large change with a
  risk to coverage, for the full tier alone.

## Verification

- **The map:** a change to `modules/Upgrade.psm1` reaches the upgrade group, a change to a path no group names
  reaches every group, and a change to a document reaches none. A group names every file its cases join to the
  checkout's root, each action whose steps they read, and what each script that reaches it joins to its own folder or
  imports.
- **The gates:** `-Gate Full` runs every case, the fast gate's and the full tier's together, and a renamed case fails
  the pattern that named it.
- **The time:** paired runs of the fast gate against the gate at the commit before, under comparable load, giving
  the wall time, the cumulative time and the longest cases of each.
