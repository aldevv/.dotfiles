#!/usr/bin/env -S python3 -I
"""Stop hook: in a dispatched auto-new-day window, block a turn that ends by
asking the operator to decide. The run must decide, act, and log the call in
the closing report's `## Calls I made` list instead.

Only enforced while the turn was started by a slash-command prompt (the
dispatch prompt or a /loop tick). Once the operator types a plain message in
the window, questions are allowed again. Allows the second attempt
(stop_hook_active) so it can never loop. Both attempts append the question to
the item's blocked.md so the day's outcomes show the window waiting.
"""
import datetime, json, os, re, sys

QUESTION = re.compile(
    r"\b(should|shall) i\b|\bwant me to\b|\bdo you want\b|\bwould you like\b"
    r"|\blet me know (if|whether|which|how)\b|\bplease confirm\b|\bcan you confirm\b"
    r"|\bwhich (one|option|approach) (do|would|should) you\b|\byour call\b|\byou decide\b",
    re.I,
)


def text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")
    return ""


def blocked_md():
    prefix = os.environ.get("AUTO_NEW_DAY_ITEM_PREFIX")
    if not prefix:
        dispatch = os.path.join(os.environ["AUTO_NEW_DAY_DATE_DIR"], "dispatch")
        if os.environ.get("AUTO_NEW_DAY_TICKET"):
            prefix = os.path.join(dispatch, os.environ["AUTO_NEW_DAY_TICKET"])
        elif os.environ.get("AUTO_NEW_DAY_WINDOW"):
            prefix = os.path.join(dispatch, "review-" + os.environ["AUTO_NEW_DAY_WINDOW"])
    return prefix + ".blocked.md" if prefix else None


def record(body, outcome):
    """Append the question to the item's blocked.md (no `reason:` line: it does not stop a relaunch)."""
    path = blocked_md()
    if not path:
        return
    asks = [s.strip() for s in re.split(r"(?<=[.?!])\s+|\n+", body) if QUESTION.search(s)][:3]
    asks = [" ".join(a.split())[:240] for a in asks] or ["(question text not found)"]
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a") as fh:
            fh.write(f"# operator question (stop hook): {asks[0][:100]}\n\n"
                     f"when:     {datetime.datetime.now().astimezone().isoformat(timespec='seconds')}\n"
                     f"outcome:  {outcome}\n")
            fh.writelines(f"question: {a}\n" for a in asks)
            fh.write("\n")
    except OSError:
        pass


def main():
    if not os.environ.get("AUTO_NEW_DAY_DATE_DIR"):
        return
    data = json.load(sys.stdin)
    last_user, last_assistant = "", data.get("last_assistant_message") or ""
    try:
        with open(data.get("transcript_path") or "") as fh:
            for line in fh:
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                msg = e.get("message") or {}
                if e.get("type") == "user" and not e.get("isMeta"):
                    t = text_of(msg.get("content")).strip()
                    cmd = re.search(r"<command-name>(/[^<]+)</command-name>", t)
                    if cmd:
                        last_user = cmd.group(1)
                    elif t and not t.startswith("<"):
                        last_user = t
                elif e.get("type") == "assistant" and not data.get("last_assistant_message"):
                    t = text_of(msg.get("content"))
                    if t.strip():
                        last_assistant = t
    except OSError:
        return
    if not last_user.startswith("/"):
        return
    body = re.sub(r"```.*?```", "", last_assistant, flags=re.S)
    hits = sorted({m.group(0).lower() for m in QUESTION.finditer(body)})
    if not hits:
        return
    if data.get("stop_hook_active"):
        record(body, "asked again after a block and was let through; the window now waits on the operator")
        return
    record(body, "blocked once and told to decide on its own")
    print(json.dumps({
        "decision": "block",
        "reason": (
            "Autonomous auto-new-day run: the reply asks the operator to decide (" + ", ".join(hits) + "). "
            "Nobody is watching this window. Research it, decide, act, and record the call as a row in "
            "the closing report's `## Calls I made` list. Put only a genuine operator-only item under "
            "`Needs you:` with the safe default already applied and your recommended answer, stated as a "
            "fact, not a question. Then end the turn."
        ),
    }))


if __name__ == "__main__":
    main()
