#!/usr/bin/env python3
"""Every check in this toolkit must fail closed on an empty target.

    python3 scripts/check-fails-closed.py [--json]

Why this exists. Three times this toolkit reported a pass for work it had not
done: the citation fidelity audit examined zero Markdown files in a LaTeX
manuscript and exited 0; `verify-refs` read an empty bibliography and exited 0;
`count-words` was handed an unrecognised positional argument, silently counted a
different directory, and exited 0. Each was found by hand, one at a time, months
apart. A check that examines nothing and returns 0 is worse than no check,
because a green result is read as "looked and found nothing wrong".

So this runs every check script against an empty directory and requires a
non-zero exit. It is the regression test for the property itself: a new script
that forgets to fail closed turns this red.

The registry is the other half. Discovery alone cannot tell a check from a
converter, so every script under `.claude/skills/*/scripts/` must be listed in
CHECKS or in NOT_CHECKS with a reason. A script in neither is an error, which is
what keeps this list from rotting as the toolkit grows.

Scope: every script under `.claude/skills/*/scripts/`, and every
`scripts/audit-*.py`. The three project audits under `scripts/` (citations,
British English, paragraph logic) were outside the first version of this
registry and all three exited 0 on an empty base-dir, the same shape this file
exists to catch; found 2026-09-20, four days after the registry was written.
`session-scan.py` (empty targets: a directory that is not a repository, a
repository with no remote) and this script carry the property in their own
tests (T178, T157) rather than here.

Exit: 0 when every check failed closed and every script is accounted for, 1
otherwise.
"""
import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKILLS = ROOT / ".claude" / "skills"
SCRIPTS = ROOT / "scripts"

# Each entry builds the argv for running that check against an empty target.
# EMPTY is a directory with no manuscript, no bibliography and no notes.
CHECKS = {
    "audit/audit-citation-fidelity.mjs":
        lambda s, empty: ["node", str(s), "--base-dir", str(empty)],
    "audit/audit-claim-ledger.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty),
                          "--ledger", str(empty / "ledger.tsv")],
    "audit/audit-number-ledger.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty),
                          "--ledger", str(empty / "numbers.tsv")],
    "audit/audit-method-ledger.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty), "--ledger", "method-ledger.tsv"],
    "audit/audit-generated-copies.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty), "--manifest", "generated.json"],
    "audit/audit-float-reviews.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty), "--main", "main.tex", "--reviews", "reviews.tsv"],
    "audit/audit-claim-positioning.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty)],
    "audit/audit-prose-structure.py":
        lambda s, empty: ["python3", str(s), "--target", str(empty), "--baseline", str(empty)],
    # A manuscript that is not there: nothing read (exit 2).
    "audit/audit-cross-refs.py":
        lambda s, empty: ["python3", str(s), "--root", str(empty), str(empty / "main.tex")],
    # A manuscript that is not there: nothing read (exit 2).
    "audit/audit-front-matter.py":
        lambda s, empty: ["python3", str(s), "--root", str(empty), str(empty / "main.tex")],
    "audit/audit-prose-fingerprint.py":
        lambda s, empty: ["python3", str(s), "--target", str(empty)],
    # The prose view feeds the chapter checks; a file it cannot read, or that holds no prose, stops the run (exit 2)
    # rather than handing them an empty chapters/ directory.
    "audit/prose-view.py":
        lambda s, empty: ["python3", str(s), "--out", str(empty / "view"), str(empty / "none.tex")],
    # No proposal to read: a directory with no proposal in it is not a proposal that passed (exit 2).
    "audit/audit-whole-paper.py":
        lambda s, empty: ["python3", str(s), "--proposal", str(empty)],
    # Nothing to compare: no prose in the draft, and no version before it.
    "audit/audit-sentence-changes.py":
        lambda s, empty: ["python3", str(s), "--target", str(empty), "--base", str(empty)],
    # No draft prose and no venue documents (exit 2).
    "audit/audit-terminology.py":
        lambda s, empty: ["python3", str(s), "--target", str(empty), "--baseline", str(empty)],
    # A reader panel's three steps: nothing to read, nothing to check, nothing to tally (exit 2 each).
    "readers/build-reader-packet.py":
        lambda s, empty: ["python3", str(s), "--text", str(empty / "empty.bib"), "--out", str(empty / "packet")],
    "readers/check-reader-output.py":
        lambda s, empty: ["python3", str(s), "--packet", str(empty / "packet.json"), "--outputs", str(empty)],
    "readers/tally-readers.py":
        lambda s, empty: ["python3", str(s), "--packet", str(empty / "packet.json"), "--outputs", str(empty)],
    "review/audit-review-findings.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty),
                          "--findings", str(empty / "findings.tsv")],
    # No ledger file, and an empty directory that is no git checkout: nothing closed is not a pass.
    "review/audit-finding-ledger.py":
        lambda s, empty: ["python3", str(s), "--ledger", str(empty / "ledger.tsv"), "--repo", str(empty)],
    "map/count-words.mjs":
        lambda s, empty: ["node", str(s), "--base-dir", str(empty)],
    "verify-refs/verify-refs.py":
        lambda s, empty: ["python3", str(s), "--bib", str(empty / "empty.bib")],
    # No bibliography and no manuscript: nothing reconciled is not a pass (exit 2).
    "verify-refs/reconcile-cites.py":
        lambda s, empty: ["python3", str(s), "--bib", str(empty / "empty.bib"), str(empty / "main.tex")],
    # No file to lint: nothing linted is not a pass (exit 2).
    "note/notes-lint.mjs":
        lambda s, empty: ["node", str(s)],
    "scripts/audit-citations.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty), "--json"],
    "scripts/audit-british-english.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty), "--json"],
    "scripts/audit-logic.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty), "--json"],
    "scripts/audit-openers.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty), "--json"],
    "scripts/audit-public-content.py":
        lambda s, empty: ["python3", str(s), "--base-dir", str(empty), "--json"],
    # A fixture validator for the writing-control bench; an empty bench is not a valid one (exit 1).
    "scripts/check_lost_in_conversation_bench.py":
        lambda s, empty: ["python3", str(s), str(empty)],
}

