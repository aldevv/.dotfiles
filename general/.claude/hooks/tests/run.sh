#!/usr/bin/env bash
# Allow/deny cases for the guard hooks. Feeds synthetic PreToolUse input and checks
# the decision. Run before applying my-settings.json; exits non-zero on any failure.
set -uo pipefail

HOOKS="$(cd "$(dirname "$0")/.." && pwd)"
export XDG_STATE_HOME
XDG_STATE_HOME=$(mktemp -d)
trap 'rm -rf "$XDG_STATE_HOME"' EXIT
fails=0

decision() {
  local hook=$1 input=$2 out rc
  out=$(printf '%s' "$input" | "$HOOKS/$hook" 2>/dev/null)
  rc=$?
  if [[ $rc -ne 0 ]]; then
    echo "error"
  elif jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$out" >/dev/null 2>&1; then
    echo "deny"
  else
    echo "allow"
  fi
}

check() {
  local expect=$1 hook=$2 name=$3 input=$4 got
  got=$(decision "$hook" "$input")
  if [[ "$got" == "$expect" ]]; then
    printf 'ok    %-22s %s\n' "$hook" "$name"
  else
    printf 'FAIL  %-22s %s (want %s, got %s)\n' "$hook" "$name" "$expect" "$got"
    fails=$((fails + 1))
  fi
}

bash_input() { jq -c -n --arg c "$1" '{tool_name: "Bash", session_id: "test", tool_input: {command: $c}}'; }
mcp_input() { jq -c -n --arg t "$1" '{tool_name: $t, session_id: "test", tool_input: {}}'; }
gateway_input() { jq -c -n --arg t "$1" '{tool_name: "mcp__gw__execute_tool", session_id: "test", tool_input: {tool_name: $t}}'; }
edit_input() { jq -c -n --arg p "$1" '{tool_name: "Edit", session_id: "test", tool_input: {file_path: $p}}'; }

S=slack-write-block.sh
check deny "$S" "cli chat-post-message" "$(bash_input 'mycli slack chat-post-message --channel C1 --text hi')"
check deny "$S" "web api chat.postMessage" "$(bash_input 'curl -X POST https://slack.com/api/chat.postMessage -d text=hi')"
check deny "$S" "web api chat.update" "$(bash_input 'curl https://slack.com/api/chat.update')"
check deny "$S" "web api reactions.add" "$(bash_input 'curl https://slack.com/api/reactions.add')"
check deny "$S" "cli reactions-add" "$(bash_input 'mycli slack reactions-add --name x')"
check allow "$S" "web api conversations.history" "$(bash_input 'curl https://slack.com/api/conversations.history?channel=C1')"
check allow "$S" "cli search" "$(bash_input 'mycli slack search-messages --query deploy')"
check allow "$S" "non-slack bash" "$(bash_input 'git status')"
check deny "$S" "quoted web api url" "$(bash_input 'curl -s "https://slack.com/api/chat.postMessage" -d text=hi')"
check allow "$S" "method name inside heredoc body" "$(bash_input $'cat > notes.md <<\'EOF\'\nslack chat-post-message and slack.com/api/chat.postMessage are writes\nEOF')"
check allow "$S" "method name inside commit message" "$(bash_input 'git commit -m "slack guard: block chat-post-message and reactions.add"')"
check allow "$S" "grep for a method name" "$(bash_input "grep -rn 'slack chat-post-message' docs/")"
check deny "$S" "mcp send" "$(mcp_input mcp__claude_ai_Slack__slack_send_message)"
check deny "$S" "mcp write tool named reply" "$(mcp_input mcp__claude_ai_Slack__slack_post_reply)"
check deny "$S" "mcp write tool named info" "$(mcp_input mcp__claude_ai_Slack__slack_update_channel_info)"
check allow "$S" "mcp search" "$(mcp_input mcp__claude_ai_Slack__slack_search_public)"
check allow "$S" "mcp read thread" "$(mcp_input mcp__claude_ai_Slack__slack_read_thread)"
check allow "$S" "mcp get reactions" "$(mcp_input mcp__claude_ai_Slack__slack_get_reactions)"
check deny "$S" "gateway send" "$(gateway_input slack_send_message)"
check allow "$S" "gateway history" "$(gateway_input slack_conversations_history)"
check allow "$S" "gateway non-slack" "$(gateway_input jira_get_issue)"

