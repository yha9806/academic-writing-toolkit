"""The author's reading list (spec 2026-11-29, P3): the sentences a landing changed in the abstract, the introduction
and the conclusion, in a shuffled order, with one column for 过 or 不过.

Why. The sentence audit's pairs.tsv gave the author a verdict column for every rewritten sentence; on one
manuscript none of 1848 was filled. What the author does not read is not read, however well it is listed. So this list
holds only the three sections a reader meets first, only the sentences that changed, each read on its own (the order is
shuffled, with a seed written in the file, so the same pair of commits gives the same list).

Where. `<workspace>/model/reading/<head7>.tsv`, written by `loop reading-list`. It is not sent to the author: it goes
into the weekly page when the author asks for one, and the author answers in the conversation. A verdict counts only
when its cell names that message, `过 uuid <id>` or `不过 uuid <id>`, and the message is in this manuscript's
transcripts; a bare 过 is the model's and counts as unread (the same rule as an acceptance, coverage.read_by_author).

State. While the newest list has a sentence unread or marked 不过, `loop state` is not ready. With `"reading": {}` in
the workspace's config (optionally `{"sections": [<heading regexes>]}`), a list that has not been made, or that the
three sections have moved past, also keeps it from ready. A sentence unread or 不过 that is still in the draft is
carried to the next list; one the author passed is not listed again until it changes.
"""
import io
import random
import re
from pathlib import Path

from . import config as C
from . import gitio
from .text import sentences_of

SECTIONS = (r"(?i)^\s*(abstract|摘要)\s*$",
            r"(?i)^\s*(\d+(\.\d+)*\.?\s*)?(introduction|引言)\s*$",
            r"(?i)^\s*(\d+(\.\d+)*\.?\s*)?(conclusions?|结论)\b.*$")
DIR = ("model", "reading")
COLUMNS = ["id", "句子 · sentence", "过 · 不过"]
CELL = re.compile(r"^\s*(不过|过|fail|pass)\b.*?\buuid\s+([0-9a-f][0-9a-f-]{7,})", re.I)
BARE = re.compile(r"^\s*(不过|过|fail|pass)\b", re.I)


def on(cfg):
    return isinstance(cfg.get("reading"), dict)


def _rules(cfg):
    pats = ((cfg.get("reading") or {}).get("sections") if on(cfg) else None) or SECTIONS
    return [{"match": p, "prefix": f"R{i}", "kind": "prose", "flat": True} for i, p in enumerate(pats)]


def _norm(s):
    return re.sub(r"\s+", " ", s).strip()


def sentences_at(cfg, commit):
    """The sentences of the three sections at `commit`, in order, each once."""
    from . import doctor
    multi = isinstance(cfg["draft"]["glob"], list)
    paths = doctor.draft_paths(cfg, commit)
    if not paths:
        return []
    text = "\n\n".join(gitio.show(cfg["repo"], commit, p) or "" for p in (paths if multi else [paths[-1]]))
    out = []
    for s in sentences_of(text, _rules(cfg), cfg["draft"].get("format", "markdown")):
        t = _norm(s["text"])
        if t and t not in out:
            out.append(t)
    return out


def changed(cfg, base, head):
    before = set(sentences_at(cfg, base))
    return [t for t in sentences_at(cfg, head) if t not in before]


def read(path):
    """(meta, rows): meta from the `# key: value` lines, rows [{id, text, cell}]."""
    meta, body = {}, []
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        m = re.match(r"^#\s*(from|to|seed|name)\s*:\s*(.*)$", line)
        if m:
            meta[m.group(1)] = m.group(2).strip()
        elif line.strip() and not line.startswith("#"):
            body.append(line)
    rows = []
    for line in body[1:]:
        parts = line.split("\t") + ["", ""]
        rows.append({"id": parts[0].strip(), "text": parts[1].strip(), "cell": parts[2].strip()})
    return meta, rows


