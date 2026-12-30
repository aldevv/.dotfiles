#!/usr/bin/env bash
# PermissionRequest hook. In bypass mode, approves Bash prompts for commands with
# no visible delete (Claude Code asks when it can't parse zsh syntax). Any other
# prompt stays with the user and sends a notification.
set -euo pipefail

input=$(cat)

is_bypass_bash() {
  jq -e '.tool_name == "Bash" and .permission_mode == "bypassPermissions"' <<<"$input" >/dev/null
}

# Whole words only, so "confirm" or "format" don't count as a delete.
has_visible_delete() {
  jq -r '.tool_input.command // "rm"' <<<"$input" | grep -Eiw 'rm|rmdir|unlink|shred|delete|rmtree' >/dev/null
}

if is_bypass_bash && ! has_visible_delete; then
  jq -c -n '{hookSpecificOutput: {hookEventName: "PermissionRequest", decision: {behavior: "allow"}}}'
  exit 0
fi

exec "$HOME/.claude/hooks/notify.sh" permission <<<"$input"
