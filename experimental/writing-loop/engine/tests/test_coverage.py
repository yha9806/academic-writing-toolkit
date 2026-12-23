"""Coverage: a check's status follows the draft, and nothing that did not look at the current draft is green."""
import datetime as dt
import json
import sys
import unittest
from pathlib import Path

from loop import catalogue as K
from loop import config as C
from loop import coverage as V
from loop import history as H
from loop import targets as TG

from fixtures import TempDir, git, make_repo, workspace

MAIN = r"""\documentclass{article}
\begin{document}
\begin{abstract}
We audit a bridge survey. Its gauges read 12 points.
\end{abstract}
\input{sections/01_intro}
\end{document}
"""
INTRO = r"""\section{Introduction}\label{sec:intro}
Bridges fail slowly~\cite{smith2020}. Nobody watches them.

Inspections are rare.
"""
BIB = "@article{smith2020, title={Slow}, author={Smith, A.}, year={2020}, journal={J}}\n"
RULES = [{"match": r"^Abstract$", "prefix": "A", "kind": "prose", "flat": True},
         {"match": r"^Introduction$", "prefix": "I", "kind": "prose"}]

# A throwaway check: prints how many sentences it can see and exits with the code written in CODE, or sleeps.
PROBE = r"""
import json, pathlib, sys, time
code = pathlib.Path(sys.argv[1]).read_text().strip()
if code == "sleep":
    time.sleep(5)
tex = "".join(p.read_text() for p in pathlib.Path(".").rglob("*.tex"))
print(json.dumps({"issues": ["x"] * tex.count("~\\cite")}))
sys.exit(int(code))
"""


def probe_check(root, scope="cite", formats=("latex",), needs=(), inputs=None, instead=None):
    script = Path(root) / "probe.py"
    script.write_text(PROBE, encoding="utf-8")
    code = Path(root) / "code.txt"
    if not code.exists():
        code.write_text("0", encoding="utf-8")
    return {"id": "probe", "name": "探针", "kind": "script", "scripts": [str(script)], "formats": list(formats),
            "instead": instead or {}, "scope": {"kind": scope}, "needs": list(needs),
            "inputs": inputs or (lambda cfg: {}), "outside": lambda cfg: [],
            "argv": lambda ctx: [sys.executable, str(script), str(code)]}


def setup(root, extra_commits=()):
    commits = [({"main.tex": MAIN, "sections/01_intro.tex": INTRO, "references.bib": BIB}, "v1", 1_700_000_000)]
    commits += list(extra_commits)
    repo = make_repo(root, commits)
    ws = workspace(root, repo, "main", glob=["main.tex", "sections/01_intro.tex"])
    cfg = C.load(ws)
    cfg["draft"]["format"] = "latex"
    cfg["draft"]["sections"] = RULES
    cfg["genre"] = "note"
    C.save(ws, cfg)
    reindex(ws)
    return repo, ws


def reindex(ws):
    """What `loop update` leaves on disk, reduced to the one file coverage reads."""
    cfg = C.load(ws)
    vs = H.load_versions(cfg)
    H.assign_ids(vs)
    head = git(cfg["repo"], "rev-parse", "HEAD")
    (Path(ws) / "index" / "sentences.json").write_text(json.dumps({"head": head, "versions": vs}), encoding="utf-8")


def commit(repo, files, msg, t):
    for path, txt in files.items():
        (repo / path).write_text(txt, encoding="utf-8")
        git(repo, "add", path)
    d = f"@{t} +0000"
    git(repo, "commit", "-q", "-m", msg, env={"GIT_AUTHOR_DATE": d, "GIT_COMMITTER_DATE": d})


class Probe:
    """Put a probe check in the catalogue for the duration of a test."""

    def __init__(self, check):
        self.check = check

    def __enter__(self):
        self.saved = list(K.CHECKS)
        K.CHECKS[:] = [self.check]
        return self.check

    def __exit__(self, *exc):
        K.CHECKS[:] = self.saved


def status(summary, cid="probe"):
    return next(r for r in summary["rows"] if r["id"] == cid)


class StalenessTest(unittest.TestCase):
    def test_never_run_then_run_then_up_to_date(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root)):
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.NEVER)
                s = V.compute(cfg, ws, do_run=True)
                self.assertEqual(s["ran"], ["probe"])
                self.assertEqual(status(s)["status"], V.OK)
                self.assertEqual(status(s)["result"], "1 条")
                self.assertEqual(V.compute(cfg, ws, do_run=True)["ran"], [], "an up-to-date check is not re-run")

    def test_an_edited_sentence_in_scope_makes_it_stale_and_one_outside_does_not(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root, scope="cite")):
                V.compute(cfg, ws, do_run=True)
                commit(repo, {"sections/01_intro.tex": INTRO.replace("Inspections are rare.", "Inspections are very rare.")},
                       "outside scope", 1_700_000_100)
                reindex(ws)
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.OK)
                commit(repo, {"sections/01_intro.tex": INTRO.replace("fail slowly", "fail quietly")}, "in scope",
                       1_700_000_200)
                reindex(ws)
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.STALE)
                self.assertEqual(r["changed"], 1)
                self.assertIn("句子", r["detail"])

    def test_the_sections_scope_follows_subsections_and_nothing_else(self):
        self.assertTrue(V.in_sections("Wa", ["W"]))
        self.assertTrue(V.in_sections("I", ["A", "I"]))
        self.assertFalse(V.in_sections("X", ["R"]))
        self.assertFalse(V.in_sections("Ia2", ["I"]))

    def test_a_changed_input_file_makes_it_stale(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root, scope="none", inputs=lambda c: {"bib": "references.bib"})):
                V.compute(cfg, ws, do_run=True)
                commit(repo, {"references.bib": BIB + "@misc{x, title={X}, year={2021}}\n"}, "bib", 1_700_000_100)
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.STALE)
                self.assertIn("输入 bib", r["detail"])

    def test_a_changed_check_script_makes_it_stale(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            chk = probe_check(root)
            with Probe(chk):
                V.compute(cfg, ws, do_run=True)
                Path(chk["scripts"][0]).write_text(PROBE + "\n# a new version\n", encoding="utf-8")
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.STALE)
                self.assertIn("检查脚本本身改过", r["detail"])


