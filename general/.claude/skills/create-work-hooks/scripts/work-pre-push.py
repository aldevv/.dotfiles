#!/usr/bin/env python3
"""PreToolUse hook (Bash): deny `git push`, `glab mr create` and `gh pr create` in repos under the gated
roots until work-code-review and work-validate have marked every pushed commit. Roots come from
WORK_HOOKS_ROOTS (colon-separated), else the roots file install.sh writes, else $WORK (or ~/work) and ~/worktrees/work."""
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
ROOTS_FILE = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config")) / "work-hooks" / "roots"


def load_roots():
    raw = os.environ.get("WORK_HOOKS_ROOTS", "").split(":")
    if not any(raw) and ROOTS_FILE.exists():
        raw = [line.strip() for line in ROOTS_FILE.read_text().splitlines() if line.strip() and not line.startswith("#")]
    if not any(raw):
        raw = [os.environ.get("WORK") or str(HOME / "work"), str(HOME / "worktrees" / "work")]
    return [os.path.realpath(os.path.expanduser(r)) for r in raw if r]


WORK_ROOTS = load_roots()
FLAG_BASE = Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache")) / "work-hooks"
STEPS = {"work-code-review": "review", "work-validate": "validate"}
SEPARATORS = {";", "&&", "||", "|", "&", "(", ")", "|&", ";;"}
PREFIX_WORDS = {"env", "command", "exec", "time", "nohup", "sudo", "builtin", "do", "then", "else", "elif", "if", "while", "until", "!", "{", "}"}
VALUE_WRAPPERS = {"timeout": 1, "nice": 0, "xargs": 0, "stdbuf": 0}
WRAPPER_VALUE_OPTS = {"-n", "-I", "-P", "-L", "-s", "-d", "-E", "-k", "--signal", "--kill-after"}
SHELLS = {"bash", "sh", "zsh"}
GIT_VALUE_OPTS = {"-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"}
PUSH_VALUE_OPTS = {"-o", "--push-option", "--repo", "--receive-pack", "--exec"}
HISTORY_CHANGING = {"commit", "merge", "rebase", "pull", "cherry-pick", "am", "reset", "revert", "checkout", "switch", "tag"}
PUSH_RE = re.compile(r"\bgit\b.*\bpush\b|\bglab\s+mr\s+create\b|\bgh\s+pr\s+create\b|\balias\.\w+=\S*push", re.S)
# The validator child only needs reads, so anything that publishes or changes GitLab/GitHub state is denied there.
CHILD_DENY_RE = re.compile(
    r"\bpush\b|\b(mr|pr)\s+(create|merge|approve|update|close)\b"
    r"|\b(glab|gh)\s+api\b.*((-X|--method)[\s=]*(POST|PUT|PATCH|DELETE)|\s(-f|-F|--field|--raw-field|--input)[\s=])",
    re.S | re.I,
)
HEREDOC_RE = re.compile(r"<<-?\s*(['\"]?)(\w+)\1")
FIX_HINT = (
    "Invoke the missing skill(s) in order (Skill tool: work-code-review, then work-validate) for this repo. "
    "Fix whatever they report right away without asking the user, commit, and rerun the steps (a new commit needs both). "
    "Then retry this exact command. Don't open the MR another way (an API call or another helper). "
    "Ask the user only if a fix would change the goal of the change, or after 3 failing cycles."
)


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason}}))
    sys.exit(0)


def git(cwd, *args):
    result = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True)
    return result.stdout.strip() if result.returncode == 0 else None


def expand(word, cwd):
    """Resolve a cd / -C target. Returns None when a variable can't be expanded."""
    if cwd is None:
        return None
    env = {"WORK": str(HOME / "work"), **os.environ}
    word = re.sub(r"\$\{?(\w+)\}?", lambda m: env.get(m.group(1), m.group(0)), word)
    if "$" in word:
        return None
    return Path(os.path.normpath(Path(cwd) / os.path.expanduser(word)))


