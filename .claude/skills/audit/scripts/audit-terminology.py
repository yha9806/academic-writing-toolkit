#!/usr/bin/env python3
"""Check a draft's words against the venue's: its spelling, one concept written two ways, and stock phrases.

    python3 audit-terminology.py --target <file or dir> --baseline <venue corpus dir> [--domain <dir>]
                                 [--families <tsv>] [--phrases <file>] [--min-baseline N] [--json]

Why this exists. On 2026-10-28 a draft for a venue whose 16 papers spelled the American way in every word family
counted (none of them used a British form) carried catalogue and cataloguing, and its writer found that by counting
with a one-off script. The same count found phrases that literature on the topic used in 10 to 28 papers each and
none of the 16 venue papers did. Nothing in this toolkit read the draft's words against the venue's own.

What it reports, each with the number of venue documents that use the form, and of --domain documents when given:

  spelling  a word spelled the way the venue's minority spells. Each venue document is placed by the spelling pairs
            it uses (British colour, centre, catalogue, modelled, -ise and -yse against American color, center,
            catalog, modeled, -ize and -yze; recoloured is spelled as coloured is), by which kind it uses more. A
            draft word of the kind fewer documents use is reported, with its other spelling, even when the venue
            never uses that word in either spelling.
  drift     one concept written two ways inside the draft: a word spelled both ways; a compound closed up in one
            place and written with a hyphen or a space in another (preregistered, pre-registered); two terms of one
            concept listed in --families (a TSV with columns concept, term), except a long form defined by its
            abbreviation in brackets right after it. A hyphen against a space is left alone: English hyphenates a
            compound before a noun and leaves it open after a verb.
  stock     a phrase from the stock list below (or a --phrases file, one per line) that the draft uses and no venue
            document does, its last word singular or plural. A phrase the venue uses is not reported, however stale
            it reads.
  links     a hint, not counted in the exit: a linking word or phrase the draft uses (opening a sentence or set off
            by commas inside one, as audit-sentence-changes.py reads them) that no venue document uses, named with
            the venue's forms of the same type. The venue's 16 papers used "in contrast" as a link in 8 and "by
            contrast" in none.

Every text is read without its reference list: everything after the last line that holds only References,
Bibliography or Works Cited (a Markdown heading or \\section{References} too), unless that line comes before 30% of
the text. Without the cut, counting phrases in a corpus returned author and venue names first. The report says how
many documents had no such heading and were counted whole. A PDF is read with pdftotext -raw, which keeps the hyphen
of a word broken across lines; the word is then read the way the same document writes it unbroken, and closed when it
never does. Ligatures and curly apostrophes are read as plain letters and apostrophes. What a reader does not see as
words is left out: file names, addresses, colour names, bibliography files, code and citation keys. A venue or domain
document under 400 words, or one whose text is mostly not words, is set aside and counted.

A .tex file given as the target is read with the files it \\input's or \\include's. One that cannot be found is named, and
a run that found nothing without it exits 2: it did not read the whole draft. When as many venue documents spell the
British way as the American, or none shows either, the report says that spelling was not compared.

The counts are document counts: "0 of 16" means no venue document holds the form outside its reference list.
They say what the venue does, not what is right; a term the field has no other word for stays.

A Chinese draft is refused (chinese-prose.py beside this script says what is Chinese): the spelling pairs and stock
phrases are English, so nothing in it would be compared, and "nothing reported" would read as a pass. A Chinese
sentence in an English draft is left out of the linking words.

Exit: 0 nothing reported; 1 something reported; 2 nothing to read (no prose in the target, a Chinese draft, fewer
venue documents than --min-baseline, a --families or --phrases file that is missing or empty), nothing reported while
an \\input file of the target was not found, or an argument it does not recognise.
"""
import argparse
import csv
import importlib.util
import json
import re
import shutil
import subprocess
import sys
import unicodedata
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
SUFFIXES = {".tex", ".md", ".txt", ".pdf"}
MIN_DOC_WORDS = 400
# Space on the heading's line is any but a line break: pdftotext opens a page with a form feed, so "\fReferences" is
# a heading too (one paper in 257 kept its reference list and appendix when only spaces and tabs were allowed).
REF_LINE = re.compile(r"(?im)^[^\S\n]*(?:#+[^\S\n]*)?(?:\\(?:section|chapter)\*?\{)?[^\S\n]*"
                      r"(?:references|bibliography|works cited)[^\S\n]*\}?[^\S\n]*$|\\begin\{thebibliography\}")
LIMITS = ("not measured: a concept named two ways that --families does not list; a hyphen against an open compound; "
          "spelling pairs outside the lists and the -ise and -yse rules; names that look like a spelling (Gray, a "
          "Centre in an affiliation) are counted as words")

