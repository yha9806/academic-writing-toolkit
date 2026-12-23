#!/usr/bin/env python3
"""Check each rewritten sentence against the sentence it replaced, and against the venue's own sentences.

    python3 audit-sentence-changes.py --target <file or dir> --base <file or dir> [--baseline <dir>] [--carriers <file>] [--json]
    python3 audit-sentence-changes.py --pairs <tsv with columns id, old, new> [--baseline <dir>] [--new-section] [--json]
    (a pairs file may add the columns verdict and reason once the author has read the rewrites; --new-section says that
     its added rows are one new section in reading order)
    (either form: --exclude GLOB, repeatable, leaves the authors' own papers out of the baseline)
    (either form: --venue-cache <file> keeps the venue's measured sentences between runs, and --forbid semicolon,
     --forbid colon or --forbid dash names a construction the author has ruled out)

audit-prose-fingerprint.py and audit-prose-structure.py measure a whole document: rates per 1,000 words and
distributions across sections. A dozen rewritten sentences barely move those rates, and neither audit reads a
proposal that has not yet been applied. On one real round of proposed corrections most rewrites came back longer
than the sentences they replaced, several added an explanatory colon or a semicolon (the construction the venue
audit had already flagged in that manuscript), and others added a relative clause, a participial phrase or an
adjective. Neither document audit could see it: the rewrites sat in a separate file, and once applied they were a
few sentences in fifteen thousand words.

So this reads sentences one at a time, and only the ones that changed. Every changed sentence is judged; none is
waved through for lack of a predecessor. A sentence of the target that does not occur in the base is paired with
the most similar base sentence that no longer occurs (a revision). If it has none, it may be a piece of a sentence
that was split (most of its words come from one old sentence) or the result of a merge (it holds most of the words
of several old sentences); a split is judged as the old sentence against the sum of its pieces, a merge as the sum
of the old sentences against the new one. What is left is an addition, judged against the venue.

For a revision, a split or a merge it reports what the rewrite added: words (three or more), subordinate clauses
counted as occurrences gained (dropping one "because" and adding one "which" is still an added clause), adverbs and
modifiers counted net (swapping one term for another adds none), commas (when punctuation as a whole grew), colons, semicolons,
dashes, parentheses, subordinate clauses, adverbs, modifiers, prepositional phrases (two or more), a subordinate
opener. A merge is flagged as such: it is how short sentences become long ones. An addition is flagged for any
colon, semicolon, dash or worded parenthesis, and for length or density above the venue's 75th percentile of
sentences (pooled across its documents: one sentence is compared with published sentences, not with documents); a
revision that grows past the 90th is flagged for that too. Without --baseline additions are held to default ceilings
measured on one journal, and the report says so.

Wh-words (what, where, whether, which, who, whom, whose, how, why, when) are counted apart from clauses, "what" and
"how" included. A sentence that holds more than the venue's 95th percentile (one, in 16 CVPR/ICCV/ECCV papers;
without --baseline, one) is flagged wh: an addition by its count, a rewrite when it gained them. Rewriting a
wh-clause as a prepositional phrase moves the cost rather than removing it: 9 of 13 such rewrites in one round were
flagged for prepositions or modifiers instead.

Twenty-five added sentences or more that follow one another in one file, against a venue, are read as a new section
(see BLOCK_MIN; a pairs file says nothing about position, so there the caller declares it with --new-section). Each is
held to the venue's 98th percentile for words, clauses, commas and prepositions (the counts that grow with length), to
its 90th for adverbs and modifiers, and a colon, semicolon, dash or worded parenthesis is flagged as in any added
sentence. The section's long-sentence share, short-sentence share and length lag-1 are placed among windows of as many
sentences in the venue's documents, a long section in parts of at most 50 by the middle of its parts. Held one by one
to the 75th, a new section is written with no long sentence. Its density is judged whole as well: for clauses, commas,
prepositions, adverbs and modifiers, the share of its sentences above the venue's 90th percentile is placed among the
same windows, in the same parts, and above the band it is outside, with the heaviest sentences named to be read first.
A sentence dense on its own (past the 98th) is still flagged. A split that cuts out a piece under the venue's 10th
percentile of length is flagged short; a sentence compressed whole is not.

A list of numbers, formulas, or names that hold a digit or capitals ("0.61 on Elm3.1-20B, 0.28 on Elm2.5-8B and
0.55 on Oak1.5-VL-6B", "stations 12, 14, 18 and 20") is one item: it is folded to its first item before commas and
prepositions are counted, in the draft and in the venue. Its words still count. A sentence over a line only with the
list counted item by item is named apart (folded_away) and not flagged for it. Lists in Chinese are not folded.

The new and rewritten sentences are also read as a set: the share that open with a link to the sentence before, and
wh-words per 100 words, each beside the venue's documents one by one (median, range, percentile). Both are hints and
never set the exit. --exclude GLOB leaves the authors' own papers out of the venue.

Adverbs are words ending in -ly and a closed list of others (also, still, only, even, very, often, instead ...);
connectives such as however, thus and consequently are not counted. Modifiers stand in for a part-of-speech
tagger, which this stdlib script does not have: participles after a noun ("the images collected from", "applied to
characters"), a participle or adjective-suffixed word after a determiner ("a controlled test"), a comma followed by
a participle, words with adjective suffixes (-al, -ive, -ous, -ic, -able, -ful, -less, -ary; a noun stoplist
applies), a closed list of common adjectives, and hyphenated prenominal compounds. It misses adjectives outside
those forms and relative clauses opened by "that", which is not counted as a clause for the reason
audit-prose-structure.py gives. Because gains are counted, a noun such as "manual" that the suffix rule mistakes
for an adjective only matters when the rewrite introduces it.

Before splitting, LaTeX list items and figure or table captions are kept as prose (the fingerprint audit drops
them), blank lines and Markdown headings and list items end a sentence, reference and citation commands and inline comments are removed, inline math becomes one placeholder word,
footnotes become parentheses, and headings are dropped. A pairs file is read with no quoting: a stray quotation
mark stays text. A bare % in a pairs cell is a percent sign, not the start of a comment (a cell is one line, and a
comment would cut the rest of the proposal); comments in a .tex draft read with --target/--base are still removed.

The --pairs form is for proposals: run it on the rewrites before anyone reads them. The --target/--base form is for
a draft after the edit; the writing loop runs it against the last version at which it flagged nothing.

The thresholds (three words, two prepositions, the 75th and 90th percentiles) were set against one real round: a
handful of rewrites an author rejected for adding length, clauses, modifiers and punctuation, and a few dozen changes
the author accepted. That is the data they were fitted on, not a test of them. The test is a later round: give the
pairs file a verdict column (accepted or rejected, as the author decided; revised counts as rejected, empty as not
yet judged) and a reason column, and the report sets the flags against the verdicts, naming the script by its hash
so that the thresholds that judged are the ones frozen before the round. The flags are prompts to re-read a sentence, not targets: a revision
may need a clause to stay faithful to its source, and then the flag is the reason to check that it earns it.

Rounds since, each set against the script frozen before it:
- 2026-10-28, the related-work section of a computer-vision conference manuscript (the pairs and the author's words
  stay in the manuscript's private repository). Script dd0b39005caa: 16 changed sentences, 5 with a verdict, all 5
  rejected; flagged and rejected 2, not flagged but rejected 3, kept 0. The verdicts were not given sentence by
  sentence: the author chose, blind, between two versions of one paragraph, and the 5 changed sentences of the
  version not chosen inherit the rejection. With nothing kept the round says nothing about flags on sentences an
  author keeps. Of the 2 flagged, one had gained a semicolon and the other a colon opening three items (each with
  other flags); the writer kept both with a reason, and the author then asked for no semicolons. The 3 not flagged
  were a sentence given a leading "In contrast,", a rewording, and a sentence cut to seven words with ", however,"
  inside. --forbid and links_added_opening were written after this round, so it is their training data, not a test
  of them. The short flag, written later the same day, is for a split's piece; the seven-word sentence was recorded
  as a rewrite of a 20-word one, so it does not name it and the round still reads 2/0/3/0.

--forbid names a construction the author has ruled out, whatever the venue does: a sentence that gains one (an added
sentence that has one) is flagged forbidden as well, and that flag is not cleared by a reason to keep the sentence.
The exit code is still 1; the report counts forbidden sentences apart, first.

A sentence removed without a successor (nothing in the target revises, splits or merges it) is judged too. Every check
of the draft rewards deletion: word and rate ceilings fall, a sentence nobody wrote cannot be flagged. On one
manuscript a research question, three qualifiers and a denominator were deleted and every check passed. A removal is
flagged when it carried something: it matches a pattern in --carriers (one regular expression per line; the writing
loop passes the claims ledger's required wordings), or it holds a number, or a limiting qualifier (only, at most, may,
exploratory, of N, in this study ...). A flagged removal needs a reason like a flagged rewrite. The report counts
removals and flagged removals apart, so "nothing flagged" is not read as "nothing removed".

A removal is also flagged when it took an antecedent: a later sentence of the same paragraph, kept or revised, still
says "the X" (or this, these, those; at most one word between) where X is a noun of the removed sentence and no earlier
sentence of the file names X. On one manuscript an abstract lost the only sentence naming its subject, and its last
sentence, ten sentences on, still spoke of it. The whole paragraph is read because a nearer window missed that case; the
whole file triples the hits and catches nothing more. Ordinals, modals and a word followed by an article (a verb) are
not taken for nouns. A changed or added sentence that gains a share ("one of three later sensors") is flagged when the
draft states another share of the same total of the same noun ("two of the three later sensors"); the other sentences
are listed beside it. A changed, added or copied sentence of six words or more that matches another sentence of the
draft on its letters and digits (a cross-reference or a parenthesis the reader cannot see is not a difference) is
flagged as duplicating it, with the other place named; a verbatim copy is found by count, since pairing takes a
sentence the base already had as unchanged, and a move keeps the count. These need the whole draft, so the --pairs
form does not run them. The report counts each apart.

Chinese input. A sentence whose own words are Chinese (half Han characters outside what it quotes, glosses or names)
is read the Chinese way, by chinese-prose.py beside this script (its docstring has the rules and every word list);
an English sentence that quotes Chinese is read as English. Sentences end at 。！？, length is in characters with a
Latin word or number counted as one, ， 、 ： ； —— （ are the English reading's commas, colons, semicolons, dashes and
parentheses, and clauses, prepositional phrases, adverbs, modifiers (the attributive 的) and linking openers come
from closed word lists, not a parser. A threshold in words is converted to characters at 1.6 per word (three words
are five characters, a 31-word ceiling is 50); none is calibrated for Chinese. With --baseline a run whose sentences
are mostly Chinese is held to the corpus's Chinese sentences only (a corpus with too few of them is refused), and a
sentence in the run's other language to that language's default ceilings; an English run reads the corpus exactly as
before. Where a Chinese line is wrapped, and whether there is a space between Chinese and Latin, is not a change.
Wh-words are not counted in Chinese. A new section is counted, and its shape read, on the added sentences in
the venue's language, a long Chinese sentence being 56 characters (35 words); a split's short piece is flagged only
against a Chinese venue, whose 10th percentile is measured, never against a converted default.
The limits line then says what the Chinese reading measures and what it does not. Text with no Han character never
reaches that module: the English reading is unchanged.

Exit: 0 no changed sentence is flagged (including no change at all, reported as such); 1 at least one flagged;
2 nothing to compare (no prose in the target or the base, an empty or malformed pairs file, a baseline too small
to give percentiles) or an argument it does not recognise.
"""
import argparse
import csv
import difflib
import fnmatch
import importlib.util
import json
import re
import statistics
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent

SUB_WORDS = {"which", "where", "when", "while", "whereas", "although", "though", "because", "since", "unless",
             "whether", "if", "after", "before", "until", "who", "whom", "whose", "once", "whereby", "wherein"}
SUB = re.compile(r"\b(" + "|".join(sorted(SUB_WORDS)) + r")\b", re.I)
# "since" followed by a number or an -ing word is a preposition ("since 2019"); otherwise it gives a reason, which in
# this prose it does far more often than it gives a date. "once a year", "once more" and "at once" are adverbs.
TEMPORAL_PREP = re.compile(r"\bsince\s+(?:\d|\w+ing\b)|\bonce\s+(?:a|an|per|every|more|again|or|and)\b|\bonce(?=[.,;])"
                           r"|\b(?:all\s+)?at\s+once\b", re.I)
# after / before / until open a clause only when a verb follows before the next punctuation: "after we move it",
# "before the record was checked". "after a survey", "until dawn" and "after training" are prepositions. Without a
# tagger the verb is read from an auxiliary or modal, a subject pronoun right after the word, or a past tense after a
# noun; a present tense with no auxiliary ("before the model answers") is missed and read as a preposition.
# 2026-10-28: an added sentence that gave "after" as a preposition in an example was counted a clause, and so was
# "at once" before a comma (the comma stayed on the word, so the adverb rule above never removed it).
TEMPORAL_SUB = {"after", "before", "until"}
FINITE = {"is", "are", "was", "were", "am", "has", "have", "had", "do", "does", "did", "can", "could", "will", "would",
          "may", "might", "must", "should", "shall"}
SUBJECTS = {"we", "they", "it", "he", "she", "i", "you"}
DETERMINERS = {"a", "an", "the", "this", "these", "those", "its", "their", "our", "his", "her", "each", "every", "no",
               "any", "some", "such"}
CLAUSE_SPAN_END = re.compile(r"[,;:.?!()\"\u201c\u201d]|\b(?:" + "|".join(sorted(SUB_WORDS)) + r")\b", re.I)
# A question or a phrase quoted inside a sentence is mentioned, not used: the "When" in 'the prompt "When was it
# made?"' opens no clause of the sentence. A subordinator capitalised mid-sentence with a question mark after it is a
# question named without quotes ("such as Where is it?"). "such as" introduces an example, not a clause.
QUOTED = re.compile(r"\"[^\"]{1,160}\"|\u201c[^\u201d]{1,160}\u201d|``.{1,160}?''|\u2018[^\u2019]{1,160}\u2019")
AS_CLAUSE = re.compile(r"(?<!such\s)\bas\s+(?:(?:the|a|an|this|these|those|it|they|we|he|she|its|their|our)\s+)?\w+\s+"
                       r"(?:is|are|was|were|has|have|had|did|does|do|can|could|will|would|may|might|must|should|"
                       r"required|requires|expected|noted|shown|described|reported|suggested)\b", re.I)
