#!/usr/bin/env python3
"""The whole-paper gate as a git pre-commit hook, so it holds whoever commits: Claude Code, Antigravity, or the author.

    precommit.py                                     git runs it as the repository's pre-commit hook
    precommit.py install <repo> [--registry PATH]    write the pre-commit shim into <repo>'s hooks directory

Why this exists. The gate in loop_hook.py runs inside Claude Code's hooks, so it only sees commits a registered Claude
session makes. Since 2026-11-22 a second agent (Antigravity, `agy`) works on the same manuscripts at the same level
(author 2026-11-28: agy 应该和你一样平行等级), and its commits never pass a Claude hook. A git hook is the one place every
writer goes through. Spec: ~/.agent-rules/docs/specs/2026-11-28-agy-peer-parity-design.md, D2.

What it does. The workspaces in the registry ($AWT_LOOP_REGISTRY, else ~/.awt/loop-workspaces) whose gates.whole_paper
is on and whose manuscript checkout shares this repository's git common directory are the ones that apply. Matching on
the common directory, not the branch, is deliberate: a second writer works in its own worktree on its own branch
(spec D4), and its commits must meet the same gate. When the index stages a change to such a workspace's draft, the
newest proposal in the workspace's proposals/ must pass loop_hook.whole_paper_verdict against HEAD, exactly as the
Claude-side gate asks. Any failure to check is a refusal that says so, and that includes a registered workspace whose
config.json does not load, unless it still names another repository or has the gate off.

What it cannot see: a commit made with --no-verify skips every pre-commit hook, and a writer can always do that;
this gate makes the check the default for every writer, not a lock. A draft changed without being committed is not
seen here (the Claude-side Stop gate sees that for Claude sessions).

Exit: 0 the commit may go ahead; 1 the gate refuses it (the reason is on stderr); 2 install was asked for something
it will not do (an existing pre-commit hook that is not this one).
"""
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import loop_hook as LH  # noqa: E402

MARKER = "# awt-whole-paper-precommit"


#: What git sets for a hook it runs (all of it in a linked worktree). While they are set, `git -C <another repository>`
#: still answers about this one.
GIT_HERE = ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_PREFIX")


def _git(cwd, *args, env=None):
    r = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, env=env)
    return r.stdout.strip() if r.returncode == 0 else None


def common_dir(path, elsewhere=False):
    """The repository's shared .git directory, the same for every worktree of it; None outside a repository. elsewhere:
    path may be another repository than the one git runs this hook for."""
    env = {k: v for k, v in os.environ.items() if k not in GIT_HERE} if elsewhere else None
    d = _git(path, "rev-parse", "--path-format=absolute", "--git-common-dir", env=env)
    return os.path.realpath(d) if d else None


def this_repository(top):
    d = common_dir(top)
    if not d:  # a git before 2.31 has no --path-format; no manuscript would match, and every commit would pass
        raise RuntimeError("git rev-parse --git-common-dir 跑不出来，不知道这是哪个仓库")
    return d


def staged_draft(top, cfg):
    """The draft files this commit changes, as staged in the index. NUL-separated: git quotes a name that is not ASCII
    otherwise, and a quoted name matches no draft."""
    out = _git(top, "diff", "--cached", "--name-only", "--no-renames", "-z")
    if out is None:
        raise RuntimeError("git diff --cached 跑不出来，不知道这次提交改了什么")
    glob = cfg["draft"]["glob"]
    return [rel for rel in out.split("\0") if rel and LH._is_draft(rel, glob)]


def applicable(top, regs):
    """The registered workspaces with the whole-paper gate on whose manuscript is this repository (any worktree)."""
    mine = this_repository(top)
    found = []
    for ws, cfg in regs:
        if not LH.whole_paper_on(cfg):
            continue
        repo = cfg.get("repo")
        if repo and os.path.isdir(os.path.expanduser(repo)) and common_dir(os.path.expanduser(repo), elsewhere=True) == mine:
            found.append((ws, cfg))
    return found