# ---------------------------------------------------------------- spelling pairs
# Each rule is (British pattern, American pattern, the tails that map between them). A word matching one side is
# that kind; its other spelling is the stem with the other side's tail. Only tails that both kinds inflect the same
# way are listed: "laborious", "honorary" and "vigorous" have no u in British English either.
_OUR_TAILS = ("", "s", "ed", "ing", "ings", "ful", "fully", "less", "er", "ers", "able", "ably", "ite", "ites",
              "hood", "hoods", "ly", "ise", "ised", "ising", "isation", "ize", "ized", "izing", "ization")
_OUR_STEMS = ("col", "fav", "hon", "lab", "neighb", "rum", "hum", "vig", "rig", "endeav", "harb", "flav", "od", "tum",
              "arm", "vap", "sav")
# behavioural / behavioral; "humoral" and "honorific" are spelled so in British English too, so -al stays with this one.
_BEHAVIOUR_TAILS = _OUR_TAILS + ("al", "ally", "ism", "ist", "ists")
RULES = [
    ("(" + "|".join(_OUR_STEMS) + ")our(" + "|".join(_OUR_TAILS) + ")",
     "(" + "|".join(_OUR_STEMS) + ")or(" + "|".join(_OUR_TAILS) + ")", ("our", "or"), None),
    ("(behavi)our(" + "|".join(_BEHAVIOUR_TAILS) + ")", "(behavi)or(" + "|".join(_BEHAVIOUR_TAILS) + ")",
     ("our", "or"), None),
    ("(cent|fib|theat|calib|meag|somb)r(e|es|ed|ing)", "(cent|fib|theat|calib|meag|somb)er(|s|ed|ing)", ("r", "er"),
     {"e": "", "es": "s", "ed": "ed", "ing": "ing"}),
    ("(defen|offen|preten)c(e|es|eless)", "(defen|offen|preten)s(e|es|eless)", ("c", "s"), None),
    ("(catalog|analog)u(e|es|ed|ing)", "(catalog|analog)(|s|ed|ing)", ("u", ""),
     {"e": "", "es": "s", "ed": "ed", "ing": "ing"}),
    ("(model|label|travel|signal|level|channel|tunnel|fuel|total|funnel|marvel|dial|pedal|shovel|quarrel|rival|equal|"
     "jewel)l(ed|ing|ings|er|ers)",
     "(model|label|travel|signal|level|channel|tunnel|fuel|total|funnel|marvel|dial|pedal|shovel|quarrel|rival|equal|"
     "jewel)(ed|ing|ings|er|ers)", ("l", ""), None),
]
RULES = [(re.compile("^" + b + "$"), re.compile("^" + a + "$"), mid, tails) for b, a, mid, tails in RULES]
WORDS = {"artefact": "artifact", "artefacts": "artifacts", "artefactual": "artifactual", "grey": "gray",
         "greys": "grays", "greyscale": "grayscale", "greyish": "grayish", "greyed": "grayed", "ageing": "aging",
         "aluminium": "aluminum", "enrol": "enroll", "enrols": "enrolls", "enrolment": "enrollment",
         "enrolments": "enrollments", "fulfil": "fulfill", "fulfils": "fulfills", "fulfilment": "fulfillment",
         "skilful": "skillful", "skilfully": "skillfully", "wilful": "willful", "wilfully": "willfully",
         "jewellery": "jewelry", "plough": "plow", "ploughs": "plows", "ploughed": "plowed", "ploughing": "plowing",
         "manoeuvre": "maneuver", "manoeuvres": "maneuvers", "manoeuvred": "maneuvered", "manoeuvring": "maneuvering",
         "sceptic": "skeptic", "sceptics": "skeptics", "sceptical": "skeptical", "scepticism": "skepticism",
         "mould": "mold", "moulds": "molds", "moulded": "molded", "moulding": "molding"}
WORDS_US = {v: k for k, v in WORDS.items()}
# -ise / -isation and -yse are British only where the -ize / -yze spelling of the same word is also met somewhere in
# what was read (the draft, the venue or --domain): "precise", "promise" and "pairwise" have none. The same holds the
# other way round. Words built on "size" are left out (resize, oversized), and only those: emphasize is not one.
SIZED = re.compile(r"^(?:re|over|under|out|up|down|mid|super|cap)?siz(?:e|es|ed|ing|er|ers|able)$")
ISE = re.compile(r"^([a-z]{4,}?)is(e|es|ed|ing|er|ers|ation|ations|able)$")
IZE = re.compile(r"^([a-z]{4,}?)iz(e|es|ed|ing|er|ers|ation|ations|able)$")
YSE = re.compile(r"^([a-z]{3,}?)ys(e|es|ed|ing|er|ers)$")
YZE = re.compile(r"^([a-z]{3,}?)yz(e|es|ed|ing|er|ers)$")


# A listed word under a prefix is spelled as the word is: recoloured, uncatalogued, multicentre.
PREFIXES = ("re", "un", "dis", "mis", "non", "pre", "multi", "bi", "tri", "sub", "inter", "over", "under")


