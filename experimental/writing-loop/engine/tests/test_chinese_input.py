"""Chinese input to the sentence audits, where it meets English and line breaks. Three ways it went wrong: an English
sentence that quotes Chinese was read as Chinese and lost its English findings; a paragraph wrapped at another place
was a changed paragraph; a revised word list did not reach a cached venue. And the measures written for English at the
same time as the Chinese reading (new prose as a block, short pieces, wh-words, links in the venue, terminology) on
Chinese text. Synthetic text only."""
import importlib.util
import itertools
import json
import os
import random
import shutil
import subprocess
import sys
import unittest
from pathlib import Path

from fixtures import TempDir
from loop import catalogue as K

# AWT_AUDIT_DIR: the mutated copy a red check is testing; otherwise the audit skill in this checkout.
SCRIPTS = Path(os.environ.get("AWT_AUDIT_DIR") or K.ENGINE_ROOT / ".claude" / "skills" / "audit" / "scripts")


def module(filename):
    spec = importlib.util.spec_from_file_location(filename[:-3].replace("-", "_"), SCRIPTS / filename)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def changes(*argv, scripts=SCRIPTS):
    r = subprocess.run([sys.executable, str(scripts / "audit-sentence-changes.py"), *map(str, argv), "--json"],
                       capture_output=True, text=True)
    if r.returncode not in (0, 1):
        raise AssertionError(f"exit {r.returncode}: {r.stderr[-400:]}")
    return json.loads(r.stdout)


def write_pairs(path, rows):
    path.write_text("id\told\tnew\n" + "".join("\t".join(r) + "\n" for r in rows), encoding="utf-8")
    return path


def drafts(root, base, cur, name="ch.md"):
    """Two versions of one file, compared."""
    for d, text in (("base", base), ("cur", cur)):
        (Path(root) / d).mkdir(exist_ok=True)
        (Path(root) / d / name).write_text(text, encoding="utf-8")
    return ["--target", Path(root) / "cur", "--base", Path(root) / "base"]


# English sentences that quote Chinese, each with the English around the quotation carrying what must be found.
QUOTING = [
    ("commas", "The colophon records the date.",
     "The colophon reads 乾隆御览之宝，石渠宝笈, which clearly records the date because the seal was added later."),
    ("quoted", "The colophon records the date.",
     "The colophon reads “乾隆御览之宝，石渠宝笈所藏，历代名画记录其年月与日期，皆有印章为证。”, which clearly records the "
     "date because the seal was added later."),
    ("straight", "The colophon records the date.",
     "The colophon reads \"乾隆御览之宝，石渠宝笈所藏，历代名画记录其年月与日期，皆有印章为证\", which clearly records the "
     "date because the seal was added later."),
    ("most of it", "The colophon records it.",
     "It clearly reads 乾隆御览之宝，石渠宝笈所藏，历代名画记录其年月与日期 because the seal was added later."),
]

# (text, whether it is Chinese): what decides is the language of the sentence, not of what it quotes or glosses.
LANGUAGE = [
    ("The critic praises 气韵生动，骨法用笔 here.", False),
    ("This is called 气韵生动.", False),
    ("The term 非物质文化遗产 (intangible cultural heritage) is used here.", False),
    ("The book 《历代名画记》，《图画见闻志》 and the later catalogues are cited.", False),
    ("Phrases read and let stand go in `全称量词不查：`.", False),
    ("CIDOC概念参考模型（CIDOC Conceptual Reference Model, CIDOC CRM）", True),
    ("使用LiDAR、GPS-2、RTK和GNSS设备进行测量", True),
    ("采用ResNet、VGG、BERT、GPT、LLaMA、Qwen作对比。", True),
    ("采用the Pile、C4、OpenWebText、BookCorpus、Wikipedia训练。", True),
    ("参照The Art of War的译法，我们重译了全书。", True),
    ("作者写道：“The colophon records the date of the seal.”", True),
    ("GPT-4（OpenAI，2023年发布的大型语言模型）", True),
    ("BERT、GPT、T5、LLaMA等（以下统称为预训练语言模型）。", True),
    ("“技艺离开社区就会失传。”", True),
    ("日本語の文章はひらがなを含む。", False),
]
REFERENCES = (" Smith, L. (2006). Uses of Heritage. Routledge. Cahill, J. (1994). The Painter's Practice: How Artists "
              "Lived and Worked in Traditional China. Columbia University Press. Bush, S. and Shih, H. (2012). Early "
              "Chinese Texts on Painting. Hong Kong University Press. Papineni, K., Roukos, S., Ward, T., and Zhu, W. "
              "(2002). BLEU: a method for automatic evaluation of machine translation. In Proceedings of the 40th "
              "Annual Meeting of the Association for Computational Linguistics.")


