#!/usr/bin/env bash
# PreToolUse hook for Write / Edit / NotebookEdit. Denies edits to files under a
# vendor/ directory (go mod vendor and friends overwrite them). The operator can
# opt in for a session by launching claude with CLAUDE_ALLOW_VENDOR_EDIT=1.
set -euo pipefail

# shellcheck source=lib/events.sh
. "$HOME/.claude/hooks/lib/events.sh"

[[ "${CLAUDE_ALLOW_VENDOR_EDIT:-}" == "1" ]] && exit 0

input=$(cat)
path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // ""' <<<"$input")

case "$path" in
*/vendor/* | vendor/*) ;;
*) exit 0 ;;
esac

reason="Files under vendor/ are generated and get overwritten by the next vendor sync. Do not edit them. Surface the needed fix to the operator and use an upstream change instead."
log_event vendor-guard "$path" "$(jq -r '.session_id // ""' <<<"$input")"
jq -c -n --arg reason "$reason" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