def listed(w):
    if w in WORDS:
        return "british", WORDS[w]
    if w in WORDS_US:
        return "american", WORDS_US[w]
    for br, am, (bm, am_mid), tails in RULES:
        m = br.match(w)
        if m:
            tail = tails[m.group(2)] if tails else m.group(2)
            return "british", m.group(1) + am_mid + tail
        m = am.match(w)
        if m:
            back = {v: k for k, v in tails.items()} if tails else None
            return "american", m.group(1) + bm + (back[m.group(2)] if back else m.group(2))
    return None


def spelling(w, vocab):
    """("british" or "american", the other spelling) when w is one side of a pair, else None."""
    got = listed(w)
    if got:
        return got
    for p in PREFIXES:
        if w.startswith(p) and len(w) - len(p) >= 4:
            got = listed(w[len(p):])
            if got:
                return got[0], p + got[1]
    # "analyses" is the plural of "analysis" in both varieties, and far more often that than a British verb; so are
    # catalyses, paralyses, dialyses. Without a parser the form is no evidence.
    if SIZED.match(w) or w.endswith(("wise", "yses")):
        return None
    for pat, kind, mid in ((ISE, "british", "iz"), (IZE, "american", "is"), (YSE, "british", "yz"),
                           (YZE, "american", "ys")):
        m = pat.match(w)
        if m:
            other = m.group(1) + mid + m.group(2)
            return (kind, other) if other in vocab else None
    return None


# ---------------------------------------------------------------- stock phrases
# Phrases that literature on a topic uses and a venue may not: on 2026-10-28, four of them appeared in 10 to 28 of
# 257 papers on the draft's topic and in none of the 16 venue papers. Only those the venue does not use are reported.
STOCK = [
    "bridge this gap", "bridge the gap", "bridges this gap", "bridges the gap", "bridging this gap", "bridging the gap",
    "fill this gap", "fills this gap", "address this gap", "addresses this gap",
    "address these challenges", "address this challenge", "addresses these challenges", "tackle these challenges",
    "highlight the need", "highlights the need", "highlighting the need", "underscore the need", "underscores the need",
    "highlight the importance", "highlights the importance", "underscore the importance", "underscores the importance",
    "underscoring the importance", "findings highlight", "findings underscore", "findings reveal", "results highlight",
    "results underscore", "extensive experiments", "comprehensive experiments", "comprehensive benchmark",
    "comprehensive evaluation", "comprehensive analysis", "plays a crucial role", "play a crucial role",
    "plays a pivotal role", "plays a vital role", "pave the way", "paves the way", "paving the way", "shed light on",
    "sheds light on", "shedding light on", "delve into", "delves into", "delving into", "a growing body of",
    "has garnered", "have garnered", "garnered significant attention", "gained significant attention",
    "remains underexplored", "remain underexplored", "remains largely unexplored", "remain largely unexplored",
    "remains an open challenge", "it is worth noting", "it is important to note", "in the realm of",
    "the landscape of", "a myriad of", "a plethora of", "a wide array of", "unlock the potential",
    "unlocking the potential", "harness the power", "harnessing the power", "leverage the power", "a testament to",
    "rather than merely", "rather than simply", "holistic understanding", "nuanced understanding",
    "deeper understanding", "intricate interplay", "multifaceted", "seamlessly integrate", "seamlessly integrates",
    "ever-evolving", "ever-growing", "rapidly evolving", "paradigm shift", "game-changer", "cutting-edge",
    "a significant step", "marks a significant", "in today's",
]

COMPOUND_STOP = set("a an the of and or to in on at by for with from as is are was were be been it its we our they "
                    "their this that these those not no any every some one may can will would should must all each "
                    "both such more most other than then so do does did has have had up out off over under into".split())


# ---------------------------------------------------------------- reading
def module(name, file):
    path = HERE / file
    if not path.is_file():
        die(f"{file} is not beside this script; this audit reads prose the way it does")
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def die(msg):
    sys.stderr.write(f"audit-terminology: {msg}\n")
    sys.exit(2)


def pdf_text(path):
    if not shutil.which("pdftotext"):
        return None
    try:
        out = subprocess.run(["pdftotext", "-q", "-raw", str(path), "-"], capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.SubprocessError):
        return None
    return join_broken(plain(out.stdout)) if out.stdout else None


PLAIN = str.maketrans({"\u2019": "'", "\u2018": "'", "\u2010": "-", "\u2011": "-", "\u00ad": "-"})
BROKEN = re.compile(r"([A-Za-z]+)-[^\S\n]*\n\s*([A-Za-z]+)")


def plain(text):
    """Ligatures, curly apostrophes and typographic hyphens as the letters and signs a draft is typed with."""
    return unicodedata.normalize("NFKC", text).translate(PLAIN)


def join_broken(text):
    """A word broken at a line end, as the document writes it elsewhere: hyphenated when that form is the commoner one
    there, else closed. Without the hyphen a "time-/lapse" was a second way of writing "time-lapse"."""
    rest = BROKEN.sub(" ", text).lower()
    words = re.findall(r"[a-z]+", rest)
    opened = set(zip(words, words[1:]))   # "open-/access" where the document writes "open access" is a compound
    closed, hyphened = Counter(words), Counter(re.findall(r"[a-z]+-[a-z]+", rest))

    def one(m):
        a, b = m.group(1), m.group(2)
        shut = closed[(a + b).lower()]
        keep = hyphened[f"{a}-{b}".lower()] > shut or not shut and (a.lower(), b.lower()) in opened
        return a + ("-" if keep else "") + b
    return BROKEN.sub(one, text)


