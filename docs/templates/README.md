# Dev-Workflows documentation templates

Start with the [documentation standard](../accepted/documentation-and-agent-work-proposal.md#part-i-documentation-standards). The examples show the difference between current work, planned work and release notes using the same project.

## Read the examples

| Question | Example |
| --- | --- |
| What does the maintainer need to decide? | [Features status](../examples/features-status.md#needs-a-decision) |
| What is being implemented? | [In progress](../examples/features-status.md#in-progress) |
| Which design is already approved for a later release? | [Roadmap](../examples/roadmap.md) |
| What must I change before upgrading? | [Categorized release notes](../examples/CHANGELOG.md#breaking-changes) |
| How do I distinguish later, deferred and rejected work? | [Worked examples](../examples/decisions-and-deferrals.md) |

The project examples use Dev-Workflows at [`9003c1d`](https://github.com/AlonSoft-net/Dev-Workflows/commit/9003c1d98c02c120822159c8acd6ecb14efc970b). The status and roadmap are illustrative selections. The changelog reorganizes the entire [unreleased `1.0.0-rc.3` entry](https://github.com/AlonSoft-net/Dev-Workflows/blob/9003c1d98c02c120822159c8acd6ecb14efc970b/CHANGELOG.md#100-rc3). Categories and proposed next steps illustrate the standard. They carry no new approvals or release commitments.

## Copy a template

| Situation | Template |
| --- | --- |
| Introduce a repository | [Repository README](repository-readme.md) |
| Track active work and availability | [Features status](features-status.md) |
| Order future work | [Roadmap](roadmap.md) |
| Write release notes | [Changelog](CHANGELOG.md) |
| Capture a durable choice | [Decisions](DECISIONS.md) |
| Follow a cross-project request | [Requests](REQUESTS.md) |
| Establish an approved design | [Area design](area-design.md) |
| Carry out an approved design | [Implementation plan](area-implementation-plan.md) |
| Define a contract | [Specification](area-specification.md) |
| Teach a procedure | [Guide](guide.md) |
| List available capabilities | [Catalog](catalog.md) |

1. Copy only the files or sections the project needs. Preserve existing records, paths and active anchors.
2. Replace text inside `{{double braces}}`, including the braces. Adapt the links and the area names. Delete guidance comments.
3. Keep status and roadmap headings in order. Use *None* for a known empty section. Remove unused categories from each release.
4. Read the rendered result. Follow the links from status to a design, a decision and a release. Check the migration instructions against the previous release.
