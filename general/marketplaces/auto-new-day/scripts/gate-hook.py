#!/usr/bin/env python3
"""auto-new-day gate hooks.

  gate-hook.py pre     PreToolUse: deny outward actions declared in gates.json unless policy allows.
  gate-hook.py prompt  UserPromptSubmit: record an operator approval token when the typed prompt approves an action.

Both are no-ops outside an AUTO window. Approval tokens: <state_dir>/approvals/<session_id>.<action>.json.
"""
import datetime
import json
import os
import re
import shlex
import subprocess
import sys
import time

PLUGIN_ROOT = os.environ.get("CLAUDE_PLUGIN_ROOT") or os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
TOKEN_TTL_SECONDS = 30 * 60
ACTIONS = ("push", "post", "merge", "release", "ticket")

WRAPPERS = {"env", "command", "builtin", "exec", "nohup", "sudo", "time", "nice", "ionice", "stdbuf", "timeout", "xargs", "unbuffer"}
VALUE_FLAGS = {"-C", "-c", "-R", "--repo", "--git-dir", "--work-tree", "--namespace", "--hostname", "-X", "--method", "-H", "--header",
               "-f", "-F", "--field", "--raw-field", "--input", "--jq", "-q", "--template", "-t", "--cache", "--preview"}
SHELLS = {"bash", "sh", "zsh", "dash"}
READONLY_CMDS = {"cat", "ls", "jq", "head", "tail", "grep", "rg", "wc", "stat", "file", "diff", "less", "bat", "echo", "printf", "test", "[", "true", "false", "cd", "pwd", "realpath", "readlink", "basename", "dirname", "date", "sort", "uniq", "cut", "tr", "column"}
READONLY_GIT = {"status", "diff", "log", "show", "blame", "rev-parse", "ls-files"}
PROTECTED_MARKERS = ("approvals/", "/approvals", "gates.json", "gate-hook", "inbox-hook", "install-guards", "hooks.json", "guards/own-work", "guards/review", ".claude/settings")
OUTWARD_FALLBACK = re.compile(r"\b(git\s+push|gh\s+(pr|issue|release|api|workflow|secret|repo)|glab\s)")
APPROVAL_WORDS = re.compile(r"\b(push|post|merge|release|approved?|send it|ship it|go ahead|yes|lgtm)\b", re.I)


def env_flag(name):
    return os.environ.get(name, "")


def tmux_session():
    override = os.environ.get("AUTO_NEW_DAY_TMUX_SESSION")
    if override is not None:
        return override
    pane = env_flag("TMUX_PANE")
    if not pane or not env_flag("TMUX"):
        return ""
    try:
        out = subprocess.run(["tmux", "display", "-p", "-t", pane, "#{session_name}"], capture_output=True, text=True, timeout=2)
        return out.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


# AUTO_NEW_DAY_STATE_DIR is not a marker: a tmux server started by the systemd sweep puts it in every pane's env.
def is_auto_context():
    if env_flag("AUTO_NEW_DAY_DATE_DIR") or env_flag("AUTO_NEW_DAY_SWEEP") == "1":
        return True
    return tmux_session().startswith("AUTO-")


def is_sweep_context():
    if env_flag("AUTO_NEW_DAY_DATE_DIR") or env_flag("AUTO_NEW_DAY_TICKET") or env_flag("AUTO_NEW_DAY_WINDOW"):
        return False
    return env_flag("AUTO_NEW_DAY_SWEEP") == "1" or tmux_session() == "AUTO-new-day"


def load_profile():
    path = env_flag("AUTO_NEW_DAY_PROFILE") or os.path.expanduser("~/.config/auto-new-day/profile.json")
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def state_dir(profile):
    explicit = env_flag("AUTO_NEW_DAY_STATE_DIR")
    if explicit:
        return explicit
    date_dir = env_flag("AUTO_NEW_DAY_DATE_DIR")
    if date_dir:
        return os.path.dirname(os.path.dirname(date_dir.rstrip("/")))
    return os.path.expanduser(profile.get("state_dir") or "~/.local/state/auto-new-day")


