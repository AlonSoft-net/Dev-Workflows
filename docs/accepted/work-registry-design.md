# Work registry design

*Approved by the maintainer on December 22, 2026, as option C, built in two steps after `1.0.0-rc.4`, as
[the decision](../../DECISIONS.md#100-rc4-waits-for-two-git-fixes-and-the-work-registry-is-approved-for-after-it)
sets out, and built in `1.0.0-rc.5`.*

The cleanup decides whether a `.sandbox` item is still needed by one measure, the window: seven days in which nothing
wrote to it. That measure fails in two ways:

- **Work can use an item without writing to it.** A session can read a clone, extracted documentation or a database
  for two weeks. After seven days the item reads as finished work, and only a `.keep` file keeps it.
- **An item's times can say nothing of when it came.** An extraction keeps the archive's write times. On Linux .NET
  reads no time a file was made, so the extracted item reads as old. On Windows an archiver restores the creation time
  when asked to, as 7-Zip does with `-mtc`.

A work registry records each item's lifecycle: when the project first had it, why it exists, who holds it now, and
when its work ended. The cleanup then decides by what the registry records, and keeps the file system's times and
git's state as safeguards. This design answers the maintainer's proposal of December 22, 2026, and is weighed against
the alternatives under [Alternatives](#alternatives).

## What a registry can know

A registry knows what a command tells it, and what the cleanup observes:

- **When an item first existed,** from the command that made it, or from the first cleanup run that found it.
- **Why it exists,** from the command that made it.
- **Who holds it now,** from the commands that hold and release it.
- **When its work ended,** from the command that completes it.

It can't see use that no command declares. A session that reads a clone with ordinary tools tells the registry
nothing. Active use therefore rests on a declaration, as in the proposal.

A declaration can last a whole session without renewal, bound to a process that lives as long as the session:

- **In Claude Code,** every command has `CLAUDE_PID` and `CLAUDE_CODE_SESSION_ID`. `CLAUDE_PID` names the Claude Code
  host process, the one the editor or the terminal started. That process can outlive a conversation, as after
  `/clear`, and a resumed conversation can run in a new one. A hold bound to it lasts at least as long as the
  conversation that took it.
- **Elsewhere,** a hold binds to the PowerShell process that calls the command, which for a person is their
  terminal's shell. A script run as one `pwsh -Command` ends with that command, so a hold that has to outlive it
  gives an end time instead.

A hold in a place with no machine ID, as most containers are, gives an end time wherever it's taken, as
[a hold](#concepts) sets out.

A hold ends when its process ends, however it ends. The cleanup tells a process from a later one
with the same ID by its start time.

## Concepts

- **A work item** is what the cleanup judges: an entry at the top of a `.sandbox`, or in one of its entry folders,
  `tmp`, `logs`, `probes`, `clones` and `worktrees`, as `probes/authorization` or `clones/aspnetcore`. A folder of
  50,000 extracted files is one item. The cleanup counts `probes` and `clones` as entry folders, beside `tmp` and
  `logs`. A `.keep` file at the top of an entry folder keeps that folder whole, as one at an item's top does, and
  at the top of `worktrees` it keeps the folder's other entries, each worktree keeping its own rule. A
  worktree in `worktrees` is an item too, and keeps its own rules, read from git. The registry and the cleanup name an
  item by this one rule. The cleanup registers no worktree, and a hold a session takes on one keeps it. The cleanup
  ends a worktree's holds as an item's, and its window counts from its last hold's end. The tooling's folders and the
  registry aren't items, and branches aren't either.
- **A record** describes one item, in a file of its own: `.sandbox/.registry/items/<key>.json`, where the key is
  derived from the item's path. It's written once, as the item is registered, and holds:
  - the item's path in its `.sandbox`, and a GUID for this instance of it;
  - when it was registered, and whether a command made it or the cleanup found it;
  - its purpose, where a command gave one;
  - the session that made it, where one is known;
  - for a reference clone `New-WorkItem -Clone` made, the remote it was cloned from and every commit its references
    held once it was made.

  The identity the kind of system that registered it read is written beside it as it's registered, in the file
  [Identity](#identity) names.
- **A hold** says that someone is using an item, in a file of its own:
  `.sandbox/.registry/holds/<key>/<hold-id>.json`. It holds the session's ID, the time it was taken, and either its
  process and the place it runs in, or the time the hold ends. Several sessions can hold one item at once, each
  through its own file.
  - **Its process** is the process's ID and start, read so that setting the clock can't move them. On Windows the
    start is the process's creation time, and on macOS its start time, as `ps` gives it in the C locale and UTC. On
    Linux it's the start in clock ticks since boot, from `/proc/<pid>/stat`, with the kernel's boot ID and the process's
    PID namespace, from `/proc/<pid>/ns/pid`.
  - **Its place** is the machine ID every process there reads, with the host name. The machine ID is the
    `MachineGuid` Windows keeps under its cryptography key, read from the registry's 64-bit view, `/etc/machine-id`
    on Linux, and the platform UUID on macOS. Each WSL distribution installed on its own has a machine ID of its
    own, so two distributions are two places, and so are a distribution and its Windows host, though all share a
    host name. The host name tells apart two containers made from one image.

  A place with no machine ID binds no hold to a process: each hold there takes an end time, and the command that
  holds refuses one without it, naming why. An empty `/etc/machine-id`, or one that reads `uninitialized`, is no
  machine ID. The command refuses a hold too where it can't read the process it binds to, and names why. By the same
  test, a cleanup run that can't read the process its own session's hold would bind to, as in a sandbox with a PID
  namespace of its own, ends no hold bound to a process: it keeps each as Uncertain, and names it.

  A run ends a hold bound to a process only where it observes the process table the hold's process ran in, and finds
  no process there with the hold's ID and start:
  - **In the hold's place, on Windows,** it reads the machine's processes.
  - **In the hold's place, on Linux,** its own PID namespace must be the hold's, under the same boot ID. A different
    boot ID ends the hold, since no process outlives its kernel's boot, as on Windows none outlives a restart. Both
    rest on one place running one system at a time.
  - **Anywhere else,** as another place, or another PID namespace under the same boot, the hold stays Uncertain. Its
    item stays until its holder releases it, its end time passes, or the maintainer ends it through
    `Exit-WorkItem -Hold`.
- **A hold's end** is a file of its own, `.sandbox/.registry/ended/<key>/<hold-id>.json`, with the time the hold
  ended. Its holder writes it, or the cleanup does once the hold's process has ended, before the hold's file is
  deleted.
- **A completion** is a file of its own, `.sandbox/.registry/completed/<key>/<completion-id>.json`, with the time the
  work was completed and the session that completed it. Work completed, held again and completed again leaves two,
  and the newer one counts.
- **A hold, an end, a completion and an added identity each name the GUID of the record they belong to.** One whose
  GUID isn't its record's belongs to an earlier item at the path: it's passed over, and the next run removes it. A
  record written afresh where its record is damaged or lost takes the GUID its newest hold that can be parsed names, so
  the holds that record left stay in force.
- **A `.keep` file** keeps an item for good, as now. Persistence stays in the item itself, so it survives a lost
  registry and moves with the item. `New-WorkItem -Persistent` writes it.

Each `.sandbox` has a registry of its own, so a worktree's records go with the worktree. No file in it is ever
rewritten, so no two writers can lose each other's change. Records, holds, ends and completions contain no
credential, token or file content.

## The lifecycle

An item's state comes from its record, its holds, its `.keep` file and the file system, and is never stored:

| State | When | What the cleanup does |
| --- | --- | --- |
| Held | A hold whose process runs, or whose end is ahead | Keeps it |
| Persistent | A `.keep` file is at its top | Keeps it |
| New | No record, or a record whose identity isn't the item's | Registers it, without `-WhatIf`, and keeps it |
| Completed | Its newest completion is later than every hold's start, and nothing holds it | Judges it from its completion |
| Released | Nothing holds it, and no completion is later than every hold's start | Judges it from the latest time it was registered, released or written |
| Uncertain | A record or a hold can't be read, a hold can't be judged, or its identity can't be confirmed | Keeps it, and names why |
| Worktree | A linked worktree, which `Get-WorkItem` names | Leaves it to the worktree rule |

The newest event decides between Completed and Released: work completed, then held again and released without a
second completion, is Released, and `Get-WorkItem` gives its latest completion beside the hold that followed it.

Of these, the Completed and Released items are judged. Each is eligible once the window has passed since the latest
of:

- when it was registered, or first read by the kind of system that judges it, as [Identity](#identity) sets out;
- when its last hold ended;
- when its work was last completed;
- the newest write or creation time in it, as now;
- on Linux and macOS, the status-change time of its top.

Then every [guard](../accepted/cleanup-design.md#the-guards) applies as it does now. Eligibility in the registry
never removes anything by itself.

## Commands

| Command | What it does |
| --- | --- |
| `New-WorkItem` | Makes a folder in `.sandbox`, registers it with its purpose, and holds it for the calling session. `-Until` gives the hold an end time in place of a process. `-Persistent` writes its `.keep` file instead. Where a step fails once it made the folder, the folder goes, unless a hold of it stands. A folder another made at the path as it ran stays, and the call fails |
| `Enter-WorkItem` | Holds an existing item for the calling session, registering it first where it's new, or registering it afresh where its record is damaged, lost or an earlier item's, as the cleanup would. `-Until` gives the hold an end time in place of a process |
| `Exit-WorkItem` | Releases the calling session's hold. `-Hold` ends the hold it names instead, writing its end, as the cleanup ends a hold whose process ended. It refuses a hold whose process it sees running, naming the process. Since that hold is another session's, a session runs it only on the maintainer's word |
| `Complete-WorkItem` | Records the work as completed, and releases the calling session's hold |
| `Get-WorkItem` | Lists each item with its state, purpose, holders, times, and the date it can become eligible |
| `Remove-Leftover` | Registers new items, ends the holds whose process has ended, and judges and removes as now |

`Get-WorkItem` reads the registry and the file system: it walks each item it judges for its newest write, as the
cleanup does, and reads git's list of worktrees, to name a worktree only where git lists it, and no other git
state and no remote. Its time is that walk's, measured as
[Measuring it](#measuring-it) sets out. `Remove-Leftover -WhatIf` adds git's state and the remote, and names the
guard that keeps each thing. With `-WhatIf` the cleanup registers
nothing, ends no hold and removes nothing: it reports what it would register, the holds it would end, and what it
would remove. Its fetch still moves the remote's tracking references, as any fetch does.

Under the project rules, a session would make an item that outlives one command through `New-WorkItem`, and hold an
existing one it uses through `Enter-WorkItem`. The tooling's own commands make few items that outlive a run: the
gate's work folder and the tests' folders go when their run ends, and the tooling's folders are kept by the module's
list. The cleanup's registration of what it finds covers the rest, as clones, probes and logs made by ordinary
commands.

## Writing the registry

Every change to the registry is one atomic step, so nothing needs a registry-wide lock:

- **A file is created whole:** written under a temporary name, then moved to its own name without replacing what's
  there. A reader sees it whole or not at all. Where two writers register one path at once, the first move wins and
  the second reads its record.
- **A hold is its holder's own file,** made and deleted by its holder, and deleted by the cleanup once its process
  has ended or its time has passed, each after writing the hold's end.
- **The cleanup alone deletes an end or a completion, and a record with its item,** under the one-run lock, each file
  written before the run started, so a hold taken as the item is removed stays for the next run. It keeps only the
  newest end and the newest completion of each item, so the registry holds no history of removed items, ended holds or
  earlier completions.
- **A record that's damaged, lost or an earlier item's is replaced by whichever registers the item afresh,** the
  cleanup or a command that holds it. It deletes the record, and the identities beside it that name no GUID the item
  keeps, only while the record is still the one it judged, so a record another writer made since stays.
- **A reader opens a registry file letting others delete or rename it,** as `FileShare.Delete` does on Windows, so
  a reader never holds up a writer. Where the system still refuses a delete or a move, as while a virus scanner holds
  the file, the writer tries again for a few seconds, then names the file and stops.
- **A temporary file an interrupted write leaves** is ignored, and the next cleanup run removes it.
- **The registry is a tooling folder.** It's never an item, and it's kept whole. Where the cleanup reads a worktree's
  `.sandbox` for what stays, or for writes after the worktree is moved aside, it passes over the registry's files the
  run wrote itself. A hold written there keeps the worktree. A worktree's window passes over its registry, unlike
  the tooling's other folders, since each run's own registrations would otherwise keep the worktree for another
  window. Its holds keep it as holds do.

### A hold taken while the item is removed

A session can hold an item between the cleanup's judgement and its removal. Two orderings, each step a file system
operation, rule that race out:

1. `Enter-WorkItem` reads the item's record and its identity, writes its hold naming the record's GUID, then checks
   that the item at the path still has that record, by its GUID, and that identity, where its kind of system
   confirms identities on that file system. Where either changed, it deletes its hold and fails, naming why.
2. The cleanup moves the item aside, then reads its holds again, and moves it back where one names the GUID its
   verdict read or the GUID of the item's record now, as a command that replaced a stale record holds it under, or
   where one can't be read.

If the cleanup's second read finds no hold, the hold was written after the move, so the session's check finds the
item gone, and `Enter-WorkItem` fails, naming it. An item removed and made again at the path between the session's
read and its check has another identity, or another record once it's registered, so the check fails too. A path made
again during the move is caught as now. `New-WorkItem` makes its folder, registers it and holds it in the same order,
so a registration the cleanup makes first is read and held rather than replaced.

Cases force each ordering at one path, through a step the tests can hold: a removal against a hold, an item replaced
against a hold, two registrations, and a registration against a hold.

## Identity

An item removed and made again at the same path is a new item, and never inherits the old one's times. The registry
tells it by the identity of the item's top, and keeps an item, with a fresh window, wherever it can't confirm that
identity.

- **The cleanup deletes a record in the step that removes its item.** A record whose item has gone some other way is
  deleted at the next run, so the registry holds only live items.
- **An identity is read by one kind of system, on one file system,** and names both:
  - **On Windows,** the volume's serial number and the top's 128-bit file ID, read through the system's
    `GetFileInformationByHandleEx`, as the module already calls the system to delete a read-only file.
  - **On Linux and macOS,** the file system's ID, the top's inode, and the top's birth time: on Linux through
    `statfs` and `statx`, called in the process, and on macOS through one `stat` call for every item's top, which
    gives `st_birthtime`. The same calls give the top's status-change time.
- **An identity is confirmed only where a reused one can't repeat it:**
  - on Windows, on NTFS and ReFS, whose file IDs a folder made again never takes, since NTFS counts a reused file
    record's sequence number into its ID;
  - on Linux and macOS, where the file system records a birth time, since a folder made again in a freed inode has a
    later one.

  Elsewhere, as WSL reading a Windows drive, which gives no birth time, runs of that kind confirm nothing there: they
  keep each registered item, name why, and write nothing, and runs of the other kind judge it. The file system's
  tunneling restores a removed file's creation time and short name, never its file ID.
- **Each kind of system, on each file system, records the identity it first reads, once,** in a file of its own:
  `.sandbox/.registry/items/<key>.<kind>-<file-system>.json`, beside the record.
  - **A run that finds no identity for its kind and file system** adds one, and its window counts from then. This is
    the case for another kind of system, a file system that changed and a mount that was replaced. The record, its
    GUID and its holds stay as they are, since nothing shows the item was made again.
  - **A run whose identity matches the one recorded** judges the item by its record.
  - **A run whose identity differs from the one recorded,** on the same file system, finds an item made again: the
    cleanup, or a command that holds the item, replaces the record, and the old record's holds, ends and completions are
    passed over.
- **A path is compared in the spelling the file system gives.** Each component is resolved to the name its folder
  lists, and links and junctions as the cleanup resolves them now, and the two paths are then compared exactly. So two
  spellings of one item give one record, on a volume of either case rule, and two items whose names differ in case
  alone stay two where the volume tells them apart. A record's key is made from that spelling. Cases cover
  case-insensitive and case-sensitive folders on Windows, case-sensitive Linux file systems, a Windows drive read from
  WSL, macOS's case-insensitive volume and a case-sensitive one where the runner has it, links and junctions, and
  paths whose middle components differ in case.

## Failure cases

| Failure | What happens |
| --- | --- |
| The registry is missing | Every item is new: registered at the next run and kept for the window |
| A record can't be parsed | Its item is new, and the run names the record it replaced. The new record takes the GUID the record's holds name, so each hold that can be parsed stays in force |
| A record is lost and its holds stay | Its item is new, and its new record takes the GUID its holds name, so they stay in force |
| A hold can't be parsed | Its item stays, as Uncertain, and the run names the hold |
| A hold's process ended without releasing it | The cleanup ends the hold, and the window counts from then |
| A session forgets to release its hold | The hold ends with the session's process, or at its end time |
| A process ID is reused | The hold records its process's start time, and a different start time ends it |
| A hold's process is in another place, as a hold taken in WSL that a run on Windows reads | Its item stays, as Uncertain, and the run names the hold. A run in the hold's own place ends it once its process has ended |
| A hold's place restarted, as a reboot | A run in that place finds no process with the hold's ID and start, or on Linux another boot ID, and ends the hold |
| A WSL distribution stopped and started again under the same boot | The run's PID namespace isn't the hold's, so the hold stays Uncertain until its holder releases it, its end time passes, or the maintainer ends it |
| A hold's place never comes back, as a container rebuilt or a WSL distribution removed | Its item stays, as Uncertain, and every run names the hold and its place. `Exit-WorkItem -Hold` ends it, and the window counts from then |
| Two PID namespaces share a place, as a WSL distribution cloned from another, a container given its host's machine ID and host name, or a session that runs wholly in a sandbox with a namespace of its own | A run in one never judges the other's holds: each stays Uncertain, so each item stays until its hold is released, its end time passes, or the maintainer ends it |
| An item's identity can't be confirmed, or was first read by this kind of system or on this file system | It stays, and the run names why. A first reading restarts its window, and holds stay in force |
| A hold's process start time can't be read | Its item stays, as Uncertain, and the run names the hold |
| The host process outlives the conversation, as after `/clear` | The hold lasts until the process ends, unless `Exit-WorkItem` ends it first |
| A resumed conversation runs in a new process | Its old holds end with the old process, and the window counts from then. It holds its items again through `Enter-WorkItem` |
| A write was interrupted | The old record stays; the temporary file goes at the next run |
| The registry is removed by hand | As if it were missing |

## What changes in the cleanup, and what stays

- **Replaced:** for an item made through `New-WorkItem`, or registered when first found, its registration time
  replaces the creation time as the floor of its window. An item that arrives with old times is new on arrival, on
  every system.
- **Reduced:** on Linux and macOS, the status-change time is read for each item's top alone, with its identity. In WSL on the machine's drive, reading it for every entry through `Get-ChildItem` took about 3.8 seconds
  for 2,040 entries, against 1.4 seconds for .NET's enumeration, which the cleanup reads through. Reading the top
  alone costs one read for each item.
- **Kept:** `.keep`, the tooling's folders, the guards for unsaved work, the branch and worktree rules, the move aside
  and the check that follows it, the one-run lock, the sensitive items first, and `-WhatIf`'s promise.
- **Uncovered:** registration finds an item when it first arrives, and sees nothing done inside one already
  registered. A tool that extracts into a registered item, while nothing holds it, inside a subfolder whose times it
  sets back, goes unseen. Only a status-change time for every entry would see that, at the cost above.

## The cleanup's open findings

Adding the registry resolves none of the cleanup's findings on its own. Each point the cleanup keeps as it is, or
leaves open, against this design:

| Finding | With the registry |
| --- | --- |
| The one-run lock in the main working tree's `.sandbox/.removing` | Stays. It also orders the cleanup's own registry deletions |
| A read-only file on a volume without the delete that passes over the read-only attribute stays, with a warning | Stays. The registry decides what's eligible, never how a thing is deleted |
| On Windows, an item's time reads the creation time an archiver restored | Closed for every registered item, whose window counts from its registration |
| A worktree moved by hand is matched to its record by the name its git folder ends in | Stays. A worktree keeps git's record, and the registry names no git folder |
| On Linux, an item's time is its newest write time alone | Narrowed: registration closes it for an item's arrival, with the status-change time of each item's top. An extraction into a registered item's subfolder while nothing holds it stays uncovered, as [What changes in the cleanup](#what-changes-in-the-cleanup-and-what-stays) says |
| A tooling folder replaced under the same name by another old folder, between a worktree's verdict and its move | Closed where the verdict records the identity of each entry at the `.sandbox`'s top, as a record does |
| A `.sandbox` item that holds a repository with a commit stays, since the cleanup reads no remote but the project's | Closed for a disposable reference copy: `New-WorkItem -Clone` clones it and records every commit its references hold once it's made. It holds no work of its own while its references and their reflogs reach no commit beyond those, and it holds no change, no file git doesn't ignore and no stash. A repository made for development, or found without enough known about its purpose and history, stays, as [the decision](../../DECISIONS.md#a-repository-inside-a-sandbox-item-stays-where-it-holds-a-commit) sets out |
| A path spelled in another case, on a volume whose case rule the comparison doesn't follow, as macOS's default volume or a case-sensitive Windows folder | Closed by the first step, which compares paths in the spelling the file system gives, as [Identity](#identity) sets out |
| The fixes `1.0.0-rc.4` carries: the prune, the removal at a branch's judged tip, the git floor and the worktree's reread | Unchanged. Each reads git or the file system, which the registry doesn't replace |

## Measuring it

Each step is measured in [paired runs](../verification.md#measuring-a-change-made-for-speed-or-memory) against the
commit before it, on three file systems: NTFS on Windows, ext4 in WSL, and the Windows drive read from WSL. Each holds
a representative `.sandbox`: 200 items, among them a clone, a folder of 50,000 extracted files and 1,000 logs, with a
hold on a tenth of them.

- **`Remove-Leftover -WhatIf` and `Get-WorkItem`,** each run whole.
- **`New-WorkItem`, `Enter-WorkItem` and `Exit-WorkItem`,** each called a hundred times, as an ordinary command
  calls them.

Where a step costs a command more than a tenth of a second, or the cleanup's run more than a tenth of its time, the
measurement goes to the maintainer before the step lands.

## Migration

- **The commands are additions.** A project that doesn't use them keeps its items through the cleanup's
  registration and the window.
- **The first run with the registry registers every item it finds,** so nothing in `.sandbox` is removed for the
  window after it. A list the maintainer approved before the registry shows the same things a week later, except
  that each entry of `probes` and `clones` shows in place of its folder, unless a `.keep` file at the folder's top
  keeps it whole.
- **The rule that a session makes and holds its items through the commands** asks a session to work a certain way
  from then on, and nothing of a project's files, settings or worktrees. So it's a compatible addition, as
  [the decision on `1.0.0-rc.4`'s other rules](../../DECISIONS.md#100-rc4s-other-new-rules-are-compatible-additions)
  counts such rules. Without it, holds are rare, and the registry gives the registration times alone.
- **`.keep` files stay valid** and keep their meaning.

## Alternatives

| Option | What it gives | What it costs |
| --- | --- | --- |
| A. The window, with the status-change time of every entry on Linux and macOS | Extracted items read as new on every system | About 2.7 times the enumeration through the provider, or native interop to avoid it. Read-only use still needs `.keep` |
| B. Registration records alone, written by `Remove-Leftover` | Extracted items are new on every system, with one writer and nothing for sessions to do | Read-only use still needs `.keep` |
| C. This design: B, with holds bound to the session's process, and the commands | Read-only use protected while a session holds it, every item explained, the same lifecycle on every system | Five commands, a rule for sessions, and the registry's failure handling to test on three systems. Outside Claude Code, a hold binds to the calling shell or takes an end time |
| D. The proposal as sketched: one record for each item that sessions update, with its last use, its completion and its retention, a lock file for each item and a lease for a session's short commands, and `.keep` folded into the registry once its files are migrated | The same as C, and one retention mechanism in the end | Every session that uses an item rewrites its record, so concurrent sessions need the item's lock to keep each other's changes. Retention held in the registry is lost with a lost registry, so `.keep` stays protected beside it until the migration ends |
| E. A Claude Code hook that records each path a tool's input names | Use recorded without declarations | It sees a path only where a tool's input names it, never the clone a script reads. It runs a process on every tool call. Outside Claude Code it records nothing, and Dev-Workflows would install a hook for the first time |

## Steps

C is built in two steps after `1.0.0-rc.4`, each a compatible addition:

1. **Registration:** the records, the cleanup's registration of each item it finds, a fresh window for a newly found
   item, the identities and their confirmation, the paths in the file system's spelling, `.keep` as now, the guards
   against a reused path, the registry's recovery from loss and damage, and the measurements. It replaces the paused
   status-change time, with the status-change time of each item's top on Linux and macOS, and `probes` and `clones`
   as entry folders. It closes the gap for an item that arrives with old times, on every system, and the Windows
   archiver's limit with it, with no rule for sessions.
2. **Holds and commands:** `New-WorkItem`, `Enter-WorkItem`, `Exit-WorkItem`, `Complete-WorkItem` and
   `Get-WorkItem`, several holders at once, holds bound to a process and holds that end at a time given through
   `-Until`, and the rule for sessions, with the tooling's commands that make items.

## Related decisions

- [A repository inside a `.sandbox` item stays where it holds a
  commit](../../DECISIONS.md#a-repository-inside-a-sandbox-item-stays-where-it-holds-a-commit)
- [`1.0.0-rc.4` waits for two git fixes, and the work registry is approved for after
  it](../../DECISIONS.md#100-rc4-waits-for-two-git-fixes-and-the-work-registry-is-approved-for-after-it)
- [`1.0.0-rc.4` waits for the cleanup's fixes, and its first removal for a fresh
  list](../../DECISIONS.md#100-rc4-waits-for-the-cleanups-fixes-and-its-first-removal-for-a-fresh-list)
- [The cleanup design's turned-down record of which session made each
  item](../accepted/cleanup-design.md#turned-down), which this design reopens. A record of who made an item still
  says nothing of whether it's needed. A record of who holds it now does.
