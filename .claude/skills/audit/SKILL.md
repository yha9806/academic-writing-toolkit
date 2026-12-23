---
name: audit
description: Check thesis chapters for consistency before submission — contradictory numbers, terminology drift and broken cross-references — judge each proposed change against the whole paper and its experiments, and read every rewritten or proposed sentence against the one it replaces.
allowed-tools: Read, Glob, Grep, Bash
---

# /audit — Thesis Consistency Audit Skill

## Running Python helpers

Choose the interpreter before running the examples. For a globally installed
copy, use the private runtime recorded by its installer. In a checkout or linked
workspace, use `AWT_PYTHON` when set, otherwise the toolkit's `.venv` (follow the
skill directory link back to the toolkit): `Scripts/python.exe` on Windows,
`bin/python` on macOS/Linux. Without that environment, check that `python`
(Windows) or `python3` (macOS/Linux) actually runs and has the helper's dependencies.
Replace the example's `python3` with that executable. In PowerShell, prefix a
quoted executable with `&`; keep commands on one line and quote file paths.

## A manuscript registered with the writing loop

Run `loop coverage <workspace> --run` first (`experimental/writing-loop/bin/loop`). It
derives every check's inputs from the workspace (the tracked draft files at HEAD,
the bibliography, the ledgers, the target venue's corpus) instead of the thesis
defaults below, runs the ones the latest edits made due, and lists the checks
that cannot run on this manuscript and why. Its table covers the script checks
only: categories A, B and C below are read by the model, leave no run record, and
are listed under the table as such. Report any check it shows as not current,
missing a prerequisite, not applicable or failed, and never report a check it did
not run as clean.

## Purpose

Scan all thesis chapters for internal data consistency issues: contradictory numbers, inconsistent terminology, broken cross-references, and arithmetic errors. This is a pre-submission quality check.

## Trigger Words

This skill activates on: `audit`, `consistency check`, `check numbers`, `/audit`.

## Workflow

1. **Scan all chapter files** in the `chapters/` directory using Glob. Read each file to extract quantitative claims, terminology, and cross-references.

2. **Check the following categories:**

   **A. Numerical consistency** — read by the model, not checked by a script,
   except for what audit H binds. The three bullets below are what to look for;
   nothing verifies that you looked.
   - The same statistic (e.g., accuracy, sample size, p-value) cited in multiple chapters must have the same value.
   - Percentages in a distribution must sum to 100% (with tolerance of +/-1% for rounding).
   - Counts (e.g., "42 models") must match between chapters.

   For numbers that matter, use audit H instead: it binds the printed value to
   the artifact it came from, so the check survives the next edit.

   **B. Terminological consistency**
   - The same concept must use the same term throughout. Flag cases where synonyms are used inconsistently (e.g., "structured review" vs "systematic review" for the same concept).
   - Abbreviations must be defined on first use in each chapter.

   **C. Cross-reference validity**
   - References to other sections (e.g., "as discussed in Section 3.2") must point to sections that exist.
   - References to tables and figures must match actual table/figure numbers.
   - Forward references ("Chapter 6 will show...") must be fulfilled.

   For LaTeX, four scripts beside this file check what the model would have to
   compile to see. The writing loop runs them on a registered manuscript; run
   them yourself otherwise (`--help` gives the arguments): `audit-cross-refs.py`
   (a label whose reference prints the wrong number), `audit-front-matter.py`
   (what the title and abstract leave a reader to guess),
   `audit-float-reviews.py` (figures and tables changed since anyone looked at
   them), `audit-generated-copies.py` (copied tables against what their
   generator emits now).

   **D. Citation checks — disabled in this release (disclosed gap)**

   The deterministic citation tiers previously run here are disabled: measured
   against realistic thesis text they produced false high-severity "phantom
   citation" findings on ordinary parentheticals, missed multi-word
   institutional authors, and flagged the comma form that Cite Them Right
   Harvard mandates. Until the checker meets a measured, disclosed
   false-positive rate, do not run it and do not present citation
   consistency as audited. The writing loop's table still lists its result on a
   Markdown draft, marked as not to be relied on. Reference integrity is still covered by
   `/verify-refs` (BibTeX records) and by the notes-file contract lint.

   **E. Claim positioning (deterministic, runs before F and G — positioning
   is not repairable after review; style is)**

   ```
   python3 .claude/skills/audit/scripts/audit-claim-positioning.py --base-dir chapters --bib references.bib --json
   ```

   (omit `--bib` when the project has no bibliography file). Report every
   issue it returns: `unsourced-keyword` and `bare-novelty` as **High** — a
   field's vocabulary in use without its literature, or a novelty claim in a
   paragraph that shows no search — `uncited-method` and `dangling-entry` as
   **Medium**.

   Measured precision, one manuscript, 2026-09-20: the checker returned 11
   issues and 9 were false, all from three mechanisms now fixed — a
   `\keywords{}` block wrapped across source lines so a term matched only its
   own declaration; the bare word "novelty" inside the manuscript's own method
   name, and inside two sentences that *refuse* the claim; and a natbib
   optional argument (`\citep[p.~12]{key}`) that made the citation invisible,
   so a method cited in its own sentence was reported as uncited. After the
   fixes it returns the 2 that reading had already confirmed. That is n=1 and
   not a rate — but it is the reason to read every issue against the source
   before writing it into a report at High, exactly as category D's disabled
   tiers required.

   For a requested claim-scope or contribution review, consult
   `references/argument-licence/argument-level-lock.md`. Separate the field
   gap, delivered contribution, observed finding and extrapolation; report
   the six-line claim licence and any unsupported transition with a text or
   evidence anchor. This is an Advisory reading task. Do not create standing
   CSV ledgers or infer scientific validity from a checker result. Existing
   legacy packets can be interpreted with the schema and checks linked in
   `references/argument-licence/README.md`.

   **H. Number ledger — is this the artifact's number, and is it scoped?**