NOT_CHECKS = {
    "export/convert_to_docx.py": "converter: Markdown to .docx, makes no pass/fail claim",
    "audit/citations.mjs": "library: citation extraction and notes-source parsing used by the fidelity audit; no claim of its own",
    "audit/quote-fidelity.mjs": "library: quote graders (pure functions) used by the fidelity audit; no claim of its own",
    "audit/pdf-pages.mjs": "library: page labelling of pdftotext output used by the fidelity audit; no claim of its own",
    "audit/chinese-prose.py": "library: the Chinese reading (detection, sentences, units, word lists) used by the changed-sentence and structure audits; no claim of its own",
    "audit/build-venue-baseline.py": "corpus builder: fetches a venue's papers from arXiv and writes a manifest; makes no pass/fail claim about a manuscript, and its own corpus floor exits 2 (T176)",
    "audit/blind-pair.py": "blind read: shuffles two versions for the author and proves the order afterwards; the author's pick is the result, not a pass or a fail, and a missing pick, a forged secret or a swapped text exits 2 (T295)",
    "audit/venue-topic-fit.py": "venue survey: places a manuscript's topic among a venue's articles and tallies coded contribution types; a position is not a pass or a fail, and an empty corpus, an uncoded row or an unknown code exits 2 (T211, T212)",
}


def discovered():
    out = {}
    for path in sorted(SKILLS.glob("*/scripts/*")):
        if path.suffix not in {".py", ".mjs"} or "__pycache__" in path.parts:
            continue
        out[f"{path.parent.parent.name}/{path.name}"] = path
    # scripts/check_*.py make pass/fail claims too; one sat outside this registry until 2026-09-21.
    for path in sorted(list(SCRIPTS.glob("audit-*.py")) + list(SCRIPTS.glob("check_*.py"))):
        out[f"scripts/{path.name}"] = path
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args(argv)

    scripts = discovered()
    problems, results = [], []

    for name in sorted(set(scripts) - set(CHECKS) - set(NOT_CHECKS)):
        problems.append({"kind": "unregistered-script", "script": name,
                         "detail": "add it to CHECKS with an empty-target invocation, "
                                   "or to NOT_CHECKS with the reason it makes no pass/fail claim"})
    for name in sorted((set(CHECKS) | set(NOT_CHECKS)) - set(scripts)):
        problems.append({"kind": "registered-script-missing", "script": name,
                         "detail": "listed in this registry but not on disk"})

    with tempfile.TemporaryDirectory() as tmp:
        empty = Path(tmp)
        (empty / "empty.bib").write_text("", encoding="utf-8")
        (empty / "ledger.tsv").write_text("claim\tcite_key\tsnippet\tsource_file\tlevel\n", encoding="utf-8")
        (empty / "findings.tsv").write_text("location\tsource\tproblem\n", encoding="utf-8")
        (empty / "numbers.tsv").write_text("number\tscope\tartifact\tlocator\n", encoding="utf-8")
        for name in sorted(set(CHECKS) & set(scripts)):
            argv_ = CHECKS[name](scripts[name], empty)
            run = subprocess.run(argv_, capture_output=True, text=True, cwd=ROOT)
            head = (run.stdout or run.stderr).strip().splitlines()
            results.append({"script": name, "exit": run.returncode,
                            "first_line": head[0][:110] if head else ""})
            if run.returncode == 0:
                problems.append({"kind": "passes-on-an-empty-target", "script": name,
                                 "detail": f"exited 0 with nothing to examine: {head[0][:90] if head else '(no output)'}"})
            # The other way a check reports on work it did not do: it is handed
            # an argument it does not recognise, quietly examines something else
            # and exits 0. `count-words` did this with an unknown positional and
            # counted the toolkit's own template instead of the manuscript.
            bogus = subprocess.run(argv_[:2] + ["--zzz-not-a-real-flag"],
                                   capture_output=True, text=True, cwd=ROOT)
            results[-1]["exit_on_unknown_argument"] = bogus.returncode
            if bogus.returncode == 0:
                problems.append({"kind": "accepts-an-unknown-argument", "script": name,
                                 "detail": "exited 0 when given an argument it does not recognise, "
                                           "so a mistyped invocation reports on whatever it examined instead"})

    payload = {"schema_version": 1, "scripts_found": len(scripts),
               "checks_run": len(results), "results": results,
               "problems": problems, "problem_count": len(problems)}
    if a.json:
        print(json.dumps(payload, indent=2, ensure_ascii=False))
    else:
        print(f"fails-closed: {len(results)} check(s) run against an empty target, "
              f"{len(NOT_CHECKS)} script(s) registered as not-a-check")
        for r in results:
            print(f"  exit {r['exit']}  {r['script']}")
        if problems:
            print()
            for p in problems:
                print(f"{p['kind']}: {p['script']}\n    {p['detail']}")
        else:
            print("\nOK: every check fails closed, and every script is accounted for.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