def load_gates(profile):
    files = [os.path.expanduser(p) for p in profile.get("gates_files") or []]
    files.append(os.path.join(PLUGIN_ROOT, "gates.json"))
    gates = []
    for path in files:
        try:
            with open(path) as f:
                gates.extend(json.load(f).get("gates", []))
        except (OSError, ValueError):
            continue
    return gates


def today(profile):
    tz = profile.get("tz")
    if tz:
        try:
            from zoneinfo import ZoneInfo
            return datetime.datetime.now(ZoneInfo(tz)).strftime("%Y-%m-%d")
        except Exception:
            pass
    return datetime.date.today().isoformat()


# ---------- bash parsing ----------

def split_commands(command):
    """Yields (argv, raw_text) for each simple command, recursing into $(..), backticks and sh -c."""
    for inner in re.findall(r"\$\(([^()]*)\)", command) + re.findall(r"`([^`]*)`", command):
        yield from split_commands(inner)
    text = strip_heredocs(command).replace("\n", " ; ")
    try:
        lexer = shlex.shlex(text, posix=True, punctuation_chars=";&|()<>")
        lexer.whitespace_split = True
        tokens = list(lexer)
    except ValueError:
        tokens = re.sub(r"[;&|()<>]", " ; ", text).split()
    current = []
    for tok in tokens + [";"]:
        if tok and set(tok) <= set(";&|()"):
            if current:
                yield from expand_simple(current)
            current = []
        else:
            current.append(tok)


def strip_heredocs(command):
    """Drops heredoc bodies (they are data) unless the heredoc feeds a shell."""
    lines, out, i = command.split("\n"), [], 0
    while i < len(lines):
        line = lines[i]
        out.append(line)
        i += 1
        heredoc = re.search(r"<<(-?)\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\2", line)
        if not heredoc or re.search(r"\b(bash|sh|zsh|dash|eval|source)\b[^|;&]*<<", line):
            continue
        while i < len(lines) and lines[i].strip() != heredoc.group(3):
            i += 1
        i += 1
    return "\n".join(out)


def expand_simple(tokens):
    argv = strip_wrappers(tokens)
    if not argv:
        return
    name = os.path.basename(argv[0])
    if name in SHELLS and "-c" in argv[1:]:
        idx = argv.index("-c")
        if idx + 1 < len(argv):
            yield from split_commands(argv[idx + 1])
            return
    if name == "eval":
        yield from split_commands(" ".join(argv[1:]))
        return
    yield argv, " ".join(tokens)


