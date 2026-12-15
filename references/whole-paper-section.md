# Whole-paper consistency — every proposal, before anyone reads it

A change to a manuscript is judged against the whole paper, never against the passage it changes. The whole paper is
its text, its supplement, its experiments and their results, and its data. This holds for every proposal: a rewrite,
a correction, an integration plan, a change made in answer to a review comment or a reader panel. It holds for a
one-word change as much as for a new paragraph, because the failure it prevents is made of small changes.

## Why

On one manuscript the abstract's opening and the first paragraph of the introduction were revised over several
rounds, a word or a clause at a time, each round answering one reader's comment. Every round passed every check: the
sentence audit, the ledgers, the reader panel. Each of those reads the sentences that changed, so none of them asked
what the paper as a whole was now claiming to be, or whether the results and the conclusion still said the same thing.
Over those rounds the opening grew by about ten lines and the third of the paper's three research questions stopped
being asked. The author found it on reading. They asked that every change be judged against the whole text and the
whole set of experiments from then on; then that the reading take in the experiments and the data as well as the
text; and that the toolkit hold the writer to it rather than describe it. The story page of the writing loop
(docs/specs/2026-09-28-story-layer.md) came from the same kind of failure; this section is the per-change half of it.

## The section

Put it in the proposal, under its own heading, before the rewrites. Copy the block and fill every line; the check
below reads these headings and labels in either language.

```markdown
## 全文一致性 · Whole-paper consistency

读的版本 · Read at: <commit, or file and date, of the manuscript you read>
改动位置 · Changes at: <places this proposal edits, e.g. abstract, intro-first, result:E2>
定位改动 · Positioning change: 是 / yes 或 否 / no
为什么不算定位 · Why not positioning: <needed when Changes at names a positioning place and the answer is no>
方向 · Direction: <narrow / broaden / neither; needed for a positioning change when the manuscript keeps a finding ledger>
回答的指认 · Answers: <ids of the review findings this change answers, or 无 · none; needed with a finding ledger>
不回答的 · Not answered: <id>：<why this change leaves it; one line per open finding where the change lands>
读过的数据 · Data read: <data and result files read for this change, comma-separated; or 无：<why there are none>>

### 对过的地方 · Checked against

| 位置 · Place | 现在的原文 · Current text (quoted) | 这处改动后 · After this change | 出处 · Source |
|---|---|---|---|
| title | "…" | consistent | |
| abstract | "…" | consistent | |
| intro-first | "…" | consistent | |
| related-work | "…" | consistent | |
| method-question | "…" | consistent | |
| method-design | "…" | consistent | |
| question:RQ1 | "…" | consistent | |
| result:<experiment> | "…" | consistent | <results file the reading comes from> |
| conclusion-first | "…" | consistent | |
| conclusion-last | "…" | consistent | |
| supplement | "…" | consistent | |

### 对全文定位的影响 · Effect on positioning

<What the paper is positioned as now, and after this change; or why this change does not move it.>

### 要跟着改的 · Must change with it

- <place>: <what changes there, and how>
(or: 无 · none)

### 最接近的先例 · Closest precedent

先例 · Precedent: \cite{<key>}
差别 · Difference: <what this paper does that the precedent does not, or the reverse>
```

What each part asks:

- **Read at.** The version you read: for a manuscript in git, the commit. A proposal judged against an older version
  is judged against a different paper, so each round of edits after a commit starts with a new reading.
- **Changes at.** Where this proposal edits. The places are the row names of the table, or any other words for places
  the table does not name (a section, a caption).
- **Direction, Answers, Not answered.** Read only when the manuscript keeps a finding ledger (the review skill's
  `audit-finding-ledger.py` format). Answers names the findings this change answers. Every open finding located in a
  file this change edits is either answered or set aside on its own Not answered line with the reason. Direction says
  whether a positioning change makes the paper claim less (narrow), more (broaden), or neither, and must agree with the
  positioning line's own words. A change that broadens the paper while an open finding asks to narrow it, or the
  reverse, is refused wherever that finding sits: on 2026-11-17 a proposal broadened one of a paper's findings while
  an open review finding asked to narrow the claims, and passed. To go against a finding, close it in the
  ledger first, rejected with the reason.
- **Data read.** The data and result files you opened for this change, as paths (relative to the manuscript's
  repository, or absolute; `file#key`, `file:12-20` and `file@"text"` point into one). A paper whose numbers you did
  not reopen is a paper you judged from memory. Write `无：<reason>` only when the paper has no data.
- **Checked against.** One row per place, quoting the current text of that place: the title; the abstract (the
  sentence that carries the claim, or the whole abstract when the change touches it); the first paragraph of the
  introduction; the related work (the paragraph that sets this work against others); the research question and the
  design in the method; the result of **each** experiment, one `result:<name>` row each, named as the intent card's
  experiment-roles table names it, with the results file its reading comes from in the fourth column; the first and
  the last sentence of the conclusion; and the supplement (the part this change bears on). When the intent card lists
  the paper's research questions (its 研究问题 · Research questions section), each gets its own `question:<name>` row
  quoting where the paper states it, in place of the single method-question row; a question written `absent:` is a
  finding, because the paper no longer asks what the author says it asks. Add rows for any other place the change
  reaches. The third cell says what this change does to that place: `consistent` (一致, nothing to change),
  `must-change` (跟着改) or `author-decides` (待作者定). A place the manuscript does not have is written
  `absent: <reason>` in the second cell. Quote from the source file, not the PDF: ligatures and hyphenation in a PDF
  copy will not be found.
