# Documentation structure implementation plan

The steps that carry out [the documentation structure design](../accepted/documentation-structure-design.md), approved as
[the decision](../../DECISIONS.md#100-rc4s-four-designs-are-approved-with-the-sessions-recommendations) sets out, in
`1.0.0-rc.4`. Each step lands with its checks, and is marked here as it lands. The plan retires once its last
step has landed.

## Steps

1. **Dev-Workflows' documents move to the structure.** Each design and plan goes to its directory by its recorded
   approval, with every link to it, in documents, instructions, skills, scripts and checks. A design no decision
   approves waits for the maintainer. Done: every design had its recorded approval.
2. **The Documents check holds the structure** behind the documents action's `standard` input: placement, filenames
   and the records result, with a case for each. Done.
3. **Records and the `dev-workflows-documenting` skill state the structure,** its lifecycle and its filenames, and
   the README says where designs live. Done.
4. **The release notes give the procedure** every repository follows to move its documents. Done.
