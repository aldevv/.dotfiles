#!/usr/bin/env -S python3 -I
"""Check a printed closing block against references/format.md: the header line, then only the
`- Checks:` and `- Files:` bullets, then only the sections format.md names, `## Your move` with item 1
in bold, the Merge: line(s), then the links last. Own-work blocks need `## Changes` and a test tier on
`Checks:`; review blocks need `## Findings`. Paths use `~`, not the home directory spelled out.

Usage: check-block.py [--kind own-work|review] [file]   (reads stdin when no file is given)
Prints one problem per line and exits 1 when any are found. Text with no
`## Your move` heading is not a closing block and always passes.
"""
import argparse
import re
import sys

SECTIONS = ("Validation", "Changes", "Feedback", "Findings", "Prior items", "Calls I made", "Your move")
TABLE_SECTIONS = ("Feedback", "Findings", "Prior items")
TABLE_COLUMNS = ("Sev", "Status", "Evidence")
TIERS = re.compile(r"\b(live|mock|unit-test|none)\b", re.I)
VAGUE_OWNER = re.compile(
    r"\b(someone|somebody|anyone)\b|\b(the )?(owners?|owning team|other team|another team)\b"
    r"|\bwith (prod|production|db|database) access\b",
    re.I,
)
DESTINATION = re.compile(r"(^|[\s(`])[#@][\w.-]+")
DRAFT = re.compile(r"message-[\w.-]+\.md")


def heading(line):
    m = re.match(r"## ([^:]+)", line)
    return m.group(1).strip() if m else None


def check(text, kind=None, failed_runs=False):
    lines = text.rstrip().splitlines()
    moves = [i for i, l in enumerate(lines) if l.startswith("## Your move")]
    if not moves:
        return []
    problems = []
    content = [l for l in lines if l.strip()]

    if not (content[0].startswith("**") and " · " in content[0]):
        problems.append("start with the header line: `**<repo>#<n>** · <key fact>` (review: the verdict line)")
    first_section = next((i for i, l in enumerate(content) if l.startswith("## ")), len(content))
    top = content[1:first_section]
    extra = [l for l in top if not re.match(r"- (Checks|Files):", l)]
    if extra:
        problems.append(
            "only `- Checks:` and `- Files:` go between the header and the first section, no summary or labeled "
            f"bullets (put the write-up in the context file): {extra[0][:80]!r}"
        )
    checks = [l for l in top if l.startswith("- Checks:")]
    if not checks:
        problems.append("missing `- Checks:` right under the header")
    if not any(l.startswith("- Files:") for l in top):
        problems.append("missing `- Files:` right under the header")

    found = [heading(l) for l in content if heading(l)]
    unknown = [h for h in found if h not in SECTIONS]
    if unknown:
        problems.append(f"sections not in format.md: {unknown}; allowed: {list(SECTIONS)}")
    if failed_runs and "Validation" not in found:
        problems.append(
            "a review or validation run failed on this branch: add `## Validation` (`| Run | Commit | Where | Result |`,"
            " one row per run, the failed one included)"
        )
    if any("unpushed commit" in l for l in content if l.startswith("Merge")) and "not pushed" not in content[0]:
        problems.append("the header must say the fix is `not pushed`: the PR does not have these commits")
    if kind == "own-work":
        if "Changes" not in found:
            problems.append("own-work needs `## Changes` (`- no code changes this run` when none)")
        if checks and not TIERS.search(checks[0]):
            problems.append("`Checks:` needs the test tier: live, mock, unit-test or none (with why not live)")
    if kind == "review" and "Findings" not in found:
        problems.append("review needs `## Findings` (`## Findings: none` when empty)")

    links = [i for i, l in enumerate(content) if re.match(r"- (PR|Repo): https?://", l)]
    if not links or links != list(range(links[0], len(content))):
        problems.append("end with the links: one `- PR: <url>` (or `- Repo: <url>/tree/<branch>`) line per PR, after Merge:")
    if any(re.match(r"- Repo: https?://", content[i]) and "/tree/" not in content[i] for i in links):
        problems.append("`- Repo:` links to the branch: `<repo url>/tree/<branch>`")
    tail = len(content) - len(links) if links else len(content)
    merges = [i for i, l in enumerate(content) if re.match(r"Merge( \S+#\d+)?:", l)]
    if merges and merges != list(range(merges[0], tail)):
        problems.append("the Merge: line(s) come right before the links, after Your move")
    if any(re.match(r"- PR: ", content[i]) for i in links) and not merges:
        problems.append("a PR exists, so print the `Merge:` line from merge-state.sh before the links")

    items = [l for l in lines[moves[-1] + 1 :] if re.match(r"\d+\. ", l)]
    if not items:
        problems.append("## Your move has no numbered items")
    elif not items[0].startswith("1. **"):
        problems.append("Your move item 1 must be bold: `1. **<action>**`")
    for item in items:
        if VAGUE_OWNER.search(item) and not (DESTINATION.search(item) and DRAFT.search(item)):
            problems.append(
                "a Your move item hands work to an unnamed person or team; name the `#channel` or `@person`"
                " (CODEOWNERS, git log, read-only Slack search) and point at the drafted `message-<dest>.md`"
                f" in the item folder: {item[:80]!r}"
            )
            break

    for a, b in zip(lines, lines[1:]):
        if a.startswith("|") and b.strip() and not b.startswith("|"):
            problems.append("put a blank line after each table, or the next lines render as table rows")
            break

    section = None
    for l in lines:
        if heading(l):
            section = heading(l)
        elif section in TABLE_SECTIONS and l.startswith("| #"):
            missing = [c for c in TABLE_COLUMNS if c not in l]
            if missing:
                problems.append(f"{section} table is missing columns {missing}")
        elif section == "Calls I made" and l.startswith("- ") and not re.match(
            r"- .+ over .+: .+\((asked by|nobody asked)", l
        ):
            problems.append(
                "Calls I made lines read `- <call> over <other option>: <why, source> (asked by <login> | nobody asked, <what raised it>)`"
            )
            section = None

    if re.search(r"(/home|/Users)/[^/\s]+/", text):
        problems.append("write paths from the home folder as `~/...`, not the full /home or /Users path")
    return problems


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kind", choices=("own-work", "review"))
    ap.add_argument("--failed-runs", action="store_true")
    ap.add_argument("file", nargs="?")
    args = ap.parse_args()
    text = open(args.file).read() if args.file else sys.stdin.read()
    problems = check(text, args.kind, args.failed_runs)
    print("\n".join(problems))
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
