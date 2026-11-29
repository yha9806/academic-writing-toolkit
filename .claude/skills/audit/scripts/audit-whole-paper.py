#!/usr/bin/env python3
"""Check that a change proposal was judged against the whole paper, not only the passage it changes.

    python3 audit-whole-paper.py --proposal <proposal.md or dir> [--manuscript <file or dir> ...] [--root <dir>]
                                 [--intent-card <card.md> | --experiments <list.txt>] [--questions <list.txt>]
                                 [--current <commit>] [--bib <refs.bib>] [--json]
                                 [--ledger <findings.tsv> [--changed <file> ...]]

Why this exists. On one manuscript the abstract's opening and the introduction's first paragraph were revised over
several rounds, a word or a clause at a time, each round answering one reader's comment. Every round passed every
check, because every check reads the sentences that changed. Nobody went back to ask what the whole paper was now
positioned as. The author's instruction afterwards: every change is judged against the whole text and all the
experiments, never against the passage alone.

So every proposal (a rewrite, a correction, an integration plan, an answer to a review comment) carries a section
headed 全文一致性 · Whole-paper consistency, written before anyone reads the proposal. The template and the reasons
are in references/whole-paper-section.md. This script checks that the section is there and filled in:

- the lines 读的版本 · Read at, 改动位置 · Changes at and 定位改动 · Positioning change (yes or no);
- a table 对过的地方 · Checked against with one row for each of the title, the abstract, the first paragraph of the
  introduction, the related work, the research question and the design in the method, the result of each experiment
  (result:<name>, at least one), and the first and the last sentence of the conclusion. Each row quotes the current
  text of that place and says what this change does to it: consistent, must-change or author-decides. A place the
  manuscript does not have is written as `absent: <reason>`;
- a section 对全文定位的影响 · Effect on positioning that says it in words;
- a section 要跟着改的 · Must change with it that lists every row marked must-change (or says none);
- for a positioning change, a section 最接近的先例 · Closest precedent with the work (Precedent:) and how this paper
  differs from it (Difference:). A change at the title, the abstract, the first paragraph of the introduction, the
  research question or the conclusion that is declared not to be a positioning change needs a line
  为什么不算定位 · Why not positioning.

With --manuscript every quoted fragment is looked up in the manuscript's current text (LaTeX markup and whitespace
are ignored on both sides; an ellipsis splits a quotation into pieces, each looked up). This is what separates a
place that was read from one that was named: a quotation that is not in the manuscript was not copied from it, or
was copied from an older version. With --intent-card (its 实验角色 · Experiment roles table) or --experiments (one
name per line) every listed experiment needs a result row; without either, "every experiment" is the proposer's own
list and the report says so. The card's 研究问题 · Research questions section (or --questions, one per line) lists the
questions the paper asks: each needs its own question:<name> row quoting where the paper states it, and a question
written `absent:` is a finding, not a declared gap. On the manuscript this was written for, a few rounds of
one-sentence edits to the abstract and the introduction's opening dropped the third of three research questions, and
every round passed every check. With --current (a commit) the Read at line must name that commit: a proposal read
against an earlier version is read again.

The whole paper is more than its prose (the author, the same day: not only the text, the experiments and the data
too). The table has a row for the supplement; each result row names, in a fourth column, the result file its reading
comes from; and a line 读过的数据 · Data read names the data and result files read for this change, or says
无：<why there are none>. With --root those files must exist (relative to it, or absolute). That a file is named and
exists says it was found, not that it was read. With --bib the precedent must be cited by a key the bibliography holds.

The writing loop's hook applies this as a gate (gates.whole_paper in a workspace's config.json): in a registered
session an edit to the draft, and a commit that changes it, are refused until the newest proposal in the workspace's
proposals/ passes this check against the draft as committed at HEAD, with Read at naming HEAD.

With --ledger (the review skill's finding ledger, closed by audit-finding-ledger.py) the proposal answers to the
findings still open. On one manuscript (2026-11-17) a proposal declared that it broadened one of the paper's findings
while an open review finding asked to narrow the paper's claims, and it passed this check, which did not read findings
at all. So, with a ledger: the line 回答的指认 · Answers names the findings this change answers (or says 无); every id it
names must be in the ledger; a positioning change says its direction on the line 方向 · Direction (narrow, broaden or
neither), and that word must not contradict the positioning line's own (扩 / broaden against narrow, 收窄 / narrow
against broaden); a direction against an open finding (broadening while one asks to narrow, or the reverse) is a
finding wherever that finding sits, because positioning is the whole paper's; and with --changed (the files this
change edits) every open finding whose location is in one of them is either answered or listed on its own line
不回答的 · Not answered: <id>：<why>. A closed finding asks nothing of later changes. The ledger's rows are judged by
audit-finding-ledger.py itself (beside this skill under review/scripts, or $AWT_REVIEW_DIR).

What it cannot see, printed with every report: whether a verdict is right (a row marked consistent may not be; the
author judges); whether a quotation comes from the place its row names (only that it is in the manuscript); whether
the precedent named is the closest one; and anything about the change itself, which audit-sentence-changes.py reads.

Exit: 0 every proposal carries a complete section; 1 at least one finding; 2 nothing to examine (no proposal file,
an empty one, a manuscript, intent card or experiment list that was given but holds nothing to read) or an argument
it does not recognise.
"""
import argparse
import importlib.util
import json
import os
import re
import sys
from pathlib import Path