def is_under_work(path):
    real = os.path.realpath(path)
    return any(real == root or real.startswith(root + os.sep) for root in WORK_ROOTS)


def strip_heredocs(cmd):
    out, delimiter = [], None
    for line in cmd.split("\n"):
        if delimiter is not None:
            if line.strip() == delimiter:
                delimiter = None
            continue
        match = HEREDOC_RE.search(line)
        if match:
            delimiter = match.group(2)
        out.append(line)
    return "\n".join(out)


REDIRECT_OPERATOR = re.compile(r"\d*(>>?|<)")
REDIRECT_WITH_TARGET = re.compile(r"\d*(>>?|<)\S")


def segments(cmd):
    # Backticks and $( run commands, so treat them as separators. A $( inside a quoted string is missed.
    cmd = strip_heredocs(cmd).replace("`", " ; ").replace("$(", " ( ").replace("\n", " ; ")
    lexer = shlex.shlex(cmd, posix=True, punctuation_chars=";&|()")
    lexer.whitespace_split = True
    segment = []
    redirect_left = 0
    for token in lexer:
        if redirect_left:
            redirect_left -= 1
            # `2>&1` lexes as `2>`, `&`, `1`: that `&` is part of the redirect, not a separator.
            if token == "&":
                redirect_left = 1
            continue
        if REDIRECT_OPERATOR.fullmatch(token):
            redirect_left = 1
            continue
        if REDIRECT_WITH_TARGET.match(token):
            continue
        if token in SEPARATORS or set(token) <= set(";&|()"):
            if segment:
                yield segment
            segment = []
        else:
            segment.append(token)
    if segment:
        yield segment


def strip_prefixes(seg, state):
    while seg:
        word = seg[0]
        if re.match(r"^\w+=", word):
            name, value = word.split("=", 1)
            if name in ("GIT_DIR", "GIT_WORK_TREE"):
                state["git_dir"] = value
            seg = seg[1:]
        elif word in PREFIX_WORDS:
            seg = seg[1:]
        elif word in VALUE_WRAPPERS:
            state["xargs"] = state.get("xargs") or word == "xargs"
            i = 1
            while i < len(seg) and seg[i].startswith("-"):
                i += 2 if seg[i] in WRAPPER_VALUE_OPTS else 1
            seg = seg[i + VALUE_WRAPPERS[word]:]
        else:
            break
    return seg


def push_sources(args):
    positional = []
    i = 0
    while i < len(args):
        arg = args[i]
        if arg in ("--all", "--mirror", "--branches", "--tags", "--follow-tags"):
            deny(f"Blocked: `{arg}` can push commits nobody reviewed. Push one branch or tag at a time (`git push origin <branch>`, `git push origin <tag>`).")
        if arg in ("-d", "--delete"):
            return []
        if arg in PUSH_VALUE_OPTS:
            i += 2
            continue
        if not arg.startswith("-"):
            positional.append(arg)
        i += 1
    if len(positional) < 2:
        return ["HEAD"]
    # An empty source (`:branch`) deletes a remote ref and pushes no commit.
    return [src for src in (spec.lstrip("+").split(":", 1)[0] for spec in positional[1:]) if src]