# What the page does not show as words. A file called colour.png or xcolor's own "gray" is not the draft's spelling.
_OPT = r"\s*(?:\[[^\]]*\]\s*)*"
_ARG = r"\{[^{}]*\}"
TEX_UNSEEN = re.compile(
    r"\\(?:includegraphics|includepdf|includesvg|url|path|nolinkurl|bibliography|bibliographystyle|addbibresource|input|include|"
    r"subfile|graphicspath|usepackage|lstinputlisting|hypersetup|color|cellcolor|rowcolor|columncolor|pagecolor|"
    r"href|textcolor|colorbox)\*?" + _OPT + _ARG
    + r"|\\hyperref\s*\[[^\]]*\]"
    + r"|\\(?:definecolor" + _OPT + _ARG + r"\s*" + _ARG + r"\s*" + _ARG + r"|fcolorbox" + _OPT + _ARG + r"\s*" + _ARG + ")")
MD_UNSEEN = re.compile(r"(?s:```.*?```)|`[^`\n]*`|(?<=\])\([^()\s]*(?:\s+\"[^\"]*\")?\)|"
                       r"(?m:^ {0,3}\[(?!\^)[^\]\n]+\]:[^\S\n]*(?:<[^>\n]*>|\S+)[^\S\n]*(?:\"[^\"\n]*\"|'[^'\n]*'|\([^()\n]*\))?[^\S\n]*$)|"
                       r"(?<![\w])-?@[\w:.#$%&+?<>~/-]*\w")
ADDRESS = re.compile(r"(?:https?://|www\.)[^\s<>\"{}|\\^`]*[^\s<>\"{}|\\^`.,;:!?)\]]|"
                     r"(?<![\w.+-])[\w.+-]{1,64}@[\w-]{1,63}(?:\.[\w-]+)+")
INPUTS = re.compile(r"\\(?:input|include|subfile|subfileinclude|InputIfFileExists)\s*\{([^{}]+)\}|"
                    r"\\(?:sub)?(?:import|inputfrom|includefrom)\*?\s*\{([^{}]*)\}\s*\{([^{}]+)\}|\\input\s+([^\s{}\\]+)")


# Seen in the order they stand: a % inside \verb starts no comment, and a \verb inside a comment is none.
TEX_CODE = re.compile(r"\\(?:lstinline\s*(?:\[[^\]\n]*\])?|mintinline\s*(?:\[[^\]\n]*\])?\s*\{[^{}\n]*\}|url|nolinkurl|path|"
                      r"href\s*(?:\[[^\]\n]*\])?)\s*\{[^{}\n]*\}|"
                      r"\\(?:verb\*?|lstinline\s*(?:\[[^\]\n]*\])?)([^\w\s*{\[])[^\n]*?\1|"
                      r"(?s:\\begin\s*\{(verbatim\*?|Verbatim|lstlisting|minted|comment)\}.*?\\end\s*\{\2\})|"
                      r"((?<!\\)(?:\\\\)*)%.*")
TEX_IF = re.compile(r"(\\newif\s*)?\\(if[A-Za-z@]*|else|fi)(?![A-Za-z@])")


def tex_source(text):
    """LaTeX without its comments, code and dead branches."""
    return without_dead(TEX_CODE.sub(lambda m: m.group(3) if m.group(3) is not None else " ", text))


def opens(m, text):
    r"""Whether this \if... needs a \fi. \iff is a sign, and \ifthenelse{...} and its like take arguments. Any other
    name counts, declared here or not: a \newif is often in the preamble's file or a package."""
    return m.group(2) not in ("else", "fi", "iff") and not re.match(r"\s*\{", text[m.end():m.end() + 20])


def without_dead(text):
    r"""text without what stands between \iffalse and its \else or \fi. An \iffalse that is a value, in
    \let\ifdraft\iffalse or \newcommand{\hide}{\iffalse}, opens nothing, and one with no \fi is left alone."""
    out, i, start, depth = [], 0, None, 0
    for m in TEX_IF.finditer(text):
        name = m.group(2)
        if start is None:
            value = re.search(r"\\(?:let|def)\s*\\[A-Za-z@]+\s*=?\s*$|\\if[A-Za-z@]+\s*=\s*$", text[max(0, m.start() - 80):m.start()])
            if name == "iffalse" and not value and not re.match(r"\s*\}", text[m.end():m.end() + 20]):
                start, depth = m.start(), 1
            elif depth and not m.group(1):   # the live \else branch of an \iffalse, to its \fi
                depth += 1 if opens(m, text) else -1 if name == "fi" else 0
                if not depth:
                    out.append(text[i:m.start()] + " ")
                    i = m.end()
        elif m.group(1) or name != "fi" and name != "else" and not opens(m, text):
            continue
        elif name == "else":
            if depth == 1:
                out.append(text[i:start] + " ")
                i, start = m.end(), None
        else:
            depth += -1 if name == "fi" else 1
            if not depth:
                out.append(text[i:start] + " ")
                i, start = m.end(), None
    return "".join(out) + text[i:]


