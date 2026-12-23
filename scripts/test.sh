#!/usr/bin/env bash
# scripts/test.sh — runs the regression test suite (295 automated tests, labelled T2-T313: T2-T18 toolkit + T19-T32 citation/env + T33-T44 public toolkit features + T45-T49 reference metadata + T50 canonical skills tree + T54-T58 release governance + T59 docs consistency + T60 Markdown BibTeX + T61-T63 productization + T64-T72 thesis control + T73 lost-in-conversation bench + T74-T111 revision escalation and human gates + T112-T115 argument and clean-room review governance + T116-T124 project-intent control + T125-T126 verify-refs parser + T127-T128 prose fingerprint + T129-T130 claim positioning + T131-T134 estimator alignment + T137 lightweight author control + T138 Harvard/Markdown claim positioning + T139-T140 and T203 fingerprint baseline precondition + T142-T147 claim ledger + T148-T153 commit gate + T154-T157 fails-closed registry + T158-T162 review findings + T163-T168 and T198-T202 number ledger + T169-T171 audits that name what they did not read + T172-T174 claim-positioning precision + T175-T177 venue baseline construction + T178-T183 session scan + T184 the header's own count + T185-T187 the public-content audit reports what it read + T188-T189 the scripts/ audits fail closed and the docs' skill count is derived + T190 every path the README's structure block names exists + T191-T193 writing loop, experimental + T194-T195 method credits in the full claim-ledger scan + T204-T210 and T214-T215 changed-sentence audit + T216-T218 prose view, spelling consistency and citation reconciliation for LaTeX drafts + T219 fingerprint drops environment names + T220 fingerprint per-file peaks + T211-T213 venue topic and contribution type + T196-T197 a venue name containing an ampersand + T230-T238, T247, T250 and T252 generated copies rerun against their generators + T239-T246, T248, T249, T251, T253 and T274 figure and table reviews + T254-T255 a supplement's ledgers and files + T256-T257 links between sentences + T258 the edge of the baseline + T259-T267 a found snippet is not a read one, and claims with no \cite + T268 paragraph openers + T269 a number that ends a sentence + T270 speculation is a hedge + T271 method word forms share one source + T272 a number set as 4{,}120 reads as 4,120 + T273 a digit-group comma is not a comma + T275 a bare % in a pairs cell is a percent sign + T276-T279 the finding ledger closes each review finding + T280 a proposal is judged against the whole paper + T281-T282 a finding closed by a limitation is counted apart, and an open one needs the author before submission + T283 the whole-paper gate reads the finding ledger + T284-T290 Chinese input to the sentence audits + T291-T294 links by type, the stretch without one and forbidden constructions + T295 the blind read + T296-T297 clauses that are not clauses and links the venue uses + T298 a reference heading near the top + T299-T301 terminology against the venue + T302-T303 wh-clauses, sentence by sentence and per document + T304-T305 new prose as a block and sentences cut short + T306-T308 placeholder commands left out of LaTeX prose + T309 no Python file warns when compiled + T310 a list of numbers is one item + T311 a section dense in every sentence + T312 new sentences as a set beside the venue's documents + T313 planted machine prose in a new section) for academic-writing-toolkit. Tests whose body reaches into archive/skills/ run only with AWT_TEST_RETIRED=1.
# Self-contained; saves and restores any state it mutates.
# Exit 0 if all tests pass, 1 if any fail. CI-suitable.
# Note: pipefail is intentionally NOT enabled. Several tests assert that a
# command exits non-zero (doctor on drift, sync on missing markers, make
# init without a tty) and then grep for the expected error message. Under
# pipefail the command's non-zero exit would trump grep's success and the
# pipeline would always evaluate as failure.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Several tests run doctor inside a throwaway copy of the repository, which has
# no project-local .venv. Doctor asks the export converter whether it can
# convert, so without this the copies fall back to the system interpreter and
# report a broken export the test did not introduce. Declared here rather than
# by loosening what those tests assert.
if [ -z "${AWT_PYTHON:-}" ]; then
    for _candidate in "$REPO_ROOT/.venv/bin/python" "$REPO_ROOT/.venv/Scripts/python.exe"; do
        [ -x "$_candidate" ] && { export AWT_PYTHON="$_candidate"; break; }
    done
fi
# Doctor asks the export converter whether it can convert, and several tests
# run doctor. Without a backend anywhere those tests fail as "T2 symlink
# corruption + repair", which points at nothing. Say it here instead.
if ! "${AWT_PYTHON:-python3}" "$REPO_ROOT/.claude/skills/export/scripts/convert_to_docx.py" --check >/dev/null 2>&1; then
    printf "\033[31merror:\033[0m the export converter has no conversion backend, so the tests that run doctor cannot pass.\n" >&2
    printf "       fix: make setup   (or: python3 -m venv .venv && .venv/bin/pip install -r .claude/skills/export/scripts/requirements.txt)\n" >&2
    exit 2
fi
source "$SCRIPT_DIR/lib.sh"

cd "$REPO_ROOT"

PASSES=0
FAIL_LIST=()

# A green suite total says how many tests ran, not what they cover. A large
# share of these exercise validators for bundles retired under archive/skills/,
# kept on purpose (README: history; validators run with `make test-all`) but
# easy to read as coverage of the live toolkit: "all N passed" was read that
# way once by the person writing this, with the split line printed right
# above it. The runner sorts each test by whether its body reaches into
# archive/skills/. Retired tests run only when AWT_TEST_RETIRED=1 (CI sets it);
# by default they stay registered and counted, and the summary says how many
# did not run, so the headline number is the live one. (This comment once
# said "59 of these"; nothing counted that either.)
RETIRED_PASSES=0
LIVE_PASSES=0
RETIRED_SKIPPED=0
RUN_RETIRED="${AWT_TEST_RETIRED:-0}"

_test_surface() {
    local body
    body=$(declare -f "$1" 2>/dev/null)
    case "$body" in
        *"archive/skills/"*) printf 'retired' ;;
        *) printf 'live' ;;
    esac
}

run_test() {
    local name="$1"
    local fn="$2"
    local surface
    surface=$(_test_surface "$fn")
    if [[ "$surface" == "retired" && "$RUN_RETIRED" != "1" ]]; then
        RETIRED_SKIPPED=$((RETIRED_SKIPPED+1))
        return 0
    fi
    if "$fn"; then
        pass "$name"
        PASSES=$((PASSES+1))
        if [[ "$surface" == "retired" ]]; then
            RETIRED_PASSES=$((RETIRED_PASSES+1))
        else
            LIVE_PASSES=$((LIVE_PASSES+1))
        fi
    else
        fail "$name"
        FAIL_LIST+=("$name")
    fi
}

_make_tmp_repo() {
    local tmp
    tmp=$(mktemp -d) || return 1
    cp -R \
        "$REPO_ROOT/scripts" \
        "$REPO_ROOT/templates" \
        "$REPO_ROOT/.claude" \
        "$REPO_ROOT/.agents" \
        "$REPO_ROOT/CLAUDE.md" \
        "$REPO_ROOT/AGENTS.md" \
        "$REPO_ROOT/GEMINI.md" \
        "$tmp" || return 1
    printf '%s\n' "$tmp"
}

# --- T2: symlink corruption recovery ----------------------------------------
test_T2() {
    local tmp skill
    tmp=$(_make_tmp_repo) || return 1
    skill=$(find "$tmp/.claude/skills" -maxdepth 1 -mindepth 1 -type d | head -1 | xargs basename)
    [[ -z "$skill" ]] && return 1

    rm -rf "$tmp/.agents/skills/$skill"
    mkdir -p "$tmp/.agents/skills/$skill"
    cp "$tmp/.claude/skills/$skill/SKILL.md" "$tmp/.agents/skills/$skill/SKILL.md" 2>/dev/null || true

    # doctor should fail (we expect non-zero exit)
    if (cd "$tmp" && bash scripts/doctor.sh >/dev/null 2>&1); then
        rm -rf "$tmp"
        return 1
    fi

    if ! (cd "$tmp" && bash scripts/repair.sh >/dev/null 2>&1); then
        rm -rf "$tmp"
        return 1
    fi

    # doctor should now pass — note: only the symlink check matters; if deps fail, that's not a T2 failure
    if test -L "$tmp/.agents/skills/$skill" && \
       [[ "$(readlink "$tmp/.agents/skills/$skill")" == "../../.claude/skills/$skill" ]]; then
        rm -rf "$tmp"
        return 0
    fi
    rm -rf "$tmp"
    return 1
}

# --- T3: sync drift detection ------------------------------------------------
test_T3() {
    local agents_backup
    agents_backup=$(mktemp)
    cp AGENTS.md "$agents_backup"

    echo "stray line for T3" >> AGENTS.md
    if bash scripts/doctor.sh 2>&1 | grep -q "config sync — AGENTS.md or GEMINI.md drifted"; then
        bash scripts/sync-config.sh >/dev/null 2>&1
        local restored_ok=0
        if diff -q AGENTS.md "$agents_backup" >/dev/null; then restored_ok=1; fi
        # Belt-and-braces: ensure backup state is on disk regardless of sync's
        # success, so a future sync regression cannot leave AGENTS.md corrupted.
        cp "$agents_backup" AGENTS.md
        rm -f "$agents_backup"
        [[ $restored_ok -eq 1 ]]
        return $?
    fi
    cp "$agents_backup" AGENTS.md
    rm -f "$agents_backup"
    return 1
}

# --- T4: CLAUDE.md edit propagation -----------------------------------------
test_T4() {
    local backup
    backup=$(mktemp)
    cp CLAUDE.md "$backup"

    # Use a marker that's unlikely to collide with real content
    local sentinel="T4_TEST_TOKEN_$$"
    echo "<!-- $sentinel -->" >> CLAUDE.md
    # Move sentinel into the SHARED block: place it just before SHARED:END.
    # On awk failure the && short-circuits the mv, but we must still clean
    # up CLAUDE.md.tmp ourselves — otherwise it lingers as untracked junk
    # and the next doctor/sync run trips on it.
    if awk -v s="<!-- $sentinel -->" '
        $0 == "<!-- SHARED:END -->" { print s }
        { print }
    ' "$backup" > CLAUDE.md.tmp; then
        mv CLAUDE.md.tmp CLAUDE.md
    else
        rm -f CLAUDE.md.tmp
        cp "$backup" CLAUDE.md
        rm -f "$backup"
        return 1
    fi

    bash scripts/sync-config.sh >/dev/null 2>&1
    local agents_has gemini_has
    grep -q "$sentinel" AGENTS.md && agents_has=1 || agents_has=0
    grep -q "$sentinel" GEMINI.md && gemini_has=1 || gemini_has=0

    cp "$backup" CLAUDE.md
    rm -f "$backup"
    bash scripts/sync-config.sh >/dev/null 2>&1
    [[ $agents_has -eq 1 && $gemini_has -eq 1 ]]
}

# --- T5: marker missing → sync aborts ---------------------------------------
test_T5() {
    local backup tmp
    backup=$(mktemp)
    tmp=$(mktemp -d)
    cp CLAUDE.md "$backup"

    grep -v "SHARED:START" "$backup" > CLAUDE.md
    if bash scripts/sync-config.sh CLAUDE.md "$tmp" 2>&1 | grep -q "expected exactly one"; then
        local exit_correct=1
    else
        local exit_correct=0
    fi

    cp "$backup" CLAUDE.md
    rm -rf "$backup" "$tmp"
    [[ $exit_correct -eq 1 ]]
}

# --- T8: idempotency ---------------------------------------------------------
test_T8() {
    bash scripts/sync-config.sh >/dev/null 2>&1
    local hash1 hash2
    hash1=$(cat AGENTS.md GEMINI.md | shasum | cut -d' ' -f1)
    bash scripts/sync-config.sh >/dev/null 2>&1
    hash2=$(cat AGENTS.md GEMINI.md | shasum | cut -d' ' -f1)
    [[ "$hash1" == "$hash2" ]]
}

# --- T9: make init aborts in non-interactive mode ---------------------------
test_T9() {
    if make init < /dev/null 2>&1 | grep -q "make init requires a tty"; then
        return 0
    fi
    return 1
}

# --- T10: core.fileMode auto-fix --------------------------------------------
test_T10() {
    local orig
    orig=$(git config --get core.fileMode || echo "__UNSET__")
    git config --unset core.fileMode 2>/dev/null || true

    bash scripts/repair.sh >/dev/null 2>&1
    local after
    after=$(git config --get core.fileMode || echo "__UNSET__")

    # Restore (or leave at false if it was unset; false is the desired state anyway)
    if [[ "$orig" != "__UNSET__" && "$orig" != "false" ]]; then
        git config core.fileMode "$orig"
    fi

    [[ "$after" == "false" ]]
}

# --- T11: no CLAUDE_SKILL_DIR in skill files --------------------------------
test_T11() {
    # No CLAUDE_SKILL_DIR references in skill prose or user docs.
    # Return 0/1 (run_test handles output) to match T2-T10 style.
    ! grep -rq 'CLAUDE_SKILL_DIR' "$REPO_ROOT/.claude/skills/" "$REPO_ROOT/docs/skills/"
}

# --- T12: no export_output in skill files -----------------------------------
test_T12() {
    # No export_output references in skill prose or user docs
    ! grep -rq 'export_output' "$REPO_ROOT/.claude/skills/" "$REPO_ROOT/docs/skills/"
}

# --- T13: no `revisiting` status enum ---------------------------------------
test_T13() {
    # No `revisiting` status anywhere — only `reading | completed | integrated`
    # docs/superpowers/ contains internal design specs that may legitimately describe
    # the bug; only skill docs and README are user-facing.
    ! grep -rqE '\brevisiting\b' "$REPO_ROOT/README.md" "$REPO_ROOT/.cursor/" "$REPO_ROOT/docs/skills/" "$REPO_ROOT/.claude/skills/" 2>/dev/null
}

# --- T14: no deprecated vocab in /map+/note ---------------------------------
test_T14() {
    # No deprecated vocab (argue|cite|data|method) in matrix-cell context
    # within /map skill files and the /note user doc's standard-types section.
    local files=(
        "$REPO_ROOT/.claude/skills/map/SKILL.md"
        "$REPO_ROOT/docs/skills/04-map.md"
    )
    # Scope to lines containing | (table-cell delimiter) to skip prose like
    # "data consistency" or "must cite the source".
    if grep -E '\|.*\b(argue|cite|data|method)\b' "${files[@]}" 2>/dev/null | grep -q .; then
        return 1
    fi
    # Also check the /note user doc for the 6-element list as "standard types"
    ! grep -qE '`(argue|cite|data|method)`' "$REPO_ROOT/docs/skills/02-note.md"
}

# --- T15: no compile_pdf.py references --------------------------------------
test_T15() {
    # No compile_pdf.py references in user-facing docs — that script does not exist.
    # docs/superpowers/ contains internal design specs that may legitimately describe
    # the bug; only skill docs and README are user-facing.
    ! grep -rq 'compile_pdf.py' "$REPO_ROOT/docs/skills/" "$REPO_ROOT/README.md"
}

# --- T16: no PDF export claim in setup docs ---------------------------------
test_T16() {
    # No "Word/PDF" or "to Word and PDF" in setup docs — /export only produces .docx + .zip
    ! grep -lE '(Word/PDF|to Word and PDF)' "$REPO_ROOT"/docs/setup-*.md 2>/dev/null | grep -q .
}

# --- T17: Python 3.8 import safety ------------------------------------------
test_T17() {
    local script="$REPO_ROOT/.claude/skills/export/scripts/convert_to_docx.py"
    grep -q '^from __future__ import annotations$' "$script" || return 1
    if command -v python3.8 >/dev/null 2>&1; then
        python3.8 -c "import importlib.util as u; s=u.spec_from_file_location('m','$script'); m=u.module_from_spec(s); s.loader.exec_module(m)" 2>/dev/null || return 1
    fi
    return 0
}

# --- T18: allowed-tools sanity (/map + /verify) -----------------------------
test_T18() {
    # /map needs Write (line 62 says "use Write if creating new")
    grep -qE '^allowed-tools:.*\bWrite\b' "$REPO_ROOT/.claude/skills/map/SKILL.md" || return 1
    # /verify needs Read (Edit requires prior Read per harness contract)
    grep -qE '^allowed-tools:.*\bRead\b' "$REPO_ROOT/archive/skills/verify/SKILL.md" || return 1
    return 0
}

# --- Citation tests (T19-T31): C-rest /audit citation enhancement ----------
# Each test invokes scripts/audit-citations.py against a fixture under
# tests/citation/fixtures/<name>/ and asserts on the JSON output's exit
# code + at least one issue with the expected `kind`. Stdlib only.

# Helper: run audit-citations.py and assert (exit code, kind) — prints
# nothing on success; non-zero return propagates failure to run_test.
_assert_citation() {
    local fixture="$1"
    local style_arg="$2"   # may be empty string when --style omitted
    local expected_exit="$3"
    local expected_kind="$4"
    local out rc
    if [[ -n "$style_arg" ]]; then
        out=$(python3 scripts/audit-citations.py \
            --base-dir "tests/citation/fixtures/$fixture" \
            --style "$style_arg" --json 2>&1)
    else
        out=$(python3 scripts/audit-citations.py \
            --base-dir "tests/citation/fixtures/$fixture" --json 2>&1)
    fi
    rc=$?
    if [[ "$rc" -ne "$expected_exit" ]]; then
        echo "  expected exit $expected_exit, got $rc for fixture $fixture" >&2
        echo "$out" >&2
        return 1
    fi
    if [[ -n "$expected_kind" ]]; then
        echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
kind = sys.argv[1]
issues = [i for i in d['issues'] if i['kind'] == kind]
if not issues:
    print('expected kind=' + kind + ', got kinds=' + str(sorted(set(i['kind'] for i in d['issues']))), file=sys.stderr)
    sys.exit(1)
" "$expected_kind" || return 1
    fi
    return 0
}

test_T19() { _assert_citation phantom harvard 1 phantom; }
test_T20() { _assert_citation unused harvard 1 unused; }
test_T21() { _assert_citation mixed_style "" 1 style-outlier; }
test_T22() { _assert_citation format_apa_in_harvard_project harvard 1 format-comma; }
test_T23() { _assert_citation format_harvard_in_apa_project apa 1 format-comma; }
test_T24() { _assert_citation source_lint_fail harvard 1 notes-source-malformed; }
test_T25() { _assert_citation multi_author_etal apa 1 format-etal-threshold; }
test_T26() { _assert_citation clean_chicago_ad chicago-author-date 0 ""; }
test_T27() { _assert_citation unused_mla mla 1 unused; }
test_T28() { _assert_citation numeric_gap ieee 1 numeric-gap; }
test_T29() { _assert_citation clean_vancouver vancouver 0 ""; }
test_T30() { _assert_citation clean_gb_2015 gb-t-7714-2015 0 ""; }
test_T31() { _assert_citation multi_author_etal harvard 1 format-etal-threshold; }

# --- T32: repair reports unwritable .agents clearly -------------------------
test_T32() {
    local tmp skill out rc
    tmp=$(_make_tmp_repo) || return 1
    skill=$(find "$tmp/.claude/skills" -maxdepth 1 -mindepth 1 -type d | head -1 | xargs basename)
    [[ -z "$skill" ]] && return 1

    rm -rf "$tmp/.agents/skills/$skill"
    mkdir -p "$tmp/.agents/skills/$skill"
    cp "$tmp/.claude/skills/$skill/SKILL.md" "$tmp/.agents/skills/$skill/SKILL.md" 2>/dev/null || true
    chmod 555 "$tmp/.agents" "$tmp/.agents/skills"

    out=$(cd "$tmp" && bash scripts/repair.sh 2>&1)
    rc=$?

    chmod 755 "$tmp/.agents" "$tmp/.agents/skills" 2>/dev/null || true
    rm -rf "$tmp"

    [[ "$rc" -eq 2 ]] || return 1
    echo "$out" | grep -q "cannot repair broken skill symlinks"
}

# --- T33-T44: public toolkit cleanup + writing-quality utilities ------------

test_T33() {
    python3 scripts/audit-public-content.py --base-dir . --json >/dev/null
}

test_T34() {
    [[ ! -e "$REPO_ROOT/docs/superpowers" ]]
}

test_T35() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter

The color of this programme will analyze behavior.
EOF
    out=$(python3 scripts/audit-british-english.py --base-dir "$tmp" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert {i['current'] for i in d['issues']} >= {'color','analyze','behavior'}"
}

test_T36() {
    local tmp
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter

The color of this programme will analyze behavior.
EOF
    python3 scripts/audit-british-english.py --base-dir "$tmp" --fix >/dev/null || { rm -rf "$tmp"; return 1; }
    grep -q "colour" "$tmp/chapters/ch01.md" || { rm -rf "$tmp"; return 1; }
    grep -q "analyse" "$tmp/chapters/ch01.md" || { rm -rf "$tmp"; return 1; }
    grep -q "behaviour" "$tmp/chapters/ch01.md" || { rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
}

test_T37() {
    local out rc
    out=$(python3 scripts/audit-citations.py \
        --base-dir tests/citation/fixtures/format_apa_in_harvard_project \
        --style harvard --fix-safe --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d.get('fixes'); assert any(f['replacement'] == '(Smith 2024)' for f in d['fixes'])"
}

test_T38() {
    local tmp
    tmp=$(mktemp -d) || return 1
    cp -R tests/citation/fixtures/format_apa_in_harvard_project/. "$tmp/"
    python3 scripts/audit-citations.py --base-dir "$tmp" --style harvard --fix-safe --apply --json >/dev/null || {
        rm -rf "$tmp"
        return 1
    }
    grep -q "(Smith 2024)" "$tmp/chapters/ch01.md"
    local ok=$?
    rm -rf "$tmp"
    return "$ok"
}

test_T39() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter

This is a short paragraph.

Furthermore, this paragraph starts with a transition but gives no clear topic sentence.

Furthermore, this paragraph repeats the same transition and remains isolated from the previous point.
EOF
    out=$(python3 scripts/audit-logic.py --base-dir "$tmp" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'short-paragraph' in kinds and 'repeated-transition' in kinds"
}

test_T40() {
    local tmp
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/refs"
    cat > "$tmp/refs/paper.bib" <<'EOF'
@article{smith2024,
  title = {A Generic Toolkit Study},
  author = {Smith, Jane},
  year = {2024},
  journal = {Journal of Tools},
  doi = {10.1000/example}
}
EOF
    python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$tmp/refs/paper.bib" --json >/dev/null
    local ok=$?
    rm -rf "$tmp"
    return "$ok"
}

test_T41() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/refs"
    cat > "$tmp/refs/bad.bib" <<'EOF'
@article{smith2024,
  title = {A Generic Toolkit Study},
  author = {Smith, Jane},
  year = {2024},
  journal = {Journal of Tools},
  arxiv_id = {bad-id}
}

@article{smith2024,
  title = {Duplicate Key},
  author = {Jones, Alex},
  year = {2024},
  journal = {Journal of Tools}
}
EOF
    out=$(python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$tmp/refs/bad.bib" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'duplicate-key' in kinds and 'arxiv-invalid' in kinds"
}

test_T42() {
    local skill_dir skill mode
    while IFS= read -r -d '' skill_dir; do
        skill="$(basename "$skill_dir")"
        [[ -f "$REPO_ROOT/.claude/skills/$skill/SKILL.md" ]] || return 1
        [[ -L "$REPO_ROOT/.agents/skills/$skill" ]] || return 1
        [[ "$(readlink "$REPO_ROOT/.agents/skills/$skill")" == "../../.claude/skills/$skill" ]] || return 1
        mode="$(git -C "$REPO_ROOT" ls-files -s ".agents/skills/$skill" | awk '{print $1}')"
        [[ "$mode" == "120000" ]] || return 1
    done < <(find "$REPO_ROOT/.claude/skills" -maxdepth 1 -mindepth 1 -type d -print0 | sort -z)
}

test_T43() {
    grep -q "/verify-refs" "$REPO_ROOT/README.md" || return 1
    grep -q "/read" "$REPO_ROOT/README.md" || return 1
    grep -q "/note" "$REPO_ROOT/README.md" || return 1
    grep -q "/map" "$REPO_ROOT/README.md" || return 1
    grep -q "/integrate" "$REPO_ROOT/README.md" || return 1
    grep -q "/review" "$REPO_ROOT/README.md" || return 1
    grep -q "/audit" "$REPO_ROOT/README.md" || return 1
    grep -q "/export" "$REPO_ROOT/README.md" || return 1
    grep -q "local agent skill" "$REPO_ROOT/README.md" || return 1
    grep -q "test-catalogue.mjs" "$REPO_ROOT/README.md" || return 1
    grep -q ".claude/skills/verify-refs/scripts/verify-refs.py --bib" "$REPO_ROOT/README.md" || return 1
    grep -q -- "--metadata-dir" "$REPO_ROOT/README.md" || return 1
    ! grep -q "room for explicit online checks" "$REPO_ROOT/README.md" || return 1
    ! grep -R -q "docs/superpowers" "$REPO_ROOT/README.md" "$REPO_ROOT/docs" "$REPO_ROOT/.claude/skills" || return 1
    # "8 academic writing skills" was the stale count once and was banned here;
    # eight is the count now, and T189 derives it from disk instead.
}

test_T44() {
    python3 scripts/audit-public-content.py --base-dir "$REPO_ROOT" >/dev/null
}

test_T45() {
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/refs" "$tmp/meta/crossref" "$tmp/meta/semantic-scholar"
    cat > "$tmp/refs/paper.bib" <<'EOF'
@article{smith2024,
  title = {A Generic Toolkit Study},
  author = {Smith, Jane and Jones, Alex},
  year = {2024},
  journal = {Journal of Tools},
  doi = {10.1000/example}
}
EOF
    cat > "$tmp/meta/crossref/10.1000_example.json" <<'EOF'
{"message":{"title":["A Generic Toolkit Study"],"author":[{"family":"Smith"},{"family":"Jones"}],"published-print":{"date-parts":[[2024]]},"container-title":["Journal of Tools"]}}
EOF
    cat > "$tmp/meta/semantic-scholar/10.1000_example.json" <<'EOF'
{"title":"A Generic Toolkit Study","authors":[{"name":"Jane Smith"},{"name":"Alex Jones"}],"year":2024,"venue":"Journal of Tools"}
EOF
    out=$(python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$tmp/refs/paper.bib" --online --metadata-dir "$tmp/meta" --json) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['metadata_checks']; assert d['verified'][0]['entry']=='smith2024'"
}

test_T46() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/refs" "$tmp/meta/crossref" "$tmp/meta/semantic-scholar"
    cat > "$tmp/refs/paper.bib" <<'EOF'
@article{smith2024,
  title = {A Generic Toolkit Study},
  author = {Smith, Jane},
  year = {2024},
  journal = {Journal of Tools},
  doi = {10.1000/example}
}
EOF
    cat > "$tmp/meta/crossref/10.1000_example.json" <<'EOF'
{"message":{"title":["A Completely Different Article"],"author":[{"family":"Smith"}],"published-print":{"date-parts":[[2024]]},"container-title":["Journal of Tools"]}}
EOF
    cat > "$tmp/meta/semantic-scholar/10.1000_example.json" <<'EOF'
{"title":"A Generic Toolkit Study","authors":[{"name":"Jane Smith"}],"year":2024,"venue":"Journal of Tools"}
EOF
    out=$(python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$tmp/refs/paper.bib" --online --metadata-dir "$tmp/meta" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind']=='metadata-title-low-similarity' for i in d['issues'])"
}

test_T47() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/refs" "$tmp/meta/crossref" "$tmp/meta/semantic-scholar"
    cat > "$tmp/refs/paper.bib" <<'EOF'
@article{smith2024,
  title = {A Generic Toolkit Study},
  author = {Smith, Jane},
  year = {2024},
  journal = {Journal of Tools},
  doi = {10.1000/example}
}
EOF
    cat > "$tmp/meta/crossref/10.1000_example.json" <<'EOF'
{"message":{"title":["A Generic Toolkit Study"],"author":[{"family":"Smith"}],"published-print":{"date-parts":[[2020]]},"container-title":["Journal of Tools"]}}
EOF
    cat > "$tmp/meta/semantic-scholar/10.1000_example.json" <<'EOF'
{"title":"A Generic Toolkit Study","authors":[{"name":"Jane Smith"}],"year":2024,"venue":"Journal of Tools"}
EOF
    out=$(python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$tmp/refs/paper.bib" --online --metadata-dir "$tmp/meta" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind']=='metadata-year-mismatch' for i in d['issues'])"
}

test_T48() {
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/refs" "$tmp/meta/arxiv" "$tmp/meta/semantic-scholar"
    cat > "$tmp/refs/paper.bib" <<'EOF'
@misc{smith2024,
  title = {A Generic Preprint Study},
  author = {Smith, Jane},
  year = {2024},
  eprint = {2401.12345}
}
EOF
    cat > "$tmp/meta/arxiv/2401.12345.xml" <<'EOF'
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <id>http://arxiv.org/abs/2401.12345v1</id>
    <title>A Generic Preprint Study</title>
    <published>2024-01-02T00:00:00Z</published>
    <author><name>Jane Smith</name></author>
  </entry>
</feed>
EOF
    cat > "$tmp/meta/semantic-scholar/2401.12345.json" <<'EOF'
{"title":"A Generic Preprint Study","authors":[{"name":"Jane Smith"}],"year":2024,"venue":"arXiv"}
EOF
    out=$(python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$tmp/refs/paper.bib" --online --metadata-dir "$tmp/meta" --json) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(v['source']=='arxiv' for v in d['verified'])"
}


test_T125() {
    # red-first: unbraced numeric fields must parse (regex parser regression)
    local tmp; tmp="$(mktemp -d)"
    cat > "$tmp/refs.bib" <<'BIB'
@article{plain2024,
  title = {Plain Year Entry},
  author = {Smith, Jane},
  year = 2024,
  journal = {Journal of Tools}
}
BIB
    out="$(python3 "$REPO_ROOT/.claude/skills/verify-refs/scripts/verify-refs.py" --bib "$tmp/refs.bib" --json)" || { rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
    ! echo "$out" | grep -q "missing-required-field" || return 1
}

test_T126() {
    # red-first: brace-protected values must not truncate at inner braces
    local tmp; tmp="$(mktemp -d)"
    cat > "$tmp/refs.bib" <<'BIB'
@article{nested2024,
  title = {The {AWT} Story: Nested {Braces} Survive},
  author = {Smith, Jane},
  year = {2024},
  journal = {Journal of Tools}
}
BIB
    out="$(python3 - "$tmp/refs.bib" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("vr", ".claude/skills/verify-refs/scripts/verify-refs.py")
vr = importlib.util.module_from_spec(spec); spec.loader.exec_module(vr)
entries = vr.parse_bibtex(open(sys.argv[1]).read())
print(entries[0]["fields"]["title"])
PY
)" || { rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
    [[ "$out" == "The {AWT} Story: Nested {Braces} Survive" ]] || return 1
}

test_T49() {
    python3 .claude/skills/verify-refs/scripts/verify-refs.py --help | grep -q -- "--online" || return 1
    python3 .claude/skills/verify-refs/scripts/verify-refs.py --help | grep -q -- "--metadata-dir"
}

test_T60() {
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/refs"
    cat > "$tmp/refs/papers.md" <<'EOF'
# References

```bibtex
@article{smith2024,
  title = {A Generic Toolkit Study},
  author = {Smith, Jane},
  year = {2024},
  journal = {Journal of Tools},
  doi = {10.1000/example}
}
```
EOF
    out=$(python3 .claude/skills/verify-refs/scripts/verify-refs.py "$tmp/refs/papers.md" --json) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['entries'] == 1 and not d['issues']"
}

test_T61() {
    local demo="$REPO_ROOT/examples/demo-project"
    local use_cases="$REPO_ROOT/docs/use-cases"

    [[ -f "$demo/README.md" ]] || return 1
    [[ -f "$demo/CLAUDE.md" ]] || return 1
    [[ -f "$demo/AGENTS.md" ]] || return 1
    [[ -f "$demo/GEMINI.md" ]] || return 1
    [[ -f "$demo/chapters/ch01.md" ]] || return 1
    [[ -f "$demo/literature/reading_notes/smith2024_NOTES.md" ]] || return 1
    [[ -f "$demo/literature/reading_notes/jones2023_NOTES.md" ]] || return 1
    [[ -f "$demo/references.bib" ]] || return 1

    [[ -f "$use_cases/README.md" ]] || return 1
    [[ -f "$use_cases/write-literature-review.md" ]] || return 1
    [[ -f "$use_cases/audit-thesis-citations.md" ]] || return 1
    [[ -f "$use_cases/verify-references-before-submission.md" ]] || return 1
    [[ -f "$use_cases/prepare-release-governance-packet.md" ]] || return 1

    grep -q "agent-native" "$REPO_ROOT/README.md" || return 1
    grep -q "local-first" "$REPO_ROOT/README.md" || return 1
    grep -q "10-minute demo" "$REPO_ROOT/README.md" || return 1
    grep -q "docs/use-cases" "$REPO_ROOT/README.md" || return 1
    grep -q "examples/demo-project" "$REPO_ROOT/README.md" || return 1
}

test_T62() {
    local demo="$REPO_ROOT/examples/demo-project"
    local out

    python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$demo/references.bib" --json >/dev/null || return 1
    python3 archive/skills/evidence-review/scripts/check_review_package.py "$demo" --strict >/dev/null || return 1
    out=$(python3 archive/skills/release-governance/scripts/check_release_packet.py "$demo" --json) || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0"
}

test_T63() {
    python3 - "$REPO_ROOT" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
files = [
    root / "README.md",
    root / "docs/use-cases/README.md",
    root / "docs/use-cases/write-literature-review.md",
    root / "docs/use-cases/audit-thesis-citations.md",
    root / "docs/use-cases/verify-references-before-submission.md",
    root / "docs/use-cases/prepare-release-governance-packet.md",
    root / "examples/demo-project/README.md",
]
pattern = re.compile(r"!?\[[^\]]+\]\(([^)]+)\)")
missing = []
for path in files:
    if not path.is_file():
        missing.append(str(path.relative_to(root)))
        continue
    text = path.read_text(encoding="utf-8")
    for match in pattern.finditer(text):
        target = match.group(1).strip()
        if target.startswith(("http://", "https://", "mailto:", "#")):
            continue
        target = target.split("#", 1)[0]
        if not target:
            continue
        candidate = (path.parent / target).resolve()
        try:
            candidate.relative_to(root.resolve())
        except ValueError:
            missing.append(f"{path.relative_to(root)} -> {target}")
            continue
        if not candidate.exists():
            missing.append(f"{path.relative_to(root)} -> {target}")
if missing:
    raise SystemExit("\n".join(missing))
PY
}

_write_valid_project_intent_layer() {
    local root="$1"
    mkdir -p "$root/thesis_control"
    cat > "$root/thesis_control/project_intent.csv" <<'EOF'
intent_id,intent_version,supersedes_intent_id,primary_domain,research_object,core_research_question,target_venue,must_include_concepts,excluded_reframes,amendment_reason,approval_evidence,human_approved,status
pi-project-001,1,,academic writing control,AI-assisted manuscript revision,How can authors keep manuscript revisions aligned with their approved research intent?,research methods readers,author intent;research question;scope boundary,do not replace the primary research object with a generic tooling survey,initial project intent,explicit fixture author approval,true,active
EOF
    cat > "$root/thesis_control/manuscript_contracts.csv" <<'EOF'
manuscript_id,intent_id,manuscript_version,supersedes_manuscript_id,title,abstract_focus,primary_domain,research_object,research_question,contribution_scope,structure_summary,change_summary,human_approved,status
mc-project-001,pi-project-001,1,,Author-controlled manuscript revision,Bounded revision control for AI-assisted academic writing,academic writing control,AI-assisted manuscript revision,How can authors keep manuscript revisions aligned with their approved research intent?,structural governance without claims of scholarly truth,intent then section contracts then audits,initial manuscript contract,true,active
EOF
    cat > "$root/thesis_control/global_thesis_audits.csv" <<'EOF'
global_audit_id,intent_id,manuscript_id,manuscript_version,title_alignment,abstract_alignment,primary_domain_alignment,research_object_alignment,research_question_alignment,contribution_alignment,structure_alignment,detected_reframe,reframe_summary,human_review_required,human_decision,status
ga-project-001,pi-project-001,mc-project-001,1,aligned,aligned,aligned,aligned,aligned,aligned,aligned,false,no project-level drift detected,false,accept,passed
EOF
}

_make_valid_thesis_control_packet() {
    local tmp="$1"
    mkdir -p "$tmp/thesis_control" "$tmp/chapters"
    cat > "$tmp/chapters/ch02.md" <<'EOF'
# Chapter 2

Local-first writing workflows can make source notes inspectable, but this section only claims that file-based records improve traceability within one project. It does not claim that such workflows improve scholarly quality by themselves.
EOF
    _write_valid_project_intent_layer "$tmp"
    cat > "$tmp/thesis_control/spine_cards.csv" <<'EOF'
unit_id,manuscript_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
ch02-s1,mc-project-001,chapters/ch02.md,Local workflow control,This unit argues that file-based records improve traceability within one writing project by keeping notes and claims inspectable.,single-project workflow traceability only,file-based records improve traceability;the workflow does not prove scholarly quality,do not claim quality improvement;preserve single-project boundary
EOF
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,global_audit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-001,ch02-s1,ga-project-001,ri-ch02-traceability,1,clarify topic sentence in first paragraph,make the traceability claim clearer without changing its scope,do not add quality improvement claims;do not remove single-project boundary,check following paragraph for repeated boundary language,spine sentence preserved;no new unsupported claim,true,applied
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,accept,false,passed
EOF
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
EOF
}

_make_valid_argument_packet() {
    local tmp="$1"
    mkdir -p "$tmp/evidence"
    cat > "$tmp/evidence/intent_register.csv" <<'EOF'
intent_id,paper_title,central_problem,target_venue,target_readers,field_positioning,core_gap,current_dominant_narrative,narrative_to_correct,why_now,main_contribution_ids,boundary_statement,success_criterion,reviewer_risk_level,notes
I1,Example paper,Current reviews lack traceable argument checks,Example venue,reviewers and authors,writing tools,Gap-contribution and claim-evidence links are implicit,Manuscripts can be judged by citation count alone,Argument systems need explicit links,Review workflows increasingly use agents,C1,This is a governance aid not a scientific validity guarantee,All main claims are source anchored,medium,fixture
EOF
    cat > "$tmp/evidence/contribution_chain.csv" <<'EOF'
contribution_id,intent_id,gap_id,gap_statement,gap_type,why_gap_matters,insight,contribution_statement,contribution_type,method_or_artifact_id,primary_claim_ids,required_evidence_type,current_evidence_ids,evidence_coverage,limitation,boundary_language,reviewer_defense_note
C1,I1,G1,Manuscript claims often lack explicit hierarchy,governance_gap,Flat claims hide weak evidence,Argument structure can be checked separately from scientific validity,We provide an argument-governance schema,governance_framework,AG1,CL1,governance schema evidence,E1,adequate,Does not prove manuscript quality,Validates structure only,Checker reports structural issues
EOF
    cat > "$tmp/evidence/claim_hierarchy.csv" <<'EOF'
claim_id,parent_claim_id,root_intent_id,contribution_id,section_id,claim_level,claim_role,claim_text,depends_on_claim_ids,evidence_requirement,evidence_ids,citation_keys,evidence_status,evidence_strength,support_balance,system_role,overclaim_risk,boundary_language,revision_action
CL0,,I1,,intro,paper_thesis,interpretive_claim,Argument systems need explicit governance,,packet evidence,E1,,verified_full_text_supported,adequate,adequately_supported,states_implication,low,Within the packet scope,none
CL1,CL0,I1,C1,intro,contribution_claim,artifact_claim,The schema links gaps contributions claims and evidence,,schema evidence,E1,,governance_support_only,adequate,adequately_supported,answers_gap,low,Structure only,none
CL2,CL1,I1,C1,methods,paragraph_claim,method_claim,The checker validates required links,,script evidence,E1,,governance_support_only,adequate,adequately_supported,justifies_method,low,It does not judge science,none
EOF
    cat > "$tmp/evidence/argument_system_map.csv" <<'EOF'
node_id,parent_node_id,node_type,node_label,linked_gap_id,linked_contribution_id,linked_claim_id,linked_evidence_ids,section_id,status,risk_level,notes
N1,,intent,Argument governance,,,,,intro,active,medium,root
N2,N1,gap,Implicit argument links,G1,,,,intro,active,medium,gap
N3,N2,contribution,Schema,,C1,CL1,E1,methods,active,low,contribution
EOF
    cat > "$tmp/evidence/reviewer_attack_matrix.csv" <<'EOF'
attack_id,target_type,target_id,reviewer_question,attack_category,severity,likely_reviewer_profile,current_defense,evidence_needed,current_evidence_ids,defense_strength,revision_needed,response_strategy,owner,status
A1,contribution,C1,Is this governance rather than validity?,scope_boundary,medium,methods reviewer,Boundary language states structure only,script and schema,E1,adequate,no,Keep limitation explicit,author,open
EOF
}

test_T64() {
    local tmp out
    tmp=$(mktemp -d) || return 1
    _make_valid_thesis_control_packet "$tmp"
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0 and d['summary']['edit_contracts'] == 1"
}

test_T65() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_valid_thesis_control_packet "$tmp"
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,The edit now claims the workflow improves final thesis quality,The boundary moved from one project to all thesis writing,workflow improves final thesis quality,related caution paragraph still says quality is not proven,accept,false,passed
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'missing-human-review','unsafe-accept','unsupported-claim-passed','missed-adjacent-passed'} <= kinds"
}

test_T66() {
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that author control requires visible edit boundaries before rewriting begins.
The claim is local to this project and does not assert that every thesis workflow needs the same structure.
EOF

    out=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --start-line 3 \
        --end-line 4 \
        --unit-id ch01-control \
        --copy-source \
        --json) || {
        rm -rf "$tmp"
        return 1
    }
    python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json > "$tmp/check.json" || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$out" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
payload = json.loads(sys.argv[2])
check = json.loads((root / "check.json").read_text(encoding="utf-8"))
assert payload["unit_id"] == "ch01-control"
assert check["issue_count"] == 0
assert check["summary"]["drift_audits"] == 0
assert (root / "source_excerpts/ch01-control.md").is_file()
assert Path(payload["review_packet"]).is_file()
contracts = list(csv.DictReader((root / "thesis_control/edit_contracts.csv").open(encoding="utf-8")))
assert contracts[0]["human_approved"] == "false"
assert contracts[0]["status"] == "draft"
assert "AUTHOR_REVIEW_REQUIRED" in contracts[0]["allowed_changes"]
PY
    rm -rf "$tmp"
}

test_T67() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that applied thesis edits require drift audits before acceptance.
EOF
    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --unit-id ch01-applied \
        --copy-source \
        --json >/dev/null || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp/thesis_control/edit_contracts.csv" <<'PY'
import csv
import sys
from pathlib import Path

path = Path(sys.argv[1])
rows = list(csv.DictReader(path.open(encoding="utf-8")))
rows[0]["human_approved"] = "true"
rows[0]["status"] = "applied"
with path.open("w", encoding="utf-8", newline="") as handle:
    writer = csv.DictWriter(handle, fieldnames=rows[0].keys())
    writer.writeheader()
    writer.writerows(rows)
PY
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'missing-drift-audit' in kinds"
}

test_T68() {
    local tmp rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that scaffolded control packets must refer to real prose.
EOF
    : > "$tmp/chapters/empty.md"

    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --start-line 99 \
        --end-line 99 \
        --unit-id beyond-start >/dev/null 2>&1
    rc=$?
    [[ "$rc" -ne 0 ]] || {
        rm -rf "$tmp"
        return 1
    }

    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --start-line 1 \
        --end-line 99 \
        --unit-id beyond-end >/dev/null 2>&1
    rc=$?
    [[ "$rc" -ne 0 ]] || {
        rm -rf "$tmp"
        return 1
    }

    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/empty.md \
        --unit-id empty-source >/dev/null 2>&1
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -ne 0 ]]
}

test_T69() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that control-packet identifiers must be safe stable ids.
EOF

    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --unit-id ../escape \
        --copy-source >/dev/null 2>&1
    rc=$?
    [[ "$rc" -ne 0 ]] || {
        rm -rf "$tmp"
        return 1
    }

    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --unit-id safe-unit \
        --contract-id 'bad/id' >/dev/null 2>&1
    rc=$?
    [[ "$rc" -ne 0 ]] || {
        rm -rf "$tmp"
        return 1
    }

    mkdir -p "$tmp/manual/thesis_control"
    cat > "$tmp/manual/thesis_control/spine_cards.csv" <<'EOF'
unit_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
../escape,chapters/ch01.md,Unsafe id,This unit has an unsafe id.,single unit only,unsafe id should fail,do not accept path-like ids
EOF
    cat > "$tmp/manual/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
bad/id,../escape,bad/issue,1,local change,clarify prose,do not broaden,check neighbours,spine preserved,false,draft
EOF
    cat > "$tmp/manual/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
bad/audit,bad/id,none,none,none,none,accept,false,passed
EOF
    cat > "$tmp/manual/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp/manual" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'invalid-unit-id','invalid-contract-id','invalid-audit-id'} <= kinds"
}

test_T70() {
    local tmp out rc abs_source
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/project/chapters" "$tmp/outside" "$tmp/manual/thesis_control"
    cat > "$tmp/project/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that source paths in control packets must be inspectable.
EOF
    abs_source="$tmp/project/chapters/ch01.md"

    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp/project" \
        --source "$abs_source" \
        --output-dir "$tmp/outside" \
        --unit-id outside-source >/dev/null 2>&1
    rc=$?
    [[ "$rc" -ne 0 ]] || {
        rm -rf "$tmp"
        return 1
    }

    cat > "$tmp/manual/thesis_control/spine_cards.csv" <<EOF
unit_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
missing,chapters/missing.md,Missing path,This unit points at a missing path.,one unit only,path must exist,do not accept missing paths
absolute,$abs_source,Absolute path,This unit points at an absolute path.,one unit only,path must be relative,do not accept absolute paths
traversal,../outside.md,Traversal path,This unit points outside the packet root.,one unit only,path must stay inside root,do not accept traversal paths
EOF
    cat > "$tmp/manual/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-missing,missing,ri-missing,1,local change,clarify prose,do not broaden,check neighbours,spine preserved,false,draft
ec-absolute,absolute,ri-absolute,1,local change,clarify prose,do not broaden,check neighbours,spine preserved,false,draft
ec-traversal,traversal,ri-traversal,1,local change,clarify prose,do not broaden,check neighbours,spine preserved,false,draft
EOF
    cat > "$tmp/manual/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
EOF
    cat > "$tmp/manual/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp/manual" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert sum(1 for i in d['issues'] if i['kind'] == 'invalid-source-path') == 3"
}

test_T71() {
    local tmp repo_root
    tmp=$(mktemp -d) || return 1
    repo_root="$PWD"
    mkdir -p "$tmp/project/chapters"
    cat > "$tmp/project/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that relative output directories should produce valid packets.
EOF
    (
        cd "$tmp" || exit 1
        python3 "$repo_root/archive/skills/thesis-control/scripts/scaffold_thesis_control.py" project \
            --source chapters/ch01.md \
            --output-dir out \
            --unit-id relative-out \
            --copy-source \
            --json >/dev/null &&
        python3 "$repo_root/archive/skills/thesis-control/scripts/check_thesis_control.py" out --strict --json > check.json
    ) || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp/check.json" <<'PY'
import json
import sys
from pathlib import Path

payload = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
assert payload["issue_count"] == 0
assert payload["summary"]["spine_cards"] == 1
PY
    rm -rf "$tmp"
}

test_T72() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/thesis_control" "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that every edit contract must remain bound to a spine card.
EOF
    cat > "$tmp/thesis_control/spine_cards.csv" <<'EOF'
unit_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
ch01,chapters/ch01.md,Contract binding,This unit argues that contracts need spine bindings.,one unit only,contracts must bind to spine cards,do not allow orphan contracts
EOF
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-missing,,ri-missing,1,local change,clarify prose,do not broaden,check neighbours,spine preserved,false,draft
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
EOF
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'missing-unit-id' in kinds"
}

test_T73() {
    local bench="$REPO_ROOT/examples/lost-in-conversation-bench"
    local case

    [[ -f "$bench/README.md" ]] || return 1
    [[ -f "$bench/cases/index.md" ]] || return 1
    [[ -f "$bench/chapters/desensitized_section.md" ]] || return 1
    [[ -f "$bench/requirements/multi_turn_requirements.md" ]] || return 1
    [[ -f "$bench/requirements/consolidated_prompt.md" ]] || return 1
    [[ -f "$bench/baselines/baseline_a_edited_section.md" ]] || return 1
    [[ -f "$bench/baselines/baseline_a_review.md" ]] || return 1
    [[ -f "$bench/baselines/baseline_b_edited_section.md" ]] || return 1
    [[ -f "$bench/baselines/baseline_b_review.md" ]] || return 1
    [[ -f "$bench/comparison_report.md" ]] || return 1
    [[ -f "$bench/treatment/source_excerpts/lost-conversation-section.md" ]] || return 1
    [[ -f "$bench/treatment/edited_section.md" ]] || return 1
    [[ -f "$bench/treatment/review_report.md" ]] || return 1

    python3 scripts/check_lost_in_conversation_bench.py "$bench" >/dev/null || return 1
    for case in \
        "$bench" \
        "$bench/cases/method-limitation-boundary" \
        "$bench/cases/evidence-boundary-literature"
    do
        python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$case/treatment" --strict >/dev/null || return 1
    done
}

test_T74() {
    python3 - "$REPO_ROOT/archive/skills/thesis-control/SKILL.md" <<'PY'
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8")
start = text.index("## Revision Escalation Rule")
end = text.index("\n## Output Patterns", start)
section = text[start:end]
required_clauses = (
    "same revision issue",
    "revision_issue_id",
    "three unsuccessful attempts",
    "operational escalation threshold",
    "Only count an attempt when its drift decision is `revise` or `rollback` and its audit status is `failed`.",
    "Only applied contracts count as unsuccessful attempts.",
    "Clarifying discussion, pending human reviews, and unexecuted proposals do not count.",
    "Do not apply a fourth prose patch",
    "Only an escalation whose trigger set exactly matches one completed group of three unsuccessful contracts may close that group.",
    "One escalation cannot close more than one group.",
    "An earlier escalation with fewer than three trigger contracts does not close or pre-authorise a later completed group.",
    "Escalate earlier",
    "section spine cannot be stated consistently",
    "requested claim lacks supporting evidence",
    "claim, caveat, or scope boundary outside the contract",
    "latest author-approved version cannot be identified",
    "conflicting requirements indicate version contamination",
    "spine card, evidence boundaries, current contract, and latest author-approved version",
    "underspecified or conflicting intent",
    "local execution failure",
    "structural mismatch",
    "evidence gap",
    "version contamination",
    "latest author-approved version",
    "local patch",
    "section-level restructure",
    "full reframing",
    "Create a separate branch or manuscript version only when the approved scope requires structural work.",
    "revision_escalations.csv",
)
missing = [phrase for phrase in required_clauses if phrase not in section]
if missing:
    raise SystemExit("missing revision-escalation guidance: " + ", ".join(missing))
PY
}

_make_revision_escalation_packet() {
    local tmp="$1"
    local escalation_mode="${2:-none}"
    mkdir -p "$tmp/thesis_control" "$tmp/chapters"
    cat > "$tmp/chapters/ch03.md" <<'EOF'
# Chapter 3

This section argues that repeated revisions need a durable stop-and-diagnose gate.
EOF
    _write_valid_project_intent_layer "$tmp"
    cat > "$tmp/thesis_control/spine_cards.csv" <<'EOF'
unit_id,manuscript_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
ch03,mc-project-001,chapters/ch03.md,Revision control,This unit argues that repeated revisions need a durable escalation gate.,one section only,revision attempts require a stop gate,do not broaden beyond revision control
EOF
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,global_audit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-001,ch03,ga-project-001,ri-ch03-clarity,1,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-002,ch03,ga-project-001,ri-ch03-clarity,2,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-003,ch03,ga-project-001,ri-ch03-clarity,3,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-004,ch03,ga-project-001,ri-ch03-clarity,4,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,revise,true,failed
da-002,ec-002,none,none,none,none,rollback,true,failed
da-003,ec-003,none,none,none,none,revise,true,failed
da-004,ec-004,none,none,none,none,accept,false,passed
EOF
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
EOF
    if [[ "$escalation_mode" == "approved" ]]; then
        cat >> "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
re-001,ri-ch03-clarity,cycle_gate,ec-001;ec-002;ec-003,3,local_execution_failure,local_patch,preserve the section spine and improve clarity,previous edits did not meet the clarity acceptance check,chapters/ch03.md before ec-001,apply one consolidated contract,true,approved
EOF
    fi
}

test_T75() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp"
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'missing-revision-escalation','revision-escalation-required'} <= kinds"
}

test_T76() {
    local tmp out
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp" approved
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0 and d['summary']['revision_escalations'] == 1"
}

test_T77() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp" approved
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-001,ch03,ri-ch03-clarity,1,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-002,ch03,ri-ch03-clarity,1,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-003,ch03,ri-ch03-clarity,4,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-004,ch03,ri-ch03-clarity,5,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
EOF
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-001,ri-ch03-clarity,cycle_gate,ec-001;ec-002;ec-unknown,3,local_execution_failure,local_patch,preserve the section spine and improve clarity,previous edits did not meet the clarity acceptance check,chapters/ch03.md before ec-001,apply one consolidated contract,true,approved
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'duplicate-revision-attempt','nonsequential-revision-attempt','unknown-trigger-contract'} <= kinds"
}

test_T78() {
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that scaffolded attempts need stable revision identities.
EOF
    out=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --unit-id ch01-control \
        --revision-issue-id ri-ch01-clarity \
        --attempt-no 1 \
        --copy-source \
        --json) || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$out" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
payload = json.loads(sys.argv[2])
contracts = list(csv.DictReader((root / "thesis_control/edit_contracts.csv").open(encoding="utf-8")))
assert contracts[0]["revision_issue_id"] == "ri-ch01-clarity"
assert contracts[0]["attempt_no"] == "1"
assert Path(payload["revision_escalations"]).is_file()
with (root / "thesis_control/revision_escalations.csv").open(encoding="utf-8") as handle:
    reader = csv.DictReader(handle)
    assert "trigger_contracts" in (reader.fieldnames or [])
    assert list(reader) == []
PY
    rm -rf "$tmp"
}

test_T79() {
    local tmp out second
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters" "$tmp/thesis_control"
    printf '# Chapter 1\n\nLegacy applied contract.\n' > "$tmp/chapters/ch01.md"
    printf '# Chapter 2\n\nLegacy draft contract.\n' > "$tmp/chapters/ch02.md"
    cat > "$tmp/thesis_control/spine_cards.csv" <<'EOF'
unit_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
ch01,chapters/ch01.md,Chapter 1,Keep the first argument stable,one chapter,one claim,do not broaden
ch02,chapters/ch02.md,Chapter 2,Keep the second argument stable,one chapter,one claim,do not broaden
EOF
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-legacy-001,ch01,clarify prose,improve clarity,do not broaden,check neighbours,spine preserved,true,applied
ec-legacy-002,ch02,clarify prose,improve clarity,do not broaden,check neighbours,spine preserved,false,draft
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-legacy-001,ec-legacy-001,none,none,none,none,accept,false,passed
EOF
    out=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    second=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$out" "$second" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
payload = json.loads(sys.argv[2])
second = json.loads(sys.argv[3])
rows = list(csv.DictReader((root / "thesis_control/edit_contracts.csv").open(encoding="utf-8")))
assert payload["contracts_upgraded"] == 2
assert second["contracts_upgraded"] == 0
assert second["escalation_file"] == "unchanged"
assert [row["attempt_no"] for row in rows] == ["1", "1"]
assert rows[0]["revision_issue_id"] != rows[1]["revision_issue_id"]
assert (root / "thesis_control/revision_escalations.csv").is_file()
PY
    rm -rf "$tmp"
}

test_T80() {
    local fixture blocked approved rc
    fixture="$REPO_ROOT/examples/thesis-control-revision-escalation"
    blocked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$fixture/blocked" --strict --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 ]] || return 1
    echo "$blocked" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'missing-revision-escalation','revision-escalation-required'} <= kinds" || return 1

    approved=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$fixture/approved" --strict --json) || return 1
    echo "$approved" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0 and d['summary']['revision_escalations'] == 1"
}

test_T81() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp" approved
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-001,ch03,ri-ch03-clarity,1,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-002,ch03,ri-ch03-clarity,2,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-003,ch03,ri-ch03-clarity,3,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-004,ch03,ri-ch03-clarity,4,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-005,ch03,ri-ch03-clarity,5,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-006,ch03,ri-ch03-clarity,6,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-007,ch03,ri-ch03-clarity,7,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,revise,true,failed
da-002,ec-002,none,none,none,none,rollback,true,failed
da-003,ec-003,none,none,none,none,revise,true,failed
da-004,ec-004,none,none,none,none,revise,true,failed
da-005,ec-005,none,none,none,none,rollback,true,failed
da-006,ec-006,none,none,none,none,revise,true,failed
da-007,ec-007,none,none,none,none,accept,false,passed
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); messages=' '.join(i['message'] for i in d['issues']); assert 'ec-004, ec-005, ec-006' in messages and any(i['kind'] == 'revision-escalation-required' for i in d['issues'])"
}

test_T82() {
    local tmp legacy strict rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters" "$tmp/thesis_control"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter 1

This legacy packet predates revision tracking but remains structurally inspectable.
EOF
    cat > "$tmp/thesis_control/spine_cards.csv" <<'EOF'
unit_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
ch01,chapters/ch01.md,Legacy packet,This unit records a legacy control packet.,one unit only,legacy packets remain readable,do not infer revision families
EOF
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-legacy,ch01,clarify prose,improve clarity,do not broaden,check neighbours,spine preserved,true,applied
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-legacy,ec-legacy,none,none,none,none,accept,false,passed
EOF

    legacy=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    echo "$legacy" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0 and d['summary']['revision_tracking'] is False" || {
        rm -rf "$tmp"
        return 1
    }

    strict=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$strict" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'missing-column','missing-file'} <= kinds"
}

test_T83() {
    local tmp pending resolved rc
    tmp=$(mktemp -d) || return 1
    _make_valid_thesis_control_packet "$tmp"
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,accept,false,needs_review
EOF

    pending=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 ]] || {
        rm -rf "$tmp"
        return 1
    }
    echo "$pending" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind'] == 'pending-human-review' for i in d['issues'])" || {
        rm -rf "$tmp"
        return 1
    }

    sed -i.bak 's/,needs_review$/,passed/' "$tmp/thesis_control/drift_audits.csv"
    resolved=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$resolved" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0"
}

test_T84() {
    local tmp pending failed rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp"
    sed -i.bak '/^da-003,/ s/,failed$/,needs_review/' "$tmp/thesis_control/drift_audits.csv"

    pending=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 ]] || {
        rm -rf "$tmp"
        return 1
    }
    echo "$pending" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'pending-human-review' in kinds and 'missing-revision-escalation' not in kinds and 'revision-escalation-required' not in kinds" || {
        rm -rf "$tmp"
        return 1
    }

    sed -i.bak '/^da-003,/ s/,needs_review$/,failed/' "$tmp/thesis_control/drift_audits.csv"
    failed=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$failed" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'missing-revision-escalation','revision-escalation-required'} <= kinds"
}

test_T85() {
    local tmp mismatch rc
    tmp=$(mktemp -d) || return 1
    _make_valid_thesis_control_packet "$tmp"

    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,revise,false,passed
EOF
    mismatch=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 ]] || {
        rm -rf "$tmp"
        return 1
    }
    echo "$mismatch" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind'] == 'invalid-audit-outcome' for i in d['issues'])" || {
        rm -rf "$tmp"
        return 1
    }

    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,accept,false,failed
EOF
    mismatch=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$mismatch" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind'] == 'invalid-audit-outcome' for i in d['issues'])"
}

test_T86() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp"
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-001,ch03,ri-ch03-clarity,1,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-002,ch03,ri-ch03-clarity,2,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-003,ch03,ri-ch03-clarity,3,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-004,ch03,ri-ch03-clarity,4,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-005,ch03,ri-ch03-clarity,5,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-006,ch03,ri-ch03-clarity,6,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
ec-007,ch03,ri-ch03-clarity,7,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,revise,true,failed
da-002,ec-002,none,none,none,none,rollback,true,failed
da-003,ec-003,none,none,none,none,revise,true,failed
da-004,ec-004,none,none,none,none,revise,true,failed
da-005,ec-005,none,none,none,none,rollback,true,failed
da-006,ec-006,none,none,none,none,revise,true,failed
da-007,ec-007,none,none,none,none,accept,false,passed
EOF
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-all-six,ri-ch03-clarity,cycle_gate,ec-001;ec-002;ec-003;ec-004;ec-005;ec-006,6,local_execution_failure,local_patch,preserve the section spine and improve clarity,previous edits did not meet the clarity acceptance check,chapters/ch03.md before ec-001,apply one consolidated contract,true,approved
EOF

    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); messages=' '.join(i['message'] for i in d['issues']); kinds={i['kind'] for i in d['issues']}; assert 'ec-004, ec-005, ec-006' in messages and 'revision-escalation-required' in kinds"
}

test_T87() {
    local tmp out
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp"
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,global_audit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-001,ch03,ga-project-001,ri-ch03-clarity,1,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,false,draft
ec-002,ch03,ga-project-001,ri-ch03-clarity,2,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,approved
ec-003,ch03,ga-project-001,ri-ch03-clarity,3,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,false,rejected
ec-004,ch03,ga-project-001,ri-ch03-clarity,4,clarify the claim,improve clarity,do not broaden,check next paragraph,spine preserved,true,applied
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,revise,false,failed
da-002,ec-002,none,none,none,none,rollback,false,failed
da-003,ec-003,none,none,none,none,revise,false,failed
da-004,ec-004,none,none,none,none,accept,false,passed
EOF

    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0"
}

test_T88() {
    local tmp invalid first second duplicate checked rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/chapters/ch01.md" <<'EOF'
# Chapter 1

This section argues that scaffolded revision attempts must remain sequential.
EOF

    invalid=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --unit-id ch01-control \
        --contract-id ec-ch01-002 \
        --revision-issue-id ri-ch01-clarity \
        --attempt-no 2 \
        --copy-source \
        --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 && ! -e "$tmp/thesis_control" && ! -e "$tmp/source_excerpts" ]] || {
        rm -rf "$tmp"
        return 1
    }
    [[ "$invalid" == *"unique and sequential from 1"* ]] || {
        rm -rf "$tmp"
        return 1
    }

    first=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --unit-id ch01-control \
        --contract-id ec-ch01-001 \
        --revision-issue-id ri-ch01-clarity \
        --attempt-no 1 \
        --copy-source \
        --json) || {
        rm -rf "$tmp"
        return 1
    }
    second=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --unit-id ch01-control \
        --contract-id ec-ch01-002 \
        --revision-issue-id ri-ch01-clarity \
        --attempt-no 2 \
        --copy-source \
        --force \
        --json) || {
        rm -rf "$tmp"
        return 1
    }

    duplicate=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch01.md \
        --unit-id ch01-control \
        --contract-id ec-ch01-003 \
        --revision-issue-id ri-ch01-clarity \
        --attempt-no 2 \
        --copy-source \
        --force \
        --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 && "$duplicate" == *"unique and sequential from 1"* ]] || {
        rm -rf "$tmp"
        return 1
    }

    checked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$first" "$second" "$checked" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
first = json.loads(sys.argv[2])
second = json.loads(sys.argv[3])
checked = json.loads(sys.argv[4])
rows = list(csv.DictReader((root / "thesis_control/edit_contracts.csv").open(encoding="utf-8")))
assert first["attempt_no"] == 1
assert second["attempt_no"] == 2
assert [row["attempt_no"] for row in rows] == ["1", "2"]
assert checked["issue_count"] == 0
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T89() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp" approved
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-001,ri-ch03-clarity,cycle_gate,ec-001;ec-002;ec-003;ec-003,3,local_execution_failure,local_patch,preserve the section spine and improve clarity,previous edits did not meet the clarity acceptance check,chapters/ch03.md before ec-001,apply one consolidated contract,true,approved
EOF

    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind'] == 'duplicate-trigger-contract' for i in d['issues'])"
}

test_T90() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp" approved
    cat >> "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
re-002,ri-ch03-clarity,cycle_gate,ec-003;ec-001;ec-002,3,local_execution_failure,local_patch,preserve the section spine and improve clarity,previous edits did not meet the clarity acceptance check,chapters/ch03.md before ec-001,apply one consolidated contract,true,approved
EOF

    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind'] == 'duplicate-escalation-trigger-set' for i in d['issues'])"
}

test_T91() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_valid_thesis_control_packet "$tmp"

    python3 - "$tmp" <<'PY'
import csv
import sys
from pathlib import Path

control = Path(sys.argv[1]) / "thesis_control"
cases = (
    ("spine_cards.csv", "unit_id", None, None),
    ("edit_contracts.csv", "human_approved", "false", "true"),
    ("drift_audits.csv", "status", None, None),
    ("revision_escalations.csv", "human_approved", None, None),
)
for filename, duplicate, first_value, second_value in cases:
    path = control / filename
    with path.open(newline="", encoding="utf-8") as handle:
        rows = list(csv.reader(handle))
    header = rows[0]
    source_index = header.index(duplicate)
    header.append(duplicate)
    for row in rows[1:]:
        if first_value is not None:
            row[source_index] = first_value
        row.append(second_value if second_value is not None else row[source_index])
    with path.open("w", newline="", encoding="utf-8") as handle:
        csv.writer(handle).writerows(rows)
PY

    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); duplicates=[i for i in d['issues'] if i['kind']=='duplicate-column']; assert len(duplicates)==4"
}

test_T92() {
    local tmp rc
    tmp=$(mktemp -d) || return 1
    _make_valid_thesis_control_packet "$tmp/base"

    python3 - "$tmp" "$REPO_ROOT/archive/skills/thesis-control/scripts/check_thesis_control.py" <<'PY'
import csv
import json
import shutil
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
checker = Path(sys.argv[2])
base = root / "base"

cases = {}

extra = root / "extra-cell"
shutil.copytree(base, extra)
path = extra / "thesis_control/spine_cards.csv"
lines = path.read_text(encoding="utf-8").splitlines()
lines[1] += ",EXTRA"
path.write_text("\n".join(lines) + "\n", encoding="utf-8")
cases[extra] = "row-width-mismatch"

missing = root / "missing-cell"
shutil.copytree(base, missing)
path = missing / "thesis_control/edit_contracts.csv"
with path.open(newline="", encoding="utf-8") as handle:
    rows = list(csv.reader(handle))
rows[1] = rows[1][:-1]
with path.open("w", newline="", encoding="utf-8") as handle:
    csv.writer(handle).writerows(rows)
cases[missing] = "row-width-mismatch"

truncated = root / "truncated-row"
shutil.copytree(base, truncated)
path = truncated / "thesis_control/drift_audits.csv"
header = path.read_text(encoding="utf-8").splitlines()[0]
path.write_text(header + "\nda-001,ec-001\n", encoding="utf-8")
cases[truncated] = "row-width-mismatch"

invalid_quote = root / "invalid-quote"
shutil.copytree(base, invalid_quote)
path = invalid_quote / "thesis_control/revision_escalations.csv"
header = path.read_text(encoding="utf-8").splitlines()[0]
path.write_text(header + '\n"unterminated,ri-ch02-traceability\n', encoding="utf-8")
cases[invalid_quote] = "csv-parse-error"

for case, expected_kind in cases.items():
    result = subprocess.run(
        [sys.executable, str(checker), str(case), "--strict", "--json"],
        text=True,
        capture_output=True,
        check=False,
    )
    assert result.returncode == 1, (case.name, result.returncode, result.stdout, result.stderr)
    assert "Traceback" not in result.stderr, (case.name, result.stderr)
    payload = json.loads(result.stdout)
    kinds = {issue["kind"] for issue in payload["issues"]}
    assert expected_kind in kinds, (case.name, expected_kind, kinds)
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T93() {
    local tmp legacy strict rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp" approved
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,trigger_contracts,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-001,ri-ch03-clarity,ec-001;ec-002;ec-003,local_execution_failure,local_patch,preserve the section spine and improve clarity,previous edits did not meet the clarity acceptance check,chapters/ch03.md before ec-001,apply one consolidated contract,true,approved
EOF

    legacy=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    echo "$legacy" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count']==0" || {
        rm -rf "$tmp"
        return 1
    }

    strict=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$strict" | python3 -c "import json,sys; d=json.load(sys.stdin); missing={i['message'] for i in d['issues'] if i['kind']=='missing-column'}; assert any('escalation_kind' in m for m in missing) and any('approved_after_attempt' in m for m in missing)"
}

test_T94() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp"
    sed -i.bak '/^ec-004,/ s/,true,applied$/,false,draft/' "$tmp/thesis_control/edit_contracts.csv"
    sed -i.bak '/^da-003,/ s/,revise,true,failed$/,accept,false,passed/' "$tmp/thesis_control/drift_audits.csv"
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-001,ri-ch03-clarity,cycle_gate,ec-001;ec-002;ec-003,3,local_execution_failure,local_patch,preserve the section spine and improve clarity,third attempt has not failed,chapters/ch03.md before ec-001,apply one consolidated contract,true,approved
EOF

    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind']=='premature-cycle-gate-approval' for i in d['issues'])"
}

test_T95() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp"
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-early,ri-ch03-clarity,early_diagnostic,ec-001;ec-002;ec-003,,local_execution_failure,local_patch,preserve the section spine and improve clarity,diagnosis began before the completed group,chapters/ch03.md before ec-001,inspect the issue before another edit,true,approved
EOF

    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'invalid-early-diagnostic-trigger-count','revision-escalation-required'} <= kinds"
}

test_T96() {
    local tmp rc
    tmp=$(mktemp -d) || return 1
    _make_revision_escalation_packet "$tmp/base"

    python3 - "$tmp" "$REPO_ROOT/archive/skills/thesis-control/scripts/check_thesis_control.py" <<'PY'
import json
import shutil
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
checker = Path(sys.argv[2])
base = root / "base"
header = "escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status\n"
tail = ",local_execution_failure,local_patch,preserve the section spine,previous edits failed,chapters/ch03.md before ec-001,apply one bounded contract,true,approved\n"

cases = {
    "wrong-boundary": (
        "re-001,ri-ch03-clarity,cycle_gate,ec-001;ec-002;ec-003,2" + tail,
        "invalid-approved-after-attempt",
    ),
    "oversized": (
        "re-001,ri-ch03-clarity,cycle_gate,ec-001;ec-002;ec-003;ec-004,4" + tail,
        "invalid-cycle-gate-trigger-count",
    ),
}

for name, (row, expected_kind) in cases.items():
    case = root / name
    shutil.copytree(base, case)
    (case / "thesis_control/revision_escalations.csv").write_text(header + row, encoding="utf-8")
    result = subprocess.run(
        [sys.executable, str(checker), str(case), "--strict", "--json"],
        text=True,
        capture_output=True,
        check=False,
    )
    assert result.returncode == 1, (name, result.stdout, result.stderr)
    payload = json.loads(result.stdout)
    kinds = {issue["kind"] for issue in payload["issues"]}
    assert expected_kind in kinds, (name, expected_kind, kinds)
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

_tree_digest() {
    python3 - "$1" <<'PY'
import hashlib
import os
import stat
import sys
from pathlib import Path

root = Path(sys.argv[1])
digest = hashlib.sha256()
if root.exists():
    for path in sorted(root.rglob("*"), key=lambda item: item.relative_to(root).as_posix()):
        relative = path.relative_to(root).as_posix()
        mode = path.lstat().st_mode
        digest.update(relative.encode("utf-8") + b"\0")
        digest.update(str(stat.S_IMODE(mode)).encode("ascii") + b"\0")
        if path.is_symlink():
            digest.update(b"L" + os.readlink(path).encode("utf-8"))
        elif path.is_file():
            digest.update(b"F" + path.read_bytes())
        elif path.is_dir():
            digest.update(b"D")
print(digest.hexdigest())
PY
}

test_T97() {
    local tmp before after out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters" "$tmp/thesis_control" "$tmp/source_excerpts"
    printf '# Chapter\n\nnew source\n' > "$tmp/chapters/ch.md"
    printf 'KEEP ORIGINAL\n' > "$tmp/source_excerpts/ch.md"
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,bad_column
EOF

    before=$(_tree_digest "$tmp") || {
        rm -rf "$tmp"
        return 1
    }
    out=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch.md \
        --unit-id ch \
        --revision-issue-id ri-ch \
        --attempt-no 1 \
        --copy-source \
        --force \
        --json 2>&1)
    rc=$?
    after=$(_tree_digest "$tmp")
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$before" == "$after" ]] || return 1
    [[ "$out" == *"missing column"* ]]
}

test_T98() {
    local tmp case_dir before after rc
    tmp=$(mktemp -d) || return 1

    case_dir="$tmp/review-collision"
    mkdir -p "$case_dir/chapters" "$case_dir/thesis_control"
    printf '# Chapter\n\nsource\n' > "$case_dir/chapters/ch.md"
    printf 'KEEP PACKET\n' > "$case_dir/thesis_control/ch_review_packet.md"
    before=$(_tree_digest "$case_dir") || return 1
    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$case_dir" \
        --source chapters/ch.md --unit-id ch --revision-issue-id ri-ch --copy-source --json >/dev/null 2>&1
    rc=$?
    after=$(_tree_digest "$case_dir")
    [[ "$rc" -eq 1 && "$before" == "$after" ]] || {
        rm -rf "$tmp"
        return 1
    }

    case_dir="$tmp/spine-collision"
    mkdir -p "$case_dir/chapters" "$case_dir/thesis_control"
    printf '# Chapter\n\nsource\n' > "$case_dir/chapters/ch.md"
    cat > "$case_dir/thesis_control/spine_cards.csv" <<'EOF'
unit_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
ch,chapters/ch.md,Chapter,existing spine,one unit,claim,boundary
EOF
    before=$(_tree_digest "$case_dir") || return 1
    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$case_dir" \
        --source chapters/ch.md --unit-id ch --revision-issue-id ri-ch --copy-source --json >/dev/null 2>&1
    rc=$?
    after=$(_tree_digest "$case_dir")
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$before" == "$after" ]]
}

test_T99() {
    local tmp first second checked
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    printf '# Chapter\n\nsource\n' > "$tmp/chapters/ch.md"

    first=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch.md --unit-id ch --revision-issue-id ri-ch --attempt-no 1 --copy-source --json) || {
        rm -rf "$tmp"
        return 1
    }
    second=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch.md --unit-id ch --revision-issue-id ri-ch --attempt-no 2 --copy-source --force --json) || {
        rm -rf "$tmp"
        return 1
    }
    checked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$first" "$second" "$checked" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
first = json.loads(sys.argv[2])
second = json.loads(sys.argv[3])
checked = json.loads(sys.argv[4])
rows = list(csv.DictReader((root / "thesis_control/edit_contracts.csv").open(encoding="utf-8")))
assert first["contract_id"] == "ec-ch-001"
assert second["contract_id"] == "ec-ch-002"
assert [(row["contract_id"], row["attempt_no"]) for row in rows] == [
    ("ec-ch-001", "1"),
    ("ec-ch-002", "2"),
]
assert checked["issue_count"] == 0
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T100() {
    local tmp before after out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters" "$tmp/thesis_control"
    printf '# Chapter\n\nsource\n' > "$tmp/chapters/ch.md"
    _write_valid_project_intent_layer "$tmp"
    cat > "$tmp/thesis_control/spine_cards.csv" <<'EOF'
unit_id,manuscript_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
EOF
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,global_audit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status,owner_note
ec-a-001,a,ga-project-001,ri-a,1,scope,allowed,forbidden,adjacent,checks,false,draft,keep-a
ec-b-001,b,ga-project-001,ri-b,1,scope,allowed,forbidden,adjacent,checks,false,draft,keep-b
EOF
    before=$(_tree_digest "$tmp") || return 1
    out=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/ch.md --unit-id ch --revision-issue-id ri-ch --attempt-no 1 --copy-source --json 2>&1)
    rc=$?
    after=$(_tree_digest "$tmp")
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$before" == "$after" ]] || return 1
    [[ "$out" == *"unsupported column"*"owner_note"* ]]
}

_make_migration_v2_packet() {
    local root="$1"
    mkdir -p "$root/chapters" "$root/thesis_control"
    printf '# Chapter\n\nBounded migration fixture.\n' > "$root/chapters/ch.md"
    _write_valid_project_intent_layer "$root"
    cat > "$root/thesis_control/spine_cards.csv" <<'EOF'
unit_id,manuscript_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
ch,mc-project-001,chapters/ch.md,Chapter,Preserve the bounded claim,one section,one claim,do not broaden
EOF
    cat > "$root/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,global_audit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-001,ch,ga-project-001,ri-ch-clarity,1,clarify,improve wording,do not broaden,check neighbours,spine preserved,true,applied
ec-002,ch,ga-project-001,ri-ch-clarity,2,clarify,improve wording,do not broaden,check neighbours,spine preserved,true,applied
ec-003,ch,ga-project-001,ri-ch-clarity,3,clarify,improve wording,do not broaden,check neighbours,spine preserved,true,applied
ec-004,ch,ga-project-001,ri-ch-clarity,4,clarify,improve wording,do not broaden,check neighbours,spine preserved,false,draft
EOF
    cat > "$root/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-001,ec-001,none,none,none,none,revise,true,failed
da-002,ec-002,none,none,none,none,rollback,true,failed
da-003,ec-003,none,none,none,none,revise,true,failed
EOF
}

_write_valid_cycle_gate() {
    local root="$1"
    cat > "$root/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-cycle,ri-ch-clarity,cycle_gate,ec-001;ec-002;ec-003,3,local_execution_failure,local_patch,preserve the spine,three attempts did not converge,chapters/ch.md before ec-001,apply one bounded contract,true,approved
EOF
}

test_T101() {
    local tmp before after out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters" "$tmp/thesis_control"
    printf '# Chapter\n\nLegacy source.\n' > "$tmp/chapters/ch.md"
    cat > "$tmp/thesis_control/spine_cards.csv" <<'EOF'
unit_id,path,section_title,spine_sentence,scope_boundary,core_claims,do_not_change
ch,chapters/ch.md,Chapter,Preserve the claim,one section,one claim,do not broaden
EOF
    cat > "$tmp/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-legacy,ch,clarify,improve wording,do not broaden,check neighbours,spine preserved,false,draft
EOF
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
EOF
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,trigger_contracts,human_approved,human_approved,status
re-bad,ri-legacy,ec-legacy,false,true,draft
EOF

    before=$(_tree_digest "$tmp") || return 1
    out=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$tmp" --json 2>&1)
    rc=$?
    after=$(_tree_digest "$tmp")
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$before" == "$after" ]] || return 1
    [[ "$out" == *"duplicate column"* ]]
}

test_T102() {
    local tmp case_dir before after out rc
    tmp=$(mktemp -d) || return 1

    case_dir="$tmp/partial-header"
    mkdir -p "$case_dir/chapters" "$case_dir/thesis_control"
    printf '# Chapter\n\nSource.\n' > "$case_dir/chapters/ch.md"
    cat > "$case_dir/thesis_control/edit_contracts.csv" <<'EOF'
contract_id,unit_id,revision_issue_id,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status
ec-001,ch,ri-ch,clarify,improve wording,do not broaden,check neighbours,spine preserved,false,draft
EOF
    before=$(_tree_digest "$case_dir") || return 1
    out=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$case_dir" --json 2>&1)
    rc=$?
    after=$(_tree_digest "$case_dir")
    [[ "$rc" -eq 1 && "$before" == "$after" && "$out" == *"author decision"* ]] || {
        rm -rf "$tmp"
        return 1
    }

    case_dir="$tmp/partial-value"
    _make_migration_v2_packet "$case_dir"
    sed -i.bak '/^ec-002,/ s/,2,/, ,/' "$case_dir/thesis_control/edit_contracts.csv"
    rm -f "$case_dir/thesis_control/edit_contracts.csv.bak"
    before=$(_tree_digest "$case_dir") || return 1
    out=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$case_dir" --json 2>&1)
    rc=$?
    after=$(_tree_digest "$case_dir")
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$before" == "$after" && "$out" == *"author decision"* ]]
}

test_T103() {
    local tmp out checked
    tmp=$(mktemp -d) || return 1
    _make_migration_v2_packet "$tmp"
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,trigger_contracts,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status,decision_note
re-early,ri-ch-clarity,ec-001;ec-002,local_execution_failure,local_patch,preserve the spine,earlier wording did not converge,chapters/ch.md before ec-001,diagnose before retry,true,approved,keep-early
re-cycle,ri-ch-clarity,ec-001;ec-002;ec-003,local_execution_failure,local_patch,preserve the spine,three attempts did not converge,chapters/ch.md before ec-001,apply one bounded contract,true,approved,keep-cycle
EOF

    out=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    checked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$out" "$checked" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
payload = json.loads(sys.argv[2])
checked = json.loads(sys.argv[3])
path = root / "thesis_control/revision_escalations.csv"
with path.open(encoding="utf-8") as handle:
    rows = list(csv.DictReader(handle))
assert payload["schema_version"] == 3
assert payload["escalation_file"] == "upgraded"
assert checked["issue_count"] == 0
assert [(row["escalation_kind"], row["approved_after_attempt"]) for row in rows] == [
    ("early_diagnostic", ""),
    ("cycle_gate", "3"),
]
assert [row["decision_note"] for row in rows] == ["keep-early", "keep-cycle"]
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T104() {
    local tmp base case_dir before after out rc
    tmp=$(mktemp -d) || return 1
    base="$tmp/base"
    _make_migration_v2_packet "$base"

    for case_name in oversized incomplete cross_issue; do
        case_dir="$tmp/$case_name"
        cp -R "$base" "$case_dir"
        case "$case_name" in
            oversized)
                triggers='ec-001;ec-002;ec-003;ec-004'
                ;;
            incomplete)
                triggers='ec-001;ec-002;ec-003'
                sed -i.bak '/^da-003,/ s/,failed$/,needs_review/' "$case_dir/thesis_control/drift_audits.csv"
                rm -f "$case_dir/thesis_control/drift_audits.csv.bak"
                ;;
            cross_issue)
                triggers='ec-001;ec-004'
                sed -i.bak '/^ec-004,/ s/ri-ch-clarity,4/ri-other,1/' "$case_dir/thesis_control/edit_contracts.csv"
                rm -f "$case_dir/thesis_control/edit_contracts.csv.bak"
                ;;
        esac
        cat > "$case_dir/thesis_control/revision_escalations.csv" <<EOF
escalation_id,revision_issue_id,trigger_contracts,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-bad,ri-ch-clarity,$triggers,local_execution_failure,local_patch,preserve the spine,revisions did not converge,chapters/ch.md before ec-001,diagnose before retry,true,approved
EOF
        before=$(_tree_digest "$case_dir") || return 1
        out=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$case_dir" --json 2>&1)
        rc=$?
        after=$(_tree_digest "$case_dir")
        [[ "$rc" -eq 1 && "$before" == "$after" && "$out" == *"ambiguous"* ]] || {
            rm -rf "$tmp"
            return 1
        }
    done
    rm -rf "$tmp"
}

test_T105() {
    local tmp first second before after_first after_second checked
    tmp=$(mktemp -d) || return 1
    _make_migration_v2_packet "$tmp"
    python3 - "$tmp" <<'PY'
import csv
import sys
from pathlib import Path

root = Path(sys.argv[1]) / "thesis_control"
contract_path = root / "edit_contracts.csv"
with contract_path.open(newline="", encoding="utf-8") as handle:
    rows = list(csv.DictReader(handle))
columns = list(rows[0]) + ["owner_note"]
for index, row in enumerate(rows, start=1):
    row["owner_note"] = f"keep-{index}"
with contract_path.open("w", newline="", encoding="utf-8") as handle:
    writer = csv.DictWriter(handle, fieldnames=columns, lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)

(root / "revision_escalations.csv").write_text(
    "escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status,coordinator_note\n"
    "re-cycle,ri-ch-clarity,cycle_gate,ec-001;ec-002;ec-003,3,local_execution_failure,local_patch,preserve the spine,three attempts did not converge,chapters/ch.md before ec-001,apply one bounded contract,true,approved,keep-gate\n",
    encoding="utf-8",
)
PY
    before=$(_tree_digest "$tmp") || return 1
    first=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    after_first=$(_tree_digest "$tmp")
    second=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    after_second=$(_tree_digest "$tmp")
    checked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$first" "$second" "$checked" "$before" "$after_first" "$after_second" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
first = json.loads(sys.argv[2])
second = json.loads(sys.argv[3])
checked = json.loads(sys.argv[4])
with (root / "thesis_control/edit_contracts.csv").open(encoding="utf-8") as handle:
    contracts = list(csv.DictReader(handle))
with (root / "thesis_control/revision_escalations.csv").open(encoding="utf-8") as handle:
    escalations = list(csv.DictReader(handle))
assert sys.argv[5] == sys.argv[6] == sys.argv[7]
assert first["contracts_upgraded"] == second["contracts_upgraded"] == 0
assert first["escalation_file"] == second["escalation_file"] == "unchanged"
assert [row["owner_note"] for row in contracts] == ["keep-1", "keep-2", "keep-3", "keep-4"]
assert escalations[0]["coordinator_note"] == "keep-gate"
assert checked["issue_count"] == 0
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T106() {
    local tmp conflict duplicate out checked rc
    tmp=$(mktemp -d) || return 1

    conflict="$tmp/conflict"
    _make_migration_v2_packet "$conflict"
    _write_valid_cycle_gate "$conflict"
    printf 'da-004,ec-001,none,none,none,none,accept,false,passed\n' >> "$conflict/thesis_control/drift_audits.csv"
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$conflict" --strict --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 ]] || {
        rm -rf "$tmp"
        return 1
    }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind'] == 'conflicting-resolved-audits' for i in d['issues'])" || {
        rm -rf "$tmp"
        return 1
    }

    duplicate="$tmp/duplicate-failure"
    _make_migration_v2_packet "$duplicate"
    _write_valid_cycle_gate "$duplicate"
    printf 'da-004,ec-001,none,none,none,none,rollback,true,failed\n' >> "$duplicate/thesis_control/drift_audits.csv"
    checked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$duplicate" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$checked" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0"
}

test_T107() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_migration_v2_packet "$tmp"
    sed -i.bak '/^ec-004,/ s/,false,draft$/,true,approved/' "$tmp/thesis_control/edit_contracts.csv"
    rm -f "$tmp/thesis_control/edit_contracts.csv.bak"
    cat > "$tmp/thesis_control/revision_escalations.csv" <<'EOF'
escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status
re-cycle,ri-ch-clarity,cycle_gate,ec-003;ec-001;ec-002,3,local_execution_failure,local_patch,preserve the spine,three attempts did not converge,chapters/ch.md before ec-001,apply one bounded contract,true,approved
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'misordered-cycle-gate-triggers','revision-escalation-required'} <= kinds"
}

test_T108() {
    local tmp before after out rc
    tmp=$(mktemp -d) || return 1
    _make_migration_v2_packet "$tmp"
    _write_valid_cycle_gate "$tmp"
    printf 'da-001,ec-002,none,none,none,none,rollback,true,failed\n' >> "$tmp/thesis_control/drift_audits.csv"
    printf '# New unit\n\nNew bounded source.\n' > "$tmp/chapters/new.md"
    before=$(_tree_digest "$tmp") || return 1
    out=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" \
        --source chapters/new.md --unit-id new --revision-issue-id ri-new \
        --copy-source --json 2>&1)
    rc=$?
    after=$(_tree_digest "$tmp")
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$before" == "$after" ]] || return 1
    [[ "$out" == *"duplicate-audit-id"* ]]
}

test_T109() {
    local tmp project outside before after out rc
    tmp=$(mktemp -d) || return 1

    project="$tmp/scaffold-project"
    outside="$tmp/scaffold-outside"
    mkdir -p "$project/chapters" "$outside"
    printf '# Chapter\n\nSource.\n' > "$project/chapters/ch.md"
    ln -s "$outside" "$project/thesis_control"
    before=$(_tree_digest "$tmp") || return 1
    out=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$project" \
        --source chapters/ch.md --unit-id ch --revision-issue-id ri-ch --copy-source --json 2>&1)
    rc=$?
    after=$(_tree_digest "$tmp")
    [[ "$rc" -eq 1 && "$before" == "$after" && "$out" == *"symlink"* ]] || {
        rm -rf "$tmp"
        return 1
    }

    project="$tmp/migration-project"
    outside="$tmp/migration-outside"
    _make_migration_v2_packet "$project"
    mv "$project/thesis_control" "$outside"
    ln -s "$outside" "$project/thesis_control"
    before=$(_tree_digest "$tmp") || return 1
    out=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_revision_tracking.py "$project" --json 2>&1)
    rc=$?
    after=$(_tree_digest "$tmp")
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$before" == "$after" && "$out" == *"symlink"* ]]
}

test_T110() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" "$REPO_ROOT/archive/skills/thesis-control/scripts" <<'PY'
import json
import os
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
sys.path.insert(0, sys.argv[2])
import thesis_control_io as control_io

first = root / "a.csv"
second = root / "b.csv"
first.write_bytes(b"old-a\n")
second.write_bytes(b"old-b\n")
real_replace = control_io.os.replace
failed = False

def flaky_replace(source, target):
    global failed
    if Path(target) == second and not failed:
        failed = True
        raise OSError("injected replace failure")
    return real_replace(source, target)

control_io.os.replace = flaky_replace
try:
    control_io.atomic_write_batch({first: b"new-a\n", second: b"new-b\n"})
except OSError as exc:
    assert "injected replace failure" in str(exc)
else:
    raise AssertionError("atomic_write_batch unexpectedly succeeded")
finally:
    control_io.os.replace = real_replace

assert first.read_bytes() == b"old-a\n"
assert second.read_bytes() == b"old-b\n"
assert sorted(path.name for path in root.iterdir()) == ["a.csv", "b.csv"]

real_stage = control_io._stage_bytes
stage_calls = 0

def flaky_stage(path, content, mode):
    global stage_calls
    stage_calls += 1
    if stage_calls == 2:
        raise PermissionError("injected staging permission failure")
    return real_stage(path, content, mode)

control_io._stage_bytes = flaky_stage
try:
    control_io.atomic_write_batch({first: b"stage-a\n", second: b"stage-b\n"})
except PermissionError as exc:
    assert "injected staging permission failure" in str(exc)
else:
    raise AssertionError("atomic_write_batch unexpectedly staged every target")
finally:
    control_io._stage_bytes = real_stage

assert first.read_bytes() == b"old-a\n"
assert second.read_bytes() == b"old-b\n"
assert sorted(path.name for path in root.iterdir()) == ["a.csv", "b.csv"]

packet = root / "packet"
(packet / "thesis_control").mkdir(parents=True)
(packet / "thesis_control/spine_cards.csv").write_bytes(b"\xff\xfe")
for name, header in {
    "edit_contracts.csv": "contract_id,unit_id,revision_issue_id,attempt_no,change_scope,allowed_changes,forbidden_changes,adjacent_context,acceptance_checks,human_approved,status\n",
    "drift_audits.csv": "audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status\n",
    "revision_escalations.csv": "escalation_id,revision_issue_id,escalation_kind,trigger_contracts,approved_after_attempt,primary_category,writing_scope,valid_requirements,missing_or_conflicting_information,latest_author_approved_version,recommended_next_action,human_approved,status\n",
}.items():
    (packet / "thesis_control" / name).write_text(header, encoding="utf-8")
checker = Path(sys.argv[2]) / "check_thesis_control.py"
result = subprocess.run(
    [sys.executable, str(checker), str(packet), "--strict", "--json"],
    text=True,
    capture_output=True,
    check=False,
)
assert result.returncode == 1, (result.stdout, result.stderr)
assert "Traceback" not in result.stdout + result.stderr
payload = json.loads(result.stdout)
assert any(issue["kind"] == "csv-decode-error" for issue in payload["issues"])
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T111() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_migration_v2_packet "$tmp"
    _write_valid_cycle_gate "$tmp"
    cat > "$tmp/thesis_control/drift_audits.csv" <<'EOF'
audit_id,contract_id,changed_claims,changed_boundaries,new_unsupported_claims,missed_adjacent_updates,drift_decision,human_review_required,status
da-empty-decision,ec-001,none,none,none,none,,true,failed
da-empty-status,ec-002,none,none,none,none,revise,true,
da-invalid-both,ec-003,none,none,none,none,maybe,true,done
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$out" != *"Traceback"* ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; locations={i['location'] for i in d['issues']}; assert {'invalid-drift-decision','invalid-audit-status'} <= kinds; assert 'thesis_control/drift_audits.csv:row 2' in locations and 'thesis_control/drift_audits.csv:row 3' in locations"
}

test_T116() {
    local fixture blocked aligned rc
    fixture="$REPO_ROOT/examples/project-intent-drift-gate"
    blocked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$fixture/blocked" --strict --json 2>&1)
    rc=$?
    [[ "$rc" -eq 1 ]] || return 1
    echo "$blocked" | python3 -c "import json,sys; d=json.load(sys.stdin); assert {i['kind'] for i in d['issues']} == {'global-thesis-gate-required'}" || return 1

    aligned=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$fixture/aligned" --strict --json) || return 1
    echo "$aligned" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0 and d['summary']['project_intent_tracking'] is True"
}

test_T117() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    cp -R "$REPO_ROOT/examples/project-intent-drift-gate/blocked/." "$tmp" || return 1
    cat > "$tmp/thesis_control/global_thesis_audits.csv" <<'EOF'
global_audit_id,intent_id,manuscript_id,manuscript_version,title_alignment,abstract_alignment,primary_domain_alignment,research_object_alignment,research_question_alignment,contribution_alignment,structure_alignment,detected_reframe,reframe_summary,human_review_required,human_decision,status
ga-heritage-001,pi-heritage-001,mc-heritage-001,1,drifted,drifted,drifted,drifted,drifted,drifted,drifted,true,visual heritage moved from the primary research domain to a stress-test example,false,accept,passed
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'missing-global-human-review','unsafe-global-pass','invalid-global-pass','global-thesis-gate-required'} <= kinds"
}

test_T118() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_valid_thesis_control_packet "$tmp"
    rm -f \
        "$tmp/thesis_control/project_intent.csv" \
        "$tmp/thesis_control/manuscript_contracts.csv" \
        "$tmp/thesis_control/global_thesis_audits.csv"
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); missing={i['message'] for i in d['issues'] if i['kind']=='missing-file'}; assert {'missing project_intent.csv','missing manuscript_contracts.csv','missing global_thesis_audits.csv'} <= missing"
}

test_T119() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_valid_thesis_control_packet "$tmp"
    cat >> "$tmp/thesis_control/project_intent.csv" <<'EOF'
pi-project-002,2,,general AI tooling,tool adoption across disciplines,How are general AI tools adopted?,general technology readers,tool adoption,do not retain the original research object,unrecorded reframe,author approval claimed,true,active
EOF
    out=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert {'multiple-active-intents','missing-intent-amendment','active-project-intent-required'} <= kinds"
}

test_T120() {
    local tmp out checked
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    printf '# Chapter\n\nBounded source.\n' > "$tmp/chapters/ch.md"
    out=$(python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" --source chapters/ch.md --copy-source --json) || {
        rm -rf "$tmp"
        return 1
    }
    checked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$out" "$checked" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
payload = json.loads(sys.argv[2])
checked = json.loads(sys.argv[3])
intent = next(csv.DictReader((root / "thesis_control/project_intent.csv").open(encoding="utf-8")))
manuscript = next(csv.DictReader((root / "thesis_control/manuscript_contracts.csv").open(encoding="utf-8")))
audit = next(csv.DictReader((root / "thesis_control/global_thesis_audits.csv").open(encoding="utf-8")))
assert payload["schema_version"] == 4
assert checked["issue_count"] == 0
assert (intent["status"], intent["human_approved"]) == ("draft", "false")
assert (manuscript["status"], manuscript["human_approved"]) == ("draft", "false")
assert (audit["status"], audit["human_decision"]) == ("needs_review", "pending")
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T121() {
    local tmp checked
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    printf '# First\n\nFirst bounded source.\n' > "$tmp/chapters/first.md"
    printf '# Second\n\nSecond bounded source.\n' > "$tmp/chapters/second.md"
    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" --source chapters/first.md --copy-source --json >/dev/null || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp/thesis_control" <<'PY'
import sys
from pathlib import Path

root = Path(sys.argv[1])
for name in ("project_intent.csv", "manuscript_contracts.csv", "global_thesis_audits.csv"):
    path = root / name
    header = path.read_text(encoding="utf-8").splitlines()[0]
    path.write_text(header + "\n", encoding="utf-8")
PY
    python3 archive/skills/thesis-control/scripts/scaffold_thesis_control.py "$tmp" --source chapters/second.md --copy-source --json >/dev/null || {
        rm -rf "$tmp"
        return 1
    }
    checked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json) || {
        rm -rf "$tmp"
        return 1
    }
    rm -rf "$tmp"
    echo "$checked" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['issue_count'] == 0 and d['summary']['project_intents'] == d['summary']['manuscript_contracts'] == d['summary']['global_thesis_audits'] == 1"
}

_make_legacy_v3_project_intent_packet() {
    local root="$1"
    _make_valid_thesis_control_packet "$root"
    rm -f \
        "$root/thesis_control/project_intent.csv" \
        "$root/thesis_control/manuscript_contracts.csv" \
        "$root/thesis_control/global_thesis_audits.csv"
    python3 - "$root" <<'PY'
import csv
import sys
from pathlib import Path

root = Path(sys.argv[1]) / "thesis_control"
for filename, removed in (
    ("spine_cards.csv", "manuscript_id"),
    ("edit_contracts.csv", "global_audit_id"),
):
    path = root / filename
    with path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        rows = list(reader)
        fields = [field for field in (reader.fieldnames or []) if field != removed]
    for row in rows:
        row.pop(removed, None)
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
PY
}

test_T122() {
    local tmp first second before after checked rc
    tmp=$(mktemp -d) || return 1
    _make_legacy_v3_project_intent_packet "$tmp" || {
        rm -rf "$tmp"
        return 1
    }
    first=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_project_intent.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    before=$(_tree_digest "$tmp") || return 1
    second=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_project_intent.py "$tmp" --json) || {
        rm -rf "$tmp"
        return 1
    }
    after=$(_tree_digest "$tmp")
    checked=$(python3 archive/skills/thesis-control/scripts/check_thesis_control.py "$tmp" --strict --json 2>&1)
    rc=$?
    python3 - "$tmp" "$first" "$second" "$checked" "$before" "$after" "$rc" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
first = json.loads(sys.argv[2])
second = json.loads(sys.argv[3])
checked = json.loads(sys.argv[4])
assert first["status"] == "upgraded_blocked"
assert first["author_action_required"] is True
assert second["status"] == "unchanged"
assert sys.argv[5] == sys.argv[6]
assert sys.argv[7] == "1"
kinds = {issue["kind"] for issue in checked["issues"]}
assert {"global-thesis-gate-required", "active-project-intent-required", "active-manuscript-contract-required"} <= kinds
with (root / "thesis_control/spine_cards.csv").open(encoding="utf-8") as handle:
    assert "manuscript_id" in (csv.DictReader(handle).fieldnames or [])
with (root / "thesis_control/edit_contracts.csv").open(encoding="utf-8") as handle:
    assert "global_audit_id" in (csv.DictReader(handle).fieldnames or [])
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T123() {
    local tmp before after out rc
    tmp=$(mktemp -d) || return 1
    _make_legacy_v3_project_intent_packet "$tmp" || {
        rm -rf "$tmp"
        return 1
    }
    printf 'intent_id\n' > "$tmp/thesis_control/project_intent.csv"
    before=$(_tree_digest "$tmp") || return 1
    out=$(python3 archive/skills/thesis-control/scripts/upgrade_thesis_control_project_intent.py "$tmp" --json 2>&1)
    rc=$?
    after=$(_tree_digest "$tmp")
    rm -rf "$tmp"
    [[ "$rc" -eq 1 && "$before" == "$after" && "$out" == *"partial project-intent schema"* ]]
}

test_T124() {
    local tmp
    tmp=$(mktemp -d) || return 1
    _make_legacy_v3_project_intent_packet "$tmp" || {
        rm -rf "$tmp"
        return 1
    }
    python3 - "$tmp" "$REPO_ROOT/archive/skills/thesis-control/scripts" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[2])
from upgrade_thesis_control_project_intent import upgrade

root = Path(sys.argv[1])
alias = root.parent / f"{root.name}-path-alias"
try:
    alias.symlink_to(root, target_is_directory=True)
    payload = upgrade(alias)
finally:
    alias.unlink(missing_ok=True)
assert payload["status"] == "upgraded_blocked"
assert payload["author_action_required"] is True
assert Path(payload["project_intent"]).resolve() == (root / "thesis_control/project_intent.csv").resolve()
PY
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T112() {
    local tmp rc
    tmp=$(mktemp -d) || return 1
    _make_valid_argument_packet "$tmp"
    python3 archive/skills/argument-governance/scripts/check_argument_governance.py "$tmp" --json >/dev/null
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T113() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_valid_argument_packet "$tmp"
    sed 's/adequately_supported/unsupported/' "$tmp/evidence/claim_hierarchy.csv" > "$tmp/evidence/claim_hierarchy.tmp"
    mv "$tmp/evidence/claim_hierarchy.tmp" "$tmp/evidence/claim_hierarchy.csv"
    out=$(python3 archive/skills/argument-governance/scripts/check_argument_governance.py "$tmp" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert any(i['kind']=='weak-main-claim-support' for i in d['issues'])"
}

test_T114() {
    local tmp rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/review_packet/evidence"
    cat > "$tmp/review_packet/manuscript.md" <<'EOF'
# Manuscript

This is a fixture manuscript.
EOF
    cat > "$tmp/review_packet/references.bib" <<'EOF'
@article{smith2024,title={Fixture},author={Smith, Jane},year={2024},journal={Journal}}
EOF
    cat > "$tmp/review_packet/evidence/claim_register.csv" <<'EOF'
claim_id,claim_text
C1,Fixture claim
EOF
    cat > "$tmp/review_packet/review_manifest.yaml" <<'EOF'
review_mode: self_review_clean_room
allowed_sources:
  - manuscript.md
  - references.bib
  - evidence/claim_register.csv
forbidden_sources:
  - prior_chat_memory
  - unstated_project_assumptions
  - model_background_knowledge_as_evidence
  - unpublished_notes_not_listed_in_manifest
EOF
    python3 archive/skills/self-review/scripts/check_self_review_packet.py "$tmp/review_packet" --json >/dev/null
    rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T115() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/review_packet"
    cat > "$tmp/review_packet/manuscript.md" <<'EOF'
# Manuscript
EOF
    cat > "$tmp/review_packet/review_manifest.yaml" <<'EOF'
review_mode: self_review_clean_room
allowed_sources:
  - manuscript.md
  - prior_chat_memory
forbidden_sources:
  - prior_chat_memory
EOF
    out=$(python3 archive/skills/self-review/scripts/check_self_review_packet.py "$tmp/review_packet" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'forbidden-source-allowed' in kinds and 'missing-required-forbidden-source' in kinds"
}

test_T50() {
    # Single canonical skills tree (v0.1 design §13): every .claude/skills
    # entry is exposed 1:1 through the repo-root .agents/skills links (dsh,
    # Codex, and Claude Code all read the same files), every link resolves
    # to a real SKILL.md, and no stray link points anywhere else.
    local canonical linked name
    canonical=$(ls "$REPO_ROOT/.claude/skills" | sort)
    linked=$(ls "$REPO_ROOT/.agents/skills" | sort)
    [[ "$canonical" == "$linked" ]] || return 1
    for name in $linked; do
        [[ -L "$REPO_ROOT/.agents/skills/$name" ]] || return 1
        [[ -f "$REPO_ROOT/.agents/skills/$name/SKILL.md" ]] || return 1
    done
}

test_T138() {
    # A Markdown thesis chapter cites in Harvard author-year form and never
    # names a bib key. Before this test the audit saw no citation at all
    # there: every advertised term was "unsourced" and every bib entry
    # "dangling". Now Harvard forms count for proximity, bib entries match by
    # first-author surname + year, and a "Keywords:" line advertises terms.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/chapters"
    cat > "$tmp/references.bib" <<'EOF'
@article{smith2024archive, title={The Archive}, author={Smith, Jane and Doe, John}, year={2024}, journal={J. Mem.}}
@book{jones2021memory, title={Contested Memory}, author={Alex Jones}, year={2021}, publisher={Press}}
EOF
    cat > "$tmp/chapters/ch1.md" <<'EOF'
# Chapter 1

Keywords: Shortcut Learning, Construct Validity

The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short.

Construct validity is invoked throughout, yet this paragraph names no source for it at all,
which is exactly the finding the audit exists to surface in a thesis workspace.

The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short. The pool holds many images and the queries are short.

Shortcut learning is the central worry of this chapter, as Smith (2024) argues at length
and as later work confirms (Smith and Doe, 2024, p. 12).
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-positioning.py --base-dir "$tmp/chapters" --bib "$tmp/references.bib" --json 2>&1)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
unsourced=[i['detail'] for i in d['issues'] if i['kind']=='unsourced-keyword']
dangling=[i['detail'] for i in d['issues'] if i['kind']=='dangling-entry']
assert unsourced==['Construct Validity'], unsourced   # Shortcut Learning is sourced by Harvard cites
assert dangling==['jones2021memory'], dangling           # smith2024 is cited by surname+year, never by key
"
}

_make_valid_release_packet() {
    local tmp="$1"
    mkdir -p "$tmp/release"
    cat > "$tmp/release/release_scope.md" <<'EOF'
# Release Scope

Scope date: 2026-05-31
Paper/artifact: Generic review packet
Deadline/use: collaborator handoff
Included refs: refs/heads/main at abcdef1234567890
Excluded refs: none
Open question: whether one optional figure should stay local-only
EOF
    cat > "$tmp/release/canonical_refs.csv" <<'EOF'
ref_name,sha,date,status,canonical_for,caveat
main,abcdef1234567890,2026-05-31,clean,manuscript,none
EOF
    cat > "$tmp/release/local_asset_inventory.csv" <<'EOF'
path,status,file_count,size,role,release_action
figures/source/tracked.png,tracked,1,42K,figure source,keep tracked
EOF
    cat > "$tmp/release/artifact_anchors.csv" <<'EOF'
artifact_id,source_ref,source_path,count_or_checksum,evidence_state,verified_by,claim_supported
fig1,main,figures/source/tracked.png,sha256:abc,verified_artifact,manual checksum,figure provenance
EOF
    cat > "$tmp/release/evidence_gates.csv" <<'EOF'
gate_id,artifact_id,evidence_state,human_confirmed,reviewer,review_date,validator,status
gate1,fig1,human_final,true,Reviewer One,2026-05-31,manual packet review,passed
EOF
    cat > "$tmp/release/claim_ledger.csv" <<'EOF'
claim_id,claim_text,artifact_ids,evidence_state,denominator,scope_boundary,human_gate_required,status
c1,The figure is anchored to a tracked source artifact,fig1,verified_artifact,one figure,provenance only,false,supported
EOF
    cat > "$tmp/release/verification_report.md" <<'EOF'
# Verification Report

Verification:
- packet validator -> clean

Residual risk:
- Optional figure still needs owner decision before submission.
EOF
}

test_T54() {
    local tmp
    tmp=$(mktemp -d) || return 1
    _make_valid_release_packet "$tmp"
    python3 archive/skills/release-governance/scripts/check_release_packet.py "$tmp" >/dev/null
    local rc=$?
    rm -rf "$tmp"
    return "$rc"
}

test_T55() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_valid_release_packet "$tmp"
    sed 's/verified_artifact/agent_final/' "$tmp/release/artifact_anchors.csv" > "$tmp/release/artifact_anchors.tmp"
    mv "$tmp/release/artifact_anchors.tmp" "$tmp/release/artifact_anchors.csv"
    out=$(python3 archive/skills/release-governance/scripts/check_release_packet.py "$tmp" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'invalid-evidence-state' in kinds"
}

test_T56() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_valid_release_packet "$tmp"
    cat > "$tmp/release/claim_ledger.csv" <<'EOF'
claim_id,claim_text,artifact_ids,evidence_state,denominator,status
c1,The figure is anchored to a tracked source artifact,fig1,verified_artifact,one figure,supported
EOF
    out=$(python3 archive/skills/release-governance/scripts/check_release_packet.py "$tmp" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'missing-columns' in kinds"
}

test_T57() {
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    _make_valid_release_packet "$tmp"
    printf '\nLocal cache: /tmp/private-release-cache\n' >> "$tmp/release/verification_report.md"
    printf '\nFollow-up: todo before sharing\n' >> "$tmp/release/release_scope.md"
    out=$(python3 archive/skills/release-governance/scripts/check_release_packet.py "$tmp" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 1 ]] || return 1
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); kinds={i['kind'] for i in d['issues']}; assert 'local-absolute-path' in kinds and 'placeholder-text' in kinds"
}

test_T58() {
    ! grep -Eq '\b(subprocess|socket|requests|urllib|http\.client|ftplib)\b' archive/skills/release-governance/scripts/check_release_packet.py
}

test_T59() {
    local setup_docs=(
        "$REPO_ROOT/docs/setup-claude-code.md"
        "$REPO_ROOT/docs/setup-codex-cli.md"
        "$REPO_ROOT/docs/setup-gemini-cli.md"
        "$REPO_ROOT/docs/setup-openclaw.md"
    )

    local stale_phrase="11 public academic writing skill"
    ! grep -R -q "${stale_phrase}s" "${setup_docs[@]}" || return 1

    # Compare advertised skill tables with the canonical catalogue. Requiring
    # retired names made a stale guide pass and an accurate guide fail.
    python3 - "$REPO_ROOT" "${setup_docs[@]}" <<'PY' || return 1
import re
import sys
from pathlib import Path
root = Path(sys.argv[1])
expected = {p.parent.name for p in (root / '.claude/skills').glob('*/SKILL.md')}
assert expected, 'canonical skill catalogue is empty'
for name in sys.argv[2:]:
    text = Path(name).read_text(encoding='utf-8')
    rows = re.findall(r'^\|\s*`?/?([a-z][a-z-]*)`?\s*\|', text, re.M)
    assert len(rows) == len(expected) and set(rows) == expected, '{}: advertised skills drifted from canonical catalogue'.format(name)
PY

    # The README pins where each product line ended: the dsh distribution at
    # its last tag with the decision record that retired it, and the previous
    # product at the last release that carried its surfaces.
    grep -q "v0.6.0-rc.2" "$REPO_ROOT/README.md" || return 1
    grep -q "docs/specs/2026-09-20-retire-dsh-line-design.md" "$REPO_ROOT/README.md" || return 1
    grep -q "v0.5.0" "$REPO_ROOT/README.md" || return 1
}
test_T137() {
    grep -q "old-versus-proposed" archive/skills/thesis-control/SKILL.md || return 1
    grep -q "old-versus-proposed" archive/skills/manuscript-reframe/SKILL.md || return 1
    grep -q "intended use" archive/skills/argument-governance/SKILL.md || return 1
    grep -q "unfamiliar human" archive/skills/self-review/SKILL.md || return 1
    grep -q "evidence -> disclaimer" archive/skills/logic-review/SKILL.md || return 1
    grep -q "Evidence baseline" archive/skills/release-governance/references/release_workflow_templates.md
}

# ----------------------------------------------------------------------------
header "Running spec §6 acceptance tests..."
header ""

# T1 (fresh-clone simulation) and T6 (PATH manipulation) and T7 (EDITOR=true)
# are skipped here because they require either a separate clone or PATH/env
# mutation that would interfere with parallel test runs.
# Run those manually per spec §6 if desired; they document the contract but
# aren't part of the automated harness.

# --- Session scan -----------------------------------------------------------
# Two sessions of the same agent changed what the other should do next without
# either noticing: one swept the other's uncommitted edits into its commit from
# the same working tree; one merged and deleted a branch the other still meant
# to push. scripts/session-scan.py asks the questions that catch both, against
# the remote as ls-remote reports it, and says what it could not check.

_scan_git() { git -c user.name=t -c user.email=t@e -c init.defaultBranch=main "$@"; }

_scan_fixture() {
    # $1: root. remote.git (bare); A on main, pushed; B, a worktree on topic, pushed.
    local root="$1"
    _scan_git init -q --bare "$root/remote.git" || return 1
    _scan_git init -q "$root/A" || return 1
    ( cd "$root/A" && echo a > a && _scan_git add a && _scan_git commit -qm base \
        && _scan_git remote add origin "$root/remote.git" && _scan_git push -qu origin main ) >/dev/null 2>&1 || return 1
    ( cd "$root/A" && _scan_git worktree add -q "$root/B" -b topic ) >/dev/null 2>&1 || return 1
    ( cd "$root/B" && echo b > b && _scan_git add b && _scan_git commit -qm topic1 \
        && _scan_git push -qu origin topic ) >/dev/null 2>&1 || return 1
}

test_T178() {
    # A scan that cannot see a remote has not scanned: exit 2, never 0.
    local tmp status
    tmp=$(mktemp -d) || return 1
    python3 scripts/session-scan.py --repo "$tmp" >/dev/null 2>&1; status=$?
    [ "$status" = "2" ] || { echo "not a repository: expected exit 2, got $status"; return 1; }
    _scan_git init -q "$tmp/r" || return 1
    python3 scripts/session-scan.py --repo "$tmp/r" >/dev/null 2>&1; status=$?
    [ "$status" = "2" ] || { echo "no remote: expected exit 2, got $status"; return 1; }
    _scan_git -C "$tmp/r" remote add origin "$tmp/nowhere.git"
    python3 scripts/session-scan.py --repo "$tmp/r" >/dev/null 2>&1; status=$?
    [ "$status" = "2" ] || { echo "unreachable remote: expected exit 2, got $status"; return 1; }
    python3 scripts/session-scan.py --repo "$tmp/r" --zzz-not-a-real-flag >/dev/null 2>&1; status=$?
    [ "$status" != "0" ] || { echo "unknown flag: expected non-zero, got 0"; return 1; }
    rm -rf "$tmp"
}

test_T179() {
    # Incident: another session merged topic into main, pushed, and deleted the
    # remote branch. The session still on topic learns that from the remote,
    # not from its tracking refs, which still show the branch.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    _scan_fixture "$tmp" || { echo "fixture failed"; return 1; }
    ( cd "$tmp" && _scan_git clone -q remote.git C && cd C && _scan_git merge -q --no-ff origin/topic -m "merge topic" \
        && _scan_git push -q origin main && _scan_git push -q origin --delete topic ) >/dev/null 2>&1 || { echo "other session failed"; return 1; }
    out=$(python3 scripts/session-scan.py --repo "$tmp/B" --json 2>&1); status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'upstream-gone' in kinds, kinds
assert 'stale-tracking-ref' in kinds, kinds
assert 'foreign-commit-in-push-range' not in kinds, kinds   # the range is an estimate here, and says so
assert any('estimate' in n for n in d['not_checked']), d['not_checked']
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T180() {
    # A commit another worktree made enters this branch through a merge: a push
    # would carry it. This worktree's own HEAD reflog is the witness.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    _scan_fixture "$tmp" || { echo "fixture failed"; return 1; }
    ( cd "$tmp/A" && echo x > x && _scan_git add x && _scan_git commit -qm "x on main, unpushed" ) >/dev/null 2>&1 || return 1
    ( cd "$tmp/B" && _scan_git merge -q main -m "merge main into topic" ) >/dev/null 2>&1 || return 1
    out=$(python3 scripts/session-scan.py --repo "$tmp/B" --json 2>&1); status=$?
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
foreign=[f for f in d['findings'] if f['kind']=='foreign-commit-in-push-range']
assert len(foreign)==1 and 'x on main' in foreign[0]['detail'], foreign
assert len(d['push_range'])==2 and sum(c['here'] for c in d['push_range'])==1, d['push_range']
" || { rm -rf "$tmp"; return 1; }
    [ "$status" = "1" ] || { rm -rf "$tmp"; echo "expected exit 1, got $status"; return 1; }
    # Control: in A the unpushed commit is A's own.
    out=$(python3 scripts/session-scan.py --repo "$tmp/A" --json 2>&1); status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['hard_finding_count']==0, d['findings']
assert len(d['push_range'])==1 and d['push_range'][0]['here'], d['push_range']
" || return 1
    [ "$status" = "0" ] || { echo "control: expected exit 0, got $status"; return 1; }
}

test_T181() {
    # Incident: a file another session edited is staged as if it were this
    # session's. Its mtime predates the session. Without a session start the
    # scan cannot tell, and says so instead of passing.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    _scan_fixture "$tmp" || { echo "fixture failed"; return 1; }
    ( cd "$tmp/A" && echo old > old.txt && touch -t 202601010100 old.txt && _scan_git add old.txt && echo new > new.txt ) || return 1
    out=$(python3 scripts/session-scan.py --repo "$tmp/A" --since "2026-06-01 00:00" --json 2>&1); status=$?
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
staged=[f for f in d['findings'] if f['kind']=='staged-before-session']
assert len(staged)==1 and staged[0]['detail'].startswith('old.txt'), d['findings']
assert not [f for f in d['findings'] if f['kind']=='dirty-before-session'], d['findings']   # new.txt is fresh
" || { rm -rf "$tmp"; return 1; }
    [ "$status" = "1" ] || { rm -rf "$tmp"; echo "expected exit 1, got $status"; return 1; }
    out=$(python3 scripts/session-scan.py --repo "$tmp/A" --json 2>&1); status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['hard_finding_count']==0, d['findings']
assert any('session start unknown' in n for n in d['not_checked']), d['not_checked']
" || return 1
    [ "$status" = "0" ] || { echo "no start: expected exit 0, got $status"; return 1; }
}

test_T182() {
    # The session start comes from the transcript's first user record, not the
    # file's birth time; other transcripts that name this repository since then
    # are counted, the scan's own is not, and a sibling path is not this one.
    local tmp out status ago
    tmp=$(mktemp -d) || return 1
    _scan_fixture "$tmp" || { echo "fixture failed"; return 1; }
    mkdir -p "$tmp/transcripts/proj" || return 1
    ago=$(python3 -c "from datetime import datetime,timezone,timedelta;print((datetime.now(timezone.utc)-timedelta(hours=1)).strftime('%Y-%m-%dT%H:%M:%S.000Z'))")
    printf '{"type":"summary"}\n{"type":"user","timestamp":"%s"}\n' "$ago" > "$tmp/transcripts/proj/own.jsonl"
    printf '{"type":"user","timestamp":"%s"}\n{"type":"assistant","text":"cd %s && git commit"}\n' "$ago" "$tmp/A" > "$tmp/transcripts/proj/other.jsonl"
    printf '{"type":"assistant","text":"cd %s-sibling && ls"}\n' "$tmp/A" > "$tmp/transcripts/proj/sibling.jsonl"
    ( cd "$tmp/A" && echo old > old.txt && touch -t 202601010100 old.txt ) || return 1
    out=$(python3 scripts/session-scan.py --repo "$tmp/A" --transcript "$tmp/transcripts/proj/own.jsonl" \
        --transcripts-dir "$tmp/transcripts" --json 2>&1); status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
names=[t['path'].rsplit('/',1)[-1] for t in d['transcripts']]
assert names==['other.jsonl'], names
assert [f['kind'] for f in d['findings'] if f['kind']=='dirty-before-session']==['dirty-before-session'], d['findings']
assert d['since'] is not None and d['hard_finding_count']==0, d
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T183() {
    # A branch whose upstream is a different branch. The range is counted
    # against the upstream, so the headline answers a question nobody asked;
    # and under push.default=upstream a bare push sends these commits there.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    _scan_fixture "$tmp" || { echo "fixture failed"; return 1; }
    ( cd "$tmp/B" && _scan_git branch --set-upstream-to=origin/main topic ) >/dev/null 2>&1 || return 1
    # One commit after topic was pushed, so the two counts genuinely differ:
    # 1 against origin/topic, 2 against origin/main, which is what the headline
    # counts. A first version of this test asserted numbers taken from the real
    # repository instead of derived from this fixture, and failed on both.
    ( cd "$tmp/B" && echo b2 > b2 && _scan_git add b2 && _scan_git commit -qm topic2 ) >/dev/null 2>&1 || return 1
    out=$(python3 scripts/session-scan.py --repo "$tmp/B" --json 2>&1); status=$?
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
m=[f for f in d['findings'] if f['kind']=='upstream-is-a-different-branch']
assert len(m)==1 and not m[0]['hard'], d['findings']          # simple refuses: a prompt
assert 'push.default=simple' in m[0]['detail'], m[0]['detail']
assert d['same_name_ahead']=='1', d['same_name_ahead']         # what an explicit push carries
assert len(d['push_range'])==2, d['push_range']                # what the headline counted
" || { rm -rf "$tmp"; return 1; }
    [ "$status" = "0" ] || { rm -rf "$tmp"; echo "expected exit 0, got $status"; return 1; }
    # push.default=upstream sends them to the other branch: that is a hard finding.
    ( cd "$tmp/B" && _scan_git config push.default upstream ) || { rm -rf "$tmp"; return 1; }
    out=$(python3 scripts/session-scan.py --repo "$tmp/B" --json 2>&1); status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
m=[f for f in d['findings'] if f['kind']=='upstream-is-a-different-branch']
assert len(m)==1 and m[0]['hard'], d['findings']
assert 'SENDS' in m[0]['detail'], m[0]['detail']
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T184() {
    # The header says how many tests this file runs. Nothing counted it, and
    # retiring a skill removed two without touching the line: it claimed 176
    # where 174 ran. A number in this toolkit's own documentation that nothing
    # checks is the same shape as a check that examines nothing.
    local head claimed actual highest last
    head=$(sed -n '2p' "$REPO_ROOT/scripts/test.sh")
    claimed=$(printf '%s' "$head" | sed -n 's/.*(\([0-9]\{1,\}\) automated tests.*/\1/p')
    actual=$(grep -c '^run_test ' "$REPO_ROOT/scripts/test.sh")
    [ -n "$claimed" ] || { echo "the header does not state a test count"; return 1; }
    [ "$claimed" = "$actual" ] || { echo "header claims $claimed tests, $actual run_test lines"; return 1; }
    # and the range it names ends at the highest test actually registered
    highest=$(printf '%s' "$head" | sed -n 's/.*labelled T2-T\([0-9]\{1,\}\):.*/\1/p')
    last=$(grep -oE '^run_test "T[0-9]+' "$REPO_ROOT/scripts/test.sh" | grep -oE '[0-9]+' | sort -n | tail -1)
    [ -n "$highest" ] || { echo "the header does not state a range"; return 1; }
    [ "$highest" = "$last" ] || { echo "header says the range ends at T$highest, highest registered is T$last"; return 1; }
}

# --- T185-T187: the public-content audit reports what it read ---------------

test_T185() {
    # A base-dir with none of the public surfaces under it used to print
    # `issue_count: 0` and exit 0, the same line as a clean tree. A scan that
    # read nothing is not a clean scan.
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    out=$(python3 "$REPO_ROOT/scripts/audit-public-content.py" --base-dir "$tmp" --json 2>&1)
    rc=$?
    rm -rf "$tmp"
    [ "$rc" = "2" ] || { echo "expected exit 2 on an empty base-dir, got $rc"; return 1; }
    grep -q "nothing checked" <<<"$out" || return 1
}

test_T186() {
    # The count is the number of files read, and no file is skipped for its
    # encoding: a Latin-1 file with a residue on its second line is reported,
    # at that line. The old reader decoded as UTF-8 and skipped it silently.
    local tmp rc tok
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/docs/sub" "$tmp/docs/__pycache__" "$tmp/scripts"
    printf 'hello\n' > "$tmp/README.md"
    printf 'a\n' > "$tmp/docs/a.md"
    printf 'b\n' > "$tmp/docs/sub/b.md"
    printf 'x\n' > "$tmp/scripts/x.py"
    printf 'cached\n' > "$tmp/docs/__pycache__/c.pyc"
    tok=$(printf '%s%s' 'Judge' '++')   # joined at run time so this file does not match itself
    printf 'caf\xe9\nsee %s here\n' "$tok" > "$tmp/docs/l1.md"
    python3 "$REPO_ROOT/scripts/audit-public-content.py" --base-dir "$tmp" --json > "$tmp/out.json" 2>/dev/null
    rc=$?
    [ "$rc" = "1" ] || { rm -rf "$tmp"; echo "expected exit 1 with a planted residue, got $rc"; return 1; }
    python3 - "$tmp/out.json" "$tok" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
tok = sys.argv[2]
assert d["files_scanned"] == 5, d["files_scanned"]
assert d["roots_present"] == ["README.md", "docs", "scripts"], d["roots_present"]
assert "CLAUDE.md" in d["roots_missing"], d["roots_missing"]
assert d["nothing_checked"] is False, d
assert d["issue_count"] == 1, d["issues"]
issue = d["issues"][0]
assert issue["location"] == "docs/l1.md:2", issue
assert issue["token"] == tok, issue
PY
    rc=$?
    rm -rf "$tmp"
    [ "$rc" = "0" ] || return 1
}

test_T187() {
    # On the real tree the count is compared with something counted
    # independently: at least every SKILL.md and every script under scripts/.
    # The two roots the audit exists for must be among those present.
    local tmp floor rc
    tmp=$(mktemp) || return 1
    python3 "$REPO_ROOT/scripts/audit-public-content.py" --base-dir "$REPO_ROOT" --json > "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
    floor=$(( $(find "$REPO_ROOT/.claude/skills" -name SKILL.md | wc -l) + $(find "$REPO_ROOT/scripts" -maxdepth 1 -name '*.py' | wc -l) ))
    python3 - "$tmp" "$floor" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
floor = int(sys.argv[2])
assert floor >= 10, floor
assert d["files_scanned"] >= floor, (d["files_scanned"], floor)
for root in (".claude/skills", "scripts"):
    assert root in d["roots_present"], d["roots_present"]
PY
    rc=$?
    rm -f "$tmp"
    [ "$rc" = "0" ] || return 1
}

# --- T188-T189: the scripts/ audits fail closed; the docs' skill count is derived

test_T188() {
    # The three project audits under scripts/ were outside the fails-closed
    # registry and exited 0 with `issue_count: 0` on a base-dir with no
    # chapters and no notes: the same line as a clean manuscript. A run that
    # read nothing is not a clean run.
    local tmp s rc out
    tmp=$(mktemp -d) || return 1
    for s in audit-citations.py audit-british-english.py audit-logic.py; do
        out=$(python3 "$REPO_ROOT/scripts/$s" --base-dir "$tmp" --json 2>&1)
        rc=$?
        [ "$rc" = "2" ] || { rm -rf "$tmp"; echo "$s: expected exit 2 on an empty base-dir, got $rc"; return 1; }
        grep -q "nothing checked" <<<"$out" || { rm -rf "$tmp"; echo "$s: exit 2 without saying nothing was checked"; return 1; }
    done
    rm -rf "$tmp"
}

test_T189() {
    # The docs say how many skills ship, and nothing derived that number:
    # after one skill was retired, "nine" and "9 skills" were fixed by hand in
    # five places and "9-skill" survived in four more. The count is read from
    # disk here, and every numbered mention of the catalogue in the live docs
    # (dated records under docs/specs, docs/research and docs/product excepted)
    # has to match it.
    local n out rc
    n=$(find "$REPO_ROOT/.claude/skills" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
    [ "$n" -ge 5 ] || { echo "only $n skill directories; below that this check proves nothing"; return 1; }
    out=$(python3 - "$REPO_ROOT" "$n" <<'PY'
import re, sys, pathlib
root, n = pathlib.Path(sys.argv[1]), int(sys.argv[2])
words = {w: i for i, w in enumerate("zero one two three four five six seven eight nine ten eleven twelve".split())}
num = r"(\d+|" + "|".join(words) + r")"
pats = [re.compile(r"\b" + num + r"[- ]skill\b", re.I),
        # one adjective may sit between the number and "skills" ("the eight canonical skills" slipped past this
        # check until 2026-09-21), and "provides N skills" names the catalogue too
        re.compile(r"\b(?:the|all|these|its|those|same|provides)\s+" + num + r"\s+(?:\w+\s+)?skills\b", re.I),
        re.compile(r"\b" + num + r"\s+academic[- ]writing[- ]skills\b", re.I),
        re.compile(r"\b" + num + r"\s+advisory\s+skills\b", re.I)]
skip = {"specs", "research", "product"}
files = [root / "README.md"] + sorted(p for p in (root / "docs").rglob("*.md")
                                      if not skip & set(p.relative_to(root / "docs").parts))
bad = []
for f in files:
    for i, line in enumerate(f.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        for pat in pats:
            for m in pat.finditer(line):
                tok = m.group(1).lower()
                val = int(tok) if tok.isdigit() else words[tok]
                if val != n:
                    bad.append("%s:%d says %s, but %d skills ship" % (f.relative_to(root), i, tok, n))
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
)
    rc=$?
    [ "$rc" = "0" ] || { echo "$out"; return 1; }
}

# --- T190: the README's project-structure block names only paths that exist -

_readme_structure_paths() {
    # Prints every path the README's structure block names, one per line,
    # nested entries joined to their parent. Arguments: README path.
    python3 - "$1" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
block = re.search(r"## Project structure\n+```text\n(.*?)```", text, re.S)
if not block:
    sys.exit("no project-structure block found")
parent = ""
for line in block.group(1).splitlines()[1:]:
    m = re.match(r"^(?P<indent>[│ ]*)(?:├──|└──) (?P<path>\S+)", line)
    if not m:
        continue
    path = m.group("path")
    if m.group("indent"):
        path = parent + path
    else:
        parent = path if path.endswith("/") else ""
    print(path)
PY
}

test_T190() {
    # After the dsh distribution was retired, the block that draws the
    # repository still named seven directories that were gone. Nothing read
    # that block against the disk; this does, and it is derived, so it holds
    # for the next removal too.
    local missing
    missing=$(_readme_structure_paths "$REPO_ROOT/README.md" | while read -r p; do [ -e "$REPO_ROOT/$p" ] || echo "$p"; done)
    [ -z "$missing" ] || { echo "the README names paths that do not exist:"; echo "$missing" | sed 's/^/  /'; return 1; }
    [ "$(_readme_structure_paths "$REPO_ROOT/README.md" | wc -l | tr -d ' ')" -ge 8 ] || { echo "fewer than 8 paths parsed; the parser lost the block"; return 1; }
}

# ── T191–T193: the writing loop (experimental/writing-loop/) ──────────────────
# The engine is stdlib-only Python. Its tests build throwaway git repositories
# and fake transcripts; tests that read a real manuscript are kept outside this
# public repository and are not part of this suite.

test_T191() {
    # The engine's own tests pass, and at least one ran: "OK" over zero tests
    # would be a vacuous pass.
    local out
    out=$(cd experimental/writing-loop/engine/tests && PYTHONPATH="..:." python3 -m unittest -q 2>&1)
    echo "$out" | grep -qE '^Ran [1-9][0-9]* tests?' || { echo "$out" | tail -40; return 1; }
    echo "$out" | grep -q '^OK' || { echo "$out" | grep -E '^(ERROR|FAIL):' | head -40; echo "$out" | tail -40; return 1; }
    ! echo "$out" | grep -q 'skipped'
}

test_T192() {
    # Red check: each mutation breaks the engine in one known way and names the
    # test that must then fail. A mutation whose test stays green means that
    # test cannot see the fault it claims to guard.
    local out rc
    out=$(python3 experimental/writing-loop/engine/tests/redcheck.py 2>&1); rc=$?
    [ "$rc" -eq 0 ] || { echo "$out" | grep -E '没变红|基线就不通过|无法注入'; echo "$out" | tail -2; return 1; }
    echo "$out" | grep -qE '^\[[0-9.]+\] ' || return 1
}

_home_paths_under() {
    grep -rIlE '(/Users/[^/[:space:]"]+/|/home/[^/[:space:]"]+/)' "$1" 2>/dev/null
}

test_T193() {
    # experimental/ is a public surface. The public-content audit must cover it
    # and no file there may carry an absolute home-directory path. Both checks
    # are first shown able to fail on a planted residue.
    local tmp rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/experimental/x"
    printf 'owner = "%s%s"\n' "Hao" "rui" > "$tmp/experimental/x/a.py"
    printf 'root = "/Users/%s/work/"\n' "someone" > "$tmp/experimental/x/b.py"
    python3 scripts/audit-public-content.py --base-dir "$tmp" >/dev/null 2>&1; rc=$?
    local planted_path
    planted_path=$(_home_paths_under "$tmp/experimental")
    rm -rf "$tmp"
    [ "$rc" -eq 1 ] || return 1
    [ -n "$planted_path" ] || return 1
    [ -z "$(_home_paths_under experimental)" ]
}

# --- T256-T257: links between sentences ----------------------------------------
test_T256() {
    # A rewrite that only links a sentence to the one before it ("However,", "As a result,", ", in turn,") is not
    # flagged: the comma, the adverb, the opener and the extra words belong to the link. The link is reported as
    # links_added. A link that arrives with a real addition still leaves the addition flagged, and "Instead of"
    # opens a phrase, not a link.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\n' > "$tmp/pairs.tsv"
    printf 'a\tThe gauge reads the river level twice a day.\tHowever, the gauge reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'b\tThe gauge reads the river level twice a day.\tAs a result, the gauge reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'c\tThe gauge reads the river level twice a day.\tThe gauge, in turn, reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'd\tThe gauge reads the river level twice a day.\tFor example, the gauge, which the survey installed in spring, reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'e\tThe gauge reads the river level twice a day.\tInstead of the old float, the gauge reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'f\tSpecifically, the gauge reads the river level twice a day.\tThe gauge reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || return 1
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
by = {r['where']: r for r in d['sentences']}
for k in 'abcf':
    assert by[k]['flags'] == [], (k, by[k]['flags'])
assert by['a']['links_added'] == ['however'] and by['b']['links_added'] == ['as a result'], (by['a'], by['b'])
assert by['c']['links_added'] == ['in turn'] and by['f']['links_added'] == [], (by['c'], by['f'])
assert {'clause', 'comma'} <= set(by['d']['flags']) and by['d']['links_added'] == ['for example'], by['d']
assert by['e']['flags'] and by['e']['links_added'] == [], by['e']
assert d['links_added'] == {'as a result': 1, 'for example': 1, 'however': 1, 'in turn': 1}, d['links_added']
"
}

test_T257() {
    # The fingerprint counts sentences that open with a linking adverbial, as a share of sentences. Subordinators
    # (Although), "Instead of" and a time word without its comma (Recently installed) do not count; a link that needs
    # a comma counts only with it. (Enumerators such as First, counted since T276 as links of sequence, are not here.)
    local tmp none some
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
plain = "The gauge reads the river level twice a day at the north bridge. "
notlink = ["Recently installed gauges read the river level at the north bridge. ",
           "Although the float sticks, the gauge reads the level at the north bridge. ",
           "Instead of the float, the gauge reads the level at the north bridge. ",
           "Overall accuracy of the gauge stays high at the north bridge. "]
link = ["However, the gauge reads the river level at the north bridge. ",
        "For example, the gauge reads the river level at the north bridge. ",
        "Overall, the gauge reads the river level at the north bridge. ",
        "In addition, the gauge reads the river level at the north bridge. "]
(d / "none.txt").write_text((plain * 6 + "".join(notlink)) * 5, encoding="utf-8")
(d / "some.txt").write_text((plain * 6 + "".join(link)) * 5, encoding="utf-8")
PYEOF
    none=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/none.txt" --json 2>/dev/null \
        | python3 -c "import json,sys; print(json.load(sys.stdin)['metrics']['linking_opener_share']['value'])")
    some=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/some.txt" --json 2>/dev/null \
        | python3 -c "import json,sys; print(json.load(sys.stdin)['metrics']['linking_opener_share']['value'])")
    rm -rf "$tmp"
    python3 - "$none" "$some" <<'PYEOF'
import sys
none, some = float(sys.argv[1]), float(sys.argv[2])
assert none == 0.0, none
assert abs(some - 0.4) < 1e-9, some
PYEOF
}

test_T258() {
    # The range is min-max: a draft below all but one venue paper reads as inside it. Both prose audits also name the
    # metrics outside the baseline's 5th-95th percentile band ("edge"), apart from the outliers, and an edge does not
    # change the exit code. Twenty baseline documents whose semicolon and comma rates rise one step at a time; one
    # target below the lowest (outlier), one between the lowest and the band (edge), one in the middle (neither).
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
toks = iter("".join(c) for c in itertools.product("abcdefghij", repeat=4))
def doc(n, k):
    out = []
    for i in range(n):
        w = next(toks)
        out.append(("The %s stage scored the pool; so, it kept rank. " if i % (n // k) == 0 and i // (n // k) < k
                    else "The %s stage scored the pool and kept the rank. ") % w)
    return "".join(out)
for i in range(20):
    (d / "base" / ("paper%02d.txt" % i)).write_text(doc(200, 2 * (i + 1)))
(d / "outlier.txt").write_text(doc(400, 2))
(d / "edge.txt").write_text(doc(400, 5))
(d / "middle.txt").write_text(doc(200, 20))
PYEOF
    for t in outlier edge middle; do
        python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/$t.txt" --baseline "$tmp/base" \
            --json > "$tmp/$t.fp.json" 2>/dev/null
        python3 .claude/skills/audit/scripts/audit-prose-structure.py --target "$tmp/$t.txt" --baseline "$tmp/base" \
            --json > "$tmp/$t.st.json" 2>/dev/null
    done
    python3 - "$tmp" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
for script, key, flag in (("fp", "semicolon_per_1k", "outside_range"), ("st", "comma_per_100w", "outside")):
    r = {t: json.loads((d / ("%s.%s.json" % (t, script))).read_text()) for t in ("outlier", "edge", "middle")}
    m = {t: r[t]["metrics"][key] for t in r}
    assert m["outlier"][flag] and not m["outlier"]["edge"] and key in r["outlier"]["outliers"], (script, m["outlier"])
    assert key not in r["outlier"]["edge"], (script, r["outlier"]["edge"])
    assert not m["edge"][flag] and m["edge"]["edge"], (script, m["edge"])
    assert key in r["edge"]["edge"] and key not in r["edge"]["outliers"], (script, r["edge"])
    assert m["edge"]["value"] < m["edge"]["band_low"], (script, m["edge"])
    assert not m["middle"][flag] and not m["middle"]["edge"] and key not in r["middle"]["edge"], (script, m["middle"])
PYEOF
    local rc=$?
    rm -rf "$tmp"
    return $rc
}

# --- T268: paragraph openers ---------------------------------------------------------
test_T268() {
    # An author rejected an abstract and an introduction that led with figures after every sentence-level check had
    # passed them. audit-openers.py lists paragraphs whose first sentence carries a number or a formula (MATH in the
    # prose view) or opens on a table or figure; a year, a metric's name (Recall@10), a pointer (Section 3), a list
    # marker and a model's version (BLIP 2) are not figures. It points and does not judge: exit 1 with the list,
    # exit 2 when there is nothing to read.
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/draft/chapters" "$tmp/empty"
    cat > "$tmp/draft/chapters/01-intro.md" <<'MDEOF'
## Introduction

Readers who cannot read the source language need another way into a collection. A search system can offer one.

The pilot reached 37.5% accuracy on the held-out split, which is what motivated the rest of this study.

MATH of the queries return the target in first place, a share no other system reaches.

Table lists the corpora used here and the size of each.

In 2019 the archive opened its catalogue to outside readers, and the requests changed.

Recall@10 is the share of queries whose target appears among the first ten results.

As shown in Figure, the curve flattens after the fifth step.

We follow the protocol of Section 3 (e.g. the same splits), and report every run.

Across the three archives, Recall@ MATH rises as the candidate pool shrinks.

We compare BLIP 2 with two older captioners on the same corpus.

- a list item with 12 numbers 3 4
MDEOF
    out=$(python3 "$REPO_ROOT/scripts/audit-openers.py" --base-dir "$tmp/draft" --json 2>/dev/null)
    rc=$?
    [ "$rc" = "1" ] || { rm -rf "$tmp"; echo "expected exit 1 with findings, got $rc"; return 1; }
    python3 - "$out" <<'PYEOF2'
import json, sys
d = json.loads(sys.argv[1])
got = sorted((x["location"].rsplit(":", 1)[1], x["kind"]) for x in d["issues"])
want = sorted([("5", "number-opener"), ("7", "number-opener"), ("9", "float-opener"), ("15", "float-opener")])
assert got == want, got
assert d["paragraphs"] == 10, d["paragraphs"]
assert "首句带数字或公式 2 段" in d["summary_zh"] and "以图表开头 2 段" in d["summary_zh"], d["summary_zh"]
PYEOF2
    rc=$?
    if [ "$rc" = "0" ]; then
        python3 "$REPO_ROOT/scripts/audit-openers.py" --base-dir "$tmp/empty" --json >/dev/null 2>&1
        [ "$?" = "2" ] || { echo "expected exit 2 on a base-dir with no chapters"; rc=1; }
    fi
    rm -rf "$tmp"
    return $rc
}

test_T269() {
    # A number that ends a sentence is followed by the full stop. The
    # boundary after a number used to refuse any following "." so that
    # 0.45 would not be read inside 0.456; it also refused the full stop,
    # and every sentence-final number went unseen: a ledgered one was
    # reported as gone, an unledgered one was never listed. Only a "." that
    # starts more digits continues the number.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/sections" "$tmp/results"
    cat > "$tmp/sections/06_results.tex" <<'EOF'
\section{Results}
The first value is $0.123$ in the table. The second value is $0.456$.
The sample holds 27 plates. The count rose to 41.
A finer reading gives $0.7891$ for the third value.
EOF
    cat > "$tmp/results/summary.tex" <<'EOF'
first 0.123 and second 0.456.
third 0.789 and fourth 27.
EOF
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\n' > "$tmp/numbers.tsv"
    printf '0.123\t0.123\t-\tresults/summary.tex\tfirst 0.123\n' >> "$tmp/numbers.tsv"
    printf '0.456\t0.456\t-\tresults/summary.tex\tsecond 0.456\n' >> "$tmp/numbers.tsv"
    printf '0.789\t0.789\t-\tresults/summary.tex\tthird 0.789\n' >> "$tmp/numbers.tsv"
    printf '27\t27\t-\tresults/summary.tex\tfourth 27\n' >> "$tmp/numbers.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
got=sorted((f['kind'],f['number']) for f in d['findings'])
# 0.456 ends its sentence and is still reported; its locator ends a line of the artifact.
assert ('number-not-in-manuscript','0.456') not in got, got
assert ('locator-not-in-artifact','0.456') not in got, got
# 41 ends its sentence and has no row: it is listed.
assert ('unledgered-number','41') in got, got
# 0.789 is not read inside 0.7891, nor 0.789 inside the artifact's longer numbers.
assert ('number-not-in-manuscript','0.789') in got, got
assert ('unledgered-number','0.7891') in got, got
assert not [g for g in got if g[1] in ('0.123','27')], got
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T270() {
    # "We speculate", "the speculation", "a speculative reading" hedge a claim as "may" does, and the hedge rate
    # counted none of them. Every inflection counts; a word that only looks alike does not.
    local tmp out
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
hedged = ("We speculate that the gauge drifts. The team speculates about the bridge. They speculated twice. "
          "Speculating helps little. The speculation rests on two readings. Speculations differ. "
          "A speculative reading follows. It is read speculatively. ")
plain = "The gauge reads the river level twice a day at the north bridge. A spectacular flood came in spring. "
(d / "t.txt").write_text((hedged + plain * 4) * 5, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/t.txt" --json 2>/dev/null)
    rm -rf "$tmp"
    printf '%s' "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
words = d['target_words']
got = d['metrics']['hedge_per_1k']['value']
want = 1000.0 * 8 * 5 / words
assert abs(got - want) < 1e-9, (got, want, words)
"
}

test_T271() {
    # Word forms of one procedure share one sourced state. A study preregistered
    # with a citation in one paragraph, and called "the preregistration" in a
    # later one, was reported as uncited-method preregistration: the two forms
    # were separate entries, so the citation sourced only the form beside it.
    # A family with no citation anywhere is still reported, and once.
    local tmp out out2
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/cited" "$tmp/bare"
    cat > "$tmp/cited/main.tex" <<'TEXEOF'
\documentclass{article}
\begin{document}
The gauge protocol was preregistered before any reading was taken \citep{plan2020}.

The preregistration also fixed the stopping rule for the readings.
\end{document}
TEXEOF
    cat > "$tmp/bare/main.tex" <<'TEXEOF'
\documentclass{article}
\begin{document}
The gauge protocol was preregistered before any reading was taken.

The preregistration also fixed the stopping rule for the readings.
\end{document}
TEXEOF
    printf '@article{plan2020, author = {Plan, P.}, title = {A plan}, year = {2020}}\n' \
        | tee "$tmp/cited/references.bib" > "$tmp/bare/references.bib"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-positioning.py \
            --base-dir "$tmp/cited" --bib "$tmp/cited/references.bib" --json 2>/dev/null)
    out2=$(python3 .claude/skills/audit/scripts/audit-claim-positioning.py \
            --base-dir "$tmp/bare" --bib "$tmp/bare/references.bib" --json 2>/dev/null)
    rm -rf "$tmp"
    printf '%s\n%s\n' "$out" "$out2" | python3 -c "
import json, sys
raw = sys.stdin.read()
dec = json.JSONDecoder()
cited, end = dec.raw_decode(raw)
bare, _ = dec.raw_decode(raw[end:].lstrip())
meth = [i['detail'] for i in cited['issues'] if i['kind'] == 'uncited-method']
assert meth == [], 'a citation beside one form sources the other: %r' % meth
meth = [i['detail'] for i in bare['issues'] if i['kind'] == 'uncited-method']
assert len(meth) == 1 and meth[0].startswith('preregist'), \
    'an uncited family is reported once, not once per form: %r' % meth
"
}

test_T272() {
    # A number set as 4{,}120 reads as 4,120 on the page. The audits stripped the braces and kept the comma as a
    # word of its own ("4 , 120"), so every sentence with such a number was two words per number longer than the
    # same sentence typed 4,120, and the changed-sentence audit marked it long. \, \; \: \! are spaces, not marks.
    local tmp out out2
    python3 - <<'PYEOF' || return 1
import importlib.util, sys
spec = importlib.util.spec_from_file_location("fp", ".claude/skills/audit/scripts/audit-prose-fingerprint.py")
fp = importlib.util.module_from_spec(spec); sys.argv = ["x"]; spec.loader.exec_module(fp)
text = fp.strip_markup("\\begin{document}Of 4{,}120 gauges, 7\\,315 were read in a thin\\,space\\;while\\:waiting\\!now.\\end{document}", ".tex")
words = text.split()
assert "4,120" in words and "7315" in words, text
assert text.count(",") == 2 and ";" not in text and ":" not in text and "!" not in text, text
PYEOF
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base" "$tmp/cur" "$tmp/cur_b"
    printf 'The survey covers more bridges than most of the counties.\n' > "$tmp/base/a.tex"
    printf 'The survey covers more bridges than all but 3 of the counties, at 4{,}120 or 4{,}385 by 1{,}906.\n' > "$tmp/cur/a.tex"
    printf 'The survey covers more bridges than all but 3 of the counties, at 4,120 or 4,385 by 1,906.\n' > "$tmp/cur_b/a.tex"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/cur" --base "$tmp/base" --json 2>&1)
    out2=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/cur_b" --base "$tmp/base" --json 2>&1)
    rm -rf "$tmp"
    printf '%s\n%s\n' "$out" "$out2" | python3 -c "
import json, sys
raw = sys.stdin.read()
dec = json.JSONDecoder()
braced, end = dec.raw_decode(raw)
plain, _ = dec.raw_decode(raw[end:].lstrip())
b, p = braced['sentences'][0], plain['sentences'][0]
assert '4,120 or 4,385 by 1,906' in b['new'], b['new']
assert b['features_new'] == p['features_new'], (b['features_new'], p['features_new'])
assert b['flags'] == p['flags'], (b['flags'], p['flags'])
"
}

test_T273() {
    # The comma in 4,120 groups digits; the reader does not pause on it. Counted as a comma, a revision that adds
    # three sizes was flagged for added commas although it has fewer than the sentence it replaced. A comma between a number and the next
    # (0.5,0.7) or before a year that is not a digit group (2019,2020) is still one.
    local tmp out
    python3 - <<'PYEOF' || return 1
import importlib.util, sys
spec = importlib.util.spec_from_file_location("sc", ".claude/skills/audit/scripts/audit-sentence-changes.py")
sc = importlib.util.module_from_spec(spec); sys.argv = ["x"]; spec.loader.exec_module(sc)
got = sc.features("Of 4,120 gauges, 7,315,000 were read, 0.5,0.7 and 2019,2020.")["commas"]
assert got == 4, got
PYEOF
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base" "$tmp/cur"
    printf 'The survey, it seems, covers more bridges than most of the counties.\n' > "$tmp/base/a.tex"
    printf 'The survey covers more bridges than all but 3 of the counties, at 4{,}120 or 4{,}385 by 1{,}906.\n' > "$tmp/cur/a.tex"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/cur" --base "$tmp/base" --json 2>&1)
    rm -rf "$tmp"
    printf '%s' "$out" | python3 -c "
import json, sys
s = json.load(sys.stdin)['sentences'][0]
assert s['features_new']['commas'] == 1, s['features_new']
assert 'comma' not in s['flags'], s['flags']
"
}

# --- T276-T279: the finding ledger -------------------------------------------
# Simulated reviews found problems that were then not fixed before submission:
# a finding was read, agreed with, and left in a report nobody went back to.
# The ledger gives each finding one row, from the reviewer who raised it to the
# commit that fixed it and a different reviewer who read the fixed version.
finding_ledger_fixture() {
    # $1 = dir. A git repo with a fix commit and a later commit a recheck read,
    # and a ledger with one closed row and one rejected row. Prints nothing.
    local d="$1" fix later
    git -C "$d" init -q || return 1
    git -C "$d" config user.email t@example.invalid
    git -C "$d" config user.name t
    printf 'first\n' > "$d/ms.md"; git -C "$d" add ms.md; git -C "$d" commit -qm base
    printf 'fixed\n' > "$d/ms.md"; git -C "$d" commit -qam fix
    fix=$(git -C "$d" rev-parse HEAD)
    printf 'fixed and more\n' > "$d/ms.md"; git -C "$d" commit -qam later
    later=$(git -C "$d" rev-parse HEAD)
    {
        printf 'id\tmode\traised_by\tlocation\tfinding\tchecked\tfix\trecheck_by\trecheck_at\trecheck_result\tnote\tasks\tfix_kind\tfixed_at\n'
        printf 'F1\tcleanroom\tr1/R2\tms.md:1\tThe rule is loosened between two sections.\ttrue\t%s\tr2/R3\t%s\tfixed\t-\tcorrect\ttext\tms.md:1\n' "$fix" "$later"
        printf 'F2\tcross\tpeer-a\tms.md:1\tThe date is a day late.\tfalse\t-\t-\t-\t-\tThe record has it a day early; the reviewer reversed it.\tcorrect\t-\t-\n'
    } > "$d/ledger.tsv"
}

test_T276() {
    # A ledger whose rows are all closed passes. Then one row that a reviewer
    # raised and the author agreed with, with no fix, is planted: the check has
    # to go red and name it. A ledger check that stays green here is the thing
    # this exists to replace.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    finding_ledger_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --json 2>&1)
    status=$?
    [ "$status" = "0" ] || { rm -rf "$tmp"; echo "closed ledger: expected exit 0, got $status: $out"; return 1; }
    printf 'F3\tcleanroom\tr1/R1\tms.md:1\tThe blinding sentence was changed.\ttrue\t-\t-\t-\t-\t-\tclarify\t-\t-\n' >> "$tmp/ledger.tsv"
    out=$(python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
st={r['id']: r['state'] for r in d['rows']}
assert st == {'F1': 'closed', 'F2': 'closed-rejected', 'F3': 'open-no-fix'}, st
assert d['open'] == ['F3'], d['open']
" || return 1
    [ "$status" = "1" ] || { echo "planted open row: expected exit 1, got $status"; return 1; }
}

test_T277() {
    # Closing needs a different reviewer who read a version that contains the
    # fix. A recheck by the reviewer who raised it, or of a packet built before
    # the fix commit, closes nothing.
    local tmp out status base
    tmp=$(mktemp -d) || return 1
    finding_ledger_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    base=$(git -C "$tmp" rev-list --max-parents=0 HEAD)
    python3 - "$tmp/ledger.tsv" "$base" <<'PY'
import sys
p, base = sys.argv[1], sys.argv[2]
lines = open(p).read().splitlines()
f1 = lines[1].split("\t")
same = list(f1); same[0] = "F4"; same[7] = same[2]                 # rechecked by the reviewer who raised it
early = list(f1); early[0] = "F5"; early[8] = base                  # rechecked on a version before the fix
open(p, "w").write("\n".join(lines + ["\t".join(same), "\t".join(early)]) + "\n")
PY
    out=$(python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
st={r['id']: r['state'] for r in d['rows']}
assert st['F1'] == 'closed', st
assert st['F4'] == 'recheck-by-same-reviewer', st
assert st['F5'] == 'recheck-before-fix', st
assert set(d['open']) == {'F4', 'F5'}, d['open']
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T278() {
    # A fix commit that is not in the repository, a rejection with no reason,
    # a finding nobody has checked against the original, and a recheck that
    # found it not fixed: each stays open.
    local tmp out status fix later
    tmp=$(mktemp -d) || return 1
    finding_ledger_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    fix=$(git -C "$tmp" rev-parse HEAD~1); later=$(git -C "$tmp" rev-parse HEAD)
    {
        printf 'F6\tcleanroom\tr1/R1\tms.md:1\tA number does not add up.\ttrue\t0123456789abcdef0123456789abcdef01234567\tr2/R2\t%s\tfixed\t-\tcorrect\ttext\tms.md:1\n' "$later"
        printf 'F7\tcleanroom\tr1/R4\tms.md:1\tThe table is mislabelled.\tfalse\t-\t-\t-\t-\t-\tcorrect\t-\t-\n'
        printf 'F8\tcross\tpeer-b\tms.md:1\tThe protocol disagrees with the design.\tunchecked\t-\t-\t-\t-\t-\tnarrow\t-\t-\n'
        printf 'F9\tcleanroom\tr1/R3\tms.md:1\tThe interval is reported against the rule.\ttrue\t%s\tr2/R1\t%s\tnot-fixed\t-\tcorrect\ttext\tms.md:1\n' "$fix" "$later"
    } >> "$tmp/ledger.tsv"
    out=$(python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
st={r['id']: r['state'] for r in d['rows']}
assert st['F6'] == 'fix-commit-missing', st
assert st['F7'] == 'rejected-without-reason', st
assert st['F8'] == 'open-unchecked', st
assert st['F9'] == 'open-recheck-failed', st
assert set(d['open']) == {'F6', 'F7', 'F8', 'F9'}, d['open']
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T279() {
    # Clean-room and cross-review findings carry different weight and are
    # counted apart; a mode that is neither is an error. A ledger with no rows
    # says nothing was logged and exits 2, not 0.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    finding_ledger_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --json 2>&1)
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['by_mode'] == {'cleanroom': {'rows': 1, 'open': 0}, 'cross': {'rows': 1, 'open': 0}}, d['by_mode']
" || { rm -rf "$tmp"; return 1; }
    printf 'F10\tagy-chat\tpeer-c\tms.md:1\tSomething.\tunchecked\t-\t-\t-\t-\t-\tcorrect\t-\t-\n' >> "$tmp/ledger.tsv"
    out=$(python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --json 2>&1)
    status=$?
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
st={r['id']: r['state'] for r in d['rows']}
assert st['F10'] == 'mode-unknown', st
" || { rm -rf "$tmp"; return 1; }
    [ "$status" = "1" ] || { rm -rf "$tmp"; echo "unknown mode: expected exit 1, got $status"; return 1; }
    head -1 "$tmp/ledger.tsv" > "$tmp/empty.tsv"
    python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/empty.tsv" --repo "$tmp" >/dev/null 2>&1
    status=$?
    rm -rf "$tmp"
    [ "$status" = "2" ] || { echo "empty ledger: expected exit 2, got $status"; return 1; }
}

test_T281() {
    # Closing a finding records three things: the fix, where the fixed text is
    # (fixed_at, found in the version the recheck read), and a different
    # reviewer's recheck. A finding answered by stating a limitation is closed
    # too, but counted apart, so "all closed" cannot hide how many were closed
    # by conceding them. What the finding asks (asks) must be a known word.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    finding_ledger_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp/ledger.tsv" <<'PY'
import sys
p = sys.argv[1]
lines = open(p).read().splitlines()
f1 = lines[1].split("\t")
lim = list(f1); lim[0] = "F11"; lim[12] = "limitation"                 # closed by stating a limitation
noplace = list(f1); noplace[0] = "F12"; noplace[13] = "-"             # no place for the fixed text
gone = list(f1); gone[0] = "F13"; gone[13] = "ms.md:40"               # a line the rechecked version does not have
nofile = list(f1); nofile[0] = "F14"; nofile[13] = "other.md:1"       # a file the rechecked version does not have
asks = list(f1); asks[0] = "F15"; asks[11] = "tighten"                 # not a word of the asks vocabulary
kind = list(f1); kind[0] = "F16"; kind[12] = "rewrite"                 # not a word of the fix_kind vocabulary
open(p, "w").write("\n".join(lines + ["\t".join(r) for r in (lim, noplace, gone, nofile, asks, kind)]) + "\n")
PY
    out=$(python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
st={r['id']: r['state'] for r in d['rows']}
assert st['F1'] == 'closed', st
assert st['F11'] == 'closed-as-limitation', st
assert st['F12'] == 'open-no-place', st
assert st['F13'] == 'fixed-at-missing', st
assert st['F14'] == 'fixed-at-missing', st
assert st['F15'] == 'asks-unknown', st
assert st['F16'] == 'fix-kind-unknown', st
assert d['closed_as_limitation'] == ['F11'], d.get('closed_as_limitation')
assert set(d['open']) == {'F12', 'F13', 'F14', 'F15', 'F16'}, d['open']
" || { echo "$out" | head -30; return 1; }
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T282() {
    # Before submission (--strict) a row still open passes only when the author
    # said so: its note carries 作者点头：uuid <id> and that message is in the
    # session transcripts. Without --strict the same row stays open. A uuid not
    # on record, one that is a tool's output, or no transcripts to look in, is
    # not an approval.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    finding_ledger_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    mkdir -p "$tmp/tx/proj"
    printf '{"type":"user","uuid":"5f0c2a1e-9b7d-4c3e-8a21-6d4f0e9b1c77","origin":{"kind":"human"},"message":{"role":"user","content":"F17 留着，投"}}\n' > "$tmp/tx/proj/s1.jsonl"
    # a tool's output is a "type":"user" record as well, and is nobody's approval
    printf '{"type":"user","uuid":"7e1d3b2f-0000-4c3e-8a21-6d4f0e9b1c77","toolUseResult":{"stdout":"ok"},"message":{"role":"user","content":[{"type":"tool_result","content":"ok"}]}}\n' >> "$tmp/tx/proj/s1.jsonl"
    printf 'F17\tcleanroom\tr1/R5\tms.md:1\tThe sample is small.\ttrue\t-\t-\t-\t-\t作者点头：uuid 5f0c2a1e-9b7d-4c3e-8a21-6d4f0e9b1c77\tnarrow\t-\t-\n' >> "$tmp/ledger.tsv"
    python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" >/dev/null 2>&1
    status=$?
    [ "$status" = "1" ] || { rm -rf "$tmp"; echo "not strict: an approved open row is still open, expected 1, got $status"; return 1; }
    out=$(python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --strict --transcripts "$tmp/tx" --json 2>&1)
    status=$?
    [ "$status" = "0" ] || { rm -rf "$tmp"; echo "strict with the approval on record: expected 0, got $status: $out"; return 1; }
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['open'] == ['F17'], d['open']
assert d['author_approved'] == ['F17'], d.get('author_approved')
assert d['strict'] is True, d
" || { rm -rf "$tmp"; return 1; }
    sed -i.bak 's/5f0c2a1e-9b7d-4c3e-8a21-6d4f0e9b1c77\tnarrow/5f0c2a1e-0000-4c3e-8a21-6d4f0e9b1c77\tnarrow/' "$tmp/ledger.tsv"
    python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --strict --transcripts "$tmp/tx" >/dev/null 2>&1
    status=$?
    [ "$status" = "1" ] || { rm -rf "$tmp"; echo "strict, uuid not on record: expected 1, got $status"; return 1; }
    sed -i.bak 's/5f0c2a1e-0000-4c3e-8a21-6d4f0e9b1c77\tnarrow/7e1d3b2f-0000-4c3e-8a21-6d4f0e9b1c77\tnarrow/' "$tmp/ledger.tsv"
    python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --strict --transcripts "$tmp/tx" >/dev/null 2>&1
    status=$?
    [ "$status" = "1" ] || { rm -rf "$tmp"; echo "strict, the uuid of a tool's output: expected 1, got $status"; return 1; }
    python3 .claude/skills/review/scripts/audit-finding-ledger.py --ledger "$tmp/ledger.tsv" --repo "$tmp" --strict >/dev/null 2>&1
    status=$?
    rm -rf "$tmp"
    [ "$status" = "2" ] || { echo "strict with no transcripts: expected 2, got $status"; return 1; }
}

test_T283() {
    # The whole-paper gate reads the finding ledger. On 2026-11-17 a proposal declared it broadened one of a paper's
    # findings while an open review finding asked to narrow the claims, and it passed the gate. With --ledger:
    # a proposal says which findings it answers (回答的指认 · Answers); an open finding where the change lands
    # (--changed) is either answered or said not to be, with a reason; a positioning change says its direction; a
    # direction against an open finding is refused outright, wherever that finding sits; a closed finding asks nothing
    # of later changes; and a proposal with no --ledger is read as before.
    python3 - ".claude/skills/audit/scripts/audit-whole-paper.py" <<'PYEOF'
import json, pathlib, subprocess, sys, tempfile, shutil
S = sys.argv[1]
d = pathlib.Path(tempfile.mkdtemp())
def git(*a):
    subprocess.run(["git", "-C", str(d), *a], check=True, capture_output=True)
(d / "ms").mkdir()
ms = r"""\title{Wells That Run Dry: A County Survey}
\begin{abstract}
We survey dry wells across one county and find that shallow wells failed on 12\% of nights.
\end{abstract}
\section{Introduction}
Farmers in the county rely on shallow wells, and a dry night costs a harvest.
\section{Related work}
Earlier surveys counted wells but did not record which nights they failed \cite{smith2020}.
\section{Method}
We ask whether well depth predicts failure. We logged every pump nightly for two seasons.
\section{Results}
Shallow wells failed on 12\% of nights. Deep wells failed on 2\% of nights.
\section{Conclusion}
Depth predicts failure in this county. We did not test other counties.
"""
(d / "ms" / "main.tex").write_text(ms)
(d / "ms" / "supp.tex").write_text("The survey log lists every pump by night.\n")
(d / "refs.bib").write_text("@article{smith2020,\n title={Wells},\n}\n")
(d / "results").mkdir(); (d / "data").mkdir()
for f in ("results/shallow.json", "results/deep.json", "data/wells.csv"):
    (d / f).write_text("x\n")
git("init", "-q"); git("config", "user.email", "t@example.invalid"); git("config", "user.name", "t")
git("add", "-A"); git("commit", "-qm", "base")
(d / "ms" / "main.tex").write_text(ms.replace("two seasons.", "two full seasons."))
git("commit", "-qam", "fix"); fix = subprocess.run(["git", "-C", str(d), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
git("commit", "-q", "--allow-empty", "-m", "later"); later = subprocess.run(["git", "-C", str(d), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
(d / "ms" / "main.tex").write_text(ms.replace("two seasons.", "two full seasons."))
HEAD = "id\tmode\traised_by\tlocation\tfinding\tchecked\tfix\trecheck_by\trecheck_at\trecheck_result\tnote\tasks\tfix_kind\tfixed_at\n"
def ledger(*rows):
    (d / "ledger.tsv").write_text(HEAD + "".join("\t".join(r) + "\n" for r in rows))
NARROW = ["F3", "cleanroom", "r4/R1", "ms/main.tex:14", "Depth is claimed to predict failure everywhere; narrow it to this county.",
          "true", "-", "-", "-", "-", "-", "narrow", "-", "-"]
CORRECT = ["F4", "cross", "peer-a", "main.tex:11", "The night counts are off by one.", "unchecked", "-", "-", "-", "-", "-",
           "correct", "-", "-"]
CLOSED_NARROW = ["F5", "cleanroom", "r1/R2", "main.tex:10", "Narrow the method claim.", "true", fix, "r2/R3", later, "fixed", "-",
                 "narrow", "text", "ms/main.tex:10"]
OTHER_FILE = ["F6", "cleanroom", "r1/R1", "ms/supp.tex:1", "The log is not described.", "unchecked", "-", "-", "-", "-", "-",
              "add", "-", "-"]

good = r"""# Proposal

## 全文一致性 · Whole-paper consistency

读的版本 · Read at: main.tex at commit abc1234
改动位置 · Changes at: abstract (claim sentence)
定位改动 · Positioning change: 是 / yes（收窄：只说这个县）
方向 · Direction: narrow
回答的指认 · Answers: F3
读过的数据 · Data read: data/wells.csv, results/shallow.json

### 对过的地方 · Checked against

| 位置 · Place | 现在的原文 · Current text | 这处改动后 · After this change | 出处 · Source |
|---|---|---|---|
| title | "Wells That Run Dry: A County Survey" | consistent |
| abstract | "shallow wells failed on 12\% of nights" | consistent |
| intro-first | "Farmers in the county rely on shallow wells" | consistent |
| related-work | "Earlier surveys counted wells but did not record which nights" | consistent |
| method-question | "We ask whether well depth predicts failure." | consistent |
| method-design | "We logged every pump nightly for two full seasons." | consistent |
| result:Shallow wells | "Shallow wells failed on 12% of nights." | consistent | results/shallow.json |
| result:Deep wells | "Deep wells failed on 2\% of nights." | consistent | results/deep.json |
| conclusion-first | "Depth predicts failure in this county." | consistent |
| conclusion-last | "We did not test other counties." | consistent |
| supplement | "The survey log lists every pump" | consistent |

### 对全文定位的影响 · Effect on positioning

Before: depth predicts failure, said without a place. After: in this county only.

### 要跟着改的 · Must change with it

- 无 · none

### 最接近的先例 · Closest precedent

先例 · Precedent: \cite{smith2020}
差别 · Difference: they counted wells; we record which nights each failed.
"""
broad = (good.replace("是 / yes（收窄：只说这个县）", "是 / yes（扩：从这个县扩到四个县）")
             .replace("方向 · Direction: narrow", "方向 · Direction: broaden").replace("Answers: F3", "Answers: 无"))
def run(text, *extra, use_ledger=True):
    f = d / "p.md"; f.write_text(text)
    args = ["--manuscript", str(d / "ms"), "--bib", str(d / "refs.bib"), "--root", str(d)]
    if use_ledger:
        args += ["--ledger", str(d / "ledger.tsv")]
    r = subprocess.run([sys.executable, S, "--proposal", str(f), "--json", *args, *extra], capture_output=True, text=True)
    try:
        rep = json.loads(r.stdout)["proposals"][0]
    except ValueError:
        raise AssertionError((r.returncode, r.stdout[-400:], r.stderr[-800:]))
    return r.returncode, [x["kind"] for x in rep["findings"]], rep

ledger(NARROW, CLOSED_NARROW)
code, kinds, rep = run(good, "--changed", "ms/main.tex")
assert (code, kinds) == (0, []), (code, kinds, rep["findings"])
# the case this was written for: an open finding asks to narrow, the proposal broadens
code, kinds, rep = run(broad, "--changed", "ms/main.tex")
assert code == 1 and "direction-against-finding" in kinds, (code, kinds)
detail = next(x["detail"] for x in rep["findings"] if x["kind"] == "direction-against-finding")
assert "F3" in detail and "F5" not in detail, detail   # F5 asked to narrow too, but it is closed
# wherever the finding sits: the same refusal with no --changed at all
code, kinds, _ = run(broad)
assert "direction-against-finding" in kinds, kinds
# a finding that asks to broaden is not in the way of narrowing
ledger(NARROW[:11] + ["broaden", "-", "-"])
code, kinds, _ = run(good.replace("Answers: F3", "Answers: 无"), "--changed", "ms/main.tex")
assert "direction-against-finding" in kinds, kinds
ledger(NARROW)
# a positioning change says its direction; and the direction must agree with the positioning line's own words
code, kinds, _ = run(good.replace("方向 · Direction: narrow\n", ""))
assert kinds == ["direction-missing"], kinds
code, kinds, _ = run(broad.replace("Direction: broaden", "Direction: neither"))
assert "direction-inconsistent" in kinds, kinds
code, kinds, _ = run(good.replace("（收窄：只说这个县）", "（不扩，只说这个县）"))
assert kinds == [], kinds   # 不扩 is not a broadening
# each open finding where the change lands is judged: answered, or not answered with a reason
ledger(NARROW, CORRECT, OTHER_FILE)
code, kinds, rep = run(good, "--changed", "ms/main.tex")
assert kinds == ["finding-unjudged"], kinds
assert "F4" in rep["findings"][0]["detail"] and "F6" not in rep["findings"][0]["detail"], rep["findings"]
ok = good.replace("回答的指认 · Answers: F3\n", "回答的指认 · Answers: F3\n不回答的 · Not answered: F4：这次只改摘要，夜数在结果节，下一份提案改\n")
code, kinds, _ = run(ok, "--changed", "ms/main.tex")
assert (code, kinds) == (0, []), kinds
code, kinds, _ = run(ok.replace("F4：这次只改摘要，夜数在结果节，下一份提案改", "F4"), "--changed", "ms/main.tex")
assert kinds == ["not-answered-unexplained"], kinds
# with no --changed the per-place judgement cannot be made, and the report says so
r = subprocess.run([sys.executable, S, "--proposal", str(d / "p.md"), "--ledger", str(d / "ledger.tsv"), "--root", str(d)],
                   capture_output=True, text=True)
assert "not checked: which open findings sit where this change lands" in r.stdout, r.stdout[-600:]
# a finding the proposal answers must be in the ledger; and with a ledger, Answers is required
code, kinds, _ = run(good.replace("Answers: F3", "Answers: F3, F9"), "--changed", "ms/supp.tex")
assert "answers-unknown" in kinds, kinds
code, kinds, _ = run(good.replace("回答的指认 · Answers: F3\n", ""), "--changed", "ms/supp.tex")
assert "answers-missing" in kinds, kinds
# no ledger: read as before, the new lines are not required
code, kinds, _ = run(good.replace("回答的指认 · Answers: F3\n", "").replace("方向 · Direction: narrow\n", ""), use_ledger=False)
assert (code, kinds) == (0, []), kinds
# a ledger the gate was told to read and cannot is nothing to examine, not a pass
r = subprocess.run([sys.executable, S, "--proposal", str(d / "p.md"), "--ledger", str(d / "none.tsv"), "--root", str(d)],
                   capture_output=True, text=True)
assert r.returncode == 2, (r.returncode, r.stdout, r.stderr)
shutil.rmtree(d)
PYEOF
}

test_T275() {
    # A pairs cell is one line of a TSV. A bare % in it was read as a LaTeX comment, so the rest of the cell was cut,
    # and a rewrite whose change came after a percentage reported "no sentence changed". In a cell a bare % is a
    # percent sign, plain or beside markup; the loop itself writes cells as prose with the draft's \% already turned
    # into " %". A comment in a .tex draft read with --target/--base is still not prose.
    local tmp out code out2 code2
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base" "$tmp/draft"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
rows = [
    ("a", "Dry wells rose from 31% to 47% over the survey.",
          "Dry wells rose from 31% to 47% over the survey, which the county ran twice; most were shallow."),
    ("b", "The pumps at \\emph{North Ford} failed on 12% of nights.",
          "The pumps at \\emph{North Ford} failed on 12% of nights, although the crew checked them daily."),
    ("c", "Dry wells rose from 31 % to 47 % over the survey.",
          "Dry wells rose from 31 % to 47 % over the survey: the county ran it twice."),
]
(d / "pairs.tsv").write_text("id\told\tnew\n" + "".join("%s\t%s\t%s\n" % r for r in rows))
base = "The pump ran all night. % check the log\nThe crew left at dawn.\n"
(d / "base" / "ch.tex").write_text(base)
(d / "draft" / "ch.tex").write_text(base.replace("% check the log", "% check the log, which the night shift kept; ask twice"))
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    out2=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/draft" --base "$tmp/base" --json 2>/dev/null)
    code2=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || { echo "pairs: exit $code, expected 1 (flagged)"; echo "$out" | head -20; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
got = {r['where']: r for r in d['sentences']}
assert d['changed'] == 3, (d['changed'], sorted(got))
assert 'shallow' in got['a']['new'] and '47%' in got['a']['new'], got['a']['new']
assert {'semicolon', 'clause'} <= set(got['a']['flags']), got['a']['flags']
assert 'daily' in got['b']['new'] and 'emph' not in got['b']['new'], got['b']['new']
assert 'clause' in got['b']['flags'], got['b']['flags']
assert 'colon' in got['c']['flags'], got['c']['flags']
" || return 1
    [ "$code2" -eq 0 ] || { echo "target/base: exit $code2, expected 0 (the change is inside a comment)"; echo "$out2" | head -20; return 1; }
    echo "$out2" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['changed'] == 0, [(r['where'], r['new']) for r in d['sentences']]
"
}

# --- T284-T290: Chinese input to the sentence audits -------------------------------
# Chinese prose has no spaces between words and ends its sentences with 。！？. Read as English, a Chinese sentence was
# one "word", below the three-word floor, so the old side of a rewrite vanished and the rewrite was judged as an
# addition (36 of 40 changed sentences on one real round), and ，、：；（）—— were not punctuation at all.
test_T284() {
    # A revision that adds a 由于 clause and two commas is a revision: longer by its characters, with the clause, the
    # commas and the subordinate opener named. Lengths are in characters.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\n' > "$tmp/pairs.tsv"
    printf 'a\t研究团队在三个村落记录了口述史。\t由于经费有限，研究团队在三个村落记录了口述史，并整理了全部录音。\n' >> "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || { echo "exit $code, expected 1 (flagged)"; return 1; }
    printf '%s' "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
r = d['sentences'][0]
assert r['kind'] == 'revised', r['kind']
assert (r['features_old']['words'], r['features_new']['words']) == (15, 29), (r['features_old'], r['features_new'])
assert (r['features_old']['commas'], r['features_new']['commas']) == (0, 2), r['features_new']
assert {'longer', 'comma', 'clause', 'opener'} <= set(r['flags']), r['flags']
assert r['added']['clauses'] == ['由于'], r['added']
assert d.get('language') == 'zh', d.get('language')
"
}

test_T285() {
    # A rewrite that only swaps one term for another is a revision with nothing flagged: one character longer is not
    # longer, and no punctuation, clause or modifier was added.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\n' > "$tmp/pairs.tsv"
    printf 'b\t该项目使用三维扫描记录了庙宇壁画的颜色。\t该项目使用多光谱成像记录了庙宇壁画的颜色。\n' >> "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 0 ] || { echo "exit $code, expected 0 (nothing flagged)"; return 1; }
    printf '%s' "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
r = d['sentences'][0]
assert r['kind'] == 'revised' and r['flags'] == [], (r['kind'], r['flags'])
assert (r['features_old']['words'], r['features_new']['words']) == (19, 20), (r['features_old'], r['features_new'])
"
}

test_T286() {
    # An added sentence with a full-width colon and semicolon is flagged for both, and the report's limits line says
    # what the Chinese reading measures, that its lists are word lists and that its thresholds are uncalibrated.
    local tmp out code text
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\n' > "$tmp/pairs.tsv"
    printf 'c\t\t调查覆盖两类遗产：一类是传统技艺；另一类是口头传统。\n' >> "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    text=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" 2>/dev/null)
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || { echo "exit $code, expected 1 (flagged)"; return 1; }
    printf '%s' "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
r = d['sentences'][0]
assert r['kind'] == 'added', r['kind']
assert (r['features_new']['colons'], r['features_new']['semicolons']) == (1, 1), r['features_new']
assert {'colon', 'semicolon'} <= set(r['flags']), r['flags']
assert 'Chinese input' in d['limits'] and 'uncalibrated' in d['limits'] and 'not by a word segmenter or a parser' in d['limits'], d['limits']
" || return 1
    grep -q "^Chinese input" <<<"$text" || { echo "the printed limits line does not name Chinese input"; return 1; }
    grep -q "chars 50" <<<"$text" || { echo "the default ceiling is not given in characters"; return 1; }
}

test_T287() {
    # A three-sentence paragraph whose middle sentence is split in two, read as a draft against its base: three
    # sentences before, four after, and one change, a split of one old sentence into two pieces.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base" "$tmp/cur"
    printf '研究团队在三个村落记录了口述史。访谈对象包括手艺人、学徒和地方文化干部，访谈在2023年夏季完成并全部转写。所有录音都存入了县档案馆。\n' > "$tmp/base/ch.md"
    printf '研究团队在三个村落记录了口述史。访谈对象包括手艺人、学徒和地方文化干部。访谈在2023年夏季完成并全部转写。所有录音都存入了县档案馆。\n' > "$tmp/cur/ch.md"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/cur" --base "$tmp/base" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 0 ] || { echo "exit $code, expected 0 (a split that adds nothing)"; echo "$out" | head -20; return 1; }
    printf '%s' "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
c = d['compared']
assert (c['base_sentences'], c['target_sentences']) == (3, 4), c
assert (c['changed'], c['split'], c['removed']) == (1, 1, 0), c
r = d['sentences'][0]
assert r['kind'] == 'split' and r['pieces'] == 2 and r['olds'] == 1, r
assert r['flags'] == [], r['flags']
"
}

test_T288() {
    # Sentences end at 。！？ with any closing quotation mark after them; a terminator inside a bracket that goes on
    # does not end one; numeric citation markers are not the sentence's punctuation; an unbalanced quotation mark does
    # not fuse the rest of the paragraph.
    python3 - <<'PYEOF'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("sc", ".claude/skills/audit/scripts/audit-sentence-changes.py")
sc = importlib.util.module_from_spec(spec); sys.argv = ["x"]; spec.loader.exec_module(sc)
sc.FP = sc.fingerprint()
text = ("已有研究把这种做法称为“活态传承”^［9, 10］^。有学者认为：“技艺离开社区就会失传。”"
        "这一判断（见表3。下同）影响了后来的政策。")
got = sc.sentences(text)
assert got == ["已有研究把这种做法称为“活态传承”。", "有学者认为：“技艺离开社区就会失传。”",
               "这一判断（见表3。下同）影响了后来的政策。"], got
f = sc.features(got[0])
assert (f["commas"], f["parentheses"], f["words"]) == (0, 0, 15), f
got = sc.sentences("他说“第一句没有收尾。第二句在这里。第三句也在这里。")
assert len(got) == 3, got
PYEOF
}

test_T289() {
    # The structure audit reads a Chinese draft against Chinese documents: rates per 100 characters, clauses per
    # Chinese comma, the longest run without punctuation, and its limits. A draft that opens every sentence with a
    # condition is outside a plain baseline; against an English baseline it is refused, not compared.
    local tmp out code err
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/zh" "$tmp/en"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
plain = ("这座桥承载两条车道，桥面在春季更换过。工程师测量了每一跨的荷载，并每周记录读数。调查覆盖全县四十座桥梁。"
         "每份报告都写明检查员、日期和读数所用的仪表。")
cond = ("如果跨度较长且交通繁忙，荷载就会上升。当桥面潮湿时，仪表读数偏高。如果读数偏高，检查员就会复查。"
        "由于季节不同，读数是否稳定也不同。")
english = ("The bridge carries two lanes over the river, and the deck was replaced in the spring. Engineers measured "
           "the load on each span, and they logged the readings every week. The survey covers forty bridges in the "
           "county. Each report names the inspector, the date and the gauge that was read. ")
for i in range(20):
    (d / "zh" / ("paper%02d.txt" % i)).write_text((plain * 12).replace("四十", "四十%d" % i), encoding="utf-8")
    (d / "en" / ("paper%02d.txt" % i)).write_text(english * 12, encoding="utf-8")
(d / "draft.txt").write_text(cond * 10, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-structure.py --target "$tmp/draft.txt" --baseline "$tmp/zh" --json 2>/dev/null)
    code=$?
    err=$(python3 .claude/skills/audit/scripts/audit-prose-structure.py --target "$tmp/draft.txt" --baseline "$tmp/en" 2>&1 >/dev/null)
    local code2=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || { echo "Chinese baseline: exit $code, expected 1"; return 1; }
    printf '%s' "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['language'] == 'zh' and d['baseline_documents'] == 20, (d.get('language'), d['baseline_documents'])
assert d['target_sentences'] == 40, d['target_sentences']
assert 'opens_with_sub' in d['outliers'] and 'sub_per_100c' in d['outliers'], d['outliers']
m = d['metrics']
assert m['opens_with_sub']['value'] == 1.0 and m['opens_with_sub']['max'] == 0.0, m['opens_with_sub']
assert m['unpunct_run_max']['value'] == 11 and m['unpunct_run_max']['max'] == 12, m['unpunct_run_max']
assert 'sub_per_100w' not in m and 'uncalibrated' in d['limits'], sorted(m)
"  || return 1
    [ "$code2" -eq 2 ] || { echo "English baseline: exit $code2, expected 2"; return 1; }
    grep -q "Chinese" <<<"$err" || { echo "the refusal does not say a Chinese draft needs a Chinese baseline: $err"; return 1; }
}

test_T290() {
    # Chinese rewrites held to an English venue corpus would compare characters with words. The venue is read for
    # Chinese sentences only, and a corpus with too few of them is refused (exit 2), never used.
    local tmp code err
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
words = ["".join(c) for c in itertools.product("abcdefg", repeat=3)]
for i in range(6):
    sents = ["The %s stage kept the %s rank in the pool today." % (w, w)
             for w in (words[(i * 200 + j) % len(words)] for j in range(200))]
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(sents))
(d / "pairs.tsv").write_text("id\told\tnew\na\t研究团队在三个村落记录了口述史。\t研究团队在三个村落记录了口述史，并整理了全部录音。\n",
                             encoding="utf-8")
PYEOF
    err=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" --json 2>&1 >/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 2 ] || { echo "exit $code, expected 2"; return 1; }
    grep -q "Chinese sentences" <<<"$err" || { echo "the refusal does not name Chinese sentences: $err"; return 1; }
}

# --- T291-T295: links that carry logic and order, forbidden constructions, the blind read ----------------------
test_T291() {
    # An author asked for sentence openings that carry "logic and order" (2026-10-28). Links of sequence (More
    # recently, First) and linking phrases (Unlike X,) count, each under its type; a subordinator (While), a
    # hyphenated adjective (Next-generation), a time word without its comma (Recently installed) and a phrase that no
    # comma closes do not, nor does "Yet another". The fingerprint also says that its numbers are not acceptance.
    local tmp none some
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
plain = "The gauge reads the river level twice a day at the north bridge. "
link = ["More recently, the gauge reads the river level at the north bridge. ",
        "First, the gauge reads the river level at the north bridge. ",
        "Unlike the old float, the gauge reads the river level at the north bridge. ",
        "Besides, the gauge reads the river level at the north bridge. "]
notlink = ["While the float sticks, the gauge reads the level at the north bridge. ",
           "Next-generation gauges read the river level at the north bridge. ",
           "Recently installed gauges read the river level at the north bridge. ",
           "Unlike the float the gauge reads the river level at the north bridge every single morning before the "
           "survey team arrives on the site at dawn. ",
           "Yet another gauge reads the river level at the north bridge. "]
(d / "none.txt").write_text((plain * 6 + "".join(notlink)) * 5, encoding="utf-8")
(d / "some.txt").write_text((plain * 6 + "".join(link)) * 5, encoding="utf-8")
PYEOF
    none=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/none.txt" --json 2>/dev/null)
    some=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/some.txt" --json 2>/dev/null)
    rm -rf "$tmp"
    python3 - "$none" "$some" <<'PYEOF'
import json, sys
none, some = json.loads(sys.argv[1]), json.loads(sys.argv[2])
m = some["metrics"]
assert abs(m["linking_opener_share"]["value"] - 0.4) < 1e-9, m["linking_opener_share"]
assert abs(m["linking_opener_sequence"]["value"] - 0.2) < 1e-9, m["linking_opener_sequence"]
assert abs(m["linking_opener_comparison"]["value"] - 0.1) < 1e-9, m["linking_opener_comparison"]
assert abs(m["linking_opener_addition"]["value"] - 0.1) < 1e-9, m["linking_opener_addition"]
assert m["linking_opener_contrast"]["value"] == 0.0, m["linking_opener_contrast"]
by = some["linking_openers"]["by_type"]
assert sorted(set(by["sequence"])) == ["First", "More recently"] and len(by["sequence"]) == 10, by
assert by["comparison"] == ["Unlike"] * 5 and by["addition"] == ["Besides"] * 5, by
assert none["metrics"]["linking_opener_share"]["value"] == 0.0, none["metrics"]["linking_opener_share"]
assert none["linking_openers"]["linked"] == 0 and none["linking_openers"]["longest_without"] == 55, none["linking_openers"]
assert "not acceptance" in some["acceptance"] and "blind" in some["acceptance"], some.get("acceptance")
PYEOF
}

test_T292() {
    # The most sentences in a row that open with no link is set against stretches of the target's own length in each
    # baseline document, so a paragraph is not compared with whole papers. --min-words admits short documents
    # (published related-work sections); a metric that too few of them are long enough for gets no percentile and
    # says how many were. A target longer than every baseline document gets a note instead of a percentile.
    local tmp a b long
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
linked = "However, the gauge reads the river level at the north bridge. "
plain = "The gauge reads the river level twice a day at the north bridge. "
for i in range(6):
    n = 20 if i < 4 else 40          # two documents long enough for the shares (30 sentences), four not
    (d / "base" / ("doc%d.txt" % i)).write_text((linked + plain) * (n // 2), encoding="utf-8")
p = "The pump lifts water from the old well behind the farm. "
q = "Then the pump lifts water from the old well behind the farm. "
(d / "a.txt").write_text("The crew starts the engine at dawn. " + p * 7, encoding="utf-8")
(d / "b.txt").write_text((q + p) * 4, encoding="utf-8")
(d / "long.txt").write_text(p * 50, encoding="utf-8")
PYEOF
    run() { python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/$1.txt" --baseline "$tmp/base" \
                --min-words 100 --json 2>/dev/null; }
    a=$(run a); b=$(run b); long=$(run long)
    rm -rf "$tmp"
    python3 - "$a" "$b" "$long" <<'PYEOF'
import json, sys
a, b, long = (json.loads(x) for x in sys.argv[1:4])
assert a["baseline_documents"] == 6 and a["baseline_min_words"] == 100, (a["baseline_documents"], a["baseline_too_short"])
ga = a["metrics"]["linking_opener_longest_gap"]
assert ga["value"] == 8 and ga["baseline_n"] == 6 and ga["baseline_max"] == 1 and ga["outside_range"], ga
assert a["linking_openers"]["longest_without_begins"] == "The crew starts the engine at dawn.", a["linking_openers"]
gb = b["metrics"]["linking_opener_longest_gap"]
assert gb["value"] == 1 and not gb["outside_range"], gb
assert b["linking_openers"]["by_type"]["sequence"] == ["Then"] * 4, b["linking_openers"]
share = long["metrics"]["linking_opener_share"]
assert share["baseline_n"] == 2 and "percentile" not in share and "only 2 of the 6" in share["baseline_note"], share
gl = long["metrics"]["linking_opener_longest_gap"]
assert gl["value"] == 50 and "percentile" not in gl and "50 sentences" in gl["baseline_note"], gl
PYEOF
}

test_T293() {
    # --forbid names a construction the author has ruled out. A sentence that gains one, or an added sentence that has
    # one, is flagged forbidden and counted apart; one that only keeps what it had is not. A colon is forbidden only
    # when asked for. Without --forbid nothing is forbidden and the semicolon is the usual flag. The report also says
    # that no flag is not acceptance.
    local tmp one two none c1 c2 c3
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\n' > "$tmp/pairs.tsv"
    printf 'a\tThe gauge reads the river level twice a day.\tThe gauge reads the river level twice a day; the float reads it once.\n' >> "$tmp/pairs.tsv"
    printf 'b\tThe gauge reads the river level twice a day.\tThe gauge reads one thing: the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'c\t\tThe float reads it once; the gauge reads it twice.\n' >> "$tmp/pairs.tsv"
    printf 'd\tThe gauge reads the level; the float reads it once.\tThe gauge reads the river level; the float reads it once.\n' >> "$tmp/pairs.tsv"
    one=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --forbid semicolon --json 2>/dev/null)
    c1=$?
    two=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --forbid semicolon --forbid colon --json 2>/dev/null)
    c2=$?
    none=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    c3=$?
    rm -rf "$tmp"
    [ "$c1" -eq 1 ] && [ "$c2" -eq 1 ] && [ "$c3" -eq 1 ] || { echo "exits $c1 $c2 $c3, expected 1 1 1"; return 1; }
    python3 - "$one" "$two" "$none" <<'PYEOF'
import json, sys
one, two, none = (json.loads(x) for x in sys.argv[1:4])
by = lambda d: {r["where"]: r for r in d["sentences"]}
o, t, n = by(one), by(two), by(none)
assert one["forbid"] == ["semicolon"] and one["forbidden"] == 2, (one["forbid"], one["forbidden"])
assert o["a"]["forbidden"] == ["semicolon"] and "forbidden" in o["a"]["flags"], o["a"]
assert o["c"]["forbidden"] == ["semicolon"], o["c"]
assert o["b"]["forbidden"] == [] and "colon" in o["b"]["flags"] and "forbidden" not in o["b"]["flags"], o["b"]
assert o["d"]["forbidden"] == [], o["d"]
assert {i["where"] for i in one["issues"] if i.get("forbidden")} == {"a", "c"}, one["issues"]
assert two["forbidden"] == 3 and t["b"]["forbidden"] == ["colon"], (two["forbidden"], t["b"])
assert none["forbidden"] == 0 and all("forbidden" not in r["flags"] for r in none["sentences"]), none["sentences"]
assert "semicolon" in n["a"]["flags"], n["a"]
assert "not acceptance" in one["acceptance"], one.get("acceptance")
PYEOF
}

test_T294() {
    # A link added at the opening of a sentence is reported apart from one set off inside it: an author asked for
    # openings that link, and ", however," mid-sentence is not that. Linking words of sequence are links too, so
    # adding one is not flagged; a linking phrase ("Unlike the old float,") says something and is judged like any
    # other words.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\n' > "$tmp/pairs.tsv"
    printf 'a\tThe gauge reads the river level twice a day.\tHowever, the gauge reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'b\tThe gauge reads the river level twice a day.\tThe gauge, however, reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'c\tThe gauge reads the river level twice a day.\tMore recently, the gauge reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'd\tThe gauge reads the river level twice a day.\tThen the gauge reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    printf 'e\tThe gauge reads the river level twice a day.\tUnlike the old float, the gauge reads the river level twice a day.\n' >> "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || { echo "exit $code, expected 1 (e is flagged)"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
by = {r['where']: r for r in d['sentences']}
for k in 'abcd':
    assert by[k]['flags'] == [], (k, by[k]['flags'])
assert by['a']['links_added_opening'] == ['however'] and by['b']['links_added_opening'] == [], (by['a'], by['b'])
assert by['b']['links_added'] == ['however'], by['b']
assert by['c']['links_added'] == ['more recently'] and by['d']['links_added_opening'] == ['then'], (by['c'], by['d'])
assert by['e']['links_added_opening'] == ['unlike'] and by['e']['flags'], by['e']
assert d['links_added_opening'] == {'however': 1, 'more recently': 1, 'then': 1, 'unlike': 1}, d['links_added_opening']
"
}

test_T295() {
    # blind-pair.py: the order of A and B is fixed and committed (salted sha256) before the read, the secret may not
    # sit with the texts the author is given, a pick must be recorded before the order is shown and only once, and a
    # secret or a text that does not match the commitment is refused.
    local tmp s
    tmp=$(mktemp -d) || return 1
    s=.claude/skills/audit/scripts/blind-pair.py
    printf 'The version from before the round.\n' > "$tmp/before.txt"
    printf 'The version from after the round.\n' > "$tmp/after.txt"
    python3 "$s" prepare --first "$tmp/before.txt" --second "$tmp/after.txt" --out "$tmp/read" \
        --secret "$tmp/read/key.txt" >/dev/null 2>&1 && { echo "a secret inside --out was accepted"; rm -rf "$tmp"; return 1; }
    [ -e "$tmp/read/A.txt" ] && { echo "a refused prepare wrote A.txt"; rm -rf "$tmp"; return 1; }
    python3 "$s" prepare --first "$tmp/before.txt" --second "$tmp/after.txt" --out "$tmp/read" \
        --secret "$tmp/private/key.txt" --labels before,after >/dev/null 2>&1 || { echo "prepare failed"; rm -rf "$tmp"; return 1; }
    python3 "$s" reveal --out "$tmp/read" --secret "$tmp/private/key.txt" >/dev/null 2>&1 \
        && { echo "revealed before a pick"; rm -rf "$tmp"; return 1; }
    python3 "$s" choose --out "$tmp/read" --pick A --note "A reads more like a person" >/dev/null 2>&1 \
        || { echo "choose failed"; rm -rf "$tmp"; return 1; }
    python3 "$s" choose --out "$tmp/read" --pick B >/dev/null 2>&1 && { echo "a second pick was accepted"; rm -rf "$tmp"; return 1; }
    printf 'A=after;B=before;salt=00\n' > "$tmp/forged.txt"
    python3 "$s" reveal --out "$tmp/read" --secret "$tmp/forged.txt" >/dev/null 2>&1 \
        && { echo "a forged secret was accepted"; rm -rf "$tmp"; return 1; }
    python3 "$s" reveal --out "$tmp/read" --secret "$tmp/private/key.txt" >/dev/null 2>&1 \
        || { echo "reveal failed"; rm -rf "$tmp"; return 1; }
    python3 - "$tmp" <<'PYEOF' || { rm -rf "$tmp"; return 1; }
import hashlib, json, sys, pathlib
d = pathlib.Path(sys.argv[1])
c = json.loads((d / "read" / "commitment.json").read_text())
key = (d / "private" / "key.txt").read_text().strip()
assert hashlib.sha256(key.encode()).hexdigest() == c["commitment"], (key, c)
r = json.loads((d / "read" / "reveal.json").read_text())
texts = {"before": (d / "before.txt").read_bytes(), "after": (d / "after.txt").read_bytes()}
assert (d / "read" / "A.txt").read_bytes() == texts[r["A"]] and (d / "read" / "B.txt").read_bytes() == texts[r["B"]], r
assert r["pick"] == "A" and r["picked"] == r["A"] and r["note"] == "A reads more like a person", r
PYEOF
    printf 'swapped\n' > "$tmp/read/B.txt"
    python3 "$s" reveal --out "$tmp/read" --secret "$tmp/private/key.txt" >/dev/null 2>&1 \
        && { echo "a swapped text was accepted"; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
}

test_T296() {
    # A word that can open a clause does not always open one. "after a survey" and "until dawn" are prepositions,
    # "at once" is an adverb, a question quoted or named inside a sentence ("such as Where is it?") is a mention, and
    # "such as" opens an example, not a clause. Each was counted as a clause in an added sentence on 2026-10-28; the
    # true clauses beside them are still counted.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    {
        printf 'id\told\tnew\n'
        printf 'p1\t\tWe ask whether the map was drawn after a survey of the coast.\n'
        printf 'p2\t\tThe record names several places at once, from the file to the object.\n'
        printf 'p3\t\tA prompt such as Where is it? can be read at two levels.\n'
        printf 'p4\t\tThe prompt "When was it made?" is read in two ways.\n'
        printf 'p5\t\tThe gauge stayed in the river until dawn and before the survey.\n'
        printf 'p6\t\tThe record lists the places at once in a single table.\n'
        printf 't1\t\tThe gauge drifts after we move it to the north bridge.\n'
        printf 't2\t\tThe label was added before the record was checked.\n'
        printf 't3\t\tWe keep the float since a gauge may fail in winter.\n'
        printf 't4\t\tOnce the gauge has been read, the float is lifted.\n'
        printf 't5\t\tWhere the gauge fails, the float is read instead.\n'
        printf 't6\t\tThe level was read after the survey team arrived.\n'
        printf 't7\t\tThe float was moved until it reached the bridge.\n'
        printf 't8\t\tThe float rises as the river is filling.\n'
    } > "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -le 1 ] || { echo "exit $code"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
got = {r['where']: r['added'].get('clauses', []) for r in d['sentences']}
want = {'p1': ['whether'], 'p2': [], 'p3': [], 'p4': [], 'p5': [], 'p6': [],
        't1': ['after'], 't2': ['before'], 't3': ['since'], 't4': ['once'], 't5': ['where'], 't6': ['after'],
        't7': ['until'], 't8': ['as']}
bad = {k: (got.get(k), v) for k, v in want.items() if got.get(k) != v}
assert not bad, bad
"
}

test_T297() {
    # A link a rewrite adds is reported with the number of venue documents that use that form, opening a sentence or
    # set off by commas inside one: on 2026-10-28 a draft added "by contrast", which none of the venue's 16 papers
    # used, while 9 used "in contrast". A form the venue does not use is named with the forms of the same type it
    # does use. Nothing is flagged for it: it is a hint.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
words = ["".join(c) for c in itertools.product("abcdefg", repeat=3)]
for i in range(6):
    sents = ["The %s stage kept the %s rank in the pool today." % (words[(i * 200 + j) % len(words)],
                                                                  words[(i * 200 + j) % len(words)]) for j in range(200)]
    if i < 4:
        sents[10] = "In contrast, the pool kept the rank of the stage today."
    if i < 2:
        sents[20] = "The pool, however, kept the rank of the stage today."
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(sents))
(d / "pairs.tsv").write_text(
    "id\told\tnew\n"
    "a\tThe gauge reads the river level twice a day.\tBy contrast, the gauge reads the river level twice a day.\n"
    "b\tThe gauge reads the river level twice a day.\tIn contrast, the gauge reads the river level twice a day.\n"
    "c\tThe gauge reads the river level twice a day.\tThe gauge, however, reads the river level twice a day.\n")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" --json 2>/dev/null)
    code=$?
    text=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" 2>/dev/null)
    rm -rf "$tmp"
    [ "$code" -le 1 ] || { echo "exit $code"; return 1; }
    printf '%s' "$text" | grep -q "by contrast x1 (venue 0 of 6" || { echo "text report lacks the venue count"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
v = d['links_in_venue']
assert v['documents'] == 6, v
assert v['forms'] == {'by contrast': 0, 'however': 2, 'in contrast': 4}, v['forms']
assert v['not_in_venue'] == {'by contrast': {'type': 'contrast', 'venue_uses': {'in contrast': 4, 'however': 2}}}, v['not_in_venue']
by = {r['where']: r for r in d['sentences']}
assert all(r['flags'] == [] for r in by.values()), {k: r['flags'] for k, r in by.items()}
"
}

test_T298() {
    # The reference list is cut at the last line that holds only References or Bibliography, unless that line comes
    # before 30% of the text: a document whose only such line is near the top would otherwise lose nearly all of its
    # prose. Text after a late References line is still dropped.
    python3 - <<'PYEOF'
import importlib.util
spec = importlib.util.spec_from_file_location("fp", ".claude/skills/audit/scripts/audit-prose-fingerprint.py")
fp = importlib.util.module_from_spec(spec); spec.loader.exec_module(fp)
body = " ".join(["The gauge reads the river level at the bridge."] * 40)
early = "Contents\nReferences\n" + body
late = body + "\nReferences\n[1] A. Author. Bridge this gap. 2020.\n"
assert "gauge" in fp.strip_markup(early, ".txt"), "an early References line cut the whole document"
assert len(fp.strip_markup(early, ".txt").split()) >= 300, len(fp.strip_markup(early, ".txt").split())
assert "Bridge this gap" not in fp.strip_markup(late, ".txt"), "the reference list was kept"
PYEOF
}

test_T299() {
    # Terminology against the venue: a British spelling in a draft for a venue that writes American, and a stock
    # phrase no venue document uses, are both reported with the venue's counts. A word or phrase that appears only in
    # a venue document's reference list (its heading after a page break too), or only in the draft's own reference
    # list, is not counted.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue" "$tmp/draft"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
for i in range(6):
    body = " ".join(["The %d gauge reads the color of the river and its behavior at the bridge." % j for j in range(60)])
    refs = ""
    if i == 0:
        refs = "\nReferences\n[1] A. Author. Colour, behaviour and how to bridge this gap. 2020.\n"
    if i == 1:
        # pdftotext puts a form feed at a page break, so the heading can open with one
        refs = "\n\x0cReferences\n\n[2] C. Writer. Colour, and we bridge this gap. 2021.\n"
    (d / "venue" / ("doc%d.txt" % i)).write_text(body + refs)
(d / "draft" / "main.md").write_text(
    "# Method\n\nThe gauge reads the colour of the river at the bridge. "
    "We bridge this gap with a second gauge at the north bridge. "
    + " ".join(["The gauge reads the river at the bridge every day."] * 30)
    + "\n\n# References\n\n[1] B. Writer. Behaviour of rivers. 2019.\n")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-terminology.py --target "$tmp/draft" --baseline "$tmp/venue" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || { echo "exit $code, expected 1"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
sp = {r['form']: r for r in d['spelling']}
assert set(sp) == {'colour'}, sp
assert sp['colour']['venue_docs'] == 0 and sp['colour']['other'] == 'color' and sp['colour']['other_venue_docs'] == 6, sp
assert {k: d['venue']['spelling'][k] for k in ('american', 'british')} == {'american': 6, 'british': 0}, d['venue']
st = {r['phrase']: r for r in d['stock']}
assert 'bridge this gap' in st and st['bridge this gap']['venue_docs'] == 0, st
assert d['venue']['documents'] == 6, d['venue']
"
}

test_T300() {
    # Terminology inside the draft: one word spelled two ways, one compound written two ways (hyphen, space or
    # closed), and two names of one concept from a --families file are each reported with the draft's counts and the
    # venue's. A clean draft exits 0; no draft prose, or a baseline too small, exits 2.
    local tmp out code clean c2 c3
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue" "$tmp/draft" "$tmp/clean" "$tmp/tiny" "$tmp/empty"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
for i in range(6):
    body = " ".join(["The %d gauge was preregistered and reads the color of the river with an SVM." % j for j in range(60)])
    (d / "venue" / ("doc%d.txt" % i)).write_text(body)
(d / "tiny" / "doc0.txt").write_text("The gauge reads the river. " * 100)
(d / "draft" / "main.md").write_text(
    "The gauge reads the colour of the river. The float reads its color. The study was preregistered. "
    "The second study was pre-registered as well. We ask an SVM and then a GBM about the gauge. "
    + " ".join(["The gauge reads the river at the bridge every day."] * 30))
(d / "clean" / "main.md").write_text(" ".join(["The gauge reads the river at the bridge every day."] * 30))
(d / "families.tsv").write_text("concept\tterm\nmodel\tSVM\nmodel\tGBM\nmodel\tsupport vector machine\n")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-terminology.py --target "$tmp/draft" --baseline "$tmp/venue" --families "$tmp/families.tsv" --json 2>/dev/null)
    code=$?
    python3 .claude/skills/audit/scripts/audit-terminology.py --target "$tmp/clean" --baseline "$tmp/venue" >/dev/null 2>&1
    clean=$?
    python3 .claude/skills/audit/scripts/audit-terminology.py --target "$tmp/empty" --baseline "$tmp/venue" >/dev/null 2>&1
    c2=$?
    python3 .claude/skills/audit/scripts/audit-terminology.py --target "$tmp/draft" --baseline "$tmp/tiny" >/dev/null 2>&1
    c3=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] && [ "$clean" -eq 0 ] && [ "$c2" -eq 2 ] && [ "$c3" -eq 2 ] || { echo "exits $code $clean $c2 $c3, expected 1 0 2 2"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
drift = {r['kind']: r for r in d['drift']}
assert drift['spelling']['forms'] == {'colour': 1, 'color': 1}, drift
assert drift['compound']['forms'] == {'preregistered': 1, 'pre-registered': 1}, drift
assert drift['compound']['venue_docs'] == {'preregistered': 6, 'pre-registered': 0}, drift
fam = drift['family']
assert fam['concept'] == 'model' and fam['forms'] == {'SVM': 1, 'GBM': 1}, fam
assert fam['venue_docs'] == {'SVM': 6, 'GBM': 0, 'support vector machine': 0}, fam
"
}

test_T301() {
    # A listed spelling under a prefix is that spelling (recoloured is British like coloured). A linking form the draft
    # uses and no venue document uses (by contrast, where the venue writes in contrast) is named with the venue's forms
    # of the same type; it is a hint, so a draft with nothing else to report exits 0.
    local tmp out code only
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue" "$tmp/draft" "$tmp/only"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
for i in range(6):
    sents = ["The %d gauge reads the color of the river at the north bridge." % j for j in range(60)]
    if i < 4:
        sents[5] = "In contrast, the pool kept the rank of the stage at the bridge today."
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(sents))
fill = " ".join(["The gauge reads the river at the bridge every day."] * 30)
(d / "draft" / "main.md").write_text("By contrast, the float reads the river level at the bridge. "
                                     "The gauge was recoloured last year. " + fill)
(d / "only" / "main.md").write_text("By contrast, the float reads the river level at the bridge. " + fill)
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-terminology.py --target "$tmp/draft" --baseline "$tmp/venue" --json 2>/dev/null)
    code=$?
    python3 .claude/skills/audit/scripts/audit-terminology.py --target "$tmp/only" --baseline "$tmp/venue" >/dev/null 2>&1
    only=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] && [ "$only" -eq 0 ] || { echo "exits $code $only, expected 1 0"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
sp = {r['form']: r for r in d['spelling']}
assert 'recoloured' in sp and sp['recoloured']['other'] == 'recolored', sp
assert d['links'] == [{'form': 'by contrast', 'draft_count': 1, 'venue_docs': 0, 'type': 'contrast',
                       'venue_uses': {'in contrast': 4}}], d['links']
assert d['issues'] == 1, d['issues']
"
}

test_T302() {
    # Wh-words (what, where, whether, which, who, whom, whose, how, why, when) are counted on their own, "what" and
    # "how" included, which the clause list leaves out. A sentence that holds more than the venue's 95th percentile
    # (one, without a venue) is flagged wh: an added one by its count, a rewrite only when it gained them. A
    # question in quotation marks is a mention and is not counted. On 2026-10-28 an author found a draft with "too
    # many clauses" that the clause flag had not caught: they were what- and where-clauses.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    {
        printf 'id\told\tnew\n'
        printf 'a\t\tWe ask what the gauge reads and where the float sits.\n'
        printf 'b\t\tWe ask what the gauge reads at the bridge.\n'
        printf 'c\tThe gauge reads the river level.\tThe gauge reads how high the river is and why it rises.\n'
        printf 'd\tWe ask what the gauge reads and where the float sits.\tWe ask what the gauge reads and where the old float sits.\n'
        printf 'e\t\tThe prompt "What is it and where is it?" is read in two ways.\n'
    } > "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    text=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" 2>/dev/null)
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || { echo "exit $code, expected 1"; return 1; }
    printf '%s' "$text" | grep -q "wh: what, where" || { echo "text report does not name the wh-words"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
by = {r['where']: r for r in d['sentences']}
assert by['a']['features_new']['wh'] == 2 and 'wh' in by['a']['flags'], by['a']
assert by['a']['added']['wh'] == ['what', 'where'], by['a']['added']
assert by['b']['features_new']['wh'] == 1 and 'wh' not in by['b']['flags'], by['b']
assert 'wh' in by['c']['flags'] and by['c']['added']['wh'] == ['how', 'why'], by['c']
assert 'wh' not in by['d']['flags'], by['d']
assert by['e']['features_new']['wh'] == 0 and 'wh' not in by['e']['flags'], by['e']
assert d['wh_ceiling'] == {'value': 1, 'from': 'default'}, d.get('wh_ceiling')
"
}

test_T303() {
    # The structure audit reports wh-words per 100 words and the share of sentences that hold two or more, each
    # against the baseline's range: a draft that leans on what- and where-clauses sentence after sentence is outside
    # it on both, a draft like the baseline is not.
    local tmp
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
toks = iter("".join(c) for c in itertools.product("abcdefghij", repeat=4))
def doc(n, one, two):
    out = []
    for i in range(n):
        w = next(toks)
        if i < two:
            out.append("We ask what the %s stage scored and where it kept the rank. " % w)
        elif i < two + one:
            out.append("We ask what the %s stage scored in the pool. " % w)
        else:
            out.append("The %s stage scored the pool and kept the rank. " % w)
    return "".join(out)
for i in range(20):
    (d / "base" / ("paper%02d.txt" % i)).write_text(doc(200, 20 + i, i % 3))
(d / "heavy.txt").write_text(doc(200, 40, 40))
(d / "like.txt").write_text(doc(200, 30, 1))
PYEOF
    for t in heavy like; do
        python3 .claude/skills/audit/scripts/audit-prose-structure.py --target "$tmp/$t.txt" --baseline "$tmp/base" \
            --json > "$tmp/$t.json" 2>/dev/null
    done
    python3 - "$tmp" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
h, l = (json.loads((d / ("%s.json" % t)).read_text()) for t in ("heavy", "like"))
for k in ("wh_per_100w", "wh2_share"):
    assert k in h["outliers"] and h["metrics"][k]["outside"], (k, h["metrics"].get(k))
    assert k not in l["outliers"], (k, l["metrics"].get(k))
assert abs(h["metrics"]["wh2_share"]["value"] - 0.2) < 1e-9, h["metrics"]["wh2_share"]
PYEOF
    local rc=$?
    rm -rf "$tmp"
    return $rc
}

test_T304() {
    # Twenty-five added sentences or more, held against a venue, are new prose and are judged as a block: held one by
    # one to the venue's 75th percentile, every sentence of a new section stays under it, and the section loses its
    # long sentences (in 16 venue papers, 59% of published sentences were flagged when judged that way). Each is held
    # to the 98th percentile instead (adverbs and modifiers to the 90th), a colon is flagged as in any added sentence,
    # and the block's long-sentence share, short-sentence share and length lag-1 are placed among windows of the same
    # length in the venue. A block
    # of even mid-length sentences is outside on long sentences; a block shaped like the venue is not; three added
    # sentences are still judged one by one.
    local tmp out code like few
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools, random
d = pathlib.Path(sys.argv[1])
words = ["".join(c) for c in itertools.product("abcdefg", repeat=3)]
CHOICES = [9, 12, 15, 18, 20, 22, 26, 30, 40, 45, 50]
def sent(n, w):
    body = ("the %s gauge reads the river level at the north bridge every day " % w).split()
    out = (body * (n // len(body) + 1))[:n]
    return " ".join(out).capitalize() + "."
for i in range(6):
    rng = random.Random(i)
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(sent(rng.choice(CHOICES), words[(i * 200 + j) % len(words)])
                                                         for j in range(200)))
rows = ["id\told\tnew"]
for j in range(30):
    rows.append("u%02d\t\t%s" % (j, sent(24, words[j])))
(d / "even.tsv").write_text("\n".join(rows) + "\n")
rows = ["id\told\tnew"]
rng = random.Random(99)
for j in range(30):
    s = sent(rng.choice(CHOICES), words[j])
    rows.append("v%02d\t\t%s" % (j, s[:-1] + ": a note." if j == 3 else s))
(d / "like.tsv").write_text("\n".join(rows) + "\n")
(d / "few.tsv").write_text("id\told\tnew\nf1\t\tThe gauge reads one thing: the river level at the bridge.\n")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/even.tsv" --new-section --baseline "$tmp/venue" --json 2>/dev/null)
    code=$?
    like=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/like.tsv" --new-section --baseline "$tmp/venue" --json 2>/dev/null)
    few=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/few.tsv" --baseline "$tmp/venue" --json 2>/dev/null)
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || { echo "exit $code, expected 1 (the even block is outside)"; return 1; }
    python3 - "$out" "$like" "$few" <<'PYEOF'
import json, sys
even, like, few = (json.loads(x) for x in sys.argv[1:4])
b = even["block"]
assert b["sentences"] == 30 and b["per_sentence_pct"] == 98, b
assert "long_share" in b["outside"] and b["metrics"]["long_share"]["value"] == 0, b
assert all(r["flags"] == [] for r in even["sentences"]), [r["flags"] for r in even["sentences"]]
assert like["block"]["outside"] == [], like["block"]
assert {r["where"]: r["flags"] for r in like["sentences"] if r["flags"]} == {"v03": ["colon"]}, \
    [(r["where"], r["flags"]) for r in like["sentences"] if r["flags"]]   # a colon is flagged in a block as anywhere
assert few["block"] is None, few["block"]
assert "colon" in few["sentences"][0]["flags"], few["sentences"][0]
PYEOF
}

test_T305() {
    # A split that cuts out a piece shorter than the venue's 10th percentile (10 words without a venue) is flagged
    # short. A sentence compressed whole is not, however short: that is the plainer rewrite this audit lets through.
    # A piece of ordinary length, a sentence that was already that short, and an added short sentence are not
    # flagged for it either.
    local tmp out
    tmp=$(mktemp -d) || return 1
    {
        printf 'id\told\tnew\n'
        printf 'a\tThe gauge reads the river level at the north bridge twice a day in winter.\tThe gauge reads the river. It does so at the north bridge twice a day in winter.\n'
        printf 'b\tThe gauge reads the river level at the north bridge twice a day in winter.\tThe gauge reads the level twice a day.\n'
        printf 'c\tThe gauge reads the river level at the north bridge twice a day in winter.\tThe gauge reads the river level at the bridge twice a day.\n'
        printf 'd\tThe gauge reads the level.\tThe gauge reads the levels.\n'
        printf 'e\t\tThe gauge reads the river.\n'
        printf 'f\tThe gauge reads the river level at the north bridge twice a day in winter.\tThe gauge reads the river level at the north bridge. It does so twice a day in the winter months.\n'
    } > "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
by = {r['where']: r for r in d['sentences']}
assert 'short' in by['a']['flags'] and by['a']['short'] == ['The gauge reads the river.'], by['a']
for k in 'bcdef':
    assert 'short' not in by[k]['flags'], (k, by[k]['flags'])
assert d['short_ceiling'] == {'value': 10, 'from': 'default'}, d.get('short_ceiling')
"
}

test_T306() {
    # --skip-command NAME drops a placeholder macro with its arguments when the changed-sentence audit reads LaTeX:
    # the placeholder's words and semicolon are not an added sentence, and the sentence added beside it still is.
    # Without the option the placeholder's text is read, as before.
    local tmp
    tmp=$(mktemp -d) || return 1
    printf '%s\n' '\begin{document}' '\section{Data}' \
        'The gauge reads the river level at the north bridge twice a day.' '' \
        'The crews log each reading by hand before noon.' '\end{document}' > "$tmp/base.tex"
    printf '%s\n' '\begin{document}' '\section{Data}' \
        'The gauge reads the river level at the north bridge twice a day.' \
        '\SLOT{Table 2: readings per gauge, see \textbf{the spring log}; counts wait for the pool}' '' \
        'The crews log each reading by hand before noon.' \
        '\paragraph{Gauges.} The crews also log the weather at each bridge.' '\end{document}' > "$tmp/target.tex"
    python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/target.tex" --base "$tmp/base.tex" \
        --skip-command SLOT --json > "$tmp/skip.json" 2>"$tmp/skip.err"
    python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/target.tex" --base "$tmp/base.tex" \
        --json > "$tmp/read.json" 2>/dev/null
    python3 - "$tmp" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
skip = json.loads((d / "skip.json").read_text() or "null")
assert skip, (d / "skip.err").read_text()
new = [r["new"] for r in skip["sentences"]]
assert new == ["The crews also log the weather at each bridge."], new
assert skip["compared"]["target_sentences"] == 3, skip["compared"]
read = json.loads((d / "read.json").read_text())
assert any("spring log" in r["new"] for r in read["sentences"]), read["sentences"]
PYEOF
    local rc=$?
    rm -rf "$tmp"
    return $rc
}

test_T307() {
    # The fingerprint drops each command named with --skip-command, its star, optional and brace arguments with
    # it, nested braces included; a longer command name that starts the same is kept, and so is a placeholder whose
    # brace never closes. The fingerprint and structure audits read a draft with placeholders and headings skipped
    # exactly as they read the same draft without them.
    local tmp
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF' || { rm -rf "$tmp"; return 1; }
import importlib.util, sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("fp", ".claude/skills/audit/scripts/audit-prose-fingerprint.py")
fp = importlib.util.module_from_spec(spec); sys.argv = ["x"]; spec.loader.exec_module(fp)
got = fp.drop_commands("A. \\SLOT*[x]{a {b} c}{d} B. \\SLOTS{kept} \\SLOT{open", ["SLOT"])
assert got == "A.   B. \\SLOTS{kept} \\SLOT{open", repr(got)
fp.SKIP_COMMANDS = ["SLOT", "section"]
text = fp.strip_markup("\\begin{document}\\section{Long Title Words}\nThe gauge reads.\n\\SLOT{a; b}\n\\end{document}", ".tex")
assert text == "The gauge reads.", text
(d / "base").mkdir()
toks = iter("".join(c) for c in itertools.product("abcdefghij", repeat=4))
def doc(n):
    return "".join("The %s gauge reads the river, and the crew logs it by %s. " % (next(toks), "noon" if i % 3 else "hand before the bridge closes for the night") for i in range(n))
for i in range(20):
    (d / "base" / ("paper%02d.txt" % i)).write_text(doc(200 + i))
body = [doc(1) for _ in range(120)]
plain = "\\begin{document}\n" + "\n".join(body) + "\n\\end{document}\n"
marked = body[:]
marked.insert(40, "\\section{Three Long Heading Words}")
marked.insert(60, "\\SLOT{Table 2: readings per gauge; counts wait for the pool, see \\textbf{the log}}")
marked.insert(90, "\\SLOT{Implication, worded after the results; one more clause where it waits}")
(d / "plain.tex").write_text(plain)
(d / "marked.tex").write_text("\\begin{document}\n" + "\n".join(marked) + "\n\\end{document}\n")
PYEOF
    local s=.claude/skills/audit/scripts
    python3 $s/audit-prose-fingerprint.py --target "$tmp/plain.tex" --baseline "$tmp/base" --allow-overlap --json > "$tmp/fp-plain.json" 2>/dev/null
    python3 $s/audit-prose-fingerprint.py --target "$tmp/marked.tex" --baseline "$tmp/base" --skip-command SLOT \
        --skip-command section --allow-overlap --json > "$tmp/fp-skip.json" 2>/dev/null
    python3 $s/audit-prose-fingerprint.py --target "$tmp/marked.tex" --baseline "$tmp/base" --allow-overlap --json > "$tmp/fp-read.json" 2>/dev/null
    python3 $s/audit-prose-structure.py --target "$tmp/plain.tex" --baseline "$tmp/base" --json > "$tmp/st-plain.json" 2>/dev/null
    python3 $s/audit-prose-structure.py --target "$tmp/marked.tex" --baseline "$tmp/base" --skip-command SLOT \
        --skip-command section --json > "$tmp/st-skip.json" 2>/dev/null
    python3 $s/audit-prose-structure.py --target "$tmp/marked.tex" --baseline "$tmp/base" --json > "$tmp/st-read.json" 2>/dev/null
    python3 - "$tmp" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
r = {n: json.loads((d / ("%s.json" % n)).read_text() or "null") for n in
     ("fp-plain", "fp-skip", "fp-read", "st-plain", "st-skip", "st-read")}
assert all(r.values()), [n for n, v in r.items() if not v]
val = lambda m: {k: v.get("value") for k, v in m.items()}
assert r["fp-skip"]["target_words"] == r["fp-plain"]["target_words"], (r["fp-skip"]["target_words"], r["fp-plain"]["target_words"])
assert val(r["fp-skip"]["metrics"]) == val(r["fp-plain"]["metrics"])
assert r["fp-read"]["metrics"]["semicolon_per_1k"]["value"] > 0, r["fp-read"]["metrics"]["semicolon_per_1k"]
for k in ("target_words", "target_sentences"):
    assert r["st-skip"][k] == r["st-plain"][k], (k, r["st-skip"][k], r["st-plain"][k])
assert val(r["st-skip"]["metrics"]) == val(r["st-plain"]["metrics"])
assert r["st-read"]["target_words"] > r["st-plain"]["target_words"], r["st-read"]["target_words"]
PYEOF
    local rc=$?
    rm -rf "$tmp"
    return $rc
}

test_T308() {
    # The terminology audit takes --skip-command too: a British spelling inside a placeholder is not the draft's
    # spelling. Without the option it is reported, as before.
    local tmp
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue" "$tmp/draft"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
for i in range(6):
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join("The %d gauge reads the color of the river at the bridge." % j for j in range(60)))
(d / "draft" / "main.tex").write_text("\\begin{document}\n" + " ".join(["The gauge reads the color of the river at the bridge."] * 30)
    + "\n\\SLOT{The colour key waits for the spring log}\n\\end{document}\n")
PYEOF
    local s=.claude/skills/audit/scripts/audit-terminology.py
    python3 $s --target "$tmp/draft" --baseline "$tmp/venue" --skip-command SLOT --json > "$tmp/skip.json" 2>"$tmp/skip.err"
    python3 $s --target "$tmp/draft" --baseline "$tmp/venue" --json > "$tmp/read.json" 2>/dev/null
    python3 - "$tmp" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
skip = json.loads((d / "skip.json").read_text() or "null")
assert skip, (d / "skip.err").read_text()
assert skip["spelling"] == [], skip["spelling"]
read = json.loads((d / "read.json").read_text())
assert [r["form"] for r in read["spelling"]] == ["colour"], read["spelling"]
PYEOF
    local rc=$?
    rm -rf "$tmp"
    return $rc
}

test_T309() {
    # A LaTeX command such as \input in an ordinary docstring is an invalid escape. Python 3.12 and later warn about
    # it on standard error, in front of the output of whatever imported the file, and a later version will refuse it.
    python3 - <<'PYEOF'
import subprocess, sys, warnings
names = [n for n in subprocess.run(["git", "ls-files", "-z", "*.py"], capture_output=True, text=True, check=True).stdout.split("\0") if n]
def warned(text, name):
    with warnings.catch_warnings():
        warnings.simplefilter("error")
        try:
            compile(text, name, "exec")
        except (SyntaxError, SyntaxWarning, DeprecationWarning) as exc:
            return "%s: %s" % (name, exc)
if not warned('"\\input"', "control"):
    sys.exit("the check does not see an invalid escape")
if len(names) < 50:
    sys.exit("only %d Python files were read" % len(names))
found = [w for w in (warned(open(n, encoding="utf-8").read(), n) for n in names) if w]
sys.exit("\n".join(found) or 0)
PYEOF
}

test_T310() {
    # A list of numbers, or of names that hold a digit or capitals, is one item: its commas are not pauses and its
    # "on A, on B and on C" is not three prepositional phrases. On 2026-11-10 a results section reported one value per
    # model and its sentences were flagged dense for commas and prepositions they did not have as prose. The list is
    # folded to its first item before commas and prepositions are counted, in the draft and in the venue; a sentence
    # over the line only with the list counted item by item is named apart and is not flagged. Its words still count.
    # What is dense as prose stays flagged: clauses, a chain of prepositions, commas between plain words.
    local tmp out ven
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue"
    {
        printf 'id\told\tnew\n'
        printf 'a\t\tThe sample is taken at stations 12, 14, 18, 20, 25 and 27.\n'
        printf 'b\t\tThe gauge reaches 0.61 on Elm3.1-20B, 0.28 on Elm2.5-8B, 0.73 on Elm2.5-3B and 0.55 on Oak1.5-VL-6B.\n'
        printf 'c\t\tThe float, which is moored where the river is read, predicts whether the level changes when the weir is shut at stations 12, 14, 18 and 20.\n'
        printf 'd\t\tThe effect of the closing of the weir on the level of the river for the town in the valley is small.\n'
        printf 'e\t\tThe gauge, the float, the weir, and the bridge, though old, hold.\n'
        printf 'f\tThe slope is 0.62 on Elm3.1-20B.\tThe slope is 0.62 on Elm3.1-20B, 0.58 on Elm2.5-8B and 0.66 on Oak1.5-VL-6B.\n'
        printf 'h\t\tIn 2019, RIVA was built, in 2021, WEIR followed, and in 2023, GaUGE came.\n'
        printf 'g\t\tThe scores are 0.83 (0.74 to 0.91), 0.36 (0.27 to 0.44), 0.57 (0.48 to 0.65) and 0.68 (0.59 to 0.77) on RIV, WEIR, BRIDGE and GaUGE.\n'
    } > "$tmp/pairs.tsv"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
words = ["".join(c) for c in itertools.product("abcdefg", repeat=3)]
for i in range(6):
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(
        "The %s gauge reads the river at stations 12, 14, 18, 20 and 25." % words[(i * 200 + j) % len(words)]
        for j in range(200)))
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    ven=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" --json 2>/dev/null)
    rm -rf "$tmp"
    python3 - "$out" "$ven" <<'PYEOF'
import json, sys
d, v = (json.loads(x) for x in sys.argv[1:3])
by = {r["where"]: r for r in d["sentences"]}
# a list of numbers, and a list of value-on-model items, is not dense
for k in ("a", "b", "g"):
    assert by[k]["flags"] == [], (k, by[k]["flags"], by[k]["dense"])
assert by["a"]["folded_away"] == ["commas"], by["a"].get("folded_away")
assert by["b"]["folded_away"] == ["prepositions"], by["b"].get("folded_away")
assert by["a"]["features_new"]["words"] == 13, by["a"]["features_new"]          # the list's words still count
assert by["g"]["folded_away"] == ["commas"], by["g"].get("folded_away")
# a rewrite that lengthens a list gains words, not a comma or two prepositional phrases
assert by["f"]["flags"] == ["longer"], by["f"]["flags"]
assert by["f"]["folded_away"] == ["comma", "prepositions"], by["f"].get("folded_away")
# dense prose stays flagged, with or without a list beside it
assert "dense_for_venue" in by["c"]["flags"] and "clauses" in by["c"]["dense"] and "commas" not in by["c"]["dense"], by["c"]
assert "wh" in by["c"]["flags"], by["c"]["flags"]
assert "dense_for_venue" in by["d"]["flags"] and by["d"]["dense"] == ["prepositions"], by["d"]
assert "dense_for_venue" in by["e"]["flags"] and by["e"]["dense"] == ["commas"], by["e"]
assert by["d"].get("folded_away", []) == [] and by["e"].get("folded_away", []) == [], (by["d"], by["e"])
# a year, a comma and a name are a pause, not a list
assert "dense_for_venue" in by["h"]["flags"] and by["h"]["dense"] == ["commas"] and by["h"]["lists"] == 0, by["h"]
assert d["folded_lists"] == {"sentences": 5, "marks_folded_away": ["a", "b", "c", "f", "g"],
                             "unflagged": ["a", "b", "g"]}, d["folded_lists"]
# the venue's sentences are folded the same way: each holds a five-number list and no other comma
assert v["venue"]["p90"]["commas"] == 0, v["venue"]["p90"]
assert "how many items a list of numbers or names holds" in d["limits"], d["limits"]
PYEOF
}

_T311_corpus() {
    # $1: directory. A venue of 6 documents whose sentences carry 0-6 "of X" phrases (pooled p90 3, p98 5) at lengths
    # drawn apart from that, and three blocks of 30 added sentences: one drawn like the venue, one with five phrases
    # in every sentence, one like the venue with two dense sentences in it.
    python3 - "$1" <<'PYEOF'
import sys, pathlib, itertools, random
d = pathlib.Path(sys.argv[1])
(d / "venue").mkdir(exist_ok=True)
words = ["".join(c) for c in itertools.product("abcdefg", repeat=3)]
CHOICES = [16, 18, 20, 22, 26, 30, 40, 45, 50]
KS = [0] * 60 + [1] * 60 + [2] * 54 + [3] * 12 + [4] * 4 + [5] * 6 + [6] * 4
def sent(k, n, w):
    body = ["The", w, "gauge", "reads", "levels"] + ["of", "silt"] * k
    fill = "and the float moves and the weir holds and the bank stays".split()
    while len(body) < n:
        body.append(fill[(len(body)) % len(fill)])
    return " ".join(body) + "."
for i in range(6):
    rng = random.Random(i)
    ks = KS[:]
    rng.shuffle(ks)
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(
        sent(k, max(rng.choice(CHOICES), 5 + 2 * k), words[(i * 200 + j) % len(words)]) for j, k in enumerate(ks)))
def block(name, ks, seed, extra=()):
    rng = random.Random(seed)
    rows = ["id\told\tnew"] + ["%s%02d\t\t%s" % (name[0], j, sent(k, rng.choice(CHOICES), words[j]))
                              for j, k in enumerate(ks)]
    rows += ["x%d\t\t%s" % (j, s) for j, s in enumerate(extra)]
    (d / (name + ".tsv")).write_text("\n".join(rows) + "\n")
rng = random.Random(7)
block("like", [rng.choice(KS) for _ in range(30)], 11)
block("dense", [5] * 30, 11)
rng = random.Random(7)
block("guard", [rng.choice(KS) for _ in range(30)], 11, extra=(
    "The gauge, which reads levels where the river bends, shows whether the bank holds when the weir is shut.",
    "The level of the silt of the bed of the river of the north of the town of the weir drops.",
    "The sample is taken at stations 12, 14, 18, 20, 25, 27, 31, 36, 38 and 42."))
PYEOF
}

test_T311() {
    # Held one by one to the venue's 98th percentile, a block of new prose can be dense in every sentence and carry no
    # flag: thirty sentences with five prepositional phrases each, where one published sentence in ten has more than
    # three, passed with exit 0. The block's share of sentences above the venue's 90th percentile is placed, feature
    # by feature, among windows of as many venue sentences; above the band it is outside (exit 1) and the heaviest
    # sentences are named to be read first. A block drawn like the venue is not outside. In a block a sentence with
    # three clauses, or a chain of seven prepositions, is still flagged on its own, and a ten-number list is not.
    local tmp dense code like lcode guard
    tmp=$(mktemp -d) || return 1
    _T311_corpus "$tmp"
    dense=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/dense.tsv" --new-section --baseline "$tmp/venue" --json 2>/dev/null)
    code=$?
    like=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/like.tsv" --new-section --baseline "$tmp/venue" --json 2>/dev/null)
    lcode=$?
    guard=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/guard.tsv" --new-section --baseline "$tmp/venue" --json 2>/dev/null)
    rm -rf "$tmp"
    [ "$lcode" -eq 0 ] || { echo "exit $lcode on a block drawn like the venue, expected 0"; return 1; }
    [ "$code" -eq 1 ] || { echo "exit $code on a block dense in every sentence, expected 1"; return 1; }
    python3 - "$dense" "$like" "$guard" <<'PYEOF'
import json, sys
dense, like, guard = (json.loads(x) for x in sys.argv[1:4])
assert dense["venue"]["p90"]["prepositions"] == 3 and dense["venue"]["new_section_held_to"]["prepositions"] == 5, dense["venue"]
assert all(r["flags"] == [] for r in dense["sentences"]), [r["flags"] for r in dense["sentences"] if r["flags"]]
b = dense["block"]
m = b["metrics"]["dense_prepositions"]
assert m["value"] == 1.0 and m["outside"] and m["value"] > m["band"][1] and m["above"] == 3, m
assert "dense_prepositions" in b["outside"], b["outside"]
assert len(m["heaviest"]) == 10 and all(h["count"] == 5 for h in m["heaviest"]), m["heaviest"]
assert all(h["where"].startswith("d") for h in m["heaviest"]), m["heaviest"]   # by the row of the pairs file
assert not b["metrics"]["dense_commas"]["outside"], b["metrics"]["dense_commas"]
assert like["block"]["outside"] == [], like["block"]
assert all(r["flags"] == [] for r in like["sentences"]), [(r["where"], r["flags"]) for r in like["sentences"] if r["flags"]]
by = {r["where"]: r for r in guard["sentences"]}
assert "dense_for_venue" in by["x0"]["flags"] and "clauses" in by["x0"]["dense"], by["x0"]
assert "dense_for_venue" in by["x1"]["flags"] and by["x1"]["dense"] == ["prepositions"], by["x1"]
assert by["x2"]["flags"] == [] and by["x2"]["folded_away"] == ["commas"], by["x2"]
PYEOF
}

test_T312() {
    # The new and rewritten sentences of a round, read as a set: the share that open with a link to the sentence
    # before, and wh-words per 100 words, each beside the venue's documents one by one (median, range, percentile; a
    # pooled baseline would hide how far papers differ). On 2026-11-10 a first pass of new sentences opened with a
    # link in 0.6% of them where the venue's papers do in about 12%, and only a script written for the occasion saw
    # it: this audit counted the links a round added and placed the count nowhere. --exclude leaves the authors' own
    # papers out of the venue, as in the fingerprint audit. Both lines are hints, said so, and never set the exit.
    local tmp out all few txt
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
words = ["".join(c) for c in itertools.product("abcdefg", repeat=3)]
def doc(name, share):
    n = 200
    k = round(n * share)
    (d / "venue" / name).write_text(" ".join(
        ("However, the %s gauge reads the river level at the bridge." if j < k else
         "The %s gauge reads the river level at the north bridge.") % words[(len(name) * 7 + j) % len(words)]
        for j in range(n)))
for i in range(6):
    doc("doc%d.txt" % i, 0.05 * (i + 1))
doc("own_paper.txt", 0.90)
rows = ["id\told\tnew"] + ["n%02d\t\tThe %s gauge reads the level where the river bends." % (j, words[j]) for j in range(30)]
(d / "new.tsv").write_text("\n".join(rows) + "\n")
(d / "few.tsv").write_text("\n".join(rows[:4]) + "\n")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/new.tsv" --baseline "$tmp/venue" --exclude 'own_*' --json 2>/dev/null)
    all=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/new.tsv" --baseline "$tmp/venue" --json 2>/dev/null)
    few=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/few.tsv" --baseline "$tmp/venue" --exclude 'own_*' --json 2>/dev/null)
    txt=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/new.tsv" --baseline "$tmp/venue" --exclude 'own_*' 2>/dev/null)
    rm -rf "$tmp"
    printf '%s' "$txt" | grep -q "linking opener share" || { echo "the text report has no linking opener share line"; return 1; }
    printf '%s' "$txt" | grep -q "a hint, not acceptance" || { echo "the text report does not say the set's lines are hints"; return 1; }
    python3 - "$out" "$all" "$few" <<'PYEOF'
import json, sys
out, every, few = (json.loads(x) for x in sys.argv[1:4])
h = out["new_prose"]
assert h["sentences"] == 30 and h["documents"] == 6 and h["hint_only"] is True, h
assert out["venue"]["documents"] == 6 and out["venue"]["excluded"] == ["own_paper.txt"], out["venue"]
lo = h["metrics"]["linking_opener_share"]
assert lo["value"] == 0 and lo["median"] == 0.175 and lo["range"] == [0.05, 0.3] and lo["percentile"] == 0, lo
wh = h["metrics"]["wh_per_100w"]
assert wh["value"] == 10.0 and wh["median"] == 0 and wh["range"] == [0, 0] and wh["percentile"] == 100, wh
# without --exclude the authors' own paper sets the top of the range
assert every["new_prose"]["documents"] == 7 and every["new_prose"]["metrics"]["linking_opener_share"]["range"] == [0.05, 0.9], every["new_prose"]
assert every["venue"]["excluded"] == [], every["venue"]
# three sentences are counted but not placed
f = few["new_prose"]
assert f["sentences"] == 3 and f["metrics"]["linking_opener_share"]["percentile"] is None and "too few" in f["note"], f
PYEOF
}

test_T313() {
    # Ten sentences written on purpose to read as machine prose (a corrective pair, an explanatory colon with a maxim,
    # a semicolon chain, three adverbs side by side, a long chain of "of" phrases, ...) were flagged 9 of 10 when run
    # alone and only 5 of 10 inside a draft of 271 sentences: 25 added sentences or more are a block, the block's line
    # is the venue's 98th percentile (right for length, which a new section needs), and it had also lifted the lines
    # for counts that do not grow with length (adverbs at 3 needs a fourth) and dropped the colon, semicolon, dash and
    # worded-parenthesis flags to the fingerprint audit, whose rate per 1,000 words does not move for one sentence in
    # 271. In a block the length-bound counts (words, clauses, commas, prepositions) stay at the 98th percentile;
    # adverbs and modifiers are held to the 90th, and the four punctuation flags are the same as for any added
    # sentence. "Mapping is not walking." is a four-word maxim nothing here measures: it stays unflagged, and the
    # unflagged rest of the draft must stay unflagged.
    local tmp alone block
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, random
d = pathlib.Path(sys.argv[1])
random.seed(5)
ADV = ["also", "still", "often", "even", "just", "very"]
BASES = ["the %s gauge reads the river level at the north bridge", "we compare the %s record with the field notes",
         "each %s sample is read by two annotators", "the %s clerk answers from the ledger and the map"]
TREES = ["the oak", "the elm", "the ash", "the fir", "the yew", "the pine", "the box"]
def sent(w, k):
    b = random.choice(BASES) % w
    parts = b.split()
    for i in range(k):
        parts.insert(1 + 2 * i, random.choice(ADV))
    r = random.random()
    c = 0 if r < 0.80 else 2 if r < 0.90 else 4 if r < 0.95 else 5 if r < 0.975 else 6
    tail = (" near " + ", ".join(TREES[:c + 1])) if c else ""
    return (" ".join(parts)).capitalize() + tail + "."
for i in range(6):
    ss = []
    for j in range(200):
        r = random.random()
        k = 0 if r < 0.85 else 1 if r < 0.93 else 2 if r < 0.97 else 3
        ss.append(sent("w%d" % (i * 200 + j), k))
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(ss))
plants = {
 "plant01": "What matters is where the gauge points, which determines how it settles whether the map is what the river shows.",
 "plant02": "The clerk does not weigh the river, but rather the map, and it does not follow the water, but rather the chart.",
 "plant03": "The survey of the effect of the building of the weir on the height of the river to the north of the town in the winter of the flood between the bank of the mill and the wall of the bridge is reported.",
 "plant04": "This is the key insight: maps speak louder than rivers.",
 "plant05": "The river supports one course; the map supports another; the clerk follows the map.",
 "plant06": "Importantly, the clerk clearly and consistently fails to robustly and reliably combine the seasonal records.",
 "plant07": "The clerk reads the map, quickly, confidently, uncritically, and signs.",
 "plant08": "Because the map is drawn before the river is sounded, and because the river is sounded only after the map has been drawn, the course that the clerk marks, which is the course that the map suggests, is a course that the river, which the clerk has also walked, would not by itself have taken, although the clerk could have marked it.",
 "plant09": "Not only does the clerk skip the river, it also repeats the map, which is why, when the two differ, what it signs is what it drew.",
 "plant10": "Mapping is not walking.",
 }
(d / "alone.tsv").write_text("id\told\tnew\n" + "".join("%s\t\t%s\n" % kv for kv in plants.items()))
fill = ["b%02d\t\tThe w%d gauge reads the river level at the bridge." % (j, j) for j in range(30)]
fill.append("extra01\t\tThe clerk reads the map (a few times) before it signs.")
fill.append("extra02\t\tThe clerk reads the map before it signs (3.20 metres, 95 % CI 2.75 to 3.64).")
fill.append("extra03\t\tThe title of map 2 is followed by ``(this one was redrawn)\'\'.")
(d / "block.tsv").write_text("id\told\tnew\n" + "\n".join(fill) + "\n" + "".join("%s\t\t%s\n" % kv for kv in plants.items()))
PYEOF
    alone=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/alone.tsv" --baseline "$tmp/venue" --json 2>/dev/null)
    block=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/block.tsv" --new-section --baseline "$tmp/venue" --json 2>/dev/null)
    rm -rf "$tmp"
    python3 - "$alone" "$block" <<'PYEOF'
import json, sys
alone, block = (json.loads(x) for x in sys.argv[1:3])
assert block["block"] is not None and block["block"]["sentences"] == 42, block["block"]   # plant10 has 4 words, under the floor of 5
assert alone["block"] is None, alone["block"]
miss = lambda d: sorted(r["where"] for r in d["sentences"] if r["where"].startswith("plant") and not r["flags"])
assert miss(alone) == ["plant10"], miss(alone)
by = {r["where"]: r for r in block["sentences"]}
assert miss(block) == ["plant10"], (miss(block), {k: v["flags"] for k, v in by.items() if k.startswith("plant")})
assert "adverbs" in by["plant07"]["dense"], by["plant07"]
assert "adverbs" in by["plant02"]["dense"], by["plant02"]
assert "colon" in by["plant04"]["flags"] and "semicolon" in by["plant05"]["flags"], (by["plant04"]["flags"], by["plant05"]["flags"])
assert "parenthesis" in by["extra01"]["flags"], by["extra01"]["flags"]   # a worded aside is flagged in a block
# a value with its unit, and a parenthesis inside a quoted label, are not asides
assert all("parenthesis" not in by[k]["flags"] for k in ("extra02", "extra03")), (by["extra02"]["flags"], by["extra03"]["flags"])
# the filler is not flagged for anything, and a long chain of "of" phrases is still held to the 98th percentile
assert all(r["flags"] == [] for r in block["sentences"] if r["where"].startswith("b")), \
    [(r["where"], r["flags"]) for r in block["sentences"] if r["where"].startswith("b") and r["flags"]]
assert block["venue"]["new_section_held_to"]["pct"] == 98 and block["venue"]["new_section_held_to"]["adverbs"] == block["venue"]["p90"]["adverbs"], block["venue"]
PYEOF
}

# --- T254-T255: a supplement's ledgers and files --------------------------------
test_T254() {
    # Text moved into a supplement outside --base-dir: its ledger row reads as edited away until the supplement is
    # given with --also-file; two ledgers are read together; a missing --also-file fails instead of reading less.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    ledger_fixture "$tmp"
    printf 'Sakai finds that deeper pools change the ranking of runs~\\cite{sakai2008}.\n' > "$tmp/supplement.tex"
    printf 'Deeper pools change the ranking of runs, which we show on three test collections.\n' > "$tmp/evidence/sakai2008.txt"
    printf 'claim\tcite_key\tsnippet\tsource_file\tlevel\n' > "$tmp/ledger-supp.tsv"
    printf 'Sakai finds that deeper pools change the ranking of runs\tsakai2008\tDeeper pools change the ranking of runs\tevidence/sakai2008.txt\tfulltext\n' >> "$tmp/ledger-supp.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp/sections" --ledger "$tmp/ledger.tsv" \
          --ledger "$tmp/ledger-supp.tsv" --json 2>&1)
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
gone=[f for f in d['findings'] if f['kind']=='claim-not-in-manuscript']
assert d['ledger_rows'] == 2 and len(d['ledgers']) == 2, d
assert len(gone) == 1 and gone[0]['location'].startswith('ledger-supp.tsv:'), gone
" || { echo "without the supplement: $out"; rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp/sections" --ledger "$tmp/ledger.tsv" \
          --ledger "$tmp/ledger-supp.tsv" --also-file "$tmp/supplement.tex" --json 2>&1)
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'claim-not-in-manuscript' not in kinds and 'source-file-missing' not in kinds, kinds
assert d['citing_sentences'] == 4, d['citing_sentences']
" || { echo "with the supplement: $out"; rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp/sections" --ledger "$tmp/ledger.tsv" \
          --also-file "$tmp/nowhere.tex" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    [ "$status" != "0" ] && echo "$out" | grep -q "ALSO_FILE_MISSING" || { echo "a missing --also-file passed: $status $out"; return 1; }
}

test_T255() {
    # A supplement's numbers in a ledger of their own: both ledgers are read and a finding names its ledger. With
    # --ledger-files each ledger counts its copies in its own files: a text number that the supplement repeats is not
    # a changed copy. A declared scope that matches no prose file fails instead of reading less.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    printf '\\section{Supplement}\nThe k1 share is $21.0\\%%$ in the first condition, beside the pooled $63.5\\%%$.\n' > "$tmp/supplement.tex"
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\tcopies\n' > "$tmp/numbers.tsv"
    printf '63.5\t0.635\t-\tresults/variance.csv\tpooled,0.635\t1\n' >> "$tmp/numbers.tsv"
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\tcopies\n' > "$tmp/numbers-supp.tsv"
    printf '21.0\t0.210\t-\tresults/variance.csv\tk1,0.210\t1\n' >> "$tmp/numbers-supp.tsv"
    printf '99.9\t0.999\t-\tresults/variance.csv\tk9,0.999\t-\n' >> "$tmp/numbers-supp.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" --ledger "$tmp/numbers.tsv" \
          --ledger "$tmp/numbers-supp.tsv" --json 2>&1)
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert len(d['ledgers']) == 2, d.get('ledgers')
bad=[f for f in d['findings'] if f['kind']=='locator-not-in-artifact']
assert len(bad) == 1 and bad[0]['location'].startswith('numbers-supp.tsv:'), bad
assert [f['location'] for f in d['findings'] if f['kind']=='copies-changed'] == ['numbers.tsv:2'], 'unscoped: the supplement copy counts'
" || { echo "unscoped: $out"; rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" --ledger "$tmp/numbers.tsv" \
          --ledger "$tmp/numbers-supp.tsv" --ledger-files "$tmp/numbers.tsv=sections" \
          --ledger-files "$tmp/numbers-supp.tsv=supplement.tex" --json 2>&1)
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'copies-changed' not in kinds, kinds
assert [f['location'] for f in d['findings'] if f['kind']=='number-not-in-manuscript'] == ['numbers-supp.tsv:3'], 'only the 99.9 row, printed nowhere'
assert d['ledger_files'] == {'numbers.tsv': ['sections'], 'numbers-supp.tsv': ['supplement.tex']}, d['ledger_files']
" || { echo "scoped: $out"; rm -rf "$tmp"; return 1; }
    # a table that is the text ledger's artifact is prose to the supplement's ledger, which counts the copy in it
    mkdir -p "$tmp/tables"
    printf 'k1 & 21.0 \\\\\n' > "$tmp/tables/k.tex"
    printf '21.0\t21.0\t-\ttables/k.tex\tk1 & 21.0\t-\n' >> "$tmp/numbers.tsv"
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\tcopies\n21.0\t0.210\t-\tresults/variance.csv\tk1,0.210\t2\n' > "$tmp/numbers-supp.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" --ledger "$tmp/numbers.tsv" \
          --ledger "$tmp/numbers-supp.tsv" --ledger-files "$tmp/numbers.tsv=sections" \
          --ledger-files "$tmp/numbers-supp.tsv=supplement.tex,tables/*.tex" --json 2>&1)
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert not [f for f in d['findings'] if f['kind']=='copies-changed'], [f for f in d['findings'] if f['kind']!='unledgered-number']
" || { echo "a table the other ledger draws from was not counted: $out"; rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" --ledger "$tmp/numbers.tsv" \
          --ledger-files "$tmp/numbers.tsv=chapters" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    [ "$status" != "0" ] && echo "$out" | grep -q "LEDGER_FILES_MATCH_NOTHING" \
        || { echo "a scope that matches nothing passed: $status $out"; return 1; }
}

# --- T259-T266: the claim ledger separates a found snippet from a read one, and claims with no \cite are still claims
# (spec docs/specs/2026-09-30-claim-ledger-reading.md). Synthetic sources and sentences throughout.
reading_fixture() {
    # $1 = dir. One sentence whose row holds a real snippet about something else (and a number the source does not
    # give); one claim supported by two rows; one sentence that points at "the benchmarks cited here" with no \cite;
    # one that names a registered work with no \cite; one cited negative claim with no row.
    mkdir -p "$1/sections" "$1/sources"
    cat > "$1/sections/s.tex" <<'EOF'
\section{Related work}
FooNet reported a speed of ninety frames a second on the test clips~\cite{foo}.
BarBench showed that lighting and background both change the scores~\cite{bar}.
The tools cited here handle only printed text.
BarBench, whose authors fixed the lighting, is the closest benchmark.
Earlier work did not test handwritten text~\cite{foo}.
EOF
    cat > "$1/refs.bib" <<'EOF'
@inproceedings{foo, title={FooNet}, author={A. Author}, year={2020}}
@inproceedings{bar, title={BarBench: a benchmark}, shorttitle={BarBench}, author={B. Author}, year={2021}}
EOF
    printf 'The dataset contains ten thousand clips. We report a speed of seventy one frames a second on the test clips.\n' > "$1/sources/foo.txt"
    printf 'We fix the lighting. The background is also shown to change the scores.\n' > "$1/sources/bar.txt"
    printf 'claim\tcite_key\tsnippet\tsource_file\tlevel\tread\tversion\n' > "$1/ledger.tsv"
    printf 'FooNet reported a speed of ninety frames a second on the test clips\tfoo\tThe dataset contains ten thousand clips.\tsources/foo.txt\tfulltext\t\t\n' >> "$1/ledger.tsv"
    printf 'BarBench showed that lighting and background both change the scores\tbar\tWe fix the lighting.\tsources/bar.txt\tfulltext\t\tarXiv v2\n' >> "$1/ledger.tsv"
    printf 'BarBench showed that lighting and background both change the scores\tbar\tThe background is also shown to change the scores.\tsources/bar.txt\tfulltext\t\t\n' >> "$1/ledger.tsv"
}

reading_json() {
    python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$1" --ledger "$1/ledger.tsv" --bib "$1/refs.bib" --json "${@:2}" 2>&1
}

test_T259() {
    # A found snippet is not a read one: a numeric claim whose snippets hold none of its numbers is a finding until an
    # author has read it; the report counts found, draft-read and author-read rows.
    local tmp out status out2
    tmp=$(mktemp -d) || return 1
    reading_fixture "$tmp"
    out=$(reading_json "$tmp"); status=$?
    python3 - "$tmp/ledger.tsv" <<'EOF'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().split("\n")
parts = lines[1].split("\t")
parts[5] = "author: the snippet counts clips; the sentence adds a speed of ninety frames the source does not give"
lines[1] = "\t".join(parts)
open(p, "w", encoding="utf-8").write("\n".join(lines))
EOF
    out2=$(reading_json "$tmp")
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
u=[f for f in d['findings'] if f['kind']=='unread-high-risk']
assert len(u)==1 and 'ninety' in u[0]['detail'] and not u[0].get('prompt'), u
assert d['reading']=={'found':3,'author':0,'draft':0,'unread':3}, d['reading']
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1 before the reading, got $status"; return 1; }
    echo "$out2" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert not [f for f in d['findings'] if f['kind']=='unread-high-risk'], d['findings']
assert d['reading']['author']==1, d['reading']
" || return 1
}

test_T260() {
    # A claim that is neither negative nor scoped nor numeric is counted as not read, and is not a finding.
    local tmp out
    tmp=$(mktemp -d) || return 1
    reading_fixture "$tmp"
    out=$(reading_json "$tmp")
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
u=[f for f in d['findings'] if f['kind']=='unread-high-risk']
assert len(u)==1 and all('bar' not in f['cite_key'] for f in u), u
assert d['reading']['unread']==3, d['reading']
" || return 1
    # The same claim made negative, then scoped, is high-risk.
    local word kind
    for pair in "never change:negative" "only lighting and background both change:scope"; do
        word=${pair%%:*}; kind=${pair##*:}
        tmp=$(mktemp -d) || return 1
        reading_fixture "$tmp"
        if [ "$kind" = "negative" ]; then
            sed -i.bak "s/both change/$word/" "$tmp/sections/s.tex" "$tmp/ledger.tsv"
        else
            sed -i.bak "s/lighting and background both change/$word/" "$tmp/sections/s.tex" "$tmp/ledger.tsv"
        fi
        out=$(reading_json "$tmp")
        rm -rf "$tmp"
        echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
u=[f for f in d['findings'] if f['kind']=='unread-high-risk' and f['cite_key']=='bar']
assert len(u)==1 and u[0]['detail'].startswith('$kind'), (u, '$kind')
" || return 1
    done
}

test_T261() {
    # "The benchmarks cited here ..." with no \cite is listed in the full scan, and is a hard finding in gate mode
    # when this change added it.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    reading_fixture "$tmp"
    out=$(reading_json "$tmp")
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
u=[f for f in d['findings'] if f['kind']=='uncited-literature-claim']
assert len(u)==1 and u[0]['prompt'] and 'cited here' in u[0]['detail'], u
" || { rm -rf "$tmp"; return 1; }
    (cd "$tmp" && git init -q && git add -A && git -c user.email=t@t -c user.name=t commit -qm base) || { rm -rf "$tmp"; return 1; }
    printf 'Prior studies handle only colour photos.\n' >> "$tmp/sections/s.tex"
    out=$(reading_json "$tmp" --gate-since HEAD); status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
u=[f for f in d['findings'] if f['kind']=='uncited-literature-claim']
new=[f for f in u if not f['prompt']]
assert len(new)==1 and 'Prior studies' in new[0]['detail'], u
assert any(f['prompt'] and 'cited here' in f['detail'] for f in u), u
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1 in gate mode, got $status"; return 1; }
}

test_T262() {
    # A work the bibliography names (shorttitle) mentioned with no \cite is listed; the report says how many cited
    # keys have no name.
    local tmp out
    tmp=$(mktemp -d) || return 1
    reading_fixture "$tmp"
    out=$(reading_json "$tmp")
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
u=[f for f in d['findings'] if f['kind']=='named-work-without-cite']
assert len(u)==1 and 'BarBench' in u[0]['detail'] and u[0]['cite_key']=='bar', u
assert d['names']=={'named_works':1,'cited_keys_without_name':1}, d['names']
" || return 1
}

test_T263() {
    # "Earlier work did not evaluate X~\cite{foo}" with no row is a finding, not a credit prompt.
    local tmp out
    tmp=$(mktemp -d) || return 1
    reading_fixture "$tmp"
    out=$(reading_json "$tmp")
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
u=[f for f in d['findings'] if f['kind']=='unledgered-negative-claim']
assert len(u)==1 and not u[0].get('prompt') and 'did not test' in u[0]['detail'], u
assert not [f for f in d['findings'] if f['kind']=='unledgered-credit' and 'did not' in f['detail']], d['findings']
" || return 1
}

test_T264() {
    # --pairs puts every snippet of one claim under it, with the version the evidence came from.
    local tmp out
    tmp=$(mktemp -d) || return 1
    reading_fixture "$tmp"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" --ledger "$tmp/ledger.tsv" --pairs 2>&1)
    rm -rf "$tmp"
    printf '%s\n' "$out" | python3 -c "
import sys
t=sys.stdin.read()
block=t.split('claim: BarBench showed')[1].split('claim:')[0]
assert '(2 snippets)' in block, block
assert block.count('snippet:')==2 and 'arXiv v2' in block, block
" || return 1
}

test_T265() {
    # A row the author read as wrong lists the other sentences that cite the same key, to read again.
    local tmp out
    tmp=$(mktemp -d) || return 1
    reading_fixture "$tmp"
    python3 - "$tmp/ledger.tsv" <<'EOF'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().split("\n")
parts = lines[1].split("\t")
parts[5] = "author: wrong, the source reports seventy one frames"
lines[1] = "\t".join(parts)
open(p, "w", encoding="utf-8").write("\n".join(lines))
EOF
    out=$(reading_json "$tmp")
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
u=[f for f in d['findings'] if f['kind']=='recheck-same-key']
assert len(u)==1 and u[0]['prompt'] and 'Earlier work did not test' in u[0]['sentence'], u
" || return 1
}

test_T266() {
    # The changed-sentence audit names the claim-ledger rows an edit takes a bound claim out of; without a ledger it
    # does not; a ledger that is not there is said.
    local tmp out out2 out3
    tmp=$(mktemp -d) || return 1
    reading_fixture "$tmp"
    mkdir -p "$tmp/cur/sections" "$tmp/base/sections"
    cp "$tmp/sections/s.tex" "$tmp/base/sections/"
    sed 's/a speed of ninety frames a second/a high speed/' "$tmp/sections/s.tex" > "$tmp/cur/sections/s.tex"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/cur" --base "$tmp/base" --ledger "$tmp/ledger.tsv" --json 2>&1)
    out2=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/cur" --base "$tmp/base" --json 2>&1)
    out3=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/cur" --base "$tmp/base" --ledger "$tmp/nope.tsv" --json 2>&1)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
b=[s for s in d['sentences'] if 'bound_in_ledger' in s['flags']]
assert len(b)==1 and b[0]['ledger_rows']==['ledger.tsv:2'], d['sentences']
" || return 1
    echo "$out2" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert not [s for s in d['sentences'] if 'bound_in_ledger' in s['flags']], d['sentences']
" || return 1
    echo "$out3" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['ledgers_missing'] and d['ledgers_missing'][0].endswith('nope.tsv'), d.get('ledgers_missing')
" || return 1
}

test_T267() {
    # Measured on one real ledger, four kinds of words made most high-risk hits noise: "one" as a determiner, digits
    # inside a name, "first ... then" as a sequence, and "-only" inside a compound. None of them makes a claim high-risk;
    # a standalone count and "the first" still do.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/sections" "$tmp/sources"
    cat > "$tmp/sections/s.tex" <<'EOF'
\section{Related work}
One method sorts the photos by colour~\cite{a}.
The model ResNet50-v1.5 labels the photos~\cite{b}.
The tool first crops the photo and then resizes it~\cite{c}.
A text-only baseline ignores the photo~\cite{d}.
The survey covers seven datasets~\cite{e}.
This was the first benchmark of its kind~\cite{f}.
EOF
    printf 'Some words that support nothing in particular.\n' > "$tmp/sources/x.txt"
    printf 'claim\tcite_key\tsnippet\tsource_file\tlevel\n' > "$tmp/ledger.tsv"
    local k claim
    while IFS='|' read -r k claim; do
        printf '%s\t%s\tSome words that support nothing in particular.\tsources/x.txt\tfulltext\n' "$claim" "$k" >> "$tmp/ledger.tsv"
    done <<'EOF'
a|One method sorts the photos by colour
b|The model ResNet50-v1.5 labels the photos
c|The tool first crops the photo and then resizes it
d|A text-only baseline ignores the photo
e|The survey covers seven datasets
f|This was the first benchmark of its kind
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" --ledger "$tmp/ledger.tsv" --json 2>&1)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
keys=sorted(f['cite_key'] for f in d['findings'] if f['kind']=='unread-high-risk')
assert keys==['e','f'], keys
" || return 1
}

run_test "T2  symlink corruption + repair"        test_T2
run_test "T3  sync drift detection + restore"     test_T3
run_test "T4  CLAUDE.md edit propagates to both"  test_T4
run_test "T5  missing marker aborts sync"         test_T5
run_test "T8  sync is idempotent"                 test_T8
run_test "T9  make init aborts without tty"       test_T9
run_test "T10 core.fileMode auto-fix"             test_T10
run_test "T11 no CLAUDE_SKILL_DIR in skill files" test_T11
run_test "T12 no export_output in skill files"   test_T12
run_test "T13 no revisiting status enum"         test_T13
run_test "T14 no deprecated vocab in /map+/note" test_T14
run_test "T15 no compile_pdf.py references"      test_T15
run_test "T16 no PDF export claim in setup docs" test_T16
run_test "T17 Python 3.8 import safety"           test_T17
run_test "T18 allowed-tools sanity (/map+/verify)" test_T18
run_test "T19 phantom citation (Harvard)"          test_T19
run_test "T20 unused citation (Harvard)"           test_T20
run_test "T21 style-outlier (mixed)"               test_T21
run_test "T22 format-comma (APA in Harvard)"       test_T22
run_test "T23 format-comma (Harvard in APA)"       test_T23
run_test "T24 notes-source-malformed (Tier 0)"     test_T24
run_test "T25 etal threshold (APA 3 authors)"      test_T25
run_test "T26 clean Chicago Author-Date"           test_T26
run_test "T27 MLA unused (lastname pair)"          test_T27
run_test "T28 numeric-gap (IEEE [3] missing)"      test_T28
run_test "T29 clean Vancouver"                     test_T29
run_test "T30 clean GB/T 7714-2015 (CJK punct)"    test_T30
run_test "T31 etal threshold (Harvard 4 authors)"  test_T31
run_test "T32 repair clear error on unwritable .agents" test_T32
run_test "T33 public content scan is clean"        test_T33
run_test "T34 internal Superpowers plans removed"  test_T34
run_test "T35 British English audit detects US forms" test_T35
run_test "T36 British English fixer applies safe replacements" test_T36
run_test "T37 citation safe-fix proposes Harvard comma fix" test_T37
run_test "T38 citation safe-fix applies to temp project" test_T38
run_test "T39 logic audit detects paragraph issues" test_T39
run_test "T40 verify-refs accepts valid BibTeX offline" test_T40
run_test "T41 verify-refs flags duplicate/arXiv issues" test_T41
run_test "T42 new skills have Claude dirs and Agent symlinks" test_T42
run_test "T43 README documents new local agent skills" test_T43
run_test "T44 no private/project-specific content in public surfaces" test_T44
run_test "T45 verify-refs Crossref fixture verifies metadata" test_T45
run_test "T46 verify-refs flags Crossref title mismatch" test_T46
run_test "T47 verify-refs flags Crossref year mismatch" test_T47
run_test "T48 verify-refs arXiv fixture verifies metadata" test_T48
run_test "T49 verify-refs documents online flags" test_T49
run_test "T125 verify-refs parses unbraced numeric fields" test_T125
run_test "T126 verify-refs preserves nested-brace values" test_T126
run_test "T50 canonical skills tree is exposed 1:1 via .agents/skills" test_T50
run_test "T54 release packet validator accepts a clean packet" test_T54
run_test "T55 release packet validator rejects invalid evidence state" test_T55
run_test "T56 release packet validator rejects missing columns" test_T56
run_test "T57 release packet validator rejects local paths and placeholders" test_T57
run_test "T58 release packet validator stays local-only" test_T58
run_test "T59 local-agent docs avoid skill drift" test_T59
run_test "T60 verify-refs accepts Markdown BibTeX fences" test_T60
run_test "T61 productization docs and demo structure exist" test_T61
run_test "T62 demo project validates with existing checkers" test_T62
run_test "T63 productization docs keep local links valid" test_T63
run_test "T64 thesis-control packet accepts bounded edit case" test_T64
run_test "T65 thesis-control catches distorted edit case" test_T65
run_test "T66 thesis-control scaffold creates draft packet" test_T66
run_test "T67 thesis-control strict mode requires audits for applied edits" test_T67
run_test "T68 thesis-control scaffold rejects empty excerpts" test_T68
run_test "T69 thesis-control rejects unsafe identifiers" test_T69
run_test "T70 thesis-control rejects uninspectable source paths" test_T70
run_test "T71 thesis-control accepts relative output directories" test_T71
run_test "T72 thesis-control rejects orphan edit contracts" test_T72
run_test "T73 lost-in-conversation bench validates" test_T73
run_test "T74 thesis-control escalates repeated revisions" test_T74
run_test "T75 thesis-control blocks fourth revision without escalation" test_T75
run_test "T76 thesis-control allows fourth revision after approved escalation" test_T76
run_test "T77 thesis-control rejects invalid revision escalation links" test_T77
run_test "T78 thesis-control scaffold emits revision tracking" test_T78
run_test "T79 thesis-control upgrades legacy revision tracking" test_T79
run_test "T80 revision escalation fixture blocks then releases fourth edit" test_T80
run_test "T81 revision escalation requires a new gate after another three failures" test_T81
run_test "T82 non-strict checker accepts legacy packets while strict requires upgrade" test_T82
run_test "T83 strict checker blocks applied edits pending human review" test_T83
run_test "T84 revision escalation counts only resolved failed audits" test_T84
run_test "T85 thesis-control rejects contradictory resolved audit outcomes" test_T85
run_test "T86 one escalation cannot unlock multiple failure cycles" test_T86
run_test "T87 non-applied contracts do not count as failed attempts" test_T87
run_test "T88 scaffold preserves unique sequential revision attempts" test_T88
run_test "T89 revision escalation rejects duplicate trigger contracts" test_T89
run_test "T90 revision escalation requires one row per trigger set" test_T90
run_test "T91 thesis-control rejects duplicate CSV headers" test_T91
run_test "T92 thesis-control reports malformed CSV rows without traceback" test_T92
run_test "T93 strict thesis-control requires schema v3 escalation fields" test_T93
run_test "T94 cycle gate approval requires a completed failure group" test_T94
run_test "T95 early diagnostics never close a failure cycle" test_T95
run_test "T96 cycle gates require exact trigger count and attempt boundary" test_T96
run_test "T97 scaffold rejects malformed headers without mutation" test_T97
run_test "T98 scaffold collisions leave the packet unchanged" test_T98
run_test "T99 scaffold default contract IDs follow attempt numbers" test_T99
run_test "T100 scaffold rejects extension columns without mutation" test_T100
run_test "T101 migration rejects malformed escalation without mutation" test_T101
run_test "T102 migration rejects partial revision metadata without mutation" test_T102
run_test "T103 migration converts v2 escalation rows deterministically" test_T103
run_test "T104 migration rejects ambiguous v2 escalation rows without mutation" test_T104
run_test "T105 migration preserves extensions and is idempotent" test_T105
run_test "T106 checker rejects conflicting resolved audits and de-duplicates failures" test_T106
run_test "T107 cycle gates require trigger contracts in attempt order" test_T107
run_test "T108 scaffold validates the complete candidate packet before mutation" test_T108
run_test "T109 scaffold and migration reject internal symlink paths" test_T109
run_test "T110 batch rollback and invalid UTF-8 fail cleanly" test_T110
run_test "T111 empty and invalid audit outcomes return located issues" test_T111
test_T127() {
    # The point of the fingerprint audit is dispersion, not frequency. Two
    # documents use the same construction at the same rate; one spreads it
    # evenly, the other clusters it. The audit must separate them.
    local tmp out
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
filler = ("The encoder ranks each candidate image against the query text and "
          "records the position of the correct one for every technique in turn. ")
marked = "The score reflects the source of the page rather than its content. "
# same count (12) and same length; spread evenly vs gathered into two
# clusters separated by a drought. A single run of consecutive occurrences
# is NOT bursty -- its internal gaps are as regular as an even spread.
even = "".join(filler * 6 + marked for _ in range(12))
bursty = (filler * 24 + (marked + filler) * 6
          + filler * 24 + (marked + filler) * 6 + filler * 24)
(d / "even.txt").write_text(even, encoding="utf-8")
(d / "bursty.txt").write_text(bursty, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/even.txt" --json 2>&1) || true
    local even_cv
    even_cv=$(echo "$out" | python3 -c "import json,sys; print(json.load(sys.stdin)['metrics']['contrast_gap_cv']['value'])")
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/bursty.txt" --json 2>&1) || true
    local bursty_cv
    bursty_cv=$(echo "$out" | python3 -c "import json,sys; print(json.load(sys.stdin)['metrics']['contrast_gap_cv']['value'])")
    rm -rf "$tmp"
    python3 - "$even_cv" "$bursty_cv" <<'PYEOF'
import sys
even, bursty = float(sys.argv[1]), float(sys.argv[2])
# even use is near-regular; bunched use is far from it
assert even < 0.35, "even text should have low gap CV, got %r" % even
assert bursty > even * 2, "bunched text should have higher gap CV (%r vs %r)" % (bursty, even)
PYEOF
}

test_T128() {
    # Percentiles are withheld when the baseline is too small to support them,
    # and a missing target is a usage error rather than an empty report.
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
body = ("The retrieval pool holds one relevant image for every query. "
        "Each candidate is scored and ranked by cosine similarity. ") * 60
(d / "target.txt").write_text(body, encoding="utf-8")
(d / "base" / "one.txt").write_text(body, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/target.txt" \
            --baseline "$tmp/base" --json 2>&1) || true
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['baseline_sufficient'] is False; assert 'percentile' not in d['metrics']['semicolon_per_1k']" || { rm -rf "$tmp"; return 1; }
    python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/nope.txt" >/dev/null 2>&1
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 2 ]]
}

test_T129() {
    # A manuscript that advertises a concept in its keywords while citing no
    # source for it anywhere is using a field's vocabulary without its
    # literature. That is the finding this audit exists for.
    local tmp out
    tmp=$(mktemp -d) || return 1
    cat > "$tmp/refs.bib" <<'EOF'
@article{smith2020thing, title={A Thing}, author={Smith, Jane}, year={2020}, journal={J. Things}}
EOF
    cat > "$tmp/main.tex" <<'EOF'
\keywords{Shortcut Learning, Construct Validity}
\begin{document}
We evaluate retrieval over a pool where $K \in \{1,5,10\}$ and report a shortcut
that carries the score. Construct validity is what is at stake here.

The pool holds many images and the queries are short. The pool holds many images
and the queries are short. The pool holds many images and the queries are short.
The pool holds many images and the queries are short. The pool holds many images
and the queries are short. The pool holds many images and the queries are short.
The pool holds many images and the queries are short. The pool holds many images
and the queries are short. The pool holds many images and the queries are short.

Prior work on unrelated things is relevant here~\cite{smith2020thing}.
\end{document}
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-positioning.py --base-dir "$tmp" --json 2>&1)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[i['kind'] for i in d['issues']]
details=' '.join(i['detail'] for i in d['issues'])
assert kinds.count('unsourced-keyword')>=2, kinds
assert 'Shortcut Learning' in details and 'Construct Validity' in details, details
"
}

test_T130() {
    # Two ways the audit could lie. Set notation must not read as a numeric
    # citation -- it did, and a manuscript full of \$K \in \{1,5,10\}\$ looked
    # fully cited while citing nothing. And one source for a named procedure is
    # enough; flagging every later mention buries the finding.
    local tmp out
    tmp=$(mktemp -d) || return 1
    cat > "$tmp/refs.bib" <<'EOF'
@article{bh1995, title={Controlling the FDR}, author={Benjamini, Y.}, year={1995}, journal={JRSSB}}
EOF
    cat > "$tmp/main.tex" <<'EOF'
\keywords{Retrieval}
\begin{document}
We correct with the Benjamini--Hochberg procedure~\cite{bh1995} over $K \in \{1,5,10\}$.

Retrieval is measured at each $K \in \{1,5,10\}$ and the Benjamini correction
applies throughout.

We also run a permutation test at $K \in \{1,5,10\}$.
\end{document}
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-positioning.py --base-dir "$tmp" --json 2>&1)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
m=[i['detail'] for i in d['issues'] if i['kind']=='uncited-method']
assert not any('Benjamini' in x for x in m), 'cited once is enough: %r' % m
assert any('permutation' in x for x in m), 'uncited method missed: %r' % m
"
}

run_test "T112 argument governance validator accepts a clean packet" test_T112
run_test "T113 argument governance validator flags weak main support" test_T113
run_test "T114 self-review packet validator accepts clean-room manifest" test_T114
run_test "T115 self-review packet validator rejects contamination" test_T115
run_test "T116 project-intent fixture blocks domain drift and accepts alignment" test_T116
run_test "T117 global audit cannot pass recorded project-level drift" test_T117
run_test "T118 strict thesis-control requires project-intent files" test_T118
run_test "T119 project-intent amendments require explicit lineage" test_T119
run_test "T120 scaffold creates an unapproved project-intent gate" test_T120
run_test "T121 scaffold populates header-only project-intent files" test_T121
run_test "T122 project-intent migration creates a blocked draft atomically" test_T122
run_test "T123 project-intent migration rejects partial schema without mutation" test_T123
run_test "T124 project-intent migration normalises direct-call roots" test_T124
test_T131() {
    # lag-1 must not join the spans on either side of a dropped one.
    # Both documents have the SAME length series -- three long, three short --
    # so a naive filter-then-correlate returns exactly the same value for each.
    # The spliced one puts an over-length span between two long sentences,
    # which destroys twenty genuine long-long adjacencies; honouring the gaps
    # therefore has to report a lower value than the unspliced document.
    local tmp a b
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
long_s = ("The encoder ranks every candidate image against the query text and "
          "records the position of the correct plate for each of the eighteen "
          "techniques in turn under this pool. ")
short_s = "The null is one in ninety. "
splice = "Filler " * 150 + ". "
# three long then three short: four same-class adjacencies against two
# crossings per period, so the series clusters and lag-1 is clearly positive
plain = (long_s * 3 + short_s * 3) * 20
spliced = (long_s + splice + long_s * 2 + short_s * 3) * 20
(d / "plain.txt").write_text(plain, encoding="utf-8")
(d / "spliced.txt").write_text(spliced, encoding="utf-8")
PYEOF
    a=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/plain.txt" --json 2>&1 \
        | python3 -c "import json,sys; print(json.load(sys.stdin)['metrics']['sentence_length_lag1']['value'])")
    b=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/spliced.txt" --json 2>&1 \
        | python3 -c "import json,sys; print(json.load(sys.stdin)['metrics']['sentence_length_lag1']['value'])")
    rm -rf "$tmp"
    python3 - "$a" "$b" <<'PYEOF'
import sys
a, b = float(sys.argv[1]), float(sys.argv[2])
assert a > 0.2, "long-long short-short should cluster, got %r" % a
assert b < a - 0.1, "the dropped spans were joined to their neighbours (%r vs %r)" % (b, a)
PYEOF
}

test_T132() {
    # A baseline that contains the authors' own work is partly the thing being
    # measured, and it is often their paper that sets the extreme. --exclude
    # must remove it from the corpus and say so.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
# the baseline loop wants at least 1500 words per document
calm = "The pool holds one relevant image for every query in this evaluation. " * 150
loud = "The pool holds one image; the query is text; the model is frozen. " * 150
(d / "target.txt").write_text(calm, encoding="utf-8")
# Each baseline paper is semicolon-free like the target but worded differently.
# They used to be verbatim copies of the target, which was convenient until the
# baseline scan started reading a verbatim copy as exactly what it is: a draft
# of the target sitting in its own baseline. The distribution this test needs
# survives the rewording; the contamination does not.
papers = [
    "Sediment cores from the northern shelf preserve annual laminations of winter runoff. ",
    "The compiler rewrites every loop whose bounds are known before the build begins. ",
    "Participants rated fourteen photographs and then described what they had noticed. ",
    "Orbital decay is dominated by atmospheric drag below six hundred kilometres. ",
    "Enzyme activity fell above forty degrees and did not recover on later cooling. ",
    "Rainfall totals were logged hourly at nine stations across the upper catchment. ",
]
for i, body in enumerate(papers):
    filled = body * 200
    assert len(filled.split()) >= 1500, "fixture %d is too short" % i
    (d / "base" / ("paper%d.txt" % i)).write_text(filled, encoding="utf-8")
(d / "base" / "ours2025.txt").write_text(loud, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/target.txt" \
            --baseline "$tmp/base" --json 2>&1) || true
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['baseline_documents']==7, d['baseline_documents']; assert d['metrics']['semicolon_per_1k']['baseline_max'] > 5" || { rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/target.txt" \
            --baseline "$tmp/base" --exclude 'ours*' --json 2>&1) || true
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['baseline_documents']==6, d['baseline_documents']; assert d['baseline_excluded']==['ours2025.txt'], d['baseline_excluded']; assert d['metrics']['semicolon_per_1k']['baseline_max'] < 1"
}

test_T133() {
    # An inline author-year citation after a full stop is not a sentence.
    # Allowing "(" to open one fragments a PDF-derived baseline in proportion
    # to its citation style, which is not a property of its prose.
    local tmp cv
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
body = ("The encoder scores each candidate image against the query text and "
        "records where the correct plate lands in the ranking for this pool. ")
frag = "(2019); Smith et al. "
(d / "cited.txt").write_text((body + frag) * 40, encoding="utf-8")
PYEOF
    cv=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/cited.txt" --json 2>&1 \
         | python3 -c "import json,sys; print(json.load(sys.stdin)['metrics']['sentence_length_cv']['value'])")
    rm -rf "$tmp"
    python3 - "$cv" <<'PYEOF'
import sys
cv = float(sys.argv[1])
assert cv < 0.2, "citation fragments were counted as sentences (CV %r)" % cv
PYEOF
}

test_T134() {
    # Package loading and macro definitions are not prose. Counting them
    # inflates the word total that every per-1k rate is divided by.
    local tmp plain pre
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
body = "The pool holds one relevant image for every query in this evaluation. " * 40
(d / "plain.tex").write_text("\\begin{document}\n" + body + "\n\\end{document}\n",
                             encoding="utf-8")
(d / "pre.tex").write_text(
    "\\documentclass{acmart}\n" + "\\usepackage{amsmath} % maths support here\n" * 200
    + "\\begin{document}\n" + body + "\n\\end{document}\n", encoding="utf-8")
PYEOF
    plain=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/plain.tex" --json 2>&1 \
            | python3 -c "import json,sys; print(json.load(sys.stdin)['target_words'])")
    pre=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/pre.tex" --json 2>&1 \
          | python3 -c "import json,sys; print(json.load(sys.stdin)['target_words'])")
    rm -rf "$tmp"
    [[ "$plain" -eq "$pre" ]]
}

test_T139() {
    # The precondition the method states in prose -- the baseline holds none of
    # the author's own work -- used to be enforced by the caller remembering to
    # pass --exclude, and `baseline_excluded: []` read the same whether it had
    # been checked or never considered. A baseline carrying a draft of the
    # target must now withhold percentiles and name the file.
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
# The target needs a few hundred DISTINCT 4-grams, because the scan requires an
# absolute count as well as a share -- a share alone flags any text opening
# with the same stock phrase. One sentence repeated yields barely a dozen.
# Numbering the sentences does not help either: the n-gram tokeniser is
# [a-z']+, so digits are dropped and every numbered sentence collapses onto
# the same 4-grams. A varying WORD is what makes them distinct.
import itertools
_tokens = ["".join(c) for c in itertools.product("abcdefgh", repeat=3)]
target = "".join(
    "The %s stage scored the candidate pool and recorded the rank of the item. " % tok
    for tok in _tokens[:220])
(d / "target.txt").write_text(target, encoding="utf-8")
(d / "base" / "self_draft.txt").write_text(
    target + "One further remark closes the draft. ", encoding="utf-8")
others = [
    "Sediment cores from the northern shelf preserve annual laminations that record winter runoff. Each layer is counted twice and its thickness measured against a reference scale. ",
    "The compiler rewrites every loop whose bounds are known at build time and emits a specialised body. Register pressure is measured after each pass and reported per function. ",
    "Participants rated fourteen photographs on a seven point scale and then described what they noticed. Ratings were collected before any discussion took place. ",
    "Orbital decay is dominated by atmospheric drag below six hundred kilometres. The residual acceleration is fitted over successive arcs and subtracted. ",
    "Enzyme activity fell sharply above forty degrees and did not recover on cooling. Duplicate assays were run on separate days with fresh substrate. ",
]
for i, body in enumerate(others):
    # 1500 words is the audit's own floor for admitting a baseline document.
    # At 70 repeats the shortest of these fell under it, the baseline dropped
    # to four, and the test failed for a reason that had nothing to do with
    # what it asserts. The fixture now checks its own precondition.
    filled = body * 90
    assert len(filled.split()) >= 1500, "fixture %d is too short" % i
    (d / "base" / ("other%d.txt" % i)).write_text(filled, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py \
            --target "$tmp/target.txt" --baseline "$tmp/base" --json 2>/dev/null)
    rc=$?
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['preconditions_checked'] is False, 'precondition should not read as met'
assert d['overlap_waived'] is False, 'nothing was waived here'
names = [s['file'] for s in d['baseline_suspect']]
assert names == ['self_draft.txt'], 'expected only the draft flagged, got %r' % names
assert 'percentile' not in d['metrics']['semicolon_per_1k'], 'percentiles must be withheld'
assert d['outliers'] == [], 'no outliers without percentiles -- which is why rc must not be 0'
" || { rm -rf "$tmp"; return 1; }
    # 2, not 1: withheld percentiles produce no outliers, so a contaminated run
    # would otherwise exit 0 and read as a pass.
    [[ "$rc" -eq 2 ]] || { rm -rf "$tmp"; return 1; }

    # Excluding it restores the measurement.
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py \
            --target "$tmp/target.txt" --baseline "$tmp/base" \
            --exclude 'self_draft.txt' --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['preconditions_checked'] is True
assert d['baseline_suspect'] == []
assert d['exclude_patterns'] == ['self_draft.txt']
assert 'percentile' in d['metrics']['semicolon_per_1k']
"
}

test_T140() {
    # --allow-overlap decides whether percentiles are withheld. It does not
    # decide whether the precondition holds. Reporting preconditions_checked
    # true because a waiver was passed would rebuild the ambiguous green light
    # the scan exists to remove -- which the first draft of this feature did.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
# The target needs a few hundred DISTINCT 4-grams, because the scan requires an
# absolute count as well as a share -- a share alone flags any text opening
# with the same stock phrase. One sentence repeated yields barely a dozen.
# Numbering the sentences does not help either: the n-gram tokeniser is
# [a-z']+, so digits are dropped and every numbered sentence collapses onto
# the same 4-grams. A varying WORD is what makes them distinct.
import itertools
_tokens = ["".join(c) for c in itertools.product("abcdefgh", repeat=3)]
target = "".join(
    "The %s stage scored the candidate pool and recorded the rank of the item. " % tok
    for tok in _tokens[:220])
(d / "target.txt").write_text(target, encoding="utf-8")
(d / "base" / "self_draft.txt").write_text(target, encoding="utf-8")
others = [
    "Sediment cores from the northern shelf preserve annual laminations that record winter runoff. Each layer is counted twice and its thickness measured against a reference scale. ",
    "The compiler rewrites every loop whose bounds are known at build time and emits a specialised body. Register pressure is measured after each pass and reported per function. ",
    "Participants rated fourteen photographs on a seven point scale and then described what they noticed. Ratings were collected before any discussion took place. ",
    "Orbital decay is dominated by atmospheric drag below six hundred kilometres. The residual acceleration is fitted over successive arcs and subtracted. ",
    "Enzyme activity fell sharply above forty degrees and did not recover on cooling. Duplicate assays were run on separate days with fresh substrate. ",
]
for i, body in enumerate(others):
    # 1500 words is the audit's own floor for admitting a baseline document.
    # At 70 repeats the shortest of these fell under it, the baseline dropped
    # to four, and the test failed for a reason that had nothing to do with
    # what it asserts. The fixture now checks its own precondition.
    filled = body * 90
    assert len(filled.split()) >= 1500, "fixture %d is too short" % i
    (d / "base" / ("other%d.txt" % i)).write_text(filled, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py \
            --target "$tmp/target.txt" --baseline "$tmp/base" --allow-overlap --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert 'percentile' in d['metrics']['semicolon_per_1k'], 'the waiver should restore percentiles'
assert d['overlap_waived'] is True, 'the waiver should be recorded'
assert d['preconditions_checked'] is False, 'a waiver is not a met precondition'
assert len(d['baseline_suspect']) == 1, 'the suspect stays visible in the report'
"
}

test_T169() {
    # Checking nothing is not a pass. On a tree without chapters/**/*.md the
    # fidelity audit used to return `findings: []` with exit 0 -- byte-identical
    # to a clean pass over a corpus it had fully read. It now exits 2 with
    # nothing_checked: true and says what it did not read; and when a corpus
    # exists, the denominators that say how much was read are in the payload.
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/empty/sections" "$tmp/real/chapters"
    printf 'Rescored after the second pass \\citep{smith2019}.\n' > "$tmp/empty/sections/s1.tex"
    printf 'The pool was rescored after the second pass (Smith, 2019).\n' \
        > "$tmp/real/chapters/ch1.md"
    out=$(node .claude/skills/audit/scripts/audit-citation-fidelity.mjs \
            --base-dir "$tmp/empty" --json 2>"$tmp/stderr")
    rc=$?
    # Exit 2 alone is not the signal. The audit once also exited 2 when a
    # dependency it imported was not built, and on CI that read as the
    # intended failure until json.load met an empty string. The payload has
    # to say nothing_checked itself; a run that produced no payload is
    # reported with its reason, not as either verdict.
    if ! printf '%s' "$out" | python3 -c "import json, sys; json.load(sys.stdin)" 2>/dev/null; then
        printf '  T169: the audit produced no payload (rc=%s): %s\n' "$rc" "$(head -c 200 "$tmp/stderr")"
        rm -rf "$tmp"; return 1
    fi
    [[ "$rc" -eq 2 ]] || { rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['nothing_checked'] is True
assert d['sentences_checked'] == 0 and d['citations_checked'] == 0
nc = d['not_covered']
assert nc['latex_cite_commands'] == 1, nc
assert nc['latex_distinct_cite_keys'] == 1, nc
assert nc['latex_files_top'] and nc['latex_files_top'][0][1] == 1, nc
" || { rm -rf "$tmp"; return 1; }
    out=$(node .claude/skills/audit/scripts/audit-citation-fidelity.mjs \
            --base-dir "$tmp/real" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['nothing_checked'] is False
assert d['corpus_files'] == 1, d.get('corpus_files')
assert d['sentences_checked'] == 1, d.get('sentences_checked')
assert 'notes_sources_indexed' in d, 'the notes denominator must be visible too'
"
}

test_T170() {
    # Every baseline candidate has to leave a trace. `baseline_skipped` held
    # only the unreadable ones, so a document that loaded fine and fell under
    # the 1500-word floor vanished with no record: a corpus of 179 files
    # reported 129 documents and nothing in the report accounted for the rest.
    # The same silence once cost a test run its diagnosis.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
_tokens = ["".join(c) for c in itertools.product("abcdefgh", repeat=3)]
(d / "target.txt").write_text("".join(
    "The %s stage scored the candidate pool and recorded the rank of the item. " % tok
    for tok in _tokens[:220]), encoding="utf-8")
bodies = [
    "Sediment cores from the northern shelf preserve annual laminations that record winter runoff. Each layer is counted twice against a reference scale. ",
    "The compiler rewrites every loop whose bounds are known at build time and emits a specialised body. Register pressure is measured after each pass. ",
    "Participants rated fourteen photographs on a seven point scale and then described what they noticed. Ratings were collected before any discussion. ",
    "Orbital decay is dominated by atmospheric drag below six hundred kilometres. The residual acceleration is fitted over successive arcs and subtracted. ",
    "Enzyme activity fell sharply above forty degrees and did not recover on cooling. Duplicate assays were run on separate days with fresh substrate. ",
]
for i, body in enumerate(bodies):
    filled = body * 90
    assert len(filled.split()) >= 1500, "fixture %d is too short" % i
    (d / "base" / ("other%d.txt" % i)).write_text(filled, encoding="utf-8")
# One admitted document short of the floor, deliberately.
runt = bodies[0] * 4
assert len(runt.split()) < 1500, "the runt must be under the floor"
(d / "base" / "runt.txt").write_text(runt, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py \
            --target "$tmp/target.txt" --baseline "$tmp/base" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
short = {x['file'] for x in d['baseline_too_short']}
assert short == {'runt.txt'}, 'the under-length document must be named, got %r' % short
assert d['baseline_documents'] == 5, d['baseline_documents']
# The point of the field is that the arithmetic closes inside the report.
seen = (d['baseline_documents'] + len(d['baseline_skipped'])
        + len(d['baseline_too_short']) + len(d['baseline_excluded']))
assert seen == 6, 'candidates must be fully accounted for, got %d' % seen
# Same pipeline on both sides here, so nothing to declare.
assert d['pipeline_mismatch'] is False, d.get('baseline_pipeline_mix')
"
}

test_T171() {
    # Per-section evenness needs no baseline, which makes it the measurement
    # that is never blocked -- and its key was simply absent when the target was
    # a directory. A run that never computed it and a run with nothing to say
    # produced the same report, so a whole-corpus reading silently lost the one
    # metric that shows whether a device runs evenly across sections.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/dir"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
body = ("The reviewers agreed on the coding frame rather than on the labels. "
        "Each pass was timed and the disagreements were logged for later reading. ") * 60
(d / "dir" / "a.txt").write_text(body, encoding="utf-8")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py \
            --target "$tmp/dir" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert 'per_section_cv' in d, 'the key must be present even when not computed'
assert d['per_section_cv'] is None, d['per_section_cv']
note = d.get('per_section_note', '')
assert 'NOT COMPUTED' in note, note
assert 'directory' in note, 'the note must say WHY, not just that it is missing'
"
}

test_T172() {
    # A real \keywords{} block wraps across source lines. The term then carried
    # a newline, matched nothing but its own declaration -- which sits in the
    # preamble, where no citation ever is -- and a term used dozens of times, often
    # beside a citation, was reported as unsourced. A keyword genuinely absent
    # from the body is a different finding and has to say so.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/doc"
    cat > "$tmp/doc/main.tex" <<'TEXEOF'
\documentclass{article}
\title{A Study of Label Variation}
\keywords{label
variation, ghost concept}
\begin{document}
Label variation is the central problem here \citep{alpha2020}.
We return to label variation in the discussion \citep{beta2021}.
\end{document}
TEXEOF
    cat > "$tmp/doc/references.bib" <<'BIBEOF'
@article{alpha2020, author = {Alpha, A.}, title = {One}, year = {2020}}
@article{beta2021, author = {Beta, B.}, title = {Two}, year = {2021}}
BIBEOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-positioning.py \
            --base-dir "$tmp/doc" --bib "$tmp/doc/references.bib" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
kw = [i['detail'] for i in d['issues'] if i['kind'] == 'unsourced-keyword']
joined = ' | '.join(kw)
assert not any('label' in k and 'absent' not in k for k in kw), \
    'a wrapped keyword used beside citations must not be flagged: %s' % joined
ghost = [k for k in kw if 'ghost concept' in k]
assert ghost, 'a keyword never used in the body must still be reported: %s' % joined
assert 'absent from body' in ghost[0], \
    'and it must say it was never used, not that it lacks a source: %s' % ghost[0]
"
}

test_T173() {
    # natbib puts the locator in an optional argument. Requiring "{" straight
    # after the command made \citep[pp.~12--14]{key} invisible, so the
    # paragraph counted as uncited and a method reported WITH its source was
    # filed as uncited-method. The more precisely a manuscript cites, the less
    # the checker saw.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/doc"
    cat > "$tmp/doc/main.tex" <<'TEXEOF'
\documentclass{article}
\begin{document}
The reported Krippendorff's alpha rose after the second pass, and the
intervals are not given \citep[pp.~12--14]{smith2019}.
\end{document}
TEXEOF
    printf '@article{smith2019, author = {Smith, A.}, title = {One}, year = {2019}}\n' \
        > "$tmp/doc/references.bib"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-positioning.py \
            --base-dir "$tmp/doc" --bib "$tmp/doc/references.bib" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
kinds = [i['kind'] for i in d['issues']]
assert 'uncited-method' not in kinds, \
    'a bracketed locator is still a citation: %r' % d['issues']
assert 'dangling-entry' not in kinds, 'and the key still counts as cited'
"
}

test_T174() {
    # The bare word "novelty" is not a novelty claim. It names procedures, and
    # on one manuscript it appeared inside sentences that REFUSE the claim --
    # a sentence that explicitly refused the claim was reported as High. The
    # explicit frames carry their own negation and must keep firing.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/doc"
    cat > "$tmp/doc/main.tex" <<'TEXEOF'
\documentclass{article}
\begin{document}
The novelty-detection stage returned ten records and is described below.

A null result is not a sign of novelty, and is not read as one.

To our knowledge no earlier study has reported this effect at scale.
\end{document}
TEXEOF
    printf '@article{x2020, author = {Ex, E.}, title = {X}, year = {2020}}\n' \
        > "$tmp/doc/references.bib"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-positioning.py \
            --base-dir "$tmp/doc" --bib "$tmp/doc/references.bib" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
nov = [i['detail'] for i in d['issues'] if i['kind'] == 'bare-novelty']
assert len(nov) == 1, 'exactly the unhedged claim should fire, got %r' % nov
assert 'knowledge' in nov[0], nov[0]
"
}

test_T175() {
    # Every candidate has to leave a trace, and membership is the registrar's
    # word rather than the author's. arXiv's journal_ref is free text -- one
    # real record reads "Just accpeted by ACM Computing Surveys 2026" -- so a
    # record whose DOI resolves to a different journal must be rejected BY NAME,
    # not quietly dropped into a corpus that looks complete.
    local tmp out
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" 2>/dev/null <<'PYEOF'
import importlib.util, json, sys, pathlib
d = pathlib.Path(sys.argv[1])
spec = importlib.util.spec_from_file_location(
    "vb", ".claude/skills/audit/scripts/build-venue-baseline.py")
vb = importlib.util.module_from_spec(spec); spec.loader.exec_module(vb)

# Twenty-two in-window records: twenty good, one in another ACM journal, one
# with nothing but the author's own journal_ref.
recs = [{"arxiv_id": "24%02d.00001v1" % i, "title": "T%d" % i, "year": 2023,
         "primary_category": "cs.LG", "journal_ref": "ACM Computing Surveys",
         "doi": "10.1145/%d" % (3000000 + i)} for i in range(20)]
recs.append({"arxiv_id": "2401.99998v1", "title": "Wrong journal", "year": 2023,
             "primary_category": "cs.LG", "journal_ref": "ACM Computing Surveys",
             "doi": "10.1145/9999999"})
recs.append({"arxiv_id": "2401.99997v1", "title": "No doi", "year": 2023,
             "primary_category": "cs.LG",
             "journal_ref": "Just accpeted by ACM Computing Surveys 2026", "doi": None})
recs.append({"arxiv_id": "1901.00001v1", "title": "Too old", "year": 2019,
             "primary_category": "cs.LG", "journal_ref": "ACM Computing Surveys",
             "doi": "10.1145/1"})

vb.query_arxiv = lambda venue, delay: list(recs)
vb.container_title = lambda doi, delay: (
    "ACM Transactions on Graphics" if doi == "10.1145/9999999" else "ACM Computing Surveys")
sys.argv = ["vb", "--venue", "ACM Computing Surveys", "--from-year", "2021",
            "--dry-run", "--manifest", str(d / "m.json")]
rc = 0
try:
    vb.main()
except SystemExit as e:
    rc = e.code or 0
m = json.loads((d / "m.json").read_text())
assert rc == 0, "a corpus of twenty should succeed, rc=%s" % rc
assert m["admitted"] == 20, m["admitted"]
# Count the records, do not read the tool's own verdict on whether it counted
# them. A first version of this test asserted accounting_closes, and hardcoding
# that field to True left the test green -- the test was vouching for the
# claim instead of checking the arithmetic.
seen = [r["arxiv_id"] for r in m["records"]]
for group in m["rejected_records"].values():
    seen += [r["arxiv_id"] for r in group]
assert len(set(seen)) == len(seen), "a record appears in two dispositions"
assert len(seen) == 23, "every candidate must appear exactly once, got %d" % len(seen)
assert m["candidates"] == 23, m["candidates"]
assert m["accounting_closes"] is True, "dispositions must sum to the candidates"
assert m["rejected"]["container_title_mismatch"] == 1, m["rejected"]
assert m["rejected"]["no_doi"] == 1, m["rejected"]
assert m["rejected"]["out_of_window"] == 1, m["rejected"]
named = [r["arxiv_id"] for r in m["rejected_records"]["container_title_mismatch"]]
assert named == ["2401.99998v1"], "the mismatch must be named, got %r" % named
assert {r["container_title"] for r in m["records"]} == {"ACM Computing Surveys"}
assert all(r["venue_verified"] for r in m["records"])
# The frame itself has to be in the record, not in someone's memory.
for k in ("query", "from_year", "api", "retrieved", "verification", "stage"):
    assert m.get(k), "manifest must record %s" % k
PYEOF
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 0 ]]
}

test_T176() {
    # A corpus under the method's own twenty-document floor is not a small
    # corpus; it is not a corpus. Returning it with exit 0 is how a short
    # baseline gets quoted as a published range.
    local tmp rc
    tmp=$(mktemp -d) || return 1
    out=$(python3 - "$tmp" 2>&1 <<'PYEOF'
import importlib.util, sys, pathlib
d = pathlib.Path(sys.argv[1])
spec = importlib.util.spec_from_file_location(
    "vb", ".claude/skills/audit/scripts/build-venue-baseline.py")
vb = importlib.util.module_from_spec(spec); spec.loader.exec_module(vb)
recs = [{"arxiv_id": "24%02d.1v1" % i, "title": "T", "year": 2023,
         "primary_category": "cs.LG", "journal_ref": "V", "doi": "10.1145/%d" % i}
        for i in range(19)]
vb.query_arxiv = lambda venue, delay: list(recs)
vb.container_title = lambda doi, delay: "ACM Computing Surveys"
sys.argv = ["vb", "--venue", "ACM Computing Surveys", "--dry-run",
            "--manifest", str(d / "m.json")]
try:
    vb.main(); print("RC=0")
except SystemExit as e:
    print("RC=%s" % (e.code or 0))
PYEOF
)
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 0 ]] || return 1
    grep -q "RC=2" <<<"$out" || return 1
    grep -q "VENUE_CORPUS_TOO_SMALL" <<<"$out" || return 1
    # The remedy has to offer the honest alternative, not only a wider window.
    grep -q "say so rather than measuring anyway" <<<"$out" || return 1
}

test_T177() {
    # --dry-run answers what the frame would be. It must not touch the network
    # for PDFs or leave a corpus directory behind that a later run would treat
    # as already downloaded.
    local tmp rc
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" 2>/dev/null <<'PYEOF'
import importlib.util, json, sys, pathlib
d = pathlib.Path(sys.argv[1])
spec = importlib.util.spec_from_file_location(
    "vb", ".claude/skills/audit/scripts/build-venue-baseline.py")
vb = importlib.util.module_from_spec(spec); spec.loader.exec_module(vb)
recs = [{"arxiv_id": "24%02d.1v1" % i, "title": "T", "year": 2023,
         "primary_category": "cs.LG", "journal_ref": "V", "doi": "10.1145/%d" % i}
        for i in range(21)]
vb.query_arxiv = lambda venue, delay: list(recs)
vb.container_title = lambda doi, delay: "ACM Computing Surveys"
def no_network(*a, **k):
    raise AssertionError("--dry-run must not fetch a PDF")
vb.fetch = no_network
sys.argv = ["vb", "--venue", "ACM Computing Surveys", "--dry-run",
            "--out", str(d / "corpus"), "--manifest", str(d / "m.json")]
try:
    vb.main()
except SystemExit as e:
    assert (e.code or 0) == 0, e.code
m = json.loads((d / "m.json").read_text())
assert m["dry_run"] is True
assert m["downloaded_now"] == 0, m["downloaded_now"]
assert not (d / "corpus").exists(), "--dry-run must not create the corpus directory"
assert not any("file" in r for r in m["records"]), "no record may claim a file"
PYEOF
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 0 ]]
}

# --- T196-T197: a venue whose name contains an ampersand -------------------

test_T196() {
    # The registrar's CSL JSON can carry the container-title HTML-escaped, so a
    # journal named "X & Y" comes back as "X &amp; Y". Compared verbatim, every
    # candidate was rejected as some other journal's paper and the run ended
    # VENUE_CORPUS_TOO_SMALL: closed, but for a reason that was not true.
    local tmp rc
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" 2>/dev/null <<'PYEOF'
import importlib.util, json, sys, pathlib
d = pathlib.Path(sys.argv[1])
spec = importlib.util.spec_from_file_location(
    "vb", ".claude/skills/audit/scripts/build-venue-baseline.py")
vb = importlib.util.module_from_spec(spec); spec.loader.exec_module(vb)

VENUE = "Journal of Synthetic Studies & Examples"
ESCAPED = "Journal of Synthetic Studies &amp; Examples"
served = {"container-title": ESCAPED}
def registrar(url, accept=None, timeout=90):
    assert url.startswith("https://doi.org/"), "only the DOI lookup may be reached: %s" % url
    return json.dumps(served).encode("utf-8")
vb.fetch = registrar
recs = [{"arxiv_id": "2401.%05dv1" % i, "title": "T%d" % i, "year": 2023,
         "primary_category": "cs.IR", "journal_ref": VENUE,
         "doi": "10.9999/synthetic.%d" % i} for i in range(20)]
vb.query_arxiv = lambda venue, delay: [dict(r) for r in recs]
sys.argv = ["vb", "--venue", VENUE, "--dry-run", "--delay", "0",
            "--manifest", str(d / "m.json")]
rc = 0
try:
    vb.main()
except SystemExit as e:
    rc = e.code or 0
m = json.loads((d / "m.json").read_text())
assert m["rejected"]["container_title_mismatch"] == 0, (
    "an escaped ampersand is not another journal: %r"
    % [r.get("container_title") for r in m["rejected_records"].get("container_title_mismatch", [])][:2])
assert rc == 0, "twenty verified records should succeed, rc=%s" % rc
assert m["admitted"] == 20, m["admitted"]
assert {r["container_title"] for r in m["records"]} == {VENUE}, \
    "the manifest records the unescaped title"
# The registrar may send the title as a one-element list; same answer.
served = {"container-title": [ESCAPED]}
assert vb.container_title("10.9999/synthetic.0", 0) == VENUE
PYEOF
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 0 ]]
}

test_T197() {
    # journal_ref is typed by authors, and they spell a journal whose name
    # contains "&" both ways. The phrase search matches only the spelling it is
    # given, so querying one spelling returned part of the frame and the
    # manifest described it as the whole. Both spellings are queried, a record
    # found by both is one candidate, and the manifest records both queries.
    local tmp rc
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" 2>/dev/null <<'PYEOF'
import importlib.util, json, sys, pathlib
d = pathlib.Path(sys.argv[1])
spec = importlib.util.spec_from_file_location(
    "vb", ".claude/skills/audit/scripts/build-venue-baseline.py")
vb = importlib.util.module_from_spec(spec); spec.loader.exec_module(vb)

AMP = "Journal of Synthetic Studies & Examples"
WORD = "Journal of Synthetic Studies and Examples"
def rec(i):
    return {"arxiv_id": "2401.%05dv1" % i, "title": "T%d" % i, "year": 2023,
            "published": "2023-%02d-01T00:00:00Z" % (i % 12 + 1),
            "primary_category": "cs.IR", "journal_ref": "x",
            "doi": "10.9999/synthetic.%d" % i}
# Twenty-five under each spelling, five of them under both. Either spelling
# alone clears the corpus floor, so querying only one is caught by the list of
# queries, not by the floor.
RD = "Synthetic R&D Letters"
by_phrase = {AMP: [rec(i) for i in range(0, 25)],
             WORD: [rec(i) for i in range(20, 45)],
             RD: [rec(i) for i in range(50, 70)]}
calls = []
def query(venue, delay):
    calls.append(venue)
    return [dict(r) for r in by_phrase.get(venue, [])]
vb.query_arxiv = query
# --venue is the registrar's spelling and membership stays an exact match on
# it; the other spelling only widens what arXiv is asked for. So the reverse
# direction is a journal registered with "and" that some authors type as "&".
registered = [None]
vb.container_title = lambda doi, delay: registered[0]

def run(venue, name):
    del calls[:]
    registered[0] = venue
    sys.argv = ["vb", "--venue", venue, "--dry-run", "--delay", "0",
                "--manifest", str(d / name)]
    try:
        vb.main()
    except SystemExit as e:
        assert (e.code or 0) == 0, "rc=%s" % e.code
    return json.loads((d / name).read_text())

for given, other in ((AMP, WORD), (WORD, AMP)):
    m = run(given, "m.json")
    assert sorted(calls) == sorted([given, other]), \
        "given %r, queried %r" % (given, calls)
    assert calls[0] == given, "the spelling given is queried first"
    ids = [r["arxiv_id"] for r in m["records"]]
    for group in m["rejected_records"].values():
        ids += [r["arxiv_id"] for r in group]
    assert len(ids) == len(set(ids)), "a record found by both spellings is one candidate"
    assert m["candidates"] == 45 == len(ids), (m["candidates"], len(ids))
    assert sorted(m["query"]) == sorted('jr:"%s"' % p for p in (given, other)), m["query"]
    # Each spelling comes back newest first; merged, --max must still cut the
    # oldest rather than whichever spelling happened to be queried second.
    pubs = [r["published"] for r in m["records"]]
    assert pubs == sorted(pubs, reverse=True), "merged candidates are newest first"

# "&" inside a word is not a conjunction: "R&D" is not "RandD".
m = run(RD, "rd.json")
assert calls == [RD], calls
assert m["query"] == ['jr:"%s"' % RD], m["query"]
PYEOF
    rc=$?
    rm -rf "$tmp"
    [[ "$rc" -eq 0 ]]
}

run_test "T127 prose fingerprint separates even from bunched use" test_T127
run_test "T128 prose fingerprint withholds percentiles on a thin baseline" test_T128
run_test "T129 claim positioning flags advertised terms with no source" test_T129
run_test "T130 set notation is not a citation, and one source suffices" test_T130
run_test "T131 lag-1 does not join sentences across a dropped span" test_T131
run_test "T132 --exclude removes a document from the baseline corpus" test_T132
run_test "T133 an inline citation fragment is not a sentence" test_T133
run_test "T134 a LaTeX preamble is not prose" test_T134
run_test "T137 cross-skill author-control gates remain present" test_T137
# --- T142-T146: claim ledger for LaTeX manuscripts ---------------------------
# The gap: the citation fidelity audit reads chapters/**/*.md; a LaTeX
# manuscript's claims about its sources were checked by nothing. Each row of a
# claim ledger binds a manuscript sentence to a verbatim snippet in an archived
# source, and the audit checks the binding in both directions.
ledger_fixture() {
    # $1 = dir. Two content-asserting citing sentences (one ledgered, one not)
    # and one credit-only citation.
    mkdir -p "$1/sections" "$1/evidence"
    cat > "$1/sections/02_related.tex" <<'EOF'
\section{Related work}
Buckley et al. show that small pools bias the judgments toward documents with topic words~\cite{buckley2007}.
Voorhees notes that an absolute score is not meaningful in isolation~\cite{voorhees2002}.
We control the false discovery rate with the Benjamini--Hochberg procedure~\cite{bh1995}.
EOF
    cat > "$1/evidence/buckley2007.txt" <<'EOF'
This paper shows that the judgment sets produced by traditional pooling when the pools are
too small can be biased in that they favor relevant documents that contain some of the topic
title words.
EOF
    printf 'claim\tcite_key\tsnippet\tsource_file\tlevel\n' > "$1/ledger.tsv"
    printf 'Buckley et al. show that small pools bias the judgments toward documents with topic words\tbuckley2007\tcan be biased in that they favor relevant documents that contain some of the topic title words\tevidence/buckley2007.txt\tfulltext\n' >> "$1/ledger.tsv"
}

test_T147() {
    # Citing sentences but an empty ledger: nothing was verified, so this is
    # not a pass either — the coverage list alone must not read as clean.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    ledger_fixture "$tmp"
    printf 'claim\tcite_key\tsnippet\tsource_file\tlevel\n' > "$tmp/ledger.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" --ledger "$tmp/ledger.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['citing_sentences'] == 3 and d['ledger_rows'] == 0, d
assert d['nothing_checked'] is True, d
" || return 1
    [ "$status" = "2" ] || { echo "expected exit 2, got $status"; return 1; }
}

test_T142() {
    # A snippet that is not verbatim in the archived source is a hard finding.
    local tmp out
    tmp=$(mktemp -d) || return 1
    ledger_fixture "$tmp"
    sed -i.bak 's/can be biased in that they favor/are always biased because they favour/' "$tmp/ledger.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" --ledger "$tmp/ledger.tsv" --json 2>&1)
    local status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'snippet-not-in-source' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T143() {
    # A ledger row whose claim is no longer in the manuscript is a hard finding:
    # the sentence was edited and the binding went stale.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    ledger_fixture "$tmp"
    sed -i.bak 's/Buckley et al. show that small pools bias the judgments toward documents with topic words~/Buckley et al. show that pooling is unreliable~/' "$tmp/sections/02_related.tex"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" --ledger "$tmp/ledger.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'claim-not-in-manuscript' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T144() {
    # Coverage: a citing sentence that asserts something about its source and
    # has no ledger row is reported; a credit-only citation is not a finding.
    # The ledgered row prompts about a qualifier the claim drops.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    ledger_fixture "$tmp"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" --ledger "$tmp/ledger.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert d['citing_sentences'] == 3, d['citing_sentences']
assert d['ledger_rows'] == 1, d['ledger_rows']
assert 'unledgered-assertion' in kinds, kinds
assert 'voorhees2002' in [f['detail'] for f in d['findings'] if f['kind']=='unledgered-assertion'][0]
assert 'unledgered-credit' not in [f['kind'] for f in d['findings'] if not f.get('prompt')], kinds
assert any(f['kind']=='qualifier-dropped' and f.get('prompt') for f in d['findings']), kinds
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T145() {
    # Checking nothing is not a pass.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/sections"
    printf '\\section{Empty}\nNo citations here.\n' > "$tmp/sections/01.tex"
    printf 'claim\tcite_key\tsnippet\tsource_file\tlevel\n' > "$tmp/ledger.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" --ledger "$tmp/ledger.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['nothing_checked'] is True, d
" || return 1
    [ "$status" = "2" ] || { echo "expected exit 2, got $status"; return 1; }
}

test_T146() {
    # A negative claim about a source needs the full text, never an abstract.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    ledger_fixture "$tmp"
    cat >> "$tmp/sections/02_related.tex" <<'EOF'
Buckley et al. did not test pooled judgments on image retrieval~\cite{buckley2007}.
EOF
    printf 'Buckley et al. did not test pooled judgments on image retrieval\tbuckley2007\tcan be biased in that they favor relevant documents\tevidence/buckley2007.txt\tabstract-only\n' >> "$tmp/ledger.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" --ledger "$tmp/ledger.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'negative-claim-without-fulltext' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

# --- Commit gate ------------------------------------------------------------
# Every one of the six wrong citations found in a real manuscript was introduced by
# a commit whose stated purpose was something else (a rewrite, a positioning
# pass, a page-count compression, a change of venue), and the structural check
# that ran at the time was green. The gate narrows the audit to what THIS change
# added, so it can sit on the commit rather than on the submission.
gate_fixture() {
    # $1 = dir. A git repo whose HEAD holds one ledgered assertion and one
    # credit. The caller then edits the working tree and gates against HEAD.
    ledger_fixture "$1"
    git -C "$1" init -q 2>/dev/null
    git -C "$1" config user.email t@example.com
    git -C "$1" config user.name Test
    git -C "$1" add -A 2>/dev/null
    git -C "$1" commit -qm base 2>/dev/null
}

test_T148() {
    # A newly added sentence that asserts something about its source, with no
    # ledger row, is a hard finding in gate mode.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gate_fixture "$tmp"
    cat >> "$tmp/sections/02_related.tex" <<'EOF'
Chun et al. report that the standard test set under-counts correct matches~\cite{chun2022}.
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/ledger.tsv" --gate-since HEAD --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'new-assertion-unledgered' in kinds, kinds
assert d['gate']['new_citing_sentences'] == 1, d.get('gate')
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T149() {
    # Sentences that did not change are not the gate's business, however many
    # unledgered assertions the manuscript already carries.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gate_fixture "$tmp"
    printf '\n%% a comment, no new citation\n' >> "$tmp/sections/02_related.tex"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/ledger.tsv" --gate-since HEAD --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['gate']['new_citing_sentences'] == 0, d.get('gate')
assert d['hard_finding_count'] == 0, d['findings']
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T150() {
    # A method credit passes the gate only when the author has listed that key.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gate_fixture "$tmp"
    printf 'bh1995\nclopper1934\n' > "$tmp/credits.txt"
    cat >> "$tmp/sections/02_related.tex" <<'EOF'
We report Clopper--Pearson intervals throughout~\cite{clopper1934}.
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/ledger.tsv" --gate-since HEAD --credits "$tmp/credits.txt" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['hard_finding_count'] == 0, d['findings']
assert d['gate']['new_citing_sentences'] == 1, d.get('gate')
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T151() {
    # The Lakens shape: a key already cited elsewhere in the manuscript, dropped
    # into a new sentence about a different procedure. Being present already is
    # not an account of the new use.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gate_fixture "$tmp"
    cat >> "$tmp/sections/02_related.tex" <<'EOF'
A family-level permutation test rejects the null here~\cite{bh1995}.
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/ledger.tsv" --gate-since HEAD --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'new-citation-unaccounted' in kinds or 'new-assertion-unledgered' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T152() {
    # Gating against a ref where the file did not exist makes every citing
    # sentence new; an empty ledger then cannot be a pass.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp"
    git -C "$tmp" init -q 2>/dev/null
    git -C "$tmp" config user.email t@example.com
    git -C "$tmp" config user.name Test
    printf 'placeholder\n' > "$tmp/README"
    git -C "$tmp" add -A 2>/dev/null
    git -C "$tmp" commit -qm empty 2>/dev/null
    ledger_fixture "$tmp"
    printf 'claim\tcite_key\tsnippet\tsource_file\tlevel\n' > "$tmp/ledger.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/ledger.tsv" --gate-since HEAD --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['gate']['new_citing_sentences'] == 3, d.get('gate')
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T153() {
    # The Lakens shape, with the key allowlisted. A credit is accepted for a
    # named procedure; the same key attached to a different procedure is not
    # accounted for by that entry.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gate_fixture "$tmp"
    printf 'bh1995equivalence = equivalence bounds\n' > "$tmp/credits.txt"
    cat >> "$tmp/sections/02_related.tex" <<'EOF'
A family-level permutation test rejects the null here~\cite{bh1995equivalence}.
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/ledger.tsv" --gate-since HEAD --credits "$tmp/credits.txt" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'credit-outside-its-procedure' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

# --- T194-T195: method credits in the full scan -------------------------------
# The credits file was read only in gate mode, so over a whole manuscript a
# sentence the author had already accepted as a method credit ("we report
# bootstrap intervals") stayed in the unledgered-assertion count forever,
# and the count the author sees kept saying more was missing than was.
test_T194() {
    # An asserting sentence whose key is accepted for a procedure the sentence
    # names is a credit, not a missing ledger row; the finding carries the
    # whole sentence so a reader can act on it.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    ledger_fixture "$tmp"
    printf 'voorhees2002 = absolute score\n' > "$tmp/credits.txt"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/ledger.tsv" --credits "$tmp/credits.txt" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
by={f['kind']:f for f in d['findings']}
assert 'unledgered-assertion' not in by, [f['kind'] for f in d['findings']]
assert by['credited']['cite_key'] == 'voorhees2002', by.get('credited')
assert 'absolute score is not meaningful' in by['credited']['sentence'], by['credited']
assert 'Benjamini' in by['unledgered-credit']['sentence'], by['unledgered-credit']
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T195() {
    # A key may be accepted for more than one procedure; any one the sentence
    # names covers it. A procedure the sentence does not name covers nothing.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    ledger_fixture "$tmp"
    printf 'voorhees2002 = absolute score\nvoorhees2002 = pooling depth\n' > "$tmp/credits.txt"
    out=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/ledger.tsv" --credits "$tmp/credits.txt" --json 2>&1)
    status=$?
    printf 'voorhees2002 = pooling depth\n' > "$tmp/credits.txt"
    out2=$(python3 .claude/skills/audit/scripts/audit-claim-ledger.py --base-dir "$tmp" \
           --ledger "$tmp/ledger.tsv" --credits "$tmp/credits.txt" --json 2>&1)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'credited' in kinds and 'unledgered-assertion' not in kinds, kinds
" || return 1
    echo "$out2" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'unledgered-assertion' in kinds and 'credited' not in kinds, kinds
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

# --- Fails closed ----------------------------------------------------------
# A check that examines nothing and exits 0 is worse than no check: the green
# result is read as "looked and found nothing wrong". Three of these shipped.
test_T154() {
    # An empty bibliography verifies no reference. That is not a pass.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    : > "$tmp/empty.bib"
    out=$(python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$tmp/empty.bib" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['entries'] == 0, d
assert d['nothing_checked'] is True, d
" || return 1
    [ "$status" = "2" ] || { echo "expected exit 2, got $status"; return 1; }
}

test_T155() {
    # --allow-empty is the way to say an empty bibliography is expected here.
    local tmp status
    tmp=$(mktemp -d) || return 1
    : > "$tmp/empty.bib"
    python3 .claude/skills/verify-refs/scripts/verify-refs.py --bib "$tmp/empty.bib" --allow-empty >/dev/null 2>&1
    status=$?
    rm -rf "$tmp"
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T156() {
    # An argument the script does not recognise must stop it. count-words took
    # an unknown positional, counted a different directory and exited 0.
    local status
    node .claude/skills/map/scripts/count-words.mjs --zzz-not-a-real-flag >/dev/null 2>&1
    status=$?
    [ "$status" != "0" ] || { echo "expected non-zero for an unknown flag, got 0"; return 1; }
    node .claude/skills/map/scripts/count-words.mjs /tmp >/dev/null 2>&1
    status=$?
    [ "$status" != "0" ] || { echo "expected non-zero for an unknown positional, got 0"; return 1; }
}

test_T157() {
    # The property itself, kept green: every check fails closed on an empty
    # target, and every script under a skill is registered as a check or not.
    local out status
    out=$(python3 scripts/check-fails-closed.py --json 2>&1)
    status=$?
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['problem_count'] == 0, d['problems']
assert d['checks_run'] >= 6, d
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

# --- Review findings --------------------------------------------------------
# /review produced "anchored findings" that nothing verified: the anchor was a
# section name or a quoted span, and an author acting on the report had no way
# to tell a real location from a plausible one. The anchor is now file:line, the
# source path is named, and a script resolves both.
review_fixture() {
    # $1 = dir. Two reviewed chapters and a source the findings can name.
    mkdir -p "$1/chapters" "$1/evidence"
    printf 'line one\nline two\nline three\n' > "$1/chapters/ch2.md"
    printf 'alpha\nbeta\n' > "$1/chapters/ch3.md"
    printf 'the archived passage\n' > "$1/evidence/source.txt"
    {
        printf '# reviewed: chapters/ch2.md, chapters/ch3.md\n'
        printf 'location\tsource\tproblem\n'
        printf 'chapters/ch2.md:2\tevidence/source.txt\tThe sentence says more than the passage it rests on.\n'
    } > "$1/findings.tsv"
}

test_T158() {
    # An anchor past the end of the file is the failure this replaces: a
    # location that reads as precise and resolves to nothing.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    review_fixture "$tmp"
    printf 'chapters/ch3.md:99\t-\tThe paragraph repeats the previous one.\n' >> "$tmp/findings.tsv"
    out=$(python3 .claude/skills/review/scripts/audit-review-findings.py --base-dir "$tmp" \
          --findings "$tmp/findings.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'anchor-line-out-of-range' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T159() {
    # No declaration of what was reviewed: zero findings then means nothing,
    # and must not read as a clean review.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    review_fixture "$tmp"
    printf 'location\tsource\tproblem\n' > "$tmp/findings.tsv"
    out=$(python3 .claude/skills/review/scripts/audit-review-findings.py --base-dir "$tmp" \
          --findings "$tmp/findings.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['nothing_checked'] is True, d
assert d['reviewed_files'] == 0, d
" || return 1
    [ "$status" = "2" ] || { echo "expected exit 2, got $status"; return 1; }
}

test_T160() {
    # A review that examined files and found nothing IS a pass. That is the
    # distinction the declaration buys.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    review_fixture "$tmp"
    {
        printf '# reviewed: chapters/ch2.md, chapters/ch3.md\n'
        printf 'location\tsource\tproblem\n'
    } > "$tmp/findings.tsv"
    out=$(python3 .claude/skills/review/scripts/audit-review-findings.py --base-dir "$tmp" \
          --findings "$tmp/findings.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['reviewed_files'] == 2 and d['finding_rows'] == 0, d
assert d['nothing_checked'] is False, d
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T161() {
    # A finding about a file the review never declared it read.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    review_fixture "$tmp"
    printf 'line\n' > "$tmp/chapters/ch9.md"
    printf 'chapters/ch9.md:1\t-\tThis chapter was never opened.\n' >> "$tmp/findings.tsv"
    out=$(python3 .claude/skills/review/scripts/audit-review-findings.py --base-dir "$tmp" \
          --findings "$tmp/findings.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'finding-outside-reviewed-set' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T162() {
    # The source a finding rests on must be on disk, or the finding rests on
    # the reviewer's memory.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    review_fixture "$tmp"
    printf 'chapters/ch3.md:1\tevidence/not-there.txt\tThe claim is not in the source.\n' >> "$tmp/findings.tsv"
    out=$(python3 .claude/skills/review/scripts/audit-review-findings.py --base-dir "$tmp" \
          --findings "$tmp/findings.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'source-missing' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

# --- Number ledger ----------------------------------------------------------
# The manuscript already guards numbers one way: a frequency table of numeric
# tokens taken before and after a prose pass, which answers "did this pass move
# a number". It cannot answer "is this number the artifact's", nor "does the
# sentence carry the scope the number is only true within". Both have failed on
# real work: a ratio true of 15 cells written as if it were true of all of them,
# and a pooled figure quoted alone against the manuscript's own warning.
number_fixture() {
    # $1 = dir. One reported number, its artifact, and a scope word.
    mkdir -p "$1/sections" "$1/results"
    cat > "$1/sections/06_results.tex" <<'EOF'
\section{Results}
The pooled share is $63.5\%$ across all four conditions.
The top-1 rate falls from $30.2$ to $2.5$ times chance.
EOF
    printf 'condition,share\npooled,0.635\nk1,0.210\n' > "$1/results/variance.csv"
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\n' > "$1/numbers.tsv"
    printf '63.5\t0.635\tpooled\tresults/variance.csv\tpooled,0.635\n' >> "$1/numbers.tsv"
}

test_T163() {
    # The locator must be verbatim in the artifact, or the number rests on
    # nothing that can be re-read.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    printf '30.2\t30.2\t-\tresults/variance.csv\tcells,30.2\n' >> "$tmp/numbers.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'locator-not-in-artifact' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T164() {
    # A sentence that reports the number without the scope it is only true
    # within. This is the failure the frequency table cannot see.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    cat > "$tmp/sections/06_results.tex" <<'EOF'
\section{Results}
The share is $63.5\%$ across all four conditions.
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'scope-missing' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T165() {
    # The ledgered number is no longer in the manuscript: the binding is stale.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    cat > "$tmp/sections/06_results.tex" <<'EOF'
\section{Results}
The pooled variance share is $73.6\%$ across all four gauges.
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'number-not-in-manuscript' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T166() {
    # A locator that does not itself carry the number: the row looks bound and
    # binds nothing.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\n' > "$tmp/numbers.tsv"
    printf '63.5\t0.635\tpooled\tresults/variance.csv\tcondition,share\n' >> "$tmp/numbers.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'value-not-in-locator' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T167() {
    # A clean ledger passes, and reports how many reported numbers carry no row.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['hard_finding_count'] == 0, d['findings']
assert d['ledger_rows'] == 1 and d['nothing_checked'] is False, d
assert any(f['kind'] == 'unledgered-number' for f in d['findings']), [f['kind'] for f in d['findings']]
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T168() {
    # The two columns exist because the figure writes 0.635 and the prose prints
    # 63.5%. A pair that is neither equal nor that relation is a finding, and
    # the relation is recorded rather than inferred.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\n' > "$tmp/numbers.tsv"
    printf '63.5\t0.210\tpooled\tresults/variance.csv\tk1,0.210\n' >> "$tmp/numbers.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=[f['kind'] for f in d['findings']]
assert 'printed-artifact-mismatch' in kinds, kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T198() {
    # A ledger row's artifact is a source, not prose. With the table read as
    # prose, cutting the only sentence that reports a number left the row
    # looking current, because the table itself still carried the number.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    mkdir -p "$tmp/tables"
    cat > "$tmp/tables/rates.tex" <<'EOF'
\begin{tabular}{lr} top-1 & 30.2 \\ \end{tabular}
EOF
    printf '30.2\t30.2\t-\ttables/rates.tex\ttop-1 & 30.2\n' >> "$tmp/numbers.tsv"
    cat > "$tmp/sections/06_results.tex" <<'EOF'
\section{Results}
The pooled share is $63.5\%$ across all four conditions.
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
stale=[f for f in d['findings'] if f['kind']=='number-not-in-manuscript']
assert [f['number'] for f in stale] == ['30.2'], d['findings']
assert not any(f['location'].startswith('tables/') for f in d['findings']), d['findings']
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T199() {
    # 2{,}048 is one number. Read digit by digit it was "614", which no
    # sentence reports, so a row for 2,048 could never bind and the coverage
    # list named a number the manuscript does not contain.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    cat > "$tmp/sections/06_results.tex" <<'EOF'
\section{Results}
The pooled share is $63.5\%$ across all four conditions.
The pool holds $2{,}048$ distractors and 3,071 images in all.
EOF
    printf 'pool,2048\n' >> "$tmp/results/variance.csv"
    printf '2,048\t2048\t-\tresults/variance.csv\tpool,2048\n' >> "$tmp/numbers.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['hard_finding_count'] == 0, d['findings']
nums=[f['number'] for f in d['findings'] if f['kind']=='unledgered-number']
assert '3,071' in nums and '048' not in nums and '071' not in nums, nums
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
}

test_T200() {
    # The text prints an artifact's 17.36 as 17.4: exact rounding to the
    # printed precision is a recorded relation, and a digit that rounding
    # cannot produce (17.3) is still a mismatch.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    cat > "$tmp/sections/06_results.tex" <<'EOF'
\section{Results}
The pooled share is $63.5\%$ across all four conditions.
Siblings take $17.4\%$ of slots, and the ratio is 12.3 times.
EOF
    printf 'siblings,17.36\nratio,12.3456\n' >> "$tmp/results/variance.csv"
    printf '17.4\t17.36\t-\tresults/variance.csv\tsiblings,17.36\n' >> "$tmp/numbers.tsv"
    printf '12.3\t12.3456\t-\tresults/variance.csv\tratio,12.3456\n' >> "$tmp/numbers.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    sed -i.bak 's/^17.4	17.36/17.3	17.36/' "$tmp/numbers.tsv"
    sed -i.bak 's/17\.4\\%/17.3\\%/' "$tmp/sections/06_results.tex"
    bad=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['hard_finding_count'] == 0, d['findings']
" || return 1
    [ "$status" = "0" ] || { echo "expected exit 0, got $status"; return 1; }
    echo "$bad" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert [f['number'] for f in d['findings'] if f['kind']=='printed-artifact-mismatch'] == ['17.3'], d['findings']
" || return 1
}

test_T201() {
    # A number printed in two places drifts in one of them. "Is the value
    # still reported somewhere" passed on the other copy; with the copies
    # column the count of reporting sentences is checked.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    cat > "$tmp/sections/06_results.tex" <<'EOF'
\section{Results}
The pooled share is $63.5\%$ across all four conditions.
Summed over conditions, the pooled share is $63.9\%$.
EOF
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\tcopies\n' > "$tmp/numbers.tsv"
    printf '63.5\t0.635\tpooled\tresults/variance.csv\tpooled,0.635\t2\n' >> "$tmp/numbers.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert [f['number'] for f in d['findings'] if f['kind']=='copies-changed'] == ['63.5'], d['findings']
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T202() {
    # A scope or locator ending in a digit must not continue into another
    # digit: K=1 is not in "K=10", and a locator ending 0.635 is not in a
    # file that now writes 0.6357.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    number_fixture "$tmp"
    cat > "$tmp/sections/06_results.tex" <<'EOF'
\section{Results}
The pooled share is $63.5\%$ across all four conditions.
The model explains 71.2\% of the variance at K=10.
EOF
    printf 'condition,share\npooled,0.6357\nk1,0.712\n' > "$tmp/results/variance.csv"
    printf 'printed\tin_artifact\tscope\tartifact\tlocator\n' > "$tmp/numbers.tsv"
    printf '63.5\t0.635\tpooled\tresults/variance.csv\tpooled,0.635\n' >> "$tmp/numbers.tsv"
    printf '71.2\t0.712\tK=1\tresults/variance.csv\tk1,0.712\n' >> "$tmp/numbers.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-number-ledger.py --base-dir "$tmp" \
          --ledger "$tmp/numbers.tsv" --json 2>&1)
    status=$?
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
kinds=sorted((f['kind'], f['number']) for f in d['findings'] if f['kind'] != 'unledgered-number')
assert kinds == [('locator-not-in-artifact', '63.5'), ('scope-missing', '71.2')], kinds
" || return 1
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
}

test_T203() {
    # A baseline file whose text extracted as symbols is not a document of
    # the baseline: it is named under baseline_garbled and not counted.
    local tmp out
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools, random
d = pathlib.Path(sys.argv[1])
toks = ["".join(c) for c in itertools.product("abcdefgh", repeat=3)]
(d / "target.txt").write_text("".join("The %s stage scored the pool and kept the rank. " % w for w in toks[:220]))
others = ["Sediment cores record winter runoff in annual layers that are counted twice. ",
          "The compiler rewrites loops whose bounds are known and emits a specialised body. ",
          "Participants rated photographs on a scale and then described what they noticed. ",
          "Orbital decay below six hundred kilometres is dominated by atmospheric drag. ",
          "Enzyme activity fell above forty degrees and did not recover on cooling. "]
for i, body in enumerate(others):
    (d / "base" / ("other%d.txt" % i)).write_text(body * 140)
rnd = random.Random(7)
junk = " ".join("".join(rnd.choice("!#%$&'()*+,-/0123456789:;<=>") for _ in range(4)) for _ in range(2500))
(d / "base" / "garbled.txt").write_text(junk)
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py \
            --target "$tmp/target.txt" --baseline "$tmp/base" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert [g['file'] for g in d['baseline_garbled']] == ['garbled.txt'], d['baseline_garbled']
assert d['baseline_documents'] == 5, d['baseline_documents']
"
}

test_T204() {
    # A proposed rewrite is read against the sentence it replaces: one that grows
    # and gains a colon and a relative clause is flagged; one that got shorter
    # and plainer is not.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\n' > "$tmp/pairs.tsv"
    printf 'a\tThe gauge reads the river level twice a day.\tThe gauge, which the survey installed in spring, reads the river level twice a day: once at dawn and once at dusk.\n' >> "$tmp/pairs.tsv"
    printf 'b\tThe survey counted the bridges that had cracked piers in the northern district.\tThe survey counted bridges with cracked piers.\n' >> "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || return 1
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
by = {r['where']: r for r in d['sentences']}
assert d['changed'] == 2 and d['flagged'] == 1, (d['changed'], d['flagged'])
assert {'longer', 'colon', 'clause'} <= set(by['a']['flags']), by['a']['flags']
assert by['b']['flags'] == [], by['b']['flags']
"
}

test_T205() {
    # Two versions of a draft: only the sentences that changed are read, a
    # revision is paired with the sentence it replaced, a dot directory beside
    # the draft is not part of it, and a draft identical to its base reports no
    # change rather than failing.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base" "$tmp/draft/.awt-base"
    printf '%s\n' 'Sediment cores record winter runoff in annual layers. The layers are counted twice by separate readers. Counting stops at the ash band.' > "$tmp/base/ch.md"
    printf '%s\n' 'Sediment cores record winter runoff in annual layers. The layers are counted twice by separate readers; disagreements go to a third. Counting stops at the ash band. A second core confirms the count.' > "$tmp/draft/ch.md"
    printf '%s\n' 'This sentence sits in a dot directory and is not part of the draft at all.' > "$tmp/draft/.awt-base/ch.md"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/draft" --base "$tmp/base" --json 2>/dev/null)
    code=$?
    [ "$code" -eq 1 ] || { rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
c = d['compared']
assert (d['changed'], c['revised'], c['added']) == (2, 1, 1), c
rev = next(r for r in d['sentences'] if r['kind'] == 'revised')
assert rev['old'].startswith('The layers are counted twice'), rev['old']
assert 'semicolon' in rev['flags'], rev['flags']
assert not any('dot directory' in r['new'] for r in d['sentences'])
" || { rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/base" --base "$tmp/base" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 0 ] || return 1
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['changed'] == 0 and d['flagged'] == 0, d['compared']
"
}

test_T206() {
    # Against a venue corpus a rewrite is placed among the venue's sentences: one
    # that grows past the venue's 90th percentile is flagged for that too. A
    # corpus too small for percentiles is refused (exit 2), never read as a pass.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue" "$tmp/tiny"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
words = ["".join(c) for c in itertools.product("abcdefg", repeat=3)]
for i in range(6):
    sents = []
    for j in range(200):
        w = words[(i * 200 + j) % len(words)]
        sents.append("The %s stage kept the %s rank in the pool today." % (w, w))
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(sents))
(d / "tiny" / "doc0.txt").write_text(" ".join(["The pool kept the rank of the stage today."] * 60))
long_new = "The station logged the level of the river at dawn and at dusk on every day of the season " \
           "for the survey team and the regional office and the two partner universities that funded the gauge."
(d / "pairs.tsv").write_text("id\told\tnew\nx\tThe station logged the river level at dawn.\t%s\n" % long_new)
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" --json 2>/dev/null)
    code=$?
    [ "$code" -eq 1 ] || { rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['venue']['documents'] == 6 and d['venue']['sentences'] >= 1000, d['venue']
flags = d['sentences'][0]['flags']
assert 'long_for_venue' in flags and 'longer' in flags, flags
" || { rm -rf "$tmp"; return 1; }
    python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/tiny" --json >/dev/null 2>&1
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 2 ]
}

test_T207() {
    # Every kind of addition a rewrite can make is flagged by name, one row each,
    # and a rewrite that only gets shorter is not. Clauses are counted as gained:
    # trading "because" for "which" is an added clause even though the count is
    # unchanged. Modifiers and adverbs are counted net: swapping one for another
    # adds none.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
rows = [
    ("longer", "The gauge reads the river twice a day.", "The gauge reads the level of the river twice a day in spring."),
    ("comma", "The survey counted bridges in the north.", "The survey counted bridges in the north, the port and the hills."),
    ("colon", "The survey counted three kinds of bridge.", "The survey counted three kinds: stone, iron and timber."),
    ("semicolon", "The survey counted stone bridges in the north.", "The survey counted stone bridges; the timber ones were skipped."),
    ("dash", "The survey counted stone bridges in the north.", "The survey counted stone bridges --- the old ones --- in the north."),
    ("parenthesis", "The survey counted stone bridges in the north.", "The survey counted stone bridges (the old ones) in the north."),
    ("clause", "The gauge failed because the river froze.", "The gauge failed in the frost, which froze the river."),
    ("adverb", "The gauge reads the river twice a day.", "The gauge still reads the river only twice a day."),
    ("modifier", "The survey counted bridges in the north.", "The survey counted the damaged bridges collected from the north."),
    ("prepositions", "The survey counted bridges.", "The survey counted bridges of stone in the north."),
    ("opener", "The gauge failed in the frost.", "When the frost came the gauge failed."),
    ("merged", "The gauge failed. The river froze.", "The gauge failed and the river froze."),
    ("clean", "The survey counted the bridges that had cracked piers in the northern district.", "The survey counted bridges with cracked piers."),
    ("swap", "The survey used a stone-age baseline for the count.", "The survey used an iron-age baseline for the count."),
]
lines = ["id\told\tnew"] + ["\t".join(r) for r in rows]
(pathlib.Path(sys.argv[1]) / "pairs.tsv").write_text("\n".join(lines) + "\n")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || return 1
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
by = {r['where']: r for r in d['sentences']}
for flag in ('longer', 'comma', 'colon', 'semicolon', 'dash', 'parenthesis', 'clause', 'adverb', 'modifier',
             'prepositions', 'opener', 'merged'):
    assert flag in by[flag]['flags'], (flag, by[flag]['flags'])
assert by['clause']['added']['clauses'] == ['which'], by['clause']['added']
assert set(by['adverb']['added']['adverbs']) == {'still', 'only'}, by['adverb']['added']
assert by['clean']['flags'] == [], by['clean']['flags']
assert by['swap']['flags'] == [], by['swap']['flags']
assert d['limits'].startswith('not measured'), d['limits']
"
}

test_T208() {
    # Between two versions every changed sentence is judged. A sentence split in
    # two is read as the old sentence against both pieces; a short sentence
    # expanded past recognition is still a revision; a new sentence with no
    # predecessor is held to the default ceilings when no venue is given, and
    # the report says so.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base" "$tmp/draft"
    printf '%s\n' 'The team logged the river level at the gauge each morning for the regional office that funds the gauge. Floods are rare. The office keeps the logs.' > "$tmp/base/ch.md"
    printf '%s\n' 'The team logged the river level at the gauge each morning. The regional office, which funds the gauge, reads the logs. Floods, which the county still fears, are rare: one per decade. The office keeps the logs. Staff also checked salinity (roughly) because farmers asked. Pumps rust; crews repaint them.' > "$tmp/draft/ch.md"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/draft" --base "$tmp/base" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 1 ] || return 1
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
kinds = {r['kind']: r for r in d['sentences']}
assert {r['kind'] for r in d['sentences']} == {'split', 'revised', 'added'}, [(r['kind'], r['new'][:30]) for r in d['sentences']]
assert kinds['split']['pieces'] == 2 and 'clause' in kinds['split']['flags'], kinds['split']
assert {'colon', 'clause', 'adverb'} <= set(kinds['revised']['flags']), kinds['revised']['flags']
added = {r['new'][:5]: r for r in d['sentences'] if r['kind'] == 'added'}
assert {'parenthesis', 'dense_for_venue'} <= set(added['Staff']['flags']), added['Staff']['flags']
assert 'semicolon' in added['Pumps']['flags'], added['Pumps']['flags']
assert d['added_without_venue'] == 2, d['added_without_venue']
assert all(r['flags'] for r in d['sentences']), 'no changed sentence passes unread'
"
}

test_T209() {
    # LaTeX is read the way a reader sees it: a change inside a list item or a
    # figure caption is a changed sentence; reference commands, inline comments
    # and inline math do not make colons or parentheses; a stray quotation mark
    # in a pairs file stays text and does not swallow the rows after it.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/base" "$tmp/draft"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
base = r"""\section{Method}
The gauge reads the river twice a day, as \cref{sec:setup} explains. % TODO: link
\begin{itemize}
\item The first gauge sits at the bridge
\item The second gauge sits in the reeds upstream
\end{itemize}
\begin{figure}\centering\includegraphics{g.pdf}
\caption{The gauge at the bridge in winter.}\end{figure}
The level $f(x)$ rises in spring.
"""
draft = base.replace("The first gauge sits at the bridge",
                     "The first gauge, which the county bought, sits at the bridge; it rusted in March")
draft = draft.replace("The gauge at the bridge in winter.", "The gauge at the bridge in winter: it froze twice.")
draft = draft.replace("rises in spring.", "rises in spring, see \\autoref{fig:g}.")
(d / "base" / "ch.tex").write_text(base)
(d / "draft" / "ch.tex").write_text(draft)
(d / "pairs.tsv").write_text('id\told\tnew\nq1\tThe gauge reads the river.\t"The gauge reads the river twice.\n'
                             'q2\tThe office keeps logs.\tThe office keeps the logs.\n')
PYEOF
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --target "$tmp/draft" --base "$tmp/base" --json 2>/dev/null)
    code=$?
    [ "$code" -eq 1 ] || { rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
item = next(r for r in d['sentences'] if 'county' in r['new'])
cap = next(r for r in d['sentences'] if 'froze' in r['new'])
assert {'semicolon', 'clause'} <= set(item['flags']), item['flags']
assert 'reeds' not in item['new'], 'a list item without a full stop is still its own sentence'
assert 'colon' in cap['flags'], cap['flags']
level = [r for r in d['sentences'] if 'rises' in r['new']]
assert all('colon' not in r['flags'] and 'parenthesis' not in r['flags'] for r in level), level
" || { rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['compared']['pairs'] == 2, d['compared']
"
}

test_T210() {
    # Rewrites that get plainer are not flagged: a preposition that looks like a
    # conjunction ("since 2019", "after training", "once a year"), an adjective
    # that ends in -ly, a comma that replaces a semicolon, a proper noun ending
    # in -ly.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\n' > "$tmp/pairs.tsv"
    printf 'a\tThe archive has grown steadily for a decade.\tThe archive has grown since 2019.\n' >> "$tmp/pairs.tsv"
    printf 'b\tThe model was tested at the end of the training schedule.\tThe model was tested after training.\n' >> "$tmp/pairs.tsv"
    printf 'c\tThe team checks the gauge each year.\tThe team checks the gauge once a year.\n' >> "$tmp/pairs.tsv"
    printf 'd\tA second failure is possible.\tA second failure is likely.\n' >> "$tmp/pairs.tsv"
    printf 'e\tThe gauge failed; the river froze; the team left.\tThe gauge failed, and the team left.\n' >> "$tmp/pairs.tsv"
    printf 'f\tThe second coder was a student.\tThe second coder was Kelly.\n' >> "$tmp/pairs.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --json 2>/dev/null)
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 0 ] || { echo "$out" | head -40; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['changed'] == 6 and d['flagged'] == 0, [(r['where'], r['flags']) for r in d['sentences']]
"
}

test_T211() {
    # A manuscript is placed among a venue's articles by word overlap: the
    # nearest article is the one that shares its words, and its percentile is
    # where its own nearest-neighbour similarity falls among the articles'. An
    # empty corpus or a title with no content word is refused, never a pass.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
works = [
    {"title": "Graph neural networks for traffic forecasting", "year": 2024, "doi": "10.1/a", "abstract": ""},
    {"title": "Graph neural networks for route forecasting", "year": 2024, "doi": "10.1/b", "abstract": ""},
    {"title": "Contrastive hashing for image retrieval", "year": 2025, "doi": "10.1/c", "abstract": ""},
    {"title": "Deep hashing for sketch image retrieval", "year": 2025, "doi": "10.1/d", "abstract": ""},
    {"title": "Auditing river gauge benchmarks for sampling shortcuts", "year": 2026, "doi": "10.1/e", "abstract": ""},
    {"title": "Recommendation with session intent modelling", "year": 2026, "doi": "10.1/f", "abstract": ""},
]
(d / "corpus.json").write_text(json.dumps({"works": works}))
(d / "empty.json").write_text(json.dumps({"works": []}))
PYEOF
    out=$(python3 .claude/skills/audit/scripts/venue-topic-fit.py neighbors --corpus "$tmp/corpus.json" --title "Sampling shortcuts in river gauge benchmarks" --json 2>/dev/null)
    code=$?
    [ "$code" -eq 0 ] || { rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)['titles']
assert d['n'] == 6, d['n']
assert d['top'][0]['doi'] == '10.1/e', d['top'][0]
assert 0 <= d['ours_percentile'] <= 100, d['ours_percentile']
" || { rm -rf "$tmp"; return 1; }
    python3 .claude/skills/audit/scripts/venue-topic-fit.py neighbors --corpus "$tmp/empty.json" --title "Anything at all" >/dev/null 2>&1
    code=$?
    [ "$code" -eq 2 ] || { rm -rf "$tmp"; return 1; }
    python3 .claude/skills/audit/scripts/venue-topic-fit.py neighbors --corpus "$tmp/corpus.json" --title "of the and" >/dev/null 2>&1
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 2 ]
}

test_T212() {
    # A sample for coding is the same for the same seed, and a tally reports
    # counts with Wilson intervals. An uncoded row or an unknown code stops the
    # tally: a sheet half coded is not a result.
    local tmp out code
    tmp=$(mktemp -d) || return 1
    python3 - "$tmp" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
works = [{"title": "Paper number %d on gauges" % i, "year": 2025, "doi": "10.1/%d" % i, "abstract": ""} for i in range(40)]
(d / "corpus.json").write_text(json.dumps({"works": works}))
PYEOF
    python3 .claude/skills/audit/scripts/venue-topic-fit.py sample --corpus "$tmp/corpus.json" --n 10 --seed 7 --out "$tmp/a.tsv" >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }
    python3 .claude/skills/audit/scripts/venue-topic-fit.py sample --corpus "$tmp/corpus.json" --n 10 --seed 7 --out "$tmp/b.tsv" >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }
    cmp -s "$tmp/a.tsv" "$tmp/b.tsv" || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
rows = d.joinpath("a.tsv").read_text().splitlines()
codes = ["M"] * 7 + ["E", "E?", "R"]
d.joinpath("coded.tsv").write_text("\n".join([rows[0]] + [r + c for r, c in zip(rows[1:], codes)]) + "\n")
d.joinpath("half.tsv").write_text("\n".join([rows[0]] + [r + c for r, c in zip(rows[1:], codes[:5])] + rows[6:]) + "\n")
d.joinpath("odd.tsv").write_text("\n".join([rows[0]] + [r + "X" for r in rows[1:]]) + "\n")
PYEOF
    out=$(python3 .claude/skills/audit/scripts/venue-topic-fit.py tally --sheet "$tmp/coded.tsv" --json 2>/dev/null)
    code=$?
    [ "$code" -eq 0 ] || { rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['n'] == 10 and d['doubtful'] == 1, d
assert d['codes']['M']['count'] == 7 and d['codes']['E']['count'] == 2, d['codes']
lo, hi = d['codes']['E']['wilson95']
assert 0.05 < lo < 0.2 and 0.4 < hi < 0.6, (lo, hi)
" || { rm -rf "$tmp"; return 1; }
    python3 .claude/skills/audit/scripts/venue-topic-fit.py tally --sheet "$tmp/half.tsv" >/dev/null 2>&1
    code=$?
    [ "$code" -eq 2 ] || { rm -rf "$tmp"; return 1; }
    python3 .claude/skills/audit/scripts/venue-topic-fit.py tally --sheet "$tmp/odd.tsv" >/dev/null 2>&1
    code=$?
    rm -rf "$tmp"
    [ "$code" -eq 2 ]
}

test_T213() {
    # The corpus request names the tool and carries no personal data: no e-mail
    # address and no mailto parameter. Checked on the request itself, without
    # the network. An abstract stored as an inverted index is rebuilt in order.
    local out
    out=$(python3 .claude/skills/audit/scripts/venue-topic-fit.py fetch --issn 1234-5678 --out /dev/null --dry-run 2>/dev/null) || return 1
    echo "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert 'issn:1234-5678' in d['url'].replace('%3A', ':'), d['url']
blob = json.dumps(d)
assert 'mailto' not in blob and '@' not in blob, blob
assert 'venue-topic-fit' in d['headers'].get('User-agent', ''), d['headers']
" || return 1
    python3 .claude/skills/audit/scripts/venue-topic-fit.py fetch --issn not-an-issn --out /dev/null --dry-run >/dev/null 2>&1
    [ "$?" -eq 2 ] || return 1
    python3 -c "
import importlib.util
spec = importlib.util.spec_from_file_location('v', '.claude/skills/audit/scripts/venue-topic-fit.py')
v = importlib.util.module_from_spec(spec); spec.loader.exec_module(v)
assert v.abstract_from_index({'gauges': [1], 'River': [0], 'rise': [2]}) == 'River gauges rise'
"
}

test_T214() {
    # The venue's measured sentences are kept with --venue-cache: a second run
    # reads the cache and reports the same thing; a change to any corpus file
    # makes the cache stale, so it is measured again.
    local tmp a b c
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/venue"
    python3 - "$tmp" <<'PYEOF'
import sys, pathlib, itertools
d = pathlib.Path(sys.argv[1])
words = ["".join(c) for c in itertools.product("abcdefg", repeat=3)]
for i in range(6):
    sents = ["The %s stage kept the %s rank in the pool today." % (words[(i * 200 + j) % len(words)],
                                                                  words[(i * 200 + j) % len(words)]) for j in range(200)]
    (d / "venue" / ("doc%d.txt" % i)).write_text(" ".join(sents))
(d / "pairs.tsv").write_text("id\told\tnew\nx\tThe station logged the river level at dawn.\tThe station logged the level of the river at dawn and at dusk on every day of the long season for the survey team and the regional office and the two partner universities.\n")
PYEOF
    a=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" --json 2>/dev/null)
    b=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" --venue-cache "$tmp/vc.json" --json 2>/dev/null)
    [ -s "$tmp/vc.json" ] || { rm -rf "$tmp"; return 1; }
    local before
    before=$(python3 -c "import os,sys; print(os.stat(sys.argv[1]).st_mtime_ns)" "$tmp/vc.json")
    c=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" --venue-cache "$tmp/vc.json" --json 2>/dev/null)
    [ "$before" = "$(python3 -c "import os,sys; print(os.stat(sys.argv[1]).st_mtime_ns)" "$tmp/vc.json")" ] || { rm -rf "$tmp"; return 1; }
    [ "$a" = "$b" ] && [ "$b" = "$c" ] || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp" <<'PYEOF' || { rm -rf "$tmp"; exit 1; }
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
key = json.loads((d / "vc.json").read_text())["key"]
(d / "venue" / "doc0.txt").write_text((d / "venue" / "doc0.txt").read_text() + " The added stage kept the added rank in the pool today.")
(d / "key_before").write_text(key)
PYEOF
    python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/pairs.tsv" --baseline "$tmp/venue" --venue-cache "$tmp/vc.json" --json >/dev/null 2>&1
    python3 - "$tmp" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
assert json.loads((d / "vc.json").read_text())["key"] != (d / "key_before").read_text(), "a changed corpus reused the cache"
PYEOF
    local rc=$?
    rm -rf "$tmp"
    return $rc
}

test_T215() {
    # Author verdicts in a pairs file are set against the flags, and the report
    # names the script that judged: the out-of-sample test of the thresholds is
    # a later round's verdicts. A verdict nobody can read is refused (exit 2).
    local tmp out rc
    tmp=$(mktemp -d) || return 1
    printf 'id\told\tnew\tverdict\treason\na\tThe gauge read twelve points.\tThe gauge read twelve points: a clear sign of drift.\trejected\tcolon\nb\tThe bridge is old.\tThe bridge is very old.\t\t\nc\tThe team met twice.\tThe team met three times.\taccepted\tfact\nd\tRivers rise in spring.\tRivers rise in the spring.\trevised\trewrote\n' > "$tmp/p.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/p.tsv" --json 2>/dev/null)
    printf '%s' "$out" | python3 -c '
import hashlib, json, sys
d = json.load(sys.stdin)
v = d["verdicts"]
assert (v["judged"], v["flagged_rejected"], v["flagged_accepted"], v["unflagged_rejected"], v["unflagged_accepted"]) == (3, 1, 0, 1, 1), v
assert v["script"] == hashlib.sha256(open(".claude/skills/audit/scripts/audit-sentence-changes.py", "rb").read()).hexdigest()
s = {r["where"]: r for r in d["sentences"]}
assert s["d"]["verdict"] == "rejected" and s["d"]["reason"] == "rewrote" and s["b"].get("verdict") is None
' || { rm -rf "$tmp"; return 1; }
    printf 'id\told\tnew\tverdict\nx\tThe gauge read twelve points.\tThe gauge read about twelve points.\tmaybe\n' > "$tmp/q.tsv"
    python3 .claude/skills/audit/scripts/audit-sentence-changes.py --pairs "$tmp/q.tsv" >/dev/null 2>&1; rc=$?
    rm -rf "$tmp"
    [ "$rc" -eq 2 ]
}

test_T216() {
    # The prose view turns a LaTeX draft into Markdown chapters that the
    # chapters/*.md checks can read: headings kept, citations, references,
    # comments and environment names gone, captions fenced at the end, and a
    # file with no prose at all is refused (exit 2).
    local tmp out
    tmp=$(mktemp -d) || return 1
    cat > "$tmp/a.tex" <<'TEXEOF'
\documentclass{article}
\begin{document}
\begin{abstract}
We survey old bridges.
\end{abstract}
\section{Introduction}\label{sec:intro}
Bridges fail slowly~\cite{smith2020} (\S\ref{sec:intro}).% hidden remark
\begin{center}
Spans are long.
\end{center}

Inspections are rare.
\input{sections/02_methods}
\makeatletter\let\x@internal\relax\makeatother
\bibliographystyle{plainstyle}
\bibliography{refs}
\begin{figure}[t]\caption{Cracked piers.}\end{figure}
\begin{equation} x = y \end{equation}
\end{document}
TEXEOF
    printf '%% only a comment\n' > "$tmp/empty.tex"
    python3 .claude/skills/audit/scripts/prose-view.py --out "$tmp/v" "$tmp/a.tex" >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }
    out=$(cat "$tmp/v/chapters/01-a.md")
    printf '%s' "$out" | grep -q '^## Abstract$' || { rm -rf "$tmp"; return 1; }
    printf '%s' "$out" | grep -q '^## Introduction$' || { rm -rf "$tmp"; return 1; }
    printf '%s' "$out" | grep -q '^Bridges fail slowly\.' || { rm -rf "$tmp"; return 1; }
    printf '%s' "$out" | grep -q '^Inspections are rare\.$' || { rm -rf "$tmp"; return 1; }
    printf '%s' "$out" | grep -q 'Cracked piers\.' || { rm -rf "$tmp"; return 1; }
    printf '%s' "$out" | grep -q '^```captions' || { rm -rf "$tmp"; return 1; }
    if printf '%s' "$out" | grep -qE 'smith2020|hidden|\\|center|x = y|02_methods|refs|plainstyle|internal'; then rm -rf "$tmp"; return 1; fi
    python3 .claude/skills/audit/scripts/prose-view.py --out "$tmp/w" "$tmp/empty.tex" >/dev/null 2>&1
    local rc=$?
    rm -rf "$tmp"
    [ "$rc" -eq 2 ]
}

test_T217() {
    # Spelling consistency: a family written both ways is reported at the
    # rarer form; words spelt alike in both conventions (revised, advised) and
    # a capitalised name in mid-sentence are not counted; a text that keeps to
    # one convention passes; the default British mode is unchanged.
    local tmp
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/mixed/chapters" "$tmp/clean/chapters"
    printf 'We organise the survey and digitised the maps.\nThey revised and advised the Research Center on colour.\nA third volume was digitized later.\nThe catalogue grew.\n' > "$tmp/mixed/chapters/01.md"
    printf 'We organise the survey and digitised the maps.\nThey revised the catalogue on colour.\n' > "$tmp/clean/chapters/01.md"
    python3 scripts/audit-british-english.py --base-dir "$tmp/mixed" --mode consistent --json > "$tmp/m.json" 2>/dev/null
    [ $? -eq 1 ] || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp/m.json" <<'PYEOF' || { rm -rf "$tmp"; exit 1; }
import json, sys
d = json.load(open(sys.argv[1]))
words = [i["current"] for i in d["issues"]]
assert words == ["digitized"], words
f = d["families"]["-ise/-ize"]
assert (f["uk"], f["us"]) == (2, 1), f
assert "-re/-er" not in d["families"], "a name in mid-sentence was counted"
PYEOF
    python3 scripts/audit-british-english.py --base-dir "$tmp/clean" --mode consistent >/dev/null 2>&1
    [ $? -eq 0 ] || { rm -rf "$tmp"; return 1; }
    python3 scripts/audit-british-english.py --base-dir "$tmp/mixed" --json | grep -q '"digitized"\|"organize"\|"Center"'
    local rc=$?
    rm -rf "$tmp"
    return $rc
}

test_T218() {
    # Citation reconciliation follows \input into included files, reports a
    # key cited but not defined and an entry defined but never cited, treats
    # \nocite{*} as citing everything, and refuses an unreadable bibliography.
    local tmp
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/tables"
    printf '@article{alpha2020, title={A}, year={2020}}\n@article{beta2021, title={B}, year={2021}}\n@article{gamma2022, title={C}, year={2022}}\n' > "$tmp/refs.bib"
    printf '\\documentclass{article}\\begin{document}\nSee \\citet{alpha2020} and \\cite[p.~3]{delta2023}.\n%% \\cite{gamma2022} is commented out\n\\input{tables/t1}\n\\end{document}\n' > "$tmp/main.tex"
    printf 'Table from \\citep{beta2021}.\n' > "$tmp/tables/t1.tex"
    (cd "$tmp" && python3 "$OLDPWD/.claude/skills/verify-refs/scripts/reconcile-cites.py" --bib refs.bib --json main.tex > r.json 2>/dev/null)
    [ $? -eq 1 ] || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp/r.json" <<'PYEOF' || { rm -rf "$tmp"; exit 1; }
import json, sys
d = json.load(open(sys.argv[1]))
got = sorted((i["kind"], i["key"]) for i in d["issues"])
assert got == [("bib-not-cited", "gamma2022"), ("cited-not-in-bib", "delta2023")], got
assert len(d["files_read"]) == 2, d["files_read"]
PYEOF
    printf '\\nocite{*}\\cite{alpha2020}\n' > "$tmp/all.tex"
    (cd "$tmp" && python3 "$OLDPWD/.claude/skills/verify-refs/scripts/reconcile-cites.py" --bib refs.bib all.tex >/dev/null 2>&1)
    [ $? -eq 0 ] || { rm -rf "$tmp"; return 1; }
    (cd "$tmp" && python3 "$OLDPWD/.claude/skills/verify-refs/scripts/reconcile-cites.py" --bib missing.bib main.tex >/dev/null 2>&1)
    local rc=$?
    rm -rf "$tmp"
    [ "$rc" -eq 2 ]
}

test_T220() {
    # A directory target used to get only the whole-paper average: per-section rates were never computed, so one
    # section far from the rest was averaged away. --per-file measures each file, names the section where each
    # device peaks, and says when the peak sits in a section that should be plain (methods, limitations). A file
    # too short to judge is listed but kept out of the peaks. Synthetic prose only.
    local tmp
    tmp=$(mktemp -d)
    python3 - "$tmp" <<'PYEOF'
import sys
from pathlib import Path
d = Path(sys.argv[1]); (d / "sections").mkdir()
plain = ("The pool holds four hundred images drawn from two collections. Each query names one technique. "
         "We report recall at ten for every retriever and every pool. The counts are listed in the table. ")
dense = ("The score reflects the source of the page rather than its content. "
         "It is the layout, not the drawing, that the retriever reads. ")
(d / "sections" / "02_method.tex").write_text(r"\section{Method}" + " ".join([plain, dense] * 40), encoding="utf-8")
(d / "sections" / "03_results.tex").write_text(r"\section{Results}" + plain * 60, encoding="utf-8")
(d / "sections" / "05_discussion.tex").write_text(r"\section{Discussion}" + plain * 60, encoding="utf-8")
(d / "sections" / "06_note.tex").write_text(r"\section{Note}" + dense * 3, encoding="utf-8")
(d / "sections" / "04_stub.tex").write_text("%% folded into another section; kept so main.tex need not change\n", encoding="utf-8")
PYEOF
    local out
    out=$(python3 .claude/skills/audit/scripts/audit-prose-fingerprint.py --target "$tmp/sections" --per-file --json 2>&1) || true
    rm -rf "$tmp"
    python3 - "$out" <<'PYEOF'
import json, sys
r = json.loads(sys.argv[1])
pf = r.get("per_file") or {}
assert set(pf) == {"02_method.tex", "03_results.tex", "04_stub.tex", "05_discussion.tex", "06_note.tex"}, sorted(pf)
assert pf["04_stub.tex"]["words"] == 0 and pf["04_stub.tex"]["short"] is True, "a file with no prose is listed, not dropped"
assert pf["06_note.tex"]["short"] is True and pf["02_method.tex"]["short"] is False, pf
peak = (r.get("peaks") or {}).get("contrast_per_1k") or {}
assert peak.get("file") == "02_method.tex" and peak.get("role") == "method" and peak.get("verdict") == "backwards", peak
assert "06_note.tex" not in json.dumps(r.get("peaks")), "a file too short to judge must stay out of the peaks"
assert r.get("per_section_note") is None and isinstance(r.get("per_section_cv"), dict), (r.get("per_section_note"), r.get("per_section_cv"))
PYEOF
}

test_T219() {
    # The fingerprint reads LaTeX prose without environment names: a
    # \begin{center} left the word "center" in the text, and a colon before
    # it was counted as an explanatory colon.
    python3 - <<'PYEOF'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("fp", ".claude/skills/audit/scripts/audit-prose-fingerprint.py")
fp = importlib.util.module_from_spec(spec); sys.argv = ["x"]; spec.loader.exec_module(fp)
text = fp.strip_markup("\\begin{document}Checked character by character:\n\\begin{center}\\small Plate one.\\end{center}\\end{document}", ".tex")
assert "center" not in text and "document" not in text, text
import re
assert not re.search(fp.EXPLANATORY_COLON, text), text
PYEOF
}

run_test "T138 claim positioning recognises Harvard author-year in Markdown" test_T138
run_test "T142 claim ledger: a snippet that is not in the archived source" test_T142
run_test "T143 claim ledger: a claim that is no longer in the manuscript" test_T143
run_test "T144 claim ledger: coverage of citing sentences and the qualifier prompt" test_T144
run_test "T145 claim ledger: checking nothing is not a pass" test_T145
run_test "T146 claim ledger: a negative claim needs the full text" test_T146
run_test "T147 claim ledger: citing sentences with an empty ledger is not a pass" test_T147
run_test "T148 commit gate: a new assertion with no ledger row" test_T148
run_test "T149 commit gate: unchanged sentences are not this change's business" test_T149
run_test "T150 commit gate: a credit passes only when the key is listed" test_T150
run_test "T151 commit gate: an existing key used in a new sentence is unaccounted" test_T151
run_test "T152 commit gate: gating against a ref without the file" test_T152
run_test "T153 commit gate: a credit does not cover a different procedure" test_T153
run_test "T154 verify-refs: an empty bibliography is not a pass" test_T154
run_test "T155 verify-refs: --allow-empty says the emptiness is expected" test_T155
run_test "T156 count-words: an unrecognised argument stops it" test_T156
run_test "T157 every check fails closed and every script is registered" test_T157
run_test "T158 review findings: an anchor past the end of the file" test_T158
run_test "T159 review findings: no declaration of what was reviewed" test_T159
run_test "T160 review findings: files read and nothing found is a pass" test_T160
run_test "T161 review findings: a finding about a file never declared read" test_T161
run_test "T162 review findings: the named source must be on disk" test_T162
run_test "T163 number ledger: the locator must be verbatim in the artifact" test_T163
run_test "T164 number ledger: a number reported without its scope" test_T164
run_test "T165 number ledger: the number is no longer in the manuscript" test_T165
run_test "T166 number ledger: a locator that does not carry the artifact value" test_T166
run_test "T167 number ledger: a clean ledger passes and lists what it misses" test_T167
run_test "T168 number ledger: printed and artifact values that do not relate" test_T168
run_test "T139 a baseline holding a draft of the target withholds percentiles" test_T139
run_test "T140 the overlap waiver restores percentiles without asserting the precondition" test_T140
run_test "T169 the fidelity audit says what it did not read, and how much it did" test_T169
run_test "T170 every baseline candidate is accounted for in the report" test_T170
run_test "T171 per-section metrics report their absence instead of vanishing" test_T171
run_test "T172 a wrapped keyword is one term, and an unused one says so" test_T172
run_test "T173 a bracketed natbib locator is still a citation" test_T173
run_test "T174 a refused novelty claim is not a novelty claim" test_T174
run_test "T175 the venue frame is recorded and the registrar decides membership" test_T175
run_test "T176 a corpus under the floor fails closed" test_T176
run_test "T177 --dry-run builds the frame and fetches nothing" test_T177
run_test "T178 session scan: no remote in sight is not a pass" test_T178
run_test "T179 session scan: a branch another session merged and deleted" test_T179
run_test "T180 session scan: a foreign commit in the push range" test_T180
run_test "T181 session scan: a staged file older than the session" test_T181
run_test "T182 session scan: the transcript's first user record is the start" test_T182
run_test "T183 session scan: an upstream that is a different branch" test_T183
run_test "T184 the suite header counts the tests this file runs" test_T184
run_test "T185 public-content audit: a base-dir with no public surface is not a pass" test_T185
run_test "T186 public-content audit: the count is the files read, none skipped for encoding" test_T186
run_test "T187 public-content audit: the real tree's count clears an independent floor" test_T187
run_test "T188 the scripts/ audits fail closed on an empty base-dir" test_T188
run_test "T189 every numbered mention of the skill catalogue matches the skills on disk" test_T189
run_test "T198 number ledger: an artifact file is a source, never prose" test_T198
run_test "T199 number ledger: a number with thousands separators is one number" test_T199
run_test "T200 number ledger: exact rounding is a relation, other digits are not" test_T200
run_test "T201 number ledger: a copy that drifts while another copy holds" test_T201
run_test "T202 number ledger: scopes and locators end at a digit boundary" test_T202
run_test "T203 prose fingerprint: a baseline file that extracted as symbols is named, not counted" test_T203
run_test "T204 changed sentences: a proposed rewrite is read against the sentence it replaces" test_T204
run_test "T205 changed sentences: only what changed between two versions is read, a dot directory is not the draft" test_T205
run_test "T206 changed sentences: a rewrite is placed among the venue's sentences; a corpus too small is refused" test_T206
run_test "T207 changed sentences: each kind of addition is flagged by name; a plainer rewrite and a term swap are not" test_T207
run_test "T208 changed sentences: splits, expansions and additions between two versions are all judged" test_T208
run_test "T209 changed sentences: list items and captions are read; references, comments and math make no punctuation" test_T209
run_test "T210 changed sentences: prepositions, -ly adjectives, a comma for a semicolon and a name are not flagged" test_T210
run_test "T211 venue topic fit: the nearest article and the percentile; an empty corpus or an empty title is refused" test_T211
run_test "T212 venue topic fit: a seeded sample repeats; a tally with intervals; a half-coded sheet is refused" test_T212
run_test "T213 venue topic fit: the corpus request carries no personal data; abstracts rebuilt in order" test_T213
run_test "T214 changed sentences: the venue's measured sentences are cached and a changed corpus is measured again" test_T214
run_test "T215 changed sentences: author verdicts are set against the flags, and an unreadable verdict is refused" test_T215
run_test "T216 prose view: a LaTeX draft becomes Markdown chapters the chapter checks can read" test_T216
run_test "T217 spelling consistency: a convention written both ways is reported at the rarer form" test_T217
run_test "T218 citation reconciliation: cited-not-defined and defined-not-cited, across \\input" test_T218
run_test "T219 fingerprint: LaTeX environment names are not prose" test_T219
run_test "T220 fingerprint: --per-file names the section where a device peaks, and a plain section that peaks is backwards" test_T220
run_test "T190 every path the README's structure block names exists on disk" test_T190
run_test "T191 writing-loop engine tests pass (hermetic fixtures only)" test_T191
run_test "T192 every writing-loop mutation turns its named test red" test_T192
run_test "T193 experimental/ is audited and carries no home-directory paths" test_T193
run_test "T194 claim ledger: an accepted method credit is not a missing row in the full scan" test_T194
run_test "T195 claim ledger: a key may be credited for several procedures, only a named one covers" test_T195
run_test "T196 an escaped ampersand in the registrar's title is not another journal" test_T196
run_test "T197 both spellings of a venue's ampersand are queried, once each" test_T197

# --- Generated copies --------------------------------------------------------

gencopy_fixture() {
    # $1/data: a data repository whose committed generator writes t1.tex from outputs/values.json.
    # $1/ms: a manuscript holding a copy of that table, with a provenance comment the generator does not write.
    mkdir -p "$1/data/outputs" "$1/ms/tables" || return 1
    cat > "$1/data/gen.py" <<'EOF'
import json, os, sys
out = sys.argv[1]
v = json.load(open("outputs/values.json"))
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, "t1.tex"), "w") as f:
    f.write("% generated by gen.py\n\\begin{tabular}{lr}\nA & " + "{:.2f}".format(v["a"]) + " \\\\\nB & "
            + "{:.2f}".format(v["b"]) + " \\\\\n\\end{tabular}\n")
EOF
    printf '{"a": 0.634, "b": 12.5}\n' > "$1/data/outputs/values.json"
    git -C "$1/data" init -q && git -C "$1/data" add gen.py outputs/values.json \
        && git -C "$1/data" -c user.name=t -c user.email=t@example.invalid commit -qm init || return 1
    printf '%% source: outputs/values.json\n\\begin{tabular}{lr}\nA & 0.63 \\\\\nB & 12.50 \\\\\n\\end{tabular}\n' \
        > "$1/ms/tables/t1.tex"
    python3 - "$1" <<'EOF'
import json, sys
root = sys.argv[1]
json.dump({"covers": ["tables/*.tex"], "hand": {},
           "generators": [{"name": "gen", "repo": root + "/data", "export": ["gen.py", "outputs/*.json"],
                           "run": ["python3", "gen.py", "{out}"], "copies": {"tables/t1.tex": "{out}/t1.tex"}}]},
          open(root + "/ms/generated.json", "w"))
EOF
}

test_T230() {
    # A copy that is what the committed generator emits passes, a provenance comment aside; one changed cell fails
    # and the report shows the line.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    [ "$status" = "0" ] || { echo "same copy: expected exit 0, got $status: $out"; rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['same']==['tables/t1.tex'], d" || { rm -rf "$tmp"; return 1; }
    sed -i.bak 's/A \& 0.63/A \& 0.64/' "$tmp/ms/tables/t1.tex" && rm "$tmp/ms/tables/t1.tex.bak"
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    rm -rf "$tmp"
    [ "$status" = "1" ] || { echo "changed cell: expected exit 1, got $status"; return 1; }
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
f=[x for x in d['findings'] if x['kind']=='differs']
assert len(f)==1 and f[0]['copy']=='tables/t1.tex', d['findings']
assert '-A & 0.64 \\\\\\\\' in f[0]['lines'] and '+A & 0.63 \\\\\\\\' in f[0]['lines'], f[0]['lines']
"
}

test_T231() {
    # The data repository's working tree is not what is checked: an uncommitted change to the generator is
    # reported and not used, and a committed file at a produced path is removed before the run, so a generator
    # that writes nothing cannot pass on the file already there.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    sed -i.bak 's/"{:.2f}".format(v\["a"\])/"{:.3f}".format(v["a"])/' "$tmp/data/gen.py" && rm "$tmp/data/gen.py.bak"
    git -C "$tmp/data" diff --quiet && { echo "fixture: the working-tree edit did not happen"; rm -rf "$tmp"; return 1; }
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    [ "$status" = "0" ] || { echo "uncommitted edit was used: exit $status: $out"; rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['generators'][0]['dirty']==['gen.py'], d['generators']" \
        || { rm -rf "$tmp"; return 1; }
    git -C "$tmp/data" checkout -q gen.py
    cp "$tmp/ms/tables/t1.tex" "$tmp/data/outputs/t1.tex"
    git -C "$tmp/data" add outputs/t1.tex && git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qm stale
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p))
m["generators"][0]["export"].append("outputs/t1.tex")
m["generators"][0]["copies"]["tables/t1.tex"] = "outputs/t1.tex"
json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    rm -rf "$tmp"
    [ "$status" = "1" ] || { echo "stale committed output was read back: exit $status"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert [f['kind'] for f in d['findings']]==['output-missing'], d['findings']"
}

test_T232() {
    # A table under covers that no generator names fails until it is listed as made by hand; a produced path
    # outside the run's own directories is refused.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    printf '\\begin{tabular}{l}\nx \\\\\n\\end{tabular}\n' > "$tmp/ms/tables/t2.tex"
    python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json > "$tmp/o.json"
    status=$?
    [ "$status" = "1" ] || { echo "unlisted: expected exit 1, got $status"; rm -rf "$tmp"; return 1; }
    python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert [(f['kind'],f['copy']) for f in d['findings']]==[('unlisted','tables/t2.tex')], d['findings']" "$tmp/o.json" \
        || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["hand"] = {"tables/t2.tex": "typed by hand"}; json.dump(m, open(p, "w"))
EOF
    python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json > "$tmp/o.json"
    status=$?
    [ "$status" = "0" ] || { echo "hand-listed: expected exit 0, got $status"; rm -rf "$tmp"; return 1; }
    python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['hand']==[{'copy':'tables/t2.tex','reason':'typed by hand'}], d['hand']" "$tmp/o.json" \
        || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["copies"]["tables/t1.tex"] = sys.argv[1] + "/ms/tables/t1.tex"; json.dump(m, open(p, "w"))
EOF
    python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json > "$tmp/o.json"
    status=$?
    python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert [f['kind'] for f in d['findings']]==['generator-failed'] and 'outside' in d['findings'][0]['detail'], d['findings']" "$tmp/o.json"
    local ok=$?
    rm -rf "$tmp"
    [ "$ok" = "0" ] && [ "$status" = "1" ] || { echo "outside produced path: exit $status"; return 1; }
}

test_T233() {
    # Nothing compared is not a pass: a missing manifest, and a manifest whose only entry is made by hand, exit 2.
    local tmp status
    tmp=$(mktemp -d) || return 1
    python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp" --manifest generated.json --json >/dev/null 2>&1
    status=$?
    [ "$status" = "2" ] || { echo "missing manifest: expected 2, got $status"; rm -rf "$tmp"; return 1; }
    mkdir -p "$tmp/tables" && printf 'x\n' > "$tmp/tables/t.tex"
    printf '{"covers": ["tables/*.tex"], "hand": {"tables/t.tex": "by hand"}, "generators": []}\n' > "$tmp/generated.json"
    python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp" --manifest generated.json --json >/dev/null 2>&1
    status=$?
    rm -rf "$tmp"
    [ "$status" = "2" ] || { echo "hand only: expected 2, got $status"; return 1; }
}

run_test "T230 generated copies: a copy the committed generator emits passes, one changed cell fails with its line" test_T230
run_test "T231 generated copies: the data repository's working tree is not used, and a committed output is not read back" test_T231
run_test "T232 generated copies: an unlisted table fails until listed as made by hand; a produced path outside the run is refused" test_T232
run_test "T233 generated copies: nothing compared exits 2" test_T233

gencopy_lib_fixture() {
    # A data repository whose generator lives in scripts/ and imports mylib from the repository root, so only the
    # archive's own mylib is the committed one; the working tree's mylib is edited and not committed.
    mkdir -p "$1/data/scripts" "$1/data/mylib" "$1/ms/tables" || return 1
    printf 'V = "0.63"\n' > "$1/data/mylib/__init__.py"
    cat > "$1/data/scripts/make.py" <<'EOF'
import os, sys
sys.path.append(os.getcwd())
import mylib
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
open(os.path.join(out, "t.tex"), "w").write("A & " + mylib.V + "\n")
EOF
    git -C "$1/data" init -q && git -C "$1/data" add scripts mylib \
        && git -C "$1/data" -c user.name=t -c user.email=t@example.invalid commit -qm init || return 1
    printf 'V = "0.71"\n' > "$1/data/mylib/__init__.py"
    printf 'A & 0.71\n' > "$1/ms/tables/t.tex"
    python3 - "$1" "$2" <<'EOF'
import json, sys
root, py = sys.argv[1], sys.argv[2]
json.dump({"covers": ["tables/*.tex"], "hand": {},
           "generators": [{"name": "gen", "repo": root + "/data", "export": ["scripts", "mylib"],
                           "run": [py, "scripts/make.py", "{out}"], "copies": {"tables/t.tex": "{out}/t.tex"}}]},
          open(root + "/ms/generated.json", "w"))
EOF
}

test_T234() {
    # The working tree must not reach the run: not through PYTHONPATH, not through an editable install in the
    # interpreter's environment, not through {repo} in the arguments. Each would make a copy that matches only
    # uncommitted code pass.
    local tmp out status sp
    tmp=$(mktemp -d) || return 1
    python3 -m venv --without-pip "$tmp/venv" || { rm -rf "$tmp"; return 1; }
    gencopy_lib_fixture "$tmp" "$tmp/venv/bin/python" || { rm -rf "$tmp"; return 1; }
    out=$(PYTHONPATH="$tmp/data" python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['same']==[] and [f['kind'] for f in d['findings']]==['differs'], d['findings']" \
        || { echo "PYTHONPATH reached the run (exit $status)"; rm -rf "$tmp"; return 1; }
    sp=$("$tmp/venv/bin/python" -c "import site; print(site.getsitepackages()[0])")
    printf '%s\n' "$tmp/data" > "$sp/_editable_data.pth"
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and [x['kind'] for x in f]==['generator-failed'] and '_editable_data.pth' in f[0]['detail'], f" \
        || { echo "an editable install into the repository was not caught (exit $status)"; rm -rf "$tmp"; return 1; }
    rm "$sp/_editable_data.pth"
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"][1] = "{repo}/scripts/make.py"; json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    rm -rf "$tmp"
    [ "$status" = "1" ] || { echo "{repo} in the arguments: expected exit 1, got $status"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert [x['kind'] for x in f]==['generator-failed'] and 'names the working tree' in f[0]['detail'], f"
}

test_T235() {
    # Copies are read before the generators run: a generator that also writes into the manuscript cannot make its
    # own copy match, and the change is reported.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    printf 'import shutil, sys\nshutil.copy(sys.argv[1] + "/t1.tex", sys.argv[2])\n' > "$tmp/data/sync.py"
    git -C "$tmp/data" add sync.py && git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qm sync
    sed -i.bak 's/A \& 0.63/A \& 0.99/' "$tmp/ms/tables/t1.tex" && rm "$tmp/ms/tables/t1.tex.bak"
    python3 - "$tmp" <<'EOF'
import json, sys
root = sys.argv[1]
p = root + "/ms/generated.json"
m = json.load(open(p))
m["generators"][0]["export"].append("sync.py")
m["generators"][0]["run"] = ["sh", "-c", "python3 gen.py {out} && python3 sync.py {out} " + root + "/ms/tables/t1.tex"]
json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    rm -rf "$tmp"
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); k=sorted(f['kind'] for f in d['findings']); assert k==['copy-changed','differs'], d['findings']"
}

test_T236() {
    # A produced path that climbs out with .. or through a committed link is refused, and nothing outside the
    # run's own directories is removed.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    mkdir -p "$tmp/elsewhere" && printf 'keep\n' > "$tmp/elsewhere/t1.tex" && printf 'keep\n' > "$tmp/victim.tex"
    ln -s "$tmp/elsewhere" "$tmp/data/results"
    git -C "$tmp/data" add results && git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qm link
    for target in "{out}/../../../victim.tex" "results/t1.tex"; do
        python3 - "$tmp" "$target" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p))
m["generators"][0]["export"] = ["gen.py", "outputs/values.json", "results"]
m["generators"][0]["copies"]["tables/t1.tex"] = sys.argv[2]
json.dump(m, open(p, "w"))
EOF
        out=$(TMPDIR="$tmp" python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json 2>&1)
        status=$?
        [ -f "$tmp/victim.tex" ] && [ -f "$tmp/elsewhere/t1.tex" ] || { echo "$target: a file outside the run was removed"; rm -rf "$tmp"; return 1; }
        [ "$status" = "1" ] || { echo "$target: expected exit 1, got $status: $out"; rm -rf "$tmp"; return 1; }
        echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert [f['kind'] for f in d['findings']] in (['generator-failed'], ['output-missing']), d['findings']" \
            || { rm -rf "$tmp"; return 1; }
    done
    rm -rf "$tmp"
}

test_T237() {
    # Comparisons that used to fold two different files together: an empty output against a comment-only copy, a
    # trailing % (which joins lines in LaTeX), an invalid UTF-8 byte. And a covers pattern with a typo is said, and
    # a table whose name differs only in case is still unlisted.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    # LaTeX joins a line ending in % to the next: the copy prints 0.85 where the generator prints 0.8 and 5.
    printf 'import os, sys\nos.makedirs(sys.argv[1], exist_ok=True)\nopen(os.path.join(sys.argv[1], "t1.tex"), "w").write("A & 0.8\\n5 \\\\\\\\\\n")\n' > "$tmp/data/gen.py"
    git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qam joined
    printf 'A & 0.8%%\n5 \\\\\n' > "$tmp/ms/tables/t1.tex"
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert [f['kind'] for f in d['findings']]==['differs'], d['findings']" \
        || { echo "a trailing % was folded away"; rm -rf "$tmp"; return 1; }
    printf '%% nothing but a comment\n' > "$tmp/ms/tables/t1.tex"
    printf 'import os, sys\nos.makedirs(sys.argv[1], exist_ok=True)\nopen(os.path.join(sys.argv[1], "t1.tex"), "w").write("%% generated\\n")\n' > "$tmp/data/gen.py"
    git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qam empty
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert [f['kind'] for f in d['findings']]==['empty-output'], d['findings']" \
        || { echo "empty output matched a comment-only copy (exit $status)"; rm -rf "$tmp"; return 1; }
    printf 'import os, sys\nos.makedirs(sys.argv[1], exist_ok=True)\nopen(os.path.join(sys.argv[1], "t1.tex"), "wb").write(b"caf\\xe9\\n")\n' > "$tmp/data/gen.py"
    git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qam bytes
    printf 'caf\xe8\n' > "$tmp/ms/tables/t1.tex"
    printf 'x\n' > "$tmp/ms/tables/T2.TEX"
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["covers"] = ["tables/*.tex", "tabels/*.tex"]; json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    status=$?
    rm -rf "$tmp"
    [ "$status" = "1" ] || { echo "expected exit 1, got $status"; return 1; }
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
k=sorted((f['kind'], f['copy']) for f in d['findings'])
assert k==[('covers-empty','tabels/*.tex'),('differs','tables/t1.tex'),('unlisted','tables/T2.TEX')], k
"
}

test_T238() {
    # One copy is one copy: ./ in a key names the same file, a copy named by two generators is reported once as a
    # manifest error, and a generator that outlives its timeout takes its children with it.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp" <<'EOF'
import json, sys, copy
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p))
g = m["generators"][0]; g["copies"] = {"./tables/t1.tex": "{out}/t1.tex"}
g2 = copy.deepcopy(g); g2["name"] = "gen2"; g2["copies"] = {"tables/t1.tex": "{out}/t1.tex"}
m["generators"].append(g2)
json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    echo "$out" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['same']==['tables/t1.tex'] and d['copies_checked']==1, (d['same'], d['copies_checked'])
assert [f['kind'] for f in d['findings']]==['listed-twice'], d['findings']
" || { rm -rf "$tmp"; return 1; }
    python3 - "$tmp" <<'EOF'
import json, sys
root = sys.argv[1]
p = root + "/ms/generated.json"
m = json.load(open(p)); m["generators"] = m["generators"][:1]
m["generators"][0]["run"] = ["sh", "-c", "(sleep 3; touch " + root + "/late) & sleep 30"]
json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json --timeout 1)
    status=$?
    sleep 4
    [ ! -e "$tmp/late" ] || { echo "a child outlived the timeout"; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
    [ "$status" = "1" ] || { echo "timeout: expected exit 1, got $status"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert 'timed out' in d['findings'][0]['detail'], d['findings']"
}

run_test "T234 generated copies: the working tree does not reach the run through PYTHONPATH, an editable install or {repo}" test_T234
run_test "T235 generated copies: copies are read before the run, and a generator writing into one is reported" test_T235
run_test "T236 generated copies: a produced path out through .. or a link is refused and removes nothing outside" test_T236
run_test "T237 generated copies: empty output, a trailing %, a stray byte, a covers typo and a case-only name are not folded away" test_T237
run_test "T238 generated copies: one copy is counted once, and a timeout takes the generator's children with it" test_T238

# --- Float reviews -------------------------------------------------------------

float_fixture() {
    # A draft with a figure (a TikZ input and an image) in its main file and a table whose environment lives in an
    # input file; a paragraph of prose besides.
    mkdir -p "$1/figures" "$1/tables" "$1/sections" || return 1
    cat > "$1/main.tex" <<'EOF'
\documentclass{article}
\begin{document}
\input{sections/results}
\end{document}
EOF
    cat > "$1/sections/results.tex" <<'EOF'
\section{Results}
The gauges agree.
\begin{figure}[tb]
  \input{figures/span}
  \includegraphics{figures/photo}
  \caption{Two spans, read at dawn.}\label{fig:span}
\end{figure}
\input{tables/counts}
EOF
    printf '\\begin{tikzpicture}\\node {span};\\end{tikzpicture}\n' > "$1/figures/span.tex"
    printf 'PNGBYTES-1' > "$1/figures/photo.png"
    printf '\\begin{table}\\caption{Counts.}\\label{tab:counts}\n\\begin{tabular}{lr}A & 12 \\\\\n\\end{tabular}\\end{table}\n' > "$1/tables/counts.tex"
}

float_fp() {
    python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$1" --main main.tex --reviews reviews.tsv --json \
        | python3 -c "import json,sys; d=json.load(sys.stdin); print({f['id']: f['fingerprint'] for f in d['floats'] + d.get('preambles', [])}['$2'])"
}

test_T239() {
    # One reviewed float of two fails and names the other; both reviewed passes; new bytes in the figure's image
    # make its review an older version's; a prose edit elsewhere does not.
    local tmp out status fp_fig fp_tab
    tmp=$(mktemp -d) || return 1
    float_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    fp_fig=$(float_fp "$tmp" fig:span) && fp_tab=$(float_fp "$tmp" tab:counts) && fp_pre=$(float_fp "$tmp" preamble:main.tex) \
        || { rm -rf "$tmp"; return 1; }
    printf 'label\tfingerprint\treviewer\tdate\tverdict\tnote\nfig:span\t%s\tA. Reader\t2026-01-01\tok\t\npreamble:main.tex\t%s\tA. Reader\t2026-01-01\tok\t\n' "$fp_fig" "$fp_pre" > "$tmp/reviews.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json)
    status=$?
    [ "$status" = "1" ] || { echo "one unreviewed: expected exit 1, got $status"; rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert [(f['kind'],f['float']) for f in d['findings']]==[('unreviewed','tab:counts')], d['findings']" \
        || { rm -rf "$tmp"; return 1; }
    printf 'tab:counts\t%s\tA. Reader\t2026-01-01\tok\t\n' "$fp_tab" >> "$tmp/reviews.tsv"
    python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json >/dev/null
    status=$?
    [ "$status" = "0" ] || { echo "both reviewed: expected exit 0, got $status"; rm -rf "$tmp"; return 1; }
    printf 'The gauges agree, mostly.\n' >> "$tmp/sections/results.tex"
    python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json >/dev/null
    status=$?
    [ "$status" = "0" ] || { echo "a prose edit outside the floats reopened a review (exit $status)"; rm -rf "$tmp"; return 1; }
    printf 'PNGBYTES-2' > "$tmp/figures/photo.png"
    out=$(python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json)
    status=$?
    rm -rf "$tmp"
    [ "$status" = "1" ] || { echo "changed image: expected exit 1, got $status"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert [(x['kind'],x['float']) for x in f]==[('unreviewed','fig:span')] and 'older version' in f[0]['detail'], f"
}

test_T240() {
    # The latest current row decides: fix keeps a float open, a later ok closes it. A row for a label that is gone
    # is only a prompt; a pulled-in file that is not there fails.
    local tmp out status fp_fig fp_tab
    tmp=$(mktemp -d) || return 1
    float_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    fp_fig=$(float_fp "$tmp" fig:span) && fp_tab=$(float_fp "$tmp" tab:counts) && fp_pre=$(float_fp "$tmp" preamble:main.tex) \
        || { rm -rf "$tmp"; return 1; }
    { printf 'label\tfingerprint\treviewer\tdate\tverdict\tnote\n'
      printf 'preamble:main.tex\t%s\tA. Reader\t2026-01-01\tok\t\n' "$fp_pre"
      printf 'fig:span\t%s\tA. Reader\t2026-01-01\tfix\tlabel runs into the frame\n' "$fp_fig"
      printf 'tab:counts\t%s\tA. Reader\t2026-01-01\tok\t\n' "$fp_tab"
      printf 'fig:gone\t0000000000000000\tA. Reader\t2026-01-01\tok\t\n'; } > "$tmp/reviews.tsv"
    out=$(python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json)
    status=$?
    [ "$status" = "1" ] || { echo "fix: expected exit 1, got $status"; rm -rf "$tmp"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); k=[(f['kind'],f['float']) for f in d['findings']]; assert k==[('review-open','fig:span'),('stale-row','fig:gone')], k" \
        || { rm -rf "$tmp"; return 1; }
    printf 'fig:span\t%s\tB. Reader\t2026-01-02\tok\tmoved the label\n' "$fp_fig" >> "$tmp/reviews.tsv"
    python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json >/dev/null
    status=$?
    [ "$status" = "0" ] || { echo "a later ok: expected exit 0, got $status"; rm -rf "$tmp"; return 1; }
    rm "$tmp/figures/photo.png"
    out=$(python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json)
    status=$?
    rm -rf "$tmp"
    [ "$status" = "1" ] || { echo "missing image: expected exit 1, got $status"; return 1; }
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert ('missing-file','fig:span') in [(f['kind'],f['float']) for f in d['findings']], d['findings']"
}

test_T241() {
    # Nothing found is not a pass, and a record that cannot be read is not an empty one.
    local tmp status
    tmp=$(mktemp -d) || return 1
    printf '\\documentclass{article}\\begin{document}Text.\\end{document}\n' > "$tmp/main.tex"
    python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json >/dev/null 2>&1
    status=$?
    [ "$status" = "2" ] || { echo "no float: expected 2, got $status"; rm -rf "$tmp"; return 1; }
    float_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    printf 'figure\thash\n' > "$tmp/reviews.tsv"
    python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv --json >/dev/null 2>&1
    status=$?
    rm -rf "$tmp"
    [ "$status" = "2" ] || { echo "bad header: expected 2, got $status"; return 1; }
}

test_T242() {
    # --render: the page is the PDF's physical page, from the named destination of the label's anchor, not the
    # printed number (here they are swapped, as front matter numbered apart makes them); a float the PDF shows at an
    # older version is marked and an unchanged one is not. Without pdftoppm it says so and exits 2.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    float_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    git -C "$tmp" init -q && git -C "$tmp" add -A . && git -C "$tmp" -c user.name=t -c user.email=t@example.invalid commit -qm v1
    python3 - "$tmp/doc.pdf" <<'EOF'
import sys
objs = [b"<< /Type /Catalog /Pages 2 0 R /Dests << /figure.1 [4 0 R /XYZ 0 0 null] /table.1 [3 0 R /XYZ 0 0 null] >> >>",
        b"<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 72 72] >>", b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 72 72] >>"]
out, offs = b"%PDF-1.4\n", []
for i, o in enumerate(objs, 1):
    offs.append(len(out)); out += b"%d 0 obj\n" % i + o + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
EOF
    printf '\\newlabel{fig:span}{{1}{1}{Two spans}{figure.1}{}}\n\\newlabel{tab:counts}{{1}{2}{Counts}{table.1}{}}\n' > "$tmp/doc.aux"
    printf 'PNGBYTES-2' > "$tmp/figures/photo.png"
    # the figure now says something in words, one sentence of it a prediction; the sheet must set it out, marked
    printf '\\begin{tikzpicture}\\node {If a gauge drifts, the spans should split.};\\end{tikzpicture}\n' > "$tmp/figures/span.tex"
    printf '# Claims\n## C1 The spans\n- 允许的说法：the two spans agree within the gauge error\n' > "$tmp/claims.md"
    git -C "$tmp" -c user.name=t -c user.email=t@example.invalid commit -qam v2
    out=$(python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp" --main main.tex --reviews reviews.tsv \
          --render --pdf "$tmp/doc.pdf" --aux "$tmp/doc.aux" --built-from HEAD~1 --out "$tmp/sheet" --claims "$tmp/claims.md" 2>&1)
    status=$?
    if ! command -v pdftoppm >/dev/null 2>&1; then
        rm -rf "$tmp"
        [ "$status" = "2" ] && echo "$out" | grep -q "pdftoppm is not installed" && return 0
        echo "without pdftoppm: expected exit 2 and the reason, got $status: $out"; return 1
    fi
    [ "$status" = "0" ] || { echo "render: expected exit 0, got $status: $out"; rm -rf "$tmp"; return 1; }
    [ -f "$tmp/sheet/doc-p001.png" ] && [ -f "$tmp/sheet/doc-p002.png" ] || { echo "pages not rendered: $(ls "$tmp/sheet")"; rm -rf "$tmp"; return 1; }
    grep -q '`fig:span` · PDF page 2' "$tmp/sheet/REVIEW.md" && grep -q '`tab:counts` · PDF page 1' "$tmp/sheet/REVIEW.md" \
        || { echo "pages taken from the printed numbers: $(grep '^## ' "$tmp/sheet/REVIEW.md")"; rm -rf "$tmp"; return 1; }
    echo "$out" | grep -q "fig:span: PDF built from HEAD~1, where this float was a different version" \
        || { echo "the older figure was not marked: $out"; rm -rf "$tmp"; return 1; }
    echo "$out" | grep -q "tab:counts: PDF built from" && { echo "the unchanged table was marked: $out"; rm -rf "$tmp"; return 1; }
    # what the reviewer is asked to check, what the paper may say, and the figure's words with the prediction marked
    grep -q "For each figure and table, check:" "$tmp/sheet/REVIEW.md" \
        && grep -q "C1 The spans: the two spans agree within the gauge error" "$tmp/sheet/REVIEW.md" \
        && grep -q "  - ⚑ If a gauge drifts, the spans should split." "$tmp/sheet/REVIEW.md" \
        && grep -q "  - Two spans, read at dawn." "$tmp/sheet/REVIEW.md" \
        || { echo "the sheet does not set out the checklist, the allowed wordings or the figure's words:"; cat "$tmp/sheet/REVIEW.md"; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
}

test_T243() {
    # A float that prints differently must not keep its old review: a paragraph break between two panels, a
    # trailing % removed, an image whose argument sits after a space or a line break, a macro file the preamble
    # inputs, a data file an \addplot table reads. A comment-only change to a regenerated table keeps its review.
    python3 - "$REPO_ROOT/.claude/skills/audit/scripts/audit-float-reviews.py" <<'EOF'
import json, subprocess, sys, tempfile
from pathlib import Path
S = sys.argv[1]
MAIN = "\\documentclass{article}\n\\input{numbers}\n\\begin{document}\n\\input{body}\n\\end{document}\n"
BODY = ("\\begin{figure}\n\\includegraphics{a}%\n\\includegraphics[width=2cm]\n{b}\n\\input{plot}\n"
        "\\caption{Panels.}\\label{fig:p}\n\\end{figure}\n\\input{t}\n")
FILES = {"main.tex": MAIN, "body.tex": BODY, "numbers.tex": "\\newcommand{\\n}{12}\n", "a.png": "A", "b.png": "B",
         "plot.tex": "\\begin{tikzpicture}\\begin{axis}\\addplot table {data.dat};\\end{axis}\\end{tikzpicture}\n",
         "data.dat": "x y\n1 2\n",
         "t.tex": "% generated 10:00\n\\begin{table}\\caption{T.}\\label{tab:t}\\begin{tabular}{l}\\n\\end{tabular}\\end{table}\n"}
def fps(root):
    r = subprocess.run([sys.executable, S, "--base-dir", str(root), "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                       capture_output=True, text=True)
    d = json.loads(r.stdout)
    return {f["id"]: f["fingerprint"] for f in d["floats"] + d["preambles"]}
def case(edit):
    with tempfile.TemporaryDirectory() as d:
        root = Path(d)
        for k, v in FILES.items():
            (root / k).write_text(v)
        before = fps(root)
        k, old, new = edit
        p = root / k
        p.write_text(p.read_text().replace(old, new) if old else new)
        return before, fps(root)
changes = {"paragraph break": ("body.tex", "{a}%\n", "{a}%\n\n"),
           "trailing % removed": ("body.tex", "{a}%\n", "{a}\n"),
           "image after a line break": ("b.png", None, "B2"),
           "addplot data file": ("data.dat", None, "x y\n1 3\n")}
for name, edit in changes.items():
    b, a = case(edit)
    assert b["fig:p"] != a["fig:p"], f"{name}: the figure kept its fingerprint"
b, a = case(("t.tex", "% generated 10:00", "% generated 11:30"))
assert b["tab:t"] == a["tab:t"], "a comment-only change reopened the table"
b, a = case(("plot.tex", None, "% regenerated 11:30\n" + FILES["plot.tex"]))
assert b["fig:p"] == a["fig:p"], "a comment-only change to a file the figure inputs reopened it"
b, a = case(("plot.tex", None, FILES["plot.tex"].replace("\\begin{axis}", "\\begin{axis}[ymax=5]")))
assert b["fig:p"] != a["fig:p"], "a real change to a file the figure inputs kept its review"
b, a = case(("numbers.tex", None, "\\newcommand{\\n}{13}\n"))
assert b["preamble:main.tex"] != a["preamble:main.tex"], "a macro file the preamble inputs did not reopen the preamble"
assert b["tab:t"] == a["tab:t"] and b["fig:p"] == a["fig:p"], "a preamble change reopened every float at once"
b, a = case(("main.tex", "\\input{numbers}", "\\input{numbers}\n\\newcommand{\\etal}{et al.}"))
assert b["preamble:main.tex"] != a["preamble:main.tex"], "a new macro in the preamble did not reopen the preamble"
assert b["tab:t"] == a["tab:t"] and b["fig:p"] == a["fig:p"], "a new macro in the preamble reopened the floats"
b, a = case(("body.tex", "\\includegraphics{a}%\n\\includegraphics[width=2cm]\n{b}", "\\includegraphics{a}\\includegraphics[width=2cm] {b}"))
assert b["fig:p"] == a["fig:p"], "a line joined by % and the same text on one line differ"
b, a = case(("body.tex", "\\caption{Panels.}", "\\caption{Panels\nre-wrapped.}"))
c, e = case(("body.tex", "\\caption{Panels.}", "\\caption{Panels re-wrapped.}"))
assert a["fig:p"] == e["fig:p"], "re-wrapping a caption line changed the fingerprint"
EOF
}

test_T244() {
    # Floats written other ways are found: a space in \begin {figure}, an environment a \newenvironment defines around
    # figure*, longtable, \captionof, a label that lives in the input file. Not floats: the definition itself, a float
    # in \iffalse or a comment environment. An \input that names a macro fails instead of hiding what is behind it.
    python3 - "$REPO_ROOT/.claude/skills/audit/scripts/audit-float-reviews.py" <<'EOF'
import json, subprocess, sys, tempfile
from pathlib import Path
S = sys.argv[1]
MAIN = ("\\documentclass{article}\n\\newenvironment{widefig}{\\begin{figure*}}{\\end{figure*}}\n\\begin{document}\n"
        "\\begin {figure}\\caption{Spaced.}\\label{fig:spaced}\\end {figure}\n"
        "\\begin{widefig}\\caption{Wide.}\\label{fig:wide}\\end{widefig}\n"
        "\\begin{longtable}{l}\\caption{Long.}\\label{tab:long}\\\\ x \\\\ \\end{longtable}\n"
        "\\begin{minipage}{\\linewidth}\\captionof{figure}{Loose.}\\label{fig:loose}\\end{minipage}\n\n"
        "\\begin{table}\\input{t}\\end{table}\n"
        "\\iffalse\n\\begin{figure}\\caption{Dead.}\\label{fig:dead}\\end{figure}\n\\fi\n"
        "\\begin{comment}\n\\begin{figure}\\caption{Commented.}\\label{fig:commented}\\end{figure}\n\\end{comment}\n"
        "\\end{document}\n")
with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    (root / "main.tex").write_text(MAIN)
    (root / "t.tex").write_text("\\caption{In a file.}\\label{tab:infile}\\begin{tabular}{l}x\\end{tabular}\n")
    r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                       capture_output=True, text=True)
    got = sorted(f["id"] for f in json.loads(r.stdout)["floats"])
    assert got == ["fig:loose", "fig:spaced", "fig:wide", "tab:infile", "tab:long"], got
    d0 = json.loads(r.stdout)
    rows = "".join(f"{f['id']}\t{f['fingerprint']}\tA\t2026-01-01\tok\t\n" for f in d0["floats"] + d0["preambles"])
    (root / "r.tsv").write_text("label\tfingerprint\treviewer\tdate\tverdict\tnote\n" + rows)
    r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                       capture_output=True, text=True)
    assert r.returncode == 0, (r.returncode, json.loads(r.stdout)["findings"])
    (root / "main.tex").write_text(MAIN.replace("\\end{document}", "\\input{\\secdir/more}\n\\end{document}"))
    r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                       capture_output=True, text=True)
    kinds = [(f["kind"], bool(f.get("prompt"))) for f in json.loads(r.stdout)["findings"]]
    assert r.returncode == 1 and kinds == [("unfollowed", False)], (r.returncode, kinds)
EOF
}

test_T245() {
    # \import leads with its own directory: an image beside the imported file is the one hashed, not a namesake at
    # the root; and a name with no extension is looked up with the driver's extensions before the bare file.
    python3 - "$REPO_ROOT/.claude/skills/audit/scripts/audit-float-reviews.py" <<'EOF'
import json, subprocess, sys, tempfile
from pathlib import Path
S = sys.argv[1]
with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    (root / "figs").mkdir()
    (root / "main.tex").write_text("\\documentclass{article}\\begin{document}\n\\begin{figure}\\import{figs/}{body}"
                                   "\\caption{I.}\\label{fig:i}\\end{figure}\n\\end{document}\n")
    (root / "figs/body.tex").write_text("\\includegraphics{plot}\n")
    (root / "figs/plot.png").write_text("inner")
    (root / "plot.png").write_text("root")
    (root / "plot").write_text("bare")
    r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                       capture_output=True, text=True)
    f = json.loads(r.stdout)["floats"][0]
    assert f["pulled"] == ["figs/body.tex", "figs/plot.png"], f["pulled"]
    (root / "figs/body.tex").write_text("\\includegraphics{../plot}\n")
    r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                       capture_output=True, text=True)
    assert json.loads(r.stdout)["floats"][0]["pulled"][-1] == "plot.png", json.loads(r.stdout)["floats"][0]["pulled"]
EOF
}

test_T246() {
    # --render reads the .aux files an .aux \@input's, names the pages of two PDFs with the same name apart, says a
    # missing --aux instead of a traceback, and a --built-from run from a subdirectory of the repository compares
    # the same files.
    local tmp out status
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/ms/a" "$tmp/ms/b"
    float_fixture "$tmp/ms" || { rm -rf "$tmp"; return 1; }
    git -C "$tmp" init -q && git -C "$tmp" add -A . && git -C "$tmp" -c user.name=t -c user.email=t@example.invalid commit -qm v1
    out=$(python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp/ms" --main main.tex --reviews r.tsv \
          --render --pdf "$tmp/ms/a/main.pdf" --aux "$tmp/ms/a/main.aux" --out "$tmp/sheet" 2>&1)
    status=$?
    [ "$status" = "2" ] && echo "$out" | grep -q "not found" && ! echo "$out" | grep -q Traceback \
        || { echo "missing inputs: expected exit 2 and a reason, got $status: $out"; rm -rf "$tmp"; return 1; }
    command -v pdftoppm >/dev/null 2>&1 || { rm -rf "$tmp"; return 0; }
    for d in a b; do
        python3 - "$tmp/ms/$d/main.pdf" <<'EOF'
import sys
objs = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 72 72] >>"]
out, offs = b"%PDF-1.4\n", []
for i, o in enumerate(objs, 1):
    offs.append(len(out)); out += b"%d 0 obj\n" % i + o + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
EOF
    done
    printf '\\@input{chap.aux}\n' > "$tmp/ms/a/main.aux"
    printf '\\newlabel{fig:span}{{1}{1}{Two spans}{figure.1}{}}\n' > "$tmp/ms/a/chap.aux"
    printf '\\newlabel{tab:counts}{{1}{1}{Counts}{table.1}{}}\n' > "$tmp/ms/b/main.aux"
    out=$(python3 .claude/skills/audit/scripts/audit-float-reviews.py --base-dir "$tmp/ms" --main main.tex --reviews r.tsv \
          --render --pdf "$tmp/ms/a/main.pdf" --aux "$tmp/ms/a/main.aux" --pdf "$tmp/ms/b/main.pdf" --aux "$tmp/ms/b/main.aux" \
          --built-from HEAD --out "$tmp/sheet" 2>&1)
    status=$?
    local names; names=$(ls "$tmp/sheet" | tr '\n' ' ')
    rm -rf "$tmp"
    [ "$status" = "0" ] || { echo "render: expected exit 0, got $status: $out"; return 1; }
    echo "$names" | grep -q "1-main-p001.png" && echo "$names" | grep -q "2-main-p001.png" \
        || { echo "two PDFs named alike wrote one PNG: $names"; return 1; }
    echo "$out" | grep -q "not in any .aux" && { echo "a label in an \\@input .aux was not read: $out"; return 1; }
    echo "$out" | grep -q "different version" && { echo "--built-from from a subdirectory compared other files: $out"; return 1; }
    return 0
}

run_test "T239 float reviews: an unreviewed float is named, and a changed image reopens its figure while prose elsewhere does not" test_T239
run_test "T240 float reviews: the latest current row decides, a gone label is a prompt, a missing image fails" test_T240
run_test "T241 float reviews: no float, or an unreadable record, exits 2" test_T241
run_test "T242 float reviews: --render takes the physical page from the named destination and marks a float the PDF shows at an older version" test_T242
run_test "T243 float reviews: a paragraph break, a trailing %, a spaced image argument and plot data change the fingerprint; a comment, a re-wrap and a preamble edit do not" test_T243
run_test "T244 float reviews: floats written other ways are found, dead ones are not, and an \\input naming a macro fails" test_T244
run_test "T245 float reviews: \\import leads with its own directory and extensions are tried before the bare name" test_T245
run_test "T246 float reviews: --render reads \\@input .aux files, names alike PDFs apart, and says what is missing" test_T246

test_T247() {
    # Round two of the working-tree guard: a script in the repository as the first word, an absolute or ~ path into
    # it among the arguments, a relative .pth line, and an interpreter reached through /usr/bin/env all used to run
    # uncommitted code while the report said it was not used. And {out}/sub/../x is the file x in {out}.
    local tmp out status sp rel
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    printf '#!/usr/bin/env python3\n%s' "$(cat "$tmp/data/gen.py")" > "$tmp/data/gen.py" && chmod +x "$tmp/data/gen.py"
    git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qam exec
    sed -i.bak 's/"{:.2f}".format(v\["a"\])/"0.99"/' "$tmp/data/gen.py" && rm "$tmp/data/gen.py.bak"
    sed -i.bak 's/A \& 0.63/A \& 0.99/' "$tmp/ms/tables/t1.tex" && rm "$tmp/ms/tables/t1.tex.bak"
    for run in '["{repo}/gen.py", "{out}"]' '["python3", "'"$tmp"'/data/gen.py", "{out}"]' '["python3", "~/data/gen.py", "{out}"]'; do
        python3 - "$tmp" "$run" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"] = json.loads(sys.argv[2]); json.dump(m, open(p, "w"))
EOF
        out=$(HOME="$tmp" python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
        status=$?
        echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and [x['kind'] for x in f]==['generator-failed'] and 'working tree' in f[0]['detail'], f" \
            || { echo "$run ran the working tree (exit $status)"; rm -rf "$tmp"; return 1; }
    done
    git -C "$tmp/data" checkout -q gen.py
    sed -i.bak 's/A \& 0.99/A \& 0.63/' "$tmp/ms/tables/t1.tex" && rm "$tmp/ms/tables/t1.tex.bak"
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); g = m["generators"][0]
g["run"] = ["python3", "gen.py", "{out}"]; g["copies"] = {"tables/t1.tex": "{out}/sub/../t1.tex"}
json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['same']==['tables/t1.tex'], d['findings']" \
        || { echo "{out}/sub/../t1.tex was not read"; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
    tmp=$(mktemp -d) || return 1
    python3 -m venv --without-pip "$tmp/venv" || { rm -rf "$tmp"; return 1; }
    gencopy_lib_fixture "$tmp" "$tmp/venv/bin/python" || { rm -rf "$tmp"; return 1; }
    sp=$("$tmp/venv/bin/python" -c "import site; print(site.getsitepackages()[0])")
    # both sides resolved, so the line is relative all the way (a /var against /private/var pair climbs to the root
    # and carries an absolute tail, which the absolute-path rule would catch instead)
    rel=$(python3 -c "import os,sys; r=os.path.realpath; print(os.path.relpath(r(sys.argv[1]), r(sys.argv[2])))" "$tmp/data" "$sp")
    case "$rel" in /*|*/var/*|*/private/*) echo "fixture: the .pth line is not purely relative: $rel"; rm -rf "$tmp"; return 1;; esac
    printf '%s\n' "$rel" > "$sp/_rel.pth"
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and '_rel.pth' in f[0]['detail'], f" \
        || { echo "a relative .pth line was not caught"; rm -rf "$tmp"; return 1; }
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"] = ["/usr/bin/env", "python", "scripts/make.py", "{out}"]; json.dump(m, open(p, "w"))
EOF
    out=$(PATH="$tmp/venv/bin:$PATH" python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and '_rel.pth' in f[0]['detail'], f" \
        || { echo "an interpreter reached through /usr/bin/env was not probed"; return 1; }
}

run_test "T247 generated copies: a script, a path or ~ into the repository, a relative .pth line and /usr/bin/env python cannot run uncommitted code" test_T247

test_T248() {
    # Round three: what the round-two reader broke. A \let...\iffalse in the preamble must not swallow the document up
    # to a \fi in the body; a dead block ends at its own \fi, nested conditionals counted, and one with no \fi drops
    # nothing; a filecontents block holding \begin{document} does not move the preamble; a caption keeps \%.
    python3 - "$REPO_ROOT/.claude/skills/audit/scripts/audit-float-reviews.py" <<'EOF'
import json, subprocess, sys, tempfile
from pathlib import Path
S = sys.argv[1]
def run(files):
    with tempfile.TemporaryDirectory() as d:
        for k, v in files.items():
            (Path(d) / k).write_text(v)
        r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                           capture_output=True, text=True)
        return json.loads(r.stdout)
d = run({"main.tex": "\\documentclass{article}\n\\newif\\ifdraft\n\\let\\ifanon\\iffalse\n\\begin{document}\n"
                     "\\begin{figure}\\caption{A $\\%$ 50\\% share.}\\label{fig:a}\\end{figure}\n"
                     "\\ifanon Anonymous. \\fi\n"
                     "\\iffalse\n\\ifdefined\\foo x\\fi\n\\ifdraft y\\fi\n"
                     "\\begin{figure}\\caption{Dead.}\\label{fig:dead}\\end{figure}\n\\fi\n"
                     "\\begin{figure}\\caption{B.}\\label{fig:b}\\end{figure}\n\\end{document}\n"})
assert sorted(f["id"] for f in d["floats"]) == ["fig:a", "fig:b"], [f["id"] for f in d["floats"]]
assert [p["id"] for p in d["preambles"]] == ["preamble:main.tex"], d["preambles"]
assert "50\\% share" in d["floats"][0]["caption"], d["floats"][0]["caption"]
d = run({"main.tex": "\\documentclass{article}\\begin{document}\n\\iffalse\n"
                     "\\begin{figure}\\caption{Kept.}\\label{fig:kept}\\end{figure}\n"
                     "\\ifdefined\\foo x\\fi\n\\end{document}\n"})
assert [f["id"] for f in d["floats"]] == ["fig:kept"], "an \\iffalse with no \\fi dropped a float"
d = run({"main.tex": "\\documentclass{article}\n\\begin{filecontents*}{x.tex}\n\\begin{document}\n\\end{filecontents*}\n"
                     "\\newenvironment{widefig}{\\begin{figure*}}{\\end{figure*}}\n\\begin{document}\n"
                     "\\begin{widefig}\\caption{W.}\\label{fig:w}\\end{widefig}\n\\end{document}\n"})
assert [f["id"] for f in d["floats"]] == ["fig:w"], [f["id"] for f in d["floats"]]
EOF
}

test_T249() {
    # Round three, the float side: inline plot data is not a missing file; a table a \pgfplotstableread fills in the
    # body is followed from \addplot table {\macro}; a \captionof inside center takes the image above a blank line;
    # \graphicspath and \includesvg are followed; a macro-named or missing \input in the preamble fails.
    python3 - "$REPO_ROOT/.claude/skills/audit/scripts/audit-float-reviews.py" <<'EOF'
import json, subprocess, sys, tempfile
from pathlib import Path
S = sys.argv[1]
MAIN = ("\\documentclass{article}\n\\graphicspath{{figs/}}\n\\begin{document}\n\\pgfplotstableread{d.dat}\\tbl\n"
        "\\begin{figure}\\begin{axis}\\addplot table {x y\n0 0\n1 2\n};\\addplot table {\\tbl};\\end{axis}"
        "\\caption{Plot.}\\label{fig:plot}\\end{figure}\n"
        "\\begin{center}\n\\includegraphics{photo}\n\n\\captionof{figure}{Loose.}\\label{fig:loose}\n\\end{center}\n"
        "\\begin{figure}\\includesvg{diagram}\\caption{S.}\\label{fig:svg}\\end{figure}\n\\end{document}\n")
FILES = {"main.tex": MAIN, "d.dat": "x y\n1 2\n", "figs/photo.png": "P", "diagram.svg": "<svg/>"}
def run(files):
    with tempfile.TemporaryDirectory() as d:
        for k, v in files.items():
            (Path(d) / k).parent.mkdir(parents=True, exist_ok=True)
            (Path(d) / k).write_text(v)
        r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                           capture_output=True, text=True)
        return json.loads(r.stdout)
d = run(FILES)
by = {f["id"]: f for f in d["floats"]}
assert [x for x in d["findings"] if x["kind"] in ("missing-file", "unfollowed")] == [], d["findings"]
assert by["fig:plot"]["pulled"] == ["d.dat"], by["fig:plot"]["pulled"]
assert by["fig:loose"]["pulled"] == ["figs/photo.png"], by["fig:loose"]["pulled"]
assert by["fig:svg"]["pulled"] == ["diagram.svg"], by["fig:svg"]["pulled"]
e = run(dict(FILES, **{"d.dat": "x y\n1 3\n", "figs/photo.png": "P2"}))
eb = {f["id"]: f["fingerprint"] for f in e["floats"]}
assert eb["fig:plot"] != by["fig:plot"]["fingerprint"] and eb["fig:loose"] != by["fig:loose"]["fingerprint"], eb
for pre in ("\\input{\\setupdir/defs}", "\\input{nowhere}"):
    d = run(dict(FILES, **{"main.tex": MAIN.replace("\\begin{document}", pre + "\n\\begin{document}", 1)}))
    assert [(x["kind"], x["float"]) for x in d["findings"] if x["kind"] == "unfollowed"] == [("unfollowed", "preamble:main.tex")], d["findings"]
EOF
}

test_T250() {
    # Round three, the generator side: a script run through bash that calls the python on PATH, and env -u NAME
    # python3, still reach an editable install; while env NAME=value {repo}/.venv/bin/python, a TMPDIR inside the
    # repository and a relative .pth line to a directory that is not there are not refused.
    local tmp out sp
    tmp=$(mktemp -d) || return 1
    python3 -m venv --without-pip "$tmp/venv" || { rm -rf "$tmp"; return 1; }
    gencopy_lib_fixture "$tmp" "python" || { rm -rf "$tmp"; return 1; }
    printf 'python scripts/make.py "$1"\n' > "$tmp/data/run.sh"
    git -C "$tmp/data" add run.sh && git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qm run
    sp=$("$tmp/venv/bin/python" -c "import site; print(site.getsitepackages()[0])")
    printf '%s\n' "$tmp/data" > "$sp/_abs.pth"
    for run in '["bash", "run.sh", "{out}"]' '["/usr/bin/env", "-u", "LANG", "python3", "scripts/make.py", "{out}"]'; do
        python3 - "$tmp" "$run" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); g = m["generators"][0]; g["run"] = json.loads(sys.argv[2]); g["export"] = ["scripts", "mylib", "run.sh"]
json.dump(m, open(p, "w"))
EOF
        out=$(PATH="$tmp/venv/bin:$PATH" python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
        echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and f and '_abs.pth' in f[0]['detail'], f" \
            || { echo "$run reached the working tree"; rm -rf "$tmp"; return 1; }
    done
    python3 - "$tmp" <<'EOF'
import json, sys
root = sys.argv[1]
p = root + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"] = ["/usr/bin/env", "-u", "LANG", root + "/venv/bin/python", "scripts/make.py", "{out}"]
json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and f and '_abs.pth' in f[0]['detail'], f" \
        || { echo "env -u NAME /path/to/python (off PATH) reached the working tree"; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    python3 -m venv --without-pip "$tmp/data/.venv" || { rm -rf "$tmp"; return 1; }
    sp=$("$tmp/data/.venv/bin/python" -c "import site; print(site.getsitepackages()[0])")
    printf '../../../nowhere\n' > "$sp/_gone.pth"
    mkdir -p "$tmp/data/tmp"
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"] = ["/usr/bin/env", "PYTHONHASHSEED=0", "{repo}/.venv/bin/python", "gen.py", "{out}"]
json.dump(m, open(p, "w"))
EOF
    out=$(TMPDIR="$tmp/data/tmp" python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['same']==['tables/t1.tex'] and d['findings']==[], d['findings']" \
        || { echo "a legitimate run was refused"; return 1; }
}

run_test "T248 float reviews: a \\let\\iffalse, nested conditionals, an unclosed \\iffalse and a filecontents block do not change what the document is" test_T248
run_test "T249 float reviews: inline plot data, a table macro, \\captionof in center, \\graphicspath, \\includesvg and preamble inputs are followed or said" test_T249
run_test "T250 generated copies: bash and env -u still reach the PATH python's editable install; env NAME=value, a TMPDIR in the repository and a dead .pth line are not refused" test_T250
test_T251() {
    # Round four: text TeX does not read as prose keeps its line breaks and % (a listing, verbatim, inline plot rows,
    # a filecontents block); a \captionof beside its image's minipage takes the image; an \iffalse with an \else, or
    # a \newif inside, drops no live float; a macro's #1 and a TeX-distribution file are not missing; inline table
    # data read into a macro is not a missing file.
    python3 - "$REPO_ROOT/.claude/skills/audit/scripts/audit-float-reviews.py" <<'EOF'
import json, shutil, subprocess, sys, tempfile
from pathlib import Path
S = sys.argv[1]
def run(files):
    with tempfile.TemporaryDirectory() as d:
        for k, v in files.items():
            (Path(d) / k).parent.mkdir(parents=True, exist_ok=True)
            (Path(d) / k).write_text(v)
        r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                           capture_output=True, text=True)
        return json.loads(r.stdout)
def doc(body, pre=""):
    return "\\documentclass{article}\n" + pre + "\\begin{document}\n" + body + "\\end{document}\n"
def fp(d, i):
    return {f["id"]: f["fingerprint"] for f in d["floats"] + d["preambles"]}[i]
pairs = {"listing": ("\\begin{lstlisting}\nx = 1\ny = 2\n\\end{lstlisting}", "\\begin{lstlisting}\nx = 1 y = 2\n\\end{lstlisting}"),
         "verbatim": ("\\begin{verbatim}\nrate 5%\nof all\n\\end{verbatim}", "\\begin{verbatim}\nrate 5%of all\n\\end{verbatim}"),
         "plot rows": ("\\addplot table {x y\n0 0\n1 2\n};", "\\addplot table {x y 0 0\n1 2\n};")}
for name, (a, b) in pairs.items():
    fa = fp(run({"main.tex": doc("\\begin{figure}\n" + a + "\n\\caption{C.}\\label{fig:x}\\end{figure}\n")}), "fig:x")
    fb = fp(run({"main.tex": doc("\\begin{figure}\n" + b + "\n\\caption{C.}\\label{fig:x}\\end{figure}\n")}), "fig:x")
    assert fa != fb, f"{name}: a changed line break kept the review"
side = ("\\begin{center}\n\\begin{minipage}{.4\\linewidth}\\includegraphics{a.png}\\end{minipage}\n"
        "\\begin{minipage}{.4\\linewidth}\\captionof{figure}{Side.}\\label{fig:side}\\end{minipage}\n\\end{center}\n")
d1, d2 = run({"main.tex": doc(side), "a.png": "A"}), run({"main.tex": doc(side), "a.png": "A2"})
assert fp(d1, "fig:side") != fp(d2, "fig:side"), "a \\captionof beside its image's minipage left the image out"
live = "\\begin{figure}\\caption{Live.}\\label{fig:live}\\end{figure}\n"
for body in ("\\iffalse\nold text\n\\else\n" + live + "\\fi\n",
             "\\iffalse\n\\newif\\ifdraft\n\\fi\n" + live + "\\ifpdf x\\fi\n"):
    assert [f["id"] for f in run({"main.tex": doc(body)})["floats"]] == ["fig:live"], body
pre = ("\\newcommand{\\fig}[2]{\\includegraphics[width=#1]{#2}}\n\\newcommand{\\tab}[1]{\\input{tables/#1}}\n"
       + ("\\input{glyphtounicode}\n" if shutil.which("kpsewhich") else ""))
d = run({"main.tex": doc(live, pre)})
assert [x for x in d["findings"] if x["kind"] in ("unfollowed", "missing-file")] == [], d["findings"]
inline = "\\pgfplotstableread{x y 1 2 3 4}\\loadedtable\n\\begin{figure}\\addplot table {\\loadedtable};\\caption{I.}\\label{fig:i}\\end{figure}\n"
d = run({"main.tex": doc(inline)})
assert [x for x in d["findings"] if x["kind"] == "missing-file"] == [], d["findings"]
fc = "\\begin{filecontents*}[overwrite]{d.dat}\nx y\n1 2\n\\end{filecontents*}\n"
d1, d2 = run({"main.tex": doc(live, fc)}), run({"main.tex": doc(live, fc.replace("1 2", "1 3"))})
assert fp(d1, "preamble:main.tex") != fp(d2, "preamble:main.tex"), "data written by filecontents in the preamble did not count"
EOF
}

test_T252() {
    # Round four, the generator side: a script whose name only starts with python is not an interpreter; a command
    # that names its own python is not refused for what another python on PATH imports; env -S is read; a .pth line
    # naming a zip inside the repository is caught.
    local tmp out sp
    tmp=$(mktemp -d) || return 1
    gencopy_fixture "$tmp" || { rm -rf "$tmp"; return 1; }
    mkdir -p "$tmp/data/bin" && printf 'python3 gen.py "$1"\n' > "$tmp/data/bin/python_gen.sh"
    git -C "$tmp/data" add bin && git -C "$tmp/data" -c user.name=t -c user.email=t@example.invalid commit -qm sh
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"] = ["bash", "{repo}/bin/python_gen.sh", "{out}"]; json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and f and 'working tree' in f[0]['detail'], f" \
        || { echo "a script named python_* in bin/ ran from the working tree"; rm -rf "$tmp"; return 1; }
    python3 -m venv --without-pip "$tmp/data/.venv" && python3 -m venv --without-pip "$tmp/other" || { rm -rf "$tmp"; return 1; }
    sp=$("$tmp/other/bin/python" -c "import site; print(site.getsitepackages()[0])")
    printf '%s\n' "$tmp/data" > "$sp/_other.pth"
    python3 - "$tmp" <<'EOF'
import json, sys
p = sys.argv[1] + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"] = ["{repo}/.venv/bin/python", "gen.py", "{out}"]; json.dump(m, open(p, "w"))
EOF
    out=$(PATH="$tmp/other/bin:$PATH" python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d['same']==['tables/t1.tex'], d['findings']" \
        || { echo "a run with its own python was refused for another python on PATH"; rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
    tmp=$(mktemp -d) || return 1
    python3 -m venv --without-pip "$tmp/venv" || { rm -rf "$tmp"; return 1; }
    gencopy_lib_fixture "$tmp" "python" || { rm -rf "$tmp"; return 1; }
    sp=$("$tmp/venv/bin/python" -c "import site; print(site.getsitepackages()[0])")
    printf '%s\n' "$tmp/data" > "$sp/_abs.pth"
    python3 - "$tmp" <<'EOF'
import json, sys
root = sys.argv[1]
p = root + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"] = ["/usr/bin/env", "-S", root + "/venv/bin/python scripts/make.py", "{out}"]
json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and f and '_abs.pth' in f[0]['detail'], f" \
        || { echo "env -S hid the python it runs"; rm -rf "$tmp"; return 1; }
    rm "$sp/_abs.pth"
    (cd "$tmp/data" && python3 -c "import zipfile; zipfile.ZipFile('lib.zip','w').writestr('mylib/__init__.py','V = \"0.71\"\n')")
    python3 -c "import os,sys; r=os.path.realpath; print(os.path.relpath(r(sys.argv[1]), r(sys.argv[2])))" "$tmp/data/lib.zip" "$sp" > "$sp/_zip.pth"
    python3 - "$tmp" <<'EOF'
import json, sys
root = sys.argv[1]
p = root + "/ms/generated.json"
m = json.load(open(p)); m["generators"][0]["run"] = [root + "/venv/bin/python", "scripts/make.py", "{out}"]; json.dump(m, open(p, "w"))
EOF
    out=$(python3 .claude/skills/audit/scripts/audit-generated-copies.py --base-dir "$tmp/ms" --manifest generated.json --json)
    rm -rf "$tmp"
    echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); f=d['findings']; assert d['same']==[] and f and '_zip.pth' in f[0]['detail'], f" \
        || { echo "a .pth line naming a zip in the repository was not caught"; return 1; }
}

run_test "T251 float reviews: listings, verbatim, plot rows and filecontents keep their line breaks; \\captionof beside its image, \\else and \\newif in dead blocks, #1 and TeX-tree files are read right" test_T251
run_test "T252 generated copies: a python_* script is not an interpreter, a named python is judged alone, env -S is read, a zip on a .pth line is caught" test_T252
test_T253() {
    # A table set in the running text, with no float and no caption, is listed as its own item; a tabular inside a
    # float, beside a \captionof, or in a file a float pulls in is that float's and is not listed twice. A changed
    # cell reopens it; an edit to the paragraph before its center environment does not.
    python3 - "$REPO_ROOT/.claude/skills/audit/scripts/audit-float-reviews.py" <<'EOF'
import json, subprocess, sys, tempfile
from pathlib import Path
S = sys.argv[1]
BODY = ("Three plates checked:\n\\begin{center}\\small\n\\begin{tabular}{ll}\nc01 & A \\\\\n\\end{tabular}\n\\end{center}\n\n"
        "\\begin{table}\\input{inner}\\caption{T.}\\label{tab:t}\\end{table}\n"
        "\\begin{center}\\begin{tabular}{l}x\\end{tabular}\\captionof{table}{Loose.}\\label{tab:loose}\\end{center}\n")
def run(body, inner="\\begin{tabular}{l}y\\end{tabular}\n"):
    with tempfile.TemporaryDirectory() as d:
        (Path(d) / "main.tex").write_text("\\documentclass{article}\n\\begin{document}\n" + body + "\\end{document}\n")
        (Path(d) / "inner.tex").write_text(inner)
        r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"],
                           capture_output=True, text=True)
        return {f["id"]: f for f in json.loads(r.stdout)["floats"]}
a = run(BODY)
assert sorted(a) == ["main.tex#tabular1", "tab:loose", "tab:t"], sorted(a)
assert a["main.tex#tabular1"]["env"] == "inline tabular"
b = run(BODY.replace("c01 & A", "c01 & B"))
assert b["main.tex#tabular1"]["fingerprint"] != a["main.tex#tabular1"]["fingerprint"], "a changed cell kept the review"
c = run(BODY.replace("Three plates checked:", "Three plates were checked:"))
assert c["main.tex#tabular1"]["fingerprint"] == a["main.tex#tabular1"]["fingerprint"], "the paragraph before reopened it"
bare = "The counts follow.\n\\begin{tabular}{l}z\\end{tabular}\n"
d, e = run(bare), run(bare.replace("The counts follow.", "The counts are these."))
assert list(d) == ["main.tex#tabular1"] and d["main.tex#tabular1"]["fingerprint"] == e["main.tex#tabular1"]["fingerprint"], \
    "a bare tabular took the paragraph before it"
EOF
}

test_T274() {
    # What a figure draws, set out for the reviewer: every arrow by the elements at its ends, an end that reaches no
    # element marked, and braces, connecting lines and fitted groups listed. A rule, a frame and a plain \path are not.
    # The review sheet carries it under its own check, and the unreviewed finding counts the marked ones.
    python3 - "$REPO_ROOT/.claude/skills/audit/scripts/audit-float-reviews.py" <<'EOF'
import json, shutil, subprocess, sys, tempfile
from pathlib import Path
S = sys.argv[1]
PRE = ("\\documentclass{article}\n\\usepackage{tikz}\n\\usetikzlibrary{calc,fit,decorations.pathreplacing}\n"
       "\\tikzset{pour/.style={-{Latex[length=3pt]}, thick}}\n\\begin{document}\n")
FIG = r"""\begin{figure}
\begin{tikzpicture}[flow/.style={-{Stealth[length=4pt]}, gray}, curly/.style={decorate, decoration={brace, amplitude=3pt}}]
\node[draw] (k) at (0,0) {\textbf{Kettle} boils the water first};
\node[draw] (c) at (4,0) {\textbf{Cup} holds the finished tea};
\node[draw] (s) at (4,-2) {\textbf{Saucer} catches the drips};
\coordinate (gap) at ($(k.east)!0.5!(c.west)$);
\path (current bounding box.south) coordinate (low);
\draw[flow] (k.east) -- (c.west);
\draw[->] (1.5,1) -- (2.5,1);
\draw[pour] (low) -- (s.south);
\draw[flow] (5,0 |- s.north) -- (c.south);
\draw[flow] (s.north -| k.south) -- (k.south);
\draw[flow] (gap) -- ++(0,1);
\draw (k.south) -- (s.west);
\draw (-1,-3) -- (6,-3);
\draw (k.north west) rectangle (c.south east);
\path (k) -- (c);
\draw[curly] (-1,1) -- (5,1) coordinate[pos=0.5] (tip);
\draw[flow] (tip) -- (c.north);
\node[fit=(k)(c), inner sep=2pt] (pair) {};
\end{tikzpicture}
\caption{Tea, made in two steps.}\label{fig:tea}
\end{figure}
\begin{figure}
\begin{tikzpicture}[->]
\node (a) at (0,0) {\textbf{Leaf} steeps in the water};
\node (b) at (3,0) {\textbf{Pot} keeps the tea warm};
\draw (a) -- (b);
\draw[-] (a.south) -- (b.south);
\end{tikzpicture}
\caption{A pot.}\label{fig:pot}
\end{figure}
\end{document}
"""
def run(*extra, files=None):
    d = tempfile.mkdtemp()
    for k, v in (files or {"main.tex": PRE + FIG}).items():
        (Path(d) / k).write_text(v)
    r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--json"]
                       + list(extra), capture_output=True, text=True)
    return d, r
d, r = run()
out = json.loads(r.stdout)
fl = {f["id"]: f for f in out["floats"]}
draws = fl["fig:tea"].get("drawn")
assert draws is not None, "the payload does not say what the figure draws"
got = [(x["kind"], x["text"], tuple(x["flags"])) for x in draws]
text = "\n".join(f"{k}: {t} {list(f)}" for k, t, f in got)
def one(pred, why):
    hits = [g for g in got if pred(g)]
    assert len(hits) == 1, f"{why}: {hits}\n{text}"
    return hits[0]
one(lambda g: g[0] == "arrow" and g[1].startswith("Kettle") and "→ Cup" in g[1] and not g[2], "named ends, no mark")
one(lambda g: g[1] == "(1.5,1) → (2.5,1)" and g[2] == ("start: only numbers", "end: only numbers"), "bare ends")
one(lambda g: g[1].endswith("(s)") and g[2] == ("start: the bounding box",), "a start at the bounding box")
one(lambda g: g[1].startswith("Saucer") and "→ Cup" in g[1] and g[2] == ("start: partly a number",),
    "a start placed partly by a number")
one(lambda g: g[1].startswith("Saucer") and "→ Kettle" in g[1] and " / " not in g[1] and not g[2],
    "a perpendicular start named by its own element")
one(lambda g: g[2] == ("end: a step from the last point",), "an end one step from the last point")
one(lambda g: g[0] == "line" and g[1].startswith("Kettle") and "— Saucer" in g[1], "a line joining two elements")
one(lambda g: g[0] == "brace" and g[2] == ("placed by numbers: check which boxes it spans",), "a brace placed by numbers")
one(lambda g: g[1].startswith("brace 1 →") and "Cup" in g[1] and not g[2], "an arrow from the brace tip")
one(lambda g: g[0] == "group" and "(pair) around:" in g[1] and "(k)" in g[1] and "(c)" in g[1], "a fitted group")
assert len(got) == 10, f"a rule, a frame or a plain path was listed, or something was missed:\n{text}"
pot = [(x["kind"], x["text"]) for x in fl["fig:pot"]["drawn"]]
assert ("arrow", "Leaf steeps in the water (a) → Pot keeps the tea warm (b)") in pot, pot
assert sum(1 for k, _ in pot if k == "arrow") == 1 and ("line", "Leaf steeps in the water (a) — Pot keeps the tea warm (b)") in pot, \
    f"a picture-wide -> was not applied, or an explicit - did not turn it off: {pot}"
det = [x["detail"] for x in out["findings"] if x["float"] == "fig:tea"]
assert any("5 of the 10 lines it draws reach no element" in x for x in det), det
assert not any("reach no element" in x["detail"] for x in out["findings"] if x["float"] == "fig:pot"), out["findings"]
shutil.rmtree(d)
# the sheet: the check to make and the list itself (needs pdftoppm, as T242)
if shutil.which("pdftoppm"):
    d, _ = run()
    objs = [b"<< /Type /Catalog /Pages 2 0 R /Dests << /figure.1 [3 0 R /XYZ 0 0 null] >> >>",
            b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>", b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 72 72] >>"]
    pdf, offs = b"%PDF-1.4\n", []
    for i, o in enumerate(objs, 1):
        offs.append(len(pdf)); pdf += b"%d 0 obj\n" % i + o + b"\nendobj\n"
    x = len(pdf)
    pdf += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offs)
    pdf += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
    (Path(d) / "doc.pdf").write_bytes(pdf)
    (Path(d) / "doc.aux").write_text("\\newlabel{fig:tea}{{1}{1}{Tea}{figure.1}{}}\n")
    r = subprocess.run([sys.executable, S, "--base-dir", d, "--main", "main.tex", "--reviews", "r.tsv", "--render",
                        "--pdf", f"{d}/doc.pdf", "--aux", f"{d}/doc.aux", "--out", f"{d}/sheet"], capture_output=True, text=True)
    sheet = (Path(d) / "sheet" / "REVIEW.md").read_text()
    assert "5. Every arrow, brace, line and group it draws, against the method" in sheet, sheet[:1500]
    assert "- what it draws (check each against the method; ⚠ an end that reaches no element):" in sheet, sheet
    assert "  - ⚠ arrow: (1.5,1) → (2.5,1) [start: only numbers; end: only numbers]" in sheet, sheet
    shutil.rmtree(d)
EOF
}

test_T280() {
    # A proposal is judged against the whole paper, not the passage it changes. On one manuscript the abstract's
    # opening was revised over several rounds, a clause at a time, each round answering one comment and passing every
    # sentence check; no round asked what the paper was now positioned as. audit-whole-paper.py checks that each
    # proposal carries its 全文一致性 · Whole-paper consistency section, filled in and quoting the manuscript as it
    # stands. A complete proposal passes; each planted gap is reported as its own finding and nothing else; Chinese
    # labels and a Chinese manuscript read the same; every research question listed needs its own row; the supplement,
    # each result's file and the data read are named and found; a proposal read
    # at another commit is read again; and nothing to examine exits 2.
    python3 - ".claude/skills/audit/scripts/audit-whole-paper.py" <<'PYEOF'
import json, pathlib, subprocess, sys, tempfile, shutil
S = sys.argv[1]
d = pathlib.Path(tempfile.mkdtemp())
(d / "ms").mkdir()
(d / "ms" / "main.tex").write_text(r"""\title{Wells That Run Dry: A County Survey}
\begin{abstract}
We survey dry wells across one county and find that shallow wells failed on 12\% of nights.
\end{abstract}
\section{Introduction}
Farmers in the county rely on shallow wells, and a dry night costs a harvest.
\section{Related work}
Earlier surveys counted wells but did not record which nights they failed \cite{smith2020}.
\section{Method}
We ask whether well depth predicts failure. We logged every pump nightly for two seasons.
\section{Results}
Shallow wells failed on 12\% of nights. Deep wells failed on 2\% of nights.
\section{Conclusion}
Depth predicts failure in this county. We did not test other counties.
""")
(d / "refs.bib").write_text("@article{smith2020,\n title={Wells},\n}\n")
(d / "results").mkdir()
(d / "data").mkdir()
for f in ("results/shallow.json", "results/deep.json", "data/wells.csv"):
    (d / f).write_text("x\n")
(d / "card.md").write_text("""# Intent card
## 实验角色 · Experiment roles
| # | Experiment or section | Role | Serves | Where it goes | 现状 |
|---|---|---|---|---|---|
| 1 | Shallow wells | core | M1 | main text | 未核 |
| 2 | Deep wells | credibility | M1 | main text | 未核 |
""")
good = r"""# Proposal

## 全文一致性 · Whole-paper consistency

读的版本 · Read at: main.tex at commit abc1234
改动位置 · Changes at: abstract (claim sentence)
定位改动 · Positioning change: 是 / yes
读过的数据 · Data read: data/wells.csv, results/shallow.json

### 对过的地方 · Checked against

| 位置 · Place | 现在的原文 · Current text | 这处改动后 · After this change | 出处 · Source |
|---|---|---|---|
| title | "Wells That Run Dry: A County Survey" | consistent |
| abstract | "shallow wells failed on 12\% of nights" | consistent |
| intro-first | "Farmers in the county rely on shallow wells" | consistent |
| related-work | "Earlier surveys counted wells but did not record which nights" | consistent |
| method-question | "We ask whether well depth predicts failure." | consistent |
| method-design | "We logged every pump nightly for two seasons." | consistent |
| result:Shallow wells | "Shallow wells failed on 12% of nights." | consistent | results/shallow.json |
| result:Deep wells | "Deep wells failed on 2\% of nights." | must-change | results/deep.json#rate |
| conclusion-first | "Depth predicts failure in this county." | author-decides |
| conclusion-last | "We did not test other counties." | consistent |
| supplement | absent: the survey has no supplement | consistent |

### 对全文定位的影响 · Effect on positioning

Before: a survey of failure counts. After: a claim that depth predicts failure, which the deep-well result must carry.

### 要跟着改的 · Must change with it

- result:Deep wells: report it beside the shallow rate in the abstract.

### 最接近的先例 · Closest precedent

先例 · Precedent: \cite{smith2020}
差别 · Difference: they counted wells; we record which nights each failed.
"""
deep_row = '| result:Deep wells | "Deep wells failed on 2\\% of nights." | must-change | results/deep.json#rate |\n'
follow = "- result:Deep wells: report it beside the shallow rate in the abstract."
assert deep_row in good and follow in good

def run(text, *extra, full=True):
    f = d / "p.md"
    f.write_text(text)
    args = ["--manuscript", str(d / "ms"), "--intent-card", str(d / "card.md"), "--bib", str(d / "refs.bib"),
            "--root", str(d)] if full else []
    r = subprocess.run([sys.executable, S, "--proposal", str(f), "--json", *args, *extra], capture_output=True, text=True)
    kinds = [x["kind"] for x in json.loads(r.stdout)["proposals"][0]["findings"]] if r.stdout else None
    return r.returncode, kinds, r

code, kinds, r = run(good)
assert (code, kinds) == (0, []), (code, kinds, r.stdout[-800:], r.stderr)
plants = {
    "section-missing": good.replace("## 全文一致性 · Whole-paper consistency", "## Notes"),
    "location-missing": good.replace('| conclusion-last | "We did not test other counties." | consistent |\n', ""),
    "fragment-not-in-manuscript": good.replace("on 2\\% of nights.\"", "on 5\\% of nights.\""),
    "precedent-missing": good.split("### 最接近的先例")[0],
    "follow-up-unlisted": good.replace(follow, "- 无 · none"),
    "positioning-unexplained": good.replace("Positioning change: 是 / yes", "Positioning change: 否 / no"),
    "experiment-missing": good.replace(deep_row, "").replace(follow, "- 无 · none"),
    "precedent-not-in-bib": good.replace("\\cite{smith2020}\n差别", "\\cite{jones2019}\n差别"),
    "verdict-missing": good.replace('other counties." | consistent |', 'other counties." |  |'),
    "fragment-too-short": good.replace('"Farmers in the county rely on shallow wells"', '"…"'),
    "positioning-undeclared": good.replace("Positioning change: 是 / yes", "Positioning change: 是 / yes 或 否 / no"),
    "positioning-effect-missing": good.replace("Before: a survey of failure counts. After: a claim that depth predicts "
                                               "failure, which the deep-well result must carry.", "<what it is now>"),
    "read-at-missing": good.replace("读的版本 · Read at: main.tex at commit abc1234\n", ""),
    "difference-missing": good.replace("差别 · Difference: they counted wells; we record which nights each failed.",
                                       "差别 · Difference:"),
    "changes-at-missing": good.replace("Changes at: abstract (claim sentence)", "Changes at: <places>"),
    # the whole paper is its supplement, its results and its data too
    "result-source-missing": good.replace(" | results/shallow.json |", " |  |"),
    "result-source-not-found": good.replace("results/deep.json#rate", "results/none.json#rate"),
    "data-read-missing": good.replace("读过的数据 · Data read: data/wells.csv, results/shallow.json\n", ""),
    "data-not-found": good.replace("Data read: data/wells.csv", "Data read: data/none.csv"),
    }
for want, text in plants.items():
    assert text != good, want
    code, kinds, r = run(text)
    assert code == 1 and kinds == [want], (want, code, kinds, r.stderr)
code, kinds, _ = run(good.replace("| supplement | absent: the survey has no supplement | consistent |\n", ""))
assert code == 1 and kinds == ["location-missing"], kinds
code, kinds, _ = run(good.replace("Data read: data/wells.csv, results/shallow.json", "Data read: 无：a survey with no data"))
assert (code, kinds) == (0, []), kinds
# one listed result does not cover another: "result" alone names no row
code, kinds, _ = run(good.replace('12% of nights." | consistent |', '12% of nights." | must-change |'))
assert code == 1 and kinds == ["follow-up-unlisted"], kinds
# without the manuscript, the card and the bibliography it says what it did not check
code, kinds, r = run(good, full=False)
assert code == 0, (code, kinds)
nc = json.loads(r.stdout)["not_checked"]
assert len(nc) == 7 and any("manuscript" in x for x in nc) and any("research questions" in x for x in nc) \
    and any("finding ledger" in x for x in nc), nc

# research questions and the version read: three questions listed, the proposal answers to two of them (the
# manuscript this comes from lost its third question over a few one-sentence rounds); one row "RQ" cannot stand for
# all three; a question written absent is a finding; a proposal read at another commit is read again
(d / "rq.txt").write_text("RQ1: does depth predict failure\nRQ2: do failures cluster\nRQ3: does it reach other counties\n")
mq = '| method-question | "We ask whether well depth predicts failure." | consistent |\n'
assert mq in good
two = (mq.replace("method-question", "question:RQ1")
       + '| question:RQ2 | "We logged every pump nightly for two seasons." | consistent |\n')
code, kinds, _ = run(good.replace(mq, two), "--questions", str(d / "rq.txt"))
assert code == 1 and kinds == ["question-missing"], kinds
code, kinds, _ = run(good.replace(mq, two + '| question:RQ3 | "We did not test other counties." | consistent |\n'),
                     "--questions", str(d / "rq.txt"))
assert (code, kinds) == (0, []), kinds
code, kinds, _ = run(good.replace(mq, mq.replace("method-question", "question:RQ")), "--questions", str(d / "rq.txt"))
assert kinds == ["question-missing"] * 3, kinds
code, kinds, _ = run(good.replace(mq, two + '| question:RQ3 | absent: dropped from the introduction | consistent |\n'),
                     "--questions", str(d / "rq.txt"))
assert kinds == ["question-absent"], kinds
code, kinds, _ = run(good, "--current", "abc1234deadbeef")
assert (code, kinds) == (0, []), kinds
code, kinds, _ = run(good, "--current", "0123456deadbeef")
assert code == 1 and kinds == ["read-at-stale"], kinds

# Chinese labels, verdicts and manuscript: a quotation across a line break, a comment that is not text
(d / "zh").mkdir()
(d / "zh" / "main.tex").write_text("\\title{干井调查}\n\\begin{abstract}\n我们调查了一个县的干井，发现浅井在百分之十二的夜里\n"
                                   "失灵。% 注释：不算正文\n\\end{abstract}\n\\section{引言}\n县里的农户靠浅井灌溉，一夜干井就误一季收成。\n"
                                   "\\section{结论}\n井深能预测失灵。我们没有测别的县。\n")
zh = """## 全文一致性
读的版本：main.tex，2026-11-14
改动位置：第三节第二段
定位改动：否
读过的数据：无：本例只有正文
### 对过的地方
| 位置 | 现在的原文 | 这处改动后 | 出处 |
|---|---|---|---|
| 题目 | 「干井调查」 | 一致 |
| 摘要 | 「发现浅井在百分之十二的夜里失灵」 | 一致 |
| 引言第一段 | 「县里的农户靠浅井灌溉，一夜干井就误一季收成」 | 一致 |
| 相关工作 | 无此节：短文没有单列相关工作 | 一致 |
| 研究问题 | 无此节：问题写在引言里 | 一致 |
| 研究设计 | 无此节：本例略 | 一致 |
| 实验：浅井 | 「浅井在百分之十二的夜里失灵」 | 跟着改 | results/zh.json |
| 结论第一句 | 「井深能预测失灵。」 | 待作者定 |
| 结论最后一句 | 「我们没有测别的县。」 | 一致 |
| 补充材料 | 无此节：短文没有补充材料 | 一致 |
### 对全文定位的影响
不变：改的是第三节的一句说明，题目、摘要和结论说的仍是同一件事。
### 要跟着改的
- 实验：浅井：结果节补上夜数的分母。
"""
def zrun(text):
    f = d / "zh" / "p.md"
    f.write_text(text)
    r = subprocess.run([sys.executable, S, "--proposal", str(f), "--manuscript", str(d / "zh" / "main.tex"), "--json"],
                       capture_output=True, text=True)
    return r.returncode, [x["kind"] for x in json.loads(r.stdout)["proposals"][0]["findings"]]
assert zrun(zh) == (0, []), zrun(zh)
assert zrun(zh.replace("改动位置：第三节第二段", "改动位置：摘要第一句")) == (1, ["positioning-unexplained"])
assert zrun(zh.replace("「我们没有测别的县。」", "「我们测了别的县。」")) == (1, ["fragment-not-in-manuscript"])

# nothing to examine
(d / "empty").mkdir()
for argv in (["--proposal", str(d / "empty")], ["--proposal", str(d / "none.md")],
             ["--proposal", str(d / "p.md"), "--manuscript", str(d / "nowhere")],
             ["--proposal", str(d / "p.md"), "--intent-card", str(d / "refs.bib")]):
    r = subprocess.run([sys.executable, S, *argv], capture_output=True, text=True)
    assert r.returncode == 2, (argv, r.returncode, r.stdout, r.stderr)
shutil.rmtree(d)
PYEOF
}

run_test "T253 float reviews: a tabular in the running text is its own item, and one inside a float or its input is not listed twice" test_T253
run_test "T254 claim ledger: a supplement outside --base-dir is read with --also-file, two ledgers together" test_T254
run_test "T255 number ledger: two ledgers read together, each counting its copies in its own files" test_T255
run_test "T256 changed-sentence audit: a link to the previous sentence is reported, not flagged" test_T256
run_test "T257 fingerprint: share of sentences that open with a linking adverbial" test_T257
run_test "T258 prose audits name the metrics at the edge of the baseline (outside its 5th-95th percentile band)" test_T258
run_test "T259 claim ledger: a numeric claim whose snippets hold none of its numbers is a finding until an author reads it" test_T259
run_test "T260 claim ledger: an ordinary claim not read is counted, a negative or scoped one is a finding" test_T260
run_test "T261 claim ledger: 'cited here' with no \\cite is listed, and is a finding in gate mode when new" test_T261
run_test "T262 claim ledger: a work the bibliography names, mentioned with no \\cite, is listed" test_T262
run_test "T263 claim ledger: a cited negative claim with no row is a finding, not a credit" test_T263
run_test "T264 claim ledger: --pairs puts every snippet of a claim under it, with its version" test_T264
run_test "T265 claim ledger: a row read as wrong lists the other sentences citing that key" test_T265
run_test "T266 changed-sentence audit: an edit that unbinds a claim-ledger row names the row" test_T266
run_test "T267 claim ledger: a determiner, digits in a name, a sequence first and a compound -only are not high-risk" test_T267
run_test "T268 paragraph openers: figure-first paragraphs are listed; a year, a metric name, a pointer and a model version are not" test_T268
run_test "T269 number ledger: a number that ends a sentence is seen, and the full stop does not let a shorter number match inside a longer one" test_T269
run_test "T270 prose fingerprint: speculate, speculation and speculative in every inflection count as hedges" test_T270
run_test "T271 claim positioning: word forms of one method share one source (preregistered, preregistration)" test_T271
run_test "T272 a number set as 4{,}120 reads as 4,120, and \\, is a space, not a comma" test_T272
run_test "T273 the comma inside 4,120 groups digits and is not counted as a comma" test_T273
run_test "T274 float reviews: what a figure draws is set out by the elements at each end, and an end that reaches none is marked" test_T274
run_test "T275 changed-sentence audit: a bare % in a pairs cell is a percent sign, not a comment that cuts the rest" test_T275
run_test "T276 finding ledger: a closed ledger passes, and a planted row with no fix turns it red" test_T276
run_test "T277 finding ledger: a recheck by the same reviewer, or of a version before the fix, closes nothing" test_T277
run_test "T278 finding ledger: a fix not in the repository, a rejection with no reason, an unchecked finding and a failed recheck stay open" test_T278
run_test "T279 finding ledger: clean-room and cross-review rows are counted apart, and an empty ledger exits 2" test_T279
run_test "T280 whole-paper consistency: a proposal quotes every place it was judged against, and each planted gap is reported" test_T280
run_test "T281 finding ledger: a fix records where the fixed text is, and a finding closed by a limitation is counted apart" test_T281
run_test "T282 finding ledger: before submission an open row passes only with the author's approval on record" test_T282
run_test "T283 whole-paper gate: a proposal that moves the paper against an open finding is refused, and each open finding where it lands is judged" test_T283
run_test "T284 changed-sentence audit, Chinese: a revision that adds a 由于 clause and two commas is a revision, flagged for both" test_T284
run_test "T285 changed-sentence audit, Chinese: a rewrite that only swaps a term is a revision with nothing flagged" test_T285
run_test "T286 changed-sentence audit, Chinese: an added sentence with ：and ；is flagged, and the limits line says what is measured" test_T286
run_test "T287 changed-sentence audit, Chinese: a sentence split in two within a three-sentence paragraph is one split" test_T287
run_test "T288 changed-sentence audit, Chinese: sentences end at 。！？ past quotes and brackets, citation markers removed" test_T288
run_test "T289 structure audit, Chinese: measured per 100 characters against a Chinese baseline, refused against an English one" test_T289
run_test "T290 changed-sentence audit, Chinese: an English venue corpus is refused, not compared in another unit" test_T290
run_test "T291 fingerprint: links of sequence and linking phrases count, each under its type" test_T291
run_test "T292 fingerprint: the most sentences without a link, against stretches of the same length; --min-words; too few long enough" test_T292
run_test "T293 changed-sentence audit: --forbid makes a gained semicolon (or colon) forbidden, apart from the flags a reason can keep" test_T293
run_test "T294 changed-sentence audit: a link added at the opening is reported apart from one inside the sentence" test_T294
run_test "T295 blind-pair: the order is committed before the read, a pick comes before the reveal, a forged secret is refused" test_T295
run_test "T296 changed-sentence audit: after/before/until as prepositions, at once, a named question and such as are not clauses" test_T296
run_test "T297 changed-sentence audit: an added link is reported with the venue documents that use that form" test_T297
run_test "T298 fingerprint: a reference heading before 30% of the text does not cut it" test_T298
run_test "T299 terminology: a British spelling and a stock phrase the venue does not use; reference lists not counted" test_T299
run_test "T300 terminology: one concept written two ways in the draft (spelling, compound, --families); exits 0 and 2" test_T300
run_test "T301 terminology: a spelling under a prefix, and a linking form the venue does not use as a hint" test_T301
run_test "T302 changed-sentence audit: wh-words counted apart, a sentence above the ceiling flagged wh" test_T302
run_test "T303 structure audit: wh-words per 100 words and the share of sentences with two or more" test_T303
run_test "T304 changed-sentence audit: 25 added sentences are new prose, judged as a block against windows of the venue" test_T304
run_test "T305 changed-sentence audit: a split that cuts out a piece below the venue's 10th percentile is flagged short" test_T305
run_test "T306 changed-sentence audit: --skip-command drops a placeholder macro and its arguments from LaTeX prose" test_T306
run_test "T307 fingerprint and structure audits: --skip-command reads a draft as if its placeholders and headings were not there" test_T307
run_test "T308 terminology audit: a spelling inside a skipped placeholder is not the draft's" test_T308
run_test "T309 no Python file in the repository warns when it is compiled" test_T309
run_test "T310 changed-sentence audit: a list of numbers or names is one item, in the draft and in the venue" test_T310
run_test "T311 changed-sentence audit: a block dense in every sentence is outside, and dense sentences in a block stay flagged" test_T311
run_test "T312 changed-sentence audit: new sentences as a set, link openers and wh-words beside the venue's documents" test_T312
run_test "T313 changed-sentence audit: ten planted machine-prose sentences are flagged in a block as they are alone" test_T313

header ""
if [[ "$RUN_RETIRED" == "1" ]]; then
    printf "  %s on live surfaces, %s on bundles retired under archive/skills/\n" \
        "$LIVE_PASSES" "$RETIRED_PASSES"
else
    printf "  %s on live surfaces; %s registered for bundles retired under archive/skills/ not run (AWT_TEST_RETIRED=1 or make test-all runs them)\n" \
        "$LIVE_PASSES" "$RETIRED_SKIPPED"
fi
if [[ ${#FAIL_LIST[@]} -eq 0 ]]; then
    pass "all $PASSES tests that ran passed."
    exit 0
else
    printf "\n\033[31m%d test(s) failed:\033[0m\n" "${#FAIL_LIST[@]}"
    for t in "${FAIL_LIST[@]}"; do printf "  - %s\n" "$t"; done
    exit 1
fi
