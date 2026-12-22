"""`loop doctor`: whether the copies of this toolkit that actually run have everything main has (spec 2026-11-29, P2).

What runs is not the checkout you are reading. The Claude Code hooks run the checkout that ~/.claude/settings.json names,
a manuscript's git pre-commit shim runs the checkout written into it, and the skills run the copies installed under
~/.claude/skills. On 2026-11-29 the hooks' checkout sat on a side branch 16 patches behind main, merged and announced
fixes among them, and the installed skills came from a commit seven weeks old; nothing said so, so "fixed on main" was
read as "fixed".

Behind is counted in patches (`git cherry`), so a fix cherry-picked onto the running branch is not counted twice.
Main is what the remote says now (`git ls-remote`), not the local tracking ref, which on this machine has given false
readings both ways. A main the copy has not fetched cannot be compared and is reported, not passed. With no network the
local tracking ref is used and the line says so.

Not in doctor.run: the notch producer runs that every round and reads any problem there as "the tool is broken".
"""
import json
import os
import re
import subprocess
from pathlib import Path

HOOK_TAIL = "experimental/writing-loop/hooks/"
_HOOK_PATH = re.compile(r"""([^\s'"=;]+)/experimental/writing-loop/hooks/(?:loop_hook|precommit)\.py""")
PRECOMMIT_MARKER = "# awt-whole-paper-precommit"
REMOTE, BRANCH = "origin", "main"
TIMEOUT = 20


def _git(cwd, *args, timeout=TIMEOUT):
    try:
        r = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout.strip() if r.returncode == 0 else None


def settings_path():
    return Path(os.path.expanduser("~/.claude/settings.json"))


def skills_dest():
    """Where the skills were installed: the installer's receipt names it; ~/.claude/skills when there is none."""
    receipt = Path(os.path.expanduser("~/.claude/.skills-awt/current.json"))
    try:
        d = json.loads(receipt.read_text(encoding="utf-8")).get("destination")
        if d:
            return Path(os.path.expanduser(d))
    except (OSError, ValueError, AttributeError):
        pass
    return Path(os.path.expanduser("~/.claude/skills"))


def _commands(node):
    if isinstance(node, dict):
        for k, v in node.items():
            if k == "command" and isinstance(v, str):
                yield v
            else:
                yield from _commands(v)
    elif isinstance(node, list):
        for v in node:
            yield from _commands(v)