class NeverGreenTest(unittest.TestCase):
    """Every way a check can fail to look at the draft is shown as itself, never as 最新."""

    def test_a_format_the_check_cannot_read(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root, formats=("markdown",), instead={"latex": None})):
                r = status(V.compute(cfg, ws, do_run=True))
                self.assertEqual(r["status"], V.NOT_APPLICABLE)
                self.assertIn("没有别的检查替它", r["detail"])
                s = V.load_summary(ws)
                self.assertEqual(V.attention(s), [], "a toolkit gap is not a task for this turn")
                self.assertEqual([r["id"] for r in V.gaps(s)], ["probe"], "but it is listed as a gap")
                self.assertIn("AWT 读不了这种稿件", V.table(s, ws))
                self.assertIsNone(V.reminder_line(s, ws), "and it stays out of the per-turn line")
            with Probe(probe_check(root, formats=("markdown",), instead={"latex": "claim-ledger"})):
                s = V.compute(cfg, ws)
                self.assertEqual(status(s)["status"], V.NOT_APPLICABLE)
                self.assertEqual(V.attention(s), [], "a format covered by another check is a decision, not a gap")
                self.assertEqual(V.gaps(s), [])

    def test_a_missing_prerequisite(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root, needs=("inputs.number_ledger",))):
                r = status(V.compute(cfg, ws, do_run=True))
                self.assertEqual(r["status"], V.MISSING)
                self.assertIn("inputs.number_ledger", r["detail"])

    def test_an_input_configured_but_absent_at_head_is_a_failure_not_a_pass(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root, scope="none", inputs=lambda c: {"bib": "nope.bib"})):
                r = status(V.compute(cfg, ws, do_run=True))
                self.assertEqual(r["status"], V.FAILED)
                self.assertIn("nope.bib", r["detail"])

    def test_a_waiver_is_shown_with_its_reason(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            cfg["waive"] = {"probe": "the agent wrote this"}
            with Probe(probe_check(root)):
                s = V.compute(cfg, ws, do_run=True)
                self.assertEqual(status(s)["status"], V.OK, "a waiver in config.json is not the author's and does nothing")
                self.assertIn("config.json 里的豁免不生效", V.reminder_line(s, ws))
                (Path(ws) / "human" / "waivers.json").write_text(json.dumps({"probe": "作者：这篇不做"}), encoding="utf-8")
                s = V.compute(cfg, ws, do_run=True)
                self.assertEqual(status(s)["status"], V.WAIVED)
                self.assertIn("已豁免 探针", V.reminder_line(s, ws), "a waiver is said every turn")

    def test_exit_2_is_a_failure(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            chk = probe_check(root)
            (Path(root) / "code.txt").write_text("2", encoding="utf-8")
            with Probe(chk):
                r = status(V.compute(cfg, ws, do_run=True))
                self.assertEqual(r["status"], V.FAILED)
                self.assertIn("退出码 2", r["detail"])

    def test_exit_1_without_a_result_is_a_crash_not_a_finding(self):
        # A traceback, or an error line such as a malformed ledger's, also exits 1. Only a check that printed its
        # result has findings; one that printed none examined nothing and must not turn green.
        for out, code in (("Traceback (most recent call last):\n  boom", 1), ("LEDGER_COLUMNS: expected five", 1),
                          ("done", 0)):
            self.assertEqual(V.interpret("x", code, out, "")[0], "failed", out)
        self.assertEqual(V.interpret("x", 1, '{"issues": ["a"]}', "")[0], "findings")
        self.assertEqual(V.interpret("x", 0, '{"issues": []}', "")[0], "ok")

    def test_a_notes_lint_result_is_summarised_by_file_not_by_its_first_line(self):
        out = '{\n  "a_NOTES.md": [],\n  "b_NOTES.md": [{"severity": "warning", "code": "evidence-status-missing"}]\n}'
        self.assertEqual(V.interpret("notes-lint", 0, out, ""), ("ok", "2 份笔记，错 0、提示 1"))

    def test_a_style_run_that_never_computed_per_section_rates_says_so(self):
        # The fingerprint script leaves per-section rates uncomputed when its target is a directory, and says the
        # absence is a hole in the reading. The summary used to show only 「越界 0 项」, so a whole-paper average in
        # range read as clean while single sections could be far outside it.
        hole = ('{"outliers": [], "per_section_cv": null, "per_section_note": "NOT COMPUTED: per-section rates need a '
                'single .tex or .md target and --target is a directory."}')
        verdict, summary = V.interpret("fingerprint-venue", 0, hole, "")
        self.assertEqual(verdict, "ok", "the whole-paper average still decides the verdict")
        self.assertIn("逐节没算", summary)
        done = '{"outliers": [], "per_section_cv": {"hedge_per_1k": 0.4}, "per_section_note": null}'
        self.assertNotIn("逐节没算", V.interpret("fingerprint-venue", 0, done, "")[1])

    def test_a_style_run_whose_draft_and_baseline_were_read_differently_says_so(self):
        # The fingerprint reports pipeline_mismatch when the draft is read one way (markup stripped) and the baseline
        # another (PDFs as printed): every percentile then compares two readings, not two documents. The loop line
        # used to show only 「越界 N 项」, which reads the same either way.
        run = ('{"outliers": ["hedge_per_1k"], "pipeline_mismatch": true, "target_pipeline": ["markup-stripped"], '
               '"baseline_pipeline_mix": {"pdf-as-printed": 12}, "pipeline_note": "target and baseline differ"}')
        verdict, summary = V.interpret("fingerprint-venue", 1, run, "")
        self.assertEqual(verdict, "findings")
        self.assertTrue(summary.startswith("越界 1 项"), summary)
        self.assertIn("读法不同（稿件 markup-stripped，对照 pdf-as-printed）", summary)
        self.assertIn("百分位比的是两种读法", summary)
        same = '{"outliers": [], "pipeline_mismatch": false, "target_pipeline": ["pdf-as-printed"]}'
        self.assertNotIn("读法", V.interpret("fingerprint-venue", 0, same, "")[1])

    def test_the_densest_section_of_the_structure_run_is_named_as_description(self):
        run = ('{"outliers": ["sub_per_comma"], "per_file": {"sections/03_background.tex": {"short": false}, '
               '"sections/02_method.tex": {"short": false}, "sections/04_stub.tex": {"short": true}}, '
               '"densest": {"metric": "sub_per_comma", "file": "sections/03_background.tex", "value": 0.57}}')
        summary = V.interpret("structure-venue", 1, run, "")[1]
        self.assertIn("逐节 3 个文件", summary)
        self.assertIn("从句/逗号最高 sections/03_background.tex（0.57，只作描述）", summary)

    def test_both_style_checks_ask_for_per_section_rates(self):
        # The loop runs the fingerprint on a directory; without --per-file no section is ever measured alone.
        ctx = {"cfg": {"target": {"venue_corpus": {"dir": "/corpus"}}, "inputs": {"literature": "/lit"}}}
        for cid in ("fingerprint-venue", "fingerprint-bibliography"):
            self.assertIn("--per-file", K.by_id(cid)["argv"](ctx), cid)

    def test_a_per_section_peak_in_a_plain_section_is_named(self):
        # With --per-file the script names the section where each device peaks. A peak in a section that should be
        # plain (methods, limitations) is the backwards shape and is said; one in the discussion is not a finding.
        run = ('{"outliers": [], "per_section_cv": {"contrast_per_1k": 1.2}, "per_section_note": null, '
               '"per_file": {"02_method.tex": {}, "05_discussion.tex": {}, "06_note.tex": {"short": true}}, '
               '"peaks": {"contrast_per_1k": {"file": "02_method.tex", "role": "method", "verdict": "backwards"}, '
               '"semicolon_per_1k": {"file": "05_discussion.tex", "role": "discussion", "verdict": "ok"}}}')
        verdict, summary = V.interpret("fingerprint-venue", 0, run, "")
        self.assertEqual(verdict, "ok")
        self.assertIn("对比句式峰值在 02_method.tex（方法节，反了）", summary)
        self.assertNotIn("分号", summary, "a peak where the voice belongs is not a finding")
        self.assertIn("逐节 3 个文件", summary)
        self.assertNotIn("逐节没算", summary)

    def test_a_timeout_is_a_failure(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            chk = probe_check(root)
            (Path(root) / "code.txt").write_text("sleep", encoding="utf-8")
            with Probe(chk):
                rec = V.run(chk, cfg, ws, git(repo, "rev-parse", "HEAD"), V.current_sentences(ws)[0], timeout=1)
                self.assertEqual(rec["verdict"], "failed")
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.FAILED)

    def test_no_index_means_nothing_is_up_to_date(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            (Path(ws) / "index" / "sentences.json").unlink()
            with Probe(probe_check(root)):
                s = V.compute(cfg, ws, do_run=True)
                self.assertEqual(status(s)["status"], V.NEVER)
                self.assertEqual(s["ran"], [])

    def test_a_failed_check_is_rerun_only_when_something_changed(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            (Path(root) / "code.txt").write_text("2", encoding="utf-8")
            with Probe(probe_check(root)):
                self.assertEqual(V.compute(cfg, ws, do_run=True)["ran"], ["probe"])
                self.assertEqual(V.compute(cfg, ws, do_run=True)["ran"], [])
                commit(repo, {"sections/01_intro.tex": INTRO.replace("fail slowly", "fail quietly")}, "c", 1_700_000_100)
                reindex(ws)
                self.assertEqual(V.compute(cfg, ws, do_run=True)["ran"], ["probe"])


class GrillTest(unittest.TestCase):
    """Each false green the 2026-09-21 review reproduced, kept as a test."""

    def test_a_glob_draft_is_checked_on_the_one_file_the_index_tracks(self):
        with TempDir() as root:
            repo = make_repo(root, [({"drafts/DRAFT-v1.md": "# Draft\n\n## Abstract\n\nOld one.\n",
                                      "drafts/DRAFT-v2.md": "# Draft\n\n## Abstract\n\nNew one.\n"}, "v", 1_700_000_000)])
            ws = workspace(root, repo, "main")
            cfg = C.load(ws)
            self.assertEqual(V.draft_files(cfg, git(repo, "rev-parse", "HEAD")), ["drafts/DRAFT-v2.md"])

    def test_text_the_index_does_not_see_still_makes_a_whole_text_check_stale(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root, scope="all")):
                V.compute(cfg, ws, do_run=True)
                commit(repo, {"main.tex": MAIN.replace("\\documentclass{article}", "\\documentclass{article}\n\\keywords{Gauges}")},
                       "preamble", 1_700_000_100)
                reindex(ws)
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.STALE, r)
                self.assertIn("索引外的正文变了", r["detail"])

    def test_a_citation_in_an_unindexed_section_makes_a_citation_check_stale(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root, scope="cite")):
                V.compute(cfg, ws, do_run=True)
                commit(repo, {"sections/01_intro.tex": INTRO + "\n\\section{Methods}\nWe follow~\\cite{smith2020}.\n"},
                       "methods", 1_700_000_100)
                reindex(ws)
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.STALE)

    def test_reordering_paragraphs_makes_a_sections_check_stale(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            chk = probe_check(root, scope="sections")
            chk["scope"] = {"kind": "sections", "config": "target.readers.sections", "default": ["I"]}
            with Probe(chk):
                V.compute(cfg, ws, do_run=True)
                swapped = INTRO.replace("Bridges fail slowly~\\cite{smith2020}. Nobody watches them.\n\nInspections are rare.",
                                        "Inspections are rare.\n\nBridges fail slowly~\\cite{smith2020}. Nobody watches them.")
                self.assertNotEqual(swapped, INTRO)
                commit(repo, {"sections/01_intro.tex": swapped}, "swap", 1_700_000_100)
                reindex(ws)
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.STALE, r)

    def test_an_index_behind_head_and_a_summary_for_an_older_head_are_never_current(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root)):
                V.compute(cfg, ws, do_run=True)
                commit(repo, {"sections/01_intro.tex": INTRO.replace("Inspections", "Checks")}, "not indexed", 1_700_000_100)
                s = V.load_summary(ws, cfg)
                self.assertTrue(s.get("stale_head"))
                self.assertEqual(V.attention(s)[0]["id"], "_summary")
                self.assertNotEqual(V.todo_cell(s)["value"], "全部最新")
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.STALE)
                self.assertIn("索引建于", r["detail"])

    def test_a_summary_of_another_workspace_or_schema_is_not_trusted(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root)):
                s = V.compute(cfg, ws, do_run=True)
                path = Path(ws) / "cache" / "coverage" / "summary.json"
                self.assertIsNotNone(V.load_summary(ws, cfg), "the genuine summary is trusted")
                for bad in ({**s, "schema": 99}, {**s, "workspace": "someone-else"}, {**s, "rows": []},
                            {**s, "rows": [{"name": "x", "status": "fine"}]}):
                    path.write_text(json.dumps(bad, ensure_ascii=False), encoding="utf-8")
                    self.assertIsNone(V.load_summary(ws, cfg), bad.get("schema"))

    def test_a_waiver_does_not_hide_a_failure_and_the_cell_never_says_all_current_with_one(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            (Path(root) / "code.txt").write_text("2", encoding="utf-8")
            with Probe(probe_check(root)):
                V.compute(cfg, ws, do_run=True)
                (Path(ws) / "human" / "waivers.json").write_text(json.dumps({"probe": "不做"}), encoding="utf-8")
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.FAILED)
            with Probe(probe_check(root, formats=("markdown",), instead={"latex": None})):
                cell = V.todo_cell(V.compute(C.load(ws), ws))
                self.assertEqual((cell["value"], cell["text"]), ("缺口 1", "能跑的都查过当前稿"))

    def test_a_library_beside_the_script_makes_it_stale(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            fake = Path(root) / "awt"
            d = fake / ".claude" / "skills" / "probe" / "scripts"
            d.mkdir(parents=True)
            (d / "probe.py").write_text(PROBE, encoding="utf-8")
            (d / "lib.py").write_text("X = 1\n", encoding="utf-8")
            chk = probe_check(root)
            chk["scripts"] = ["probe/probe.py"]
            saved = K.ENGINE_ROOT
            K.ENGINE_ROOT = fake
            try:
                with Probe(chk):
                    V.compute(cfg, ws, do_run=True)
                    (d / "lib.py").write_text("X = 2\n", encoding="utf-8")
                    self.assertIn("检查脚本本身改过", status(V.compute(cfg, ws))["detail"])
            finally:
                K.ENGINE_ROOT = saved

    def test_a_same_size_change_in_a_corpus_is_a_different_corpus(self):
        with TempDir() as root:
            d = Path(root) / "corpus"
            d.mkdir()
            (d / "a.pdf").write_bytes(b"%PDF-aaaa")
            before = V.outside_hash(d)
            (d / "a.pdf").write_bytes(b"%PDF-bbbb")
            self.assertNotEqual(V.outside_hash(d), before)

    def test_an_unresolvable_ref_is_a_failure(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root)):
                V.compute(cfg, ws, do_run=True)
                cfg["ref"] = "no-such-branch"
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.FAILED)

    def test_a_config_key_the_check_reads_makes_it_stale_and_an_unrelated_one_does_not(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            chk = probe_check(root)
            chk["config_keys"] = ["inputs.literature_exclude"]
            with Probe(chk):
                V.compute(cfg, ws, do_run=True)
                cfg["inputs"] = {"number_ledger": "numbers.tsv"}
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.OK, "an unrelated key must not cost a re-run")
                cfg["inputs"]["literature_exclude"] = ["me*"]
                self.assertIn("工作区配置改过", status(V.compute(cfg, ws))["detail"])

    def test_files_submitted_with_the_draft_are_read_and_watched(self):
        with TempDir() as root:
            repo, ws = setup(root, extra_commits=[({"supplement.tex": "Supp one.\n"}, "supp", 1_700_000_050)])
            cfg = C.load(ws)
            cfg["inputs"] = {"also_checked": ["supplement.tex"]}
            with Probe(probe_check(root, scope="all")):
                V.compute(cfg, ws, do_run=True)
                commit(repo, {"supplement.tex": "Supp two.\n"}, "supp2", 1_700_000_100)
                reindex(ws)
                self.assertIn("输入 also0 变了", status(V.compute(cfg, ws))["detail"])


