#!/usr/bin/env bash
# PreToolUse hook for Bash. Denies `git commit` and `gh pr create|edit` commands
# whose message or body carries an AI/Claude attribution line.
set -euo pipefail

# shellcheck source=lib/events.sh
. "$HOME/.claude/hooks/lib/events.sh"

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")

case "$cmd" in
*"git commit"* | *"gh pr create"* | *"gh pr edit"* | *"glab mr create"* | *"glab mr update"*) ;;
*) exit 0 ;;
esac

attribution='co-authored-by:.*(claude|anthropic)|generated with.*claude|noreply@anthropic\.com'

text="$cmd"
# -F / --file / --body-file arguments hold the message outside the command string.
while read -r file; do
  [[ -f "$file" ]] && text+=$'\n'"$(cat "$file")"
done < <(grep -oE '(-F|--file|--body-file|-F=)[[:space:]=]*[^[:space:]]+' <<<"$cmd" | sed -E 's/^(-F|--file|--body-file|-F=)[[:space:]=]*//' || true)

grep -qiE "$attribution" <<<"$text" || exit 0

reason="The commit message or PR body carries an AI/Claude attribution line (Co-Authored-By: Claude, Generated with Claude Code, or an anthropic noreply address). Remove it and run the command again."
log_event attribution-guard "${cmd:0:200}" "$(jq -r '.session_id // ""' <<<"$input")"
jq -c -n --arg reason "$reason" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
