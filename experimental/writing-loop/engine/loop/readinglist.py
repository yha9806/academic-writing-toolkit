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

What was taken out. A sentence cut from the three sections, with no sentence written in its place, is listed as
（删去）<the sentence>: the author reads what the paper no longer says as well as what it says now. A rewritten sentence is
listed once, as it reads now.

The same landing listed again gives the same list: its rows keep their numbers and what the author wrote in them, and
only what an earlier `--since` brings is added below.

State. While the newest list has a sentence unread or marked 不过, `loop state` is not ready. With `"reading": {}` in
the workspace's config, a list that has not been made, or that the three sections have moved past, also keeps it from
ready. A sentence unread or 不过 that is still in the draft (or, taken out, still gone) is carried to the next list; one
the author passed is not listed again until it changes. A section whose heading none of SECTIONS knows is said and keeps
the paper from ready: `{"sections": [<heading regexes>]}` names the paper's own, one per section to read.
"""
import io
import random
import re
from pathlib import Path

from . import config as C
from . import gitio
from .align import align, ratio
from .text import latex_outline, markdown_sections, prose_words, split_sentences

#: A heading's number, if it has one: 1 / 1.2. / IV. / A. / 一、 / （二） / 第三章
_NUM = (r"^[\s§]*(?:第\s*[一二三四五六七八九十百\d]+\s*[章节節]|[（(]?(?:\d+(?:\.\d+)*|[一二三四五六七八九十]+)"
        r"|[（(]?(?:[ivxl]+|[a-z])(?=[.、．:：)）]))?[\s.、．:：)）]*")
SECTIONS = (r"(?i)" + _NUM + r"(?:(?:extended |structured )?abstract|(?:中文|英文)?摘\s*要)\s*(?:$|[:：.])",
            r"(?i)" + _NUM + r"(?:(?:[\w ,]+ (?:and|\\?&) )?introduction\b"
            r"|引\s*言|[导導]\s*言|前\s*言|[绪緒]\s*[论論]|问题的?提出)",
            r"(?i)" + _NUM + r"(?:.*(?:\band |& ?|/ ?|[与與和及、]\s*))?(?:conclusions?\b|concluding\b"
            r"|(?:研究|主要|全文)?(?:[结結]\s*[论論]|[结結]\s*束?\s*[语語]|[总總]\s*[结結]))")
NAMES = ("摘要", "引言", "结论")
GONE = "（删去）"
DIR = ("model", "reading")
COLUMNS = ["id", "句子 · sentence", "过 · 不过"]
CELL = re.compile(r"^\s*(不过|过|fail|pass)\b.*?\buuid\s+([0-9a-f][0-9a-f-]{7,})", re.I)
BARE = re.compile(r"^\s*(不过|过|fail|pass)\b", re.I)


def on(cfg):
    return isinstance(cfg.get("reading"), dict)


def _patterns(cfg):
    return ((cfg.get("reading") or {}).get("sections") if on(cfg) else None) or SECTIONS


def section_of(heading, patterns):
    """The place in `patterns` of the first that knows this heading, or None."""
    return next((i for i, p in enumerate(patterns) if re.search(p, heading)), None)


def _norm(s):
    return re.sub(r"\s+", " ", s).strip()


def _cut(cfg, commit):
    """(sentences, known): the sentences of the sections to read at `commit`, in order, each once, and which of the
    patterns found a section. A LaTeX subsection belongs to the section it is in, whatever its own heading."""
    from . import doctor
    multi = isinstance(cfg["draft"]["glob"], list)
    paths = doctor.draft_paths(cfg, commit)
    texts = [gitio.show(cfg["repo"], commit, p) or "" for p in (paths if multi else paths[-1:])]
    latex = cfg["draft"].get("format", "markdown") == "latex"
    if latex:  # each file ends where its document does
        texts = [re.sub(r"(?m)^([^%\n]*?)\\end\{document\}[\s\S]*", r"\1", t) for t in texts]
    text = "\n\n".join(texts)
    pats, out, known, inside = _patterns(cfg), [], set(), None
    for level, heading, body in (latex_outline(text) if latex else [(0, h, b) for h, b in markdown_sections(text)]):
        hit = section_of(heading, pats)
        if inside is not None and level > inside[0]:
            hit = inside[1]
        else:
            inside = (level, hit) if hit is not None else None
        if hit is None:
            continue
        known.add(hit)
        for par in re.split(r"\n\s*\n", body):
            for s in split_sentences(par):
                t = _norm(s)
                if t and t not in out and (not latex or prose_words(t)):  # \label{…} on its own is not a sentence
                    out.append(t)
    return out, known


def sentences_at(cfg, commit):
    return _cut(cfg, commit)[0]


def unknown_sections(cfg, commit):
    """What to call each section to read that no heading at `commit` was known as; [] when the draft is not there."""
    from . import doctor
    if not doctor.draft_paths(cfg, commit):
        return []
    pats, known = _patterns(cfg), _cut(cfg, commit)[1]
    return [NAMES[i] if pats is SECTIONS else p for i, p in enumerate(pats) if i not in known]


def taken_out(old, new):
    """The sentences of `old` that `new` no longer has and nothing was written in place of. One rewritten past
    recognition is a sentence gone and a sentence added at the same place (between the same neighbours): the new one is on
    the list already, so as many as were added there, the most alike first, count as rewritten."""
    a = align(old, new)
    at = {i: j for i, j, _ in a["pairs"]}
    at.update({i: js[-1] for i, js, *_ in a["splits"]})
    at.update({i: j for iss, j, *_ in a["merges"] for i in iss})
    places, back = {}, {}
    for i, j in at.items():
        back[j] = max(back.get(j, -1), i)
    for i, js, *_ in a["splits"]:
        back.update({j: i for j in js})
    for j in a["added"]:
        before = next((back[k] for k in range(j - 1, -1, -1) if k in back), -1)
        places.setdefault(before, ([], []))[1].append(j)
    for i in a["removed"]:
        before = next((k for k in range(i - 1, -1, -1) if k in at), -1)
        places.setdefault(before, ([], []))[0].append(i)
    out = []
    for gone, added in places.values():
        alike = sorted(gone, key=lambda i: max((ratio(old[i], new[j]) for j in added), default=0), reverse=True)
        out += alike[len(added):]
    return [old[i] for i in sorted(out)]


def changed(cfg, base, head):
    """What the author has to read between the two: the sentences that are new at `head`, then those taken out."""
    old, new = sentences_at(cfg, base), sentences_at(cfg, head)
    before = set(old)
    return [t for t in new if t not in before] + [GONE + t for t in taken_out(old, new)]


def _stands(text, now):
    """Whether a listed sentence is still what it was listed as: in the draft or, listed as taken out, still not."""
    return text[len(GONE):] not in now if text.startswith(GONE) else text in now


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
    """Write the list for the draft at the ref; (path, rows). `since` is the landing before (default: where this
    landing's own list began, else the commit of the list before it). ValueError when there is no starting point, or
    when the draft has none of the sections to read."""
    repo = cfg["repo"]
    head = gitio.rev_parse(repo, cfg["ref"])
    own_path = Path(ws).joinpath(*DIR) / f"{head[:7]}.tsv"
    path = Path(out) if out else own_path
    own_path = path if path.is_file() else own_path
    ometa, own = read(own_path) if own_path.is_file() else ({}, [])  # this landing, listed before
    earlier = [p for p in lists(ws) if p.name != f"{head[:7]}.tsv"]
    pmeta, prows = read(earlier[-1]) if earlier else ({}, [])
    # a list whose stretch is from a landing to itself says nothing of where it began (one written over before 2026-12)
    base = since or (ometa.get("from") if ometa.get("from") != head else None) or pmeta.get("to")
    if not base:
        raise ValueError("还没有待读单：第一次要说从哪一版算起（--since <上次落稿的提交>）")
    base = gitio.rev_parse(repo, base)
    now, known = _cut(cfg, head)
    if not known:
        raise ValueError(f"{head[:7]} 的稿子里一节也没认出（要的是摘要、引言、结论）："
                         "在 config.json 的 reading.sections 里写上这几节标题的正则")
    rows = [r for r in own if _stands(r["text"], now)]
    listed = {r["text"] for r in rows}
    more = [{"text": t, "cell": ""} for t in changed(cfg, base, head) if t not in listed]
    listed |= {r["text"] for r in more}
    seen = {}
    more += [{"text": r["text"], "cell": r["cell"]} for r in prows
             if _stands(r["text"], now) and r["text"] not in listed and verdict(cfg, r["cell"], seen) != "pass"]
    seed = int(seed if seed is not None else ometa.get("seed") or int(head[:8], 16))
    random.Random(seed).shuffle(more)
    # the author answers by number, so a row that has one keeps it
    last = max((int(r["id"][1:]) for r in rows if re.fullmatch(r"R\d+", r["id"])), default=0)
    for i, r in enumerate(more, last + 1):
        r["id"] = f"R{i}"
    rows += more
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
    if prev or on(cfg):
        lost = unknown_sections(cfg, gitio.rev_parse(cfg["repo"], cfg["ref"]))
        if lost:
            out.append(f"待读单没认出{'、'.join(lost)}（标题没见过；在 reading.sections 里写上，稿子没有这一节就别列它）")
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