class EnglishQuotingChineseTest(unittest.TestCase):
    def test_an_english_sentence_that_quotes_chinese_keeps_its_english_findings(self):
        with TempDir() as root:
            out = changes("--pairs", write_pairs(Path(root) / "p.tsv", QUOTING))
        self.assertNotIn("language", out)
        got = {r["where"]: r for r in out["sentences"]}
        self.assertEqual(sorted(got), sorted(k for k, _, _ in QUOTING))
        for k, r in got.items():
            with self.subTest(k):
                self.assertLessEqual({"clause", "adverb"}, set(r["flags"]), r["flags"])
                self.assertIn("because", r["added"]["clauses"])
                self.assertIn("clearly", r["added"]["adverbs"])

    def test_the_language_of_a_sentence_is_the_one_around_its_quotations_and_glosses(self):
        z = module("chinese-prose.py")
        self.assertEqual([(t, z.is_chinese(t)) for t, _ in LANGUAGE], LANGUAGE)

    def test_a_chinese_text_with_a_long_english_reference_list_is_still_chinese(self):
        z = module("chinese-prose.py")
        text = "研究团队在三个村落记录了口述史，访谈对象包括手艺人、学徒和地方文化干部。所有录音都存入了县档案馆。" + REFERENCES
        self.assertLess(z.han_share(text), 0.5)
        self.assertTrue(z.is_chinese(text))

    def test_an_english_paragraph_is_not_cut_at_a_chinese_full_stop_inside_its_quotation(self):
        sc = module("audit-sentence-changes.py")
        sc.FP = sc.fingerprint()
        for quote in ("“漂移影响少数站点。但是没有证据。”", "\"漂移影响少数站点。但是没有证据。\"",
                      "``漂移影响少数站点。但是没有证据。''", "`漂移影响少数站点。但是没有证据。`"):
            with self.subTest(quote):
                one = f"The engineer wrote {quote} in the station’s log [3, 4] because the gauge had failed."
                two = "The log was then lost for many years."
                self.assertEqual(sc.sentences(f"The book calls {quote} station-wide drift. {two}"),
                                 [f"The book calls {quote} station-wide drift.", two])
                self.assertEqual(sc.sentences(f"{one} {two}"), [one, two])
        # A sentence that ends with its quotation still ends there, in either language.
        self.assertEqual(sc.sentences("The engineer wrote “漂移影响少数站点。” The log was then lost for many years."),
                         ["The engineer wrote “漂移影响少数站点。”", "The log was then lost for many years."])
        self.assertEqual(sc.sentences("有学者认为：“技艺离开社区就会失传。”p值小于0.05，差异显著。"),
                         ["有学者认为：“技艺离开社区就会失传。”", "p值小于0.05，差异显著。"])


