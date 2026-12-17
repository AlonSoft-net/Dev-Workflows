# Features status

Where Dev-Workflows stands: each feature under way, with its state and the work that remains, the work outstanding
beside the features, and the decisions open. The [README](../README.md) states each released feature, and the
[changelog](../CHANGELOG.md) what each release changed.

## Features under way

- **A release that publishes only the packages that changed,**
  [request 16](../REQUESTS.md#16-a-release-publishes-only-the-packages-that-changed), planned for `1.0.0-rc.3` as an
  opt-in, as [the decision](../DECISIONS.md#request-16-goes-into-100-rc3-as-an-opt-in) sets out. Its
  [design](package-versions-design.md) holds the answers of the projects it reaches, and its
  [implementation plan](package-versions-implementation-plan.md) says where building it stands.
- **The affected set's rule and tooling,** planned for `1.1.0`, as
  [the decision](../DECISIONS.md#the-affected-sets-design-is-approved-for-110) sets out. Its
  [design](affected-set-design.md) is approved, and building it starts once `1.1.0` opens.
- **A tip build in two jobs,** one that packs without a token and one that publishes, planned for `1.1.0`, as
  [the decision](../DECISIONS.md#a-tip-build-packs-and-publishes-in-separate-jobs-from-110) sets out. Its design waits
  for the maintainer's approval.

## Work outstanding

- **Dev-Workflows' gate, past its two-minute aim.** A run takes about two and a half minutes on a quiet machine,
  past the aim [the README](../README.md#dev-workflows-releases) sets. Its slowest case, the automation sync
  command's, takes about 17 s, down from 22, now that its stand-in reads and writes its state once a run. Each of its
  runs keeps a process of its own, which the case checks. The slowest cases after it are a first candidate's, about
  13 s, a release's, about 9 s, and the release check's two, 6 to 8 s each.

## Decisions open

None.
