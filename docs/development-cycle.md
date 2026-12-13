# The development cycle

The whole path a change takes in a project that follows Dev-Workflows: from the session that makes it, through `dev`,
a candidate and a release, to the projects that take that release. It names who acts at each step, and links each
step to the document that sets its rule. Every project follows this same cycle.

## The cycle at a glance

The cycle turns on `dev`: each change is planned, built and reviewed, and lands there, and each release is
verified, released and published from it. Each phase names the numbered sections below that set out its steps.

### From a task to `dev`

```mermaid
flowchart TD
    subgraph planning ["Plan · §2"]
        request["A consumer asks for a change"]:::consumer
        plan["👤 Plans the release"]:::maintainer
        approve{{"👤 Approves the task"}}:::maintainer
        design{{"👤 Approves the design of a new or rebuilt area"}}:::maintainer
    end

    %% The spaces after the title keep the arrow entering this phase clear of it.
    subgraph building ["Build and review · §2–3#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;"]
        change["A session, or agents, make the change"]:::session
        decision{{"👤 Takes a decision, or reviews the session's own, for the decision record"}}:::maintainer
        review["Each diff reviewed; a risky one by a reviewer"]:::session
    end

    subgraph integrating ["Integrate · §3"]
        walk{{"👤 Watches the browser walk, where a browser runs the change"}}:::maintainer
        taker["The SDK taker's patch"]:::automation
        dev(["dev"]):::branch
        report{{"👤 Reads the task's report"}}:::maintainer
        nightly["CI: the nightly full gate"]:::ci
    end

    request -.->|answered by a release| plan
    plan ==> approve ==> design ==> change
    change -.->|a decision to keep| decision
    decision -.-> change
    change ==> review ==> walk ==>|affected set passes, or<br/>the agents' integration run| dev
    taker -->|integration run passes| dev
    dev --> report
    report -.->|what's open| approve
    dev --> nightly

    classDef maintainer fill:#ffd8a8,stroke:#e8590c,stroke-width:2px,color:#000
    classDef session fill:#c3fae8,stroke:#0ca678,stroke-width:2px,color:#000
    classDef ci fill:#d0ebff,stroke:#1c7ed6,stroke-width:2px,color:#000
    classDef automation fill:#e9ecef,stroke:#868e96,stroke-width:2px,color:#000
    classDef consumer fill:#e5dbff,stroke:#7048e8,stroke-width:2px,color:#000
    classDef branch fill:#343a40,stroke:#f8f9fa,stroke-width:3px,color:#fff,font-weight:bold,font-size:18px
    style planning fill:#fab0050d,stroke:#fab00566
    style building fill:#12b8860d,stroke:#12b88666
    style integrating fill:#4dabf70d,stroke:#4dabf766
```

### From `dev` to a release

```mermaid
flowchart TD
    dev(["dev"]):::branch

    subgraph releasing ["Verify and release · §4–6"]
        carries{{"👤 Reads what the release carries"}}:::maintainer
        cut["👤 Cuts the candidate"]:::maintainer
        candidate(["candidate"]):::branch
        gate["CI: the full gate"]:::ci
        pretest["Consumers pre-test it"]:::consumer
        fix["A session fixes it on dev"]:::session
        decide{{"👤 Decides whether it waits"}}:::maintainer
        release["👤 Releases it"]:::maintainer
        main(["main + tag"]):::branch
    end

    %% The spaces after the title keep the arrow entering this phase clear of it.
    subgraph shipping ["Publish and deploy · §7#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;"]
        check["CI: the release check"]:::ci
        publish["CI: trusted publishing"]:::ci
        notes["The producer tells every known consumer"]:::session
        take["A consumer it concerns takes it when needed"]:::consumer
        standin["A session deploys to the stand-in"]:::session
        testing{{"👤 Promotes to testing"}}:::maintainer
        production{{"👤 Promotes to production"}}:::maintainer
    end

    dev ==> carries ==> cut ==> candidate ==> gate ==> pretest
    gate -.->|fails| fix
    pretest -.->|a finding| fix
    fix -.->|a new candidate,<br/>verified again| cut
    pretest ==>|every consumer passes| release
    pretest -->|a decision is needed| decide -->|it doesn't wait| release
    release ==> main ==> check
    check ==> publish ==> notes ==> take
    check --> standin --> testing --> production

    classDef maintainer fill:#ffd8a8,stroke:#e8590c,stroke-width:2px,color:#000
    classDef session fill:#c3fae8,stroke:#0ca678,stroke-width:2px,color:#000
    classDef ci fill:#d0ebff,stroke:#1c7ed6,stroke-width:2px,color:#000
    classDef consumer fill:#e5dbff,stroke:#7048e8,stroke-width:2px,color:#000
    classDef branch fill:#343a40,stroke:#f8f9fa,stroke-width:3px,color:#fff,font-weight:bold,font-size:18px
    style releasing fill:#7950f20d,stroke:#7950f266
    style shipping fill:#f065760d,stroke:#f0657666
```

