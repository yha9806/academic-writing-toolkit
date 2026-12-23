#!/usr/bin/env python3
"""Source installer regression tests. All writes use temporary directories."""
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import textwrap
import unittest
from unittest.mock import patch

import yaml

SPEC = importlib.util.spec_from_file_location("awt_installer", Path(__file__).with_name("install-codex-skills.py"))
installer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(installer)


class InstallerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        installer.check_node()
        installer.check_runtime(sys.executable)

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="awt-global-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve() / "user space 文本"
        self.root.mkdir()
        self.dest = self.root / "skills"
        self.python = Path(sys.executable).absolute()

    def install(self, replace=False, smoke=False):
        # The Node preflight is exercised once in setUpClass. Transaction tests
        # isolate disk behavior; separate tests run every real installed helper.
        with patch.object(installer, "check_node"), patch.object(installer, "smoke", wraps=installer.smoke if smoke else None):
            return installer.install(installer.SOURCE, self.dest, self.python, replace)

    def test_fresh_install_runs_bundled_helpers_from_unrelated_directory(self):
        result = self.install(smoke=True)
        self.assertEqual(result["status"], "installed")
        self.assertEqual(sorted(p.name for p in self.dest.iterdir()), sorted(installer.NAMES))
        previous = os.getcwd()
        try:
            os.chdir(self.root)
            installer.verify(self.dest, installer.read_receipt(installer.state_dir(self.dest)))
        finally:
            os.chdir(previous)
        for name in installer.NAMES:
            text = (self.dest / name / "SKILL.md").read_text(encoding="utf-8")
            front = yaml.safe_load(text.split("---", 2)[1])
            self.assertEqual(front["name"], name)
            self.assertNotIn("disable-model-invocation", front)

    def user_invoked_only(self):
        """The skills whose source says only the user may start them."""
        names = [name for name in installer.NAMES
                 if "\ndisable-model-invocation: true\n" in
                 (installer.SOURCE / ".claude/skills" / name / "SKILL.md").read_text(encoding="utf-8")]
        self.assertIn("export", names)
        self.assertGreaterEqual(len(names), 2, "one skill cannot show that the rule is not tied to a name")
        return names

    def test_every_user_invoked_skill_keeps_its_policy_in_codex_form(self):
        # The conversion was written for `export` by name, so the second skill
        # to carry the flag stopped the whole install (2026-12-23).
        self.install()
        for name in self.user_invoked_only():
            with self.subTest(skill=name):
                policy = yaml.safe_load((self.dest / name / "agents/openai.yaml").read_text(encoding="utf-8"))
                self.assertIs(policy["policy"]["allow_implicit_invocation"], False)
        self.assertFalse((self.dest / "audit/agents/openai.yaml").exists(), "a skill without the flag gets no policy")

    def test_a_claude_code_destination_keeps_the_flag_it_reads(self):
        # Claude Code does not read agents/openai.yaml, so converting there
        # let the model start a skill the source reserves for the user.
        self.dest = self.root / ".claude/skills"
        self.install()
        for name in self.user_invoked_only():
            with self.subTest(skill=name):
                front = yaml.safe_load((self.dest / name / "SKILL.md").read_text(encoding="utf-8").split("---", 2)[1])
                self.assertIs(front["disable-model-invocation"], True)
                self.assertFalse((self.dest / name / "agents/openai.yaml").exists())

    def test_a_receipt_from_a_catalogue_with_another_skill_can_be_updated(self):
        # Ten skills were installed from a branch; main has nine. The receipt
        # was refused as unrecognised, so that machine could not be updated.
        first = self.install()
        path = Path(first["receipt"])
        installer.write_text(self.dest / "tenth-skill/SKILL.md", "From another branch")
        receipt = json.loads(path.read_text(encoding="utf-8"))
        receipt["files"]["tenth-skill"] = installer.manifest(self.dest / "tenth-skill")
        del receipt["files"]["note"]
        installer.write_json(path, receipt)
        with self.assertRaisesRegex(installer.InstallError, "note.*replace-existing"):
            self.install()
        result = self.install(replace=True)
        self.assertEqual(result["leftInPlace"], ["tenth-skill"])
        self.assertEqual((self.dest / "tenth-skill/SKILL.md").read_text(), "From another branch")
        self.assertEqual(sorted(installer.read_receipt(path.parent)["files"]), sorted(installer.NAMES))

    def test_a_receipt_of_another_owner_or_shape_is_still_refused(self):
        path = Path(self.install()["receipt"])
        good = json.loads(path.read_text(encoding="utf-8"))
        for change in ({"owner": "someone/else"}, {"schemaVersion": 2}, {"files": {}}, {"files": ["audit"]}):
            with self.subTest(change=change):
                installer.write_json(path, dict(good, **change))
                with self.assertRaisesRegex(installer.InstallError, "Unrecognised"):
                    installer.read_receipt(path.parent)

    def test_update_preserves_old_bytes_ui_assets_and_other_skills(self):
        installer.write_text(self.dest / "audit/SKILL.md", "Original locally installed audit")
        installer.write_text(self.dest / "audit/agents/openai.yaml", 'interface:\n  display_name: "My audit"\npolicy:\n  allow_implicit_invocation: false\n')
        installer.write_text(self.dest / "audit/assets/icon.svg", "<svg/>")
        installer.write_text(self.dest / "export/agents/openai.yaml", 'interface:\n  display_name: "Export UI"\ndependencies:\n  tools: []\npolicy:\n  allow_implicit_invocation: false\n')
        installer.write_text(self.dest / "another-skill/SKILL.md", "Unrelated personal skill")
        before = installer.snapshot(self.dest)
        result = self.install(replace=True)
        backup = Path(result["backup"])
        for name in ("audit", "export"):
            self.assertEqual(installer.manifest(backup / name), before[name])
        self.assertEqual((self.dest / "another-skill/SKILL.md").read_text(), "Unrelated personal skill")
        self.assertEqual((self.dest / "audit/assets/icon.svg").read_text(), "<svg/>")
        audit_ui = yaml.safe_load((self.dest / "audit/agents/openai.yaml").read_text())
        self.assertEqual(audit_ui["interface"]["display_name"], "My audit")
        self.assertFalse(audit_ui["policy"]["allow_implicit_invocation"])
        export_ui = yaml.safe_load((self.dest / "export/agents/openai.yaml").read_text())
        self.assertEqual(export_ui["interface"]["display_name"], "Export UI")
        self.assertEqual(export_ui["dependencies"], {"tools": []})

    def test_exporter_handles_unicode_paths_with_legacy_stdout_encoding(self):
        source = installer.SOURCE / ".claude/skills/export/scripts/convert_to_docx.py"
        installer.write_text(self.root / "chapters/ch01.md", "# Fixture\n\nUnicode path export fixture.\n")
        code = (
            "import runpy,sys; "
            "sys.stdout.reconfigure(encoding='cp1252',errors='strict'); "
            "sys.stderr.reconfigure(encoding='cp1252',errors='strict'); "
            "sys.argv=sys.argv[1:]; runpy.run_path(sys.argv[0],run_name='__main__')"
        )
        output = installer.run([self.python, "-I", "-c", code, source,
                                "--base-dir", self.root, "--output-dir", self.root / "output", "--scope", "chapters"])
        self.assertIn("文本", output)
        self.assertTrue(list((self.root / "output").rglob("*.docx")))
        self.assertTrue(list((self.root / "output").glob("*.zip")))

    @unittest.skipUnless(os.name == "nt", "executes the documented commands in Windows PowerShell")
    def test_installed_export_and_map_examples_run_in_powershell(self):
        self.install()
        installer.write_text(self.root / "chapters/ch01.md", "# Fixture\n\nPortable skill example.\n")
        export = (self.dest / "export/SKILL.md").read_text(encoding="utf-8")
        block = re.search(r"2\. \*\*Run the conversion script\.\*\*\s*```\w*\n(.*?)```", export, re.S)
        self.assertIsNotNone(block, "the actual export example must be exercised")
        command = textwrap.dedent(block.group(1)).strip()
        for key, value in {"python": self.python, "skill_dir": self.dest / "export", "project_root": self.root, "scope": "chapters", "lang_filter": "all"}.items():
            command = command.replace("{" + key + "}", str(value))
        powershell = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
        script = self.root / "check-example.ps1"
        # PowerShell 5.1 needs the BOM to read non-ASCII paths in a script file.
        script.write_text("$ErrorActionPreference = 'Stop'\n& " + command + "\nexit $LASTEXITCODE\n", encoding="utf-8-sig")
        result = subprocess.run([str(powershell), "-NoProfile", "-NonInteractive", "-File", str(script)], cwd=self.root, capture_output=True, text=True, encoding="utf-8", errors="replace")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(list((self.root / "final_output").rglob("*.docx"))), 1)

        text = (self.dest / "map/SKILL.md").read_text(encoding="utf-8")
        match = re.search(r'`(node "\{skill_dir\}/scripts/count-words\.mjs"[^`]+)`', text)
        self.assertIsNotNone(match, "map must call its installed helper")
        command = match.group(1).replace("{skill_dir}", str(self.dest / "map"))
        script.write_text("$ErrorActionPreference = 'Stop'\n" + command + "\nexit $LASTEXITCODE\n", encoding="utf-8-sig")
        result = subprocess.run([str(powershell), "-NoProfile", "-NonInteractive", "-File", str(script)], cwd=self.root, capture_output=True, text=True, encoding="utf-8", errors="replace")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(json.loads(result.stdout)["total"], 5)

    def test_unmanaged_collision_is_refused_before_any_replacement(self):
        installer.write_text(self.dest / "audit/SKILL.md", "A different audit skill")
        before = installer.snapshot(self.dest)
        with self.assertRaisesRegex(installer.InstallError, "replace-existing"):
            self.install()
        self.assertEqual(installer.snapshot(self.dest), before)

    def test_repeat_install_is_unchanged_and_local_edits_need_explicit_replacement(self):
        result = self.install()
        receipt = Path(result["receipt"]).read_bytes()
        file = self.dest / "note/SKILL.md"
        original_stat = file.stat().st_mtime_ns
        again = self.install()
        self.assertEqual(again["status"], "unchanged")
        self.assertEqual(file.stat().st_mtime_ns, original_stat)
        self.assertEqual(Path(result["receipt"]).read_bytes(), receipt)
        with file.open("a", encoding="utf-8") as handle:
            handle.write("\nA personal change.\n")
        before = installer.snapshot(self.dest)
        with self.assertRaisesRegex(installer.InstallError, "replace-existing"):
            self.install()
        updated = self.install(replace=True)
        self.assertEqual(installer.manifest(Path(updated["backup"]) / "note"), before["note"])
        self.assertEqual((Path(updated["backup"]).parent / "previous-installation.json").read_bytes(), receipt)

    def test_mid_promotion_failure_rolls_back_all_nine_and_keeps_previous_receipt(self):
        result = self.install()
        installer.write_text(self.dest / "note/extra.txt", "Keep this local file")
        before = installer.snapshot(self.dest)
        old_receipt = Path(result["receipt"]).read_bytes()
        original = Path.rename

        def fail_midway(path, target):
            if path.parent.name == "staged" and path.name == "map":
                raise OSError("simulated write failure during promotion")
            return original(path, target)

        with patch.object(Path, "rename", fail_midway):
            with self.assertRaisesRegex(OSError, "simulated write failure"):
                self.install(replace=True)
        self.assertEqual(installer.snapshot(self.dest), before)
        self.assertEqual(Path(result["receipt"]).read_bytes(), old_receipt)
        self.assertFalse((installer.state_dir(self.dest) / "install.lock").exists())

    def test_late_receipt_failure_also_rolls_back(self):
        result = self.install()
        installer.write_text(self.dest / "note/extra.txt", "Preserve")
        before = installer.snapshot(self.dest)
        with patch.object(installer.os, "replace", side_effect=OSError("receipt write failed")):
            with self.assertRaisesRegex(OSError, "receipt write failed"):
                self.install(replace=True)
        self.assertEqual(installer.snapshot(self.dest), before)
        installer.read_receipt(installer.state_dir(self.dest))
        self.assertTrue(Path(result["receipt"]).is_file())

    def test_concurrent_install_is_refused_without_touching_skills(self):
        with installer.install_lock(installer.state_dir(self.dest)):
            with self.assertRaisesRegex(installer.InstallError, "Another install"):
                self.install()
        self.assertFalse(self.dest.exists())

    def test_failed_build_and_missing_runtime_leave_existing_skills_intact(self):
        installer.write_text(self.dest / "audit/SKILL.md", "Keep old content")
        before = installer.snapshot(self.dest)
        for function in ("check_node", "check_runtime"):
            with self.subTest(function=function), patch.object(installer, function, side_effect=installer.InstallError("preflight failed")):
                with self.assertRaisesRegex(installer.InstallError, "preflight failed"):
                    installer.install(installer.SOURCE, self.dest, self.python, True)
            self.assertEqual(installer.snapshot(self.dest), before)

    def test_failed_staged_helper_check_leaves_existing_skills_intact(self):
        installer.write_text(self.dest / "audit/SKILL.md", "Keep old content")
        before = installer.snapshot(self.dest)
        with patch.object(installer, "check_node"), patch.object(installer, "smoke", side_effect=installer.InstallError("helper failed")):
            with self.assertRaisesRegex(installer.InstallError, "helper failed"):
                installer.install(installer.SOURCE, self.dest, self.python, True)
        self.assertEqual(installer.snapshot(self.dest), before)

    def test_node_preflight_reports_missing_executable(self):
        with patch.object(installer.shutil, "which", return_value=None):
            with self.assertRaisesRegex(installer.InstallError, "Node.js"):
                installer.check_node()

    def test_dry_run_writes_nothing_even_with_install_deps(self):
        before = sorted(self.root.iterdir())
        result = subprocess.run([sys.executable, str(installer.SOURCE / "scripts/install-codex-skills.py"),
                                 "--dest", str(self.dest), "--dry-run", "--install-deps"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        # Derived, not hardcoded: this was 9, and retiring one skill turned it
        # red without the skill's name appearing anywhere near it. The floor
        # keeps an empty source tree from satisfying both sides.
        shipped = sorted(p.name for p in (installer.SOURCE / ".claude/skills").iterdir() if p.is_dir())
        self.assertGreaterEqual(len(shipped), 5, shipped)
        self.assertEqual(sorted(json.loads(result.stdout)["skills"]), shipped)
        self.assertEqual(sorted(self.root.iterdir()), before)

    def test_linked_or_junction_skill_is_refused_without_touching_target(self):
        actual = self.root / "shared-plugin"
        installer.write_text(actual / "SKILL.md", "External plugin must not change")
        self.dest.mkdir()
        link = self.dest / "audit"
        if os.name == "nt":
            # Native PowerShell creates an ordinary NTFS junction without
            # requiring Developer Mode or exposing paths to shell expansion.
            env = dict(os.environ, AWT_TEST_LINK=str(link), AWT_TEST_TARGET=str(actual))
            subprocess.run(["powershell", "-NoProfile", "-Command", "New-Item -ItemType Junction -Path $env:AWT_TEST_LINK -Target $env:AWT_TEST_TARGET | Out-Null"], env=env, check=True)
        else:
            link.symlink_to(actual, target_is_directory=True)
        self.addCleanup(lambda: os.rmdir(link) if os.name == "nt" else link.unlink())
        with self.assertRaisesRegex(installer.InstallError, "symlink/junction"):
            self.install(replace=True)
        self.assertEqual((actual / "SKILL.md").read_text(), "External plugin must not change")

    @unittest.skipIf(os.name == "nt", "symlink privileges are not required by Windows installer")
    def test_dangling_link_is_also_refused(self):
        self.dest.mkdir()
        link = self.dest / "audit"
        link.symlink_to(self.root / "absent", target_is_directory=True)
        with self.assertRaisesRegex(installer.InstallError, "symlink/junction"):
            self.install(replace=True)


class ReviewFollowUpTests(unittest.TestCase):
    """Gates for the two should-fix findings from the #44 review."""

    @unittest.skipIf(os.name == "nt", "symlink privileges are not required by Windows installer")
    def test_a_symlinked_ancestor_of_the_destination_does_not_block_install(self):
        # plain_path walked every parent up to "/", so a destination reached
        # through a link — a dotfiles-managed ~/.agents, a relocated home, or
        # anything under macOS's /var — was refused in every mode, --dry-run
        # included, naming a path the user did not choose and cannot change.
        # The protection that matters is against writing *through* a link
        # inside the managed tree, which the per-entry checks already give.
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            real = root / "elsewhere" / "skills"
            real.mkdir(parents=True)
            (root / "home").mkdir()
            link = root / "home" / "skills"
            link.symlink_to(real, target_is_directory=True)
            installer.plain_path(link / "inner", stop=link)   # must not raise

    @unittest.skipIf(os.name == "nt", "symlink privileges are not required by Windows installer")
    def test_a_link_inside_the_managed_tree_is_still_refused(self):
        # The control: the check that was worth having still catches what it
        # was for. Without this the fix above could pass by doing nothing.
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            (root / "real").mkdir()
            (root / "dest").mkdir()
            linked = root / "dest" / "audit"
            linked.symlink_to(root / "real", target_is_directory=True)
            with self.assertRaises(installer.InstallError):
                installer.plain_path(linked / "SKILL.md", stop=root / "dest")

    def test_a_rewrite_that_matches_nothing_is_refused(self):
        # A no-op str.replace is indistinguishable from a successful one, so an
        # ordinary upstream reword shipped an unrunnable command while the
        # staged smoke test and --verify both reported success.
        # The current form with one extra space — exactly how an upstream
        # reword slips past a literal pattern.
        reworded = "Run `python3  .claude/skills/audit/scripts/audit-claim-positioning.py --json`.\n"
        with self.assertRaises(installer.InstallError):
            installer.rewrite_helper_commands(reworded, "audit")

    def test_a_rewrite_that_matches_is_applied(self):
        text = "Run `python3 .claude/skills/audit/scripts/audit-claim-positioning.py --json`.\n"
        out = installer.rewrite_helper_commands(text, "audit")
        self.assertIn("{skill_dir}/scripts/audit-claim-positioning.py", out)
        self.assertNotIn("python3 scripts/", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