def hook_roots(settings):
    """The checkouts whose writing-loop hooks the settings file runs, in the order first named."""
    try:
        data = json.loads(Path(settings).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    roots = []
    for cmd in _commands(data):
        for m in _HOOK_PATH.finditer(cmd):
            r = Path(os.path.expanduser(m.group(1)))
            if r not in roots:
                roots.append(r)
    return roots


def precommit_root(repo):
    """The checkout a manuscript repository's whole-paper pre-commit shim runs, or None when it has none."""
    hook = _git(repo, "rev-parse", "--git-path", "hooks/pre-commit")
    if not hook:
        return None
    p = Path(hook) if Path(hook).is_absolute() else Path(repo) / hook
    try:
        text = p.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    if PRECOMMIT_MARKER not in text:
        return None
    m = _HOOK_PATH.search(text)
    return Path(m.group(1)) if m else None


_REMOTE_CACHE = {}


def main_at(root, remote=REMOTE, branch=BRANCH):
    """(sha, how) for the remote's main as seen from `root`; sha None when neither the remote nor a local ref has it."""
    url = _git(root, "remote", "get-url", remote) or remote
    if url not in _REMOTE_CACHE:
        out = _git(root, "ls-remote", remote, f"refs/heads/{branch}")
        _REMOTE_CACHE[url] = out.split()[0] if out else None
    sha = _REMOTE_CACHE[url]
    if sha:
        return sha, f"{remote}/{branch} 远端现在是 {sha[:7]}（ls-remote）"
    local = _git(root, "rev-parse", "--verify", "--quiet", f"refs/remotes/{remote}/{branch}")
    if local:
        return local, f"联不上 {remote}，按本地的 {remote}/{branch} {local[:7]} 比（它可能过期）"
    return None, f"联不上 {remote}，本地也没有 {remote}/{branch}"


def missing(root, head, main):
    """[(sha, subject)] for the patches main has and the copy at head does not, counted by content (git cherry)."""
    out = _git(root, "cherry", "-v", head, main)
    if out is None:
        return None
    rows = []
    for line in out.splitlines():
        if line.startswith("+ "):
            sha, _, subject = line[2:].partition(" ")
            rows.append((sha, subject))
    return rows


def check_root(root, remote=REMOTE, branch=BRANCH):
    """(problem or None, fact) for one running checkout."""
    item = f"在跑的检出 {root}"
    head = _git(root, "rev-parse", "HEAD")
    if not head:
        return (item, "读不到 HEAD：这份检出不在了，或不是 git 仓库；钩子在跑的是什么说不清"), None
    on = _git(root, "rev-parse", "--abbrev-ref", "HEAD") or "?"
    sha, how = main_at(root, remote, branch)
    if not sha:
        return (item, f"在 {on} @ {head[:7]}；{how}，比不了"), None
    if _git(root, "cat-file", "-e", f"{sha}^{{commit}}") is None:
        return (item, f"在 {on} @ {head[:7]}；{how}，本地没有这个提交：先 git -C {root} fetch {remote} 才知道落后多少"), None
    rows = missing(root, head, sha)
    if rows is None:
        return (item, f"在 {on} @ {head[:7]}；git cherry 跑不出来，比不了"), None
    if rows:
        newest = rows[-1][1]
        return (item, f"在 {on} @ {head[:7]}，缺 {branch} {sha[:7]} 上的 {len(rows)} 个补丁（git cherry），最近一个：{newest}。"
                      f"{how}"), None
    return None, (item, f"在 {on} @ {head[:7]}，有 {branch} {sha[:7]} 的全部补丁。{how}")


def check_skills(dest, root, main):
    """Problems for installed skill scripts that differ from main's, and for scripts main has in an installed skill and
    the install lacks (scripts are copied byte for byte; SKILL.md is rewritten by the installer and is not compared). A
    skill of main's that is not installed at all is named, not a problem: whoever left it out may have meant to."""
    dest = Path(dest)
    if not dest.is_dir():
        return None, ("已安装的 skill", f"{dest} 不在，没有比")
    tree = _git(root, "ls-tree", "-r", "-z", "--name-only", main, "--", ".claude/skills")
    if tree is None:
        return ("已安装的 skill", f"读不出 main {main[:7]} 上的 skill 清单（git ls-tree），没有比"), None
    names = [n[len(".claude/skills/"):] for n in tree.split("\0") if n]
    lacks = [n for n in names if re.fullmatch(r"[^/]+/scripts/[^/]+", n)
             and (dest / n.split("/")[0]).is_dir() and not (dest / n).is_file()]
    absent = sorted({n.split("/")[0] for n in names if n.endswith("/SKILL.md") and not (dest / n.split("/")[0]).is_dir()})
    left_out = f"；没装的 skill：{', '.join(absent)}" if absent else ""
    differ, compared = [], 0
    for f in sorted(dest.glob("*/scripts/*")):
        if not f.is_file():
            continue
        rel = f.relative_to(dest).as_posix()
        theirs = subprocess.run(["git", "-C", str(root), "show", f"{main}:.claude/skills/{rel}"], capture_output=True)
        if theirs.returncode != 0:
            continue   # a helper borrowed from another place, or a script main no longer has: not this check's business
        compared += 1
        if f.read_bytes() != theirs.stdout:
            differ.append(rel)
    if differ or lacks:
        def some(rels):
            return ", ".join(rels[:3]) + (f" 等 {len(rels)} 个" if len(rels) > 3 else "")
        what = "；".join(x for x in (f"{some(differ)} 和 main {main[:7]} 不同" if differ else "",
                                    f"缺 main {main[:7]} 上的 {some(lacks)}" if lacks else "") if x)
        return ("已安装的 skill", f"{dest} 里 {what}：从 main 重装（install-codex-skills.py --replace-existing）{left_out}"), None
    return None, ("已安装的 skill", f"{dest} 里 {compared} 个脚本和 main {main[:7]} 一致，没有缺的{left_out}")


def check(settings=None, skills_dest=None, extra_roots=()):
    """(problems, facts): each checkout the hooks (and extra_roots, e.g. a pre-commit shim's) run, then the skills."""
    problems, facts = [], []
    settings = settings_path() if settings is None else settings
    roots = hook_roots(settings)
    for r in extra_roots:
        if r and r not in roots:
            roots.append(r)
    if not roots:
        facts.append(("在跑的检出", f"{settings} 里没有写作循环的钩子，没有在跑的检出可比"))
    for r in roots:
        bad, fact = check_root(r)
        if bad:
            problems.append(bad)
        if fact:
            facts.append(fact)
    if skills_dest is not None and roots:
        sha, _ = main_at(roots[0])
        if sha and _git(roots[0], "cat-file", "-e", f"{sha}^{{commit}}") is not None:
            bad, fact = check_skills(skills_dest, roots[0], sha)
            if bad:
                problems.append(bad)
            if fact:
                facts.append(fact)
    return problems, facts
