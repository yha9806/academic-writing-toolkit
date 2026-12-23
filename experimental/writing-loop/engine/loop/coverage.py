"""Coverage: for every check in the catalogue, has it looked at the draft as it is now?

Nothing here is a standing table. The status of each check is computed from three things that already exist: the
index (the tracked draft, sentence by sentence, with a stable id and a text hash), the record of that check's last
run (cache/coverage/runs/<id>.json, written by the run itself), and the workspace config. Delete the cache and the
answer becomes 从未运行, which is true.

A status is one of the constants below, and only 最新 is green. In particular a check that cannot read this draft's
format, lacks a prerequisite, was waived, failed, or never ran is shown as such; none of them is ever reported as
up to date. That is the property this module exists for: a capability that sits beside a manuscript without being
run on it has to be visible, in the terminal, on the notch, and in the line the agent reads every turn.
"""
import datetime as dt
import difflib
import fnmatch
import hashlib
import importlib.util
import io
import json
import os
import re
import subprocess
import tarfile
import tempfile
import time
from pathlib import Path

from . import catalogue as K
from . import history as H
from . import targets as TG

OK = "最新"
STALE = "过期"
NEVER = "从未运行"
MISSING = "缺前提"
NOT_APPLICABLE = "不适用"
WAIVED = "已豁免"
FAILED = "失败"
# Out of date, and someone said the change is too small to re-run for: counted as current, not as attention. It holds
# only for the draft and the run it was said about; the next change to what the check reads makes it 过期 again.
# (09-27: after a reader round only a few terms changed, and the notch kept asking for a panel nobody meant to rerun.)
ACCEPTED = "接受过期"
ATTENTION = (STALE, NEVER, MISSING, FAILED)
# Not a check's status: an open gate or strategic risk from the workspace's register (targets.risks). Kept out of
# ATTENTION so it is never counted as a check to run; shown ahead of every check in the per-turn line instead.
PENDING = "未决"
TIMEOUT = 60
SCHEMA = 1

CITE = {"latex": re.compile(r"\\[a-zA-Z]*cite[a-zA-Z]*\*?(?:\[[^\]]*\])*\{"),
        "markdown": re.compile(r"\[@[^\]]+\]|\([A-Z][A-Za-z'’\-]+(?: et al\.)?(?:,| and [A-Z][A-Za-z'’\-]+,)? \d{4}")}
DIGIT = re.compile(r"\d")


# ---------------------------------------------------------------- inputs

def _git(repo, *args, binary=False):
    r = subprocess.run(["git", "-C", str(repo), *args], capture_output=True)
    if r.returncode:
        return None
    return r.stdout if binary else r.stdout.decode("utf-8", "replace").strip()


def _sha(data):
    return hashlib.sha1(data if isinstance(data, bytes) else data.encode("utf-8")).hexdigest()


def draft_format(cfg):
    return cfg["draft"].get("format") or "markdown"


def draft_files(cfg, head):
    """The draft's files at head, by the index's own rule (history._draft_at): a list names every file of one draft;
    a glob names one file per version and only the highest-numbered is the draft. A check that read the superseded
    versions too would report on text nobody is revising."""
    got = H._draft_at(cfg, head)
    if not got:
        return []
    return list(got) if isinstance(got, list) else [got]


def also_checked(cfg):
    """Files that are submitted with the draft but not tracked sentence by sentence (a supplement, an appendix):
    whole-text checks read them, and a change to them makes those checks stale."""
    return list(K.get(cfg, "inputs.also_checked") or [])


def reads_also(check):
    """Whether a check reads the also-checked files (a supplement): every whole-text check, and the ledgers and
    citation reconciliation, which bind sentences wherever they are (09-27: text moved into a supplement left three
    checks reporting it missing, and a later change to the supplement turned nothing stale)."""
    return check["scope"]["kind"] == "all" or bool(check.get("also"))


def check_inputs(check, cfg):
    """{role: repo path} a check reads besides the draft: its own inputs, plus the also-checked files for a check
    that reads them (reads_also)."""
    out = dict(check["inputs"](cfg))
    if reads_also(check):
        out.update({f"also{i}": q for i, q in enumerate(also_checked(cfg))})
    return out


_GLOB = re.compile(r"[*?\[]")


def expand_inputs(cfg, head, inputs):
    """Roles whose path is a glob (the files a number ledger answers for, tables/*.tex) become one role per file that
    matches at head, so the run reads them and a change to any of them makes it stale. A glob that matches nothing is
    kept as it is: materialize then says the input is not there, instead of the run reading less."""
    if not head or not any(_GLOB.search(p) for p in inputs.values()):
        return dict(inputs)
    from . import gitio
    files = gitio.ls_tree(cfg["repo"], head, ".")
    out = {}
    for role, p in inputs.items():
        if not _GLOB.search(p):
            out[role] = p
            continue
        hits = sorted(f for f in files if fnmatch.fnmatch(f, p))
        if not hits:
            out[role] = p
        for j, f in enumerate(hits):
            out[f"{role}.{j}"] = f
    return out


def optional_inputs(check, cfg, head):
    """{role: repo path} the check reads when the repository has them (reading notes beside Markdown chapters)."""
    opt = check.get("optional")
    if not opt:
        return {}
    return {r: p for r, p in opt(cfg).items() if _git(cfg["repo"], "cat-file", "-e", f"{head}:{p}") is not None}


def waivers(ws):
    """Waivers count only from the workspace's human/ folder, which the hooks refuse to let the agent write: a
    decision not to run a check is the author's. A waiver in config.json is reported and ignored."""
    try:
        d = json.loads((Path(ws) / "human" / "waivers.json").read_text(encoding="utf-8"))
        return {k: str(v) for k, v in d.items() if str(v).strip()} if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def indexed_versions(ws):
    """Every indexed version of the draft, oldest first, and the head the index was built from. (None, None) if the
    index is not there."""
    try:
        from . import index as X
        d = X.read_doc(ws, "sentences.json")
    except (OSError, ValueError):
        return None, None
    return d.get("versions") or [], d.get("head")


def current_sentences(ws):
    """The latest version's sentences from the index on disk, and the head it was built from. (None, None) if the
    index is not there: coverage then refuses to say anything is up to date."""
    vs, head = indexed_versions(ws)
    if vs is None:
        return None, None
    return (vs[-1]["sentences"] if vs else []), head


def in_sections(sec, prefixes):
    """A sentence of section `sec` belongs to prefix p if it is p or a subsection of p (p + lower-case letters)."""
    sec = sec or ""
    for p in prefixes:
        rest = sec[len(p):]
        if sec == p or (sec.startswith(p) and rest.isalpha() and rest.islower()):
            return True
    return False


def _scope_sentences(check, cfg, sentences):
    kind = check["scope"]["kind"]
    fmt = draft_format(cfg)
    if kind in ("none", "tree"):
        return []
    if kind == "all":
        return list(sentences)
    if kind == "cite":
        if fmt != "latex":
            # Markdown citations take many forms (author-year in and outside brackets, [@key]); the checks' own
            # extractors find more than any one pattern here, so a Markdown citation check watches the whole text.
            return list(sentences)
        return [s for s in sentences if CITE["latex"].search(s["text"])]
    if kind == "numbers":
        return [s for s in sentences if DIGIT.search(s["text"])]
    if kind == "sections":
        prefixes = K.get(cfg, check["scope"]["config"]) or check["scope"]["default"]
        return [s for s in sentences if in_sections(s.get("section"), prefixes)]
    raise ValueError(f"unknown scope kind {kind}")


def scope_of(check, cfg, sentences):
    """{sid: hash} for the indexed sentences whose change makes this check stale."""
    return {s["sid"]: s["hash"] for s in _scope_sentences(check, cfg, sentences)}


def order_of(check, cfg, sentences):
    """The sequence of those sentences with their section and paragraph: a reordering or a merge of paragraphs
    changes what a reader (or a sentence-rhythm measure) sees without changing any sentence."""
    seq = [[s["sid"], s.get("section"), s.get("par")] for s in _scope_sentences(check, cfg, sentences)]
    return _sha(json.dumps(seq)) if seq else None


def unindexed_of(check, cfg, head):
    """What the index cannot see but the check reads: text outside the indexed sections (a preamble's keywords,
    a section with no rule). For a whole-text check, every draft file's blob; for a citation or number check, the
    draft's lines that carry a citation or a digit."""
    kind = check["scope"]["kind"]
    if kind == "tree":
        return {"tree": _git(cfg["repo"], "rev-parse", f"{head}^{{tree}}")}
    if kind == "all" or (kind == "cite" and draft_format(cfg) != "latex"):
        return {f: _git(cfg["repo"], "rev-parse", f"{head}:{f}") for f in draft_files(cfg, head)}
    if kind in ("cite", "numbers"):
        rx = CITE.get(draft_format(cfg), CITE["markdown"]) if kind == "cite" else DIGIT
        lines = []
        for f in draft_files(cfg, head):
            text = _git(cfg["repo"], "show", f"{head}:{f}") or ""
            lines += [f"{f}\0{ln}" for ln in text.splitlines() if rx.search(ln)]
        return {"lines": _sha("\n".join(lines))}
    return {}


_OUTSIDE_CACHE = {}


