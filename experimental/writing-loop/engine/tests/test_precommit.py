"""The whole-paper gate as a git pre-commit hook (hooks/precommit.py): every writer's commit meets it.

Spec ~/.agent-rules/docs/specs/2026-11-28-agy-peer-parity-design.md, D2 and D4. Each test builds its own registry,
workspace and manuscript repository, installs the shim with that registry, and commits through real git, so the
hook runs exactly as it does when Claude Code, Antigravity or the author commits.
"""
import os
import subprocess
import sys
import unittest
from pathlib import Path

from loop import config as C

from fixtures import TempDir, draft_md, git, make_repo, workspace

HOOKS = Path(__file__).resolve().parents[2] / "hooks"
sys.path.insert(0, str(HOOKS))
import precommit as PC  # noqa: E402

MD = draft_md("A title", "One sentence. Two sentence.", ["Intro one. Intro two."])
DRAFT = "drafts/DRAFT-v1.md"

ROWS = [("title", '"A title"'), ("abstract", '"One sentence. Two sentence."'), ("intro-first", '"Intro one. Intro two."')] + \
    [(k, "absent: the fixture has none") for k in
     ("related-work", "method-question", "method-design", "result:none", "conclusion-first", "conclusion-last", "supplement")]


def proposal(read_at):
    table = "\n".join(f"| {r[0]} | {r[1]} | consistent | |" for r in ROWS)
    return ("# Proposal\n\n## 全文一致性 · Whole-paper consistency\n\n"
            f"读的版本 · Read at: {read_at}\n改动位置 · Changes at: section 1\n定位改动 · Positioning change: 否 / no\n"
            "读过的数据 · Data read: 无：the fixture has no data\n\n"
            "### 对过的地方 · Checked against\n\n| 位置 | 现在的原文 | 这处改动后 |\n|---|---|---|\n" + table + "\n\n"
            "### 对全文定位的影响 · Effect on positioning\n\nUnchanged: the edit clarifies one sentence of the introduction.\n\n"
            "### 要跟着改的 · Must change with it\n\n- 无 · none\n")


def setup(root, on=True):
    repo = make_repo(root, [({DRAFT: MD}, "v1", 1_700_000_000)])
    ws = workspace(root, repo, "main")
    cfg = C.load(ws)
    cfg["gates"] = {"whole_paper": on}
    C.save(ws, cfg)
    reg = Path(root) / "registry"
    reg.write_text(f"{ws}\n", encoding="utf-8")
    assert PC.install(str(repo), str(reg)) == 0
    return repo, ws, git(repo, "rev-parse", "HEAD")


def commit(repo, msg, env=None):
    """Commit through real git (the hook runs); (returncode, stderr)."""
    e = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
    e.pop("AWT_LOOP_REGISTRY", None)  # the shim carries the test registry; the caller's must not leak in
    if env:
        e.update(env)
    r = subprocess.run(["git", "-C", str(repo), "commit", "-q", "-m", msg], capture_output=True, text=True, env=e)
    return r.returncode, r.stderr


