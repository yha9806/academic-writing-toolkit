"""The author's reading list (spec 2026-11-29, P3): after a landing, only the sentences that changed in the abstract,
the introduction and the conclusion, shuffled, with one column, 过 or 不过.

On one manuscript the sentence audit's pairs.tsv had a verdict column the author was to fill: none of 1848 filled.
A list nobody reads is not a reading. So the list is short (three sections, changed sentences only), its order is not
the paper's (each sentence is read on its own), a verdict counts only when it names the author's message, and while
any sentence on it is unread or 不过 the paper is not ready.
"""
import io
import unittest
from contextlib import redirect_stdout
from pathlib import Path

from loop import cli
from loop import config as C
from loop import readinglist as RL
from loop import state as S

from fixtures import TempDir, git, make_repo, make_transcripts, workspace

DRAFT = "drafts/DRAFT-v1.md"
V1 = """# Draft

## Abstract

Wells in the county run dry in summer. We logged every pump for two seasons.

## 1 Introduction

Farmers rely on shallow wells. A dry night costs a harvest.

## 2 Method

We read each meter at dawn. Two crews shared the work.

## 3 Conclusion

Depth predicts failure here. Other counties were not tested.
"""
V2 = (V1.replace("We logged every pump for two seasons.", "We logged every pump nightly for two seasons.")
        .replace("Two crews shared the work.", "Three crews shared the work.")
        .replace("Other counties were not tested.", "We did not test other counties."))
AUTHOR = "aaaa1111-0000-4000-8000-000000000001"
LEDGER = "# 主张清单\n阶段：分析\n\n## 主张 C1 深井少干\n- 证据：表 1\n- 强度：强\n"


def setup(root):
    repo = make_repo(root, [({DRAFT: V1}, "v1", 1_700_000_000), ({DRAFT: V2}, "v2", 1_700_000_100)])
    projects = make_transcripts(root, repo, "main", [
        {"type": "user", "uuid": AUTHOR, "timestamp": "2026-11-29T00:00:00Z", "origin": {"kind": "human"},
         "message": {"role": "user", "content": "第 1 句过，第 2 句不过"}}])
    ws = workspace(root, repo, "main", projects=projects)
    (Path(root) / "claims.md").write_text(LEDGER, encoding="utf-8")
    cfg = C.load(ws)
    cfg["claims"] = str(Path(root) / "claims.md")
    C.save(ws, cfg)
    v1 = git(repo, "rev-parse", "HEAD~1")
    return repo, ws, v1


def fill(path, cells):
    """Write the verdict column: cells maps a sentence's words to the cell text."""
    meta, rows = RL.read(path)
    for r in rows:
        for words, cell in cells.items():
            if words in r["text"]:
                r["cell"] = cell
    RL.write(path, meta, rows)