class ProjectCheckTest(unittest.TestCase):
    """A manuscript's own checks: declared in the workspace, keyed on the whole tree, slow ones run only when named."""

    def ws_with_check(self, root, code="0"):
        repo, ws = setup(root, extra_commits=[({"tools/check.py": "import sys, pathlib\n"
                                                "sys.exit(int(pathlib.Path('tools/code.txt').read_text()))\n",
                                                "tools/code.txt": code}, "tools", 1_700_000_050)])
        cfg = C.load(ws)
        cfg["project_checks"] = [{"id": "build", "name": "构建", "argv": [sys.executable, "tools/check.py"]}]
        return repo, ws, cfg

    def test_a_slow_project_check_runs_only_when_named_and_any_change_in_the_tree_makes_it_stale(self):
        with TempDir() as root:
            repo, ws, cfg = self.ws_with_check(root)
            s = V.compute(cfg, ws, do_run=True)
            self.assertNotIn("build", s["ran"], "auto is false by default: update does not start a slow build")
            self.assertEqual(status(s, "build")["status"], V.NEVER)
            self.assertIn("--only build", status(s, "build")["detail"])
            s = V.compute(cfg, ws, do_run=True, only={"build"})
            self.assertEqual((s["ran"], status(s, "build")["status"]), (["build"], V.OK), "named, it runs alone")
            commit(repo, {"tools/plot.txt": "new figure data"}, "fig", 1_700_000_100)
            reindex(ws)
            self.assertEqual(status(V.compute(cfg, ws), "build")["status"], V.STALE, "a figure is part of the build")

    def test_changing_a_project_checks_command_makes_its_old_result_stale(self):
        with TempDir() as root:
            repo, ws, cfg = self.ws_with_check(root, code="1")
            V.compute(cfg, ws, do_run=True, only={"build"})
            cfg["project_checks"][0]["argv"] = [sys.executable, "-c", "pass"]
            r = status(V.compute(cfg, ws), "build")
            self.assertTrue(r.get("due"), "a failed result under an old command must be re-run")
            s = V.compute(cfg, ws, do_run=True, only={"build"})
            self.assertEqual(status(s, "build")["status"], V.OK)

    def test_a_project_check_that_exits_non_zero_is_a_failure(self):
        with TempDir() as root:
            repo, ws, cfg = self.ws_with_check(root, code="1")
            s = V.compute(cfg, ws, do_run=True, only={"build"})
            self.assertEqual(status(s, "build")["status"], V.FAILED)


