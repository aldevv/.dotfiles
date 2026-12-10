#!/usr/bin/env python3
"""Print the text of SendMessage calls a subagent made, from its transcript.

Usage: agent-messages.py <agent-name-or-id> <must-contain>
Searches ~/.claude/projects/*/*/subagents/agent-*<agent>*.jsonl, newest first,
and prints the last SendMessage whose message contains <must-contain>.
"""
import glob, json, os, sys

agent, needle = sys.argv[1], sys.argv[2]
paths = sorted(glob.glob(os.path.expanduser(f"~/.claude/projects/*/*/subagents/agent-*{agent}*.jsonl")),
               key=os.path.getmtime, reverse=True)
for path in paths:
    found = None
    with open(path) as f:
        for line in f:
            entry = json.loads(line)
            content = entry.get("message", {}).get("content")
            if not isinstance(content, list):
                continue
            for block in content:
                if block.get("type") == "tool_use" and block.get("name") == "SendMessage":
                    text = block.get("input", {}).get("message", "")
                    if isinstance(text, str) and needle in text:
                        found = text
    if found:
        print(found)
        sys.exit(0)
sys.exit(f"no SendMessage from {agent} containing {needle!r}")
