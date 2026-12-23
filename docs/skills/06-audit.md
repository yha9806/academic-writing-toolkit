# /audit — Consistency Check

Audit chapters for internal consistency before export.

Checks include:

- numerical consistency
- terminology consistency
- cross-reference validity
- whether each citation has a notes file and a bibliography entry, and whether the citing sentence matches its source
- numbers, methods and claims against the ledgers that bind them to an artifact
- each rewritten sentence against the one it replaces, and each proposal against the whole paper

The style of in-text citations is not audited: `scripts/audit-citations.py` reported citations as missing that were there, and is off until its error rate is measured. The audit reports issues; it does not auto-fix chapter text.
