"""`loop doctor` says when the copy the hooks run is behind main (spec 2026-11-29, P2).

On 2026-11-29 the checkout every Claude session's hooks ran sat on a side branch 16 patches behind main, fixes that had
been merged and announced among them, and nothing said so. These tests build an origin with a main, a running copy
that is behind it, a settings file whose hooks name that copy, and installed skills taken from an older commit.
"""
import io
import json
import subprocess
import unittest
from contextlib import redirect_stdout
from pathlib import Path

from loop import cli
from loop import runningcopy as RC

from fixtures import TempDir, draft_md, make_repo, make_transcripts, workspace

HOOK = "experimental/writing-loop/hooks/loop_hook.py"
SCRIPT = ".claude/skills/audit/scripts/audit-x.py"


def git(cwd, *args):
    r = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)}: {r.stderr}")
    return r.stdout.strip()


def commit(repo, files, msg):
    for path, text in files.items():
        p = repo / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
        git(repo, "add", path)
    git(repo, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", msg)
    return git(repo, "rev-parse", "HEAD")


class Toolkit:
    """origin (bare) with main = c1..c4; a source clone to make more commits from."""

    def __init__(self, root):
        root = Path(root)
        self.origin = root / "origin.git"
        git(root, "init", "-q", "--bare", "-b", "main", str(self.origin))
        self.src = root / "src"
        git(root, "clone", "-q", str(self.origin), str(self.src))
        git(self.src, "checkout", "-q", "-b", "main")
        self.c = [commit(self.src, {HOOK: "# hook v1\n", SCRIPT: "print(1)\n"}, "c1 first"),
                  commit(self.src, {"README": "two\n"}, "c2 readme"),
                  commit(self.src, {SCRIPT: "print(3)\n"}, "c3 the audit script learns a thing"),
                  commit(self.src, {HOOK: "# hook v4\n"}, "c4 the hook learns a thing")]
        git(self.src, "push", "-q", "origin", "main")
        self.root = root

    def running(self, name, at):
        """A clone of origin on a side branch at `at`, as the hooks' checkout was."""
        d = self.root / name
        git(self.root, "clone", "-q", str(self.origin), str(d))
        git(d, "checkout", "-q", "-b", "feat/side", at)
        return d

    def settings(self, *roots):
        cmds = [{"type": "command", "command": f'f={r}/{HOOK}; [ -f "$f" ] && python3 "$f" || true'} for r in roots]
        p = self.root / "settings.json"
        p.write_text(json.dumps({"hooks": {"UserPromptSubmit": [{"hooks": cmds}]}}), encoding="utf-8")
        return p


class RunningCopyTest(unittest.TestCase):
    def test_a_copy_behind_main_is_reported_with_the_count(self):
        with TempDir() as root:
            t = Toolkit(root)
            run = t.running("run", t.c[1])
            problems, facts = RC.check(settings=t.settings(run), skills_dest=None)
            self.assertEqual(len(problems), 1, problems)
            item, msg = problems[0]
            self.assertIn(str(run), item)
            self.assertIn("2 个补丁", msg)
            self.assertIn("c4 the hook learns a thing", msg)

    def test_a_copy_with_every_patch_is_not_reported_even_when_the_patches_were_cherry_picked(self):
        with TempDir() as root:
            t = Toolkit(root)
            run = t.running("run", t.c[1])
            for sha in t.c[2:]:
                git(run, "-c", "user.name=t", "-c", "user.email=t@t", "cherry-pick", "-x", sha)   # -x: a new commit, as a real cherry-pick is
            self.assertNotEqual(git(run, "rev-parse", "HEAD"), t.c[3])
            problems, facts = RC.check(settings=t.settings(run), skills_dest=None)
            self.assertEqual(problems, [], problems)
            self.assertTrue(any(str(run) in i and "main" in m for i, m in facts), facts)

    def test_a_main_the_copy_has_not_fetched_is_reported_not_passed(self):
        with TempDir() as root:
            t = Toolkit(root)
            run = t.running("run", t.c[3])
            commit(t.src, {"README": "five\n"}, "c5 after the clone")
            git(t.src, "push", "-q", "origin", "main")
            problems, _ = RC.check(settings=t.settings(run), skills_dest=None)
            self.assertEqual(len(problems), 1, problems)
            self.assertIn("fetch", problems[0][1])

    def test_installed_scripts_that_differ_from_main_are_reported(self):
        with TempDir() as root:
            t = Toolkit(root)
            run = t.running("run", t.c[3])
            dest = Path(root) / "skills"
            (dest / "audit" / "scripts").mkdir(parents=True)
            (dest / "audit" / "scripts" / "audit-x.py").write_text("print(1)\n", encoding="utf-8")   # c1's copy
            problems, _ = RC.check(settings=t.settings(run), skills_dest=dest)
            self.assertEqual(len(problems), 1, problems)
            self.assertIn("audit/scripts/audit-x.py", problems[0][1])
            (dest / "audit" / "scripts" / "audit-x.py").write_text("print(3)\n", encoding="utf-8")   # main's
            problems, _ = RC.check(settings=t.settings(run), skills_dest=dest)
            self.assertEqual(problems, [], problems)

    def test_a_script_main_has_and_the_install_lacks_is_reported(self):
        """On 2026-12-20 a colleague installed an older branch over main's skills: two checks were gone, and every file still
        there matched main."""
        with TempDir() as root:
            t = Toolkit(root)
            commit(t.src, {".claude/skills/audit/scripts/audit-new.py": "print('new')\n",
                           ".claude/skills/audit/SKILL.md": "audit\n", ".claude/skills/readers/SKILL.md": "readers\n",
                           ".claude/skills/readers/scripts/tally.py": "print('tally')\n"}, "c5 a new check and a new skill")
            git(t.src, "push", "-q", "origin", "main")
            run = t.running("run", git(t.src, "rev-parse", "HEAD"))
            dest = Path(root) / "skills"
            (dest / "audit" / "scripts").mkdir(parents=True)
            (dest / "audit" / "scripts" / "audit-x.py").write_text("print(3)\n", encoding="utf-8")   # main's
            problems, facts = RC.check(settings=t.settings(run), skills_dest=dest)
            self.assertEqual(len(problems), 1, (problems, facts))
            self.assertIn("audit/scripts/audit-new.py", problems[0][1])
            self.assertNotIn("audit-x.py", problems[0][1])
            (dest / "audit" / "scripts" / "audit-new.py").write_text("print('new')\n", encoding="utf-8")
            problems, facts = RC.check(settings=t.settings(run), skills_dest=dest)
            self.assertEqual(problems, [], problems)
            self.assertTrue(any("readers" in m for i, m in facts if "skill" in i), "a skill not installed at all is named")

    def test_no_hook_naming_a_copy_is_said_not_passed_silently(self):
        with TempDir() as root:
            p = Path(root) / "settings.json"
            p.write_text(json.dumps({"hooks": {}}), encoding="utf-8")
            problems, facts = RC.check(settings=p, skills_dest=None)
            self.assertEqual(problems, [])
            self.assertTrue(any("没有" in m for _, m in facts), facts)

    def test_loop_doctor_prints_it_and_exits_1(self):
        """The check reaches the command the author runs, not only the module: `loop doctor` reads ~/.claude/settings.json."""
        with TempDir() as root:
            t = Toolkit(root)
            run = t.running("run", t.c[1])
            home = Path.home()   # the throwaway HOME the tests run under (isolation.py)
            (home / ".claude").mkdir(exist_ok=True)
            (home / ".claude" / "settings.json").write_text(t.settings(run).read_text(), encoding="utf-8")
            try:
                repo = make_repo(Path(root) / "m", [({"drafts/DRAFT-v1.md": draft_md("T", "One. Two.", ["I one. I two."])}, "v1", 1_700_000_000)])
                projects = make_transcripts(Path(root) / "m", repo, "main", [{"type": "user", "timestamp": "2026-01-01T00:00:00Z", "origin": {"kind": "human"}, "message": {"role": "user", "content": "hi"}}])
                ws = workspace(Path(root) / "m", repo, "main", projects=projects)
                out = io.StringIO()
                with redirect_stdout(out):
                    rc = cli.main(["doctor", str(ws)])
                self.assertEqual(rc, 1, out.getvalue())
                self.assertIn("2 个补丁", out.getvalue())
            finally:
                (home / ".claude" / "settings.json").unlink()


if __name__ == "__main__":
    unittest.main()