def is_main(path):
    """A .tex LaTeX is run on: with a \begin{document}, and neither a subfile nor a standalone figure."""
    if path.name.startswith(".") or not path.is_file():
        return False
    try:
        text = TEX_CODE.sub(" ", path.read_text(encoding="utf-8", errors="replace"))
    except OSError:
        return False
    return r"\begin{document}" in text and not re.search(r"\\documentclass\s*(?:\[[^\]]*\])?\s*\{(?:subfiles|standalone)\}", text)


def main_folder(path):
    """The folder LaTeX runs in: the file's own when it is a main file, else the nearest of its own and three above it
    that holds one, else its own."""
    own = path.resolve()
    if is_main(own):
        return path.parent
    return next((d for d in list(own.parents)[:4] if any(f != own and is_main(f) for f in sorted(d.glob("*.tex")))), path.parent)


def with_inputs(path, missing, seen=None, root=None, first=None, preamble=False):
    r"""The LaTeX of path with the files it reads in their places. LaTeX looks from the main file's folder (root), and
    in a file reached by \import from that file's own (first). A file not found counts as unread only in the body: a
    preamble reads files of the TeX distribution. \InputIfFileExists expects that there may be none."""
    text = tex_source(path.read_text(encoding="utf-8", errors="replace"))
    top = root is None
    seen, root = seen or {path.resolve()}, root or main_folder(path)
    body, end = text.find(r"\begin{document}"), text.find(r"\end{document}")
    if body >= 0 and end > body and not top:   # a subfile: what stands before its own \begin{document} is not in the paper
        text = text[body + len(r"\begin{document}"):end]
        body = end = -1
    elif end >= 0 and top:   # what is parked after the end is not in the paper
        text = text[:end]

    def one(m):
        kin = m.group(3) is not None
        name = (m.group(1) or m.group(4) or str(Path(m.group(2) or "") / (m.group(3) or ""))).strip().strip('"')
        before = preamble or m.start() < body
        own_first = m.group(0).startswith("\\sub") and kin
        for base in ([path.parent, root] if own_first else [root, path.parent] if kin
                     else [b for b in (first, root, path.parent) if b]):
            for f in (base / name, base / (name + ".tex")):
                if f.is_file():
                    if f.resolve() in seen:
                        return " "
                    seen.add(f.resolve())
                    return with_inputs(f, missing, seen, root, f.parent if kin else first, before)
        if not before and not m.group(0).startswith("\\InputIf"):
            missing.append(name)
        return " "
    return INPUTS.sub(one, text)


def read(path, fp, gate, missing=None):
    """(the prose a reader sees without the reference list, one space between words; whether a list was cut). With
    missing (a list), a .tex file is read with its \\input files, and the names not found are added to it."""
    suffix = path.suffix.lower()
    if suffix == ".pdf":
        raw = pdf_text(path)
    elif suffix == ".tex" and missing is not None:
        raw = plain(with_inputs(path, missing))
    else:
        raw = path.read_text(encoding="utf-8", errors="replace")
        raw = plain(tex_source(raw) if suffix == ".tex" else raw)
    if not raw:
        return "", False
    raw = ADDRESS.sub(" ", {".tex": TEX_UNSEEN, ".md": MD_UNSEEN}[suffix].sub(" ", raw) if suffix in (".tex", ".md") else raw)
    body = fp.cut_references(raw, REF_LINE)
    cut = len(body) < len(raw)
    if suffix == ".tex":
        body = fp.strip_markup(gate.pre_tex(body), ".tex")
    elif suffix == ".md":
        body = fp.strip_markup(gate.pre_md(body), ".md")
    return re.sub(r"\s+", " ", body.replace(gate.BREAK.strip(), " ")).strip(), cut


def files(target):
    p = Path(target)
    if p.is_file():
        return [p] if p.suffix.lower() in SUFFIXES else []
    return sorted(f for f in p.rglob("*") if f.is_file() and f.suffix.lower() in SUFFIXES) if p.is_dir() else []


class Doc:
    def __init__(self, name, text):
        self.name, self.text = name, text
        self.low = text.lower()
        self.words = Counter(re.findall(r"[a-z]+", self.low))
        self.hyphened = Counter(re.findall(r"[a-z]+(?:-[a-z]+)+", self.low))


def corpus(target, fp, gate):
    """(kept documents, set aside, kept documents in which no reference list was found to cut)."""
    kept, aside, uncut = [], 0, 0
    for f in files(target):
        t, cut = read(f, fp, gate)
        if len(t.split()) < MIN_DOC_WORDS or fp.word_share(t) < fp.MIN_WORD_SHARE:
            aside += 1
            continue
        kept.append(Doc(str(f.relative_to(target)) if Path(target).is_dir() else f.name, t))
        uncut += not cut
    return kept, aside, uncut