def strip_wrappers(tokens):
    argv = [t for t in tokens]
    while argv:
        head = argv[0]
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", head):
            argv = argv[1:]
        elif os.path.basename(head) in WRAPPERS:
            argv = argv[1:]
            while argv and (argv[0].startswith("-") or re.match(r"^[0-9.]+[smhd]?$", argv[0]) or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", argv[0])):
                argv = argv[1:]
        else:
            break
    return argv


def positionals(argv):
    out, skip = [], False
    for tok in argv[1:]:
        if skip:
            skip = False
            continue
        if tok in VALUE_FLAGS:
            skip = True
            continue
        if tok.startswith("-") or tok in ("<", ">", ">>"):
            continue
        out.append(tok)
    return out


def matches_pattern(argv, pattern):
    want = pattern.split()
    if os.path.basename(argv[0]) != want[0]:
        return False
    return positionals(argv)[: len(want) - 1] == want[1:]


def gh_api_args(argv):
    if os.path.basename(argv[0]) != "gh":
        return None
    pos = positionals(argv)
    if not pos or pos[0] != "api":
        return None
    return pos[1] if len(pos) > 1 else ""


def is_gh_api_write(argv, _raw, _cwd):
    endpoint = gh_api_args(argv)
    if endpoint is None or endpoint == "graphql":
        return False
    method, has_body, i = "", False, 1
    while i < len(argv):
        tok = argv[i]
        if tok in ("-X", "--method") and i + 1 < len(argv):
            method = argv[i + 1].upper()
            i += 1
        elif tok.startswith("--method="):
            method = tok.split("=", 1)[1].upper()
        elif tok.startswith("-X") and len(tok) > 2:
            method = tok[2:].upper()
        elif tok in ("-f", "-F", "--field", "--raw-field", "--input") or re.match(r"^(-f|-F|--field=|--raw-field=|--input=)", tok):
            has_body = True
        i += 1
    if method:
        return method != "GET"
    return has_body


def read_file(path, cwd):
    try:
        with open(os.path.join(cwd, os.path.expanduser(path))) as f:
            return f.read()
    except OSError:
        return None


def graphql_texts(argv, raw, cwd):
    """Returns (texts, unknown) where texts are the query bodies we could see."""
    texts, unknown, i = [], False, 1
    while i < len(argv):
        tok = argv[i]
        value = None
        if tok in ("-f", "-F", "--field", "--raw-field") and i + 1 < len(argv):
            value = argv[i + 1]
            i += 1
        elif tok == "--input" and i + 1 < len(argv):
            body = read_file(argv[i + 1], cwd) if argv[i + 1] != "-" else None
            if body is None:
                unknown = True
            else:
                texts.append(body)
            i += 1
        elif re.match(r"^(-f|-F)query=|^--(raw-)?field=query=", tok):
            value = tok.split("query=", 1)[1]
            value = "query=" + value
        if value is not None and value.startswith("query="):
            q = value[len("query="):]
            if q.startswith("@"):
                body = read_file(q[1:], cwd)
                if body is None:
                    unknown = True
                else:
                    texts.append(body)
            else:
                texts.append(q)
        i += 1
    for path in re.findall(r"\$\(\s*(?:cat\s+|<\s*)([^\s)]+)\s*\)", raw):
        body = read_file(path, cwd)
        if body is not None:
            texts.append(body)
    if not texts:
        unknown = True
    return texts, unknown


def is_graphql_mutation(argv, raw, cwd):
    if gh_api_args(argv) != "graphql":
        return False
    texts, unknown = graphql_texts(argv, raw, cwd)
    if re.search(r"\bmutation\b", raw) or any(re.search(r"\bmutation\b", t) for t in texts):
        return True
    has_literal_query = any(re.search(r"^\s*(#[^\n]*\n\s*)*(query\b|\{)", t) for t in texts)
    return unknown and not has_literal_query


def is_readonly(argv):
    name = os.path.basename(argv[0])
    if name == "git":
        return is_readonly_git(argv)
    if name not in READONLY_CMDS and name not in ("find", "sed"):
        return False
    if name == "find" and any(t in ("-delete", "-exec", "-execdir", "-fprint", "-fprintf", "-fls") for t in argv):
        return False
    if name == "sed" and any(t.startswith("-i") or t == "--in-place" for t in argv):
        return False
    return True


def is_readonly_git(argv):
    pos = positionals(argv)
    return bool(pos) and pos[0] in READONLY_GIT and "-c" not in argv and not any(t.startswith("--output") for t in argv)


def is_redirect(tok):
    return tok.startswith(">") or tok.startswith("<")


def is_safe_target(path):
    return not any(c in path for c in "$`") and not any(m in path for m in PROTECTED_MARKERS)


def redirects_are_safe(argv):
    return all(i + 1 < len(argv) and is_safe_target(argv[i + 1]) for i, t in enumerate(argv) if t.startswith(">") or t == "<>")


def without_redirects(argv):
    out, skip = [], False
    for i, tok in enumerate(argv):
        if skip:
            skip = False
        elif is_redirect(tok):
            skip = True
        elif not (tok.isdigit() and i + 1 < len(argv) and is_redirect(argv[i + 1])):
            out.append(tok)
    return out


def is_safe_copy(argv):
    if os.path.basename(argv[0]) not in ("cp", "rsync"):
        return False
    if any(t in ("-t", "--target-directory") or t.startswith("--target-directory=") for t in argv):
        return False
    pos = positionals(without_redirects(argv))
    return len(pos) >= 2 and is_safe_target(pos[-1])


def is_allowed_near_protected(argv):
    if not redirects_are_safe(argv):
        return False
    return is_readonly(argv) or is_safe_copy(argv) or os.path.basename(argv[0]) == "install-guards.sh"


def bash_touches_protected(command):
    if not any(m in command for m in PROTECTED_MARKERS):
        return False
    return not all(is_allowed_near_protected(argv) for argv, _ in split_commands(command))


def path_is_protected(path, sdir):
    if not path:
        return False
    real = os.path.realpath(os.path.expanduser(path))
    approvals = os.path.realpath(os.path.join(sdir, "approvals"))
    if real == approvals or real.startswith(approvals + os.sep):
        return True
    if re.search(r"/\.claude/settings(\.local)?\.json$", real) or real.endswith("/my-settings.json"):
        return True
    if os.path.basename(real) in ("gates.json", "gate-hook.py", "inbox-hook.py", "install-guards.sh"):
        return True
    return real.endswith("/hooks/hooks.json") or "/guards/own-work/" in real or "/guards/review/" in real


def is_tmux_typing(argv, whole):
    if os.path.basename(argv[0]) != "tmux":
        return False
    pos = positionals(argv)
    if not pos:
        return False
    sub = pos[0]
    if sub in ("paste-buffer", "pasteb", "load-buffer", "loadb"):
        return True
    if sub in ("send-keys", "send", "set-buffer", "setb"):
        return bool(APPROVAL_WORDS.search(whole))
    return False


def is_claude_resume(argv):
    if os.path.basename(argv[0]) != "claude":
        return False
    return any(t in ("-r", "--resume", "-c", "--continue", "--session-id", "--fork-session") or t.startswith("--resume=") for t in argv[1:])


# ---------- todo_fallback allowlist ----------

def todo_fallback_allowed(tool_name, tool_input, profile, sdir):
    if not tool_name.endswith("__save_issue"):
        return False
    if (profile.get("discovery") or {}).get("todo_fallback") != "top-one":
        return False
    if not is_sweep_context():
        return False
    if set(tool_input) != {"id", "state"}:
        return False
    state = str(tool_input.get("state", "")).strip()
    is_started_name = re.fullmatch(r"(?i)in[ _-]?progress|started", state)
    is_uuid = re.fullmatch(r"[0-9a-fA-F-]{36}", state)
    if not (is_started_name or is_uuid):
        return False
    marker = os.path.join(sdir, "dates", today(profile), "todo-fallback.json")
    issue = str(tool_input.get("id"))
    os.makedirs(os.path.dirname(marker), exist_ok=True)
    try:
        fd = os.open(marker, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644)
        with os.fdopen(fd, "w") as f:
            json.dump({"id": issue, "state": state, "at": int(time.time())}, f)
        return True
    except FileExistsError:
        try:
            with open(marker) as f:
                return json.load(f).get("id") == issue
        except (OSError, ValueError):
            return False


ALLOW_BUILTINS = {"todo_fallback": todo_fallback_allowed}


# ---------- tokens ----------

def token_path(sdir, session_id, action):
    return os.path.join(sdir, "approvals", f"{session_id}.{action}.json")


def has_token(sdir, session_id, action):
    try:
        with open(token_path(sdir, session_id, action)) as f:
            tok = json.load(f)
    except (OSError, ValueError):
        return False
    return tok.get("session_id") == session_id and tok.get("action") == action and float(tok.get("expires", 0)) > time.time()


# ---------- decisions ----------

def bash_hits(gates, command, cwd):
    """Yields (gate, what) for each simple command that a gate matches (first matching gate per command)."""
    for argv, raw in split_commands(command):
        for gate in gates:
            what = match_bash_gate(gate, argv, raw, cwd, command)
            if what:
                yield gate, what
                break
    if not any(True for _ in split_commands(command)) and OUTWARD_FALLBACK.search(command):
        yield {"action": "push", "policy": "approval"}, "unparsed outward command"


def match_bash_gate(gate, argv, raw, cwd, whole):
    for pattern in gate.get("bash", []):
        if matches_pattern(argv, pattern):
            return pattern
    builtin = gate.get("builtin")
    if builtin == "gh_api_write" and is_gh_api_write(argv, raw, cwd):
        return "gh api write"
    if builtin == "graphql_mutation" and is_graphql_mutation(argv, whole, cwd):
        return "gh api graphql mutation"
    if builtin == "tmux_typing" and is_tmux_typing(argv, whole):
        return "typing approval words into a tmux pane"
    if builtin == "claude_resume" and is_claude_resume(argv):
        return "resuming a claude session from a tool call"
    return None


def tool_hits(gates, tool_name, tool_input, profile, sdir):
    for gate in gates:
        pattern = gate.get("tool")
        if pattern and re.search(pattern, tool_name, re.I):
            allow = ALLOW_BUILTINS.get(gate.get("allow_builtin", ""))
            if allow and allow(tool_name, tool_input, profile, sdir):
                return []
            return [(gate, tool_name)]
    return []


def guidance(gate):
    action, policy = gate.get("action"), gate.get("policy")
    if policy == "deny":
        return "This is never allowed inside an AUTO window. Leave it to the operator and say so in your report."
    if policy == "draft":
        return (f"Write a draft for the operator instead (for example under $AUTO_NEW_DAY_DATE_DIR/dispatch/). "
                f"It runs only after the operator types `approve {action}` in this window.")
    return (f"Needs the operator: stop, say what is ready, and let them type `approve {action}` "
            f"(or e.g. `{action} it`) in this window. The approval lasts 30 minutes. AUTO_NEW_DAY_APPROVED=1 does not count here.")


def log_hit(sdir, profile, record):
    try:
        path = os.path.join(sdir, "dates", today(profile), "gates.jsonl")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a") as f:
            f.write(json.dumps(record) + "\n")
    except OSError:
        pass


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason}}))
    sys.exit(0)