class Grill2Test(unittest.TestCase):
    """Each problem the second review (2026-09-22) reproduced, kept as a test."""

    def test_a_citation_check_reads_the_notes_and_a_run_that_read_none_fails(self):
        with TempDir() as root:
            repo, ws = setup(root, extra_commits=[({"literature/reading_notes/Smith_2020_NOTES.md": "notes\n"},
                                                   "notes", 1_700_000_050)])
            cfg = C.load(ws)
            chk = probe_check(root, scope="none")
            chk["optional"] = lambda c: {"literature": "literature"}
            chk["argv"] = lambda ctx: [sys.executable, "-c", "import json,pathlib;print(json.dumps({'issues': "
                                       "[str(p) for p in pathlib.Path('literature').rglob('*.md')]}))"]
            with Probe(chk):
                self.assertEqual(status(V.compute(cfg, ws, do_run=True))["result"], "1 条", "the notes were archived")
                commit(repo, {"literature/reading_notes/Smith_2020_NOTES.md": "more notes\n"}, "n2", 1_700_000_100)
                reindex(ws)
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.STALE, "a changed note makes it stale")
                self.assertIn("输入 ?literature 变了", r["detail"])
        self.assertEqual(V.interpret("citation-fidelity", 0, '{"citations_checked": 3, "notes_sources_indexed": 0}',
                                     "")[0], "failed")

    def test_a_markdown_citation_check_watches_the_whole_text(self):
        with TempDir() as root:
            repo = make_repo(root, [({"drafts/DRAFT-v1.md": "# D\n\n## Abstract\n\nPlain text here.\n"}, "v1", 1_700_000_000)])
            ws = workspace(root, repo, "main")
            reindex(ws)
            cfg = C.load(ws)
            with Probe(probe_check(root, scope="cite", formats=("markdown",))):
                V.compute(cfg, ws, do_run=True)
                commit(repo, {"drafts/DRAFT-v1.md": "# D\n\n## Abstract\n\nJones (2021) reports that it is plain.\n"},
                       "v2", 1_700_000_100)
                reindex(ws)
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.STALE)
                self.assertGreaterEqual(r["changed"], 1, "the edited sentence itself is in scope")

    def test_every_check_against_the_venue_corpus_validates_it(self):
        cfg = {"repo": ".", "ref": "main", "genre": "journal", "_ws": "/nonexistent",
               "target": {"venue": "J", "venue_corpus": {"manifest": "/nonexistent.json", "dir": "/tmp"}}}
        self.assertTrue(TG.problems_for("structure-venue", cfg))
        self.assertTrue(TG.problems_for("fingerprint-venue", cfg))

    def test_a_summary_is_not_current_once_a_check_script_or_its_set_of_checks_changes(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            chk = probe_check(root)
            with Probe(chk):
                V.compute(cfg, ws, do_run=True)
                self.assertFalse(V.load_summary(ws, cfg).get("stale_inputs"))
                Path(chk["scripts"][0]).write_text(PROBE + "\n# changed\n", encoding="utf-8")
                s = V.load_summary(ws, cfg)
                self.assertTrue(s.get("stale_inputs"))
                self.assertEqual(V.attention(s)[0]["id"], "_summary")
            other = dict(probe_check(root), id="other")
            with Probe(other):
                K.CHECKS.append(chk)
                self.assertIsNone(V.load_summary(ws, cfg), "a summary without a row for every check is not trusted")

    def test_a_project_check_whose_script_lives_outside_the_repository_follows_that_script(self):
        with TempDir() as root:
            repo, ws = setup(root)
            ext = Path(root) / "outside.py"
            ext.write_text("print('ok')\n", encoding="utf-8")
            cfg = C.load(ws)
            cfg["project_checks"] = [{"id": "ext", "argv": [sys.executable, str(ext)], "auto": True}]
            V.compute(cfg, ws, do_run=True, only={"ext"})
            ext.write_text("raise SystemExit(1)\n", encoding="utf-8")
            self.assertEqual(status(V.compute(cfg, ws), "ext")["status"], V.STALE)

    def test_a_symlink_out_of_the_repository_fails_one_check_not_the_summary(self):
        with TempDir() as root:
            repo, ws = setup(root)
            (repo / "refs.bib").symlink_to(Path(root) / "zotero.bib")
            git(repo, "add", "refs.bib")
            git(repo, "commit", "-q", "-m", "link")
            cfg = C.load(ws)
            with Probe(probe_check(root, scope="none", inputs=lambda c: {"bib": "refs.bib"})):
                s = V.compute(cfg, ws, do_run=True)
                self.assertEqual(status(s)["status"], V.FAILED)
                self.assertIsNotNone(V.load_summary(ws), "the summary survives")


class ShownTest(unittest.TestCase):
    def test_the_reminder_names_what_is_not_current_and_is_silent_otherwise(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root)):
                s = V.compute(cfg, ws)
                line = V.reminder_line(s, ws)
                self.assertIn("从未运行 探针", line)
                s = V.compute(cfg, ws, do_run=True)
                self.assertIsNone(V.reminder_line(s, ws), "a check that ran clean on the current draft is not repeated")
                self.assertEqual(V.todo_cell(s)["tone"], "white")
                (Path(root) / "code.txt").write_text("1", encoding="utf-8")
                s = V.compute(cfg, ws, do_run=True, force=True)
                self.assertIn("有发现 探针（1 条）", V.reminder_line(s, ws), "a check that found something is said")
                self.assertIn("有发现 1 项", V.todo_cell(s)["sub"])
            self.assertIn("还没有算过", V.reminder_line(None, ws))

    def test_per_section_findings_reach_the_line_whatever_the_verdict(self):
        # The line keeps only the first clause of each result, so a per-section note appended after 「；」 never reached
        # the agent; and a check whose whole-paper average passed was not on the line at all.
        rows = [{"id": "f", "name": "文风·对照目标刊物", "status": V.OK, "verdict": "findings",
                 "result": "越界 1 项：contrast_per_1k；逐节 7 个文件：分号峰值在 04_methods.tex（方法节，反了）"},
                {"id": "g", "name": "文风·对照参考文献", "status": V.OK, "verdict": "ok",
                 "result": "越界 0 项；逐节没算（只有全文平均）"},
                {"id": "s", "name": "句子结构·对照目标刊物", "status": V.OK, "verdict": "ok",
                 "result": "越界 0 项；逐节 7 个文件"}]
        line = V.reminder_line({"head": "abc", "rows": rows, "target": {}}, "ws")
        self.assertIn("分号峰值在 04_methods.tex（方法节，反了）", line)
        self.assertIn("文风·对照参考文献逐节没算", line)
        self.assertNotIn("句子结构·对照目标刊物：", line, "a per-section run with nothing flagged adds nothing")

    def test_a_metric_at_the_edge_of_the_baseline_is_named_apart_from_outliers(self):
        # 「越界 0」 read as clean while a draft sat below all but one or two venue papers on several metrics: the range
        # is min-max, and the edge of it said nothing. Inside the range but outside the 5th-95th percentile band is
        # 「边缘」: named in the summary, the line and the cell, never counted as a finding.
        out = '{"outliers": ["semicolon_per_1k"], "edge": ["hedge_per_1k", "sentence_length_lag1"]}'
        verdict, summary = V.interpret("fingerprint-venue", 1, out, "")
        self.assertEqual(verdict, "findings")
        self.assertIn("越界 1 项：semicolon_per_1k；边缘 2 项：hedge_per_1k, sentence_length_lag1", summary)
        self.assertEqual(V.interpret("fingerprint-venue", 0, '{"outliers": [], "edge": []}', "")[1], "越界 0 项")
        rows = [{"id": "f", "name": "文风·对照目标刊物", "status": V.OK, "verdict": "findings", "result": summary,
                 "edge": ["hedge_per_1k", "sentence_length_lag1"]},
                {"id": "s", "name": "句子结构·对照目标刊物", "status": V.OK, "verdict": "ok",
                 "result": "越界 0 项；边缘 1 项：long_share", "edge": ["long_share"]},
                {"id": "g", "name": "文风·对照参考文献", "status": V.STALE, "verdict": "ok", "result": "越界 0 项",
                 "edge": ["hedge_per_1k"], "detail": "句子改 1"}]
        s = {"head": "abc", "rows": rows, "target": {}}
        line = V.reminder_line(s, "ws")
        self.assertIn("边缘 文风·对照目标刊物（hedge_per_1k, sentence_length_lag1）、句子结构·对照目标刊物（long_share）", line)
        self.assertNotIn("文风·对照参考文献（hedge_per_1k）", line, "an out-of-date run's edges are not current")
        self.assertIn("边缘 3 项", V.todo_cell(s)["sub"])
        self.assertEqual([r["id"] for r in V.findings(s)], ["f"], "an edge alone is not a finding")

    def test_a_run_record_carries_its_edges_onto_the_row(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root)):
                s = V.compute(cfg, ws, do_run=True, force=True)
                row = next(r for r in s["rows"] if r["id"] == "probe")
                self.assertEqual(row.get("edge"), [])
                rec = V.load_run(ws, "probe")
                rec["result"] = {"outliers": [], "edge": ["x_per_1k"]}
                (V.runs_dir(ws) / "probe.json").write_text(json.dumps(rec), encoding="utf-8")
                row = next(r for r in V.compute(cfg, ws)["rows"] if r["id"] == "probe")
                self.assertEqual(row["edge"], ["x_per_1k"])

    def test_the_line_says_which_sections_the_reader_panel_reads(self):
        # The reader panel reads the abstract and introduction by default. Nothing said so, and every other signal
        # about the writing pointed at the same two sections, so the body was never read by anyone.
        s = {"head": "abc", "rows": [], "target": {},
             "readers_scope": {"sections": ["A", "I"], "sentences": 57, "of": 400}}
        self.assertIn("读者组只读 A、I（全文 400 句里的 57 句）", V.reminder_line(s, "ws"))

    def test_the_summary_records_the_reader_panel_scope(self):
        with TempDir() as root:
            repo, ws = setup(root)
            s = V.compute(C.load(ws), ws)
            rs = s["readers_scope"]
            self.assertEqual(rs["sections"], ["A", "I"])
            self.assertLessEqual(rs["sentences"], rs["of"])
            self.assertGreater(rs["of"], 0)

    def test_the_line_never_cuts_a_config_key_or_a_word(self):
        rows = [{"id": "n", "name": "数字台账", "status": V.MISSING, "detail": "配置里缺 inputs.number_ledger"},
                {"id": "f", "name": "文风", "status": V.OK, "verdict": "findings",
                 "result": "越界 2 项：hedge_per_1k, semicolon_per_1k"}]
        line = V.reminder_line({"head": "abc", "rows": rows, "target": {}}, "ws")
        self.assertIn("数字台账（inputs.number_ledger）", line)
        self.assertIn("文风（越界 2 项）", line)

    def test_the_todo_cell_counts_and_names(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root)):
                cell = V.todo_cell(V.compute(cfg, ws))
                self.assertEqual(cell["tone"], "orange")
                self.assertIn("从未运行 1", cell["text"])
                self.assertIn("探针", cell["sub"])
                self.assertLessEqual(len(cell["value"]), 16)

    def test_the_table_lists_the_unwired_checks_with_their_reasons(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            text = V.table(V.compute(cfg, ws), ws)
            for name, reason in K.UNWIRED.items():
                self.assertIn(name, text)
                self.assertIn(reason, text)


class UpdateTest(unittest.TestCase):
    def test_a_coverage_failure_during_update_leaves_no_old_summary_standing(self):
        from loop import cli
        from loop import health as HL
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            with Probe(probe_check(root)):
                cli._coverage_after_update(ws, cfg)
                self.assertIsNotNone(V.load_summary(ws))
                saved = V.compute
                V.compute = lambda *a, **k: (_ for _ in ()).throw(RuntimeError("boom"))
                try:
                    cli._coverage_after_update(ws, cfg)
                finally:
                    V.compute = saved
                self.assertIsNone(V.load_summary(ws), "an old summary must not stand in for a failed one")
                events = json.loads((Path(ws) / "health.json").read_text(encoding="utf-8"))["events"]
                self.assertTrue(any(e["kind"] == "coverage_error" for e in events))


class RealCheckTest(unittest.TestCase):
    def test_the_positioning_audit_runs_on_the_archived_draft(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            cfg["inputs"] = {"bib": "references.bib"}
            with Probe(K.by_id("claim-positioning")):
                r = status(V.compute(cfg, ws, do_run=True), "claim-positioning")
                self.assertIn(r["status"], (V.OK,), r)
                rec = V.load_run(ws, "claim-positioning")
                self.assertIn("--bib", rec["argv"])
                self.assertIn(rec["exit"], (0, 1))


    def test_the_changed_sentence_audit_reads_the_draft_against_the_version_before_it(self):
        with TempDir() as root:
            edited = INTRO.replace("Inspections are rare.", "Inspections are rare: most bridges wait a decade.")
            repo, ws = setup(root, [({"sections/01_intro.tex": edited}, "v2", 1_700_000_100)])
            cfg = C.load(ws)
            with Probe(K.by_id("sentence-changes")):
                r = status(V.compute(cfg, ws, do_run=True), "sentence-changes")
                rec = V.load_run(ws, "sentence-changes")
                self.assertEqual(rec["exit"], 1, rec)
                self.assertEqual(rec["result"]["changed"], 1, rec["result"]["compared"])
                self.assertIn("colon", rec["result"]["sentences"][0]["flags"])
                self.assertIn("改动 1 句，标出 1 句", rec["summary"])
                self.assertIn(r["status"], (V.OK,), r)

    def test_a_base_that_does_not_exist_fails_the_changed_sentence_audit_by_name(self):
        with TempDir() as root:
            repo, ws = setup(root)  # one commit: there is no version before it
            cfg = C.load(ws)
            with Probe(K.by_id("sentence-changes")):
                r = status(V.compute(cfg, ws, do_run=True), "sentence-changes")
                self.assertEqual(r["status"], V.FAILED, r)
                self.assertIn("上一版", V.load_run(ws, "sentence-changes")["summary"])
            cfg["draft"]["base_ref"] = "no-such-ref"
            C.save(ws, cfg)
            with Probe(K.by_id("sentence-changes")):
                self.assertEqual(status(V.compute(C.load(ws), ws, do_run=True), "sentence-changes")["status"], V.FAILED)

    def test_a_round_of_commits_is_read_from_the_last_clean_run_and_a_flag_holds_the_base(self):
        # A rewrite in one commit followed by a commit that touches no prose: read against the commit before head,
        # the rewrite was never seen and the check showed 0 changed. The base is the last clean run instead.
        with TempDir() as root:
            plain = INTRO.replace("Inspections are rare.", "Inspections are few.")
            repo, ws = setup(root, [({"sections/01_intro.tex": plain}, "v2", 1_700_000_100)])
            with Probe(K.by_id("sentence-changes")):
                V.compute(C.load(ws), ws, do_run=True)
                rec = V.load_run(ws, "sentence-changes")
                v2 = git(repo, "rev-parse", "HEAD")
                self.assertEqual(rec["verdict"], "ok", rec["summary"])
                self.assertEqual(rec["clean_head"], v2)
                bad = plain.replace("Inspections are few.",
                                    "Inspections, which the county still schedules, are few: one per decade.")
                commit(repo, {"sections/01_intro.tex": bad}, "v3", 1_700_000_200)
                commit(repo, {"references.bib": BIB + "@misc{x, title={X}}\n"}, "v4", 1_700_000_300)
                reindex(ws)
                V.compute(C.load(ws), ws, do_run=True)
                rec = V.load_run(ws, "sentence-changes")
                self.assertEqual(rec["exit"], 1, rec["summary"])
                self.assertEqual(rec["base"]["commit"], v2)
                self.assertIn(f"对照 {v2[:7]}", rec["summary"])
                flags = rec["result"]["sentences"][0]["flags"]
                self.assertTrue({"colon", "clause", "adverb"} <= set(flags), flags)
                self.assertEqual(rec["clean_head"], v2, "a flagged run leaves the base where it was")
                commit(repo, {"sections/01_intro.tex": plain}, "v5", 1_700_000_400)
                reindex(ws)
                V.compute(C.load(ws), ws, do_run=True)
                rec = V.load_run(ws, "sentence-changes")
                self.assertEqual(rec["verdict"], "ok", rec["summary"])
                self.assertEqual(rec["clean_head"], git(repo, "rev-parse", "HEAD"))

    def test_a_flag_the_author_accepted_counts_in_the_committed_run_and_moves_the_base(self):
        # The acceptance ledger released the turn but not the committed run: an accepted sentence stayed "flagged" in
        # every per-turn line and held the base where it was, so every later round was read against an old version.
        with TempDir() as root:
            plain = INTRO.replace("Inspections are rare.", "Inspections are few.")
            repo, ws = setup(root, [({"sections/01_intro.tex": plain}, "v2", 1_700_000_100)])
            with Probe(K.by_id("sentence-changes")):
                V.compute(C.load(ws), ws, do_run=True)
                v2 = git(repo, "rev-parse", "HEAD")
                bad = plain.replace("Inspections are few.", "Inspections, which the county still schedules, are few.")
                commit(repo, {"sections/01_intro.tex": bad}, "v3", 1_700_000_200)
                reindex(ws)
                cfg = C.load(ws)
                V.compute(cfg, ws, do_run=True)
                rec = V.load_run(ws, "sentence-changes")
                self.assertEqual((rec["verdict"], rec["clean_head"]), ("findings", v2), rec["summary"])
                key = V.sentence_key(rec["result"]["issues"][0]["new"])
                V.accepted_path(cfg).write_text(f"{key}\t\tauthor\t…\n", encoding="utf-8")
                V.compute(cfg, ws, do_run=True)
                self.assertEqual(V.load_run(ws, "sentence-changes")["verdict"], "findings", "a row without a reason accepts nothing")
                V.accepted_path(cfg).write_text(f"{key}\tthe schedule is the finding\tauthor\t…\n", encoding="utf-8")
                self.assertEqual(status(V.compute(cfg, ws), "sentence-changes")["status"], V.STALE,
                                 "a new acceptance makes the last run stale")
                V.compute(cfg, ws, do_run=True)
                rec = V.load_run(ws, "sentence-changes")
                self.assertEqual(rec["verdict"], "ok", rec["summary"])
                self.assertIn("已接受 1", rec["summary"])
                self.assertIn("作者读过 0 句", rec["summary"], "a row that only says author is not a reading on record")
                self.assertEqual(rec["clean_head"], git(repo, "rev-parse", "HEAD"))
                self.assertEqual(rec["accepted"], [key])

    def test_an_acceptance_counts_as_the_authors_reading_only_with_a_mark_whose_message_is_on_record(self):
        # spec 2026-10-05-who-accepted-a-sentence: on one manuscript a clean run rested on 19 acceptances, each written
        # by the model that wrote the sentence, and it read like a run the author had read.
        from fixtures import make_transcripts
        said = "abcdef12-0000-4000-8000-000000000001"
        with TempDir() as root:
            plain = INTRO.replace("Inspections are rare.", "Inspections are few.")
            repo, ws = setup(root, [({"sections/01_intro.tex": plain}, "v2", 1_700_000_100)])
            cfg = C.load(ws)
            make_transcripts(root, cfg["transcripts"]["cwd_prefix"], cfg["transcripts"]["git_branch"],
                             [{"type": "user", "uuid": said, "timestamp": "2026-10-05T00:00:00Z", "origin": {"kind": "human"},
                               "message": {"role": "user", "content": "读过了，这句可以"}}])
            for who, mine in (("作者 10-05 按默认（句子由 Claude 写，作者未逐句读）", False),
                              (f"作者 uuid {said}（按默认）", False),
                              (f"作者读过：uuid {said}", True),
                              (f"author-read: uuid {said[:8]}", True),
                              ("作者读过：uuid deadbeef-0000-4000-8000-000000000009", False)):
                self.assertEqual(V.read_by_author(cfg, who), mine, who)
            self.assertFalse(V.read_by_author({**cfg, "transcripts": None}, f"作者读过：uuid {said}"),
                             "without transcripts nothing can be found on record")
            with Probe(K.by_id("sentence-changes")):
                V.compute(cfg, ws, do_run=True)
                bad = plain.replace("Inspections are few.", "Inspections, which the county still schedules, are few.")
                commit(repo, {"sections/01_intro.tex": bad}, "v3", 1_700_000_200)
                reindex(ws)
                V.compute(cfg, ws, do_run=True)
                key = V.sentence_key(V.load_run(ws, "sentence-changes")["result"]["issues"][0]["new"])
                V.accepted_path(cfg).write_text(f"{key}\tthe schedule is the finding\t作者读过：uuid {said}\t…\n",
                                                encoding="utf-8")
                V.compute(cfg, ws, do_run=True)
                rec = V.load_run(ws, "sentence-changes")
                self.assertEqual(rec["verdict"], "ok", rec["summary"])
                self.assertIn("已接受 1 句（作者读过 1 句）", rec["summary"])
                self.assertEqual(rec["accepted_by_author"], [key])

    def test_an_uncommitted_rewrite_is_read_and_holds_the_turn_until_fixed_or_accepted(self):
        # About two thirds of one session's writes to a draft went through scripts run in a shell, which a gate on the
        # editor tools never sees. The working tree is read instead, whatever wrote it, and before any commit.
        with TempDir() as root:
            repo, ws = setup(root, [({"sections/01_intro.tex": INTRO.replace("rare.", "few.")}, "v2", 1_700_000_100)])
            cfg = C.load(ws)
            with Probe(K.by_id("sentence-changes")):
                V.compute(cfg, ws, do_run=True)   # the loop has read v2: it is the clean base
            intro = Path(repo) / "sections/01_intro.tex"
            plain = intro.read_text(encoding="utf-8")
            intro.write_text(plain.replace("Inspections are few.",
                                           "Inspections, which the county still schedules, are few: one per decade."),
                             encoding="utf-8")
            r = V.worktree_check(cfg, ws)
            self.assertFalse(r["cached"])
            self.assertEqual(len(r["unresolved"]), 1, r)
            self.assertTrue({"colon", "clause", "adverb"} <= set(r["unresolved"][0]["flags"]), r["unresolved"])
            self.assertTrue(V.worktree_check(cfg, ws)["cached"], "an unchanged draft is not read twice")
            reason = V.stop_verdict(cfg, ws)
            key = r["unresolved"][0]["key"]
            self.assertIn(key, reason or "")
            V.accepted_path(cfg).write_text(f"{key}\tthe county's schedule is the finding\tauthor\t…\n", encoding="utf-8")
            self.assertIsNone(V.stop_verdict(cfg, ws), "an accepted sentence releases the turn")
            intro.write_text(plain.replace("Inspections are few.",
                                           "Inspections, which the county still schedules, are few: once per decade."),
                             encoding="utf-8")
            self.assertIsNotNone(V.stop_verdict(cfg, ws), "an acceptance does not outlive the wording it was given for")
            intro.write_text(plain, encoding="utf-8")
            self.assertIsNone(V.stop_verdict(cfg, ws))

    def test_a_rewrite_shown_in_a_reply_is_read_and_a_quotation_is_not(self):
        # A rewrite proposed in chat never touches a file. The reply is read at the end of the turn: a sentence that
        # pairs with one of the draft's is audited like a proposal; a quoted source, an explanation in Chinese and
        # the draft's own sentence are not rewrites.
        survey = "The survey counted the bridges that had cracked piers in the northern district."
        with TempDir() as root:
            repo, ws = setup(root, [({"sections/01_intro.tex": INTRO + survey + "\n"}, "v2", 1_700_000_100)])
            cfg = C.load(ws)
            with Probe(K.by_id("sentence-changes")):
                V.compute(cfg, ws, do_run=True)
            bad = "The survey, which the county funds, counted bridges with cracked piers: all in the north."
            reason = V.stop_verdict(cfg, ws, "建议改成：\n```\n" + bad + "\n```\n")
            self.assertIn("回复", reason or "")
            quote = "原文是「Models trained on one dataset rarely transfer to another without a large drop in accuracy.」"
            self.assertIsNone(V.stop_verdict(cfg, ws, quote), "a quoted source does not pair with the draft")
            self.assertIsNone(V.stop_verdict(cfg, ws, "这一句我没有改，理由是原文就这么写。"))
            self.assertIsNone(V.stop_verdict(cfg, ws, "现稿：`" + survey + "`"), "the draft's own sentence is not a rewrite")
            key = V.chat_rewrites(cfg, ws, "```\n" + bad + "\n```")[0]["key"]
            V.accepted_path(cfg).write_text(f"{key}\tthe funding is the point\tauthor\t…\n", encoding="utf-8")
            self.assertIsNone(V.stop_verdict(cfg, ws, "```\n" + bad + "\n```"))

    def test_the_changed_sentence_finding_leads_the_reminder_line(self):
        # Whole-document audits keep standing findings; the line names three, so the check that reads this round's
        # rewrites comes first or is never named.
        rows = [{"id": c["id"], "name": c["name"], "status": V.OK, "verdict": "findings", "result": "越界 1 项"}
                for c in K.CHECKS if c.get("kind") == "script" and not c.get("base")][:4]
        rows.append({"id": "sentence-changes", "name": K.by_id("sentence-changes")["name"], "status": V.OK,
                     "verdict": "findings", "result": "改动 3 句，标出 2 句"})
        line = V.reminder_line({"rows": rows, "head": "abc1234", "target": {}, "experiments": {}}, "ws")
        self.assertIn(K.by_id("sentence-changes")["name"], line)
        self.assertLess(line.index(K.by_id("sentence-changes")["name"]), line.index(rows[0]["name"]))


def manifest(venue, n, files=True):
    recs = [{"arxiv_id": f"2101.{i:05d}", **({"file": f"2101.{i:05d}.pdf"} if files else {})} for i in range(n)]
    return {"venue": venue, "admitted": n, "accounting_closes": True, "records": recs}


class TargetTest(unittest.TestCase):
    def cfg(self, root, **target):
        cfg = {"repo": str(root), "ref": "main", "genre": "journal", "_ws": str(Path(root) / "ws"), "target": target}
        return cfg

    def corpus(self, root, m, make=None):
        d = Path(root) / "corpus"
        d.mkdir(exist_ok=True)
        for r in m["records"][: make if make is not None else len(m["records"])]:
            if r.get("file"):
                (d / r["file"]).write_bytes(b"%PDF")
        p = Path(root) / "manifest.json"
        p.write_text(json.dumps(m), encoding="utf-8")
        return {"manifest": str(p), "dir": str(d)}

    def test_a_journal_without_a_venue_is_reported(self):
        with TempDir() as root:
            self.assertTrue(any("目标未登记" in p for p in TG.describe(self.cfg(root))["problems"]))

    def test_an_escaped_venue_name_matches_and_a_full_corpus_passes(self):
        with TempDir() as root:
            vc = self.corpus(root, manifest("Information &amp; Things", 25))
            cfg = self.cfg(root, venue="Information & Things", venue_corpus=vc)
            self.assertEqual(TG.venue_corpus_problems(cfg), [])

    def test_wrong_venue_small_corpus_and_missing_files_are_each_named(self):
        with TempDir() as root:
            vc = self.corpus(root, manifest("Other Journal", 12), make=10)
            ps = TG.venue_corpus_problems(self.cfg(root, venue="Information & Things", venue_corpus=vc))
            self.assertTrue(any("不是" in p for p in ps), ps)
            self.assertTrue(any("少于 20" in p for p in ps), ps)
            self.assertTrue(any("少了 2 个" in p for p in ps), ps)

    def test_an_intent_card_outside_human_is_a_draft(self):
        with TempDir() as root:
            (Path(root) / "ws" / "human").mkdir(parents=True)
            card = Path(root) / "card.md"
            card.write_text("M1", encoding="utf-8")
            self.assertEqual(TG.intent_card_state(self.cfg(root, intent_card=str(card)))[0], "draft")
            own = Path(root) / "ws" / "human" / "card.md"
            own.write_text("M1", encoding="utf-8")
            self.assertEqual(TG.intent_card_state(self.cfg(root, intent_card=str(own)))[0], "author")

    def test_a_card_finalised_by_claude_on_the_authors_word_is_delegated_only_if_that_word_is_on_record(self):
        from fixtures import make_transcripts
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            make_transcripts(root, cfg["transcripts"]["cwd_prefix"], cfg["transcripts"]["git_branch"],
                             [{"type": "user", "uuid": "abcdef12-0000-4000-8000-000000000001", "timestamp": "2026-09-22T00:00:00Z",
                               "origin": {"kind": "human"},
                               "message": {"role": "user", "content": "卡片交给你收尾，桥梁那段照旧"}}])
            card = Path(root) / "card.md"
            card.write_text("# card\n作者授权定稿：uuid abcdef12-0000-4000-8000-000000000001\nM1\n", encoding="utf-8")
            cfg["target"] = {"intent_card": str(card)}
            self.assertEqual(TG.intent_card_state(cfg)[0], "delegated")
            card.write_text("# card\n作者授权定稿：uuid deadbeef-0000-4000-8000-000000000009\nM1\n", encoding="utf-8")
            self.assertEqual(TG.intent_card_state(cfg)[0], "draft", "a uuid that is not on record authorises nothing")

    def test_experiments_without_a_disposition_or_past_review_are_listed(self):
        with TempDir() as root:
            e = Path(root) / "experiments"
            for name, text in {"a": "# A\n\n处置：已晋升 → `.claude/skills/readers`\n",
                               "b": "# B\n\n- **处置**：退役 — 结论已写进 spec\n",
                               "c": "# C\n\n处置：进行中 — 门：作者裁定；复查 2026-09-01\n",
                               "d": "# D\n\n处置：进行中 — 门：作者裁定；复查 2026-10-30\n",
                               "e": "# E\n\n结果很好，下一步接进 AWT。\n"}.items():
                (e / name).mkdir(parents=True)
                (e / name / "README.md").write_text(text, encoding="utf-8")
            (e / "f").mkdir()
            (e / "g").mkdir()
            (e / "g" / "README.md").write_text("# G\n\n" + "".join(f"line {i}\n" for i in range(12))
                                               + "处置：退役 — buried in the body\n", encoding="utf-8")
            (e / "i").mkdir()
            (e / "i" / "README.md").write_text("# I\n\n处置：已晋升 → `.claude/skills/readers`（旁注提到 `other.py`）\n",
                                               encoding="utf-8")
            for name, text in {"dot": "处置：已晋升 → `./`", "home": "处置：已晋升 → `~/`",
                               "up": "处置：已晋升 → `experiments/..`",
                               "self": "处置：已晋升 → `experiments/self`", "bare": "处置：退役",
                               "fenced": "```\n处置：退役 — 这是一段示例\n```"}.items():
                (e / name).mkdir()
                (e / name / "README.md").write_text(f"# {name}\n\n{text}\n", encoding="utf-8")
            (e / "h").mkdir()
            (e / "h" / "README.md").write_text("# H\n\n处置：已晋升 → `no/such/place.py`\n", encoding="utf-8")
            (Path(root) / ".claude" / "skills" / "readers").mkdir(parents=True)
            saved = K.ENGINE_ROOT
            K.ENGINE_ROOT = Path(root)
            try:
                got = TG.experiments({"experiments_dir": [str(e)]}, today=dt.date(2026, 9, 21))
            finally:
                K.ENGINE_ROOT = saved
            self.assertEqual(sorted(got["promoted_missing"]), ["dot", "h", "home", "self", "up"],
                             "a promotion to nowhere, to a root or home, or to the experiment itself")
            for name in ("bare", "fenced"):
                self.assertIn(name, got["undisposed"], name)
                got["undisposed"].remove(name)
            self.assertIn("g", got["undisposed"], "a disposition buried in the body is not one")
            got["undisposed"].remove("g")
            self.assertEqual(got["promoted"], ["a", "i"], "a note after the target is not a second target")
            self.assertEqual(got["retired"], ["b"])
            self.assertEqual(got["overdue"], ["c"])
            self.assertEqual(got["in_progress"], [["d", "2026-10-30"]])
            self.assertEqual(got["undisposed"], ["e", "f"])



REGISTER = """# 待决项

## 门 G0 首站去留
来源：规划文档第 3 节
消除它的证据：三判断与作者的去留裁定
由哪个门决定：门 G0
状态：未决

## 风险 R1 样本太小
- **来源**：模拟审稿第 3 条
- **消除它的证据**：第二个独立来源上的同一审计
- **由哪个门决定**：门 G0
- **规模**：我们 12 · 同类 40、95 · 单位 查询
- **状态**：未决
"""
UUID = "abcdef12-0000-4000-8000-0000000000aa"


class RiskRegisterTest(unittest.TestCase):
    """Known strategic risks and open gates are said every turn, ahead of the checks, until the author decides."""

    def ws_with(self, root, text, where=None):
        repo, ws = setup(root)
        cfg = C.load(ws)
        path = Path(where or (Path(root) / "risks.md"))
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        cfg["risks"] = str(path)
        C.save(ws, cfg)
        return C.load(ws), ws, path

    def on_record(self, root, cfg, uuid=UUID, kind="user"):
        from fixtures import make_transcripts
        make_transcripts(root, cfg["transcripts"]["cwd_prefix"], cfg["transcripts"]["git_branch"],
                         [{"type": kind, "uuid": uuid, "timestamp": "2026-09-22T00:00:00Z", "origin": {"kind": "human"},
                           "message": {"role": kind, "content": "按默认做"}}])

    def test_open_items_lead_the_line_and_stay_out_of_the_check_counts(self):
        with TempDir() as root:
            cfg, ws, _ = self.ws_with(root, REGISTER)
            with Probe(probe_check(root)):
                s = V.compute(cfg, ws)
                line = V.reminder_line(s, ws)
                self.assertIn("未决 2", line)
                self.assertIn("门 G0", line)
                self.assertIn("风险 R1", line)
                self.assertLess(line.index("未决 2"), line.index("从未运行"), "open decisions come before check results")
                self.assertEqual([r["status"] for r in V.pending(s)], [V.PENDING, V.PENDING])
                self.assertNotIn(V.PENDING, V.ATTENTION)
                self.assertTrue(all(r["status"] != V.PENDING for r in V.attention(s)))
                self.assertIn("门 G0", V.table(s, ws))

    def test_an_open_item_keeps_the_date_of_its_last_progress_line(self):
        """How long an item has hung, for the notch (lintel 09-24): the last 进展 line in file order, a year dropped so
        dates compare; an item with no 进展 line has none, never a guessed one."""
        text = REGISTER.replace("由哪个门决定：门 G0\n状态：未决", "由哪个门决定：门 G0\n进展：09-20 合成一\n进展：09-22 合成二\n状态：未决", 1)
        text = text.replace("- **状态**：未决", "- **进展**：2026-09-21 合成三\n- **状态**：未决", 1)
        with TempDir() as root:
            cfg, ws, _ = self.ws_with(root, text)
            got = {i["id"]: i.get("moved") for i in V.compute(cfg, ws)["risks"]["open"]}
            self.assertEqual(got, {"G0": "09-22", "R1": "09-21"})
        with TempDir() as root:
            cfg, ws, _ = self.ws_with(root, REGISTER)
            self.assertNotIn("moved", V.compute(cfg, ws)["risks"]["open"][0])

    def test_open_items_survive_a_long_line(self):
        with TempDir() as root:
            cfg, ws, _ = self.ws_with(root, REGISTER)
            rows = [{"id": f"c{i}", "name": "检查" * 20 + str(i), "status": V.STALE, "detail": "改了"} for i in range(12)]
            s = V.compute(cfg, ws)
            s["rows"] = rows
            self.assertIn("风险 R1", V.reminder_line(s, ws))

    def test_a_decision_counts_only_when_the_authors_message_is_on_record(self):
        with TempDir() as root:
            text = REGISTER.replace("状态：未决\n\n## 风险", f"状态：已决 2026-09-23 Reframe — 作者 uuid {UUID}\n\n## 风险")
            cfg, ws, _ = self.ws_with(root, text)
            s = V.compute(cfg, ws)
            g0 = next(r for r in V.pending(s) if "G0" in r["name"])
            self.assertIn("查不到", g0["detail"], "a uuid that is not on record decides nothing")
            self.on_record(root, cfg, kind="assistant")
            s = V.compute(cfg, ws)
            self.assertTrue(any("G0" in r["name"] for r in V.pending(s)), "Claude's own message is not the author's")
            self.on_record(root, cfg)
            s = V.compute(cfg, ws)
            self.assertFalse(any("G0" in r["name"] for r in V.pending(s)))
            self.assertEqual([d["id"] for d in s["risks"]["decided"]], ["G0"])
            self.assertIn("未决 1", V.reminder_line(s, ws))

    def test_a_register_the_author_keeps_under_human_needs_no_uuid(self):
        with TempDir() as root:
            text = REGISTER.replace("状态：未决\n\n## 风险", "状态：已决 2026-09-23 Go\n\n## 风险")
            cfg, ws, _ = self.ws_with(root, text)
            self.assertTrue(any("G0" in r["name"] for r in V.pending(V.compute(cfg, ws))))
            b = Path(root) / "b"
            cfg, ws, _ = self.ws_with(b, text, where=b / "ws" / "human" / "risks.md")
            self.assertFalse(any("G0" in r["name"] for r in V.pending(V.compute(cfg, ws))))

    def test_a_block_missing_a_field_or_an_unreadable_register_is_shown(self):
        with TempDir() as root:
            cfg, ws, path = self.ws_with(root, REGISTER.replace("消除它的证据：三判断与作者的去留裁定\n", ""))
            s = V.compute(cfg, ws)
            g0 = next(r for r in V.pending(s) if "G0" in r["name"])
            self.assertIn("缺 消除它的证据", g0["detail"])
            path.write_text("## 门 G0 x\n来源：a\n消除它的证据：b\n由哪个门决定：c\n状态：大概好了\n", encoding="utf-8")
            self.assertIn("状态读不懂", V.pending(V.compute(cfg, ws))[0]["detail"])
            path.write_text("```\n## 门 G9 示例\n状态：未决\n```\n", encoding="utf-8")
            s = V.compute(cfg, ws)
            self.assertIn("没有一项", V.reminder_line(s, ws), "a register with nothing parseable is not 'no risks'")
            path.unlink()
            s = V.compute(cfg, ws)
            self.assertIn("台账读不到", V.reminder_line(s, ws))

    def test_evidence_below_its_comparators_is_said_even_after_a_decision(self):
        with TempDir() as root:
            text = REGISTER.replace("- **状态**：未决", f"- **状态**：已决 2026-09-23 Go — 作者 uuid {UUID}")
            cfg, ws, _ = self.ws_with(root, text)
            self.on_record(root, cfg)
            s = V.compute(cfg, ws)
            self.assertFalse(any("R1" in r["name"] for r in V.pending(s)))
            line = V.reminder_line(s, ws)
            self.assertIn("规模", line)
            # Two or more comparators: where we stand among them and their median, never the least one alone.
            self.assertIn("我们 12：第 0 百分位 / 中位数 67.5（n=2）", line)
            self.assertNotIn("最少", line)
            cfg2, ws2, _ = self.ws_with(Path(root) / "b", text.replace("我们 12", "我们 60"))
            self.assertIn("我们 60：第 50 百分位 / 中位数 67.5（n=2）", V.reminder_line(V.compute(cfg2, ws2), ws2) or "",
                          "above the least comparator but below the median is still below")
            cfg4, ws4, _ = self.ws_with(Path(root) / "d", text.replace("我们 12", "我们 70"))
            self.assertNotIn("规模", V.reminder_line(V.compute(cfg4, ws4), ws4) or "")
            cfg3, ws3, _ = self.ws_with(Path(root) / "c", text.replace("同类 40、95", "同类 40"))
            line = V.reminder_line(V.compute(cfg3, ws3), ws3)
            self.assertIn("12 < 同类 40", line)
            self.assertNotIn("最少", line, "one comparator is not a range")
            self.assertNotIn("百分位", line, "one comparator has no percentile")

    def test_an_unreadable_scale_line_is_shown_not_dropped(self):
        # A 规模 line that is not 「我们 n · 同类 n」 used to vanish: no scale, no problem, nothing on the line.
        with TempDir() as root:
            text = REGISTER.replace("我们 12 · 同类 40、95 · 单位 查询", "有出入 3 · 共 9 · 单位 条")
            cfg, ws, _ = self.ws_with(root, text)
            s = V.compute(cfg, ws)
            self.assertTrue(any("规模" in p and "读不懂" in p and "R1" in p for p in s["risks"]["problems"]),
                            s["risks"]["problems"])
            self.assertIn("读不懂", V.reminder_line(s, ws))
            self.assertEqual(s["risks"]["below"], [])

    def test_an_unreadable_scale_line_on_a_decided_item_does_not_hold_the_register_open(self):
        # A decided item whose 规模 line was a count, not a comparison, was shown as undecided on the notch: the
        # unread line went to the register's problems, and those are pending rows. It stays said, on the item.
        with TempDir() as root:
            text = REGISTER.replace("我们 12 · 同类 40、95 · 单位 查询", "有出入 3 · 共 9 · 单位 条").replace(
                "- **状态**：未决", f"- **状态**：已决 2026-09-23 Go — 作者 uuid {UUID}")
            cfg, ws, _ = self.ws_with(root, text)
            self.on_record(root, cfg)
            s = V.compute(cfg, ws)
            self.assertEqual(s["risks"]["problems"], [])
            self.assertFalse(any("R1" in r["name"] or r["id"] == "_risks" for r in V.pending(s)), V.pending(s))
            r1 = next(d for d in s["risks"]["decided"] if d["id"] == "R1")
            self.assertIn("读不懂", r1["scale_note"])

    LEDGER_LINE = "我们 3 · 台账 refs/venue.tsv · 列 models · 单位 模型"

    def venue(self, root, cells, name="refs/venue.tsv", column="models"):
        """A venue sample ledger: one row per paper, one column per count; a cell may say it was not reported."""
        path = Path(root) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if name.endswith(".json"):
            path.write_text(json.dumps([{"id": f"p{i}", column: v} for i, v in enumerate(cells)]), encoding="utf-8")
        else:
            sep = "," if name.endswith(".csv") else "\t"
            path.write_text(f"id{sep}{column}\n" + "".join(f"p{i}{sep}{v}\n" for i, v in enumerate(cells)),
                            encoding="utf-8")
        return path

    def test_a_scale_against_a_venue_ledger_says_percentile_and_median(self):
        # The register names a ledger of the target venue's papers instead of listing comparators by hand. Cells that
        # say a count was not reported are skipped, not read as zero, and the path is read from the register's folder.
        with TempDir() as root:
            self.venue(root, ["1", "2", "3", "5", "6", "8", "未报告"])
            cfg, ws, path = self.ws_with(root, REGISTER.replace("我们 12 · 同类 40、95 · 单位 查询", self.LEDGER_LINE))
            s = V.compute(cfg, ws)
            self.assertEqual(s["risks"]["problems"], [])
            line = V.reminder_line(s, ws)
            self.assertIn("我们 3：第 42 百分位 / 中位数 4（n=6）（模型）", line)
            self.assertNotIn("最少", line)
            self.assertIn("跳过 1", V.table(s, ws), "the terminal view says how many cells held no number")
            path.write_text(path.read_text(encoding="utf-8").replace("我们 3", "我们 4"), encoding="utf-8")
            self.assertEqual(V.compute(cfg, ws)["risks"]["below"], [], "at the median is not below it")

    def test_a_json_or_csv_ledger_reads_the_same_and_one_paper_is_not_a_range(self):
        with TempDir() as root:
            self.venue(root, ["1", "2", "3", "5", "6", "8"], name="refs/venue.csv")
            cfg, ws, _ = self.ws_with(root, REGISTER.replace("我们 12 · 同类 40、95 · 单位 查询",
                                                             self.LEDGER_LINE.replace(".tsv", ".csv")))
            self.assertIn("第 42 百分位 / 中位数 4（n=6）", V.reminder_line(V.compute(cfg, ws), ws))
        with TempDir() as root:
            self.venue(root, [7], name="refs/venue.json")
            cfg, ws, _ = self.ws_with(root, REGISTER.replace("我们 12 · 同类 40、95 · 单位 查询",
                                                             self.LEDGER_LINE.replace(".tsv", ".json")))
            line = V.reminder_line(V.compute(cfg, ws), ws)
            self.assertIn("我们 3 < 同类 7", line)
            self.assertNotIn("百分位", line, "one paper has no percentile")

    def test_a_ledger_that_cannot_be_read_is_said_not_taken_for_no_scale(self):
        with TempDir() as root:
            cfg, ws, _ = self.ws_with(root, REGISTER.replace("我们 12 · 同类 40、95 · 单位 查询", self.LEDGER_LINE))
            probs = V.compute(cfg, ws)["risks"]["problems"]
            self.assertTrue(any("R1" in p and "台账" in p and "读不到" in p for p in probs), probs)
            self.venue(root, ["1", "2"], column="families")
            probs = V.compute(cfg, ws)["risks"]["problems"]
            self.assertTrue(any("R1" in p and "没有列 models" in p for p in probs), probs)
            self.venue(root, ["未报告", "不适用"])
            s = V.compute(cfg, ws)
            self.assertTrue(any("R1" in p and "一个数也没有" in p for p in s["risks"]["problems"]), s["risks"]["problems"])
            self.assertEqual(s["risks"]["below"], [])
            self.assertIn("台账没有数", V.reminder_line(s, ws), "the short form on the line keeps the reason")

    def test_editing_the_venue_ledger_makes_the_summary_stale(self):
        with TempDir() as root:
            ledger = self.venue(root, ["1", "2", "3", "5", "6", "8"])
            cfg, ws, _ = self.ws_with(root, REGISTER.replace("我们 12 · 同类 40、95 · 单位 查询", self.LEDGER_LINE))
            V.compute(cfg, ws)
            self.assertFalse(V.load_summary(ws, cfg).get("stale_inputs"))
            ledger.write_text(ledger.read_text(encoding="utf-8") + "p9\t11\n", encoding="utf-8")
            self.assertTrue(V.load_summary(ws, cfg).get("stale_inputs"), "a new paper in the ledger moves the median")

    def test_editing_the_register_makes_the_summary_stale(self):
        with TempDir() as root:
            cfg, ws, path = self.ws_with(root, REGISTER)
            V.compute(cfg, ws)
            self.assertFalse(V.load_summary(ws, cfg).get("stale_inputs"))
            path.write_text(REGISTER + "\n## 风险 R2 另一条\n来源：a\n消除它的证据：b\n由哪个门决定：c\n状态：未决\n",
                            encoding="utf-8")
            self.assertTrue(V.load_summary(ws, cfg).get("stale_inputs"))

    def test_the_readme_example_is_a_register_the_parser_reads(self):
        import re as _re
        readme = (Path(__file__).resolve().parents[2] / "README.md").read_text(encoding="utf-8")
        sec = readme.split("## Open gates and strategic risks", 1)[1]
        example = _re.search(r"```\n(.*?)```", sec, _re.S).group(1)
        with TempDir() as root:
            cfg, ws, _ = self.ws_with(root, example)
            s = V.compute(cfg, ws)
            self.assertEqual([r["name"].split()[1] for r in V.pending(s)], ["G0", "R1"])
            self.assertEqual(s["risks"]["problems"], [])
            self.assertIn("我们 12：第 0 百分位 / 中位数 67.5（n=2）", V.reminder_line(s, ws))

    def test_no_register_configured_says_nothing(self):
        with TempDir() as root:
            repo, ws = setup(root)
            cfg = C.load(ws)
            s = V.compute(cfg, ws)
            self.assertIsNone(s.get("risks"))
            self.assertEqual(V.pending(s), [])



class LatexCoverageTest(unittest.TestCase):
    r"""The chapter checks read a LaTeX draft, or a Markdown draft that is not under chapters/, through the prose
    view; LaTeX citations are reconciled with the bibliography across every \input."""

    def run_one(self, ws, cid):
        with Probe(K.by_id(cid)):
            s = V.compute(C.load(ws), ws, do_run=True)
        return status(s, cid), V.load_run(ws, cid)

    def test_the_chapter_checks_read_a_latex_draft(self):
        with TempDir() as root:
            repo, ws = setup(root)
            for cid in ("paragraph-logic", "paragraph-openers", "word-count", "british-english"):
                r, rec = self.run_one(ws, cid)
                self.assertNotIn(r["status"], (V.NOT_APPLICABLE, V.FAILED), (cid, r, rec and rec.get("summary")))
                self.assertIn(rec["verdict"], ("ok", "findings"), rec.get("summary"))
            self.assertIn("词", V.load_run(ws, "word-count")["summary"])
            files = V.load_run(ws, "paragraph-logic")["result"]["files_scanned"]
            self.assertEqual(files, 2, "main.tex and the section, each as one chapter")

    def test_a_markdown_draft_outside_chapters_is_read(self):
        with TempDir() as root:
            draft = "# Draft\n\n## Introduction\n\nBridges fail slowly and nobody watches them closely enough.\n"
            repo = make_repo(root, [({"drafts/DRAFT-v1.md": draft}, "v1", 1_700_000_000)])
            ws = workspace(root, repo, "main", glob="drafts/DRAFT-v*.md")
            cfg = C.load(ws)
            cfg["draft"]["sections"] = [{"match": r"^Introduction$", "prefix": "I", "kind": "prose"}]
            C.save(ws, cfg)
            reindex(ws)
            r, rec = self.run_one(ws, "paragraph-logic")
            self.assertIn(rec["verdict"], ("ok", "findings"), rec.get("summary"))   # before the view: failed, exit 2
            self.assertEqual(rec["result"]["files_scanned"], 1)

    def test_the_spelling_convention_follows_the_genre_unless_named(self):
        with TempDir() as root:
            mixed = INTRO.replace("Inspections are rare.", "We organise the survey. They digitized one volume. "
                                                            "They digitised two more.")
            repo, ws = setup(root, [({"sections/01_intro.tex": mixed}, "v2", 1_700_000_100)])
            cfg = C.load(ws)
            self.assertEqual(K.spelling_mode(cfg), "british")
            cfg["genre"] = "journal"
            C.save(ws, cfg)
            self.assertEqual(K.spelling_mode(C.load(ws)), "consistent")
            r, rec = self.run_one(ws, "british-english")
            self.assertEqual(rec["result"]["mode"], "consistent")
            self.assertEqual([i["current"] for i in rec["result"]["issues"]], ["digitized"])
            cfg = C.load(ws)
            cfg["target"] = {"spelling": "british"}
            C.save(ws, cfg)
            self.assertEqual(K.spelling_mode(C.load(ws)), "british")

    def test_latex_citations_are_reconciled_across_inputs(self):
        with TempDir() as root:
            main = MAIN.replace(r"\input{sections/01_intro}", r"\input{sections/01_intro}" "\n" r"\input{tables/t1}")
            bib = BIB + "@article{jones2021, title={T}, author={Jones, B.}, year={2021}, journal={J}}\n"
            repo, ws = setup(root, [({"main.tex": main, "tables/t1.tex": r"From \citep{jones2021}." "\n",
                                      "references.bib": bib}, "v2", 1_700_000_100)])
            cfg = C.load(ws)
            cfg.setdefault("inputs", {})["bib"] = "references.bib"
            C.save(ws, cfg)
            r, rec = self.run_one(ws, "cite-bib")
            self.assertEqual(rec["verdict"], "ok", rec.get("summary"))
            self.assertEqual(rec["result"]["cited_keys"], 2, "a citation in an \\input file counts")
            commit(repo, {"sections/01_intro.tex": INTRO.replace("smith2020", "nobody1999")}, "v3", 1_700_000_200)
            reindex(ws)
            r, rec = self.run_one(ws, "cite-bib")
            self.assertEqual(rec["verdict"], "findings")
            kinds = sorted((i["kind"], i["key"]) for i in rec["result"]["issues"])
            self.assertEqual(kinds, [("bib-not-cited", "smith2020"), ("cited-not-in-bib", "nobody1999")])
            self.assertEqual(status(V.compute(C.load(ws), ws), "citation-style")["status"], V.NOT_APPLICABLE)
            self.assertEqual(status(V.compute(C.load(ws), ws), "citation-style")["instead"], "cite-bib")


if __name__ == "__main__":
    unittest.main()


class AcceptStaleTest(unittest.TestCase):
    """09-27: after a reader round only a handful of terms changed, and the ring kept asking for a re-run. A stale
    check can be accepted for the draft as it is; the next change makes it stale again."""

    def _stale(self, root):
        repo, ws = setup(root)
        cfg = C.load(ws)
        V.compute(cfg, ws, do_run=True)
        commit(repo, {"sections/01_intro.tex": INTRO.replace("fail slowly", "fail quietly")}, "small", 1_700_000_200)
        reindex(ws)
        return repo, ws, cfg

    def test_accepted_until_the_next_change(self):
        with TempDir() as root:
            with Probe(probe_check(root, scope="cite")):
                repo, ws, cfg = self._stale(root)
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.STALE)
                acc = V.accept(cfg, ws, "probe", "只换了一个词")
                self.assertEqual(acc["by"], "claude")
                r = status(V.compute(cfg, ws))
                self.assertEqual(r["status"], V.ACCEPTED)
                self.assertIn("Claude接受这次过期", r["detail"])
                self.assertIn("只换了一个词", r["detail"])
                self.assertNotIn(V.ACCEPTED, V.ATTENTION, "accepted is not counted as something to do")
                self.assertEqual(V.compute(cfg, ws, do_run=True)["ran"], [], "an accepted check is not re-run")
                commit(repo, {"sections/01_intro.tex": INTRO.replace("fail slowly", "fail loudly")}, "again", 1_700_000_300)
                reindex(ws)
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.STALE, "the next change clears the acceptance")

    def test_summary_with_an_accepted_row_is_trusted(self):
        """10-08, a live workspace: the reader panel was accepted at 15:44; load_summary did not know the status, threw the whole
        summary away, and the notch ring read 「环算不出来」 while `loop coverage` kept writing the same row back."""
        with TempDir() as root:
            with Probe(probe_check(root, scope="cite")):
                repo, ws, cfg = self._stale(root)
                V.accept(cfg, ws, "probe", "只换了一个词")
                V.compute(cfg, ws)
                s = V.load_summary(ws, cfg)
                self.assertIsNotNone(s, "a summary whose only odd row is an accepted one is still trusted")
                self.assertEqual(status(s)["status"], V.ACCEPTED)

    def test_refusals(self):
        with TempDir() as root:
            with Probe(probe_check(root, scope="cite")):
                repo, ws = setup(root)
                cfg = C.load(ws)
                V.compute(cfg, ws, do_run=True)
                with self.assertRaisesRegex(ValueError, "不是过期"):
                    V.accept(cfg, ws, "probe", "理由")
                commit(repo, {"sections/01_intro.tex": INTRO.replace("fail slowly", "fail quietly")}, "small", 1_700_000_200)
                with self.assertRaisesRegex(ValueError, "落后于 HEAD"):
                    V.accept(cfg, ws, "probe", "理由")
                reindex(ws)
                with self.assertRaisesRegex(ValueError, "要写理由"):
                    V.accept(cfg, ws, "probe", "  ")
                with self.assertRaisesRegex(ValueError, "uuid"):
                    V.accept(cfg, ws, "probe", "理由", by="author")
                uid = "00000000-0000-4000-8000-000000000000"
                with self.assertRaisesRegex(ValueError, "查不到"):
                    V.accept(cfg, ws, "probe", "理由", by="author", uuid=uid)
                from fixtures import make_transcripts
                make_transcripts(root, cfg["transcripts"]["cwd_prefix"], cfg["transcripts"]["git_branch"],
                                 [{"type": "user", "uuid": uid, "timestamp": "2026-09-22T00:00:00Z", "origin": {"kind": "human"},
                                   "message": {"role": "user", "content": "合成的一句：接受"}}])
                acc = V.accept(cfg, ws, "probe", "理由", by="author", uuid=uid)
                self.assertIn("作者接受", status(V.compute(cfg, ws))["detail"])
                self.assertEqual(acc["uuid"], uid)

    def test_a_new_run_replaces_the_acceptance(self):
        with TempDir() as root:
            with Probe(probe_check(root, scope="cite")):
                repo, ws, cfg = self._stale(root)
                V.accept(cfg, ws, "probe", "只换了一个词")
                V.compute(cfg, ws, do_run=True, force=True)
                self.assertEqual(status(V.compute(cfg, ws))["status"], V.OK, "a fresh run is simply current")


