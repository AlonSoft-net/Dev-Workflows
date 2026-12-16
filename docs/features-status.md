# Features status

Where Dev-Workflows stands: each feature under way, with its state and the work that remains, the work outstanding
beside the features, and the decisions open. The [README](../README.md) states each released feature, and the
[changelog](../CHANGELOG.md) what each release changed.

## Features under way

- **The affected set's rule and tooling,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#the-affected-sets-rule-and-tooling-wait-for-110) sets out. Request 15's design waits
  for the projects that asked to say how their gates would call its commands, and then for the maintainer's approval.

## Work outstanding

- **Dev-Workflows' gate, past its two-minute aim.** A run takes about two and a half minutes on a quiet machine,
  past the aim [the README](../README.md#dev-workflows-releases) sets. Its slowest case, the automation sync
  command's, takes about 17 s, down from 22, now that its stand-in reads and writes its state once a run. Each of its
  runs keeps a process of its own, which the case checks. The slowest cases after it are a first candidate's, about
  13 s, a release's, about 9 s, and the release check's two, 6 to 8 s each.

## Decisions open

None.