class WrappedLinesTest(unittest.TestCase):
    BASE = ("研究团队在三个村\n落使用\nLiDAR记录了庙宇，由\n于经费有限，\n没有录像。有学者认为：“技艺离开社区就会失传。\n”所有录音都存入了"
            "县档案馆—\n—这是惯例^\n［9, 10］^。\n")
    FLAT = ("研究团队在三个村落使用LiDAR记录了庙宇，由于经费有限，没有录像。有学者认为：“技艺离开社区就会失传。”所有录音都存入了"
            "县档案馆——这是惯例^［9, 10］^。\n")

    def test_chinese_lines_wrapped_elsewhere_are_not_a_change(self):
        for name in ("ch.md", "ch.tex"):
            for a, b in ((self.BASE, self.FLAT), (self.FLAT, self.BASE)):
                with self.subTest(name=name, wrapped_first=a is self.BASE), TempDir() as root:
                    out = changes(*drafts(root, a, b, name))
                    self.assertEqual(out["compared"]["base_sentences"], 3)
                    self.assertEqual((out["changed"], out["sentences"]), (0, []))

    def test_a_marker_word_split_by_a_line_break_is_read_and_a_real_edit_is_still_found(self):
        with TempDir() as root:
            out = changes(*drafts(root, "研究团队在三个村落记录了口述史。\n", "研究团队在三个村落记录了口述史，由\n于经费有限没有录像。\n"))
        self.assertEqual([r["added"].get("clauses") for r in out["sentences"]], [["由于"]])
        self.assertIn("由于经费有限", out["sentences"][0]["new"])

    def test_chinese_wrapped_inside_an_english_paragraph_is_read_the_same_way(self):
        sc = module("audit-sentence-changes.py")
        sc.FP = sc.fingerprint()
        english = ("The gauges were read every week by the same engineer and the log was kept in the station. "
                   "The readings were then copied by hand into the register that the county still holds.")
        self.assertFalse(sc.is_zh(f"{english} 记录完整。由于经费有限，没有录像。"))
        got = sc.sentences(f"{english} 记录完整。由\n于经费有限，没有录像。")
        self.assertEqual(got[-1], "由于经费有限，没有录像。")
        with TempDir() as root:
            out = changes(*drafts(root, "The term 非物质\n文化遗产 is used here for all of them.\n",
                                  "The term 非物质文化遗产 is used here\nfor all of them.\n"))
        self.assertEqual((out["changed"], out["sentences"]), (0, []))

    def test_a_claim_bound_in_the_ledger_is_found_across_a_line_break(self):
        with TempDir() as root:
            ledger = Path(root) / "claims.tsv"
            ledger.write_text("id\tclaim\nC1\t使用LiDAR记录了十条河流\n", encoding="utf-8")
            out = changes(*drafts(root, "研究团队使用\nLiDAR记录了十\n条河流的全部站点。\n", "研究团队使用LiDAR记录了部分河流的全部站点。\n"),
                          "--ledger", ledger)
        self.assertEqual([r.get("ledger_rows") for r in out["sentences"]], [["claims.tsv:2"]])


class VenueCacheTest(unittest.TestCase):
    def test_a_revised_word_list_is_measured_again_not_read_from_the_cache(self):
        with TempDir() as root:
            root = Path(root)
            scripts = root / "scripts"
            shutil.copytree(SCRIPTS, scripts, ignore=shutil.ignore_patterns("__pycache__"))
            venue = root / "venue"
            venue.mkdir()
            names = ["".join(c) for c in itertools.permutations("山水田林路桥河村镇县城乡墙瓦木石土金火云雨雪风霜江湖海岛", 2)]
            for d in range(6):
                (venue / f"d{d}.txt").write_text("".join(
                    f"调查显示{names[(200 * d + i) % len(names)]}地区的记录往往保存完整，读数每年更新。" for i in range(200)),
                    encoding="utf-8")
            pairs = write_pairs(root / "p.tsv", [("a", "研究团队在三个村落记录了口述史。", "研究团队在三个村落往往记录了口述史。")])
            argv = ["--pairs", pairs, "--baseline", venue, "--venue-cache", root / "cache.json"]
            self.assertEqual(changes(*argv, scripts=scripts)["venue"]["p90"]["adverbs"], 1)
            f = scripts / "chinese-prose.py"
            old = '("往往", r"往往"),'
            text = f.read_text(encoding="utf-8")
            self.assertEqual(text.count(old), 1)
            f.write_text(text.replace(old, old + ' ("显示", r"显示"),'), encoding="utf-8")
            self.assertEqual(changes(*argv, scripts=scripts)["venue"]["p90"]["adverbs"], 2)


CHARS = "山水田林路桥河村镇县城乡墙瓦木石土金火云雨雪风霜江湖海岛"


def chinese(n, rng):
    """A sentence of n characters."""
    return "".join(rng.choice(CHARS) for _ in range(n)) + "。"


def english(n, rng):
    return "The " + " ".join("".join(rng.choice("bcdfgk") + rng.choice("aiou") for _ in range(3)) for _ in range(n - 1)) + "."


