# Write A Literature Review

Use the local agent skills when your agent can read and write the project folder.

## Workflow

1. Use [`/read`](../skills/01-read.md) to inspect source PDFs or source text.
2. Use [`/note`](../skills/02-note.md) to create one notes file per source.
3. Use [`/map`](../skills/04-map.md) to see coverage against chapters.
4. Use [`/integrate`](../skills/05-integrate.md) to propose chapter edits from completed notes.
5. Use [`/audit`](../skills/06-audit.md) to check what the chapter now claims against the notes.

## Validate

Check the notes files, and that every citation in the chapters has one:

```bash
node .claude/skills/note/scripts/notes-lint.mjs literature/reading_notes/*_NOTES.md
python3 .claude/skills/audit/scripts/audit-claim-positioning.py --base-dir chapters --bib references.bib --json
```

The checks cover structure. They do not replace human judgement about the literature.
