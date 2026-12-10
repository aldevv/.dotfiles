#!/usr/bin/env python3
"""Stop hook: hand prs-status events queued for this pane to claude when its turn ends.

Reads <date_dir>/dispatch/*.inbox.jsonl, takes the unconsumed lines addressed to this tmux pane
(or to $AUTO_NEW_DAY_TICKET), marks them consumed, and blocks the stop with their text so claude
continues on them. No-op outside an AUTO-* tmux window.
"""
import datetime
import fcntl
import glob
import json
import os
import subprocess
import sys
import time


def tmux_session(pane):
    override = os.environ.get("AUTO_NEW_DAY_TMUX_SESSION")
    if override is not None:
        return override
    try:
        out = subprocess.run(["tmux", "display", "-p", "-t", pane, "#{session_name}"], capture_output=True, text=True, timeout=2)
        return out.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def date_dir():
    explicit = os.environ.get("AUTO_NEW_DAY_DATE_DIR")
    if explicit:
        return explicit
    state = os.environ.get("AUTO_NEW_DAY_STATE_DIR")
    if not state:
        try:
            path = os.environ.get("AUTO_NEW_DAY_PROFILE") or os.path.expanduser("~/.config/auto-new-day/profile.json")
            with open(path) as f:
                state = os.path.expanduser(json.load(f).get("state_dir", ""))
        except (OSError, ValueError):
            return ""
    return os.path.join(state, "dates", datetime.date.today().isoformat()) if state else ""


def is_mine(event, pane, ticket):
    return (pane and event.get("pane") == pane) or (ticket and event.get("item") == ticket)


def take_events(inbox, pane, ticket):
    taken = []
    with open(inbox + ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with open(inbox) as f:
            lines = [json.loads(line) for line in f if line.strip()]
        for event in lines:
            if not event.get("consumed_at") and is_mine(event, pane, ticket):
                event["consumed_at"] = int(time.time())
                event["via"] = "stop-hook"
                taken.append(event)
        if taken:
            tmp = inbox + ".tmp"
            with open(tmp, "w") as f:
                f.write("".join(json.dumps(e, separators=(",", ":")) + "\n" for e in lines))
            os.replace(tmp, inbox)
    return taken


def main():
    sys.stdin.read()
    pane = os.environ.get("TMUX_PANE", "")
    ticket = os.environ.get("AUTO_NEW_DAY_TICKET", "")
    if not pane or not tmux_session(pane).startswith("AUTO-"):
        return
    ddir = date_dir()
    if not ddir:
        return
    events = []
    for inbox in sorted(glob.glob(os.path.join(ddir, "dispatch", "*.inbox.jsonl"))):
        try:
            events.extend(take_events(inbox, pane, ticket))
        except (OSError, ValueError) as exc:
            print(f"inbox-hook: {inbox}: {exc}", file=sys.stderr)
    if not events:
        return
    text = "\n\n".join(f"[{e.get('id')}] {e.get('text')}" for e in events)
    print(json.dumps({"decision": "block", "reason": f"New PR activity arrived while you worked:\n\n{text}"}))


if __name__ == "__main__":
    main()
