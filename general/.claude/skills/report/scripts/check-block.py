#!/usr/bin/env -S python3 -I
"""Check a printed closing block for the few things that make it usable
(references/format.md): the Merge: line(s) then the PR links come last, `## Your move` has numbered
items with item 1 in bold, and finding tables carry Sev, Status and Evidence.

Usage: check-block.py [file]   (reads stdin when no file is given)
Prints one problem per line and exits 1 when any are found. Text with no
`## Your move` heading is not a closing block and always passes.
"""
import re
import sys

TABLE_SECTIONS = ("Feedback", "Findings", "Prior items")
TABLE_COLUMNS = ("Sev", "Status", "Evidence")


def check(text):
    lines = text.rstrip().splitlines()
    moves = [i for i, l in enumerate(lines) if l.startswith("## Your move")]
    if not moves:
        return []
    problems = []

    content = [l for l in lines if l.strip()]
    links = [i for i, l in enumerate(content) if re.match(r"- (PR|Repo): https?://", l)]
    if not links or links != list(range(links[0], len(content))):
        problems.append("end with the links: one `- PR: <url>` (or `- Repo: <url>`) line per PR, after Merge:")
    tail = len(content) - len(links) if links else len(content)
    merges = [i for i, l in enumerate(content) if re.match(r"Merge( \S+#\d+)?:", l)]
    if merges and merges != list(range(merges[0], tail)):
        problems.append("the Merge: line(s) come right before the links, after Your move")

    items = [l for l in lines[moves[-1] + 1 :] if re.match(r"\d+\. ", l)]
    if not items:
        problems.append("## Your move has no numbered items")
    elif not items[0].startswith("1. **"):
        problems.append("Your move item 1 must be bold: `1. **<action>**`")

    for a, b in zip(lines, lines[1:]):
        if a.startswith("|") and b.strip() and not b.startswith("|"):
            problems.append("put a blank line after each table, or the next lines render as table rows")
            break

    section = None
    for l in lines:
        if m := re.match(r"## ([^:]+)", l):
            section = m.group(1).strip()
        elif section in TABLE_SECTIONS and l.startswith("| #"):
            missing = [c for c in TABLE_COLUMNS if c not in l]
            if missing:
                problems.append(f"{section} table is missing columns {missing}")
    return problems


def main():
    text = open(sys.argv[1]).read() if len(sys.argv) > 1 else sys.stdin.read()
    problems = check(text)
    print("\n".join(problems))
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