- **Effect on positioning.** In words: what the paper says it is, now and after this change. "No change" needs its
  reason.
- **Must change with it.** Every row marked `must-change`, with what changes there. These are part of the proposal,
  not a later round.
- **Closest precedent.** Required for a positioning change: one that moves what the paper claims to be, to contribute
  or to have found (the title, the contribution, the research question, the headline result, the conclusion's
  claim). Name the closest published work, cited from the bibliography, and say how this paper differs from it. If
  the honest difference is small, that is the finding: report it, do not word around it.

## The check

```
python3 .claude/skills/audit/scripts/audit-whole-paper.py --proposal <proposal.md> \
    --manuscript <manuscript dir or main file> [--manuscript <supplement>] --root <manuscript repository> \
    --intent-card <intent-card.md> --bib <refs.bib> --current <commit>
```

It reports a finding (exit 1) when the section is missing; when Read at, Changes at, Data read or the yes/no is
missing; when Read at does not name the `--current` commit; when a required row is missing, has no verdict, or quotes
too little to be a quotation; when a quotation is not in the manuscript as it stands (with `--manuscript`, which can be
given once for the text and again for a supplement kept elsewhere); when a result row names no source; when a source
or a data file is not there (with `--root`); when an experiment of the intent card's experiment-roles table (or of
`--experiments`, one name per line) has no result row; when a research question of the card (or of `--questions`) has
no row, or is written absent; when the effect on positioning is blank; when a `must-change` row is not listed under
Must change with it; when a change at the title, abstract, first paragraph of the introduction, research question or
conclusion is declared not a positioning change without a reason; and when a positioning change names no precedent, no
difference, or (with `--bib`) a precedent the bibliography does not hold. With `--ledger <findings.tsv>` (and
`--changed <file>` for each file the change edits) it also reports a missing Answers line, an id the ledger does not
hold, an open finding where the change lands that is neither answered nor set aside with a reason, a positioning change
with no direction, a direction its positioning line contradicts, and a direction against an open finding. It exits 2
when there is nothing to examine, or when a ledger it was given cannot be read.
The report names what it did not check (no manuscript, no root, no experiment or question list, no current commit, no
bibliography) and ends with its limits.

## The gate: so the rule holds while writing, not only when someone runs the check

A rule that is only written down holds only while the writer remembers it, and the failure this section prevents
happens exactly when attention is on one sentence. For a manuscript registered with the writing loop
(`experimental/writing-loop`), `"gates": {"whole_paper": true}` in the workspace's `config.json` makes the loop's
Claude Code hook enforce it: an edit to the draft, a shell command that plainly writes a draft file (a redirection or
`tee` into it, `sed -i` on it, a copy or move onto it, `git checkout` of it), and a `git commit` while the
draft has changes are refused until the newest proposal in the workspace's `proposals/` passes this check against the
draft as committed at HEAD, with Read at naming HEAD and result and data files looked up in the manuscript's
repository. The refusal lists what the proposal lacks. The quotations are read at HEAD, so the edits of one round can
proceed once its proposal passes; the next commit asks for a new one. A draft changed some other way blocks the end of
the turn once. A command that only reads the draft passes: copying it out to a scratch build to set and
measure new sentences is not an edit (it was refused once, in live use, and the rule was narrowed for it); a script or
a compiler that names the draft is taken to read it, and what it changes is caught at the end of the turn and at the
commit. `{"whole_paper": {"ledger": "review/findings.tsv"}}` makes the gate read the manuscript's finding ledger (in its
checkout; a ledger named and not there is a refusal): the files the edit or the commit changes are where open findings
must be judged. `{"whole_paper": {"also": ["supplement.tex"], "proposals": "<dir>", "bib": "refs.bib"}}` adds files the
paper is made of besides the draft (read at HEAD with it), moves the proposals, and checks a positioning change's
precedent against the bibliography; an `also` entry written `<commit>:<path>` is read from that commit (a title kept in
a build skeleton outside the draft's tree). `"gate_only": true` registers a manuscript for the gate alone: for its
sessions the hook records no prompt, injects no reminder and starts no update, and only the gate acts. The hook guards
the agent's tool channel: a person editing by hand, or a script that builds the draft's path at run time and is not
committed, does not pass through it.

To switch the gate off, set `"whole_paper": false` under `"gates"` in the workspace's `config.json` (the next tool call
reads it; nothing else needs restarting), or delete the workspace's line from `~/.awt/loop-workspaces`. A gate that
cannot run (its checker missing or broken) refuses and says so; switching it off is the way past it, not editing the
hook.

What it cannot see: whether a verdict is right (a row marked consistent may not be; the author reads it); whether a
quotation comes from the place its row names (only that it is in the manuscript); whether a named result or data file
was read (only that it is named and is there); whether the precedent named is the closest one; and anything about the
change itself, which `audit-sentence-changes.py` reads. A complete section is a record that the whole paper was
gone through before the change was proposed. It is not evidence that the change is right.