class SupplementReadTest(unittest.TestCase):
    """09-27: text moved into a supplement outside the draft files. The claim ledger, the number ledger and citation
    reconciliation kept reading the draft only, and a later change to the supplement made none of them stale."""

    def test_a_check_that_reads_the_supplement_goes_stale_when_it_changes_and_one_that_does_not_stays_current(self):
        with TempDir() as root:
            repo, ws = setup(root, [({"supplement.tex": "Supplementary note.\n"}, "supplement", 1_700_000_050)])
            cfg = C.load(ws)
            cfg.setdefault("inputs", {})["also_checked"] = ["supplement.tex"]
            C.save(ws, cfg)
            cfg = C.load(ws)
            reads = dict(probe_check(root, scope="cite"), id="reads", name="读补充")
            reads["also"] = True
            ignores = dict(probe_check(root, scope="cite"), id="ignores", name="不读补充")
            saved = list(K.CHECKS)
            K.CHECKS[:] = [reads, ignores]
            try:
                V.compute(cfg, ws, do_run=True)
                self.assertEqual(status(V.compute(cfg, ws), "reads")["status"], V.OK)
                commit(repo, {"supplement.tex": "Supplementary note, revised.\n"}, "supplement edit", 1_700_000_300)
                reindex(ws)
                s = V.compute(cfg, ws)
                self.assertEqual(status(s, "reads")["status"], V.STALE)
                self.assertIn("also0", status(s, "reads")["detail"])
                self.assertEqual(status(s, "ignores")["status"], V.OK, "a check that does not read it is not made stale")
            finally:
                K.CHECKS[:] = saved

    def test_the_three_checks_read_the_supplement_and_every_ledger(self):
        by = {c["id"]: c for c in K.CHECKS}
        for cid in ("claim-ledger", "number-ledger", "cite-bib"):
            self.assertTrue(V.reads_also(by[cid]), cid)
        cfg = {"overview": {"ledger": {"path": "l/main.tsv", "base_dir": "sections", "also": ["l/supp.tsv"]}},
               "inputs": {"number_ledger": ["n/main.tsv", "n/supp.tsv"]}}
        ctx = {"cfg": cfg, "also": ["supplement.tex"], "inputs": {}, "tmp": ".", "ws": "."}
        args = by["claim-ledger"]["argv"](ctx)
        self.assertEqual([args[i + 1] for i, x in enumerate(args) if x == "--ledger"], ["l/main.tsv", "l/supp.tsv"])
        self.assertEqual([args[i + 1] for i, x in enumerate(args) if x == "--also-file"], ["supplement.tex"])
        nargs = by["number-ledger"]["argv"](ctx)
        self.assertEqual([nargs[i + 1] for i, x in enumerate(nargs) if x == "--ledger"], ["n/main.tsv", "n/supp.tsv"])
        self.assertEqual(by["number-ledger"]["inputs"](cfg), {"ledger": "n/main.tsv", "ledger1": "n/supp.tsv"})
        cfg["inputs"]["number_ledger"] = "n/main.tsv"
        self.assertEqual(by["number-ledger"]["inputs"](cfg), {"ledger": "n/main.tsv"}, "one path still works")
        # each ledger may name the prose files it answers for (its copies are counted there only)
        cfg["inputs"]["number_ledger"] = [{"path": "n/main.tsv", "files": ["main.tex", "sections"]},
                                          {"path": "n/supp.tsv", "files": ["supplement.tex"]}, "n/other.tsv"]
        nargs = by["number-ledger"]["argv"](ctx)
        self.assertEqual([nargs[i + 1] for i, x in enumerate(nargs) if x == "--ledger-files"],
                         ["n/main.tsv=main.tex,sections", "n/supp.tsv=supplement.tex"])
        self.assertEqual([nargs[i + 1] for i, x in enumerate(nargs) if x == "--ledger"], ["n/main.tsv", "n/supp.tsv", "n/other.tsv"])
        self.assertEqual(by["number-ledger"]["inputs"](cfg),
                         {"ledger": "n/main.tsv", "ledger1": "n/supp.tsv", "ledger2": "n/other.tsv",
                          "files0_0": "main.tex", "files0_1": "sections", "files1_0": "supplement.tex"})

    def test_a_glob_input_is_expanded_at_the_commit_watched_and_one_that_matches_nothing_is_said(self):
        with TempDir() as root:
            repo, ws = setup(root, [({"tables/a.tex": "A 1 & 2\\\\\n", "tables/b.tex": "B 3 & 4\\\\\n"}, "tables",
                                     1_700_000_050)])
            cfg = C.load(ws)
            head = git(cfg["repo"], "rev-parse", "HEAD")
            got = V.expand_inputs(cfg, head, {"ledger": "x.tsv", "t": "tables/*.tex", "none": "figures/*.tex"})
            self.assertEqual(got, {"ledger": "x.tsv", "t.0": "tables/a.tex", "t.1": "tables/b.tex", "none": "figures/*.tex"})
            watch = dict(probe_check(root, scope="none", inputs=lambda c: {"t": "tables/*.tex"}), id="watch", name="看表")
            with Probe(watch):
                V.compute(cfg, ws, do_run=True)
                self.assertEqual(status(V.compute(cfg, ws), "watch")["status"], V.OK)
                commit(repo, {"tables/b.tex": "B 3 & 5\\\\\n"}, "table edit", 1_700_000_300)
                reindex(ws)
                self.assertEqual(status(V.compute(cfg, ws), "watch")["status"], V.STALE, "a table inside the glob changed")
            blind = dict(probe_check(root, scope="none", inputs=lambda c: {"f": "figures/*.tex"}), id="blind", name="看图")
            with Probe(blind):
                r = status(V.compute(cfg, ws, do_run=True), "blind")
                self.assertEqual(r["status"], V.FAILED, r)
                self.assertIn("figures/*.tex", r["detail"])


