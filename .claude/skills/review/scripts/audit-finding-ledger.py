#!/usr/bin/env python3
"""Close every review finding before submission: one row per finding, from the
reviewer who raised it to the commit that fixed it and a different reviewer who
read the fixed version.

    python3 audit-finding-ledger.py --ledger <ledger.tsv> --repo <git checkout> [--json] [--allow-empty]
                                    [--strict --transcripts <dir of session .jsonl>]

What this replaces. Simulated reviews found real problems, the author agreed
with them, and they were still in the manuscript at submission: the finding sat
in a round's report and nothing listed it as open. Asked after one such round,
the author put it as "the review finds it, the fix never lands". A finding is
closed here only when the ledger can show the whole path, not when someone
remembers fixing it.

Format. A TSV with this header, one row per finding:

    id  mode  raised_by  location  finding  checked  fix  recheck_by  recheck_at  recheck_result  note
    asks  fix_kind  fixed_at

  id              unique within the ledger
  mode            cleanroom (the reviewer had the review packet only) or cross
                  (the reviewer read the other side's session or the whole
                  repository). The two carry different weight and are counted
                  apart.
  raised_by       the reviewer, as round/id (e.g. r3/R2), or the cross-reviewer's name
  location        file:line in the version reviewed (not resolved here: lines
                  move once the fix lands)
  finding         one sentence
  checked         unchecked | true | false: the finding against the original
                  text or code, by the author or the agent, not by the reviewer
  fix             the commit that fixes it, or - when checked is false
  recheck_by      a reviewer other than raised_by who read the fixed version
  recheck_at      the commit the recheck's packet was built from
  recheck_result  fixed | not-fixed
  note            required when checked is false: why the finding does not hold
  asks            what the finding asks the paper to do: narrow (claim less),
                  broaden (claim more), correct, add or clarify. The
                  whole-paper gate (audit-whole-paper.py --ledger) refuses a
                  proposal that moves the paper against an open finding: one
                  that broadens while a finding asks to narrow, or the reverse.
  fix_kind        text, analysis or limitation when fixed; - otherwise
  fixed_at        file:line of the fixed text in the version the recheck read

States. A row is closed when checked is false and the note says why
(closed-rejected), or when checked is true, the fix commit is in the
repository, fixed_at names a line the rechecked version has, and a different
reviewer rechecked a version that contains the fix and found it fixed (closed;
closed-as-limitation when fix_kind is limitation: still closed, but counted
apart, because conceding a finding is not fixing it). Every other state is open,
and is named:

  open-unchecked            nobody has checked it against the original
  open-no-fix               agreed with, no fix commit
  open-no-recheck           fixed, no other reviewer has read the fix
  open-recheck-failed       a recheck found it not fixed
  open-no-place             fixed, but fixed_at does not say where the fixed text is
  fixed-at-missing          fixed_at names a file or line the rechecked version does not have
  rejected-without-reason   checked false with no note
  fix-commit-missing        the fix is not a commit in --repo
  recheck-commit-missing    recheck_at is not a commit in --repo
  recheck-before-fix        the recheck read a version without the fix
  recheck-by-same-reviewer  the reviewer who raised it rechecked it
  mode-unknown | checked-unknown | result-unknown | asks-unknown | fix-kind-unknown | duplicate-id | field-empty

Before submission (--strict). A row still open passes only when the author
said to submit with it open: its note carries 作者点头：uuid <id> (or
author-ok: uuid <id>) and a user message with that uuid is in the session
transcripts under --transcripts. The row is still reported as open, and listed
as author_approved. Without --strict an approval closes nothing.

What this does NOT do: judge whether a finding is right, whether the fix fixes
it, or whether the recheck read the right lines. It checks that the path from
finding to recheck is recorded and that the commits it names exist and come in
order. A recheck that only read the change list still passes here, and is not
a recheck (SKILL.md).

Exit: 1 when any row is open (with --strict: open and not approved by the
author), 2 when the ledger has no rows (unless --allow-empty) or --strict has no
--transcripts to look the approvals up in, 0 otherwise.
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

COLUMNS = ["id", "mode", "raised_by", "location", "finding", "checked", "fix",
           "recheck_by", "recheck_at", "recheck_result", "note", "asks", "fix_kind", "fixed_at"]
MODES = ("cleanroom", "cross")
ASKS = ("narrow", "broaden", "correct", "add", "clarify")
FIX_KINDS = ("text", "analysis", "limitation")
CLOSED = ("closed", "closed-rejected", "closed-as-limitation")
APPROVAL = re.compile(r"(?:作者点头|author-ok)\s*[:：]\s*uuid\s+([0-9a-f][0-9a-f-]{7,})")


def read_ledger(path):
    rows, header_seen = [], False
    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        parts = raw.split("\t")
        if not header_seen:
            if parts[:len(COLUMNS)] != COLUMNS:
                sys.exit(f"LEDGER_COLUMNS: expected {COLUMNS}, found {parts}")
            header_seen = True
            continue
        if len(parts) < len(COLUMNS):
            sys.exit(f"LEDGER_COLUMNS: line {n} has {len(parts)} columns, expected {len(COLUMNS)}")
        row = {k: v.strip() for k, v in zip(COLUMNS, parts)}
        row["line"] = n
        rows.append(row)
    if not header_seen:
        sys.exit(f"LEDGER_COLUMNS: no header row; expected {COLUMNS}")
    return rows


def git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True)


def is_commit(repo, sha):
    return sha not in ("", "-") and git(repo, "cat-file", "-e", f"{sha}^{{commit}}").returncode == 0


def contains(repo, fix, at):
    """True when the version at `at` contains the commit `fix`."""
    return git(repo, "merge-base", "--is-ancestor", fix, at).returncode == 0


def line_at(repo, at, where):
    """True when `where` (file:line, or file:first-last) names a line the version at `at` has."""
    m = re.match(r"^(.+?):(\d+)(?:-(\d+))?$", where)
    if not m:
        return False
    shown = git(repo, "show", f"{at}:{m.group(1)}")
    if shown.returncode != 0:
        return False
    last = int(m.group(3) or m.group(2))
    return 1 <= int(m.group(2)) <= last <= len(shown.stdout.splitlines())


def state_of(row, repo, seen):
    if row["id"] in seen:
        return "duplicate-id"
    for key in ("id", "raised_by", "finding"):
        if row[key] in ("", "-"):
            return "field-empty"
    if row["mode"] not in MODES:
        return "mode-unknown"
    if row["asks"] not in ASKS:
        return "asks-unknown"
    checked = row["checked"]
    if checked == "unchecked":
        return "open-unchecked"
    if checked == "false":
        return "closed-rejected" if row["note"] not in ("", "-") else "rejected-without-reason"
    if checked != "true":
        return "checked-unknown"
    if row["fix"] in ("", "-"):
        return "open-no-fix"
    if not is_commit(repo, row["fix"]):
        return "fix-commit-missing"
    if row["recheck_by"] in ("", "-"):
        return "open-no-recheck"
    if row["recheck_by"] == row["raised_by"]:
        return "recheck-by-same-reviewer"
    if not is_commit(repo, row["recheck_at"]):
        return "recheck-commit-missing"
    if not contains(repo, row["fix"], row["recheck_at"]):
        return "recheck-before-fix"
    result = row["recheck_result"]
    if result == "not-fixed":
        return "open-recheck-failed"
    if result != "fixed":
        return "result-unknown"
    if row["fix_kind"] not in FIX_KINDS:
        return "fix-kind-unknown"
    if row["fixed_at"] in ("", "-"):
        return "open-no-place"
    if not line_at(repo, row["recheck_at"], row["fixed_at"]):
        return "fixed-at-missing"
    return "closed-as-limitation" if row["fix_kind"] == "limitation" else "closed"


def author_line(line, uuid):
    """Whether this transcript line is a message the author typed whose uuid begins with `uuid`. A tool's output, a
    sub-agent's prompt, injected text and a compaction summary are `"type":"user"` records too, and are nobody's
    approval. The writing loop's own rule (transcripts.author_record in its engine), copied because this script runs
    where the engine is not installed; the engine's tests hold the two to the same cases."""
    if f'"uuid":"{uuid}'.encode() not in line:
        return False
    try:
        r = json.loads(line)
    except ValueError:
        return False
    if not isinstance(r, dict) or not str(r.get("uuid") or "").startswith(uuid):
        return False
    if r.get("isSidechain") or r.get("isMeta") or r.get("isCompactSummary") or "toolUseResult" in r:
        return False
    if r.get("type") == "attachment":  # typed while the model was still working
        a = r.get("attachment") or {}
        return a.get("type") == "queued_command" and (a.get("origin") or {}).get("kind") == "human"
    if r.get("type") != "user" or (r.get("origin") or {}).get("kind") != "human":
        return False
    text = (r.get("message") or {}).get("content")
    if not isinstance(text, str):
        text = "\n".join(b.get("text", "") for b in text or [] if isinstance(b, dict) and b.get("type") == "text")
    return not text.lstrip().startswith("<bash-input>")  # a shell command they ran, not their words