def write(path, meta, rows):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    buf = io.StringIO()
    buf.write("# 待读单 · reading list：摘要、引言、结论里改过的句子，顺序打乱\n")
    for k in ("name", "from", "to", "seed"):
        if meta.get(k) is not None:
            buf.write(f"# {k}: {meta[k]}\n")
    buf.write("# 每句在「过 · 不过」一栏写 过 或 不过，带上作者那条消息：过 uuid <id>。没带的算没读。\n")
    buf.write("\t".join(COLUMNS) + "\n")
    for r in rows:
        buf.write("\t".join([r["id"], _norm(r["text"].replace("\t", " ")), _norm(r["cell"].replace("\t", " "))]) + "\n")
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(buf.getvalue(), encoding="utf-8")
    tmp.replace(path)


def lists(ws):
    d = Path(ws).joinpath(*DIR)
    return sorted((p for p in d.glob("*.tsv") if p.is_file()), key=lambda p: p.stat().st_mtime) if d.is_dir() else []


def verdict(cfg, cell, seen):
    """pass | fail | unverified (filled with no message on record: the model's) | None (unread)."""
    from . import targets as TG
    m = CELL.match(cell or "")
    if m:
        uuid = m.group(2)
        if uuid not in seen:
            seen[uuid] = bool(cfg.get("transcripts")) and bool(TG._approval_in_transcripts(cfg, uuid))
        if seen[uuid]:
            return "fail" if m.group(1).lower() in ("不过", "fail") else "pass"
        return "unverified"
    return "unverified" if BARE.match(cell or "") else None


def build(cfg, ws, since=None, seed=None, out=None):
    """Write the list for the draft at the ref; (path, rows). `since` is the landing before (default: the newest
    list's own commit). ValueError when there is no starting point."""
    repo = cfg["repo"]
    head = gitio.rev_parse(repo, cfg["ref"])
    prev = lists(ws)
    pmeta, prows = read(prev[-1]) if prev else ({}, [])
    base = since or pmeta.get("to")
    if not base:
        raise ValueError("还没有待读单：第一次要说从哪一版算起（--since <上次落稿的提交>）")
    base = gitio.rev_parse(repo, base)
    now = sentences_at(cfg, head)
    new = changed(cfg, base, head)
    seen = {}
    carried = [r for r in prows if r["text"] in now and r["text"] not in new
               and verdict(cfg, r["cell"], seen) != "pass"]
    path = Path(out) if out else Path(ws).joinpath(*DIR) / f"{head[:7]}.tsv"
    kept = {}
    if path.is_file():  # the same landing listed again: keep what was written in it
        kept = {r["text"]: r["cell"] for r in read(path)[1]}
    rows = [{"text": t, "cell": kept.get(t, "")} for t in new] + \
           [{"text": r["text"], "cell": kept.get(r["text"], r["cell"])} for r in carried]
    seed = int(head[:8], 16) if seed is None else int(seed)
    random.Random(seed).shuffle(rows)
    for i, r in enumerate(rows, 1):
        r["id"] = f"R{i}"
    write(path, {"name": cfg.get("name"), "from": base, "to": head, "seed": seed}, rows)
    return str(path), rows


def blockers(cfg, ws):
    """What the reading list says stands between the paper and the author: [str]."""
    out = []
    prev = lists(ws)
    if prev:
        meta, rows = read(prev[-1])
        seen = {}
        marks = [verdict(cfg, r["cell"], seen) for r in rows]
        unread = sum(1 for v in marks if v in (None, "unverified"))
        if unread:
            mine = sum(1 for v in marks if v == "unverified")
            out.append(f"待读单 {unread} 句作者没读" + (f"（其中 {mine} 句填了却没带作者的消息，不算）" if mine else ""))
        failed = sum(1 for v in marks if v == "fail")
        if failed:
            out.append(f"待读单 {failed} 句不过")
    if on(cfg):
        if not prev:
            out.append("待读单还没出（loop reading-list --since <上次落稿>）")
        else:
            to = read(prev[-1])[0].get("to")
            head = gitio.rev_parse(cfg["repo"], cfg["ref"])
            if to and to != head:
                n = len(changed(cfg, to, head))
                if n:
                    out.append(f"待读单没跟上：摘要、引言、结论在 {to[:7]} 之后改了 {n} 句")
    return out