SECTION = ("全文一致性", "whole-paper consistency")
SUBSECTIONS = {
    "checked": ("对过的地方", "checked against"),
    "effect": ("对全文定位的影响", "effect on positioning"),
    "follow": ("要跟着改的", "must change with it"),
    "precedent": ("最接近的先例", "closest precedent"),
}
FIELDS = {
    "read_at": ("读的版本", "read at"),
    "changes_at": ("改动位置", "changes at"),
    "positioning": ("定位改动", "positioning change"),
    "why_not": ("为什么不算定位", "why not positioning"),
    "precedent": ("先例", "precedent"),
    "difference": ("差别", "差在哪里", "difference"),
    "data_read": ("读过的数据", "data read"),
    "answers": ("回答的指认", "answers"),
    "direction": ("方向", "direction"),
}
NOT_ANSWERED = ("不回答的", "not answered")
DIRECTIONS = (("narrow", ("narrow", "收窄", "缩小")), ("broaden", ("broaden", "扩")), ("neither", ("neither", "不变", "都不")))
OPPOSITE = {"narrow": "broaden", "broaden": "narrow"}
BROADEN_WORDS = re.compile(r"扩|broaden|expand|extend|generali[sz]", re.I)
NARROW_WORDS = re.compile(r"收窄|缩小|narrow|restrict", re.I)
NEGATION = re.compile(r"(?:[不没未非]|\bnot\s+|\bno\s+)$", re.I)
LOCATIONS = {
    "title": ("title", "题目", "标题"),
    "abstract": ("abstract", "摘要"),
    "intro-first": ("intro-first", "introduction first paragraph", "introduction, first paragraph", "引言第一段"),
    "related-work": ("related-work", "related work", "相关工作"),
    "method-question": ("method-question", "research question", "研究问题", "方法里的研究问题"),
    "method-design": ("method-design", "design", "研究设计", "方法里的设计", "设计"),
    "conclusion-first": ("conclusion-first", "结论第一句"),
    "conclusion-last": ("conclusion-last", "结论最后一句"),
    "supplement": ("supplement", "supplementary", "supplementary material", "补充材料", "附录"),
}
REQUIRED = list(LOCATIONS)
POSITIONING_PLACES = {"title", "abstract", "intro-first", "method-question", "conclusion-first", "conclusion-last"}
RESULT_ROW = re.compile(r"^(?:result|结果|实验)\s*[:：]\s*(.+)$", re.I)
QUESTION_ROW = re.compile(r"^(?:question|研究问题|问题)\s*[:：]\s*(.+)$", re.I)
VERDICTS = (  # checked in this order: 不用改 must not read as 跟着改
    ("must-change", ("must-change", "must change", "跟着改")),
    ("author-decides", ("author-decides", "author decides", "待作者定")),
    ("consistent", ("consistent", "一致", "不用改")),
)
ABSENT = re.compile(r"^\s*(?:absent|无此节)\s*[:：]?\s*(.*)$", re.I)
NO_DATA = re.compile(r"^\s*(?:无|none)\s*[:：]\s*(.+)$", re.I)
NONE_WORDS = {"无", "none", "没有", "无。", "none."}
PLACEHOLDERS = {"", "-", "—", "…", "...", "无", "none", "n/a", "na", "tbd", "todo", "待补", "待填", "略"}
QUOTED = re.compile(r"“([^”]+)”|\"([^\"]+)\"|「([^」]+)」|『([^』]+)』")
ELLIPSIS = re.compile(r"…+|\.{3,}|\[\s*\.\.\.\s*\]")
CJK = re.compile(r"[\u3400-\u9fff\uf900-\ufaff]")
WORD = re.compile(r"[A-Za-z0-9]+(?:[-'][A-Za-z0-9]+)*")
HEADING = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
LIST_ITEM = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s+(.*)$")
LIMITS = ("does not judge whether a verdict is right (the author does); does not check that a quotation comes from "
          "the place its row names, only that it is in the manuscript; does not judge whether the precedent named is "
          "the closest; does not read the change itself (audit-sentence-changes.py does)")


def size(text):
    """Latin words plus CJK characters counted three to two words (a six-character Chinese clause counts as four)."""
    return len(WORD.findall(text)) + len(CJK.findall(text)) * 2 // 3


