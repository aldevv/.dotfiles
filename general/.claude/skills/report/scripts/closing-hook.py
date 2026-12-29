#!/usr/bin/env -S python3 -I
"""Stop hook (global): when a turn ends with a closing block (a `## Your move` heading),
save it as closing.md in the item's report folder, next to its evidence/:
    ~/reports/<date>/[<status>/]<slug>/closing.md
`open-report.sh` opens it in mdp; `closing-digest.sh` lists a day's blocks.

The item is the dispatched ticket or review window when auto-new-day started the
session, else the ticket id in the current git branch, else the branch or folder name.

In a dispatched window it also runs check-block.py and sends a failing block back once
(the second attempt, stop_hook_active, always passes).
"""
import glob
import json
import os
import re
import subprocess
import sys

SCRIPTS = os.path.dirname(os.path.realpath(__file__))


def item_slug(cwd):
    if os.environ.get("AUTO_NEW_DAY_TICKET"):
        return os.environ["AUTO_NEW_DAY_TICKET"]
    if os.environ.get("AUTO_NEW_DAY_WINDOW"):
        return "review-" + re.sub(r"[^A-Za-z0-9._-]+", "-", os.environ["AUTO_NEW_DAY_WINDOW"])
    branch = subprocess.run(
        ["git", "-C", cwd, "branch", "--show-current"], capture_output=True, text=True
    ).stdout.strip()
    if m := re.match(r"([A-Za-z]+-\d+)", branch):
        return m.group(1).upper()
    return re.sub(r"[^A-Za-z0-9._-]+", "-", branch or os.path.basename(cwd) or "session")


def failed_runs(cwd):
    profile = os.path.expanduser("~/marketplaces/flow/skills/create-work-hooks/scripts/change-profile.py")
    if not os.path.exists(profile):
        return False
    res = subprocess.run([profile, cwd], capture_output=True, text=True)
    try:
        branch_dir = os.path.dirname(json.loads(res.stdout)["evidence_dir"])
    except (ValueError, KeyError):
        return False
    for path in glob.glob(os.path.join(branch_dir, "*", "summary.md")):
        with open(path) as fh:
            if re.search(r" (review|validate) FAIL ", fh.read()):
                return True
    return False


def main():
    data = json.load(sys.stdin)
    text = data.get("last_assistant_message") or ""
    if "## Your move" not in text:
        return
    cwd = data.get("cwd") or os.getcwd()
    res = subprocess.run(
        [os.path.join(SCRIPTS, "report-path.sh"), "--dir", item_slug(cwd)], capture_output=True, text=True
    )
    if res.returncode == 0 and res.stdout.strip():
        with open(os.path.join(res.stdout.strip(), "closing.md"), "w") as fh:
            fh.write(text.rstrip() + "\n")
    if not os.environ.get("AUTO_NEW_DAY_DATE_DIR") or data.get("stop_hook_active"):
        return
    kind = ["--kind", "own-work"] if os.environ.get("AUTO_NEW_DAY_TICKET") else (
        ["--kind", "review"] if os.environ.get("AUTO_NEW_DAY_WINDOW") else []
    )
    chk = subprocess.run(
        [sys.executable, "-I", os.path.join(SCRIPTS, "check-block.py"), *kind, *(["--failed-runs"] if failed_runs(cwd) else [])],
        input=text, capture_output=True, text=True,
    )
    if chk.returncode == 1 and chk.stdout.strip():
        reason = (
            "The closing block does not match ~/.claude/skills/report/references/format.md:\n"
            + chk.stdout.strip()
            + "\nReprint only the corrected block."
        )
        print(json.dumps({"decision": "block", "reason": reason}))


if __name__ == "__main__":
    main()