```
python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir . --ledger numbers.tsv --json
```

A row binds one printed value to the file it came from:
`printed`, `in_artifact`, `scope`, `artifact`, `locator`. Two value columns
because they differ in practice — a figure writing `0.635` against prose
printing `63.5\%` — and the relation is recorded, never inferred. Report
`locator-not-in-artifact`, `value-not-in-locator`, `printed-artifact-mismatch`,
`number-not-in-manuscript` and `scope-missing` as **Critical**;
`unledgered-number` is a coverage list, not a finding. An empty ledger exits 2.

`scope` is matched literally: pick a token the correct sentences contain, or
`-`. On a real manuscript the first token tried flagged two sentences that carry
the scope in other words; `technique` passed both.

**I. Method ledger — is each sentence about what was done still bound to where it was done?**

```
python3 .claude/skills/audit/scripts/audit-method-ledger.py --base-dir . --ledger method-ledger.tsv \
    --repo e0=~/dev/experiments@<commit> --full sections/03_data.tex --git . --state <ids.json> --json
```

For sentences with no claim, number or citation: methods, data, design, what a
figure shows. A row (`id loc sentence claim_type pointer evidence verdict note
checked`) points at code, config or output in a repository pinned at a commit.
Pointers are read out of the cell's text: `path`, `path:12-20` (pinned code
only), `path#a.b[*].c` (resolved in the JSON or YAML), `path@"fragment"`,
`\label{x}`, `commit:<sha>`. Report `sentence-changed`, `pointer-missing`,
`pointer-by-line`, `no-pointer`, `open-verdict`, `retired-but-present` and
`row-dropped` as **High**; `note-contradicts-verdict` and `unledgered` as
**Medium**. `partial` rows are pending, neither pass nor fail. A deleted
sentence's row is kept as `retired <commit>`, never removed. `--migrate-headings`
prints a diff that moves run-in `\paragraph` headings out of sentence cells and
writes nothing. Nothing to examine exits 2.