class ChineseAndTheNewerMeasuresTest(unittest.TestCase):
    LENGTHS = [14, 14, 20, 24, 28, 32, 36, 42, 48, 60, 66, 72]   # characters; 60 and more are long (35 words: 56)

    def venue(self, root, make, lengths, link=""):
        d = Path(root) / "venue"
        d.mkdir()
        for i in range(6):
            rng = random.Random(i)
            ss = [make(rng.choice(lengths), rng) for _ in range(200)]
            if link and i < 4:
                ss[10] = link
            (d / f"d{i}.txt").write_text(" ".join(ss) if make is english else "".join(ss), encoding="utf-8")
        return d

    def test_a_new_chinese_section_is_judged_as_a_block_in_characters(self):
        rng = random.Random(99)
        with TempDir() as root:
            venue = self.venue(root, chinese, self.LENGTHS)
            even = write_pairs(Path(root) / "even.tsv", [(f"e{i}", "", chinese(40, rng)) for i in range(30)])
            shaped = self.LENGTHS * 3
            rng.shuffle(shaped)
            like = write_pairs(Path(root) / "like.tsv", [(f"v{i}", "", chinese(n, rng)) for i, n in enumerate(shaped)])
            a, b = (changes("--pairs", p, "--new-section", "--baseline", venue) for p in (even, like))
        self.assertEqual((a["block"]["sentences"], a["block"]["metrics"]["long_share"]["value"]), (30, 0))
        self.assertIn("long_share", a["block"]["outside"])
        self.assertGreater(b["block"]["metrics"]["long_share"]["value"], 0.2)
        self.assertLess(b["block"]["metrics"]["long_share"]["value"], 0.8)   # at 35 characters nearly all of it is long
        self.assertEqual(b["block"]["outside"], [])

    def test_a_block_holds_the_sentences_in_the_venue_s_language_only(self):
        rng = random.Random(7)
        rows = [(f"e{i}", "", english(12, rng)) for i in range(24)]
        with TempDir() as root:
            venue = self.venue(root, english, [8, 12, 16, 20, 24, 28, 36, 40])
            zh = ("z", "", "调查覆盖两类遗产：一类是传统技艺；另一类是口头传统。")
            few = changes("--pairs", write_pairs(Path(root) / "few.tsv", rows + [zh]), "--new-section", "--baseline", venue)
            block = changes("--pairs", write_pairs(Path(root) / "block.tsv", rows + [("e24", "", english(12, rng)), zh]),
                            "--new-section", "--baseline", venue)
        self.assertIsNone(few["block"])
        self.assertEqual(block["block"]["sentences"], 25)
        # The Chinese sentence is not part of the block: its colon and semicolon are its own to answer for.
        self.assertLessEqual({"colon", "semicolon"}, {f for r in block["sentences"] if r["where"] == "z" for f in r["flags"]})

    def test_a_short_piece_is_named_against_a_chinese_venue_and_never_by_a_converted_default(self):
        old = "访谈对象包括手艺人、学徒和地方文化干部，访谈在夏季完成并全部转写。"
        with TempDir() as root:
            pairs = write_pairs(Path(root) / "p.tsv", [("s", old, "访谈对象包括手艺人、学徒和地方文化干部。访谈在夏季完成并全部转写。")])
            alone = changes("--pairs", pairs)
            held = changes("--pairs", pairs, "--baseline", self.venue(root, chinese, self.LENGTHS))
        self.assertEqual((alone["sentences"][0]["flags"], alone["short_ceiling"]["value"]), ([], None))
        self.assertEqual(held["short_ceiling"]["value"], 14)
        self.assertEqual(held["sentences"][0]["short"], ["访谈在夏季完成并全部转写。"])

    def test_wh_words_are_said_to_be_unmeasured_and_an_english_sentence_beside_keeps_its_ceiling(self):
        zh = ("z", "", "调查记录了 which 和 where 两个词在问卷中的用法。")
        en = ("e", "", "We ask what the gauge reads and where the float sits.")
        with TempDir() as root:
            alone = changes("--pairs", write_pairs(Path(root) / "a.tsv", [zh]))
            mixed = changes("--pairs", write_pairs(Path(root) / "b.tsv", [zh, en]))
        self.assertIsNone(alone["wh_ceiling"])
        self.assertIn("question words", alone["limits"])
        self.assertNotIn("wh", alone["sentences"][0]["flags"] + list(alone["sentences"][0]["added"]))
        self.assertEqual(mixed["wh_ceiling"], {"value": 1, "from": "default"})
        self.assertIn("wh", {r["where"]: r for r in mixed["sentences"]}["e"]["flags"])

    def test_a_list_is_not_folded_in_chinese_and_the_set_of_new_sentences_is_in_one_language(self):
        rng = random.Random(11)
        rows = [("n", "", "三次测量的结果是 0.32, 0.10, 0.25 和 0.40。")] + [(f"c{i}", "", chinese(40, rng)) for i in range(29)]
        rows.append(("e", "", "However, the scores are 0.32, 0.10, 0.25 and 0.40, which is where the gauge stops."))
        with TempDir() as root:
            out = changes("--pairs", write_pairs(Path(root) / "p.tsv", rows), "--new-section", "--baseline",
                          self.venue(root, chinese, self.LENGTHS))
        by = {r["where"]: r for r in out["sentences"]}
        self.assertEqual((by["n"]["features_new"]["commas"], by["n"]["lists"], by["n"]["folded_away"]), (2, 0, []))
        self.assertEqual((by["e"]["features_new"]["commas"], by["e"]["folded_away"]), (1, ["commas"]), "the English one is")
        self.assertIn("as one item", out["limits"])
        got = out["new_prose"]
        self.assertEqual((got["sentences"], got["other_language"], sorted(got["metrics"])), (30, 1, ["linking_opener_share"]))
        self.assertIn("dense_commas", out["block"]["metrics"])

    def test_an_opening_link_and_a_forbidden_mark_are_read_in_chinese(self):
        old = "研究团队在三个村落记录了口述史。"
        rows = [("o", old, "然而，研究团队在三个村落记录了口述史。"), ("f", old, "研究团队记录了一件事：三个村落的口述史。")]
        with TempDir() as root:
            venue = self.venue(root, chinese, self.LENGTHS, link="然而，" + "山水田林路桥河村镇县城乡墙瓦木石土金。")
            out = changes("--pairs", write_pairs(Path(root) / "p.tsv", rows), "--forbid", "colon", "--baseline", venue)
            english_run = changes("--pairs", write_pairs(Path(root) / "q.tsv", rows[:1] + [
                (f"e{i}", "The gauge reads the river level.", "However, the gauge reads the river level.") for i in range(2)]))
        by = {r["where"]: r for r in out["sentences"]}
        self.assertEqual((by["o"]["flags"], by["o"]["links_added_opening"]), ([], ["然而"]))
        self.assertEqual((out["links_in_venue"]["forms"], out["wh_ceiling"]), ({"然而": 4}, None))
        self.assertEqual(by["f"]["forbidden"], ["colon"])
        self.assertEqual(english_run["links_added_opening"], {"however": 2, "然而": 1})

    def test_a_link_is_not_counted_in_a_venue_of_the_other_language(self):
        rows = [(f"e{i}", "The gauge reads the river level.", "However, the gauge reads the river level.") for i in range(2)]
        rows.append(("z", "研究团队在三个村落记录了口述史。", "然而，研究团队在三个村落记录了口述史。"))
        with TempDir() as root:
            pairs = write_pairs(Path(root) / "p.tsv", rows)
            venue = self.venue(root, english, [8, 12, 16, 20, 24])
            out = changes("--pairs", pairs, "--baseline", venue)
            text = subprocess.run([sys.executable, str(SCRIPTS / "audit-sentence-changes.py"), "--pairs", str(pairs),
                                   "--baseline", str(venue)], capture_output=True, text=True)
        self.assertEqual(out["links_in_venue"]["forms"], {"however": 0})
        self.assertIn("however x2 (venue 0 of 6), 然而 x1;", text.stdout)

    def test_a_chinese_venue_read_from_the_cache_is_the_same_venue(self):
        rng = random.Random(3)
        with TempDir() as root:
            argv = ["--pairs", write_pairs(Path(root) / "p.tsv", [(f"e{i}", "", chinese(40, rng)) for i in range(30)]),
                    "--baseline", self.venue(root, chinese, self.LENGTHS), "--venue-cache", Path(root) / "c.json"]
            self.assertEqual(changes(*argv), changes(*argv))

    def test_the_terminology_audit_refuses_a_chinese_draft_and_leaves_chinese_out_of_an_english_one(self):
        rng = random.Random(5)
        body = " ".join(["The gauge reads the river at the bridge every day."] * 30)
        with TempDir() as root:
            venue = self.venue(root, english, [8, 12, 16, 20, 24])
            got = {}
            for name, text in (("zh", "研究团队在三个村落记录了口述史。" + "".join(chinese(30, rng) for _ in range(40))),
                               ("en", body + " 访谈在夏季完成。然而，研究团队在三个村落记录了口述史。 " + body)):
                (Path(root) / f"{name}.md").write_text(text, encoding="utf-8")
                got[name] = subprocess.run([sys.executable, str(SCRIPTS / "audit-terminology.py"), "--target",
                                            str(Path(root) / f"{name}.md"), "--baseline", str(venue), "--json"],
                                           capture_output=True, text=True)
        self.assertEqual((got["zh"].returncode, got["zh"].stdout), (2, ""))
        self.assertIn("is Chinese", got["zh"].stderr)
        self.assertEqual(got["en"].returncode, 0, got["en"].stderr)
        self.assertEqual(json.loads(got["en"].stdout)["link_forms"], {})


if __name__ == "__main__":
    unittest.main()