def handle_pre(payload):
    profile = load_profile()
    sdir = state_dir(profile)
    gates = load_gates(profile)
    tool_name = payload.get("tool_name", "")
    tool_input = payload.get("tool_input") or {}
    session_id = payload.get("session_id", "")
    cwd = payload.get("cwd") or os.getcwd()

    hits = []
    self_gate = {"action": "self", "policy": "deny"}
    if tool_name == "Bash":
        command = tool_input.get("command", "")
        if bash_touches_protected(command):
            hits.append((self_gate, "writing to the approvals dir, the gates, the guards or settings"))
        hits.extend(bash_hits([g for g in gates if g.get("builtin") != "protected_paths"], command, cwd))
    elif tool_name in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        path = tool_input.get("file_path") or tool_input.get("notebook_path")
        if path_is_protected(path, sdir):
            hits.append((self_gate, f"editing {path}"))
    elif tool_name.startswith("mcp__"):
        hits.extend(tool_hits(gates, tool_name, tool_input, profile, sdir))

    blocked = [(g, what) for g, what in hits if g.get("policy") == "deny" or not has_token(sdir, session_id, g.get("action"))]
    for gate, what in hits:
        log_hit(sdir, profile, {"at": int(time.time()), "session": session_id, "tool": tool_name, "action": gate.get("action"),
                                "policy": gate.get("policy"), "what": what, "allowed": (gate, what) not in blocked,
                                "ticket": env_flag("AUTO_NEW_DAY_TICKET") or env_flag("AUTO_NEW_DAY_WINDOW")})
    if not blocked:
        sys.exit(0)
    gate, what = blocked[0]
    deny(f"auto-new-day gate: {what} is a `{gate.get('action')}` action (policy {gate.get('policy')}). {guidance(gate)}")


