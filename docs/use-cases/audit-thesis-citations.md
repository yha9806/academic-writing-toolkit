# Audit Thesis Citations

Use citation auditing before major drafts, supervisor review, submission, or release.

## Workflow

1. Confirm the citation style in `CLAUDE.md`.
2. Use [`/audit`](../skills/06-audit.md) for terminology, numbers, cross-references, and whether each citation has a notes file and a bibliography entry. It does not check the citation style.
3. Use [`/verify-refs`](../skills/11-verify-refs.md) for the bibliography records.

## Validate

Run deterministic checks directly when needed:

```bash
python3 .claude/skills/audit/scripts/audit-claim-positioning.py --base-dir chapters --bib references.bib --json
python3 scripts/audit-british-english.py --base-dir . --json
python3 scripts/audit-logic.py --base-dir . --json
```

Safe fixers are intentionally narrow. Review suggested edits before applying them to thesis prose.