**J. Claim ledger — does a LaTeX manuscript's claim match its archived source?**

   ```
   python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir . --ledger ledger.tsv --json
   ```

   For manuscripts kept as `.tex` (which audit F does not read). The ledger is a
   TSV with the columns `claim, cite_key, snippet, source_file, level`: one row
   binds one manuscript sentence to one verbatim snippet in one archived source.
   Report `snippet-not-in-source`, `claim-not-in-manuscript`,
   `key-not-in-claim-sentence`, `source-file-missing` and
   `negative-claim-without-fulltext` as **High**; `unledgered-assertion` as
   **Medium**; `qualifier-dropped` and `unledgered-credit` are prompts, not
   findings. Exit 2 means no ledger row was checked at all — report that as
   **not audited**, never as clean. `--pairs` prints the claim/snippet pairs so
   a reader can judge what the audit does not: whether a claim says more than
   its snippet.

   **F. Citation fidelity — does the citing sentence match its source?**

   ```
   node .claude/skills/audit/scripts/audit-citation-fidelity.mjs --base-dir . --json
   ```

   Exit 2 with `nothing_checked: true` means the audit found no citation under
   `chapters/**/*.md` — report it as **not audited**, never as clean. For a LaTeX
   manuscript, `not_covered` counts the `\cite` commands, distinct keys and
   files this audit does not read — under the whole `--base-dir`, so point it
   at the manuscript directory rather than at a repository that also holds
   archived copies, or the count will be a multiple of the truth.
   `--allow-empty` accepts an empty workspace on purpose. An empty `findings`
   list is only a result when `corpus_files` and `sentences_checked` say
   something was read.
   Report `quote-not-in-source` and `page-mismatch` as **High** — a quoted
   span that is not verbatim in the source's notes or PDF, or a page that the
   source contradicts — and `notes-missing` as **Medium**. `low-overlap` is
   **experimental**: list it under Measurements as a prompt to re-read, never
   as an issue; no false-positive rate has been measured for it yet. State
   the tool's own limit in the report verbatim: it does **not** detect a
   sentence that inverts its source in the source's own words — the failure
   that mattered most on a real manuscript — and that still requires
   reading. Every finding here is a proxy; a finding is a reason to open the
   source, not a verdict.

   **G. Prose fingerprint (measurement only)**

   With no baseline corpus, report G as **not audited** and say which corpus is
   missing. Do not leave it out of the report: an absent section reads as a
   pass. The bibliography baseline needs the project's *own* reference PDFs
   (`literature/`, twenty or more, the author's own papers excluded):

   ```
   python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target chapters --baseline literature --exclude '<author-surname>*'
   ```

   The tool now checks that precondition itself rather than trusting the
   flag: it measures how much of the target's 4-gram vocabulary each baseline
   document contains, and a document that looks like a draft or a copy of the
   target is named in `baseline_suspect`. When one is found it **withholds
   every percentile and exits 2** — not 1, which means "measured, something is
   out of range". Exclude the file, or pass `--allow-overlap` if the overlap
   is intended; the waiver restores the percentiles but still reports
   `preconditions_checked: false`, because a waiver is not a met precondition.

   Two further fields have to be read before the percentiles mean anything.
   `baseline_too_short` names every document that loaded but fell under the
   1500-word floor, so `baseline_documents` plus the skipped, too-short and
   excluded lists account for every candidate in the directory; a count that
   does not close means the corpus is not what you think it is.
   `pipeline_mismatch` is true when the target is read as stripped markup and
   the baseline as printed PDF, which is what the documented invocation above
   does: a percentile then compares two readings, not two documents. When the
   target's own build sits beside it the tool measures both readings and puts
   them in `pipeline_cross_check`. On one real manuscript the word count --
   the denominator of every per-1k rate -- differed by 40% between them and
   sentence-length lag-1 changed sign, so quote the cross-check rather than
   treating the percentiles as exact.

   **Two baselines, and a percentile that does not name its own is not a
   result.** The corpus above is the project's bibliography: it answers whether
   the prose sits inside the literature the manuscript argues with. Build the
   other one before drafting, not at polish time:

   ```
   python3 .claude/skills/audit/scripts/build-venue-baseline.py --venue "<journal>" --from-year 2021 --out <corpus-dir> --manifest <repo>/venue_manifest.json
   ```

   It admits a record only when its DOI resolves to the venue's registered
   `container-title`, writes every candidate's disposition so the manifest's
   arithmetic closes, and exits 2 with `VENUE_CORPUS_TOO_SMALL` rather than
   returning a short corpus that reads like a complete one. Run the fingerprint
   a second time against it, with `--target` pointing at the manuscript's built
   **PDF** — against a venue corpus both sides go through the same extraction,
   which is the one case where `pipeline_mismatch` can be false. Read it once,
   to answer whether the manuscript reads like the venue's genre. Do not edit
   to move a venue percentile; the stop rule is unchanged.

   Report the distributions under **Measurements**, never as issues: this is
   Advisory by nature. Out-of-range is the hard signal, a percentile is a
   soft one, and clustering matters more than count. Always report
   `preconditions_checked` beside them: `outliers: []` on an unverified
   baseline says nothing, and reading it as a pass is the failure this scan
   was added for. Method and stop rules: `references/prose-polish-method.md`.

   Sentence openings are reported by what they link: contrast, addition,
   cause, sequence (First, Then, More recently), example, comparison
   (Unlike X,) and summary, each as a share of sentences, with the most
   sentences in a row that open with no link. That run is set against the
   middle 95% of stretches of the same length, as many from each baseline
   document, never against
   whole papers, and a paragraph read on its own still gets it. A
   related-work section is best set against published related-work sections,
   which run 300-1,300 words: pass `--min-words 200`. Most of them have
   under 30 sentences, too few for the shares, and a metric that fewer than
   `--min-baseline` documents are long enough for gets no percentile and
   says how many were.

   **None of this accepts a style round. The author's blind read does.** On
   one real round the author preferred the version these metrics placed
   further outside the venue range. Before showing a rewrite as better, put
   the two versions to the author blind:

   ```
   python3 .claude/skills/audit/scripts/blind-pair.py prepare --first <before> --second <after> --labels before,after --out <dir> --secret <file outside dir>
   python3 .claude/skills/audit/scripts/blind-pair.py choose --out <dir> --pick A|B --note "<the author's words>"
   python3 .claude/skills/audit/scripts/blind-pair.py reveal --out <dir> --secret <file>
   ```

   The order is random and committed as a salted sha256 before the read;
   `reveal` refuses until a pick is recorded and checks the secret and both
   texts against the commitment. Report the pick and the author's words, not
   the percentiles, as the round's result.

   **W. The whole paper before any one passage (every proposal, before G2)**

   Every change is judged against the whole manuscript (text, supplement,
   experiments and their results, data), never against the passage it
   changes. Before proposing a
   rewrite, a correction, an integration or a change in answer to a review
   comment, read the title, the abstract, the first paragraph of the
   introduction, the related work, the research question and the design in
   the method, the result of every experiment with the file it comes from,
   the first and last sentences of the conclusion and the supplement, in
   the current version, and reopen the data the change touches. The proposal carries
   a section headed 全文一致性 · Whole-paper consistency: what was read, where
   the change edits, one row per place quoting its current text and saying
   what this change does to it, the effect on what the paper is positioned
   as, what must change with it, and for a positioning change the closest
   published precedent and how this paper differs from it. When the intent
   card lists the research questions, each gets its own row. Template and
   reasons: `references/whole-paper-section.md`.

   ```
   python3 .claude/skills/audit/scripts/audit-whole-paper.py --proposal <proposal.md> --manuscript <manuscript> --root <repository> --intent-card <intent-card.md> --bib <refs.bib> --current <commit>
   ```

   Exit 1 lists what the section lacks: a missing place, an experiment of the
   intent card with no row, a quotation that is not in the manuscript as it
   stands, a result with no source file or a data file that is not there, a must-change place not carried into the proposal, a positioning
   change with no precedent. Fix the proposal, not the section: a place that
   turns out to need changing is part of this proposal, not a later round.
   Exit 2 means nothing was examined. Without `--manuscript`,
   `--intent-card` or `--bib` the report names what it did not check. It
   records that the whole paper was read; it does not say the change is
   right, and a row marked consistent is the proposer's reading, which the
   author checks. On one manuscript the abstract's opening was revised over
   several rounds, a clause at a time, each round answering one comment and
   passing every sentence check, and no round asked what the paper was now
   positioned as; the opening grew by ten lines and the third research
   question was dropped. For a manuscript in the writing loop,
   `gates.whole_paper` makes this binding: the loop's hook refuses an edit to
   the draft, or a commit that changes it, until the newest proposal passes
   against the draft at HEAD (`--current`), and says what it lacks.

   **G2. Rewritten sentences, one at a time (before anyone reads a proposal)**

   The fingerprint and structure audits measure whole documents, so a handful
   of rewrites cannot move them, and neither reads a proposal that has not been
   applied. Every proposed rewrite, and every sentence a correction adds, goes
   through this before anyone reads it, after W (W reads the whole paper,
   this reads the sentences), as an `id, old, new` TSV (leave `old` empty for an
   added sentence; the file is read without quoting, and a bare `%` in a cell
   is a percent sign, not a LaTeX comment):

   ```
   python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs <rewrites.tsv> --baseline <venue-corpus-dir>
   ```

   For a rewrite it names what was added: three or more words, a comma (when
   punctuation as a whole grew), a colon, semicolon, dash or parenthesis, a
   subordinate clause (counted as gained, so trading "because" for "which"
   counts), an adverb or a modifier (counted net, so a term swap does not),
   two prepositional phrases, a subordinate opener, or a merge of sentences.
   A split is judged as the old sentence against all its pieces. An added
   sentence is flagged for any colon, semicolon, dash or worded parenthesis
   and for density above the venue's 75th percentile. Modifiers are a
   stand-in for a part-of-speech tagger; the report's `limits` line says what
   it cannot see. A correction that stays faithful to its source by piling
   qualifiers onto the old sentence is the usual cause; split it or restructure
   it, and re-run until nothing is flagged or each remaining flag is one you
   can defend. Show the author the rewrites only after that.

   When the author has ruled a construction out, whatever the venue does,
   say so with `--forbid semicolon` (or `colon`, `dash`; repeatable). A
   sentence that gains one is then flagged `forbidden`, listed first and
   counted apart, and a reason to keep it does not clear that flag: change
   the sentence. The script cannot tell a colon that opens a list from one
   that restates the clause before it, so `--forbid colon` rules out both.
   Links added at the opening of a sentence are reported apart from those set
   off inside one (`links_added_opening`); an author who asks for openings
   that link is not answered by a `, however,` mid-sentence. With a venue
   corpus each added link carries the number of venue documents that use that
   form (`links_in_venue`), and a form none uses is named with the venue's
   forms of the same type: "by contrast" against "in contrast".

   "after", "before" and "until" count as clauses only when a verb follows
   before the next punctuation; "at once", "such as" and a question named
   inside the sentence ("such as Where is it?", or in quotation marks) do not
   count at all.

   Wh-words (what, where, whether, which, who, how, why, when ...) are counted
   on their own, and a sentence holding more than the venue's 95th percentile
   (one, in practice) is flagged `wh`. A few are normal; one after another is
   what an author reads as "too many clauses". `audit-prose-structure.py`
   reports the same for the whole document: wh-words per 100 words and the
   share of sentences with two or more. Rewriting a wh-clause as a
   prepositional phrase moves the cost: expect `prepositions` or `modifier`
   flags instead, and read the sentence rather than trading one flag for
   another.

   A new section is not a set of rewrites. With a venue corpus, 25 added
   sentences or more that follow one another in one file are read as a new
   section. Each is held to the venue's 98th percentile for words, clauses,
   commas and prepositions (the counts that grow with length) and to its 90th
   for adverbs and modifiers, and a colon, semicolon, dash or worded
   parenthesis is flagged as in any added sentence. The section's
   long-sentence share, short-sentence share and length lag-1 are set against
   windows of as many sentences in the venue (`block`), a long section in
   parts of at most 50: the middle of the parts is what counts, and one part
   beyond everything in the venue is only named. A run may keep one old
   sentence for every 10 new ones. Sentences slipped in here and there are
   judged one by one however many they are. So are those of a section that
   fewer than 5 venue documents are long enough to compare with; the report
   says so. A `--pairs` file does not say where its rows stand: add
   `--new-section` when they are one section in reading order.

   Held one by one to the 75th, every sentence of a new section stays under
   it and the section ends with no long sentence; judged that way, 59% of
   published sentences were flagged. The punctuation flags stay per sentence
   because the fingerprint audit's rate per 1,000 words does not move for one
   sentence among hundreds; `--forbid` still makes them final. Published
   sentences carry these marks too: inside a section about one published
   sentence in three has some flag, so read a flag there as a prompt. A split
   that cuts out a piece below the venue's 10th percentile of length is
   flagged `short`; a sentence compressed whole is not, since a plainer
   rewrite is what this audit is meant to let through.

   A section can be dense in every sentence and carry no flag at the 98th
   percentile, so its density is read whole too: for clauses, commas,
   prepositions, adverbs and modifiers, the share of its sentences above the
   venue's 90th percentile is set against the same windows, in the same parts
   (`block.metrics.dense_<feature>`). Above the band the section is outside,
   and the ten sentences that carry most of that feature are listed to be read
   first. Held to 10 papers or more of its own venue, a published stretch is
   outside on some density feature in 5-12% of cases at 30 to 50 sentences and
   up to 6% at 100 to 200; held to 5, in up to 18%. Outside is a reason to
   read those sentences, not a verdict.

   A list of numbers, formulas or model names ("0.61 on A-7B, 0.28 on B-9B
   and 0.55 on C-27B") is one item: it is folded to its first item before
   commas and prepositions are counted, in the draft and in the venue, and its
   words still count. Sentences that would have been over a line only for
   such a list are named in `folded_lists` and are not flagged for it.

   The run also reads the new and rewritten sentences as a set (`new_prose`):
   the share that open with a link to the sentence before, and wh-words per
   100 words, each beside the venue's documents one by one (median, range,
   percentile). These two lines are hints: they never set the exit, and a set
   of fewer than 25 sentences is counted but not placed. `--exclude GLOB`
   (repeatable) leaves the authors' own papers out of the venue, as in the
   fingerprint audit.

   A draft that keeps placeholders in the LaTeX (`\SLOT{...}` or any macro
   the author uses for text still to be written) is read with
   `--skip-command SLOT` (repeatable): the command goes with its arguments,
   nested braces included. Without it only the command name is stripped and
   the placeholder's words, colons and semicolons are read as prose. The
   fingerprint, structure and terminology audits take the same option;
   `--skip-command section` (or `paragraph`) also leaves headings out of the
   fingerprint and structure counts, where a heading otherwise runs into the
   sentence after it.

   Chinese sentences are read the Chinese way (`scripts/chinese-prose.py`, shared
   with the structure audit): sentences end at 。！？, length is in characters,
   ， 、 ： ； —— （ count as the punctuation above, and clauses, prepositional
   phrases, adverbs and modifiers come from word lists, not a parser. The
   thresholds are converted from words at 1.6 characters per word and are
   uncalibrated for Chinese; `--baseline` needs a Chinese corpus. Of the measures
   above, `--forbid`, opening links, a block of new prose (long at 56 characters)
   and `--skip-command` work on Chinese; `wh` is not counted, and `short` needs a
   Chinese corpus. A list of numbers or names in Chinese is not folded: each ，
   and 、 in it counts. The `limits` line says what is and is not measured;
   quote it with the results.

   Keep the file after the author has read it, with two more columns:
   `verdict` (accepted, or rejected; revised counts as rejected; empty while
   not judged) and `reason`. Run the audit on it again and it sets the flags
   against the verdicts and names the script by its hash. The thresholds were
   fitted on one round; a later round's verdicts, judged by the version frozen
   before that round, are their only test. The rounds so far are recorded in
   the script's docstring, with what each can and cannot say.

   Once applied, the writing loop runs the same audit on each commit against
   the last commit at which it flagged nothing, so a round of several commits
   is read as a whole; the run record and the summary name that base. A
   flagged sentence keeps the base where it was until the sentence is fixed,
   or until the author accepts it, by a row in the accepted-rewrites ledger or
   by moving `draft.base_ref` forward. A section outside the venue's range, in
   shape or in density, holds the turn like a flagged sentence and has a key
   of its own to accept. The loop takes the author's rules from the workspace, not
   from a command line: `draft.forbid` (a list of `semicolon`, `colon`,
   `dash`) and `draft.skip_commands` (macro names). A ledger row does not
   clear `forbidden`.

   **G2b. Words against the venue's words**

   The distribution audits do not read words. A draft for a venue that
   spells the American way can carry "catalogue", say "by contrast" where
   every venue paper that uses the link says "in contrast", and reach for
   "bridge this gap", which literature on the topic uses and the venue does
   not:

   ```
   python3 .claude/skills/audit/scripts/audit-terminology.py --target <draft> --baseline <venue-corpus-dir> [--domain <literature-dir>] [--families <concepts.tsv>]
   ```

   It reports spellings of the kind fewer venue documents use, one concept
   written two ways inside the draft (a word spelled both ways, a compound
   closed up in one place and hyphenated or open in another, two terms of a
   concept listed in `--families`, a TSV with columns `concept`, `term`), and
   stock phrases no venue document uses, each with the number of venue (and
   `--domain`) documents that use it. Linking forms the venue does not use
   are listed as a hint. Every text is read without its reference list, and
   the report says how many documents had no reference heading to cut. The
   counts say what the venue does; a term the field has no other word for
   stays. Give the main `.tex` file or the directory: a file's `\input`s are
   read with it, and one not found is named, with exit 2 when nothing else was
   reported. A venue with no spelling majority leaves spelling uncompared, and
   the report says so. The spelling pairs and stock phrases are English: a Chinese draft
   is refused (exit 2), not passed.

   **G3. Topic and contribution type against the venue (before choosing it)**

   The venue corpus of `build-venue-baseline.py` answers whether the
   manuscript reads like the venue. It is built from preprints, which skew to
   the subfields whose authors post them, so it cannot say whether the venue
   publishes this topic or this kind of contribution. That takes every
   article the venue published in a window, from the registrar:

   ```
   python3 .claude/skills/audit/scripts/venue-topic-fit.py fetch --issn <ISSN> --from 2024-01-01 --out <corpus.json>
   python3 .claude/skills/audit/scripts/venue-topic-fit.py neighbors --corpus <corpus.json> --title "<title>" --abstract <abstract.txt>
   python3 .claude/skills/audit/scripts/venue-topic-fit.py sample --corpus <corpus.json> --n 100 --seed <int> --out <sheet.tsv>
   python3 .claude/skills/audit/scripts/venue-topic-fit.py tally --sheet <sheet.tsv>
   ```

   `neighbors` gives the nearest articles and where the manuscript's own
   nearest-neighbour similarity falls among the articles': a low percentile
   means its wording sits at the edge of what the venue publishes. Read the
   nearest articles before drawing anything from the number. `sample` draws
   titles to code by contribution type (M method, E evaluation or analysis of
   existing systems, D dataset or benchmark, S study of people or science,
   R review; mark a doubtful code with `?`); `tally` gives shares with 95%
   intervals. The coder is whoever codes the sheet, and the report should
   name them. Three limits go into any report of it: coding from titles is
   coarse; TF-IDF measures shared words, not fit; and every article in the
   corpus was accepted, so nothing here is an acceptance rate.

3. **Output the audit report** using the format below.

## Output Format

```
## Audit Report -- {YYYY-MM-DD}

### Summary

- **Critical**: {N} issues (contradictory data)
- **High**: {N} issues (broken references, missing definitions)
- **Medium**: {N} issues (terminology inconsistency, minor arithmetic)

### Issues

| # | Severity | Category | Location | Issue | Current | Expected |
|---|----------|----------|----------|-------|---------|----------|
| 1 | Critical | Numerical | Ch3 s3.2, Ch5 s5.4 | Sample size differs | 120 (Ch3) vs 125 (Ch5) | Should be consistent |
| 2 | High | Cross-ref | Ch4 s4.1 | Ref to "Section 3.7" | Section 3.7 | Section does not exist |

### Measurements (category G when a baseline exists; category F's experimental low-overlap prompts)

{Per metric: rate, clustering (gap CV), longest gap — with the baseline's
range and where the manuscript sits. Numbers, not verdicts.}

### Recommendations

{Grouped by severity, brief notes on how to resolve each issue.}
```

## Severity Levels

- **Critical**: The same quantitative claim has different values in different chapters. This directly undermines thesis credibility.
- **High**: Broken cross-references, undefined abbreviations on first use, missing table/figure numbers.
- **Medium**: Inconsistent terminology that does not cause factual error, minor rounding discrepancies within tolerance.

## Constraints

1. **Never auto-fix.** List all issues for the user to review and decide. The user may choose to fix selectively.
2. **No emoji** in output.
3. **Report all instances**, not just the first occurrence. If a statistic appears in 4 chapters with 2 different values, list all 4 locations.
4. **Be specific** about locations. Provide chapter number, section number, and surrounding context so the user can find the issue quickly.
5. **Style is measured, not listed as an issue.** What G, G2b and G3 measure goes under Measurements; a rewritten sentence that G2 flags is reported the way G2 says.
