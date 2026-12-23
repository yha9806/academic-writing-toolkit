"""New prose, the venue's words and the author's rules, in the audits and in the loop: what counts as a new section,
what the loop does when one is outside, and what the terminology audit takes for the draft's words. Synthetic text."""
import json
import random
import subprocess
import sys
import unittest
from pathlib import Path

from fixtures import TempDir
from loop import catalogue as K
from loop import config as C
from loop import coverage as V
from test_chinese_input import SCRIPTS, changes, module, write_pairs
from test_coverage import INTRO, Probe, commit, setup

WORDS = "river bridge gauge float record team valley winter paper sample level north town water survey stone".split()
LENGTHS = [9, 12, 15, 18, 20, 22, 26, 30, 40, 45, 50]


def sent(n, rng, end="."):
    return "The " + " ".join(rng.choice(WORDS) for _ in range(n - 1)) + end


def shaped(n, rng, end="."):
    """n sentences with the venue's mix of lengths."""
    ls = (LENGTHS * (n // len(LENGTHS) + 1))[:n]
    rng.shuffle(ls)
    return [sent(x, rng, end) for x in ls]


def venue(root, docs=6, n=220):
    d = Path(root) / "venue"
    d.mkdir()
    for i in range(docs):
        rng = random.Random(i)
        (d / f"d{i}.txt").write_text(" ".join(sent(rng.choice(LENGTHS), rng) for _ in range(n)), encoding="utf-8")
    return d


def versions(root, old, new):
    for d, files in (("base", old), ("cur", new)):
        for name, ss in files.items():
            (Path(root) / d).mkdir(exist_ok=True)
            (Path(root) / d / name).write_text(" ".join(ss), encoding="utf-8")
    return ["--target", Path(root) / "cur", "--base", Path(root) / "base"]


PHRASES = [0] * 6 + [1] * 6 + [2] * 5 + [3, 4, 5]   # "of silt" phrases in a venue sentence: one in ten has more than 3


def silt(k, rng):
    """A sentence with k prepositional phrases, its length drawn apart from them."""
    body = ["The", rng.choice(WORDS), rng.choice(WORDS), rng.choice(WORDS), "reads"] + ["of", "silt"] * k
    return " ".join(body + [rng.choice(WORDS) for _ in range(max(0, rng.choice(LENGTHS) - len(body)))]) + "."


def semicolons(out):
    return sum("semicolon" in r["flags"] for r in out["sentences"])


SEMI = "; it stays."


class NewSectionTest(unittest.TestCase):
    def test_sentences_slipped_in_all_over_a_draft_are_never_a_section(self):
        rng = random.Random(1)
        old = shaped(60, rng)
        new = [x for i, s in enumerate(old) for x in ([s, sent(12, rng, SEMI)] if i < 30 else [s])]
        with TempDir() as root:
            out = changes(*versions(root, {"a.txt": old}, {"a.txt": new}), "--baseline", venue(root))
        self.assertIsNone(out["block"])
        self.assertEqual(semicolons(out), 30)

    def test_a_run_of_added_sentences_is_a_section_and_one_beside_it_is_not(self):
        rng = random.Random(2)
        old = shaped(40, rng)
        with TempDir() as root:
            out = changes(*versions(root, {"a.txt": old, "b.txt": old[:20]},
                                    {"a.txt": old + shaped(33, rng, SEMI), "b.txt": [sent(12, rng, SEMI)] + old[:20]}),
                          "--baseline", venue(root))
        self.assertEqual((out["block"]["sentences"], out["block"]["sections"][0]["where"]), (33, "a.txt"))
        self.assertEqual({(r["where"], r["new_section"]) for r in out["sentences"]}, {("a.txt", True), ("b.txt", False)})
        self.assertEqual(semicolons(out), 34)

    def test_a_revised_sentence_or_one_kept_does_not_end_a_section_and_several_kept_do(self):
        sc = module("audit-sentence-changes.py")
        rng = random.Random(3)
        new, kept, was = shaped(30, rng), sent(14, rng), sent(14, rng)
        for middle, changed, n in ((was, [("f", ["old"], [was])], 1), (kept, [], 1)):
            ch = [("f", [], [s]) for s in new] + changed
            self.assertEqual(len(sc.new_sections(ch, {"f": new[:15] + [middle] + new[15:]}, False)), n)
        mixed = [x for i, s in enumerate(new) for x in ([s, sent(9, rng)] if i % 6 == 5 else [s])]
        self.assertEqual(sc.new_sections([("f", [], [s]) for s in new], {"f": mixed}, False), [])

    def test_one_kept_sentence_may_stand_anywhere_in_a_section(self):
        sc = module("audit-sentence-changes.py")
        rng = random.Random(13)
        new, a, b = shaped(33, rng), sent(14, rng), sent(15, rng)
        find = lambda cur: [len(x) for _, x in sc.new_sections([("f", [], [s]) for s in new], {"f": cur}, False)]   # noqa: E731
        for at in (3, 9, 24, 30):
            self.assertEqual(find(new[:at] + [a] + new[at:]), [33], at)
        self.assertEqual(find(new[:20] + [a, b] + new[20:]), [33])
        for cur in (new[:30] + [a, b] + new[30:31], new[:30] + [a] + new[30:31], new[:1] + [a, b, a] + new[1:31],
                    new[:30] + [a, b] + new[30:31] + [a, b] + new[31:32]):
            self.assertEqual(find(cur), [30], "a sentence slipped in beside a section is not in it")
        self.assertEqual(find(new[:10] + [a, b] + new[10:20] + [a, b] + new[20:30]), [], "4 old sentences to 30 new")
        self.assertEqual(find(new[:20] + [x for s in new[20:] for x in (a, s)]), [], "a run, then sentences slipped in")

    def test_revisions_beyond_the_gap_end_a_section(self):
        sc = module("audit-sentence-changes.py")
        rng = random.Random(16)
        new, was = shaped(30, rng), [sent(14, rng) for _ in range(3)]
        for n, want in ((2, [30]), (3, [])):
            ch = [("f", [], [s]) for s in new] + [("f", ["old"], [w]) for w in was[:n]]
            self.assertEqual([len(x) for _, x in sc.new_sections(ch, {"f": new[:15] + was[:n] + new[15:]}, False)], want)

    def test_one_part_unlike_anything_in_the_venue_is_not_hidden_by_the_other(self):
        sc = module("audit-sentence-changes.py")
        rng = random.Random(14)
        v = {"doc_lengths": [[rng.choice(LENGTHS) for _ in range(200)] for _ in range(6)]}
        usual = v["doc_lengths"][0][:40]
        self.assertEqual(sc.block_shape(usual + usual, v, 10)["outside"], [])
        got = sc.block_shape(usual + usual + [40, 45] * 20, v, 10)
        self.assertEqual(got["outside"], [])
        data = {"block": {"sentences": 120, "outside": [], "sections": [got]}, "sentences": [], "changed": 120, "flagged": 0,
                "issues": []}
        self.assertIn("只提示", V.interpret("sentence-changes", 0, json.dumps(data), "")[1])
        self.assertEqual(got["metrics"]["long_share"]["parts_beyond"], [3])

    def test_pairs_are_a_section_only_when_declared(self):
        rng = random.Random(4)
        with TempDir() as root:
            v = venue(root)
            p = write_pairs(Path(root) / "p.tsv", [(f"r{i}", "", s) for i, s in enumerate(shaped(33, rng, SEMI))])
            apart, whole = changes("--pairs", p, "--baseline", v), changes("--pairs", p, "--baseline", v, "--new-section")
        self.assertEqual((apart["block"], whole["block"]["sentences"]), (None, 33))
        self.assertEqual((semicolons(apart), semicolons(whole)), (33, 33))
        long = lambda out: sum("long_for_venue" in r["flags"] for r in out["sentences"])   # noqa: E731
        self.assertGreater(long(apart), long(whole), "only a section is let its long sentences")

    def test_a_long_section_is_read_in_parts_that_the_venue_documents_reach(self):
        sc = module("audit-sentence-changes.py")
        docs = lambda *ls: {"doc_lengths": [[10] * n for n in ls]}   # noqa: E731
        self.assertEqual(sc.parts_of(50, docs(*[80] * 6)), 1)
        self.assertEqual(sc.parts_of(250, docs(*[400] * 6)), 5)
        self.assertEqual(sc.parts_of(50, docs(*[25] * 6, 400)), 2, "one long document is not a venue")
        self.assertIsNone(sc.parts_of(90, docs(*[400] * 4)))

    def test_a_section_no_venue_document_can_be_compared_with_keeps_the_single_sentence_limits(self):
        rng = random.Random(5)
        old = shaped(30, rng)
        with TempDir() as root:
            v = venue(root, docs=4, n=300)
            for i in range(60):
                (v / f"s{i}.txt").write_text(" ".join(sent(24, rng) for _ in range(20)), encoding="utf-8")
            out = changes(*versions(root, {"a.txt": old}, {"a.txt": old + shaped(33, rng, SEMI)}), "--baseline", v)
        self.assertEqual((out["block"]["sections"], out["block"]["not_judged"][0]["sentences"]), ([], 33))
        self.assertEqual(semicolons(out), 33)
        self.assertIn("没法整体判断", V.interpret("sentence-changes", 1, json.dumps(out), "")[1])


    def test_a_section_s_density_is_read_in_the_same_parts_as_its_shape(self):
        rng = random.Random(21)
        old = [silt(k, rng) for k in (0, 1, 2, 0, 1, 2) * 5]
        usual = lambda n: [silt(rng.choice(PHRASES), rng) for _ in range(n)]   # noqa: E731
        dense = lambda n: [silt(5, rng) for _ in range(n)]   # noqa: E731
        got = {}
        with TempDir() as root:
            v = Path(root) / "venue"
            v.mkdir()
            for i in range(6):
                r = random.Random(i)
                (v / f"d{i}.txt").write_text(" ".join(silt(r.choice(PHRASES), r) for _ in range(220)), encoding="utf-8")
            for name, added in (("all", dense(100)), ("one", usual(80) + dense(40)), ("none", usual(120))):
                got[name] = changes(*versions(root, {"a.txt": old}, {"a.txt": old + added}), "--baseline", v)["block"]
        part = {k: b["metrics"]["dense_prepositions"] for k, b in got.items()}
        self.assertEqual({k: b["sections"][0]["parts"] for k, b in got.items()}, {"all": 2, "one": 3, "none": 3})
        self.assertEqual((part["all"]["value"], "dense_prepositions" in got["all"]["outside"]), (1.0, True))
        self.assertEqual((len(part["all"]["heaviest"]), part["all"]["heaviest"][0]["where"]), (10, "a.txt"))
        self.assertEqual((part["one"]["outside"], part["one"]["parts_beyond"]), (False, [3]), "one part is only named")
        self.assertEqual((part["none"]["outside"], "parts_beyond" in part["none"]), (False, False))
        self.assertIn("只提示", V.interpret("sentence-changes", 0, json.dumps(
            {"block": {**got["one"], "outside": [], "sections": [{**got["one"]["sections"][0], "outside": []}]},
             "sentences": [], "changed": 120, "flagged": 0, "issues": []}), "")[1])

    def test_a_venue_read_with_a_paper_left_out_is_not_the_cached_whole_one(self):
        rng = random.Random(22)
        with TempDir() as root:
            v = venue(root, docs=7)
            argv = ["--pairs", write_pairs(Path(root) / "p.tsv", [(f"r{i}", "", s) for i, s in enumerate(shaped(33, rng))]),
                    "--baseline", v, "--venue-cache", Path(root) / "c.json"]
            whole, less = changes(*argv), changes(*argv, "--exclude", "d6*")
            again = changes(*argv, "--exclude", "d6*")
        self.assertEqual([(x["venue"]["documents"], x["venue"]["excluded"]) for x in (whole, less)], [(7, []), (6, ["d6.txt"])])
        self.assertEqual(again, less, "the cache holds what the first reading found, the paper left out included")


class LoopTest(unittest.TestCase):
    def loop(self, root, **draft):
        repo, ws = setup(root, [({"sections/01_intro.tex": INTRO + "\n"}, "v2", 1_700_000_100)])
        cfg = C.load(ws)
        cfg["target"] = {**(cfg.get("target") or {}), "venue_corpus": {"dir": str(venue(root))}}
        cfg["draft"].update(draft)
        C.save(ws, cfg)
        cfg = C.load(ws)
        self.run_check(cfg, ws)
        return Path(repo), ws, cfg

    def run_check(self, cfg, ws):
        with Probe(K.by_id("sentence-changes")):
            V.compute(cfg, ws, do_run=True)
        return V.load_run(ws, "sentence-changes")

    def write(self, repo, text, t):
        commit(repo, {"sections/01_intro.tex": INTRO + "\n" + text + "\n"}, "edit", t)

    def test_a_flagged_sentence_stays_when_more_prose_makes_a_section_of_it(self):
        rng = random.Random(6)
        with TempDir() as root:
            repo, ws, cfg = self.loop(root)
            first, rest = shaped(11, rng, SEMI), shaped(22, rng)
            self.write(repo, " ".join(first), 1_700_000_200)
            one = self.run_check(cfg, ws)
            self.assertEqual(one["verdict"], "findings")
            self.write(repo, " ".join(first + rest), 1_700_000_300)
            two = self.run_check(cfg, ws)
            self.assertEqual((two["result"]["block"] or {}).get("sentences"), 33)
            self.assertEqual((two["verdict"], semicolons(two["result"])), ("findings", 11), two["summary"])
            self.assertEqual(two["clean_head"], one["clean_head"], "the base waits for them")
            self.assertEqual(semicolons(self.run_check(cfg, ws)["result"]), 11, "and on the run after")

    def test_a_section_written_in_two_edits_reads_like_one_written_at_once(self):
        rng = random.Random(12)
        ss = shaped(33, rng, SEMI)
        got = []
        for steps in ([ss], [ss[:16], ss]):
            with TempDir() as root:
                repo, ws, cfg = self.loop(root)
                for part in steps:
                    (repo / "sections/01_intro.tex").write_text(INTRO + "\n" + " ".join(part) + "\n", encoding="utf-8")
                    r = V.worktree_check(cfg, ws)
                got.append([(s["key"], s["flags"]) for s in r["unresolved"]])
        self.assertEqual(got[0], got[1])

    def test_a_kept_flag_outlives_a_failed_run_and_a_change_of_settings(self):
        rng = random.Random(15)
        first, rest = shaped(11, rng, SEMI), shaped(22, rng)
        with TempDir() as root:
            repo, ws, cfg = self.loop(root)
            self.write(repo, " ".join(first), 1_700_000_200)
            self.run_check(cfg, ws)
            self.write(repo, " ".join(first + rest), 1_700_000_300)
            self.assertEqual(semicolons(self.run_check(cfg, ws)["result"]), 11)
            v = Path(root) / "venue"
            v.rename(Path(root) / "away")
            self.assertEqual(self.run_check(cfg, ws)["verdict"], "failed")
            self.assertEqual(self.run_check(cfg, ws)["verdict"], "failed")
            (Path(root) / "away").rename(v)
            self.assertEqual(semicolons(self.run_check(cfg, ws)["result"]), 11)
            cfg["draft"]["forbid"] = ["dash"]
            self.assertEqual(semicolons(self.run_check(cfg, ws)["result"]), 11)

    def test_accepted_flags_of_a_section_are_counted_and_the_tree_is_read_again_after_a_run(self):
        rng = random.Random(17)
        first, rest = shaped(11, rng, SEMI), shaped(22, rng)
        with TempDir() as root:
            repo, ws, cfg = self.loop(root)
            self.write(repo, " ".join(first), 1_700_000_200)
            (repo / "sections/01_intro.tex").write_text(INTRO + "\n" + " ".join(first + rest) + "\n", encoding="utf-8")
            before = V.worktree_check(cfg, ws)
            self.run_check(cfg, ws)
            after = V.worktree_check(cfg, ws)
            kept = lambda r: sum("semicolon" in s["flags"] for s in r["unresolved"])   # noqa: E731
            self.assertEqual((kept(before), kept(after)), (11, 11), "flagged before the commit and after it")
            self.write(repo, " ".join(first + rest), 1_700_000_300)
            issues = self.run_check(cfg, ws)["result"]["issues"]
            V.accepted_path(cfg).write_text("".join(f"{V.sentence_key(i['new'])}\tr\tauthor\tx\n" for i in issues), encoding="utf-8")
            done = self.run_check(cfg, ws)
            self.assertEqual((done["verdict"], len(done["accepted"])), ("ok", len(issues)), done["summary"])

    def test_a_section_outside_holds_the_turn_is_said_first_and_is_accepted_on_its_own(self):
        rng = random.Random(7)
        even = " ".join(sent(20, rng) for _ in range(30))
        with TempDir() as root:
            repo, ws, cfg = self.loop(root)
            (repo / "sections/01_intro.tex").write_text(INTRO + "\n" + even + "\n", encoding="utf-8")
            r = V.worktree_check(cfg, ws)
            section = [s for s in r["unresolved"] if s["flags"][0].startswith("整节出界")]
            self.assertEqual(len(section), 1, r)
            self.assertTrue(r["summary"].startswith("新写的 30 句整体出界"), r["summary"])
            self.assertIn(section[0]["key"], V.stop_verdict(cfg, ws) or "")
            self.write(repo, even, 1_700_000_200)
            others = [s["key"] for s in r["unresolved"] if s is not section[0]]
            ledger = V.accepted_path(cfg)
            ledger.write_text("".join(f"{k}\tr\tauthor\tx\n" for k in others + ["0" * 16]), encoding="utf-8")
            self.assertEqual(self.run_check(cfg, ws)["verdict"], "findings", "the sentences are not the section")
            ledger.write_text("".join(f"{k}\tr\tauthor\tx\n" for k in others + [section[0]["key"]]), encoding="utf-8")
            self.assertIsNone(V.stop_verdict(cfg, ws))
            self.assertEqual(self.run_check(cfg, ws)["verdict"], "ok")

    def test_the_author_s_rules_reach_the_loop_and_a_reason_does_not_clear_one(self):
        with TempDir() as root:
            repo, ws, cfg = self.loop(root, forbid=["semicolon"], skip_commands="SLOT")
            text = INTRO + "\nThe gauge reads the river; the float sinks. \\SLOT{one; two: three}\n"
            (repo / "sections/01_intro.tex").write_text(text, encoding="utf-8")
            r = V.worktree_check(cfg, ws)
            self.assertEqual([("forbidden" in s["flags"], "SLOT" in s["new"] or "two" in s["new"]) for s in r["unresolved"]],
                             [(True, False)], r)
            V.accepted_path(cfg).write_text(f"{r['unresolved'][0]['key']}\tr\tauthor\tx\n", encoding="utf-8")
            self.assertIn("写理由不算数", V.stop_verdict(cfg, ws) or "")
            cfg["draft"]["forbid"] = []
            self.assertIsNone(V.stop_verdict(cfg, ws), "the rule taken back, the draft is read again")
            ctx = {"cfg": cfg, "ws": "", "tmp": "", "inputs": {}, "head": "x"}
            for c in ("fingerprint-venue", "structure-venue", "terminology-venue", "sentence-changes"):
                argv = K.by_id(c)["argv"](ctx)
                self.assertEqual(argv[argv.index("--skip-command") + 1], "SLOT", c)
            cfg["draft"]["forbid"] = ["semicolon"]
            (repo / "sections/01_intro.tex").write_text(text.replace("river;", "river,"), encoding="utf-8")
            shown = "```\nThe gauge reads the wide river; \\SLOT{a; b} the float sinks.\n```"
            said = V.chat_rewrites(cfg, ws, shown)
            self.assertEqual([("a; b" in s["new"], "forbidden" in s["flags"]) for s in said], [(False, True)], said)
            with V.accepted_path(cfg).open("a", encoding="utf-8") as fh:
                fh.write(f"{said[0]['key']}\tthe old wording, quoted\tauthor\tx\n")
            self.assertEqual(V.chat_rewrites(cfg, ws, shown), [])


def fill(n=60, seed=8):
    rng = random.Random(seed)
    return " ".join(sent(12, rng) for _ in range(n))


class TerminologyTest(unittest.TestCase):
    def audit(self, root, draft, extra="The color was red. The team analyzes data.", name="d.md", *argv):
        v = Path(root) / "v"
        v.mkdir(exist_ok=True)
        for i in range(6):
            (v / f"d{i}.txt").write_text(fill(seed=i) + " " + extra, encoding="utf-8")
        t = Path(root) / name
        t.write_text(draft, encoding="utf-8")
        r = subprocess.run([sys.executable, str(SCRIPTS / "audit-terminology.py"), "--target", str(t), "--baseline", str(v),
                            "--json", *map(str, argv)], capture_output=True, text=True)
        return r.returncode, json.loads(r.stdout)

    def test_the_plural_analyses_is_neither_spelling_and_emphasize_is_american(self):
        with TempDir() as root:
            code, out = self.audit(root, fill() + " We ran the analyses twice.", "The team analyzes data. Analyses follow. "
                                   "The color was red.")
            self.assertEqual((code, out["spelling"], out["drift"]), (0, [], []))
        m = module("audit-terminology.py")
        v = {"emphasise", "emphasize", "resise", "resize"}
        self.assertEqual((m.spelling("emphasize", v), m.spelling("resize", v)), (("american", "emphasise"), None))

    def test_a_word_broken_at_a_line_end_is_read_as_the_document_writes_it(self):
        m = module("audit-terminology.py")
        self.assertEqual(m.join_broken("time-lapse and time-\nlapse, bridge and brid-\nge, cata-\nlogue"),
                         "time-lapse and time-lapse, bridge and bridge, catalogue")
        self.assertEqual(m.join_broken("open access, open-\naccess"), "open access, open-access")

    def test_ligatures_and_curly_apostrophes_in_the_venue_are_letters(self):
        with TempDir() as root:
            code, out = self.audit(root, fill() + " We fill this gap in today's world.",
                                   "We \ufb01ll this gap in today\u2019s world. The color was red.")
            self.assertEqual((code, set(out["stock_in_venue"])), (0, {"fill this gap", "in today's"}))

    def test_a_term_inside_a_longer_one_is_not_a_second_name(self):
        with TempDir() as root:
            fam = Path(root) / "f.tsv"
            fam.write_text("concept\tterm\n" + "".join(f"L\t{t}\n" for t in ("language model", "large language model", "LLM")),
                           encoding="utf-8")
            one = " A large language model (LLM) reads. The large language model writes."
            self.assertEqual(self.audit(root, fill() + one, "It was red color.", "d.md", "--families", fam)[1]["drift"], [])
            two = self.audit(root, fill() + one + " The language model stops. LLMs stop.", "It was red color.", "d.md",
                             "--families", fam)[1]["drift"]
            self.assertEqual(two[0]["forms"], {"language model": 1, "large language model": 1, "LLM": 1})
        used = module("audit-terminology.py").family_counts("A scene graph network.", ["scene graph", "scene graph network"])
        self.assertEqual(dict(used[0]), {"scene graph network": 1})

    def test_an_input_is_read_and_one_not_found_is_no_clean_result(self):
        with TempDir() as root:
            (Path(root) / "sec").mkdir()
            (Path(root) / "sec" / "m.tex").write_text("The colour is red.", encoding="utf-8")
            main = "\\begin{document}" + fill() + " \\input{%s}\\end{document}"
            code, out = self.audit(root, main % "sec/m", name="main.tex")
            self.assertEqual((code, [r["form"] for r in out["spelling"]]), (1, ["colour"]))
            code, out = self.audit(root, main % "sec/none", name="main.tex")
            self.assertEqual((code, out["inputs_not_read"]), (2, ["sec/none"]))
            self.assertNotIn("术语与会场一致", out["summary_zh"])
            for form in ("\\import{sec/}{m}", "\\subfileinclude{sec/m}", '\\input{"sec/m"}'):
                got = self.audit(root, "\\begin{document}" + fill() + form + "\\end{document}", name="main.tex")[1]
                self.assertEqual([r["form"] for r in got["spelling"]], ["colour"], form)
            (Path(root) / "chapters").mkdir()
            for text in ("\\input{glyphtounicode}\\begin{document}" + fill() + "\\end{document}\\input{x}",
                         fill() + " \\iffalse \\input{x} \\fi \\input{sec/m}"):
                self.assertEqual(self.audit(root, text, name="chapters/c.tex")[1]["inputs_not_read"], [], text[:30])

    def test_footnotes_and_link_text_are_read_and_an_address_ends_before_the_full_stop(self):
        with TempDir() as root:
            for name, text in (("d.md", "\n\n[^1]: Colour.\n"), ("d.md", "\n\n[b]: x.html 'Single grey'\n[c]: x.html (Grey)\n\nThe colour.\n"), ("d.md", "\n\n[Aim]: The colour is red.\n"),
                               ("d.tex", " See \\hyperref[sec:x]{the colour section}.")):
                self.assertEqual([r["form"] for r in self.audit(root, fill() + text, name=name)[1]["spelling"]], ["colour"], text)
        m = module("audit-terminology.py")
        self.assertEqual(m.ADDRESS.sub("@", "See https://x.org/a. Ask j@x.org. (www.x.org) Go."), "See @. Ask @. (@) Go.")

    def test_curly_apostrophes_in_the_author_s_lists_are_read_like_the_draft_s(self):
        with TempDir() as root:
            p = Path(root) / "p.txt"
            p.write_text("on the author\u2019s part\n", encoding="utf-8")
            out = self.audit(root, fill() + " It is on the author\u2019s part.", "It was red color.", "d.md", "--phrases", p)[1]
        self.assertEqual([x["phrase"] for x in out["stock"]], ["on the author's part"])

    def test_code_dead_branches_and_other_projects_in_latex(self):
        m = module("audit-terminology.py")
        with TempDir() as root:
            root = Path(root)
            p = root / "paper"
            for name, text in (("paper/ch1/intro.tex", "chapter intro"), ("paper/intro.tex", "root intro"),
                               ("paper/ch1/main1.tex", "\\input{intro}"), ("paper/pre.tex", "\\input{glyphtounicode}"),
                               ("other.tex", "another project")):
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                (root / name).write_text(text, encoding="utf-8")
            def read(body, before="", name="main.tex"):
                (p / name).write_text(before + "\\begin{document}" + body + "\\end{document}", encoding="utf-8")
                missing = []
                text = m.with_inputs(p / name, missing).split("\\begin{document}")[-1].split("\\end{document}")[0]
                return " ".join(text.split()), missing
            for body, want in (("a \\verb|%| b\n\nc \\verb|x| d", "a b c d"), ("a % \\verb|\nb | c", "a b | c"),
                               ("a \\iffalse x \\else y \\fi b", "a y b"), ("a \\iffalse x \\ifx p q \\fi z \\fi b", "a b"),
                               ("a \\iffalse x \\else y \\ifx p \\fi z \\fi b", "a y \\ifx p \\fi z b"),
                               ("a \\iffalse $x \\iff y$ \\fi b", "a b"), ("a \\iffalse b", "a \\iffalse b"),
                               ("a \\iffalse x \\ifarxiv p \\else q \\fi z \\fi b", "a b"),
                               ("a \\iffalse x \\ifthenelse{p}{q}{r} \\fi b", "a b"),
                               ("\\href{https://a.org/x%20y}{the report} \\lstinline{%d} b", "{the report} b"),
                               ("5\\% a \\\\% x\nb", "5\\% a \\\\ b"), ("\\import{ch1/}{main1} \\input{intro}", "chapter intro root intro"),
                               ("\\InputIfFileExists{none}{}{}a", "{}{}a")):
                self.assertEqual(read(body), (want, []), body)
            for before in ("\\let\\ifanon\\iffalse", "\\let\\ifanon=\\iffalse", "\\newcommand{\\hide}{\\iffalse}", "\\input{pre}"):
                self.assertEqual(read("a \\ifanon b \\else c \\fi d", before), ("a \\ifanon b \\else c \\fi d", []), before)
                self.assertEqual(read("a \\iffalse x \\fi b", before), ("a b", []), before)
            sub = "\\documentclass[../main]{subfiles}\\begin{document}%s\\end{document}"
            for name, text in (("ch2/s.tex", sub % "sub \\input{ch2/t}"), ("ch2/t.tex", "table"), ("ch2/c.tex", "chapter \\input{ch2/t}"),
                               ("ch2/old.tex", "% \\begin{document}")):
                (p / "ch2").mkdir(exist_ok=True)
                (p / name).write_text(text, encoding="utf-8")
            (p / ".#main.tex").symlink_to("nowhere")
            self.assertEqual(read("a \\subfile{ch2/s} b"), ("a sub table b", []))
            for name, want in (("ch2/c.tex", "chapter table"), ("ch2/s.tex", "sub table")):
                missing = []
                text = m.with_inputs(p / name, missing)
                self.assertIn(want, " ".join(text.split()), name)
                self.assertEqual(missing, [], name)
            (p / "front.tex").write_text("\\title{T} \\begin{document} abstract", encoding="utf-8")
            (p / "main.tex").write_text("\\newcommand{\\x}{macro} \\input{front} body \\end{document} parked \\input{gone}", encoding="utf-8")
            missing = []
            text = m.with_inputs(p / "main.tex", missing)
            self.assertEqual((" ".join(text.split("\\begin{document}")[-1].split()), missing), ("abstract body", []))
            self.assertEqual(read("a \\input{other}"), ("a", ["other"]), "another project's file is not the draft's")

    def test_a_venue_with_no_majority_is_said_to_leave_spelling_uncompared(self):
        with TempDir() as root:
            code, out = self.audit(root, fill() + " The colour is red.", "It was dry.")
            self.assertEqual((code, out["spelling_compared"]), (0, False))
            self.assertIn("拼写没有对照", out["summary_zh"])

    def test_what_the_page_does_not_show_as_words_is_not_spelled(self):
        tex = (" \\includegraphics[width=1cm]{figs/colour.png} \\url{https://colour.org/x} \\href{http://colour.org}{word} "
               "\\textcolor{grey}{word} {\\color{grey} word} \\bibliography{colour} \\definecolor{grey}{rgb}{0,0,0}")
        md = (" [word](http://colour.org) ![x](figs/colour.png) `colour_map` [@colour2019] https://colour.org/grey "
              "[word](figs/grey.md)\n\n[ref]: colour.html\n")
        with TempDir() as root:
            for name, text in (("d.tex", tex), ("d.md", md)):
                self.assertEqual(self.audit(root, fill() + text, name=name)[1]["spelling"], [], name)
                seen = self.audit(root, fill() + text + " \\textbf{colour}" if name == "d.tex" else fill() + " **colour**",
                                  name=name)[1]["spelling"]
                self.assertEqual([r["form"] for r in seen], ["colour"], name)


class LinksTest(unittest.TestCase):
    def test_a_phrase_whose_object_is_a_citation_opens_with_a_link_in_latex(self):
        fp, sc = module("audit-prose-fingerprint.py"), module("audit-sentence-changes.py")
        sc.FP = fp
        for text, form in (("Following \\cite{x}, we read it.", "following"), ("Unlike~\\citet{x}, we read it.", "unlike"),
                           ("Building on \\citep{a,b}, we read it.", "building on")):
            self.assertEqual(fp.opening_link(fp.strip_markup(text, ".tex"))[1].lower(), form)
            self.assertEqual(sc.opening(sc.sentences(fp.strip_markup(sc.pre_tex(text), ".tex"))[0]), form)

    def test_an_ordinary_stretch_of_the_venue_is_inside_the_range_of_its_stretches(self):
        fp = module("audit-prose-fingerprint.py")
        # every document alternates, and has one passage of 25 sentences without a link: 1 is its median stretch
        doc = [None if 90 <= i < 115 or i % 2 else 1 for i in range(200)]
        with TempDir() as root:
            text = lambda links: " ".join(("Thus, the" if x else "The") + " gauge reads the river level." for x in links)  # noqa: E731
            v = Path(root) / "v"
            v.mkdir()
            for i in range(12):
                (v / f"d{i}.txt").write_text(text(doc), encoding="utf-8")
            def read(gap):   # 40 sentences whose longest run without a link is gap
                t = Path(root) / "t.txt"
                t.write_text(text([None if (i + 1) % (gap + 1) else 1 for i in range(gap)] + [1] * (40 - gap)), encoding="utf-8")
                r = subprocess.run([sys.executable, str(SCRIPTS / "audit-prose-fingerprint.py"), "--target", str(t),
                                    "--baseline", str(v), "--min-words", "100", "--allow-overlap", "--json"],
                                   capture_output=True, text=True)
                return json.loads(r.stdout)["metrics"]["linking_opener_longest_gap"]
            usual, long = read(25), read(40)
        self.assertEqual((usual["baseline_n"], usual["baseline_stretches"]), (12, 12 * fp.STRETCHES))
        self.assertEqual((usual["value"], usual["outside_range"]), (25, False), "such a passage is in every document")
        self.assertTrue(long["outside_range"], long)


if __name__ == "__main__":
    unittest.main()
