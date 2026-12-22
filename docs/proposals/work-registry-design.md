# Work registry design

*Proposed for the maintainer's decision. It changes nothing until it's approved.*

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

A hold ends when its process ends, however it ends, as a run slot does. The cleanup tells a process from a later one
with the same ID by its start time.

## Concepts

- **A work item** is what the cleanup judges: an entry at the top of a `.sandbox`, or in one of its entry folders,
  `tmp`, `logs`, `probes`, `clones` and `worktrees`, as `probes/authorization` or `clones/aspnetcore`. A folder of
  50,000 extracted files is one item. The cleanup counts `probes` and `clones` as entry folders, beside `tmp` and
  `logs`. A `.keep` file at the top of an entry folder keeps that folder whole, as one at an item's top does, and
  at the top of `worktrees` it keeps the folder's other entries, each worktree keeping its own rule. A
  worktree in `worktrees` is an item too, and keeps its own rules, read from git. The tooling's folders and the
  registry aren't items, and branches aren't either.
- **A record** describes one item, in a file of its own: `.sandbox/.registry/items/<key>.json`, where the key is
  derived from the item's path. It's written once, as the item is registered, and holds:
  - the item's path in its `.sandbox`, and a GUID for this instance of it;
  - its identity, with the kind of system that read it: on Windows the volume and file ID of its top, and on Linux
    and macOS its inode;
  - when it was registered, and whether a command made it or the cleanup found it;
  - its purpose, where a command gave one;
  - the session that made it, where one is known.
- **A hold** says that someone is using an item, in a file of its own:
  `.sandbox/.registry/holds/<key>/<hold-id>.json`. It holds the session's ID, and either its process and the place
  it runs in, or the time the hold ends. Several sessions can hold one item at once, each through its own file.
  - **Its process** is the process's ID and start, read so that setting the clock can't move them. On Windows the
    start is the process's creation time, and on macOS its start time. On Linux it's the start in clock ticks since
    boot, from `/proc/<pid>/stat`, with the kernel's boot ID.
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
- **A hold's end** is a file of its own, `.sandbox/.registry/ended/<key>/<hold-id>.json`, with the time the hold
  ended. Its holder writes it, or the cleanup does once the hold's process has ended, before the hold's file is
  deleted.
- **A completion** is a file of its own, `.sandbox/.registry/completed/<key>.json`, with the time the work was
  completed and the session that completed it.
- **A hold, an end, a completion and an added identity each name the GUID of the record they belong to.** One whose
  GUID isn't its record's belongs to an earlier item at the path: it's passed over, and the next run removes it.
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
| Completed | Its work was completed, and nothing holds it | Judges it from its completion |
| Released | Nothing holds it, and its work wasn't completed | Judges it from the latest time it was registered, released or written |
| Uncertain | A record or a hold can't be read | Keeps it, and names why |

Of these, the Completed and Released items are judged. Each is eligible once the window has passed since the latest
of:

- when it was registered;
- when its last hold ended;
- when its work was completed;
- the newest write or creation time in it, as now;
- on Linux and macOS, the status-change time of its top.