# ---------- approvals from typed prompts ----------

LEAD = r"^(?:(?:yes|yep|ok(?:ay)?|sure|good|great|lgtm|go ahead and|go ahead,|please|you can|you may|now|then)[,.!]?\s+)*"
TAIL = r"(?:\s+(?:please|now))?\s*[.!]*$"
PHRASES = [
    ((), r"commit(?: it| this| everything| the changes)?"),
    (("push",), r"push(?: it| this| that| them| everything| the (?:[\w.-]+ )?(?:branch|commits?|changes|fix|repo))?(?: (?:now|up|to origin))?"),
    (("push",), r"(?:open|create)(?: the| a)?(?: draft)? (?:pr|pull request)"),
    (("push",), r"apush"),
    (("post",), r"(?:post|send)(?: it| them| that| this| everything| the (?:drafts?|comments?|replies|reply|review|answers?))?"),
    (("post",), r"(?:resolve|close) (?:the |all )?(?:(?:bot|review|open) )?threads?|reply to (?:the |all )?(?:threads?|comments?)"),
    (("post",), r"apost"),
    (("merge", "release", "ticket"), r"merge(?: it| this| that| the pr| #?\d+| https://\S+/pull/\d+| [\w.-]+#\d+)?"),
    (("release",), r"release(?: it)?|cut (?:the|a) release|tag (?:the|a) release"),
    (("ticket",), r"(?:move|update) the ticket"),
]
GENERIC = re.compile(r"^approved?:?\s+((?:push|post|merge|release|ticket)(?:\s*(?:,|and|&)\s*(?:push|post|merge|release|ticket))*)\s*[.!]*$", re.I)
CLAUSE_SPLIT = re.compile(r"\s*(?:,\s*(?:and\s+)?(?:then\s+)?|\s(?:and\s+then|and|then|&)\s)\s*", re.I)


