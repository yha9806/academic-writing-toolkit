"""What has gone stale, said and kept on the notch (spec 2026-11-29, P4).

Three ways the loop's picture goes out of date with nothing saying so:

  落后        the manuscript's branch has commits the loop's index has not seen. One manuscript, from 2026-10-11: a dozen commits
              made by other tools; no Claude session ran on the manuscript, so no hook fired and the loop never knew.
  门没核成    a gate that was on did not check: the whole-paper checker is not in the checkout the hooks run, the
              manuscript's pre-commit shim names a script that is gone (it then lets every commit through), or the gate
              failed and nobody has acknowledged it.
  读者组过期  the reader panel is out of date for the draft as it is.

Each is an item for the notch card (lintel.build(stale=...): the card is ranked as an anomaly, so it stays when the
producer rests) and leads the line left for wishing-willow (coverage.live_line). Cheap enough for every prompt: one
rev-parse, two small files, the coverage summary already on disk. A workspace registered for the gate alone keeps no
index, so it is never "behind".
"""
import json
import os
from pathlib import Path

from . import gitio

GATE_EVENT = "全文一致性门"


def behind(cfg, ws):
    """(n, index head, branch head) when the branch has moved past the index; None when it has not or cannot say."""
    if cfg.get("gate_only"):
        return None
    try:
        seen = json.loads((Path(ws) / "index" / "sources.json").read_text(encoding="utf-8")).get("head")
    except (OSError, ValueError, AttributeError):
        return None   # no index yet: health says 从未更新, which is a fault of its own
    try:
        head = gitio.rev_parse(cfg["repo"], cfg["ref"])
    except gitio.GitError:
        return None
    if not seen or seen == head:
        return None
    return gitio.count_between(cfg["repo"], seen, head), seen, head


def _audit_script():
    root = Path(os.environ.get("AWT_ROOT") or Path(__file__).resolve().parents[4])
    d = os.environ.get("AWT_AUDIT_DIR")
    return (Path(d) if d else root / ".claude" / "skills" / "audit" / "scripts") / "audit-whole-paper.py"


def gate_items(cfg, ws):
    if not (cfg.get("gates") or {}).get("whole_paper"):
        return []
    out = []
    script = _audit_script()
    if not script.is_file():
        out.append(("门没核成", f"全文一致性门的检查脚本不在 {script}：改稿和提交都没核"))
    from . import runningcopy as RC
    root = RC.precommit_root(cfg["repo"])
    if root is not None and not (root / "experimental" / "writing-loop" / "hooks" / "precommit.py").is_file():
        out.append(("门没核成", f"pre-commit 门指向的 {root} 里没有 precommit.py：提交都放行了，没核"))
    from . import health as HL
    errs = [e for e in HL._unacked(HL.load(ws), "hook_error") if str(e.get("detail", "")).startswith(GATE_EVENT)]
    if errs:
        out.append(("门没核成", f"全文一致性门自己出错 {len(errs)} 次，最近 {errs[-1].get('at')}：{errs[-1].get('detail')}"))
    return out


def reader_items(cfg, ws):
    from . import coverage as V
    s = V.load_summary(ws, cfg)
    row = next((r for r in (s or {}).get("rows") or [] if r.get("id") == "readers"), None)
    if row and row.get("status") == V.STALE:
        return [("读者组过期", f"读者组读的不是现在这一版{('：' + row['detail']) if row.get('detail') else ''}")]
    return []


def items(cfg, ws):
    """[(kind, message)], in the order 落后, 门没核成, 读者组过期. Empty when nothing is known to be stale."""
    out = []
    b = behind(cfg, ws)
    if b:
        n, seen, head = b
        out.append(("落后", f"稿件分支上有 {n if n is not None else '?'} 个提交循环还没看到"
                           f"（循环停在 {seen[:7]}，分支在 {head[:7]}）"))
    out += gate_items(cfg, ws)
    out += reader_items(cfg, ws)
    return out


def lines(cfg, ws):
    return [f"{k}：{m}" for k, m in items(cfg, ws)]