# ---------------------------------------------------------------- counting
def phrase_pattern(phrase, case=False):
    """A stock phrase, its last word also in the plural: a venue that writes "comprehensive benchmarks" uses the
    phrase (two of 16 venue papers on 2026-10-28, which a singular-only count read as none)."""
    words = re.split(r"[\s-]+", phrase.strip())
    return re.compile(r"(?<![\w-])" + r"[\s-]+".join(map(re.escape, words)) + r"s?(?![\w-])", 0 if case else re.I)


def term_regex(term):
    """A --families term: an abbreviation in capitals matches in capitals only; a plural s is allowed."""
    body = r"\s+".join(map(re.escape, re.split(r"\s+", term.strip()))) + r"s?"
    return body if term.isupper() else f"(?i:{body})"


def family_counts(text, terms):
    """Counter of the terms in text, longest first and each place once: the "language model" in "large language model"
    is not a second name. A long form followed by its abbreviation in brackets, "support vector machine (SVM)", defines
    it, and that use of each is not a second name either: those are taken out of the second Counter returned."""
    order = sorted(terms, key=len, reverse=True)
    pat = re.compile(r"(?<![\w-])(?:" + "|".join(f"(?P<t{i}>{term_regex(t)})" for i, t in enumerate(order)) + r")(?![\w-])")
    found = [(m, order[int(m.lastgroup[1:])]) for m in pat.finditer(text)]
    used = Counter(t for _, t in found)
    named = Counter(used)
    for (m, t), (n, u) in zip(found, found[1:]):
        if t != u and re.fullmatch(r"\s*\(\s*", text[m.end():n.start()]) and re.match(r"\s*\)", text[n.end():]):
            named[t] -= 1
            named[u] -= 1
    return used, named


def holds(doc, pat, first):
    """Whether doc holds pat; first is a lower-case word the match must contain, checked before the expression."""
    return first in doc.low and pat.search(doc.text) is not None


def form_count(doc, form):
    """Occurrences of a word, a hyphenated compound or an open one in doc."""
    if " " in form:
        return len(re.findall(r"(?<![\w-])" + re.escape(form) + r"(?![\w-])", doc.low))
    if "-" in form:
        return doc.hyphened[form]
    return doc.words[form]


def docs_with(docs, fn):
    return sum(1 for d in docs if fn(d))


def placement(doc, vocab):
    """Which spelling a document uses more of: british, american, mixed (as many of each) or neither."""
    c = Counter()
    for w, n in doc.words.items():
        s = spelling(w, vocab)
        if s:
            c[s[0]] += n
    if not c:
        return "neither"
    if c["british"] == c["american"]:
        return "mixed"
    return "british" if c["british"] > c["american"] else "american"


def read_families(path):
    p = Path(path)
    if not p.is_file():
        die(f"no --families file at {path}")
    fam = {}
    with open(p, newline="", encoding="utf-8") as fh:
        for row in csv.DictReader(fh, delimiter="\t"):
            c, t = (row.get("concept") or "").strip(), plain(row.get("term") or "").strip()
            if c and t:
                fam.setdefault(c, []).append(t)
    if not fam:
        die(f"{path}: no rows with a concept and a term (columns concept, term)")
    return fam


def read_phrases(path):
    p = Path(path)
    if not p.is_file():
        die(f"no --phrases file at {path}")
    got = [x.strip() for x in plain(p.read_text(encoding="utf-8")).splitlines() if x.strip() and not x.startswith("#")]
    if not got:
        die(f"{path}: no phrase in it")
    return got


