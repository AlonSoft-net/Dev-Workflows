# The development cycle

The whole path a change takes in a project that follows Dev-Workflows. It starts at the session that makes the
change, passes through `dev`, a candidate and a release, and ends at the projects that take that release. For each
step, this document names who acts and links the document that sets the step's rule. Every project follows this same
cycle.

## The cycle at a glance

The cycle turns on `dev`. Each change is planned, built and reviewed, then lands on `dev`. Each release is verified,
released and published from `dev`. Each phase in the diagrams names the numbered sections below that set out its
steps.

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
        review["Each diff reviewed; a batch of risky ones by a reviewer"]:::session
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
    change ==> review ==> walk ==>|affected set passes, or<br/>the agents' combined set| dev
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
        pretest["Consumers pre-test it, unless<br/>the producer's own gate does"]:::consumer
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

How to read the diagrams:

- **Each color is an actor,** as [Who acts](#who-acts) sets out: orange is the maintainer, green the sessions and
  agents, blue CI, purple the consumers, and gray the automation.
- **A 👤 marks the maintainer's steps.** A box is a step they take, and a hexagon a point where they review the work.
- **The dark pills are the branches** a change moves through.
- **A thick line is the main path.**
- **A dotted line is the way work comes back:**
  - a request;
  - a decision the work raises;
  - what a task's report leaves open;
  - a candidate whose gate fails or whose pre-test finds a problem. The problem is fixed on `dev`, and a new
    candidate replaces the old one and is verified again.

## Who acts

| Who | What they do | Their rules |
| --- | --- | --- |
| Sessions and agents | Make each change, check it, review it, land it on `dev`, write each decision into the decision record, and carry a release the maintainer started to its end | [Agents](agents.md), [Verification](verification.md), [Records](records.md), [Permissions](permissions.md#on-its-own) |
| The maintainer | Plans each release and decides when it's cut and released. Reviews the work: each task before it starts, each design before it's built, each decision the work raises, the browser walk, each task's report with its review and its decisions, a pre-test that needs a decision, each deployment past the stand-in, any change's code when they choose, and what a release carries before it's cut. Approves what else waits for their word: a version, a ruleset or a setting, anything sent outside | [Permissions](permissions.md#after-asking-the-maintainer), [Releases](releases.md), [Records](records.md), [Reporting](reporting.md) |
| CI | Runs each gate on its triggers alone, and nothing on a push to `dev` | [When CI runs each gate](verification.md#when-ci-runs-each-gate) |
| Consumers | Ask for a change, pre-test the candidate that carries it, and take a release when they need one | [Requests](requesting.md) |
| The automation | Keeps each project's settings in step, takes .NET SDK patches, and watches CI between sessions | [The automation](../README.md#the-automation) |

## 1. Adopting a release and starting a session

- **A project adopts one release at a time,** as [Adopting a release](../README.md#adopting-a-release) sets out:
  - its `CLAUDE.md` names the release;
  - the release's project rules and skills are installed in it;
  - its workflows pin the release's actions by commit SHA;
  - its scripts import the release's [tooling](../README.md#the-tooling);
  - its [`dev-workflows.json`](../README.md#a-projects-dev-workflowsjson) states the automation's jobs it takes.
- **A session starts from its rules:** the machine rules, and its project's rules and skills, as
  [The rules and the instructions](agents.md#the-rules-and-the-instructions) sets out.
- **As it starts, a session reads the project's latest CI runs and checks the CI watcher.** It reports a failure at
  once, as [A failure is reported at once](reporting.md#a-failure-is-reported-at-once) sets out.

## 2. Making a change

- **A change a consumer asked for starts from its request,** as [Filing a request](requesting.md#filing-a-request) sets
  out. The producer records the request, with the release the maintainer plans to answer it in. Before building the
  change, the producer asks the known consumers the change reaches.
- **A session starts a change once the maintainer has approved its task.** It commits the change on its own once the
  checks pass and it has reviewed the diff, as [On its own](permissions.md#on-its-own) sets out.
- **An area that needs a design is built only from a design the maintainer approved,** as
  [The documents](records.md#the-documents) sets out. A change needs a design where it adds a new area, which is a
  part of the project with concepts of its own, or changes how an area is built. The design is written into its design
  document before the first change that builds it, and its approval into the decision record.
- **Each decision a later session must keep is written into the decision record,** as
  [What outlives a session](records.md#what-outlives-a-session) sets out.
  - A decision the maintainer has to take goes to them with a recommendation, in one ask with the work's other open
    questions, each marked as blocking implementation or able to wait. The session goes on with other approved work
    while a decision waits.
  - A session's own choice between approaches goes to them in its report, for review.
  - Each entry says who decided, why, and what was turned down.
  - A session reads the decisions recorded for an area before it changes the area.
- **A change is made on `dev` or on a branch of its own,** `fix/<name>` or `feature/<name>`, as
  [Landing work](branches.md#landing-work) sets out.
- **A change is checked in seconds while it's made,** by the narrowest check that can show it wrong, as
  [The inner loop](verification.md#the-inner-loop) sets out.
- **A fix is proven by a probe** that fails before the fix and passes after it, as
  [A fix runs in minutes](verification.md#a-fix-runs-in-minutes) sets out.
- **Each commit has one purpose,** as [Commits](commits.md) sets out. It's signed and made by pathspec, with a
  Conventional Commit message. It carries the documents and the changelog line the change calls for.

### Work in increments

Work is built in increments that take minutes, each verified and integrated before the next. Work expected to take
hours has its scope reconsidered, and is divided into smaller increments, each verifiable on its own, before it
starts.

- **A feature** starts from its overall design and intended capabilities. Its MVP comes first: the smallest coherent
  version that delivers functionality a user can use, functional, maintainable and consistent with the design's
  architecture. More functionality follows in increments, in the same release, the next or across several, by
  priority and complexity.
- **A fix** addresses the smallest coherent scope that resolves the underlying defect correctly, as
  [A fix runs in minutes](verification.md#a-fix-runs-in-minutes) sets out.
- **Feedback after an edit takes seconds, and an ordinary fix and a feature's increment take minutes.** Substantial
  functionality is several small increments, each with a verifiable result. Work that runs past its expected time has
  its cause identified and its decomposition reconsidered, and goes on with the smallest meaningful next step. No
  time target compromises correctness, security, maintainability or test coverage.
- **Dividing work adds no overhead of its own.** An increment builds, passes its checks and leaves the product
  working. It brings no release, design approval, review, plan, record, commit, agent, approval request or
  verification run on that account alone: each comes where the rules ask for it, as for any change. Several coherent
  increments may share one integration, and development goes on while integration runs wherever the next work
  doesn't depend on its outcome. A feature keeps its roadmap row, and a plan its steps, however many increments build
  them.

## 3. Landing on `dev`

- **A change lands through integration:** the tooling's `Complete-Landing` runs the affected set of its tip, the
  checks the machine can run of everything it reaches, in a snapshot, and moves `dev` once they pass, as
  [Integration](verification.md#integration) sets out. Development goes on while it runs.
- **A change is reviewed before it lands,** as [Reviewing a change](verification.md#reviewing-a-change) sets out.
  - The session reviews its own diff before each commit.
  - Risky changes get one independent reviewer for each coherent batch, beside its integration, and a change that
    deletes data or touches security gets its own. A risky change that landed on its own is reviewed with the next
    batch, before a candidate is cut or updated. The reviewer sees the diff, the task, the rules, the documents the
    change touches and the recorded decisions, and never the session's reasoning.
- **A change to what a browser runs is walked before it's pushed:** the pages it touched, in a visible browser,
  slowly enough for the maintainer to follow, as [The browser walk](verification.md#the-browser-walk) sets out.
- **`dev` fast-forwards to the change.** A push to `dev` runs nothing in CI, as
  [Landing work](branches.md#landing-work) sets out.
- **Several agents' work lands through an integration branch,** as
  [Landing several agents' work](agents.md#landing-several-agents-work) sets out. The batch's risky work is reviewed
  on the branch. `dev` moves only once the combined result's affected set passes on the machine.
- **A .NET SDK patch lands through the SDK taker's integration branch,** on its integration run in CI alone, since it
  moves only the pinned SDK and its lock files, as [The SDK taker](../README.md#the-sdk-taker) sets out.
- **The session ends its task with a report the maintainer reads,** as
  [When a task ends](reporting.md#when-a-task-ends) sets out. The report gives what changed, its commits, what the
  checks said, what the review found, each decision it recorded, and what's open, each with a recommendation. The
  maintainer's answer to what's open becomes the next task.
- **The nightly run checks `dev` where it moved,** every job, and publishes the tip build where the project makes
  one, as [The nightly run](verification.md#the-nightly-run) sets out. A failure it finds is reproduced in a probe and
  fixed through the cycle, while unrelated work goes on landing.

## 4. Cutting a candidate

- **The maintainer plans each release and decides when to start it,** as
  [When a release is cut](releases.md#when-a-release-is-cut) sets out. A release is ready once the work planned for it
  has landed. Once started, it runs through its checks, its pre-tests and its publication without asking again,
  unless a decision or an exception needs the maintainer.
- **The maintainer reads what the release carries before cutting it:** its changelog entry and the changes behind
  it, as [When a release is cut](releases.md#when-a-release-is-cut) sets out.
- **The release's version and its changelog entry are set on `dev`.** The candidate command dates the entry in
  a commit of its own on `dev`, and moves `dev` and `candidate` to that commit in one push, as
  [The candidate command](../README.md#the-candidate-command) sets out.
- **The gate runs on the candidate's exact commit,** every job, as
  [When CI runs each gate](verification.md#when-ci-runs-each-gate) sets out. It records the commit, the version and each package's digest, as
  [Releasing a candidate](releases.md#releasing-a-candidate) sets out.

## 5. Pre-testing it

- **A producer whose own gate holds a test of each way its consumers use it releases its candidate on that gate,**
  without its consumers' pre-tests, as Dev-Workflows does, as
  [the decision](decisions.md#dev-workflows-verifies-its-own-changes-and-a-candidate-is-released-on-its-own-gate) sets
  out. A defect a consumer meets after the release becomes such a test in the fix that answers it.
- **Otherwise, each known consumer that uses what the candidate changes tests it,** as
  [Pre-testing a candidate](requesting.md#pre-testing-a-candidate) sets out. The consumer tests the candidate the way it
  takes the producer's releases, and answers before the release. When the candidate changes what the machine rules
  say, every known consumer checks it, each against the release it pins.
- **A finding is fixed on `dev`, in the same release,** as
  [Stabilizing a candidate](branches.md#stabilizing-a-candidate) sets out. `dev`'s tip then replaces the candidate,
  with a full gate and a round of tests of its own. `dev` keeps moving meanwhile, since the release takes the commit
  the consumers tested.
- **The maintainer settles what the pre-test leaves open,** as
  [Pre-testing a candidate](requesting.md#pre-testing-a-candidate) sets out:
  - whether the candidate waits for a consumer that hasn't answered;
  - whether a finding the producer disputes stands;
  - whether the release waits for a new feature no consumer has used for real.

## 6. Releasing it

- **The release command releases the commit the consumers tested.** It holds the release to five checks, signs the
  tag, and pushes `main` and the tag in one push, as [Releasing a candidate](releases.md#releasing-a-candidate) sets
  out.
- **The release check holds the tag** before anything is published, as
  [The release check](releases.md#the-release-check) sets out.
- **A long-term line's patch is released from the line's own branch,** `release/X.Y`, as
  [Long-term patches](releases.md#long-term-patches) sets out.

## 7. Publishing and taking it

- **A library's release workflow publishes the packages the full gate built and verified,** through trusted
  publishing. A rerun publishes what each feed lacks, as [Publication](releases.md#publication) sets out.
- **An application's release is [deployed](releases.md#deployment) instead,** one rung at a time, as
  [The ladder](environments.md#the-ladder) sets out. The release reaches a rung only once the rung below it ran it.
  1. A session deploys it to the stand-in on its own.
  2. The maintainer promotes it to the testing site, where its testers walk it.
  3. The maintainer then promotes it to production.
- **The producer tells every known consumer of a release,** naming those it concerns and why, as
  [Release notes](requesting.md#release-notes) sets out. The others stay on the release they pin.
- **A consumer takes a release when it needs it,** as [Taking a release](requesting.md#taking-a-release) sets out. It
  pins the release exactly, restores it from a lock file, and takes it whole, in a commit of its own that closes its
  requests.

## Around the cycle

- **The rulesets hold the branches,** as [Landing work](branches.md#landing-work) sets out, and
  [the rulesets command](../README.md#the-rulesets-command) checks and applies them. `dev`, `candidate` and `main` only
  fast-forward, signed and linear. `main` moves only through the release command, at the maintainer's word.
- **A heavy run starts once the machine has room,** across every project on it, as
  [The machine's budget](agents.md#the-machines-budget) sets out.
- **The automation sync command keeps each project's settings in step** with its `dev-workflows.json`, daily, as
  [Set up automation](../README.md#set-up-automation) sets out.
- **The CI watcher reports a failed or missing run between sessions,** once per incident, as
  [Watching CI](verification.md#watching-ci) sets out.
- **A session records what outlives it** before it ends: what was decided, agreed or asked, as
  [What outlives a session](records.md#what-outlives-a-session) sets out.
