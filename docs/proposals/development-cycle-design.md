# Development cycle design

How Dev-Workflows reaches the projects that follow it:

- the instructions each session reads;
- the automation that keeps projects current and watched;
- the step that turns a project's candidate into a release.

It's written for whoever changes Dev-Workflows' instructions, tooling, automation or release commands.

## The rules a change keeps

- **Every project follows the same rules, patterns and cycle.** A change to Dev-Workflows serves every project alike.
  It never adjusts Dev-Workflows to one project: a need one project shows is met for every project, or not at all. A
  project's own rules add only what's particular to it.
- **A project changes only when it takes a release.** A Dev-Workflows release asks nothing of a project that doesn't
  take it. A project takes a release when it needs something in it. It takes the release whole, in a commit of its
  own, as [Requests](../requesting.md#taking-a-release) sets out.
- **A fix to the automation reaches every project without a release,** and without a change in any project.
- **What every project on a machine shares stays compatible across releases:** the machine rules and what the
  automation asks of a project.
- **The command that signs a release never runs the candidate's code.**

## The instructions

Each instruction belongs to one of three scopes.

| Scope | Holds | Read by |
| --- | --- | --- |
| The machine | The machine rules | Every session on the machine, in every folder |
| A project | The project rules and the four skills of the release the project pins | The project's sessions |
| Dev-Workflows itself | The project rules and the skills of its working tree | Dev-Workflows' sessions |

### The machine rules

A rule belongs at the machine level when both of these hold:

- it protects the machine or other sessions, or is the maintainer's personal convention;
- it names no branch, workflow or release step.

Every other rule is a project rule. These are all machine rules:

- committing by pathspec;
- keeping temporary files in `.sandbox`;
- stopping the processes a session starts;
- the heavy runs, which wait for room on the machine;
- the limits of agents to a session;
- the shared API limits;
- leaving out attribution trailers;
- the standing permissions;
- where the tooling is.

The standing permissions name no branch. Where they concern landing work and releases, they say:

> Follow the project's rules for landing approved work. Starting a release or advancing a branch the project reserves
> for releases requires the maintainer's authorization. Once authorized, carry that release through its approved
> steps.

A project's rules then name its branches and the role of each.

The machine rules are installed at the user level, from the newest release on the machine. A change to them reaches
every folder at once. So they change rarely, and each change stays compatible with every release a project on the
machine pins. A folder that pins no release reads the machine rules alone.

### A project's rules and skills

- **A project's `CLAUDE.md` names the release it follows and imports the project rules** from a file the install
  command owns, so the project's own text stays the project's.
- **The four Dev-Workflows skills sit in the project's `.claude/skills/`,** beside the project's own skills.
- **Both come from the pinned release's checkout,** and only the commit that takes a later release replaces them.
- **No Dev-Workflows skill is installed at the user level.** Claude Code runs a personal skill over a project skill of
  the same name, so a user-level copy would hide the project's pinned one.
- **A project's sessions import the tooling from its pinned release's checkout,** in the machine's
  [Dev-Workflows home](../../README.md#the-dev-workflows-home).

### Dev-Workflows itself

Dev-Workflows' own `CLAUDE.md` imports the project rules from its working tree. The skills' sources sit in its
`.claude/skills/`, where its sessions load them and the install command copies them from. The candidate and release
commands run from a released checkout, so what's being changed can't change what signs a release.

## The automation

Two scheduled jobs keep projects current and watched: the [SDK taker](../../README.md#the-sdk-taker) and the
[CI watcher](../../README.md#the-ci-watcher).

### Where it runs

- **A private automation repository runs both schedules.** It holds the scheduled workflows and the GitHub App's key.
- **It runs the jobs' scripts from a Dev-Workflows commit it pins,** which the automation sync command writes. Each
  release moves the pin to itself, so a release deploys the automation. A fix goes live before its release by moving
  the pin to the fix's commit. Neither touches any project.
- **The scripts stay in Dev-Workflows,** where its gate tests them. They take their token and settings as input, so
  another scheduler could run them.
- **A private repository keeps its schedules running** however long it goes without a commit. GitHub turns off a
  public repository's schedules after 60 days without activity.

### A project's file and the automation sync command

- **A project states the jobs it takes in a file of its own,** `dev-workflows.json` at its repository's root, read
  from `dev`, or from its default branch where it has no `dev`. The file is the one place a project's part in the
  automation is stated. So joining takes one commit in the project, and no visit to the host's settings.
- **The automation sync command derives every other setting from the files:**
  - the default branch and the rulesets of a repository whose file names its checks, held to the definitions of the
    Dev-Workflows release the repository follows;
  - the automation repository's workflows, variable and key.
- **An owner runs the automation sync command daily,** on the owner's machine, since holding a repository's rulesets
  takes an owner's rights.
- **A run that finds everything in step changes nothing.** A file it can't read leaves its repository as it is, and
  fails the run. Any other step that fails is named, fails the run, and the run goes on to the next step.
- **The host's own parts sit in the automation sync command and the workflow templates.** A move to another host
  replaces those, and keeps each project's file, the jobs' scripts and the process.

### One GitHub App

Both jobs use the SDK taker's App. The App is installed on all of each account's repositories, so it reaches each new
project as the project's file lands. An installation on selected repositories couldn't, since GitHub lets no script
add a repository to one. Each job acts only on the repositories whose files take it, and asks for the narrowest token
its work needs:

| Job | Token |
| --- | --- |
| The SDK taker | Contents read to read the repositories, and Contents write and Actions read to take |
| The CI watcher | Contents read, Actions read and Issues write |

### The SDK taker

- **It owns the whole SDK change:** it moves the pins and updates the lock files in one commit, on an integration
  branch, `integration/sdk-<version>`. It's the one integration branch CI verifies, since the automation has no
  machine to integrate on. The project's full workflow runs there, and `dev` fast-forwards to the commit once that run
  passes.
- **The job that restores holds no secret, and the job that writes runs no project code.** The restore with the new
  SDK runs in a job of its own. Its lock files pass as an artifact to the job that holds the token.
- **Each owner's take runs in a workflow run of its own.** A run started without an owner reads the App's owners and
  dispatches one run for each. A run's artifacts belong to that run, so an owner's run holds no other owner's sources.
- **A project provides, once, what [The SDK taker](../../README.md#the-sdk-taker) lists.**

### The CI watcher

The watcher reads the runs of each repository whose file turns it on, over a routine window of 72 hours. It pages
through the runs, issues and comments it reads.

- **A failure is an incident.** It starts when the latest completed run of a workflow on a branch fails, times out or
  never starts. A cancelled or skipped run doesn't count. Its key is the repository, the workflow, the branch, and the
  last successful run before the failure, or `no-prior-success` where the workflow never passed. Later failures share
  the key. A success ends the incident, and a failure after that starts a new one.
- **An overdue schedule is an incident** keyed by its latest scheduled run. The next scheduled run ends it.
- **A month past its budget is an incident** keyed by the month, read in the watcher's first run of each UTC day.
- **Each incident is reported once.** The watcher searches its issues, open and closed, for the key, whatever their
  age. Closing an issue acknowledges an alert; it doesn't end the incident.
- **It reports nightly failures too,** so a project needs no step of its own for them.
- **A session's start check reads the watcher's latest successful run,** through a command of the module. It reports
  one more than a day old the same way it reports a failed run. Where the machine runs the automation sync command,
  the check also reads that command's last run. It reports one that failed or is more than two days old.
- **Its schedule asks for a run every six hours.** GitHub fires a schedule as its load allows, and a late run catches
  up through its window.

## Releases

`dev`, `candidate` and `main` keep the roles [Branches](../branches.md) gives them. The candidate command moves
`candidate` once. The gate on the candidate records, beside the packages it keeps:

- the commit it checked;
- the version that commit declares;
- each package's name and digest.

`dev` keeps moving while a candidate is tested, for two reasons:

- Most candidates pass on their first cut, so a pause would hold `dev` for nothing.
- The release command releases the commit the consumers tested and nothing later, so nothing reaches a release
  untested.

A candidate that needs a fix is replaced:

1. The candidate command shows what landed on `dev` since the candidate's commit.
2. The maintainer selects `dev`'s new tip.
3. The replacement runs its own full gate and its own round of consumers' tests.

The release command takes the version and the commit the known consumers tested. It reads everything it checks as
data, running none of the candidate's code, and holds the release to the five checks
[Releasing a candidate](../releases.md#releasing-a-candidate) sets out.

It then signs the tag, verifies its signature, and pushes `main` and the tag in one atomic push. A release that
stopped partway resumes from where it stopped.

- **`main` moves only through the release command, at the maintainer's word,** run by the maintainer or by a session
  carrying a release they started. The ruleset kept under the name Promotion lets only bypass actors update `main`,
  and Branch history keeps it signed and linear. Keeping the name lets the
  [rulesets command](../../README.md#the-rulesets-command) change each repository's copy in place.
- **The release check holds the tag** to the checks [The release check](../releases.md#the-release-check) sets out,
  before anything is published.
- **Publication stays in the project's release workflow,** through trusted publishing, as
  [Releases](../releases.md#publication) sets out. A rerun for the same tag publishes what each feed lacks.
- **A project runs the release commands of the release it pins.**