def main():
    ap = argparse.ArgumentParser(description="Check a draft's words against the venue's.")
    ap.add_argument("--target", required=True, help="the draft: a file or a directory of .tex, .md, .txt or .pdf")
    ap.add_argument("--baseline", required=True, help="the venue's published papers")
    ap.add_argument("--domain", help="literature on the draft's topic, counted beside the venue for each finding")
    ap.add_argument("--families", help="TSV with columns concept, term: the names one concept goes by")
    ap.add_argument("--phrases", help="more stock phrases, one per line")
    ap.add_argument("--min-baseline", type=int, default=5)
    ap.add_argument("--skip-command", action="append", default=[], metavar="NAME",
                    help="in .tex, drop \\NAME and its arguments before reading (repeatable): a placeholder macro")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    gate = module("sentence_changes", "audit-sentence-changes.py")
    fp = module("fingerprint", "audit-prose-fingerprint.py")
    fp.SKIP_COMMANDS[:] = a.skip_command

    unread = []
    single = Path(a.target).is_file()
    drafted = [(f, read(f, fp, gate, unread if single else None)[0]) for f in files(a.target)]
    drafted = [(f, t) for f, t in drafted if t]
    if not drafted:
        die(f"no prose in the target {a.target}" + (f"; not found: {', '.join(unread)}" if unread else ""))
    draft = Doc("draft", " ".join(t for _, t in drafted))
    if gate.is_zh(draft.text):
        die(f"the draft {a.target} is Chinese; the spelling pairs and stock phrases here are English, so nothing in it "
            "would be compared with the venue")
    venue, venue_aside, venue_uncut = corpus(a.baseline, fp, gate)
    if len(venue) < a.min_baseline:
        die(f"the baseline {a.baseline} gave {len(venue)} documents of {MIN_DOC_WORDS} words or more "
            f"({venue_aside} set aside); --min-baseline is {a.min_baseline}")
    domain, domain_aside, domain_uncut = corpus(a.domain, fp, gate) if a.domain else ([], 0, 0)
    families = read_families(a.families) if a.families else {}
    stock = STOCK + (read_phrases(a.phrases) if a.phrases else [])

    vocab = set(draft.words) | {w for d in venue + domain for w in d.words}
    nv, nd = len(venue), len(domain)

    def counts(fn):
        out = {"venue_docs": docs_with(venue, fn)}
        if domain:
            out["domain_docs"] = docs_with(domain, fn)
        return out

    placed = Counter(placement(d, vocab) for d in venue)
    venue_spelling = {k: placed.get(k, 0) for k in ("american", "british", "mixed", "neither")}
    majority = ("american" if placed["american"] > placed["british"] else
                "british" if placed["british"] > placed["american"] else None)

    marked = {w: spelling(w, vocab) for w in draft.words}
    marked = {w: s for w, s in marked.items() if s}
    spelled = []
    for w, (kind, other) in sorted(marked.items()):
        if majority and kind != majority:
            row = {"form": w, "kind": kind, "draft_count": draft.words[w], "other": other}
            row.update(counts(lambda d, w=w: d.words[w] > 0))
            row.update({"other_" + k: v for k, v in counts(lambda d, o=other: d.words[o] > 0).items()})
            spelled.append(row)

    drift = []
    for w, (kind, other) in sorted(marked.items()):
        if kind == "british" and draft.words[other]:
            forms = {w: draft.words[w], other: draft.words[other]}
            drift.append({"kind": "spelling", "forms": forms,
                          "venue_docs": {f: docs_with(venue, lambda d, f=f: d.words[f] > 0) for f in forms},
                          **({"domain_docs": {f: docs_with(domain, lambda d, f=f: d.words[f] > 0) for f in forms}}
                             if domain else {})})
    groups = {}
    for h in draft.hyphened:
        parts = h.split("-")
        if any(p in COMPOUND_STOP for p in parts):
            continue
        groups["".join(parts)] = ["".join(parts), h, " ".join(parts)]
    tokens = list(re.findall(r"[a-z]+", draft.low))
    for x, y in zip(tokens, tokens[1:]):
        if x + y in draft.words and len(x) >= 3 and len(y) >= 3 and x not in COMPOUND_STOP and y not in COMPOUND_STOP:
            groups.setdefault(x + y, [x + y, f"{x}-{y}", f"{x} {y}"])
    for closed, variants in sorted(groups.items()):
        forms = {v: form_count(draft, v) for v in variants}
        forms = {v: n for v, n in forms.items() if n}
        if closed in forms and len(forms) >= 2:
            drift.append({"kind": "compound", "forms": forms,
                          "venue_docs": {v: docs_with(venue, lambda d, v=v: form_count(d, v) > 0) for v in forms},
                          **({"domain_docs": {v: docs_with(domain, lambda d, v=v: form_count(d, v) > 0)
                                              for v in forms}} if domain else {})})
    for concept, terms in families.items():
        terms = list(dict.fromkeys(terms))
        named = family_counts(draft.text, terms)[1]
        forms = {t: named[t] for t in terms if named[t] > 0}
        if len(forms) >= 2:
            within = lambda docs: {t: sum(1 for c in cs if c[t]) for cs in   # noqa: E731
                                   [[family_counts(d.text, terms)[0] for d in docs]] for t in terms}
            drift.append({"kind": "family", "concept": concept, "forms": forms, "venue_docs": within(venue),
                          **({"domain_docs": within(domain)} if domain else {})})

    staled, stock_in_venue = [], {}
    for phrase in dict.fromkeys(stock):
        pat = phrase_pattern(phrase)
        n = len(pat.findall(draft.text))
        if not n:
            continue
        first = re.split(r"[\s-]+", phrase.strip().lower())[0]
        c = counts(lambda d, pat=pat, first=first: holds(d, pat, first))
        if c["venue_docs"]:
            stock_in_venue[phrase] = c["venue_docs"]
        else:
            staled.append({"phrase": phrase, "draft_count": n, **c})

    # Linking words and phrases, read as the changed-sentence audit reads them: one that opens a sentence or is set
    # off by commas inside one. A form no venue document uses is named with the forms of its type that the venue
    # does use. A hint, not counted: with a few dozen venue documents a sound form can be missing by chance.
    gate.FP = fp
    in_draft = Counter(f for _, t in drafted for s in gate.sentences(t) if not gate.is_zh(s) for f in gate.links(s))
    venue_links = Counter(f for d in venue for f in {f for s in gate.sentences(d.text) if 5 <= len(s.split()) <= 120
                                                     for f in gate.links(s)})
    unused = []
    for f, n in sorted(in_draft.items()):
        if venue_links[f]:
            continue
        kind = gate.link_type(f)
        same = sorted(((g, k) for g, k in venue_links.items() if kind and gate.link_type(g) == kind),
                      key=lambda x: (-x[1], x[0]))[:3]
        unused.append({"form": f, "draft_count": n, "venue_docs": 0, "type": kind, "venue_uses": dict(same)})

    issues = len(spelled) + len(drift) + len(staled)
    summary = (f"拼写与会场不一致 {len(spelled)}，同一概念两种写法 {len(drift)}，会场不用的套话 {len(staled)}"
               if issues else "没找到不一致，但有文件没读到" if unread else "术语与会场一致")
    if not majority:
        summary += "；拼写没有对照（会场看不出英式还是美式）"
    if unread:
        summary += f"；没读到 {len(unread)} 个 \\input 文件"
    summary += (f"；会场不用的连接写法 {len(unused)}（提示）" if unused else "")
    out = {"schema_version": 1, "target_files": [str(f) for f, _ in drafted], "draft_words": len(draft.text.split()),
           "inputs_not_read": unread, "spelling_compared": majority is not None,
           "venue": {"documents": nv, "set_aside": venue_aside, "no_reference_heading": venue_uncut,
                     "spelling": venue_spelling, "majority": majority},
           "domain": ({"documents": nd, "set_aside": domain_aside, "no_reference_heading": domain_uncut}
                      if a.domain else None),
           "spelling": spelled, "drift": drift, "stock": staled, "stock_in_venue": stock_in_venue,
           "links": unused, "link_forms": {f: {"draft": n, "venue_docs": venue_links[f]} for f, n in sorted(in_draft.items())},
           "issues": issues, "summary_zh": summary, "limits": LIMITS}
    if a.json:
        print(json.dumps(out, ensure_ascii=False, indent=1))
    else:
        dom = (f"; domain {nd} documents ({domain_aside} set aside, {domain_uncut} with no reference heading found)"
               if a.domain else "")
        print(f"terminology: draft {len(drafted)} file(s), {out['draft_words']} words; venue {nv} documents "
              f"({venue_aside} set aside, {venue_uncut} with no reference heading found, so counted whole){dom}")
        print(f"venue spelling, by document: American {venue_spelling['american']}, British {venue_spelling['british']}, "
              f"as many of each {venue_spelling['mixed']}, neither {venue_spelling['neither']}")
        if not majority:
            print("spelling was not compared with the venue: as many of its documents spell one way as the other, or none "
                  "shows either")
        if unread:
            print(f"not read, not found from the draft's folder: {', '.join(unread)}")
        of = lambda r, k="": (f"venue {r[k + 'venue_docs']} of {nv}"  # noqa: E731
                              + (f", domain {r[k + 'domain_docs']} of {nd}" if domain else ""))
        if spelled:
            print(f"\nspelled the way fewer venue documents spell ({len(spelled)}):")
            for r in spelled:
                print(f"  {r['form']} x{r['draft_count']} ({r['kind']}; {of(r)}); {r['other']}: {of(r, 'other_')}")
        if drift:
            print(f"\none concept written two ways in the draft ({len(drift)}):")
            for r in drift:
                name = f"{r['kind']} '{r['concept']}'" if r["kind"] == "family" else r["kind"]
                print(f"  {name}: " + ", ".join(f"{f} x{n}" for f, n in r["forms"].items())
                      + "; venue " + ", ".join(f"{f} {n}" for f, n in r["venue_docs"].items()) + f" of {nv}"
                      + ("; domain " + ", ".join(f"{f} {n}" for f, n in r["domain_docs"].items()) + f" of {nd}"
                         if domain else ""))
        if staled:
            print(f"\nstock phrases no venue document uses ({len(staled)}):")
            for r in staled:
                print(f"  {r['phrase']} x{r['draft_count']} ({of(r)})")
        if stock_in_venue:
            print("\nstock phrases the venue also uses, not reported: "
                  + ", ".join(f"{p} ({n} of {nv})" for p, n in stock_in_venue.items()))
        if unused:
            print(f"\nlinking forms no venue document uses ({len(unused)}; a hint, not counted):")
            for r in unused:
                print(f"  {r['form']} x{r['draft_count']}" + (f"; its {r['type']} links in the venue: "
                      + ", ".join(f"{g} ({k} of {nv})" for g, k in r["venue_uses"].items()) if r["venue_uses"] else ""))
        if not issues:
            print("\nnothing reported" + (" in what was read" if unread else "")
                  + ("; spelling was not compared" if not majority else ""))
        print(f"\n{LIMITS}")
    sys.exit(1 if issues else 2 if unread else 0)


if __name__ == "__main__":
    main()