class ReadingListTest(unittest.TestCase):
    def test_only_changed_sentences_of_the_abstract_introduction_and_conclusion_are_listed_in_a_fixed_shuffle(self):
        with TempDir() as root:
            repo, ws, v1 = setup(root)
            cfg = C.load(ws)
            path, rows = RL.build(cfg, ws, since=v1)
            texts = sorted(r["text"] for r in rows)
            self.assertEqual(texts, ["We did not test other counties.", "We logged every pump nightly for two seasons."])
            self.assertTrue(all(r["cell"] == "" for r in rows))
            self.assertEqual(Path(path).parent, Path(ws) / "model" / "reading")
            head = Path(path).read_text(encoding="utf-8")
            self.assertIn("过 · 不过", head)
            self.assertNotIn("Three crews", head, "the method is not on the list")
            # the same pair of commits gives the same list, in the same order
            again = Path(root) / "again.tsv"
            _, rows2 = RL.build(cfg, ws, since=v1, out=again)
            self.assertEqual([r["text"] for r in rows], [r["text"] for r in rows2])

    def test_the_paper_is_not_ready_while_a_listed_sentence_is_unread_or_failed_and_only_the_authors_verdict_counts(self):
        with TempDir() as root:
            repo, ws, v1 = setup(root)
            cfg = C.load(ws)
            self.assertFalse(any("待读单" in b for b in S.compute(cfg, ws)["blockers"]), "no list, reading off: nothing")
            path, _ = RL.build(cfg, ws, since=v1)
            st = S.compute(cfg, ws)
            self.assertIn("待读单 2 句作者没读", " ".join(st["blockers"]))
            fill(path, {"nightly": "过", "other counties": "过"})   # filled with no message: Claude's, not the author's
            blockers = " ".join(S.compute(cfg, ws)["blockers"])
            self.assertIn("待读单 2 句作者没读", blockers)
            nowhere = "bbbb2222-0000-4000-8000-000000000002"   # a message that is not in the transcripts
            fill(path, {"nightly": f"过 uuid {nowhere}", "other counties": f"过 uuid {nowhere}"})
            self.assertIn("待读单 2 句作者没读", " ".join(S.compute(cfg, ws)["blockers"]))
            fill(path, {"nightly": f"过 uuid {AUTHOR}", "other counties": f"不过 uuid {AUTHOR}"})
            blockers = " ".join(S.compute(cfg, ws)["blockers"])
            self.assertNotIn("作者没读", blockers)
            self.assertIn("待读单 1 句不过", blockers)
            fill(path, {"other counties": f"过 uuid {AUTHOR}"})
            self.assertFalse(any("待读单" in b for b in S.compute(cfg, ws)["blockers"]))

    def test_an_unread_sentence_still_in_the_paper_is_carried_to_the_next_list(self):
        with TempDir() as root:
            repo, ws, v1 = setup(root)
            cfg = C.load(ws)
            path, _ = RL.build(cfg, ws, since=v1)
            fill(path, {"nightly": f"过 uuid {AUTHOR}"})
            d = Path(repo) / DRAFT
            d.write_text(d.read_text(encoding="utf-8").replace("A dry night costs a harvest.",
                                                               "One dry night costs a harvest."), encoding="utf-8")
            git(repo, "commit", "-q", "-am", "v3")
            path3, rows3 = RL.build(cfg, ws)   # since the last list's own commit
            self.assertNotEqual(path, path3)
            self.assertEqual(sorted(r["text"] for r in rows3),
                             ["One dry night costs a harvest.", "We did not test other counties."],
                             "the new change, and the sentence nobody read yet; not the one the author passed")

    def test_with_reading_on_a_list_that_has_fallen_behind_the_draft_is_said(self):
        with TempDir() as root:
            repo, ws, v1 = setup(root)
            cfg = C.load(ws)
            cfg["reading"] = {}
            C.save(ws, cfg)
            cfg = C.load(ws)
            self.assertIn("待读单还没出", " ".join(S.compute(cfg, ws)["blockers"]))
            path, _ = RL.build(cfg, ws, since=v1)
            fill(path, {"nightly": f"过 uuid {AUTHOR}", "other counties": f"过 uuid {AUTHOR}"})
            self.assertFalse(any("待读单" in b for b in S.compute(cfg, ws)["blockers"]))
            d = Path(repo) / DRAFT
            d.write_text(d.read_text(encoding="utf-8").replace("Depth predicts failure here.",
                                                               "Depth predicts failure in this county."), encoding="utf-8")
            git(repo, "commit", "-q", "-am", "v3")
            self.assertIn("待读单没跟上", " ".join(S.compute(cfg, ws)["blockers"]))

    def test_the_command_writes_the_list_and_needs_a_starting_point_the_first_time(self):
        with TempDir() as root:
            repo, ws, v1 = setup(root)
            out = io.StringIO()
            with redirect_stdout(out):
                self.assertEqual(cli.main(["reading-list", str(ws)]), 2, "no earlier list and no --since")
                self.assertEqual(cli.main(["reading-list", str(ws), "--since", v1]), 0)
            self.assertIn("2 句", out.getvalue())


if __name__ == "__main__":
    unittest.main()