class AcceptedRenderingTest(unittest.TestCase):
    """10-08: the audits read 4{,}120 as "4 , 120", and a live draft had dozens of sentences accepted in that
    rendering. Read as the page prints it, the same sentence keys differently; the author's acceptance follows the
    wording."""

    def test_an_acceptance_given_to_a_spaced_digit_group_follows_the_corrected_rendering(self):
        with TempDir() as root:
            cfg = {"repo": str(root)}
            spaced = "At 4 , 120 or 4 , 385 by 1 , 906 bridges, the survey is larger."
            note = "The survey is 4 , 120 long."
            path = V.accepted_path(cfg)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f"{V.sentence_key(spaced)}\tsize is the finding\tauthor\t{spaced}\n"
                            f"0123456789abcdef\tanother reason\tauthor\t{note}\n", encoding="utf-8")
            acc = V.accepted(cfg)
            self.assertEqual(acc.get(V.sentence_key("At 4,120 or 4,385 by 1,906 bridges, the survey is larger.")),
                             ("size is the finding", "author"))
            self.assertEqual(acc[V.sentence_key(spaced)], ("size is the finding", "author"))
            self.assertNotIn(V.sentence_key("The survey is 4,120 long."), acc,
                             "a sentence column that is not the keyed text carries no acceptance")