SO_THAT = re.compile(r"\b(?:so|such)\s+that\b", re.I)
OPENER = re.compile(r"^(?:Where|When|If|Whether|Although|Though|While|Because|Since|Unless|Once|Whereas|As)\b")
PREP = re.compile(r"\b(?:of|in|for|with|by|between|from|on|at|into|across|against|within|without|under|over|"
                  r"through|about|among|beyond|via)\b", re.I)
LY = re.compile(r"\b([A-Za-z]{3,}ly)\b")
NOT_ADVERB = {"early", "family", "apply", "supply", "reply", "rely", "assembly", "anomaly", "italy", "july",
              "daily", "weekly", "monthly", "yearly", "ply", "multiply", "comply", "imply", "poly", "holy", "belly",
              "rally", "tally", "ally", "fly", "jelly", "bully", "lily", "folly",
              # adjectives more often than adverbs in this register ("is likely to"); counted as modifiers instead
              "likely", "unlikely", "costly", "timely", "friendly", "scholarly", "orderly",
              # connectives: they order an argument; the prose audits count them separately
              "consequently", "accordingly", "similarly", "conversely", "finally", "firstly", "secondly", "lastly",
              "thirdly"}
OTHER_ADVERBS = {"also", "still", "only", "even", "very", "often", "instead", "just", "rather", "quite", "already",
                 "almost", "never", "always", "merely", "perhaps", "indeed", "too", "again", "sometimes", "somewhat",
                 "seldom", "soon", "hardly", "nearly", "far", "much", "well"}
# "far", "much" and "well" are adverbs when they modify ("far fewer", "much larger", "well known"); as other parts of
# speech they rarely appear in a rewrite that did not have them before, and only gains are counted.
DET = r"(?:a|an|the|this|these|those|its|their|our|his|her|each|every|no|any|some|one|two|three|four|such|" \
      r"several|all|both|many)"
# "that" is left out: as a relative pronoun it would read the verb after it ("two that reported") as a modifier.
BE_HAVE = {"is", "are", "was", "were", "be", "been", "being", "has", "have", "had", "get", "gets", "got", "seem",
           "seems", "seemed", "appear", "appears", "appeared", "become", "becomes", "became", "remain", "remains",
           "remained", "not", "it", "they", "we", "he", "she", "i", "you", "can", "could", "will", "would", "may",
           "might", "must", "should"}
IRREGULAR_PARTICIPLES = {"given", "taken", "written", "shown", "known", "chosen", "drawn", "seen", "grown", "thrown",
                         "spoken", "broken", "hidden", "made", "built", "found", "held", "kept", "left", "set", "sent",
                         "told", "taught", "brought", "bought", "done", "cut", "put", "spent", "lost", "paid", "laid"}
PARTICIPLE = r"(?:\w{3,}ed|" + "|".join(sorted(IRREGULAR_PARTICIPLES)) + r")"
POST_PREP = r"(?:by|from|in|on|to|with|for|at|into|across|under|over|through|as|during|within|between|against|via)"
PARTICIPLE_AFTER_NOUN = re.compile(r"\b(\w+)\s+(" + PARTICIPLE + r")\s+" + POST_PREP + r"\b", re.I)
PARTICIPLE_AFTER_COMMA = re.compile(r",\s+(\w{3,}(?:ing|ed))\b")
PRENOMINAL = re.compile(r"\b" + DET + r"\s+(\w{3,}(?:ed|ing))\s+[a-z]", re.I)
ADJ_SUFFIX = re.compile(r"\b([a-z]{3,}(?:al|ive|ous|ic|able|ible|ful|less|ary))\b")
NOUN_STOP = {"manual", "manuals", "retrieval", "proposal", "signal", "journal", "material", "potential", "individual",
             "interval", "trial", "portal", "approval", "removal", "arrival", "rival", "animal", "capital", "festival",
             "terminal", "principal", "criminal", "survival", "renewal", "denial", "referral", "tutorial", "rival",
             "archive", "objective", "perspective", "initiative", "alternative", "incentive", "motive", "narrative",
             "representative", "directive", "detective", "native", "topic", "music", "logic", "public", "mechanic",
             "graphic", "fabric", "clinic", "critic", "rhetoric", "arithmetic", "epic", "traffic", "table", "variable",
             "cable", "summary", "library", "dictionary", "boundary", "vocabulary", "anniversary", "salary",
             "glossary", "commentary", "diary", "itinerary", "secretary", "sanctuary", "century", "several",
             "general", "usual", "total", "normal", "original", "local", "global", "final", "initial", "central",
             "legal", "equal", "natural", "social", "special", "digital", "visual", "textual", "cultural",
             "historical", "technical", "typical", "critical", "classical", "musical", "physical", "practical",
             "logical", "chemical", "medical", "political", "statistical", "empirical", "numerical", "vertical",
             "identical", "lexical", "theoretical", "biblical", "ethical", "optical", "radical", "tropical",
             "heuristic", "metric", "statistic", "rubric", "characteristic", "academic", "arithmetic"}
# The -al adjectives in the stoplist are real adjectives; they are removed because a manuscript's own subject words
# ("historical", "cultural", "lexical") recur in every rewrite and are not modifiers the rewrite chose to add.
COMMON_ADJ = {"new", "old", "large", "small", "big", "open", "same", "different", "other", "own", "single", "whole",
              "full", "main", "major", "minor", "key", "clear", "strong", "weak", "good", "bad", "high", "low", "long",
              "short", "wide", "broad", "narrow", "simple", "specific", "real", "true", "false", "various", "certain",
              "possible", "similar", "recent", "modern", "late", "best", "better", "worse", "worst", "rich", "poor",
              "deep", "fine", "hard", "easy", "free", "fair", "fast", "slow", "great", "entire", "overall", "prior",
              "particular", "multiple", "unique", "common", "rare", "unknown", "robust", "reliable", "relevant",
              "important", "significant", "substantial", "considerable", "notable", "strict", "careful", "novel",
              "complex", "diverse", "distinct", "explicit", "implicit", "direct", "indirect", "sharp", "trained",
              "independent", "comprehensive", "extensive", "systematic", "rigorous", "subtle", "crucial", "genuine",
              "likely", "unlikely", "costly", "timely", "friendly", "scholarly", "orderly"}
HYPHEN_PRENOMINAL = re.compile(r"\b([a-z]+(?:-[a-z]+)+)\s+(?!(?:and|or|but|nor|the|for|with|from|into|that|than|are|was|were|has|have)\b)[a-z]{3,}")
DASH = re.compile(r"---|—|―|\s--\s|\s–\s|\s-\s")
PAREN_WORDED = re.compile(r"\(([^()]*)\)")
ABBREV = re.compile(r"\b(e\.g|i\.e|et al|cf|vs|Fig|Figs|Eq|Eqs|Sec|Secs|No|approx|resp|ca)\.", re.I)
SPLIT = re.compile(r"(?<=[.!?])\s+(?=[A-Z(])")
# pre_tex puts this where LaTeX ends a unit without a full stop (a list item, a caption, a heading); the fingerprint's
# markup stripping collapses the line breaks that would otherwise have marked it.
BREAK = " \u00b6 "
FEATURES = ["words", "clauses", "commas", "colons", "semicolons", "dashes", "parentheses", "adverbs", "modifiers",
            "prepositions", "opener", "wh"]
# A revision is "longer" when it gains at least this many words. In the round the thresholds were set on, the
# rejected rewrites that grew gained well over this, and no accepted revision gained more than two.
LONGER_WORDS = 3
# Prepositional phrases gained before a revision is flagged: one is often the fact the correction adds.
MORE_PREPOSITIONS = 2
MATCH_MIN = 0.40
# What a removed sentence can carry besides a pattern the caller names. Numbers: a count, a denominator, a result.
# Qualifiers: the words that keep a claim no larger than its evidence. Both lists catch only what is written here.
REMOVED_NUMBER = re.compile(r"\d")
REMOVED_QUALIFIER = re.compile(
    r"\b(only|at most|at least|no more than|may|might|could|approximately|roughly|estimated|exploratory|"
    r"preliminary|tentative|suggests?|limited to|except|unless|in (?:this|our) (?:study|benchmark|sample|pool|setting|data)|"
    r"(?:out )?of \d+)\b|仅|只有|至多|至少|可能|大约|估计|探索性|初步|除非|在本(?:研究|基准|文)", re.I)
PIECE_MIN = 0.60   # share of a sentence's content words found in another before one is read as part of the other
VENUE_PCT = 90      # a revision that grows past this is long or dense for the venue
ADDITION_PCT = 75   # an added sentence has nothing to be compared with, so it is held to a typical published one
# Twenty-five added sentences or more, against a venue, are new prose: a new section rather than a sentence slipped
# into a paragraph. Held one by one to the 75th percentile, every sentence of a new section stays under it and the
# section loses its long sentences; on 2026-10-28 a section written against this audit had no sentence of 35 words
# or more (the venue's papers: 18-49% of their words) and a negative length lag-1. Judged that way, 59% of 960
# published sentences (60 from each of 16 CVPR/ICCV/ECCV papers, against the other 15) were flagged, and 41% at the
# 90th. So a block is held sentence by sentence to the 98th percentile for the counts that grow with length (words,
# clauses, commas, prepositions), and its shape is judged whole: the share of words in
# sentences of 35 or more, the share of sentences under the short ceiling, and the lag-1 of their lengths, each
# placed among windows of the same number of sentences in every venue document (every fifth start) and outside
# when beyond the 0.8th-99.2th percentile band (three measures, about 5% between them; the density measures below use
# its upper edge). Against whole papers instead of windows, 13 of 16 published chunks were outside on something.
# --forbid and wh still apply sentence by sentence.
# A new section is a run: added sentences that follow one another in one file, with at most SECTION_GAP revised ones
# between two of them (a sentence of a rewritten section can pair up with an old one) and at most one unchanged
# sentence for KEPT_EVERY added ones: a rewritten section may keep a sentence, and additions scattered over old prose
# are no section. A stretch at either end joins only with twice as many additions as the old sentences before it: a
# sentence slipped in beside a section is not part of it.
# Counting additions anywhere made the 25th sentence slipped in somewhere clear the flags of the other 24.
# A section is read in parts of at most PART_MAX sentences, each part's size being one that MIN_VENUE_DOCUMENTS venue
# documents reach, and placed by the median of its parts: few documents hold a window of 200 sentences, and against
# those few 31% of published 200-sentence stretches were outside a 16-paper corpus of their own journal. With parts of
# 50 and this band, up to about 10% of published stretches of 30 to 200 sentences are outside 10 to 30 papers of their
# journal and up to about 15% outside 5, most of them at 30 to 50 sentences; the band is dear at 30 sentences, where
# evenly paced prose is caught against 30 varied papers 40% of the time and at 50 nearly always. A median hides one
# odd part, so a part beyond every window of the venue is named, but does not count as outside: with 5 papers that put
# 20-33% of published 200-sentence stretches outside. With
# parts of 100 and a 95% band, up to 29% were. A section no
# such window fits is not judged as one, and its sentences keep the 75th percentile.
# The 98th was first applied to every count, and punctuation was not flagged at all, which was a mistake (2026-11-10):
# ten sentences written on purpose as machine prose were flagged 9 of 10 alone and 5 of 10 among 271 sentences,
# because adverbs held to the 98th (3) let three side by side through, "not X but rather Y" passed on two adverbs, and
# a colon, a semicolon and a dash had been handed to the fingerprint audit, whose rate per 1,000 words does not move
# for one sentence in 271. A new section does not need long sentences to have adverbs, and the venue flags a colon in 15%
# of its sentences but the draft in hand held none, so adverbs and modifiers go back to the 90th (the line a
# revision is held to) and the four punctuation flags go back to every added sentence. Published sentences carry
# them often enough (colon 15%, worded parenthesis 12%, dash 3%, semicolon 2%) that they are a prompt to re-read,
# not a finding; a block of an author who writes none sees them only when one slips in.
BLOCK_MIN = 25
SECTION_GAP = 2
PART_MAX = 50
KEPT_EVERY = 10
VENUE_WORDS = (5, 120)   # the venue's sentences are read between these lengths, and so are a new section's
BLOCK_PCT = 98
BLOCK_DEVICES = ("adverbs", "modifiers")
LONG_WORDS = 35
WINDOW_STEP = 5
BAND = (0.8, 99.2)
# A split that cuts out a piece shorter than the venue's 10th percentile of sentence length is flagged short: it adds
# a sentence boundary, and a short sentence after a long one is the long-short rhythm an author reads as machine
# prose. On 2026-10-28 an author rejected a sentence cut to seven words that no flag had named. A sentence compressed
# whole is not flagged, however short: "The survey counted bridges with cracked piers." is the plainer rewrite this
# audit is meant to let through, and a short flag on every compression would bury it. The seven-word sentence was
# recorded as a rewrite of a 20-word one, so this flag does not name it either. The 16 papers above put the 10th
# percentile at 10 words, the default.
SHORT_PCT = 10
SHORT_DEFAULT = 10
FP = None
MIN_VENUE_SENTENCES = 1000
MIN_VENUE_DOCUMENTS = 5
STOPWORDS = {"the", "a", "an", "of", "in", "for", "with", "by", "and", "or", "to", "is", "are", "was", "were", "be",
             "that", "this", "it", "its", "on", "at", "as", "from", "not", "we", "our", "their", "they", "than"}
LIMITS = ("not measured: adjectives outside the suffix and word lists, nouns used as modifiers, relative clauses "
          "opened by 'that', a comma splice beyond the comma it adds, a pronoun (it, they) a removal left without its "
          "antecedent, a noun a revision dropped, a repeat reworded rather than copied, a colon that opens a list told "
          "apart from one that restates, a clause after 'after', 'before' or 'until' whose verb is a present tense "
          "with no auxiliary, how many items a list of numbers or names holds (its commas and prepositions are counted "
          "as one item's; its words still count), a run of nouns with no preposition between them, a list of plain "
          "words told apart from a series of pauses, whether a block is dense when it has fewer than 25 added "
          "sentences or no venue document that long; the writing loop reads committed versions only")
# On 2026-10-28, 3 of the 5 rewrites an author rejected carried no flag (see the rounds in the docstring).
ACCEPTANCE = ("no flag is not acceptance: a style round is accepted by the author reading before and after blind "
              "(blind-pair.py)")


def die(msg):
    sys.stderr.write(f"audit-sentence-changes: {msg}\n")
    sys.exit(2)


# Chinese input is read by chinese-prose.py, loaded the first time a text holds a Han character: English text never
# reaches it. HAN_CHAR repeats the module's HAN_RANGE so that the test needs no module.
ZH = None
# Set while an English run reads its venue corpus: the corpus is read exactly as it was before the Chinese reading,
# Chinese sentences in it included, so that an English run's percentiles do not move.
ENGLISH_ONLY = False
HAN_CHAR = re.compile("[\u3007\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]")
ZH_END = re.compile("[\u3002\uff01\uff1f]")


