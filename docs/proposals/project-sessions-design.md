# Project sessions design

It's written for whoever builds a project's name and `Get-ProjectSession` in `1.0.0-rc.12`, and for the sessions
that message each other, as
[its decision](../decisions.md#each-project-gives-its-name-and-get-projectsession-finds-its-sessions-by-it) sets out.

Sessions of several projects run on one machine and message each other. A session's display name is one its user
gave it or one Claude Code derived, so it can name another project, and a project can run more than one session at
once. A message sent by a display name has reached the wrong project's session more than once. Claude Code keeps a
record of each running session, which holds the folder it works in and its messaging address, and a project's
`dev-workflows.json` can name the project. Together they tell which project's session each address belongs to.

## Concepts

- **A project's name** is the name it goes by, which its root `dev-workflows.json` gives as `name`, as `"Locali"` or
  `"Forma"`. A project gives one in the commit that takes `1.0.0-rc.12` or a later release.
- **A session record** is the file Claude Code keeps for each running session, `~/.claude/sessions/<process ID>.json`:
  its process and the time it started, the folder it works in, its display name and its messaging address. The `.key`
  files beside the records hold secrets, and nothing reads them.
- **A session's project** is the repository its folder is in, and for a linked worktree, that repository's main
  working tree. The main working tree's `dev-workflows.json` gives the project's name.
- **A project's folder** is the full path of its main working tree.
- **A session's address** is the one a message is sent to: `uds:` and the record's messaging address, as
  `uds:\\.\pipe\LOCAL\cc-msg-…`.
- **`Get-ProjectSession`** lists the running sessions on the machine, each with its project's name, the project's
  folder, the session's display name, its address and its process. `-Name` keeps the sessions of the project that
  goes by that name, `-Folder` those of the project a folder is in, and `-Address` the session at that address.

## Behavior and constraints

### A project's name

- **A name is a string** that isn't empty, with no space at either end and no control character. The file is read
  whole, as every reader reads it, so a `name` of another type, or one that breaks these rules, refuses the file.
- **The install command refuses a project whose `dev-workflows.json` gives no name,** with `-Project`, before it
  changes anything, naming the file and the property to add. A project that has no `dev-workflows.json` adds one
  that gives its name.
- **A project gives its name in the commit that takes the release,** since the readers of an earlier release refuse a
  property they don't take, as
  [a setting a release adds](../decisions.md#a-setting-a-release-adds-reaches-every-reader-before-a-project-gives-it)
  holds. An earlier release's work watchdog leaves that project's file alone, since the project's release record
  names a later release.
- **Dev-Workflows gives its own name once no project on the machine follows an earlier release whose work watchdog
  reads it,** as [its decision](../decisions.md#dev-workflows-gives-its-own-name-once-no-earlier-work-watchdog-reads-its-file)
  sets out. Dev-Workflows follows its own working tree, so it has no release record to tell those watchdogs to leave
  its file, and they refuse `name`. Until then its sessions are found by its folder.

### Listing the sessions

- **`Get-ProjectSession` only reads:** the session records, the git repository of each record's folder, the main
  working tree's `dev-workflows.json`, and the release that main working tree records.
- **It lists a record only while its session runs:** a process with the record's ID runs, and on Windows its start
  time is the record's. A record can outlive its session, and another process can take its ID. A record whose session
  ended, or that's gone by the time it's read, is passed over before its other fields are read.
- **A session whose folder is in no repository,** or whose project's file gives no name, is listed without a
  project's name, so `-Name` never finds it.
- **A project that follows a later release than the command's own is listed without its name,** as its
  `.claude/dev-workflows.json` records that release, since its file may give settings the command's release doesn't
  take. The work watchdog leaves such a project to that release's watchdogs in the same way.
- **Each folder's repository is read from that folder alone,** whatever repository the caller's environment names for
  git, as [`Invoke-GitCommand`](../decisions.md#invoke-gitcommand-reads-the-repository-of-the-folder-its-given)
  reads it.
- **`-Name` matches a project's name exactly, case aside.** It stops where projects in two folders give that name,
  naming both, since a message to either could be the wrong one. A session then finds the one it means by `-Folder`.
- **`-Folder` takes any folder in the project,** reads its main working tree as it reads a record's, and keeps the
  sessions of that project, whether it gives a name or not.
- **`-Address` takes the address with `uds:` or without it.** An address no running session holds lists nothing.
- **A running session's record it can't read stops it,** naming the file and what's wrong, and so does one that
  gives no folder or address, or a project's file the command's release refuses, since a list that leaves a session
  out sends its messages elsewhere. The records are Claude Code's own format, so a change to it shows at once.

### Sending and receiving

- **A session runs `Get-ProjectSession` from the checkout the machine rules were installed from,** since the messaging
  rule is a machine rule, and a project's own release may predate the command.
- **A session sends another project's session a message at the address `Get-ProjectSession` gives,** found by
  `-Name`, or by `-Folder` where the project is listed without a name, and never at a display name. Where the project
  runs more than one session, it sends to the one the exchange is with, or to each where there's none.
- **Before acting on another session's message, a session reads its sender's project** through
  `Get-ProjectSession -Address`, with the message's sender address: its name, or its folder where it's listed without
  one. A message from an address no running session holds, or from a project other than the one it speaks for, goes
  to the maintainer rather than being acted on.

## Failure cases

| Case | What happens |
| --- | --- |
| A project's file gives no name | The install refuses it with `-Project`, naming the file. `Get-ProjectSession` lists its sessions without a name, and `-Folder` finds them |
| A project follows a later release | Its sessions are listed without its name, and `-Folder` finds them |
| Two projects give one name | `-Name` stops, naming both folders, and `-Folder` finds the one meant |
| A running session's record isn't JSON, or lacks its folder or address | `Get-ProjectSession` stops, naming the record |
| A session ended and left its record, or its record is gone by the time it's read | The record isn't listed |
| A project's file is refused by the command's release | `Get-ProjectSession` stops, naming the file and what's wrong |
| A session works outside any repository, or in a folder that's gone | It's listed without a project's name |
| The caller's environment names a git repository | Each folder is still read as the repository it's in |

## Examples

```powershell
Get-ProjectSession -Name Locali
Get-ProjectSession -Folder C:\Projects\Forma
Get-ProjectSession -Address 'uds:\\.\pipe\LOCAL\cc-msg-0123456789abcdef0123456789abcdef'
```

The first gives the address of each running Locali session, to send a message to. The second gives those of the
project in `C:\Projects\Forma`, named or not. The third gives the project, the folder and the display name of the
session a message came from.

## Compatibility and migration

- **`name` is required from `1.0.0-rc.12`,** so taking it breaks a project whose `dev-workflows.json` gives none, or
  that has none. The migration is one property, `"name": "<the project's name>"`, in the commit that takes the
  release.
- **`Get-ProjectSession` is an addition,** and so is the rule that a session sends and reads messages through it.
  A session on an earlier release runs it from the machine rules' checkout, and a project that hasn't yet taken
  `1.0.0-rc.12` is found by `-Folder`.

## Turned down

- **A name defaulting to the repository's,** which leaves two ways to name a project and a default to keep.
- **Only the name, checked by hand** against a session's record, which leaves each session to repeat the check and
  get it wrong.
- **Matching a display name or the last part of a folder's path,** neither of which the project declares, and the
  second of which two clones share.
- **A record of sessions Dev-Workflows writes as each starts,** which repeats what Claude Code's records hold and
  misses a session that didn't write one.
- **Reading only `name` from another project's file,** which adds a second parser beside the one that refuses an
  unknown setting.
- **Passing over a running session's record that lacks a field,** which would turn a change to Claude Code's format
  into a list that's silently empty.

## Verification

- **The name's cases:** a file that gives a name, one outside ASCII, one that gives none, an empty one, one with a
  space at an end, one with a control character, one of another type; and the install with `-Project` refusing a file
  without a name, and a project with no file, before it writes anything, its pin record included, while the release
  before `1.0.0-rc.12` installs without one.
- **`Get-ProjectSession`'s cases,** against a folder of session records and repositories made for each case: a
  session in a project's main working tree and one in its linked worktree; one outside any repository, and one whose
  folder is gone; one whose project gives no name; one whose project follows a later release and gives a setting the
  command's release doesn't take; a record whose process ended, one that gives no address, and one that's gone by the
  time it's read; `-Name` in another case and two projects with one name; `-Folder` from a subfolder; `-Address` with
  `uds:` and without it; a record that can't be read or whose process ID isn't one, a project's file that's refused,
  and a caller whose environment names another repository.

## Related decisions

- [Each project gives its name, and `Get-ProjectSession` finds its sessions by it](../decisions.md#each-project-gives-its-name-and-get-projectsession-finds-its-sessions-by-it)
- [`Get-ProjectSession` names only the projects its release reads, and finds an unnamed one by its folder](../decisions.md#get-projectsession-names-only-the-projects-its-release-reads-and-finds-an-unnamed-one-by-its-folder)
- [Dev-Workflows gives its own name once no earlier work watchdog reads its file](../decisions.md#dev-workflows-gives-its-own-name-once-no-earlier-work-watchdog-reads-its-file)
- [`Invoke-GitCommand` reads the repository of the folder it's given](../decisions.md#invoke-gitcommand-reads-the-repository-of-the-folder-its-given)
- [A setting a release adds reaches every reader before a project gives it](../decisions.md#a-setting-a-release-adds-reaches-every-reader-before-a-project-gives-it)
- [Release candidates break where a better design calls for it, until the first stable release](../decisions.md#release-candidates-break-where-a-better-design-calls-for-it-until-the-first-stable-release)
