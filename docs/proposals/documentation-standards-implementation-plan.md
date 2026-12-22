# Documentation standards implementation plan

The steps that carry out [the documentation standards design](../accepted/documentation-standards-design.md), approved as
[the decision](../../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets out, in
`1.0.0-rc.4`. Each step lands with its checks, and is marked here as it lands. The plan retires once its last
step has landed.

## Steps

1. **The templates and examples become the shared set,** in `docs/templates/` and `docs/examples/`, and the
   proposal's text moves to `docs/accepted/`. Done.
2. **`Test-DocumentStandard` holds the records' shape:** the README's links, the features status, the roadmap, the
   changelog's categories and placeholders. `actions/documents` gains `standard`, and `build.ps1` turns it on, with a
   case for each check. Done.
3. **Records states the standard,** the `dev-workflows-documenting` skill its short form, and the README the five
   links, the input and where the templates are. Done.
4. **Dev-Workflows adopts the standard:** its features status, a roadmap of its own, and its `1.0.0-rc.4` changelog
   entry in categories, with the check on. Done.