def change_draft(repo, old="Intro two.", new="Intro three."):
    d = Path(repo) / DRAFT
    d.write_text(d.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")
    git(repo, "add", DRAFT)


def propose(ws, text):
    (Path(ws) / "proposals").mkdir(exist_ok=True)
    (Path(ws) / "proposals" / "p1.md").write_text(text, encoding="utf-8")


class PreCommitTest(unittest.TestCase):

    def test_a_commit_that_changes_the_draft_waits_for_a_passing_proposal(self):
        with TempDir() as root:
            repo, ws, head = setup(root)
            change_draft(repo)
            rc, err = commit(repo, "no proposal")
            self.assertEqual(rc, 1)
            self.assertIn("改稿之前先写提案", err)
            self.assertIn(head[:7], err)
            self.assertEqual(git(repo, "rev-parse", "HEAD"), head, "nothing was committed")
            propose(ws, proposal(f"commit {head[:7]}"))
            rc, err = commit(repo, "with proposal")
            self.assertEqual(rc, 0, err)
            self.assertNotEqual(git(repo, "rev-parse", "HEAD"), head)

    def test_a_proposal_read_against_an_older_version_is_refused(self):
        with TempDir() as root:
            repo, ws, head = setup(root)
            propose(ws, proposal(f"commit {head[:7]}"))
            change_draft(repo)
            self.assertEqual(commit(repo, "round 1")[0], 0)
            change_draft(repo, "Intro one.", "Intro zero.")
            rc, err = commit(repo, "round 2 on the old reading")
            self.assertEqual(rc, 1)
            self.assertIn("read-at-stale", err)

    def test_a_commit_that_moves_the_paper_against_an_open_finding_is_refused(self):
        """Spec 2026-11-29 P1: the pre-commit gate reads the finding ledger as the Claude-side gate does."""
        with TempDir() as root:
            repo, ws, head = setup(root)
            cfg = C.load(ws)
            cfg["gates"] = {"whole_paper": {"ledger": "findings.tsv"}}
            C.save(ws, cfg)
            (Path(repo) / "findings.tsv").write_text(
                "id\tmode\traised_by\tlocation\tfinding\tchecked\tfix\trecheck_by\trecheck_at\trecheck_result\tnote"
                "\tasks\tfix_kind\tfixed_at\n"
                "F1\tcleanroom\tr4/R1\tDRAFT-v1.md:3\tNarrow the claim.\ttrue\t-\t-\t-\t-\t-\tnarrow\t-\t-\n",
                encoding="utf-8")
            text = proposal(f"commit {head[:7]}").replace(
                "定位改动 · Positioning change: 否 / no\n",
                "定位改动 · Positioning change: 否 / no\n方向 · Direction: broaden\n回答的指认 · Answers: 无\n")
            propose(ws, text)
            change_draft(repo)
            rc, err = commit(repo, "broadens against F1")
            self.assertEqual(rc, 1, err)
            self.assertIn("direction-against-finding", err)
            self.assertIn("F1", err)
            propose(ws, text.replace("Direction: broaden", "Direction: neither").replace("Answers: 无", "Answers: F1"))
            rc, err = commit(repo, "answers F1")
            self.assertEqual(rc, 0, err)

    def test_a_commit_that_does_not_touch_the_draft_goes_through(self):
        with TempDir() as root:
            repo, ws, head = setup(root)
            (Path(repo) / "notes.md").write_text("notes\n", encoding="utf-8")
            git(repo, "add", "notes.md")
            rc, err = commit(repo, "notes only")
            self.assertEqual(rc, 0, err)

    def test_a_second_writer_in_its_own_worktree_meets_the_same_gate(self):
        with TempDir() as root:
            repo, ws, head = setup(root)
            wt = Path(root) / "second-writer"
            git(repo, "worktree", "add", "-q", "-b", "agy/side", str(wt))
            change_draft(wt)
            rc, err = commit(wt, "from the other worktree")
            self.assertEqual(rc, 1, "a worktree on another branch is the same manuscript")
            self.assertIn("改稿之前先写提案", err)

    def test_with_the_gate_off_the_draft_commits_freely(self):
        with TempDir() as root:
            repo, ws, head = setup(root, on=False)
            change_draft(repo)
            rc, err = commit(repo, "gate off")
            self.assertEqual(rc, 0, err)

    def test_a_checker_that_cannot_run_refuses(self):
        with TempDir() as root:
            repo, ws, head = setup(root)
            propose(ws, proposal(f"commit {head[:7]}"))
            change_draft(repo)
            empty = Path(root) / "no-audit"
            empty.mkdir()
            rc, err = commit(repo, "broken checker", env={"AWT_AUDIT_DIR": str(empty)})
            self.assertEqual(rc, 1)
            self.assertIn("自己坏了", err)

    def test_a_missing_gate_script_warns_and_does_not_stop_every_commit(self):
        with TempDir() as root:
            repo, ws, head = setup(root)
            hook = Path(git(repo, "rev-parse", "--path-format=absolute", "--git-path", "hooks")) / "pre-commit"
            hook.write_text(PC.shim_text(Path(root) / "gone" / "precommit.py", str(Path(root) / "registry")), encoding="utf-8")
            change_draft(repo)
            rc, err = commit(repo, "the gate script is gone")
            self.assertEqual(rc, 0, err)
            self.assertIn("不在了", err)

    def test_install_leaves_another_pre_commit_hook_alone(self):
        with TempDir() as root:
            repo = make_repo(root, [({DRAFT: MD}, "v1", 1_700_000_000)])
            hook = Path(repo) / ".git" / "hooks" / "pre-commit"
            hook.parent.mkdir(parents=True, exist_ok=True)
            hook.write_text("#!/bin/sh\necho theirs\n", encoding="utf-8")
            self.assertEqual(PC.install(str(repo), None), 2)
            self.assertEqual(hook.read_text(encoding="utf-8"), "#!/bin/sh\necho theirs\n")


if __name__ == "__main__":
    unittest.main()