class NumberSourceOutsideSnapshotTest(unittest.TestCase):
    """10-07 and 10-09: a number ledger whose source files the config did not list in inputs.number_artifacts read
    every row as artifact-missing, and the row said only 「硬错 N」, as if the files were gone. The loop copies the draft
    and the listed files, nothing else. A source the commit has and the copy does not is said as that; it is still a
    hard finding, since the run did not read it. Synthetic files throughout."""

    LEDGER = "printed\tin_artifact\tscope\tartifact\tlocator\n12\t12\t-\t{artifact}\tgauge reading 12\n"

    def _setup(self, root, ledger_path, artifact, files):
        files = {ledger_path: self.LEDGER.format(artifact=artifact), **files}
        repo, ws = setup(root, [(files, "ledger", 1_700_000_050)])
        cfg = C.load(ws)
        cfg.setdefault("inputs", {})["number_ledger"] = ledger_path
        C.save(ws, cfg)
        reindex(ws)
        return repo, ws

    def _run(self, ws):
        with Probe(K.by_id("number-ledger")):
            V.compute(C.load(ws), ws, do_run=True)
        return V.load_run(ws, "number-ledger")

    def test_a_source_the_commit_has_and_the_config_does_not_list_is_said_to_be_outside_the_copy(self):
        with TempDir() as root:
            repo, ws = self._setup(root, "numbers.tsv", "results/gauges.txt",
                                   {"results/gauges.txt": "gauge reading 12\n"})
            rec = self._run(ws)
            self.assertEqual(rec["result"]["hard_finding_count"], 1, rec["summary"])
            self.assertTrue(rec["summary"].startswith("硬错 1"), "still counted as a hard finding: " + rec["summary"])
            self.assertIn("inputs.number_artifacts", rec["summary"])
            self.assertIn("results/gauges.txt", rec["summary"])
            self.assertIn("快照", rec["summary"])
            cfg = C.load(ws)
            cfg["inputs"]["number_artifacts"] = ["results/gauges.txt"]
            C.save(ws, cfg)
            rec = self._run(ws)
            self.assertEqual(rec["result"]["hard_finding_count"], 0, rec["summary"])
            self.assertNotIn("快照", rec["summary"], "listed, copied and read: nothing to say")

    def test_a_source_beside_the_ledger_is_looked_for_where_the_audit_looks(self):
        with TempDir() as root:
            repo, ws = self._setup(root, "numbers/numbers.tsv", "gauges.txt",
                                   {"numbers/gauges.txt": "gauge reading 12\n"})
            rec = self._run(ws)
            self.assertIn("inputs.number_artifacts", rec["summary"])
            self.assertIn("numbers/gauges.txt", rec["summary"])

    def test_a_source_the_commit_does_not_have_is_not_blamed_on_the_copy(self):
        with TempDir() as root:
            repo, ws = self._setup(root, "numbers.tsv", "results/gauges.txt", {})
            rec = self._run(ws)
            self.assertEqual(rec["result"]["hard_finding_count"], 1, rec["summary"])
            self.assertNotIn("inputs.number_artifacts", rec["summary"])
            head = git(repo, "rev-parse", "HEAD")
            self.assertIn(f"提交 {head[:7]} 里也没有", rec["summary"])