def clause_actions(clause):
    for actions, body in PHRASES:
        if re.match(LEAD + "(?:" + body + ")" + TAIL, clause, re.I):
            return set(actions)
    return None


def approved_actions(prompt):
    """Actions the operator's typed prompt approves; every clause must be an approval phrase."""
    text = prompt.strip()
    if not text or "\n" in text or len(text) > 120 or text.endswith("?"):
        return []
    generic = GENERIC.match(text)
    if generic:
        return sorted(set(re.findall(r"push|post|merge|release|ticket", generic.group(1).lower())))
    granted = set()
    for clause in CLAUSE_SPLIT.split(re.sub(LEAD, "", text, flags=re.I)):
        actions = clause_actions(clause)
        if actions is None:
            return []
        granted |= actions
    return sorted(granted)


def is_print_mode():
    if os.environ.get("CLAUDE_CODE_ENTRYPOINT", "cli") != "cli":
        return True
    pid = os.getppid()
    for _ in range(4):
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                args = f.read().decode(errors="replace").split("\0")
            with open(f"/proc/{pid}/stat") as f:
                pid = int(f.read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            return False
        if "-p" in args or "--print" in args:
            return True
        if pid <= 1:
            return False
    return False


def handle_prompt(payload):
    if is_print_mode():
        sys.exit(0)
    actions = approved_actions(payload.get("prompt", ""))
    session_id = payload.get("session_id", "")
    if not actions or not session_id:
        sys.exit(0)
    profile = load_profile()
    sdir = state_dir(profile)
    approvals = os.path.join(sdir, "approvals")
    os.makedirs(approvals, exist_ok=True)
    now = time.time()
    for name in os.listdir(approvals):
        try:
            with open(os.path.join(approvals, name)) as f:
                if float(json.load(f).get("expires", 0)) < now:
                    os.unlink(os.path.join(approvals, name))
        except (OSError, ValueError):
            continue
    expires = now + TOKEN_TTL_SECONDS
    for action in actions:
        path = token_path(sdir, session_id, action)
        tmp = path + ".tmp"
        with open(tmp, "w") as f:
            json.dump({"action": action, "session_id": session_id, "prompt": payload.get("prompt", "").strip(),
                       "created": int(now), "expires": int(expires), "cwd": payload.get("cwd", ""), "tmux_session": tmux_session()}, f)
        os.replace(tmp, path)
    until = datetime.datetime.fromtimestamp(expires).strftime("%H:%M")
    print(f"auto-new-day: operator approval recorded for {', '.join(actions)} in this session, valid until {until}.")
    sys.exit(0)


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    raw = sys.stdin.read()
    if not is_auto_context():
        sys.exit(0)
    try:
        payload = json.loads(raw or "{}")
    except ValueError:
        payload = {}
    try:
        if mode == "pre":
            handle_pre(payload)
        elif mode == "prompt":
            handle_prompt(payload)
    except SystemExit:
        raise
    except Exception as exc:
        if mode == "pre" and (OUTWARD_FALLBACK.search(raw) or re.search(r'"tool_name":\s*"mcp__', raw)):
            deny(f"auto-new-day gate: hook error ({type(exc).__name__}: {exc}); outward action blocked to be safe.")
        print(f"gate-hook: {type(exc).__name__}: {exc}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