def flatten(text, strip_comments):
    """The same reading of LaTeX or plain text on both sides of a lookup."""
    if strip_comments:
        text = re.sub(r"(?<!\\)%.*", "", text)
    text = re.sub(r"\\(?:cite\w*|ref|eqref|autoref|cref|Cref|label|url|href)\*?(?:\[[^\]]*\])*\{[^}]*\}", " ", text)
    text = text.replace("\\\\", " ")
    text = re.sub(r"\\[a-zA-Z@]+\*?", " ", text)
    text = re.sub(r"\\(.)", r"\1", text)
    text = re.sub(r"[{}$~]", " ", text)
    text = re.sub(r"``|''|[“”„]", '"', text)
    text = re.sub(r"[‘’]", "'", text)
    text = re.sub(r"[–—]|-{2,}", "-", text)
    return re.sub(r"\s+", "", text).casefold()


def label_parts(text):
    text = re.sub(r"[`*_]", "", text).strip()
    return [p.strip().casefold() for p in re.split(r"\s*·\s*|\s+/\s+", text) if p.strip()]


def matches(text, aliases, loose=False):
    """A label part equal to an alias; loosely, one that starts with it ("abstract, first sentence", "摘要第一句")."""
    for part in label_parts(re.sub(r"\([^)]*\)|（[^）]*）", " ", text)):
        for a in aliases:
            if part == a:
                return True
            if loose and part.startswith(a) and (CJK.match(a[-1]) or not part[len(a)].isalnum()):
                return True
    return False


def heading_is(text, aliases):
    low = text.casefold()
    return any(a.casefold() in low for a in aliases)


def read_section(lines):
    """The lines under the 全文一致性 heading, down to the next heading of its level or higher."""
    for i, line in enumerate(lines):
        m = HEADING.match(line)
        if m and heading_is(m.group(2), SECTION):
            level = len(m.group(1))
            body = []
            for nxt in lines[i + 1:]:
                h = HEADING.match(nxt)
                if h and len(h.group(1)) <= level:
                    break
                body.append(nxt)
            return body
    return None


def split_subsections(body):
    """The section's own lines, and each named subsection's lines."""
    own, subs, current = [], {}, None
    for line in body:
        m = HEADING.match(line)
        if m:
            current = next((k for k, al in SUBSECTIONS.items() if heading_is(m.group(2), al)), "other")
            subs.setdefault(current, [])
            continue
        (subs[current] if current else own).append(line)
    return own, subs


def read_fields(lines):
    out = {}
    for line in lines:
        item = LIST_ITEM.match(line)
        text = item.group(1) if item else line
        m = re.match(r"^\s*([^:：|]{1,60}?)\s*[:：]\s*(.*)$", text)
        if not m:
            continue
        for key, aliases in FIELDS.items():
            if key not in out and matches(m.group(1), aliases):
                out[key] = m.group(2).strip()
    return out


def table_rows(lines):
    rows, raw = [], [ln for ln in lines if ln.strip().startswith("|")]
    for i, line in enumerate(raw):
        cells = [c.strip().replace("\x00", "|") for c in line.replace("\\|", "\x00").strip().strip("|").split("|")]
        if all(re.fullmatch(r":?-{2,}:?", c) for c in cells if c):
            continue
        if i + 1 < len(raw) and re.fullmatch(r"\|?[\s:|-]+\|?", raw[i + 1].strip()) and "-" in raw[i + 1]:
            continue  # the header row
        rows.append(cells)
    return rows


def location_of(cell):
    plain = re.sub(r"[`*_]", "", cell).strip()
    for part in [plain] + re.split(r"\s*·\s*", plain):
        m = QUESTION_ROW.match(part.strip())
        if m:
            return "question", m.group(1).strip()
        m = RESULT_ROW.match(part.strip())
        if m:
            return "result", m.group(1).strip()
    for key, aliases in LOCATIONS.items():
        if matches(cell, aliases, loose=True):
            return key, None
    return "other", plain


def verdict_of(cell):
    low = re.sub(r"[`*_]", "", cell).casefold()
    for name, aliases in VERDICTS:
        if any(a in low for a in aliases):
            return name
    return None


def fragments(cell):
    quoted = [next(g for g in m.groups() if g is not None) for m in QUOTED.finditer(cell)]
    return quoted or [cell]


def list_items(lines):
    return [m.group(1).strip() for m in map(LIST_ITEM.match, lines) if m]


def prose(lines):
    return " ".join(ln.strip() for ln in lines if ln.strip() and not ln.strip().startswith("|")).strip()


def placeholder(text):
    """Blank, a stand-in word, or the template's own <...> left unfilled."""
    if re.search(r"<[^<>\n]{2,}>", text):
        return True
    return re.sub(r"[`*_\s。.]", "", text).casefold() in {re.sub(r"[.\s]", "", p) for p in PLACEHOLDERS}


