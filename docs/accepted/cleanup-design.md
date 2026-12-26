# Cleanup design

How a project removes what its sessions left behind and no longer need: the content of `.sandbox`, local and remote
branches, worktrees, and the release checkouts in the machine's Dev-Workflows home that no install pins. It's written for the maintainer, who approves it, and for each project's sessions, which run
the cleanup. It decides what counts as a leftover, what guards every removal, who removes leftovers and when, how no
worktree holds a branch the main checkout uses, and how each piece arrives without leaving a project out of
compliance. It's proposed for `1.0.0-rc.4`, as
[the decision](../decisions.md#100-rc4-carries-the-standards-for-documentation-and-agent-work-the-documentation-structure-and-cleanup)
sets out. Nothing in it is built before it's approved.

## Leftovers

A leftover is something a project's sessions made that no work needs any longer and that holds nothing unsaved. The
tooling's `Remove-Leftover` finds a project's leftovers and removes them. A thing is a leftover only where the rule
for its kind finds it so and every [guard](#the-guards) holds.

Every rule but the branches' shares one measure, the window: seven days in which nothing wrote to the thing.
Work in progress writes to what it uses, so a thing untouched for the window belongs to finished work. A branch has a
[retention](#a-branchs-retention) of its own instead.
A file's time is the later of when it was last written and when it was made, since an extraction or a copy can give
it a write time in the past.

### In `.sandbox`

Each entry at the top of a working tree's `.sandbox` is an item: a folder, a file, a link or a clone. The rule covers
the main working tree's `.sandbox` and each linked worktree's.

- **An item is a leftover once the window has passed since the latest of its registration, its last hold's end, its
  work's completion, anything in it written, and on Linux and macOS its top's status change,** unless a session holds
  it or it's kept. The work registry in `.sandbox/.registry` records the registration, the holds and the completions,
  as [the work registry design](work-registry-design.md) sets out. A finished review folder, a probe, a
  pre-test folder, a design draft, a clone of another repository and a loose note are all items under the same rule.
- **An item is kept when a `.keep` file sits at its top.** The file's first line says what needs the item, such as
  "the clone the release commands use". A session that makes an item meant to outlive its task, such as a clone the
  release commands use or a script every gate runs, makes it through `New-WorkItem -Persistent`, which writes its
  `.keep`. A kept item is kept whole.
- **A link is kept by a file beside it,** named for the link with `.keep` after it, since a file at a link's top is in
  what it links to. The reason names the link and where it leads. A `.keep` file at the top of what it links to keeps
  it too.
- **A file that must outlive its task lives in a kept folder,** since a loose file can't hold a marker. A needed
  script beside finished probes moves to a folder of its own, so the probes can go.
- **The folders the tooling writes and reads again are kept whole without a marker:** the tools it installs, the
  gate's record of passes, and the upgrade's work folder and the packages it restores. The module names them in one
  place, beside the functions that write them.
- **A pre-test's package folder in the main working tree's `.sandbox/packages` is an item of its own,** known by the
  `.consumer` file at its top, whose first line names the consumer that reads it. `Update-ProductRelease` and
  `Install-CandidateTool` make one for each consumer and each build of a candidate, in the main working tree whatever
  worktree the pre-test runs in. It's kept while the folder its file names is there, in the main working tree or a
  worktree git lists, and no later pre-test of that consumer replaced it. A tool's folder names the tool on the file's
  second line, and only a later pre-test of the same tool replaces it. Once the folder is gone or replaced, it's a
  leftover under the window and every guard, as any item is.
  Every other entry of the main working tree's `packages`, and a linked worktree's own `.sandbox/packages`, is kept
  whole.
- **In the entry folders, `tmp`, `logs`, `probes`, `clones` and `worktrees`, each entry is an item of its own,** so an
  interrupted run's temporary folder, an old log, a finished probe and a reference clone each go once their window
  passes. A `.keep` file at an entry folder's top keeps the folder whole, as an item of its own. At the top of
  `worktrees`, it keeps the folder's other entries, and each worktree keeps its own rule.
- **A folder with a `.git` file whose git folder isn't its repository's common one is a linked worktree,** at any
  depth. A worktree git lists for this project is decided by [the worktree rule](#worktrees), and an item that holds
  one stays. An item that holds any other linked worktree, another repository's or a copy of one of this project's,
  stays. A `.git` file whose git folder is the common one, as a submodule's is, makes its folder a repository. Paths
  are compared with their links resolved, so a linked `worktrees` folder can't hide a match.

### Local branches

A local branch is a leftover when every one of these holds:

- it's none of the [permanent branches](../branches.md), `dev`, `candidate`, `main` or a `release/X.Y`;
- no working tree has it checked out, is rebasing it, has a rebase that updates it, or is bisecting from it, as
  `git branch -D` reads it;
- every commit on it is reachable from the remote's `dev`;
- its retention has run 24 hours.

A branch whose commits reached `dev` only as equivalent patches, as a rebase made elsewhere leaves, stays until a
session removes it, since its own commits aren't on `dev`.

The remote is the project's own: the one `dev` tracks. A branch on another remote's line is never on the project's
`dev`, so it stays.

The remote's `dev` is the one tracking reference the run's fetch writes from the remote's `refs/heads/dev`, whatever
its name. A tracking reference named for `dev` that holds another branch, or that no refspec fetches into, is never
taken for it. Where no reference is fetched from `dev`, or more than one, every local and remote branch stays, since
what's on `dev` can't be read.

### Remote branches

A branch on the project's remote is a leftover when it's none of the permanent branches, every commit on it is
reachable from `dev`, its retention has run 21 days, and no open pull request has it as its base, or as its head from
the same repository. A remote branch with a commit `dev` lacks stays, whatever its age, since that commit may exist
nowhere else. Remote-tracking references to what the remote no longer has are pruned. Another remote's branches are
never touched.

### A branch's retention

A branch's retention starts at the later of two times, and runs 24 hours for a local branch and 21 days for a remote
one. A local branch and the remote branch of the same name are each judged by their own.

- **When its tip became fully merged into `dev`,** as the reflog of the remote's `dev` shows it: this clone's record
  of each place `dev` stood, and when. A tip has been merged for a retention where the newest entry at least that old
  holds it, and so does every entry after it. A tip a rewind took off `dev` and a later landing brought back counts
  from its return. Where no entry is that old, when the tip merged can't be read from git, and the first recorded
  observation of the merged state stands for it: the oldest entry that holds the tip, which lies within the retention,
  so the branch stays.
- **When the branch last moved:** the later of its reflog's latest entry, the tracking reference's for a remote
  branch, and its tip's commit time. A move starts its retention again, so a branch just made at `dev`'s tip, such as
  a new integration branch, stays. A reflog whose entries expired gives the tip's commit time alone, and a branch with
  no reflog stays, since when it moved can't be read.

Where the remote's `dev` has no reflog, or its newest entry isn't where the remote's `dev` stands, when a tip merged
can't be read, and every branch stays.

The reflog's times are read as written. An entry written with a clock behind, or with its date set, dates its
observation earlier than it happened, and nothing in the reflog can show it.

Just before it removes a branch, the run reads it again. For a local branch, it reads its working trees and that its
tip is still reachable from the remote's `dev`, and removes it only at the tip it judged. A remote branch's open pull
requests are read again, and one atomic push removes it, whose leases name the tip it judged and the remote's `dev`
it was judged on, which the push leaves as it stands. So a branch that moved meanwhile stays, and so does every
branch where the remote's `dev` moved. A branch whose eligibility can't be read again stays too. The remote's own
protection rules still decide every push, and a branch they protect stays.

### Worktrees

A linked worktree is a leftover when every one of these holds:

- it isn't locked: a long-lived [worktree slot](../agents.md#worktree-slots) is locked through `git worktree lock`,
  with the reason it's kept;
- it holds no change, staged or not, and no file git doesn't ignore;
- every commit its `HEAD` reaches is on the remote: it's detached at such a commit, or on a branch whose commits all
  are;
- nothing committed, checked out or staged in it within the window;
- nothing in it, ignored files included, was written within the window, and no repository nested in it holds unsaved
  work;
- no session holds it, and its last hold didn't end within the window, as the
  [work registry](work-registry-design.md#concepts) judges an item's holds.

Its content is read as an item's is, past its `.sandbox`, whose items have their own rule. The tooling's folders in its
`.sandbox`, which no item rule reads, are read as its content is: for their times, for unsaved work in the
repositories they hold, and for their secrets. Its secrets are named, and a sensitive leftover worktree is removed
first. A worktree whose `HEAD` names no commit, as on a branch with none yet,
stays. The main working tree is never removed.

A worktree's record whose folder is gone is removed by the same rule, since the folder may have been moved by hand:
every commit its `HEAD` reaches is on the remote, and its record shows nothing committed, checked out or staged within
the window. Each record is removed on its own, as is a removed worktree's, so a record that becomes prunable during
the run stays. A record that a worktree in a `.sandbox` still uses, moved there by hand, stays as a fault, naming
`git worktree repair` as the remedy.

### Release checkouts

The machine's Dev-Workflows home holds a checkout of each release a project or the machine rules follow, as
[The Dev-Workflows home](../../README.md#the-dev-workflows-home) sets out. A checkout is its release's tag cloned, so
one no install pins any longer is a leftover, and a session that needs it again clones it as its rules say.

- **A pin record names the releases something needs.** It's a file in the home's `pins` folder, written through
  `Set-ReleasePin`, that holds what needs the releases, `pinnedBy`, and the releases, `releases`. Its name is a
  digest of `pinnedBy`, so writing it again replaces it. A record stays until the maintainer removes it, so a project
  that's gone keeps its release's checkout.
- **The install command writes a pin record** for each folder it installs instructions in, a project's `.claude` or
  the machine rules' folder, naming the release installed there, so the record follows the folder's release.
- **The automation sync writes a pin record** as `the automation sync`, naming the release it runs from and each
  release a repository it keeps follows, since it reads their checkouts. A run that couldn't list an installation's
  repositories or read a repository's release keeps the releases the record already names.
- **A checkout is a folder at the top of the home named for a release's tag** that holds that release's `VERSION`.
  Nothing else in the home is read, and a link is never followed.
- **A checkout is a leftover where no pin record names its release,** nothing was made or written at its top within
  the window, and it holds nothing its release doesn't: no change, no file its release didn't ship, ignored or not, no
  branch, stash or note, no commit in a reflog that neither its tag nor its remote's branches hold, no other
  worktree, and a `HEAD` at its tag's commit. One whose own configuration names a filter command, which `git status`
  would run, stays without its status being read.
- **A checkout the running `Remove-Leftover` comes from, or that holds the session's location, stays.**
- **A pin record that can't be read keeps every checkout,** and so does any other failure reading the home. The run
  warns, naming it, and goes on with the project's own steps.
- **No checkout goes until the home's first listing is confirmed,** by the file `.confirmed` in the pins folder, whose
  first line records the maintainer's word on that listing. A `.confirmed` without a first line confirms nothing. An
  install from before `1.0.0-rc.5` wrote no pin record, so the first listing is where a release a project still pins
  shows as a leftover. Installing that project's release again from a later release's checkout writes its record.
- **One run at a time works on the home,** under a lock of its own beside the project's. A run that finds the lock
  held leaves every checkout, and warns.
- **A checkout is moved into the home's own `.removing` folder before it's removed,** and read again there, its pin
  records with it. A pin record written, or a write into it, as the run removes it moves it back. A remnant there is
  finished as a `.sandbox`'s is.

## Sensitive data

Sensitive data is a credential, a private key, a certificate, or a browser's profile with its cookies and site data.
It's handled before anything else.

- **A session removes a secret it writes to disk once the step that needs it ends,** in the command that wrote it
  where it can, as it stops every process it starts. A tool that starts a browser gives it a profile of its own and
  removes it the same way.
- **A secret kept between tasks lives in a kept item** whose `.keep` says it holds one.
- **`Remove-Leftover` removes sensitive leftovers first and names each one,** so the session's report says where a
  secret was found. It recognizes them by their kind, their content or their name: a key file or a key store, a
  package registry's credential file, an environment file but not its template, a certificate that holds a private
  key, a `nuget.config` that gives `packageSourceCredentials`, a data file of 64 KB or less whose name's words say it
  holds a secret, and a folder that holds a browser's profile. A public key's name doesn't count: public
  just before its key, or public just after it at the name's end, as in `browser-tools-key.public.json`, where the
  key isn't an API, private, access or secret key. A thing it keeps once it has read it whole
  names its secrets too, and with `-WhatIf` so does an item a `.keep` file keeps.

## The guards

Every removal passes all of these first. Where one fails, the thing stays and the command says why.

| Guard | What it protects | How it's read |
| --- | --- | --- |
| Unsaved git work | Changes, files git doesn't ignore, whatever the repository's configuration hides, and stashes. Any commit that any reference of a repository an item holds reaches, or any reference's reflog, `HEAD` and its own tracking references included, since the cleanup reads no remote but the project's, so those tracking references can't show a commit saved. A warning git gives as it reads those commits counts as one. A worktree's commits that no tracking reference the run read holds | git, in each repository the item holds, and in each worktree |
| A running process | A run, a server or an editor using the thing | The system lets it be moved aside in one rename |
| Another session's work | Work in progress the command can't otherwise see | The window; a branch's retention; a branch checked out anywhere; a locked worktree; an open pull request |
| What the tooling needs | The tooling's own folders, the permanent branches, the main working tree | The module's list, and the rules above |
| What a session keeps | Anything meant to outlive its task, or that it uses | A `.keep` file, a hold in the work registry, or a worktree's lock |

- **A bare repository an item holds is a repository too:** a folder holding `HEAD`, `objects` and `refs` and no
  `.git`. It's read through its git folder, and it's unsaved while any branch or tag holds a commit its remotes don't,
  or while git refuses to read it. A scratch bare remote stays.
- **A repository's filter command keeps what holds it.** Where a repository's own configuration, or a file it
  includes, names a `filter.<name>.clean` or `filter.<name>.process` command, git status would run it, so the thing
  stays. Every repository's configuration is read before any status runs, since a status runs its submodules' filters
  too. The system's and the user's configuration are left out.
- **A thing is moved aside before it's removed,** into `.sandbox/.removing`, in one rename, under a name that gives
  the run's start. On Windows, the rename fails while any process holds a file in it or works in it, so that thing
  stays. A removal that stops partway leaves its remnant there, and the next run finishes it.
- **A remnant is read for a write before it's finished.** Where a file in it, or a folder's making, is later than the
  start its name gives, a process wrote into it after its run began, as one can on Linux and macOS once it's moved,
  and it stays as a fault for the maintainer. So does a remnant whose name gives no start. A folder's write time
  doesn't count, since the removal's own deletions change it. Linux records no making, and macOS sets a file's making
  back with a back-dated write, so there a file in it counts by when its status last changed, which writing or copying
  it moves, and its folders don't count.
- **A thing is read again once it's moved aside.** Where something in it was written after the run started, a `.keep`
  file is now at its top, a session now holds it, or a worktree is now locked, it's moved back and stays. A hold
  written as it's moved finds it gone and fails, so no session holds what the run removes.
  A worktree is read again with its `.sandbox`, past the changes the run made there itself: the times of the folders
  it removed items from, and its `.removing` folder. A file made or written in that `.sandbox` after the run started
  keeps the worktree, and so does a new `.keep` file, repository or worktree there. So does an entry at its top that
  wasn't there at the worktree's verdict, whatever its name, since a folder moved in keeps its times, and one whose
  identity isn't the one the verdict read, since it was replaced. A hold in that `.sandbox`'s registry keeps the
  worktree too, whenever it was written. Where the read
  can't tell the run's own changes from another process's, the worktree stays, and the command says why.
  A write counts as made during the run where it's later than the run's start less a minute, taking the earlier of
  the run's own clock and the time the file system gives its lock as the run starts. Two clocks can differ, as WSL's
  and the Windows drive's do, and a clock can step back, as WSL's does by about a second.
  Where its path was made again meanwhile, it can't be moved back, so it waits in `.removing` as a `.kept` folder
  for the maintainer. Where it can't be renamed either, as while a process holds a file in it, a `.kept` file beside
  it marks it, and a later run leaves it there.
- **A branch is removed at the tip it was judged at,** in one step, so a commit that lands after its verdict keeps
  it. Just before the removal, the working trees are read again, and a branch one checked out, started rebasing,
  put in a rebase's updates or started bisecting from meanwhile stays. Its configuration goes with it, as
  `git branch -D` removes it. A branch that's a symbolic reference is removed itself, never the branch it names.
- **One run at a time works on a project.** A run holds a lock file in the main working tree's `.sandbox/.removing`,
  and a second run started meanwhile stops, naming it. Off Windows, a run denied access to the lock, as where a run
  on Windows holds it beside WSL, stops and says that a run on another system may hold it.
- **On Linux and macOS a rename succeeds while a process holds the folder,** so the window guards alone.
- **Who made a thing doesn't decide whether it goes.** Its maker's session has usually ended by the time the thing is
  found, and the guards protect what any session still uses.

## Who removes leftovers, and when

**A session runs `Remove-Leftover` in its project as it starts,** beside its check of the CI watcher. No work of its
own is in progress then, and the leftovers of every earlier session are there to find. An agent another session
started doesn't run it, since its orchestrator's work is in progress around it. The maintainer may run it at any
time.

- **`-WhatIf` lists what it would remove and what it keeps,** each with its reason, and removes nothing.
- **It acts on one project, and on the machine's Dev-Workflows home:** the repository its working directory is in, its
  worktrees and their `.sandbox`, its remote, and the home's [release checkouts](#release-checkouts). It never touches
  another project's files, anything else in the home, or another remote.
- **It reads the project's remote once,** in one fetch that prunes what the remote no longer has, and with `-WhatIf`
  once more. It reads the open pull requests in one call where a remote branch could be a leftover, within
  [the shared API limits](../agents.md#shared-api-limits). With `-WhatIf` it fetches without pruning, and reads what a
  prune would remove from the same fetch run dry, since a fetch that prunes removes the references it lists.
- **A tracking reference git can't read keeps every branch and worktree,** such as one whose object is missing. The
  run reads the tracking references before it fetches, and fetches nothing where one can't be read, since a removal's
  prune would drop the reference that the listing's fetch fails on, and the two would judge differently. A read of
  them that fails after the fetch keeps every branch and worktree too. The removal still reports each tracking
  reference its prune removed, read from their names, which git lists beside a missing object, where its fetch or a
  later read fails, since git prunes before it fetches. Where git can't list those names after the fetch, the run
  warns that what the prune removed can't be read.
- **A reason names what git reported,** what it wrote to its error stream, where a git command fails, rather than
  what it wrote as its output.
- **It fetches into the remote's tracking references alone,** by every configured refspec that fetches into them,
  whatever its source, with the negative ones, or by the standard one for its branches where none does, and never a
  submodule. A prune then
  removes a tracking reference and no tag, whatever the configuration says. A tracking reference is a remote branch
  only where every refspec that fetches into it names a branch, so a pull request's is neither stale nor a branch.
- **Only what the run read from the remote shows that a worktree's commits are saved:** the commits of the tracking
  references that a configured refspec fetches into from no source a negative refspec leaves out, less the symbolic ones
  and those its prune removes. git's prune passes over a symbolic reference and over one with any source left out, so
  either can hold what the remote no longer has. A tracking reference no configured refspec fetches into shows nothing
  either. With `-WhatIf` the listing leaves out what the prune would remove, so it judges as the removal does.
- **It needs git 2.41 or later,** whose `fetch --porcelain` the listing reads, and refuses an older one before it
  reads or changes anything.
- **The session's report names only what needs the maintainer:** each sensitive leftover it removed, and each fault
  it found, such as a worktree on a permanent branch. What it removed otherwise is trivia.
- **A project's first run is with `-WhatIf`,** once it takes `1.0.0-rc.4`. The session first marks what the project
  keeps and locks its slots, then shows the maintainer the one list. The session writes the maintainer's word on that
  list into the project's decision record, and runs without `-WhatIf` only where that record holds it. Every later run
  needs no ask.

### The permission

The machine rules gain one standing permission, an addition to what a session does on its own:

- remove what the tooling's `Remove-Leftover` finds no longer needed, where the project's release has it: in the
  project you work in, remote branches included, once the project's decision record holds the maintainer's word on
  its first run, listed with `-WhatIf`, and the release checkouts no install pins in the machine's Dev-Workflows home,
  once the home's first listing is confirmed.

The rule that removing a resource a session didn't create waits for the maintainer's word stays as it is. The new
permission covers only what the command finds under the guards. Anything else a session didn't make, and anything
the command keeps, still waits for the maintainer.

## No worktree holds a permanent branch

**A linked worktree never checks out a permanent branch:** `dev`, `candidate`, `main` or a `release/X.Y`. It works on
a branch of its own, or detached at a commit, as the gate slot is. The main checkout can then always switch to any of
them, since git refuses a branch that another worktree has checked out.

- **The rule is stated** in [Worktree slots](../agents.md#worktree-slots) and in `dev-workflows-orchestrating`,
  whose commands already make each slot on a branch of its own or detached.
- **`Remove-Leftover` enforces it as it runs.** A worktree on a permanent branch that's a leftover by its rule is
  removed. One in use is reported as a fault, naming the worktree and the remedy: `git switch --detach` in it, by
  the session that works there.

## Tracked files

A tracked design, document, test or probe that's no longer needed is removed by a commit, never by the cleanup. A
document follows the lifecycle [the documentation structure](documentation-structure-design.md#the-lifecycle) sets,
which removes a rejected document that adds no history. A test or a probe goes in the commit that removes what it
covers, since the commit carries what the change makes false.

## Compatibility

Three of the cleanup's project rules are breaking changes, which `1.0.0-rc.4` makes on the maintainer's decision, as
[the decision](../decisions.md#100-rc4s-worktree-and-cleanup-rules-are-breaking-changes-kept-mandatory) sets out:
a session runs `Remove-Leftover` as it starts, a linked worktree never checks out a permanent branch, and a long-lived
worktree slot is locked. They give every project one way of working with worktrees, keep a worktree from holding a
permanent branch, and keep a long-lived slot from being removed. A project following `1.0.0-rc.3` meets none of them
until it migrates, as the changelog's entry says. Everything else arrives as a compatible addition.

- **The command and the three rules** come with `1.0.0-rc.4`'s tooling, project rules and skills. A project on an
  earlier release has none of them, and its sessions go on as before until it takes `1.0.0-rc.4`.
- **The machine rules' new permission** names the command and holds only where the project's release has it. A
  session in a project on an earlier release reads it and finds nothing it applies to.
- **The machine rules' new rule on secrets** asks a session to remove what it writes, which every release's tooling
  allows. It leaves no project out of compliance.
- **An earlier release's tooling ignores `.keep` files and worktree locks.** git ignores a `.keep` file, since
  `.sandbox` is ignored whole, and a lock only stops a locked worktree from being moved or removed without `--force`.
- **The pin records** come with `1.0.0-rc.5`'s install command, and no release checkout goes before the home's first
  listing is confirmed. A project installed by an earlier release keeps its checkout until its release is installed
  again, which writes its record.
- **No file a project commits changes,** `dev-workflows.json` included, so the automation and the release tooling
  read every project as before.

## What the design adds

| Part | Files |
| --- | --- |
| The command | A component module for cleanup in `modules/`, joined to the manifest's nested modules and exports |
| Its cases | `tests/Modules.Tests.ps1`, on temporary repositories and folders in `.sandbox/tmp` |
| The tooling's own folders | Named in the cleanup module, beside the module functions that write them |
| The pin records | `commands/Install-Instructions.ps1`: a record for each install, with its cases in `tests/Commands.Tests.ps1` |
| The machine rules | `instructions/machine.md` and `docs/permissions.md`: the permission, and the rule on secrets |
| The project rules | `instructions/project.md`: run `Remove-Leftover` as a session starts |
| The rules in full | `docs/agents.md`: a section on leftovers and the guards, and the worktree rule in Worktree slots |
| The skill | `.claude/skills/dev-workflows-orchestrating/SKILL.md`: lock a long-lived slot, never a permanent branch |
| The tooling's reference | `README.md`: the command's row and its notes in The tooling |
| The records | `CHANGELOG.md`, with the first run's step for a project taking the release; `docs/features-status.md`; `docs/decisions.md` |

Dev-Workflows takes it as every project does: its sessions mark what its `.sandbox` keeps, lock its slots, give the
script its gates use a folder of its own, move the maintainer's own notes into a kept folder, and run the command once
with `-WhatIf` for the maintainer.

## Turned down

- **A step in the build or the gate:** a gate runs on snapshots while sessions work and in CI, where there's nothing
  to clean, and a check that removes files fails for more than a bug or a change.
- **A step in `Test-Machine`:** it checks the machine and reports, and a removal is neither.
- **A scheduled job:** it adds an install step, and its report reaches no session.
- **A record of which session made each item, as a guard:** its session has ended by the time the item is found, and
  the guards protect live work. The work registry records the session as a fact the listing shows, and a hold
  protects an item only while its session's process runs.
- **A keep list in `dev-workflows.json`:** its readers refuse a property they don't know, and what's kept is the
  machine's, not the repository's.
- **A shorter window for sensitive data:** the rule on secrets removes one when its step ends, and one window keeps
  one setting.
- **A holding area that keeps removed items for a while:** it would keep the secrets the cleanup removes, and the
  guards protect what's still in use.
- **A git hook that stops a worktree from taking a permanent branch:** a hook lives in each clone, unversioned, and
  Dev-Workflows installs none.
- **Removing an unmerged branch by its age:** its commits may exist nowhere else.
- **Reading which release each project pins from the projects themselves:** the machine keeps no list of its projects,
  and finding them means reading every folder.
- **Removing a release checkout by its age alone:** a project reads its checkout without writing to it, so a checkout
  in use looks as old as one no project needs.
- **Leaving the automation sync's pin record as it was after a run that couldn't read every repository's release:**
  a run that never reads them all would record nothing, while keeping the record's releases beside those read fails
  safe.
- **Judging a remnant on macOS by when its files were made:** a back-dated write sets a file's making back there, so
  a copy keeping its source's times would go unnoticed.
