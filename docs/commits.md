# Commits

What a commit holds, how it's made, and how its message is written.

## What a commit holds

- **A commit has one purpose,** which one honest title covers. A change one title can't cover is split, and the
  commits are ordered so each builds on the one before it.
- **A commit holds a whole change.** Each commit builds on its own, which keeps debugging, reverting and bisecting
  possible: it's made once the [inner loop](verification.md#the-inner-loop) has built and tested what it holds, and
  its change lands through [integration](verification.md#integration), as [The gates](verification.md#the-gates) sets
  out. It carries what the change makes false elsewhere: the documentation it affects, and a version's declaration
  with the changelog or history entry it opens. The roadmap's status changes as its work starts and ends, by the
  primary session alone while agents work.
  A feature built in stages carries its records in a commit once its stages pass together, as
  [A feature built in stages](agents.md#a-feature-built-in-stages) sets out.

## Making a commit

- **A change is committed as it's finished:** once its checks pass and the session has
  [reviewed its diff](verification.md#reviewing-a-change). It then [lands](branches.md#landing-work), never
  accumulated into a large round and split into commits afterwards.
- **A commit is made by pathspec,** `git commit -- <paths>`, naming the change's own files, never the whole index:
  another session working in the same tree may have staged changes of its own.
- **Each agent commits on a branch of its own** where several agents work at once, as
  [Agents](agents.md#landing-several-agents-work) sets out.

## The message

A message follows [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):
`type(scope): description`. It describes the change the commit introduces: the repository after the commit, never
the work that produced it.

| Type | A change to |
| --- | --- |
| `feat` | What the project can do |
| `fix` | Behavior that was wrong |
| `perf` | Speed or memory, keeping the behavior |
| `refactor` | The code's structure, keeping the behavior |
| `docs` | Documentation alone |
| `test` | Tests alone |
| `build` | The build, its scripts and its dependencies |
| `ci` | The workflows |
| `chore` | Upkeep the other types leave, such as a release's version |
| `revert` | An earlier commit, undone |

- **The scope** names the area the change belongs to, in the project's own vocabulary. It's left out where the change
  spans the project.
- **The title** summarizes the whole commit and its body in under 50 characters, beginning in lowercase, in the
  imperative, without a closing period.
- **A body** follows a blank line only where the title alone isn't enough, wrapped at 72 characters. It may expand
  the title, and stays inside the one change the title names. It states rationale only where the change can't be
  understood correctly without it. It describes the implementation only where the implementation is the change's
  subject.
- **A break** of the public contract, from the project's first release on, takes `!` after the type or the scope,
  and a `BREAKING CHANGE:` footer saying what breaks and how to migrate.
- **A message leaves out:**
  - the attempts, discoveries and discussion behind the change;
  - lists of files or members;
  - test counts, build output and other routine verification;
  - every attribution trailer, such as `Co-Authored-By`.
