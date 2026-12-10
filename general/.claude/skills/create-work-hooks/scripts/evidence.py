#!/usr/bin/env python3
"""Evidence folder for a change: proof that review and validation actually passed for this HEAD.

  evidence.py dir <repo>                       create and print this HEAD's evidence folder
  evidence.py check <repo> <review|validate>   exit 0 if the step's evidence is there (mark refuses otherwise)
  evidence.py record <repo> <step> [--reused]  log a pass: summary.md, the `latest` link, the root INDEX.md
  evidence.py transcript <jsonl> <dir>         turn a `claude -p --output-format stream-json` run into
                                               validation.md (final answer) and commands.md (every tool call + output)

Layout comes from change-profile.py (default .evidence/{repo}/{ref}/{sha} under the tree):
  <sha>/review.md        review table (written by the review step)
  <sha>/validation.md    validator's final report, ends with the VALIDATION line
  <sha>/commands.md      every command the validator ran, with its output
  <sha>/transcript.jsonl the raw validator session
  <sha>/prompt.md, context.md, profile.json, stderr.log
  <sha>/report.md        the closing /report
  <sha>/summary.md       one line per recorded step
  <ref>/latest -> <sha>  and <root>/INDEX.md, one line per pass
"""
import importlib.util
import json
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("change_profile", Path(__file__).with_name("change-profile.py"))
cp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cp)
OUTPUT_LIMIT = 4000


def evidence(repo):
    prof = cp.profile(repo)
    folder = Path(prof["evidence_dir"])
    folder.mkdir(parents=True, exist_ok=True)
    return prof, folder


def check(repo, step):
    _, folder = evidence(repo)
    if step == "review":
        review = folder / "review.md"
        return review.exists() and review.stat().st_size > 0, f"{review} is missing or empty"
    validation = folder / "validation.md"
    lines = [l for l in validation.read_text().splitlines() if l.startswith("VALIDATION:")] if validation.exists() else []
    return bool(lines) and lines[-1].strip() == "VALIDATION: PASS", f"{validation} has no VALIDATION: PASS line"


def record(repo, step, reused):
    prof, folder = evidence(repo)
    when = time.strftime("%Y-%m-%dT%H:%M:%S")
    line = f"{when} {step} PASS{' (reused earlier pass)' if reused else ''} {prof['repo']} {prof['branch']} {prof['head'][:10]}"
    with (folder / "summary.md").open("a") as fh:
        fh.write(f"- {line}\n")
    latest = folder.parent / "latest"
    if latest.is_symlink() or not latest.exists():
        latest.unlink(missing_ok=True)
        latest.symlink_to(folder.name)
    root = Path(prof["evidence_root"])
    root.mkdir(parents=True, exist_ok=True)
    with (root / "INDEX.md").open("a") as fh:
        fh.write(f"- {line} -> {folder}\n")
    print(folder)


def transcript(jsonl, folder):
    folder = Path(folder)
    calls, results, final = {}, {}, ""
    for raw in Path(jsonl).read_text().splitlines():
        try:
            event = json.loads(raw)
        except json.JSONDecodeError:
            continue
        message = event.get("message") if isinstance(event, dict) else None
        content = message.get("content") if isinstance(message, dict) else None
        if not isinstance(event, dict):
            continue
        if event.get("type") == "assistant" and isinstance(content, list):
            for part in content:
                if part.get("type") == "tool_use":
                    calls[part["id"]] = part
        elif event.get("type") == "user" and isinstance(content, list):
            for part in content:
                if part.get("type") == "tool_result":
                    results[part["tool_use_id"]] = part
        elif event.get("type") == "result":
            final = event.get("result") or ""
    (folder / "validation.md").write_text(final + "\n")
    out = [f"# Commands the validator ran ({len(calls)})\n"]
    for n, (tool_id, call) in enumerate(calls.items(), 1):
        args = call.get("input", {})
        shown = args.get("command") or json.dumps(args)
        result = results.get(tool_id, {})
        body = result.get("content")
        if isinstance(body, list):
            body = "\n".join(p.get("text", "") for p in body if isinstance(p, dict))
        body = str(body or "")
        if len(body) > OUTPUT_LIMIT:
            body = body[:OUTPUT_LIMIT] + f"\n... ({len(body) - OUTPUT_LIMIT} more characters in transcript.jsonl)"
        status = "denied or error" if result.get("is_error") else "ok"
        out.append(f"## {n}. {call.get('name')} ({status})\n\n```\n{shown}\n```\n\n```\n{body}\n```\n")
    (folder / "commands.md").write_text("\n".join(out))


def main():
    cmd, *args = sys.argv[1:] or ["help"]
    if cmd == "dir":
        print(evidence(args[0])[1])
    elif cmd == "check":
        ok, why = check(args[0], args[1])
        if not ok:
            print(why, file=sys.stderr)
        sys.exit(0 if ok else 1)
    elif cmd == "record":
        record(args[0], args[1], "--reused" in args)
    elif cmd == "transcript":
        transcript(args[0], args[1])
    else:
        print(__doc__)
        sys.exit(2)


if __name__ == "__main__":
    main()