def gate(cwd, sources, state):
    if cwd is None:
        deny("Blocked: couldn't resolve the directory this push runs in (an unexpanded variable in `cd` or `-C`). Use a literal path.")
    if state.get("xargs"):
        deny("Blocked: a push under xargs takes its refs from stdin, so they can't be checked. Run `git push origin <branch>` directly.")
    root = git(cwd, "rev-parse", "--show-toplevel")
    if root is None:
        if is_under_work(cwd):
            deny(f"Blocked: couldn't find the git repo for {cwd}. Run the command from inside the repo.")
        return
    if not is_under_work(root):
        return
    if state["history_changed"]:
        deny("Blocked: this command changes the branch (commit, checkout, pull...) before pushing, so the pushed commit can't be checked yet. Run the push as its own command.")
    flag_dir = FLAG_BASE / hashlib.sha1(root.encode()).hexdigest()[:16]
    for src in sources:
        sha = git(root, "rev-parse", "--verify", "--quiet", f"{src}^{{commit}}")
        if sha is None:
            deny(f"Blocked: couldn't resolve `{src}` to a commit in {root}.")
        missing = [skill for skill, flag in STEPS.items() if not (flag_dir / f"{sha}.{flag}").exists()]
        if missing:
            deny(f"Blocked: {' and '.join(missing)} {'have' if len(missing) > 1 else 'has'} not passed for {root} at {sha[:10]} (`{src}`). {FIX_HINT}")


def git_target(args, cwd, state):
    """Return (subcommand, its args, repo dir) for a git invocation."""
    i, git_cwd, aliases = 0, cwd, {}
    if state.get("git_dir"):
        git_cwd = expand(os.path.dirname(state["git_dir"]) if state["git_dir"].endswith(".git") else state["git_dir"], cwd)
    while i < len(args) and args[i].startswith("-"):
        opt, _, inline = args[i].partition("=")
        value = inline or (args[i + 1] if i + 1 < len(args) else "")
        step = 1 if inline else 2
        if opt == "-C":
            git_cwd = expand(value, git_cwd)
        elif opt in ("--git-dir", "--work-tree"):
            git_cwd = expand(os.path.dirname(value) if opt == "--git-dir" and value.endswith(".git") else value, cwd)
        elif opt == "-c" and value.startswith("alias."):
            name, _, target = value[len("alias."):].partition("=")
            aliases[name] = target.split()[0] if target.split() else ""
        elif opt not in GIT_VALUE_OPTS:
            step = 1
        i += step
    if i >= len(args):
        return None, [], git_cwd
    return aliases.get(args[i], args[i]), args[i + 1:], git_cwd


def check(cmd, cwd, state):
    for seg in segments(cmd):
        state["git_dir"] = None
        state["xargs"] = False
        seg = strip_prefixes(seg, state)
        if not seg:
            continue
        prog, args = os.path.basename(seg[0]), seg[1:]
        if prog in ("cd", "pushd"):
            if args and args[0] != "-":
                cwd = expand(args[0], cwd)
        elif prog in SHELLS:
            flag = next((i for i, a in enumerate(args) if re.fullmatch(r"-\w*c\w*", a)), None)
            if flag is not None and flag + 1 < len(args):
                check(args[flag + 1], cwd, state)
        elif prog == "eval":
            check(" ".join(args), cwd, state)
        elif prog == "git":
            sub, sub_args, git_cwd = git_target(args, cwd, state)
            if sub == "push":
                gate(git_cwd, push_sources(sub_args), state)
            elif sub in HISTORY_CHANGING:
                state["history_changed"] = True
        elif (prog, args[:2]) in (("glab", ["mr", "create"]), ("gh", ["pr", "create"])):
            gate(cwd, ["HEAD"], state)


def main():
    payload = json.load(sys.stdin)
    cmd = payload.get("tool_input", {}).get("command", "")
    if os.environ.get("WORK_HOOKS_CHILD") == "1" and CHILD_DENY_RE.search(cmd):
        deny("work-validate runs are read-only: no push, no MR/PR changes, no GitLab/GitHub writes.")
    if not PUSH_RE.search(cmd):
        return
    try:
        check(cmd, Path(payload.get("cwd") or os.getcwd()), {"history_changed": False, "git_dir": None})
    except ValueError as err:
        deny(f"Blocked: couldn't parse the command to check the work pre-push gate ({err}). Split it into simpler commands and retry.")


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as err:
        deny(f"Blocked: the work pre-push hook failed ({err!r}), so it fails closed. Fix the hook (create-work-hooks skill) or ask the user to push with `! git push`.")
