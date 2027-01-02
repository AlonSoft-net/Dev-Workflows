# Dev-Workflows

Dev-Workflows sets out how a project that follows it works, whether it's a library or an application:

- how it versions, branches and releases its work;
- how it verifies a change;
- how agents work on it;
- what it records;
- how it asks another project for a change;
- how its sessions report to the maintainer;
- what a session does on its own.

A project follows one release of Dev-Workflows at a time, and states in its own documentation only what's particular
to it.

## First use

A machine takes a release from a checkout of its tag in its [Dev-Workflows home](#the-dev-workflows-home), installs
the machine rules, then installs the release's project rules in each project that follows it:

```powershell
git clone --quiet --depth 1 --branch v2.0.0-alpha.1 https://github.com/AlonSoft-net/Dev-Workflows ~/.dev-workflows/v2.0.0-alpha.1
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Install-Instructions.ps1
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Install-Instructions.ps1 -Project <project>
```

The project's `CLAUDE.md` then names the release and imports its rules, and its workflows call the release's actions,
as [Adopting a release](#adopting-a-release) sets out.

## Example

A project's session checks its documents against the documentation standard with the release's tooling:

```powershell
Import-Module ~/.dev-workflows/v2.0.0-alpha.1/modules/Dev-Workflows.psd1
(Test-DocumentStandard -Root .).Problems
```

Documents that keep the standard give no problem. Each departure is named by its document, and in one of the five
records by its line, such as `docs/decisions.md:12's entry 'Forms are checked' gives no Why, which every entry gives`.

## How it fits together

A release of Dev-Workflows carries the rules, the instructions and the tooling, and each project pins one release.
A session reads the machine rules, and in a project, that project's rules and skills. The tooling's checks run
on the machine and in CI:

```mermaid
flowchart TD
    maintainer["The maintainer"] -->|"starts each release"| release["A release: rules, instructions, tooling"]
    release -->|"newest on the machine"| machineRules["The machine rules"]
    release -->|"pinned by"| project["A project"]
    maintainer -->|"approves the work"| project
    project -.->|"pre-tests candidates, asks for changes"| release
    project -->|"installs from its release"| projectRules["The project's rules and skills"]
    machineRules --> session["A session"]
    projectRules --> session
    session -->|"on the machine"| checks["The tooling's checks"]
    project -->|"in CI"| checks
```

The maintainer approves the work and starts each release. Known consumers pre-test a candidate that changes what
they use, and ask for the changes they need, which a later release answers.

## The guiding principle

**Dev-Workflows should make managing any number of projects feel as close as possible to managing one.**

Every change to Dev-Workflows aims to reduce the effort of developing, maintaining and managing the projects that
follow it, and of developing, maintaining and managing Dev-Workflows itself. The principle guides its architecture,
its features, its automation, its documents and its rules alike, a new rule included. A change is weighed by:

- the existing work it eliminates, simplifies or automates;
- the work it adds to each project;
- the maintenance it adds to Dev-Workflows itself;
- how that effort scales as more projects follow it;
- whether less complexity reaches the same outcome.

The solution that reduces the overall workload is preferred, with correctness, quality and reliability kept.
Complexity must justify its ongoing cost, wherever that cost is incurred.

## What a release carries

| Part | What it is | How a project takes it |
| --- | --- | --- |
| [The rules](#the-rules) | The documents below | Its `CLAUDE.md` names the release it follows, and states only what's particular to the project |
| [The instructions](#the-instructions) | The machine rules every session reads, and the project rules, skills and agent definitions a project's sessions read | Its project rules, skills and agent definitions, installed in the project from the release by a command of the tooling |
| [The tooling](#the-tooling) | A PowerShell module, GitHub Actions and commands | Its workflows call the actions by the release's commit, and its scripts import the module from the release |

A project takes all three from one release, so the rules it follows, the instructions its sessions read and the
tooling that checks it agree. The machine rules come from the newest release on the machine.

## The rules

The rules are the documents below. A change reaches a release this way:

```mermaid
flowchart TD
    work["feature/*, fix/* or integration/*"] -->|"its checks pass · fast-forward"| dev["dev"]
    dev -->|"select tip · fast-forward"| candidate["candidate"]
    candidate -->|"gate and consumers' tests pass · release command"| main["main"]
    main --> tag["Signed release tag"]
    tag -->|"release checks pass"| publish["Publish packages, or deploy"]
```

A fix for a candidate lands on `dev` first, and `dev`'s tip replaces the candidate, running its gate and the
consumers' tests again. Failed publication retries the same tag.

| Document | What it sets out |
| --- | --- |
| [The development cycle](docs/development-cycle.md) | The whole cycle at a glance: each step from a change to a consumer taking its release, who acts at it, and the document that sets its rule |
| [Versions](docs/versions.md) | What carries a version, the stages a version passes through and what each promises, and how a version advances |
| [Branches](docs/branches.md) | The three permanent branches, how each change reaches `dev` as soon as it's finished, and how a candidate is stabilized |
| [Releases](docs/releases.md) | When a release is cut, and how a candidate becomes one: the release command, the tag, the checks before each step, publication or deployment, and the release record |
| [Environments](docs/environments.md) | For an application: the environments its releases climb, how a release is deployed, and its secrets, migrations, flags, lagging clients and watching |
| [Commits](docs/commits.md) | What a commit holds, how it's made, and how its message is written |
| [Verification](docs/verification.md) | What makes a check's failure mean a bug, the tiers a change is checked in and their budgets, how a change is reviewed before it lands, what a run depends on beyond the code, and how CI is watched |
| [Packages](docs/packages.md) | What a package holds, how it declares its dependencies and metadata, how it's verified and how consumers receive it, on npm and on NuGet |
| [Agents](docs/agents.md) | How several agents work on a project at once: the shared work done once, each agent's part, the machine's budget, and how their work lands |
| [Records](docs/records.md) | What a project keeps that outlives a session, the documents it writes, and the standard they're written to |
| [Requests](docs/requesting.md) | How a project asks another for a change, how the change is tested before it's published, and how the release that carries it is taken |
| [Reporting](docs/reporting.md) | How a session keeps the maintainer informed: failures at once, progress without narration, when it asks, and its report when a task ends |
| [Permissions](docs/permissions.md) | What a session does on its own, what waits for the maintainer's word, and who grants a permission |

## Adopting a release

A project adopts one release of Dev-Workflows at a time:

1. Its `CLAUDE.md` names the release and links to these documents at the release's tag, as
   `https://github.com/AlonSoft-net/Dev-Workflows/blob/<tag>/README.md`. It imports the release's project rules with
   the line `@.claude/dev-workflows/rules.md`, and keeps only what's particular to the project.
2. The release's project rules, skills and agent definitions are [installed](#installing-them) in the project. The
   machine's rules are those of the newest release any of its projects follows.
3. Its workflows call the release's [actions](#the-checks) by the release's full commit SHA, with the version in a
   comment beside it. Its scripts use the release's [tooling](#the-tooling).

A project takes a later release when it needs something in it, in a change of its own, as
[Requests](docs/requesting.md#taking-a-release) sets out. It takes the release whole, in that one change:

- its `CLAUDE.md` names the release;
- each link its documents give to these documents moves to the release's tag, except one that names its release for
  what that release did. A link in a statement of what holds now moves, such as one to the release the project follows
  or to a rule it follows, in a decision in force too. A link in an account of what happened keeps its release, such
  as one to an earlier release the project took or to a feature or a rule as that release had it, in a changelog entry
  or a decision in force alike, and so does every link of a superseded decision;
- the [install command](#installing-them) installs the release's project rules, skills and agent definitions, and
  records the release
  in the project's `.claude/dev-workflows.json`;
- every action its workflows call moves to the release's commit;
- its scripts import or run the release's tooling;
- it migrates as each [changelog](CHANGELOG.md) entry from its earlier release to this one says, its
  [`dev-workflows.json`](#a-projects-dev-workflowsjson) included.

A migration an entry gives a commit of its own, such as a workflow pushed to `dev` before the workflow that calls it,
lands before that change, while the project still pins its earlier release.

From that change on, the project runs the release's candidate, release and rulesets commands from the release's
checkout, and its rulesets move to the release's definitions. A step of an earlier release's migration that applies
rulesets, such as `1.0.0-preview.21`'s, is carried out the same way, with the release's definitions:

- **Where its `dev-workflows.json` names `rulesets`,** the [automation sync command](#set-up-automation) applies them
  at its next run, which reads `dev-workflows.json` and `.claude/dev-workflows.json` on `dev`. Where the release
  changed the definitions, the project's next release waits for that run.
- **Otherwise the project checks its rulesets** against the release's definitions with the release's
  [rulesets command](#the-rulesets-command), and applies a difference on the maintainer's word, before its next
  release.

## What a project states itself

Each project states, in its own documentation:

- the Dev-Workflows release it follows, in its `CLAUDE.md`;
- its public contract, which the stages' promises cover;
- the declaration of each of its versions;
- its fast gate and its full gate, and the workflow that runs its gate on a candidate;
- how it computes a change's affected set, the platforms it runs on and how each one's tier is run, and what its runs
  take;
- its packages: each one's id, the files it holds, the targets it supports, its feeds, the packages of its own it
  depends on, and the commands that verify it;
- the workflow that publishes a release, or for an application, its [environments](docs/environments.md#what-a-project-states)
  and how a release is deployed;
- its changelog, and the history of each contract it defines;
- the jobs of the [automation](#the-automation) it takes, in its [`dev-workflows.json`](#a-projects-dev-workflowsjson);
- where it keeps its other records: its decision record, its requests and its roadmap.

A project keeps its documents and records to [the documentation standard](docs/records.md#the-documentation-standard),
in the standard's places and shapes: its proposals, designs and plans in `docs/proposals/` whatever is decided, the
rejected ones it keeps in `docs/proposals/rejected/`, and the five records the standard sets. It starts each from
[the shared templates](docs/templates/README.md), at the release it pins, and `actions/documents` holds them to it.

## The instructions

The rules a session reads, at two scopes:

- **The machine rules hold for every session on the machine,** in every folder. They're installed at the user level,
  as `~/.claude/CLAUDE.md`, from the newest release any project on the machine follows.
- **A project's rules, skills and agent definitions are those of the release it pins.** They're installed in the
  project: the project rules as `.claude/dev-workflows/rules.md`, which the project's `CLAUDE.md` imports with the
  line `@.claude/dev-workflows/rules.md`, the skills in `.claude/skills/` and the agent definitions in
  `.claude/agents/`, beside the project's own.

No Dev-Workflows skill or agent definition is installed at the user level, since Claude Code runs a user-level skill
over a project's skill of the same name, and a user-level definition would reach a project on an earlier release. A
folder that pins no release reads the machine rules alone.

| Instruction | Scope | What it holds |
| --- | --- | --- |
| [Machine rules](instructions/machine.md) | The machine | The standing permissions, what keeps the shared machine safe, the maintainer's conventions, and where the tooling is |
| [Project rules](instructions/project.md) | A project | How a session reports, works, lands work and releases, commits, verifies, writes and works beside other agents |
| [`dev-workflows-documenting`](.claude/skills/dev-workflows-documenting/SKILL.md) | A project | How to write prose that does its one job, for its reader: documents, records, READMEs, the changelog, doc comments and instructions |
| [`dev-workflows-verifying`](.claude/skills/dev-workflows-verifying/SKILL.md) | A project | How to choose and run a change's checks, review it before it lands, write tests that fail only for a bug, isolate a failure and prove a fix |
| [`dev-workflows-orchestrating`](.claude/skills/dev-workflows-orchestrating/SKILL.md) | A project | How to split work among agents, brief them, share the machine and land their work through an integration branch |
| [`dev-workflows-requesting`](.claude/skills/dev-workflows-requesting/SKILL.md) | A project | How to ask another project for a change, answer one, pre-test a candidate and take a release |
| [`dev-workflows-delegated-agent`](.claude/agents/dev-workflows-delegated-agent.md) | A project | The agent definition a session starts a [delegated agent](docs/agents.md#the-roles) through: its model, its effort and its rules in short |
| [`dev-workflows-independent-reviewer`](.claude/agents/dev-workflows-independent-reviewer.md) | A project | The agent definition the primary session starts the [independent reviewer](docs/agents.md#the-independent-reviewer) through: its model, its effort, the tools that keep it to reading and probing, and its rules in short |

The rules themselves are the documents above, which the instructions link to at their release's tag rather than
restate. Dev-Workflows itself reads its project rules and skills from its working tree, through its own
[`CLAUDE.md`](CLAUDE.md).

### Installing them

The install command copies a release's instructions from a checkout of its tag. A machine keeps that checkout in its
[Dev-Workflows home](#the-dev-workflows-home), as `~/.dev-workflows/<tag>`. The command runs from the newest release's
checkout:

```powershell
git clone --quiet --depth 1 --branch v2.0.0-alpha.1 https://github.com/AlonSoft-net/Dev-Workflows ~/.dev-workflows/v2.0.0-alpha.1
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Install-Instructions.ps1 -WhatIf
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Install-Instructions.ps1
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Install-Instructions.ps1 -Project <project> -Release v1.0.0-preview.17
```

- **Without `-Project`,** the command installs the machine rules.
- **With `-Project`,** it installs a release's project rules, skills and agent definitions in a project: the release
  `-Release` names, or the command's own. A release from before `1.0.0-rc.4` ships no agent definitions.
- **The machine rules are the newest release's** that any project on the machine follows. They stay compatible with
  the projects following an earlier release, as [Dev-Workflows' releases](#dev-workflows-releases) sets out.
- **The command refuses a release older than the one installed,** at either scope, unless `-Force`.
- **Installing the machine rules removes the Dev-Workflows skills an earlier release installed at the user level.**
  It moves one the user changed beside its place, as its copy.
- **A project's rules carry their release's tooling:** their tooling section imports the module of that release's
  checkout. A release from before `1.0.0-preview.18` shipped its working rules for the user level. They're installed
  as the project's rules, with their tooling section written the same way.
- **A pin record in the [Dev-Workflows home](#the-dev-workflows-home) records each install:** the folder installed in
  and its release, in the home's `pins` folder. `Remove-Leftover` keeps each release checkout a pin record names.
- **`dev-workflows.json` records the install:** the release installed and the digest of each file installed. It's
  written beside the machine rules, where it also names the checkout they came from, and in the project's `.claude`
  folder, where it's committed with the files.
- **A file the user changed is kept,** and the command says so: `-Force` replaces it and keeps the user's copy beside
  it. A skill the command didn't install is left alone. A skill an earlier release installed in the project, which
  this release doesn't ship, is removed unless the user changed it.
- **Rules the user changed stop the install** before it changes anything, since the rules name the skills and the
  tooling they go with. The instructions in place stay whole, and `-Force` installs the release's rules, keeping the
  user's copy beside them.
- **The project's `CLAUDE.md` stays the project's:** the command warns where it doesn't import the rules or names
  another release.
- **With `-Project`, it writes the project's [release workflow](#the-release-workflow),** `.github/workflows/release.yml`,
  rendered from the release values of its `dev-workflows.json` where the release has the template, and the project
  has a `dev-workflows.json` or a release workflow. It warns, and leaves the file, where the project's origin isn't a
  GitHub repository or its `dev-workflows.json` gives no `release`. Its actions are called at the release's tag, or,
  with a warning, at the checkout's `HEAD` where the checkout holds no tag of its release, as a candidate's doesn't. A
  checkout that isn't a repository of its own, or holds no commit, is refused.
- **`-Path`** installs the machine rules in another folder, **`-DevWorkflowsHome`** reads the releases' checkouts from
  another home, and **`-WhatIf`** describes the install without making it.

## The tooling

The PowerShell module, the GitHub Actions and the commands a release ships. The actions are [the checks](#the-checks)
below, and the commands are [the candidate command](#the-candidate-command), [the release command](#the-release-command),
[the rulesets command](#the-rulesets-command), [the automation sync command](#set-up-automation) and
[the install command](#installing-them).

They run on PowerShell 7.6 or later, the version Dev-Workflows' CI runs its checks on. The module's manifest and each
script state it, so an earlier PowerShell refuses them before running anything. `Remove-Leftover` needs git 2.41 or
later too, and refuses an older one before it reads or changes anything.

The module, [`modules/Dev-Workflows.psd1`](modules/Dev-Workflows.psd1), holds the functions the checks share and the
commands a session runs while it works, in a component module beside it for each area. A project's scripts and its
sessions import it from the checkout of the release the project follows, the one its `.claude/dev-workflows.json`
records. They never import it from the checkout the machine rules name, which serves folders that pin no release:

```powershell
Import-Module ~/.dev-workflows/v2.0.0-alpha.1/modules/Dev-Workflows.psd1
```

| Command | What it does |
| --- | --- |
| `Start-VisibleRun` | Runs a long command in a window of its own, titled with its project and what it is, showing its output as it comes, keeps the output in a log, and records the run for the [work watchdog](#the-work-watchdog) |
| `Invoke-HeavyRun` | Runs a [heavy run](docs/agents.md#the-machines-budget) once the machine has room for it, and at once where it's nested in another |
| `Get-AffectedSet` | Works out a change's [affected set](docs/verification.md#the-affected-set) from the project's check map, `.config/checks.json`: the checks that run always and those the change reaches, a check only CI runs among them, each with its selection, its count and the recorded passes that cover it; `-Base` gives the branch the change runs from, and `-Json` prints it as JSON |
| `Invoke-AffectedSet` | Runs a change's affected set as one heavy run, in the map's order, stopping at the first check that fails; skips a check whose inputs match a recorded pass, runs a check that builds where a check after it runs, records each pass, and never runs a check only CI runs |
| `Test-DocumentLink` | Checks the relative links, anchors and links into GitHub repositories of every Markdown document under a root, in folders whose names start with a dot too, and the release each call of Dev-Workflows' actions pins, as [`actions/documents`](actions/documents/action.yml) runs it in CI |
| `Test-DocumentDiagram` | Checks that every Mermaid diagram parses, in the documents `Test-DocumentLink` reads, as [`actions/documents`](actions/documents/action.yml) runs it in CI |
| `Test-DocumentStandard` | Checks the documents `Test-DocumentLink` reads against the documentation standard: the structure's places and filenames, the shape of the README's links, the roadmap and the changelog, the decision record's entries and index, and the five root records' form, as [`actions/documents`](actions/documents/action.yml) runs it, and gives the advisory findings apart |
| `Convert-RecordForm` | Moves a repository's decision record and record of requests from `DECISIONS.md` and `REQUESTS.md` at the root to `docs/decisions.md` and `docs/requests.md`, rewriting every link to them in its documents, and converts its five records to the form their templates give them, as far as a script can without changing a word, refuses a record whose words would change, and returns the editorial worklist, each departure left by record and line. `-WhatIf` lists each change and writes nothing, `-Repository` names the repository a copy's `dev-workflows.json` is read for, and `-Release` the release being made, the one the documents check is given, where no `VERSION` at the root names it |
| `Measure-WorkTime` | Measures the active time a piece of work took, from the author times of a revision range or a list of commits, as the roadmap's On dev and the changelog's Work tables [record it](docs/proposals/readable-records-design.md#measuring-model-time) |
| `Test-Machine` | Checks the machine [before a gate](docs/verification.md#the-machine-before-a-gate): its clock against a server's, Docker's clock, its free disk, and the processes and containers the project names that earlier runs left |
| `Test-CIWatcher` | Checks the [CI watcher](#the-ci-watcher) as a session starts, and the [automation sync command](#set-up-automation) where the machine runs it |
| `Watch-Work` | Watches the work in flight on the machine, as the [work watchdog](#the-work-watchdog) sets out, and returns once it holds a stall to tell the calling session, with its report |
| `New-PeerWait` | Declares that the calling session waits on a peer session's answer, so the work watchdog tells it where an hour passes without one |
| `Complete-PeerWait` | Ends a wait `New-PeerWait` declared, once its answer has come |
| `Get-ProjectSession` | Lists the running sessions on the machine, each with the project its folder is in, by the name the project's [`dev-workflows.json`](#a-projects-dev-workflowsjson) gives, and the address a message reaches it at. It finds a project's sessions by its name or by a folder in it, and a session by its address, as [Messaging another project's session](docs/agents.md#messaging-another-projects-session) sets out |
| `Start-IntegrationBranch` | Starts an [integration branch](docs/agents.md#landing-several-agents-work), `integration/<name>`, at the tip of the remote's `dev`, kept on the machine, on which a batch of agents' work lands |
| `Complete-Landing` | Lands a branch on the remote's `dev` once its tip's [affected set](docs/verification.md#integration) passes in the landing's snapshot, or with `-Onto` an agent's branch on its batch's integration branch: rebases it where its target moved, builds each commit whose build inputs the rebase changed, reads the records of the review and the walk `-Require` names, fast-forwards the target, removes a branch it landed, and brings the local branches level where nothing local is lost |
| `Add-ReviewRecord` | Records that a change was reviewed or walked, each path at the content a commit gives it, which `Complete-Landing -Require` reads |
| `Remove-Leftover` | Finds what a project's sessions left behind and no longer need, in `.sandbox`, among the branches and among the worktrees, and the release checkouts no install pins in the Dev-Workflows home, and removes it under [the guards](docs/agents.md#the-guards), as a session starts; `-WhatIf` lists each thing with its reason |
| `Set-ReleasePin` | Records in a pin record of the [Dev-Workflows home](#the-dev-workflows-home) the releases something needs, which `Remove-Leftover` keeps the checkouts of; writing it again replaces it, and `-Add` keeps those it named |
| `New-WorkItem` | Makes a [work item](docs/agents.md#work-items) in `.sandbox`, registers it with its purpose and holds it for the calling session; `-Persistent` keeps it for good through its `.keep` file, and `-Clone` clones a repository into it as a disposable reference copy |
| `Enter-WorkItem` | Holds an existing work item for the calling session, registering it first where it's new, or afresh where its record is damaged, lost or an earlier item's |
| `Exit-WorkItem` | Releases the calling session's hold of a work item; `-Hold` ends the hold it names, of a process that ended |
| `Complete-WorkItem` | Records a work item's work as completed, and releases the calling session's hold of it |
| `Get-WorkItem` | Lists each work item of a `.sandbox` with its state, purpose, holders, times and the date it can become eligible, changing nothing |

- **`Start-VisibleRun` writes the command's own exit code beside the log** when the window closes, at the log's path
  with `.exit` added. The code is the first of these that applies:
  1. the code the command exits with;
  2. a native command's or a script's, where that isn't 0, inside `Invoke-HeavyRun` too, and where
     `$PSNativeCommandUseErrorActionPreference` makes its failure stop the command;
  3. 1, where an error stopped a statement in it or its last statement failed:
     - an error that stops a statement, such as a script that isn't found, a `throw` or a .NET method's exception,
       fails the run wherever it's raised below the command, in a script the command runs too, unless a `try` or a
       `trap` in the command handles it, and whatever `$ErrorActionPreference` the command sets. The rest of the
       command doesn't run, so cleanup that must run belongs in a `finally`. The log shows the error with its script
       stack trace, which names the script and the line that raised it;
     - a non-terminating error, such as `Write-Error`'s, fails the run only where the command's last statement writes
       it: where that statement runs a cmdlet that writes it, such as `Write-Error` or `Get-Item` on a path that
       doesn't exist, even with `-ErrorAction SilentlyContinue`, or a function that writes it through
       `$PSCmdlet.WriteError`. One written in any other way, inside a script, a function or a script block,
       `Invoke-HeavyRun`'s included, leaves the run passing, so a script that fails exits with a code or throws.
       Where the command sets `$ErrorActionPreference` to `Stop`, a non-terminating error stops the command and
       fails the run, as an error that stops a statement does;
  4. otherwise 0.
- **`Start-VisibleRun` names the project in each window,** so a machine that several projects share shows whose run
  each window is. The title reads `<project>: <title>`, and the window's opening line adds the time the run started,
  with its offset from UTC, and its directory. The project is the folder of the repository's main working tree, so a
  run in a linked worktree names it too, and outside a repository it's the directory's own name.
- **`Test-DocumentLink` checks relative links, anchors and links into GitHub repositories:** each relative link
  names a file that exists, and each anchor a heading or an id its document holds. Each link into the repository
  resolves: at a release or a branch as the commit checked holds it, and at a tag or a commit as the repository's
  history holds it, its origin's branch first. A link into another repository resolves as the checkout `-Checkout`
  gives for it holds it. A checkout given as `<path>=<release>`, as a project gives one it builds against, holds its
  links to that release, but in an entry of a record of the past, so a take of the other project moves them.
- **A project's documents and workflows name the release of Dev-Workflows it follows,** the release of the tooling that
  checks them. `Test-DocumentLink` fails a link into Dev-Workflows at another release, but in an entry of a record of
  the past, which keeps the ref it names, and resolves a link at that release in the tooling's own files. A record of
  the past is `CHANGELOG.md`, `docs/decisions.md`, `docs/requests.md` or a history named `<SUBJECT>-HISTORY.md` at
  the root, such as `VERSION-HISTORY.md`, and its entries start at its first second-level heading. It fails a path into
  another release's checkout, `~/.dev-workflows/<tag>/` as a document's command gives one, outside an entry of those
  records. It fails each call of Dev-Workflows' actions and workflows under `.github` that doesn't pin that release's
  commit with its tag in a comment beside it. A release's checkout gives the commit itself; run as an action, from
  files without their history, the tooling holds every call to the one commit most calls name.
- **`Test-DocumentDiagram` uses Mermaid's own parser,** at the versions the lock in `modules/mermaid` pins. It names
  each diagram that doesn't parse by its document, the line of its error and Mermaid's message. The parser runs on
  Node.js 20.19 or later in 20, 22.13 or later in 22, or 24 or later. npm installs it into the root's `.sandbox/tools`,
  only where a document holds a diagram.
- **`Test-DocumentStandard` gives the problems, the unrecorded documents and the findings apart.** A proposal its
  records don't trace is unrecorded, for the maintainer to decide, since the check never reads a folder as an
  approval: a rejected proposal no decision in `docs/decisions.md` links, the proposal of an item being implemented
  or verified, on dev or released, that no decision links, and a proposal outside `docs/proposals/rejected/` that
  neither the roadmap nor a changelog's Work table links. Either fails
  `actions/documents`. A finding marks where a reader may struggle, such as a large document with few headings or a
  long explanation, and fails nothing, since whether text reads well is a reviewer's judgment. A decision held as a table's row, a large record without an
  index and a table cell over 400 characters are problems. `actions/documents` and the gate list each one.
- **`Test-DocumentStandard` holds the five records to their templates' form,** every entry included, and names
  each departure by its record and line, as [the record form design](docs/proposals/record-form-design.md) sets out.
  It reads the decision fields the root's `dev-workflows.json` declares, under the repository `-Repository` names or
  the root's origin. `Convert-RecordForm` makes the mechanical part of a conversion, layout and labels alone. It
  compares each entry's words before and after, writes no record whose words would change, and converts a converted
  record to itself.
- **The decision record's checks read its entries:** every second-level heading but the Index and Decisions by area
  is an entry, and its first paragraph, wholly emphasized in single asterisks, is its line. The line ends with the
  entry's force: `In force`, `Superseded by` the entry that replaced it,
  or `Superseded in part by` each entry that replaced a part, naming the part. Each supersession is linked both ways,
  through the replacement's `**Supersedes:**` bullet. The index, where the record has one, lists each entry not
  superseded in full once. `Get-Help Test-DocumentStandard -Full` gives the grammar.
- **`Test-CIWatcher` checks two runs:** that the watcher's latest successful run started within the last day, and,
  where the machine runs the automation sync command, that the command's last run passed within two days.
- **`Complete-Landing` works in the landing's snapshot,** `.sandbox/worktrees/landing` in the main working tree, a
  worktree slot detached at the branch's tip, locked and kept for its build output. It refuses where the slot holds
  anything beyond its commit, which would widen the change. Where its target moved, it replays the branch's commits
  onto the target there one by one, drops each the target already holds, and refuses a conflict, naming its files,
  and a merge among them. It builds each rewritten commit whose build inputs the rebase changed and no recorded pass
  covers. On `dev`, the tip builds in its affected set, which runs from `dev` through `Invoke-AffectedSet`, and the
  landing returns each check only CI runs that the change reaches. It reads no CI run and writes no note. `-WhatIf`
  rebases, builds and checks, and moves nothing. One landing at a time holds a snapshot, and another that names it
  refuses. It removes a branch it landed only at the commit that landed, so a branch that moved meanwhile, or that a
  working tree holds, stays. It needs git 2.45 or later.
- **`Add-ReviewRecord` records each path the change holds** from its merge base with `-Base` to `-Commit`, the commit
  reviewed or walked, at the content that commit gives it, in the record of passes, where a path changed after its
  record is uncovered. A review recorded before a fix is then recorded again once the fix is reviewed. What the
  working tree holds beyond the commit is never recorded. Where a landing's rebase changed a reviewed path, its
  refusal names the rebased commit to review and record.
- **`Measure-WorkTime` sums the intervals between a piece of work's commits, branch by branch,** in the order of their
  author times. A branch's first commit counts from the commit it was made from, where that one came within the hour
  before, and an interval over an hour is a fresh start of 15 minutes. Branches worked side by side count apart, a
  commit authored before its parent starting a branch of its own. It gives the commits counted, the active time and
  its hours to one decimal: a lower bound, since the history holds only the commits' times.
- **`Remove-Leftover` returns one result for each thing it finds:** its kind, its name, whether it's a leftover and
  was removed, the reason, the secrets it holds by their kind, and whether it's a fault the maintainer needs to hear
  of, such as a worktree in use on a permanent branch. Sensitive leftovers go first. It names the secrets in each thing
  it reads whole, kept or removed, and with `-WhatIf` in each item a `.keep` keeps too. It keeps an item with a
  `.keep` file at its top, or beside it where it's a link, an item a session holds, the tooling's own folders, a locked
  worktree and anything a guard protects, as [Leftovers](docs/agents.md#leftovers) sets out. Each date in a reason is
  the local day. A session's report takes the secrets it removed and the faults:

  ```powershell
  Remove-Leftover -WhatIf
  Remove-Leftover | Where-Object { ($_.Removed -and $_.Sensitive) -or $_.Fault }
  ```

- **`Get-AffectedSet` and `Invoke-AffectedSet` read the project's check map,** `.config/checks.json`, as
  [the affected set's design](docs/proposals/affected-set-design.md) sets out. Each refuses a map that's malformed,
  names a property it doesn't take, or names a script the repository doesn't hold, naming what's wrong.
  - The change runs from the merge base of the commit checked out and `-Base`, by default the remote's `dev`, or its
    default branch where it has no `dev`, to the working tree, with what isn't committed and what git doesn't ignore.
  - A change of versions alone to `Directory.Build.props` or `Directory.Packages.props` is placed by its versions, as
    [A version-only change](docs/proposals/affected-set-design.md#a-version-only-change) sets out. It reaches the
    checks whose `paths` name the file. A package version's change also reaches what the lock files that name the
    package reach.
  - `Invoke-AffectedSet` runs each check's script in the PowerShell it runs in, in a session state of its own, from the
    repository's root, with `-Project` and `-Selection` where it has them, in strict mode, without `-WhatIf` and with
    the call's preferences. A module the script imports lands there, so a script can import the tooling again with
    `-Force`. It runs as one heavy run through `Invoke-HeavyRun` only where a check runs, so a session runs it as it
    is, outside `Invoke-HeavyRun`.
  - Each pass is a line in `.sandbox/gate/check-passes.txt` of the main working tree, which every worktree reads: the
    SHA-256 hash of the check's inputs and its configuration, the check, its folder or selected item, the commit and
    the time. A pass is released 14 days on, when a run next writes the file, and removing the file releases every
    pass.
  - A pass is recorded only where the check left the working tree as it found it: the commit checked out, the
    index and each path git doesn't ignore. Where any of them changed while the check ran, the set stops at that
    check, records no pass for it, and names what changed, so a check writes only what git ignores.
- **The work registry** is `.sandbox/.registry`, which records each item's registration, identity, holds and
  completions. `Remove-Leftover` registers each item it finds, and an item's window counts from the latest of its
  registration, its last hold's end, its completion and its newest write. A hold binds to the calling session's
  process: in Claude Code the host process `CLAUDE_PID` names, and elsewhere the calling PowerShell. It ends when that
  process ends, or at the time `-Until` gives, which a place with no machine ID, as most containers are, requires:

  ```powershell
  New-WorkItem -Path .sandbox/probes/lock-race -Purpose 'the probe of the lock race'
  Complete-WorkItem -Path .sandbox/probes/lock-race
  Get-WorkItem | Format-Table Name, State, Eligible, Purpose
  ```

- **A heavy run starts once the machine has room:** over a five-second reading, its processors were under three-quarters
  busy on average, and at least a quarter of its physical memory is available, or 4 GB where a quarter is more. While
  the machine is short, the run reads it again every five seconds, and says why it waits as the wait starts and again
  every five minutes, so a visible run's log grows while it waits. A run that waited reads it again after a random 0, 5,
  10 or 15 seconds once it finds room, and starts where it still has room. The tooling reads the load on Windows and
  Linux. Elsewhere, or where a reading fails, the run starts at once and says why, as
  [The machine's budget](docs/agents.md#the-machines-budget) sets out.
- **A heavy run nested in another starts at once,** in the outer run's PowerShell or in a process it starts, as a
  script that runs its own heavy runs does when a session runs it through `Invoke-HeavyRun { ./build.ps1 }`. The outer
  run sets the environment variable `DEV_WORKFLOWS_HEAVY_RUN` while it runs, and the processes it starts inherit it.
- **A run in a window imports the module,** so the two compose, and a heavy run shows its wait for room in its
  window:

  ```powershell
  $failed = Write-CheckResult -Title 'The machine' -Result (Test-Machine -Process 'MyApp.Host' -Container 'myapp-test-*')
  Start-VisibleRun -Title 'Gate on 4d36708e' -Command 'Invoke-HeavyRun { ./build.ps1 }' -Log .sandbox/logs/gate.log
  ```

- **Each command's help** gives its parameters and an example: `Get-Help Start-VisibleRun -Full`.

### The work watchdog

Work in flight can stop moving without failing, as a CI step that downloads at a few KB/s or an agent whose command
never returns. `Watch-Work` reads each piece of work in flight on the machine every five minutes or so, and tells the
session that owns it, and through that session the maintainer, once for each piece that stopped moving: a stall. It
stops nothing. [The work watchdog design](docs/proposals/work-watchdog-design.md) sets it out.

A session runs it in the background as it starts, and again each time it returns, as
[Work that stopped moving](docs/reporting.md#work-that-stopped-moving) sets out. A delegated agent never runs it:

```powershell
Import-Module ~/.dev-workflows/v2.0.0-alpha.1/modules/Dev-Workflows.psd1
Watch-Work
```

Each kind of work stalls where it hasn't moved within its window:

| Kind | Where it's found | It stalls where |
| --- | --- | --- |
| A CI job | Each watched project's runs in progress, through GitHub's API | Its step has run more than twice its time in the same job of the workflow's latest passing run, and at least ten minutes |
| A visible run | The record `Start-VisibleRun` writes | Its log hasn't grown in fifteen minutes while its process lives, or at once where its process ended without its exit file |
| An agent | Its transcript, which Claude Code writes | Its transcript hasn't grown in fifteen minutes while its last turn is unfinished |
| A wait on a peer | The record `New-PeerWait` writes | An hour passes without `Complete-PeerWait` ending it |

- **A watched project** is one whose `dev-workflows.json` turns the [CI watcher](#the-ci-watcher) on, among the
  projects the install's pin records name and the projects of the sessions running `Watch-Work`. A project that
  follows a later release than the watchdog's is left to that release's watchdogs. A step the latest
  passing run doesn't hold has the job's [time limit](docs/verification.md#each-job-stops-at-a-time-limit) alone as
  its bound. A CI stall's report links the job. GitHub answers HTTP 404 for the log of a job still running, so the
  report says GitHub serves the log once the job ends. Where GitHub serves it, the report gives its tail, and any other
  failure to read it is named, with gh's text. The report gives a run a fork's pull request started by its links alone, leaving out its names and its log.
- **A log's tail is quoted,** in a fence, as the work's own output rather than the watchdog's words. A visible run's
  tail goes to the session that started the run alone, and a session the stall is handed over to gets the log's path.
- **An agent's last turn is unfinished** where its transcript ends in a tool call with no result after it, or a result
  with no reply after it. A turn that ends in a reply, the result of the agent's hand-back or an interruption is
  finished. A pass reads the transcripts written within the last day.
- **A pass runs where none ran within five minutes,** whichever session's `Watch-Work` runs it, so the machine makes
  one call to GitHub for each watched project every five minutes while its projects are quiet. A refusal for the rate
  limit is no result, and the runs are read again after its reset.
- **Each stall is told once in all,** to its owning session: the session that started a visible run, the primary
  session of an agent, the waiting session of a wait, and for a CI job the first session working in its project. One
  its owning session doesn't take within a pass goes to the next session whose `Watch-Work` reads it. A stall after
  the work moved again is a new one.
- **A source a pass can't read,** as GitHub's API refusing, a transcript whose records it doesn't recognize or a
  record it can't parse, is reported once, naming the source and the error.
- **`Watch-Work` ends with its session:** it returns without a report once the session's process ends, the process a
  [work item's](docs/agents.md#work-items) hold binds to.

```powershell
$wait = New-PeerWait -Peer 'the parser''s session' -Question 'Does 2.1.0 keep the token API?'
$wait | Complete-PeerWait
```

### The Dev-Workflows home

A machine keeps what Dev-Workflows needs beside its projects in one folder under the user's profile,
`~/.dev-workflows/`, its Dev-Workflows home. It holds:

- **A checkout of each release its projects follow,** as `~/.dev-workflows/<tag>`. The install command, the release
  command and the projects' scripts and sessions run from it. The automation sync command holds each project to the
  rulesets of its release's checkout. `Remove-Leftover` removes a checkout no pin record names any longer, as
  [Release checkouts](docs/agents.md#release-checkouts) sets out.
- **The pin records,** in `pins`: one for each folder the install command installed instructions in, naming the
  release installed there, and one of the automation sync command, naming the releases it reads.
- **The work watchdog's records,** in `watch`: a record of each visible run, each session running `Watch-Work` and each
  wait on a peer, the latest pass and its stalls, and a record of each stall told, as
  [the work watchdog](#the-work-watchdog) reads them. A pass removes what's stale there.

## The checks

Dev-Workflows ships the steps in the table below as GitHub Actions. A project's workflows call them by the full commit
SHA of the Dev-Workflows release it follows, with the version in a comment beside it:

```yaml
- uses: AlonSoft-net/Dev-Workflows/actions/release-check@<full commit SHA> # v2.0.0-alpha.1
```

| Action | Where a project calls it | What it does |
| --- | --- | --- |
| [`actions/schedule-plan`](actions/schedule-plan/action.yml) | In a first job of each CI workflow, with `actions: read`, given the commit the run checks | Decides whether the run checks its commit: [every run does](docs/verification.md#every-run-that-checks-a-commit-runs-every-job), but a scheduled one whose commit a run of the workflow settled. A scheduled run records the commit it checks |
| [`actions/documents`](actions/documents/action.yml) | In the documents' job of a CI workflow, with the repository checked out, and its history, as `fetch-depth: 0` checks it out, where a document links into the repository at a tag or a commit, and a checkout of each other repository whose links it checks | Checks that every Markdown document's relative links, anchors and links into GitHub repositories resolve, that each link into Dev-Workflows and each call of its actions name the release the project follows, and that each Mermaid diagram the documents hold parses. It holds the documents to the documentation standard too |
| [`actions/tip-pack`](actions/tip-pack/action.yml) | In the nightly workflow's pack job, once its run passed where `dev` moved, with the commit it checked checked out and `contents: read` alone | Packs the release in development as a [tip build](docs/versions.md#tip), `X.Y.Z-0.tip.YYYYMMDD.N`, and keeps its packages with the run as the artifact `tip-build` |
| [`actions/tip-publish`](actions/tip-publish/action.yml) | In the nightly workflow's publish job, which needs the pack job, with `packages: write` alone and nothing checked out | Publishes the tip build the pack job kept to the owner's GitHub feed alone |
| [`actions/download-cache`](actions/download-cache/action.yml) | In each job that downloads what its checkout or the runner's image pins, once for each download, with the repository checked out, in place of the command that downloads | Runs the command that downloads, taking the download from GitHub's cache where [its pins](docs/verification.md#each-job-caches-the-downloads-its-inputs-pin) haven't changed, and saving it after a miss in a push, a dispatch or a scheduled run on the default branch |
| [`actions/nightly-issues`](actions/nightly-issues/action.yml) | In a last job of the nightly workflow, where a job failed, with `issues: write` | Files each job that failed as an issue labeled `nightly`, or adds the night to the issue open for it |
| [`actions/sdk-locks`](actions/sdk-locks/action.yml) | In one job of the full workflow, once the SDK is installed and before the locked restore | Restores out of locked mode, evaluating every package afresh, and fails the run where the restore moves a lock file the repository tracks |
| [`actions/comparison-pass`](actions/comparison-pass/action.yml) | In each job of the full-gate workflow that packs the release's packages, with the commit it checks checked out, before the job's release pack | Packs the job's packages twice at a fixed version, holds the two builds to each other, and decides each package's [version](#individual-package-versions) |
| [`actions/release-manifest`](actions/release-manifest/action.yml) | In the full-gate workflow, once every pack job has kept its decisions, in the job that gathers the packages, before `gate-record` | Merges the pack jobs' decisions into the release's [release manifest](#individual-package-versions), holds the packages to it, and writes it beside them |
| [`actions/gate-record`](actions/gate-record/action.yml) | In the full-gate workflow, on a push to `candidate` or to a long-term line's branch, with the commit it checks checked out, once the packages are built | Records the commit, the version it declares and its package files, as the artifact `gate-record` |
| [`actions/release-check`](actions/release-check/action.yml) | First in the [release workflow](#the-release-workflow) a release tag's push runs | Holds the tag to the [release check](docs/releases.md#the-release-check), the release workflow to its template among them, and gives the release's version and its full-gate run |
| [`actions/release-packages`](actions/release-packages/action.yml) | In the release workflow, after the release check, before anything is published | Attaches the full-gate run's packages to the tag's GitHub release with their digests, or takes the ones attached already, and saves them for the workflow to [publish](docs/releases.md#publication), saving none for an alpha. Of a GitHub release that exists without its digests, the workflow keeps each file the release attaches, by name and digest, and refuses any other. The workflow's part of the release's notes stands between markers of its own, beside notes written by hand, and lists the packages the release publishes, or says it publishes none |
| [`actions/publish-packages`](actions/publish-packages/action.yml) | In the release workflow, after `release-packages`, and in its fill | Publishes the saved packages in [dependency order](docs/packages.md#publication) to every destination the configuration lists, or to the fill's one, past what each already holds, and checks the release's whole set at each |
| [`actions/fill-check`](actions/fill-check/action.yml) | First in the release workflow's fill | Holds a dispatch of the fill to its rules, and saves the released version's files for `publish-packages` |

- **`actions/schedule-plan` decides only whether a scheduled run checks its commit.** A run on any other event
  checks its commit, reads no run and records nothing.
  - A scheduled run skips a commit a run of the workflow
    [settled](docs/verification.md#a-schedule-runs-where-its-branch-moved): one passed or failed on it, on any event
    but a pull request, or a scheduled run skipped it. It gives one retry to a run that was cancelled or failed in the
    infrastructure.
  - A scheduled run that checks another commit than its own, as a nightly run checking `dev` does, names that commit
    as the `commit` input. The action records it with the run as the artifact `schedule-plan`, with whether the run
    skipped it, for a later scheduled run to read. A run whose artifact is gone, expired or never made, recorded
    nothing, and an artifact the action can't read fails the run, naming it.
- **`actions/documents` checks relative links and anchors in folders whose names start with a dot too,** and each link
  into the repository.
  - In a git working tree, it reads the documents git doesn't ignore: each one git tracks, and each untracked one it
    doesn't ignore. It fails a root that holds none.
  - A link into the repository at the tag given as `release`, or at a branch `branches` names (`main` by default),
    resolves as a relative link does, in the commit checked. A link at any other ref, such as a tag or a commit,
    resolves as the repository's history holds it.
  - A document it names as pinned, by its own path or its folder's, links at that release alone, absolutely, but to an
    anchor of its own or within the pinned folder that holds it. A pinned path that names no document it reads fails.
  - A link into another repository resolves as that repository's checkout holds it, a checkout `checkouts` names by
    its path in the workspace, with the history its links name, as `fetch-depth: 0` checks it out. A checkout named as
    `<path>=<release>` holds its links to that release, but in an entry of a record of the past. A link into a
    repository no checkout is given for is left alone.
  - In any repository but Dev-Workflows, a link into Dev-Workflows and a path into a release's checkout,
    `~/.dev-workflows/<tag>/`, name the release of the action, the one the project follows, but in an entry of
    `CHANGELOG.md`, `docs/decisions.md`, `docs/requests.md` or a root `<SUBJECT>-HISTORY.md`. A link at that release
    resolves in the action's own files. Each call of Dev-Workflows' actions and workflows under `.github` pins one
    commit, with that release's tag in a comment beside it.
  - Each Mermaid diagram parses by Mermaid's own parser, at the version Dev-Workflows pins. The runner's Node.js runs
    the parser: 20.19 or later in 20, 22.13 or later in 22, or 24 or later. The parser is installed only where a
    document holds a diagram.
- **A project's `version-command` and `pack-command` run in a PowerShell of their own,** in the checkout, as a
  workflow's `pwsh` step runs its script: an error stops the command, and an `exit` with any code but 0 or a native
  command that fails last fails the step. Their process holds every variable of the step but the one that carries the
  action's token. The version is what `version-command` writes to its output: what it writes to the host, its
  warnings and its other messages show in the log.
- **`actions/tip-pack` packs with the project's own pack command, and `actions/tip-publish` runs none of the
  project's code.** Each runs in a job of its own, so the job that runs the project's code holds no token that
  writes, as [the two jobs](docs/proposals/two-job-tip-build-design.md#the-workflow) show. `N` in the version is the
  run's number. The pack refuses a package at any other version, and the publish checks the version and each package
  again before it publishes anything. The publish runs no package's npm lifecycle scripts. It reports a package the
  feed already held as skipped, and a run that published nothing new as such.
- **`actions/download-cache` takes the kind of download and the command that downloads,** `nuget`, `npm`,
  `playwright` or `dotnet`, and gives `hit`, whether the cache served it. The command runs in a PowerShell of its own,
  in the checkout, as the version and pack commands do, whether the cache hit or missed.
  - A `nuget` download caches NuGet's global packages folder, keyed by every `packages.lock.json`, and an `npm` one
    npm's cache folder, keyed by every `package-lock.json`.
  - A `playwright` download caches the browsers' folder, keyed by the Playwright version the lock files pin and the
    runner's image. On Linux, it places the system packages the cache held in apt's archive before the command, so
    `install --with-deps` installs them without downloading them.
  - A `dotnet` download caches the folder `DOTNET_INSTALL_DIR` names, keyed by the SDK and the workload set
    `global.json` pins as `sdk.version` and `sdk.workloadVersion`, and the runner's image. Its command installs the
    SDK into that folder, and the workloads with it.
  - A kind whose pins the checkout or the runner lacks runs its command uncached, and says which pin is missing.
  - Every key holds the runner's operating system and architecture.

```yaml
- uses: AlonSoft-net/Dev-Workflows/actions/download-cache@<full commit SHA> # v2.0.0-alpha.1
  with:
    kind: playwright
    command: pwsh tests/Sample.Browser.Tests/bin/Release/net10.0/playwright.ps1 install --with-deps webkit
```

- **`actions/nightly-issues` names the commit of `dev` that failed and the run.** The CI watcher reports
  [the nightly run's](docs/verification.md#the-nightly-run) failures too, so a project takes this step only where it
  wants an issue for each job.
- **`actions/sdk-locks` serves a project that keeps lock files** and takes its SDK patches through the
  [SDK taker](#the-sdk-taker). It restores each project or solution it's given as `restore`, the checkout's root by
  default.
  - Each restore runs in the folder of what it restores, so the `global.json` nearest above that folder chooses the
    SDK. On the taker's branch, `integration/sdk-<version>` with a released SDK's version such as `11.0.101`, that's the
    patch the branch takes. On any other branch, it's the pin the job installs.
  - The checkout is the workspace's root, or the folder it's given as `path`, as `actions/checkout` takes it, where
    the workflow checks the repository out below the root.
  - Where the restore moves a lock file the repository tracks, the action keeps the moved lock files as the artifact
    `sdk-locks`, at their paths, and fails the run, naming them. On the taker's branch, it fails since the taker's
    commit left out a lock file the patch moves. On any other branch, it fails since the project's lock files are out
    of step with the pin.
- **`actions/gate-record` records the version the commit declares through `version-command`,** and each file in the
  folder `packages` names, by name and SHA-256. [The release command](#the-release-command) and the
  [release check](docs/releases.md#the-release-check) read the record. `packages` is the folder the run uploads as its
  packages artifact, holding those files alone, since the release command holds the record to that artifact file by
  file. In a job that checks the repository out under a path, such as beside another repository it builds against,
  `path` names the checkout, as `actions/checkout`'s own `path` takes it: `version-command` runs there, and `packages`
  is read from there.
- **`actions/publish-packages` publishes to the destinations the workflow names,** and refuses unless the publishing
  configuration lists exactly those. It publishes a NuGet package's symbols where the destination's service index
  names a symbols resource, and an npm package under the dist-tag of its stage, or under a temporary tag it then
  removes where that dist-tag names a newer version.
- **The full-gate workflow** uploads the packages it built and verified as an artifact, under the name the actions
  take as `packages-artifact`, kept for as long as GitHub allows.
- **The release command reads the full-gate run,** its record and its packages, so a candidate is released once its
  full run has passed and its consumers have tested it.
- **The release workflow publishes** what `release-packages` saved through `publish-packages`, with the key each
  feed's trusted publishing gives the run.
- **The checks read** with `contents: read` and `actions: read`, and `release-packages` writes the release with
  `contents: write`.

### The release workflow

A project's `.github/workflows/release.yml` is the release workflow template of the Dev-Workflows release it
follows, rendered from the values its `dev-workflows.json` gives in `release`. It checks a release tag, and publishes
its packages to every destination the [publishing configuration](docs/proposals/publishing-design.md#the-configuration) lists.

```json
{
  "release": {
    "gateWorkflow": "full.yml",
    "versionCommand": "(Get-Content VERSION -Raw).Trim()",
    "runner": "ubuntu-24.04",
    "packagesArtifact": "packages",
    "name": "Sample",
    "environment": "release",
    "nugetUser": "sample-owner",
    "timeoutMinutes": 120
  }
}
```

| Value | What it is |
| --- | --- |
| `gateWorkflow` | The full-gate workflow's file name |
| `versionCommand` | PowerShell that writes the product version the checked-out commit declares |
| `runner` | The runner's label, or a list of labels |
| `packagesArtifact` | The artifact the full-gate run keeps the packages in, left out where the project publishes none |
| `name` | The project's name on its GitHub releases, given with `packagesArtifact` |
| `environment` | The GitHub environment the publishing jobs run in, given with `packagesArtifact` |
| `nugetUser` | The nuget.org account whose trusted-publishing policy names the workflow, where the project publishes there |
| `timeoutMinutes` | The minutes each job runs before GitHub cancels it, a whole number from 1 to 2147483647, and at least 60 where the project publishes packages; 120 where it's left out |

- **`timeoutMinutes` bounds the wait for a registry's listing.** Once a registry accepts a package,
  `publish-packages` waits up to an hour for the registry to list it, as
  [Publication](docs/proposals/package-versions-design.md#publication) sets out. Each package it waits for has an hour
  of its own, and it reads a destination's packages in turn. A registry that lists a release's packages together is
  waited for once. The waits add up only where it lists them one after another, each late. A job cancelled while the
  publication waits leaves the accepted packages published, and the publication, run again for the same tag, then
  finishes. Give the job at least an hour beyond its pushes. Left out, `timeoutMinutes` is 120, which gives a release of
  a few packages that hour. A project that publishes packages, giving `packagesArtifact`, is refused a value under 60.
  In a publication run again, a push answered as a duplicate waits for its listing too, so a run that resumes a slow
  listing can take an hour before its new pushes and an hour after them.
- **The install command writes the file,** with `-Project`, as [Installing them](#installing-them) sets out. It
  renders the publishing job with only the permissions and credentials the project's destinations use, and the fill
  with every one a destination can take, since the fill's destination comes from the candidate's configuration.
- **The release command, the release check and the fill hold the file to the template,** naming the first line that
  differs. The file changes through the template alone: a step of the project's own goes in a workflow of its own.
- **actionlint 1.7.12 reports the template's `queue: max`** as `unexpected key "queue" for "concurrency" section`.
  GitHub accepts the key, which keeps each waiting publication in line rather than cancelling it. A project that lints
  its workflows ignores that one diagnostic in the release workflow alone, in its `.github/actionlint.yaml`, which
  actionlint reads from 1.7.4 on:

  ```yaml
  paths:
    .github/workflows/release.yml:
      ignore:
        - 'unexpected key "queue" for "concurrency" section'
  ```

  An earlier actionlint takes the same pattern as `-ignore`. The ignore goes once the project's actionlint accepts
  `queue`: when the diagnostic no longer appears without it.
- **The publishing jobs run in the environment,** whose deployment rules admit only the default branch and release tags,
  `v*`. The project creates it with those rules before its first release, since, when a job names an environment the
  repository lacks, GitHub creates it with no rules. The release check and the fill refuse an environment with no rules,
  or with a rule that admits any other branch or tag, naming the rules to set. A NuGet server's or another npm
  registry's credential goes in its secret `DEV_WORKFLOWS_REGISTRY_CREDENTIALS`, one line each: the destination's
  address, a space and the secret. nuget.org's and npm's trusted publishers name the workflow, and can name the
  environment too.
- **The fill puts a released version's packages at a destination a later configuration adds,** run from the default
  branch with a candidate commit whose `dev-workflows.json` gives `publishing`, as
  [Filling a destination](docs/proposals/publishing-design.md#filling-a-destination) sets out. The default branch's
  release reads that file, so the commit is one of the release the default branch follows: a file that gives a setting
  only a later release takes is refused.

  ```shell
  gh workflow run release.yml -f version=1.2.0 -f configuration-commit=<candidate commit> -f destination=https://npm.example.org/
  ```

### Individual package versions

Every project that publishes packages versions them individually, with no setting. Each release publishes, at the
product version, the packages that changed since the release before it, those that pin a package it publishes exactly
under a pre-release, and those of a stage it leaves. It carries every other package forward at the version of the
release that last published it, and a release that changes no package publishes none. A package whose files carry the
product version is published in every release, so packages that promise one version between them stay at one version.
Each release's release manifest, `release-manifest.json` on its GitHub release, lists every package's version in that
release.
[Package versions](docs/proposals/package-versions-design.md) sets the model out.

- **Each job that packs the release's packages** runs `actions/comparison-pass`, then packs them for the release
  through the module the action gives as its `module` output:
  - `Write-PackageVersionFile` gives the MSBuild arguments that pack each .NET package at its version;
  - `Set-PackageJsonVersion` sets each npm package's `package.json`;
  - `Remove-CarriedForwardPackage` removes the rebuilds of the packages the release carries forward.
- **The job that gathers the packages** runs `actions/release-manifest`, which writes the release manifest beside them.
- **The release check** holds the release manifest to the gate's record and the tag, and the baseline it records to
  the release's baseline, until the packages are attached. It holds each package the release carries forward to the
  digest its own GitHub release recorded, and to every destination the tag's publishing configuration lists for its
  ecosystem, whose copy has to have that file's content: by default, nuget.org for a NuGet package and the npm
  registry for an npm package.

A consumer of such a project takes its releases, and pre-tests its candidates, through the module's commands. Each
reads its GitHub token from `GH_TOKEN` or `GITHUB_TOKEN`, as `gh` does.

| Command | What it does |
| --- | --- |
| `Update-ProductRelease` | Moves a consumer to a release: each reference to the product's packages to the version the release manifest lists, and each package of the product the consumer reaches only through another pinned there, then restores |
| `Test-PackageResolution` | Checks what a consumer's restore resolved: each package of the product each project and npm folder resolves, directly or through another package, at the version the release manifest lists, changing nothing |
| `Install-CandidateTool` | Installs a candidate's .NET tool from its feed into a folder of its own for each build, through `dotnet tool install --tool-path`, checks it's the feed's package, and returns the path to run it by, leaving the consumer's tool manifest and the machine's tool caches as they were |
| `Invoke-PreTest` | Pre-tests a candidate in a clone of a consumer whose `dev` tip holds a check map, from the producer's session: takes the candidate there the way the consumer takes releases, runs the consumer's affected set of that take, and returns the answer |
| `New-CandidateFeed` | Fills an empty folder as a candidate's feed: the candidate's packages, each package it carries forward, taken from the release that published it and checked by that release's digests, the release manifest, and a SHA256SUMS of them all |
| `Read-ReleaseManifest` | Reads a release's release manifest from its GitHub release, checked against the digests attached there |

- **A consumer takes a release** in a commit of its own, as [Taking a release](docs/requesting.md#taking-a-release) sets
  out:

  ```powershell
  Update-ProductRelease -Repository sample-org/product -Version 1.2.0
  ```

- **A pre-test reads the candidate's feed.** The producer fills it in its `.sandbox` from the packages of the
  candidate's full-gate run, and the consumer upgrades to it in a snapshot worktree of its own, as
  [Pre-testing a candidate](docs/requesting.md#pre-testing-a-candidate) sets out. Each restore then reads the feed for
  the product's packages, through a NuGet configuration in the consumer's `.sandbox`:

  ```powershell
  gh run download $runId --repo sample-org/product --name packages --dir .sandbox/gate/packages
  New-CandidateFeed -Repository sample-org/product -Version 1.2.0-rc.1 -Packages .sandbox/gate/packages -Path .sandbox/feed/1.2.0-rc.1
  Update-ProductRelease -Repository sample-org/product -Version 1.2.0-rc.1 -Feed ../product/.sandbox/feed/1.2.0-rc.1
  ```

  The restores take a package folder in the `.sandbox` of the consumer's main working tree, one for each consumer,
  worktree and build of the candidate, so a snapshot worktree's depth stays out of its paths. The configuration
  names that folder as NuGet's global packages folder, so a build that restores with it outside the tooling takes it
  too, unless the machine sets `NUGET_PACKAGES`, which NuGet reads first. On Windows, a restore
  that leaves a path past 259 characters, the limit Windows' build tools take, fails, naming the package, the path
  and its length.
- **A pre-test of a .NET tool runs the candidate's own build.** The consumer installs it into a folder of its own and
  runs it by the path returned, then removes the folder once the round ends. The feed is the candidate's, which
  `New-CandidateFeed` fills:

  ```powershell
  $tool = Install-CandidateTool -Repository sample-org/product -Version 1.2.0-rc.1 -Feed ../product/.sandbox/feed/1.2.0-rc.1 -Id Product.Tool
  & $tool.Executable --help
  Remove-Item -LiteralPath $tool.Folder -Recurse
  ```

- **A producer pre-tests a consumer itself** where the consumer's `dev` tip holds a check map. It clones that tip
  into its own `.sandbox`, takes the candidate there, and runs the consumer's affected set of the take, changing
  nothing in the consumer's checkout, as [Pre-testing a candidate](docs/requesting.md#pre-testing-a-candidate) sets
  out. It removes the clone once the round ends:

  ```powershell
  $answer = Invoke-PreTest -Consumer ../consumer -Repository sample-org/product -Version 1.2.0-rc.1 -Feed .sandbox/feed/1.2.0-rc.1
  if (-not $answer.Passed) { $answer.Failure }
  Remove-Item -LiteralPath $answer.Clone -Recurse -Force
  ```

- **A consumer checks what its restore resolved** against a release, or a candidate's feed, without changing anything.
  `-Complete` also fails where no project or npm folder resolves a package the release manifest lists, as a check of
  the product's whole set does:

  ```powershell
  Write-CheckResult -Title 'Product 1.2.0' -Result (Test-PackageResolution -Repository sample-org/product -Version 1.2.0)
  ```

- **`Update-ProductRelease`'s, `Test-PackageResolution`'s, `Install-CandidateTool`'s and `Invoke-PreTest`'s help**
  give what each reads, refuses and returns: `Get-Help Update-ProductRelease -Full`,
  `Get-Help Test-PackageResolution -Full`, `Get-Help Install-CandidateTool -Full` and `Get-Help Invoke-PreTest -Full`.

## The candidate command

[`commands/New-Candidate.ps1`](commands/New-Candidate.ps1) makes `dev`'s tip a project's release candidate once the
maintainer has decided to release it, and the version's declaration names it:

```powershell
pwsh -NoProfile -File <checkout>/commands/New-Candidate.ps1 -Repository <owner>/<repository> -Version 1.0.0-preview.1 -Path <clone>
```

- **It dates the version's changelog entry** where it reads *Unreleased*, in a signed commit on `dev` of the changelog
  alone, once the documents check of the checkout's tooling passes the dated changelog. Where the check names a
  problem of the changelog, or the commit fails, it restores the file and stops, with nothing committed or pushed.
- **It moves `candidate` to `dev`'s tip,** pushed with `dev` in one atomic push, and stops there while the gate runs
  on it. Where the remote has no `candidate` yet, as before a project's first release, that push creates it.
- **Run again, it says whether the gate has passed** on `candidate`. Once it has, the known consumers test that
  commit, and [the release command](#the-release-command) releases it.
- **A candidate cut already is replaced only at the maintainer's selection.** `dev` keeps moving while the consumers
  test. Given a candidate `main` hasn't taken, and a `dev` that moved past it, the command lists what landed on `dev`
  since and moves nothing. Run again with `-Replace` and `dev`'s tip, it moves `candidate` there. The replacement runs
  its own gate and its own round of consumers' tests.
- **Its git commands run none of the hooks the clone configures,** its fsmonitor hook included. They use the rest of
  the clone's git configuration as the maintainer set it, such as its signing program and its credential helper.
- **A session runs it only when the maintainer started the release,** since moving `candidate` is theirs to start, as
  [Permissions](docs/permissions.md) sets out.

## The release command

[`commands/New-Release.ps1`](commands/New-Release.ps1) releases the commit a project's consumers tested once the
maintainer has decided to release it:

```powershell
pwsh -NoProfile -File <checkout>/commands/New-Release.ps1 -Repository <owner>/<repository> -Version 1.0.0-preview.1 -Commit <the tested commit> -Path <clone>
```

1. **It holds the release to the rules** before anything is pushed.
2. **It signs the tag** in the project's clone and verifies the signature.
3. **It pushes `main` and the tag in one atomic push,** so both land or neither does.

- **It takes the commit the consumers tested,** in full, as `-Commit`, so `dev` moves on meanwhile. It refuses once
  `candidate` has moved off that commit, so the commit released is the one tested. It holds the release to the
  [checks](docs/releases.md#releasing-a-candidate): the candidate, the gate, the gate's record, the version and the
  changelog.
- **It runs from a checkout of a released Dev-Workflows tag,** outside the project's clone, so what's being released
  can't change what the command does. It reads the commit as text, and the gate's record as data, and runs none of
  the commit's code. Its git commands run none of the hooks the clone configures, its fsmonitor hook included, and
  use the rest of the clone's git configuration as the maintainer set it, such as its signing program and its
  credential helper.
- **It reads the release check's settings** from the project's release workflow at that commit, so a project states
  them once.
- **It resumes a release that stopped partway:** a signed tag the clone holds for the commit is pushed as it is, and
  `main` already at the commit isn't pushed again.
- **It releases a long-term line's patch from the line's branch,** `release/X.Y`, where the repository has one. It
  holds the patch to its line and to the full gate on the branch's tip, and pushes the tag alone, as
  [Releases](docs/releases.md#long-term-patches) sets out.
- **A standing permission can name it alone,** for an agent that releases at the maintainer's word: what the
  permission allows is what the command checks, not any push to `main`.
- **An application's release ends in its deployment,** which the command names and never runs. Given the project's
  deployment command with `-Deploy`, `{tag}` standing for the tag, it names that command for the tag once the release
  has landed.

## The rulesets command

[`commands/Set-Rulesets.ps1`](commands/Set-Rulesets.ps1) holds a repository's default branch and rulesets to the
definitions in [`rulesets/`](rulesets), which state the rules [Branches](docs/branches.md#landing-work) sets out. With
`-Apply`, it makes them so:

```powershell
pwsh -NoProfile -File <checkout>/commands/Set-Rulesets.ps1 -Repository <owner>/<repository> -GateCheck Gate
```

| Ruleset | What it holds |
| --- | --- |
| Branch history | `dev`, `candidate`, `main` and each long-term line's `release/X.Y` take signed commits and a linear history, and are never deleted or force-pushed, by anyone |
| Pull requests | `dev`, `main` and each `release/X.Y` change through a pull request, landed by rebase, which the admins may push past |
| Gate | `main`, `dev` and each `release/X.Y` take a commit once the gate's status check passed on it, which the admins may push past |
| Promotion | The admins alone update `main`, as the [release command](#the-release-command) does |
| Release tag creation | The admins alone create a release tag, `v*` |
| Release tags | A release tag never moves and is never deleted, by anyone |

- **The check names are the project's own,** as its workflows report them, given as `-GateCheck`. For an
  earlier release's definitions, whose Promotion ruleset requires the promotion check, the command also takes
  `-PromotionCheck`.
- **The definitions are the checkout's own,** in its `rulesets/`, or those in the folder `-DefinitionsDirectory`
  names, such as another release's `rulesets/`.
- **It compares first:** each ruleset holds, is missing or differs, with each difference named. A ruleset the
  repository's organization applies counts where it holds. A ruleset naming `~DEFAULT_BRANCH` is read as the
  repository's default branch. The command fails while a difference remains, so it checks a repository's settings as
  well as setting them.
- **It holds the default branch to `main`,** as [Branches](docs/branches.md) sets it. `-Apply` switches a repository
  on another default branch to `main` before it writes the rulesets, so a ruleset naming `~DEFAULT_BRANCH` applies to
  `main`. A repository with no `main` yet keeps its default, and is named.
- **With `-Apply`, it creates each ruleset that's missing** and updates each of the repository's own that differs.
  `-WhatIf` describes that. It never deletes a ruleset, and leaves an organization's rulesets to the organization's
  settings.
- **An App an organization's ruleset lets through that the definitions don't name,** such as the SDK taker's, is
  named in the command's result rather than counted as a difference, since an organization's ruleset serves every
  repository it covers.
- **The admins** are the organization's, or the repository's own where a user owns it.
- **The SDK taker's App, given by its ID as `-TakerApp`,** also bypasses Pull requests, where the project takes its
  SDK patches through the [SDK taker](#the-sdk-taker). Every other ruleset that asks `dev` for a pull request, the
  repository's own or its organization's, is held to the App's bypass too. One that lacks the bypass is named with the
  settings it's changed in, since `-Apply` changes only the rulesets the definitions hold.
- **Gate on `dev` is met** through the admins' bypass for a direct push, since CI doesn't run on a push to `dev`, and
  by the pull-request run of an outside contribution.
- **Applying it changes a repository's settings,** which waits for the maintainer's word, as
  [Permissions](docs/permissions.md#after-asking-the-maintainer) sets out.

## The automation

Two scheduled jobs keep the projects watched and current: the [CI watcher](#the-ci-watcher) and the [SDK
taker](#the-sdk-taker). They run in the maintainer's private automation repository, through one GitHub App, from the
scripts of the Dev-Workflows commit that repository pins. A project takes a job by naming it in a file of its own.
The [automation sync command](#set-up-automation) keeps every setting in step with those files, so joining takes one
commit in the project and no visit to GitHub's settings.

### A project's dev-workflows.json

A project gives its name and names the jobs it takes in `dev-workflows.json` at its repository's root, on `dev`, or
on its default branch where it has no `dev`. A job the file leaves out is off. It's a different file from
`.claude/dev-workflows.json`, the record of the instructions the [install command](#installing-them) wrote.

```json
{
  "name": "Sample",
  "watcher": {
    "schedules": [{ "workflow": "ci.yml", "period": "1d" }],
    "minutesBudget": 3000
  },
  "sdkTaker": {},
  "rulesets": { "gateCheck": "Gate" }
}
```

| Property | What it turns on |
| --- | --- |
| `watcher` | The [CI watcher](#the-ci-watcher) watches the repository's runs, with the settings `schedules` and `minutesBudget` |
| `sdkTaker` | The [SDK taker](#the-sdk-taker) takes each new patch of the .NET SDK the project pins. It takes no setting, and the project needs `dev` |
| `rulesets` | The automation sync command holds the repository's default branch and rulesets to the [rulesets command's](#the-rulesets-command) definitions of the release the project follows |

- **`name` is the name the project goes by,** which its sessions are found by, as
  [Messaging another project's session](docs/agents.md#messaging-another-projects-session) sets out: text with no
  space at either end and no control character. A project gives it in the commit that takes `1.0.0-rc.12` or a later
  release, and the install command refuses to install such a release in a project that gives none.
- **`schedules`** lists each scheduled workflow, by its file, with the period it runs at, as `30m`, `6h` or `1d`.
- **`minutesBudget`** is the monthly [budget](docs/verification.md#a-private-projects-minutes) of CI minutes a private
  repository keeps within.
- **`rulesets` names the project's gate check,** as `gateCheck`. A project following a release before
  `1.0.0-preview.21` also names its promotion check, `promotionCheck`, which that release's Promotion ruleset requires.
- **The file is read whole,** and a file with any part wrong is refused: a property it doesn't take, a setting of the
  wrong type, a period without its unit. The run that reads a refused file fails, naming the repository and what's
  wrong.
- **Committing the file is all a project does to join.** Each job reads it on its next run, and the automation sync
  command's next run holds the rulesets it names. Deleting the file, or a job in it, opts the project out.
- **A file that sets `packageVersioning` is refused where a project releases or takes a release:** by the release
  check, the release command, the comparison pass and the install command, with a message that says to remove it,
  since every project's packages carry versions of their own, as
  [Individual package versions](#individual-package-versions) sets out. The jobs and the automation sync command go on
  reading a file that keeps it, `single` or `individual`, since they serve a project on any release it follows.
- **`publishing` lists where the project's packages are published,** as
  [Publishing](docs/proposals/publishing-design.md#the-configuration) sets out, and **`release` gives the values its
  [release workflow](#the-release-workflow) is rendered with.** The release tooling reads both from the commit it
  checks.
- **`records` lists, as `decisionFields`, the fields the project's own rules require of a decision** beside the
  template's, each a name of letters, digits, single spaces, hyphens and apostrophes, as
  [The decision record](docs/proposals/record-form-design.md#the-decision-record) sets out. The documents check allows
  each after Supersedes, once.

### The App

The jobs act through one GitHub App, which the maintainer creates and installs by hand, once:

1. **Create the App,** owned by AlonSoft-net, with no webhook, installable on any account, with these repository
   permissions: Actions, read; Contents, read and write; Issues, read and write; Metadata, read. Enable Device Flow in
   its settings, which the automation sync command signs in through.
2. **Install it** on each account whose repositories take a job, on all repositories, so it reaches each new project
   as its file lands. Each job acts only on the repositories whose files turn it on. GitHub lets no script add a
   repository to an installation on selected repositories, an owner's included, so such an installation takes each
   project by hand in its settings.
3. **Generate a private key** in its settings, for the automation sync command's first run to store.

Each job asks the App's installation on an account for the narrowest token its work needs:

| Job | Token |
| --- | --- |
| The CI watcher | Contents read, Actions read and Issues write |
| The SDK taker | Contents read to read the repositories, and Contents write and Actions read to take |

### Set up automation

The automation sync command, [`commands/Sync-Automation.ps1`](commands/Sync-Automation.ps1), keeps the automation in
step with the projects' files. The maintainer runs it from a released checkout, as an owner of each account the App is
installed on, once by hand, and from then on daily, as `-Register` schedules it:

```powershell
pwsh -NoProfile -File ~/.dev-workflows/v2.0.0-alpha.1/commands/Sync-Automation.ps1 -Repository <owner>/automation -ClientId <the App's client ID> -PrivateKeyPath <the key's file> -Register
```

Each run:

1. **Signs in to the App as the maintainer.** The first run shows a code to enter at github.com/login/device, and
   keeps the sign-in it gets: protected for the user on Windows, and elsewhere in a file only the user can read. Later
   runs refresh it.
2. **Reads every repository** of each account the App is installed on, except an archived one, and its
   `dev-workflows.json`.
3. **Checks that each installation reaches its projects.** An installation on all repositories reaches every one.
   Where an installation on selected repositories misses a repository whose file turns on the watcher or the SDK
   taker, the run fails, naming that repository with the installation's settings page.
4. **Holds the default branch and the rulesets** of each repository whose file names its checks, through the
   rulesets command with `-Apply`. It gives the App as the SDK taker's where the file turns the taker on.
   - The definitions are those of the Dev-Workflows release the repository's `.claude/dev-workflows.json` records,
     from that release's checkout in the [Dev-Workflows home](#the-dev-workflows-home), or in the folder
     `-DevWorkflowsHome` names.
   - A repository that records no release is held to the checkout's own definitions.
   - One whose release isn't installed on the machine is left as it is, named, and fails the run.
   - The run records its own release and each one a repository follows in a pin record in the Dev-Workflows home,
     so `Remove-Leftover` keeps their checkouts. A run that couldn't read them all keeps the releases recorded before.
5. **Keeps the automation repository:**
   - its workflows are the templates in [`automation/workflows`](automation/workflows) of the Dev-Workflows commit
     they pin, read from GitHub at that commit;
   - its variable `APP_CLIENT_ID` holds the App's client ID;
   - with `-PrivateKeyPath`, its secret `APP_PRIVATE_KEY` holds the App's private key, which the command checks
     against the App and then deletes.

   The pin is the commit `-Commit` names, or else the one the workflows pin already, or on the first run the
   checkout's own. A pin the workflows hold moves to the newest Dev-Workflows release where that release holds it.

- **A run with nothing to change changes nothing,** and says so. `-WhatIf` describes each change, and still signs in.
- **`-Register` schedules the daily run** in Windows' Task Scheduler, unattended, with its output beside the sign-in,
  in `~/.dev-workflows/automation`. An unattended run that can't refresh the sign-in fails, naming the command to run.
- **A failure fails the run, named,** once the other steps ran: a file it can't read, a ruleset that still differs, a
  call GitHub refused. The run's record, `last-run.json` beside the sign-in, holds what it changed and what failed.
  `Test-CIWatcher` reports a failed run, or none in two days, as a session starts.
- **A release deploys the automation:** the daily run after it moves the pin to the release, with nothing in any
  project. Its last step runs the command from the release's checkout with `-Register`, so the automation reads every
  setting the release adds, and its projects take the release only once that run has moved the pin. An
  [alpha](docs/versions.md#stages) promises nothing, so the pin never moves to one. A fix to the watcher or the taker
  goes live before its release when the command runs with `-Commit` naming the fix's commit on GitHub.
  Moving the pin that way deploys the automation, which waits for the maintainer's word. The pin stays at the fix
  until a release other than an alpha holds it.
- **It changes repository settings,** the default branch and the rulesets, so a session runs it only on the
  maintainer's word, as [Permissions](docs/permissions.md#after-asking-the-maintainer) sets out.

The scripts take their tokens and settings as input, and GitHub's own parts are in this command and the workflow
templates, so a move to another host replaces those and keeps each project's file.

## The CI watcher

[`watch-ci.yml`](automation/workflows/watch-ci.yml) is the scheduled watcher
[Watching CI](docs/verification.md#watching-ci) sets out. Every six hours, as GitHub fires its schedule, it reads the
last 72 hours of CI runs of each repository whose `dev-workflows.json` turns the watcher on. It reports each incident
once, in an issue labeled `ci-watch` in that repository. An incident is one of these:

- **a failure:** the latest completed run of a workflow on a branch failed, timed out or never started. The report
  names the jobs that failed, so a nightly run's failure needs no step of its own;
- **an overdue schedule:** a scheduled workflow the file names, whose latest scheduled run started more than its
  period and a day ago, or that has never run on its schedule;
- **a month past its budget:** a month whose CI minutes so far passed the file's `minutesBudget`, checked in the
  watcher's first run of each UTC day. Each job's time is rounded up to the minute, and a Windows minute counts as two
  and a macOS minute as ten, as GitHub's standard runners are billed.

Each incident has a key, which its report carries:

- **A failure's key** is the repository, the workflow, the branch, and the last run of the workflow on the branch that
  passed before it, or none. Later failures share it; a success ends the incident, and a failure after it starts a new
  one.
- **An overdue schedule's key** is its latest scheduled run, so the next scheduled run ends it.
- **A budget's key** is the month.

The watcher searches the repository's issues for each key, open and closed, whatever their age. It reports only what
it doesn't find: in the open `ci-watch` issue as a comment, or in a new issue where none is open. Closing an issue
acknowledges what it reports, so the incident isn't reported again.

- **GitHub fires a schedule as its load allows,** at times hours late or not at all. A late run catches up through its
  window, and the day allowed past a period keeps a late schedule from counting as a stopped one.
- **GitHub fires a schedule from the default branch alone,** while the watcher reads the schedules the file names on
  `dev`. A schedule that hasn't reached the default branch, such as one added on `dev` since the last release, is
  reported as never run. Its first scheduled run after the release that carries it ends the incident.
- **A session's start check reads the watcher's latest successful run,** through `Test-CIWatcher`, and reports one
  more than a day old.
- **Its log prints counts alone,** with every repository's name masked. A repository it can't read fails its owner's
  job, named by its number in the installation's list.
- **A run dispatched by hand states its reason,** and can count the month's minutes against each budget at once.

## The SDK taker

[`take-sdk.yml`](automation/workflows/take-sdk.yml) takes each new patch of the .NET SDK a project pins into the
project's `dev`, through an integration run. It keeps CI building with the patch a machine taking Microsoft's updates
has. It runs once a day, as GitHub fires its schedule, in each repository whose `dev-workflows.json` on `dev` turns
`sdkTaker` on.

The taker reads the `global.json` files on the repository's `dev`, at the root or in any folder below it. Where they
pin a released SDK, it reads Microsoft's release feed for the pinned channel. It takes the newest patch of the pinned
feature band that's newer than the pin: 11.0.101 over 11.0.100, never 11.0.2xx or 12.0. Files that pin different
released versions fail the repository's take, since the one to move can't be told.

1. **It restores `dev`'s tip with the patch,** evaluating every package afresh, and keeps the lock files the restore
   moved. The job holds no token and no secret, since a restore runs the project's own code.
2. **It makes one commit,** `build: take the .NET SDK <version>`, on `dev`'s tip through GitHub's API, which signs
   it. The commit moves the pin in each of those files, carries those lock files and changes nothing else. The taker
   creates the branch `integration/sdk-<version>` at it.
3. **The project's full workflow runs there,** as on any
   [integration branch](docs/agents.md#landing-several-agents-work): the workflow the release workflow's release check
   names as its `gate-workflow`.
4. **Once that run passes, `dev` fast-forwards to the commit,** and the branch is removed. Where `dev` moved
   meanwhile, the commit is made again on `dev`'s tip once a restore of that tip has run, and the run repeats.

- **Where a completed run didn't pass and `dev` hasn't moved,** the taker leaves `dev` and the branch as they are, and
  the [CI watcher](#the-ci-watcher) reports the run in the project's repository.
- **A restore that fails holds its take until the next day's run.** A restore that moves anything but lock files `dev`
  holds, at the same paths, fails the take.
- **A branch of that name whose commit the taker didn't make is a take by hand,** which the taker leaves alone. The
  taker removes its own branches of every other version, which a newer patch or a take by hand superseded.
- **It waits up to 90 minutes for a run,** and its next run reads one still going.
- **A pin of a preview SDK is left as it is,** since moving from a preview is a take of its own.

A project takes its patches this way once all of these hold:

- **Its [`dev-workflows.json`](#a-projects-dev-workflowsjson) on `dev` turns `sdkTaker` on,** which opts it in.
- **Its `global.json` pins an exact SDK version,** at the root or in a folder below it. Its `rollForward` is the
  project's choice: `latestPatch` lets a machine with a newer patch of the band build while the pin waits, and
  `disable` holds every machine to the pin, so each installs the patch a take lands.
- **Its `global.json` is the SDK's only pin:** a Dockerfile, a Containerfile, a compose file or a `devcontainer.json`
  that builds from the SDK's image, `mcr.microsoft.com/dotnet/sdk`, takes its tag as a build argument read from
  `global.json`. The taker moves `global.json` alone, so a file that names the image at a fixed patch fails the take.
  CI may never build that image, and its next build would fail on an SDK older than the pin.
- **Its CI installs exactly the pinned SDK,** into a folder of the run's own, so no SDK on the runner's image stands
  in. `actions/setup-dotnet` given the `global.json` itself, as `global-json-file`, installs the band's newest patch
  where `rollForward` is `latestPatch`. CI would then build with a patch no commit chose, and the taker's run would try
  nothing CI hadn't already used.
- **Its full workflow runs on a push to `integration/sdk-**`,** the SDK taker's branches, the one integration branch
  CI verifies.
- **Its release workflow on `dev` calls the release check with the full workflow as its `gate-workflow`,** which is
  how the taker finds the full workflow.
- **Its restore needs no token or secret,** since the taker's restore job holds none.
- **Where it keeps lock files,** its full workflow runs [`actions/sdk-locks`](actions/sdk-locks/action.yml) in one
  job, once the SDK is installed and before the project restores in locked mode. A patch can move a lock, since the
  web SDK's assets package follows the runtime patch the SDK carries. The taker's commit carries what the patch moves,
  which the check finds current on the taker's branch.
- **Its lock files are as a restore that evaluates every package afresh writes them with the pinned SDK,** which
  `actions/sdk-locks` holds on every branch. The taker's commit then carries only what the patch moves.
  - A commit that changes a version the lock files record restores with `dotnet restore --force-evaluate` and carries
    the lock files it moves, since a locked restore accepts a lock file a version change left behind, such as a
    project-reference line naming the project's old version.
  - On a machine with a newer patch of the band than the pin, where `rollForward` lets it build, the restore with
    `--force-evaluate` writes the newer patch's lock files. There, the project takes the lock files from the artifact
    `sdk-locks` of the run that failed. It keeps the newer patch's change out of its commits, since the taker's commit
    carries it.
- **The taker's App bypasses each ruleset that asks `dev` for a pull request,** the repository's own and its
  organization's. The [rulesets command](#the-rulesets-command) checks every one with `-TakerApp`, and `-Apply` adds
  the App to the ones it defines. Any other is changed in its owner's settings, where an organization's ruleset serves
  every repository it covers in one change. The App needs no bypass of the gate, since the commit it lands passed the
  gate in its integration run.

A full workflow's job installs the pin as `actions/setup-dotnet`'s `dotnet-version`, read from `global.json`, and runs
`actions/sdk-locks` before its locked restore. The pin is read into a variable of its own, so a pin `jq` can't read
fails the step. Under `bash -e`, a command that fails inside another command's arguments, as in
`echo "version=$(jq ...)"`, doesn't fail the step:

```yaml
- name: Read the SDK pin
  id: pin
  shell: bash
  run: |
    version=$(jq -er .sdk.version global.json)
    echo "version=$version" >> "$GITHUB_OUTPUT"

- uses: actions/setup-dotnet@<full commit SHA> # v6.1.0
  env:
    DOTNET_INSTALL_DIR: ${{ runner.temp }}/dotnet
  with:
    dotnet-version: ${{ steps.pin.outputs.version }}

- uses: AlonSoft-net/Dev-Workflows/actions/sdk-locks@<full commit SHA> # v2.0.0-alpha.1
  with:
    restore: MyProject.slnx
```

Each account the [App](#the-app) is installed on, unless its installation is suspended, takes a workflow run of its
own. The daily run reads the App's accounts and dispatches the workflow once for each, with the account as its input,
through the automation repository's own token, with `actions: write` on that repository, used only to start those
runs. A run dispatched by hand states its reason, and takes the patches of the account it names, or starts a run for
each account where it names none. An account's run takes three jobs, which pass their work on through that run's
artifacts alone:

- one that reads the repositories with a token that only reads;
- one that restores with no token;
- one that writes with a token, and runs no project code.

The taker's log masks every repository's name before it prints anything, and prints counts alone. A repository it can't
read or write, a commit GitHub didn't sign, and a branch the full workflow never ran on each fail its owner's job.

## Dev-Workflows' releases

Dev-Workflows follows its own rules, and states here what they leave to a project:

- **Its public contract** is these rules: what a project following a release does, and what the checks hold it to.
  - A change breaks the contract where it leaves a project following the release before it out of compliance, or
    makes a check refuse what it accepted.
  - A rule a project may take up is an addition.
  - A rewording that changes no obligation is a fix.
- **Its compatibility** follows its version's [stage](docs/versions.md#stages) and the rule for
  [breaking changes](docs/versions.md#breaking-changes). From `1.0.0-rc.1` on, a release changes the rules by
  compatible fixes and additions, and by a break only on the maintainer's decision, with its migration in the
  changelog. An addition, such as [individual package versions](#individual-package-versions), changes nothing for a
  project that leaves it off. A project reads its own release's rules, skills and tooling, so a later release changes
  nothing in it until it takes that release, when it needs something in it, and then adapts as the release's
  migration says. What every project on a machine shares, the machine rules and what the automation asks of a
  project, stays compatible with every release a project on the machine follows. A machine therefore
  installs the machine rules of the newest of them.
- **Its version** is declared in [`VERSION`](VERSION), and the [changelog](CHANGELOG.md) records each release.
- **Its requests,** those other projects file with it, are recorded in [`docs/requests.md`](docs/requests.md).
- **Its decisions,** those a later session must keep, the maintainer's and its sessions' own, are recorded in
  [`docs/decisions.md`](docs/decisions.md).
- **Its roadmap,** where it stands, the work in progress, next and blocked, what's on dev, the decisions open and the
  work outstanding, is [`docs/roadmap.md`](docs/roadmap.md). Each release's changelog entry keeps the work it
  delivered.
- **Its designs** are in `docs/proposals/`, approved or not, each as `<area>-design.md`, with its
  `<area>-implementation-plan.md` while it's built, as
  [Where each document lives](docs/records.md#where-each-document-lives) sets out.
- **Its layout:**
  - `modules/` holds the module;
  - `actions/` each action with its script;
  - `commands/` the commands;
  - `automation/` the automation's workflow templates and the watcher's and the taker's scripts;
  - `rulesets/` the rulesets' definitions;
  - `tests/` the cases of each;
  - `engine/` the workflow engine: its solution, its assemblies, their tests and its benchmarks, as
    [the workflow engine design](docs/proposals/workflow-engine-design.md#architecture) sets out.
- **Its gates** are `./build.ps1`, its fast gate, and `./build.ps1 -Gate Full`, its full gate. They check that every
  link and anchor the documents give resolves, that every Mermaid diagram they hold parses, and that `VERSION`, the
  changelog's newest entry and the module's manifest agree. They run the cases of the module's functions, the actions,
  the commands, the CI watcher, the SDK taker and the gate itself:
  - the full gate runs every case;
  - the fast gate leaves out the full tier, the cases that each run a command or a pipeline end to end, at 20 seconds
    or more alone, and runs the full tier's groups `-Group` names.
- **The engine's check is `./engine/build.ps1`,** the check map's Engine check, which builds the engine's solution
  with the .NET SDK its `global.json` pins, from locked restores, and runs every test of it. CI runs it on Linux,
  Windows and macOS, and the map's `Engine on Linux and macOS` check leaves the platforms the machine lacks to CI. On
  Linux, a test traces the documents check through strace, which CI installs, and skips outside CI where strace isn't
  installed.
- **The fast gate aims to finish within two minutes,** with a budget of five under normal operating conditions, judged
  across representative runs rather than one slow run. Where it costs too much, its slowest checks are sped up first.
  The full tier is the cost that remains, as
  [Dev-Workflows' gate splits into a fast gate and a full gate](docs/decisions.md#dev-workflows-gate-splits-into-a-fast-gate-and-a-full-gate-in-100-rc7)
  sets out.
- **A link into Dev-Workflows at the release being made is checked as a relative one is.** The instructions link into
  Dev-Workflows at that release alone, since they're read where they're installed.
- **The gate's parts,** `Documents`, `Modules`, `Actions`, `Commands`, `Watcher`, `Taker` and `Build`, each run
  alone with `-Part`. `ci.yml` runs them through `checks.yml`, in four jobs, each the full gate of its parts, or on an
  outside contributor's pull request the fast gate: the documents, the module's parts (`Modules`, `Actions`,
  `Commands` and `Build`), the watcher and the taker. A fifth job runs the engine's check on each platform, whatever
  the gate. Every run that checks a commit runs every job. The nightly run runs only where `dev` moved to a commit no
  run settled, and with `dev`'s own `checks.yml`.
- **The gate runs its parts side by side, as one heavy run.** The documents' check runs in the gate's
  own PowerShell. Each other part runs its cases in a PowerShell of its own, from the repository's top, started in the
  parts' order, with at most as many at once as `build.ps1` sets, a number chosen by measuring the whole gate. On
  Windows, each of these PowerShells has a console of its own, without a window, so a code page one part's cases set
  reaches no other part's native commands, and runs in a job the gate's process holds, so the system stops it, with
  every process it started, once the gate's process ends, however it ends. A part
  whose cases would be the longest path is divided into shares, each a PowerShell of its own: `build.ps1` names the
  cases of each share by patterns of their names, and one more share runs the part's other cases. `build.ps1` names
  each group of the full tier, a set of its cases that read the same inputs, with its part and its shares by the same
  patterns, and each other share of the part leaves the full tier's cases out. Then:
  - each part's output is written whole, its shares in turn, once the part ends and every part before it is written,
    so the output keeps the parts' order whichever part ends first;
  - the gate lists the problems in the parts' order, gives each part's time from its first share's start to its last
    one's end, and gives its own time after them;
  - a share whose cases stop, whose PowerShell ends without giving its result or gives one that can't be read, or
    whose output a process its cases started holds open ten seconds after its PowerShell ends, fails the gate, naming
    its part, a divided part's share by its patterns and a group's share by its group too, and a share's or the full
    tier's pattern that names no case is a problem, in either gate, named once;
  - a share that fails beside the .NET runtime's bare `Stack overflow.` alone, its PowerShell ending without its
    result and with no case failed, or each of its problems showing it, runs once more, and its second run's result is
    the share's. The part's output gives the first run's output, names the share it ran once more with the lines that
    showed the crash, and then gives the second run's, and in GitHub Actions the run's summary warns of it, as
    [The .NET runtime's bare stack overflow](docs/verification.md#the-net-runtimes-bare-stack-overflow) sets out. A
    share whose output stays held runs once;
  - a gate stopped while its shares run, as by an interruption or a failure of its own, gives each share three seconds
    to end, stops the rest with every process they started, and writes what each part not yet written ran, naming
    each share it stopped, each one waiting to run once more and each one it hadn't started. On Windows an
    interruption reaches the gate's console alone, so a share it stops runs none of its own cleanup, and the scratch
    its cases made stays in `.sandbox/tmp` for the cleanup;
  - `-Part` works as it does with the parts run in turn. A part divided keeps its reach, since its cases stay in its
    one file, and the divided parts' files reach the gate's own cases too, which read them.
- **Its affected set is its check map's,** [`.config/checks.json`](.config/checks.json), of one check. `Gate` is the
  fast gate, whose items are the gate's parts and the full tier's groups, so the parts and the groups a change reaches
  run side by side in one run of the gate. [`.config/select-parts.ps1`](.config/select-parts.ps1), its select
  command, holds which paths reach which part:
  - every path reaches the documents' check, which reads every path;
  - a path a part's patterns name reaches that part, and a path no part names reaches every part;
  - each part's digest covers every path that reaches it, so `Invoke-AffectedSet` skips a part whose inputs match a
    recorded pass, and `build.ps1` takes the parts and the groups it runs through `-Selection`, which decides the run
    whatever `-Gate` says. The check passes `-Gate Full`, so a run of it whole, as on a change to its own entry of the
    map, runs every case.

  It gives the groups a change reaches after the parts, with their digests, from
  [`.config/select-groups.ps1`](.config/select-groups.ps1), which holds which paths reach which group:
  - a group is reached by every file its cases read through what they run, by every module what it names imports, so
    every module where its cases run an action or a command, and by the test file that holds its cases;
  - a path a group's patterns name reaches that group, a path no full-tier case reads reaches none, and a path neither
    names reaches every group;
  - each group's digest covers every path that reaches it, so `Invoke-AffectedSet` skips a group whose inputs match a
    recorded pass.

  A change lands through `Complete-Landing`, which runs the affected set of its tip in the landing's snapshot, from
  `dev`'s tip on the remote. A run that fails records no pass. The map's configuration commands give
  git's and Node.js's versions.
- **It publishes no package,** so a release is its tag alone. `ci.yml` records each candidate through
  `actions/gate-record`, and `release.yml` runs the release check from the tagged commit.

## Security

Report a vulnerability privately, as [`SECURITY.md`](SECURITY.md) sets out.

## License

Dev-Workflows is licensed under the [Apache License 2.0](LICENSE), every release from the first on.
[`NOTICE`](NOTICE) names its copyright holder.

## Project

[Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) · [Decisions](docs/decisions.md) · [Requests](docs/requests.md)

The changelog gives each release of Dev-Workflows, newest first. Those before `1.0.0-preview.6` were made under its
earlier name, Versioning. An entry is dated when the release's first candidate is cut, and reads *Unreleased* until
then.