Then every [guard](../accepted/cleanup-design.md#the-guards) applies as it does now. Eligibility in the registry
never removes anything by itself.

## Commands

| Command | What it does |
| --- | --- |
| `New-WorkItem` | Makes a folder in `.sandbox`, registers it with its purpose, and holds it for the calling session. `-Until` gives the hold an end time in place of a process. `-Persistent` writes its `.keep` file instead |
| `Enter-WorkItem` | Holds an existing item for the calling session, registering it first where it's new. `-Until` gives the hold an end time in place of a process |
| `Exit-WorkItem` | Releases the calling session's hold. `-Hold` ends the hold it names instead, writing its end, as the cleanup ends a hold whose process ended. It refuses a hold whose process it sees running, naming the process. Since that hold is another session's, a session runs it only on the maintainer's word |
| `Complete-WorkItem` | Records the work as completed, and releases the calling session's hold |
| `Get-WorkItem` | Lists each item with its state, purpose, holders, times, and the date it can become eligible |
| `Remove-Leftover` | Registers new items, ends the holds whose process has ended, and judges and removes as now |

`Get-WorkItem` reads the registry and the file system: it walks each item it judges for its newest write, as the
cleanup does, and reads no git state and no remote. Its time is that walk's, measured as
[Measuring it](#measuring-it) sets out. `Remove-Leftover -WhatIf` adds git's state and the remote, and names the
guard that keeps each thing. With `-WhatIf` the cleanup changes
nothing: it reports what it would register, the holds it would end, and what it would remove.

Under the project rules, a session would make an item that outlives one command through `New-WorkItem`, and hold an
existing one it uses through `Enter-WorkItem`. The tooling's own commands make few items that outlive a run: the
gate's work folder and the tests' folders go when their run ends, and the tooling's folders are kept by the module's
list. The cleanup's registration of what it finds covers the rest, as clones, probes and logs made by ordinary
commands.

## Writing the registry

Every change to the registry is one atomic step, so nothing needs a registry-wide lock:

- **A file is created whole:** written under a temporary name, then moved to its own name without replacing what's
  there. A reader sees it whole or not at all. Where two writers register one path at once, the first move wins and
  the second reads its record. A second completion finds the first, and leaves it.
- **A hold is its holder's own file,** made and deleted by its holder, and deleted by the cleanup once its process
  has ended or its time has passed, each after writing the hold's end.
- **The cleanup alone deletes a record, an end or a completion,** with its item, under the one-run lock. It keeps
  only the newest end of each item, so the registry holds no history of removed items or ended holds.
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

1. `Enter-WorkItem` writes its hold, then checks that the item is still at its path.
2. The cleanup moves the item aside, then reads its holds again, and moves it back where one appeared.

If the cleanup's second read finds no hold, the hold was written after the move, so the session's check finds the
item gone, and `Enter-WorkItem` fails, naming it. A path made again during the move is caught as now.

## Path reuse

An item removed and made again at the same path is a new item, and never inherits the old one's times:

- **The cleanup deletes a record in the step that removes its item.** A record whose item has gone some other way is
  deleted at the next run, so the registry holds only live items.
- **Each run compares the item's identity with its record's.** A difference makes it a new item, registered now.
- **On Windows, the identity is the file ID,** read through the system's `GetFileInformationByHandleEx`, as the
  module already calls the system to delete a read-only file. A folder made again at a path gets a new file ID: NTFS
  counts a reused file record's sequence number into it. The file system's tunneling restores a removed file's
  creation time and short name, never its file ID.
- **On Linux and macOS, the identity is the inode alone.** A mount's device number differs between distributions and
  can change when WSL starts again, and the record's key already fixes the path.
- **On Linux and macOS, a new item can reuse a freed inode.** It can then pass the identity check, but the
  status-change time of its top is no earlier than when it was made, so the window still counts from then.
- **An identity is compared only with one a system of the same kind read.** A `.sandbox` on a Windows drive is read
  by Windows and by WSL, which give the same folder different identities. Each kind of system adds its own identity
  beside the record, once, in a file of its own: `.sandbox/.registry/items/<key>.<kind>.json`.
  - A run that finds no identity of its kind compares the time of the item's top with the registration: its creation
    time on Windows, and its status-change time on Linux and macOS.
  - Where the top's time is earlier, it's the same item, and the run adds its identity.
  - Where it's later, the run can't tell an item made again from a change at the top, so the record, its GUID and
    its holds stay as they are, and it adds no identity. The window counts from the top's time anyway, as its latest
    time, and the next run of that kind compares the times again.
  - A run of a kind whose identity the record holds finds an item made again by its identity.
  - On Windows, an archiver that restores a folder's creation time can hide an item made again from a run that reads a
    Linux record, as it hides an item's age today.

## Failure cases

| Failure | What happens |
| --- | --- |
| The registry is missing | Every item is new: registered at the next run and kept for the window |
| A record can't be parsed | Its item is new, and the run names the record it replaced |
| A hold can't be parsed | Its item stays, as Uncertain, and the run names the hold |
| A hold's process ended without releasing it | The cleanup ends the hold, and the window counts from then |
| A session forgets to release its hold | The hold ends with the session's process, or at its end time |
| A process ID is reused | The hold records its process's start time, and a different start time ends it |
| A hold's process is in another place, as a hold taken in WSL that a run on Windows reads | Its item stays, as Uncertain, and the run names the hold. A run in the hold's own place ends it once its process has ended |
| A hold's place started again, after a reboot or a WSL distribution's stop | A run in that place finds no process with the hold's ID and start, and ends the hold. On Linux the boot ID tells a start after a reboot from one before it |
| A hold's place never comes back, as a container rebuilt or a WSL distribution removed | Its item stays, as Uncertain, and every run names the hold and its place. `Exit-WorkItem -Hold` ends it, and the window counts from then |
| Two PID namespaces share a place, as a WSL distribution cloned from another, a container given its host's machine ID and host name, or a session that runs wholly in a sandbox with a namespace of its own | A run in one can't see the other's processes, so it ends the other's holds while they run. The window still keeps an item that's written to, and a hold there that gives an end time is judged by it alone |
| A hold's process start time can't be read | Its item stays, as Uncertain, and the run names the hold |
| The host process outlives the conversation, as after `/clear` | The hold lasts until the process ends, unless `Exit-WorkItem` ends it first |
| A resumed conversation runs in a new process | Its old holds end with the old process, and the window counts from then. It holds its items again through `Enter-WorkItem` |
| A write was interrupted | The old record stays; the temporary file goes at the next run |
| The registry is removed by hand | As if it were missing |

## What changes in the cleanup, and what stays

- **Replaced:** for an item made through `New-WorkItem`, or registered when first found, its registration time
  replaces the creation time as the floor of its window. An item that arrives with old times is new on arrival, on
  every system.
- **Reduced:** on Linux and macOS, the status-change time is read for each item's top alone, through `Get-Item`, in
  the process. In WSL on the machine's drive, reading it for every entry through `Get-ChildItem` took about 3.8 seconds
  for 2,040 entries, against 1.4 seconds for .NET's enumeration, which the cleanup reads through. Reading the top alone costs one read for
  each item.
- **Kept:** `.keep`, the tooling's folders, the guards for unsaved work, the branch and worktree rules, the move aside
  and the check that follows it, the one-run lock, the sensitive items first, and `-WhatIf`'s promise.
- **Uncovered:** a tool that extracts into an item already registered, while nothing holds it, inside a subfolder
  whose times it sets back. Only a status-change time for every entry would see that, at the cost above.

## The cleanup's open findings

Adding the registry resolves none of the cleanup's findings on its own. Each point the cleanup keeps as it is, or
leaves open, against this design:

| Finding | With the registry |
| --- | --- |
| The one-run lock in the main working tree's `.sandbox/.removing` | Stays. It also orders the cleanup's own registry deletions |
| A read-only file on a volume without the delete that passes over the read-only attribute stays, with a warning | Stays. The registry decides what's eligible, never how a thing is deleted |
| On Windows, an item's time reads the creation time an archiver restored | Closed for every registered item, whose window counts from its registration |
| A worktree moved by hand is matched to its record by the name its git folder ends in | Stays. A worktree keeps git's record, and the registry names no git folder |
| On Linux, an item's time is its newest write time alone | Closed by registration, with the status-change time of each item's top. An extraction into a registered item's subfolder while nothing holds it stays uncovered, as [What changes in the cleanup](#what-changes-in-the-cleanup-and-what-stays) says |
| A tooling folder replaced under the same name by another old folder, between a worktree's verdict and its move | Closed where the verdict records the identity of each entry at the `.sandbox`'s top, as a record does |
| A path spelled in another case, on a volume whose case rule the comparison doesn't follow, as macOS's default volume or a case-sensitive Windows folder | Open, for the maintainer's decision. The registry inherits it, since a record's key comes from its path, so a key is made from the path as the file system lists it |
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

## Recommendation

Build C, in two steps, each its own release's work:

1. **B, the registration records, in place of the paused status-change time,** with the file ID on Windows, the
   status-change time of each item's top on Linux and macOS, and `probes` and `clones` as entry folders. It closes
   the extraction gap on every system, and the Windows archiver's limit with it, with no rule for sessions, and it's
   the base C builds on.
2. **The holds and the commands,** with the rule for sessions, as a compatible addition.

Which release takes each step is the maintainer's decision. `1.0.0-rc.4` can carry the first step, or keep the Linux
limit stated and carry neither.

## Related decisions

- [`1.0.0-rc.4` waits for the cleanup's fixes, and its first removal for a fresh
  list](../../DECISIONS.md#100-rc4-waits-for-the-cleanups-fixes-and-its-first-removal-for-a-fresh-list)
- [The cleanup design's turned-down record of which session made each
  item](../accepted/cleanup-design.md#turned-down), which this design reopens. A record of who made an item still
  says nothing of whether it's needed. A record of who holds it now does.