Each color is an actor, as [Who acts](#who-acts) sets out: orange is the maintainer, green the sessions and agents,
blue CI, purple the consumers, and gray the automation. A 👤 marks the maintainer's steps: a box is a step they take,
and a hexagon a point where they review the work. The dark pills are the branches a change moves through. A thick line
is the main path. A dotted one is the way work comes back: a request, a decision the work raises, what a task's report
leaves open, and a candidate whose full gate fails or whose pre-test finds a problem, which is fixed on `dev` and
replaced by a new candidate, verified again.

## Who acts

| Who | What they do | Their rules |
| --- | --- | --- |
| Sessions and agents | Make each change, check it, review it, land it on `dev`, write each decision into the decision record, and carry a release the maintainer started to its end | [Agents](agents.md), [Verification](verification.md), [Records](records.md), [Permissions](permissions.md#on-its-own) |
| The maintainer | Plans each release and decides when it's cut and released. Reviews the work: each task before it starts, each design before it's built, each decision the work raises, the browser walk, each task's report with its review and its decisions, a pre-test that needs a decision, each deployment past the stand-in, any change's code when they choose, and what a release carries before it's cut. Approves what else waits for their word: a version, a ruleset or a setting, anything sent outside | [Permissions](permissions.md#after-asking-the-maintainer), [Releases](releases.md), [Records](records.md), [Reporting](reporting.md) |
| CI | Runs on four occasions alone: the integration branch, a candidate, the nightly run where `dev` moved, and a dispatch | [What CI runs, and when](verification.md#what-ci-runs-and-when) |
| Consumers | Ask for a change, pre-test the candidate that carries it, and take a release when they need one | [Requests](requests.md) |
| The automation | Keeps each project's settings in step, takes .NET SDK patches, and watches CI between sessions | [The automation](../README.md#the-automation) |

## 1. Adopting a release and starting a session

- **A project adopts one release at a time:** its `CLAUDE.md` names the release, the release's project rules and
  skills are installed in it, its workflows pin the release's actions by commit SHA, and its `dev-workflows.json`
  states the automation's jobs it takes, as [Adopting a release](../README.md#adopting-a-release) sets out.
- **A session starts from its rules:** the machine rules, its project's rules and its project's skills, as
  [The rules and the instructions](agents.md#the-rules-and-the-instructions) sets out.
- **It reads the project's latest CI runs and checks the CI watcher as it starts,** and reports a failure at once, as
  [A failure is reported at once](reporting.md#a-failure-is-reported-at-once) sets out.

## 2. Making a change

- **A change a consumer asked for starts from its request:** the producer records it, with the release the maintainer
  plans to answer it in, and asks the known consumers the change reaches before building it, as
  [Filing a request](requests.md#filing-a-request) sets out.
- **A session starts a change once the maintainer has approved its task,** and commits it on its own once its checks
  pass and it has reviewed its diff, as [On its own](permissions.md#on-its-own) sets out.
- **An area that needs a design is built only from a design the maintainer approved:** a new area, which is a part
  of the project with concepts of its own, or a change to how an area is built. The design is written into its design
  document before the first change that builds it, and its approval into the decision record, as
  [The documents](records.md#the-documents) sets out.
- **Each decision a later session must keep is written into the decision record:** one the maintainer has to take
  goes to them with a recommendation, and a session's own choice between approaches goes to them in its report, for
  review. Each entry says who decided, why and what was turned down, and a session reads the decisions recorded for
  an area before it changes the area, as [What outlives a session](records.md#what-outlives-a-session) sets out.
- **A change is made on `dev` or on a branch of its own,** `fix/<name>` or `feature/<name>`, as
  [Landing work](branches.md#landing-work) sets out.
- **It's checked in seconds while it's made,** by the narrowest check that can show it wrong, and a fix is proven by
  the probe that fails before it and passes after it, as [The inner loop](verification.md#the-inner-loop) and
  [A fix runs in minutes](verification.md#a-fix-runs-in-minutes) set out.
- **Each commit has one purpose:** signed, made by pathspec, its message a Conventional Commit, and carrying the
  documents and the changelog line the change calls for, as [Commits](commits.md) sets out.

## 3. Landing on `dev`

- **A change lands once its affected set passes:** the checks of everything it reaches, run on a snapshot, as
  [The affected set](verification.md#the-affected-set) sets out.
- **A change is reviewed before it lands:** the session reviews its own diff before each commit, and a risky change
  also gets an independent reviewer, who sees the diff, the task, the rules, the documents it touches and the
  recorded decisions, and never the session's reasoning, as [Reviewing a change](verification.md#reviewing-a-change)
  sets out.
- **A change to what a browser runs is walked before it's pushed:** the pages it touched, in a visible browser,
  slowly enough for the maintainer to follow, as [The browser walk](verification.md#the-browser-walk) sets out.
- **`dev` fast-forwards to it,** and a push to `dev` runs nothing in CI, as [Landing work](branches.md#landing-work)
  sets out.
- **Several agents' work lands through an integration branch,** each agent's work reviewed before it reaches the
  branch, and the branch's integration run passing in CI before `dev` moves, as
  [Landing several agents' work](agents.md#landing-several-agents-work) sets out.
- **A .NET SDK patch lands the same way,** through the SDK taker's integration branch, on its integration run alone,
  since it moves only the pinned SDK and its lock files, as [The SDK taker](../README.md#the-sdk-taker) sets out.
- **The session ends its task with a report the maintainer reads:** what changed, its commits, what the checks said,
  what the review found, each decision it recorded, and what's open, each with a recommendation. The maintainer's
  answer to what's open becomes the next task, as [When a task ends](reporting.md#when-a-task-ends) sets out.
- **The nightly run checks `dev` where it moved,** and publishes the daily build where the project makes one, as
  [The nightly run](verification.md#the-nightly-run) sets out.

## 4. Cutting a candidate

- **The maintainer plans each release and decides when to start it:** a release is ready once the work planned for
  it has landed, and once started it runs through its checks, its pre-tests and its publication without asking again,
  unless a decision or an exception needs the maintainer, as [When a release is cut](releases.md#when-a-release-is-cut)
  sets out.
- **The maintainer reads what the release carries before cutting it:** its changelog entry and the changes behind
  it, as [When a release is cut](releases.md#when-a-release-is-cut) sets out.
- **The release's version and its changelog entry are set on `dev`,** and the candidate command dates the entry and
  moves `dev` and `candidate` to it in one push, as [The candidate command](../README.md#the-candidate-command) sets
  out.
- **The full gate runs on the candidate's exact commit,** and records the commit, the version and each package's
  digest, as [Releasing a candidate](releases.md#releasing-a-candidate) sets out.

## 5. Pre-testing it

- **Each known consumer that uses what the candidate changes tests it** the way it takes the producer's releases, and
  answers before the release. A candidate that changes what the machine rules say is checked by every known consumer,
  each against the release it pins, as [Pre-testing a candidate](requests.md#pre-testing-a-candidate) sets out.
- **A finding is fixed on `dev`, in the same release,** and `dev`'s tip replaces the candidate, with a full gate and a
  round of tests of its own. `dev` keeps moving meanwhile, since the release takes the commit the consumers tested, as
  [Stabilizing a candidate](branches.md#stabilizing-a-candidate) sets out.
- **The maintainer settles what the pre-test leaves open:** whether the candidate waits for a consumer that hasn't
  answered, whether a finding the producer disputes stands, and whether the release waits for a new feature no
  consumer has used for real, as [Pre-testing a candidate](requests.md#pre-testing-a-candidate) sets out.

## 6. Releasing it

- **The release command releases the commit the consumers tested:** it holds the release to five checks, signs the
  tag, and pushes `main` and the tag in one push, as [Releasing a candidate](releases.md#releasing-a-candidate) sets
  out.
- **The release check holds the tag** before anything is published, as
  [The release check](releases.md#the-release-check) sets out.
- **A long-term line's patch is released from the line's own branch,** `release/X.Y`, as
  [Long-term patches](releases.md#long-term-patches) sets out.

## 7. Publishing and taking it

- **A library's release workflow publishes the packages the full gate built and verified,** through trusted
  publishing, and a rerun publishes what each feed lacks, as [Publication](releases.md#publication) sets out.
- **An application's release is deployed instead,** one rung at a time, each once the rung below it ran the release:
  a session deploys it to the stand-in on its own, and the maintainer promotes it to the testing site, where its
  testers walk it, and then to production, as [The ladder](environments.md#the-ladder) and
  [Deployment](releases.md#deployment) set out.
- **The producer tells every known consumer of a release,** naming those it concerns and why, and the others stay
  on the release they pin, as [Release notes](requests.md#release-notes) sets out.
- **A consumer takes a release when it needs it,** at an exact pin restored from a lock file, in a commit of its own
  that closes its requests, as [Taking a release](requests.md#taking-a-release) sets out.

## Around the cycle

- **The rulesets hold the branches:** `dev`, `candidate` and `main` only fast-forward, signed and linear, and only the
  maintainer moves `main`, as [Landing work](branches.md#landing-work) and
  [the rulesets command](../README.md#the-rulesets-command) set out.
- **Heavy runs share the machine's two run slots,** across every project on it, as
  [The machine's budget](agents.md#the-machines-budget) sets out.
- **The automation sync command keeps each project's settings in step** with its `dev-workflows.json`, daily, as
  [Set up automation](../README.md#set-up-automation) sets out.
- **The CI watcher reports a failed or missing run between sessions,** once per incident, as
  [Watching CI](verification.md#watching-ci) sets out.
- **A session records what outlives it** before it ends: what was decided, agreed or asked, as
  [What outlives a session](records.md#what-outlives-a-session) sets out.