class RunOnlySkipTest(unittest.TestCase):
    """10-09: `loop coverage <ws> --run --only <id>` on a commit the check had already run at kept that result and said
    nothing, so a result from an earlier hour was read as a new one. The result is still kept (that is --force's job);
    the screen says so, with the time of the run it kept."""

    def _coverage(self, *args):
        import contextlib
        import io
        from loop import cli
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            cli.main(["coverage", *args])
        return out.getvalue(), err.getvalue()

    def test_a_named_check_that_is_not_rerun_says_whose_result_stands_and_how_to_rerun(self):
        with TempDir() as root:
            repo, ws = setup(root)
            with Probe(probe_check(root)):
                out, _ = self._coverage(str(ws), "--run", "--only", "probe")
                self.assertIn("这次跑了：probe", out)
                at = V.load_run(ws, "probe")["at"]
                out, _ = self._coverage(str(ws), "--run", "--only", "probe")
                self.assertEqual(V.load_run(ws, "probe")["at"], at, "kept, not rerun: the behaviour is unchanged")
                said = [ln for ln in out.splitlines() if "probe" in ln and "--force" in ln]
                self.assertEqual(len(said), 1, out)
                self.assertIn("沿用", said[0])
                self.assertIn(at[:16].replace("T", " "), said[0], "the time of the run that was kept")
                out, err = self._coverage(str(ws), "--run", "--only", "probe", "--json")
                self.assertEqual([s["id"] for s in json.loads(out)["skipped"]], ["probe"])
                self.assertIn("--force", err, "a JSON reader's screen is told too")
                out, _ = self._coverage(str(ws), "--run", "--only", "probe", "--force")
                self.assertIn("这次跑了：probe", out)
                self.assertNotIn("沿用", out)
                self.assertNotEqual(V.load_run(ws, "probe")["at"], at)