def read_manuscript(path):
    files = [path] if path.is_file() else sorted(
        p for p in path.rglob("*") if p.is_file() and p.suffix in {".tex", ".md", ".txt"}
        and not any(part.startswith(".") for part in p.relative_to(path).parts))
    text = "".join(flatten(p.read_text(encoding="utf-8", errors="replace"), p.suffix == ".tex") for p in files)
    return files, text


def card_section(path, aliases):
    """The lines under the intent card's heading named by aliases, or None when it has none."""
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    start = next((i for i, ln in enumerate(lines) if HEADING.match(ln)
                  and heading_is(HEADING.match(ln).group(2), aliases)), None)
    if start is None:
        return None
    level = len(HEADING.match(lines[start]).group(1))
    block = []
    for ln in lines[start + 1:]:
        h = HEADING.match(ln)
        if h and len(h.group(1)) <= level:
            break
        block.append(ln)
    return block


def card_column(block, words):
    """The entries of the first table's column whose header holds one of words (placeholders dropped)."""
    raw = [ln for ln in block if ln.strip().startswith("|")]
    if len(raw) < 3:
        return []
    header = [c.strip().casefold() for c in raw[0].strip().strip("|").split("|")]
    col = next((i for i, c in enumerate(header) if any(w in c for w in words)), None)
    if col is None:
        return None
    names = []
    for ln in raw[2:]:
        cells = [c.strip() for c in ln.strip().strip("|").split("|")]
        if col < len(cells) and not placeholder(cells[col]):
            names.append(cells[col])
    return names


def experiments_from_card(path):
    block = card_section(path, ("实验角色", "experiment roles"))
    return None if block is None else card_column(block, ("experiment", "实验"))


def questions_from_card(path):
    """The research questions the author's card lists (a list, or a table's question column), or None. A paper's
    third question dropped from the introduction over a few rounds of one-sentence edits is what this is for."""
    block = card_section(path, ("研究问题", "research questions"))
    if block is None:
        return None
    # "RQ1: …" left as the template wrote it is not a question
    items = [i for i in list_items(block) if not placeholder(i) and not placeholder(re.split(r"[:：]", i, maxsplit=1)[-1])]
    return items or card_column(block, ("question", "问题")) or None


def bib_keys(path):
    return set(re.findall(r"@\w+\s*\{\s*([^,\s]+)\s*,", path.read_text(encoding="utf-8", errors="replace")))


def squash(s):
    return re.sub(r"[\s`*_]", "", s).casefold()


def uncovered(listed, named):
    """The listed names (an experiment, a research question) that no row names. A row names one when it contains the
    whole listed name, or is the listed name's opening up to a boundary ("RQ3" names "RQ3: does ..."; "RQ" names
    none of RQ1-RQ3, so one row cannot stand for all)."""
    norm = lambda s: re.sub(r"\s+", " ", re.sub(r"[`*_]", "", s)).strip().casefold()
    def names(x, h):
        if not x or not h:
            return False
        return squash(x) in squash(h) or (x.startswith(h) and (len(x) == len(h) or not x[len(h)].isalnum()))
    return [x for x in listed if not any(names(norm(x), norm(n)) for n in named)]


def paths_in(value):
    return [re.sub(r"[`*]", "", t).strip() for t in re.split(r"[,，、;；]", value) if re.sub(r"[`*]", "", t).strip()]


def missing_path(tok, root):
    """A named file that is not there: relative to root, or absolute; #key, @"fragment" and :lines are pointers into it."""
    p = re.sub(r":\d+(?:-\d+)?$", "", re.split(r"[#@]", tok, maxsplit=1)[0]).strip()
    if not p:
        return True
    q = Path(os.path.expanduser(p))
    return not (q if q.is_absolute() else Path(root) / q).exists()