def _git_head(repo):
    """A repository read at its HEAD commit (git:<repo> in a check's outside list): the commit, or None."""
    r = subprocess.run(["git", "-C", repo, "rev-parse", "HEAD"], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else None


def outside_hash(path):
    """A file or a directory by content (a directory: every file's relative path and bytes). A missing path: None.
    Content, not size: a replaced PDF of the same size is a different corpus. File digests are memoised on
    (path, size, mtime) for the life of the process."""
    if str(path).startswith("git:"):
        return _git_head(str(path)[4:])
    p = Path(path)

    def file_digest(q):
        st = q.stat()
        key = (str(q), st.st_size, st.st_mtime_ns)
        if key not in _OUTSIDE_CACHE:
            _OUTSIDE_CACHE[key] = _sha(q.read_bytes())
        return _OUTSIDE_CACHE[key]
    if p.is_file():
        return file_digest(p)
    if p.is_dir():
        rows = sorted(f"{q.relative_to(p)}\0{file_digest(q)}" for q in p.rglob("*") if q.is_file())
        return _sha("\n".join(rows))
    return None


def script_hash(check):
    """The check's scripts and everything beside them: a skill's scripts directory is hashed whole, because a
    script's behaviour lives in the libraries it imports from there too."""
    h = hashlib.sha1()
    if check.get("project"):
        # A project check's "script" is its definition in the workspace, and any file outside the repository its
        # command names (a script kept elsewhere): a changed command or a changed outside script is a different check.
        h.update(json.dumps(check.get("definition"), sort_keys=True, ensure_ascii=False).encode())
        for a in (check.get("definition") or {}).get("argv") or []:
            q = Path(str(a)).expanduser()
            if q.is_absolute() and q.is_file():
                h.update(str(q).encode() + b"\0" + q.read_bytes())
    for s in check["scripts"]:
        p = K.script_path(s)
        files = [p] if (Path(s).is_absolute() or s.startswith("scripts/")) else \
            sorted(q for q in p.parent.rglob("*") if q.is_file() and "__pycache__" not in q.parts)
        for q in files:
            h.update(str(q.name).encode() + b"\0" + (q.read_bytes() if q.is_file() else b"<missing>"))
    return h.hexdigest()


def config_hash(check, cfg):
    """The configuration this check's run depends on, and nothing else: its prerequisites, the keys it declares it
    reads, the paths of its inputs and the draft rule. An unrelated change must not make an expensive check (a paid
    reader panel) stale."""
    keep = {"needs": {n: K.get(cfg, n) for n in check["needs"]},
            "keys": {n: K.get(cfg, n) for n in check.get("config_keys") or []},
            "inputs": check_inputs(check, cfg),
            "draft": {k: cfg["draft"].get(k) for k in ("glob", "format")}}
    return _sha(json.dumps(keep, sort_keys=True, ensure_ascii=False, default=str))


def snapshot(check, cfg, sentences, head):
    """What a run of this check at head looks at. Two runs with equal snapshots would see the same thing."""
    inputs = {role: _git(cfg["repo"], "rev-parse", f"{head}:{path}")
              for role, path in expand_inputs(cfg, head, check_inputs(check, cfg)).items()}
    for role, path in (check.get("optional") or (lambda c: {}))(cfg).items():
        inputs[f"?{role}"] = _git(cfg["repo"], "rev-parse", f"{head}:{path}")
    return {"scope": scope_of(check, cfg, sentences),
            "order": order_of(check, cfg, sentences),
            "unindexed": unindexed_of(check, cfg, head),
            "inputs": inputs,
            "outside": {q: outside_hash(q) for q in check["outside"](cfg)},
            "script": script_hash(check),
            "config": config_hash(check, cfg)}


def diff(old, new):
    """Reasons a past snapshot no longer matches, and how many scope sentences changed."""
    reasons, n = [], 0
    o, c = old.get("scope") or {}, new["scope"]
    edited = sum(1 for k in o.keys() & c.keys() if o[k] != c[k])
    added, removed = len(c.keys() - o.keys()), len(o.keys() - c.keys())
    n = edited + added + removed
    if n:
        parts = [f"改 {edited}" if edited else "", f"新增 {added}" if added else "", f"删 {removed}" if removed else ""]
        reasons.append("句子" + " ".join(x for x in parts if x))
    elif old.get("order") != new["order"]:
        reasons.append("句子顺序或分段变了")
    if old.get("unindexed") != new["unindexed"]:
        reasons.append("索引外的正文变了")
    for role in sorted(set(old.get("inputs") or {}) | set(new["inputs"])):
        if (old.get("inputs") or {}).get(role) != new["inputs"].get(role):
            reasons.append(f"输入 {role} 变了")
    for q in sorted(set(old.get("outside") or {}) | set(new["outside"])):
        if (old.get("outside") or {}).get(q) != new["outside"].get(q):
            reasons.append(f"数据仓 {Path(q[4:]).name} 有新提交" if q.startswith("git:") else f"外部文件 {Path(q).name} 变了")
    if old.get("script") != new["script"]:
        reasons.append("检查脚本本身改过")
    if old.get("config") != new["config"]:
        reasons.append("工作区配置改过")
    return reasons, n


# ---------------------------------------------------------------- records

def runs_dir(ws):
    return Path(ws) / "cache" / "coverage" / "runs"


def load_run(ws, cid):
    try:
        return json.loads((runs_dir(ws) / f"{cid}.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def save_run(ws, rec):
    d = runs_dir(ws)
    d.mkdir(parents=True, exist_ok=True)
    tmp = d / f".{rec['id']}.{os.getpid()}.tmp"
    tmp.write_text(json.dumps(rec, ensure_ascii=False, sort_keys=True), encoding="utf-8")
    tmp.replace(d / f"{rec['id']}.json")


_DEVICE_LABEL = {"contrast_per_1k": "对比句式", "explanatory_colon_per_1k": "解释性冒号", "semicolon_per_1k": "分号"}
_ROLE_LABEL = {"method": "方法节", "limitations": "局限节", "related": "相关工作", "dataset": "数据集节"}


def _peaks_summary(data):
    """With --per-file: how many files were measured alone, and each device whose peak sits in a section that should
    be plain (backwards) or deserves a look. A peak in the discussion, results or conclusion is not a finding."""
    pf = data.get("per_file")
    if not isinstance(pf, dict) or not pf:
        return ""
    bits = []
    for key, p in (data.get("peaks") or {}).items():
        if isinstance(p, dict) and p.get("verdict") in ("backwards", "look"):
            role = _ROLE_LABEL.get(p.get("role"), p.get("role") or "")
            bits.append(f"{_DEVICE_LABEL.get(key, key)}峰值在 {p.get('file')}（{role}，"
                        f"{'反了' if p['verdict'] == 'backwards' else '值得看'}）")
    d = data.get("densest")
    if isinstance(d, dict) and d.get("file") and isinstance(d.get("value"), (int, float)):
        # The structure audit names the section whose clauses have the fewest commas to breathe at. Descriptive: no
        # section is an outlier against a baseline built from whole papers.
        bits.append(f"从句/逗号最高 {d['file']}（{d['value']:.2f}，只作描述）")
    return f"；逐节 {len(pf)} 个文件" + ("：" + "；".join(bits) if bits else "")


def interpret(check_id, code, stdout, stderr):
    """(verdict, summary). verdict: ok | findings | failed. Exit 2 is never a pass: it means nothing was examined or
    a precondition failed, and the check says so on stderr."""
    first = next((x.strip() for x in (stdout or stderr or "").splitlines() if x.strip()), "")
    try:
        data = json.loads(stdout) if stdout and stdout.lstrip().startswith("{") else None
    except ValueError:
        data = None
    if code == 2:
        return "failed", "没有查到任何对象或前提不满足（退出码 2）：" + (stderr.strip().splitlines() or [first])[-1][:160]
    if isinstance(data, dict) and data.get("citations_checked") and data.get("notes_sources_indexed") == 0:
        # Citations were checked against no reading notes at all: every quote went unverified.
        return "failed", f"查了 {data['citations_checked']} 条引用，却一份阅读笔记都没读到"
    if code not in (0, 1):
        return "failed", f"退出码 {code}：" + ((stderr or "").strip().splitlines() or [first or "（无输出）"])[-1][:160]
    if not isinstance(data, dict):
        # Every catalogued check is run with --json and prints its result as one object. Exit 0 or 1 without one is
        # a crash (a traceback, a malformed ledger's error line, a missing file): nothing was examined.
        tail = ((stderr or "").strip().splitlines() or [first or "（无输出）"])[-1][:160]
        return "failed", f"退出码 {code} 却没有给出结果：{tail}"
    summary = ""
    if isinstance(data, dict):
        if isinstance(data.get("summary_zh"), str) and data["summary_zh"]:
            # A check that says what it found in one line says it best; the shapes below are guesses at older ones.
            summary = data["summary_zh"]
        elif "outliers" in data:
            out = data.get("outliers") or []
            summary = f"越界 {len(out)} 项" + (f"：{', '.join(out)}" if out else "")
            # Inside the baseline's range but outside its 5th-95th percentile band: not an outlier, and not clean.
            edge = data.get("edge") or []
            if edge:
                summary += f"；边缘 {len(edge)} 项：{', '.join(edge)}"
            # The script leaves per-section rates uncomputed for a directory target and calls that a hole, not a
            # clean result: a whole-paper average in range can hide one section far outside it. Say it.
            if str(data.get("per_section_note") or "").startswith("NOT COMPUTED"):
                summary += "；逐节没算（只有全文平均）"
            # The draft read one way (markup stripped) and the baseline another (PDFs as printed): every percentile
            # compares two readings of a document, not two documents. 「越界 N 项」 alone reads the same either way.
            if data.get("pipeline_mismatch") is True:
                mine = "、".join(str(x) for x in data.get("target_pipeline") or []) or "?"
                theirs = "、".join(sorted(str(x) for x in data.get("baseline_pipeline_mix") or [])) or "?"
                summary += f"；稿件与对照读法不同（稿件 {mine}，对照 {theirs}），百分位比的是两种读法"
            summary += _peaks_summary(data)
        elif "flagged" in data and "changed" in data:
            summary = f"改动 {data['changed']} 句，标出 {data['flagged']} 句"
            compared = data.get("compared") or {}
            gone = compared.get("removed")
            if gone:
                summary += f"；删 {gone} 句（{compared.get('removed_flagged', 0)} 句带着东西）"
            # spec 2026-09-29-deletion-side-effects: said apart, so a flag the author has not met before is named
            if compared.get("took_antecedent"):
                summary += f"；删句后指代可能落空 {compared['took_antecedent']}"
            if compared.get("count_elsewhere"):
                summary += f"；比例与别处对不上 {compared['count_elsewhere']}"
            if compared.get("duplicates_elsewhere"):
                summary += f"；与别处一字不差 {compared['duplicates_elsewhere']}"
            if compared.get("repeats_elsewhere"):
                summary += f"；与别处几乎一样 {compared['repeats_elsewhere']}"
            if compared.get("multiple_without_count"):
                summary += f"；倍数旁没有命中数 {compared['multiple_without_count']}"
            # Twenty-five added sentences or more are judged as one block of new prose: it can be outside on its
            # shape with no sentence flagged, and 「标出 0 句」 alone would read as clean.
            # First, because the line for the agent is cut from the end.
            block = data.get("block") or {}
            if block.get("outside"):
                summary = f"新写的 {block.get('sentences')} 句整体出界（{'、'.join(block['outside'])}），{summary}"
            odd = sum(1 for s in block.get("sections") or [] if not s.get("outside")
                      and any(m.get("parts_beyond") for m in s["metrics"].values()))
            if odd:
                summary += f"；{odd} 节整体在范围内，但其中有一段节奏超出会场任何一段（只提示，不算出界）"
            if block.get("not_judged"):
                summary += f"；新写的一节没法整体判断，逐句判了（会场论文没有这么长的 {len(block['not_judged'])} 节）"
            if data.get("kept_flags"):
                summary += f"；{data['kept_flags']} 句是上次标出、这次保留的"
        elif "total" in data and "unit" in data and isinstance(data.get("chapters"), list):
            summary = f"{data['total']} 词（{len(data['chapters'])} 个文件）"
        elif "hard_finding_count" in data:
            summary = f"硬错 {data['hard_finding_count']}"
        elif check_id == "notes-lint" and data and all(isinstance(v, list) for v in data.values()):
            # {file: [issues]}: one entry per notes file. Without this the summary was the first line of the JSON,
            # a lone "{".
            errors = sum(1 for v in data.values() for i in v if isinstance(i, dict) and i.get("severity") == "error")
            warnings = sum(len(v) for v in data.values()) - errors
            summary = f"{len(data)} 份笔记，错 {errors}、提示 {warnings}"
        else:
            for key in ("issues", "findings", "problems", "errors"):
                if isinstance(data.get(key), list):
                    summary = f"{len(data[key])} 条"
                    break
    return ("ok" if code == 0 else "findings"), (summary or first[:160] or ("通过" if code == 0 else "有发现"))


def materialize(cfg, check, head, dest, prev=None, info=None):
    """Archive the draft and the check's inputs at head into dest. Returns ({role: path}, error or None). For a check
    that compares two versions, prev is its last run record and info receives the base it was compared with."""
    if check.get("project"):
        tar = _git(cfg["repo"], "archive", head, binary=True)
        if tar is None:
            return None, "git archive 失败"
        return _extract(tar, dest, {})
    inputs = expand_inputs(cfg, head, check_inputs(check, cfg))
    if check.get("tree"):
        # A check that follows \input needs every file the draft pulls in, not only the files the glob names.
        tar = _git(cfg["repo"], "archive", head, binary=True)
        if tar is None:
            return None, "git archive 失败"
        return _extract(tar, dest, inputs)
    missing = [f"{role}={p}" for role, p in inputs.items() if _git(cfg["repo"], "cat-file", "-e", f"{head}:{p}") is None]
    if missing:
        return None, "配置的输入在 HEAD 上不存在：" + "，".join(missing)
    paths = sorted(set(draft_files(cfg, head)) | set(inputs.values()) | set(optional_inputs(check, cfg, head).values()))
    if not paths:
        return None, "HEAD 上没有草稿文件"
    tar = _git(cfg["repo"], "archive", head, "--", *paths, binary=True)
    if tar is None:
        return None, "git archive 失败"
    got, err = _extract(tar, dest, inputs)
    if err or not check.get("base"):
        return got, err
    return _materialize_base(cfg, check, head, dest, got, prev, info if info is not None else {})


def _commit(cfg, ref):
    return (_git(cfg["repo"], "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}") or "").strip() or None


def _is_ancestor(cfg, a, b):
    return subprocess.run(["git", "-C", cfg["repo"], "merge-base", "--is-ancestor", a, b],
                          capture_output=True).returncode == 0


def resolve_base(cfg, check, head, prev, worktree=False):
    """(ref, why) for a check that compares the draft with an earlier version.

    The base is the last commit at which this check flagged nothing (the record's clean_head), so every commit since
    then is read, not only the latest: a round of several commits cannot hide a rewrite in an early one. A flagged
    sentence keeps the base where it was, so it stays in the report until it is fixed or the author accepts it by
    moving draft.base_ref forward. draft.base_ref is a floor: a clean head older than it is ignored. With neither, the
    commit before head. For the working tree (worktree=True) the clean head may be head itself: uncommitted edits are
    read against it."""
    pin = K.get(cfg, "draft.base_ref")
    pin_sha = _commit(cfg, pin) if pin else None
    clean = (prev or {}).get("clean_head")
    if clean and (worktree or clean != head) and _commit(cfg, clean) and _is_ancestor(cfg, clean, head) \
            and (not pin_sha or _is_ancestor(cfg, pin_sha, clean)):
        return clean, "clean"
    if pin:
        return pin, "pin"
    if worktree:
        return head, "head"
    return check["base"](cfg, head), "parent"


def _materialize_base(cfg, check, head, dest, inputs, prev=None, info=None, worktree=False):
    """The version before the edit, for a check that compares two: the draft files and the also-checked files at the
    base, under BASE_DIR. A base that does not resolve fails the check by name; comparing the draft with itself
    would report no change, which reads as a pass."""
    ref, why = resolve_base(cfg, check, head, prev, worktree)
    sha = _git(cfg["repo"], "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}")
    if not sha:
        return None, f"比对用的上一版 {ref} 在仓库里找不到（第一个提交之前没有上一版；或 draft.base_ref 写错）"
    sha = sha.strip()
    if info is not None:
        info.update({"ref": ref, "commit": sha, "why": why})
    paths = sorted(set(draft_files(cfg, sha)) | {p for p in also_checked(cfg)
                                                  if _git(cfg["repo"], "cat-file", "-e", f"{sha}:{p}") is not None})
    if not paths:
        return None, f"上一版 {ref} 里没有草稿文件"
    tar = _git(cfg["repo"], "archive", sha, "--", *paths, binary=True)
    if tar is None:
        return None, "上一版 git archive 失败"
    base_dir = Path(dest) / K.BASE_DIR
    base_dir.mkdir()
    _, err = _extract(tar, base_dir, {})
    return (None, err) if err else (inputs, None)


def _extract(tar, dest, inputs):
    """Unpack an archive for one check. A member the safe filter refuses (a symlink out of the repository, say a
    bibliography linked to a reference manager's export) fails this check with its name, never the whole summary."""
    try:
        tarfile.open(fileobj=io.BytesIO(tar)).extractall(dest, filter="data")
    except (tarfile.TarError, OSError) as e:
        return None, f"打包的稿件解不开（{type(e).__name__}：{str(e)[:120]}）；仓里若有指向仓外的链接，检查读不到它指的内容"
    return inputs, None


VIEW_DIR = ".awt-view"


def _write_view(ctx):
    """Write the draft's prose as Markdown chapters for the checks that read chapters/*.md (prose-view.py), into a
    directory of its own so that a draft already under chapters/ is not read twice. Returns an error or None."""
    if not ctx["drafts"]:
        return "没有可读的草稿文件，正文视图无从生成"
    view = str(Path(ctx["tmp"]) / VIEW_DIR)
    try:
        r = subprocess.run(K._py(ctx, "audit/prose-view.py") + ["--out", view] + ctx["drafts"], cwd=ctx["tmp"],
                           capture_output=True, text=True, timeout=TIMEOUT)
    except (OSError, subprocess.TimeoutExpired) as e:
        return f"正文视图生成失败：{type(e).__name__}"
    if r.returncode != 0:
        return "正文视图生成失败：" + ((r.stderr or r.stdout).strip().splitlines() or ["（无输出）"])[-1][:160]
    ctx["view"] = view
    return None


def run(check, cfg, ws, head, sentences, now=None, timeout=TIMEOUT, record=True):
    """Run one script check at head and record it. The record is written whatever happens, a failure included; with
    record=False (a precheck of the working tree) nothing is written, and a check that keeps state works on a copy."""
    now = now or time.time()
    snap = snapshot(check, cfg, sentences, head)
    rec = {"id": check["id"], "commit": head, "at": dt.datetime.fromtimestamp(now, dt.timezone.utc).isoformat(),
           "snapshot": snap}
    prev = load_run(ws, check["id"]) if check.get("base") else None
    base_info = {}
    with tempfile.TemporaryDirectory(prefix="loop-coverage-") as tmp:
        inputs, err = materialize(cfg, check, head, tmp, prev, base_info)
        if err:
            rec.update({"verdict": "failed", "summary": err, "exit": None})
            if check.get("base"):
                _record_base(rec, prev, base_info, head)
            if record:
                save_run(ws, rec)
            return rec
        ctx = {"cfg": cfg, "ws": str(ws), "tmp": tmp, "inputs": inputs, "head": head,
               "drafts": [p for p in draft_files(cfg, head) + (also_checked(cfg) if reads_also(check) else [])
                          if (Path(tmp) / p).is_file()],
               "also": [p for p in also_checked(cfg) if reads_also(check) and (Path(tmp) / p).is_file()],
               "precheck": not record}
        if check.get("view"):
            err = _write_view(ctx)
            if err:
                rec.update({"verdict": "failed", "summary": err, "exit": None})
                if record:
                    save_run(ws, rec)
                return rec
        argv = check["argv"](ctx)
        rec["argv"] = [a.replace(tmp, "<draft>") for a in argv]
        t0 = time.time()
        try:
            r = subprocess.run(argv, cwd=tmp, capture_output=True, text=True,
                               timeout=check.get("timeout") or timeout)
            if check.get("project"):
                # A project's own script makes no JSON promise: pass or not, with its last line as the reason.
                last = ((r.stdout or "") + (r.stderr or "")).strip().splitlines()[-1:] or ["（无输出）"]
                verdict, summary = ("ok", "通过") if r.returncode == 0 else ("failed", f"退出码 {r.returncode}：{last[0][:160]}")
            else:
                stdout, code = r.stdout, r.returncode
                if check["id"] == "sentence-changes":
                    stdout, code = _keep_flags(stdout, code, _open_flags(prev))
                    r.stdout = stdout
                verdict, summary = interpret(check["id"], code, stdout, r.stderr)
            rec.update({"exit": r.returncode, "verdict": verdict, "summary": summary})
            if r.stdout and r.stdout.lstrip().startswith("{"):
                try:
                    rec["result"] = json.loads(r.stdout)
                except ValueError:
                    pass
            if check.get("note") and verdict != "failed" and isinstance(rec.get("result"), dict):
                # What the check cannot know about the copy it ran on (a source the copy left out): added, never in
                # place of its own count.
                note = check["note"](ctx, rec["result"])
                if note:
                    rec["summary"] = f"{rec['summary']}（{note}）"
        except subprocess.TimeoutExpired:
            rec.update({"exit": None, "verdict": "failed", "summary": f"超时（{check.get('timeout') or timeout} 秒）"})
        except OSError as e:
            rec.update({"exit": None, "verdict": "failed", "summary": f"起不来：{e}"})
        rec["seconds"] = round(time.time() - t0, 2)
    if check.get("base") and rec.get("verdict") == "findings":
        _apply_acceptances(rec, cfg)
    if check.get("base"):
        _record_base(rec, prev, base_info, head)
    if record:
        save_run(ws, rec)
    return rec


def _apply_acceptances(rec, cfg):
    """A flagged sentence the author accepted (a row with a reason in the ledger, for this exact wording) no longer
    holds the run: when every flag is accepted the run is clean and the base moves on, as it does at the end of a
    turn. The summary says how many were accepted, so an acceptance is never mistaken for a sentence that passed."""
    result = rec.get("result") or {}
    issues = (result.get("issues") or []) + _sections_outside(result)
    if not issues:
        return
    acc = accepted(cfg)
    keys = [sentence_key(flag_text(i)) for i in issues]
    ok = [k for k, i in zip(keys, issues) if k in acc and not_forbidden(i)]
    if not ok:
        return
    rec["accepted"] = ok
    # Who released each sentence (spec 2026-10-05-who-accepted-a-sentence): on one manuscript every acceptance of a
    # clean run had been written by the model that wrote the sentence, and the run read like one the author had read.
    seen = {}
    mine = [k for k in ok if read_by_author(cfg, acc[k][1], seen)]
    rec["accepted_by_author"] = mine
    rec["summary"] = (rec.get("summary") or "") + f"，已接受 {len(ok)} 句（作者读过 {len(mine)} 句）"
    if len(ok) == len(keys):
        rec["verdict"] = "ok"


def not_forbidden(issue):
    """A construction the author ruled out (draft.forbid) is changed, not excused: a ledger row does not clear it."""
    return "forbidden" not in (issue.get("flags") or [])


def _sections_outside(data):
    """A new section whose shape is outside the venue's, as something to fix or accept: no sentence of it need be
    flagged, and a run with every flagged sentence accepted used to read as accepted whole. Keyed by the section's
    text, so an edit anywhere in it asks again."""
    return [{"where": s.get("where"), "flags": [f"整节出界：{'、'.join(s['outside'])}"], "added": {}, "new": s["text"]}
            for s in (data.get("block") or {}).get("sections") or [] if s.get("outside")]


# The punctuation flags a sentence loses when the additions around it grow into a section. Its length is read again: a
# section written over two commits is held to the same length as one written at once.
RELAXED = {"colon": "colons", "semicolon": "semicolons", "dash": "dashes", "parenthesis": "parentheses"}


def _open_flags(prev):
    """{key: flags} of the sentences flagged at the last commit; the ledger is applied after them. A failed run in between hands
    them on (_record_base). A punctuation mark is in the sentence whatever the venue or the settings, so a change of
    either clears none. The working tree's flags are not kept: a half-written section is read after every write, and
    the whole would answer for its halves."""
    prev = prev or {}
    found = prev.get("open_flags") or {}
    if prev.get("verdict") != "failed":
        found = {sentence_key(flag_text(i)): i.get("flags") or [] for i in (prev.get("result") or {}).get("issues") or []}
    kept = {k: [f for f in v if f in RELAXED] for k, v in found.items()}
    return {k: v for k, v in kept.items() if v}


def _keep_flags(stdout, code, open_flags):
    """(stdout, exit code) with the flags of earlier runs put back on sentences that now stand in a new section. Prose
    written after a flagged sentence turned it into part of a section, the section is held to looser limits, and the
    flag went without anyone fixing or accepting it."""
    if code not in (0, 1) or not open_flags:
        return stdout, code
    try:
        data = json.loads(stdout)
    except ValueError:
        return stdout, code
    n = 0
    for s in data.get("sentences") or []:
        gone = [f for f in open_flags.get(sentence_key(flag_text(s)), [])
                if f not in s["flags"] and (s.get("features_new") or {}).get(RELAXED[f])]
        if not s.get("new_section") or not gone:
            continue
        n += 1
        if not s["flags"]:
            data["flagged"] += 1
            data["issues"].append({"where": s["where"], "flags": gone, "added": s["added"], "new": s["new"]})
        else:
            for i in data["issues"]:
                if i["new"] == s["new"]:
                    i["flags"] = i["flags"] + gone
        s["flags"] = s["flags"] + gone
    if not n:
        return stdout, code
    data["kept_flags"] = n
    return json.dumps(data, ensure_ascii=False), 1


AUTHOR_READ = re.compile(r"(?:作者读过|author-read)\s*[:：]\s*uuid\s+([0-9a-f][0-9a-f-]{7,})")


def read_by_author(cfg, who, seen=None):
    """An acceptance counts as the author's only when its "who decided" cell carries 作者读过：uuid <id> and that message
    is on record in this workspace's transcripts. Anything else, including a general approval given before the wording
    existed, counts as the model's: free text cannot tell the two apart. `seen` keeps one lookup per uuid in a run (a
    uuid not on record is not cached on disk, and the transcripts can run to hundreds of megabytes)."""
    m = AUTHOR_READ.search(who or "")
    if not (m and cfg.get("transcripts")):
        return False
    seen = {} if seen is None else seen
    if m.group(1) not in seen:
        seen[m.group(1)] = bool(TG._approval_in_transcripts(cfg, m.group(1)))
    return seen[m.group(1)]


BASE_WHY = {"clean": "上次无标出", "pin": "base_ref", "parent": "上一提交", "head": "当前提交"}


def _record_base(rec, prev, info, head):
    """Which version the draft was read against, and the base the next run starts from: head when nothing was flagged,
    else wherever the last clean run left it."""
    if info:
        rec["base"] = info
        if rec.get("verdict") in ("ok", "findings") and rec.get("summary"):
            rec["summary"] += f"（对照 {info['commit'][:7]}，{BASE_WHY.get(info['why'], info['why'])}）"
    if rec.get("verdict") == "ok":
        rec["clean_head"] = head
    elif (prev or {}).get("clean_head"):
        rec["clean_head"] = prev["clean_head"]
    if rec.get("verdict") == "failed" and _open_flags(prev):   # this record replaces the one that had them
        rec["open_flags"] = _open_flags(prev)


# ---------------------------------------------------------------- status

def row(check, cfg, ws, head, sentences, index_head=None):
    base = {"id": check["id"], "name": check["name"], "kind": check["kind"]}
    fmt = draft_format(cfg)
    if fmt not in check["formats"]:
        instead = check["instead"].get(fmt)
        return {**base, "status": NOT_APPLICABLE, "instead": instead,
                "detail": (f"只读 {'/'.join(check['formats'])}；这里由 {instead} 覆盖" if instead
                           else f"只读 {'/'.join(check['formats'])}，这种稿件没有别的检查替它")}
    rec = load_run(ws, check["id"])
    reason = waivers(ws).get(check["id"])
    if reason:
        if rec is not None and rec.get("verdict") == "failed":
            # A waiver records a decision not to run a check; it does not turn a run that failed into a decision.
            return {**base, "status": FAILED, "detail": f"已豁免，但上次运行失败：{rec.get('summary') or ''}",
                    "due": False}
        return {**base, "status": WAIVED, "detail": str(reason)}
    missing = [n for n in check["needs"] if K.get(cfg, n) is None]
    if missing and check.get("optin"):
        # A check a workspace turns on by writing its config (09-29: the method ledger's check, merged into the
        # resident loop, hung 「缺前提」 on a manuscript that never asked for it, as a rerun on the notch). Not turned
        # on is neither out of date nor a gap in the toolkit: it is said in the table, and nowhere asks for a run.
        return {**base, "status": NOT_APPLICABLE, "optin": True,
                "detail": "没开启：配置里写 " + "、".join(missing) + " 才查"}
    if missing:
        return {**base, "status": MISSING, "detail": "配置里缺 " + "、".join(missing)}
    problems = TG.problems_for(check["id"], cfg)
    if problems:
        return {**base, "status": MISSING, "detail": "；".join(problems)}
    if not head:
        return {**base, "status": FAILED, "detail": f"ref {cfg.get('ref')} 解析不了，说不出查过哪一版", "due": False}
    if sentences is None:
        return {**base, "status": NEVER, "detail": "索引还没建，说不出查过什么"}
    if rec is None:
        if check.get("project"):
            detail = "由 loop update 自动跑" if check.get("auto") else f"项目检查，不自动跑：loop coverage <工作区> --run --only {check['id']}"
        elif check["kind"] == "script":
            detail = "由 loop update 自动跑"
        else:
            detail = f"按 {K.script_path(check['scripts'][0]).parent.parent / 'SKILL.md'} 开读者组"
        return {**base, "status": NEVER, "detail": detail}
    new = snapshot(check, cfg, sentences, head)
    reasons, n = diff(rec.get("snapshot") or {}, new)
    if index_head and index_head != head:
        # The sentences compared above are the index's, and the index is older than HEAD: nothing can be called
        # current until it catches up.
        reasons.insert(0, f"索引建于 {index_head[:7]}，落后于 HEAD {head[:7]}（先跑 loop update）")
    last = {"last_commit": (rec.get("commit") or "")[:7], "last_at": rec.get("at"), "result": rec.get("summary"),
            "verdict": rec.get("verdict"), "edge": list((rec.get("result") or {}).get("edge") or [])
            if isinstance(rec.get("result"), dict) else []}
    if rec.get("verdict") == "failed":
        return {**base, **last, "status": FAILED, "changed": n, "detail": rec.get("summary") or "失败",
                "due": bool(reasons)}
    if reasons and not (index_head and index_head != head):
        acc = load_accept(ws, check["id"])
        if acc and acc.get("run_at") == rec.get("at") and acc.get("digest") == digest(new):
            who = "作者" if acc.get("by") == "author" else "Claude"
            return {**base, **last, "status": ACCEPTED, "changed": n,
                    "accepted": {k: acc.get(k) for k in ("by", "uuid", "at", "reason")},
                    "detail": f"{who}接受这次过期（{'；'.join(reasons)}）：{acc.get('reason')}"}
    if reasons:
        return {**base, **last, "status": STALE, "changed": n, "detail": "；".join(reasons)}
    return {**base, **last, "status": OK, "changed": 0, "detail": rec.get("summary") or ""}


# ---------------------------------------------------------------- accepting a stale check

def accepts_dir(ws):
    return Path(ws) / "cache" / "coverage" / "accepted"


def load_accept(ws, cid):
    try:
        d = json.loads((accepts_dir(ws) / f"{cid}.json").read_text(encoding="utf-8"))
        return d if isinstance(d, dict) else None
    except (OSError, ValueError):
        return None


def digest(snap):
    """A snapshot's fingerprint: an acceptance names the exact draft it was said about."""
    return hashlib.sha256(json.dumps(snap, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()


def accept(cfg, ws, cid, reason, by="claude", uuid=None, now=None):
    """Record that the check `cid` is out of date for the current draft and that this is accepted, with the reason.
    Refused when the check is not 过期 now, when the index is behind HEAD, without a reason, or when it claims to be
    the author's without the author's message uuid. Not written under human/: Claude may accept too, and says so."""
    reason = (reason or "").strip()
    if not reason:
        raise ValueError("要写理由：为什么这次改动不用重跑")
    if by not in ("claude", "author"):
        raise ValueError("by 只认 claude 或 author")
    if by == "author" and not (uuid or "").strip():
        raise ValueError("写成作者接受，要带作者那句话的 uuid")
    # The same test the register applies to a decision: the author's message must be on record in this workspace's
    # transcripts, or anyone could write 作者 with an invented uuid.
    if by == "author" and not (cfg.get("transcripts") and TG._approval_in_transcripts(cfg, uuid.strip())):
        raise ValueError(f"作者那句话在这个工作区登记的会话记录里查不到（uuid {uuid.strip()[:8]}）")
    check = next((c for c in K.all_checks(cfg) if c["id"] == cid), None)
    if check is None:
        raise ValueError(f"没有这个检查：{cid}")
    sentences, index_head = current_sentences(ws)
    head = _git(cfg["repo"], "rev-parse", "--verify", f"{cfg['ref']}^{{commit}}")
    if not head or sentences is None:
        raise ValueError("索引或 HEAD 读不出，说不出接受的是哪一版")
    if index_head and head != index_head:
        raise ValueError(f"索引建于 {index_head[:7]}，落后于 HEAD {head[:7]}：先跑 loop update 再接受")
    r = row(check, cfg, ws, head, sentences, index_head)
    if r["status"] != STALE:
        raise ValueError(f"{check['name']} 现在是「{r['status']}」，不是过期，没有要接受的")
    rec = load_run(ws, cid) or {}
    acc = {"id": cid, "run_at": rec.get("at"), "digest": digest(snapshot(check, cfg, sentences, head)),
           "head": head, "changed": r.get("changed"), "why_stale": r.get("detail"), "reason": reason,
           "by": by, "uuid": (uuid or None),
           "at": dt.datetime.fromtimestamp(now or time.time(), dt.timezone.utc).isoformat()}
    d = accepts_dir(ws)
    d.mkdir(parents=True, exist_ok=True)
    tmp = d / f".{cid}.{os.getpid()}.tmp"
    tmp.write_text(json.dumps(acc, ensure_ascii=False, sort_keys=True), encoding="utf-8")
    tmp.replace(d / f"{cid}.json")
    return acc


def due(r):
    """A script check the loop should run now."""
    return r["kind"] == "script" and (r["status"] in (NEVER, STALE) or (r["status"] == FAILED and r.get("due")))


def _readers_scope(cfg, sentences):
    """Which sections the reader panel reads, and how much of the draft that is. Said on every turn: the panel reads
    the abstract and introduction by default, and nothing else about the writing measured the body section by
    section, so the body could go unread without anyone noticing."""
    # K.by_id raises when a check is not catalogued (tests run with a catalogue of their own); no panel, no line.
    check = next((c for c in K.CHECKS if c["id"] == "readers"), None)
    if check is None:
        return None
    prefixes = K.get(cfg, check["scope"]["config"]) or check["scope"]["default"]
    if sentences is None:
        return {"sections": list(prefixes), "sentences": None, "of": None}
    inside = sum(1 for s in sentences if in_sections(s.get("section"), prefixes))
    return {"sections": list(prefixes), "sentences": inside, "of": len(sentences)}


SCAN_MIN_WORDS = 20  # an unmatched heading with fewer words (a stub, a heading-only line) is shown, not failed


_INPUTS = re.compile(r"\\(?:input|include|subfile)\s*\{([^{}]+)\}|\\input\s+([^\s{}\\]+)"
                     r"|\\(?:sub)?import\*?\{([^{}]*)\}\{([^{}]+)\}")
INPUT_DEPTH = 6


def _input_targets(tex, here, files):
    """Files a LaTeX text pulls in, resolved the way a compile run from the main file's directory would find them:
    \\input{x}, \\input x, \\include, \\subfile, \\import{dir}{x}; ./ and .. normalised; .tex added only
    when the name has no extension. A name not found from the main file's directory is tried from the including
    file's own directory (subfiles, subimport). Only paths present in the tree are returned."""
    import posixpath
    from . import text as T
    out = []
    for a, b, d, f in _INPUTS.findall(T._TEX_COMMENT.sub("", tex)):
        name = (a or b or (posixpath.join(d, f) if f else "")).strip()
        if not name:
            continue
        if not posixpath.splitext(name)[1]:
            name += ".tex"
        for base in here:
            cand = posixpath.normpath(posixpath.join(base, name) if base else name)
            if cand in files:
                out.append(cand)
                break
    return out


def scan_coverage(cfg, head):
    """How much of the draft at head the section rules keep (text.section_coverage over the draft's files joined), or
    None when there is no head or no draft to read. A heading renamed after the config was written leaves the index in
    silence; this is where that silence becomes a row. Also said: files the draft pulls in (at any depth) that no list
    in the config accounts for, and config values of the wrong shape."""
    if not head:
        return None
    paths = draft_files(cfg, head)
    if not paths:
        return None
    import posixpath
    from . import gitio
    from . import text as T
    errors = []
    ignore = cfg["draft"].get("ignore_headings") or []
    if not isinstance(ignore, list) or not all(isinstance(x, str) for x in ignore):
        errors.append("draft.ignore_headings 要写成正则的列表")
        ignore = []
    good = []
    for x in ignore:
        try:
            rx = re.compile(x)
        except re.error as e:
            errors.append(f"draft.ignore_headings 里的正则编不过：{x}（{e}）")
            continue
        if rx.search(""):
            errors.append(f"draft.ignore_headings 里的「{x}」连空标题都匹配，会把所有标题都不扫")
            continue
        good.append(x)
    inputs = cfg.get("inputs") if cfg.get("inputs") is not None else {}
    if not isinstance(inputs, dict):
        errors.append("inputs 要写成对象（键值表）")
        inputs = {}
    specs = []
    for k in ("also_checked", "also_scanned"):
        v = inputs.get(k) or []
        if isinstance(v, list) and all(isinstance(s, str) for s in v):
            specs += v
        else:
            errors.append(f"inputs.{k} 要写成路径的列表")
    with gitio.batch(cfg["repo"]):
        texts = {p: gitio.show(cfg["repo"], head, p) or "" for p in paths}
        joined = "\n\n".join(texts[p] for p in paths)
        fmt = draft_format(cfg)
        cov = T.section_coverage(joined, cfg["draft"]["sections"], fmt, ignore=good)
        unlisted = []
        if fmt == "latex":
            files = set(gitio.ls_tree(cfg["repo"], head, "."))
            accounted = set(paths) | {n for _, ns in T.resolve_listed(specs, files) for n in ns}
            root = posixpath.dirname(paths[0])
            queue, seen = [(p, texts[p], 0) for p in paths], set(paths)
            while queue:
                path, tex, depth = queue.pop(0)
                for target in _input_targets(tex, [root, posixpath.dirname(path)], files):
                    if target in seen:
                        continue
                    seen.add(target)
                    if target not in accounted:
                        unlisted.append(target)
                    if depth < INPUT_DEPTH and target.endswith(T.TEXT_SUFFIXES):
                        queue.append((target, gitio.show(cfg["repo"], head, target) or "", depth + 1))
    cov.update(head=head, min_words=SCAN_MIN_WORDS, errors=errors, unlisted=unlisted)
    return cov


def scan_row(cov):
    """The coverage as a row: failed while a heading carrying prose is neither matched nor ignored, while the rules keep
    nothing of a draft that has prose, while the draft pulls in a file no list accounts for, or while the config is
    of the wrong shape."""
    big = [m for m in cov["missing"] if m["words"] >= cov["min_words"]]
    small = [m for m in cov["missing"] if m["words"] < cov["min_words"]]
    whole = cov["kept"] + cov["dropped"] + cov["ignored"]
    share = f"{cov['kept'] / whole:.0%}" if whole else "—"
    named = lambda ms: "、".join(f"「{m['heading']}」{m['words']} 词" for m in ms[:5]) + ("…" if len(ms) > 5 else "")
    base = {"id": "_scan", "name": "扫描覆盖", "kind": "internal", "last_commit": (cov.get("head") or "")[:7]}
    parts = [f"扫描范围内 {cov['kept']} 词，占各标题下正文的 {share}"]
    if cov["ignored"]:
        parts.append(f"按配置不扫 {cov['ignored']} 词")
    if cov.get("before_first"):
        parts.append(f"第一个标题之前 {cov['before_first']} 词（题名、作者、关键词之类，不算失败）")
    bad = list(cov.get("errors") or [])
    if big:
        bad.insert(0, f"{len(big)} 个标题不在扫描范围：{named(big)}（在 draft.sections 加规则，或写进 draft.ignore_headings）")
    if cov["kept"] == 0 and max(cov.get("before_first") or 0, cov["dropped"]) >= cov["min_words"]:
        bad.insert(0, "节规则在这份稿子里一个词也没保留（标题格式或 draft.format 和稿子对不上？）")
    if cov.get("unlisted"):
        bad.append("稿子引入了、但不在任何扫描列表里的文件：" + "、".join(cov["unlisted"][:5])
                   + ("…" if len(cov["unlisted"]) > 5 else "") + "（正文进 draft.glob；图、表、宏定义进 inputs.also_scanned）")
    if bad:
        return {**base, "status": FAILED, "due": False, "detail": "；".join(bad + parts)}
    if small:
        parts.append(f"很短、没算失败的标题：{named(small)}")
    return {**base, "status": OK, "detail": "；".join(parts)}


def compute(cfg, ws, do_run=False, now=None, only=None, force=False):
    """Rows for every check, running the due script checks first when do_run. Writes cache/coverage/summary.json."""
    sentences, index_head = current_sentences(ws)
    head = _git(cfg["repo"], "rev-parse", "--verify", f"{cfg['ref']}^{{commit}}")
    ran, skipped = [], []
    checks = K.all_checks(cfg)
    if do_run and sentences is not None and head:
        for check in checks:
            if only and check["id"] not in only:
                continue
            if not check.get("auto", True) and not (only and check["id"] in only):
                continue  # a slow project check runs only when named
            r = row(check, cfg, ws, head, sentences, index_head)
            rerunnable = r["status"] in (OK, FAILED, STALE, NEVER, ACCEPTED)
            if check["kind"] == "script" and (due(r) or (force and rerunnable)):
                run(check, cfg, ws, head, sentences, now=now)
                ran.append(check["id"])
            elif only and check["kind"] == "script" and rerunnable:
                # Named, and kept because nothing it reads has changed (10-09: an hour-old timeout on the same commit
                # was read as a new one). Kept as before; the caller says whose result stands and how to rerun.
                skipped.append({"id": check["id"], "status": r["status"], "at": r.get("last_at"),
                                "commit": r.get("last_commit"), "result": r.get("result")})
    rows = [row(c, cfg, ws, head, sentences, index_head) for c in checks]
    scan = scan_coverage(cfg, head)
    if scan is not None:
        rows.append(scan_row(scan))
    counts = {}
    for r in rows:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    summary = {"schema": SCHEMA, "workspace": cfg["name"], "ref": cfg.get("ref"), "head": head,
               "index_head": index_head, "index_behind": bool(head and index_head and head != index_head),
               "computed_at": dt.datetime.fromtimestamp(now or time.time(), dt.timezone.utc).isoformat(),
               "format": draft_format(cfg), "rows": rows, "counts": counts, "ran": ran, "skipped": skipped,
               "fingerprint": fingerprint(cfg, ws),
               "config_waivers_ignored": sorted((cfg.get("waive") or {}).keys()),
               "target": TG.describe(cfg),
               "experiments": TG.experiments(cfg),
               "risks": TG.risks(cfg),
               "readers_scope": _readers_scope(cfg, sentences),
               "scan_coverage": scan,
               "unwired": [{"script": k, "reason": v} for k, v in sorted(K.UNWIRED.items())]}
    d = Path(ws) / "cache" / "coverage"
    d.mkdir(parents=True, exist_ok=True)
    tmp = d / f".summary.{os.getpid()}.tmp"
    tmp.write_text(json.dumps(summary, ensure_ascii=False, indent=1), encoding="utf-8")
    tmp.replace(d / "summary.json")
    refresh_outlet(ws, cfg)
    return summary


def skipped_lines(summary):
    """One line per check named with --only that --run kept instead of rerunning: the run whose result stands, by
    time and commit, and how to rerun it."""
    out = []
    for s in summary.get("skipped") or []:
        at = str(s.get("at") or "")
        when = at[:16].replace("T", " ") + " UTC" if at else "时间不明"
        result = str(s.get("result") or "")
        result = result if len(result) <= 60 else result[:59] + "…"
        out.append(f"{s['id']} 没有重跑：沿用 {when}（提交 {s.get('commit') or '?'}）那次的结果「{s.get('status')}"
                   + (f"：{result}" if result else "") + "」；要重跑加 --force")
    return out


def live_line(ws, cfg):
    """The per-turn line as it reads now: the paper's state (state.py), then the summary on disk, judged against the
    current fingerprint and HEAD. The hook and the note left for wishing-willow (outlet.py) both go through here, so
    the two read the same; the path is resolved, so a summary computed from `/var/…` and a hook that knows the
    workspace as `/private/var/…` agree. The paper's state leads and is never cut: checks that have all looked at the
    draft say nothing about whether its claims stand, and a line of coverage alone read as "nothing is wrong"."""
    ws = Path(ws).resolve()
    _LAST_STATE.pop(str(ws), None)  # a call that fails before the state is computed leaves none, not the last one
    cov = reminder_line(load_summary(ws, cfg), ws)
    try:
        from . import state as S
        st = S.compute(cfg, ws)
        _LAST_STATE[str(ws)] = st
        paper = S.line(st)
    except Exception as e:  # noqa: BLE001 -- a state that cannot be computed is said, never taken for "all fine"
        _LAST_STATE.pop(str(ws), None)
        paper = f"论文状态：算不出（{type(e).__name__}），不能当作没问题"
    try:
        from . import stale as SL
        gone = SL.lines(cfg, ws)
    except Exception as e:  # noqa: BLE001 -- a check that cannot run is said, not taken for "nothing stale"
        gone = [f"过期检查跑不了（{type(e).__name__}）"]
    # Spec 2026-11-29 P4: what went stale leads the line, so wishing-willow says it to every session of the manuscript.
    lead = ("过期：" + "；".join(gone) + "。") if gone else ""
    return lead + paper + ("。" + cov if cov else "")


# The state the last live_line of this process computed, per workspace: the hook says a change of state once
# (state.change_since_told) without computing it a second time on the prompt it is blocking.
_LAST_STATE = {}


def last_state(ws):
    return _LAST_STATE.get(str(Path(ws).resolve()))


def refresh_outlet(ws, cfg):
    """Keep the note left for wishing-willow saying the line as it now reads. Never fails the caller; a failure is
    recorded, and the hook corrects the line on the next prompt."""
    try:
        from . import outlet as O
        O.refresh(ws, live_line(ws, cfg))
    except Exception as e:  # noqa: BLE001
        from . import health as HL
        HL.record_event(ws, "hook_error", f"许愿柳的留言没刷新（{type(e).__name__}：{e}），下一条消息时会更正")


STATUSES = (OK, STALE, NEVER, MISSING, NOT_APPLICABLE, WAIVED, FAILED, ACCEPTED)


def _stat_sig(path):
    if str(path).startswith("git:"):
        return _git_head(str(path)[4:])
    p = Path(path)
    if p.is_file():
        st = p.stat()
        return [st.st_size, st.st_mtime_ns]
    if p.is_dir():
        return _sha("\n".join(f"{q.relative_to(p)}\0{q.stat().st_size}\0{q.stat().st_mtime_ns}"
                               for q in sorted(p.rglob("*")) if q.is_file()))
    return None


def fingerprint(cfg, ws):
    """A cheap digest of everything besides HEAD that a summary's rows depend on: the checks and their scripts,
    each check's configuration, the files read in place (by size and time, not content: this runs every turn),
    and the author's waivers. A summary whose fingerprint no longer matches is not current."""
    rows = [[c["id"], script_hash(c), config_hash(c, cfg), [_stat_sig(p) for p in c["outside"](cfg)]]
            for c in K.all_checks(cfg)]
    rows.append(["_waivers", sorted(waivers(ws).items())])
    d = cfg.get("draft") or {}
    inp = cfg.get("inputs") if isinstance(cfg.get("inputs"), dict) else {}
    rows.append(["_scan", d.get("glob"), d.get("format"), d.get("sections"), d.get("ignore_headings"),
                 inp.get("also_checked"), inp.get("also_scanned")])
    if cfg.get("risks"):
        reg = Path(cfg["risks"]).expanduser()
        try:
            ledgers = TG.scale_ledgers(reg.read_text(encoding="utf-8"), reg.parent)
        except OSError:
            ledgers = []
        # A venue ledger a 规模 line names moves its median when a paper is added, with the register untouched. (A
        # register without one keeps its old row, so installing this does not mark every summary stale.)
        rows.append(["_risks", _stat_sig(reg)] + ([[[str(q), _stat_sig(q)] for q in ledgers]] if ledgers else []))
    return _sha(json.dumps(rows, ensure_ascii=False, default=str))


def load_summary(ws, cfg=None):
    """The summary on disk, or None when there is none or it cannot be trusted: another schema, another workspace,
    rows of the wrong shape or an unknown status. With cfg, a summary computed for an older HEAD is marked
    (`stale_head`), and every surface then treats coverage as not current."""
    try:
        s = json.loads((Path(ws) / "cache" / "coverage" / "summary.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    ok = (isinstance(s, dict) and s.get("schema") == SCHEMA and isinstance(s.get("rows"), list) and s["rows"]
          and all(isinstance(r, dict) and r.get("status") in STATUSES and r.get("name") for r in s["rows"]))
    if not ok or (cfg and s.get("workspace") != cfg.get("name", s.get("workspace"))):
        return None
    if cfg and cfg.get("draft"):
        # A full config: every check must have its row, and nothing a row depends on may have moved.
        if {c["id"] for c in K.all_checks(cfg)} - {r.get("id") for r in s["rows"]}:
            return None
        try:
            if fingerprint(cfg, ws) != s.get("fingerprint"):
                s["stale_inputs"] = True
        except Exception:  # noqa: BLE001 -- an unreadable input is itself a reason not to trust the summary
            s["stale_inputs"] = True
    if cfg and cfg.get("repo") and cfg.get("ref"):
        now = _git(cfg["repo"], "rev-parse", "--verify", f"{cfg['ref']}^{{commit}}")
        if now != s.get("head"):
            s["stale_head"] = now or "?"
    return s


# ---------------------------------------------------------------- the three places it is shown

def attention(summary):
    """The rows this manuscript's work can act on: not current, never run, missing a prerequisite, failed. A summary
    computed for an older HEAD, or from an index behind HEAD, is itself a row: nothing in it is current."""
    out = []
    if summary.get("stale_head"):
        out.append({"id": "_summary", "name": "覆盖摘要", "status": STALE,
                    "detail": f"算于 {(summary.get('head') or '?')[:7]}，HEAD 已到 {summary['stale_head'][:7]}"})
    elif summary.get("stale_inputs"):
        out.append({"id": "_summary", "name": "覆盖摘要", "status": STALE,
                    "detail": "检查脚本、配置、外部文件或豁免在摘要之后变了"})
    # Failures first: when the line is cut, what drops off is the least severe.
    order = {FAILED: 0, STALE: 1, NEVER: 2, MISSING: 3}
    return out + sorted((r for r in summary["rows"] if r["status"] in ATTENTION), key=lambda r: order[r["status"]])


def gaps(summary):
    """Checks the toolkit has that cannot read this kind of draft, with nothing covering for them. A gap in the
    toolkit, not a task for this turn: listed in the table, counted on the notch and in the to-do cell, kept out of
    the per-turn line so the line does not become wallpaper the agent learns to skip."""
    return [r for r in summary["rows"] if r["status"] == NOT_APPLICABLE and not r.get("instead") and not r.get("optin")]


def waived(summary):
    return [r for r in summary["rows"] if r["status"] == WAIVED]


def findings(summary):
    """Checks that looked at the current draft and found something. Looking is not the same as acting on it."""
    return [r for r in summary["rows"] if r["status"] == OK and r.get("verdict") == "findings"]


def edges(summary):
    """Current checks with a metric at the edge of the baseline (inside its range, outside the 5th-95th percentile
    band). Not a finding and not a failure: named apart, so "越界 0" is not read as "nowhere near the edge"."""
    return [r for r in summary["rows"] if r["status"] == OK and r.get("edge")]


def pending(summary):
    """Open gates and strategic risks, as rows (status 未决): what the author has not decided yet. A register that
    cannot be read, or holds no item, is itself a row, so an unreadable register never reads as "no risks"."""
    r = (summary or {}).get("risks") or {}
    out = [{"id": "_risks", "name": "风险台账", "status": PENDING, "detail": p} for p in r.get("problems") or []]
    return out + [{"id": i["id"], "name": f"{i['kind']} {i['id']} {i['title']}", "status": PENDING,
                   "detail": i.get("detail") or "", "gate": i.get("gate") or ""} for i in r.get("open") or []]


def below(summary):
    """Evidence smaller than its comparators (their median, when the register names several). A fact, not a
    decision: shown until the numbers change, whatever was decided about it."""
    return ((summary or {}).get("risks") or {}).get("below") or []


def _versus(b):
    """「我们 3：第 42 百分位 / 中位数 4（n=6）」with two or more comparators, 「我们 12 < 同类 40」with one: a single
    paper has no percentile, and the least of several is one paper standing in for the venue."""
    if b.get("comparators", 1) > 1 and b.get("median") is not None:
        return f"我们 {b['ours']}：第 {b['pct']} 百分位 / 中位数 {b['median']}（n={b['comparators']}）"
    if b.get("comparators", 1) > 1:  # a summary written before medians: say what it holds
        return f"我们 {b['ours']} < 同类最少 {b['least']}"
    return f"我们 {b['ours']} < 同类 {b['least']}"


def _ledger_note(b):
    """Where a ledger-based comparison came from, for the terminal view."""
    if not b.get("ledger"):
        return ""
    return f"（台账 {b['ledger']} 列 {b['column']}" + (f"，跳过 {b['skipped']} 格无数" if b.get("skipped") else "") + "）"


def _short(text, limit=28):
    """The first clause of a detail, never cut inside a word or a config key."""
    first = re.split(r"[；;：:]", text or "", maxsplit=1)[0].strip()
    return first if len(first) <= limit else first[: limit].rsplit(" ", 1)[0].rstrip("、，,") + "…"


def _name(r):
    d = r.get("detail") or ""
    if r["status"] == MISSING and d.startswith("配置里缺 "):
        return f"{r['name']}（{d[len('配置里缺 '):]}）"
    return r["name"] + (f"（{_short(d)}）" if r["status"] in (STALE, MISSING, FAILED) and d else "")


def _per_section_bits(summary):
    """「<检查>逐节没算」, or 「<检查>：<what was flagged>」, from each row's result as interpret wrote it."""
    out = []
    for r in summary.get("rows") or []:
        res = r.get("result") or ""
        i = res.find("逐节")
        if i == -1:
            continue
        seg = res[i:]
        if seg.startswith("逐节没算"):
            out.append(f"{r.get('name', r.get('id'))}逐节没算")
            continue
        flagged = seg.split("：", 1)[1] if "：" in seg else ""
        if flagged:
            out.append(f"{r.get('name', r.get('id'))}：{flagged}")
    return out


def reminder_line(summary, ws):
    """One line for the agent's context, or None when there is nothing to say."""
    if summary is None:
        return f"覆盖：还没有算过（loop coverage {ws} --run）。"
    rows = attention(summary)
    t, e = summary.get("target") or {}, summary.get("experiments") or {}
    bits = []
    # Undecided gates and risks first: they decide whether the rest of the work is worth doing, and the line is cut
    # from the end.
    open_ = pending(summary)
    if open_:
        bits.append(f"{PENDING} {len(open_)}：" + "、".join(
            f"{_short(r['name'], 24)}（{_short(r['detail'], 24)}）" if r["detail"] else _short(r["name"], 24)
            for r in open_))
    small = below(summary)
    if small:
        bits.append("规模 " + "、".join(f"{b['kind']} {b['id']}：{_versus(b)}"
                                        + (f"（{b['unit']}）" if b.get("unit") else "") for b in small))
    for status in (FAILED, STALE, NEVER, MISSING):
        xs = [_name(r) for r in rows if r["status"] == status]
        if xs:
            bits.append(f"{status} " + "、".join(xs))
    # Per-section results, whatever the verdict: the list below keeps only a result's first clause, and a check whose
    # whole-paper average passed is not on it at all, so what the style and structure audits say section by section
    # (or that they could not say it) would otherwise never reach the agent.
    per = _per_section_bits(summary)
    if per:
        bits.append("逐节 " + "；".join(per))
    rs = summary.get("readers_scope")
    if isinstance(rs, dict) and rs.get("sections"):
        share = f"（全文 {rs['of']} 句里的 {rs['sentences']} 句）" if rs.get("of") else ""
        bits.append(f"读者组只读 {'、'.join(rs['sections'])}{share}")
    # A check that reads what changed since the last round names what this round did; standing findings of the
    # whole-document audits would otherwise push it out of the first three.
    compares = {c["id"] for c in K.CHECKS if c.get("base")}
    found = sorted(findings(summary), key=lambda r: r["id"] not in compares)
    if found:
        bits.append("有发现 " + "、".join(f"{r['name']}（{_short(r.get('result'))}）" for r in found[:3])
                    + (f" 等 {len(found)} 项" if len(found) > 3 else ""))
    near = edges(summary)   # 「有发现」 shows only a result's first clause, so the edges are named here
    if near:
        bits.append("边缘 " + "、".join(f"{r['name']}（{', '.join(r['edge'][:4])}）" for r in near[:3]))
    wv = waived(summary)
    if wv:
        bits.append("已豁免 " + "、".join(f"{r['name']}（{_short(r.get('detail'), 16)}）" for r in wv))
    if summary.get("config_waivers_ignored"):
        bits.append("config.json 里的豁免不生效（豁免只认 human/waivers.json）："
                    + "、".join(summary["config_waivers_ignored"]))
    if t.get("problems"):
        bits.append("目标档案：" + "；".join(t["problems"]))
    waiting = (e.get("undisposed") or []) + (e.get("overdue") or []) + (e.get("promoted_missing") or [])
    if waiting:
        bits.append(f"原型待处置 {len(waiting)}（{'、'.join(waiting[:3])}）")
    if not bits:
        return None
    line = f"覆盖（{(summary.get('head') or '')[:7]}）：" + "；".join(bits)
    return line[:420] + f"。全表：loop coverage {ws}"


def todo_cell(summary):
    """The overview's 还差什么 cell for coverage: counts, and the first names."""
    if summary is None:
        return {"title": "检查", "text": "没算过", "value": "没算过", "sub": "loop coverage --run", "tone": "orange"}
    rows, gap, found, wv = attention(summary), gaps(summary), findings(summary), waived(summary)
    target = (summary.get("target") or {}).get("problems")
    running = len((summary.get("experiments") or {}).get("in_progress") or [])
    c = {}
    for r in rows:
        c[r["status"]] = c.get(r["status"], 0) + 1
    near = edges(summary)
    tail = ((f"；有发现 {len(found)} 项" if found else "") + (f"；边缘 {sum(len(r['edge']) for r in near)} 项" if near else "")
            + (f"；另有 {len(gap)} 项 AWT 读不了这种稿件" if gap else "")
            + (f"；豁免 {len(wv)} 项" if wv else "") + (f"；原型进行中 {running}" if running else ""))
    if not rows and not target:
        if not gap and not wv:
            return {"title": "检查", "text": "都查过当前稿", "sub": ("按改动自动判过期" + tail)[:120],
                    "value": "全部最新", "tone": "white"}
        # Everything that ran has looked at this draft, but not everything the toolkit has: say which, and never
        # call a waived check "checked".
        value = f"豁免 {len(wv)}" if wv else f"缺口 {len(gap)}"
        text = "没豁免的都查过当前稿" if wv else "能跑的都查过当前稿"
        return {"title": "检查", "text": text, "sub": tail.lstrip("；")[:120], "value": value, "tone": "white"}
    text = " · ".join(f"{k} {v}" for k, v in c.items()) or "目标档案有问题"
    names = "、".join(r["name"] for r in rows[:3])
    return {"title": "检查", "text": text[:64], "sub": (names + tail)[:120], "value": text[:16], "tone": "orange"}


def table(summary, ws):
    """The terminal view."""
    lines = [f"覆盖 · {summary['workspace']} · HEAD {(summary.get('head') or '?')[:7]} · 格式 {summary['format']}"]
    if summary.get("index_behind"):
        lines.append(f"  注意：索引建于 {(summary.get('index_head') or '?')[:7]}，落后于 HEAD；先跑 loop update")
    w = max(len(r["name"]) for r in summary["rows"]) + 2
    for r in summary["rows"]:
        last = f" · 上次 {r['last_commit']}" if r.get("last_commit") else ""
        res = f" · {r['result']}" if r.get("result") and r["status"] == STALE else ""
        lines.append(f"  {r['status']:<4} {r['name']:<{w}} {r.get('detail', '')}{last}{res}".rstrip())
    rk = summary.get("risks")
    if rk:
        lines.append(f"未决（{rk['path']}）：" + ("无" if not pending(summary) else ""))
        lines += [f"  {PENDING}   {r['name']}  {r['detail']}".rstrip() for r in pending(summary)]
        lines += [f"  已决   {i['kind']} {i['id']} {i['title']}  {i['decided_on']} {i.get('decision') or ''}".rstrip()
                  for i in rk.get("decided") or []]
        lines += [f"  规模   {b['kind']} {b['id']}：{_versus(b)} {b.get('unit') or ''}{_ledger_note(b)}".rstrip()
                  for b in below(summary)]
    t = summary.get("target") or {}
    lines.append("目标档案：" + ("；".join(t["problems"]) if t.get("problems") else (t.get("line") or "—")))
    e = summary.get("experiments")
    if e:
        bad = e["undisposed"] + e["overdue"] + e.get("promoted_missing", [])
        lines.append(f"原型：{e['total']} 个，未处置 {len(e['undisposed'])}，逾期 {len(e['overdue'])}，"
                     f"晋升目标不存在 {len(e.get('promoted_missing', []))}，进行中 {len(e['in_progress'])}"
                     + (f"（{'、'.join(bad)}）" if bad else "")
                     + ("；进行中：" + "、".join(f"{n}（复查 {d}）" for n, d in e["in_progress"]) if e["in_progress"] else ""))
    gap = gaps(summary)
    if gap:
        lines.append("AWT 读不了这种稿件、也没有别的检查替它的（工具的缺口，不是这篇稿子的待办）：" + "、".join(r["name"] for r in gap))
    lines.append("由模型阅读完成、循环没有运行记录的检查（catalogue.MODEL_READ）：")
    for k, v in sorted(K.MODEL_READ.items()):
        lines.append(f"  {v}")
    lines.append("不接进循环的检查（理由写在 catalogue.UNWIRED）：")
    for u in summary["unwired"]:
        lines.append(f"  {u['script']}：{u['reason']}")
    return "\n".join(lines)


# ---------------------------------------------------------------- the working tree, between commits

ACCEPTED_DEFAULT = K.ACCEPTED_DEFAULT


def flag_text(s):
    """What a flagged sentence is shown as and keyed by: the new wording, or 删去：<the old one> for a sentence removed
    without a successor (spec 2026-09-25 §4.2), so an acceptance is given for that removal and not for every one."""
    return s.get("new") or ("删去：" + (s.get("old") or ""))


def sentence_key(text):
    """A flagged sentence's identity in the accepted-rewrites ledger: its text, whitespace and case folded. Editing the
    sentence changes the key, so an acceptance never outlives the wording it was given for."""
    return hashlib.sha256(re.sub(r"\s+", " ", text or "").strip().lower().encode("utf-8")).hexdigest()[:16]


def accepted_path(cfg):
    return K.accepted_rewrites_path(cfg)


# Until 2026-10-08 the audits showed a number set as 4{,}120 as "4 , 120", and sentences were accepted in that form.
SPACED_DIGIT_GROUP = re.compile(r"(?<=\d) , (?=\d)")


def accepted(cfg):
    """{key: (reason, who)} from the ledger: key<TAB>reason<TAB>who decided<TAB>the sentence (for the reader). A row
    without a reason accepts nothing. A row accepted in the old "4 , 120" form also accepts the sentence as the page
    prints it (4,120): the wording did not change, only how the audit showed it. Only when the sentence column is the
    text the key was made from."""
    out, alias = {}, {}
    try:
        lines = accepted_path(cfg).read_text(encoding="utf-8").splitlines()
    except OSError:
        return out
    for ln in lines:
        cells = ln.split("\t")
        if len(cells) >= 3 and cells[0].strip() and cells[1].strip() and not ln.startswith("#"):
            key, given = cells[0].strip(), (cells[1].strip(), cells[2].strip())
            out[key] = given
            if len(cells) >= 4 and SPACED_DIGIT_GROUP.search(cells[3]) and sentence_key(cells[3]) == key:
                alias[sentence_key(SPACED_DIGIT_GROUP.sub(",", cells[3]))] = given
    return {**alias, **out}


def _worktree_paths(cfg, head):
    repo = Path(cfg["repo"])
    paths = sorted(set(draft_files(cfg, head)) | set(also_checked(cfg)))
    return [p for p in paths if (repo / p).is_file()]


def worktree_fingerprint(cfg, paths):
    h = hashlib.sha256()
    for p in paths:
        h.update(p.encode("utf-8") + b"\0" + (Path(cfg["repo"]) / p).read_bytes() + b"\0")
    return h.hexdigest()


def worktree_check(cfg, ws, timeout=TIMEOUT):
    """The changed-sentence audit on the working tree as it is now, committed or not, against the same base the loop
    uses (the last commit at which the check flagged nothing). A rewrite written by any tool, a script included, is
    read before anyone commits it. Cached on the draft's content: an unchanged draft is not read twice.

    Returns {fingerprint, head, base, changed, flagged, unresolved: [{key, where, flags, added, new}], summary, error}."""
    check = K.by_id("sentence-changes")
    head = (_git(cfg["repo"], "rev-parse", "--verify", "--quiet", "HEAD") or "").strip()
    if not head:
        return {"error": "稿件仓没有提交，说不出对照哪一版", "unresolved": []}
    paths = _worktree_paths(cfg, head)
    fp = worktree_fingerprint(cfg, paths)
    acc = accepted(cfg)
    cache = runs_dir(ws).parent / "worktree.json"
    try:
        cached = json.loads(cache.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        cached = None
    prev = load_run(ws, check["id"])
    base_ref, _ = resolve_base(cfg, check, head, prev, worktree=True)
    settings = {k: K.get(cfg, k) for k in check["config_keys"]}
    open_flags = _open_flags(prev)
    todo = lambda flagged: [s for s in flagged if s["key"] not in acc or not not_forbidden(s)]   # noqa: E731
    if cached and (cached.get("settings"), cached.get("script"), cached.get("open_flags")) \
            != (settings, script_hash(check), open_flags):
        cached = None
    if cached and cached.get("fingerprint") == fp and cached.get("head") == head \
            and (cached.get("base") or {}).get("ref") == base_ref:
        cached["unresolved"] = todo(cached.get("flagged_sentences", []))
        cached["cached"] = True
        return cached
    out = {"fingerprint": fp, "head": head, "settings": settings, "script": script_hash(check),
           "open_flags": open_flags, "flagged_sentences": [], "cached": False}
    with tempfile.TemporaryDirectory(prefix="loop-worktree-") as tmp:
        for p in paths:
            dest = Path(tmp) / p
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes((Path(cfg["repo"]) / p).read_bytes())
        info = {}
        _, err = _materialize_base(cfg, check, head, tmp, {}, prev, info, worktree=True)
        if err:
            out.update({"error": err, "unresolved": []})
            return out
        argv = check["argv"]({"cfg": cfg, "ws": str(ws), "tmp": tmp, "inputs": {}, "head": head})
        try:
            r = subprocess.run(argv, cwd=tmp, capture_output=True, text=True, timeout=timeout)
        except (subprocess.TimeoutExpired, OSError) as e:
            out.update({"error": f"改句检查跑不起来：{type(e).__name__}", "unresolved": []})
            return out
    stdout, code = _keep_flags(r.stdout, r.returncode, open_flags)
    verdict, summary = interpret(check["id"], code, stdout, r.stderr)
    if verdict == "failed":
        out.update({"error": summary, "unresolved": []})
        return out
    data = json.loads(stdout)
    flagged = [{"key": sentence_key(flag_text(s)), "where": s.get("where"), "flags": s["flags"],
                "added": s.get("added") or {}, "new": flag_text(s)}
               for s in data["sentences"] + _sections_outside(data) if s["flags"]]
    out.update({"base": info, "changed": data["changed"], "flagged": len(flagged), "flagged_sentences": flagged,
                "summary": summary + (f"（工作区，对照 {info['commit'][:7]}）" if info else "（工作区）")})
    cache.parent.mkdir(parents=True, exist_ok=True)
    cache.write_text(json.dumps(out, ensure_ascii=False), encoding="utf-8")
    out["unresolved"] = todo(flagged)
    return out


def worktree_commit(cfg):
    """The working tree as a commit object (git stash create): tracked files as they are now, staged or not. Nothing on
    disk, in the index or in the stash list changes. None when nothing tracked has changed (HEAD then stands for it);
    a file never added is not in it."""
    sha = (_git(cfg["repo"], "stash", "create") or "").strip()
    return sha or None


# What precheck puts each check in, in the order it is said.
PRE_RED, PRE_CHANGED, PRE_FAILED, PRE_SAME, PRE_OK = "turns_red", "changed", "cannot_run", "still", "passes"


def precheck(cfg, ws, only=None, now=None):
    """Every script check the loop would run, run on the working tree before it is committed, recording nothing
    (09-29: a round that deleted repeated statements passed the checks its author ran by hand and turned two others red
    at the commit: the number ledger's copies and the method ledger's dropped rows). Each result is set against the
    check's last record: a check that passed and now finds something turns red at the commit; one whose finding reads
    differently has changed.

    Returns {head, worktree, base_head, checks: [{id, name, group, verdict, summary, last_verdict, last_summary}]}."""
    sentences, index_head = current_sentences(ws)
    base_head = _git(cfg["repo"], "rev-parse", "--verify", f"{cfg['ref']}^{{commit}}")
    if not base_head:
        return {"error": f"ref {cfg.get('ref')} 解析不了", "checks": []}
    base_head = base_head.strip()
    wt = worktree_commit(cfg)
    head = wt or base_head
    out = {"head": head, "worktree": bool(wt), "base_head": base_head, "checks": []}
    for check in K.all_checks(cfg):
        if check["kind"] != "script" or (only and check["id"] not in only):
            continue
        if not check.get("auto", True) and not (only and check["id"] in only):
            continue
        r = row(check, cfg, ws, base_head, sentences, index_head)
        if r["status"] in (NOT_APPLICABLE, MISSING, WAIVED):
            continue
        rec = run(check, cfg, ws, head, sentences, now=now, record=False)
        last = load_run(ws, check["id"]) or {}
        out["checks"].append(_pre_entry(check["id"], check["name"], rec.get("verdict"), rec.get("summary"),
                                        last.get("verdict"), last.get("summary")))
    # Scan coverage is not a catalogue check, it is worked out from the draft and the section rules; a heading added
    # without a rule leaves its prose unmeasured by every check, so it is said before the commit too (09-29: three new
    # headings went unscanned until after the commit).
    if only and "_scan" not in only:
        return out
    now_scan, was_scan = scan_coverage(cfg, head), scan_coverage(cfg, base_head)
    if now_scan is not None:
        verdict = lambda cov: None if cov is None else ("ok" if scan_row(cov)["status"] == OK else "findings")
        r_now = scan_row(now_scan)
        out["checks"].append(_pre_entry("_scan", r_now["name"], verdict(now_scan), r_now["detail"], verdict(was_scan),
                                        scan_row(was_scan)["detail"] if was_scan is not None else None))
    return out


def _pre_entry(cid, name, v, s, lv, ls):
    """One precheck result set against the last one: failed, passes, turns red (passed or never ran before), changed
    (a finding that reads differently), or still."""
    if v == "failed":
        group = PRE_FAILED
    elif v == "ok":
        group = PRE_OK
    elif lv in (None, "ok"):
        group = PRE_RED
    elif ls != s:
        group = PRE_CHANGED
    else:
        group = PRE_SAME
    return {"id": cid, "name": name, "group": group, "verdict": v, "summary": s, "last_verdict": lv,
            "last_summary": ls}


def precheck_text(res, name):
    if res.get("error"):
        return f"precheck {name}：{res['error']}"
    by = {g: [c for c in res["checks"] if c["group"] == g] for g in (PRE_RED, PRE_CHANGED, PRE_FAILED, PRE_SAME, PRE_OK)}
    where = ("工作区（已跟踪文件的未提交改动；从没 git add 过的新文件不在内）" if res["worktree"]
             else f"工作区与 {res['base_head'][:7]} 相同")
    lines = [f"precheck {name}：{where}，跑了 {len(res['checks'])} 项检查，什么记录都没写；提交后循环照常更新。"]
    for g, title in ((PRE_RED, "提交后会变红"), (PRE_CHANGED, "发现有变化"), (PRE_FAILED, "跑不起来")):
        if by[g]:
            lines.append(f"{title}（{len(by[g])}）：")
            for c in by[g]:
                was = f"{c['last_summary']} → " if c["last_summary"] and g != PRE_FAILED else ""
                lines.append(f"  {c['name']}：{was}{c['summary']}")
    if by[PRE_SAME]:
        lines.append(f"照旧有发现（{len(by[PRE_SAME])}）：" + "、".join(c["name"] for c in by[PRE_SAME]))
    lines.append(f"通过 {len(by[PRE_OK])} 项")
    return "\n".join(lines)


def stop_verdict(cfg, ws, reply=None):
    """None when the turn may end; otherwise the reason it may not: a flagged rewrite in the working tree, or shown in
    this turn's reply, that is neither fixed nor accepted in the ledger. A check that cannot run is a reason too: an
    audit that did not run is not a clean one."""
    r = worktree_check(cfg, ws)
    if r.get("error"):
        return f"改句检查没能跑：{r['error']}。修好再结束，或在回复里说明为什么这一轮不需要它。"
    chat = chat_rewrites(cfg, ws, reply) if reply else []
    todo = [("工作区", s) for s in r["unresolved"]] + [("回复", s) for s in chat]
    if not todo:
        return None
    lines = [f"- {where} [{s['key']}] {'、'.join(s['flags'])}：{s['new'][:120]}" for where, s in todo[:8]]
    return (f"有 {len(todo)} 句改句被标出、还没处理（{r.get('summary', '')}）：\n" + "\n".join(lines)
            + f"\n改掉它们，或在 {accepted_path(cfg)} 每句写一行：键<TAB>理由<TAB>谁定的<TAB>句子。句子一改，这一行就失效。"
            + ("\n工作区里标了 forbidden 的是作者在 draft.forbid 里禁用的写法，写理由不算数，只能改掉，或由作者改这项设置。"
               if any(w == "工作区" and not not_forbidden(s) for w, s in todo) else "")
            # the gate is the only check that reads the working tree on its own; say how to run the rest before a commit
            + f"\n其余检查提交后才更新；提交前要看它们，跑 loop precheck {ws}。")


SPAN = re.compile(r"```(?:[a-z]*\n)?(.*?)```|`([^`\n]{20,})`|“([^”]{20,})”|「([^」]{20,})」|\"([^\"\n]{20,})\"|^>\s?(.+)$",
                  re.S | re.M)


def chat_rewrites(cfg, ws, reply, timeout=TIMEOUT):
    """Rewrites of the draft shown in a reply: English sentences inside quotes, code or a block quote that pair with a
    sentence of the working-tree draft (word similarity at least 0.4) without being that sentence. They go through the
    same audit as a proposal. Quotations of sources and explanations in another language do not pair and are left
    alone. Returns [{key, flags, added, new, old}] for the flagged ones not accepted in the ledger."""
    spans = []
    for m in SPAN.finditer(reply or ""):
        text = next(g for g in m.groups() if g)
        for s in re.split(r"(?<=[.!?])\s+(?=[A-Z])", re.sub(r"\s+", " ", text)):
            if len(re.findall(r"[A-Za-z]{2,}", s)) >= 8 and len(re.findall(r"[一-鿿]", s)) == 0:
                spans.append(s.strip())
    if not spans:
        return []
    head = (_git(cfg["repo"], "rev-parse", "--verify", "--quiet", "HEAD") or "").strip()
    check = K.by_id("sentence-changes")
    script = check["argv"]({"cfg": cfg, "ws": str(ws), "tmp": "", "inputs": {}, "head": head})
    spec = importlib.util.spec_from_file_location("sentence_changes", script[1])
    sc = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sc)
    sc.FP = sc.fingerprint()
    sc.FP.SKIP_COMMANDS = set(K.as_list(K.get(cfg, "draft.skip_commands")))
    draft = [s for p in _worktree_paths(cfg, head) for s in sc.sentences(sc.read_text(sc.FP, Path(cfg["repo"]) / p) or "")]
    norm = {re.sub(r"\s+", " ", s).strip().lower() for s in draft}
    rows = []
    for s in spans:
        new = sc.prose(s)
        if not new or new.lower() in norm:
            continue
        best, score = None, 0.0
        for d in draft:
            r = difflib.SequenceMatcher(None, new.split(), d.split(), autojunk=False).ratio()
            if r > score:
                best, score = d, r
        if best and score >= 0.4:
            rows.append((best, new))
    if not rows:
        return []
    with tempfile.TemporaryDirectory(prefix="loop-chat-") as tmp:
        pairs = Path(tmp) / "pairs.tsv"
        pairs.write_text("id\told\tnew\n" + "".join(f"r{i}\t{o}\t{n}\n" for i, (o, n) in enumerate(rows)),
                         encoding="utf-8")
        argv = script[:2] + ["--pairs", str(pairs), "--json"]
        for opt in ("--baseline", "--venue-cache"):
            if opt in script:
                argv += [opt, script[script.index(opt) + 1]]
        for i, x in enumerate(script):
            if x in ("--ledger", "--forbid", "--skip-command"):
                argv += [x, script[i + 1]]
        try:
            r = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
        except (subprocess.TimeoutExpired, OSError):
            return [{"key": "", "flags": ["not-run"], "added": {}, "new": "改句检查跑不起来", "old": ""}]
    if r.returncode not in (0, 1):
        return [{"key": "", "flags": ["not-run"], "added": {}, "new": (r.stderr or "").strip()[-160:], "old": ""}]
    acc = accepted(cfg)
    out = []
    for s in json.loads(r.stdout)["sentences"]:
        key = sentence_key(s["new"])
        if s["flags"] and key not in acc:   # a reply is not the draft: it may quote wording already replaced
            out.append({"key": key, "flags": s["flags"], "added": s.get("added") or {}, "new": s["new"], "old": s["old"]})
    return out