def unreadable(top, bad):
    """The registry lines whose workspace does not load and may be this repository's with the gate on: whether this
    commit had to be checked cannot be told, so it is not let through as if it had been."""
    mine, out = this_repository(top), []
    for line in bad:
        repo, gate = LH.broken_config(line)
        if gate is False or (repo and os.path.isdir(repo) and common_dir(repo, elsewhere=True) != mine):
            continue
        out.append(line)
    return out


def check(cwd):
    """(exit code, message). Everything that goes wrong while checking is a refusal."""
    top = _git(cwd, "rev-parse", "--show-toplevel")
    if not top:
        return 0, ""
    reg = LH.C.registry_path()
    if not reg.is_file():  # like a gate script that is gone (shim_text): said, and no commit is stopped
        return 0, f"全文一致性门：登记表 {reg} 不在，这次提交没有核。"
    lines = []
    try:
        regs, bad = LH.registry(None)
        for line in unreadable(top, bad):
            lines.append(f"全文一致性门：登记的工作区 {line} 读不出（config.json 不在、不完整或版本不对），这次提交没有核。"
                         f"修好它；要是这份稿件不用了，从登记表 {reg} 里删掉这一行。")
        mine = applicable(top, regs)
    except Exception as e:  # noqa: BLE001 -- a gate that did not run is not a pass
        return 1, f"全文一致性门（pre-commit）自己坏了（{type(e).__name__}：{e}），这次提交没有核。"
    for ws, cfg in mine:
        try:
            changed = staged_draft(top, cfg)
            if not changed:
                continue
            reason = LH.whole_paper_verdict(ws, cfg, top, changed=changed)
        except Exception as e:  # noqa: BLE001 -- a gate that did not run is not a pass
            return 1, f"全文一致性门（pre-commit）自己坏了（{type(e).__name__}：{e}），这次提交没有核。"
        if reason:
            lines.append(f"[{cfg.get('name') or ws}] 改到了 {', '.join(changed[:3])}{' 等' if len(changed) > 3 else ''}。{reason}")
    if lines:
        return 1, "\n".join(lines) + "\n（这道门挂在 git 上，谁提交都要过；--no-verify 能绕过，别用。）"
    return 0, ""


def shim_text(script, registry=None):
    """The pre-commit shim. When the script itself is gone (the AWT checkout switched to a branch without it), the shim
    says so loudly and lets the commit through: one manuscript's gate must not stop every commit of a busy repository,
    most of which never touch the draft. A gate that is present but cannot check a staged draft still refuses."""
    env = f'AWT_LOOP_REGISTRY="${{AWT_LOOP_REGISTRY:-{registry}}}" ' if registry else ""
    return (f"#!/bin/sh\n{MARKER}\nS='{script}'\n"
            'if [ ! -f "$S" ]; then\n'
            '  echo "全文一致性门：$S 不在了，这次提交没有核（是门没装好，不是稿子的问题；把 AWT 检出切回有它的分支，或重装）。" >&2\n'
            "  exit 0\n"
            "fi\n"
            f'{env}exec /usr/bin/python3 "$S"\n')


def install(repo, registry=None):
    hooks = _git(repo, "rev-parse", "--path-format=absolute", "--git-path", "hooks")
    if not hooks:
        print(f"{repo} 不是 git 仓库。", file=sys.stderr)
        return 2
    target = Path(hooks) / "pre-commit"
    if target.exists() and MARKER not in target.read_text(encoding="utf-8", errors="replace"):
        print(f"{target} 已经有别的 pre-commit 钩子，没有覆盖。把两者合起来要你自己定。", file=sys.stderr)
        return 2
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(shim_text(Path(__file__).resolve(), registry), encoding="utf-8")
    target.chmod(0o755)
    print(f"装好了：{target}")
    return 0


def main(argv):
    if len(argv) >= 2 and argv[1] == "install":
        if len(argv) < 3:
            print("用法：precommit.py install <repo> [--registry PATH]", file=sys.stderr)
            return 2
        reg = argv[argv.index("--registry") + 1] if "--registry" in argv[:-1] else None
        return install(argv[2], reg)
    code, msg = check(os.getcwd())
    if msg:
        print(msg, file=sys.stderr)
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv))
