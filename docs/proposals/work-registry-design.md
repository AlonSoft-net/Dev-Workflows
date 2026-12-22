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

A declaration can last a whole session without renewal. Every command a Claude Code session runs has the session's
own process ID in `CLAUDE_PID` and its ID in `CLAUDE_CODE_SESSION_ID`, as this session's commands showed on Windows.
A hold bound to that process lasts while the session runs, and ends when the process ends, however it ends. A run slot
works the same way, through a lock its process holds open. Where neither variable is set, as for a person in a
terminal or another agent, a hold ends at a time its maker gives.

## Concepts

- **A work item** is what the cleanup already judges: an entry at the top of a `.sandbox`, or in its `tmp`, `logs` or
  `worktrees` folder. A folder of 50,000 extracted files is one item. The tooling's folders and the registry aren't
  items. Branches and worktrees keep their own rules, read from git.
- **A record** describes one item, in a file of its own: `.sandbox/.registry/items/<key>.json`, where the key is
  derived from the item's path. It holds:
  - the item's path in its `.sandbox`, and a GUID for this instance of it;
  - its identity: on Windows the creation time of its top, and on Linux and macOS its device and inode;
  - when it was registered, and whether a command made it or the cleanup found it;
  - its purpose, where a command gave one;
  - when its last hold ended, and when its work was completed, where either happened;
  - the session that made it, where one is known.
- **A hold** says that someone is using an item, in a file of its own:
  `.sandbox/.registry/holds/<key>/<hold-id>.json`. It holds the session's ID and its process's ID and start time, or
  the time the hold ends. Several sessions can hold one item at once, each through its own file.
- **A `.keep` file** keeps an item for good, as now. Persistence stays in the item itself, so it survives a lost
  registry and moves with the item. `New-WorkItem -Persistent` writes it.

Each `.sandbox` has a registry of its own, so a worktree's records go with the worktree. Records and holds contain no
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
| `New-WorkItem` | Makes a folder in `.sandbox`, registers it with its purpose, and holds it for the calling session. `-Persistent` writes its `.keep` file instead |
| `Enter-WorkItem` | Holds an existing item for the calling session, registering it first where it's new |
| `Exit-WorkItem` | Releases the calling session's hold |
| `Complete-WorkItem` | Records the work as completed, and releases the calling session's hold |
| `Get-WorkItem` | Lists each item with its state, purpose, holders, times, and the date it can become eligible |
| `Remove-Leftover` | Registers new items, ends the holds whose process has ended, and judges and removes as now |

`Get-WorkItem` reads the registry and the file system alone, so it answers in moments. `Remove-Leftover -WhatIf`
adds git's state and the remote, and names the guard that keeps each thing. With `-WhatIf` the cleanup changes
nothing: it reports what it would register, the holds it would end, and what it would remove.

Under the project rules, a session would make an item that outlives one command through `New-WorkItem`, and hold an
existing one it uses through `Enter-WorkItem`. The tooling's own commands make few items that outlive a run: the
gate's work folder and the tests' folders go when their run ends, and the tooling's folders are kept by the module's
list. The cleanup's registration of what it finds covers the rest, as clones, probes and logs made by ordinary
commands.

## Writing the registry

Every change to the registry is one atomic step, so nothing needs a registry-wide lock:

- **A record is created exclusively,** by opening its file only where it doesn't exist. Where two writers register
  one path at once, the first wins and the second reads its record.
- **A record is changed by writing a temporary file and renaming it over the record.** A reader sees the old record
  or the new one, never a part. Completion is the only change a session makes to a record, and two completions write
  the same thing.
- **A hold is its holder's own file,** made and deleted by its holder, and deleted by the cleanup once its process
  has ended or its time has passed.
- **A temporary file an interrupted write leaves** is ignored, and the next cleanup run removes it.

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
- **On Linux, a new item can reuse a freed inode.** It can then pass the identity check, but the status-change time of
  its top is when it was made, so the window still counts from then. On Windows, the file system's tunneling can give a new
  file the creation time of one removed from the same path less than 15 seconds before. Only an item removed by
  something other than the cleanup can take an old record that way.

## Failure cases

| Failure | What happens |
| --- | --- |
| The registry is missing | Every item is new: registered at the next run and kept for the window |
| A record can't be parsed | Its item is new, and the run names the record it replaced |
| A hold can't be parsed | Its item stays, as Uncertain, and the run names the hold |
| A hold's process ended without releasing it | The cleanup ends the hold, and the window counts from then |
| A session forgets to release its hold | The hold ends with the session's process, or at its end time |
| A process ID is reused | The hold records its process's start time, and a different start time ends it |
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

## Migration

- **The commands are additions.** A project that doesn't use them keeps its items through the cleanup's
  registration and the window.
- **The first run with the registry registers every item it finds,** so nothing in `.sandbox` is removed for the
  window after it. A list the maintainer approved before the registry shows the same things a week later.
- **The rule that a session makes and holds its items through the commands** is a new obligation, so it's a breaking
  change, with that migration. Without it, holds are rare, and the registry gives the registration times alone.
- **`.keep` files stay valid** and keep their meaning.

## Alternatives

| Option | What it gives | What it costs |
| --- | --- | --- |
| A. The window, with the status-change time of every entry on Linux and macOS | Extracted items read as new on every system | About 2.7 times the enumeration through the provider, or native interop to avoid it. Read-only use still needs `.keep` |
| B. Registration records alone, written by `Remove-Leftover` | Extracted items are new on every system, with one writer and nothing for sessions to do | Read-only use still needs `.keep` |
| C. This design: B, with holds bound to the session's process, and the commands | Read-only use protected while a session holds it, every item explained, the same lifecycle on every system | Five commands, a rule for sessions, and the registry's failure handling to test on three systems |
| D. The proposal as sketched, with each state stored, locks for active use, and `.keep` folded into the registry | The same as C | Stored states to keep in step, and every project's `.keep` files to migrate. A lock outlives no command, so active use needs leases anyway |
| E. A Claude Code hook that records each path a tool touches | Use recorded without declarations | Specific to Claude Code, guessing at paths from tool input, and Dev-Workflows installs no hooks |

## Recommendation

Build C, in two steps, each its own release's work:

1. **B, the registration records, in place of the paused status-change time,** with the status-change time of each
   item's top on Linux and macOS. It closes the extraction gap on every system, and the Windows archiver's limit with
   it, with no rule for sessions, and it's the base C builds on.
2. **The holds and the commands,** with the rule for sessions, as a breaking change with its migration.

Which release takes each step is the maintainer's decision. `1.0.0-rc.4` can carry the first step, or keep the Linux
limit stated and carry neither.

## Related decisions

- [`1.0.0-rc.4` waits for the cleanup's fixes, and its first removal for a fresh
  list](../../DECISIONS.md#100-rc4-waits-for-the-cleanups-fixes-and-its-first-removal-for-a-fresh-list)
- [The cleanup design's turned-down record of which session made each
  item](../accepted/cleanup-design.md#turned-down), which this design reopens. A record of who made an item still
  says nothing of whether it's needed. A record of who holds it now does.