A=attribution-guard.sh
check deny "$A" "commit co-authored-by claude" "$(bash_input $'git commit -m "fix\n\nCo-Authored-By: Claude <noreply@anthropic.com>"')"
check deny "$A" "pr body generated with" "$(bash_input 'gh pr create --title x --body "Generated with Claude Code"')"
check allow "$A" "plain commit" "$(bash_input 'git commit -m "fix parser"')"
check allow "$A" "unrelated bash" "$(bash_input 'ls')"

V=vendor-guard.sh
check deny "$V" "edit under vendor/" "$(edit_input /repo/vendor/github.com/x/y.go)"
check allow "$V" "edit normal file" "$(edit_input /repo/internal/x.go)"

# pre-pr.sh: the reminder must land before the PR exists, never with the create's result.
pre_pr() {
  local want=$1 name=$2 session=$3 cmd=$4 got
  shift 4
  got=$(jq -c -n --arg c "$cmd" --arg s "$session" '{tool_name: "Bash", session_id: $s, tool_input: {command: $c}}' \
    | env -u TMUX_PANE -u AUTO_NEW_DAY_DATE_DIR HOME="$XDG_STATE_HOME/home" XDG_RUNTIME_DIR="$XDG_STATE_HOME" "$@" "$HOOKS/pre-pr.sh" \
    | jq -r '.hookSpecificOutput | .permissionDecision // (if .additionalContext then "remind" else empty end)')
  if [[ "${got:-silent}" == "$want" ]]; then
    printf 'ok    %-22s %s\n' pre-pr.sh "$name"
  else
    printf 'FAIL  %-22s %s (want %s, got %s)\n' pre-pr.sh "$name" "$want" "${got:-silent}"
    fails=$((fails + 1))
  fi
}
mkdir -p "$XDG_STATE_HOME/home/.claude/skills/pre-pr"
pre_pr remind "push reminds" s1 'cd repo && git push origin HEAD:x'
pre_pr silent "create after the push reminder" s1 'gh pr create --title x'
pre_pr silent "second push" s1 'git push'
pre_pr deny "create with no reminder stops" s2 'cd repo && gh pr create --title x'
pre_pr silent "retry goes through" s2 'cd repo && gh pr create --title x'
pre_pr deny "push and create in one command" s3 'git push && gh pr create --fill'
pre_pr silent "unattended window is never blocked" s4 'gh pr create --title x' AUTO_NEW_DAY_DATE_DIR=/tmp/d
pre_pr silent "quoted text" s5 'echo "run gh pr create after git push"'

# PermissionRequest answers in a different shape. A stub notify.sh keeps the desktop quiet.
permission_decision() {
  local mode=$1 tool=$2 cmd=$3 stub_home=$XDG_STATE_HOME/home
  mkdir -p "$stub_home/.claude/hooks"
  printf '#!/bin/sh\necho notified\n' >"$stub_home/.claude/hooks/notify.sh"
  chmod +x "$stub_home/.claude/hooks/notify.sh"
  jq -c -n --arg m "$mode" --arg t "$tool" --arg c "$cmd" \
    '{hook_event_name: "PermissionRequest", permission_mode: $m, tool_name: $t, tool_input: {command: $c}}' |
    HOME=$stub_home "$HOOKS/permission-request.sh" |
    sed 's/.*"behavior":"allow".*/allow/'
}

check_permission() {
  local expect=$1 name=$2 got
  got=$(permission_decision "$3" "$4" "$5")
  if [[ "$got" == "$expect" ]]; then
    printf 'ok    %-22s %s\n' permission-request.sh "$name"
  else
    printf 'FAIL  %-22s %s (want %s, got %s)\n' permission-request.sh "$name" "$expect" "$got"
    fails=$((fails + 1))
  fi
}

B=bypassPermissions
check_permission allow "zsh split loop" "$B" Bash 'for f in ${(f)Q}; do echo "$f"; done'
check_permission allow "rm only inside a word" "$B" Bash 'echo confirm format'
check_permission notified "rm of home" "$B" Bash 'rm -rf ~'
check_permission notified "rm by full path" "$B" Bash '/bin/rm -rf "$D"/*'
check_permission notified "rm on a later line" "$B" Bash $'echo hi\nfor f in ${(f)Q}; do rm "$f"; done'
check_permission notified "find -delete" "$B" Bash 'find . -delete'
check_permission notified "default mode" default Bash 'echo hi'
check_permission notified "non-bash tool" "$B" ExitPlanMode ''

check error "$S" "malformed input exits non-zero (onFailure: block)" "not json"

echo
if [[ $fails -eq 0 ]]; then echo "all passed"; else echo "$fails failed"; fi
exit $((fails > 0))
