#!/usr/bin/env bash
# PreToolUse hook for Bash `git push` and `gh pr create`.
#
# Points Claude at the machine-local `pre-pr` skill (~/.claude/skills/pre-pr/) once per
# session, before the PR exists. additionalContext only arrives with the command's result,
# so it goes out on the push. A PR create nobody was reminded about is denied once instead,
# except in unattended auto-new-day windows, which are never blocked.
set -euo pipefail

[[ -d "$HOME/.claude/skills/pre-pr" ]] || exit 0

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
session=$(jq -r '.session_id // "none"' <<<"$input")

# Command position only (start, or after a separator), so quoted text doesn't match.
start='(^|[;&|(])[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'
if grep -qE "${start}gh[[:space:]]+pr[[:space:]]+create([[:space:]]|\$)" <<<"$cmd"; then
  kind=create
elif grep -qE "${start}git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+push([[:space:]]|\$)" <<<"$cmd"; then
  kind=push
else
  exit 0
fi

state="${XDG_RUNTIME_DIR:-/tmp}/pre-pr-state"
marker="$state/${session//\//_}"
[[ -e "$marker" ]] && exit 0

if [[ "$kind" == create ]]; then
  [[ -n "${AUTO_NEW_DAY_DATE_DIR:-}" ]] && exit 0
  tmux_session=""
  [[ -n "${TMUX_PANE:-}" ]] && tmux_session=$(tmux display-message -t "$TMUX_PANE" -p '#S' 2>/dev/null || true)
  [[ "$tmux_session" == AUTO-* ]] && exit 0
fi

mkdir -p "$state"
touch "$marker"

if [[ "$kind" == create ]]; then
  jq -c -n --arg msg "Invoke the \`pre-pr\` skill first (Skill tool), then run this command again. This stops only once per session." \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $msg}}'
else
  jq -c -n --arg msg "If a PR will be opened from this push, invoke the \`pre-pr\` skill (Skill tool) before \`gh pr create\`. Otherwise ignore this." \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $msg}}'
fi
