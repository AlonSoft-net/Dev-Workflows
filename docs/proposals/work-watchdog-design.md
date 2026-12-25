# Work watchdog design

*Proposed for `1.0.0-rc.7`, answering the watchdog of
[request 33](../../REQUESTS.md#33-a-watchdog-finds-work-that-stopped-progressing), as
[the decision](../../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110) plans
it. It authorizes nothing until the maintainer approves it.*

Work in flight can stop moving without failing. An integration run's Linux browser job sat for an hour in Playwright's
`install --with-deps webkit`, downloading at a few KB/s. No check failed it, and the CI watcher reads only runs that
ended. A job's [time limit](../verification.md#each-job-stops-at-a-time-limit) ends such a job, but only at about
twice its longest passing run, and a run on the machine, an agent or a wait on another session has no limit at all.

The watchdog reads each piece of work in flight on the machine every five minutes or so, and tells the session that
owns it, and through that session the maintainer, once for each piece that stopped moving. It stops nothing. It serves
every session on the machine and the maintainer, who learn of a stall in minutes rather than at a time limit or by
chance.

## Concepts

- **Work in flight** is anything a session waits on, of one of five kinds:

| Kind | Where the watchdog finds it | Its progress |
| --- | --- | --- |
| A CI job | Each watched project's runs in progress, through GitHub's API | The step it's in, and how long it's been there |
| A visible run | The record `Start-VisibleRun` writes as it starts | Its log growing, while its process lives |
| An agent | The agent's transcript, which Claude Code writes | Its transcript growing, while its last turn is unfinished |
| A wait on a peer | The record `New-PeerWait` writes | The answer, which `Complete-PeerWait` records |
| A background command | A visible run, since a long command runs as one | As a visible run |

- **A stall** is work in flight that hasn't moved within its kind's window. Its key names the work and the point it
  stopped at, so it's told once, and a stall after the work moved again is a new one.
- **A pass** is one reading of all the work in flight. Its results, and each stall with whom it's been told to, are
  kept in the machine's Dev-Workflows home, in `~/.dev-workflows/watch`, so every session shares them.
- **The owning session** is the one the work belongs to: the session that started a visible run, the primary session
  of an agent, the waiting session of a wait, and for a CI job, each session working in the job's project.
- **`Watch-Work`** is the command a session runs in the background. It runs a pass where none ran within five minutes,
  reads the latest pass's stalls otherwise, and returns once it holds a stall to tell its session, with the report.

## Behavior and constraints

### The windows

Each kind sets its window by what its progress can show:

- **A CI step** stalls where it has run more than twice its time in the same job of the workflow's latest passing run,
  and at least ten minutes, the rule the job's own time limit follows. A step the latest passing run doesn't hold, as
  a new one, has the job's time limit alone as its bound.
- **A visible run** stalls where its log hasn't grown in fifteen minutes while its process lives. One whose process
  ended without writing its exit file stalls at once, since it can never finish.
- **An agent** stalls where its transcript hasn't grown in fifteen minutes while its last turn is unfinished: a tool
  call with no result after it, or a result with no reply after it. A command in the foreground stops at ten minutes,
  so a working agent writes within fifteen.
- **A wait on a peer** stalls where an hour passes without its answer. A peer session answers within the task it's on,
  so an hour without an answer means the question didn't reach it, or the peer stopped.

The windows are the same on every machine and for every project. Fifteen minutes is three passes, so a pass that runs
late still finds a stall within its window.

### A pass

1. **It finds the projects on the machine** from the install's pin records in `~/.dev-workflows/pins`, each of which
   names a project's folder, and reads each project's `dev-workflows.json` through `Read-CheckoutProjectFile`. A
   project whose file turns the [CI watcher](../../README.md#the-ci-watcher) on is a watched project, as the CI watcher
   counts them.
2. **It reads each watched project's runs in progress,** one call for each project, and each such run's jobs and their
   steps, one call for each run. Only a step running past ten minutes needs the latest passing run's times, two calls
   for its workflow, so a pass of a quiet machine makes one call for each project.
3. **It reads the visible runs' records, the agents' transcripts and the waits,** which are files on the machine.
4. **It records each stall it finds** under its key, with where the work stopped and what it was doing.

A pass holds to [the shared API limits](../agents.md#shared-api-limits): one pass in five minutes across the machine,
whichever session's `Watch-Work` runs it, and a refusal for the limit read as no result, resumed after its reset.

### What a stall says

The report says where the work stopped and what it was doing:

- **A CI job:** its project, workflow, run and job, the step it's in, how long it's been there against its window, and
  the tail of its log where GitHub serves the log of a job still running. Where GitHub serves it only once the job
  ends, the report says so and links the job.
- **A visible run:** its project and title, how long its log has been still, its log's last lines, and whether its
  process lives.
- **An agent:** its session, its description, how long its transcript has been still, and the tool call it's in.
- **A wait:** the peer, the question and how long it's been asked.

### Telling the owning session and the maintainer

**A session starts `Watch-Work` in the background as it starts,** beside `Test-CIWatcher`, and starts it again each
time it returns. Its return wakes the session, which reports the stall to the maintainer at once, as
[Reporting](../reporting.md) asks of a failure, and acts on it where it's its own.

- **A stall is told to its owning session once,** by that session's `Watch-Work`. A CI job's stall goes to the first
  session working in its project.
- **A stall whose owning session doesn't take it within a pass** goes to the next session whose `Watch-Work` reads it,
  so a stall of a session that ended still reaches the maintainer. It's told once in all.
- **A delegated agent never runs it.** The primary session owns its agents' work, and their stalls come to it.
- **`Watch-Work` ends with its session.** It reads the session's process, as the work registry's holds do, and returns
  without a report once that process ends.

### Visible runs and waits

- **`Start-VisibleRun` writes a record for each run** in `~/.dev-workflows/watch/runs`: its project, title, log, process
  and the process's start time, and the session that started it. The run's window removes the record as it writes the
  exit file. A record whose process ended is a stall, as [The windows](#the-windows) sets out, and the pass after its
  stall has been told removes the record.
- **A session declares a wait on a peer** through `New-PeerWait`, naming the peer and the question, and ends it through
  `Complete-PeerWait` once the answer comes. The two commands write and remove a record in
  `~/.dev-workflows/watch/waits`.

## Failure cases

- **A source the pass can't read,** as GitHub's API refusing, a transcript whose records it doesn't recognize, or a
  record it can't parse, is itself reported once, naming the source and the error, and the pass goes on with the rest.
  A change in Claude Code's transcripts then shows as a report rather than as agents the watchdog stopped seeing.
- **Two sessions running a pass at once** both find the same stalls. Each stall is recorded under its key, so it's
  told once whichever recorded it first.
- **A machine with no session alive** runs no pass. Each job's time limit is the backstop for those hours, and the
  next session's `Watch-Work` reads what's in flight as it starts.
- **A stall that resumes** isn't told again. A stall after it, at a later point, has a key of its own.

## Examples

- An integration run's browser job has been in `Install Playwright` for 14 minutes. The workflow's latest passing run
  took 2 minutes there, so the step's window is ten minutes, and the job stalled at minute ten. The next pass records
  it. The first session working in that project gets the report from its `Watch-Work`, tells the maintainer, and
  cancels the run if it chooses. The watchdog cancels nothing.
- A gate in its visible run has printed nothing for 16 minutes, its process alive. Its session gets the run's title,
  its log's last lines and the minutes since it last wrote.
- A session asked another project's session a question 70 minutes ago. Its `Watch-Work` returns the wait, and the
  session tells the maintainer the peer hasn't answered.

## Compatibility and migration

- **The commands are additions,** `Watch-Work`, `New-PeerWait` and `Complete-PeerWait`, and so is the record
  `Start-VisibleRun` writes. A session that doesn't run `Watch-Work` works as before.
- **The rule that a session starts `Watch-Work` as it starts** asks a session to work a certain way from then on, and
  nothing of a project's files, so it's a compatible addition, as
  [the decision on `1.0.0-rc.4`'s other rules](../../DECISIONS.md#100-rc4s-other-new-rules-are-compatible-additions)
  counts such rules. The project rules and the reporting document state it.
- **The cleanup keeps `~/.dev-workflows/watch`,** as it keeps the home's other records. The passes remove what's
  stale there, as above.
- **Sessions on releases before this one** start no visible-run records and run no pass. Their CI jobs are still
  watched by any session that runs `Watch-Work`, since a pass reads every watched project's runs.

## Turned down

- **A scheduled task on the machine** that runs the passes with no session alive. Nothing could tell a session or the
  maintainer what it found until a session starts, which `Watch-Work` already covers at its start.
- **Reading Claude Code's background commands' output files,** in its temporary folder. Nothing in them says whether a
  command ended, so a finished command reads as a stalled one. A long command already runs as a visible run, by
  [the rule](../../instructions/project.md#reporting) that gives a long run its own window.
- **Reading the run slots,** `~/.dev-workflows/slots`, that tooling before `1.0.0-rc.5` takes. No release since keeps
  them, and a project on such a release takes a later one.
- **A window each project sets,** which [the defaults
  decision](../../DECISIONS.md#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason)
  turns down without a difference in requirements. The CI step's window already follows each job's own history.
- **Reporting a stall in the project's repository,** as the CI watcher does. A session tells the maintainer directly,
  in minutes, and an issue from the machine is something sent outside, which waits for the maintainer's word.
- **Stopping or cancelling stalled work,** which the request rules out. Only its owner knows whether it's stalled or
  slow.

## Verification

- **The pass's cases,** run by the gate against records, transcripts and an API answer made for each case: each kind
  inside and past its window; a CI step without history; a visible run whose process ended without its exit file; an
  agent finished, working and stalled; a wait answered and one past its hour; a source that can't be read.
- **Once only:** two `Watch-Work` runs reading the same pass tell each stall once; a stall that resumes and stalls
  again is told twice.
- **Its calls:** a pass of a machine with every watched project quiet makes one call for each project, counted against
  a recorded API.
- **A live probe before it lands:** whether GitHub serves the log of a job still running, which decides what a CI
  stall's report carries; and a stalled CI step made on purpose, a job that sleeps in one step past its window,
  reported by a session's `Watch-Work`.

## Related decisions

- [Request 33's time limit goes into `1.0.0-rc.5`, and its watchdog and request 34 into `1.1.0`](../../DECISIONS.md#request-33s-time-limit-goes-into-100-rc5-and-its-watchdog-and-request-34-into-110)
- [`1.0.0-rc.7` carries every open request and the rest of the work planned for `1.1.0`](../../DECISIONS.md#100-rc7-carries-every-open-request-and-the-rest-of-the-work-planned-for-110)
- [The CI watcher reports each incident once](../../DECISIONS.md#the-ci-watcher-reports-each-incident-once)
- [Heavy runs wait only while the machine is short, and no slot counts them](../../DECISIONS.md#heavy-runs-wait-only-while-the-machine-is-short-and-no-slot-counts-them)
- [Dev-Workflows gives every project one default, and a setting needs a concrete reason](../../DECISIONS.md#dev-workflows-gives-every-project-one-default-and-a-setting-needs-a-concrete-reason)

## Report

### Questions for the consumers

For every known consumer, since each one's sessions would run `Watch-Work`:

1. Which of your CI steps run longest without output, and is twice their time in a passing run a fair bound for each?
2. Do any of your visible runs go fifteen minutes without writing to their log while they work, as a quiet test
   project can?
3. How do your sessions wait on another project's session today, and would `New-PeerWait` and `Complete-PeerWait` fit
   that, or does the wait need a window other than an hour?
4. For the consumer that asked: does a report of the stalled step and its time, without the log's tail while the job
   runs, meet the need, where GitHub serves no log until the job ends?

### Questions for the maintainer

- **Does the watchdog read Claude Code's agent transcripts?** Recommended: yes, with the report of an unreadable
  transcript above. They're the only record of an agent's progress, but their format is Claude Code's own and
  undocumented, so a Claude Code release can change it. The alternative is to leave agents to their primary session,
  which then watches its own agents as it does today.
- **May `Watch-Work` read every watched project's runs from any project's session?** Recommended: yes. It reads, under
  the maintainer's own GitHub account, what that account can already read, and a CI stall reaches the maintainer even
  where no session works in its project.

### Estimate

About 4 to 6 model hours: three commands, the visible run's record, the five kinds' readings, the shared records and
their once-only rule, the cases and the live probe. It is about twice the work registry's `1.0.0-rc.5` build, 2.0
hours, whose commands and shared records it resembles, with GitHub's readings added.