def ledger_module():
    """audit-finding-ledger.py, which says whether each finding is open: beside this skill, or in $AWT_REVIEW_DIR."""
    d = os.environ.get("AWT_REVIEW_DIR")
    path = Path(d) / "audit-finding-ledger.py" if d else \
        Path(__file__).resolve().parents[2] / "review" / "scripts" / "audit-finding-ledger.py"
    if not path.is_file():
        raise ValueError("the finding-ledger checker is not at %s" % path)
    spec = importlib.util.spec_from_file_location("awt_finding_ledger", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def load_ledger(path, repo):
    """[{id, state, open, asks, location, finding}], each row judged by audit-finding-ledger.py. ValueError when the
    ledger cannot be read: a gate told to read a ledger and unable to is not a pass."""
    mod = ledger_module()
    try:
        rows = mod.read_ledger(Path(path))
    except SystemExit as e:  # the checker stops on a malformed ledger
        raise ValueError(str(e))
    out, seen = [], set()
    for row in rows:
        st = mod.state_of(row, Path(repo), seen)
        seen.add(row["id"])
        out.append({"id": row["id"], "state": st, "open": st not in mod.CLOSED, "asks": row["asks"],
                    "location": row["location"], "finding": row["finding"]})
    return out


def _signals(text, words):
    return any(not NEGATION.search(text[:m.start()]) for m in words.finditer(text))


def direction_of(value):
    low = re.sub(r"[`*_]", "", value or "").strip().casefold()
    for name, aliases in DIRECTIONS:
        if any(low.startswith(a) for a in aliases):
            return name
    return None


def _strip_dot(p):
    p = p.replace(os.sep, "/")
    while p.startswith("./"):
        p = p[2:]
    return p


def lands_on(location, changed, changed_keys):
    """Whether a finding at `location` (file:line, or a place name such as abstract) is where this change lands."""
    loc = location.strip()
    m = re.match(r"^(.+?):\d+(?:-\d+)?$", loc)
    f = m.group(1) if m else loc
    if "/" not in f and "." not in f:   # a place name rather than a file
        return location_of(f)[0] in changed_keys
    f = _strip_dot(f)
    for c in map(_strip_dot, changed):
        if c == f or c.endswith("/" + f) or f.endswith("/" + c) or c.rsplit("/", 1)[-1] == f.rsplit("/", 1)[-1]:
            return True
    return False


def check_ledger(report, add, fields, own, ledger, changed, changed_keys, positioning, pos_text):
    ids = {r["id"] for r in ledger}
    raw = fields.get("answers")
    answers = []
    if raw is None or not raw.strip() or re.search(r"<[^<>\n]{2,}>", raw):
        add("answers-missing", "回答的指认 · Answers: name the findings of the ledger this change answers, or say 无 · none")
    else:
        answers = [t for t in re.split(r"[,，、;；\s]+", raw) if t and t.casefold() not in NONE_WORDS]
    not_answered = {}
    for line in own:
        item = LIST_ITEM.match(line)
        m = re.match(r"^\s*([^:：|]{1,60}?)\s*[:：]\s*(.*)$", item.group(1) if item else line)
        if m and matches(m.group(1), NOT_ANSWERED):
            parts = re.split(r"[:：\s]+", m.group(2).strip(), 1)
            not_answered[parts[0]] = parts[1].strip() if len(parts) > 1 else ""
    for fid in list(answers) + list(not_answered):
        if fid not in ids:
            add("answers-unknown", "%s is not a finding in the ledger" % fid)
    for fid, why in not_answered.items():
        if placeholder(why):
            add("not-answered-unexplained", "不回答的 · Not answered: %s needs a reason" % fid)

    direction = direction_of(fields.get("direction"))
    report["direction"], report["answers"] = direction, answers
    if direction is None and (positioning == "yes" or fields.get("direction")):
        add("direction-missing", "方向 · Direction: say whether this change narrows the paper's claims, broadens "
                                 "them, or neither (narrow / broaden / neither)")
    wide, tight = _signals(pos_text, BROADEN_WORDS), _signals(pos_text, NARROW_WORDS)
    said = "broaden" if wide and not tight else "narrow" if tight and not wide else None
    if direction and said and direction != said:
        add("direction-inconsistent", "方向 · Direction says %s, but the positioning line says %s: %r"
            % (direction, said, pos_text[:80]))
    moving = direction or said
    if moving in OPPOSITE:
        against = [r for r in ledger if r["open"] and r["asks"] == OPPOSITE[moving]]
        if against:
            add("direction-against-finding", "this change %ss the paper while open finding(s) ask to %s it: %s. "
                "Answer them, or close them in the ledger with a reason, before moving the other way"
                % (moving, OPPOSITE[moving], "; ".join("%s (%s): %s" % (r["id"], r["location"], r["finding"][:80])
                                                       for r in against)))
    if changed is None:
        report["open_here"] = None
        return
    here = [r for r in ledger if r["open"] and lands_on(r["location"], changed, changed_keys)]
    report["open_here"] = [r["id"] for r in here]
    unjudged = [r for r in here if r["id"] not in answers and r["id"] not in not_answered]
    if unjudged:
        add("finding-unjudged", "open finding(s) where this change lands are neither answered (回答的指认 · Answers) "
            "nor listed as 不回答的 · Not answered with a reason: %s"
            % "; ".join("%s (%s, asks %s): %s" % (r["id"], r["location"], r["asks"], r["finding"][:80]) for r in unjudged))


def check(path, manuscript_text, experiments, bib, questions=None, current=None, root=None, ledger=None, changed=None):
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    report = {"file": str(path), "findings": [], "rows": [], "author_decides": [], "absent": []}
    add = lambda kind, detail: report["findings"].append({"kind": kind, "detail": detail})
    body = read_section(lines)
    if body is None:
        add("section-missing", "no heading 全文一致性 · Whole-paper consistency: the proposal was not judged against "
                               "the whole paper")
        return report
    own, subs = split_subsections(body)
    fields = read_fields(own)

    if placeholder(fields.get("read_at", "")):
        add("read-at-missing", "say which version of the manuscript was read (a commit, or a file and a date)")
    elif current and current[:7].casefold() not in fields["read_at"].casefold():
        add("read-at-stale", "the proposal read %r, not the current version %s: a later edit needs the whole paper "
                             "read again" % (fields["read_at"][:60], current[:7]))
    data = fields.get("data_read", "")
    nodata = NO_DATA.match(data)
    if (nodata and placeholder(nodata.group(1))) or (not nodata and placeholder(data)):
        add("data-read-missing", "读过的数据 · Data read: name the data and result files read for this change, or say "
                                 "无：<why there are none>; the whole paper includes its experiments and data")
    elif not nodata and root:
        for tok in paths_in(data):
            if missing_path(tok, root):
                add("data-not-found", "读过的数据 · Data read names %r, which is not at %s" % (tok, root))
    changes = [c.strip() for c in re.split(r"[,，、;；]", fields.get("changes_at", "")) if c.strip()]
    if not changes or placeholder(fields.get("changes_at", "")):
        add("changes-at-missing", "say where this change edits the manuscript (改动位置 · Changes at)")
    changed_keys = {location_of(c)[0] for c in changes}

    pos_text = re.sub(r"[`*_]", "", fields.get("positioning", "")).casefold()
    says_yes = bool(re.match(r"\s*(?:是|yes\b)", pos_text))
    says_no = bool(re.match(r"\s*(?:否|no\b)", pos_text))
    head = pos_text[:20]  # the template's own "是 / yes 或 否 / no", left unfilled, says both
    both = bool(re.search(r"是|\byes\b", head)) and bool(re.search(r"否|\bno\b", head))
    positioning = None if both or not (says_yes or says_no) else ("yes" if says_yes else "no")
    report["positioning"] = positioning
    if positioning is None:
        add("positioning-undeclared", "定位改动 · Positioning change must say yes (是) or no (否), not both and not blank")
    bearing = sorted(changed_keys & POSITIONING_PLACES)
    if positioning == "no" and bearing and placeholder(fields.get("why_not", "")):
        add("positioning-unexplained", "the change edits %s but is declared not a positioning change; say why in "
                                       "为什么不算定位 · Why not positioning" % ", ".join(bearing))

    if "checked" not in subs:
        add("checked-section-missing", "no subsection 对过的地方 · Checked against")
    rows = table_rows(subs.get("checked", []))
    seen, results, asked = set(), [], []
    for cells in rows:
        if len(cells) < 3:
            add("row-malformed", "a row needs three cells (place, current text, after this change): | %s |"
                % " | ".join(cells))
            continue
        key, name = location_of(cells[0])
        seen.add(key)
        if key == "result":
            results.append(name)
        if key == "question":
            asked.append(name)
        row = {"location": cells[0], "key": key, "verdict": verdict_of(cells[2]), "pieces_checked": 0}
        report["rows"].append(row)
        absent = ABSENT.match(cells[1])
        if absent:
            if key == "question":
                add("question-absent", "%s: a research question the paper asks is not stated in it" % cells[0])
            elif placeholder(absent.group(1)):
                add("absent-unexplained", "%s is marked absent with no reason" % cells[0])
            report["absent"].append(cells[0])
            continue
        if row["verdict"] is None:
            add("verdict-missing", "%s: say consistent, must-change or author-decides" % cells[0])
        elif row["verdict"] == "author-decides":
            report["author_decides"].append(cells[0])
        if key == "result":  # a reading in the prose is checked against the file it came from, not against memory
            src = cells[3] if len(cells) > 3 else ""
            if placeholder(src):
                add("result-source-missing", "%s: name the result file this reading comes from (fourth column, "
                                             "出处 · Source)" % cells[0])
            elif root:
                for tok in paths_in(src):
                    if missing_path(tok, root):
                        add("result-source-not-found", "%s: %r is not at %s" % (cells[0], tok, root))
        frags = fragments(cells[1])
        floor = 1 if key == "title" else 4
        if sum(size(f) for f in frags) < floor:
            add("fragment-too-short", "%s: quote the current text of this place (at least %d words), not a "
                                      "placeholder: %r" % (cells[0], floor, cells[1][:80]))
            continue
        if manuscript_text is not None:
            for frag in frags:
                for piece in ELLIPSIS.split(frag):
                    if size(piece) < (1 if key == "title" else 2):
                        continue
                    row["pieces_checked"] += 1
                    if flatten(piece, False) not in manuscript_text:
                        add("fragment-not-in-manuscript", "%s: %r is not in the manuscript as it stands"
                            % (cells[0], piece.strip()[:100]))
    if "question" in seen:  # one row per research question stands for the method's question row
        seen.add("method-question")
    for key in REQUIRED:
        if key not in seen:
            add("location-missing", "no row for %s (%s)" % (key, " / ".join(LOCATIONS[key][1:3])))
    if "result" not in seen:
        add("location-missing", "no row for the result of any experiment (result:<name>)")
    report["results"], report["questions"] = results, asked

    for exp in uncovered(experiments or [], results):
        add("experiment-missing", "no result row for the experiment %r" % exp)
    for q in uncovered(questions or [], asked):
        add("question-missing", "no row for the research question %r (question:<name>, quoting where the paper "
                                "states it)" % q[:80])

    effect = prose(subs.get("effect", []))
    if "effect" not in subs or placeholder(effect) or size(effect) < 4:
        add("positioning-effect-missing", "对全文定位的影响 · Effect on positioning: say in words what the paper is "
                                          "positioned as before and after this change, or why it does not move")

    must = [r for r in report["rows"] if r["verdict"] == "must-change"]
    if "follow" not in subs:
        add("follow-section-missing", "no subsection 要跟着改的 · Must change with it")
    else:
        items = [i.casefold() for i in list_items(subs["follow"])]
        text = prose(subs["follow"]).casefold()
        if not items and not must and not any(w in re.sub(r"[`*_\s]", "", text) for w in NONE_WORDS):
            add("follow-section-empty", "要跟着改的 · Must change with it lists nothing and does not say none")
        for r in must:
            # a result row is named by its own name: "result" alone would let one listed result cover them all
            names = {re.sub(r"[`*_]", "", r["location"]).strip().casefold()} | set(label_parts(r["location"]))
            if r["key"] in LOCATIONS:
                names |= {r["key"]} | set(LOCATIONS[r["key"]])
            if not any(n and n in item for n in names for item in items):
                add("follow-up-unlisted", "%s is marked must-change but 要跟着改的 · Must change with it does not "
                                          "list it" % r["location"])

    if positioning == "yes":
        pfields = read_fields(subs.get("precedent", []))
        if "precedent" not in subs or placeholder(pfields.get("precedent", "")):
            add("precedent-missing", "a positioning change names its closest precedent (最接近的先例 · Closest "
                                     "precedent, line 先例 · Precedent:)")
        elif bib is not None:
            value = pfields["precedent"]
            keys = set()
            for group in re.findall(r"\\cite\w*\*?(?:\[[^\]]*\])*\{([^}]+)\}", value):
                keys.update(k.strip() for k in group.split(","))
            keys.update(re.findall(r"@([\w:.\-/]+)", value))
            missing = sorted(k for k in keys if k not in bib)
            if not keys or missing:
                add("precedent-not-in-bib", "the precedent is not cited by a key the bibliography holds: %s"
                    % (", ".join(missing) if missing else "no \\cite{key} or @key in %r" % value[:80]))
        if "precedent" in subs and placeholder(pfields.get("difference", "")):
            add("difference-missing", "say how this paper differs from the precedent (差别 · Difference:)")
    if ledger is not None:
        check_ledger(report, add, fields, own, ledger, changed, changed_keys, positioning, pos_text)
    return report


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--proposal", action="append", required=True,
                    help="a proposal file, or a directory whose .md files are proposals (repeatable)")
    ap.add_argument("--manuscript", action="append",
                    help="the manuscript as it stands: a file, or a directory of .tex/.md/.txt (repeat it for a "
                         "supplement kept elsewhere)")
    ap.add_argument("--root", help="where the result files and data the proposal names are looked up (relative paths)")
    ap.add_argument("--intent-card", help="the intent card whose 实验角色 · Experiment roles table lists the experiments")
    ap.add_argument("--experiments", help="a file naming the experiments, one per line")
    ap.add_argument("--questions", help="a file naming the research questions, one per line (the intent card's "
                                        "研究问题 · Research questions section is read when it has one)")
    ap.add_argument("--current", help="the version the proposal must have read (a commit); Read at must name it")
    ap.add_argument("--bib", help="the bibliography the precedent must be cited from")
    ap.add_argument("--ledger", help="the finding ledger (review/scripts/audit-finding-ledger.py format); its commits "
                                     "are looked up in --root, or in the ledger's own repository")
    ap.add_argument("--changed", action="append",
                    help="a file this change edits (repeatable): an open finding located in one must be judged")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    def stop(msg):
        print("audit-whole-paper: " + msg, file=sys.stderr)
        sys.exit(2)

    proposals = []
    for p in map(Path, args.proposal):
        if p.is_dir():
            proposals += sorted(q for q in p.glob("*.md") if q.is_file())
        elif p.is_file():
            proposals.append(p)
    proposals = [p for p in proposals if p.read_text(encoding="utf-8", errors="replace").strip()]
    if not proposals:
        stop("nothing to examine: no proposal with any text in %s" % ", ".join(args.proposal))

    manuscript_text, manuscript_files = None, []
    if args.manuscript:
        manuscript_text = ""
        for mpath in map(Path, args.manuscript):
            if not mpath.exists():
                stop("nothing to look quotations up in: %s does not exist" % mpath)
            files, text = read_manuscript(mpath)
            if not text:
                stop("nothing to look quotations up in: no text in %s" % mpath)
            manuscript_files += files
            manuscript_text += text
    if args.root and not Path(args.root).is_dir():
        stop("no directory at --root %s" % args.root)

    def names_in(path, what):
        lst = Path(path)
        names = [ln.strip() for ln in (lst.read_text(encoding="utf-8").splitlines() if lst.is_file() else [])
                 if ln.strip() and not ln.strip().startswith("#")]
        if not names:
            stop("the %s list %s names none" % (what, lst))
        return names

    experiments, experiments_from, questions, questions_from = None, None, None, None
    if args.intent_card and args.experiments:
        stop("give --intent-card or --experiments, not both")
    if args.intent_card:
        card = Path(args.intent_card)
        experiments = experiments_from_card(card) if card.is_file() else None
        if not experiments:
            stop("the intent card %s has no 实验角色 · Experiment roles table with named experiments" % card)
        experiments_from = str(card)
        questions = questions_from_card(card)
        questions_from = str(card) if questions else None
    elif args.experiments:
        experiments, experiments_from = names_in(args.experiments, "experiment"), args.experiments
    if args.questions:
        questions, questions_from = names_in(args.questions, "research question"), args.questions

    bib = None
    if args.bib:
        if not Path(args.bib).is_file():
            stop("no bibliography at %s" % args.bib)
        bib = bib_keys(Path(args.bib))
        if not bib:
            stop("the bibliography %s holds no entry" % args.bib)

    ledger = None
    if args.ledger:
        if not Path(args.ledger).is_file():
            stop("no finding ledger at %s" % args.ledger)
        try:
            ledger = load_ledger(args.ledger, args.root or Path(args.ledger).resolve().parent)
        except ValueError as e:
            stop("the finding ledger %s cannot be read: %s" % (args.ledger, e))

    reports = [check(p, manuscript_text, experiments, bib, questions, args.current, args.root, ledger, args.changed)
               for p in proposals]
    not_checked = []
    if ledger is None:
        not_checked.append("the proposal was not read against a finding ledger (no --ledger)")
    elif args.changed is None:
        not_checked.append("which open findings sit where this change lands (no --changed): only the direction was "
                           "checked against them")
    if manuscript_text is None:
        not_checked.append("quotations were not looked up in the manuscript (no --manuscript)")
    if experiments is None:
        not_checked.append("the experiments were not checked against any list (no --intent-card or --experiments): "
                           "'every experiment' is the proposal's own list")
    if questions is None:
        not_checked.append("the research questions were not checked against any list (no 研究问题 · Research "
                           "questions in the card, no --questions): one dropped question would not be seen")
    if not args.current:
        not_checked.append("whether Read at is the current version (no --current)")
    if not args.root:
        not_checked.append("the result files and data the proposal names were not looked up (no --root)")
    if bib is None:
        not_checked.append("the precedent was not checked against a bibliography (no --bib)")
    flagged = sum(1 for r in reports if r["findings"])
    out = {"proposals": reports, "manuscript_files": [str(f) for f in manuscript_files],
           "experiments": experiments, "experiments_from": experiments_from,
           "questions": questions, "questions_from": questions_from,
           "not_checked": not_checked, "limits": LIMITS, "flagged": flagged}
    if args.json:
        print(json.dumps(out, ensure_ascii=False, indent=2))
    else:
        for r in reports:
            print("%s: %s" % (r["file"], "%d finding(s)" % len(r["findings"]) if r["findings"] else "complete"))
            for f in r["findings"]:
                print("  [%s] %s" % (f["kind"], f["detail"]))
            if r["rows"]:
                looked = sum(x["pieces_checked"] for x in r["rows"])
                missing = sum(1 for f in r["findings"] if f["kind"] == "fragment-not-in-manuscript")
                print("  rows: %d; positioning change: %s; quotations looked up in the manuscript: %s"
                      % (len(r["rows"]), r.get("positioning"),
                         "%d, %d not found" % (looked, missing) if manuscript_text is not None else "none"))
            if r["author_decides"]:
                print("  for the author to decide: " + ", ".join(r["author_decides"]))
            if r["absent"]:
                print("  declared absent: " + ", ".join(r["absent"]))
            if r.get("open_here"):
                print("  open findings where this change lands: " + ", ".join(r["open_here"]))
        for n in not_checked:
            print("not checked: " + n)
        print("%d of %d proposal(s) flagged." % (flagged, len(reports)))
        print("limits: " + LIMITS)
    sys.exit(1 if flagged else 0)


if __name__ == "__main__":
    main()