def zh():
    global ZH
    if ZH is None:
        path = HERE / "chinese-prose.py"
        if not path.is_file():
            die(f"the Chinese reading is not beside this script ({path}); Chinese input cannot be read without it")
        spec = importlib.util.spec_from_file_location("chinese_prose", path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        ZH = mod
    return ZH


def is_zh(s):
    """A sentence or text read the Chinese way: its own words are Chinese, whatever it quotes."""
    return not ENGLISH_ONLY and bool(s) and bool(HAN_CHAR.search(s)) and zh().is_chinese(s)


def tokens(s):
    """What two versions of a sentence are aligned on: words, or for Chinese the units (characters, Latin words)."""
    return zh().units(s) if is_zh(s) else s.split()


def long_enough(s, words):
    """At least `words` words, or for Chinese the characters they convert to."""
    return zh().length(s) >= zh().zh_units(words) if is_zh(s) else len(s.split()) >= words


def fingerprint():
    path = HERE / "audit-prose-fingerprint.py"
    if not path.is_file():
        die(f"the fingerprint audit is not beside this script ({path}); both must read prose the same way")
    spec = importlib.util.spec_from_file_location("fingerprint", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


# ---------------------------------------------------------------- reading LaTeX

def _braced(text, start):
    """(content, end) of the brace group opening at text[start] == '{', nested groups included."""
    depth, i = 0, start
    while i < len(text):
        c = text[i]
        if c == "\\":
            i += 2
            continue
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return text[start + 1:i], i + 1
        i += 1
    return text[start + 1:], len(text)


def _replace_command(text, name, fn):
    out, i = [], 0
    pat = re.compile(r"\\" + name + r"\*?\s*(?:\[[^\]]*\])?\s*\{")
    while True:
        m = pat.search(text, i)
        if not m:
            out.append(text[i:])
            return "".join(out)
        body, end = _braced(text, m.end() - 1)
        out.append(text[i:m.start()])
        out.append(fn(body))
        i = end


def pre_tex(text):
    """LaTeX to the prose a reader sees, before the fingerprint's own stripping: lists and captions are prose here."""
    body = re.split(r"\\begin\{document\}", text, maxsplit=1)
    text = body[1] if len(body) == 2 else text
    text = re.sub(r"(?<!\\)%.*", "", text)
    text = re.sub(r"\n[ \t]*\n", BREAK, text)   # a sentence never runs across a blank line
    text = re.sub(r"\\(?:part|chapter|section|subsection|subsubsection|paragraph|subparagraph)\*?\s*(?:\[[^\]]*\])?"
                  r"\s*\{(?:[^{}]|\{[^{}]*\})*\}", BREAK, text)
    # A float becomes its caption; the table body and graphics are not sentences.
    def float_to_caption(m):
        caps = []
        _replace_command(m.group(0), "caption", lambda b: caps.append(b) or "")
        return BREAK + BREAK.join(caps) + BREAK
    text = re.sub(r"\\begin\{(figure|table)\*?\}.*?\\end\{\1\*?\}", float_to_caption, text, flags=re.S)
    text = re.sub(r"\\(?:begin|end)\{(?:itemize|enumerate|description)\}", BREAK, text)
    text = re.sub(r"\\item(?:\[[^\]]*\])?", BREAK, text)
    text = re.sub(r"\\S\s*~?\s*(?=\\(?:c|C|auto|name|page|eq|v)?ref)", " ", text)
    text = re.sub(r"\\(?:c|C|auto|name|page|eq|v)?ref\*?\{[^}]*\}", " ", text)
    text = re.sub(r"\\(?:cite\w*|parencite|textcite|autocite|footcite)\*?(?:\s*\[[^\]]*\]){0,2}\s*\{[^}]*\}", " ", text)
    text = re.sub(r"\\label\{[^}]*\}", " ", text)
    text = _replace_command(text, "footnote", lambda b: " (" + b + ") ")
    text = text.replace("\\textemdash", " --- ").replace("\\textendash", " -- ")
    text = re.sub(r"(?<!\\)\$[^$]+\$|\\\(.*?\\\)", " MATH ", text)
    return text


def pre_md(text):
    """Markdown headings, list items and blank lines end a unit of prose; without this a heading is read as the start
    of the sentence after it."""
    text = re.sub(r"(?m)^\s{0,3}#+.*$", BREAK, text)
    text = re.sub(r"(?m)^\s*(?:[-*+]|\d+[.)])\s+", BREAK, text)
    return re.sub(r"\n[ \t]*\n", BREAK, text)


def read_text(fp, path):
    suffix = path.suffix.lower()
    if suffix == ".tex":
        raw = path.read_text(encoding="utf-8", errors="replace")
        return fp.strip_markup(pre_tex(raw), ".tex")
    if suffix == ".md":
        raw = path.read_text(encoding="utf-8", errors="replace")
        return fp.strip_markup(pre_md(raw), ".md")
    return fp.load(path)


def sentence_units(text):
    """[(unit, sentence)]: a unit is what a blank line, a heading or a list item closes, a paragraph in prose. A unit
    with Chinese in it (a 。！？, or Han characters for half its units) is split the Chinese way; a piece of it that is
    not Chinese is still split by SPLIT."""
    text = ABBREV.sub(lambda m: m.group(1), re.sub(r"\s+", " ", text or ""))
    out = []
    for n, unit in enumerate(text.split(BREAK.strip())):
        if not ENGLISH_ONLY and HAN_CHAR.search(unit) and (ZH_END.search(unit) or zh().is_chinese(unit)):
            out += [(n, s) for s in zh().sentences(unit, SPLIT) if long_enough(s, 3)]
            continue
        out += [(n, s.strip()) for s in SPLIT.split(unit.strip()) if len(s.split()) >= 3]
    return out


def sentences(text):
    return [s for _, s in sentence_units(text)]


# ---------------------------------------------------------------- measuring

def _words(s):
    return re.findall(r"[A-Za-z][A-Za-z'-]*", s)


# Wh-words are counted on their own: what, where, whether, which, who, whom, whose, how, why and when. "what" and
# "how" open noun clauses and embedded questions that the clause list above leaves out; "when" is counted here too,
# as a time clause is also one more wh-clause to hold. On 2026-10-28 an author found a draft with "too many
# clauses" after the clause flag had passed it: the sentences carried what- and where-clauses one after another. In
# 16 CVPR/ICCV/ECCV papers 18% of sentences (median by paper) hold one and 1.9% hold two or more (at most 5.4%); a
# sentence is flagged wh above the venue's 95th percentile, which there is one. A question quoted or named inside a
# sentence is a mention and is not counted, as for clauses.
WH = re.compile(r"\b(what|where|whether|which|who|whom|whose|how|why|when)\b", re.I)
WH_PCT = 95
DEFAULT_WH = 1


def wh_tokens(s):
    if is_zh(s):
        return []   # not measured for Chinese; the limits line says so
    s = QUOTED.sub(" ", s)
    return [m.group(1).lower() for m in WH.finditer(s)
            if not (m.group(1)[0].isupper() and s[:m.start()].strip(" (\"'\u201c\u2018") and "?" in s[m.end():])]


def _verb_follows(rest):
    """Whether the words after after / before / until hold a verb before the next punctuation or subordinator."""
    ws = re.findall(r"[A-Za-z']+", CLAUSE_SPAN_END.split(rest, maxsplit=1)[0])[:8]
    if not ws or ws[0].lower().endswith("ing"):
        return False
    if ws[0].lower() in SUBJECTS:
        return True
    return any(w.lower() in FINITE or (i and re.fullmatch(r"[a-z]{2,}ed", w.lower())
                                         and ws[i - 1].lower() not in DETERMINERS)
               for i, w in enumerate(ws))


def clause_tokens(s):
    if is_zh(s):
        return zh().clause_tokens(s)
    s = QUOTED.sub(" ", s)
    toks = []
    for m in SUB.finditer(s):
        w = m.group(1)
        # A question named mid-sentence; a heading glued to a sentence ("1 Introduction Before ...") is not one.
        if w[0].isupper() and s[:m.start()].strip(" (\"'\u201c\u2018") and "?" in s[m.end():]:
            continue
        if w.lower() in TEMPORAL_SUB and not _verb_follows(s[m.end():]):
            continue
        toks.append(w.lower())
    for m in TEMPORAL_PREP.finditer(s):
        w = re.search(r"since|once", m.group(0), re.I).group(0).lower()
        if w in toks:
            toks.remove(w)
    toks += ["as"] * len(AS_CLAUSE.findall(s)) + ["so that"] * len(SO_THAT.findall(s))
    return toks


def adverb_tokens(s):
    if is_zh(s):
        return zh().adverb_tokens(s)
    out = []
    words = _words(s)
    for i, w in enumerate(words):
        lw = w.lower()
        if lw in OTHER_ADVERBS:
            out.append(lw)
        elif LY.fullmatch(w) and lw not in NOT_ADVERB and not (w[0].isupper() and i > 0):
            out.append(lw)
    return out


def modifier_tokens(s):
    if is_zh(s):
        return zh().modifier_tokens(s)
    out = []
    for m in PARTICIPLE_AFTER_NOUN.finditer(s):
        if m.group(1).lower() not in BE_HAVE:
            out.append(m.group(2).lower())
    out += [m.group(1).lower() for m in PARTICIPLE_AFTER_COMMA.finditer(s)]
    out += [m.group(1).lower() for m in PRENOMINAL.finditer(s)]
    low = s[0].lower() + s[1:] if s else s
    for w in ADJ_SUFFIX.findall(low):
        if w not in NOUN_STOP:
            out.append(w)
    out += [w.lower() for w in _words(s) if w.lower() in COMMON_ADJ]
    out += [m.group(1) for m in HYPHEN_PRENOMINAL.finditer(low)]
    return out


def worded_parentheses(s):
    """Parentheses holding a lowercase word: an aside ("(roughly)", "(both historians)"), not a number, a symbol or an
    abbreviation being defined ("(CC)"). Not those inside quoted text (a label is quoted as it is) and
    not those that hold a digit ("(3.20 metres, 95 % CI 2.75 to 3.64)": a value with its unit is data). On 2026-11-10
    three of the seven sentences this flagged in a block, once block mode flagged parentheses again, were of these
    two kinds."""
    if is_zh(s):
        return zh().worded_parentheses(s)
    return sum(1 for inner in PAREN_WORDED.findall(QUOTED.sub(" ", s))
               if re.search(r"\b[a-z]{3,}\b", inner) and not re.search(r"\d", inner))


# A link to the sentence before ("However,", "For example,", ", in turn,") is not what makes a rewrite long or dense,
# and a draft that states too few of them is its own problem (the fingerprint's linking opener share). Before a
# rewrite is set against the sentence it replaced, a sentence-initial linking word (the fingerprint's opening_link,
# kind "word") and a linking adverbial set off by commas inside the sentence are taken out of both, so adding one
# is not a comma, an adverb, an opener or three more words. A linking phrase ("Unlike these designs,") is left in:
# its words say something, and they are judged like any others. What was added is reported as links_added,
# unflagged, and links_added_opening holds the ones that open the sentence: on 2026-10-28 an author asked for
# openings that link, and a rewrite that only adds ", however," inside a sentence is not that.
# Held against the venue, a sentence is measured whole, as the venue's own sentences are.
MID_LINK = re.compile(r",\s+(?:however|therefore|thus|hence|moreover|furthermore|consequently|nevertheless|nonetheless|"
                      r"accordingly|conversely|similarly|likewise|indeed|instead|specifically|notably|in turn|"
                      r"for example|for instance|in particular|in contrast|by contrast|as a result|in other words|"
                      r"that is|in addition),(?=\s)", re.I)


def opening(s):
    """The link that opens s, lower-cased, or None."""
    if is_zh(s):
        return zh().opening(s)
    m = FP.opening_link(s) if FP else None
    return m[1].strip(" ,\"'\u201c\u2018").lower() if m else None


def links(s):
    """The links s holds, lower-cased, in order: the one that opens it, then those set off by commas inside it."""
    if is_zh(s):
        return zh().links(s)
    first = opening(s)
    return ([first] if first else []) + [x.group(0).strip(" ,").lower() for x in MID_LINK.finditer(s)]


def unlinked(s):
    if is_zh(s):
        return zh().unlinked(s)
    m = FP.opening_link(s) if FP else None
    if m and m[2] == "word":
        lead = re.match(r"\s*[\"'\u201c\u2018]?" + re.escape(m[1]), s)
        rest = s[lead.end():].lstrip(" ,") if lead else ""
        s = rest[:1].upper() + rest[1:] if rest else s
    return MID_LINK.sub("", s)


# The comma inside 4,120 groups digits; it is not a pause in the sentence. Counted as one, a sentence that reports
# three sizes gained three commas and read as denser than the same sentence without the numbers. Left out on both
# sides: the draft's sentences and the venue's.
DIGIT_GROUP_COMMA = re.compile(r"(?<=\d),(?=\d{3}(?!\d))")

# A list of data items is one item. "0.61 on Elm3.1-20B, 0.28 on Elm2.5-8B and 0.55 on Oak1.5-VL-6B" holds two
# commas and three prepositions, and none of them is a pause or a phrase the reader has to attach: it is one value per
# model. On 2026-11-10 a results section that reported each quantity for three models had 8 of its 196 added sentences
# flagged dense at the venue's 98th percentile, every one for such a list (ten indices, three values with their
# models). A data item is a number or an inline formula (MATH), which may carry an interval in brackets and one
# "on/for/at/in/with <name or names>"; or a name: a word that holds a digit or two capitals (Elm3.1-20B, ALIGN, K12B7)
# or is one capital letter. Two or more items of one kind joined by commas, "and" or "or" are folded to the first
# before commas and prepositions are counted, on both sides: the draft's sentences and the venue's (whose numeric
# citation lists, "[12, 15, 23]", fold the same way; a LaTeX draft's \cite is removed before this script reads it).
# When only the last value names what the values are on ("0.62, 0.58 and 0.66 on A, B and C"), that phrase stays with
# the first. A number followed by a name is not a list ("In 2019, ALIGN ..."), and neither is a list of plain words
# ("the gauge, the float and the weir") or numbers set with no space after the comma ("0.5,0.7"). The words of a folded list still count: a sentence is as long as it is.
# What the list alone would have raised is kept beside the sentence (folded_away) and counted apart, so a report with
# fewer flags does not hide how many sentences carry such lists.
_B, _E = r"(?<![\w.-])(?<!\d,)", r"(?![\w-])"
_NUM = _B + r"(?:MATH|[-+\u2212]?(?:\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)*)(?:\s?%)?)" + _E
_NAME = _B + (r"(?:MATH|[A-Za-z][\w./-]*\d(?:[\w./-]*\w)?|\d[\w.-]*[A-Za-z](?:[\w.-]*\w)?"
              r"|[A-Za-z]*[A-Z][a-z0-9-]*[A-Z](?:[\w-]*\w)?|[B-HJ-Z])") + _E
_ANY = r"(?:" + _NUM + r"|" + _NAME + r")"
_JOIN = r"(?:\s*,\s+|\s*,?\s+(?:and|or)\s+)"
_NAMES = _NAME + r"(?:\s+MATH)?(?:" + _JOIN + _NAME + r"(?:\s+MATH)?)*"
_ON = r"\s+(?:on|for|at|in|with)\s+(?:the\s+)?"
_NUM_ITEM = (_NUM + r"(?:\s*[(\[]\s*" + _ANY + r"(?:\s*(?:,|;|to|and|-|\u2013)\s*" + _ANY + r")*\s*[)\]])?"
             + r"(?:" + _ON + r"(?:" + _NAMES + r"|" + _NUM + r"))?")
_NAME_ITEM = _NAME + r"(?:\s+MATH)?"
DATA_LIST = re.compile(r"(?P<num>" + _NUM_ITEM + r")(?:" + _JOIN + _NUM_ITEM + r")+"
                       r"|(?P<name>" + _NAME_ITEM + r")(?:" + _JOIN + _NAME_ITEM + r")+")
_ON_TAIL = re.compile(_ON + r"(?:" + _NAMES + r"|" + _NUM + r")$")
_HAS_ON = re.compile(_ON)


def _first_item(m):
    first = m.group("num")
    if first is None:
        return m.group("name")
    tail = _ON_TAIL.search(m.group(0))
    return first + tail.group(0) if tail and not _HAS_ON.search(first) else first


def fold_lists(s):
    """s with each list of data items cut to its first item. A cut can leave a list of names behind ("0.62 on A, B and
    C"), so it is repeated until nothing changes. A Chinese sentence is returned as it is."""
    if is_zh(s):
        return s
    for _ in range(4):
        t = DATA_LIST.sub(_first_item, s)
        if t == s:
            break
        s = t
    return s


def _commas(s):
    return s.count(",") - len(DIGIT_GROUP_COMMA.findall(s))


def unfolded(s):
    """Commas and prepositions with every item of a data list counted: what features() reported before lists folded."""
    if is_zh(s):
        f = features(s)
        return {k: f[k] for k in ("commas", "prepositions")}
    return {"commas": _commas(s), "prepositions": len(PREP.findall(s))}


def features(s):
    if is_zh(s):
        return zh().features(s)
    folded = fold_lists(s)
    return {
        "words": len(s.split()),
        "clauses": len(clause_tokens(s)),
        "commas": _commas(folded),
        "colons": len(re.findall(r":(?!\d)", s)),
        "semicolons": s.count(";"),
        "dashes": len(DASH.findall(s)),
        "parentheses": s.count("("),
        "adverbs": len(adverb_tokens(s)),
        "modifiers": len(modifier_tokens(s)),
        "prepositions": len(PREP.findall(folded)),
        "opener": 1 if OPENER.match(s) else 0,
        "wh": len(wh_tokens(s)),
    }


def summed(sents):
    total = {k: 0 for k in FEATURES}
    for s in sents:
        for k, v in features(s).items():
            total[k] += v
    total["opener"] = min(total["opener"], 1)
    return total


def gained(old_sents, new_sents, fn):
    """Occurrences the new text has beyond the old, as a sorted list (a multiset difference, not a net count)."""
    extra = Counter(t for s in new_sents for t in fn(s)) - Counter(t for s in old_sents for t in fn(s))
    return sorted(extra.elements())


# ---------------------------------------------------------------- reading files and pairs

def read_prose(fp, path, units=None):
    """{file: [sentences]} for a file, or for every prose file under a directory. Directories whose names start with
    a dot are skipped: the loop puts the previous version beside the draft in one. units, when given, is filled with
    {file: [paragraph number of each sentence]}."""
    path = Path(path)
    files = [path] if path.is_file() else sorted(
        p for p in path.rglob("*") if p.is_file() and not any(part.startswith(".") for part in p.relative_to(path).parts))
    out = {}
    for p in files:
        if p.suffix.lower() not in fp.TEXT_SUFFIXES:
            continue
        t = read_text(fp, p)
        if t and t.strip():
            key = p.name if path.is_file() else str(p.relative_to(path))
            pairs = sentence_units(t)
            out[key] = [s for _, s in pairs]
            if units is not None:
                units[key] = [u for u, _ in pairs]
    return out


def norm(s):
    if HAN_CHAR.search(s):   # a line wrapped inside Chinese is not a change
        s = zh().close_up(s) if is_zh(s) else zh().unwrap(s)
    return re.sub(r"\s+", " ", s).strip().lower()


def content(s):
    if is_zh(s):
        return zh().content(s)
    return {w.lower() for w in _words(s) if len(w) >= 3 and w.lower() not in STOPWORDS | SUB_WORDS}


def share(part, whole):
    a, b = content(part), content(whole)
    return (len(a & b) / len(a)) if a else 0.0, len(a & b)


def pair_changes(target, base):
    """[(file, [old sentences], [new sentences])] for every target sentence that does not occur in the base, grouped:
    a revision is one old and one new, a split one old and several new, a merge several old and one new, an addition
    no old. Second value: the removed base sentences matched to nothing, as (file, sentence)."""
    base_all = {norm(s) for ss in base.values() for s in ss}
    target_all = {norm(s) for ss in target.values() for s in ss}
    removed = {f: [s for s in ss if norm(s) not in target_all] for f, ss in base.items()}
    pool = [(f, s) for f, ss in removed.items() for s in ss]
    used = set()
    matched, unmatched = [], []
    for f, ss in target.items():
        for s in ss:
            if norm(s) in base_all:
                continue
            best, score = None, 0.0
            words = tokens(s)
            for pf, ps in sorted(pool, key=lambda x: x[0] != f):   # prefer the same file, then anywhere
                if (pf, ps) in used:
                    continue
                r = difflib.SequenceMatcher(None, words, tokens(ps), autojunk=False).ratio()
                if r > score:
                    best, score = (pf, ps), r
            if best and score >= MATCH_MIN:
                used.add(best)
                matched.append([f, [best], [s]])
            else:
                unmatched.append((f, s))
    groups = {id(g): g for g in matched}
    by_old = {g[1][0]: g for g in matched}
    rest = []
    for f, s in unmatched:
        # a piece of a split: most of its content words come from one old sentence (matched or not)
        best, best_share = None, 0.0
        for old in pool:
            sh, n = share(s, old[1])
            if n >= 3 and sh >= PIECE_MIN and sh > best_share:
                best, best_share = old, sh
        if best is not None:
            g = by_old.get(best)
            if g is None:
                used.add(best)
                g = [f, [best], []]
                by_old[best] = g
                groups[id(g)] = g
            g[2].append(s)
        else:
            rest.append((f, s))
    def holds(new, old):
        # most of the old sentence's content words are in the new one; a short old sentence needs all of them
        sh, n = share(old, new)
        return sh >= PIECE_MIN and n >= min(3, len(content(old))) and n >= 1

    for f, s in rest:
        olds = [old for old in pool if old not in used and holds(s, old[1])]
        if olds:
            used.update(olds)
            g = [f, olds, [s]]
        else:
            g = [f, [], [s]]
        groups[id(g)] = g
    out = []
    for g in groups.values():
        f, olds, news = g
        out.append((f, [o[1] for o in olds], news))
    # a merged sentence matched by similarity to one old sentence may hold others that nothing else claimed
    for g in out:
        if len(g[1]) == 1 and len(g[2]) == 1:
            extra = [old for old in pool if old not in used and holds(g[2][0], old[1])]
            if extra:
                used.update(extra)
                g[1].extend(o[1] for o in extra)
    return out, [old for old in pool if old not in used]


def carried(sentence, carriers):
    """What a removed sentence carried: the caller's patterns it matches, then a number, then a qualifier."""
    out = [f"pattern {rx.pattern}" for rx in carriers if rx.search(sentence)]
    if REMOVED_NUMBER.search(sentence):
        out.append("number")
    q = REMOVED_QUALIFIER.search(sentence)
    if q:
        out.append(f"qualifier '{q.group(0)}'")
    return out


# A removal can take away what a later "the X" refers to (spec 2026-09-29-deletion-side-effects D1). On one manuscript
# an abstract lost the only sentence that named its subject, and its last sentence, ten sentences on in the same
# paragraph, still said "the <subject>"; a reader panel caught it, no check did. The rest of the paragraph is read with
# no cap (five sentences would have missed that case); the whole file triples the hits and catches nothing more.
# "that" is left out: in this prose it opens a clause far more often than it points back ("a baseline that knows").
# At most one word between the determiner and the noun: two reach past the noun to a verb ("the collection already
# records"). Every real case so far had none or one ("the same failure").
REFERS = r"\b(?:the|this|these|those)\s+(?:[A-Za-z-]+\s+)?"
NOT_NOUNS = {"first", "second", "third", "fourth", "fifth", "other", "others", "former", "latter", "same",
             "following", "last", "next", "above", "below",
             # modals and auxiliaries: "those scores cannot" is not a reference to "cannot"
             "cannot", "could", "would", "should", "might", "must", "will", "does", "have", "been", "being"}


PARTICIPLE = re.compile(r"[^e]ed$", re.I)   # added, used; need, speed and seed stay nouns


def noun_key(w):
    """A word as a noun to look for: lower case, a possessive dropped, a plural folded onto its singular."""
    w = re.sub(r"['’]s?$", "", w.lower())
    return w[:-1] if w.endswith("s") and not w.endswith("ss") and len(w) > 4 else w


def names(key):
    return re.compile(r"\b" + re.escape(key) + r"(?:s|es)?(?![a-z])", re.I)


def lost_antecedents(removed, changes, base, units, target):
    """{(file, removed sentence): [{phrase, sentence}]}: a later sentence of the same paragraph, kept or revised, that
    says the/this/these + a noun of the removed sentence, when no earlier sentence of the file still names that noun."""
    news_of = {}
    for _, olds, news in changes:
        for o in olds:
            news_of.setdefault(o, []).extend(news)
    out = {}
    for f, r in removed:
        ss, us, ts = base.get(f) or [], units.get(f) or [], target.get(f) or []
        if r not in ss or not ts or len(us) != len(ss):
            continue
        i = ss.index(r)
        # a past participle is not a noun: "the sensors added later" does not point back to "was added"
        keys = sorted({noun_key(w) for w in content(r) if len(w) >= 4 and not PARTICIPLE.search(w)} - NOT_NOUNS)
        tn = [norm(t) for t in ts]
        hits = []
        for k in range(i + 1, len(ss)):
            if us[k] != us[i]:
                break
            for t in ([ss[k]] if norm(ss[k]) in tn else news_of.get(ss[k], [])):
                if norm(t) not in tn:
                    continue
                before = " ".join(ts[:tn.index(norm(t))])
                for key in keys:
                    # followed by an article, the word is a verb ("this manuscript addresses a question")
                    m = re.search(REFERS + re.escape(key) + r"(?:s|es)?(?![a-z])(?!\s+(?:a|an|the)\b)", t, re.I)
                    # one entry per noun phrase: "the candidate" and "the candidate pool" are one place to read
                    if m and not names(key).search(before) and not any(
                            h["sentence"] == t and (h["phrase"] in m.group(0) or m.group(0) in h["phrase"])
                            for h in hits):
                        hits.append({"phrase": m.group(0), "sentence": t})
        if hits:
            out[(f, r)] = hits
    return out


# A share that disagrees with the draft's other shares of the same total (D2). On one manuscript a denominator added for
# clarity ("one of three later ...") sat against "two of the three later ..." elsewhere; the gate flagged the sentence
# for a comma only. Listing every count of the same noun set about twenty unrelated sentences beside it; keeping the
# total fixed and the share different left the ones that disagreed.
COUNT_WORDS = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
               "ten": 10, "eleven": 11, "twelve": 12}
_N = r"(" + "|".join(COUNT_WORDS) + r"|\d+)"
SHARE = re.compile(r"\b" + _N + r"\s+of\s+(?:the\s+)?" + _N + r"\s+(?:[A-Za-z-]+\s+){0,2}?([A-Za-z-]+s)\b", re.I)


def _count(w):
    return COUNT_WORDS.get(w.lower(), int(w) if w.isdigit() else None)


def shares(s):
    """[(share, total, noun, text)] for each "K of (the) N <noun>s" in a sentence."""
    out = []
    for m in SHARE.finditer(s):
        k, n = _count(m.group(1)), _count(m.group(2))
        if k is not None and n is not None and k <= n:
            out.append((k, n, noun_key(m.group(3)), m.group(0)))
    return out


def shares_elsewhere(olds, news, draft):
    """[{share, sentences}]: each share a new sentence gained whose noun and total the draft counts with another share."""
    had = {(k, n, key) for o in olds for k, n, key, _ in shares(o)}
    found = []
    for s in news:
        for k, n, key, text in shares(s):
            if (k, n, key) in had:
                continue
            others = [t for t in draft if t not in news and
                      any(n2 == n and key2 == key and k2 != k for k2, n2, key2, _ in shares(t))]
            if others:
                found.append({"share": text, "sentences": others})
    return found


# A sentence written the same as another in the draft. On one manuscript a round that removed repeated statements
# rewrote a results sentence into one that matched a dataset sentence letter for letter; only a cross-reference told
# them apart, and the gate flagged a parenthesis. Sentences are compared on letters and digits alone. Pairing takes a
# sentence already in the base as unchanged (so a move is free), which hides a copy; a copy is found by count instead:
# the draft holds the sentence more often than the base did.
DUP_MIN_WORDS = 6


# What is left of a parenthesis once its \ref is gone: "(Section )", "(see Table )", "( )".
REF_LEFTOVER = re.compile(r"\(\s*(?:see\s+)?(?:(?:supplementary\s+)?(?:sections?|tables?|figures?|figs?\.?|appendix|"
                          r"appendices|eqs?\.?|equations?)\s*(?:and\s+)?)*\)", re.I)


def same_key(s):
    if is_zh(s):
        return zh().key(s)
    return re.sub(r"[^a-z0-9]", "", REF_LEFTOVER.sub("", s).lower())


def duplicated(changes, target, base):
    """({(file, new sentence): [{where, sentence}]} for changed or added sentences that match another sentence of the
    draft, [(file, sentence, [{where, sentence}])] for sentences the draft holds more often than the base did)."""
    tpos = [(f, s) for f, ss in target.items() for s in ss if long_enough(s, DUP_MIN_WORDS)]
    tkeys = Counter(same_key(s) for _, s in tpos)
    bkeys = Counter(same_key(s) for ss in base.values() for s in ss if long_enough(s, DUP_MIN_WORDS))

    def others(f, s):
        k, out, skipped = same_key(s), [], False
        for f2, t in tpos:
            if same_key(t) != k:
                continue
            if not skipped and f2 == f and t == s:
                skipped = True
                continue
            out.append({"where": f2, "sentence": t})
        return out

    in_changes, changed_keys = {}, set()
    for f, _, news in changes:
        for s in news:
            changed_keys.add(same_key(s))
            if long_enough(s, DUP_MIN_WORDS) and tkeys[same_key(s)] >= 2:
                in_changes[(f, s)] = others(f, s)
    copies = []
    # the copy is reported where the file gained the sentence, not where it already stood
    tfile = Counter((f, same_key(s)) for f, s in tpos)
    bfile = Counter((f, same_key(s)) for f, ss in base.items() for s in ss if long_enough(s, DUP_MIN_WORDS))
    for k, n in tkeys.items():
        if n >= 2 and n > bkeys.get(k, 0) and k not in changed_keys:
            at = [(f, s) for f, s in tpos if same_key(s) == k]
            f, s = next(((f, s) for f, s in at if tfile[(f, k)] > bfile.get((f, k), 0)), at[0])
            copies.append((f, s, others(f, s)))
    return in_changes, copies


# A sentence that repeats another with a word or two changed. On one manuscript an introduction sentence was rewritten
# into the abstract's sentence with one word changed; the letter-for-letter check above passed it. Wording is compared
# word by word (difflib's ratio over the two word lists). At 0.8, one real draft of 953 sentences held 3 such pairs,
# each an abstract or conclusion sentence said again in the body; at 0.7 it held 12, most of them paraphrases.
NEAR_RATIO = 0.8
NEAR_MIN_WORDS = 8


def near_min(s):
    return zh().zh_units(NEAR_MIN_WORDS) if is_zh(s) else NEAR_MIN_WORDS


def wording(s):
    if is_zh(s):
        return zh().wording(s)
    return re.findall(r"[a-z0-9]+", REF_LEFTOVER.sub("", s).lower())


def near_repeats(changes, target):
    """{(file, new sentence): [{where, sentence, ratio}]} for changed or added sentences worded like another sentence of
    the draft (NEAR_RATIO or more) without being the same; a sentence that is the same is duplicates_elsewhere."""
    draft = [(f, t, same_key(t), wording(t)) for f, ts in target.items() for t in ts]
    draft = [d for d in draft if len(d[3]) >= near_min(d[1])]
    out = {}
    for f, _, news in changes:
        for s in news:
            w = wording(s)
            if len(w) < near_min(s):
                continue
            m = difflib.SequenceMatcher(None, autojunk=False)
            m.set_seq2(w)
            hits = []
            for f2, t, k, w2 in draft:
                if k == same_key(s):
                    continue
                m.set_seq1(w2)
                if m.real_quick_ratio() >= NEAR_RATIO and m.quick_ratio() >= NEAR_RATIO and m.ratio() >= NEAR_RATIO:
                    hits.append({"where": f2, "sentence": t, "ratio": round(m.ratio(), 2)})
            if hits:
                out[(f, s)] = hits
    return out


# A multiple of chance with no count beside it. On one manuscript "N times more often than chance" stood alone, and
# the hits and the pool it rested on were in another section; a reader could not tell many hits from one. Inline math
# is MATH by now, so "$42\times$ chance" is "MATH chance"; "the MATH chance level" is the level, not a multiple. A count
# is "K of N", "K hits in N" or "K/N", in the sentence or the one either side of it.
MULTIPLE = re.compile(r"\b(?:\d+(?:\.\d+)?|MATH|several|many|" + "|".join(COUNT_WORDS) + r")\s*(?:times\b|×|-?fold\b)"
                      r"[^.;]{0,40}?\b(?:chance|random)\b|\bMATH\s+chance\b(?!\s+(?:level|rate))", re.I)
RAW_COUNT = re.compile(_N + r"\s+(?:[A-Za-z-]+\s+){0,2}?(?:of|in|out\s+of)\s+(?:the\s+)?" + _N + r"\b|\b\d+\s*/\s*\d+\b",
                       re.I)


def multiple_without_count(s, draft_file):
    """The multiple of chance s states with no count beside it, or None. draft_file: the sentences of s's file."""
    m = MULTIPLE.search(s)
    if not m or RAW_COUNT.search(s):
        return None
    i = draft_file.index(s) if s in draft_file else None
    side = [] if i is None else draft_file[max(0, i - 1):i] + draft_file[i + 1:i + 2]
    return None if any(RAW_COUNT.search(t) for t in side) else m.group(0)


def _bound_norm(s):
    """A sentence as the claim ledger stores it: no \\cite, no ~, lower case, spaces collapsed (none beside a Chinese
    character, where the draft and the ledger may wrap or space it differently)."""
    s = re.sub(r"\\[a-zA-Z]*cite[a-zA-Z]*\*?(?:\[[^\]]*\])*\{[^}]*\}", " ", s).replace("~", " ")
    if HAN_CHAR.search(s):
        s = zh().close_up(s)
    return re.sub(r"\s+", " ", s).strip().lower()


MISSING_LEDGERS = []


def read_bound(paths):
    """[(claim, 'ledger.tsv:line')] from claim ledgers (spec 2026-09-30-claim-ledger-reading Q6): an edit that takes a
    bound claim out of its sentence leaves the row and the reading notes to update, and the loop said so a round late."""
    out = []
    for p in paths:
        if not Path(p).expanduser().is_file():
            MISSING_LEDGERS.append(str(p))   # said in the output, never skipped quietly
            continue
        lines = Path(p).expanduser().read_text(encoding="utf-8").splitlines()
        if not lines or "claim" not in lines[0].split("\t"):
            die(f"{p} is not a claim ledger (no 'claim' column)")
        col = lines[0].split("\t").index("claim")
        for n, line in enumerate(lines[1:], 2):
            parts = line.split("\t")
            if len(parts) > col and parts[col].strip():
                out.append((_bound_norm(parts[col]), f"{Path(p).name}:{n}"))
    return out


def bound_rows(old, new, bound):
    """The ledger rows whose claim was in the old text and is not in the new."""
    o, n = _bound_norm(old or ""), _bound_norm(new or "")
    return [loc for claim, loc in bound if claim and claim in o and claim not in n]


def read_carriers(path):
    if not Path(path).is_file():
        die(f"no carriers file at {path}")
    out = []
    for n, line in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        try:
            out.append(re.compile(line, re.I))
        except re.error as e:
            die(f"{path}:{n}: not a regular expression ({e}): {line}")
    return out


def prose(cell):
    """A proposal is usually written in the draft's markup; read it the way the draft is read. A cell is one line, so a
    bare % in it is a percent sign, not a comment: as a comment it cut the rest of the cell, and a change after a
    percentage was reported as no change. Proposals are often plain text, and the loop writes cells from prose it has
    already stripped, where the draft's \\% is a bare %. A bare % alone therefore no longer makes a cell LaTeX."""
    cell = (cell or "").strip()
    if "\\" in cell or "~" in cell or "$" in cell:
        cell = FP.strip_markup(pre_tex(re.sub(r"(?<!\\)%", r"\\%", cell)), ".tex")
    return re.sub(r"\s+", " ", cell).strip()


VERDICTS = {"accepted": "accepted", "accept": "accepted", "kept": "accepted", "接受": "accepted", "留": "accepted",
            "保留": "accepted", "rejected": "rejected", "reject": "rejected", "revised": "rejected",
            "退回": "rejected", "拒": "rejected", "不要": "rejected", "改掉": "rejected", "作者改": "rejected"}


def read_pairs(path):
    """[(id, old sentences, new sentences, verdict, reason)]. verdict is accepted, rejected or None (not judged)."""
    rows = []
    with open(path, newline="", encoding="utf-8") as fh:
        reader = csv.reader(fh, delimiter="\t", quoting=csv.QUOTE_NONE)
        header = next(reader, None)
        if not header or not {"id", "old", "new"} <= {h.strip() for h in header}:
            die(f"{path}: the header must name the columns id, old, new (tab-separated)")
        col = {h.strip(): i for i, h in enumerate(header)}
        for alias, name in (("作者裁定", "verdict"), ("原因", "reason")):
            if alias in col and name not in col:
                col[name] = col[alias]
        for n, r in enumerate(reader, start=2):
            if not any(c.strip() for c in r):
                continue
            if len(r) > len(header):
                die(f"{path}:{n}: {len(r)} cells where the header has {len(header)} (a tab inside a cell?)")
            get = lambda k: r[col[k]] if k in col and col[k] < len(r) else ""  # noqa: E731
            raw = get("verdict").strip().lower()
            if raw and raw not in VERDICTS:
                die(f"{path}:{n}: verdict {get('verdict')!r} is not one of accepted, rejected, revised (or empty)")
            new = prose(get("new"))
            if new:
                old = prose(get("old"))
                rows.append((get("id"), sentences(old) if old else [], sentences(new) or [new],
                             VERDICTS.get(raw), get("reason").strip() or None))
    return rows


def _venue_key(baseline, chinese=False, exclude=()):
    """What the venue's distribution depends on: the corpus files (name, size, modification time) and the code that
    measures them: this script, the fingerprint audit it reads prose with and, for a Chinese run, the Chinese reading,
    whose word lists are there to be revised."""
    import hashlib
    h = hashlib.sha256()
    for f in (Path(__file__).resolve(), HERE / "audit-prose-fingerprint.py",
              *([HERE / "chinese-prose.py"] if chinese else [])):
        h.update(f.read_bytes())
    h.update("\0".join(getattr(FP, "SKIP_COMMANDS", [])).encode("utf-8"))
    h.update("\0".join(sorted(exclude)).encode("utf-8"))
    for f in sorted(p for p in Path(baseline).rglob("*") if p.is_file()):
        st = f.stat()
        h.update(f"{f.relative_to(baseline)}\0{st.st_size}\0{st.st_mtime_ns}\0".encode("utf-8"))
    if chinese:
        h.update(b"zh\0")
    return h.hexdigest()


PER_DOCUMENT = ("clauses", "commas", "prepositions", "adverbs", "modifiers", "wh")


def venue_distribution(fp, baseline, cache=None, chinese=False, exclude=()):
    """The venue's sentences, measured. Reading a corpus of PDFs takes seconds; with --venue-cache the columns are kept
    and reused while neither the corpus nor this code has changed. chinese: the corpus's Chinese documents and Chinese
    sentences only, with the English length limits converted to characters. exclude: file-name globs left out (the
    authors' own papers: a venue that holds them is partly the thing being measured)."""
    key = _venue_key(baseline, chinese, exclude) if cache else None
    if cache:
        try:
            got = json.loads(Path(cache).read_text(encoding="utf-8"))
            if got.get("key") == key:
                return {"documents": got["documents"], "sentences": got["sentences"], "columns": got["columns"],
                        "link_docs": got["link_docs"], "doc_lengths": got["doc_lengths"],
                        "doc_features": got["doc_features"], "doc_opens": got["doc_opens"],
                        "excluded": got["excluded"], "cached": True,
                        **({"language": "zh"} if chinese else {})}
        except (OSError, ValueError, KeyError):
            pass
    global ENGLISH_ONLY
    ENGLISH_ONLY = not chinese
    try:
        return _venue_columns(fp, baseline, cache, chinese, key, exclude)
    finally:
        ENGLISH_ONLY = False


def _venue_columns(fp, baseline, cache, chinese, key, exclude=()):
    docs = fp.collect(Path(baseline)) if not chinese else _chinese_documents(fp, Path(baseline))
    kept, sents, link_docs, doc_lengths, doc_features, doc_opens, excluded = 0, [], Counter(), [], [], [], []
    lo, hi = venue_range(chinese)
    for name, text, _ in docs:
        if any(fnmatch.fnmatch(Path(name).name, g) for g in exclude):
            excluded.append(name)
            continue
        if not chinese and hasattr(fp, "word_share") and fp.word_share(text) < getattr(fp, "MIN_WORD_SHARE", 0.3):
            continue
        ss = ([s for s in sentences(text) if 5 <= len(s.split()) <= 120] if not chinese else
              [s for s in sentences(text) if is_zh(s) and lo <= zh().length(s) <= hi])
        if ss:
            kept += 1
            sents.extend(ss)
            link_docs.update({t for s in ss for t in links(s)})
            doc_lengths.append([zh().length(s) if chinese else len(s.split()) for s in ss])
            fs = [features(s) for s in ss]
            doc_features.append({k: [f[k] for f in fs] for k in PER_DOCUMENT})
            doc_opens.append(sum(1 for s in ss if opening(s)))
    if kept < MIN_VENUE_DOCUMENTS or len(sents) < MIN_VENUE_SENTENCES:
        if chinese:
            die(f"the rewrites are Chinese and the baseline {baseline} gave {len(sents)} Chinese sentences from {kept} "
                f"Chinese documents; percentiles need at least {MIN_VENUE_SENTENCES} Chinese sentences from "
                f"{MIN_VENUE_DOCUMENTS} documents (an English corpus measures words, not characters)")
        die(f"the baseline {baseline} gave {len(sents)} sentences from {kept} documents; percentiles need at least "
            f"{MIN_VENUE_SENTENCES} sentences from {MIN_VENUE_DOCUMENTS} documents")
    cols = {k: sorted(features(s)[k] for s in sents) for k in FEATURES}
    link_docs = dict(sorted(link_docs.items()))
    if cache:
        Path(cache).parent.mkdir(parents=True, exist_ok=True)
        Path(cache).write_text(json.dumps({"key": key, "documents": kept, "sentences": len(sents), "columns": cols,
                                           "link_docs": link_docs, "doc_lengths": doc_lengths,
                                           "doc_features": doc_features, "doc_opens": doc_opens,
                                           "excluded": excluded}), encoding="utf-8")
    return {"documents": kept, "sentences": len(sents), "columns": cols, "link_docs": link_docs,
            "doc_lengths": doc_lengths, "doc_features": doc_features, "doc_opens": doc_opens, "excluded": excluded,
            **({"language": "zh"} if chinese else {})}


def shape(lengths, short_at, long_at):
    """A run of sentence lengths: share of words in long sentences, share of short sentences, lag-1 (None if flat)."""
    n = len(lengths)
    mean = sum(lengths) / n
    den = sum((v - mean) ** 2 for v in lengths)
    return {"long_share": sum(v for v in lengths if v >= long_at) / sum(lengths),
            "short_share": sum(1 for v in lengths if v < short_at) / n,
            "lag1": (sum((lengths[i] - mean) * (lengths[i + 1] - mean) for i in range(n - 1)) / den) if den else None}


def venue_range(chinese):
    return tuple(zh().zh_units(n) for n in VENUE_WORDS) if chinese else VENUE_WORDS


def new_sections(changes, target, venue_zh, declared=False):
    """[(file, [sentence, ...])]: the runs of BLOCK_MIN added sentences or more, in the venue's language. A pairs file
    says nothing about position, so its additions are one section only when the caller declares it."""
    lo, hi = venue_range(venue_zh)
    fits = lambda s: is_zh(s) == venue_zh and lo <= features(s)["words"] <= hi   # noqa: E731
    if target is None:
        run = [s for _, olds, news in changes if not olds for s in news if is_zh(s) == venue_zh if fits(s)]
        return [("pairs", run)] if declared and len(run) >= BLOCK_MIN else []
    added = {(f, s) for f, olds, news in changes if not olds for s in news}
    revised = {(f, s) for f, olds, news in changes if olds for s in news}
    out = []
    for f, ss in target.items():
        stretches, gap, kept = [], SECTION_GAP + 1, 0   # [additions, unchanged sentences before them or None: a break]
        for s in ss:
            if (f, s) in added:
                if gap or not stretches:
                    stretches.append([[], kept if gap - kept <= SECTION_GAP else None])
                gap = kept = 0
                if fits(s):
                    stretches[-1][0].append(s)
                continue
            gap += 1
            kept += (f, s) not in revised
        run, held = [], 0   # run: [additions, unchanged sentences before them]
        for part, before in stretches + [[[], None]]:
            if before is not None and (held + before) * KEPT_EVERY <= sum(len(p) for p, _ in run) + len(part):
                run, held = run + [[part, before]], held + before
                continue
            while len(run) > 1 and len(run[-1][0]) < 2 * run[-1][1]:
                run.pop()
            while len(run) > 1 and len(run[0][0]) < 2 * run[1][1]:
                run.pop(0)
            got = [s for p, _ in run for s in p]
            if len(got) >= BLOCK_MIN:
                out.append((f, got))
            run, held = [[part, 0]], 0
    return out


def parts_of(n, venue):
    """How many parts a section of n sentences is read in, or None when no part of BLOCK_MIN or more has windows in
    MIN_VENUE_DOCUMENTS venue documents."""
    k = -(-n // PART_MAX)
    while n // k >= BLOCK_MIN:
        if sum(1 for d in venue["doc_lengths"] if len(d) >= n // k) >= MIN_VENUE_DOCUMENTS:
            return k
        k += 1
    return None


def block_report(judged, unjudged, venue, short_at, rows_of):
    """The new sections together: every section's shape, and what is outside in any. metrics are those of the first
    section outside, else of the longest."""
    if not judged and not unjudged:
        return None
    rows = []
    for f, ss in judged:
        rows.append({"where": f, "begins": " ".join(ss[0].split()[:8]) if not is_zh(ss[0]) else ss[0][:16],
                     "text": " ".join(ss), **block_shape([features(s)["words"] for s in ss], venue, short_at)})
        dense, outside = block_density(ss, venue, rows_of, f)
        rows[-1]["metrics"].update(dense)
        rows[-1]["outside"] += outside
    lead = next((r for r in rows if r["outside"]), max(rows, key=lambda r: r["sentences"]) if rows else None)
    return {"sentences": sum(r["sentences"] for r in rows), "per_sentence_pct": BLOCK_PCT,
            "metrics": lead["metrics"] if lead else {},
            "outside": sorted({k for r in rows for k in r["outside"]}), "sections": rows,
            "not_judged": [{"where": f, "sentences": len(ss),
                            "note": f"fewer than {MIN_VENUE_DOCUMENTS} venue documents are long enough to compare a "
                                    "section with, so its sentences were judged one by one"} for f, ss in unjudged]}


def block_shape(lengths, venue, short_at):
    """A new section's shape among windows of as many sentences in each venue document; a long section is cut into
    equal parts and placed by their median."""
    k = parts_of(len(lengths), venue)
    n = len(lengths) // k
    long_at = zh().zh_units(LONG_WORDS) if venue.get("language") == "zh" else LONG_WORDS
    windows = [shape(d[i:i + n], short_at, long_at) for d in venue["doc_lengths"] for i in range(0, len(d) - n + 1, WINDOW_STEP)]
    out = {"sentences": len(lengths), "parts": k, "windows": len(windows),
           "documents": sum(1 for d in venue["doc_lengths"] if len(d) >= n), "metrics": {}, "outside": []}
    cuts = [i * len(lengths) // k for i in range(k + 1)]
    parts = [shape(lengths[i:j], short_at, long_at) for i, j in zip(cuts, cuts[1:])]
    for k in parts[0]:
        got = [p[k] for p in parts if p[k] is not None]
        v = statistics.median(got) if got else None
        col = sorted(w[k] for w in windows if w[k] is not None)
        if v is None or not col:
            out["metrics"][k] = {"value": v, "note": "not computed (every length the same)" if v is None else "no windows"}
            continue
        lo, hi = at(col, BAND[0]), at(col, BAND[1])
        # one part of several unlike anything in the venue: the middle of the parts would not show it
        beyond = [i + 1 for i, p in enumerate(parts) if len(parts) > 1 and p[k] is not None and not col[0] <= p[k] <= col[-1]]
        out["metrics"][k] = {"value": round(v, 4), "percentile": percentile(col, v), "band": [round(lo, 4), round(hi, 4)],
                             "outside": v < lo or v > hi, **({"parts_beyond": beyond} if beyond else {})}
        if v < lo or v > hi:
            out["outside"].append(k)
    return out


# Held one by one to the 98th percentile, a block can be dense in every sentence and carry no flag: thirty added
# sentences with five prepositional phrases each, in a venue where one sentence in ten has more than three, passed
# with exit 0. And on 2026-11-10, 196 added sentences held one by one to the 75th percentile gave 118 dense flags that
# said nothing a reader could act on, while the one thing that set the block apart went unsaid: 22% of its sentences
# held more prepositions than the venue's 90th percentile, where the venue's 16 papers ran from 2% to 20%, and on
# length, commas, adverbs and modifiers it sat at the low end. So a block's density is judged whole, feature by
# feature: the share of its sentences above the venue's 90th percentile (the line a revision is held to), placed
# among windows of as many sentences in each venue document, lists folded on both sides. Only a share above the
# band's top is outside; a block with few dense sentences is what a density check has nothing to say about. For a
# feature that is outside, the sentences that carry most of it are named, heaviest first: where to start reading.
# Windows, not whole papers, for the reason given at BLOCK_MIN. Measured on 2026-12-23 by holding each paper out of its
# own corpus (12 CVPR/ICCV/ECCV, 40 NAACL and 44 journal papers), a published stretch is outside on at least one of
# the five features in 5-12% of cases at 30 to 50 sentences and up to 6% at 100 to 200, held to 10 papers or more, and
# in 8-18% and 3-14% held to 5. On shape or density together it is 6-19% and up to 9%, and 14-36% and 3-20% held to 5
# (the high ends at 50 sentences). Outside is a reason to read the sentences it names, not a finding that the section
# is too dense. The price of flagging devices and punctuation sentence by sentence, on the same papers: 34-38% of
# published sentences carry a flag inside a section (20-26% for punctuation), against 7-8% when only length was read.
HEAVIEST = 10


def block_density(ss, venue, rows_of, where):
    """(metrics, outside) for a new section: the share of its sentences above the venue's 90th percentile, for each
    density feature, read in the same parts as its shape and placed by their median."""
    k = parts_of(len(ss), venue)
    n = len(ss) // k
    cuts = [i * len(ss) // k for i in range(k + 1)]
    fs = [features(s) for s in ss]
    metrics, outside = {}, []
    for key in DENSITY:
        line = at(venue["columns"][key], VENUE_PCT)
        windows = sorted(sum(1 for v in d[key][i:i + n] if v > line) / n
                         for d in venue["doc_features"] for i in range(0, len(d[key]) - n + 1, WINDOW_STEP))
        parts = [sum(1 for f in fs[i:j] if f[key] > line) / (j - i) for i, j in zip(cuts, cuts[1:])]
        v, lo, hi = statistics.median(parts), at(windows, BAND[0]), at(windows, BAND[1])
        beyond = [i + 1 for i, p in enumerate(parts) if len(parts) > 1 and p > windows[-1]]
        m = {"value": round(v, 4), "percentile": percentile(windows, v), "band": [round(lo, 4), round(hi, 4)],
             "outside": v > hi, "above": line, "side": "above the band only", **({"parts_beyond": beyond} if beyond else {})}
        if v > hi:
            over = sorted(((f[key], f["words"], s) for f, s in zip(fs, ss) if f[key] > line), key=lambda x: (-x[0], -x[1]))
            m["heaviest"] = [{"where": rows_of.get(s, where), "count": c, "sentence": s} for c, _, s in over[:HEAVIEST]]
            outside.append("dense_" + key)
        metrics["dense_" + key] = m
    return metrics, outside


# The new and rewritten sentences of a round, read as a set. On 2026-11-10 the first pass of a revision opened 0.6%
# of its new sentences with a link to the sentence before, where the venue's papers do so in about 12%, and it took a
# script written for the occasion to see it: this audit listed the links a round added and placed the count nowhere.
# The share of sentences that open with a link (the fingerprint's opening_link, so both audits read a link the same
# way) and wh-words per 100 words are set beside the venue's documents one by one: median, range, and the percentile
# of the set among them. Document by document, not pooled, because the spread between papers is what the set is read
# against. They are hints: a set of sentences is not a document (it has no first sentence of a section, and it is
# shorter than a paper, so it varies more), neither line is a flag, and neither sets the exit. Fewer than BLOCK_MIN
# sentences are counted and not placed.
def new_prose(fresh, venue, chinese=False):
    """The set, in the language the venue is read in: the others are said to be left out. Wh-words are not counted in
    Chinese, so a Chinese set has no such line."""
    sents = [s for s in fresh if is_zh(s) == chinese]
    n = len(sents)
    if not n:
        return None
    words = sum(features(s)["words"] for s in sents)
    mine = {"linking_opener_share": sum(1 for s in sents if opening(s)) / n,
            "wh_per_100w": 100 * sum(len(wh_tokens(s)) for s in sents) / words}
    if chinese:
        del mine["wh_per_100w"]
    out = {"sentences": n, "other_language": len(fresh) - n, "documents": venue["documents"] if venue else 0,
           "hint_only": True, "metrics": {}}
    theirs = {}
    if venue:
        theirs = {"linking_opener_share": [o / len(d) for o, d in zip(venue["doc_opens"], venue["doc_lengths"])],
                  "wh_per_100w": [100 * sum(f["wh"]) / sum(d) for f, d in zip(venue["doc_features"], venue["doc_lengths"])]}
    placed = bool(venue) and n >= BLOCK_MIN
    for k, v in mine.items():
        m = {"value": round(v, 4)}
        if venue:
            col = sorted(theirs[k])
            mid = (col[(len(col) - 1) // 2] + col[len(col) // 2]) / 2
            m.update({"median": round(mid, 4), "range": [round(col[0], 4), round(col[-1], 4)],
                      "percentile": percentile(col, v) if placed else None})
        out["metrics"][k] = m
    if not venue:
        out["note"] = "no venue to set them beside: give --baseline"
    elif not placed:
        out["note"] = f"too few sentences to place among the venue's documents (fewer than {BLOCK_MIN})"
    return out


def link_type(form):
    """The fingerprint's type for a link written as form (lower case), or None."""
    head = form[:1].upper() + form[1:]
    for s in (head + ", the gauge reads the river.", head + " the float, the gauge reads the river."):
        m = FP.opening_link(s) if FP else None
        if m and m[1].strip(" ,").lower() == form:
            return m[0]
    return None


# A link a rewrite adds is put beside the venue's own use of that form: the number of venue documents in which it
# opens a sentence or is set off by commas inside one. On 2026-10-28 a draft added "by contrast", which none of the
# venue's 16 papers used that way, where 9 used "in contrast". A form no venue document uses is named with the forms
# of the same type that the venue does use, most documents first. It is a hint, not a flag.
def links_in_venue(venue, forms):
    if venue:   # a form in the venue's other language was not looked for there
        forms = [f for f in forms if bool(HAN_CHAR.search(f)) == (venue.get("language") == "zh")]
    if not venue or not forms:
        return None
    docs = venue["link_docs"]
    absent = {}
    for f in sorted(forms):
        if docs.get(f, 0):
            continue
        kind = link_type(f)
        same = sorted(((g, n) for g, n in docs.items() if g != f and kind and link_type(g) == kind),
                      key=lambda x: (-x[1], x[0]))[:3]
        absent[f] = {"type": kind, "venue_uses": dict(same)}
    return {"documents": venue["documents"], "forms": {f: docs.get(f, 0) for f in sorted(forms)},
            "not_in_venue": absent}


def _chinese_documents(fp, baseline):
    """(name, prose, suffix) for each Chinese document of a corpus: fp.collect keeps a document by its whitespace
    words, which Chinese prose does not have. Its floor of 400 words becomes 640 characters."""
    out = []
    for p in sorted(baseline.rglob("*")):
        if p.is_file() and (p.suffix.lower() in fp.TEXT_SUFFIXES or p.suffix.lower() == ".pdf"):
            t = fp.load(p)
            if t and is_zh(t) and zh().length(t) >= zh().zh_units(400):
                out.append((str(p.relative_to(baseline)), t, p.suffix.lower()))
    return out


def percentile(col, x):
    below = sum(1 for v in col if v < x)
    equal = sum(1 for v in col if v == x)
    return round(100 * (below + equal / 2) / len(col))


def at(col, pct):
    return col[int(pct / 100 * (len(col) - 1))]


DENSITY = ("clauses", "commas", "prepositions", "adverbs", "modifiers")
# What --forbid can rule out, by the feature that counts it. A colon is any colon not followed by a digit: the script
# cannot tell one that opens a list from one that restates the clause before it, so forbidding colons forbids both.
FORBIDDABLE = (("semicolons", "semicolon"), ("colons", "colon"), ("dashes", "dash"))
# Ceilings for an added sentence when no venue corpus is given: the 75th percentiles of one journal's published papers
# as this script measures them. A venue corpus replaces them, and the report says which was used. Why the 75th: on the
# sentences added in one real round, the 90th flagged none, the 50th flagged about half (most for a single "also" or
# "often"), and the 75th flagged only the densest. That is the round the value was chosen on.
DEFAULT_CEILING = {"words": 31, "clauses": 1, "commas": 2, "prepositions": 3, "adverbs": 1, "modifiers": 3}


def default_ceiling(chinese):
    """The ceilings for an added sentence without a venue: for Chinese the word ceiling in characters, the counts as
    they are. Neither is calibrated for Chinese."""
    return {**DEFAULT_CEILING, "words": zh().zh_units(DEFAULT_CEILING["words"])} if chinese else DEFAULT_CEILING


def short_ceiling(venue, chinese):
    """The length under which a split's piece is short: the venue's 10th percentile, or the English default. None for
    Chinese without a venue: no Chinese 10th percentile was ever measured, and the default converted to 16 characters
    would flag ordinary pieces."""
    return at(venue["columns"]["words"], SHORT_PCT) if venue else None if chinese else SHORT_DEFAULT


def section_ceiling(venue):
    """The ceilings for a sentence of a new section: the counts that grow with length at the 98th percentile, adverbs
    and modifiers at the 90th, the line a revision is held to."""
    return {k: at(venue["columns"][k], VENUE_PCT if k in BLOCK_DEVICES else BLOCK_PCT) for k in ("words",) + DENSITY}


# ---------------------------------------------------------------- judging

def judge(olds, news, venue, forbid=(), block=False):
    """One group: the old sentences (none for an addition) and the new ones."""
    kind = ("added" if not olds else "split" if len(news) > 1 and len(olds) == 1
            else "merged" if len(olds) > 1 else "revised")
    chinese = any(is_zh(x) for x in list(olds) + list(news))
    if venue and venue.get("language", "en") != ("zh" if chinese else "en"):
        venue = None   # a venue read in the other language measures another unit
    short_at = short_ceiling(venue, chinese)
    longer = zh().zh_units(LONGER_WORDS) if chinese else LONGER_WORDS
    raw_news, old_text = news, olds
    links_added = sorted((Counter(t for x in news for t in links(x)) - Counter(t for x in olds for t in links(x))).elements())
    at_opening = sorted((Counter(opening(x) for x in news if opening(x))
                         - Counter(opening(x) for x in olds if opening(x))).elements())
    olds, news = [unlinked(x) for x in olds], [unlinked(x) for x in news]
    fn = summed(news)
    fo = summed(olds) if olds else None
    # the same sums with every item of a data list counted, to say what folding the lists took away
    un = {k: sum(unfolded(x)[k] for x in news) for k in ("commas", "prepositions")}
    uo = {k: sum(unfolded(x)[k] for x in olds) for k in ("commas", "prepositions")}
    flags, added, folded_away = [], {}, []
    wh_ceiling = at(venue["columns"]["wh"], WH_PCT) if venue else DEFAULT_WH
    if fo:
        if fn["words"] - fo["words"] >= longer:
            flags.append("longer")
        punct = ("commas", "colons", "semicolons", "dashes")
        # A comma that replaces a semicolon or a colon is not added punctuation.
        if fn["commas"] > fo["commas"] and sum(fn[k] for k in punct) > sum(fo[k] for k in punct):
            flags.append("comma")
        elif un["commas"] > uo["commas"] and (un["commas"] + sum(fn[k] for k in punct[1:])
                                              > uo["commas"] + sum(fo[k] for k in punct[1:])):
            folded_away.append("comma")
        for k, name in (("colons", "colon"), ("semicolons", "semicolon"), ("dashes", "dash"),
                        ("parentheses", "parenthesis")):
            if fn[k] > fo[k]:
                flags.append(name)
        # Clauses are counted as occurrences gained: trading "because" for "which" turns a reason into a relative
        # clause. Adverbs and modifiers are counted net: a correction that swaps one term for another adds none.
        g = gained(olds, news, clause_tokens)
        if g:
            flags.append("clause")
            added["clauses"] = g
        for k, name, fnc in (("adverbs", "adverb", adverb_tokens), ("modifiers", "modifier", modifier_tokens)):
            g = gained(olds, news, fnc)
            if fn[k] > fo[k] and g:
                flags.append(name)
                added[k] = g
        if fn["prepositions"] - fo["prepositions"] >= MORE_PREPOSITIONS:
            flags.append("prepositions")
        elif un["prepositions"] - uo["prepositions"] >= MORE_PREPOSITIONS:
            folded_away.append("prepositions")
        g = gained(olds, news, wh_tokens)
        if g:
            added["wh"] = g
            if any(features(s)["wh"] > wh_ceiling for s in news):
                flags.append("wh")
        if fn["opener"] and not fo["opener"]:
            flags.append("opener")
        if kind == "merged":
            flags.append("merged")
    else:
        for k, name in (("colons", "colon"), ("semicolons", "semicolon"), ("dashes", "dash")):
            if fn[k]:
                flags.append(name)
        if any(worded_parentheses(s) for s in news):
            flags.append("parenthesis")
        added = {k: [t for s in news for t in f(s)] for k, f in
                 (("clauses", clause_tokens), ("adverbs", adverb_tokens), ("modifiers", modifier_tokens),
                  ("wh", wh_tokens))}
        added = {k: v for k, v in added.items() if v}
        if any(features(s)["wh"] > wh_ceiling for s in news):
            flags.append("wh")
    short = []
    if fo and kind == "split" and short_at is not None:
        before = max(features(o)["words"] for o in old_text)
        short = [x for x in raw_news if features(x)["words"] < min(short_at, before)]
        if short:
            flags.append("short")
    pct, dense_hits = {}, set()
    pct_used = ADDITION_PCT if fo is None else VENUE_PCT
    ceiling = ({k: at(venue["columns"][k], pct_used) for k in ("words",) + DENSITY} if venue
               else default_ceiling(chinese))
    if venue and block and fo is None:
        ceiling = section_ceiling(venue)
    # Without a venue, only additions are held to the default ceilings: a revision is already judged against the
    # sentence it replaced.
    if venue or fo is None:
        for s in raw_news:
            f1 = features(s)
            if venue:
                pct = {k: percentile(venue["columns"][k], f1[k]) for k in ("words",) + DENSITY}
            longest_old = max((features(o)["words"] for o in olds), default=0)
            grew = fo is None or features(unlinked(s))["words"] > (fo["words"] if kind != "merged" else longest_old)
            if f1["words"] > ceiling["words"] and grew:
                flags.append("long_for_venue")
            for k in DENSITY:
                if f1[k] > ceiling[k] and (fo is None or fn[k] > fo[k]):
                    dense_hits.add(k)
                elif k in un and unfolded(s)[k] > ceiling[k] and (fo is None or un[k] > uo[k]) and k not in folded_away:
                    folded_away.append(k)
        if dense_hits:
            flags.append("dense_for_venue")
        folded_away = [k for k in folded_away if k not in dense_hits]
    # A construction the author has ruled out (--forbid): the flag above asks for a reason, this one does not take one.
    forbidden = [name for k, name in FORBIDDABLE if name in forbid and fn[k] > (fo[k] if fo else 0)]
    if forbidden:
        flags.append("forbidden")
    return {"old": " ".join(old_text) or None, "new": " ".join(raw_news), "kind": kind, "features_old": fo,
            "features_new": fn, "added": added, "links_added": links_added, "links_added_opening": at_opening,
            "forbidden": forbidden, "dense": sorted(dense_hits), "short": short,
            "lists": sum(1 for x in raw_news if fold_lists(x) != x), "folded_away": folded_away,
            "lengths": [features(x)["words"] for x in raw_news],
            "venue_percentile": pct,
            "flags": sorted(set(flags), key=flags.index), "pieces": len(news), "olds": len(olds)}


def verdict_table(results):
    """The flags set against the author's verdicts, and which version of this script (its thresholds) set them."""
    import hashlib
    t = {"judged": 0, "flagged_rejected": 0, "flagged_accepted": 0, "unflagged_rejected": 0, "unflagged_accepted": 0,
         "script": hashlib.sha256(Path(__file__).resolve().read_bytes()).hexdigest()}
    for r in results:
        v = r.get("verdict")
        if v:
            t["judged"] += 1
            t[("flagged_" if r["flags"] else "unflagged_") + v] += 1
    return t


def main():
    ap = argparse.ArgumentParser(description="Check rewritten sentences one by one.")
    ap.add_argument("--target")
    ap.add_argument("--base")
    ap.add_argument("--pairs")
    ap.add_argument("--baseline")
    ap.add_argument("--exclude", action="append", default=[], metavar="GLOB",
                    help="leave out baseline files whose name matches (repeatable): the authors' own papers, which "
                         "would otherwise be part of the venue their draft is held to")
    ap.add_argument("--venue-cache", help="keep the venue's measured sentences here and reuse them while unchanged")
    ap.add_argument("--carriers", help="patterns (one per line) that a removed sentence must not take with it unflagged")
    ap.add_argument("--ledger", action="append", default=[],
                    help="a claim ledger (TSV with a 'claim' column); an edit that takes a bound claim out is flagged")
    ap.add_argument("--forbid", action="append", default=[], choices=[n for _, n in FORBIDDABLE],
                    help="a construction the author has ruled out (repeatable): a sentence that gains one is flagged "
                         "forbidden, which a reason to keep it does not clear")
    ap.add_argument("--new-section", action="store_true",
                    help=f"with --pairs: the added rows are one new section in reading order, so {BLOCK_MIN} or more are "
                         "judged as a whole against the venue (--target with --base sees where they stand)")
    ap.add_argument("--skip-command", action="append", default=[], metavar="NAME",
                    help="in .tex, drop \\NAME and its arguments before reading (repeatable): a placeholder macro")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    global FP
    fp = FP = fingerprint()
    fp.SKIP_COMMANDS[:] = a.skip_command
    removed = []
    carriers = read_carriers(a.carriers) if a.carriers else []
    bound = read_bound(a.ledger) if a.ledger else []
    verdicts = {}
    if a.pairs:
        if a.target or a.base:
            die("give --pairs, or --target with --base, not both")
        if not Path(a.pairs).is_file():
            die(f"no pairs file at {a.pairs}")
        rows = read_pairs(a.pairs)
        if not rows:
            die(f"{a.pairs} holds no rewritten sentence")
        verdicts = {rid: (v, why) for rid, _, _, v, why in rows}
        changes = [(rid, old, new) for rid, old, new, _, _ in rows if norm(" ".join(old)) != norm(" ".join(new))]
        compared = {"pairs": len(rows)}
    else:
        if not (a.target and a.base):
            die("give --target and --base (the version before the edit), or --pairs")
        target = read_prose(fp, a.target) if Path(a.target).exists() else {}
        units = {}
        base = read_prose(fp, a.base, units) if Path(a.base).exists() else {}
        if not any(target.values()):
            die(f"no prose in the target {a.target}")
        if not any(base.values()):
            die(f"no prose in the base {a.base}: nothing to compare the draft with")
        changes, removed = pair_changes(target, base)
        compared = {"target_sentences": sum(map(len, target.values())), "base_sentences": sum(map(len, base.values()))}
    # What a removal took with it and a share that disagrees need the whole draft; a pairs file has none.
    lost = lost_antecedents(removed, changes, base, units, target) if not a.pairs else {}
    draft = [s for ss in target.values() for s in ss] if not a.pairs else []
    dups, copies = duplicated(changes, target, base) if not a.pairs else ({}, [])
    nears = near_repeats(changes, target) if not a.pairs else {}
    if a.exclude and not a.baseline:
        die("--exclude names baseline files to leave out; give --baseline")
    # A run with a Chinese sentence in it states the Chinese limits; a run mostly of Chinese sentences reads the
    # venue's Chinese sentences, and its English ones are held to the English default ceilings (and the reverse).
    read = [s for _, olds, news in changes for s in list(olds) + list(news)] + [o for _, o in removed]
    zh_read = sum(1 for s in read if is_zh(s))
    chinese, venue_zh = zh_read > 0, 2 * zh_read > len(read)
    venue = venue_distribution(fp, a.baseline, a.venue_cache, venue_zh, a.exclude) if a.baseline else None
    # New prose is one block in one language: the added sentences in the language the venue is read in.
    sections = new_sections(changes, target if not a.pairs else None, venue_zh, a.new_section) if venue else []
    judged = [x for x in sections if parts_of(len(x[1]), venue)]
    unfit = [x for x in sections if not parts_of(len(x[1]), venue)]
    in_section = {(f, s) for f, ss in judged for s in ss}
    additions = sum(1 for _, olds, news in changes if not olds for s in news)
    short_at = short_ceiling(venue, venue_zh)
    results = []
    for where, olds, news in changes:
        block = not olds and all((where if not a.pairs else "pairs", s) in in_section for s in news)
        r = judge(olds, news, venue, a.forbid, block)
        r["where"], r["new_section"] = where, block
        found = shares_elsewhere(olds, news, draft) if draft else []
        if found:
            r["flags"].append("count_elsewhere")
            r["shares_elsewhere"] = found
        same = [d for s in news for d in dups.get((where, s), [])]
        if same:
            r["flags"].append("duplicates_elsewhere")
            r["duplicates"] = same
        near = [d for s in news for d in nears.get((where, s), [])]
        if near:
            r["flags"].append("repeats_elsewhere")
            r["repeats"] = near
        alone = [x for x in (multiple_without_count(s, target.get(where, []) if not a.pairs else []) for s in news) if x]
        if alone:
            r["flags"].append("multiple_without_count")
            r["multiple"] = alone
        hit = bound_rows(r["old"], r["new"], bound)
        if hit:
            r["flags"].append("bound_in_ledger")
            r["ledger_rows"] = hit
        if where in verdicts:
            r["verdict"], r["reason"] = verdicts[where]
        results.append(r)
    removed_flagged = 0
    for where, old in removed:
        what = carried(old, carriers)
        took = lost.get((where, old)) or []
        hit = bound_rows(old, "", bound)
        if not what and not took and not hit:
            continue
        removed_flagged += 1
        results.append({"old": old, "new": "", "kind": "removed", "where": where, "features_old": features(old),
                        "features_new": None, "added": {}, "dense": [], "venue_percentile": {}, "carried": what,
                        "antecedent": took,
                        "flags": (["removed_carrier"] if what else []) + (["took_antecedent"] if took else [])
                                 + (["bound_in_ledger"] if hit else []),
                        "ledger_rows": hit, "pieces": 0, "olds": 1})
        if where in verdicts:
            results[-1]["verdict"], results[-1]["reason"] = verdicts[where]
    for where, s, same in copies:
        # a copy of a sentence the draft already had: pairing took it as unchanged, the count shows it
        results.append({"old": None, "new": s, "kind": "copied", "where": where, "features_old": None,
                        "features_new": features(s), "added": {}, "dense": [], "venue_percentile": {},
                        "duplicates": same, "flags": ["duplicates_elsewhere"], "pieces": 1, "olds": 0})
    flagged = [r for r in results if r["flags"]]
    kinds = Counter(r["kind"] for r in results)
    compared.update({"changed": len(results) - removed_flagged, "revised": kinds["revised"], "split": kinds["split"],
                     "merged": kinds["merged"], "added": kinds["added"], "removed": len(removed),
                     "removed_flagged": removed_flagged,
                     # counted apart (D3), so their volume on a real draft can be read
                     "took_antecedent": sum(1 for r in results if "took_antecedent" in r["flags"]),
                     "count_elsewhere": sum(1 for r in results if "count_elsewhere" in r["flags"]),
                     "copied": kinds["copied"],
                     "duplicates_elsewhere": sum(1 for r in results if "duplicates_elsewhere" in r["flags"]),
                     "repeats_elsewhere": sum(1 for r in results if "repeats_elsewhere" in r["flags"]),
                     "multiple_without_count": sum(1 for r in results if "multiple_without_count" in r["flags"]),
                     "bound_in_ledger": sum(1 for r in results if "bound_in_ledger" in r["flags"])})
    # judged against the default ceilings, not a venue: every addition without one, and with one, the additions in
    # the other language
    unjudged = sum(1 for r in results if r["kind"] == "added"
                   and (venue is None or is_zh(r["new"]) != (venue.get("language") == "zh")))
    linked = Counter(t for r in results for t in r.get("links_added", []))
    opened = Counter(t for r in results for t in r.get("links_added_opening", []))
    forbidden = [r for r in results if r.get("forbidden")]
    in_venue = links_in_venue(venue, linked)
    # which row of a pairs file a sentence of its section came from
    rows_of = {s: where for where, olds, news in changes if not olds for s in news} if a.pairs else {}
    shaped = block_report(judged, unfit, venue, short_at, rows_of)
    limits, english = LIMITS, [s for s in read if not is_zh(s)]
    if chinese:
        limits = zh().LIMITS_SENTENCES + (f"; for the {len(english)} English sentence(s) of this input, " + LIMITS
                                          if english else "")
    fresh = [s for _, _, news in changes for s in news]
    hints = new_prose(fresh, venue, venue_zh) if fresh else None
    with_lists = [r for r in results if r.get("lists")]
    away = [r for r in results if r.get("folded_away")]
    out = {"schema_version": 2, "compared": compared, "changed": len(results) - removed_flagged, "flagged": len(flagged),
           "ledgers_missing": MISSING_LEDGERS,
           "added_without_venue": unjudged,
           "links_added": dict(sorted(linked.items())),
           "links_added_opening": dict(sorted(opened.items())),
           "links_in_venue": in_venue,
           "block": shaped,
           "new_prose": hints,
           "folded_lists": {"sentences": len(with_lists), "marks_folded_away": [r["where"] for r in away],
                            "unflagged": [r["where"] for r in away if not r["flags"]]},
           "short_ceiling": {"value": short_at, "from": (f"venue p{SHORT_PCT}" if venue else "default" if short_at
                                                         else "none without a Chinese venue")},
           "wh_ceiling": ({"value": at(venue["columns"]["wh"], WH_PCT), "from": f"venue p{WH_PCT}",
                           "venue_share_two_or_more": round(sum(1 for v in venue["columns"]["wh"] if v >= 2)
                                                            / len(venue["columns"]["wh"]), 4)}
                          if venue and not venue_zh else {"value": DEFAULT_WH, "from": "default"}
                          if english or not chinese else None),   # wh-words are not counted in Chinese
           "forbid": sorted(set(a.forbid)), "forbidden": len(forbidden),
           "venue": ({"documents": venue["documents"], "sentences": venue["sentences"],
                      "excluded": venue["excluded"], "exclude_patterns": list(a.exclude),
                      "p90": {k: at(venue["columns"][k], VENUE_PCT) for k in ("words",) + DENSITY},
                      "p75": {k: at(venue["columns"][k], ADDITION_PCT) for k in ("words",) + DENSITY},
                      "new_section_held_to": ({"pct": BLOCK_PCT, "device_pct": VENUE_PCT, "devices": list(BLOCK_DEVICES),
                                               **section_ceiling(venue)} if judged else None)}
                     if venue else None),
           "limits": limits, "acceptance": ACCEPTANCE,
           "verdicts": verdict_table(results) if verdicts else None,
           "sentences": results,
           "issues": [{"where": r["where"], "flags": r["flags"], "added": r["added"], "new": r["new"],
                       **({"forbidden": r["forbidden"]} if r.get("forbidden") else {}),
                       **({"old": r["old"], "carried": r["carried"], "antecedent": r["antecedent"]}
                          if r["kind"] == "removed" else {}),
                       **({"shares_elsewhere": r["shares_elsewhere"]} if r.get("shares_elsewhere") else {}),
                       **({"duplicates": r["duplicates"]} if r.get("duplicates") else {}),
                       **({"repeats": r["repeats"]} if r.get("repeats") else {}),
                       **({"multiple": r["multiple"]} if r.get("multiple") else {}),
                       **({"ledger_rows": r["ledger_rows"]} if r.get("ledger_rows") else {})}
                      for r in flagged]}
    if chinese:
        out["language"] = "zh" if venue_zh else "mixed"
        if out["venue"] and venue_zh:
            out["venue"]["language"] = "zh"
    if a.json:
        print(json.dumps(out, ensure_ascii=False, indent=1))
    else:
        print(f"changed sentences: {len(results) - removed_flagged} ({kinds['revised']} revised, {kinds['split']} split, "
              f"{kinds['merged']} merged, {kinds['added']} added); removed without a successor: {len(removed)}, "
              f"{removed_flagged} of them carrying something; flagged: {len(flagged)}")
        if venue:
            print(f"venue: {venue['sentences']} sentences from {venue['documents']} documents"
                  + (f" ({len(venue['excluded'])} excluded: {', '.join(venue['excluded'])})" if venue["excluded"] else
                     f" (--exclude {' '.join(a.exclude)} matched no file)" if a.exclude else "") + "; p90 "
                  + ", ".join(f"{k} {v}" for k, v in out["venue"]["p90"].items())
                  + f"; added sentences held to p{ADDITION_PCT} "
                  + ", ".join(f"{k} {v}" for k, v in out["venue"]["p75"].items()))
        elif unjudged and chinese:
            print(f"{unjudged} added sentence(s) held to default ceilings, not to a venue, converted to characters and "
                  "uncalibrated for Chinese: give --baseline with a Chinese corpus ("
                  + ", ".join(f"{'chars' if k == 'words' else k} {v}" for k, v in default_ceiling(True).items()) + ")")
        elif unjudged:
            print(f"{unjudged} added sentence(s) held to default ceilings, not to a venue: give --baseline "
                  + "(" + ", ".join(f"{k} {v}" for k, v in DEFAULT_CEILING.items()) + ")")
        for x in (shaped or {}).get("sections", []):
            held = ", ".join(f"{k} {v}" for k, v in section_ceiling(venue).items())
            print(f"new section in {x['where']}, {x['sentences']} added sentences from \"{x['begins']} ...\": each held "
                  f"to the venue's p{BLOCK_PCT}, {' and '.join(BLOCK_DEVICES)} to its p{VENUE_PCT} ({held}), a colon, semicolon, "
                  "dash or worded parenthesis flagged as in any added sentence; its shape"
                  + (f", in {x['parts']} parts," if x["parts"] > 1 else "") + f" against {x['windows']} windows of as "
                  f"many sentences from {x['documents']} venue documents:")
            for k, m in x["metrics"].items():
                if k.startswith("dense_"):
                    continue
                print(f"  {k} {m['value']}" + (f" (percentile {m['percentile']}, band {m['band'][0]}-{m['band'][1]})"
                                               + ("  OUTSIDE" if m["outside"] else "") if "band" in m else f" ({m['note']})"))
            dense = {k: m for k, m in x["metrics"].items() if k.startswith("dense_")}
            if dense:
                print(f"  share of its sentences above the venue's p{VENUE_PCT}, lists of numbers or names folded to one "
                      "item (outside only above the band):")
            for k, m in dense.items():
                print(f"    {k[6:]} more than {m['above']}: {m['value']} (percentile {m['percentile']}, band up to "
                      f"{m['band'][1]})" + ("  OUTSIDE" if m["outside"] else ""))
                for h in m.get("heaviest", []):
                    print(f"      read first [{h['where']}] ({k[6:]} {h['count']}): {h['sentence']}")
        for x in (shaped or {}).get("sections", []):
            for k, m in x["metrics"].items():
                if m.get("parts_beyond"):
                    print(f"  to look at, not counted: of the {x['parts']} equal parts of the section in {x['where']}, part "
                          f"{', '.join(map(str, m['parts_beyond']))} has a {k} beyond any stretch of the venue")
        for x in (shaped or {}).get("not_judged", []):
            print(f"new section in {x['where']}, {x['sentences']} added sentences: {x['note']}")
        if not sections and additions >= BLOCK_MIN and (a.pairs or not venue):
            print(f"{additions} added sentences judged one by one: "
                  + ("a new section is judged as a whole with --baseline" if not venue else
                     "if they are one new section in reading order, say so with --new-section"))
        wc = out["wh_ceiling"]
        if wc:
            print(f"wh-words (what, where, whether, which, who, how, why, when ...): a sentence with more than "
                  f"{wc['value']} is flagged wh ({wc['from']}"
                  + (f"; {100 * wc['venue_share_two_or_more']:.1f}% of venue sentences hold two or more)"
                     if "venue_share_two_or_more" in wc else ")"))
        if a.forbid:
            print(f"forbidden ({', '.join(sorted(set(a.forbid)))}): {len(forbidden)} sentence(s) gain one; change them, "
                  "a reason to keep them does not clear this")
            for r in forbidden:
                print(f"  [{r['where']}] {', '.join(r['forbidden'])}: {r['new']}")
        for r in flagged:
            if r["kind"] == "removed":
                print(f"\n[{r['where']}] removed: {', '.join(r['carried'] + ['took an antecedent'] * bool(r['antecedent']) + ['bound in the claim ledger'] * bool(r.get('ledger_rows')))}")
                print(f"  was: {r['old']}")
                if r.get("ledger_rows"):
                    print(f"  update in this round: claim ledger {', '.join(r['ledger_rows'])} and the reading notes")
                for h in r["antecedent"]:
                    print(f"  a later sentence still says '{h['phrase']}': {h['sentence']}")
                continue
            fo, fn = r["features_old"], r["features_new"]
            unit = "chars" if is_zh(r["new"] or r["old"] or "") else "words"
            size = f"{fo['words']}->{fn['words']} {unit}" if fo else f"{fn['words']} {unit}, {r['kind']}"
            extra = "; ".join(f"{k}: {', '.join(v)}" for k, v in r["added"].items())
            print(f"\n[{r['where']}] {r['kind']}: {', '.join(r['flags'])}  ({size})" + (f"  [{extra}]" if extra else ""))
            if r["old"]:
                print(f"  was: {r['old']}")
            print(f"  now: {r['new']}")
            if r.get("ledger_rows"):
                print(f"  update in this round: claim ledger {', '.join(r['ledger_rows'])} and the reading notes")
            for d in r.get("duplicates") or []:
                print(f"  the same, letter for letter, as [{d['where']}]: {d['sentence']}")
            for x in r.get("shares_elsewhere") or []:
                print(f"  '{x['share']}' beside the draft's other shares of the same total:")
                for t in x["sentences"]:
                    print(f"    {t}")
        if not results and not removed:
            print("no sentence changed")
        vt = out["verdicts"]
        if vt:
            print(f"\nauthor verdicts on {vt['judged']} of {len(results)} changed sentences (script {vt['script'][:12]}): "
                  f"flagged and rejected {vt['flagged_rejected']}, flagged but kept {vt['flagged_accepted']}, "
                  f"not flagged but rejected {vt['unflagged_rejected']}, not flagged and kept {vt['unflagged_accepted']}")
        if linked:
            n = sum(1 for r in results if r.get("links_added"))
            inside = linked - opened
            nv = (lambda k: f" (venue {in_venue['forms'][k]} of {in_venue['documents']})"  # noqa: E731
                  if in_venue and k in in_venue["forms"] else "")
            print(f"\nlinking adverbials added, not flagged: {sum(linked.values())} in {n} sentence(s); opening a "
                  f"sentence: {', '.join(f'{k} x{v}{nv(k)}' for k, v in sorted(opened.items())) or 'none'}; inside one: "
                  f"{', '.join(f'{k} x{v}{nv(k)}' for k, v in sorted(inside.items())) or 'none'}")
            for k, x in (in_venue or {}).get("not_in_venue", {}).items():
                print(f"  no venue document uses '{k}'" + (f"; its {x['type']} links there: "
                      + ", ".join(f"{g} ({c} of {in_venue['documents']})" for g, c in x["venue_uses"].items())
                      if x["venue_uses"] else ""))
        fl = out["folded_lists"]
        if fl["sentences"]:
            print(f"\nlists of numbers or names folded to one item before commas and prepositions were counted: in "
                  f"{fl['sentences']} sentence(s); over a line only with the list counted item by item, not flagged for "
                  f"it: {len(fl['marks_folded_away'])}" + (f" ({', '.join(fl['marks_folded_away'])})"
                                                           if fl["marks_folded_away"] else ""))
        if hints:
            print(f"\nthe {hints['sentences']} new and rewritten sentences as a set, a hint, not acceptance and not a "
                  "flag" + (f" (beside {hints['documents']} venue documents, each whole)" if venue else "") + ":")
            for k, label in (("linking_opener_share", "linking opener share"), ("wh_per_100w", "wh-words per 100 words")):
                m = hints["metrics"].get(k)
                if not m:
                    continue
                print(f"  {label:<24}{m['value']:>8.3f}" + (
                    f"   venue median {m['median']:.3f}, range {m['range'][0]:.3f}-{m['range'][1]:.3f}"
                    + (f", percentile {m['percentile']}" if m["percentile"] is not None else "") if "median" in m else ""))
            if hints.get("note"):
                print(f"  {hints['note']}")
            if hints["other_language"]:
                print(f"  {hints['other_language']} sentence(s) in the other language are not in the set")
        if MISSING_LEDGERS:
            print(f"\nclaim ledger not found, so edits to bound sentences were not named: {', '.join(MISSING_LEDGERS)}")
        print(f"\n{limits}")
        print(ACCEPTANCE)
    sys.exit(1 if flagged or (shaped and shaped["outside"]) else 0)


if __name__ == "__main__":
    main()
