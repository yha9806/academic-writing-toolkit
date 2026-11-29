"""Stale is said, and the card stays (spec 2026-11-29, P4).

Three ways the loop's picture goes out of date while nothing says so: the manuscript's branch has commits the loop has
not seen (one manuscript, 2026-10-11 on: a dozen commits by other tools, and the loop never knew); a gate that did not check (its
checker or the pre-commit script is gone, or it failed); the reader panel is out of date. In each, the notch card stays
up instead of resting, and the line left for wishing-willow starts with what went stale. A prompt in any session, at
most every half hour, looks for registered manuscripts left behind with no producer to notice.
"""
import json
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

from loop import config as C
from loop import coverage as V
from loop import lintel as L
from loop import stale as SL
from loop.cli import main

from fixtures import TempDir, git
import test_lintel as TL
from test_lintel import NOW, only, summary

HOOKS = Path(__file__).resolve().parents[2] / "hooks"
sys.path.insert(0, str(HOOKS))
import loop_hook as LH  # noqa: E402


class StaleTest(unittest.TestCase):
    _ws, _card = TL.QuietTest._ws, TL.QuietTest._card
    _on_the_notch, _off_the_notch = TL.QuietTest._on_the_notch, TL.QuietTest._off_the_notch

    def _commit_elsewhere(self, ws):
        repo = Path(C.load(ws)["repo"])
        d = next(repo.glob("drafts/DRAFT-v*.md"))
        d.write_text(d.read_text(encoding="utf-8").replace("Two sentence.", "Two sentences."), encoding="utf-8")
        git(repo, "commit", "-q", "-am", "made with another tool")

    def test_commits_the_loop_has_not_seen_keep_the_card_up_and_lead_willows_line(self):
        with TempDir() as root:
            ws, home, _ = self._ws(root)
            self.assertEqual(main(["update", str(ws)]), 0)
            cfg = C.load(ws)
            self.assertEqual(SL.items(cfg, ws), [])
            self._commit_elsewhere(ws)
            items = SL.items(cfg, ws)
            self.assertEqual([k for k, _ in items], ["落后"])
            self.assertIn("1 个提交", items[0][1])
            self.assertEqual(main(["lintel", str(ws), "--once", "--home", str(home)]), 0)
            card = self._card(home)
            self.assertEqual(card["label"]["text"], "过期")
            self.assertEqual(card["rank"], "anomaly")
            self._on_the_notch(card)
            line = V.live_line(ws, cfg)
            self.assertTrue(line.startswith("过期："), line[:80])
            self.assertIn("1 个提交", line)
            # once the loop has caught up, the card rests as before
            self.assertEqual(main(["update", str(ws)]), 0)
            self.assertEqual(SL.items(cfg, ws), [])
            self.assertEqual(main(["lintel", str(ws), "--once", "--home", str(home)]), 0)
            self._off_the_notch(self._card(home))

    def test_a_gate_that_cannot_check_is_stale(self):
        with TempDir() as root:
            ws, home, _ = self._ws(root)
            self.assertEqual(main(["update", str(ws)]), 0)
            cfg = C.load(ws)
            cfg["gates"] = {"whole_paper": True}
            C.save(ws, cfg)
            cfg = C.load(ws)
            empty = Path(root) / "no-audit"
            empty.mkdir()
            with mock.patch.dict(os.environ, {"AWT_AUDIT_DIR": str(empty)}):
                kinds = SL.items(cfg, ws)
            self.assertTrue(any(k == "门没核成" and m.startswith("全文一致性门的检查脚本不在") for k, m in kinds), kinds)
            self.assertEqual(SL.items(cfg, ws), [], "the checker is there in this checkout")
            hook = Path(cfg["repo"]) / ".git" / "hooks" / "pre-commit"
            hook.parent.mkdir(parents=True, exist_ok=True)
            hook.write_text("#!/bin/sh\n# awt-whole-paper-precommit\nS='/gone/experimental/writing-loop/hooks/precommit.py'\n",
                            encoding="utf-8")
            msgs = [m for k, m in SL.items(cfg, ws) if k == "门没核成"]
            self.assertTrue(any("pre-commit" in m for m in msgs), msgs)
            hook.unlink()
            from loop import health as HL
            HL.record_event(ws, "hook_error", "全文一致性门：ImportError：x")
            msgs = [m for k, m in SL.items(cfg, ws) if k == "门没核成"]
            self.assertTrue(any("出错 1 次" in m for m in msgs), msgs)

    def test_a_stale_reader_panel_is_stale(self):
        with TempDir() as root:
            ws, home, _ = self._ws(root)
            self.assertEqual(main(["update", str(ws)]), 0)
            cfg = C.load(ws)
            rows = [{"id": "readers", "name": "读者组", "status": V.STALE, "detail": "摘要改了 3 句"}]
            with mock.patch.object(V, "load_summary", return_value={"rows": rows}):
                self.assertEqual([k for k, _ in SL.items(cfg, ws)], ["读者组过期"])
            rows[0]["status"] = V.OK
            with mock.patch.object(V, "load_summary", return_value={"rows": rows}):
                self.assertEqual(SL.items(cfg, ws), [])

    def test_a_stale_card_is_kept_on_the_notch_by_rest(self):
        a = L.rest(only(L.build(summary(), now=NOW, stale=["落后：分支上有 5 个提交循环还没看到"])), now=NOW)
        self.assertEqual(a["label"]["text"], "过期")
        self.assertEqual(a["rank"], "anomaly")
        self._on_the_notch(a)
        self.assertIn("5 个提交", json.dumps(a["popup"], ensure_ascii=False))
        broken = only(L.build(summary(), now=NOW, problems=["索引：读不出"], stale=["落后：x"]))
        self.assertEqual(broken["label"]["text"], "跑挂了", "the engine's own fault still comes first")

    def test_a_prompt_in_any_session_looks_for_manuscripts_left_behind_at_most_every_half_hour(self):
        with TempDir() as root:
            ws, home, _ = self._ws(root)
            self.assertEqual(main(["update", str(ws)]), 0)
            reg = Path(root) / "registry"
            reg.write_text(f"{ws}\n", encoding="utf-8")
            regs, _bad = LH.registry(str(reg))
            payload = {"hook_event_name": "UserPromptSubmit", "session_id": "elsewhere", "cwd": str(root),
                       "prompt": "anything", "transcript_path": str(Path(root) / "t.jsonl")}
            cards = []
            with mock.patch.dict(os.environ, {"LOOP_LINTEL_HOME": str(home)}), \
                    mock.patch.object(LH, "spawn_card", side_effect=lambda w: cards.append(Path(w).resolve())):
                LH.handle(payload, regs, now=NOW)
                self.assertEqual(cards, [], "nothing behind")
                self._commit_elsewhere(ws)
                LH.handle(payload, regs, now=NOW + 10)
                self.assertEqual(cards, [], "looked ten seconds ago: not again yet")
                LH.handle(payload, regs, now=NOW + 1801)
                self.assertEqual(cards, [Path(ws).resolve()])


if __name__ == "__main__":
    unittest.main()
