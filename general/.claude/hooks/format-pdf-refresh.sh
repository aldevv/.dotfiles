#!/usr/bin/env bash
# PostToolUse hook for Edit/Write/MultiEdit. When the edited file is one of the
# inputs of the report skill's closing-format PDF (format-example.md, its CSS or
# the renderer), rebuild references/format-example.pdf so the committed PDF never
# goes stale. Every other edit exits in milliseconds.
set -euo pipefail

path=$(jq -r '.tool_input.file_path // ""')
case "$path" in
*/skills/report/references/format-example.md | */skills/report/scripts/format-example.css | */skills/report/scripts/render-format-pdf.py) ;;
*) exit 0 ;;
esac

out=$("$HOME/.claude/skills/report/scripts/show-format.sh" build 2>&1) || true
[ -n "$out" ] || exit 0
jq -nc --arg msg "$out" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $msg}}'