def approved_in(transcripts, uuid):
    """Whether a message the author typed with this uuid is in a session transcript under `transcripts`."""
    for f in sorted(Path(transcripts).rglob("*.jsonl")):
        try:
            with open(f, "rb") as fh:
                for line in fh:
                    if author_line(line, uuid):
                        return True
        except OSError:
            continue
    return False


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ledger", required=True)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--allow-empty", action="store_true")
    ap.add_argument("--strict", action="store_true",
                    help="before submission: an open row passes only with the author's approval on record")
    ap.add_argument("--transcripts", help="the session transcripts (.jsonl, searched below this directory)")
    a = ap.parse_args(argv)
    ledger = Path(a.ledger).expanduser().resolve()
    repo = Path(a.repo).expanduser().resolve()
    if not ledger.is_file():
        sys.exit(f"LEDGER_MISSING: {ledger}")
    if git(repo, "rev-parse", "--git-dir").returncode != 0:
        sys.exit(f"REPO_NOT_GIT: {repo} is not a git checkout, so no fix commit can be found")
    if a.strict and not (a.transcripts and Path(a.transcripts).expanduser().is_dir()):
        print("STRICT_NO_TRANSCRIPTS: --strict looks each open row's 作者点头：uuid up in the session transcripts; "
              "give --transcripts <dir>", file=sys.stderr)
        return 2

    rows, seen = read_ledger(ledger), set()
    out = []
    for row in rows:
        st = state_of(row, repo, seen)
        seen.add(row["id"])
        out.append({"id": row["id"], "line": row["line"], "mode": row["mode"], "state": st,
                    "asks": row["asks"], "location": row["location"], "finding": row["finding"],
                    "note": row["note"]})
    open_ids = [r["id"] for r in out if r["state"] not in CLOSED]
    limitation = [r["id"] for r in out if r["state"] == "closed-as-limitation"]
    approved = []
    if a.strict:
        tx = Path(a.transcripts).expanduser()
        for r in out:
            m = APPROVAL.search(r["note"])
            if r["id"] in open_ids and m and approved_in(tx, m.group(1)):
                approved.append(r["id"])
    blocking = [i for i in open_ids if i not in approved]
    by_mode = {m: {"rows": sum(r["mode"] == m for r in out),
                   "open": sum(r["mode"] == m and r["state"] not in CLOSED for r in out)} for m in MODES}
    nothing = not rows
    payload = {
        "schema_version": 1,
        "ledger": str(ledger),
        "repo": str(repo),
        "rows": out,
        "open": open_ids,
        "closed_as_limitation": limitation,
        "strict": a.strict,
        "author_approved": approved,
        "by_mode": by_mode,
        "nothing_checked": nothing,
        "limits": {
            "correctness": "a closed row says the path from finding to recheck is recorded and its commits exist in order; "
                           "it does not say the fix is right or that the recheck read the fixed lines.",
        },
    }
    if a.json:
        print(json.dumps(payload, indent=2, ensure_ascii=False))
    else:
        print(f"finding ledger: {len(rows)} row(s), {len(open_ids)} open, {len(limitation)} closed as a limitation "
              "(counted apart); "
              + "; ".join(f"{m}: {v['rows']} row(s), {v['open']} open" for m, v in by_mode.items()))
        for r in out:
            if r["state"] not in CLOSED:
                ok = " — the author approved submitting with it open" if r["id"] in approved else ""
                print(f"  {r['id']} ({ledger.name}:{r['line']}, {r['mode']}): {r['state']}{ok}\n    {r['finding'][:100]}")
        if a.strict:
            print(f"\nbefore submission: {len(blocking)} open row(s) without the author's approval on record")
        if nothing:
            print("\nNOTHING CHECKED: the ledger has no rows. A review round with no logged finding is not a closed one.")
        print(f"\nNot decided here: {payload['limits']['correctness']}")
    if blocking if a.strict else open_ids:
        return 1
    return 2 if nothing and not a.allow_empty else 0


if __name__ == "__main__":
    sys.exit(main())
